"""Compare actual public reports from an independent consumer with the Node CLI."""

import json
from pathlib import Path
import shutil
import subprocess
import hashlib
import re
import sys
from report_checks import check_comparator, read_report, same_report
from check_impact import check_impact, check_oracle

ROOT = Path(__file__).resolve().parents[1]
INVALID_CODES = {
    "escaped-non-ascii": "invalid_domain", "duplicate": "invalid_json",
    "shape": "unknown_semantics", "length": "invalid_domain", "depth": "structure_limit",
    "empty": "invalid_json", "form-feed": "invalid_json", "controls": "invalid_json",
}


def samples(*, include_mask=True):
    for path in sorted((ROOT / "examples").glob("*.json")):
        if path.name == "sources.json":
            continue
        raw = path.read_text(encoding="ascii")
        value = json.loads(raw)
        yield path.stem, raw, 0
        value["after"], value["before"] = value["before"], value["after"]
        yield path.stem + "-reverse", json.dumps(value, separators=(",", ":")), 0
    m = json.loads((ROOT / "examples" / "first.json").read_bytes())
    if include_mask:
        # Every one of twelve rows omits a different power-of-two block.
        # This keeps all names shared while producing 4,094 distinct
        # intersections, which complements the repeated-width fixture.
        blocks = []
        for group in range(12):
            blocks.append([f"mask{group}_{i}" for i in range(1 << group)])
        rows = []
        for row in range(12):
            rows.append({"id": f"mask{row}", "items":
                         [name for group, block in enumerate(blocks) if group != row
                          for name in block]})
        yield "mask-diverse", json.dumps({**m, "domain": "mask-diverse",
                                          "before": rows[:8], "after": rows[8:]},
                                         separators=(",", ":")), 0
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
    for label, a, b in [
        ("only-private-loss", ["ab"], ["a"]),
        ("dedup-nine", ["abcdefghh"], ["abcdefg"]),
        ("narrow-retained", ["abcdefghijkl"], ["abcdefgh"]),
        ("retained-tail", ["abcdefghijkl"], ["abcdefghij"]),
        ("opposite-splits", ["bcdefghijkl", "acdefghijkl"], ["abdefghijkl", "abcefghijkl"]),
    ]:
        yield label, json.dumps({**m, **{
            side: [{"id": str(i), "items": list(items)} for i, items in enumerate(seq)]
            for side, seq in (("before", a), ("after", b))}}), 0
    # Longest legal identifiers, written entirely as escaped ASCII.
    token = "U" * 128
    escaped = {**m, "domain": token, "before": [{"id": token, "items": [token]}]}
    yield "escaped-width", json.dumps(escaped).replace(token, r"\u0055" * 128), 0
    yield "escaped-non-ascii", json.dumps({**m, "domain": "\u4e2d"}), 2
    yield "duplicate", '{"a":1,"\\u0061":2}', 2
    yield "shape", json.dumps({**m, "semantics": "exclusive"}), 2
    yield "length", json.dumps({**m, "domain": "z" * 129}), 2
    yield "depth", "[" * 100, 2
    yield "empty", "", 2
    yield "form-feed", "\f", 2
    yield "controls", "\0\b\t\n\v\f\r\x1f\x7f" + r'\"\\\{x}', 2


def literal(chunk):
    # Restrict generated MoonBit source to text, escaped quotes/backslashes
    # and explicit code points. In particular JSON's \f is not portable.
    if not chunk.isascii():
        raise ValueError("expected ASCII wire bytes")
    return '"' + ''.join(f'\\u{ord(c):04x}' if ord(c) < 32 or ord(c) == 127 else
                         '\\' + c if c in '"\\' else c for c in chunk) + '"'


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
    check_comparator()
    check_oracle()
    cases = list(samples(include_mask=not include_demo))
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
                                       cwd=ROOT, timeout=900).splitlines()
        if len(rows) != 47:
            raise RuntimeError(("wrong number of inline comparisons", len(rows)))
        for i, line in enumerate(rows):
            item = read_report(line)
            raw = item["raw"]
            label = f"page-{i}"
            cases.append((label, raw, 0))
            audit, impact = read_report(item["audit"]), read_report(item["impact"])
            if (not same_report(audit, read_report(item["auditText"])) or
                    not same_report(impact, read_report(item["impactText"]))):
                raise RuntimeError((label, "inline engine differs from CLI"))
            from_page[label] = (audit, impact)
    wire = {raw for _, raw, _ in cases}
    canonical = {json.dumps(read_report(raw), sort_keys=True, separators=(",", ":"))
                 for _, raw, status in cases if status == 0}
    print(f"PASS input inventory: {len(cases)} runs, {len(wire)} distinct byte strings, "
          f"{len(canonical)} distinct valid JSON values after sorting object keys")
    code = ["fn main {"]
    expected = []
    checked = 0
    for i, (label, raw, status) in enumerate(cases):
        # Use quoted ASCII chunks, including literal backslashes. Never interpret input as code.
        chunks = [literal(raw[j:j + 1024]) for j in range(0, len(raw), 1024)] or ['""']
        code.append(f'  let input{i} = [' + ",\n    ".join(chunks) + '].join("")')
        code.append(f'  println(Json::string(input{i}).stringify())')
        code.append(f'  println(@batchwitness.audit_json(input{i}))')
        code.append(f'  println(@batchwitness.impact_json(input{i}))')
        if label in from_page:
            # The inline harness already compared this exact view against the CLI.
            audit, impact = from_page[label]
        else:
            pair = []
            for flags in ([], ["--impact"]):
                p = subprocess.run(["node", "tools/batchwitness.mjs", *flags, "-"], cwd=ROOT,
                                   input=raw.encode("ascii"), capture_output=True, timeout=60)
                if p.returncode != status or p.stderr:
                    raise RuntimeError((label, flags, p.returncode, p.stderr[:500], p.stdout[:180]))
                pair.append(read_report(p.stdout))
            audit, impact = pair
        if status == 0:
            check_impact(label, read_report(raw), impact, audit)
            checked += 1
        else:
            for tag, reply in (("report", audit), ("impact", impact)):
                error = {"format": f"batchwitness/{tag}/1", "status": "invalid",
                         "code": INVALID_CODES[label]}
                if not same_report(reply, error):
                    raise RuntimeError((label, tag, "wrong input error"))
        expected.extend([(label, "audit", audit), (label, "impact", impact)])
    print(f"PASS support distribution and witness replay for {checked} valid inputs, two scopes each")
    (app / "main.mbt").write_text("\n".join(code) + "\n}\n", encoding="ascii")
    for backend in ("wasm-gc", "js"):
        result = subprocess.run(["moon", "run", ".", "--release", "--target", backend],
                                cwd=app, check=True, stdout=subprocess.PIPE, timeout=240)
        lines = result.stdout.splitlines()
        if len(lines) != 3 * len(cases):
            raise RuntimeError((backend, "wrong number of downstream outputs", len(lines)))
        reports = []
        for i, (label, raw, _) in enumerate(cases):
            if json.loads(lines[3 * i]) != raw:
                raise RuntimeError((backend, label, "wire bytes changed in the consumer"))
            reports.extend(read_report(s) for s in lines[3 * i + 1:3 * i + 3])
        for (label, protocol, want), got in zip(expected, reports, strict=True):
            if not same_report(want, got):
                raise RuntimeError((backend, label, protocol, "report differs from CLI"))
        print(f"Downstream {backend}: {len(cases)} audit and {len(cases)} impact reports match the CLI")


if __name__ == "__main__":
    check(include_demo="--with-demo" in sys.argv)
