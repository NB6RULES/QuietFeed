"""Prepare a monotonically versioned AltStore Classic / SideStore catalog."""
import datetime
import hashlib
import json
import pathlib
import plistlib
import re
import sys
import zipfile

ROOT = pathlib.Path(__file__).resolve().parents[1]
REPO = "NB6RULES/QuietFeed"
BASE = f"https://github.com/{REPO}/releases"
ID = "com.nb6rules.quietfeed"
ICON = f"https://raw.githubusercontent.com/{REPO}/main/App/Assets.xcassets/AppIcon.appiconset/Icon.png"


def version_tuple(value):
    if not re.fullmatch(r"[0-9]{1,5}\.[0-9]{1,5}\.[0-9]{1,5}", value):
        raise ValueError("Expected a three-part version")
    return tuple(map(int, value.split(".")))


def next_version(history):
    config = (ROOT / "App.xcconfig").read_text()
    baseline = re.search(r"^MARKETING_VERSION = (\S+)$", config, re.M)[1]
    if history:
        last = version_tuple(history[0]["version"])
        if last >= version_tuple(baseline):
            major, minor, patch = last
            return f"{major}.{minor}.{patch + 1}"
    return baseline


def catalog(ipa, version, history, build):
    assert version == next_version(history)
    with zipfile.ZipFile(ipa) as package:
        prefix = 'Payload/QuietFeed.app/'
        assert package.testzip() is None
        info = plistlib.loads(package.read(prefix + 'Info.plist'))
        assert info['CFBundleIdentifier'] == ID
        assert info['CFBundleShortVersionString'] == version
        assert info['CFBundleVersion'] == build
        assert info['CFBundleSupportedPlatforms'] == ['iPhoneOS']
        for name in ['QuietFeed', 'Filters.js', 'Sites.json', 'AdRules.json', 'Assets.car', 'PrivacyInfo.xcprivacy']:
            assert package.getinfo(prefix + name).file_size > 0, name
        for name in ['Sites.json','AdRules.json']:
            assert json.loads(package.read(prefix + name)) == json.loads((ROOT / 'App' / name).read_text())
    notes = ROOT / "notes" / f"{version}.txt"
    description = notes.read_text().strip() if notes.is_file() else f'Quiet Feed {version} (build {build}). See GitHub Releases for details.'
    entry = {
        'version': version,
        'buildVersion': build,
        'date': datetime.datetime.now(datetime.timezone.utc).strftime('%Y-%m-%dT%H:%M:%SZ'),
        'localizedDescription': description,
        'downloadURL': f'{BASE}/download/v{version}/QuietFeed.ipa',
        'size': ipa.stat().st_size,
        'sha256': hashlib.sha256(ipa.read_bytes()).hexdigest(),
        'minOSVersion': info['MinimumOSVersion'],
    }
    source = {
        'name': 'Quiet Feed',
        'identifier': ID + '.source',
        'sourceURL': BASE + '/latest/download/source.json',
        'subtitle': 'Personal feed controls for iPhone',
        'iconURL': ICON,
        'tintColor': '106252',
        'apps': [{
            'name': 'Quiet Feed',
            'bundleIdentifier': ID,
            'developerName': 'NB6RULES',
            'subtitle': 'Choose what you see',
            'localizedDescription': 'Browse YouTube, Instagram, Facebook, TikTok, X and Reddit with per-site filters for short videos, ads and distracting feeds.',
            'iconURL': ICON,
            'tintColor': '106252',
            'appPermissions': {'entitlements': [], 'privacy': {}},
            'versions': [entry] + history[:19],
            'version': version,
            'versionDate': entry['date'],
            'versionDescription': entry['localizedDescription'],
            'downloadURL': entry['downloadURL'],
            'size': entry['size'],
        }],
        'news': []
    }
    return source


if __name__ == "__main__":
    previous = ROOT / 'previous.json'
    history = []
    if previous.exists():
        app = json.loads(previous.read_text())['apps'][0]
        assert app['bundleIdentifier'] == ID
        history = app['versions']
        assert history
    if sys.argv[1] == 'next':
        print(next_version(history))
    elif sys.argv[1] == 'publish':
        output = catalog(ROOT / 'QuietFeed.ipa', sys.argv[2], history, sys.argv[3])
        (ROOT / 'source.json').write_text(json.dumps(output, indent=2) + '\n')
    else:
        raise ValueError("Expected next or publish")
