#!/usr/bin/env python3
from pathlib import Path
ROOT=Path(__file__).resolve().parents[1]
OUT=ROOT/'release';OUT.mkdir(exist_ok=True)
files=['install.sh']+['src/'+x for x in ('backend.py','modern.py','cellular.py','cell_controller.py','cell_agi.py','cell_media.py','cell-init','agi.py','record_guard.py','archive.py','archive-init','main.js','rpc','menu.json','acl.json','feed-init')]
s='''#!/bin/sh
set -eu
umask 077
D=$(mktemp -d /tmp/routerzeni-v44-XXXXXXXX)
trap 'rm -rf "$D"' EXIT
trap 'exit 1' HUP INT TERM
mkdir -p "$D/src"
'''
for i,f in enumerate(files):
    tag='ROUTERZENI_RELEASE_'+str(i)
    body=(ROOT/f).read_text()
    assert tag not in body
    s+=f'cat > "$D/{f}" <<\'{tag}\'\n{body.rstrip()}\n{tag}\n'
s+='sh "$D/install.sh" "$@"\n'
p=OUT/'routerzeni-telefonia-voip-v4.4.sh';p.write_text(s);p.chmod(0o755)
print(p)
