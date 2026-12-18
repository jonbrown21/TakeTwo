#!/usr/bin/env python3
"""Submit, save Apple's report, staple, and verify a signed PKG or DMG."""
import argparse
import json
import subprocess
from pathlib import Path


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('artifact', type=Path)
    parser.add_argument('--keychain', required=True)
    parser.add_argument('--profile', default='release-notary')
    args = parser.parse_args()
    if args.artifact.suffix not in ('.pkg', '.dmg') or not args.artifact.is_file():
        parser.error('Supply an existing signed .pkg or .dmg')
    auth = ['--keychain-profile', args.profile, '--keychain', args.keychain]
    response = subprocess.run([
        'xcrun', 'notarytool', 'submit', str(args.artifact), *auth,
        '--wait', '--output-format', 'json',
    ], capture_output=True, text=True)
    try:
        result = json.loads(response.stdout)
    except json.JSONDecodeError:
        raise SystemExit(response.stderr or response.stdout or 'Notarization returned no report.')
    args.artifact.with_suffix('.notarization.json').write_text(json.dumps(result, indent=2))
    submission = result.get('id')
    if submission:
        report = args.artifact.with_suffix('.notarization-log.json')
        log = subprocess.run(['xcrun', 'notarytool', 'log', submission, *auth, str(report)],
                             capture_output=True, text=True)
        if log.returncode:
            print(f'Apple log retrieval failed for submission {submission}; submission record retained.')
    if response.returncode or result.get('status') != 'Accepted':
        raise SystemExit('Notarization was not accepted: ' + str(result.get('status', 'unknown')))
    for verb in ('staple', 'validate'):
        subprocess.run(['xcrun', 'stapler', verb, str(args.artifact)], check=True)
    subprocess.run([
        'spctl', '--assess', '--type', 'install' if args.artifact.suffix == '.pkg' else 'open',
        *(['--context', 'context:primary-signature'] if args.artifact.suffix == '.dmg' else []),
        '--verbose=2', str(args.artifact),
    ], check=True)


if __name__ == '__main__':
    main()
