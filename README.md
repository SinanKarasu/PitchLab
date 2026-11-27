# PitchLab

[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)

[User guide](Docs/USER_GUIDE.md) · [License audit](Docs/LICENSE_AUDIT.md) · [Third-party notices](THIRD_PARTY_NOTICES.md)

A standalone SwiftUI workbench for opening audio, inspecting its waveform,
transcribing notes with Spotify Basic Pitch, and inspecting/exporting the MIDI.
Separate from VisuSig; no changes to its project or dependencies.

## Run

Open **PitchLab.xcodeproj**, choose the **PitchLab** scheme, then My Mac or an
iPad destination. Requires Xcode, macOS 15+ or iPadOS 18+. Select your development
team in Signing & Capabilities when running on a physical iPad. No personal
signing team is required for unsigned compile checks.
All four iPad orientations are supported. No Python, model download, account,
server, or internet connection is needed at runtime.

1. Use **Open Audio…** for one recording, or **Open Stem Folder…** for a
   folder exported from Logic. Supported audio: WAV, AIFF, CAF, M4A, MP3, AAC,
   FLAC; up to ten minutes per file and 64 stems in a folder.
2. For a stem set, select a named track to inspect its waveform, play/scrub the
   original audio, or change its instrument assignment. Audio is decoded lazily,
   one selected track at a time; results remain attached to each stem.
3. Use **Convert to MIDI** for the selected pitched stem or **Convert Pitched
   Stems** for a sequential batch. Percussion is recognized from filenames and
   skipped by default. Assignment can be changed explicitly. Completed results
   survive cancellation of the remaining batch.
4. Inspect note count, pitch range/frequency, velocity, duration, note density,
   simultaneous-note count, and active-time coverage. The note list shows the
   first 100 notes; statistics and export use all notes.
5. **Export Selected MIDI…** exports one stem with shared timing, while
   **Export All MIDI…** defaults to one combined file with a separate named
   track per pitched stem, ready for editing in Logic. Its menu also offers
   **Separate MIDI Files…**. All pitched stems must be converted first, so
   “All” never silently leaves out an unconverted stem. Percussion is excluded.
   Single-file mode retains its existing MIDI export.

## Stem folders and Logic timing

Export all audio stems from the same Logic start position and time range,
retaining leading silence. PitchLab places every file at time zero; equal file
lengths do not prove correct musical alignment. Files directly inside the
selected folder are imported; subdirectories and symbolic links are skipped.
Imports are atomic: an invalid supported audio file or tempo map rejects the
new set, preserving the previous set and all source files.

Put `TempoMap.mid` beside the audio. PitchLab prefers that name (also accepting
spaces, hyphens, or underscores); otherwise a single MIDI file is used as the
map. Multiple ambiguous candidates require a clearly named TempoMap file.
The reader accepts format 0/1 SMF with PPQ timing; SMPTE divisions and format 2
are rejected. Tempo and time-signature events are imported; dummy notes, other
MIDI performance data, key signatures, markers, and SMPTE offsets are ignored.
If the map contains no initial tempo/meter, MIDI defaults of 120 BPM and 4/4
apply. No map uses the same defaults; neither is an audio tempo estimate.

The playhead shows bars/beats starting at bar 1. Detected note times remain in
seconds; MIDI export integrates the tempo changes to place each onset/release
on the appropriate tick. The final tempo continues after the map's end. Length
differences are reported but do not trim, shift, or stretch any stem.

For separate-file export, choose a destination folder. PitchLab creates a new
`PitchLab MIDI` subfolder (adding a number if needed), with one numbered MIDI
file per pitched stem. Every file includes the same tempo/meter map and common
song duration. Existing folders/files are not overwritten. Empty transcriptions
still export as named tracks/files, rather than disappearing from the set.

Stem exports use format 1: a conductor track plus one named track per instrument,
960 PPQ, and distinct MIDI channels (skipping channel 10). Up to 15 pitched
stems can be exported together. General MIDI program assignments are editable;
they select a playback sound and do not influence the model or identify an
instrument automatically. Preview currently plays only the selected original
stem; there is no combined stem mixer or MIDI synthesis yet.

The waveform is the **22.05 kHz mono analysis signal**, not a full-bandwidth
multichannel oscilloscope. Playback uses the original recording. Imported audio
is copied to a private application cache, so subsequent playback/conversion does
not depend on continued access to a selected iCloud/external URL. The previous
cached import is removed when replaced. This baseline does not save sessions.

