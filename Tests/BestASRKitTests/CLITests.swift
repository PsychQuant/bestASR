import Foundation
import Testing
@testable import BestASRKit

/// CommandCore with everything injected: mock engines, fixed host, temp store,
/// deterministic clock. No real backend, no real detection, no network.
private func makeCore(
    engines: [any Engine],
    cacheDir: URL,
    host: SystemInfo = Fixtures.m5Max,
    languageDetector: (any AudioLanguageDetecting)? = nil
) -> CommandCore {
    CommandCore(
        engines: engines,
        detect: { host },
        store: BenchmarkStore(directory: cacheDir.appendingPathComponent("store")),
        probe: FakeClockProbe.probe(),
        languageDetector: languageDetector ?? StubLanguageDetector(language: "en")
    )
}

/// Language detection defaults to `WhisperKitLanguageDetector`, which downloads
/// and runs a real model. Leaving it in place made these tests depend on a
/// cached WhisperKit and a network — passing on a developer machine and failing
/// in CI, where the miss surfaces as a `--language auto` warning on every run.
/// Stubbing it keeps the suite hermetic, per the file's own contract.
private struct StubLanguageDetector: AudioLanguageDetecting {
    let language: String
    func detectLanguage(audioPath: String) async throws -> String { language }
}

private enum FakeClockProbe {
    static func probe() -> MeasurementProbe {
        let clock = FakeClock(step: 1.0)
        return clock.probe()
    }
}

private let auto = SelectionRequest(
    profileName: "medium", backendOverride: nil, modelOverride: nil, requestedLanguage: "auto")

struct DiagnoseCommandTests {
    @Test func `diagnose prints environment and recommendation without needing audio`() async throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let core = makeCore(engines: [MockEngine.fixed(.whisperKit)], cacheDir: dir)
        let output = try await core.diagnose()
        #expect(output.contains("Apple M5 Max"))
        #expect(output.contains("Recommendation:"))
        #expect(output.contains("whisperkit"))
        #expect(output.contains("Reason:"))
    }

    @Test func `diagnose still reports the environment when no backend is available`() async throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let core = makeCore(
            engines: [MockEngine.fixed(.whisperKit, available: false)], cacheDir: dir)
        let output = try await core.diagnose()
        #expect(output.contains("Apple M5 Max"))
        #expect(output.contains("no ASR backend is available"))
    }
}

struct RecommendCommandTests {
    @Test func `recommend emits a single machine-readable JSON object`() async throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let audio = try makeWavFile(in: dir)
        let core = makeCore(engines: [MockEngine.fixed(.whisperKit)], cacheDir: dir)

        let output = try await core.recommendJSON(audioPath: audio, selection: auto)
        let object =
            try JSONSerialization.jsonObject(with: Data(output.utf8)) as? [String: Any]
        let json = try #require(object)
        // The unconditional enumeration the cli spec's `recommend` requirement
        // makes normative — including `profile`, which the code has always
        // emitted and the spec omitted until #136 went looking.
        for key in [
            "backend", "model", "quantization", "profile",
            "data_source", "reason", "warnings",
        ] {
            #expect(json[key] != nil, "missing key \(key)")
        }
        // `language` is conditional, and present here because this fixture
        // resolves one. See the absent case below.
        #expect(json["language"] as? String == "en")
        // And their SHAPE, not just their presence. A notice that migrates
        // between `reason` and `warnings` (#136 moved the #50 one) is invisible
        // to a key-presence check, and so is a field that degrades to a string.
        for key in ["reason", "warnings"] {
            #expect(
                json[key] is [String],
                "`\(key)` is not an array of strings: \(String(describing: json[key]))")
        }
        #expect(json["data_source"] as? String == "cold_start_prior")
        // Absent, not null. `JSONEncoder` omits a nil optional rather than
        // encoding `null`, so a consumer keying on `"measured" in obj` and one
        // keying on `obj["measured"] is None` do not agree. The spec said
        // "null otherwise" until this assertion was tightened enough to
        // contradict it; the payload is the shipped surface, so the spec moved.
        #expect(
            json["measured"] == nil,
            "`measured` should be absent without benchmark data, not \(String(describing: json["measured"]))"
        )
    }

    /// The conditional keys are absent, not null — and `language` is one of them.
    ///
    /// `JSONEncoder` omits a nil optional rather than encoding `null`, so a
    /// consumer keying on `"language" in obj` and one keying on
    /// `obj["language"] is None` do not agree. The spec listed `language` as an
    /// unconditional SHALL until this test existed; the tightening that caught
    /// the same error for `measured` could not see it, because every other
    /// fixture in this file injects a detector that always resolves.
    // spectra-scenario: cli / conditional keys are absent rather than null / no benchmark record and no detected language
    @Test func `language and measured are absent when neither resolves`() async throws {
        struct FailingDetector: AudioLanguageDetecting {
            func detectLanguage(audioPath: String) async throws -> String {
                throw BestASRError.usage("detection unavailable")
            }
        }
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let audio = try makeWavFile(in: dir)
        let core = makeCore(
            engines: [MockEngine.fixed(.whisperKit)], cacheDir: dir,
            languageDetector: FailingDetector())

        let output = try await core.recommendJSON(audioPath: audio, selection: auto)
        let json = try #require(
            try JSONSerialization.jsonObject(with: Data(output.utf8)) as? [String: Any])

        #expect(json["data_source"] as? String == "cold_start_prior")
        #expect(
            json["language"] == nil,
            "`language` should be absent when none resolved, not \(String(describing: json["language"]))"
        )
        #expect(json["measured"] == nil)
        // The unconditional keys are still all there.
        for key in ["backend", "model", "quantization", "profile", "reason", "warnings"] {
            #expect(json[key] != nil, "missing key \(key)")
        }
    }

    @Test func `recommend reflects benchmark data when the cache has a usable record`() async throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let audio = try makeWavFile(in: dir)
        // Legacy flat cache seeded on purpose: the store's one-time migration
        // (spec benchmark-store) is the integration path under test here.
        let cache = BenchmarkCache(fileURL: dir.appendingPathComponent("benchmarks.json"))
        try cache.upsert([Fixtures.record(language: "zh")])  // chip matches Fixtures.m5Max
        let core = CommandCore(
            engines: [MockEngine.fixed(.whisperKit)],
            detect: { Fixtures.m5Max },
            store: BenchmarkStore(directory: dir.appendingPathComponent("store")),
            probe: FakeClockProbe.probe()
        )

        let selection = SelectionRequest(
            profileName: "high", backendOverride: nil, modelOverride: nil,
            requestedLanguage: "zh")
        let output = try await core.recommendJSON(audioPath: audio, selection: selection)
        let json = try #require(
            try JSONSerialization.jsonObject(with: Data(output.utf8)) as? [String: Any])
        #expect(json["data_source"] as? String == "measured")
        let measured = try #require(json["measured"] as? [String: Any])
        #expect(measured["metric_kind"] as? String == "cer")
        #expect(measured["error_rate"] as? Double == 0.05)
    }

    @Test func `recommend on a missing audio file is a usage error`() async throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let core = makeCore(engines: [MockEngine.fixed(.whisperKit)], cacheDir: dir)
        do {
            _ = try await core.recommendJSON(audioPath: "/nonexistent.wav", selection: auto)
            Issue.record("expected a usage error")
        } catch let error as BestASRError {
            #expect(error.exitCode == 2)
        }
    }
}

