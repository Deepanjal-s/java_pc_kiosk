#!/bin/sh
# Makes firefox/out/kiosk.xpi from browser-extension/. Needs python3 only.
set -eu
exec python3 -I - "$(cd "$(dirname "$0")/.." && pwd)" <<'PY'
import json, pathlib, sys, zipfile

root = pathlib.Path(sys.argv[1])
source = root / 'browser-extension'
manifest = json.loads((source / 'manifest.json').read_text())
manifest['background'] = {'scripts': [manifest['background']['service_worker']], 'type': 'module'}
del manifest['minimum_chrome_version']
manifest['browser_specific_settings'] = {'gecko': {'id': 'kiosk@pragament.local', 'strict_min_version': '153.0'}}

files = {path.name: path.read_bytes() for path in source.iterdir()}
files['manifest.json'] = json.dumps(manifest, indent=2).encode()
out = root / 'firefox/out/kiosk.xpi'
out.parent.mkdir(exist_ok=True)
with zipfile.ZipFile(out, 'w') as xpi:
    for name, content in sorted(files.items()):
        info = zipfile.ZipInfo(name, (2027, 1, 1, 0, 0, 0))
        info.external_attr = 0o644 << 16
        xpi.writestr(info, content, zipfile.ZIP_DEFLATED)
print(out)
PY
