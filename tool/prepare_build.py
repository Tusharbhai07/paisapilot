#!/usr/bin/env python3
"""Sets the app version and bundles the current tax rules before a build.

Usage: python3 tool/prepare_build.py 1.2.0 42
Used by .github/workflows/release.yml (Android and macOS jobs). Plain Python
so it behaves the same on Linux and macOS (their sed -i flags differ).
"""
import re
import sys
from pathlib import Path

if len(sys.argv) != 3:
    sys.exit("usage: prepare_build.py VERSION BUILD_NUMBER")
version, build = sys.argv[1], sys.argv[2]
if not re.fullmatch(r"\d+\.\d+\.\d+", version):
    sys.exit("Version must look like 1.2.0")
if not build.isdigit():
    sys.exit("Build number must be a whole number")

root = Path(__file__).resolve().parent.parent


def sub(path, pattern, repl):
    p = root / path
    text = p.read_text()
    new, n = re.subn(pattern, repl, text, count=1, flags=re.MULTILINE)
    if n != 1:
        sys.exit(f"Could not find {pattern!r} in {path}")
    p.write_text(new)


sub("pubspec.yaml", r"^version:.*$", f"version: {version}+{build}")
sub("lib/config.dart", r"kAppVersion = '[^']*'", f"kAppVersion = '{version}'")

# Bundle current rules into lib/rules.dart
rules_dart = root / "lib/rules.dart"
src = rules_dart.read_text()
rules = (root / "rules/tax_rules.json").read_text().rstrip()
i = src.index("r'''") + 4
j = src.rindex("''';")
rules_dart.write_text(src[:i] + "\n" + rules + "\n" + src[j:])

print(f"Prepared version {version}+{build}")
