## ADDED Requirements

### Requirement: Replies name a version that differs from the plugin

The wrapper SHALL tell the server which version the plugin names. When that is not the version of the server, the replies of `list_backends`, `transcribe` and `transcribe_result` SHALL carry one more text item that names both versions and what to do. The item SHALL be separate from the reply, so that a JSON reply can still be parsed. A server that was not told a version SHALL add nothing.

#### Scenario: a program of another version than the plugin names

- **WHEN** a tool is called on a server whose version differs from the one the plugin names
- **THEN** the person in the conversation can read both versions

##### Example: which replies carry the note

| Tool | Version the plugin names | Note |
| ---- | ------------------------ | ---- |
| `list_backends` | 9.9.9 | yes |
| `transcribe` | 9.9.9 | yes |
| `transcribe_result` | 9.9.9 | yes |
| `list_models` | 9.9.9 | no |
| `list_backends` | the version of the server | no |
| `list_backends` | none | no |
