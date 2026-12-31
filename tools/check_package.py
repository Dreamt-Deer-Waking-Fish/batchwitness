"""Check the local registry archive from a Git checkout, without publishing."""
from collections import Counter
from pathlib import Path
import os
import stat
import subprocess
import sys
import tempfile
import zipfile


ROOT = Path(__file__).resolve().parents[1]
REPOSITORY_ONLY = {".gitattributes", ".gitignore", ".github/workflows/ci.yml"}


def tracked():
    if any((d / "moon.work").exists() for d in (ROOT, *ROOT.parents)):
        raise ValueError("Use a standalone checkout outside any Moon workspace")
    try:
        prefix = subprocess.check_output(
            ["git", "rev-parse", "--show-prefix"], cwd=ROOT, timeout=30,
            stderr=subprocess.PIPE
        )
    except (FileNotFoundError, subprocess.CalledProcessError) as exc:
        raise ValueError("Expected a Git checkout. Run tools/verify.py in a source archive.") from exc
    if prefix.rstrip(b"\r\n"):
        raise ValueError("Run this check from a standalone Git checkout")
    status = subprocess.check_output(
        ["git", "status", "--porcelain", "--untracked-files=all"], cwd=ROOT, timeout=30
    )
    if status:
        raise ValueError("Package verification requires a clean Git checkout")
    raw = subprocess.check_output(
        ["git", "ls-files", "-z", "--"], cwd=ROOT, timeout=30
    )
    names = {s.decode("utf-8") for s in raw.split(b"\0") if s}
    missing = REPOSITORY_ONLY.difference(names)
    if missing:
        raise ValueError(f"Missing repository files in Git: {sorted(missing)}")
    for name in names:
        path = ROOT / name
        if (not path.is_file() or path.resolve() != path or
                any(f.is_symlink() for f in (path, *path.parents) if f.is_relative_to(ROOT))):
            raise ValueError(f"Expected a regular source file: {name}")
    return names - REPOSITORY_ONLY


def unpack(archive, library, expected):
    """Write archive bytes only after comparing each entry with the checkout."""
    with zipfile.ZipFile(archive) as z:
        names = z.namelist()
        counts = Counter(n.casefold() for n in names)
        conflicts = sorted({n for n in names if counts[n.casefold()] > 1})
        if conflicts:
            raise ValueError(f"Duplicate or case-colliding archive entries: {conflicts}")
        if set(names) != expected:
            raise ValueError(f"Unexpected, extra or missing archive entries: {sorted(set(names) ^ expected)}")
        for item in z.infolist():
            name = item.filename
            target = library / name
            if (not target.resolve().is_relative_to(library) or ":" in name or
                    "\\" in name or stat.S_ISLNK(item.external_attr >> 16)):
                raise ValueError(f"Invalid package path: {name}")
            original = (ROOT / name).read_bytes()
            if item.file_size != len(original):
                raise ValueError(f"Package size differs from the checkout: {name}")
            data = z.read(item)
            if data != original:
                raise ValueError(f"Package bytes differ from the checkout: {name}")
            target.parent.mkdir(parents=True, exist_ok=True)
            with target.open("xb") as out:
                out.write(data)
    print(f"PASS {len(expected)} package files match the checkout", flush=True)


def main():
    # Keep helper bytecode out of the archive even if called without -B.
    sys.dont_write_bytecode = True
    from cross_backend import check_consumer

    expected = tracked()
    with tempfile.TemporaryDirectory(prefix="batchwitness-") as work:
        tmp = Path(work).resolve()
        if tmp.is_relative_to(ROOT) or any((p / "moon.work").exists() for p in tmp.parents):
            raise ValueError("Choose a temporary directory outside the checkout and any Moon workspace")
        build = tmp / "build"
        library = tmp / "standalone" / "library"
        subprocess.run(["moon", "package", "--frozen", "--target-dir", str(build)],
                       cwd=ROOT, check=True, timeout=300)
        archives = list((build / "publish").glob("*.zip"))
        if len(archives) != 1 or not archives[0].is_file() or archives[0].is_symlink():
            raise ValueError("Expected one archive from moon package")
        unpack(archives[0], library, expected)
        # Run the same entry point without the parent checkout or a moon.work.
        env = dict(os.environ)
        env.pop("PYTHONPATH", None)
        subprocess.run([sys.executable, "-B", "tools/verify.py"], cwd=library,
                       check=True, env=env, timeout=1800)
        # Each backend gets its own untouched dependency and consumer project.
        for backend in ("wasm-gc", "js"):
            workspace = tmp / ("workspace-" + backend)
            fresh = workspace / "library"
            unpack(archives[0], fresh, expected)
            app = workspace / "consumer"
            app.mkdir()
            if (fresh / "_build").exists():
                raise ValueError("Expected an unbuilt module for the consumer")
            check_consumer(workspace, app, fresh, backends=(backend,))
    if tracked() != expected:
        raise ValueError("The tracked file set changed during verification")
    print("PASS standalone package and cold external consumer on both backends")


if __name__ == "__main__":
    try:
        main()
    except ValueError as exc:
        sys.exit(str(exc))
