"""Data-only Linux cleanup plans. Uses only the Python 3 standard library."""
import argparse
import csv
import json
import os
from pathlib import Path
import re
import shlex
import subprocess
import sys
import tempfile
from datetime import datetime, timezone


def read_json(path):
    with path.open(encoding="utf-8-sig") as src:
        return json.load(src)


def atomic_write(path, emit):
    path.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.NamedTemporaryFile(mode="w", encoding="utf-8", newline="",
                                     dir=path.parent, delete=False) as out:
        temporary = Path(out.name)
        try:
            emit(out)
            out.close()
            os.replace(temporary, path)
        finally:
            temporary.unlink(missing_ok=True)


def write_json(path, data):
    atomic_write(path, lambda out: json.dump(data, out, indent=2, ensure_ascii=False))


def native_args(row):
    op, manager = row["actionType"], row["manager"]
    package, version = row["packageId"], row["targetVersion"]
    if not isinstance(package, str) or not re.fullmatch(r"[a-zA-Z0-9][a-zA-Z0-9.+_:-]*", package):
        raise ValueError(f"Invalid package identifier for {row['actionId']}")
    if op == "PurgeResidualConfig" and manager == "apt" and version == "":
        return ["sudo", "apt-get", "purge", "-y", "--", package]
    if op != "UpgradePackage" or not isinstance(version, str) or not re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9+._:~%-]*", version):
        raise ValueError(f"Invalid action or target version for {row['actionId']}")
    if manager == "apt":
        return ["sudo", "apt-get", "install", "--only-upgrade", "-y", "--", f"{package}={version}"]
    if manager == "dnf":
        return ["sudo", "dnf", "upgrade", "-y", "--", f"{package}-{version}"]
    raise ValueError(f"Unsupported package manager {manager}")


def validate(rows):
    if not isinstance(rows, list):
        raise ValueError("Plan actions must be an array")
    seen = set()
    for row in rows:
        identity = row["actionId"]
        if not isinstance(identity, str) or not re.fullmatch(r"LIN-ACT-[1-9][0-9]*", identity) or identity in seen:
            raise ValueError("Invalid or duplicate action ID")
        if type(row["requiresReview"]) is not bool:
            raise ValueError("requiresReview must be a boolean")
        seen.add(identity)
        native_args(row)
    return seen


def findings(path, expected):
    doc = read_json(path)
    if doc.get("tool") != expected or not isinstance(doc.get("findings"), list):
        raise ValueError(f"Expected {expected} findings in {path}")
    return doc["findings"]


def major(version):
    match = re.match(r"^(?:[0-9]+:)?([0-9]+)", version)
    return int(match.group(1)) if match else None


def build(args):
    rows = []

    def add(manager, op, package, current, target, review):
        row = dict(actionId=f"LIN-ACT-{len(rows) + 1}", domain="Package", name=package,
                   risk="Medium" if review else "Low", requiresReview=review, actionType=op,
                   manager=manager, packageId=package, currentVersion=current, targetVersion=target)
        row["commandPreview"] = shlex.join(native_args(row))
        rows.append(row)

    for item in findings(args.program_inventory_json, "invest-installed-programs"):
        if item["source"] == "dpkg" and item["entryState"] == "ResidualConfig":
            add("apt", "PurgeResidualConfig", item["id"], item["version"], "", True)
    for item in findings(args.upgrades_json, "audit-package-upgrades"):
        if item["source"] in ("apt", "dnf"):
            current, target = item["currentVersion"], item["availableVersion"]
            old_major, new_major = major(current), major(target)
            review = old_major is None or new_major is None or new_major > old_major or item.get("breakingRisk") == "Medium"
            add(item["source"], "UpgradePackage", item["name"], current, target, review)
    validate(rows)
    doc = dict(schemaVersion="2.0", tool="plan-software-cleanup", generatedAt=datetime.now(timezone.utc).isoformat(),
               platform="linux", summary=dict(totalActions=len(rows), highRiskActions=0,
               mediumRiskActions=sum(row["requiresReview"] for row in rows),
               lowRiskActions=sum(not row["requiresReview"] for row in rows)), actions=rows)
    if args.output_plan_csv.resolve() == args.output_plan_json.resolve():
        raise ValueError("JSON and CSV need different destinations")
    write_json(args.output_plan_json, doc)

    def write_csv(out):
        columns = ["actionId", "domain", "name", "risk", "actionType", "commandPreview", "requiresReview",
                   "manager", "packageId", "currentVersion", "targetVersion"]
        writer = csv.DictWriter(out, fieldnames=columns)
        writer.writeheader()
        writer.writerows(rows)

    atomic_write(args.output_plan_csv, write_csv)
    print(f"Planned {len(rows)} actions from saved inventory: {args.output_plan_json}")


