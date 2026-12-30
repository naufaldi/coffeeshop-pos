#!/usr/bin/env python3
"""Find an Android uiautomator node and print its tap centre.

Usage:
  find_node.py <dump.xml> <query> [--desc] [--class-required android.widget.EditText]
               [--contains]

Matching uses the node's text (or content-desc with --desc), exact by
default. Clickable matches win, then the largest bounds: a label inside a
button reports the button's own node as clickable with the same text, and
a price label elsewhere on the card should not shadow the tile tap.
Prints "<cx> <cy> <bounds>" or exits 1 when nothing matches.
"""

import argparse
import re
import sys
import xml.etree.ElementTree as ET

BOUNDS = re.compile(r"\[(\d+),(\d+)\]\[(\d+),(\d+)\]")


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("dump")
    parser.add_argument("query")
    parser.add_argument("--desc", action="store_true")
    parser.add_argument("--contains", action="store_true")
    parser.add_argument("--any", action="store_true", help="match any value")
    parser.add_argument("--class-required", default="")
    args = parser.parse_args()

    with open(args.dump, encoding="utf-8") as f:
        tree = ET.parse(f)
    attr = "content-desc" if args.desc else "text"
    best = None
    for node in tree.iter("node"):
        if args.class_required and node.get("class") != args.class_required:
            continue
        value = node.get(attr) or ""
        if args.any:
            pass
        elif args.contains:
            if args.query not in value:
                continue
        elif value != args.query:
            continue
        bounds = BOUNDS.match(node.get("bounds") or "")
        if not bounds:
            continue
        x1, y1, x2, y2 = (int(v) for v in bounds.groups())
        area = (x2 - x1) * (y2 - y1)
        ranking = (node.get("clickable") == "true", area)
        if best is None or ranking > best[0]:
            best = (ranking, (x1 + x2) // 2, (y1 + y2) // 2, node.get("bounds"))
    if best is None:
        sys.exit(1)
    _, cx, cy, bounds = best
    print(f"{cx} {cy} {bounds}")


if __name__ == "__main__":
    main()
