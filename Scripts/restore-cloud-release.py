#!/usr/bin/env python3
"""Recover a cloud release or verify that a retry can build its first candidate."""
import argparse
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import zipfile

from candidate import api, download, verify_run
from release import ROOT, file_digest


def artifact_download(artifact, destination):
    digest = artifact.get("digest", "")
    if not re.fullmatch(r"sha256:[0-9a-f]{64}", digest):
        raise ValueError("Missing immutable GitHub artifact digest")
    destination.mkdir(parents=True, exist_ok=True)
    archive = destination / "github-artifact.zip"
    with archive.open("wb") as stream:
        subprocess.run(["gh", "api", f"repos/computer-mcp/computer-mcp/actions/artifacts/{artifact['id']}/zip"],
                       cwd=ROOT, stdout=stream, check=True, timeout=600)
    if "sha256:" + file_digest(archive) != digest:
        raise ValueError("GitHub recovery artifact digest differs")
    return archive


def verify_first_build_retry(run, current_id, current_attempt, inventory):
    reason = "Retry has no preserved signed candidate"
    if (current_id <= 0 or current_attempt < 2 or run.get("id") != current_id
            or run.get("run_attempt") != current_attempt):
        raise ValueError(f"{reason}: Actions run identity or attempt does not match")
    artifacts = inventory["artifacts"]
    count = inventory.get("total_count")
    if type(count) is not int or count != len(artifacts):
        raise ValueError(f"{reason}: incomplete Actions artifact inventory")
    if any(item["name"].startswith(("computer-mcp-candidate-", "computer-mcp-publication-"))
           for item in artifacts):
        raise ValueError(f"{reason}: Actions artifact inventory contains candidate or publication evidence")
    for attempt in range(1, current_attempt):
        history = api(f"actions/runs/{current_id}/attempts/{attempt}/jobs?per_page=100") or {}
        jobs, count = history.get("jobs"), history.get("total_count")
        if not isinstance(jobs, list) or type(count) is not int or count != len(jobs):
            raise ValueError(f"{reason}: incomplete Actions job inventory for attempt {attempt}")
        release_jobs = [job for job in jobs if job["name"] == "Build and publish signed release"]
        if len(release_jobs) != 1:
            raise ValueError(f"{reason}: expected one protected release job in attempt {attempt}")
        job = release_jobs[0]
        if (job.get("run_id") != current_id or job.get("run_attempt") != attempt
                or job.get("head_sha") != run["head_sha"] or job.get("status") != "completed"
                or job.get("conclusion") != "skipped" or job.get("steps") != []):
            raise ValueError(f"{reason}: attempt {attempt} does not show a matching skipped release job with no steps")


def restore(run_id):
    subprocess.run([str(ROOT / "Scripts/verify-publisher-ref.sh")], cwd=ROOT, check=True)
    current_id, current_attempt = int(os.environ["GITHUB_RUN_ID"]), int(os.environ["GITHUB_RUN_ATTEMPT"])
    explicit_recovery = run_id is not None
    if explicit_recovery and run_id <= 0:
        raise ValueError("Explicit recovery requires a positive run ID")
    if not explicit_recovery and current_attempt == 1:
        return False, False
    run_id = run_id if explicit_recovery else current_id
    run = api(f"actions/runs/{run_id}")
    verify_run(run, os.environ["GITHUB_SHA"])
    inventory = api(f"actions/runs/{run_id}/artifacts") or {}
    artifacts = inventory.get("artifacts")
    if not isinstance(artifacts, list):
        raise ValueError("Invalid Actions artifact inventory")
    candidates = []
    for item in artifacts:
        match = re.fullmatch(f"computer-mcp-candidate-{run_id}-([0-9]+)", item["name"])
        if match and not item["expired"] and (run_id != current_id or int(match[1]) < current_attempt):
            candidates.append((int(match[1]), item))
    if not candidates:
        if explicit_recovery:
            raise ValueError("Explicit recovery requires a preserved signed candidate")
        verify_first_build_retry(run, current_id, current_attempt, inventory)
        return False, False
    attempt, _ = max(candidates, key=lambda item: item[0])
    jobs = api(f"actions/runs/{run_id}/attempts/{attempt}/jobs")["jobs"]
    required = {"Build, sign, notarize, and verify release", "Preserve immutable signed candidate"}
    if not any(required <= {step["name"] for step in job["steps"] if step["conclusion"] == "success"}
               for job in jobs):
        raise ValueError("Recovery candidate was not preserved by the protected build steps")
    run = dict(run, run_attempt=attempt)
    work = ROOT / ".agent/recovery/candidate"
    work.mkdir(parents=True, exist_ok=True)
    download(run, work, os.environ["GITHUB_SHA"])
    (ROOT / ".agent/candidate").mkdir(parents=True, exist_ok=True)
    for name in ("candidate.json", "candidate.tar.gz"):
        shutil.move(str(work / name), str(ROOT / ".agent/candidate" / name))
    shutil.move(str(work / "dist"), str(ROOT / "dist"))
    publications = []
    for item in artifacts:
        match = re.fullmatch(f"computer-mcp-publication-{run_id}-([0-9]+)", item["name"])
        if match and not item["expired"] and (run_id != current_id or int(match[1]) < current_attempt):
            publications.append((int(match[1]), item))
    if not publications:
        return True, False
    _, artifact = max(publications, key=lambda item: item[0])
    archive = artifact_download(artifact, ROOT / ".agent/recovery/publication")
    destination = ROOT / ".agent/publication"
    with zipfile.ZipFile(archive) as bundle:
        record = json.loads(bundle.read("publication-assets.json"))
        expected = {"publication-assets.json"} | {"dist/" + name for name in record["assets"]}
        if (set(bundle.namelist()) != expected or record["source_commit"] != os.environ["GITHUB_SHA"]
                or record["candidate"] != f"{run_id}.{attempt}"):
            raise ValueError("Publication artifact belongs to another candidate or source")
        for name in record["assets"]:
            if Path(name).name != name:
                raise ValueError("Unsafe publication artifact path")
        bundle.extractall(destination)
    return True, True


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--run-id", type=int)
    args = parser.parse_args()
    candidate, publication = restore(args.run_id)
    with open(os.environ["GITHUB_OUTPUT"], "a") as stream:
        stream.write(f"candidate={str(candidate).lower()}\npublication={str(publication).lower()}\n")


if __name__ == "__main__":
    try:
        main()
    except (OSError, ValueError, KeyError, subprocess.SubprocessError) as error:
        print("Cloud release recovery failed: " + str(error), file=sys.stderr)
        sys.exit(1)