## Transcription and MIDI semantics

- Spotify Basic Pitch is an automatic polyphonic music transcription model, not
  an exact score extractor. It generally works best on an isolated pitched
  instrument. Dense mixes, drums, singing, or codec artifacts can produce errors.
- Source audio is decoded/resampled with AVFoundation to mono 22,050 Hz. Serial
  Core ML inference uses the bundled Spotify model and its overlapping windows.
  Note decoding comes from the Swift port attributed below. A ten-minute limit
  bounds the dense model output's memory use on iPad.
- Threshold and minimum-note-length controls apply to the next conversion.
  Results retain the settings that produced them. Exact digital silence is
  explicitly returned as zero notes, avoiding runtime-dependent model artifacts.
- MIDI export currently includes **notes and estimated velocities**. Pitch-bend
  export, instrument identification, beat/tempo estimation, and MIDI plotting
  are deferred. The model's contour output is not exposed as MIDI pitch bends.
- Single-audio mode exports SMF format 0, one track/channel, 960 PPQ, fixed
  120 BPM. Stem mode exports format 1 with the imported tempo map, or 120 BPM
  when absent. The fallback **is not a detected musical tempo**.
- Overlapping detections of the same pitch are merged so a note-off cannot cut
  off another voice of that pitch on the shared MIDI channel. Statistics describe
  these exact exported notes (apart from sub-millisecond tick quantization).
- Scientific pitch names use C4 = MIDI 60. Peak polyphony processes note releases
  before new onsets at the same time. Active coverage is the union of note spans;
  density is notes per minute of the complete audio, including silence.

## Structure

- `App/`: shared macOS/iPadOS UI and platform file/playback presentation.
- `Sources/PitchLabCore/`: streaming audio decode, model orchestration, note model,
  statistics, and SMF writer; suitable for reuse in a future visionOS app.
- `Vendor/BasicPitch/`: a pinned, minimal subset of a Swift Basic Pitch port and
  Spotify's original Core ML model. No Demucs/MLX/CLI dependencies are pulled in.
- `Tests/PitchLabCoreTests/`: generated-signal inference, decode/resampling,
  silence/short-input checks, statistics, waveform bins, and Apple MIDI-parser
  round-trip checks.
- `Tools/generate-project.rb`: optional project regeneration with Ruby's
  `xcodeproj` gem. The generated project is included; the gem is not needed to run.

## Checks

```sh
swift test
xcodebuild -project PitchLab.xcodeproj -scheme PitchLab \
  -destination 'platform=macOS' build CODE_SIGNING_ALLOWED=NO
xcodebuild -project PitchLab.xcodeproj -scheme PitchLab \
  -destination 'generic/platform=iOS Simulator' build CODE_SIGNING_ALLOWED=NO
```

For simulator runtime checks, use `xcodebuild test` with a particular booted iPad
simulator destination. The shared scheme includes PitchLabTests. Successful
builds and synthetic-signal checks do not establish transcription accuracy for
an arbitrary recording, audible playback quality, or physical iPad behavior.

## Verification on November 27, 2026

The supplied Logic folder imported with 11 aligned-length stems and 84 tempo
events in 3/4. On the signed, sandboxed Mac app, five pitched stems were converted
and exported as five instrument tracks plus a conductor track. An independent
SMF check confirmed all 84 tempo events unchanged, 3,777 detected notes across
the five tracks, distinct channels/programs, and no extra source dummy note.
These counts confirm pipeline operation, not musical transcription accuracy.

Core tests cover variable-tempo second/beat conversion, Apple MIDI-parser timing
round trips, malformed maps, export channel limits, import rollback, and stem
classification. The reference Logic-file regression is opt-in:

```sh
PITCHLAB_LOGIC_FIXTURE="/path/to/your/TempoMap.mid" swift test
```

The other tests are self-contained and generate their own audio. The iPad
simulator runs those tests; physical iPad stem-folder behavior remains to be
checked. Cached imports and results are not a saved session format.

## Upstream sources

See [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) for exact revisions,
licenses, local adaptations, and the model weight checksum.

## License

Copyright (c) 2026 Sinan Karasu. PitchLab's original code and documentation are
licensed under [MIT](LICENSE). The vendored Basic Pitch model and Swift-port
materials retain their upstream Apache 2.0/MIT terms and notices; see
[THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).

No song recordings or exported transcriptions are included in this repository.
PitchLab is an independent project and is not affiliated with or endorsed by Spotify.
