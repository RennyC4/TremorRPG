"""Flare angle of the cape while running: smooth (local, predicted) motion vs other players' interpolated motion."""
import sys, importlib.util
import numpy as np
sys.argv += ['--models', 'in']
spec = importlib.util.spec_from_file_location('ct', 'tools/cloth/clothtest.py')
ct = importlib.util.module_from_spec(spec)
spec.loader.exec_module(ct)

def remote_org(t, speed, rate, rng):
    """cl_player.qc Player_PreDraw for other players: lerp prev->last over 0.05 s, extrapolate up to 0.05 s"""
    # server snapshots at 'rate' Hz, arriving with a little jitter
    k = np.floor(t * rate)
    arr = k / rate + 0.004 * rng.random()
    if t < arr:
        k -= 1
        arr = k / rate
    last = (k / rate) * speed
    prev = ((k - 1) / rate) * speed
    ts = t - arr
    if ts > 0.1:
        return last
    f = min(ts / 0.05, 1)
    x = prev + (last - prev) * f
    x += speed * min(max(ts - 0.05, 0), 0.05)
    return x

def run(speed, mode, secs=3.0, fps=85, rate=20):
    rng = np.random.default_rng(1)
    cape = ct.Cape()
    A = ct.anims['Run']
    dt_fix = 1 / 60
    acc = 0
    angs = []
    for s in range(int(secs * fps)):
        t = (s + 1) / fps
        x = t * speed if mode == 'smooth' else remote_org(t, speed, rate, rng)
        org = np.array([x, 0, 0])
        T = ct.tags(ct.sample(A, t), org, 0.0)
        cape.frame(T)
        if s == 0:
            cape.reset()
            continue
        acc = min(acc + 1 / fps, dt_fix * 3)
        n = int(acc / dt_fix)
        acc -= n * dt_fix
        cape.step(dt_fix, n)
        if t > 1.0:
            top = cape.pos[:ct.C].mean(0)
            bot = cape.pos[-ct.C:].mean(0)
            d = bot - top
            angs.append(np.degrees(np.arctan2(-d[0], -d[2])))  # + = trailing behind
    a = np.array(angs)
    return a.mean(), a.min(), a.max()

if __name__ == '__main__':
    for sp in (5.0, 10.0):
        for mode, rate in (('smooth', 0), ('remote', 20), ('remote', 72)):
            m, lo, hi = run(sp, mode, rate=rate or 20)
            print('%5.1f m/s  %-6s %3s Hz  flare mean %5.1f  min %5.1f  max %5.1f deg' % (sp, mode, rate or '-', m, lo, hi))
