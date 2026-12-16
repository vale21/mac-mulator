#!/bin/sh
#
# Prints a Markdown code coverage report of the app (not of the tests, nor of the Swift packages) from a test result
# bundle: the total, then every source file from the least covered one.
#
# Usage: ci_scripts/coverage_report.sh Tests.xcresult >> "$GITHUB_STEP_SUMMARY"

set -eu

RESULT_BUNDLE="$1"
REPORT=$(mktemp)
trap 'rm -f "$REPORT"' EXIT

xcrun xccov view --report --json "$RESULT_BUNDLE" > "$REPORT"

python3 -I - "$REPORT" <<'EOF'
import json
import os
import sys

with open(sys.argv[1]) as report_file:
    report = json.load(report_file)

targets = [target for target in report["targets"] if target["name"].endswith(".app")]
if not targets:
    print("No code coverage for the app in the test results.")
    sys.exit(0)


def percent(covered, executable):
    return 100 * covered / executable if executable else 0


for target in targets:
    files = [entry for entry in target["files"] if entry["executableLines"] > 0]
    covered = sum(entry["coveredLines"] for entry in files)
    executable = sum(entry["executableLines"] for entry in files)
    print(f"## Code coverage of {target['name']}: {percent(covered, executable):.1f}%")
    print()
    print(f"{covered} of {executable} executable lines, in {len(files)} files.")
    print()
    print("<details><summary>Coverage by file</summary>")
    print()
    print("| File | Coverage | Covered lines | Executable lines |")
    print("|---|---:|---:|---:|")
    root = os.environ.get("GITHUB_WORKSPACE", "")
    for entry in sorted(files, key=lambda entry: (entry["lineCoverage"], -entry["executableLines"])):
        path = entry["path"]
        if root and path.startswith(root + "/"):
            path = path[len(root) + 1:]
        print(f"| `{path}` | {100 * entry['lineCoverage']:.1f}% | {entry['coveredLines']} | {entry['executableLines']} |")
    print()
    print("</details>")
    print()
EOF
