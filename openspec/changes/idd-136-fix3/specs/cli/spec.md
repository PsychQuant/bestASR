## ADDED Requirements

### Requirement: the diagnostics probe is not distributed

The package contains the executable target `bestasr-diagnostics-probe`, which the tests run; a whole-package build compiles it. It SHALL NOT be a product of the package, and the scripts under `scripts/` SHALL NOT build, install, or release it.

#### Scenario: the probe is not distributed

- **WHEN** the package is installed or released with the scripts under `scripts/`
- **THEN** the probe is neither compiled for release nor delivered

##### Example: the manifest and the scripts

- **GIVEN** the repository at this commit
- **WHEN** the product list of `Package.swift` and the shell scripts under `scripts/` are read
- **THEN** neither names `bestasr-diagnostics-probe` outside a comment, and every `swift build -c release` line names a product

## MODIFIED Requirements

### Requirement: transcribe reports router warnings without being asked

When a `bestasr transcribe` run completes, the command SHALL write the line `Wrote <format> transcript to <path>` to standard output and nothing else there. Without `--explain` it SHALL write each router warning to standard error, prefixed `warning: ` and followed by a line break, and SHALL write nothing to standard error of its own when there is no warning. With `--explain` it SHALL write the explanation block, which contains every warning exactly once, and SHALL NOT also write warnings prefixed `warning: `. When standard output is a terminal the success line SHALL be written before the diagnostics; otherwise it SHALL be written after them, whatever the buffering of the stream. These diagnostics are best effort: when writing them fails for any reason and standard output can be written, the run SHALL still exit with status 0, and what was not written is lost without a retry. While it writes them, and only then, the process SHALL ignore SIGPIPE; afterwards it SHALL restore the previous action.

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
- **AND** that attempt ends the process with SIGPIPE

##### Example: the reader of stdout has gone

- **GIVEN** standard output is a pipe with no reader and only `whisperkit` is available
- **WHEN** the user runs `bestasr transcribe a.wav --backend fluid-parakeet`, with or without `--explain`
- **THEN** standard error carries the same text as in a run whose standard output is read, and SIGPIPE ends the process, whether standard output is buffered or not

### Requirement: Non-zero exit on failure

The CLI SHALL exit with a non-zero status and print a clear message when the audio file is missing, the format is unsupported, or no backend is available. The exit status SHALL be the same when writing that message fails for any reason; the message is then lost. While it writes the message, and only then, the process SHALL ignore SIGPIPE; afterwards it SHALL restore the previous action.

#### Scenario: missing audio file fails clearly

- **WHEN** the user runs `bestasr transcribe missing.mp3` and the file does not exist
- **THEN** a clear error is printed and the process exits with a non-zero status

#### Scenario: the exit status survives an unwritable stderr

- **WHEN** a command fails and its error message cannot be written to standard error
- **THEN** the process exits with the status of the failure

##### Example: two commands and two kinds of failure

- **GIVEN** standard error is in turn closed, a pipe with no reader, and `/dev/null` opened for reading
- **WHEN** `transcribe` runs with an engine that fails with the message `boom`, and `bestasr benchmark missing.wav --reference missing.srt` runs with neither file present
- **THEN** the first exits with status 1 and the second with status 2

