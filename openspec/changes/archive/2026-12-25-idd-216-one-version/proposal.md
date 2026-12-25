## Why

0.16.0 of the plugin named a binary that was never released: only a skill had changed, and the number that brings a changed skill to users is the number the wrapper downloads. Users got 0.15.0, and what the wrapper printed about it reached nobody (#216). On 2026-12-25 the maintainer decided that the program and the plugin always have the same version.

## What Changes

- `scripts/release.sh` makes a release with the shared `one-release.sh`: the binary is published first and `main` is pushed last.
- CI fails when the numbers differ or the release is not there.
- The replies of `list_backends`, `transcribe` and `transcribe_result` say when the program is not the version the plugin names.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `plugin-marketplace`: one version, and a release for it
- `mcp-surface`: a note about another version

## Impact

- Affected specs: plugin-marketplace, mcp-surface
- Affected code:
  - New: .harness-release.json
  - Modified: scripts/release.sh, scripts/release-mcp.sh, .github/workflows/ci.yml, .claude-plugin/marketplace.json, plugins/bestasr/bin/bestasr-mcp-wrapper.sh, Sources/BestASRMCPCore/Server.swift, Tests/BestASRKitTests/MCPServerTests.swift, Tests/BestASRKitTests/WrapperSidecarTests.swift
