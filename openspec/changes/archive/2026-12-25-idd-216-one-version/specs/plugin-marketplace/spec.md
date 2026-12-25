## ADDED Requirements

### Requirement: The program, the plugin and the marketplace have one version

The version in `BestASRVersion.current`, in the plugin manifest and in the marketplace metadata SHALL always be the same number, and the GitHub release of that number SHALL have `bestasr-mcp` and `bestasr-mcp.sha256`. When only a skill changes, the program SHALL be released again under the new number. A release SHALL be made with `scripts/release.sh`, which runs the full test suite and the regression gate, publishes the binary, and pushes `main` last. CI SHALL fail for a commit whose numbers differ or whose release is missing.

#### Scenario: A commit reaches main

- **WHEN** CI runs for a commit
- **THEN** it passes only when the three numbers agree and the release of that number has both files

##### Example: the plugin alone is raised

- **GIVEN** a commit with plugin 0.16.0 and program 0.15.0
- **WHEN** the check runs
- **THEN** it fails and names both places
