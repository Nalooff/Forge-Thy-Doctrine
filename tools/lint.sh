#!/usr/bin/env bash
# Lint every script of the project: prints each GDScript error / shadowing warning once, with file and line.
# Usage: tools/lint.sh [godot-binary]   (default: godot)
GODOT="${1:-godot}"
cd "$(dirname "$0")/.."
status=0
while IFS= read -r f; do
	out=$(timeout 60 "$GODOT" --headless --path . --script res://tools/lint_one.gd -- "res://$f" 2>&1 \
		| awk '/(Parse|Compile) Error/ {msg=$0; getline loc; print loc " :: " msg}' \
		| grep -v "depended scripts" | sed -E 's/^\s*at: GDScript::reload //; s/SCRIPT ERROR: (Parse|Compile) Error: //' | sort -u)
	if [ -n "$out" ]; then echo "$out"; status=1; fi
done < <(find scripts tests tools -name '*.gd' | sort)
[ $status -eq 0 ] && echo "lint: clean"
exit $status
