"""Generate release notes from two tags on one macOS runner."""

import hashlib
import json
import math
import os
import platform
import re
import subprocess
import sys
import tempfile
from pathlib import Path
from statistics import median

PROBE = Path(__file__).with_name("Measure.swift").resolve()
SOURCES = ("Helpers/AppConstants", "Helpers/FuzzySearch", "Models/ClipboardItem",
           "Services/ClipboardHistoryStore")
RUNS = 6


def version(tag):
    match = re.fullmatch(r"v?(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)", tag)
    return tuple(map(int, match.groups())) if match else None


def previous(releases, current):
    limit = version(current)
    candidates = [r for r in releases if not r.get("draft") and not r.get("prerelease")
                  and limit and version(r["tag_name"]) and version(r["tag_name"]) < limit]
    return max(candidates, key=lambda r: version(r["tag_name"]), default=None)


def cell(values, unit):
    samples = [v for v in values if v is not None and math.isfinite(v) and v >= 0]
    # A strict majority requires four of six active runs and both idle runs.
    if len(samples) <= len(values) // 2:
        return "—"
    space = "" if unit == "%" else " "
    return f"{median(samples):.3g}{space}{unit}"


def table(title, tags, rows):
    lines = [f"| {title} | {tags[0]} | {tags[1]} |", "| :--- | ---: | ---: |"]
    for name, unit, columns in rows:
        left, right = (cell(values, unit) for values in columns)
        lines.append(f"| {name} | {left} | {right} |")
    return "\n".join(lines)


def output(*args):
    return subprocess.check_output(args, text=True).strip()


def build(root, tag=None):
    root.mkdir()
    sources = []
    for name in SOURCES:
        path = Path(f"Phulcopy/{name}.swift")
        if tag:
            source = root / path.name
            source.write_bytes(subprocess.check_output(["git", "show", f"refs/tags/{tag}:{path}"]))
            path = source
        sources.append(path)
    binary = root / "measure"
    subprocess.run(["xcrun", "swiftc", "-O", "-swift-version", "6", "-default-isolation",
                    "MainActor", PROBE, *sources, "-o", binary], check=True)
    return binary


def sample(commands, count):
    results = [[], []]
    for run in range(count):
        for i in ((0, 1) if run % 2 == 0 else (1, 0)):
            results[i].append(json.loads(output(*commands[i])))
    return results


def metrics(samples, fields):
    return [(label, unit, [[run.get(key) for run in group] for group in samples])
            for key, label, unit in fields]


def active(root, tags):
    probes = [build(root / "previous", tags[0]), build(root / "current")]
    sections = []
    for mode, title in [("short", "1,000 short clippings"), ("heavy", "32 MB text history")]:
        runs = sample([(probe, mode) for probe in probes], RUNS)
        rows = metrics(runs, [("miss", "Search · no matches", "ms"),
                              ("match", "Search · all match", "ms"),
                              ("save", "Save one new clipping", "ms"),
                              ("load", "Reload history · warm cache", "ms"),
                              ("cpu", "Average CPU", "%"),
                              ("ram", "Peak process footprint", "MiB"),
                              ("energy", "CPU energy per cycle", "J")])
        sections.append(table(title, tags, rows))
    return sections


def download(root, release):
    asset, = [a for a in release["assets"] if a["name"].endswith(".dmg")]
    dmg = root / "previous.dmg"
    with dmg.open("wb") as dest:
        subprocess.run(["gh", "api", "-H", "Accept: application/octet-stream",
                        f"repos/{{owner}}/{{repo}}/releases/assets/{asset['id']}"],
                       stdout=dest, check=True)
    if "sha256:" + hashlib.sha256(dmg.read_bytes()).hexdigest() != asset.get("digest"):
        raise ValueError("Previous DMG digest missing or mismatched")
    mount = root / "mount"
    subprocess.run(["hdiutil", "attach", "-readonly", "-nobrowse", "-noautoopen",
                    "-mountpoint", mount, dmg], check=True, stdout=sys.stderr)
    app = root / "Phulcopy.app"
    try:
        subprocess.run(["ditto", mount / "Phulcopy.app", app], check=True)
    finally:
        subprocess.run(["hdiutil", "detach", mount], check=True, stdout=sys.stderr)
    return dmg, app


