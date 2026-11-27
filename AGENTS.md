# PitchLab project guidance

PitchLab is separate from VisuSig. Keep macOS 15+ and iPadOS 18+ working, with
portable analysis code suitable for future visionOS use. Read README.md for
implemented behavior, timing conventions, and limits.

- Keep SwiftUI and application state in App; audio/model/statistics/MIDI logic
  belongs in PitchLabCore. Do not introduce Python or runtime network services.
- Preserve the pinned model and third-party license/attribution information.
- Statistics must describe the same notes that are exported. Import the shared
  tempo/meter map for stem sets; the 120 BPM fallback is a time encoding, not a
  detected tempo. Do not imply otherwise in UI.
- Stem imports preserve source files and leading silence. Decode stems lazily,
  batch serially, and keep results attached to stable track IDs. Percussion is
  skipped by default. Instrument assignment controls the MIDI program, not ML.
- Combined export uses a conductor track plus distinct pitched channels, skips
  channel 10, and excludes dummy/source notes from the timing file.
- Keep long processing off the main actor and support cancellation between
  inference windows. Avoid unbounded parallel model instances on iPad.
- Waveform overview must preserve min/max peaks; distinguish analysis mono
  audio from original recording playback.
- MIDI plotting and pitch-bend export remain deferred; discuss scope before
  implementing either.
- Run swift test for core changes and macOS/iPad builds for shared UI changes.
  Distinguish compilation, simulator execution, and physical-device verification.
- The Xcode project is included. Tools/generate-project.rb can regenerate it
  using the installed xcodeproj gem; keep generator and project consistent.
- Do not commit, push, or publish without user instruction.
