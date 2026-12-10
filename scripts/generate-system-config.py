#!/usr/bin/env python3
"""Generate defaults/system-config.json from Config.qml's typed defaults.

Dev-only: never run inside the shell. Literal default expressions are evaluated
with Node because JS object/array literals are not valid JSON. Expressions that
depend on runtime objects (Directories.*, template strings, method calls) are
skipped; those keys keep their QML defaults and are not user-editable JSON.
"""

import argparse
import json
import re
import subprocess
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SOURCE = ROOT / "modules/common/Config.qml"
OUTPUT = ROOT / "defaults/system-config.json"

PROP = re.compile(r"^\s*property\s+(?:list<[^>]+>|[A-Za-z_]\w*)\s+([A-Za-z_]\w*)\s*:\s*(.*)$")
JSON_OBJECT = re.compile(r"^\s*property\s+JsonObject\s+([A-Za-z_]\w*)\s*:\s*JsonObject\s*\{")

# Typed defaults whose value comes from the machine (e.g. XDG directories)
# cannot be committed as a literal: the user file would replay that machine's
# path forever. Store a stable marker instead; Config.applyValues() ignores it
# so the typed QML default stays authoritative at runtime.
RUNTIME_MARKERS = {
    # Legacy marker for the plain Videos folder (pre-Screencasts default).
    'Directories.videos.replace("file://","")': "@runtime:Directories.videos",
    '`${Directories.videos.replace("file://","")}/Screencasts`': "@runtime:Directories.videos/Screencasts",
    '`${Directories.pictures.replace("file://","")}/Screenshots`': "@runtime:Directories.pictures/Screenshots",
}


def strip_comment(text):
    out, quote = [], None
    i = 0
    while i < len(text):
        ch = text[i]
        if quote:
            out.append(ch)
            if ch == "\\" and i + 1 < len(text):
                out.append(text[i + 1])
                i += 2
                continue
            if ch == quote:
                quote = None
        elif ch in "\"'":
            quote = ch
            out.append(ch)
        elif ch == "/" and i + 1 < len(text) and text[i + 1] == "/":
            break
        else:
            out.append(ch)
        i += 1
    return "".join(out).strip()


def evaluate(expressions):
    if not expressions:
        return {}
    script = r"""
const values = JSON.parse(process.argv[1]);
const out = {};
for (const [key, expr] of Object.entries(values)) {
  try {
    out[key] = { ok: true, value: eval("(" + expr + ")") };
  } catch (e) {
    out[key] = { ok: false };
  }
}
process.stdout.write(JSON.stringify(out));
"""
    result = subprocess.run(
        ["node", "-e", script, json.dumps(expressions)],
        check=True, capture_output=True, text=True,
    )
    return json.loads(result.stdout)


def balance(text):
    """How many (), [] and {} are still open in a value expression.

    Strings and `//` comments are ignored, so a brace in a prompt or a URL
    cannot end a block early.
    """
    curly = square = paren = 0
    quote = None
    escaped = False
    index = 0
    while index < len(text):
        char = text[index]
        if quote is not None:
            if escaped:
                escaped = False
            elif char == "\\":
                escaped = True
            elif char == quote:
                quote = None
        elif char in "\"'":
            quote = char
        elif char == "/" and index + 1 < len(text) and text[index + 1] == "/":
            break
        elif char == "{":
            curly += 1
        elif char == "}":
            curly -= 1
        elif char == "[":
            square += 1
        elif char == "]":
            square -= 1
        elif char == "(":
            paren += 1
        elif char == ")":
            paren -= 1
        index += 1
    return curly, square, paren


def parse(source):
    stack = [{}]
    depths = [0]
    depth = 0
    started = False
    expressions = {}
    pending = []
    lines = source.splitlines()
    index = 0
    while index < len(lines):
        line = lines[index]
        index += 1
        if not started:
            if re.match(r"^\s*JsonAdapter\s*\{", line):
                started = True
                depth = 1
            continue
        match = JSON_OBJECT.match(line)
        if match:
            node = {}
            stack[-1][match.group(1)] = node
            depth += 1
            stack.append(node)
            depths.append(depth)
            continue
        match = PROP.match(line)
        if match and not match.group(2).endswith("{"):
            # A value may span several lines (arrays and object literals do).
            # Accumulate until its (), [] and {} close, stripping comments per
            # line so an inline comment cannot leak into the evaluated value.
            expr = strip_comment(match.group(2))
            curly, square, paren = balance(expr)
            while (curly > 0 or square > 0 or paren > 0) and index < len(lines):
                more = strip_comment(lines[index])
                index += 1
                expr += "\n" + more
                add_curly, add_square, add_paren = balance(more)
                curly += add_curly
                square += add_square
                paren += add_paren
            expr = expr.strip()
            if expr in RUNTIME_MARKERS:
                expr = json.dumps(RUNTIME_MARKERS[expr])
            if expr:
                item = str(len(pending))
                pending.append((stack[-1], match.group(1), expr))
                expressions[item] = expr
            # Braces in a property value belong to the literal, never to a
            # JsonObject block; do not let them change the block depth.
            continue
        # A plain line (a closing brace or a comment): only block braces here.
        clean = strip_comment(line)
        depth += clean.count("{") - clean.count("}")
        while len(stack) > 1 and depth < depths[-1]:
            stack.pop()
            depths.pop()
    values = evaluate(expressions)
    for item, (target, key, expr) in enumerate(pending):
        result = values.get(str(item), {})
        if result.get("ok"):
            target[key] = result["value"]
    return stack[0]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--source", type=Path, default=SOURCE)
    parser.add_argument("--out", type=Path, default=OUTPUT)
    args = parser.parse_args()
    data = parse(args.source.read_text(encoding="utf-8"))
    args.out.write_text(
        json.dumps(data, indent=2, ensure_ascii=False) + "\n",
        encoding="utf-8",
    )
    print(f"wrote {args.out} ({len(data)} top-level sections)")


if __name__ == "__main__":
    main()
