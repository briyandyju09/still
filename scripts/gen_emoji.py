#!/usr/bin/env python3
"""Build Apps/Relay/Resources/slack-emoji.json from iamcal/emoji-data (MIT).

iamcal/emoji-data is the shortcode set Slack uses, so `:thumbsup:`, `:+1:` and
`:white_check_mark:` all resolve the way they do in Slack.

    curl -sL -o /tmp/emoji.json https://raw.githubusercontent.com/iamcal/emoji-data/master/emoji.json
    python3 scripts/gen_emoji.py /tmp/emoji.json

Output:
    {"map": {"shortcode": "glyph", ...},
     "picker": [["Smileys & People", ["grinning", ...]], ...]}

`picker` only lists emoji that iOS 15.0 can draw (Emoji 13.1 and older),
in Slack's category order. `map` keeps everything, so newer emoji still turn
into a glyph (it shows as tofu on older iOS rather than as `:name:`).
"""
import json
import os
import sys

CATEGORIES = [
    ("Smileys & Emotion", "Smileys & People"),
    ("People & Body", "Smileys & People"),
    ("Animals & Nature", "Animals & Nature"),
    ("Food & Drink", "Food & Drink"),
    ("Activities", "Activities"),
    ("Travel & Places", "Travel & Places"),
    ("Objects", "Objects"),
    ("Symbols", "Symbols"),
    ("Flags", "Flags"),
]


def glyph(unified: str) -> str:
    return "".join(chr(int(part, 16)) for part in unified.split("-"))


def version(v) -> float:
    try:
        return float(v)
    except (TypeError, ValueError):
        return 99.0


def main(src: str) -> None:
    with open(src, encoding="utf-8") as f:
        data = json.load(f)

    mapping = {}
    groups = {}
    for e in sorted(data, key=lambda e: e.get("sort_order", 0)):
        g = glyph(e["unified"])
        for name in e.get("short_names", []):
            mapping.setdefault(name, g)
        cat = e.get("category")
        if cat == "Component" or version(e.get("added_in")) > 13.1:
            continue
        label = dict(CATEGORIES).get(cat)
        if label:
            groups.setdefault(label, []).append(e["short_name"])

    order = []
    for _, label in CATEGORIES:
        if label not in order:
            order.append(label)
    picker = [[label, groups.get(label, [])] for label in order]

    here = os.path.dirname(os.path.abspath(__file__))
    out = os.path.join(here, "..", "Apps", "Relay", "Resources", "slack-emoji.json")
    os.makedirs(os.path.dirname(out), exist_ok=True)
    with open(out, "w", encoding="utf-8") as f:
        json.dump({"map": mapping, "picker": picker}, f, ensure_ascii=False, separators=(",", ":"), sort_keys=True)
    print(f"{len(mapping)} shortcodes, {sum(len(n) for _, n in picker)} in picker -> {os.path.normpath(out)}")


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else "/tmp/emoji.json")
