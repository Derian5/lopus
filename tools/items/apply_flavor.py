"""Applies tools/items/flavor_text.json to item and ability resources.

Items: display_name and description (flavour) are replaced.
Abilities: display_name is replaced; the flavour line is appended to the mechanical
description template as "\n[lore]...[/lore]" (AbilityText styles it, plain() strips it).
Idempotent: an existing [lore] line is replaced, not duplicated.
Every content generator runs this last, so regenerating content keeps the names.
Usage: python tools/items/apply_flavor.py [--check]
"""
import glob
import json
import os
import re
import sys

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
DATA = os.path.join(os.path.dirname(__file__), "flavor_text.json")
FOLDERS = ["content/demo/items", "content/demo/job_items", "content/demo/abilities"]
LORE = re.compile(r"\n\[lore\].*?\[/lore\]", re.S)


def tres_escape(text):
    return text.replace("\\", "\\\\").replace('"', '\\"')


def tres_unescape(text):
    return text.replace('\\"', '"').replace("\\\\", "\\")


def set_field(section, key, value):
    pattern = re.compile(r'^%s = "((?:[^"\\]|\\.)*)"' % key, re.M | re.S)
    line = '%s = "%s"' % (key, tres_escape(value))
    if pattern.search(section):
        return pattern.sub(lambda _m: line, section, count=1)
    return section.replace("\n", "\n" + line + "\n", 1)


def get_field(section, key):
    match = re.search(r'^%s = "((?:[^"\\]|\\.)*)"' % key, section, re.M | re.S)
    return tres_unescape(match.group(1)) if match else ""


def main():
    data = {k: v for k, v in json.load(open(DATA, encoding="utf-8")).items() if not k.startswith("_")}
    seen = set()
    changed = 0
    for folder in FOLDERS:
        for path in sorted(glob.glob(os.path.join(ROOT, folder, "**", "*.tres"), recursive=True)):
            text = open(path, encoding="utf-8").read()
            if "\n[resource]\n" not in text:
                continue
            head, section = text.split("\n[resource]\n", 1)
            match = re.search(r'^id = &"([^"]+)"', section, re.M)
            if not match or match.group(1) not in data:
                continue
            content_id = match.group(1)
            entry = data[content_id]
            seen.add(content_id)
            new = set_field(section, "display_name", entry["name"])
            if content_id.startswith("item."):
                new = set_field(new, "description", entry["desc"])
            else:
                base = LORE.sub("", get_field(new, "description")).rstrip()
                new = set_field(new, "description", base + "\n[lore]" + entry["lore"] + "[/lore]")
            if new != section:
                changed += 1
                if "--check" not in sys.argv:
                    open(path, "w", encoding="utf-8", newline="\n").write(head + "\n[resource]\n" + new)
    missing = sorted(set(data) - seen)
    print("flavor: %d resources updated, %d entries, %d not found %s" % (changed, len(data), len(missing), missing))


if __name__ == "__main__":
    main()
