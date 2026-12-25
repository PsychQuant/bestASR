## 1. Release

- [x] 1.1 "The program, the plugin and the marketplace have one version": `.harness-release.json`, `scripts/release.sh`, `scripts/release-mcp.sh` and the CI job; verified by `scripts/release.sh check` on this repository and by `scripts/release-mcp.sh build`

## 2. Replies

- [x] 2.1 "Replies name a version that differs from the plugin": the wrapper passes the version on and the server adds the note; verified by MCPServerTests and WrapperSidecarTests
