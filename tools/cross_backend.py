"""Compare actual public reports from an independent consumer with the Node CLI."""

import json
from pathlib import Path
import shutil
import subprocess
import hashlib
import re
import sys
from report_checks import read_report, same_report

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


def check_consumer(work, app, source=ROOT, *, backends=("wasm-gc", "js")):
    if app != work / "consumer":
        raise ValueError("Run the documented example in the consumer directory")
    doc = (source / "docs/consumer.md").read_text(encoding="utf8")
    sections = re.findall(r"^### `([^`]+)`\n\n```\w+\n(.*?)^```", doc, re.M | re.S)
    blocks = dict(sections)
    if len(blocks) != len(sections):
        raise ValueError("Duplicate consumer file in the example")
    required = {"moon.work", "consumer/moon.mod", "consumer/moon.pkg", "consumer/main.mbt"}
    if blocks.keys() != required:
        raise ValueError("Expected exactly the four documented consumer files")
    if blocks["moon.work"].strip() != 'members = ["library", "consumer"]':
        raise ValueError("The consumer must reference the sibling library")
    manifest = (work / "library" / "moon.mod").read_text(encoding="utf8")
    fields = re.findall(r'^(name|version) = "([^"]+)"$', manifest, re.M)
    identity = dict(fields)
    if len(fields) != 2 or identity.keys() != {"name", "version"}:
        raise ValueError("Expected a named, versioned local library")
    module, version = identity["name"], identity["version"]
    dependency = f'import {{ "{module}@{version}" }}'
    start = '\n'.join(blocks["consumer/moon.mod"].splitlines()[:2])
    install = f"```text\n{start}\n```\n\n```sh\nmoon add {module}@{version}\n```"
    for path in ("README.md", "README.zh-CN.md", "docs/consumer.md"):
        if install not in (source / path).read_text(encoding="utf8"):
            raise ValueError(f"{path} disagrees with the registry example")
    if blocks["consumer/moon.mod"].splitlines() != [
        'name = "example/consumer"', 'version = "0.1.0"', dependency
    ]:
        raise ValueError("The example must depend only on this library version")
    if blocks["consumer/moon.pkg"].splitlines() != [
        f'import {{ "{module}" }}', 'pkgtype(kind: "executable")'
    ]:
        raise ValueError("Import this library from the example executable")
    for name, text in blocks.items():
        (work / name).write_bytes(text.encode("utf8"))
    for backend in backends:
        p = subprocess.run(["moon", "run", ".", "--target", backend, "--release", "--frozen"],
                           cwd=app, check=True, stdout=subprocess.PIPE, timeout=180)
        if p.stdout.splitlines() != [b"true", b"true"]:
            raise RuntimeError((backend, "documented consumer did not match", p.stdout[:150]))
        print(f"PASS consumer example from docs/consumer.md ({backend})")


def check(include_demo=False):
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
    check_consumer(work, app)
    from_page = {}
    if include_demo:
        subprocess.run(["node", "tools/build_demo.mjs"], cwd=ROOT, check=True, timeout=60)
        rows = subprocess.check_output(["node", "tools/test_demo.mjs", "--cases"],
                                       cwd=ROOT, timeout=210).splitlines()
        if len(rows) != 47:
            raise RuntimeError(("wrong number of inline comparisons", len(rows)))
        for i, line in enumerate(rows):
            item = read_report(line)
            raw = json.dumps(item["input"], separators=(",", ":"))
            label = f"page-{i}"
            cases.append((label, raw, 0))
            from_page[label] = item["report"]
    wire = {raw for _, raw, _ in cases}
    canonical = {json.dumps(read_report(raw), sort_keys=True, separators=(",", ":"))
                 for _, raw, status in cases if status == 0}
    print(f"PASS input inventory: {len(cases)} runs, {len(wire)} distinct byte strings, "
          f"{len(canonical)} distinct valid JSON values after sorting object keys")
    code = ["fn main {"]
    expected = []
    for label, raw, status in cases:
        # Use quoted ASCII chunks, including literal backslashes. Never interpret input as code.
        chunks = [json.dumps(raw[i:i + 1024]) for i in range(0, len(raw), 1024)]
        code.append('  println(@batchwitness.audit_json([' + ",\n    ".join(chunks) + '].join("")))')
        if label in from_page:
            # The inline harness already compared this exact view against the CLI.
            expected.append(from_page[label])
            continue
        p = subprocess.run(["node", "tools/batchwitness.mjs", "-"], cwd=ROOT,
                           input=raw.encode("ascii"), capture_output=True, timeout=60)
        if p.returncode != status or p.stderr:
            raise RuntimeError((label, p.returncode, p.stderr[:500], p.stdout[:180]))
        expected.append(read_report(p.stdout))
    (app / "main.mbt").write_text("\n".join(code) + "\n}\n", encoding="ascii")
    for backend in ("wasm-gc", "js"):
        result = subprocess.run(["moon", "run", ".", "--release", "--target", backend],
                                cwd=app, check=True, stdout=subprocess.PIPE, timeout=240)
        reports = [read_report(line) for line in result.stdout.splitlines() if line.strip()]
        if len(reports) != len(expected):
            raise RuntimeError((backend, "wrong number of reports", len(reports)))
        for (label, _, _), want, got in zip(cases, expected, reports, strict=True):
            if not same_report(want, got):
                raise RuntimeError((backend, label, "report differs from CLI"))
        print(f"Downstream {backend}: {len(reports)} complete reports match the CLI")


if __name__ == "__main__":
    check(include_demo="--with-demo" in sys.argv)