struct TranscribeCommandTests {
    @Test func `transcribe writes the requested format to a derived path`() async throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let audio = try makeWavFile(in: dir)
        let core = makeCore(engines: [MockEngine.fixed(.whisperKit)], cacheDir: dir)

        let outcome = try await core.transcribe(
            audioPath: audio, selection: auto, formatName: "srt", outputPath: nil)
        #expect(outcome.format == "srt")
        #expect(outcome.outputPath.hasSuffix("clip.srt"))
        let written = try String(contentsOfFile: outcome.outputPath, encoding: .utf8)
        #expect(written.contains("-->"))
    }

    @Test func `transcribe defaults to txt and keeps the file free of explanations`() async throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let audio = try makeWavFile(in: dir)
        let core = makeCore(engines: [MockEngine.fixed(.whisperKit)], cacheDir: dir)

        let outcome = try await core.transcribe(
            audioPath: audio, selection: auto, formatName: "txt", outputPath: nil)
        let written = try String(contentsOfFile: outcome.outputPath, encoding: .utf8)
        #expect(written == "hello world")  // transcript only — no reasons in the file
        #expect(outcome.explanation.contains("because"))
        #expect(outcome.explanation.contains("cold start"))
    }

    @Test func `an unavailable requested backend surfaces a warning off the explanation`()
        async throws
    {
        // #136: every router warning was folded into `explanation`, which the
        // CLI prints ONLY under --explain. So a user who asked for one backend
        // and silently received another's output saw nothing at all. Measured
        // during #121: `--backend apple-speech` wrote mlx-audio Whisper output
        // under the user's chosen name, with `Wrote txt transcript to …` as the
        // entire output.
        //
        // Warnings must therefore be reachable WITHOUT parsing the prose block,
        // so the CLI can print them on the default path.
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let audio = try makeWavFile(in: dir)
        let core = makeCore(engines: [MockEngine.fixed(.whisperKit)], cacheDir: dir)

        let request = SelectionRequest(
            profileName: "auto", backendOverride: "fluid-parakeet",  // not among the mock's engines
            modelOverride: nil, requestedLanguage: nil)
        let outcome = try await core.transcribe(
            audioPath: audio, selection: request, formatName: "txt", outputPath: nil)

        #expect(!outcome.warnings.isEmpty, "the substitution produced no structured warning")
        #expect(outcome.warnings.contains { $0.contains("fluid-parakeet") })
        #expect(outcome.warnings.contains { $0.contains("unavailable") })
        // The explanation keeps carrying them too.
        #expect(outcome.explanation.contains("fluid-parakeet"))
    }

    @Test func `a clean run carries no warnings, so the default path stays quiet`()
        async throws
    {
        // The other half of the contract: warnings print unconditionally, so an
        // ordinary run must not produce any, or the new output becomes noise
        // that trains the reader to ignore it.
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let audio = try makeWavFile(in: dir)
        let core = makeCore(engines: [MockEngine.fixed(.whisperKit)], cacheDir: dir)

        let outcome = try await core.transcribe(
            audioPath: audio, selection: auto, formatName: "txt", outputPath: nil)
        #expect(outcome.warnings.isEmpty, "clean run emitted: \(outcome.warnings)")
    }
}

struct BenchmarkCommandTests {
    @Test func `benchmark prints a ranked table and persists results`() async throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let audio = try makeWavFile(in: dir, seconds: 2.0)
        let srt = dir.appendingPathComponent("truth.srt").path
        try "1\n00:00:00,000 --> 00:00:02,000\nhello world\n".write(
            toFile: srt, atomically: true, encoding: .utf8)
        let store = BenchmarkStore(directory: dir.appendingPathComponent("store"))
        let core = CommandCore(
            engines: [MockEngine.fixed(.whisperKit)],
            detect: { Fixtures.m5Max },
            store: store,
            probe: FakeClockProbe.probe()
        )

        let report = try await core.benchmark(
            audioPath: audio, referencePath: srt, language: "en",
            backendFilter: nil, modelFilter: ["tiny"], profileName: "medium", asJSON: false
        )
        #expect(report.contains("RANK"))
        #expect(report.contains("whisperkit"))
        let snapshot = try store.load()
        #expect(snapshot.measurements.count == 1)  // persisted (spec: benchmark-store)
        #expect(snapshot.measurements[0].errorRate == 0)  // mock says exactly "hello world"
        #expect(snapshot.models.count >= 30)  // grid seeded wholesale
    }

    @Test func `benchmark json mode emits machine-readable results`() async throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let audio = try makeWavFile(in: dir, seconds: 2.0)
        let srt = dir.appendingPathComponent("truth.srt").path
        try "1\n00:00:00,000 --> 00:00:02,000\nhello world\n".write(
            toFile: srt, atomically: true, encoding: .utf8)
        let core = makeCore(engines: [MockEngine.fixed(.whisperKit)], cacheDir: dir)

        let report = try await core.benchmark(
            audioPath: audio, referencePath: srt, language: "en",
            backendFilter: nil, modelFilter: ["tiny"], profileName: "medium", asJSON: true
        )
        let json = try #require(
            try JSONSerialization.jsonObject(with: Data(report.utf8)) as? [String: Any])
        let results = try #require(json["results"] as? [[String: Any]])
        #expect(results.count == 1)
        #expect(results[0]["rank"] as? Int == 1)
    }

    @Test func `missing reference is a usage error raised before any transcription`() async throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let audio = try makeWavFile(in: dir)
        // A failing engine would blow up IF transcription started — it must not.
        let core = makeCore(engines: [MockEngine.failing(.whisperKit)], cacheDir: dir)
        do {
            _ = try await core.benchmark(
                audioPath: audio, referencePath: "/nonexistent/truth.srt", language: "en",
                backendFilter: nil, modelFilter: nil, profileName: "medium", asJSON: false
            )
            Issue.record("expected a usage error")
        } catch let error as BestASRError {
            #expect(error.exitCode == 2)  // usage, not runtime
        }
    }

    @Test func `all candidates failing is a runtime failure`() async throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let audio = try makeWavFile(in: dir, seconds: 2.0)
        let srt = dir.appendingPathComponent("truth.srt").path
        try "1\n00:00:00,000 --> 00:00:02,000\nhi\n".write(
            toFile: srt, atomically: true, encoding: .utf8)
        let core = makeCore(engines: [MockEngine.failing(.whisperKit)], cacheDir: dir)

        do {
            _ = try await core.benchmark(
                audioPath: audio, referencePath: srt, language: "en",
                backendFilter: nil, modelFilter: ["tiny"], profileName: "medium", asJSON: false
            )
            Issue.record("expected a runtime error")
        } catch let error as BestASRError {
            #expect(error.exitCode == 1)  // runtime failure per spec
        }
    }
}

