# Third-party notices

## Spotify Basic Pitch

- Repository: https://github.com/spotify/basic-pitch
- Revision: `fa5997af0a8210982619003269994a1be25eddf3`
- The bundled `nmp.mlpackage` is copied unchanged from
  `basic_pitch/saved_models/icassp_2022/nmp.mlpackage` at that revision.
- License: Apache License 2.0. Full text: `Vendor/BasicPitch/LICENSE-APACHE`.
- Weight file SHA-256:
  `691a6b63c7ddcdde0ee131ff3986dcb1250df47cd738612efde966ba9b4c99cd`.

## Swift port

- Repository: https://github.com/ralph-e-boy/BasicPitch
- Revision: `7768f0c2d91af19f222df34822de67b8b10c97dd`
- Copyright (c) 2026 Ralph. Repository license: MIT; full text in
  `Vendor/BasicPitch/LICENSE-MIT`. Copied files also retain their upstream
  Spotify copyright and Apache 2.0 headers. Both license texts are distributed
  in the Swift package resource bundle under `Resources/Licenses`.
- Vendored subset: constants, matrix utilities, polyphonic note decoding,
  output stitching, error types, and Core ML inference. No Demucs, MLX,
  upstream CLI, audio-file loader, or MIDI writer is included.
- Local changes to CoreMLInference.swift: resolve the packaged Resources
  subdirectory, compile `.mlpackage` before loading, and remove the unused
  parallel batch API. PitchLab uses one serial model instance per conversion.
- Package resources are copied as a directory to avoid Xcode treating the nested
  model package as a separate build-time model-generation operation.

PitchLab supplies its own AVFoundation streaming loader, cancellable window
orchestrator, SMF writer, normalization, statistics, and user interface. The
Swift decoder is an adaptation of Spotify's algorithm; full numerical parity
with the Python/librosa reference has not been established.

## License scope and redistribution

PitchLab's original code and documentation are Copyright (c) 2026 Sinan Karasu
and distributed under the repository's MIT [LICENSE](LICENSE). That license does
not replace the upstream terms for the vendored materials described above.

Spotify's original [NOTICE](Vendor/BasicPitch/NOTICE-Spotify) is included verbatim
in the source tree and compiled package resource bundle. Its references to
Python libraries and Vocadito test audio describe the upstream distribution;
those dependencies and recordings are not bundled in PitchLab. The complete
MIT license for Ralph's Swift port is retained alongside the Apache license.

`CoreMLInference.swift` carries a prominent local-modification notice. The other
five vendored Swift files and the three model-package files are unchanged from
the pinned revisions. Future vendor edits must retain the upstream headers and
record their modifications.

The compiled resource bundle includes the two third-party license texts,
Spotify's NOTICE, PitchLab's MIT license, and these third-party notices under
`Resources/Licenses`. See [Docs/LICENSE_AUDIT.md](Docs/LICENSE_AUDIT.md) for the
review scope, checksums, and repeatable verification command.
