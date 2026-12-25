#!/bin/bash
# The one way to release bestASR (#47, #216). The program, the plugin and the
# marketplace always have the same version, also when only a skill changed.
#
#   scripts/release.sh plan                       what changed, and the next number
#   scripts/release.sh prepare [--version X.Y.Z]  tests, regression gate, build. Nothing leaves this computer
#   scripts/release.sh publish --version X.Y.Z    notarize, release the binary, push main last
#   scripts/release.sh check                      do the numbers agree, and is the release there (CI runs this)
#
# The steps are in one-release.sh of the harness-devtools plugin
# (PsychQuantAgent/che-plugin-devtools), and what is special about this
# repository is in .harness-release.json: the places that state the version, the
# full test suite plus scripts/regression-gate.sh, and scripts/release-mcp.sh.
#
# ONE_RELEASE=<path> uses another copy of one-release.sh.
#
# After a release: `swift build -c release --product bestasr`, then
# scripts/release-sweep.sh on the reference machine and `bestasr bench submit`
# (the performance record of each version, #109; not a gate).
set -euo pipefail

cd "$(dirname "$0")/.."

TOOL="${ONE_RELEASE:-}"
if [ -z "$TOOL" ]; then
  TOOL=$(/usr/bin/python3 - <<'PY'
import json, os
base = os.environ.get("CLAUDE_CONFIG_DIR") or os.path.expanduser("~/.claude")
try:
    plugins = json.load(open(os.path.join(base, "plugins/installed_plugins.json")))["plugins"]
except (OSError, ValueError, KeyError):
    plugins = {}
found = [e for name, entries in plugins.items() if name.split("@")[0] == "harness-devtools" for e in entries]
found = [os.path.join(e.get("installPath", ""), "scripts/one-release.sh") for e in found]
print(next((p for p in found if os.path.isfile(p)), ""))
PY
)
fi
[ -f "$TOOL" ] || {
  echo "x one-release.sh was not found. Install or update the plugin that has it:" >&2
  echo "    claude plugin marketplace add PsychQuantAgent/che-plugin-devtools" >&2
  echo "    claude plugin install harness-devtools@che-plugin-devtools" >&2
  exit 1
}
exec bash "$TOOL" "$@"
