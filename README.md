# Midnight Marble

[![Build unsigned IPA](https://github.com/Kuba9284/midnight-marble/actions/workflows/ios-unsigned-ipa.yml/badge.svg)](https://github.com/Kuba9284/midnight-marble/actions/workflows/ios-unsigned-ipa.yml)

A native iOS kinetic sculpture: a chrome marble rolls down a winding rail through a dark,
pastel-lit studio, striking glossy black instruments exactly on the beat of the music.
It is a SwiftUI + SceneKit app rendered with Metal, tuned for iPhone.

The look is inspired by the reference clip: a top-down drifting camera, a soft pastel wall,
deep black lacquer, chrome and glass, neon pads and bars, bloom, depth of field, and soft
contact shadows.

## Requirements

- Xcode 15 or newer
- iOS 16.0 or newer
- iPhone (optimised for iPhone 13 / A15; runs on any arm64 iPhone)
- No third-party packages, no network access required

## Run it

1. Open `MidnightMarble.xcodeproj` in Xcode.
2. Select the **MidnightMarble** scheme and an iPhone simulator or a connected iPhone.
3. For a physical device, choose your development team under
   **Signing & Capabilities** (the bundle identifier is `com.midnightmarble.app`; change it
   if it clashes with an existing app).
4. Press **Run**.

The app opens on a dark title screen. Tap **RUN THE MACHINE** to play the bundled original
demo track, or **IMPORT YOUR TRACK** to choose an MP3, WAV, M4A, or other audio file from
Files. Imported files are copied into the app sandbox and analysed on device.

## Unsigned IPA from GitHub Actions

`.github/workflows/ios-unsigned-ipa.yml` builds the app on a macOS runner with code signing
disabled and packages the result as an unsigned IPA.

- Runs on every push to `main` and on manual **workflow_dispatch**.
- The IPA is attached to the run as the **MidnightMarble-unsigned-ipa** artifact.
- Because it is unsigned, it must be re-signed before installing on a normal iPhone —
  for example with Sideloadly, AltStore, or Xcode using your own certificate.

An unsigned build cannot be installed as-is on a non-jailbroken device; it is meant for
inspection and for re-signing tools.

## What it does

- Streams an effectively endless vertical course of rails and instruments around the marble,
  creating and removing stations lazily so memory stays flat.
- Schedules every station at the timestamp of a detected note onset. The rail path is
  parameterised by musical time, so the marble reaches the matching instrument on the beat
  while the geometry still reads as a descending, gravity-driven run.
- Animates each family procedurally: marimba pad flex, drum skin and ripple, piano key,
  horn bell sway, spinning disc, bowed strings, hopping ceramic frog, and a swaying gong.
- Reacts with neon flashes, impact rings, camera shake, subtle haptics, palette crossfades,
  and a camera that drifts, follows, and gently re-frames the marble.
- Uses a generated studio environment map, PBR materials, micro-normal detail, HDR bloom,
  depth of field, SSAO, vignette, and soft directional shadows.
- Adapts render scale when frame time rises, and reduces antialiasing in Low Power Mode.

## Beat sync

Playback is driven by one clock:

```swift
let visualTime = player.currentTime - audioOutputLatency
```

Everything visible (marble position, station animation, lighting, camera, mood) is a pure
function of `visualTime`, not of `SCNAction`. That makes pause, scrub, restart, and seeking
deterministic. The audio output latency is subtracted so the picture lands with the sound
rather than slightly ahead of it.

The bundled demo has a curated score (`demo_score.json`) with 51 events — about one hit a
second, so the marble gets real airtime between shelves. Imported tracks are analysed
offline with Accelerate:

1. Decode to 11.025 kHz mono float samples with `AVAudioConverter`.
2. STFT with a 1024-point Hann window and 256-sample hop.
3. Spectral-flux onset detection with a median adaptive threshold, a minimum spacing, a
   ~1 hit/second readability cap, and a fixed FFT-window timing compensation so hits land
   on the beat instead of slightly ahead of it.
4. Peak strength, spectral centroid, low/high band ratio, and strongest frequency are used
   to classify each hit into one of eight instrument families and to estimate pitch.
5. Events are quantised to a consonant seven-note scale and laid out on the course.

## The run

The course is a constant-speed 3D serpentine rather than a flat track. Stations sit at
`speed × beat gap` along the path (4.6 units/s), so the marble never slows down and two
instruments can never occupy the same spot. The serpentine crosses a near lane and a far
lane, and every turn is also a real drop to the next level — the recurring free fall.

Between stations the marble is in free flight, bouncing off each instrument. On impact the
instrument recoils into the wall and springs back with an overshoot. Rails are limited to
the opening ramp and a single curved chrome bumper on the outside of each turn; there is no
continuous track through the run.

## Project structure

```
MidnightMarble/
├── MidnightMarble.xcodeproj/
│   ├── project.pbxproj
│   └── xcshareddata/xcschemes/MidnightMarble.xcscheme
├── MidnightMarble/
│   ├── App/
│   │   ├── MidnightMarbleApp.swift
│   │   └── Info.plist
│   ├── Audio/
│   │   └── AudioAnalyzer.swift
│   ├── Model/
│   │   ├── Score.swift
│   │   └── CourseBuilder.swift
│   ├── Scene/
│   │   ├── MarbleEngine.swift
│   │   ├── Materials.swift
│   │   ├── RailBuilder.swift
│   │   └── InstrumentFactory.swift
│   ├── UI/
│   │   ├── ContentView.swift
│   │   ├── IntroOverlay.swift
│   │   └── SceneContainer.swift
│   ├── Resources/
│   │   ├── demo.m4a
│   │   └── demo_score.json
│   └── Assets.xcassets/
├── .github/
│   └── workflows/
│       └── ios-unsigned-ipa.yml
└── README.md
```

### Main components

- **MarbleEngine** owns the scene, camera, lights, ball, playback clock, event dispatch,
  station streaming, mood transitions, haptics, and adaptive quality.
- **CourseBuilder** converts the score into a snake-like descending rail path and one station
  per event, with smooth Hermite sampling in musical time.
- **InstrumentFactory** builds the eight instrument families and their damped-spring hit
  animations.
- **RailBuilder** generates tube rails, ties, wall supports, glowing studs, and per-station
  connectors with a custom mesh builder.
- **Materials** generates the studio environment and micro-normal textures and the PBR
  material library.
- **AudioAnalyzer** performs on-device onset detection and instrument classification.
- **ContentView / IntroOverlay / SceneContainer** provide the glassy control bar, title
  screen, analysis overlay, scrubber, and the SceneKit host view.

## Notes

- The rails are deliberately silent. They only guide the marble; all sound comes from the
  music file.
- The demo audio was generated offline and is original to this project.
- The project is hand-written (no XcodeGen). If you move files, update
  `project.pbxproj` or re-add them in Xcode.
- The app is portrait-only and hides the status bar for a full-screen cinematic frame.
- On-device analysis covers the first six minutes of a track. Longer files keep playing,
  but the machine only choreographs the analysed section.

## Build status

The Xcode project now builds successfully on GitHub Actions: Xcode 16.4 against the
iOS 18.5 SDK, arm64 device configuration, with code signing disabled. The workflow
packages the result as an unsigned IPA, and the `MidnightMarble` target links with no
compiler errors.

What has **not** happened yet is a runtime pass: the app has not been launched on a
physical iPhone or in a Simulator. Camera framing, material balance, performance on
A15, and the feel of the beat sync still need real-device tuning. To run on hardware,
set your development team under **Signing & Capabilities**; the bundle identifier is
`com.midnightmarble.app` and can be changed.
