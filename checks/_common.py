"""Shared helpers for pipeline checks (Python stdlib only).

A check takes `--base <ref> --head <ref>` and prints one JSON object
`{"findings":[{"rule":..., "file":..., "line":..., "severity":"error"}]}`.
Exit codes: 0 clean, 1 findings, 2 tooling/configuration failure.
"""
from __future__ import annotations

import json
import re
import subprocess
import sys
from pathlib import Path

PIPELINE_DIR = Path(__file__).resolve().parents[1]


class ToolingError(RuntimeError):
    pass


def git(root: str, *args: str, check: bool = False) -> subprocess.CompletedProcess:
    proc = subprocess.run(
        ["git", "-C", root, *args], capture_output=True, text=True, check=False
    )
    if check and proc.returncode != 0:
        raise ToolingError(proc.stderr.strip() or f"git {' '.join(args)} failed")
    return proc


def repo_root() -> str:
    proc = subprocess.run(
        ["git", "rev-parse", "--show-toplevel"], capture_output=True, text=True
    )
    if proc.returncode != 0:
        raise ToolingError("not inside a git repository")
    return proc.stdout.strip()


def load_config(root: str) -> dict:
    sdlc = Path(root) / ".agents" / "pipeline" / "bin" / "sdlc"
    if not sdlc.exists():
        sdlc = PIPELINE_DIR / "bin" / "sdlc"
    proc = subprocess.run(
        [str(sdlc), "config", "resolve"],
        capture_output=True,
        text=True,
        env={**__import__("os").environ, "SDLC_ROOT": root},
    )
    if proc.returncode != 0:
        raise ToolingError(proc.stderr.strip() or "config resolve failed")
    try:
        return json.loads(proc.stdout)
    except json.JSONDecodeError as exc:
        raise ToolingError(f"config resolve produced invalid JSON: {exc}") from exc


def parse_args(argv: list[str]) -> dict:
    out = {"base": None, "head": "HEAD"}
    i = 0
    while i < len(argv):
        arg = argv[i]
        if arg in ("--base", "--head"):
            if i + 1 >= len(argv):
                raise ToolingError(f"{arg} needs a value")
            out[arg[2:]] = argv[i + 1]
            i += 2
        elif arg in ("-h", "--help"):
            raise ToolingError("usage: <check> --base <ref> [--head <ref>]")
        else:
            raise ToolingError(f"unknown argument '{arg}'")
    return out


def resolve_refs(root: str, config: dict, args: dict) -> tuple[str, str]:
    head_ref = args.get("head") or "HEAD"
    head = git(root, "rev-parse", "--verify", f"{head_ref}^{{commit}}")
    if head.returncode != 0:
        raise ToolingError(f"head '{head_ref}' is not a commit")
    head_sha = head.stdout.strip()
    base_ref = args.get("base")
    if not base_ref:
        branch = config.get("baseBranch", "main")
        for candidate in (f"origin/{branch}", branch):
            if git(root, "rev-parse", "--verify", "--quiet", f"{candidate}^{{commit}}").returncode == 0:
                mb = git(root, "merge-base", candidate, head_sha)
                if mb.returncode == 0 and mb.stdout.strip():
                    base_ref = mb.stdout.strip()
                    break
        if not base_ref:
            raise ToolingError(f"cannot resolve origin/{branch}; pass --base")
    base = git(root, "rev-parse", "--verify", f"{base_ref}^{{commit}}")
    if base.returncode != 0:
        raise ToolingError(f"base '{base_ref}' is not a commit")
    return base.stdout.strip(), head_sha


