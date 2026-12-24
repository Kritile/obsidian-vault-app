"""Report unique executable application lines from Flutter LCOV.

No thresholds or inflated aggregate: merge duplicate source/line records and
report uncovered lines transparently. Standard-library only, usable offline.
"""
import argparse
import pathlib
import posixpath
import re

GROUPS = ("Total", "Core", "App", "Features", "Shared", "Other")


def _source_path(raw, project_root):
    root = posixpath.normpath(str(project_root).replace("\\", "/"))
    path = posixpath.normpath(raw.replace("\\", "/"))
    absolute = path.startswith("/") or bool(re.match(r"^[A-Za-z]:/", path))
    if absolute:
        if not path.startswith(root.rstrip("/") + "/"):
            return None
        path = path[len(root.rstrip("/") + "/"):]
    if not path.startswith("lib/") or path.endswith((".g.dart", ".freezed.dart")):
        return None
    return path


def parse_lcov(text, project_root):
    """Return file -> line -> maximum observed hit count."""
    files = {}
    current = None
    for raw in text.splitlines():
        if raw.startswith("SF:"):
            current = _source_path(raw[3:].strip(), project_root)
        elif raw == "end_of_record":
            current = None
        elif current is not None and raw.startswith("DA:"):
            parts = raw[3:].split(",")
            if len(parts) < 2:
                raise ValueError(f"Malformed LCOV DA record for {current}")
            line, hits = int(parts[0]), int(parts[1])
            if line <= 0 or hits < 0:
                raise ValueError(f"Invalid LCOV DA record for {current}")
            lines = files.setdefault(current, {})
            lines[line] = max(lines.get(line, 0), hits)
    return files


def _group(path):
    for group in ("Core", "App", "Features", "Shared"):
        if path.startswith("lib/src/" + group.lower() + "/"):
            return group
    return "Other"


def summarize(files):
    counts = {name: [0, 0] for name in GROUPS}
    for path, lines in files.items():
        hits = sum(value > 0 for value in lines.values())
        for group in ("Total", _group(path)):
            counts[group][0] += hits
            counts[group][1] += len(lines)
    return {key: tuple(value) for key, value in counts.items()}


def _percent(covered, total):
    return f"{covered / total * 100:.1f}%" if total else "n/a"


def render_markdown(files):
    counts = summarize(files)
    output = [
        "# Flutter line coverage baseline",
        "",
        "Unique executable lines in application source; generated files, tests and dependencies excluded.",
        "No minimum threshold is enforced yet.",
        "",
        "| Scope | Covered lines | Executable lines | Coverage |",
        "|---|---:|---:|---:|",
    ]
    for group in GROUPS:
        covered, total = counts[group]
        if group == "Total" or total:
            output.append(f"| {group} | {covered} | {total} | {_percent(covered, total)} |")
    output.extend(["", "## Most uncovered executable lines", "",
                   "| File | Uncovered | Executable | Coverage |",
                   "|---|---:|---:|---:|"])
    gaps = []
    for path, lines in files.items():
        covered = sum(value > 0 for value in lines.values())
        total = len(lines)
        if total > covered:
            gaps.append((total - covered, path, covered, total))
    for missing, path, covered, total in sorted(gaps, key=lambda gap: (-gap[0], gap[1]))[:15]:
        output.append(f"| {path.replace('|', '&#124;')} | {missing} | {total} | {_percent(covered, total)} |")
    return "\n".join(output) + "\n"


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("lcov", type=pathlib.Path)
    parser.add_argument("--project-root", default=str(pathlib.Path.cwd()))
    parser.add_argument("--output", type=pathlib.Path)
    args = parser.parse_args()
    files = parse_lcov(args.lcov.read_text(encoding="utf-8"), args.project_root)
    if not files or not summarize(files)["Total"][1]:
        raise SystemExit("No application executable lines found in LCOV")
    markdown = render_markdown(files)
    if args.output:
        args.output.parent.mkdir(parents=True, exist_ok=True)
        args.output.write_text(markdown, encoding="utf-8")
    print(markdown, end="")


if __name__ == "__main__":
    main()