struct ListCommandTests {
    @Test func `list-backends shows availability per backend`() async throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let core = makeCore(
            engines: [
                MockEngine.fixed(.whisperKit, available: true),
                MockEngine.fixed(.whisperCpp, available: false),
            ],
            cacheDir: dir
        )
        let output = await core.listBackends()
        #expect(output.contains("whisperkit"))
        #expect(output.contains("available"))
        #expect(output.contains("whisper.cpp"))
        #expect(output.contains("not installed"))
    }

    @Test func `list-models lists sizes with quantization variants`() throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let core = makeCore(engines: [], cacheDir: dir)
        let output = core.listModels()
        #expect(output.contains("tiny"))
        #expect(output.contains("large-v3"))
        #expect(output.contains("q5_1"))  // tiny/base/small row (HF-accurate, #5)
        #expect(output.contains("q5_0"))  // medium/large-tier row
    }

    @Test func `Production wiring bundles every non-external engine`() {
        // #35/#51 (spec asr-engine + external-engine-protocol): live() always
        // carries the bundled engines; external backends join only when the
        // user registry enables them, so this machine-dependent tail is
        // asserted by capability, not by exact list.
        // #121: apple-speech is bundled too — registered unconditionally, with
        // its own isAvailable() (not this list) gating pre-macOS-26 hosts.
        let ids = CommandCore.live().engines.map(\.id)
        #expect(ids.prefix(6) == [
            .whisperKit, .whisperCpp, .fluidParakeet, .fluidParaformer, .fluidSenseVoice,
            .appleSpeech,
        ])
        for extra in ids.dropFirst(6) {
            #expect(ExternalEngineRegistry.externalCapable.contains(extra))
        }
    }

    @Test func `list-models shows the live parakeet row alongside whisper sizes`() throws {
        // #35 (spec model-grid "Full-family catalog"): the live fluid-parakeet
        // row is a first-class catalog entry, not a reference footnote.
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let core = makeCore(engines: [], cacheDir: dir)
        let output = core.listModels()
        #expect(output.contains("0.6b-v3"))
        #expect(output.contains("fluid-parakeet"))
    }

    @Test func `list-models shows the apple-speech row like every other live family`() throws {
        // #121: the catalog command's live section is documented as "every
        // bundled non-whisper backend renders its own rows". A grid row the
        // catalog never prints is undiscoverable — the user cannot learn that
        // `--backends apple-speech` exists, or that the row is unverified.
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let core = makeCore(engines: [], cacheDir: dir)
        let output = core.listModels()
        #expect(output.contains("apple-speech"))
        #expect(output.contains("system"))
        // Unverified rows must say so, exactly as fluid-paraformer's does.
        let line = output.split(separator: "\n").first { $0.contains("apple-speech") }
        #expect(line?.contains("unverified") == true)
    }
}

// MARK: - Context wiring (tasks 3.1/3.2; spec context-calibration + cli MODIFIED)

private func makeContextFixture(in dir: URL) throws -> String {
    let ctx = dir.appendingPathComponent("ctx")
    try FileManager.default.createDirectory(at: ctx, withIntermediateDirectories: true)
    try """
        {"version":1,"terms":["benchmark-driven","CoreML"],
         "names":[{"name":"鄭澈","aliases":["Che"],"role":"主持人"}]}
        """.write(to: ctx.appendingPathComponent("context.json"), atomically: true, encoding: .utf8)
    try "WhisperKit\n".write(
        to: ctx.appendingPathComponent("terms.txt"), atomically: true, encoding: .utf8)
    try Data("fake".utf8).write(to: ctx.appendingPathComponent("lecture.pdf"))
    return ctx.path
}

/// Captures the options each transcription received — parallel-test safe.
final class OptionsBox: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: [TranscribeOptions] = []
    func append(_ options: TranscribeOptions) {
        lock.lock(); defer { lock.unlock() }
        stored.append(options)
    }
    var all: [TranscribeOptions] {
        lock.lock(); defer { lock.unlock() }
        return stored
    }
}

/// Stands in for the WhisperKit backend, so it declares what that backend
/// declares. A mock claiming `.whisperKit` while reporting no prompt support
/// would be the exact declaration/behavior mismatch #164 removes — and the
/// context here would be skipped, which is what caught this.
private func capturingEngine(_ box: OptionsBox) -> MockEngine {
    MockEngine(
        id: .whisperKit, available: true,
        promptCapability: .supported(maxTokens: 224)
    ) { _, options in
        box.append(options)
        return RawTranscription(
            segments: [.init(start: 0.0, end: 2.5, text: "hello world")],
            language: "en", duration: 2.5)
    }
}

struct ContextCommandTests {
    @Test func `Explicit context directory feeds the transcription and explain discloses usage`() async throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let audio = try makeWavFile(in: dir)
        let ctxDir = try makeContextFixture(in: dir)
        let box = OptionsBox()
        let core = CommandCore(
            engines: [capturingEngine(box)],
            detect: { Fixtures.m5Max },
            store: BenchmarkStore(directory: dir.appendingPathComponent("store")),
            probe: FakeClockProbe.probe()
        )
        let selection = SelectionRequest(
            profileName: "medium", backendOverride: nil, modelOverride: nil,
            requestedLanguage: "auto", contextDir: ctxDir)

        let outcome = try await core.transcribe(
            audioPath: audio, selection: selection, formatName: "txt", outputPath: nil)

        // Prompt reached the engine, names first (spec worked-example ordering).
        let prompt = try #require(box.all.first?.prompt)
        #expect(prompt.hasPrefix("鄭澈, Che"))
        #expect(prompt.contains("WhisperKit"))  // txt term merged after json terms

        // Explain discloses dir, injected, ignored (D9).
        #expect(outcome.explanation.contains("Context: \(ctxDir)"))
        #expect(outcome.explanation.contains("injected (5)"))
        #expect(outcome.explanation.contains("ignored: lecture.pdf"))
        #expect(outcome.explanation.contains("context-ingest"))

        // Transcript file stays free of explanations.
        let written = try String(contentsOfFile: outcome.outputPath, encoding: .utf8)
        #expect(written == "hello world")
    }

    @Test func `Zero impact when the context directory is empty`() async throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let audio = try makeWavFile(in: dir)
        let emptyCtx = dir.appendingPathComponent("empty-ctx")
        try FileManager.default.createDirectory(at: emptyCtx, withIntermediateDirectories: true)
        let box = OptionsBox()
        let core = CommandCore(
            engines: [capturingEngine(box)],
            detect: { Fixtures.m5Max },
            store: BenchmarkStore(directory: dir.appendingPathComponent("store")),
            probe: FakeClockProbe.probe()
        )
        let selection = SelectionRequest(
            profileName: "medium", backendOverride: nil, modelOverride: nil,
            requestedLanguage: "auto", contextDir: emptyCtx.path)

        let outcome = try await core.transcribe(
            audioPath: audio, selection: selection, formatName: "txt", outputPath: nil)
        #expect(box.all.first?.prompt == nil)
        #expect(!outcome.explanation.contains("Context:"))
    }

    @Test func `recommend reason carries the context summary line`() async throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let audio = try makeWavFile(in: dir)
        let ctxDir = try makeContextFixture(in: dir)
        // Stands in for whisperKit, so it declares whisperKit's capability —
        // otherwise the context is correctly skipped and there is no injected
        // count to assert (#164).
        let core = CommandCore(
            engines: [
                MockEngine.fixed(.whisperKit, promptCapability: .supported(maxTokens: 224))
            ],
            detect: { Fixtures.m5Max },
            store: BenchmarkStore(directory: dir.appendingPathComponent("store")),
            probe: FakeClockProbe.probe()
        )
        let selection = SelectionRequest(
            profileName: "medium", backendOverride: "whisperkit", modelOverride: nil,
            requestedLanguage: "auto", contextDir: ctxDir)
        let output = try await core.recommendJSON(audioPath: audio, selection: selection)
        let json = try #require(
            try JSONSerialization.jsonObject(with: Data(output.utf8)) as? [String: Any])
        let reasons = try #require(json["reason"] as? [String])
        #expect(reasons.contains { $0.contains("context:") && $0.contains("5 value(s) injected") })
    }
}

/// The #136 contract at the two layers the original fix left uncovered: which
/// notices the router classifies as warnings, and whether the CLI's rendering
/// of them actually reaches stderr.
struct RouterWarningVisibilityTests {

