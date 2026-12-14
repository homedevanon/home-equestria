#!/usr/bin/env python3
"""Give scene nodes the native type their script now needs (native port 2026-12-07).

Several game scripts now extend native classes from the pony_solver GDExtension (pony_locomotion.gd
extends PonyLocomotionCore, a CharacterBody3D; anon_body.gd AnonBodyNative, a Node3D; ...). Godot 4.5
refuses to attach such a script to a node saved with the old engine type ("Script inherits from
native type ..."), so a scene that still says type="CharacterBody3D" for a pony loads with no script.

This rewrites the game's own text scenes: a node whose script (through its whole extends chain)
needs native class B, and that is saved as a type B inherits from, gets type="B". Nothing else in the
file changes. Mod packs are handled at run time by world/modding/scene_migrator.gd.

  python3 -I tools/modding/migrate_native_bases.py            # dry run: list what would change
  python3 -I tools/modding/migrate_native_bases.py --apply    # rewrite the scenes
"""
import re, sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
SRC = ROOT / "native/pony_solver/src"
SKIP_DIRS = {".godot", ".git", "builds", "captures", "addons", "native"}


def native_parents():
    """{ExtensionClass: engine or extension base} from GDCLASS(Name, Base) in the extension's headers."""
    out = {}
    for h in SRC.glob("*.h"):
        for name, base in re.findall(r"GDCLASS\(\s*(\w+)\s*,\s*(\w+)\s*\)", h.read_text(errors="replace")):
            out[name] = base
    return out


ENGINE_PARENTS = {  # only the chains that matter here
    "CharacterBody3D": "PhysicsBody3D", "PhysicsBody3D": "CollisionObject3D", "CollisionObject3D": "Node3D",
    "Node3D": "Node", "Node": "Object", "RefCounted": "Object", "SkeletonModifier3D": "Node3D",
}


def chain(cls, natives):
    """cls, its parent, ... up to Object."""
    out = []
    while cls:
        out.append(cls)
        cls = natives.get(cls) or ENGINE_PARENTS.get(cls)
    return out


def global_classes():
    """class_name -> res path, from the project's script class cache (empty if missing)."""
    cache = ROOT / ".godot/global_script_class_cache.cfg"
    out = {}
    if cache.is_file():
        text = cache.read_text(errors="replace")
        for block in re.findall(r"\{[^{}]*\}", text):
            n = re.search(r'"class":\s*&"(\w+)"', block)
            p = re.search(r'"path":\s*"(res://[^"]+)"', block)
            if n and p:
                out[n.group(1)] = p.group(1)
    return out


def script_native_base(res_path, natives, classes, memo):
    """The extension class a script's extends chain reaches, or None."""
    if res_path in memo:
        return memo[res_path]
    memo[res_path] = None
    f = ROOT / res_path.replace("res://", "")
    if not f.is_file() or f.suffix != ".gd":
        return None
    m = re.search(r'^extends\s+(?:"([^"]+)"|(\w+))', f.read_text(errors="replace"), re.M)
    if not m:
        return None
    if m.group(1):
        base = script_native_base(m.group(1), natives, classes, memo)
    elif m.group(2) in natives:
        base = m.group(2)
    elif m.group(2) in classes:
        base = script_native_base(classes[m.group(2)], natives, classes, memo)
    else:
        base = None
    memo[res_path] = base
    return base


NODE = re.compile(r'^\[node ([^\]]*)\]\s*$')


def migrate_text(text, natives, classes, memo):
    """(new text, [(node name, old type, new type)])."""
    ext = dict(re.findall(r'^\[ext_resource [^\]]*?path="([^"]+)"[^\]]*?id="([^"]+)"', text, re.M))
    ext = {v: k for k, v in ext.items()}  # id -> path
    for path, rid in re.findall(r'^\[ext_resource [^\]]*?id="([^"]+)"[^\]]*?path="([^"]+)"', text, re.M):
        ext[path] = rid  # other attribute order: (id, path)
    lines = text.split("\n")
    changes = []
    i = 0
    while i < len(lines):
        m = NODE.match(lines[i])
        if not m:
            i += 1
            continue
        attrs = m.group(1)
        t = re.search(r'\btype="(\w+)"', attrs)
        j = i + 1
        script_id = None
        while j < len(lines) and not lines[j].startswith("["):
            s = re.match(r'^script = ExtResource\("([^"]+)"\)', lines[j])
            if s:
                script_id = s.group(1)
            j += 1
        if t and script_id and script_id in ext:
            base = script_native_base(ext[script_id], natives, classes, memo)
            if base and base != t.group(1) and t.group(1) in chain(base, natives)[1:]:
                name = re.search(r'\bname="([^"]*)"', attrs)
                lines[i] = lines[i].replace(f'type="{t.group(1)}"', f'type="{base}"', 1)
                changes.append((name.group(1) if name else "?", t.group(1), base))
        i = j
    return "\n".join(lines), changes


def main():
    apply = "--apply" in sys.argv
    natives, classes, memo = native_parents(), global_classes(), {}
    total = 0
    for f in sorted(ROOT.rglob("*.tscn")):
        if set(f.relative_to(ROOT).parts) & SKIP_DIRS:
            continue
        text = f.read_text(encoding="utf-8", errors="strict")
        new, changes = migrate_text(text, natives, classes, memo)
        if not changes:
            continue
        total += len(changes)
        for name, old, base in changes:
            print(f"{f.relative_to(ROOT)}: {name}: {old} -> {base}")
        if apply:
            f.write_text(new, encoding="utf-8")
    print(f"MIGRATE_NATIVE_BASES {'APPLIED' if apply else 'DRY'} {total} node(s)")


if __name__ == "__main__":
    main()
