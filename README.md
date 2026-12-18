# Quiet Feed

Quiet Feed is an iPhone browser with separate feed controls for YouTube, Instagram, Facebook, TikTok, X and Reddit. Requires iOS 16 or newer.

[Download QuietFeed.ipa](https://github.com/NB6RULES/QuietFeed/releases/latest/download/QuietFeed.ipa) · [Latest release](https://github.com/NB6RULES/QuietFeed/releases/latest)

## Install with AltStore Classic or SideStore

Add this source URL in the store’s Sources screen. Both stores use the same feed.

```text
https://github.com/NB6RULES/QuietFeed/releases/latest/download/source.json
```

You can also import the unsigned IPA directly into an existing sideloading setup. A compatible signing tool is required. The IPA alone cannot be installed by tapping it in Files. Initial setup of AltStore Classic or SideStore can require a computer. Follow the instructions for your device at [AltStore](https://faq.altstore.io/) or [SideStore](https://docs.sidestore.io/).

## Using the app

- Swipe in from the **right edge** for filters, all sites, forward and reload. The menu opens over your current page. The website keeps the full display area between the iPhone’s safe margins.
- Swipe in from the **left edge** to go back. At the first page, this returns to the site picker.
- Prefer a tap? Turn on **Settings → Show menu button** for a small shortcut on the side. VoiceOver and Switch Control users get this shortcut automatically.
- Use the sliders beside each site to customise filters before opening it. Quick access opens YouTube or its Subscriptions page.
- Shorts and Reels filters start enabled. A shared YouTube Short opens in the standard video player. A direct Reel displays a pause screen that links to other parts of the site.
- TikTok’s For You page, X’s Explore and trends, and Reddit’s Popular and All are hidden by default. Turn off any filter to restore that content.
- Ad blocking combines WebKit request rules, sponsored-post detection and YouTube's own Skip button when available. Some ads will still appear. Feed controls depend on website markup and some English labels. They can miss posts or hide the wrong item.
- Settings shows the version and build number, checks for updates on demand, and can copy the source URL. Quiet Feed checks for a newer version on launch and foregrounding, at most hourly after a successful check. Alerts are shown inside the app and repeat at most daily for each available version. Refresh the source in your store to install an update.

The app filters only its own browser. Sites may restrict embedded sign-in and playback. Website sessions stay in the app’s WebKit data store. Clear website data in Settings to sign out across sites. Filter preferences are saved locally. Release checks contact GitHub. The app does not provide analytics or a social account backend.

## Build and release

Open QuietFeed.xcodeproj with Xcode 16 or later, or run `scripts/build.sh` on a Mac with Xcode selected. No signing secrets are needed to produce an unsigned device build.

The GitHub Actions workflow runs WebKit fixtures, checks version ordering, compiles for arm64 iPhone, verifies the bundle and publishes QuietFeed.ipa and source.json as GitHub Release assets. The release source includes the actual IPA size, SHA-256 digest, minimum OS and up to 20 versions. Each successful release advances the patch number above the last release, starting at the minimum version in App.xcconfig. Increase MARKETING_VERSION there to start a new minor or major version. Build numbers follow the Actions run number. The release URLs point to NB6RULES/QuietFeed.

Local checks from the repository root

```sh
python3 tests/release.py
npm install --no-save --ignore-scripts playwright@1.56.1
npx playwright install webkit
node tests/filters.cjs
```

Tests use local sample pages with intercepted requests. They do not verify real accounts or current production layouts.
