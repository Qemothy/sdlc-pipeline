#!/usr/bin/env python3
"""Python dependency extractor. Contract: deps.sh <root> <base> <head>

Prints one JSON object: {added, removed, upgraded, installHooks,
manifestsChanged, lockfilesChanged}. Direct dependencies come from pyproject.toml
and requirements*.txt; lockfile changes are reported as a flag so dep-guard can
require a manifest change alongside them.
"""
from __future__ import annotations

import json
import re
import subprocess
import sys
import tomllib

NAME_RE = re.compile(r"^\s*([A-Za-z0-9_.-]+)")
MANIFESTS = ("pyproject.toml",)
LOCK_SUFFIXES = ("uv.lock", "poetry.lock", "Pipfile.lock", "requirements.lock")


def git(root: str, *args: str) -> str:
    return subprocess.run(
        ["git", "-C", root, *args], capture_output=True, text=True, check=False
    ).stdout


def parse_req(line: str) -> tuple[str, str] | None:
    line = line.strip()
    if not line or line.startswith(("#", "-", "git+", "http://", "https://", "file:")):
        return None
    m = NAME_RE.match(line)
    if not m:
        return None
    name = re.sub(r"[-_.]+", "-", m.group(1)).lower()
    return name, line[len(m.group(1)):].strip()


def pyproject_deps(text: str) -> dict[str, str]:
    if not text.strip():
        return {}
    try:
        data = tomllib.loads(text)
    except Exception:
        return {}
    out: dict[str, str] = {}
    project = data.get("project") or {}
    lists = [project.get("dependencies") or []]
    for values in (project.get("optional-dependencies") or {}).values():
        if isinstance(values, list):
            lists.append(values)
    for values in (data.get("dependency-groups") or {}).values():
        if isinstance(values, list):
            lists.append([v for v in values if isinstance(v, str)])
    for values in lists:
        for item in values:
            if not isinstance(item, str):
                continue
            parsed = parse_req(item)
            if parsed:
                out[parsed[0]] = parsed[1]
    return out


def requirements_deps(text: str) -> dict[str, str]:
    out: dict[str, str] = {}
    for line in text.splitlines():
        parsed = parse_req(line.split("#", 1)[0])
        if parsed:
            out[parsed[0]] = parsed[1]
    return out


def deps_for(path: str, text: str) -> dict[str, str]:
    if path.endswith("pyproject.toml"):
        return pyproject_deps(text)
    return requirements_deps(text)


def main() -> int:
    if len(sys.argv) != 4:
        print("usage: deps.sh <root> <base> <head>", file=sys.stderr)
        return 2
    root, base, head = sys.argv[1:4]
    changed = git(root, "diff", "--name-only", f"{base}...{head}").splitlines()
    manifest_files = [
        p
        for p in changed
        if p.endswith("pyproject.toml")
        or (p.rsplit("/", 1)[-1].startswith("requirements") and p.endswith(".txt"))
    ]
    lock_files = [
        p for p in changed if p.rsplit("/", 1)[-1] in LOCK_SUFFIXES
    ]

    added: list[dict] = []
    removed: list[dict] = []
    upgraded: list[dict] = []
    for path in manifest_files:
        try:
            after = open(f"{root}/{path}", encoding="utf-8").read()
        except OSError:
            after = ""
        before = git(root, "show", f"{base}:{path}")
        old = deps_for(path, before)
        new = deps_for(path, after)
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

    result = {
        "added": added,
        "removed": removed,
        "upgraded": upgraded,
        "installHooks": [],
        "manifestsChanged": bool(manifest_files),
        "lockfilesChanged": bool(lock_files),
    }
    print(json.dumps(result, separators=(",", ":")))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