def glob_to_regex(pattern: str) -> re.Pattern[str]:
    """Path pattern -> regex. `**/` matches zero or more dirs; `*` also crosses `/`."""
    i = 0
    out = ["^"]
    while i < len(pattern):
        ch = pattern[i]
        if pattern.startswith("**/", i):
            out.append("(?:.*/)?")
            i += 3
        elif pattern.startswith("**", i):
            out.append(".*")
            i += 2
        elif ch == "*":
            out.append(".*")
            i += 1
        elif ch == "?":
            out.append(".")
            i += 1
        elif ch == "[":
            j = pattern.find("]", i + 1)
            if j == -1:
                out.append(re.escape(ch))
                i += 1
            else:
                out.append(pattern[i : j + 1])
                i = j + 1
        else:
            out.append(re.escape(ch))
            i += 1
    out.append("$")
    return re.compile("".join(out))


def compile_patterns(patterns: list[str]) -> list[re.Pattern[str]]:
    return [glob_to_regex(p) for p in patterns or []]


def matches_any(path: str, patterns: list[str]) -> bool:
    return any(glob_to_regex(p).match(path) for p in patterns or [])


def matches_compiled(path: str, compiled: list[re.Pattern[str]]) -> bool:
    return any(rx.match(path) for rx in compiled)


def changed_files(root: str, base: str, head: str) -> list[str]:
    proc = git(root, "diff", "--name-only", f"{base}...{head}", check=True)
    return [line for line in proc.stdout.splitlines() if line]


def deleted_files(root: str, base: str, head: str) -> list[str]:
    proc = git(
        root,
        "diff",
        "--no-renames",
        "--name-only",
        "--diff-filter=D",
        f"{base}...{head}",
        check=True,
    )
    return [line for line in proc.stdout.splitlines() if line]


HUNK_RE = re.compile(r"^@@ -(\d+)(?:,\d+)? \+(\d+)(?:,\d+)? @@")


def diff_lines(
    root: str, base: str, head: str, files: list[str] | None = None
) -> tuple[list[tuple[str, int, str]], list[tuple[str, int, str]]]:
    """Returns (added, removed) lines as (file, line_number, content)."""
    args = ["diff", "--unified=0", "--no-color", f"{base}...{head}"]
    if files is not None:
        if not files:
            return [], []
        args.append("--")
        args.extend(files)
    proc = git(root, *args, check=True)
    added: list[tuple[str, int, str]] = []
    removed: list[tuple[str, int, str]] = []
    file = ""
    old_line = new_line = 0
    for raw in proc.stdout.splitlines():
        if raw.startswith("+++ b/"):
            file = raw[6:]
            continue
        if raw.startswith("--- a/"):
            continue
        m = HUNK_RE.match(raw)
        if m:
            old_line = int(m.group(1))
            new_line = int(m.group(2))
            continue
        if raw.startswith("+") and not raw.startswith("+++"):
            added.append((file, new_line, raw[1:]))
            new_line += 1
        elif raw.startswith("-") and not raw.startswith("---"):
            removed.append((file, old_line, raw[1:]))
            old_line += 1
        elif raw.startswith(" "):
            old_line += 1
            new_line += 1
    return added, removed


def emit(findings: list[dict]) -> int:
    print(json.dumps({"findings": findings}, separators=(",", ":")))
    return 1 if findings else 0


def main_wrapper(fn) -> None:
    try:
        sys.exit(fn(sys.argv[1:]))
    except ToolingError as exc:
        print(f"check: {exc}", file=sys.stderr)
        sys.exit(2)


_POSIX_CLASSES = {
    "[[:space:]]": r"\s",
    "[[:blank:]]": r"[ \t]",
    "[[:alnum:]]": r"[A-Za-z0-9]",
    "[[:alpha:]]": r"[A-Za-z]",
    "[[:digit:]]": r"\d",
    "[[:upper:]]": r"[A-Z]",
    "[[:lower:]]": r"[a-z]",
    "[[:xdigit:]]": r"[0-9A-Fa-f]",
    "[[:punct:]]": r"[^\w\s]",
}


def posix_re(pattern: str) -> str:
    out = pattern
    for src, dst in _POSIX_CLASSES.items():
        out = out.replace(src, dst)
    return out


def compile_regex(pattern: str, flags: int = 0) -> re.Pattern[str]:
    return re.compile(posix_re(pattern), flags)
