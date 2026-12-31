"""Local release checks. Requires MoonBit, Node 20+ and Python 3.11+ only."""
from pathlib import Path
import os
import re
import subprocess
import sys
from report_checks import check_comparator, read_report, same_report

ROOT = Path(__file__).resolve().parents[1]


def run(*args, collect=False):
    print("+", " ".join(args), flush=True)
    p = subprocess.run(args, cwd=ROOT, timeout=900, check=True,
                       stdout=subprocess.PIPE if collect else None)
    return p.stdout


def interfaces():
    found = {}
    for folder, dirs, files in os.walk(ROOT):
        dirs[:] = [d for d in dirs if not d.startswith(".") and d not in
                   ("_build", "target", "node_modules", "__pycache__")]
        for name in files:
            if name.endswith(".mbti"):
                p = Path(folder) / name
                found[str(p.relative_to(ROOT))] = p.read_bytes().replace(b"\r\n", b"\n")
    return found


def check_docs():
    docs = [ROOT / "README.md", ROOT / "README.zh-CN.md",
            ROOT / "examples/README.md", *(ROOT / "docs").glob("*.md")]
    count = 0
    for doc in docs:
        text = doc.read_text(encoding="utf8")
        for ref in re.findall(r"\]\(([^\s)]+)\)", text):
            if ref.startswith(("https://", "http://")):
                continue
            relative, _, anchor = ref.partition("#")
            path = (doc.parent / relative).resolve() if relative else doc
            if not path.is_relative_to(ROOT) or not path.is_file():
                raise RuntimeError((doc.name, "missing local reference", ref))
            if anchor:
                titles = re.findall(r"^#+ (.*)$", path.read_text(encoding="utf8"), re.M)
                ids = [re.sub(r"[^\w -]", "", s.lower()).replace(" ", "-") for s in titles]
                if anchor not in ids:
                    raise RuntimeError((doc.name, "missing heading", ref))
            count += 1
    commands = ["moon build --target js --release",
                "node tools/batchwitness.mjs examples/first.json", "node tools/build_demo.mjs"]
    for doc in docs[:2]:
        if "\n".join(commands) not in doc.read_text(encoding="utf8"):
            raise RuntimeError((doc.name, "quick start differs"))
    print(f"PASS {count} local links and both quick starts")


def main():
    if sys.version_info < (3, 11):
        raise SystemExit("Python 3.11 or later is required.")
    versions = run("moon", "version", "--all", collect=True).decode("utf8", "replace")
    print(versions.strip())
    if "1.0.0-rc3+59b6157b9" not in versions:
        print("This compiler differs from the tested build. See docs/verification.md for pins.",
              file=sys.stderr)
    check_comparator()
    check_docs()
    if int(run("node", "-p", "process.versions.node.split('.')[0]", collect=True)) < 20:
        raise SystemExit("Node.js 20 or later is required.")
    run("moon", "fmt", "--check")
    before = interfaces()
    reports = []
    for backend in ("wasm-gc", "js"):
        run("moon", "info", "--target", backend)
        if not before or interfaces() != before:
            raise SystemExit(f"Generated interfaces changed on {backend}. Review the diff.")
        run("moon", "check", "--target", backend, "--deny-warn")
        run("moon", "test", "--target", backend)
        run("moon", "build", "--target", backend)
        run("moon", "build", "--release", "--target", backend)
        run("moon", "test", "--release", "--target", backend)
        reports.append(read_report(run("moon", "run", "cmd/demo", "--release",
                                       "--target", backend, collect=True)))
    expected = read_report(run("node", "tools/batchwitness.mjs", "examples/first.json", collect=True))
    if any(not same_report(r, expected) for r in reports) or expected["relation"] != "reduced":
        raise SystemExit("The demo does not match the first fixture.")
    run("node", "tools/test_cli.mjs")
    run("node", "tools/test_impact.mjs")
    run(sys.executable, "-B", "tools/test_extract.py")
    run(sys.executable, "-B", "tools/check_examples.py")
    run(sys.executable, "-B", "tools/cross_backend.py", "--with-demo")
    print("All checks passed. Open _build/batchwitness.html in a browser.")


if __name__ == "__main__":
    main()
