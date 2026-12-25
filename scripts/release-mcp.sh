#!/bin/bash
# Build and sign the bestasr-mcp binary that the plugin's
# bin/bestasr-mcp-wrapper.sh downloads, and have Apple notarize it.
# scripts/release.sh runs both steps and does everything around them (the
# version, the tests, the GitHub release), so this is not run by hand.
#
#   RELEASE_VERSION=0.18.0 RELEASE_OUT=<folder> scripts/release-mcp.sh build
#   RELEASE_VERSION=0.18.0 RELEASE_OUT=<folder> scripts/release-mcp.sh notarize
#
# build leaves bestasr-mcp and bestasr-mcp.sha256 in $RELEASE_OUT and sends
# nothing away. notarize sends the binary to Apple.
#
# Requires (all already provisioned on the maintainer's machine — see the
# "Apple Developer / Notarization Pipeline" section of the global CLAUDE.md):
#   - a "Developer ID Application" codesigning identity      → $DEVELOPER_ID
#   - a stored notarytool keychain profile                   → $NOTARY_PROFILE
#
# DEVELOPER_ID / NOTARY_PROFILE are reference handles (a cert SHA-1 and a
# keychain profile name), not secrets — safe to default here, overridable by env.
set -euo pipefail

STEP="${1:-}"
case "$STEP" in build|notarize) ;; *) echo "usage: scripts/release-mcp.sh build|notarize (scripts/release.sh runs it)" >&2; exit 2 ;; esac
VERSION="${RELEASE_VERSION:?RELEASE_VERSION is not set; run scripts/release.sh}"
OUT="${RELEASE_OUT:?RELEASE_OUT is not set; run scripts/release.sh}"

DEVELOPER_ID="${DEVELOPER_ID:-F2523DCF6D02BE99B67C7D27F633119292DA4934}"
NOTARY_PROFILE="${NOTARY_PROFILE:-che-mcps-notary}"

REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$REPO_ROOT"

if [ "$STEP" = notarize ]; then
  # The zip is only the envelope for Apple. A bare executable cannot be stapled;
  # Gatekeeper asks for the ticket online, so the file itself does not change.
  ENVELOPE="$(mktemp -d)"; trap 'rm -rf "$ENVELOPE"' EXIT
  ditto -c -k --keepParent "$OUT/bestasr-mcp" "$ENVELOPE/bestasr-mcp.zip"
  # notarytool can answer 0 for a file that Apple rejected.
  xcrun notarytool submit "$ENVELOPE/bestasr-mcp.zip" --keychain-profile "$NOTARY_PROFILE" --wait \
    | tee "$ENVELOPE/answer"
  grep -q 'status: Accepted' "$ENVELOPE/answer" || { echo "x Apple did not accept the binary" >&2; exit 1; }
  exit 0
fi

command -v swift >/dev/null 2>&1 || { echo "x swift not found (install Xcode)" >&2; exit 1; }

# The swiftly-managed swift-6.2.4 toolchain reproducibly crashes -c release
# (same reason install.sh does the /usr/bin dance). Prefer the Xcode toolchain.
BUILD_ENV=()
if [[ "$(command -v swift)" == *".swiftly"* ]] && swift --version 2>&1 | grep -q "6.2.4"; then
  echo "! swiftly swift-6.2.4 detected — building with the Xcode toolchain (/usr/bin/swift)."
  BUILD_ENV=(env PATH="/usr/bin:$PATH")
fi

echo "== [1/4] build release bestasr-mcp =="
# ${arr[@]+...}: /bin/bash 3.2 aborts on expanding an EMPTY array under set -u
# (verify #87 HIGH — the crash hits exactly the recommended Xcode-toolchain path).
${BUILD_ENV[@]+"${BUILD_ENV[@]}"} swift build -c release --product bestasr-mcp
# SwiftPM maintains .build/release as a symlink to the active release bin dir.
BIN=".build/release/bestasr-mcp"
[ -x "$BIN" ] || { echo "x built binary not found at $BIN" >&2; exit 1; }

echo "== [2/4] codesign (Developer ID, hardened runtime, timestamp) =="
# Optional entitlements: pass ENTITLEMENTS=path to add hardened-runtime
# exceptions if a future ML dependency needs them (none required today).
# `-i` is explicit on purpose (#163 round-4). Without it codesign derives the
# identifier from the executable's FILENAME, so renaming the SwiftPM product
# would silently change what the wrapper's `identifier` clause has to match.
SIGN_ARGS=(--force --options runtime --timestamp --identifier "bestasr-mcp" --sign "$DEVELOPER_ID")
[ -n "${ENTITLEMENTS:-}" ] && SIGN_ARGS+=(--entitlements "$ENTITLEMENTS")
codesign "${SIGN_ARGS[@]}" "$BIN"
codesign --verify --strict --verbose=2 "$BIN"