    /// Capture what `emit` writes, by handing it a real `FILE*` on a temp file.
    ///
    /// Deliberately NOT `dup2` on the process's fd 2, which is the more direct
    /// way to prove the destination and is unsafe inside a test bundle: after
    /// `close(2)` the next `open()` anywhere in the process receives fd 2, and
    /// restoring it then closes that resource out from under whoever opened it
    /// — including the harness's own result channel, which hangs the run. The
    /// default-destination assertion below covers what this cannot.
    private func captured(_ body: (UnsafeMutablePointer<FILE>) -> Void) throws -> String {
        let path = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("idd136-\(UUID().uuidString)").path
        defer { try? FileManager.default.removeItem(atPath: path) }
        guard let f = fopen(path, "w") else { throw CocoaError(.fileWriteUnknown) }
        body(f)
        fclose(f)
        return (try? String(contentsOfFile: path, encoding: .utf8)) ?? ""
    }

    // MARK: - classification (verify F1)

    private func unverifiedModelRecommendation() throws -> ASRRecommendation {
        try Router.recommend(
            host: Fixtures.m5Max, profile: .high, requestedLanguage: "zh",
            backendOverride: "fluid-paraformer", modelOverride: nil,
            records: [], availability: [.fluidParaformer: true]
        )
    }

    // spectra-scenario: cli / the unverified-model notice is in both arrays / a forced backend falls back to an unverified model
    @Test func `the unverified-model notice is a warning, and its reason entry stays`() throws {
        // Issue #136 names this notice among the warnings that "were written to
        // be seen. None is, by default." It has to be in `warnings` for the
        // default path to print it, and in `reason` for a client of the
        // `recommend` JSON that reads only that field.
        let rec = try unverifiedModelRecommendation()
        #expect(rec.backend == .fluidParaformer)
        #expect(
            rec.warnings.contains { $0.contains("unverified") },
            "the #50 notice is not in warnings: \(rec.warnings)")
        #expect(
            rec.reason.contains { $0.hasPrefix("warning: '") && $0.contains("unverified") },
            "the #50 notice left reason: \(rec.reason)")
    }

    @Test func `--explain renders the unverified-model notice exactly as before, once`() throws {
        // The issue's second acceptance line: "`--explain` output is unchanged".
        // Before #136 the block was every reason as `  - …` followed by every
        // warning as `  ! …`, with this notice among the reasons only.
        let rec = try unverifiedModelRecommendation()
        let lines = CommandCore.explanationLines(for: rec)
        #expect(
            lines.filter { $0.contains("unverified") } == [
                "  - warning: '\(rec.model)' on fluid-paraformer is unverified "
                    + "on this machine — quality is not established (#50)"
            ], "\(lines)")
        #expect(Array(lines.prefix(rec.reason.count)) == rec.reason.map { "  - \($0)" })
        // The other warnings keep their own marker.
        #expect(
            Array(lines.dropFirst(rec.reason.count))
                == rec.warnings.filter { !$0.contains("unverified") }.map { "  ! \($0)" })
    }

    @Test func `the unverified-model warning is not double-prefixed`() throws {
        // The CLI adds its own "warning: " prefix, so copying the reason's text
        // as it is would render `warning: warning: '…' is unverified`.
        let rec = try Router.recommend(
            host: Fixtures.m5Max, profile: .high, requestedLanguage: "zh",
            backendOverride: "fluid-paraformer", modelOverride: nil,
            records: [], availability: [.fluidParaformer: true]
        )
        let notice = try #require(rec.warnings.first { $0.contains("unverified") })
        #expect(!notice.lowercased().hasPrefix("warning:"), "double prefix: \(notice)")
    }

    // MARK: - rendering (verify F2)

    // The original fix asserted only that `TranscribeOutcome.warnings` was
    // populated — the data was reachable, which is necessary and is not the
    // acceptance criterion. Deleting the CLI's entire printing branch left all
    // 447 tests green, reproducing one layer up the exact failure mode the
    // issue's third acceptance line names.
    //
    // Three properties have to hold, and no single assertion covers them:
    // which lines (branch), how they read (prefix), and WHERE they go. The
    // last one is why `destination` is a named constant rather than an inlined
    // `stderr` — a pure test of the rendered strings stays green when they are
    // sent to stdout, which for anyone piping a transcript is #136 again.

    @Test func `the default path renders each warning with a prefix`() throws {
        let outcome = TranscribeOutcome(
            outputPath: "/tmp/x.txt", format: "txt", explanation: "Selected … because:",
            warnings: ["a", "b"])
        #expect(
            TranscribeDiagnostics.lines(for: outcome, explain: false) == ["warning: a", "warning: b"]
        )
    }

    @Test func `--explain renders the explanation and never duplicates warnings`() throws {
        let outcome = TranscribeOutcome(
            outputPath: "/tmp/x.txt", format: "txt", explanation: "Selected … because:\n  ! a",
            warnings: ["a"])
        let lines = TranscribeDiagnostics.lines(for: outcome, explain: true)
        #expect(lines == ["Selected … because:\n  ! a"])
        #expect(!lines.contains { $0.hasPrefix("warning:") })
    }

    @Test func `a clean run renders nothing at all`() throws {
        let outcome = TranscribeOutcome(
            outputPath: "/tmp/x.txt", format: "txt", explanation: "", warnings: [])
        #expect(TranscribeDiagnostics.lines(for: outcome, explain: false).isEmpty)
    }

    @Test func `diagnostics go to stderr, never stdout`() throws {
        // The destination assertion. Flipping this constant to `stdout` is a
        // one-word change that every string-level test above tolerates.
        #expect(TranscribeDiagnostics.destination == stderr)
        #expect(TranscribeDiagnostics.destination != stdout)
    }

    @Test func `emit writes the rendered lines to the stream it is given`() throws {
        let outcome = TranscribeOutcome(
            outputPath: "/tmp/x.txt", format: "txt", explanation: "", warnings: ["substituted"])
        let text = try captured { TranscribeDiagnostics.emit(for: outcome, explain: false, to: $0) }
        #expect(text == "warning: substituted\n", "got: \(text)")
    }

    @Test func `emitting nothing writes nothing`() throws {
        let outcome = TranscribeOutcome(
            outputPath: "/tmp/x.txt", format: "txt", explanation: "", warnings: [])
        let text = try captured { TranscribeDiagnostics.emit(for: outcome, explain: false, to: $0) }
        #expect(text.isEmpty, "a clean run wrote: \(text)")
    }

    @Test func `an unwritable stream does not raise, unlike the old FileHandle API`() throws {
        // `FileHandle.write(_:)` raises an uncatchable ObjC exception on write
        // failure, so a closed fd 2 (`2>&-`) turned a completed transcription
        // into SIGABRT — file already on disk, "Wrote …" already printed, exit
        // code 134. An early-exiting stderr reader gave SIGPIPE the same way.
        // Pre-existing API misuse, promoted from --explain-only to the default
        // path by the #136 fix, and reached through the templates in
        // plugins/bestasr/skills/ that gate on `$?`.
        //
        // A read-only stream reproduces the EBADF-class failure without
        // touching the process's own descriptors. SIGPIPE is a separate case,
        // covered by running the command with a stderr nobody reads.
        let path = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("idd136-ro-\(UUID().uuidString)").path
        FileManager.default.createFile(atPath: path, contents: Data())
        defer { try? FileManager.default.removeItem(atPath: path) }
        let ro = try #require(fopen(path, "r"))
        defer { fclose(ro) }
        let outcome = TranscribeOutcome(
            outputPath: "/tmp/x.txt", format: "txt", explanation: "", warnings: ["x"])
        TranscribeDiagnostics.emit(for: outcome, explain: false, to: ro)  // must not trap
    }
}

