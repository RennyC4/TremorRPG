"""Linear blend skinning of a Tremor RPG player-rig GLB in its own animations (offline checks only).

pose_matrices(js, binc, anim, t) -> skin matrices (njoints x 4 x 4) at time t of animation `anim`
skin(P, J, W, mats) -> posed positions

glTF rules: node local = T * R * S (or 'matrix'); animated paths override the node's own TRS; the skinned
mesh node's own transform is ignored; skin matrix = global(joint) @ inverseBindMatrix.
"""
import numpy as np

import make_greaves as mg


def quat_to_mat(q):
    x, y, z, w = q / np.linalg.norm(q)
    return np.array([[1 - 2 * (y * y + z * z), 2 * (x * y - z * w), 2 * (x * z + y * w)],
                     [2 * (x * y + z * w), 1 - 2 * (x * x + z * z), 2 * (y * z - x * w)],
                     [2 * (x * z - y * w), 2 * (y * z + x * w), 1 - 2 * (x * x + y * y)]])


def slerp(a, b, f):
    d = float(a @ b)
    if d < 0:
        b = -b
        d = -d
    if d > 0.9995:
        q = a + (b - a) * f
        return q / np.linalg.norm(q)
    th = np.arccos(d)
    return (np.sin((1 - f) * th) * a + np.sin(f * th) * b) / np.sin(th)


class Rig:
    def __init__(self, js, binc):
        self.js = js
        self.nodes = js['nodes']
        self.parent = {}
        for i, n in enumerate(self.nodes):
            for c in n.get('children', []):
                self.parent[c] = i
        sk = js['skins'][0]
        self.joints = sk['joints']
        self.ibm = mg.acc_f(js, binc, sk['inverseBindMatrices']).reshape(-1, 4, 4).transpose(0, 2, 1)
        self.anims = []
        for an in js.get('animations', []):
            ch = []
            for c in an['channels']:
                s = an['samplers'][c['sampler']]
                inp = mg.acc_f(js, binc, s['input']).ravel().astype(np.float64)
                out = mg.acc_f(js, binc, s['output']).astype(np.float64)
                interp = s.get('interpolation', 'LINEAR')
                if interp == 'CUBICSPLINE':   # (in-tangent, value, out-tangent) per key: keep the values
                    out = out.reshape(len(inp), 3, -1)[:, 1]
                ch.append((c['target']['node'], c['target']['path'], inp, out, interp))
            dur = max(c[2][-1] for c in ch) if ch else 0.0
            self.anims.append({'name': an.get('name', '?'), 'channels': ch, 'duration': dur})
        # node order: parents before children
        self.order = []
        seen = set()

        def visit(i):
            if i in seen:
                return
            if i in self.parent:
                visit(self.parent[i])
            seen.add(i)
            self.order.append(i)
        for i in range(len(self.nodes)):
            visit(i)

    def local_trs(self, i):
        n = self.nodes[i]
        if 'matrix' in n:
            return None, np.array(n['matrix'], dtype=np.float64).reshape(4, 4).T
        t = np.array(n.get('translation', [0, 0, 0]), dtype=np.float64)
        r = np.array(n.get('rotation', [0, 0, 0, 1]), dtype=np.float64)
        s = np.array(n.get('scale', [1, 1, 1]), dtype=np.float64)
        return (t, r, s), None

    def pose_matrices(self, anim=None, t=0.0):
        trs = {}
        for i in range(len(self.nodes)):
            v, m = self.local_trs(i)
            trs[i] = [list(v) if v else None, m]
        if anim is not None:
            for node, path, inp, out, interp in self.anims[anim]['channels']:
                if trs[node][0] is None:
                    continue
                if t <= inp[0]:
                    val = out[0]
                elif t >= inp[-1]:
                    val = out[-1]
                else:
                    k = int(np.searchsorted(inp, t) - 1)
                    f = (t - inp[k]) / max(inp[k + 1] - inp[k], 1e-9)
                    if interp == 'STEP':
                        val = out[k]
                    elif path == 'rotation':
                        val = slerp(out[k], out[k + 1], f)
                    else:
                        val = out[k] * (1 - f) + out[k + 1] * f
                slot = {'translation': 0, 'rotation': 1, 'scale': 2}.get(path)
                if slot is not None:
                    trs[node][0][slot] = np.asarray(val, dtype=np.float64)
        G = {}
        for i in self.order:
            v, m = trs[i]
            if v is not None:
                tt, r, s = v
                m = np.eye(4)
                m[:3, :3] = quat_to_mat(r) * s[None, :]
                m[:3, 3] = tt
            G[i] = G[self.parent[i]] @ m if i in self.parent else m
        return np.stack([G[j] @ self.ibm[k] for k, j in enumerate(self.joints)])


def skin(P, J, W, mats):
    """P: n x 3, J: n x 4 joint indices, W: n x 4 weights"""
    Ph = np.concatenate([P, np.ones((len(P), 1))], 1)
    out = np.zeros((len(P), 3))
    for k in range(J.shape[1]):
        M = mats[J[:, k]]                       # n x 4 x 4
        out += W[:, k:k + 1] * np.einsum('nij,nj->ni', M, Ph)[:, :3]
    return out


def skin_dense(P, JW, mats):
    """P: n x 3, JW: n x njoints dense weights"""
    Ph = np.concatenate([P, np.ones((len(P), 1))], 1)
    blended = np.einsum('nj,jab->nab', JW, mats)
    return np.einsum('nab,nb->na', blended, Ph)[:, :3]
