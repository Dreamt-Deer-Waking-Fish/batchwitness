"""Exact baseline for already-validated small catalogs. Python 3.11, no packages."""
from pathlib import Path
import json
import sys


def smallest(source, target):
    rows = [set(r["items"]) for r in target]
    full = (1 << len(rows)) - 1
    answers = []
    for row in source:
        names = sorted(set(row["items"]))
        if not names or any(set(names) <= d for d in rows):
            continue
        if not rows:
            answers.append((names[0],))
            continue
        masks = {}
        for name in names:
            m = sum(1 << i for i, d in enumerate(rows) if name not in d)
            if m:
                masks.setdefault(m, name)
        frontier = {0: ()}
        for mask, name in masks.items():
            for state, prefix in list(frontier.items()):
                key, new = state | mask, prefix + (name,)
                old = frontier.get(key)
                if old is None or (len(new), new) < (len(old), old):
                    frontier[key] = new
        answers.append(frontier[full])
    best = min(answers, key=lambda r: (len(r), r), default=None)
    return list(best) if best else None


def changes(payload):
    a, b = payload["before"], payload["after"]
    return {"lost": smallest(a, b), "gained": smallest(b, a)}


if __name__ == "__main__":
    print(json.dumps(changes(json.loads(Path(sys.argv[1]).read_bytes()))))