private final class ProbeAnchor: NSObject {}

/// Runs one of the package's executables through the shared runner.
///
/// `redirect` is a shell redirection applied to it, for the cases where its
/// streams are not two separate pipes. The shell stays the parent, so `status`
/// is what `$?` shows: an exit code, or 128 + n when signal n ended it.
private func runExecutable(
    _ name: String = "bestasr-diagnostics-probe", arguments: [String], environment: [String: String]? = nil,
    setup: String = "", redirect: String = "", cwd: URL? = nil
) async throws -> (status: Int32, out: String, err: String) {
    // The products directory, via the loaded test bundle. `Bundle.main` and
    // `argv[0]` both point into the toolchain's `swiftpm-testing-helper`, not
    // the build, and `Bundle.allBundles` is populated lazily enough that
    // scanning it first can miss the `.xctest` entry entirely — measured.
    let executable = Bundle(for: ProbeAnchor.self).bundleURL
        .deletingLastPathComponent()
        .appendingPathComponent(name).path
    try #require(
        FileManager.default.isExecutableFile(atPath: executable),
        """
        \(executable) is missing. It is a dependency of this test target, so \
        if it is absent the build is not what this test assumes.
        """)
    let result = try await SubprocessRunner.run(
        executable: "/bin/sh",
        arguments: ["-c", "\(setup)\n\"$@\" \(redirect)\nexit $?", "sh", executable] + arguments,
        timeout: 60, backend: name, environment: environment,
        currentDirectory: cwd)
    return (result.0, result.1, result.2)
}

/// The behavioural half of link 6: that `report`'s stream *defaults* — the two
/// values the CLI actually relies on, since it passes neither — really put
/// diagnostics on fd 2 and the success line on fd 1 in a real process.
///
/// Every other test in this file passes both streams explicitly, so none of them
/// executes those defaults. Round 3 measured the consequence: changing
/// `err: … = destination` to `= stdout` in the declaration alone, with the call
/// site untouched, sends every warning to **stdout** — #136's original scenario —
/// and leaves **461/461 green**. `destination == stderr` stayed green (the
/// constant was unchanged), the stream-pair test stayed green (it overrides both
/// streams), and the wiring lock stayed green. Flipping `out:` the other way
/// took the success line off stdout, also green.
///
/// So this spawns a process. The probe's `report` mode builds a
/// `TranscribeOutcome` from argv and calls `report` **passing no streams**: no
/// model, no `$HOME` dependence. That `transcribe` itself calls `report` this
/// way is shown by the tests that run the command body, further down.
struct TranscribeDiagnosticsDefaultStreamTests {

    private func runProbe(
        explain: Bool, explanation: String = "", warnings: [String] = []
    ) async throws -> (out: String, err: String, status: Int32) {
        let run = try await runExecutable(
            arguments: ["report", explain ? "1" : "0", "/tmp/idd136-probe.txt", "txt", explanation] + warnings)
        return (run.out, run.err, run.status)
    }

    @Test func `with no streams passed, warnings reach fd 2 and the success line fd 1`() async throws {
        let (out, err, status) = try await runProbe(
            explain: false, warnings: ["backend 'x' is unavailable; selecting automatically"])

        #expect(status == 0, "the probe exited \(status); its output no longer describes a clean run")
        // EXACT, not `contains`: a `contains` pair cannot see anything EXTRA on a
        // stream. Measured on the round-4 tree — a raw, unprefixed copy of every
        // warning written to stdout on the default path only (`if out == stdout`)
        // left all 466 tests green, because this test's negative checks the
        // PREFIXED form and the tests that check exact content pass both streams
        // explicitly and so never execute the defaults.
        #expect(
            err == "warning: backend 'x' is unavailable; selecting automatically\n",
            "fd 2 carried something other than exactly the warning: \(err.debugDescription)")
        #expect(
            out == "Wrote txt transcript to /tmp/idd136-probe.txt\n",
            """
            fd 1 carried something other than exactly the success line: \(out.debugDescription). \
            Anything extra here is mixed into a piped transcript — that is #136.
            """)
    }

    @Test func `with no streams passed, the explanation reaches fd 2 as well`() async throws {
        let (out, err, status) = try await runProbe(
            explain: true, explanation: "Selected whisperkit because …")

        #expect(status == 0, "the probe exited \(status)")
        #expect(err == "Selected whisperkit because …\n", "fd 2: \(err.debugDescription)")
        #expect(
            out == "Wrote txt transcript to /tmp/idd136-probe.txt\n",
            "fd 1: \(out.debugDescription)")
    }
}

/// Link 6, executed: that the `transcribe` command itself puts warnings on
/// fd 2 and the success line on fd 1, on the default path.
///
/// For four rounds this was a source-text pin over `BestASRCommand.swift`,
/// because `Transcribe.run()` called `CommandCore.live()` unconditionally and
/// `NSHomeDirectory()` ignores `$HOME` on Darwin, so the command could not be
/// run under test. Each round the pin was shown through on an axis nobody had
/// encoded: the guard's spelling, then the stream labels, then the payload
/// argument, then whether `--explain` still existed as a flag. Every one of
/// those is measured here by running the command and reading the descriptors,
/// which has to be told nothing.
///
/// A subprocess rather than in-process `dup2`: capturing the process's real
/// fd 1 and fd 2 in-process is visible to every other test running at the same
/// time — measured at 3 polluted runs in 10 under the default parallel
/// `swift test`, 0 in 6 under `--no-parallel` at four times the wall clock.
/// CI and `scripts/release.sh` both run bare `swift test`, so `--no-parallel`
/// is not a property that survives.
///
/// Serialized like the other suites that spawn processes, so that these do not
/// compete for a 3-core CI runner with tests elsewhere that watch a clock.
@Suite(.serialized)
struct TranscribeCommandWiringTests {

    /// Where the command's two streams go.
    fileprivate enum Stdio {
        case pipes
        /// The named stream is a pipe whose reader has already gone.
        case deadStdout, deadStderr
        /// `deadStdout`, with the shell replaced by the command.
        case deadStdoutNoShell
        /// `deadStdout`, started by a caller that ignores SIGPIPE.
        case deadStdoutSignalIgnored
        /// No stderr at all, the shell's `2>&-`, and one opened for reading.
        case closedStderr, readOnlyStderr
        /// Both descriptors share one open file, the shell's `>f 2>&1`.
        /// Its content is returned as `out`.
        case oneFile

        /// Shell lines to run first, and the redirection of the command.
        var shell: (setup: String, redirect: String) {
            // A FIFO opened for writing whose only reader is then closed.
            let dead = "mkfifo dead && exec 3<>dead && exec 4>dead && exec 3<&-"
            switch self {
            case .pipes: return ("", "")
            case .deadStdout: return (dead, ">&4 4>&-")
            case .deadStdoutNoShell: return (dead + "\nexec \"$@\" >&4 4>&-", "")
            case .deadStdoutSignalIgnored: return ("trap '' PIPE\n" + dead, ">&4 4>&-")
            case .deadStderr: return (dead, "2>&4 4>&-")
            case .closedStderr: return ("", "2>&-")
            case .readOnlyStderr: return ("", "2</dev/null")
            case .oneFile: return ("", ">merged.log 2>&1")
            }
        }
    }

