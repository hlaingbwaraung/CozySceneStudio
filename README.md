# CozyScene Studio (macOS Video Maker)

A native **macOS SwiftUI + CoreImage + AVFoundation** video maker specifically calibrated to animate and edit every detail of `Cozy_Rainy_Night_Study_Room.png` (and any custom room artwork).

## Scene-Specific Editable Details
- **Window Rain & Storm** — Masked strictly behind the window frames, curtains, desk lamp, bunny lamp, plant pot, and laptop bezel. Control rain intensity, fall speed, wind tilt, sliding glass droplets, condensation mist, and sheet lightning flashes.
- **Lamps & Warm Glow** — Desk lamp brightness, color warmth, organic flicker, plus pulsing glow for the bunny nightlight.
- **Distant Apartment Windows** — Independent warm amber windows outside in the rain gently flickering and turning on/off.
- **Pink Bunny Mug Steam** — Soft curling vapor wisps rising naturally from the mug rim.
- **Laptop Screen** — Animated scrolling syntax-colored code lines, blinking cursor, and cool screen spill on the desk.
- **Editable Wall Poster** — Replace *"Dream Big / Study Hard / Achieve More ♡"* directly on the wall in matching lighting.
- **Floating Dust Motes & Bokeh** — Warm illuminated dust particles drifting in the desk lamp light.
- **Camera Motion & Color Grade** — Breathing zoom, seamless looping Ken Burns drift, 5 mood presets, soft bloom, vignette, film grain, and lo-fi scanlines.
- **Study Video Overlay** — Optional Lo-Fi title & live Pomodoro countdown timer badge.
- **Synced Voice Narration & Timed Subtitles** — Edit timed subtitle cues, import/export `.srt` files, auto-generate macOS spoken voice narration aligned to exact spoken durations (with automatic silence trimming & ambience auto-ducking), or import your own MP3/M4A/WAV voiceover locked to the master timeline with live waveform preview.
- **Procedural Audio Ambience** — Built-in `AVAudioEngine` stereo rain on glass, lightning-synced rolling thunder, vinyl crackle, and warm lo-fi pad—locked 1:1 to play/pause, scrubbing, and timeline track mute/trim, and muxed directly into exported videos.
- **Native Video Export** — Export 720p / 1080p / 4K at 24/30/60 fps to `.mp4` (H.264) or `.mov` (HEVC) with interleaved AAC stereo audio, burned-in synced subtitles, and optional matching `.srt` file via `AVAssetWriter`.

## Build & Install on macOS (macOS 14+ Sonoma / Sequoia)

### Option 1: One-Step Install to `/Applications` (Recommended)
```bash
cd CozySceneStudio
./install_mac.sh
```
This compiles the native SwiftUI app, generates `AppIcon.icns`, installs **CozyScene Studio.app** into `/Applications`, and launches it automatically.

### Option 2: Build Local `.app` Only
```bash
cd CozySceneStudio
./build_app.sh
open CozySceneStudio.app
```

### Option 3: Open in Xcode
```bash
open Package.swift
```
Then select the **CozySceneStudio** scheme and press `⌘R`.
