"""Compare actual public reports from an independent consumer with the Node CLI."""

import json
from pathlib import Path
import shutil
import subprocess
import hashlib

ROOT = Path(__file__).resolve().parents[1]


def samples():
    for path in sorted((ROOT / "examples").glob("*.json")):
        if path.name == "sources.json":
            continue
        raw = path.read_text(encoding="ascii")
        value = json.loads(raw)
        yield path.stem, raw, 0
        value["after"], value["before"] = value["before"], value["after"]
        yield path.stem + "-reverse", json.dumps(value, separators=(",", ":")), 0
    m = json.loads((ROOT / "examples" / "first.json").read_bytes())
    for label, after in [("no-target", []), ("vacant", [{"id": "z", "items": []}])]:
        yield label, json.dumps({**m, "after": after}), 0
    yield "punctuation", json.dumps({**m, "after": [{"id": "$", "items": [":", "\\", '"', "#", ";"]}]}), 0
    yield "shared", json.dumps({**m, "before": [{"id": "a", "items": ["a", "c"]},
        {"id": "b", "items": ["b", "c"]}], "after": [{"id": "x", "items": ["a", "b"]},
        {"id": "y", "items": []}]}), 0
    yield "over-width", json.dumps({**m, "before": [{"id": "a", "items": ["new"]}],
        "after": [{"id": "z", "items": list(map(str, range(4096)))}]}), 0
    yield "multi-loss", json.dumps({**m, "before": [{"id": s, "items": [s]} for s in "ab"],
        "after": [{"id": "x", "items": ["c"]}]}), 0
    yield "escaped-non-ascii", json.dumps({**m, "domain": "\u4e2d"}), 2
    yield "duplicate", '{"a":1,"\\u0061":2}', 2
    yield "shape", json.dumps({**m, "semantics": "exclusive"}), 2
    yield "length", json.dumps({**m, "domain": "z" * 129}), 2
    yield "depth", "[" * 100, 2


def check():
    cases = list(samples())
    (ROOT / "_build").mkdir(exist_ok=True)
    subprocess.run(["moon", "build", "--target", "js", "--release"], cwd=ROOT, check=True, timeout=240)
    # Rebuild in a stable ignored directory. A changed file list gets a fresh
    # location so deleted library files cannot accidentally remain in scope.
    names = sorted(p.name for p in ROOT.glob("*.mbt") if not p.name.endswith(("_test.mbt", "_wbtest.mbt")))
    key = hashlib.sha256(json.dumps(names).encode()).hexdigest()[:16]
    work = ROOT / "_build" / ("downstream-" + key)
    work.mkdir(exist_ok=True)
    lib = work / "library"
    app = work / "consumer"
    lib.mkdir(exist_ok=True)
    app.mkdir(exist_ok=True)
    if any(p.name not in names for p in lib.glob("*.mbt")):
        raise RuntimeError("unexpected source in the consumer build directory")
    for p in [ROOT / "moon.mod", ROOT / "moon.pkg", ROOT / "README.md", ROOT / "LICENSE",
              *ROOT.glob("*.mbt")]:
        if not p.name.endswith(("_test.mbt", "_wbtest.mbt")):
            shutil.copyfile(p, lib / p.name)
    (work / "moon.work").write_text('members = ["library", "consumer"]\n', encoding="ascii")
    (app / "moon.mod").write_text(
        'name = "example/consumer"\nversion = "0.1.0"\n'
        'import { "Dreamt-Deer-Waking-Fish/batchwitness@0.1.0" }\n', encoding="ascii")
    (app / "moon.pkg").write_text(
        'import { "Dreamt-Deer-Waking-Fish/batchwitness" }\npkgtype(kind: "executable")\n',
        encoding="ascii")
    code = ["fn main {"]
    expected = []
    for label, raw, status in cases:
        # Use quoted ASCII chunks, including literal backslashes. Never interpret input as code.
        chunks = [json.dumps(raw[i:i + 1024]) for i in range(0, len(raw), 1024)]
        code.append('  println(@batchwitness.audit_json([' + ",\n    ".join(chunks) + '].join("")))')
        p = subprocess.run(["node", "tools/batchwitness.mjs", "-"], cwd=ROOT,
                           input=raw.encode("ascii"), capture_output=True, timeout=60)
        if p.returncode != status or p.stderr:
            raise RuntimeError((label, p.returncode, p.stderr[:500], p.stdout[:180]))
        expected.append(json.loads(p.stdout))
    (app / "main.mbt").write_text("\n".join(code) + "\n}\n", encoding="ascii")
    for backend in ("wasm-gc", "js"):
        result = subprocess.run(["moon", "run", ".", "--release", "--target", backend],
                                cwd=app, check=True, stdout=subprocess.PIPE, timeout=240)
        reports = [json.loads(line) for line in result.stdout.splitlines() if line.strip()]
        if len(reports) != len(expected):
            raise RuntimeError((backend, "wrong number of reports", len(reports)))
        for (label, _, _), want, got in zip(cases, expected, reports, strict=True):
            if want != got:
                raise RuntimeError((backend, label, "report differs from CLI"))
        print(f"Downstream {backend}: {len(reports)} complete reports match the CLI")


if __name__ == "__main__":
    check()
