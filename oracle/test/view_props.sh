#!/bin/sh
# Run the diff and highlighter properties. They are built against a library
# directory holding only the modules under test: module lookup loads every
# file in MARCH_LIB_PATH, and the Oracle's own modules would charge their
# capabilities to the test.
set -eu
here="$(cd "$(dirname "$0")/.." && pwd -P)"
MARCH="${MARCH:-$(command -v march || echo "$HOME/.march/bin/march")}"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
cp "$here/lib/diff.march" "$here/lib/highlight.march" "$here/test/view_props.march" "$work/"
cd "$work"
MARCH_LIB_PATH="$work" "$MARCH" --test --compile -o "$work/view_props" view_props.march >"$work/build.log" 2>&1 || {
  grep -v "override-module\|warning generated" "$work/build.log" >&2; exit 1; }
"$work/view_props"
