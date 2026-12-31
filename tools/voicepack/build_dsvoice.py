#!/usr/bin/env python3
"""Mengemas folder paket suara (manifest.json + audio/) menjadi file .dsvoice.

Contoh:
    python3 tools/voicepack/build_dsvoice.py path/ke/folder-paket output.dsvoice

File .dsvoice hanyalah arsip ZIP tanpa kode yang dapat dieksekusi. Isinya:
    manifest.json
    audio/...
"""
import json
import sys
import zipfile
from pathlib import Path

MAX_TOTAL_BYTES = 50 * 1024 * 1024


def main() -> int:
    if len(sys.argv) != 3:
        print(__doc__)
        return 1
    source = Path(sys.argv[1]).resolve()
    output = Path(sys.argv[2]).resolve()
    manifest_path = source / "manifest.json"
    if not manifest_path.is_file():
        print(f"manifest.json tidak ditemukan di {source}")
        return 1
    try:
        manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
    except Exception as exc:
        print(f"manifest.json tidak valid: {exc}")
        return 1
    if not isinstance(manifest, dict):
        print("manifest.json harus berupa objek JSON.")
        return 1

    total = 0
    files = [manifest_path]
    for path in sorted(source.rglob("*")):
        if not path.is_file() or path == manifest_path:
            continue
        if path.name == ".DS_Store":
            continue
        files.append(path)
        total += path.stat().st_size
    if total > MAX_TOTAL_BYTES:
        print("Ukuran isi paket melebihi batas 50 MB.")
        return 1

    output.parent.mkdir(parents=True, exist_ok=True)
    with zipfile.ZipFile(output, "w", compression=zipfile.ZIP_DEFLATED) as zf:
        for path in files:
            arcname = path.relative_to(source).as_posix()
            zf.write(path, arcname)
    print(f"Paket dibuat: {output} ({output.stat().st_size} byte)")
    print(
        f"ID: {manifest.get('id')} | Nama: {manifest.get('name')} | "
        f"Aksen: {manifest.get('accent')}"
    )
    return 0


if __name__ == "__main__":
    sys.exit(main())
