#!/usr/bin/env python3
"""Prepare a temporary GitHub-hosted runner keychain. Never print credentials."""
import base64, json, os, pathlib, plistlib, secrets, subprocess
root = pathlib.Path(os.environ['RUNNER_TEMP']) / 'release-signing'
root.mkdir(mode=0o700, exist_ok=True)
def run(*args):
    subprocess.run(list(args), check=True, stdout=subprocess.DEVNULL)
def write(name, content):
    p = root / name
    fd = os.open(p, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600)
    with os.fdopen(fd, 'wb') as f: f.write(content)
    return p
password = secrets.token_urlsafe(40)
keychain = root / 'release.keychain-db'
run('security','create-keychain','-p',password,str(keychain))
run('security','unlock-keychain','-p',password,str(keychain))
run('security','set-keychain-settings','-lut','21600',str(keychain))
certificates = write('certificates.p12',base64.b64decode(os.environ['SIGNING_P12_BASE64'],validate=True))
run('security','import',str(certificates),'-k',str(keychain),'-P',os.environ['SIGNING_P12_PASSWORD'],'-T','/usr/bin/codesign','-T','/usr/bin/pkgbuild','-T','/usr/bin/productsign')
run('security','set-key-partition-list','-S','apple-tool:,apple:,codesign:','-s','-k',password,str(keychain))
# Only ephemeral GitHub-hosted runners call this script.
run('security','list-keychains','-d','user','-s',str(keychain))
key = write('notary.p8', os.environ['NOTARY_API_KEY'].encode())
run('xcrun','notarytool','store-credentials','release-notary','--key',str(key),
    '--key-id',os.environ['NOTARY_KEY_ID'],'--issuer',os.environ['NOTARY_ISSUER_ID'],'--keychain',str(keychain))
config={'keychain':str(keychain)}
for env,keyname in [('DRIVER_PROFILE_BASE64','driver_profile'),('MANAGER_PROFILE_BASE64','manager_profile')]:
    if os.environ.get(env):
        profile=write(keyname+'.provisionprofile',base64.b64decode(os.environ[env],validate=True))
        data=plistlib.loads(subprocess.check_output(['security','cms','-D','-i',str(profile)]))
        config[keyname]=data['UUID']
        folder=pathlib.Path.home()/'Library/Developer/Xcode/UserData/Provisioning Profiles'
        folder.mkdir(parents=True,exist_ok=True)
        (folder/(data['UUID']+'.provisionprofile')).write_bytes(profile.read_bytes())
(root/'config.json').write_text(json.dumps(config))
print('Temporary signing keychain and notarization credentials prepared.')
