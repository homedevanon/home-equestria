#!/usr/bin/env python3
"""Compile the game's switchable modules into one shared resource file.

Each option has a Godot 4.5 directory. All directories reference the same
aligned, content-deduplicated resource pool. The game mounts only selected
directories, without copying the pool into memory or unpacking to user://.
Run with python3 -IB tools/build/compile_builtins.py [--check].
"""
import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import struct
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[2]
SOURCE = ROOT / "builtins"
INDEX = "bundled_mods.json"
LIBRARY = "gameplay.bin"
ALIGN = 32
HEADER = 128
PREFIX = b"HOME_MODULES_1".ljust(32, b"\0")


def align(n):
    return (n + ALIGN - 1) & -ALIGN


def sources(row):
    module = SOURCE / "modules" / row["id"]
    if not module.is_dir() or module.is_symlink():
        raise ValueError(f"Missing module {module}")
    paths = {}
    for rel in row.get("from_game", []):
        if not rel.startswith(("world/", "autoload/", "player/", "tools/")) or ".." in rel.split("/"):
            raise ValueError(rel)
        paths[rel] = ROOT / rel
    for path in module.rglob("*"):
        if path.is_symlink():
            raise ValueError(f"Symlink in module {path}")
        if not path.is_file():
            continue
        rel = path.relative_to(module).as_posix()
        if rel.startswith("_imports/"):
            rel = ".godot/" + rel.removeprefix("_imports/")
        if rel in paths or "\\" in rel or ":" in rel or rel.startswith(".") and not rel.startswith(".godot/"):
            raise ValueError(f"Bad path {path}")
        if path.suffix.lower() in {".uid", ".pck", ".zip", ".py", ".log", ".sh", ".exe", ".gdextension"}:
            raise ValueError(f"Unexpected file {path}")
        paths[rel] = path
    if not paths:
        raise ValueError(f"Empty module {module}")
    for rel, path in sorted(paths.items()):
        if not path.is_file() or path.is_symlink() or not path.resolve().is_relative_to(ROOT):
            raise ValueError(f"Missing or external file {path}")
        yield rel, path


def shadowed(rows):
    """Keep a single runtime copy when a mandatory patch supplies the live file.

    Both of these compatibility layers have matching exact versions, follow the
    same saved switch as the parent and are regenerated together. Never assume
    that a user mod or unrelated override is a replacement we can omit.
    """
    lookup = {row["id"]: row for row in rows}
    result = {}
    for key in ("board_games", "ponyville_overhaul"):
        child = lookup.get(key + "_compat")
        if not child:
            continue
        if child.get("patches") != {key: lookup[key]["version"]}:
            raise ValueError(f"Refresh compatibility sources for {key}")
        result[key] = set(dict(sources(child)))
    return result


def plan():
    catalog = json.loads((SOURCE / "catalog.json").read_text(encoding="utf-8"))
    if catalog["format"] != 1:
        raise ValueError("Unsupported catalog")
    ids, names = set(), set()
    dirs, blobs = [], {}
    skip = shadowed(catalog["mods"])
    cursor, size = len(PREFIX), 0
    for row in catalog["mods"]:
        key, name = row["id"], row["file"]
        if (not re.fullmatch("[a-z0-9_]{1,40}", key) or key in ids or name in names
                or Path(name).name != name or not name.endswith(".pck")
                or not isinstance(row["default_on"], bool)):
            raise ValueError(f"Bad catalog entry {key}")
        names.add(name)
        ids.add(key)
        entries = []
        start = cursor
        cursor += HEADER + 4
        stamp = hashlib.sha256()
        for rel, path in sources(row):
            if key in skip and rel in skip[key]:
                continue
            buf = path.read_bytes()
            digest = hashlib.sha256(buf).digest()
            if digest not in blobs:
                blobs[digest] = (size, len(buf), hashlib.md5(buf).digest(), path)
                size += align(len(buf))
            offset, length, md5, _ = blobs[digest]
            title = rel.encode("utf-8")
            title += bytes(-len(title) % 4)
            if len(title) > 4096:
                raise ValueError(f"Resource name too long {rel}")
            stamp.update(title + digest)
            entries.append(struct.pack("<I", len(title)) + title + struct.pack("<QQ", offset, length) + md5 + bytes(4))
            cursor += len(entries[-1])
        row["offset"] = start
        row["sha256"] = stamp.hexdigest()
        row.pop("from_game", None)
        row.pop("upstream_sha256", None)
        dirs.append((start, entries))
        cursor = align(cursor)
    for row in catalog["mods"]:
        if not set(row.get("patches", {})) <= ids:
            raise ValueError(f"Missing patch target for {row['id']}")
    catalog["library_bytes"] = cursor + size
    return catalog, dirs, blobs, cursor


