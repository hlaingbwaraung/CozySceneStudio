# CozyScene Studio v1.3.2 (macOS Video Maker)

A native **macOS SwiftUI + CoreImage + AVFoundation** video maker specifically calibrated to animate and edit every detail of `Cozy_Rainy_Night_Study_Room.png` (and any custom room artwork).

## Scene-Specific Editable Details
- **Per-Item Room Color & Text Editing** — Click any item right on the live canvas or in the **Room Items** inspector to recolor **Bed & Pillow**, **Teddy Bear**, **Girl's Sweater**, **Study Chair**, **Curtains**, **Wall Paint**, **Desk Wood**, and **Pink Mug** using pixel-exact masks that preserve shading, folds, and gingham checks. Add custom printed text & colors on the **Pink Mug**, custom scrolling text & colors on the **Laptop Screen**, custom **Wall Poster** lines/background/ink colors, and custom colors for every light, particle, overlay, and subtitle.
- **Pixel-Exact Window Rain & Storm (Zero Rain in Room)** — Rendered into an offscreen buffer clipped strictly to a pixel-exact `mask_window_glass.png` so zero rain drops or streaks ever leak onto the potted plant, colored pencils, bunny lamp, desk lamp, laptop bezel, curtains, or desk. Customize rain color, night sky tint, intensity, speed, wind tilt, glass droplets, mist, and lightning flashes.
- **Lamps & Warm Glow** — Desk lamp brightness, custom RGB color or warmth slider, organic flicker, plus custom-colored pulsing glow for the bunny nightlight.
- **Distant Apartment Windows** — Independent custom-colored apartment windows outside in the rain gently flickering and turning on/off strictly inside the window glass mask.
- **Pink Bunny Mug Text & Steam** — Custom mug text & ink color plus custom-colored curling vapor wisps rising naturally from the mug rim.
- **Laptop Screen** — Animated scrolling syntax-colored code or your own custom multi-line text, custom screen background & text color, blinking cursor, and matching screen spill on the desk.
- **Editable Wall Poster** — Replace *"Dream Big / Study Hard / Achieve More ♡"* directly on the wall with custom poster background & ink colors in matching perspective.
- **Floating Dust Motes & Bokeh** — Custom-colored warm illuminated dust particles drifting in the desk lamp light.
- **Camera Motion & Color Grade** — Breathing zoom, seamless looping Ken Burns drift, 5 mood presets, soft bloom, vignette, film grain, and lo-fi scanlines.
- **Study Video Overlay** — Optional Lo-Fi title & live Pomodoro countdown timer badge with customizable text & accent colors positioned cleanly clear of both the wall poster and subtitles.
- **Synced Voice Narration & Timed Subtitles** — Edit timed subtitle cues with custom text, highlight, and backdrop colors, import/export `.srt` files, auto-generate macOS spoken voice narration aligned to exact spoken durations (with automatic silence trimming & ambience auto-ducking), or import your own MP3/M4A/WAV voiceover locked to the master timeline with live waveform preview.
- **Procedural Audio Ambience** — Built-in `AVAudioEngine` stereo rain on glass, lightning-synced rolling thunder, vinyl crackle, and warm lo-fi pad—locked 1:1 to play/pause, scrubbing, and timeline track mute/trim, and muxed directly into exported videos.
- **Native Video Export & Built-In Auto-Updater** — Export 720p / 1080p / 4K at 24/30/60 fps to `.mp4` (H.264) or `.mov` (HEVC) with interleaved AAC stereo audio, burned-in synced subtitles, and optional `.srt` via `AVAssetWriter`, plus a built-in one-click **Update** button in the bottom-left bar (`⌘U`) that checks GitHub, builds the latest release, installs to `/Applications`, and relaunches automatically.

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
