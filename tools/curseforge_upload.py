#!/usr/bin/env python3
"""Upload a built zip to CurseForge (only from the tag release workflow).

Required env: CURSEFORGE_TOKEN, CURSEFORGE_PROJECT_ID,
CURSEFORGE_GAME_VERSION_IDS (comma-separated numeric ids from the
CurseForge API /api/game/versions), VERSION.
Optional env: CURSEFORGE_RELEASE_TYPE (release|beta|alpha, default beta),
CURSEFORGE_DEPENDENCY_SLUGS (comma-separated required dependency slugs,
default polestar), CURSEFORGE_OPTIONAL_SLUGS (optional dependency
slugs, e.g. wowfa).
Without the required env this exits 0 with a clear skip message, so a
GitHub release never fails just because CurseForge is not set up yet.
With them set, a malformed value (non-numeric ids, an unknown
releaseType, a missing zip, no RELEASE_NOTES.md section for VERSION)
fails loudly instead of uploading something wrong. The changelog sent
is only the current version's RELEASE_NOTES.md section, never the
whole history. Transient failures (network errors, HTTP 5xx/429) are
retried with backoff; other HTTP errors fail at once.
"""
import json
import os
import re
import sys
import time
import urllib.error
import urllib.request
import uuid

VERSION_RE = re.compile(r"(0|[1-9]\d*)\.(0|[1-9]\d*)\.(0|[1-9]\d*)$")
SLUG_RE = re.compile(r"[a-z0-9][a-z0-9-]*$")
RELEASE_TYPES = ("release", "beta", "alpha")


def slice_release_notes(text, version):
    """The RELEASE_NOTES.md section for exactly `version`: from its
    "# Polestar Farsi <version>" heading up to (not including) the
    next version heading. Raises ValueError if there is no such
    section, so a release never ships the full history or another
    version's notes by accident."""
    heading = re.compile(
        r"^# Polestar Farsi %s(?:[ \t].*)?$" % re.escape(version), re.M)
    m = heading.search(text)
    if not m:
        raise ValueError(
            f"RELEASE_NOTES.md has no '# Polestar Farsi {version}' section")
    rest = text[m.end():]
    nxt = re.search(r"^# Polestar Farsi \d+\.\d+\.\d+", rest, re.M)
    section = text[m.start():m.end() + (nxt.start() if nxt else len(rest))]
    return section.strip() + "\n"


def _slugs(raw, env_name):
    slugs = [s.strip() for s in raw.split(",") if s.strip()]
    for slug in slugs:
        if not SLUG_RE.fullmatch(slug):
            raise ValueError(f"{env_name}: bad CurseForge slug {slug!r}")
    return list(dict.fromkeys(slugs))  # dedupe, keep order


def _upload(req_factory, attempts=3):
    """POST with retry on transient failures only. req_factory builds
    a fresh Request per attempt (a consumed body cannot be resent)."""
    for attempt in range(1, attempts + 1):
        try:
            with urllib.request.urlopen(req_factory(), timeout=120) as resp:
                return resp.status, resp.read().decode(errors="replace")[:500]
        except urllib.error.HTTPError as exc:
            detail = exc.read().decode(errors="replace")[:500]
            if exc.code not in (408, 429) and exc.code < 500:
                raise RuntimeError(
                    f"CurseForge upload failed: HTTP {exc.code} {detail}"
                ) from exc
            last = f"HTTP {exc.code} {detail}"
        except (urllib.error.URLError, TimeoutError, ConnectionError) as exc:
            last = str(exc)
        if attempt == attempts:
            raise RuntimeError(
                f"CurseForge upload failed after {attempts} attempts: {last}")
        wait = 5 * attempt
        print(f"CurseForge upload attempt {attempt} failed ({last}); "
              f"retrying in {wait}s", file=sys.stderr)
        time.sleep(wait)