def pieces(dirs, blobs, base):
    yield PREFIX
    for start, entries in dirs:
        # PCK v3. File base and directory offset are relative to this header.
        yield struct.pack("<6IQQ", 0x43504447, 3, 4, 5, 0, 2, base - start, HEADER) + bytes(HEADER - 40)
        table = struct.pack("<I", len(entries)) + b"".join(entries)
        yield table + bytes(-len(table) % ALIGN)
    for digest, (_, length, _, path) in blobs.items():
        buf = path.read_bytes()
        if len(buf) != length or hashlib.sha256(buf).digest() != digest:
            raise ValueError(f"Resource changed during build {path}")
        yield buf
        yield bytes(-length % ALIGN)


def guard():
    if os.name != "posix" or not Path("/proc").is_dir():
        return
    for name in ("godot", "Godot_v4.5-stab"):
        if subprocess.run(["pgrep", "-x", name], stdout=subprocess.DEVNULL).returncode == 0:
            raise RuntimeError("Close Godot before replacing the running game’s built-in resources")


def current(destination):
    """Fast source launch path. Release checks may also compare every byte."""
    index, library = destination / INDEX, destination / LIBRARY
    if not index.is_file() or not library.is_file():
        return False
    stamp = min(index.stat().st_mtime_ns, library.stat().st_mtime_ns)
    manifest = SOURCE / "catalog.json"
    if max(manifest.stat().st_mtime_ns, Path(__file__).stat().st_mtime_ns) > stamp:
        return False
    doc = json.loads(index.read_text(encoding="utf-8"))
    if library.stat().st_size != doc.get("library_bytes"):
        return False
    for row in json.loads(manifest.read_text(encoding="utf-8"))["mods"]:
        folder = SOURCE / "modules" / row["id"]
        if not folder.is_dir() or folder.stat().st_mtime_ns > stamp:
            return False
        if any(f.stat().st_mtime_ns > stamp for f in folder.rglob("*")):
            return False
        if any((ROOT / f).stat().st_mtime_ns > stamp for f in row.get("from_game", [])):
            return False
    return True


def compile_library(destination, check=False, archive=None):
    catalog, dirs, blobs, base = plan()
    index, library = destination / INDEX, destination / LIBRARY
    manifest = (json.dumps(catalog, indent=2, ensure_ascii=False) + "\n").encode()
    if check:
        if index.read_bytes() != manifest:
            raise RuntimeError("Stale built-in index")
        with library.open("rb") as handle:
            for chunk in pieces(dirs, blobs, base):
                if chunk != handle.read(len(chunk)):
                    raise RuntimeError(f"Stale content in {library} near byte {handle.tell()}")
            if handle.read(1):
                raise RuntimeError("Trailing data in built-in library")
    else:
        guard()
        destination.parent.mkdir(parents=True, exist_ok=True)
        staged = Path(tempfile.mkdtemp(prefix="gameplay-", dir=destination.parent))
        with (staged / LIBRARY).open("xb") as handle:
            handle.writelines(pieces(dirs, blobs, base))
            if handle.tell() != catalog["library_bytes"]:
                raise RuntimeError("Incorrect library size")
        (staged / INDEX).write_bytes(manifest)
        guard()
        if destination.exists():
            # Hold the previous pair together until the complete new pair is ready.
            backup = archive or ROOT / "build" / "previous-modules"
            backup.mkdir(parents=True, exist_ok=True)
            previous = backup / staged.name
            destination.rename(previous)
            try:
                staged.rename(destination)
            except Exception:
                previous.rename(destination)
                raise
        else:
            staged.rename(destination)
    print(f"MODULES {'verified' if check else 'built'} {len(dirs)} layers, "
          f"{sum(len(e) for _, e in dirs)} files, {len(blobs)} unique, {catalog['library_bytes']:,} bytes")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--destination", type=Path, default=SOURCE / "runtime")
    parser.add_argument("--archive", type=Path)
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--check", action="store_true")
    mode.add_argument("--ensure", action="store_true", help="compile only when a source is newer")
    args = parser.parse_args()
    if not args.ensure or not current(args.destination):
        compile_library(args.destination, args.check, args.archive)
