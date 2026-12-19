"""Save GitHub's running download totals once a day. Usage: stats.py stats.json < releases.json"""
import datetime
import json
import pathlib
import sys

FILES = {'iphone': 'daily-iphone.json', 'android': 'daily-android.json', 'ipa': 'QuietFeed.ipa', 'apk': 'QuietFeed.apk'}


def totals(releases):
    assets = [asset for release in releases for asset in release['assets']]
    return {key: sum(a['download_count'] for a in assets if a['name'] == name) for key, name in FILES.items()}


def record(history, releases, date):
    """Keep the first reading of each day, which is the one nearest midnight."""
    if history and history[-1]['date'] >= date:
        return history
    return history + [{'date': date, **totals(releases)}]


if __name__ == '__main__':
    path = pathlib.Path(sys.argv[1])
    history = json.loads(path.read_text()) if path.exists() else []
    pages = json.load(sys.stdin)  # gh api --paginate --slurp
    releases = [release for page in pages for release in page]
    today = datetime.datetime.now(datetime.timezone.utc).strftime('%Y-%m-%d')
    path.write_text(json.dumps(record(history, releases, today), indent=0) + '\n')
