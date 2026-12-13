#!/usr/bin/env python3
"""Renames local variables / parameters that GDScript reports as shadowing something.

  tools/fix_shadows.py show  lint.txt            print every reported declaration line
  tools/fix_shadows.py apply lint.txt map.json   rename; map.json: {"scripts/x.gd:123": "new_name", ...}
                                                 (a key without a line number renames every hit of that name in the file)

The scope of a rename is the enclosing function, from the declaration line to the end of the function.
Member accesses (obj.name) and string literals are left alone.
"""
import json, re, sys

HIT = re.compile(r'^\(res://([^:]+):(\d+)\) :: The ([a-z ]+?) "([^"]+)"')
STR = re.compile(r'("(?:[^"\\]|\\.)*"|\'(?:[^\'\\]|\\.)*\')')


def hits(path):
    seen = {}
    for line in open(path):
        m = HIT.match(line)
        if m:
            seen[(m.group(1), int(m.group(2)))] = m.group(4)
    return sorted((f, l, n) for (f, l), n in seen.items())


def indent_of(s):
    return len(s) - len(s.lstrip("\t"))


def func_range(lines, decl):
    """(start, end) 0-based inclusive of the function holding line index `decl`."""
    if re.match(r'\s*(static\s+)?func\s', lines[decl]):
        start = decl
    else:
        start = decl
        while start >= 0:
            s = lines[start]
            if re.match(r'\s*(static\s+)?func\s', s) and indent_of(s) < indent_of(lines[decl]):
                break
            start -= 1
        if start < 0:
            start = decl
    base = indent_of(lines[start])
    end = start
    for i in range(start + 1, len(lines)):
        s = lines[i]
        if s.strip() == "" or s.lstrip().startswith("#"):
            continue
        if indent_of(s) <= base:
            break
        end = i
    return start, end


def rename_in(line, old, new):
    parts = STR.split(line)
    pat = re.compile(r'(?<![\w.])' + re.escape(old) + r'(?!\w)')
    for i in range(0, len(parts), 2):
        parts[i] = pat.sub(new, parts[i])
    return "".join(parts)


def main():
    cmd, lint = sys.argv[1], sys.argv[2]
    found = hits(lint)
    if cmd == "show":
        for f, l, n in found:
            print(f"{f}:{l}  {n:10s} | {open(f).read().splitlines()[l-1].strip()}")
        return
    mapping = json.load(open(sys.argv[3]))
    by_file = {}
    for f, l, n in found:
        new = mapping.get(f"{f}:{l}") or mapping.get(f"{f}:{n}") or mapping.get(n)
        if new:
            by_file.setdefault(f, []).append((l, n, new))
    for f, items in by_file.items():
        lines = open(f).read().split("\n")
        for l, n, new in sorted(items, reverse=True):
            a, b = func_range(lines, l - 1)
            for i in range(l - 1, b + 1):
                lines[i] = rename_in(lines[i], n, new)
            print(f"{f}:{l} {n} -> {new}  (lines {l}-{b+1})")
        open(f, "w").write("\n".join(lines))


main()