def execute(args):
    path = args.plan_csv or args.plan_json
    if args.execute and args.confirm_token != "I_UNDERSTAND_THE_RISK":
        raise ValueError("Execution requires the confirmation token")
    legacy = bool(args.plan_csv)
    if legacy:
        with path.open(encoding="utf-8-sig", newline="") as src:
            rows = [{key[0].lower() + key[1:]: value for key, value in row.items()} for row in csv.DictReader(src)]
    else:
        plan = read_json(path)
        if plan.get("schemaVersion") not in ("1.0", "2.0") or plan.get("tool") != "plan-software-cleanup":
            raise ValueError("Unrecognised cleanup plan")
        legacy = plan["schemaVersion"] == "1.0"
        if not legacy and plan.get("platform") != "linux":
            raise ValueError("Expected a Linux cleanup plan")
        rows = plan["actions"]
    if legacy and args.execute:
        raise ValueError("Legacy and CSV plans are view-only. Regenerate the JSON plan from saved inventory.")
    available = {row["actionId"] for row in rows} if legacy else validate(rows)
    selected = set(args.action_ids.split(",")) if args.action_ids else set()
    if selected - available:
        raise ValueError("Unknown selected action ID")
    results = []
    for row in rows:
        if selected and row["actionId"] not in selected:
            continue
        result = dict(actionId=row["actionId"], name=row["name"], actionType=row["actionType"], status="Simulated",
                      commandPreview=row.get("commandPreview", "") if legacy else shlex.join(native_args(row)), exitCode=None)
        if args.execute and row["requiresReview"] and not selected:
            result["status"] = "Skipped"
        elif args.execute:
            try:
                code = subprocess.run(native_args(row), check=False).returncode
                result.update(status="Success" if code == 0 else "Failed", exitCode=code)
            except OSError as exc:
                result.update(status="Failed", message=str(exc))
        results.append(result)
    failed = sum(row["status"] == "Failed" for row in results)
    dest = path.with_suffix(".execution-results.json")
    write_json(dest, dict(schemaVersion="2.0", tool="execute-software-cleanup", results=results,
                          status="Failed" if failed else ("Completed" if args.execute else "Preview"), failedCount=failed))
    for row in results:
        print(f"{row['actionId']} {row['status']}: {row['commandPreview']}")
    print(f"Result: {dest}")
    return 1 if failed else 0


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest="command", required=True)
    build_parser = commands.add_parser("plan")
    for option in ("program-inventory-json", "upgrades-json", "output-plan-json", "output-plan-csv"):
        build_parser.add_argument("--" + option, type=Path, required=True)
    execute_parser = commands.add_parser("execute")
    input_group = execute_parser.add_mutually_exclusive_group(required=True)
    input_group.add_argument("--plan-json", type=Path)
    input_group.add_argument("--plan-csv", type=Path)
    execute_parser.add_argument("--action-ids")
    execute_parser.add_argument("--execute", action="store_true")
    execute_parser.add_argument("--confirm-token")
    args = parser.parse_args()
    return build(args) if args.command == "plan" else execute(args)


if __name__ == "__main__":
    try:
        sys.exit(main())
    except (ValueError, KeyError, TypeError, OSError, csv.Error) as error:
        sys.exit(f"Cleanup plan error: {error}")
