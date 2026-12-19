#!/usr/bin/env python3
"""Rust dependency extractor. Contract: deps.sh <root> <base> <head>"""
from __future__ import annotations

import json
import subprocess
import sys
import tomllib


def git(root: str, *args: str) -> str:
    return subprocess.run(
        ["git", "-C", root, *args], capture_output=True, text=True, check=False
    ).stdout


def deps(text: str) -> dict[str, str]:
    if not text.strip():
        return {}
    try:
        data = tomllib.loads(text)
    except Exception:
        return {}
    out: dict[str, str] = {}
    for section in ("dependencies", "dev-dependencies", "build-dependencies"):
        table = data.get(section) or {}
        if isinstance(table, dict):
            for name, spec in table.items():
                if isinstance(spec, dict):
                    spec = spec.get("version") or spec.get("path") or spec.get("git") or "*"
                out[name] = str(spec)
    return out


def main() -> int:
    if len(sys.argv) != 4:
        print("usage: deps.sh <root> <base> <head>", file=sys.stderr)
        return 2
    root, base, head = sys.argv[1:4]
    changed = git(root, "diff", "--name-only", f"{base}...{head}").splitlines()
    manifests = [p for p in changed if p.rsplit("/", 1)[-1] == "Cargo.toml"]
    locks = [p for p in changed if p.rsplit("/", 1)[-1] == "Cargo.lock"]
    added: list[dict] = []
    removed: list[dict] = []
    upgraded: list[dict] = []
    for path in manifests:
        try:
            after = open(f"{root}/{path}", encoding="utf-8").read()
        except OSError:
            after = ""
        before = git(root, "show", f"{base}:{path}")
        old, new = deps(before), deps(after)
        for name, spec in new.items():
            if name not in old:
                added.append({"name": name, "manifest": path, "version": spec})
            elif old[name] != spec:
                upgraded.append(
                    {"name": name, "manifest": path, "from": old[name], "to": spec}
                )
        for name, spec in old.items():
            if name not in new:
                removed.append({"name": name, "manifest": path, "version": spec})
    print(
        json.dumps(
            {
                "added": added,
                "removed": removed,
                "upgraded": upgraded,
                "installHooks": [],
                "manifestsChanged": bool(manifests),
                "lockfilesChanged": bool(locks),
            },
            separators=(",", ":"),
        )
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
