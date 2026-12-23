# carplay-lyrics

Time-synced lyrics for CarPlay, shown through an iOS widget and Live Activity.

The app listens to whatever is playing (ShazamKit), looks up synced lyrics
(LRCLIB), and schedules each line so the widget flips on time.

## Status

| Milestone | State |
|---|---|
| M1 — `LyricsCore`: LRC parser, LRCLIB client, sync engine | done, unit-tested |
| M2 — iPhone app with ShazamKit recognition | not started |
| M3 — Widget + Live Activity for CarPlay | not started |

## LyricsCore

Pure Swift package with no dependencies.

```sh
cd LyricsCore
swift test
```

On Windows, a deep checkout path can break linking; pass a short build
directory: `swift test --scratch-path C:/b/lyricscore`.
