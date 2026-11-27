# PitchLab user guide

PitchLab turns recordings into editable MIDI notes using Spotify Basic Pitch.
It runs on macOS and iPadOS, processes audio locally, and can work with either
one recording or a folder of aligned stems exported from Logic Pro.

## Install and open

This repository contains source code, not a prebuilt installer.

1. Clone or download the repository and open `PitchLab.xcodeproj` in Xcode.
2. Select the **PitchLab** scheme.
3. Choose **My Mac**, an iPad simulator, or your connected iPad.
4. For a physical iPad, select your development team under Signing & Capabilities
   and use your own bundle identifier if provisioning requires it.
5. Build and run with Command-R.

Requirements: macOS 15 or later, or iPadOS 18 or later. Xcode 16 or later is
needed for the deployment targets; current verification used Xcode 27.2.
The model is bundled. There is no Python installation, account, or model download.
visionOS is a future app target, not a supported release platform yet.

## Analyze one recording

1. Choose **Open Audio…** and select an audio file.
2. Inspect its waveform or use **Play Audio** to hear the original recording.
3. Choose **Convert to MIDI**. Progress appears during processing; **Cancel**
   stops the operation at a processing checkpoint.
4. Review the detected notes and MIDI statistics.
5. Choose **Export MIDI…** and select a filename/location.

Supported extensions: WAV, AIF/AIFF, CAF, M4A, MP3, AAC, and FLAC, subject to
AVFoundation decoder support. The current limit is ten minutes per audio file.
Opening a new recording replaces the current analysis after a successful import.

## Prepare Logic stems

Export or bounce the separated parts into one folder. For example:

```text
My Song/
    My Song (Bass).aif
    My Song (Guitar).aif
    My Song (Piano).aif
    My Song (Vocals).aif
    My Song (Kick).aif
    TempoMap.mid
```

Use the **same start position and time range** for every audio export. Keep
leading silence. PitchLab puts each stem at time zero; it does not infer missing
start offsets or time-stretch recordings into alignment. Equal file lengths
are useful to check, but do not prove musical alignment.

The importer reads supported files directly inside the selected folder. It does
not recurse into subfolders or follow symbolic links. Up to 64 stems can be
imported. A failed import keeps the previous set and does not modify the sources.

### Include the tempo and meter map

If your Logic project has a tempo map, export it beside the stems:

1. Create a MIDI region at the same start position used for the audio exports.
2. Extend the region to cover the **whole song**, including later tempo changes.
3. Add a short dummy note at the start if Logic needs a nonempty region to export.
4. Export the region as `TempoMap.mid`.

PitchLab reads its tempo and time-signature events and ignores the dummy note.
It also ignores other MIDI performance events, key signatures, markers, and
SMPTE offsets. The file is timing metadata, not another instrument stem.

`TempoMap.mid` is preferred; the name can also contain spaces, underscores, or
hyphens. With no preferred name, a single MIDI file is accepted. If several files
are ambiguous, keep one clearly named timing file in the folder.

Format 0 and format 1 Standard MIDI Files with PPQ timing are supported. Format 2
and SMPTE time divisions are not. If no map is present, export uses 120 BPM and
4/4 as a timing grid. These defaults are **not an estimated song tempo**.

## Work with a stem set

1. Choose **Open Stem Folder…** and select the folder.
2. Check the displayed stem count, tempo-event count, meter, and any warnings.
3. Select a stem card to view its waveform and statistics. Playback previews
   the selected original stem; there is no combined stem mixer yet.
4. Check its **instrument** assignment. PitchLab uses filename hints for the
   initial assignment. You can change it.
5. Choose **Convert to MIDI** for the selected pitched stem, or
   **Convert Pitched Stems** for a sequential batch.

Bass, guitar, piano, voice, strings, and other pitched parts use Basic Pitch.
Percussion names such as kick, snare, hi-hat, toms, cymbals, and drums default to
**Percussion** and are skipped. Dedicated drum transcription is not implemented.

Instrument assignment selects a General MIDI playback program in the export.
It does not tune the transcription model or isolate an instrument from a mixed
stem. A stem called “Other” may still contain several sources.

Switching stems retains each stem's converted notes and statistics. Their audio
is decoded on selection instead of keeping every decoded recording in memory.
Batch conversion uses one stem at a time. Cancelling preserves already completed
stem results; the remaining stems can be converted later.

### Export all for editing in Logic

After every pitched stem has been converted, **Export All MIDI…** is enabled.
Percussion is excluded from “All.” A stem with zero detected notes still gets a
named, empty track/file, so it is not silently dropped.

**Default: one MIDI file with separate tracks**