    private func runTranscribe(
        _ args: [String], engineError: String? = nil, stdio: Stdio = .pipes,
        extraEnvironment: [String: String] = [:]
    ) async throws -> (out: String, err: String, status: Int32, dir: URL) {
        let dir = try makeTempDir()
        let audio = try makeWavFile(in: dir)
        // An injection left in the caller's environment must not reach the runs
        // that are supposed to succeed.
        var env = ProcessInfo.processInfo.environment
        env["BESTASR_PROBE_ENGINE_ERROR_FILE"] = nil
        env.merge(extraEnvironment) { $1 }
        if let engineError {
            // Through a file, not the environment: the payload under test has an
            // embedded NUL and `environ` entries are NUL-terminated C strings.
            let errFile = dir.appendingPathComponent("engine-error.bin")
            try Data(engineError.utf8).write(to: errFile)
            env["BESTASR_PROBE_ENGINE_ERROR_FILE"] = errFile.path
        }
        let (setup, redirect) = stdio.shell
        let run = try await runExecutable(
            arguments: ["transcribe", dir.appendingPathComponent("store").path, "--", audio]
                + ["--output", dir.appendingPathComponent("out.txt").path] + args,
            environment: env, setup: setup, redirect: redirect, cwd: dir)
        let out =
            stdio == .oneFile
            ? try String(contentsOf: dir.appendingPathComponent("merged.log"), encoding: .utf8)
            : run.out
        return (out, run.err, run.status, dir)
    }

    /// The whole of #136 in one assertion: ask for a backend the fake does not
    /// have, and the substitution warning must reach fd 2 without `--explain`
    /// while the success line stays on fd 1.
    ///
    /// This is what a guard around the reporting call, a rebuilt `TranscribeOutcome`
    /// that drops `warnings`, an overridden `err:`, a hardcoded `explain:`, a
    /// deleted call, a decoy elsewhere in the file, or an unlabelled overload all
    /// look like: nothing on fd 2.
    // spectra-scenario: cli / a substituted backend is announced without --explain / fluid-parakeet is not installed
    @Test func `the default path puts the substitution warning on fd 2`() async throws {
        let io = try await runTranscribe(["--backend", "fluid-parakeet"])
        defer { try? FileManager.default.removeItem(at: io.dir) }

        #expect(io.status == 0, "the command exited \(io.status); fd 2 was: \(io.err)")
        #expect(
            io.err.hasPrefix("warning: requested backend 'fluid-parakeet' is unavailable"),
            """
            fd 2 did not carry the substitution warning. That is #136: the user asked for one \
            backend, received another's output, and nothing said so. fd 2 was \(io.err.debugDescription)
            """)
        #expect(
            !io.out.contains("warning:"),
            "a warning reached fd 1 and is now inside the piped transcript: \(io.out.debugDescription)")
        #expect(
            io.out.hasPrefix("Wrote txt transcript to "),
            "fd 1 did not carry the success line: \(io.out.debugDescription)")
    }

    @Test func `each stream carries only its own line`() async throws {
        let io = try await runTranscribe(["--backend", "fluid-parakeet"])
        defer { try? FileManager.default.removeItem(at: io.dir) }
        // Separate descriptors cannot be compared for order, so this asserts the
        // property that is actually observable: each stream carries its own line
        // and neither carries the other's. `TranscribeReportTests` owns the
        // relative order, over a shared stream.
        #expect(io.err.contains("warning:") && !io.err.contains("Wrote "))
        #expect(io.out.contains("Wrote ") && !io.out.contains("warning:"))
    }

    /// `--explain` must still exist as a flag, and must still change what is
    /// rendered. A `var explain: Bool { false }` that replaces the `@Flag`
    /// leaves the call site's text identical and is invisible to any source pin;
    /// here the parse fails and the probe exits 65.
    // spectra-scenario: cli / --explain carries the warnings inside its block / fluid-parakeet is not installed, explained
    @Test func `--explain is a real flag and switches the rendering`() async throws {
        let io = try await runTranscribe(["--backend", "fluid-parakeet", "--explain"])
        defer { try? FileManager.default.removeItem(at: io.dir) }

        #expect(
            io.status == 0,
            "the command rejected `--explain` (exit \(io.status)): \(io.err.debugDescription)")
        #expect(
            io.err.contains("Selected ") && io.err.contains("because"),
            "fd 2 did not carry the explanation block: \(io.err.debugDescription)")
        #expect(
            io.err.components(separatedBy: "fluid-parakeet' is unavailable").count == 2,
            "the substitution notice must appear exactly once: \(io.err.debugDescription)")
        #expect(
            !io.err.components(separatedBy: "\n").contains { $0.hasPrefix("warning: ") },
            """
            Under --explain the notices belong inside the explanation block, not as \
            top-level `warning:` lines as well: \(io.err.debugDescription)
            """)
    }

    /// The default path never wrote to stderr before #136, so a caller whose
    /// stderr reader has gone away must still see a finished run succeed.
    /// The success line still ends the run with SIGPIPE, as for any command in
    /// a pipeline, but only once the diagnostics are out.
    ///
    /// Run twice: with the shell as parent the status is 128 + n, and with the
    /// shell replaced by the command it is n. No normal exit gives both.
    // spectra-scenario: cli / a stdout nobody reads does not lose the diagnostics / the reader of stdout has gone
    @Test(arguments: [[], ["--explain"]], ["NO", "YES"])
    func `a stdout nobody reads does not lose the diagnostics`(
        extra: [String], unbuffered: String
    ) async throws {
        let args = ["--backend", "fluid-parakeet"] + extra
        let read = try await runTranscribe(args)
        defer { try? FileManager.default.removeItem(at: read.dir) }
        #expect(!read.err.isEmpty)
        for (stdio, status) in [(Stdio.deadStdout, 128 + SIGPIPE), (.deadStdoutNoShell, SIGPIPE)] {
            let unread = try await runTranscribe(
                args, stdio: stdio, extraEnvironment: ["NSUnbufferedIO": unbuffered])
            defer { try? FileManager.default.removeItem(at: unread.dir) }
            #expect(unread.err == read.err)
            #expect(unread.status == status)
        }
    }

    /// The CLI puts back the action it found, so a caller that ignores SIGPIPE
    /// gets a failed stdout write, which is not reported, and no signal.
    // spectra-scenario: cli / a stdout nobody reads does not lose the diagnostics / the caller ignores SIGPIPE
    @Test(arguments: ["NO", "YES"])
    func `a caller that ignores SIGPIPE keeps it ignored`(unbuffered: String) async throws {
        let args = ["--backend", "fluid-parakeet"]
        let read = try await runTranscribe(args)
        defer { try? FileManager.default.removeItem(at: read.dir) }
        let unread = try await runTranscribe(
            args, stdio: .deadStdoutSignalIgnored, extraEnvironment: ["NSUnbufferedIO": unbuffered])
        defer { try? FileManager.default.removeItem(at: unread.dir) }
        #expect(!read.err.isEmpty)
        #expect(unread.err == read.err)
        #expect(unread.status == 0)
    }

    // spectra-scenario: cli / the exit status survives an unwritable stderr / two commands and two kinds of failure
    @Test(arguments: [Stdio.deadStderr, .closedStderr, .readOnlyStderr])
    fileprivate func `a failure keeps its exit status when stderr cannot be written`(
        stdio: Stdio
    ) async throws {
        let engine = try await runTranscribe([], engineError: "boom", stdio: stdio)
        defer { try? FileManager.default.removeItem(at: engine.dir) }
        #expect(engine.status == 1)

        // The installed executable, with a home of its own so that the
        // developer's engine registry is not read.
        var env = ProcessInfo.processInfo.environment
        let home = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: home) }
        env["CFFIXED_USER_HOME"] = home.path
        let (setup, redirect) = stdio.shell
        let usage = try await runExecutable(
            "bestasr", arguments: ["benchmark", "missing.wav", "--reference", "missing.srt"],
            environment: env, setup: setup, redirect: redirect, cwd: home)
        #expect(usage.status == 2)
    }

    // spectra-scenario: cli / an unwritable stderr does not fail the run / no reader, closed, and read-only
    @Test(arguments: [[], ["--explain"]], [Stdio.deadStderr, .closedStderr, .readOnlyStderr])
    fileprivate func `an unwritable stderr does not fail a finished run`(
        extra: [String], stdio: Stdio
    ) async throws {
        let io = try await runTranscribe(["--backend", "fluid-parakeet"] + extra, stdio: stdio)
        defer { try? FileManager.default.removeItem(at: io.dir) }
        #expect(io.status == 0, "status \(io.status) — 141 is SIGPIPE")
        #expect(io.out.hasPrefix("Wrote txt transcript to "))
    }

    /// `--explain` output is unchanged, order included (#136's second
    /// acceptance line): redirected, the success line has always come last.
    // spectra-scenario: cli / redirected output keeps its order / both streams in one file
    @Test(arguments: [[], ["--explain"]], ["NO", "YES"])
    func `with both streams in one file the success line stays last`(
        extra: [String], unbuffered: String
    ) async throws {
        let args = ["--backend", "fluid-parakeet"] + extra
        let apart = try await runTranscribe(args)
        defer { try? FileManager.default.removeItem(at: apart.dir) }
        let together = try await runTranscribe(
            args, stdio: .oneFile, extraEnvironment: ["NSUnbufferedIO": unbuffered])
        defer { try? FileManager.default.removeItem(at: together.dir) }

        let written = together.dir.appendingPathComponent("out.txt").path
        #expect(together.status == 0)
        #expect(!apart.err.isEmpty)
        #expect(together.out == apart.err + "Wrote txt transcript to \(written)\n")
    }

    /// A clean run says nothing on fd 2 — the property that makes the warning
    /// meaningful when it does appear.
    @Test func `a clean run leaves fd 2 empty`() async throws {
        let io = try await runTranscribe([])
        defer { try? FileManager.default.removeItem(at: io.dir) }

        #expect(io.status == 0)
        #expect(io.err.isEmpty, "a clean run wrote to fd 2: \(io.err.debugDescription)")
        #expect(io.out.hasPrefix("Wrote txt transcript to "))
    }

    /// The OTHER typed-failure branch. `runMapped` has two, and driving one
    /// says nothing about the other — round 5 found the count-of-two source pin
    /// could not tell them apart either, and an executed test inherits the same
    /// blind spot unless it walks both paths. A missing audio file raises
    /// `BestASRError.usage`; the engine stub raises `TranscriptionError`.
    @Test func `a usage failure also reports on fd 2`() async throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let run = try await runExecutable(arguments: [
            "transcribe", dir.appendingPathComponent("store").path, "--",
            dir.appendingPathComponent("does-not-exist.wav").path,
        ])
        #expect(run.status == 2, "expected the usage exit code")
        #expect(
            run.err.hasPrefix("error: "),
            "fd 2 did not carry the usage error: \(run.err.debugDescription)")
        #expect(
            !run.out.contains("error:"),
            "the error line reached fd 1: \(run.out.debugDescription)")
    }

    /// The typed-failure channel: still on fd 2, still through `ConsoleLine`.
    ///
    /// The NUL is the point. An external adapter's stderr reaches
    /// `TranscriptionError.message` verbatim (#51), and `fputs` truncates there
    /// and swallows the terminator. Reverting that line to `fputs`, or sending
    /// it to stdout, both show up here as bytes in the wrong shape or the wrong
    /// place — neither is visible to a test of the writer alone.
    @Test func `a typed failure reports on fd 2 without truncating at a NUL`() async throws {
        let io = try await runTranscribe([], engineError: "adapter exited 3: boom\u{0}TRAILING-DETAIL")
        defer { try? FileManager.default.removeItem(at: io.dir) }

        #expect(io.status == 1, "expected the mapped exit code, got \(io.status)")
        #expect(
            io.err.hasPrefix("error: ") && io.err.contains("TRAILING-DETAIL"),
            """
            fd 2 lost the text after the NUL, so the error channel truncates again: \
            \(io.err.debugDescription)
            """)
        #expect(
            !io.out.contains("error:"),
            "the error line reached fd 1 and is now inside the transcript: \(io.out.debugDescription)")
    }
}

