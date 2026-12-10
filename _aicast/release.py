"""Build a versioned installer ZIP and publish it to the repository's Releases.

Run after validation, share synchronization and committing the source:
  python _aicast/release.py --tag v2026.12.10.2 --notes path/to/notes.md --publish
Only explicitly listed share files are packaged. Personal MPQ backups stay local.
Git's configured credential helper provides authentication without logging tokens.
"""
import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
import urllib.error
import urllib.parse
import urllib.request
import zipfile

ROOT = Path(__file__).resolve().parent.parent
REPO = 'widusv/war3-auto-skill-script'
API = 'https://api.github.com/repos/' + REPO
FILES = ('安装.bat', '卸载.bat', 'patch.ps1', 'README.txt',
         '自动放技能源码.txt', 'files/Blizzard.j')


def git(*args):
    return subprocess.check_output(['git', *args], cwd=ROOT, text=True, encoding='utf-8').strip()


def package(tag, commit, directory, notes, mirror=None):
    members = FILES
    if mirror:
        if not re.fullmatch(r'AICMirror-R[1-9]\d*\.w3x', mirror):
            raise ValueError('Expected a numbered mirror map filename')
        members += ('Maps/Test/' + mirror,)
    payloads = {name: (directory / name).read_bytes() for name in members}
    metadata = dict(version=tag, commit=commit, game='1.27.0.52240',
                    files={name: hashlib.sha256(data).hexdigest() for name, data in payloads.items()})
    payloads['version.json'] = (json.dumps(metadata, ensure_ascii=False, indent=2) + '\n').encode()
    payloads['更新说明.md'] = notes.encode()
    output = ROOT / '_aicast' / 'releases' / (tag + '.zip')
    output.parent.mkdir(exist_ok=True)
    # Stage and atomically replace the ZIP so a partial write cannot be published.
    temporary = output.with_suffix('.zip.tmp')
    with zipfile.ZipFile(temporary, 'w', zipfile.ZIP_DEFLATED) as archive:
        for name, data in payloads.items():
            entry = zipfile.ZipInfo('自动放技能/' + name, (2026, 1, 1, 0, 0, 0))
            entry.compress_type = zipfile.ZIP_DEFLATED
            archive.writestr(entry, data)
    with zipfile.ZipFile(temporary) as archive:
        if archive.testzip():
            raise RuntimeError('ZIP checksum verification failed')
        for name, data in payloads.items():
            if archive.read('自动放技能/' + name) != data:
                raise RuntimeError('ZIP readback mismatch: ' + name)
    temporary.replace(output)
    print('ZIP:', output, 'SHA256:', hashlib.sha256(output.read_bytes()).hexdigest())
    return output


class GitHub:
    def __init__(self):
        result = subprocess.run(['git', 'credential', 'fill'], cwd=ROOT,
                                input='protocol=https\nhost=github.com\n\n', text=True,
                                capture_output=True, env={**os.environ, 'GIT_TERMINAL_PROMPT': '0',
                                                          'GCM_INTERACTIVE': 'Never'})
        credential = dict(line.split('=', 1) for line in result.stdout.splitlines() if '=' in line)
        self.token = credential.get('password')
        if not self.token:
            raise RuntimeError('GitHub credential unavailable')

    def request(self, method, url, data=None, binary=False):
        headers = {'User-Agent': 'war3-auto-skill-release', 'Authorization': 'Bearer ' + self.token,
                   'Accept': 'application/vnd.github+json'}
        if data is not None:
            headers['Content-Type'] = 'application/zip' if binary else 'application/json'
            if not binary:
                data = json.dumps(data).encode()
        request = urllib.request.Request(url, data=data, headers=headers, method=method)
        with urllib.request.urlopen(request, timeout=60) as response:
            return json.load(response)

    def publish(self, tag, commit, archive, notes):
        try:
            ref = self.request('GET', API + '/git/ref/tags/' + tag)
            if ref['object']['sha'] != commit:
                raise RuntimeError('Tag already exists at a different commit')
        except urllib.error.HTTPError as error:
            if error.code != 404:
                raise
            self.request('POST', API + '/git/refs', {'ref': 'refs/tags/' + tag, 'sha': commit})
        try:
            release = self.request('GET', API + '/releases/tags/' + tag)
        except urllib.error.HTTPError as error:
            if error.code != 404:
                raise
            release = self.request('POST', API + '/releases', dict(
                tag_name=tag, target_commitish=commit, name=tag, body=notes, draft=True))
        resolved = self.request('GET', API + '/commits/' + tag)['sha']
        if resolved != commit:
            raise RuntimeError('Existing tag points to a different commit')
        expected = archive.read_bytes()
        digest = 'sha256:' + hashlib.sha256(expected).hexdigest()
        assets = self.request('GET', API + '/releases/' + str(release['id']) + '/assets')
        matching = next((asset for asset in assets if asset['name'] == archive.name), None)
        if matching is None:
            upload = release['upload_url'].split('{')[0] + '?' + urllib.parse.urlencode({'name': archive.name})
            matching = self.request('POST', upload, expected, binary=True)
        if matching['size'] != len(expected) or matching.get('digest') != digest:
            raise RuntimeError('Remote ZIP differs from the local ZIP; existing asset preserved')
        if release['draft']:
            release = self.request('PATCH', API + '/releases/' + str(release['id']), {'draft': False})
        verified = self.request('GET', API + '/releases/tags/' + tag)
        if verified['draft'] or not any(a['id'] == matching['id'] for a in verified['assets']):
            raise RuntimeError('Release publication not confirmed')
        print('PUBLISHED:', verified['html_url'])
        remote = next(a for a in verified['assets'] if a['id'] == matching['id'])
        print('ASSET:', remote['browser_download_url'], 'size=', remote['size'], digest)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--tag', required=True)
    parser.add_argument('--commit', default='HEAD')
    parser.add_argument('--source', type=Path, default=ROOT / '自动放技能')
    parser.add_argument('--notes', type=Path, required=True)
    parser.add_argument('--mirror', help='Include this map from the share Maps/Test directory')
    parser.add_argument('--publish', action='store_true')
    args = parser.parse_args()
    if not re.fullmatch(r'v\d{4}\.\d{2}\.\d{2}\.\d+', args.tag):
        parser.error('Use vYYYY.MM.DD.N')
    commit = git('rev-parse', args.commit + '^{commit}')
    notes = args.notes.read_text(encoding='utf-8-sig')
    archive = package(args.tag, commit, args.source, notes, args.mirror)
    if args.publish:
        GitHub().publish(args.tag, commit, archive, notes)


if __name__ == '__main__':
    main()
