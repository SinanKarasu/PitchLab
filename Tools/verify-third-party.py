#!/usr/bin/env python3
# Copyright (c) 2026 Sinan Karasu
# SPDX-License-Identifier: MIT
"""Verify pinned model integrity and source/bundled license notice copies."""
from pathlib import Path
import hashlib

ROOT = Path(__file__).resolve().parents[1]
VENDOR = ROOT / "Vendor/BasicPitch"
HASHES = {
    "Data/com.apple.CoreML/model.mlmodel": "af7bf7d49bc167e0bf0c30aa2ca6b432c3e10df048d2dd4173ff3a738c020858",
    "Data/com.apple.CoreML/weights/weight.bin": "691a6b63c7ddcdde0ee131ff3986dcb1250df47cd738612efde966ba9b4c99cd",
    "Manifest.json": "c1fa5ef8acc34703edcd4e90e9a8640bd4673d9f3a68753c3b9d1ca0365e2928",
}
for name, expected in HASHES.items():
    actual = hashlib.sha256((VENDOR / "Resources/nmp.mlpackage" / name).read_bytes()).hexdigest()
    if actual != expected:
        raise SystemExit(f"Model checksum mismatch: {name}")
for source, bundled in [
    (VENDOR / "LICENSE-MIT", "LICENSE-MIT"),
    (VENDOR / "LICENSE-APACHE", "LICENSE-APACHE"),
    (VENDOR / "NOTICE-Spotify", "NOTICE-Spotify"),
    (ROOT / "LICENSE", "LICENSE-PitchLab-MIT"),
    (ROOT / "THIRD_PARTY_NOTICES.md", "THIRD_PARTY_NOTICES.md"),
]:
    if source.read_bytes() != (VENDOR / "Resources/Licenses" / bundled).read_bytes():
        raise SystemExit(f"Packaged notice differs from source: {bundled}")
if hashlib.sha256((VENDOR / "NOTICE-Spotify").read_bytes()).hexdigest() != "b810e55c0e3b520fabb45fc2ccc74880187bf84e309971968541cc812dcde905":
    raise SystemExit("Upstream Spotify NOTICE has changed")
if (VENDOR / "NOTICE-Spotify").read_text() not in (ROOT / "NOTICE").read_text():
    raise SystemExit("Root NOTICE is missing the upstream notice")
for source in VENDOR.glob("*.swift"):
    text = source.read_text()
    if "Copyright 2024 Spotify AB" not in text or "Apache License" not in text:
        raise SystemExit(f"Missing upstream header: {source.name}")
if "Modified for PitchLab" not in (VENDOR / "CoreMLInference.swift").read_text():
    raise SystemExit("Missing vendor modification notice")
if "Copyright (c) 2026 Sinan Karasu" not in (ROOT / "LICENSE").read_text():
    raise SystemExit("Missing PitchLab MIT attribution")
print("Verified 3 pinned model files, 5 packaged notice copies, upstream attribution, and modification notice.")
