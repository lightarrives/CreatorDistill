"""Create a per-architecture feed. Sign only final, stapled installers."""
import argparse
import base64
import hashlib
import pathlib
import plistlib
import re
import subprocess
import tempfile
from xml.etree import ElementTree as ET

ROOT = pathlib.Path(__file__).resolve().parents[1]
TOOLS = ROOT / 'macos/Pods/Sparkle/bin'
ACCOUNT = 'CreatorDistill'
NS = 'http://www.andymatuschak.org/xml-namespaces/sparkle'
TARGETS = {'arm64': 'macos-arm64', 'x64': 'macos-x64', 'windows': 'windows-x64'}


def tool(name, *args):
    return subprocess.check_output([TOOLS/name, '--account', ACCOUNT, *args], text=True).strip()


def sign(path):
    signature = tool('sign_update', '-p', path)
    assert len(base64.b64decode(signature, validate=True)) == 64
    tool('sign_update', '--verify', path, signature)
    return signature


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('target', choices=TARGETS)
    parser.add_argument('directory', type=pathlib.Path)
    args = parser.parse_args()
    key = tool('generate_keys', '-p')
    if (key != plistlib.loads((ROOT/'macos/Runner/Info.plist').read_bytes())['SUPublicEDKey']
            or f"'{key}'" not in (ROOT/'lib/updates/public_key.dart').read_text()):
        raise SystemExit('CreatorDistill signing identity mismatch')
    version, build = re.search(r'^version: (\d+\.\d+\.\d+)\+(\d+)$',
                               (ROOT/'pubspec.yaml').read_text(), re.M).groups()
    target = TARGETS[args.target]
    extension = 'exe' if args.target == 'windows' else 'dmg'
    name = f"CreatorDistill_{version}_{target.replace('-', '_')}.{extension}"
    file = args.directory/name
    size = file.stat().st_size
    with file.open('rb') as handle:
        digest = hashlib.file_digest(handle, 'sha256').hexdigest()
    signature = sign(file)
    # Bind the product, version, build, target and hash, independently of the CDN URL.
    with tempfile.TemporaryDirectory() as temp:
        descriptor = pathlib.Path(temp)/'descriptor.txt'
        descriptor.write_bytes(f'CreatorDistill|{target}|{version}|{build}|{size}|{digest}|{signature}'.encode())
        proof = sign(descriptor)
    rss = ET.Element('rss', {'version': '2.0', 'xmlns:sparkle': NS})
    channel = ET.SubElement(rss, 'channel')
    ET.SubElement(channel, 'title').text = ACCOUNT
    item = ET.SubElement(channel, 'item')
    ET.SubElement(item, 'title').text = f'博主蒸馏 {version}'
    ET.SubElement(item, 'sparkle:version').text = build
    ET.SubElement(item, 'sparkle:shortVersionString').text = version
    if extension == 'dmg':
        ET.SubElement(item, 'sparkle:minimumSystemVersion').text = '13.5'
    ET.SubElement(item, 'enclosure', {
        'url': f'https://github.com/lightarrives/CreatorDistill/releases/download/v{version}/{name}',
        'length': str(size), 'type': 'application/octet-stream', 'sparkle:edSignature': signature,
        'sparkle:version': build, 'target': target, 'sha256': digest, 'proof': proof})
    ET.indent(rss)
    path = args.directory/f'appcast-{target}.xml'
    ET.ElementTree(rss).write(path, encoding='utf-8', xml_declaration=True)
    print(path.name, version, build, digest)


if __name__ == '__main__':
    main()
