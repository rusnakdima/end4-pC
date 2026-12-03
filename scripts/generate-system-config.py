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


def parse(source):
    stack = [{}]
    started = False
    expressions = {}
    pending = []
    for line in source.splitlines():
        if not started:
            if re.match(r"^\s*JsonAdapter\s*\{", line):
                started = True
            continue
        match = JSON_OBJECT.match(line)
        if match:
            node = {}
            stack[-1][match.group(1)] = node
            stack.append(node)
            continue
        match = PROP.match(line)
        if match:
            key, raw = match.groups()
            expr = strip_comment(raw)
            if expr.endswith("{"):
                continue
            if expr:
                index = str(len(pending))
                pending.append((stack[-1], key, expr))
                expressions[index] = expr
        # Braces inside quoted strings/comments are ignored by strip_comment.
        clean = strip_comment(line)
        for _ in range(clean.count("}")):
            if len(stack) > 1:
                stack.pop()
        if clean.count("{") > clean.count("}"):
            # Nested non-JsonObject objects are part of an expression, not a
            # new config section; no stack change needed here.
            pass
    values = evaluate(expressions)
    for index, (target, key, expr) in enumerate(pending):
        result = values.get(str(index), {})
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