def sizes(tags, dmgs, apps):
    downloads = [[d.stat().st_size / 1e6] for d in dmgs]
    installed = [[sum(p.stat().st_size for p in a.rglob("*") if p.is_file()) / 1e6] for a in apps]
    return table("📦 Size", tags, [("Download", "MB", downloads), ("App bundle", "MB", installed)])


def idle(root, tags, apps):
    probe = root / "current/measure"
    runs = sample([(probe, "idle", app / "Contents/MacOS/Phulcopy") for app in apps], 2)
    return table("💤 Idle · menu closed", tags, metrics(runs, [
        ("cpu", "Average CPU", "%"), ("ram", "Final footprint", "MiB"),
        ("instructions", "CPU instructions", "million/min"), ("energy", "CPU energy", "mJ/min")]))


def baseline(current):
    pages = json.loads(output("gh", "api", "--paginate", "--slurp",
                              "repos/{owner}/{repo}/releases?per_page=100"))
    return previous([item for page in pages for item in page], current)


def main():
    current, dmg, app, *saved = sys.argv[1:]
    release = json.loads(Path(saved[0]).read_text()) if saved else baseline(current)
    if not release:
        print("No earlier stable release to compare.", file=sys.stderr)
        return
    tags = [release["tag_name"], current]
    sections = []
    notes = []
    with tempfile.TemporaryDirectory() as directory:
        root = Path(directory)
        try:
            old_dmg, old_app = download(root, release)
            apps = [old_app, Path(app).resolve()]
            sections.append(sizes(tags, [old_dmg, Path(dmg)], apps))
        except (OSError, ValueError, subprocess.CalledProcessError) as error:
            print(f"::warning::Size and idle comparison unavailable: {error}", file=sys.stderr)
            apps = None
        # Never pass the release token to compiled probes or app processes.
        os.environ.pop("GH_TOKEN", None)
        os.environ.pop("GITHUB_TOKEN", None)
        try:
            sections.extend(active(root, tags))
            notes.append(f"Optimized Swift probes, {RUNS} alternating runs per version. "
                         "Each cycle searches twice, saves and reloads synthetic data.")
        except (OSError, ValueError, subprocess.CalledProcessError) as error:
            print(f"::warning::Active benchmark unavailable: {error}", file=sys.stderr)
        if apps and os.getenv("GITHUB_ACTIONS") == "true" and (root / "current/measure").exists():
            try:
                sections.append(idle(root, tags, apps))
                notes.append("Idle: two 60-second samples per app after 10 seconds of warm-up, "
                             "shortcuts and update checks off.")
            except (OSError, ValueError, subprocess.CalledProcessError) as error:
                print(f"::warning::Idle benchmark unavailable: {error}", file=sys.stderr)
    if sections:
        notes.append("Medians on the same runner. CPU: 100% = one core. "
                     "Energy is a macOS estimate; — means no majority of valid samples. Runner load varies.")
        print("\n\n".join(["## ⚡ Benchmarks", *sections,
                           f"<sub>macOS {platform.mac_ver()[0]} · {platform.machine()} · "
                           + " ".join(notes) + "</sub>"]))


if __name__ == "__main__":
    if sys.argv[1] == "--version":
        parsed = version(sys.argv[2])
        if parsed is None:
            sys.exit("Expected a stable release tag: X.Y.Z or vX.Y.Z")
        print(".".join(map(str, parsed)))
    elif sys.argv[1] == "--baseline":
        release = baseline(sys.argv[2])
        Path(sys.argv[3]).write_text(json.dumps(release))
        print(release["tag_name"] if release else "")
    else:
        main()
