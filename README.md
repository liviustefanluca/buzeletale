# BuzeleTale

Can you lip-sync better than everyone else in Romania? One take, no retakes. The front camera scores every word you mouth, live, and you get a vertical video with your rank.

Built at HACKSTAGE (Bucharest, 12–13 Dec 2026).

## v1 prototype (native iOS)

- SwiftUI app, iOS 18+, needs a TrueDepth (Face ID) iPhone.
- ARKit face tracking: 52 blendshapes at 60 fps on the front camera.
- Live per-word scoring: timing, mouth opening vs vocal loudness, mouth shape. Optional performer reference (the google/lipsync idea) replaces the shape model.
- Live overlay: karaoke line, PERFECT/BUN/RATAT pop-ups, combo, score, sync meter, ghost race vs #1.
- One-take rule, local leaderboard per song, 1080×1920 MP4 export with the overlay burned in, share sheet.

## Layout

| Folder | Module |
| --- | --- |
| `BuzeleTale/Core` | Shared models, contracts (`Contracts.swift`), theme |
| `BuzeleTale/Tracking` | ARKit face tracker |
| `BuzeleTale/Scoring` | Lip-sync scorer, vocal loudness analyzer |
| `BuzeleTale/Video` | Frame recorder, overlay exporter |
| `BuzeleTale/Library` | Songs, LRC parser, leaderboard, references, profile |
| `BuzeleTale/Features` | Home, song detail, take flow, results |
| `tools` | Demo song generator |

## Build

Open `BuzeleTale.xcodeproj` in Xcode 26+, pick your iPhone, Run.

## Disclosure (HACKSTAGE Art. 5.2)

Code written during the event with Claude Code (Anthropic) as an AI coding assistant. Uses Apple frameworks only (ARKit, AVFoundation, SwiftUI). The performer-reference scoring idea comes from Google's Apache-2.0 [google/lipsync](https://github.com/google/lipsync); no code from it is included. The splash kiss sound is "mmkiss.ogg" by DeLiteMia on [Freesound](https://freesound.org/s/393932/), CC0 1.0.

## BuzeleTale Studio (artist app)

Separate app for artists and labels: `BuzeleTaleStudio.xcodeproj` (bundle id `com.liviuluca.buzeletale.studio`). Mock data around the real The Motans catalogue, in `BuzeleTaleStudio/Data/MotansCatalog.swift`.

Licensed media from the label goes in `BuzeleTaleStudio/Resources/` and shows up after a rebuild:

- Lyrics: `Lyrics/<song-id>.lrc` (same LRC format as the player app), e.g. `Lyrics/poem.lrc`.
- Covers: `Covers/<release-id>.jpg` or `.png`, e.g. `Covers/mrs.jpg`.

Missing files fall back to section labels and gradient covers. Resources are flattened into the app bundle, so file names must be unique across folders.

### New snippet flow (Piese → + Snippet)

Upload an MP3/M4A/WAV from Files, pick 8 to 60 seconds on the waveform, then a staged "AI" screen. A song the label already delivered (for now Valuri Mari, matched by file name) reuses its alignment and vocal stem from `BuzeleTaleStudio/Resources/Licensed/`, which is git-ignored. For any other song the artist types the lyrics and the words are spread across the range. The web Studio (`tools/timing_editor/index.html`, copied into the app at build time) then opens in a WKWebView. A URL scheme handler serves `/data` and `/audio/*.wav` from the draft, and `/save` comes back through a message handler. Publish adds the snippet to Piese as LIVE for the session. It is a demo, so nothing is uploaded.

The artist's public profile (photo, bio, city, pinned song, any number of links and socials) is edited in Cont and kept on the device. At publish time the artist picks a cover: the release's own, a generated title cover, their photo, or any image from Photos.
