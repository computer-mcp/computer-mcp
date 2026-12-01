#!/usr/bin/env python3
"""Build and stage the isolated plugin smoke fixture from the pinned Host checkout."""

import argparse
import fcntl
import hashlib
import platform
import re
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
BINARIES = ("computer-mcp", "computer-mcp-execution-bootstrap", "computer-mcp-plugin-smoke")


def require_checkout(revision):
    head = subprocess.check_output(["git", "rev-parse", "HEAD"], cwd=ROOT, text=True).strip()
    status = subprocess.check_output(["git", "status", "--porcelain"], cwd=ROOT, text=True)
    if head != revision or status:
        raise ValueError(f"Provision from a clean Host checkout at {revision} (HEAD is {head}).")


def inventory(directory):
    result = []
    for path in sorted(directory.rglob("*")):
        name = path.relative_to(directory).as_posix()
        if path.is_file() and name != "SHA256SUMS":
            with path.open("rb") as stream:
                digest = hashlib.file_digest(stream, "sha256").hexdigest()
            result.append(f"{digest}  {name}\n")
    return "".join(result)


def provision(revision, cache, scratch):
    destination = cache / f"macos-{platform.machine()}" / revision
    destination.parent.mkdir(parents=True, exist_ok=True)
    # Publish a complete fixture directory once for concurrent users of the same cache entry.
    with (destination.parent / f".{revision}.lock").open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        if destination.exists():
            if ((destination / "host-revision").read_text() != revision + "\n"
                    or (destination / "SHA256SUMS").read_text() != inventory(destination)):
                raise ValueError(f"Host fixture integrity check failed for {destination}.")
            if not all((destination / name).is_file() and (destination / name).stat().st_mode & 0o111
                       for name in BINARIES):
                raise ValueError(f"Host fixture executables are incomplete in {destination}.")
            return destination
        require_checkout(revision)
        command = ["/usr/bin/swift", "build", "--scratch-path", str(scratch),
                   "--force-resolved-versions", "--disable-index-store"]
        for name in BINARIES:
            subprocess.run([*command, "--product", name], cwd=ROOT, stdout=sys.stderr, check=True)
        products = Path(subprocess.check_output([*command, "--show-bin-path"], cwd=ROOT, text=True).strip())
        require_checkout(revision)
        with tempfile.TemporaryDirectory(dir=destination.parent) as temp:
            staged = Path(temp) / "fixture"
            staged.mkdir()
            for name in BINARIES:
                shutil.copy2(products / name, staged / name)
            shutil.copyfile(ROOT / "Scripts/verify-package-smoke.py", staged / "verify-package.py")
            for bundle in products.glob("*.bundle"):
                shutil.copytree(bundle, staged / bundle.name)
            runtime = ["/usr/bin/xcrun", "swift-stdlib-tool", "--copy", "--platform", "macosx",
                       "--destination", str(staged)]
            for name in BINARIES:
                runtime.extend(["--scan-executable", str(staged / name)])
            subprocess.run(runtime, cwd=ROOT, stdout=sys.stderr, check=True)
            (staged / "host-revision").write_text(revision + "\n")
            (staged / "SHA256SUMS").write_text(inventory(staged))
            staged.rename(destination)
    return destination


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("revision", help="full Git SHA of the checked-out Host source")
    parser.add_argument("cache", type=Path, help="directory for ready-to-run fixtures")
    parser.add_argument("--scratch-path", type=Path, default=ROOT / ".build" / "plugin-smoke",
                        help="dedicated SwiftPM scratch path used for fixture products")
    args = parser.parse_args()
    if platform.system() != "Darwin" or not re.fullmatch(r"[0-9a-f]{40}", args.revision):
        parser.error("a macOS build machine and a full lowercase Host Git SHA are required")
    try:
        print(provision(args.revision, args.cache.resolve(), args.scratch_path.resolve()))
    except (OSError, ValueError, subprocess.CalledProcessError) as error:
        sys.exit(f"plugin smoke provisioning: {error}")


if __name__ == "__main__":
    main()
