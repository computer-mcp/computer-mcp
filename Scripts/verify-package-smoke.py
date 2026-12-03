#!/usr/bin/env python3
"""Check one advertised capability from a freshly built plugin archive."""

import argparse
import hashlib
import json
from pathlib import Path
import subprocess
import sys
import tempfile
import tomllib
import zipfile


def check_fields(actual, expected, path="response"):
    if isinstance(expected, dict) and isinstance(actual, dict):
        for key, value in expected.items():
            if key not in actual:
                raise ValueError(f"{path}.{key} is missing")
            check_fields(actual[key], value, f"{path}.{key}")
    elif type(actual) is not type(expected) or actual != expected:
        raise ValueError(f"{path}: expected {expected!r}, received {actual!r}")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--host-revision", required=True)
    parser.add_argument("--archive", required=True, type=Path)
    parser.add_argument("--case", required=True, type=Path)
    parser.add_argument("--bind", nargs=2, metavar=("DEPENDENCY", "EXECUTABLE"), action="append", default=[])
    args = parser.parse_args()
    scenario = json.loads(args.case.read_text(encoding="utf-8"))
    expected = scenario["expected"]
    if not isinstance(expected, dict) or not expected:
        raise ValueError("A smoke case must assert fields returned by its public call.")
    with args.archive.open("rb") as stream:
        digest = hashlib.file_digest(stream, "sha256").hexdigest()
    with zipfile.ZipFile(args.archive) as archive:
        manifest = tomllib.loads(archive.read("computer-mcp-plugin.toml").decode())
    request = {
        "pluginID": manifest["id"], "version": manifest["version"],
        "archive": str(args.archive.resolve()), "sha256": digest, "call": scenario["call"],
        "dependencyExecutables": {key: str(Path(value).absolute()) for key, value in args.bind},
        "projectFiles": scenario.get("projectFiles", {}),
    }
    runner = Path(__file__).with_name("computer-mcp-plugin-smoke")
    with tempfile.TemporaryDirectory(prefix="plugin-call-") as directory:
        spec = Path(directory) / "request.json"
        spec.write_text(json.dumps(request), encoding="utf-8")
        command = [runner, args.host_revision, spec]
        call = subprocess.run(command, stdout=subprocess.PIPE)
        if call.returncode:
            sys.stderr.buffer.write(call.stdout)
            raise subprocess.CalledProcessError(call.returncode, command)
    response = json.loads(call.stdout)
    check_fields(response, expected)
    print(json.dumps({"plugin": manifest["id"], "archive_sha256": digest,
                      "host_revision": args.host_revision, "response": response}))


if __name__ == "__main__":
    try:
        main()
    except (OSError, KeyError, ValueError, zipfile.BadZipFile, subprocess.CalledProcessError) as error:
        sys.exit(f"plugin smoke: {error}")
