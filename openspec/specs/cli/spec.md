# cli Specification

## Purpose

TBD - created by archiving change 'bestasr-mvp'. Update Purpose after archive.

## Requirements

### Requirement: Provide help and a stable command surface

The `bestasr` CLI SHALL expose the subcommands `diagnose`, `recommend`, `transcribe`, `benchmark`, `list-backends`, and `list-models`, and SHALL print usage and exit with status 0 when invoked with `--help`.

#### Scenario: help lists subcommands

- **WHEN** the user runs `bestasr --help`
- **THEN** usage text lists the six subcommands and the process exits with status 0


<!-- @trace
source: swift-benchmark-driven-asr
updated: 2026-07-02
code:
  - archive/python/pyproject.toml
  - Sources/BestASRKit/Engines/WhisperCppEngine.swift
  - Sources/BestASRKit/Detect/Language.swift
  - archive/python/bestasr/detect/acceleration.py
  - bestasr/utils/__init__.py
  - bestasr/detect/language.py
  - bestasr/router/recommendation.py
  - bestasr/engines/__init__.py
  - Sources/BestASRKit/Models/DataModels.swift
  - bestasr/output/_timecode.py
  - Tests/BestASRKitTests/BenchmarkTests.swift
  - tests/conftest.py
  - archive/python/bestasr/detect/__init__.py
  - archive/python/bestasr/router/recommendation.py
  - bestasr/detect/system.py
  - bestasr/router/profiles.py
  - bestasr/output/json_writer.py
  - Sources/BestASRKit/Router/ColdStartPrior.swift
  - Sources/BestASRKit/Engines/WhisperKitEngine.swift
  - bestasr/router/scorer.py
  - Sources/BestASRKit/Benchmark/BenchmarkReport.swift
  - bestasr/output/vtt.py
  - bestasr/output/__init__.py
  - Tests/BestASRKitTests/TestSupport.swift
  - archive/python/bestasr/utils/__init__.py
  - archive/python/bestasr/detect/system.py
  - archive/python/bestasr/router/rules.py
  - pyproject.toml
  - Sources/BestASRKit/Router/Ranking.swift
  - bestasr/detect/audio.py
  - bestasr/utils/ffmpeg.py
  - archive/python/bestasr/output/vtt.py
  - archive/python/bestasr/output/srt.py
  - Sources/BestASRKit/CommandCore.swift
  - Package.swift
  - archive/python/bestasr/models/requirements.py
  - Sources/BestASRKit/Detect/SystemDetector.swift
  - archive/python/bestasr/engines/whisper_cpp_engine.py
  - bestasr/router/__init__.py
  - examples/recommend.sh
  - examples/basic_transcribe.sh
  - Tests/BestASRKitTests/EngineTests.swift
  - Tests/BestASRKitTests/OutputTests.swift
  - archive/python/bestasr/detect/audio.py
  - Sources/BestASRKit/Engines/Engine.swift
  - Tests/BestASRKitTests/MetricsTests.swift
  - archive/python/bestasr/models/registry.py
  - bestasr/router/rules.py
  - archive/python/bestasr/engines/mlx_whisper_engine.py
  - bestasr/engines/faster_whisper_engine.py
  - bestasr/detect/hardware.py
  - bestasr/output/txt.py
  - bestasr/engines/base.py
  - Sources/BestASRKit/Benchmark/SRTParser.swift
  - Sources/BestASRKit/Models/ModelRegistry.swift
  - Package.resolved
  - bestasr/output/srt.py
  - bestasr/models/__init__.py
  - archive/python/bestasr/detect/language.py
  - archive/python/bestasr/output/__init__.py
  - Sources/BestASRKit/Router/Router.swift
  - bestasr/detect/__init__.py
  - archive/python/bestasr/__init__.py
  - Tests/BestASRKitTests/CLITests.swift
  - Sources/BestASRKit/Benchmark/TextNormalizer.swift
  - archive/python/bestasr/detect/hardware.py
  - archive/python/bestasr/output/json_writer.py
  - Sources/BestASRKit/Benchmark/ErrorRate.swift
  - archive/python/bestasr/router/profiles.py
  - Tests/BestASRKitTests/BackendEngineTests.swift
  - bestasr/detect/acceleration.py
  - bestasr/cli.py
  - Tests/BestASRKitTests/RouterTests.swift
  - archive/python/bestasr/cli.py
  - archive/python/bestasr/engines/base.py
  - archive/python/bestasr/models/__init__.py
  - archive/python/examples/diagnose.sh
  - archive/python/bestasr/engines/faster_whisper_engine.py
  - Sources/BestASRKit/Detect/AudioProber.swift
  - archive/python/bestasr/engines/__init__.py
  - archive/python/examples/recommend.sh
  - bestasr/models/requirements.py
  - archive/python/bestasr/utils/ffmpeg.py
  - archive/python/bestasr/router/__init__.py
  - archive/python/bestasr/output/_timecode.py
  - bestasr/engines/mlx_whisper_engine.py
  - bestasr/engines/whisper_cpp_engine.py
  - Sources/BestASRKit/Output/TranscriptWriter.swift
  - Sources/BestASRKit/Benchmark/BenchmarkRunner.swift
  - examples/diagnose.sh
  - Tests/BestASRKitTests/DetectionTests.swift
  - archive/python/bestasr/router/scorer.py
  - archive/python/examples/basic_transcribe.sh
  - bestasr/models/registry.py
  - archive/python/bestasr/output/txt.py
  - Sources/BestASRKit/Benchmark/BenchmarkCache.swift
  - Tests/BestASRKitTests/DataModelTests.swift
  - bestasr/__init__.py
  - Sources/bestasr/BestASRCommand.swift
  - README.md
