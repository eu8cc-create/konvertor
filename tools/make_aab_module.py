import os
import sys
import zipfile

if len(sys.argv) != 4:
    print('usage: make_aab_module.py <proto-apk> <classes.dex> <module.zip>')
    sys.exit(2)

proto, dex, out = sys.argv[1], sys.argv[2], sys.argv[3]
if not os.path.exists(proto):
    raise SystemExit('missing proto apk: ' + proto)
if not os.path.exists(dex):
    raise SystemExit('missing dex: ' + dex)

with zipfile.ZipFile(proto, 'r') as src, zipfile.ZipFile(out, 'w', zipfile.ZIP_DEFLATED) as dst:
    for name in src.namelist():
        if name.startswith('META-INF/'):
            continue
        data = src.read(name)
        if name == 'AndroidManifest.xml':
            dst.writestr('manifest/AndroidManifest.xml', data)
        else:
            dst.writestr(name, data)
    dst.write(dex, 'dex/classes.dex')

print('module: ' + out + ' (' + str(os.path.getsize(out)) + ' bytes)')
