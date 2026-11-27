# License audit

Reviewed November 27, 2026 for the initial public PitchLab source repository.
This inventory covers files distributed in this repository and the notices
packaged into the application. It is not an audit of every dependency in the
upstream Python project, because that project is not included here.

## Inventory

| Material | Origin | Terms retained | Distribution evidence |
| --- | --- | --- | --- |
| PitchLab application, core, tests, tools, docs, project configuration | Sinan Karasu, 2026 | MIT | Root `LICENSE`; own-code SPDX headers; bundled MIT copy |
| Five unchanged Swift files and modified `CoreMLInference.swift` | ralph-e-boy/BasicPitch, pinned revision below | Upstream MIT license plus retained Spotify Apache 2.0 file notices | Both full licenses retained; original headers preserved; modified file explicitly marked |
| Core ML `nmp.mlpackage` (model, weights, manifest) | spotify/basic-pitch, pinned revision below | Apache 2.0 | Full license and upstream NOTICE retained; model byte checksums verified |
| Framework APIs: AVFoundation, AudioToolbox, Accelerate, CoreML, SwiftUI, Foundation, Observation, UniformTypeIdentifiers, Combine | Apple platform SDKs | Platform/SDK terms apply separately | Frameworks are referenced, not copied into this repository |
| Optional project generator dependency, Ruby `xcodeproj` gem | CocoaPods/Xcodeproj | External development tool; MIT upstream | Gem source/binary is not vendored; generated Xcode project is included |

There are no remote Swift Package dependencies. The only package target reused
by PitchLabCore is the vendored BasicPitch subset. Demucs, MLX, upstream CLI
programs, Python packages, third-party song recordings, and Vocadito fixtures
are not shipped. Tests generate synthetic audio; the optional local Logic-map
regression reads a user-supplied file via an environment variable.

## Exact upstream revisions

- Spotify: [`fa5997af0a8210982619003269994a1be25eddf3`](https://github.com/spotify/basic-pitch/tree/fa5997af0a8210982619003269994a1be25eddf3)
- Swift port: [`7768f0c2d91af19f222df34822de67b8b10c97dd`](https://github.com/ralph-e-boy/BasicPitch/tree/7768f0c2d91af19f222df34822de67b8b10c97dd)

The audit compared the vendored files against local checkouts of these exact
commits. Five Swift files matched unchanged. The Core ML package's three files
matched byte-for-byte. CoreMLInference's intentional changes are recorded in its
header and THIRD_PARTY_NOTICES.md. No separate NOTICE file was present in the
Swift port checkout; Spotify's NOTICE was present and is now retained verbatim.

## Model SHA-256 checksums

Paths are relative to `Vendor/BasicPitch/Resources/nmp.mlpackage`.

| File | SHA-256 |
| --- | --- |
| `Data/com.apple.CoreML/model.mlmodel` | `af7bf7d49bc167e0bf0c30aa2ca6b432c3e10df048d2dd4173ff3a738c020858` |
| `Data/com.apple.CoreML/weights/weight.bin` | `691a6b63c7ddcdde0ee131ff3986dcb1250df47cd738612efde966ba9b4c99cd` |
| `Manifest.json` | `c1fa5ef8acc34703edcd4e90e9a8640bd4673d9f3a68753c3b9d1ca0365e2928` |

## Retained notices and local changes

- Root `LICENSE`: standard MIT text, Copyright (c) 2026 Sinan Karasu.
- Root `NOTICE`: PitchLab attribution plus the unaltered upstream Spotify NOTICE.
- `Vendor/BasicPitch/LICENSE-MIT`: unaltered Swift-port license, Copyright (c) 2026 Ralph.
- `Vendor/BasicPitch/LICENSE-APACHE`: unaltered Spotify license text.
- `Vendor/BasicPitch/NOTICE-Spotify`: unaltered upstream NOTICE.
- `Vendor/BasicPitch/Resources/Licenses/`: packaged copies of all applicable
  license/notices texts, including PitchLab's MIT license and third-party guide.
- `CoreMLInference.swift`: original header plus explicit modification notice.

The upstream NOTICE lists additional Python dependencies and a Creative Commons
Attribution 4.0 dataset used by upstream tests. It is kept intact for provenance;
that text does not mean those libraries or recordings are included in PitchLab.
The MIT root license applies to PitchLab's own work; it does not relicense the
model or erase third-party license conditions. No Spotify endorsement is implied.

## Repeat the mechanical checks

```sh
python3 Tools/verify-third-party.py
```

This verifies the pinned model hashes, presence of the retained license texts,
matching packaged/source copies, and the modified-file notice. It is a focused
integrity check, not an automatic determination of license rights for new code.
Update this audit and its checks whenever upstream materials change.

The redistribution checklist follows the [Apache 2.0 redistribution conditions](https://www.apache.org/licenses/LICENSE-2.0)
and the [MIT license text](https://choosealicense.com/licenses/mit/): retain
licenses and attribution, include the upstream NOTICE, and mark changed files.