/// `report` puts both streams under test at once, which is the only place the
/// success line gets any assertion at all.
struct TranscribeReportTests {

    private func capture(
        _ body: (UnsafeMutablePointer<FILE>, UnsafeMutablePointer<FILE>) -> Void
    ) throws -> (out: String, err: String) {
        let dir = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("idd136-rep-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let op = dir.appendingPathComponent("out").path
        let ep = dir.appendingPathComponent("err").path
        guard let fo = fopen(op, "w"), let fe = fopen(ep, "w") else {
            throw CocoaError(.fileWriteUnknown)
        }
        body(fo, fe)
        fclose(fo)
        fclose(fe)
        // Read before the defer removes the directory; `String(contentsOfFile:)`
        // throwing would otherwise be indistinguishable from "wrote nothing".
        let out = try String(contentsOfFile: op, encoding: .utf8)
        let err = try String(contentsOfFile: ep, encoding: .utf8)
        return (out, err)
    }

    @Test func `warnings go to stderr and the success line to stdout`() throws {
        let outcome = TranscribeOutcome(
            outputPath: "/tmp/x.srt", format: "srt", explanation: "", warnings: ["substituted"])
        let io = try capture { TranscribeDiagnostics.report(outcome, explain: false, out: $0, err: $1) }
        #expect(io.err == "warning: substituted\n")
        #expect(io.out == "Wrote srt transcript to /tmp/x.srt\n")
        // Ordering is a property of `report`, so it is asserted where it lives
        // rather than inferred from two adjacent statements at the call site.
        #expect(!io.out.contains("warning:"), "a warning leaked onto stdout")
    }

    // spectra-scenario: cli / a terminal shows the success line first / one warning on a terminal
    @Test func `on a terminal the success line comes first`() throws {
        var primary: Int32 = 0, secondary: Int32 = 0
        try #require(openpty(&primary, &secondary, nil, nil, nil) == 0)
        let terminal = try #require(fdopen(secondary, "w"))
        let outcome = TranscribeOutcome(
            outputPath: "/tmp/x.srt", format: "srt", explanation: "", warnings: ["substituted"])
        TranscribeDiagnostics.report(outcome, explain: false, out: terminal, err: terminal)
        // What was written is already in the terminal's queue. Non-blocking, so
        // that a missing line fails the test instead of hanging it.
        try #require(fcntl(primary, F_SETFL, O_NONBLOCK) == 0)
        var buffer = [UInt8](repeating: 0, count: 4096)
        let count = read(primary, &buffer, buffer.count)
        fclose(terminal)
        close(primary)
        let shown = String(decoding: buffer.prefix(max(count, 0)), as: UTF8.self)
        #expect(
            shown == "Wrote srt transcript to /tmp/x.srt\r\nwarning: substituted\r\n",
            "\(shown.debugDescription)")
    }

