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
