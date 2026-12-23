# carplay-lyrics

Time-synced lyrics for CarPlay, shown through an iOS widget and Live Activity.

The app listens to whatever is playing (ShazamKit), looks up synced lyrics
(LRCLIB), and schedules each line so the widget flips on time.

## Status

| Milestone | State |
|---|---|
| M1 — `LyricsCore`: LRC parser, LRCLIB client, sync engine | done, unit-tested |
| M2 — iPhone app with ShazamKit recognition | builds for Simulator; not yet tried on a device |
| M3 — Widget + Live Activity for CarPlay | not started |

## LyricsCore

Pure Swift package with no dependencies.

```sh
cd LyricsCore
swift test
```

On Windows, a deep checkout path can break linking; pass a short build
directory: `swift test --scratch-path C:/b/lyricscore`.

## iPhone app

The Xcode project is generated from `project.yml` with
[XcodeGen](https://github.com/yonaskolb/XcodeGen) and is not checked in.

```sh
brew install xcodegen
xcodegen generate
open CarLyrics.xcodeproj
```

The app has three recognition sources, picked at the top of the screen:

- **示範** — pretends a known song is playing. Use it in the Simulator, which
  has no music to listen to.
- **聽歌辨識** — our own microphone tap feeding ShazamKit, with the audio
  session set up to leave other apps' music playing.
- **聽歌辨識 B** — ShazamKit's managed session, kept for comparison on a device.

The "診斷紀錄" section at the bottom shows what the app is doing, since a
sideloaded build has no console.

### Installing on an iPhone without a Mac

Every CI run builds an unsigned `CarLyrics-unsigned.ipa` and attaches it to
the run as the `CarLyrics-unsigned-ipa` artifact (Actions → the run →
Artifacts; GitHub wraps it in a zip). Sign and install it with a sideloading
tool and your own Apple ID. With a free Apple ID the app must be re-signed
every 7 days. Requires iOS 26 or later.
