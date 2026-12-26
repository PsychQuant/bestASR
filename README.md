# bestASR

**The benchmark-driven local ASR router for Apple Silicon.**

bestASR measures how speech-recognition backends and models *actually perform
on your machine* — then recommends and runs the best setup, and explains why.

Instead of guessing between WhisperKit, whisper.cpp, model sizes, and
quantization levels, you benchmark them once against your own audio and a
ground-truth `.srt`, and every later `recommend` / `transcribe` is backed by
real numbers:

> Not: `Using medium model.`
> But: `whisperkit large-v3-turbo — measured on this machine: CER 5.0%, 12.0x realtime.`

## Why bestASR?

Local speech-to-text on a Mac has real choices with real trade-offs:
WhisperKit rides CoreML and the Neural Engine; whisper.cpp brings flexible
GGML quantization. Which is *best* depends on your machine, your audio, your
language, and whether you care more about accuracy or speed.

"Best" should not be a guess. bestASR's moat is three things: **measured
recommendations**, **stable fallback**, and **clear explanations**.

## Requirements

- Apple Silicon Mac (arm64) — Intel Macs and Rosetta are not supported
- macOS 15 (Sequoia) or later to **run**. 0.18.0 is the last version for
  macOS 14.
- **Xcode 26 / the macOS 26 SDK to _build_** (since #121). The `apple-speech`
  backend references `SpeechAnalyzer` / `SpeechTranscriber`, which exist only in
  that SDK. `@available` keeps the binary running on macOS 15 — it does **not**
  let an older toolchain compile the file, so building with Xcode 16 fails at
  type-checking with "cannot find type 'SpeechAnalyzer' in scope". Run-time
  behavior below macOS 26 is unaffected: `isAvailable()` reports the backend as
  not installed and it is skipped with a note.
- Swift 6.3+ (the Xcode built-in toolchain works). **Known issue**: the
  swiftly-managed swift-6.2.4-RELEASE toolchain crashes the compiler
  (signal 6, SIL specialization in the swift-transformers dependency)
  on `swift build -c release`; debug builds and tests are unaffected.
  If `which swift` points at `~/.swiftly/`, either select a 6.3+
  toolchain or build with the Xcode default:
  `env PATH="/usr/bin:$PATH" swift build -c release`

## Install

```bash
git clone https://github.com/bestLocalAI/bestASR.git
cd bestASR
bash scripts/install.sh        # builds + installs to ~/bin, verifies backends
```

The script picks a known-good toolchain automatically (see Requirements),
installs to `~/bin` (override with `PREFIX=/usr/local/bin`), and prints the
backend availability table as a smoke test. Manual equivalent:
`swift build -c release && cp .build/release/bestasr <somewhere-on-PATH>`.

**First run expectations**: `bestasr transcribe` downloads the chosen model
on first use (large-v3-turbo ≈ 1.5 GB — one-time, then cached). Start with
`bestasr diagnose` (no download) to see what your machine would run.

### Install for AI agents (Claude Code)

This repo doubles as a Claude Code plugin marketplace. Installing the plugin
gives an agent **both** surfaces at once — the **MCP server** (`bestasr-mcp`,
a notarized binary auto-downloaded on first use) and the workflow **skills**
(`transcript` — any source → SRT; `context-ingest` — docs → context.json;
`srt-proofread` — three-axis proofreading with immutable timecodes):

```bash
claude plugin marketplace add bestLocalAI/bestASR
claude plugin install bestasr@bestasr        # MCP tools + skills, ready to use
```

The MCP server links the engine directly, so the model stays warm across calls
(first transcribe loads it; the second returns in ~0.1 s). Tools: transcribe /
recommend / list_backends / list_models / corpus_add / transcribe_status /
transcribe_result.

For long audio that would trip an MCP client's request timeout, call
`transcribe` with `async: true` — it returns a `job_id` immediately, then poll
`transcribe_status` (running / done / failed) or `transcribe_result` (long-polls
until the transcript is ready). The default (`async` omitted) stays synchronous
and returns the transcript inline.

The workflow skills shell out to the `bestasr` **CLI** for the actual ASR, so
install it once too (agents can run this):

```bash
git clone https://github.com/bestLocalAI/bestASR.git && cd bestASR && bash scripts/install.sh
```

After that, asking Claude "transcribe this YouTube link for me" routes through
the transcript skill → yt-dlp → `bestasr` automatically.

**MCP server outside the plugin** (Claude Desktop, other MCP clients): register
the binary directly. Build it with `bash scripts/install.sh` (installs
`bestasr-mcp` to `~/bin`), then:

```bash
claude mcp add bestasr -- ~/bin/bestasr-mcp
# Claude Desktop: add ~/bin/bestasr-mcp under mcpServers in the app config
```

### The macOS app (GUI, dual-track bundle)

For humans who want "drop a file → get an SRT" with no terminal: `bestASR.app`
is a SwiftUI GUI (file picker / drag-and-drop, language + effort + format,
elapsed-time progress, result preview + reveal-in-Finder) that calls the same
engine core as the CLI. The bundle is **dual-track** — `Contents/MacOS/` also
carries the MCP helper and the CLI (`bestasr-cli`; the `-cli` suffix exists
because default macOS filesystems are case-insensitive, where a `bestasr`
entry would collide with the `bestASR` GUI executable):

```bash
scripts/release-app.sh --assemble-only   # unsigned local bundle in dist/
# maintainers: scripts/release-app.sh    # sign + notarize + STAPLE + zip
# agents can use the bundled helper directly:
claude mcp add bestasr -- /Applications/bestASR.app/Contents/MacOS/bestasr-mcp
```

Unlike the bare `~/bin` binaries, the stapled bundle verifies offline with
Gatekeeper. Models still download on first use to the same cache. Progress is
stage + elapsed (the engines expose no percentage — no fake progress bars).

One project, four consumption surfaces sharing one benchmark store:
**CLI** (terminal / scripts), **agent skills** (this plugin), the
**MCP server** (bundled in the plugin, or standalone), and the
**macOS app** (GUI for humans, with the MCP helper and CLI riding inside).

## Quick start

```bash
bestasr diagnose                            # what is this machine, and what would it recommend?
bestasr transcribe input.mp3                # best known setup, chosen for you
bestasr transcribe input.mp3 --profile max  # most accurate, time is no object
```

With no flags, bestASR decides for you — that's the point. The default
profile is `auto`: it reads your hardware (chip, unified memory, Neural
Engine), your measured benchmark store, **and the machine's current
condition** — under thermal pressure or Low Power Mode, `auto` downshifts to
a faster tier rather than grinding a hot machine through a huge model, and
`--explain` tells you it did.


## Backends

- **WhisperKit** is built in — models download on demand at first use.
- **whisper.cpp** is optional: `brew install whisper-cpp`, then place GGML
  model files under `~/.bestasr/models/whisper-cpp/` (the error message tells
  you the exact file name and download URL when one is missing). Quantization
  variants differ per model on HuggingFace — `bestasr list-models` shows the
  hosted set (e.g. tiny/base/small ship `q5_1`, not `q5_0`).
- **fluid-parakeet** is built in (#35) — the first non-Whisper family in the
  competition pool, backed by FluidAudio's Parakeet TDT CoreML models
  (`0.6b-v3`, multilingual with a European-language focus; weights download
  on demand). It enters `bestasr benchmark`'s measurement matrix and wins
  routing only on measured merit — for languages it covers poorly (e.g. zh)
  the whisper candidates keep winning naturally. Supply-chain note: the
  SwiftPM `exact` pin anchors FluidAudio's downloader code, and downloaded
  weights are digest-verified against the repo's pinned manifest before
  first use (#52) — pinned drift fails loudly. An unfiltered
  `bestasr benchmark` downloads the Parakeet weights (~hundreds of MB) on
  first run — scope with `--backends` to skip it.
- **fluid-sensevoice / fluid-paraformer** — the Chinese-family backends
  (#50): SenseVoice-small is verified and enters the default sweep (zh CER
  within ~7 points of whisper large-v3-turbo at ~6x its speed on the
  standard corpora); Paraformer ships shelved at priority 2 (upstream decode
  bug) and never enumerates by default.
- **External engines (#51)**: any executable speaking the versioned JSON
  protocol can join the pool — register it in `~/.bestasr/engines.json` and
  its catalog rows become runnable candidates. The bundled mlx-audio adapter
  (`adapters/mlx-audio/setup.sh` — own venv under `~/.bestasr/adapters/`,
  zero Python in bestASR itself) unlocks the 15-family reference catalog
  below. Containment: one process per call (argv spawn, never a shell,
  hard timeout), adapter failures are loud and attributed, and external
  realtime factors honestly include the full process lifetime (spawn +
  model load) — a structural cost of the isolation model.
- The model grid additionally carries the **mlx-audio catalog** — 15
  MLX-native STT families (Canary, Granite, Voxtral, Moonshine, VibeVoice,
  Qwen2-Audio, Nemotron, …). Seven families are measured and revision-pinned
  on real corpora (#65): canary-1b / granite-2b / voxtral-realtime-4b sit in
  the English front tier alongside whisper large-v3-turbo, and
  vibevoice-asr-9b is the second-best zh model measured. They run through
  the bundled mlx-audio adapter (see External engines above); families that
  failed the probe are honestly marked unusable in `bestasr list-models`.

### Effort profiles

`--profile` is an ordinal effort ladder (modeled on Claude Code's effort
levels): pick how hard the router should chase accuracy, and it maps that to
concrete models using your machine's measured numbers.

| Profile | Accuracy : speed weighting | What it means |
|---------|---------------------------|---------------|
| `auto` *(default)* | — | `medium` normally; `low` when the machine reports pressure (thermal serious/critical, or Low Power Mode). Never applied on top of an explicit choice. |
| `low` | 0.267 : 0.733 | Fastest acceptable — drafts, long batch queues |
| `medium` | 0.5 : 0.5 | The balanced default |
| `high` | 0.8 : 0.2 | Accuracy-leaning, still speed-aware |
| `xhigh` | 0.9 : 0.1 | Near-max accuracy |
| `max` | 1.0 : 0 | **Most accurate regardless of time.** A pure argmax over measured error rate; equal-accuracy ties break to the faster candidate |

"Most accurate" means *measured on your machine* whenever benchmark data
exists — not a hardcoded model name. Without measurements the top tiers fall
back to the same biggest-that-fits cold-start prior (ordinals can only
differ once there is data to weigh — run the benchmark).

**RTF semantics**: benchmark RTF measures *model inference* — the input is
pre-normalized (16 kHz mono WAV) once per run and shared by the warm-up,
timed, and context passes, so conversion cost never inflates RTF and the
same backend's numbers stay comparable across corpus formats. (External
adapters still pay their spawn/load inside RTF — that cost is inherent to
the backend, not the input.) Records measured on ≤0.10.x folded conversion
cost into RTF for non-16k-mono corpora — re-run the benchmark if that
distinction matters to your ranking (the drift is ~1e-3 in practice).

Because `auto` reads live machine state, `recommend` / `transcribe` with no
`--profile` can resolve differently on a throttled machine (it says so in
`--explain`). If you need a byte-stable result for automation, pass an
explicit ordinal — an explicit choice is never touched by machine state.

Migrating from ≤0.7.x: `fast` → `low`, `balanced` → `medium`, `accurate` →
`high` (or `max` when you truly don't care about time). The old names now
fail with exactly that hint.

### The benchmark workflow (where "best" gets real)

```bash
# 1. Measure every available backend/model/quantization against ground truth
bestasr benchmark clip.wav --reference clip.srt --language zh

# 2. From now on, recommendations cite your machine's measured numbers
bestasr recommend clip2.wav --language zh
# → "data_source": "measured", CER + x-realtime from YOUR benchmark

# 3. Transcribe with the winner — and see why it won
bestasr transcribe clip2.wav --language zh --explain
```

Register your ground truth once: `bestasr corpus add talk.wav talk.srt
--language zh`. Speaker-labeled SRT references work as-is (recurring
`Name: ` prefixes are stripped from the derived reference so labels never
count against the hypothesis), and YouTube auto-caption SRT is handled
(rolling-window duplicates are detected and collapsed). Or fetch the
standard set: `scripts/fetch-corpora.sh` brings English, **Traditional
Chinese** (Common Voice zh-TW, CC-0), and Japanese (FLEURS) — ~20-30
utterances per language, every byte digest-pinned. "Chinese" in this
project means Traditional Chinese — Taiwanese Mandarin; Simplified is not
part of the corpus set.

**Corpus representativeness** — know what the standard set does and does not
measure: the zh standard corpora are Common Voice zh-TW *read single
sentences* — a broad-coverage canary that catches regressions, not a stand-in
for long-form, domain-heavy audio (lectures, interviews, technical
vocabulary). Rankings can differ on long-form input (chunking, proper nouns,
speaker turns are axes short clips never exercise; the English set has an
81-minute real conversation for exactly this reason). If your use case is
narrow-domain, add your own recordings as a domain track: pick a 5–10 minute
segment, hand-correct a reference SRT, and `bestasr corpus add` it — corpora
are machine-local (only digests and measurements enter the store), so private
recordings never leave your machine.

Results land in the machine-local BCNF store at `~/.bestasr/store/` (four
JSONL tables; measurements are append-only, routing reads the mean per
model × corpus × machine). Accuracy is scored as **CER** for languages
without word spacing (zh / ja / ko) and **WER** otherwise; speed as measured
times-realtime (model download/load excluded — WhisperKit pipelines load
once per model and are reused; whisper.cpp runs as a subprocess and its
timed pass includes a small GGML load; external adapters include their full
process lifetime).

### The regression gate (accuracy never regresses)

```bash
scripts/regression-gate.sh   # exit 0 = no corpus regressed; exit 1 names the culprit
```

`benchmarks/baseline.json` pins a golden CER/WER per standard corpus for one
fixed reference model (whisperkit large-v3-turbo). The gate re-benchmarks
every corpus and fails loudly when any accuracy drifts past its tolerance.
Two design points worth knowing:

- **Accuracy only, deterministic decode.** CER/WER is a text comparison, so
  the committed baseline carries no timing numbers; speed is
  machine-dependent and is *never* gated. The gate benchmarks with
  `--decode-deterministic` (temperature fallback disabled) — Whisper's
  fallback re-decodes low-quality segments at temperature > 0, which is
  stochastic sampling and was observed live to flip a corpus CER between
  runs; the canary pins greedy decoding so goldens are reproducible, while
  normal transcription keeps the fallback rescue. CoreML inference is still
  not guaranteed bit-identical across chip generations or OS versions — the
  per-corpus tolerance absorbs small drift, and the seeding provenance
  (machine, model-repo revision, decode config) is recorded in
  `benchmarks/baseline-meta.json`. Same-machine repeat runs reproduce
  goldens to ±0.0000; running in CI needs an Apple-silicon runner with the
  ~1.5 GB reference model.
- **Traditional Chinese is scored fairly.** Whisper-family models emit
  Simplified for Mandarin; the references here are Traditional. Chinese CER
  (any zh tag — `zh`, `zh-TW`, `zh-Hant`, …) folds both sides
  Traditional→Simplified inside the metric (system ICU, the unambiguous
  direction) so the score measures recognition, not output script. Delivered
  transcripts are untouched; Japanese kanji are never folded, and
  `--language auto` never folds (it cannot tell Chinese from Japanese text —
  pass an explicit zh tag for folded scoring).

A gate failure has three possible causes — triage before blaming code: a code
regression, a corpus change, or upstream model-artifact drift.

### Context calibration (make domain terms and names come out right)

*Also known as: **context biasing**, **top-down processing** (topdown),
**prompt biasing**, 術語偏引, domain-vocabulary correction — if you searched
for any of those, this is the feature.*

Context is **one end-to-end pipeline**, not three separate tools — one
`context.json` flows through all three stages:

| Stage | Tool | What it does |
|-------|------|--------------|
| before | `context-ingest` skill | distill your documents (pdf/docx/…) into `context.json` |
| during | `bestasr transcribe` | biases decoding toward your vocabulary (auto-resolves the context dir) |
| after | `srt-proofread` skill | proofreads the SRT against the SAME context (names/terms, timecodes immutable) |

`--explain` (on `transcribe` / `benchmark`) shows exactly which values were
injected during transcription. Put your
documents into a context folder and bestASR biases the decoder toward
your vocabulary — and an agent can proofread the result:

```bash
# 1. Distill documents (pdf/docx/…) into context.json — agent skill
claude plugin marketplace add bestLocalAI/bestASR
#    then ask Claude to run the context-ingest skill on your docs folder

# 2. Transcribe with context (auto-resolves --context-dir >
#    ./.bestasr/context/ > ~/.bestasr/context/) and see what got injected
bestasr transcribe input.mp3 --explain

# 3. Prove the biasing works on YOUR audio (± context delta columns)
bestasr benchmark clip.wav --reference clip.srt --context-dir ./.bestasr/context

# 4. Agent-side proofreading (three-axis: speaker / timestamp / text,
#    timecodes immutable) — srt-proofread skill
```

`context.json` v1 carries `terms`, `names` (with aliases + roles — the speaker
axis), and `phrases`; plain `.txt`/`.md` term lists work too. Unsupported
formats are loudly ignored with guidance. An empty folder changes nothing.

### Speaker diarization (who spoke when)

```bash
bestasr transcribe meeting.m4a --format srt --diarize
```

```
1
00:00:00,000 --> 00:00:09,300
Speaker 1: 先講一下上週的進度……

2
00:00:10,300 --> 00:00:18,000
Speaker 2: 我這邊模型已經跑完了。
```

Each cue is labeled with the acoustic speaker that overlaps it most.
Speakers are numbered in order of first appearance; CoreML diarization
models download on first use. Works with every output format (`srt` / `vtt`
/ `txt` / `json`).

### Speaker identification (who is SPEAKER_1, actually)

Drop a short voice sample per person into a `voices/` folder inside your
context directory — the filename becomes the label:

```
.bestasr/context/
  context.json
  voices/
    Alice.wav      # a few seconds of Alice speaking, alone
    Bob.m4a
```

```bash
bestasr transcribe meeting.m4a --format srt --diarize
# → Alice: …, Bob: …, and any un-enrolled voice stays Speaker 1:
```

Identification is a post-hoc embedding match against each recording's
diarized speakers (cosine distance, 0.65 threshold): enrolled voices are
labeled by name, strangers keep their ordinals, and a corrupt sample is
skipped with a warning instead of failing the transcription.

**Voice prints are sensitive biometric data — bestASR ships no code that
transmits them.** Concretely: `voices/` is in the repo's `.gitignore`, the
context-ingest skill's rules exclude it, and the only reader is the local
`--diarize` run. (These are the enforced mechanisms; bestASR cannot govern
what other tools on your machine do with the files.)

### Hallucination filtering (silent-segment boilerplate)

Whisper-family models hallucinate over silent / music segments — the decoder
emits plausible-looking boilerplate with no speech behind it (the classic case
is a YouTube-style "please like & subscribe" outro appearing verbatim over
silence). bestASR strips these **before writing the transcript**, so `srt` /
`txt` / `json` / `vtt` come out clean without a downstream proofread pass.

```bash
bestasr transcribe meeting.m4a --format srt                        # cleaned by default
bestasr transcribe meeting.m4a --format srt --hallucination-filter off   # raw output
```

The filter is backend-agnostic (it runs at the single output choke point, after
diarization, so speaker labels are preserved). In `denylist` mode — the default
— it drops cues matching a curated known-boilerplate list, plus empty and
adjacent-duplicate cues. The denylist content is Whisper-family, so it is a
harmless no-op for backends that never emit those strings. Pass
`--hallucination-filter off` (CLI) or `hallucination_filter: "off"` (the MCP
`transcribe` tool) to disable it.

`--hallucination-filter full` adds confidence gating on top of the denylist:
cues are also dropped by Whisper's per-segment signals — the joint silence rule
(`no_speech_prob > 0.6` **and** `avg_logprob < -1.0`, openai-whisper semantics)
and the repetition rule (`compression_ratio > 2.4`). WhisperKit populates the
signals; backends that don't (whisper.cpp, Parakeet) sail through untouched, so
`full` degrades to `denylist` per backend automatically.

Complementary decode-side knobs (WhisperKit only; CLI-only for now — the MCP
tool and GUI don't expose them) suppress hallucinations at the source instead
of filtering them afterwards — unset, they ride WhisperKit's own defaults. With
`--decode-deterministic` (no fallback retries), aggressive thresholds mark or
skip segments outright instead of triggering a re-decode:

```bash
bestasr transcribe meeting.m4a \
  --no-speech-threshold 0.5 \
  --compression-ratio-threshold 2.2 \
  --logprob-threshold -1.0
```

### Transcribe any source (agent skill)

`bestasr transcribe` takes a local audio file. The **`transcript` agent skill**
(in this repo's Claude plugin) wraps it so you can point at *any* source —
a YouTube URL, any yt-dlp-supported site, a local audio/video file, or an
existing subtitle — and get an SRT back. It's a conversational skill: you ask
Claude in plain language and it drives yt-dlp / ffmpeg / `bestasr` for you.

> "Transcribe https://www.youtube.com/watch?v=xxxx for me" → downloads the
> audio, ASR-transcribes it, writes an SRT.
> "Make subtitles for ~/Movies/lecture.mp4, most accurate" → extracts audio,
> transcribes with `--profile max`.
> "Transcribe ~/rec/meeting.m4a with my term list and speaker labels" →
> `--context-dir ./.bestasr/context --diarize`.
> "Make a transcript" (no source) → the skill asks what to transcribe.

The skill treats every input as a "source" and branches by type: URLs and
video get their audio extracted (yt-dlp / ffmpeg) then ASR-transcribed;
audio files go straight to `bestasr transcribe`; an existing `.srt`/`.vtt` is
normalized rather than re-transcribed. Downloaded audio lives in a temp dir
that's always cleaned up, and the skill treats a pasted URL/path as untrusted
input (validated before it reaches any shell command). This is **ASR
transcription** — distinct from grabbing a platform's existing captions (use
yt-subtitle-downloader when you want the platform's own subtitles).

### See why (--explain)

Every selection is explainable — including what `auto` decided:

```
Selected whisperkit large-v3-turbo [measured] because:
  - auto profile resolved to medium (no machine pressure)
  - measured on this machine: CER 5.0%, 12.0x realtime
  - whisperkit preferred on Apple Silicon (CoreML path)
```

Under load the first line becomes
`auto profile downshifted to low (thermal state: serious)` — no silent
behavior changes.

### Commands

| Command | What it does |
|---------|--------------|
| `bestasr diagnose` | Hardware profile (chip / unified memory / ANE / macOS) + recommendation |
| `bestasr benchmark <audio> --reference <gt.srt>` | Measure candidates, print ranked table, persist results (`--json` for machines) |
| `bestasr recommend <audio>` | JSON recommendation only — measured when data exists, cold-start prior otherwise |
| `bestasr transcribe <audio>` | Transcribe; `--format txt\|json\|srt\|vtt`, `--output`, `--context-dir`, `--diarize`, `--explain` |
| `bestasr list-backends` | Backend availability on this machine |
| `bestasr list-models` | The model grid: whisper sizes + the 15-family mlx-audio catalog with priority tiers |
| `bestasr corpus add <audio> <ref.srt> --language <l>` | Register ground truth (zh/ja: bring your own material) |
| `bestasr corpus list` | Registered corpora |

Shared selection flags: `--profile auto|low|medium|high|xhigh|max`,
`--backend auto|whisperkit|whisper.cpp|fluid-parakeet|fluid-sensevoice|mlx-audio`,
`--model`, `--language`.

## How it works

```
CLI → Detect (chip/memory/ANE, AVFoundation audio probing,
              dynamic machine state: thermal + Low Power Mode)
    → Route  (tier 1: rank measured benchmark records for this chip;
              tier 2: cold-start prior + memory downgrade — and it tells you
              to benchmark)
    → Engine (WhisperKit · whisper.cpp · FluidAudio Parakeet/SenseVoice
              · external adapters (mlx-audio), one normalized interface)
    → Output (txt / json / srt / vtt, optional speaker labels)
```

Every recommendation carries a `reason` list. Cold-start recommendations say
so honestly and point you at `bestasr benchmark`.

## Ecosystem

The bestASR family is grouped by the `bestASR-` name prefix and the
[`bestasr` topic](https://github.com/search?q=org%3AbestLocalAI+topic%3Abestasr&type=repositories):

| Repo | Role |
|------|------|
| [bestASR](https://github.com/bestLocalAI/bestASR) | The product — benchmark-driven ASR router. The measurement instrument is built in (`bestasr benchmark` → store → routing), and releases are gated by the in-repo regression baseline (`benchmarks/baseline.json`). |
| [bestASR-bench](https://github.com/bestLocalAI/bestASR-bench) | Public evidence — community benchmark corpus, submitted measurements, and the leaderboard (including per-version snapshots grouped by `app_version`). Contribute via the `bench-contribute` skill; after each release, `scripts/release-sweep.sh` measures the runnable candidates over the canonical corpora deterministically and `bestasr bench submit` shares the snapshot. |

## Development

```bash
swift test          # 300+ tests, no real models needed (engines are mocked)
swift build         # debug build
```

Specs live in `openspec/specs/` (Spectra spec-driven development). The
original cross-platform Python implementation is preserved under
`archive/python/` for reference.

## License

MIT