tests:
  - tests/test_engines.py
  - archive/python/tests/conftest.py
  - tests/test_dataclasses.py
  - archive/python/tests/test_fixtures.py
  - tests/test_readme_examples.py
  - archive/python/tests/test_cli.py
  - archive/python/tests/test_hardware_detection.py
  - tests/test_router.py
  - archive/python/tests/test_readme_examples.py
  - archive/python/tests/test_router.py
  - tests/test_audio_detection.py
  - tests/test_hardware_detection.py
  - archive/python/tests/test_audio_detection.py
  - archive/python/tests/test_output_formats.py
  - tests/test_fixtures.py
  - tests/test_cli.py
  - tests/test_output_formats.py
  - archive/python/tests/test_dataclasses.py
  - archive/python/tests/test_engines.py
-->

---
### Requirement: diagnose command

`bestasr diagnose` SHALL run system detection and print the detected environment together with a recommendation and its reasons, without requiring an audio file, exiting 0 on success.

#### Scenario: diagnose prints environment and recommendation

- **WHEN** the user runs `bestasr diagnose`
- **THEN** the output includes system facts and a recommended backend, model, compute type, and reasons
- **AND** the process exits with status 0


<!-- @trace
source: bestasr-mvp
updated: 2026-07-01
code:
  - bestasr/engines/mlx_whisper_engine.py
  - bestasr/output/srt.py
  - bestasr/__init__.py
  - bestasr/detect/language.py
  - bestasr/detect/system.py
  - bestasr/output/json_writer.py
  - bestasr/router/profiles.py
  - bestasr/utils/ffmpeg.py
  - bestasr/output/txt.py
  - bestasr/engines/faster_whisper_engine.py
  - bestasr/models/requirements.py
  - examples/diagnose.sh
  - pyproject.toml
  - README.md
  - bestasr/detect/__init__.py
  - bestasr/output/_timecode.py
  - tests/conftest.py
  - bestasr/cli.py
  - bestasr/engines/__init__.py
  - bestasr/models/__init__.py
  - bestasr/output/__init__.py
  - bestasr/router/recommendation.py
  - bestasr/engines/base.py
  - bestasr/detect/acceleration.py
  - bestasr/models/registry.py
  - bestasr/router/rules.py
  - bestasr/engines/whisper_cpp_engine.py
  - bestasr/output/vtt.py
  - examples/recommend.sh
  - bestasr/router/__init__.py
  - bestasr/router/scorer.py
  - bestasr/detect/audio.py
  - bestasr/utils/__init__.py
  - examples/basic_transcribe.sh
  - bestasr/detect/hardware.py
tests:
  - tests/test_output_formats.py
  - tests/test_router.py
  - tests/test_audio_detection.py
  - tests/test_fixtures.py
  - tests/test_readme_examples.py
  - tests/test_dataclasses.py
  - tests/test_engines.py
  - tests/test_hardware_detection.py
  - tests/test_cli.py
-->

---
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

---
### Requirement: transcribe command with options