def main():
    token = os.environ.get("CURSEFORGE_TOKEN", "")
    project = os.environ.get("CURSEFORGE_PROJECT_ID", "")
    versions = [v.strip() for v in
                os.environ.get("CURSEFORGE_GAME_VERSION_IDS", "").split(",")
                if v.strip()]
    version = os.environ.get("VERSION", "")
    if not (token and project and versions and version):
        print("CurseForge upload skipped: CURSEFORGE_TOKEN / "
              "CURSEFORGE_PROJECT_ID / CURSEFORGE_GAME_VERSION_IDS / "
              "VERSION not set yet.")
        return 0
    try:
        if not VERSION_RE.fullmatch(version):
            raise ValueError(f"VERSION must be X.Y.Z, found {version!r}")
        if not project.isdigit():
            raise ValueError(
                f"CURSEFORGE_PROJECT_ID must be numeric, found {project!r}")
        if not all(v.isdigit() for v in versions):
            raise ValueError(
                f"CURSEFORGE_GAME_VERSION_IDS must be numeric ids, "
                f"found {versions!r}")
        release_type = os.environ.get("CURSEFORGE_RELEASE_TYPE", "beta")
        if release_type not in RELEASE_TYPES:
            raise ValueError(
                f"CURSEFORGE_RELEASE_TYPE must be one of "
                f"{'|'.join(RELEASE_TYPES)}, found {release_type!r}")
        required = _slugs(os.environ.get("CURSEFORGE_DEPENDENCY_SLUGS",
                                         "polestar"),
                          "CURSEFORGE_DEPENDENCY_SLUGS")
        optional = _slugs(os.environ.get("CURSEFORGE_OPTIONAL_SLUGS", ""),
                          "CURSEFORGE_OPTIONAL_SLUGS")
        overlap = sorted(set(required) & set(optional))
        if overlap:
            raise ValueError(
                f"slug(s) both required and optional: {', '.join(overlap)}")
        zip_path = f"dist/PolestarFarsi-{version}.zip"
        if not os.path.isfile(zip_path) or os.path.getsize(zip_path) == 0:
            raise ValueError(f"missing or empty {zip_path} (build it first)")
        with open("RELEASE_NOTES.md", encoding="utf-8") as f:
            changelog = slice_release_notes(f.read(), version)
    except (ValueError, OSError) as exc:
        print(f"error: {exc}", file=sys.stderr)
        return 1

    deps = [{"slug": s, "type": "requiredDependency"} for s in required]
    deps += [{"slug": s, "type": "optionalDependency"} for s in optional]
    metadata = {
        "changelog": changelog,
        "changelogType": "markdown",
        "displayName": f"Polestar Farsi {version}",
        "gameVersions": [int(v) for v in versions],
        "releaseType": release_type,
        "relations": {"projects": deps},
    }
    with open(zip_path, "rb") as f:
        zip_data = f.read()

    def make_request():
        boundary = uuid.uuid4().hex
        body = b""

        def part(name, data, filename=None, ctype=None):
            nonlocal body
            body += (f"--{boundary}\r\nContent-Disposition: form-data; "
                     f'name="{name}"').encode()
            if filename:
                body += f'; filename="{filename}"'.encode()
            body += b"\r\n"
            if ctype:
                body += f"Content-Type: {ctype}\r\n".encode()
            body += b"\r\n" + data + b"\r\n"

        part("metadata", json.dumps(metadata).encode(),
             ctype="application/json")
        part("file", zip_data, filename=os.path.basename(zip_path),
             ctype="application/zip")
        body += f"--{boundary}--\r\n".encode()
        return urllib.request.Request(
            f"https://wow.curseforge.com/api/projects/{project}/upload-file",
            data=body, method="POST",
            headers={"X-Api-Token": token,
                     "Content-Type":
                         f"multipart/form-data; boundary={boundary}"})

    try:
        status, detail = _upload(make_request)
    except RuntimeError as exc:
        print(f"error: {exc}", file=sys.stderr)
        return 1
    print("CurseForge upload:", status, detail)
    return 0


if __name__ == "__main__":
    sys.exit(main())