    @Test func `anywhere else the success line comes last, whatever the buffering`() throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let path = dir.appendingPathComponent("merged").path
        let merged = try #require(fopen(path, "w"))
        setvbuf(merged, nil, _IONBF, 0)
        let outcome = TranscribeOutcome(
            outputPath: "/tmp/x.srt", format: "srt", explanation: "", warnings: ["substituted"])
        TranscribeDiagnostics.report(outcome, explain: false, out: merged, err: merged)
        fclose(merged)
        let text = try String(contentsOfFile: path, encoding: .utf8)
        #expect(text == "warning: substituted\nWrote srt transcript to /tmp/x.srt\n")
    }

    @Test func `an embedded NUL neither truncates a warning nor glues the next one to it`() throws {
        // `fputs` stops at the first NUL and drops the newline with it, so two
        // warnings arrived as one physical line with the tail of the first
        // missing. `TranscribeOutcome` is public, so this is reachable by a
        // library caller even though argv cannot carry a NUL.
        let outcome = TranscribeOutcome(
            outputPath: "/tmp/x.txt", format: "txt", explanation: "",
            warnings: ["abc\u{0}def", "second"])
        let io = try capture { TranscribeDiagnostics.report(outcome, explain: false, out: $0, err: $1) }
        #expect(io.err.contains("def"), "the warning was truncated at the NUL: \(io.err)")
        #expect(
            io.err.components(separatedBy: "\n").filter { $0.hasPrefix("warning:") }.count == 2,
            "the two warnings were glued into one line: \(io.err)")
    }

    @Test func `a clean run still announces the transcript`() throws {
        let outcome = TranscribeOutcome(
            outputPath: "/tmp/x.txt", format: "txt", explanation: "", warnings: [])
        let io = try capture { TranscribeDiagnostics.report(outcome, explain: false, out: $0, err: $1) }
        #expect(io.err.isEmpty, "a clean run wrote to stderr: \(io.err)")
        #expect(io.out == "Wrote txt transcript to /tmp/x.txt\n")
    }
}

/// SwiftPM compiles the probe in a whole-package build and for `swift test`,
/// and gives it an implicit product; an executable that tests depend on cannot
/// opt out. It must not reach an installation or a release.
struct DiagnosticsProbeDistributionTests {
    /// The part of a shell line before a comment.
    private func active(_ line: Substring) -> Substring {
        if line.drop(while: { $0 == " " }).hasPrefix("#") { return "" }
        guard let comment = line.range(of: " #") else { return line }
        return line[..<comment.lowerBound]
    }

    /// Whether a shell line runs a release build of the whole package.
    private func buildsEverythingForRelease(_ line: Substring) -> Bool {
        let command = active(line)
        return command.contains("swift build") && command.contains("release")
            && !command.contains(" --product ")
    }

    @Test func `a product named in a comment does not count`() {
        #expect(buildsEverythingForRelease("swift build -c release"))
        #expect(buildsEverythingForRelease("  swift build -c release # --product bestasr"))
        #expect(!buildsEverythingForRelease("swift build -c release --product bestasr # note"))
        #expect(!buildsEverythingForRelease("# swift build -c release"))
        #expect(!buildsEverythingForRelease("swift build --build-tests"))
    }

    // spectra-scenario: cli / the probe is not distributed / the manifest and the scripts
    @Test func `the diagnostics probe is neither a declared product nor named by a script`() throws {
        let root = SpawnSiteSweepTests.repoRoot
        let manifest = try String(contentsOf: root.appendingPathComponent("Package.swift"), encoding: .utf8)
        let products = try #require(
            manifest.range(of: #"products: \[[\s\S]*?\n    \],"#, options: .regularExpression))
        #expect(manifest[products].contains("bestasr-mcp"))
        #expect(!manifest[products].contains("diagnostics-probe"))

        let scripts = root.appendingPathComponent("scripts")
        for name in try FileManager.default.contentsOfDirectory(atPath: scripts.path)
        where name.hasSuffix(".sh") {
            let code = try String(contentsOf: scripts.appendingPathComponent(name), encoding: .utf8)
                .split(separator: "\n")
            #expect(!code.contains { active($0).contains("diagnostics-probe") }, "\(name)")
            #expect(!code.contains(where: buildsEverythingForRelease), "\(name)")
        }
    }
}

/// The writer both reporting channels share.
///
/// `TranscribeReportTests` covers it through the diagnostics path. This suite
/// pins it directly, because the *other* caller — the CLI's typed-failure
/// channel — is where a NUL is actually reachable: `ExternalProcessEngine`
/// embeds an external adapter's stderr verbatim into `TranscriptionError`, and
/// adapters are third-party programs registered from `~/.bestasr/engines.json`
/// (#51). An intermediate version of the #136 fix put that channel on `fputs`,
/// which truncates there.
struct ConsoleLineTests {

    private func captured(_ body: (UnsafeMutablePointer<FILE>) -> Void) throws -> String {
        let path = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("idd136-cl-\(UUID().uuidString)").path
        defer { try? FileManager.default.removeItem(atPath: path) }
        let f = try #require(fopen(path, "w"))
        body(f)
        fclose(f)
        return (try? String(contentsOfFile: path, encoding: .utf8)) ?? ""
    }

    @Test func `an embedded NUL neither truncates the line nor swallows its terminator`() throws {
        let text = try captured { f in
            ConsoleLine.write("error: adapter said boom\u{0}DETAIL\n", to: f)
            ConsoleLine.write("error: second failure\n", to: f)
        }

        #expect(text.contains("DETAIL"), "the text after the NUL was lost: \(text.debugDescription)")
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false)
            .filter { $0.hasPrefix("error:") }
        #expect(
            lines.count == 2,
            """
            expected two physical `error:` lines, got \(lines.count) — the terminator was \
            swallowed and the next message glued onto this one: \(text.debugDescription)
            """)
    }

    @Test func `writing to an unwritable stream does not raise`() throws {
        // The property `FileHandle.write(_:)` lacks. It asserts nothing because
        // the failure mode is a trap: if this returns, it held.
        let path = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("idd136-ro-\(UUID().uuidString)").path
        FileManager.default.createFile(atPath: path, contents: Data())
        defer { try? FileManager.default.removeItem(atPath: path) }
        let ro = try #require(fopen(path, "r"))
        defer { fclose(ro) }
        ConsoleLine.write("error: this cannot be written\n", to: ro)
    }

    @Test func `an empty string writes nothing`() throws {
        var protected = 0
        #expect(
            try captured {
                ConsoleLine.write("", to: $0) { write in
                    protected += 1
                    write()
                }
            }.isEmpty)
        #expect(protected == 0)
    }

    /// That it flushes, which the CLI's SIGPIPE handling relies on: the signal
    /// action is put back right after, so nothing may still be buffered.
    /// Every other test reads after `fclose`; this one reads a fully-buffered
    /// stream while it is still open, so only a real flush satisfies it.
    @Test func `write flushes, so the line is on disk before the stream closes`() throws {
        let path = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("idd136-flush-\(UUID().uuidString)").path
        defer { try? FileManager.default.removeItem(atPath: path) }
        let f = try #require(fopen(path, "w"))
        defer { fclose(f) }

        ConsoleLine.write("visible before close\n", to: f)

        let onDisk = (try? String(contentsOfFile: path, encoding: .utf8)) ?? ""
        #expect(
            onDisk == "visible before close\n",
            """
            Nothing reached the file while the stream was open (read \(onDisk.debugDescription)). \
            A regular-file stream is fully buffered, so this means the write was not flushed.
            """)
    }

}