`bestasr transcribe <audio>` SHALL transcribe the input and write the result in the requested format, honoring `--profile`, `--backend`, `--model`, `--language`, `--format`, `--output`, `--context-dir`, and `--diarize`. When `--format` is omitted it SHALL default to `txt`; when `--output` is omitted the output path SHALL derive from the input file base name and the format extension; when `--context-dir` is omitted the context directory SHALL resolve per the context-calibration three-layer precedence. The command SHALL honor `--diarize`, enabling cue-level speaker diarization per the diarization capability: SRT and VTT cues gain a `Speaker N: ` text prefix (the human-readable display form of the internal `SPEAKER_N` ordinal; enrolled real names render as `Name: `), JSON segments gain a `speaker` field carrying the internal label, and txt switches to the same `Speaker N: ` prefixed lines; without `--diarize` every format's output is unchanged. `--profile` accepts the ordinal ladder `low` / `medium` / `high` / `xhigh` / `max` and defaults to `auto`: `auto` SHALL resolve to `medium`, or to `low` when the machine reports pressure (thermal state serious/critical, or Low Power Mode), and the resolution SHALL be disclosed in the explain reasons. An explicitly passed ordinal SHALL never be altered by machine pressure. A legacy profile value (`fast`, `balanced`, `accurate`) SHALL fail with an error that names its ordinal replacement.

#### Scenario: transcribe writes requested format

- **WHEN** the user runs `bestasr transcribe input.mp3 --format srt`
- **THEN** an SRT file is written for the transcript

#### Scenario: defaults apply when options are omitted

- **WHEN** the user runs `bestasr transcribe input.mp3` on an unpressured machine
- **THEN** the profile resolves to `medium` (from `auto`), the format is `txt`, and backend, model, and language are chosen automatically

#### Scenario: auto downshifts under machine pressure and says so

- **WHEN** the user runs `bestasr transcribe input.mp3` while the machine reports thermal pressure or Low Power Mode
- **THEN** the profile resolves to `low`
- **AND** the explain reasons disclose the downshift and its cause

#### Scenario: an explicit ordinal ignores machine pressure

- **WHEN** the user runs `bestasr transcribe input.mp3 --profile max` while the machine reports pressure
- **THEN** the profile is `max` (no downshift)

#### Scenario: legacy profile values fail with a migration hint

- **WHEN** the user runs `bestasr transcribe input.mp3 --profile balanced`
- **THEN** the command fails and the error names `medium` as the replacement

#### Scenario: explicit context directory feeds the transcription

- **WHEN** the user runs `bestasr transcribe input.mp3 --context-dir ./ctx` and `./ctx` contains context values
- **THEN** the rendered context prompt is injected into that transcription run

#### Scenario: diarized SRT carries speaker prefixes

- **WHEN** `bestasr transcribe talk.wav --diarize --format srt` runs and diarization assigns the first segment to the internal label `SPEAKER_1`
- **THEN** the cue text reads `Speaker 1: <text>` (human-readable display form — no brackets), an enrolled name renders as `Alice: <text>`, and without `--diarize` the SRT is unchanged


<!-- @trace
source: speaker-label-display-format
updated: 2026-07-06
code:
  - Sources/BestASRKit/Output/TranscriptWriter.swift
  - Tests/BestASRKitTests/DiarizationTests.swift
  - scripts/validate-diarization.sh
  - plugins/bestasr/skills/transcript/SKILL.md
  - README.md
  - CHANGELOG.md
-->

---
### Requirement: list-backends and list-models

`bestasr list-backends` SHALL list supported backends with their availability, and `bestasr list-models` SHALL list supported model sizes.

#### Scenario: list-backends shows availability

- **WHEN** the user runs `bestasr list-backends`
- **THEN** each supported backend is listed with whether it is available on this machine


<!-- @trace
source: bestasr-mvp
updated: 2026-07-01
code:
  - bestasr/engines/mlx_whisper_engine.py
  - bestasr/output/srt.py
  - bestasr/__init__.py
  - bestasr/detect/language.py
  - bestasr/detect/system.py
  - bestasr/output/json_writer.py
  - bestasr/router/profiles.py
  - bestasr/utils/ffmpeg.py
  - bestasr/output/txt.py
  - bestasr/engines/faster_whisper_engine.py
  - bestasr/models/requirements.py
  - examples/diagnose.sh
  - pyproject.toml
  - README.md
  - bestasr/detect/__init__.py
  - bestasr/output/_timecode.py
  - tests/conftest.py
  - bestasr/cli.py
  - bestasr/engines/__init__.py
  - bestasr/models/__init__.py
  - bestasr/output/__init__.py
  - bestasr/router/recommendation.py
  - bestasr/engines/base.py
  - bestasr/detect/acceleration.py
  - bestasr/models/registry.py
  - bestasr/router/rules.py
  - bestasr/engines/whisper_cpp_engine.py
  - bestasr/output/vtt.py
  - examples/recommend.sh
  - bestasr/router/__init__.py
  - bestasr/router/scorer.py
  - bestasr/detect/audio.py
  - bestasr/utils/__init__.py
  - examples/basic_transcribe.sh
  - bestasr/detect/hardware.py