Click the main **Export All MIDI…** action. Choose a filename and save it.
The result is a format 1 MIDI file containing:

- One conductor track holding the shared tempo and meter events.
- One named instrument track per pitched stem.
- Distinct MIDI channels and the selected instrument programs.

Open/import the MIDI file in Logic and check its tempo/meter import options.
The separate named tracks can then be edited or assigned to Logic instruments.
PitchLab preserves note timing; it does not quantize notes automatically.
Combined export currently supports up to 15 pitched stems, reserving MIDI
channel 10 for percussion.

**Alternative: separate MIDI files**

Open the **Export All MIDI…** menu and choose **Separate MIDI Files…**.
Select the parent destination folder. PitchLab creates a new `PitchLab MIDI`
subfolder, adding a number if one already exists. Each numbered file contains
one stem plus the same tempo/meter map and common song duration. Existing
files/folders are not overwritten. Separate-file export can handle more than
15 stems because each file has its own channel space.

**Export Selected MIDI…** remains available for one converted pitched stem.

## Waveform and oscilloscope

- **Overview** shows a min/max amplitude envelope of the whole recording.
- **Oscilloscope** zooms around the playhead. Adjust the window between 10 ms
  and 10 seconds; dense windows use a peak-preserving envelope.
- Use the position slider to inspect another time or seek during playback.
- With a tempo map, the stem-set panel shows the playhead's bar and beat.

The graph displays the model's mono 22.05 kHz analysis signal. Playback uses the
original audio file. The graph is not a full-bandwidth stereo oscilloscope.

## Transcription settings

Open **Transcription settings** before conversion:

| Setting | Effect |
| --- | --- |
| Onset threshold | Lower values accept weaker note-start detections. |
| Frame threshold | Lower values retain weaker sustained-note detections. |
| Minimum note length | Rejects detections shorter than the chosen duration. |

Lower thresholds can recover quiet notes but also introduce false positives.
Change settings and choose **Convert Again** or rerun the batch to apply them.
Statistics show the settings that produced the displayed result.

## Read the statistics

- **Notes:** the number of exported note events.
- **Unique pitches / pitch range:** distinct MIDI pitches and their lowest/highest
  values. Scientific pitch names use C4 = MIDI 60.
- **Peak polyphony:** the largest number of simultaneously active notes.
- **Mean velocity:** the average estimated MIDI velocity, on a 1–127 scale.
- **Mean/median duration:** note lengths, including long sustained detections.
- **Notes per minute:** density over the complete recording, including silence.
- **Active time:** the fraction of the recording containing at least one note.
- **Most frequent pitches:** the most common detected pitches by note count.

The note list shows the first 100 notes. Statistics and export use all notes.
Overlapping detections of the same pitch are merged to avoid conflicting
note-off events on a shared MIDI channel. MIDI ticks introduce small rounding
differences from the displayed times in seconds.

## Accuracy, saving, and troubleshooting

Basic Pitch generally works best with a single pitched instrument. Dense mixes,
percussion leakage, codec artifacts, vibrato, and vocals may produce missing or
extra notes. Listen and edit the exported MIDI; successful conversion is not a
musical-accuracy guarantee.

Pitch bends, MIDI plotting, MIDI synthesis/preview, automatic instrument
identification, audio tempo estimation, and saved session packages are not yet
implemented. Export MIDI you want to keep before closing the app or replacing
the recording/stem set. Imports are copied to an application cache, not saved as
project documents. The cache may remain after closing and may be cleared by the
system; it is not a backup of your audio.

| Symptom | What to check |
| --- | --- |
| Export All is disabled | Convert every pitched stem; percussion does not need conversion. |
| Too many tiny or incorrect notes | Raise thresholds or minimum note length; use a cleaner stem. |
| Quiet notes are missing | Try lower thresholds, then inspect for false positives. |
| MIDI drifts against audio | Verify the Logic tempo map and common export start position. |
| Timing file is too short | Extend the MIDI region across the whole song and export again. |
| Stems have different lengths | Recheck bounce ranges; PitchLab does not trim or stretch them. |
| Several MIDI files are ambiguous | Clearly name the intended file `TempoMap.mid`. |
| More than 15 pitched stems cannot combine | Choose separate MIDI files instead. |

## Privacy and licenses

PitchLab has no audio-upload or transcription-server path. File decoding and
model inference occur on the device. Source audio is not changed by import.
Only analyze/share recordings you have permission to use.

PitchLab's original code and documentation are [MIT licensed](../LICENSE).
Bundled third-party code and the model retain their own terms. See
[third-party notices](../THIRD_PARTY_NOTICES.md) and the [license audit](LICENSE_AUDIT.md).
