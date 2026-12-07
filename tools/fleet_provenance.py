"""Check shipping fleet binaries against the source and artifacts seen by the builder."""
import argparse
import hashlib
import json
from pathlib import Path
import sys


FLEET = Path(__file__).resolve().parents[1] / "native/fleet"
ARTIFACTS = {
    "apple": {
        "macOS": "libharbor.dylib",
        "iOS packaging": "libharbor.xcframework/Info.plist",
        "iOS device": "libharbor.xcframework/ios-arm64/libharbor.a",
        "iOS simulator": "libharbor.xcframework/ios-arm64_x86_64-simulator/libharbor.a",
    },
    "desktop": {"Linux": "libharbor.so", "Windows": "harbor.dll"},
}


def source_digest(sources):
    """Hash relative names and bytes, including all local include dependencies."""
    digest = hashlib.sha256()
    for path in sorted(sources.rglob("*")):
        if path.is_file() and path.relative_to(sources).parts[0] != "bin":
            name = path.relative_to(sources).as_posix().encode()
            digest.update(name + b"\0" + hashlib.sha256(path.read_bytes()).digest())
    return digest.hexdigest()


def record(group, sources, artifacts):
    return {
        "source_sha256": source_digest(sources),
        "artifact_sha256": {
            path: hashlib.sha256((artifacts / path).read_bytes()).hexdigest()
            for path in ARTIFACTS[group].values()
        },
    }


def check(fleet):
    errors = []
    for group, targets in ARTIFACTS.items():
        path = fleet / "bin" / f"provenance-{group}.json"
        try:
            saved = json.loads(path.read_text())
            actual = record(group, fleet, fleet / "bin")
            if saved["source_sha256"] != actual["source_sha256"]:
                errors.append(f"{', '.join(targets)}: stale fleet sources")
            for label, artifact in targets.items():
                if saved["artifact_sha256"].get(artifact) != actual["artifact_sha256"][artifact]:
                    errors.append(f"{label}: changed fleet artifact {artifact}")
        except (OSError, ValueError, KeyError, TypeError, AttributeError) as error:
            errors.append(f"{', '.join(targets)}: invalid fleet package: {error}")
    return errors


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest="command", required=True)
    commands.add_parser("check")
    build = commands.add_parser("record", help="record outputs in the build staging directory")
    build.add_argument("group", choices=ARTIFACTS)
    build.add_argument("sources", type=Path)
    build.add_argument("artifacts", type=Path)
    args = parser.parse_args()
    if args.command == "record":
        manifest = record(args.group, args.sources, args.artifacts)
        path = args.artifacts / f"provenance-{args.group}.json"
        path.write_text(json.dumps(manifest, indent=2, sort_keys=True) + "\n")
        return 0
    errors = check(FLEET)
    if errors:
        print("\n".join(errors), file=sys.stderr)
        print("Rebuild the affected group with tools/build_fleet.sh apple or desktop.", file=sys.stderr)
        return 1
    print("Packaged fleet sources and artifacts match on all platforms.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
