# Quiet Feed

YouTube without the Shorts, Instagram without the Reels. Quiet Feed opens YouTube, Instagram, Facebook, TikTok, X and Reddit in one app for Android and iPhone, with a switch for each part you want gone.

**[Website](https://nb6rules.github.io/QuietFeed/)** · [Latest release](https://github.com/NB6RULES/QuietFeed/releases/latest)

## Install

**Android 8 or newer.** Download QuietFeed.apk from the latest release and open it. New versions show an Update button inside the app, which downloads, checks and installs them.

**iPhone, iOS 16 or newer.** Add this source in AltStore Classic or SideStore:

```text
https://github.com/NB6RULES/QuietFeed/releases/latest/download/source.json
```

The unsigned [QuietFeed.ipa](https://github.com/NB6RULES/QuietFeed/releases/latest/download/QuietFeed.ipa) also works with other signing tools. iOS does not let a sideloaded app replace itself, so Update hands the new version to your store.

## Using the app

- Home shows the app you open most in a banner. Each open counts for half as much after a week.
- Inside an app, one menu holds your other apps and the current app's filters. On iPhone, swipe in from the **right edge**, or turn on **Settings → Show menu button**. On Android, tap or pull the sleepy face at the edge.
- Go back with a swipe from the left edge on iPhone, or the system back gesture on Android. Pull down to refresh. Tap the current app's icon in the menu to return to its first page.
- Videos and songs keep playing with the screen off. On Android, leaving Quiet Feed during a YouTube video opens picture in picture, with play and pause on the lock screen. On iPhone, iOS only lets an app's web video float by itself when it's fullscreen, so tap the picture in picture button on the video first, or use YouTube's fullscreen button.
- YouTube Music is included, with ads blocked and Samples hidden. Songs keep playing while you browse other apps in Quiet Feed. On iPhone, **Direct taps** activates Music controls on finger lift. Swipe in from the right edge to turn it off and use the site’s touch handling. The same menu offers **Try a fresh Music session**. This opens Music signed out without clearing your saved account. Choose **Return to saved session** from the same menu to switch back.
- On a YouTube video, press and hold for 2× speed, or use the speed button for any speed from 0.25× to 2.5×.
- Go back from a YouTube video and it keeps playing in a small window, over any page in Quiet Feed. It stops when you leave the app.
- Shorts, Reels, TikTok's For You, X's Explore and Reddit's Popular are hidden by default. A shared Short opens in the normal player.
- **Block "Open app"** hides buttons and pop-ups that push the official app, and stops links from jumping to it. It matches English labels.

Filters depend on each site's markup, so they can miss something or hide the wrong item. Some ads still appear. Sites may refuse sign-in inside an app, and Google often does on Android. Sessions and filter choices stay on the phone. The app sends no analytics. Once a month it asks Google's icon service for the six site icons, without cookies. With **Skip sponsor segments** on, each YouTube video you open is looked up on [SponsorBlock](https://sponsor.ajay.app). Only the first 4 characters of a hash of the video's ID are sent, which match many videos.

## Offline downloads (experimental)

Open a YouTube video or a song in YouTube Music and choose **Offline downloads** in the Quiet Feed menu. The down arrow on the YouTube player opens the same screen. On iPhone you can also paste a YouTube share link in Offline, including from Home. Check the title or video ID, then tap **Download video** or **Download audio**. Only download media you own or have permission to save.

The transfer starts without playing through the item. Keep Quiet Feed open until it finishes. You can browse inside the app, cancel the transfer or check its status from Home. Tap **Offline** (the down arrow on iPhone) on Home to play a saved item without a connection. On iPhone, downloaded videos open full screen. Tap the picture to show the controls and close the player. To delete one, tap Remove on Android or swipe left on iPhone. Clearing website data leaves downloads intact. Uninstalling the app removes them.

The phone contacts YouTube directly using the video ID. These requests are visible to YouTube. Downloads use [YouTubeKit](https://github.com/alexeichhorn/YouTubeKit) locally on iPhone and [youtubedl-android](https://github.com/yausername/youtubedl-android) with bundled yt-dlp on Android. No separate app, Premium account or download server is required. The downloader doesn't copy your web session. It needs a public, downloadable MP4 with sound or an M4A audio track. On iPhone, Quiet Feed can also combine separate compatible MP4 and M4A tracks. Live, protected and sign-in-only videos can fail. Availability can change when YouTube changes its site.

Before distributing an Android build, review the GPLv3 terms for youtubedl-android, including licensing and corresponding source obligations. The dependency also bundles native tools for multiple CPU architectures and increases APK size.

## How many people use it

Each phone checks GitHub for updates once a day by downloading a small file from the latest release. GitHub counts downloads, so the daily total is roughly how many phones opened the app. It holds no names, locations or device details. `.github/workflows/stats.yml` saves the running totals to the `stats` branch just after midnight UTC, and the [stats page](https://nb6rules.github.io/QuietFeed/stats.html) draws them. "Check for updates" in Settings reads a different file, so it isn't counted.

## How it fits together

| Path | What it is |
| --- | --- |
| `App/` | iPhone app, plus the site list, filters and ad rules that both apps share |
| `android/` | Android app |
| `docs/` | Website, served by GitHub Pages from `main` and `/docs` |
| `design/` | Icon source. `python3 design/render.py` redraws every size |

## Build and release

iPhone: `scripts/build.sh` on a Mac with Xcode 16 or later. Android: `gradle -p android assembleDebug` with Gradle 8.11, JDK 17 and the Android SDK.

Every push to `main` outside `docs/` tests, builds and publishes both apps as one release. Pull requests do the same without publishing, and attach screenshots from a simulator and an emulator. Raise `MARKETING_VERSION` in `App.xcconfig` to start a new minor or major version.

### Android signing

Android only installs an update signed with the same key as the installed app. Add two repository secrets under **Settings → Secrets and variables → Actions**: `ANDROID_KEYSTORE_BASE64` (the keystore file, base64 encoded, key alias `quietfeed`) and `ANDROID_KEY_PASSWORD`. Without them a release contains only the iPhone app. Keep a backup. If the key is lost, everyone has to uninstall and reinstall.

### Local checks

```sh
python3 tests/release.py
npm install --no-save --ignore-scripts playwright@1.56.1
npx playwright install webkit
node tests/filters.cjs
```

After building the Android debug APK, run `python3 tests/offline.py` with FFmpeg and Python 3.11+ installed. It runs the packaged yt-dlp on the host against local MP4 and M4A fixtures, then compares the saved bytes.

These use sample pages, not real accounts or live layouts.
