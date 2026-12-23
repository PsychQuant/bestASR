## MODIFIED Requirements

### Requirement: recommend command emits JSON only

`bestasr recommend <audio>` SHALL print exactly one JSON object describing the recommendation to standard output and SHALL NOT run transcription, exiting 0 on success. The JSON SHALL contain `backend`, `model`, `quantization`, `profile`, `data_source` (`measured` or `cold_start_prior`), `reason`, and `warnings`. Two keys are conditional and SHALL be **absent** rather than null when they do not apply: `measured` (an object carrying metric kind, error rate, and RTF) is present only when the data source is `measured`, and `language` only when a language was resolved — `--language auto` with detection unavailable resolves to none. `reason` explains the choice and `warnings` flags what bears on trusting the output; the split is editorial, not a classification rule — some trust-bearing notices live in `reason` where another spec places them (see `asr-routing`'s quality-floor bypass). The notice that the chosen catalog model is unverified on this machine SHALL be in both arrays. When a notice is in both arrays, its `reason` copy SHALL carry the prefix `warning: `. The library call `Router.recommend`, which the JSON is built from, SHALL return both arrays with these entries. Both SHALL be arrays of strings, present even when empty, and a consumer that needs every notice SHALL read both.

#### Scenario: recommend output is machine-readable

- **WHEN** the user runs `bestasr recommend sample.wav`
- **THEN** standard output is a single JSON object containing `backend`, `model`, `quantization`, `profile`, `data_source`, `reason`, and `warnings`
- **AND** `reason` and `warnings` are both arrays of strings
- **AND** no transcript is produced

#### Scenario: conditional keys are absent rather than null

- **WHEN** the machine-local cache holds no usable record, the language is `auto`, and language detection is unavailable
- **THEN** `data_source` is `cold_start_prior`
- **AND** the JSON has no `measured` key and no `language` key at all

##### Example: no benchmark record and no detected language

- **GIVEN** an empty benchmark store and a language detector that fails
- **WHEN** the JSON that `bestasr recommend a.wav` prints is built
- **THEN** it has `backend`, `model`, `quantization`, `profile`, `reason` and `warnings`, and has neither `measured` nor `language`

#### Scenario: recommend reflects benchmark data when present

- **WHEN** the machine-local cache holds a usable benchmark record and the user runs `bestasr recommend sample.wav`
- **THEN** the JSON `data_source` is `measured`
- **AND** `measured` carries the metric kind, error rate, and RTF of the recommended candidate

#### Scenario: the unverified-model notice is in both arrays

- **WHEN** the requested backend falls back to a catalog model that is unverified on this machine
- **THEN** `warnings` carries the notice without a prefix and `reason` carries it with the prefix `warning: `

##### Example: a forced backend falls back to an unverified model

- **GIVEN** no benchmark records, `fluid-paraformer` available, and its catalog model `large-zh` unverified
- **WHEN** a recommendation is made for language `zh` with backend `fluid-paraformer`
- **THEN** `warnings` has an entry containing `unverified`, and `reason` has an entry that starts with `warning: '` and contains `unverified`

### Requirement: transcribe reports router warnings without being asked

When a `bestasr transcribe` run completes, the command SHALL write the line `Wrote <format> transcript to <path>` to standard output and nothing else there. Without `--explain` it SHALL write each router warning to standard error, prefixed `warning: ` and followed by a line break, and SHALL write nothing to standard error of its own when there is no warning. With `--explain` it SHALL write the explanation block, which contains every warning exactly once, and SHALL NOT also write warnings prefixed `warning: `. When standard output is a terminal the success line SHALL be written before the diagnostics; otherwise it SHALL be written after them, whatever the buffering of the stream. These diagnostics are best effort: when writing them fails for any reason and standard output can be written, the run SHALL still exit with status 0, and what was not written is lost without a retry. A write that does not fail but waits, as with a full pipe whose reader is not reading, SHALL make the run wait too. While it writes them, and only then, the process SHALL ignore SIGPIPE; afterwards it SHALL restore the previous action.

#### Scenario: a substituted backend is announced without --explain

- **WHEN** the requested backend is unavailable and the user runs `bestasr transcribe` without `--explain`
- **THEN** standard error carries the substitution warning
- **AND** standard output carries only the success line

##### Example: fluid-parakeet is not installed

- **GIVEN** only `whisperkit` is available
- **WHEN** the user runs `bestasr transcribe a.wav --backend fluid-parakeet`
- **THEN** standard error starts with `warning: requested backend 'fluid-parakeet' is unavailable`
- **AND** standard output starts with `Wrote txt transcript to ` and contains no `warning:`

#### Scenario: --explain carries the warnings inside its block

- **WHEN** the requested backend is unavailable and the user passes `--explain`
- **THEN** the explanation block on standard error contains the substitution notice exactly once
- **AND** no line of standard error starts with `warning: `

##### Example: fluid-parakeet is not installed, explained

- **GIVEN** only `whisperkit` is available
- **WHEN** the user runs `bestasr transcribe a.wav --backend fluid-parakeet --explain`
- **THEN** standard error contains `Selected ` and exactly one `fluid-parakeet' is unavailable`

#### Scenario: redirected output keeps its order

- **WHEN** standard output and standard error are redirected to the same file
- **THEN** the diagnostics come first and the success line is the last line

##### Example: both streams in one file

- **GIVEN** only `whisperkit` is available
- **WHEN** the user runs `bestasr transcribe a.wav --backend fluid-parakeet > log 2>&1`, with or without `--explain`
- **THEN** `log` holds what standard error alone carries in a separate run, followed by the success line

#### Scenario: an unwritable stderr does not fail the run

- **WHEN** the run completes and standard error cannot be written
- **THEN** the transcript is written and the command exits with status 0

##### Example: no reader, closed, and read-only

- **GIVEN** only `whisperkit` is available, and standard error is in turn a pipe with no reader, closed, and `/dev/null` opened for reading
- **WHEN** the user runs `bestasr transcribe a.wav --backend fluid-parakeet`, with or without `--explain`
- **THEN** the exit status is 0 and standard output carries the success line

#### Scenario: a terminal shows the success line first

- **WHEN** both streams are a terminal
- **THEN** the success line is shown before the diagnostics

##### Example: one warning on a terminal

- **GIVEN** a completed run whose format is `srt`, whose path is `/tmp/x.srt` and whose only warning is `substituted`
- **WHEN** it is reported to a terminal
- **THEN** the terminal shows `Wrote srt transcript to /tmp/x.srt` and then `warning: substituted`

#### Scenario: a stdout nobody reads does not lose the diagnostics

- **WHEN** the reader of standard output has exited and standard error is readable
- **THEN** the diagnostics are written to standard error before the success line is attempted
- **AND** that attempt ends the process with SIGPIPE, unless the caller started the command with SIGPIPE ignored

##### Example: the reader of stdout has gone

- **GIVEN** standard output is a pipe with no reader, SIGPIPE has its default action, and only `whisperkit` is available
- **WHEN** the user runs `bestasr transcribe a.wav --backend fluid-parakeet`, with or without `--explain`
- **THEN** standard error carries the same text as in a run whose standard output is read, and SIGPIPE ends the process, whether standard output is buffered or not

##### Example: the caller ignores SIGPIPE

- **GIVEN** standard output is a pipe with no reader, the caller started the command with SIGPIPE ignored, and only `whisperkit` is available
- **WHEN** the user runs `bestasr transcribe a.wav --backend fluid-parakeet`
- **THEN** standard error carries the same text as in a run whose standard output is read, and the exit status is 0, whether standard output is buffered or not

### Requirement: the diagnostics probe is not distributed

The package contains the executable target `bestasr-diagnostics-probe`, which the tests run. SwiftPM compiles it in a whole-package build and for `swift test`, and gives it an implicit product. `Package.swift` SHALL NOT declare a product for it, and the scripts under `scripts/` SHALL NOT compile it in a release build, install it, or deliver it. A script that runs `swift test` compiles it for testing, which is allowed.

#### Scenario: the probe is not distributed

- **WHEN** the package is installed or released with the scripts under `scripts/`
- **THEN** the probe is neither compiled for release nor delivered

##### Example: the manifest and the scripts

- **GIVEN** the repository at this commit
- **WHEN** the declared products of `Package.swift` and the shell scripts under `scripts/` are read
- **THEN** neither names `bestasr-diagnostics-probe` outside a comment, and every line that runs a release `swift build` passes `--product` outside a comment