# Verify against the EXACT requirement the wrapper will enforce at install
# time (#163 round-3). `--verify --strict` above only checks self-consistency;
# it passes for an unsigned binary. Two rounds of review shipped a requirement
# that was weaker than intended, and nothing in this pipeline would have
# noticed — the wrapper is the only thing that ever ran it, on the user's
# machine, after the release was already public.
#
# Kept as a literal rather than sourced from the wrapper: the point is to fail
# when the two DISAGREE, so reading one from the other would defeat it. If you
# change one, change both — and the comparison below is what tells you that you
# must. Round 4 caught that this comment used to be a lie: the script only
# re-verified the binary it had just signed, which is trivially self-consistent,
# and never compared the two strings at all. A product rename would have updated
# Package.swift and this literal together (they sit next to the codesign call),
# missed the wrapper's copy in another file, passed this check, shipped, and
# bricked every existing install with no self-heal path.
RELEASE_REQUIREMENT='=identifier "bestasr-mcp"'
RELEASE_REQUIREMENT="$RELEASE_REQUIREMENT"' and anchor apple generic'
RELEASE_REQUIREMENT="$RELEASE_REQUIREMENT"' and certificate 1[field.1.2.840.113635.100.6.2.6]'
RELEASE_REQUIREMENT="$RELEASE_REQUIREMENT"' and certificate leaf[field.1.2.840.113635.100.6.1.13]'
RELEASE_REQUIREMENT="$RELEASE_REQUIREMENT"' and certificate leaf[subject.OU] = "6W377FS7BS"'
# Drift check: rebuild the wrapper's string from the wrapper's own source and
# require it to match ours byte for byte.
WRAPPER_SH="$REPO_ROOT/plugins/bestasr/bin/bestasr-mcp-wrapper.sh"
[ -f "$WRAPPER_SH" ] || { echo "x wrapper not found at $WRAPPER_SH" >&2; exit 1; }
WRAPPER_REQUIREMENT=$(
  set -u
  # shellcheck disable=SC1090
  eval "$(sed -n '/^EXPECTED_TEAM_ID=/,/^SIGNING_REQUIREMENT=.*subject\.OU/p' "$WRAPPER_SH")"
  printf '%s' "$SIGNING_REQUIREMENT"
) || { echo "x could not rebuild the wrapper's signing requirement" >&2; exit 1; }
if [ "$WRAPPER_REQUIREMENT" != "$RELEASE_REQUIREMENT" ]; then
  echo "x the release script and the wrapper disagree about the signing requirement:" >&2
  echo "    release: $RELEASE_REQUIREMENT" >&2
  echo "    wrapper: $WRAPPER_REQUIREMENT" >&2
  echo "  A release built against one and verified by the other cannot be installed." >&2
  exit 1
fi
echo "  ✓ wrapper and release agree on the signing requirement"

codesign --verify --strict -R "$RELEASE_REQUIREMENT" "$BIN" || {
  echo "x the signed binary does not satisfy the requirement the wrapper enforces:" >&2
  echo "    $RELEASE_REQUIREMENT" >&2
  echo "  Apple's own view of this binary:" >&2
  codesign -d -r- "$BIN" >&2 2>&1 || true
  echo "  Releasing it would produce an artifact no user can install." >&2
  exit 1
}

echo "== [3/4] smoke-test the SIGNED binary under hardened runtime =="
# A binary that crashes under hardened runtime must never reach a release.
# Drive a real stdio JSON-RPC round-trip: initialize + tools/list.
SMOKE_IN="$(mktemp)"; trap 'rm -f "$SMOKE_IN"' EXIT
{
  printf '%s\n' '{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-11-25","capabilities":{},"clientInfo":{"name":"release-smoke","version":"0"}}}'
  printf '%s\n' '{"jsonrpc":"2.0","method":"notifications/initialized"}'
  printf '%s\n' '{"jsonrpc":"2.0","id":2,"method":"tools/list","params":{}}'
} > "$SMOKE_IN"
# Hold stdin open briefly after the messages: a real MCP client keeps the pipe
# open for the session, and closing it immediately races the server's
# EOF-triggered shutdown against the response flush (empty output, not a crash).
SMOKE_OUT="$({ cat "$SMOKE_IN"; sleep 3; } | "$BIN" 2>/dev/null || true)"
echo "$SMOKE_OUT" | grep -q '"transcribe"' || {
  echo "x smoke test FAILED — signed binary did not return the tool list." >&2
  echo "  (if this is a hardened-runtime crash, retry with ENTITLEMENTS=path/to/entitlements.plist)" >&2
  exit 1
}
echo "$SMOKE_OUT" | grep -q "\"version\":\"$VERSION\"" || {
  echo "x the binary does not say that it is $VERSION" >&2
  exit 1
}
echo "  ✓ signed binary answers tools/list and is $VERSION"

echo "== [4/4] checksum =="
cp "$BIN" "$OUT/bestasr-mcp"
( cd "$OUT" && shasum -a 256 bestasr-mcp | tee bestasr-mcp.sha256 )
