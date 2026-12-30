#!/usr/bin/env python3
"""Find an Android uiautomator node and print its tap centre.

Usage:
  find_node.py <dump.xml> <query> [--desc] [--class-required android.widget.EditText]
               [--contains]

Matching uses the node's text or content-desc (Flutter reports visible
labels as content-desc with empty text; --desc restricts to that
attribute), exact by default. Clickable matches win, then the largest
bounds: a label inside a button reports the button's own node as
clickable with the same text, and a price label elsewhere on the card
should not shadow the tile tap.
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
    parser.add_argument("--smallest", action="store_true",
                        help="prefer the smallest clickable match (chip labels)")
    parser.add_argument("--class-required", default="")
    args = parser.parse_args()

    with open(args.dump, encoding="utf-8") as f:
        tree = ET.parse(f)
    attrs = ["content-desc"] if args.desc else ["text", "content-desc"]
    best = None
    for node in tree.iter("node"):
        if args.class_required and node.get("class") != args.class_required:
            continue
        values = [node.get(a) or "" for a in attrs]
        if args.any:
            pass
        elif args.contains:
            if not any(args.query in v for v in values):
                continue
        elif not any(v == args.query for v in values):
            continue
        bounds = BOUNDS.match(node.get("bounds") or "")
        if not bounds:
            continue
        x1, y1, x2, y2 = (int(v) for v in bounds.groups())
        area = (x2 - x1) * (y2 - y1)
        ranking = (node.get("clickable") == "true", -area if args.smallest else area)
        if best is None or ranking > best[0]:
            best = (ranking, (x1 + x2) // 2, (y1 + y2) // 2, node.get("bounds"))
    if best is None:
        sys.exit(1)
    _, cx, cy, bounds = best
    print(f"{cx} {cy} {bounds}")


if __name__ == "__main__":
    main()
