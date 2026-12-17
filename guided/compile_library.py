"""Build an index and individually loadable watch resources from a local library."""
import argparse
import json
from pathlib import Path
from xml.etree import ElementTree as ET

PUBLIC = Path(__file__).resolve().parent / "public"
PERSONAL = PUBLIC.parents[1] / "private-flows"
KINDS = {"mace": "MACE", "clubs": "CLUBS", "mudgar": "MUDGAR", "bulava": "BULAVA"}
SIDES = {"both": "TWO_HANDED", "alternate": "ALTERNATING", "left": "LEFT", "right": "RIGHT"}


def check(condition, message):
    if not condition:
        raise ValueError(message)


def text(value, limit=16):
    check(isinstance(value, str) and value.strip() and value.isascii()
          and value.isprintable() and len(value) <= limit, f"Invalid watch text {value!r}")


def compile_library(groups):
    check(isinstance(groups, list) and groups, "Expected at least one workout group")
    resources = ET.Element("resources")
    index = []
    for g, group in enumerate(groups):
        name, kind, qty = group["name"], group["equipment"], group["quantity"]
        text(name)
        check(kind in KINDS and type(qty) is int and (qty == 1 or (qty == 2 and kind == "clubs")), name)
        entries, first = group["workouts"], group.get("first", 0)
        check(isinstance(entries, list) and type(first) is int and 0 <= first < len(entries), name)
        ids, labels = [], set()
        for n, item in enumerate(entries):
            label, summary, steps = item["label"], item["summary"], item["steps"]
            text(label)
            check(label not in labels, f"Duplicate workout in {name}: {label}")
            labels.add(label)
            check(isinstance(summary, list) and len(summary) == 3, label)
            for line in summary:
                text(line)
            check(isinstance(steps, list) and steps, label)
            for pair in steps:
                check(isinstance(pair, list) and len(pair) == 2, label)
                text(pair[0], 14)
                text(pair[1])
            check(item["side"] in SIDES, label)
            # Only explicitly allowed fields can reach the watch.
            data = dict(label=label, summary=summary, steps=steps, side=item["side"])
            for key, low, high in [('sets', 1, 50), ('work', 10, 3600), ('rest', 0, 3600), ('bpm', 5, 240)]:
                if key in item:
                    value = item[key]
                    check(type(value) is int and low <= value <= high, f"{label}: invalid {key}")
                    data[key] = value
            rid = f"Guide{g}_{n}"
            ET.SubElement(resources, "jsonData", id=rid).text = json.dumps(data)
            ids.append("Rez.JsonData." + rid)
        index.append(f'{{:name => {json.dumps(name)}, :kind => Equipment.TYPE_{KINDS[kind]}, '
                     f':qty => {qty}, :first => {first}, :ids => [{", ".join(ids)}]}}')
    sides = ', '.join(f'"{k}" => Movement.SIDE_{v}' for k, v in SIDES.items())
    source = ('import Toybox.Lang;\nmodule Library {\n    const GROUPS = [\n        '
              + ',\n        '.join(index) + '\n    ] as Array<Dictionary>;\n'
              + '    const SIDES = {' + sides + '};\n}\n')
    ET.indent(resources)
    return source, ET.tostring(resources, encoding="unicode")


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--personal", action="store_true")
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args()
    root = PERSONAL if args.personal else PUBLIC
    output = root / "generated" if args.personal else root
    source, xml = compile_library(json.loads((root / "library.json").read_text()))
    for path, content in [(output / "source/Library.mc", source),
                          (output / "resources/library.xml", xml + "\n")]:
        if args.check:
            check(path.read_text() == content, f"Stale catalogue file: {path}")
        else:
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text(content)
