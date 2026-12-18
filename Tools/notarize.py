#!/usr/bin/env python3
"""Submit, wait for acceptance, staple, and verify a signed PKG or DMG."""
import argparse, json, subprocess
from pathlib import Path
p=argparse.ArgumentParser(description=__doc__)
p.add_argument('artifact', type=Path)
p.add_argument('--keychain', required=True)
p.add_argument('--profile', default='release-notary')
a=p.parse_args()
if a.artifact.suffix not in ('.pkg','.dmg'):p.error('Supply a signed .pkg or .dmg')
r=subprocess.run(['xcrun','notarytool','submit',str(a.artifact),'--keychain-profile',a.profile,'--keychain',a.keychain,'--wait','--output-format','json'],capture_output=True,text=True)
if r.returncode:raise SystemExit(r.stderr or r.stdout)
result=json.loads(r.stdout)
a.artifact.with_suffix('.notarization.json').write_text(json.dumps(result,indent=2))
if result.get('status') != 'Accepted':raise SystemExit('Notarization was not accepted: '+str(result.get('status')))
for verb in ('staple','validate'):subprocess.run(['xcrun','stapler',verb,str(a.artifact)],check=True)
subprocess.run(['spctl','--assess','--type','install' if a.artifact.suffix=='.pkg' else 'open',*(['--context','context:primary-signature'] if a.artifact.suffix=='.dmg' else []),'--verbose=2',str(a.artifact)],check=True)
