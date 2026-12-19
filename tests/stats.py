import pathlib
import sys
sys.path.insert(0, str(pathlib.Path(__file__).resolve().parents[1] / 'scripts'))
import stats

asset = lambda name, count: {'name': name, 'download_count': count}
releases = [{'assets': [asset('daily-iphone.json', 4), asset('source.json', 90), asset('QuietFeed.apk', 2)]},
            {'assets': [asset('daily-iphone.json', 3), asset('daily-android.json', 5)]}]
assert stats.totals(releases) == {'iphone': 7, 'android': 5, 'ipa': 0, 'apk': 2}
one = stats.record([], releases, '2026-12-19')
assert stats.record(one, [], '2026-12-19') == one
assert len(stats.record(one, releases, '2026-12-20')) == 2
print('Stats checks passed')
