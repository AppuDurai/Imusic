# Imusic

An offline iPhone music player built for a **pitch-black + KTM orange** look. Plays m4a/AAC, ALAC, FLAC, MP3 and WAV natively through `AVAudioEngine`. No crossfade.

## Features

- Files-app import (including the **On My iPhone → VLC** folder), copy or link-in-place mode
- Browse Songs / Albums / Artists / Genres / Folders / Playlists, search
- 10-band EQ (31 Hz – 16 kHz) with preamp, eight built-in presets and custom presets
- Six-page DSP panel with a **DSP Bypass** (Direct) toggle; dials drag to set, double-tap to bypass/restore the last value and long-press (0.6 s) to reset to neutral. Active dials, switches and readouts use an orange glow
- ReplayGain from FLAC tags, with an EBU-R128-style scanner as fallback
- Output panel: connected wired/Bluetooth/AirPlay device, port type, output sample rate, source bitrate, estimated PCM bitrate, hi-res badge
- Synchronised `.lrc` lyrics, home-screen widget, sleep timer
- Background playback, lock screen and Control Center controls
- Theme: `#000000` background, `#FFFFFF` text, `#FF6600` active, same orange at 40% for inactive; buttons, sliders and dials follow the same palette with an orange glow when active
- Bundled OFL fonts: Inter (UI), Barlow Condensed (labels), JetBrains Mono (numeric readouts); CI downloads them into `Imusic/Resources/Fonts` before generating the Xcode project

## Build (no Mac needed)

1. Push this folder to a GitHub repository.
2. The workflow in `.github/workflows/build.yml` runs on a free macOS runner:
   - fetches the bundled fonts (Inter, JetBrains Mono, Barlow Condensed)
   - installs XcodeGen
   - generates `Imusic.xcodeproj` from `project.yml`
   - resolves GRDB.swift (pinned to 6.29.3)
   - compiles the app and tests
   - archives an **unsigned** device build and uploads `Imusic-unsigned.ipa`
3. Download the artifact from the Actions run. You can also trigger it manually with **Run workflow**.

You can regenerate the project locally with `brew install xcodegen && xcodegen generate` if you ever open it in Xcode.

## Install on iPhone (TrollStore, iOS 16.6.1)

This is a one-time setup, then no Apple ID, no computer and no weekly re-signing:

1. In Safari, open **jailbreaks.app** and install **TrollInstallerX**.
2. Go to **Settings → Privacy & Security → Developer Mode** and turn it on; restart if asked.
3. Open TrollInstallerX and tap **Install TrollStore**. When it asks for a persistence helper, choose an app you care about least (for example **Tips**).
4. Open TrollStore to confirm it is installed.
5. Download `Imusic-unsigned.ipa` in Safari (it lands in Files).
6. Share the IPA → **Open in TrollStore** → **Install**.

Do **not** update iOS past 16.6.1 — TrollStore relies on a CoreTrust vulnerability that Apple may patch. If the jailbreaks.app certificate is temporarily revoked before step 1, wait for it to be re-signed; once TrollStore is installed, your apps are permanent.

## Importing from VLC

iOS sandboxing means Imusic cannot read VLC's private container directly, but VLC's folder is exposed in the Files app:

- **Settings → Import mode → Copy** (default): pick **On My iPhone → VLC** in the import dialog, select the folder, and Imusic copies and indexes the files.
- **Import mode → Link in place**: no duplicate files; Imusic keeps security-scoped bookmarks. If VLC updates or files move, re-link the affected track from the library.
- Imusic's own folder appears in **Files → On My iPhone → Imusic**. Moving music there and tapping **Scan Imusic folder** indexes it without the picker.
- Sharing a single file from VLC → Imusic also imports it (the app registers as an audio document receiver).

## Honest limitations

- iOS does not expose a live DAC throughput meter or the Bluetooth codec (SBC/AAC/aptX). The "PCM to output" figure is an estimate: `sample rate × 16-bit × channels`.
- High-resolution FLAC is decoded correctly (24-bit/96 kHz etc. shown in the UI), but iOS resamples to the device output rate — this is not bit-perfect output.
- The widget extension uses an App Group entitlement. TrollStore normally preserves entitlements; if your install rejects it, the app still works without the widget.
- This repository was authored on Linux; iOS compilation and device testing happen in GitHub Actions and on your iPhone. Expect a small fix pass after the first on-device run.

## Layout

```
Imusic/App        Theme, app entry
Imusic/Library    SQLite store, importer, metadata, FLAC parser, lyrics, ReplayGain
Imusic/Audio      Engine, EQ, playback controller, route monitor, sleep timer
Imusic/UI         Library, player, DSP pages, settings, output panel, lyrics
Imusic/Widgets    WidgetKit extension
ImusicTests       Parser and DSP unit tests
```
