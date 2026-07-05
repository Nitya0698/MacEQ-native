# MacEQ (native)

Native system-wide **parametric EQ** for macOS. No BlackHole, no Python, no virtual audio driver.

Uses the Core Audio **process tap** API (macOS 14.2+) to capture all system audio, mutes the original output, runs it through Apple's `AVAudioUnitEQ`, and plays the EQ'd result to your default output device.

```
All apps → Core Audio process tap (original muted) → AVAudioUnitEQ → default output
```

## Requirements

- macOS 14.2 or later (Sonoma)
- Xcode command line tools (`xcode-select --install`)

## Build & run

```bash
cd MacEQ-native
swift run
```

First launch: macOS will ask for **System Audio Recording / Microphone** permission — grant it (this is the tap permission; the mic is never used). If the prompt is granted to your terminal app, subsequent runs just work.

Keep your normal output device selected in System Settings — no routing changes needed.

## Features

- Up to 16 bands: Peaking, Low/High Shelf, Low/High Pass
- Per-band frequency (log scale), gain (±24 dB), Q (0.1–10), enable toggle
- Live frequency-response curve
- Master output gain, bypass toggle
- Config auto-saves to `~/Library/Application Support/MacEQ/config.json`

## Notes

- Quit the app (or hit Stop) to restore normal unprocessed audio — the tap's mute is released automatically.
- The DSP is Apple's own EQ unit running in the CoreAudio render thread — no glitching from interpreted code.
- If you get a permission error on start: System Settings → Privacy & Security → Microphone (or Screen & System Audio Recording on 15+) → enable your terminal.
