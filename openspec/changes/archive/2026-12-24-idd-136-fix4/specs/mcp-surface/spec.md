## MODIFIED Requirements

### Requirement: recommend returns the CLI's recommendation object

The `recommend` tool SHALL return the JSON object that `bestasr recommend` prints for the same audio file, profile and language when the CLI is given neither `--backend` nor `--model`, which the tool does not offer, with the keys and notices the `cli` capability specifies for it.

#### Scenario: recommend returns the CLI's object

- **WHEN** a client calls `recommend` with an audio path
- **THEN** the reply is the JSON object the CLI prints for the same selection

##### Example: the tool and the command side by side

- **GIVEN** a machine where only `whisperkit` is available and no benchmark records exist
- **WHEN** `recommend` is called with `language` `zh`, and the CLI's recommendation is built for the same file and language
- **THEN** both texts are identical

