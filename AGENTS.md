# AGENTS.md

BuzeleTale is a hackathon project (HACKSTAGE, Bucharest, 12–13 Dec 2026). It ends in a live presentation and an on-stage demo on a real iPhone. Judges see it for a few minutes. Build for that moment.

## Optimize for wow factor

- Every screen the audience sees should look finished and feel alive: motion, glow, haptics, sound. A static or placeholder-looking screen is a bug.
- Prefer one bold, polished moment over three half-done features.
- Make transitions part of the show: springs, zooms, blur, particle bursts. Cheap motion that reads well from the back of a room beats subtle detail.
- Pair big visual beats with a haptic and, where it fits, a sound.
- Mocks are fine wherever the audience cannot tell (auth, network, accounts). Fake it convincingly: realistic loading, success states, real-looking copy.

## Never break the demo path

- The main path (launch, splash, social sign-in with TikTok, Google or Meta, @handle pick on first run, pick a song, take, results, share) must always work from a clean install. Test it after every change.
- No flow may dead-end or need a reinstall to replay. Keep replay hooks such as sign-out on the Home handle chip.
- Mock flows never fail on stage. Validate only what is obviously empty, and always let the presenter continue.
- Anything unfinished is hidden, not shown half-working.

## House style

- UI copy is Romanian.
- Use `Theme` (`BuzeleTale/Core/Theme.swift`): black stage, neon pink `#FF2D6F`, lime, cyan, heavy rounded type.
- Respect Reduce Motion with a shorter, calmer variant, but design the full-motion version first.
- Apple frameworks only (SwiftUI, ARKit, AVFoundation, Core Haptics). No licensed audio or art: generate it (see `tools/`) or use CC0 assets, kept in `tools/assets/` with their source noted in the script that uses them.
