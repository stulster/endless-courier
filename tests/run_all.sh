#!/bin/sh
# Runs every tests/test_*.gd headlessly; exits non-zero if any file fails.
cd "$(dirname "$0")/.." || exit 1
status=0
for f in tests/test_*.gd; do
	out=$(godot --headless --path . -s "res://$f" 2>&1) || status=1
	printf '%s\n' "$out" | grep -v -e '^Godot Engine' -e '^$'
done
exit $status
