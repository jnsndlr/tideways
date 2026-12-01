#!/usr/bin/env bash
# Stage an isolated copy of a pinned candidate for a physical-iPad reopen probe.
set -euo pipefail
if [[ $# != 2 ]]; then
  echo "Usage: bash tools/stage_reopen_review.sh COMMIT company|lay-up|scheduled-lay-up|outbound-sale|slip-reassignment" >&2
  exit 2
fi
case "$2" in
  company) probe=company_reopen_probe ;;
  lay-up) probe=lay_up_reopen_probe ;;
  scheduled-lay-up) probe=scheduled_lay_up_reopen_probe ;;
  outbound-sale) probe=outbound_sale_reopen_probe ;;
  slip-reassignment) probe=slip_reassignment_reopen_probe ;;
  *) echo "Unknown reopen probe: $2" >&2; exit 2 ;;
esac
cd "$(dirname "$0")/.."
commit=$(git rev-parse --verify --end-of-options "$1^{commit}")
if ! git cat-file -e "$commit:tests/device/$probe.gd" 2>/dev/null; then
  echo "Candidate $commit does not contain $probe.gd" >&2
  exit 1
fi
stage=$(mktemp -d "${TMPDIR:-/tmp}/tideways-reopen.XXXXXXXX")
git archive "$commit" | tar -x -C "$stage"
python3 - "$stage" "$probe" <<'PY'
from pathlib import Path
import sys

stage = Path(sys.argv[1])
probe = sys.argv[2]
project = stage / "project.godot"
settings = project.read_text()
if settings.count("[application]") != 1 or "run/main_loop_type=" in settings:
    raise SystemExit("Review the candidate's main-loop settings before staging this probe.")
project.write_text(settings.replace("[application]", '[application]\nrun/main_loop_type="DeviceReopenReview"'))
(stage / "tests/device/device_reopen_review.gd").write_text(
    f'class_name DeviceReopenReview\nextends "res://tests/device/{probe}.gd"\n'
)

# Keep only the development export in this review copy. Limit test resources
# to the probe directory and its UI driver.
presets = stage / "export_presets.cfg"
sections = presets.read_text().split("[preset.")
selected = [s for s in sections if '\nname="iPad Playtest"\n' in s]
if len(selected) != 1:
    raise SystemExit("Could not identify the iPad Playtest export preset.")
index, body = selected[0].split("]", 1)
options = next(s for s in sections if s.startswith(index + ".options]"))
if 'application/bundle_identifier="com.paulhise.tideways.godot.playtest"' not in options:
    raise SystemExit("Unexpected iPad Playtest bundle.")
exclusions = ",".join("tests/" + p.name + ("/*" if p.is_dir() else "")
                      for p in sorted((stage / "tests").iterdir()) if p.name not in {"device", "support"})
if 'tests/*' not in body:
    raise SystemExit("Review the candidate's test exclusions.")
presets.write_text("[preset.0]" + body.replace("tests/*", exclusions) +
                   "[preset.0.options]" + options.split("]", 1)[1])
PY
printf 'Candidate %s\nReview project %s\n' "$commit" "$stage"
