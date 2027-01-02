import pathlib
import sys
import json
import re
sys.path.insert(0,str(pathlib.Path(__file__).resolve().parents[1] / 'scripts'))
import release

base = release.next_version([])
major,minor,patch = release.version_tuple(base)
assert release.next_version([{'version':base}]) == f'{major}.{minor}.{patch+1}'
assert release.next_version([{'version':'99.0.9'}]) == '99.0.10'
assert release.next_version([{'version':'0.0.1'}]) == base
ads = json.loads((release.ROOT/'App/AdRules.json').read_text())
block = lambda url: any(re.search(r['trigger']['url-filter'],url) for r in ads)
assert block('https://pagead2.googlesyndication.com/ad')
assert block('https://doubleclick.net/ad')
assert not block('https://notdoubleclick.net/')
assert not block('https://m.youtube.com/watch?v=abcd')
assert not block('https://accounts.google.com/')
print('Version and network rule checks passed')

# Exercise packaging metadata without distributing a dummy app.
import tempfile
import zipfile
import plistlib
import hashlib

with tempfile.TemporaryDirectory() as folder:
    test_file = pathlib.Path(folder) / 'fixture.zip'
    with zipfile.ZipFile(test_file, 'w') as zf:
        prefix = 'Payload/QuietFeed.app/'
        for asset in ('MusicTaps.js', 'Awake.js','Filters.js','Sites.json','AdRules.json','PrivacyInfo.xcprivacy'):
            zf.write(release.ROOT / 'App' / asset, prefix+asset)
        for asset in ('QuietFeed','Assets.car',*release.FONTS):
            zf.writestr(prefix+asset,b'fixture')
        zf.writestr(prefix+'Info.plist',plistlib.dumps({
            'CFBundleIdentifier':release.ID,
            'CFBundleShortVersionString':base,
            'CFBundleVersion':'17',
            'MinimumOSVersion':'16.0',
            'CFBundleSupportedPlatforms':['iPhoneOS'],
            'UIBackgroundModes':['audio']
        }))
    source = release.catalog(test_file,base,[],'17')
    app = source['apps'][0]
    v = app['versions'][0]
    assert v['size'] == app['size'] == test_file.stat().st_size
    assert v['sha256'] == hashlib.sha256(test_file.read_bytes()).hexdigest()
    assert v['downloadURL'] == app['downloadURL'] == release.BASE+'/download/v'+base+'/QuietFeed.ipa'
    assert source['sourceURL'] == release.BASE+'/latest/download/source.json'
    assert app['bundleIdentifier'] == release.ID and app['version'] == base
    print('Catalog checks passed')
    update = release.android(test_file,'2.3.14')
    assert update['versionCode'] == 2003014 and update['sha256'] == v['sha256']
    assert update['url'] == release.BASE+'/download/v2.3.14/QuietFeed.apk'
    print('Android update file checks passed')
