#!/usr/bin/env python3
"""Tremor RPG: give an account a new temporary password.   sudo python3 tremor-resetpw.py <account name>
The player has to be offline. The old files are kept next to the new ones as *.before-reset-<time>. Characters and items are not touched."""
import hashlib, os, secrets, shutil, sys, time
def encode(user, pw):                                     # EncodePassword, server/sv_saveload.qc
    salt = user + ':TremorSalt_v1:'; h = hashlib.sha256((salt + pw).encode('latin1')).hexdigest()
    for _ in range(1000): h = hashlib.sha256((salt + h).encode('latin1')).hexdigest()
    return h
def digest(lines): return hashlib.sha256(''.join(l + '\n' for l in lines if not l.startswith('CHECKSUM=')).encode('latin1')).hexdigest()
def val(lines, k): return next((l[len(k) + 1:] for l in lines if l.startswith(k + '=')), None)
def main():
    if len(sys.argv) < 2: sys.exit(__doc__)
    name, root = sys.argv[1], sys.argv[2] if len(sys.argv) > 2 else '/opt/tremor'; hits = []
    for d, _, fs in os.walk(root):
        if os.path.basename(d) == 'chr': hits += [os.path.join(d, f) for f in fs if f.lower() == name.lower() + '.acc']
    if len(hits) != 1: sys.exit(f'Found {len(hits)} account files called "{name}" under {root}: {hits}. Nothing changed. (It is the ACCOUNT name, not the character name.)')
    f = hits[0]; lines = open(f, encoding='latin1', newline='').read().replace('\r\n', '\n').rstrip('\n').split('\n'); cs = val(lines, 'CHECKSUM')
    if cs and cs != digest(lines): sys.exit('This account file is damaged (its checksum is wrong). Nothing changed.')
    if val(lines, 'PASSWORD') is None or val(lines, 'ACCOUNTNAME') is None: sys.exit('This does not look like an account file. Nothing changed.')
    user = val(lines, 'ACCOUNTNAME'); pw = ''.join(secrets.choice('abcdefghjkmnpqrstuvwxyz23456789') for _ in range(10)); new = []
    for l in lines:
        if l.startswith('PASSWORD='): l = 'PASSWORD=' + encode(user, pw)
        elif l.startswith('TOKEN='): l = 'TOKEN='              # saved logins stop working too
        new.append(l)
    d = digest(new); new = ['CHECKSUM=' + d if l.startswith('CHECKSUM=') else l for l in new]; st = os.stat(f); t = time.strftime('%Y%m%d-%H%M%S')
    for g in (f, f + '.bak'):
        if os.path.exists(g): shutil.copy2(g, f'{g}.before-reset-{t}')
        tmp = g + '.tmp-reset'; open(tmp, 'w', encoding='latin1', newline='').write('\n'.join(new) + '\n'); os.chown(tmp, st.st_uid, st.st_gid); os.chmod(tmp, st.st_mode & 0o777); os.replace(tmp, g)
    print(f'Done.\nAccount:            {user}\nTemporary password: {pw}')
if __name__ == '__main__': main()
