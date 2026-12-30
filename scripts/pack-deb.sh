#!/bin/sh
# Intel 免 brew / 免 dpkg-deb：从 Package_Roothide staging 用 tar + 手写 GNU ar 组装 deb。
set -eu
ROOT=$(cd "$(dirname "$0")/.." && pwd)
cd "$ROOT"
STAGE="Package_Roothide"
[ -d "$STAGE/DEBIAN" ] || { echo "缺少 ${STAGE}/DEBIAN"; exit 1; }
python3 - "$STAGE" <<'PY'
import io, os, struct, sys, tarfile
stage = sys.argv[1]
# 排除 dSYM
for base, dirs, files in os.walk(stage):
    dirs[:] = [d for d in dirs if not d.endswith('.dSYM')]
ctrl_path = os.path.join(stage, 'DEBIAN', 'control')
lines = [l.rstrip('\n') for l in open(ctrl_path, encoding='utf-8') if l.strip()]
meta = {}
for l in lines:
    if ':' in l and not l.startswith(' '):
        k, v = l.split(':', 1); meta[k.strip()] = v.strip()
pkgid, version = meta['Package'], meta['Version']
# 校验真 dylib：arm64e + filetype 6，非 dSYM
dylib = os.path.join(stage, 'Library/MobileSubstrate/DynamicLibraries/AppData.dylib')
assert os.path.isfile(dylib), '缺少 AppData.dylib'
d = open(dylib, 'rb').read()
assert b'__DWARF' not in d[:8192], 'dSYM payload'
if d[:4] == bytes.fromhex('cafebabe'):
    n = struct.unpack_from('>I', d, 4)[0]; ok = False
    for i in range(n):
        ct, cs, off = struct.unpack_from('>iiI', d, 8 + i * 20)
        ft = struct.unpack_from('<I', d, off + 12)[0]
        print('slice cputype 0x%x subtype 0x%x filetype %d' % (ct & 0xffffffff, cs & 0xffffffff, ft))
        if (ct & 0xffffffff) == 0x100000c and ft == 6: ok = True
    assert ok, 'no arm64e dylib slice'
else:
    magic, ct, cs, ft = struct.unpack_from('<IiiI', d, 0)
    print('cputype 0x%x subtype 0x%x filetype %d' % (ct & 0xffffffff, cs & 0xffffffff, ft))
    assert (ct & 0xffffffff) == 0x100000c, 'not arm64e'
    assert ft == 6, 'not a real dylib (dSYM?)'
# control：去空行、统一架构与 Installed-Size
total = 0
for base, dirs, files in os.walk(stage):
    for f in files:
        total += os.path.getsize(os.path.join(base, f))
out_lines = [l for l in lines if not l.startswith(('Architecture:', 'Installed-Size:'))]
out_lines.append('Architecture: iphoneos-arm64e')
out_lines.append('Installed-Size: %d' % max(1, total // 1024))
control = ('\n'.join(out_lines) + '\n').encode()
assert b'\n\n' not in control.strip(), 'control blank line'
print(control.decode())
def make_tar(members):
    buf = io.BytesIO()
    with tarfile.open(fileobj=buf, mode='w:xz', format=tarfile.USTAR_FORMAT) as tf:
        for arc, path, mode in members:
            if path is None:
                ti = tarfile.TarInfo(arc); ti.type = tarfile.DIRTYPE; ti.mode = mode
                ti.mtime = 0; ti.uid = ti.gid = 0; ti.uname = ti.gname = 'root'
                tf.addfile(ti)
            else:
                data = open(path, 'rb').read() if isinstance(path, str) else path
                ti = tarfile.TarInfo(arc); ti.size = len(data); ti.mode = mode
                ti.mtime = 0; ti.uid = ti.gid = 0; ti.uname = ti.gname = 'root'
                tf.addfile(ti, io.BytesIO(data))
    return buf.getvalue()
control_tar = make_tar([('./control', control, 0o644)])
members = []
for base, dirs, files in os.walk(stage):
    dirs.sort()
    rel = os.path.relpath(base, stage)
    if rel == 'DEBIAN' or rel.startswith('DEBIAN' + os.sep):
        dirs[:] = []; continue
    if rel != '.':
        members.append(('./' + rel.replace(os.sep, '/') + '/', None, 0o755))
    for f in sorted(files):
        p = os.path.join(base, f)
        arc = './' + os.path.relpath(p, stage).replace(os.sep, '/')
        mode = 0o755 if arc.endswith(('.dylib', '/AppDataPrefs')) else 0o644
        members.append((arc, p, mode))
data_tar = make_tar(members)
os.makedirs('packages', exist_ok=True)
out = 'packages/%s_%s_iphoneos-arm64e.deb' % (pkgid, version)
with open(out, 'wb') as fp:
    fp.write(b'!<arch>\n')
    for name, data in [('debian-binary', b'2.0\n'), ('control.tar.xz', control_tar), ('data.tar.xz', data_tar)]:
        hdr = ('%-16s%-12d%-6d%-6d%-8s%-10d`\n' % (name, 0, 0, 0, '100644', len(data))).encode()
        assert len(hdr) == 60
        fp.write(hdr); fp.write(data)
        if len(data) % 2: fp.write(b'\n')
print('已生成', out, os.path.getsize(out))
PY
ls -l packages/