tests:
  - tests/test_output_formats.py
  - tests/test_router.py
  - tests/test_audio_detection.py
  - tests/test_fixtures.py
  - tests/test_readme_examples.py
  - tests/test_dataclasses.py
  - tests/test_engines.py
  - tests/test_hardware_detection.py
  - tests/test_cli.py
-->

---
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

---
### Requirement: benchmark command

`bestasr benchmark <audio> --reference <ground_truth.srt>` SHALL run the benchmark capability over the enumerated candidates, print the ranked report table to standard output, and persist results to the machine-local cache. The command SHALL honor `--language`, backend and model filter options, an optional `--context-dir` enabling the context-biasing delta measurement, and a `--json` mode emitting machine-readable results. A missing or unparseable reference file SHALL exit with a usage-error status before any transcription; all candidates failing SHALL exit with a runtime-failure status.

#### Scenario: Benchmark prints a ranked table and persists results

- **WHEN** the user runs `bestasr benchmark clip.wav --reference clip.srt` with at least one available backend
- **THEN** a ranked report table is printed
- **AND** the measured results are persisted to the machine-local cache

#### Scenario: Missing reference is a usage error

- **WHEN** the user runs `bestasr benchmark clip.wav --reference missing.srt` and the file does not exist
- **THEN** a clear error is printed and the process exits with a usage-error status
- **AND** no transcription is started

#### Scenario: Context flag turns on the delta columns

- **WHEN** the user runs `bestasr benchmark clip.wav --reference clip.srt --context-dir ./ctx`
- **THEN** the report carries both the baseline and with-context error rates and their delta

<!-- @trace
source: context-calibration-and-marketplace
updated: 2026-07-02
code:
  - Sources/BestASRKit/Models/DataModels.swift
  - Tests/BestASRKitTests/PluginTests.swift
  - Sources/BestASRKit/Context/ContextSchema.swift
  - plugins/bestasr/skills/context-ingest/SKILL.md
  - Sources/BestASRKit/Context/PromptRenderer.swift
  - Sources/bestasr/BestASRCommand.swift
  - Tests/BestASRKitTests/ContextTests.swift
  - plugins/bestasr/.claude-plugin/plugin.json
  - README.md
  - .claude-plugin/marketplace.json
  - Tests/BestASRKitTests/DataModelTests.swift
  - Sources/BestASRKit/CommandCore.swift
  - plugins/bestasr/skills/srt-proofread/SKILL.md
  - Sources/BestASRKit/Engines/WhisperCppEngine.swift
  - Sources/BestASRKit/Benchmark/BenchmarkReport.swift
  - Tests/BestASRKitTests/BenchmarkTests.swift
  - Sources/BestASRKit/Engines/WhisperKitEngine.swift
  - Tests/BestASRKitTests/BackendEngineTests.swift
  - Sources/BestASRKit/Context/ContextLoader.swift
  - Sources/BestASRKit/Benchmark/BenchmarkRunner.swift
  - Tests/BestASRKitTests/CLITests.swift
-->

---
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

---
### Requirement: the diagnostics probe is not distributed

The package contains the executable target `bestasr-diagnostics-probe`, which the tests run. SwiftPM compiles it in a whole-package build and for `swift test`, and gives it an implicit product. `Package.swift` SHALL NOT declare a product for it, and the scripts under `scripts/` SHALL NOT compile it in a release build, install it, or deliver it. A script that runs `swift test` compiles it for testing, which is allowed.

#### Scenario: the probe is not distributed

- **WHEN** the package is installed or released with the scripts under `scripts/`
- **THEN** the probe is neither compiled for release nor delivered

##### Example: the manifest and the scripts

- **GIVEN** the repository at this commit
- **WHEN** the declared products of `Package.swift` and the shell scripts under `scripts/` are read
- **THEN** neither names `bestasr-diagnostics-probe` outside a comment, and every line that runs a release `swift build` passes `--product` outside a comment
