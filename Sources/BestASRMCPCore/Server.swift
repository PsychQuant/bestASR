import BestASRKit
import Foundation
import CheMCPKit

/// bestASR's MCP surface (#80, spec mcp-surface): a long-lived stdio server
/// linking BestASRKit directly — engine pipeline caches (CreateOnceStore)
/// persist across tool calls, so the second transcription never reloads the
/// model. stdout carries JSON-RPC exclusively; every human-facing diagnostic
/// goes to stderr.
public actor BestASRMCPServer {
    let core: CommandCore
    let server: Server
    /// Serializes `transcribe` so concurrent MCP requests can't overlap the
    /// single-model engine (verify findings F1/F2). Read-only tools bypass it.
    let transcribeGate = SingleFlight()
    /// Tracks opt-in async transcribe jobs (#86). Async work still routes
    /// through `transcribeGate`, so the single-model invariant holds.
    let jobs = JobRegistry()

    /// How long `transcribe_result` waits server-side before returning
    /// `still_running` — shorter than typical MCP client request timeouts so the
    /// result call cannot itself become the unbounded block it exists to avoid.
    static let resultWaitCap: Duration = .seconds(25)

    /// What a reply says when this program is not the version the plugin names
    /// (#216). The wrapper runs an older one when the release is missing or
    /// cannot be downloaded, and what it prints to stderr reaches nobody.
    let versionNote: String?

    public init(
        core: CommandCore = .live(),
        pluginVersion: String? = ProcessInfo.processInfo.environment["BESTASR_PLUGIN_VERSION"]
    ) {
        self.core = core
        self.versionNote = Self.versionNote(pluginVersion: pluginVersion)
        self.server = Server(
            name: "bestasr-mcp",
            version: BestASRVersion.current,
            capabilities: .init(tools: .init())
        )
    }

    /// Serves standard input and output until the input ends, and then ends the process.
    public func run() async -> Never {
        await registerHandlers()
        await StdioServer.run(server)
    }

    static func versionNote(pluginVersion: String?) -> String? {
        guard let pluginVersion, !pluginVersion.isEmpty, pluginVersion != BestASRVersion.current
        else { return nil }
        return "note: the bestasr plugin is \(pluginVersion), and the program that answered is "
            + "\(BestASRVersion.current). That is expected for a program you built yourself. Otherwise "
            + "restart Claude Code to download the matching one; if this note stays, release "
            + "v\(pluginVersion) of bestLocalAI/bestASR may be missing or could not be downloaded."
    }

    // MARK: - Tools (internal so tests enumerate + cross-check dispatch)

    static func defineTools() -> [Tool] {
        [
            Tool(
                name: "transcribe",
                description: "Transcribe an audio file with the best measured backend/model for "
                    + "this machine (benchmark-driven routing). Supports context biasing "
                    + "(top-down / prompt biasing: domain vocabulary, names) via context_dir "
                    + "and speaker diarization. Returns the transcript text plus an "
                    + "explanation of what was selected and why.",
                inputSchema: .object([
                    "type": .string("object"),
                    "properties": .object([
                        "audio_path": .object([
                            "type": .string("string"),
                            "description": .string("Absolute path to the audio file"),
                        ]),
                        "language": .object([
                            "type": .string("string"),
                            "description": .string("Two-letter language code, or 'auto' (default)"),
                        ]),
                        "format": .object([
                            "type": .string("string"),
                            "description": .string("Output format: txt | srt | vtt | json (default txt)"),
                        ]),
                        "output_path": .object([
                            "type": .string("string"),
                            "description": .string(
                                "Where to write the transcript file; omitted = temporary file, "
                                    + "content returned either way"),
                        ]),
                        "diarize": .object([
                            "type": .string("boolean"),
                            "description": .string("Label cues with acoustic speakers"),
                        ]),
                        "hallucination_filter": .object([
                            "type": .string("string"),
                            "description": .string(
                                "Strip decoder hallucinations before writing: "
                                    + "off | denylist (default denylist)"),
                        ]),
                        "context_dir": .object([
                            "type": .string("string"),
                            "description": .string(
                                "Context documents directory for context biasing "
                                    + "(default: three-layer resolution)"),
                        ]),
                        "profile": .object([
                            "type": .string("string"),
                            "description": .string("Effort profile: auto | low | medium | high | xhigh | max"),
                        ]),
                        "backend": .object([
                            "type": .string("string"),
                            "description": .string("Backend override (default: routed)"),
                        ]),
                        "model": .object([
                            "type": .string("string"),
                            "description": .string("Model override (default: routed)"),
                        ]),
                        "async": .object([
                            "type": .string("boolean"),
                            "description": .string(
                                "Opt-in async mode (default false = synchronous, unchanged). "
                                    + "true returns a job_id immediately; poll transcribe_status / "
                                    + "transcribe_result. Use for long audio that would trip the "
                                    + "client request timeout."),
                        ]),
                    ]),
                    "required": .array([.string("audio_path")]),
                ]),
                annotations: .init(readOnlyHint: false, openWorldHint: false)
            ),
            Tool(
                name: "recommend",
                description: "Recommend the best backend/model for an audio file WITHOUT "
                    + "transcribing — measured numbers when benchmark data exists, honest "
                    + "cold-start prior otherwise. Returns JSON.",
                inputSchema: .object([
                    "type": .string("object"),
                    "properties": .object([
                        "audio_path": .object([
                            "type": .string("string"),
                            "description": .string("Absolute path to the audio file"),
                        ]),
                        "language": .object([
                            "type": .string("string"),
                            "description": .string("Two-letter language code, or 'auto' (default)"),
                        ]),
                        "profile": .object([
                            "type": .string("string"),
                            "description": .string("Effort profile: auto | low | medium | high | xhigh | max"),
                        ]),
                    ]),
                    "required": .array([.string("audio_path")]),
                ]),
                annotations: .init(readOnlyHint: true, openWorldHint: false)
            ),
            Tool(
                name: "list_backends",
                description: "List ASR backend availability on this machine.",
                inputSchema: .object([
                    "type": .string("object"),
                    "properties": .object([:]),
                ]),
                annotations: .init(readOnlyHint: true, openWorldHint: false)
            ),
            Tool(
                name: "list_models",
                description: "Show the model grid: whisper sizes plus the mlx-audio catalog "
                    + "with priority tiers and pinned revisions.",
                inputSchema: .object([
                    "type": .string("object"),
                    "properties": .object([:]),
                ]),
                annotations: .init(readOnlyHint: true, openWorldHint: false)
            ),
            Tool(
                name: "corpus_add",
                description: "Register a ground-truth corpus (audio + reference SRT) so future "
                    + "benchmarks can measure accuracy on YOUR material.",
                inputSchema: .object([
                    "type": .string("object"),
                    "properties": .object([
                        "audio_path": .object([
                            "type": .string("string"),
                            "description": .string("Absolute path to the audio file"),
                        ]),
                        "reference_path": .object([
                            "type": .string("string"),
                            "description": .string("Absolute path to the reference .srt"),
                        ]),
                        "language": .object([
                            "type": .string("string"),
                            "description": .string("Two-letter language code (en/zh/ja/...)"),
                        ]),
                        "name": .object([
                            "type": .string("string"),
                            "description": .string("Corpus name (default: audio filename)"),
                        ]),
                    ]),
                    "required": .array([
                        .string("audio_path"), .string("reference_path"), .string("language"),
                    ]),
                ]),
                annotations: .init(readOnlyHint: false, openWorldHint: false)
            ),
            Tool(
                name: "transcribe_status",
                description: "Check an async transcribe job (started via transcribe with "
                    + "async=true). Returns running | done | failed (+ error). Cheap, "
                    + "non-blocking — use transcribe_result to fetch the transcript.",
                inputSchema: .object([
                    "type": .string("object"),
                    "properties": .object([
                        "job_id": .object([
                            "type": .string("string"),
                            "description": .string("Job id returned by an async transcribe call"),
                        ])
                    ]),
                    "required": .array([.string("job_id")]),
                ]),
                annotations: .init(readOnlyHint: true, openWorldHint: false)
            ),
            Tool(
                name: "transcribe_result",
                description: "Fetch an async transcribe job's result. Long-polls server-side "
                    + "until the job finishes or a cap elapses, then returns the transcript, "
                    + "a still_running marker (call again), or the typed error.",
                inputSchema: .object([
                    "type": .string("object"),
                    "properties": .object([
                        "job_id": .object([
                            "type": .string("string"),
                            "description": .string("Job id returned by an async transcribe call"),
                        ])
                    ]),
                    "required": .array([.string("job_id")]),
                ]),
                annotations: .init(readOnlyHint: true, openWorldHint: false)
            ),
        ]
    }

    func registerHandlers() async {
        let tools = Self.defineTools()
        await server.setHandler(for: ListTools.self) { _, _ in
            ListTools.Result(tools: tools)
        }
        await server.setHandler(for: CallTool.self) { [weak self] params, _ in
            guard let self else {
                return CallTool.Result(content: [.text("server unavailable")], isError: true)
            }
            return await self.execute(name: params.name, arguments: params.arguments ?? [:])
        }
    }

    /// Dispatch — every failure becomes a loud tool error; the server loop
    /// never dies on a bad call (spec mcp-surface: errors are loud and typed).
    func execute(name: String, arguments: [String: Value]) async -> CallTool.Result {
        let result = await answer(name: name, arguments: arguments)
        guard let versionNote, ["list_backends", "transcribe", "transcribe_result"].contains(name)
        else { return result }
        // An item of its own, so a JSON reply can still be parsed.
        return CallTool.Result(
            content: result.content + [.text(versionNote)], isError: result.isError)
    }

    private func answer(name: String, arguments: [String: Value]) async -> CallTool.Result {
        do {
            let text = try await dispatch(name: name, arguments: arguments)
            return CallTool.Result(content: [.text(text)], isError: false)
        } catch {
            let message: String
            if let t = error as? TranscriptionError {
                message = "[\(t.backend)] \(t.message)"
            } else if let described = (error as? LocalizedError)?.errorDescription {
                // BestASRError et al. carry a human message via errorDescription;
                // rendering the raw enum case (`usage("…")`) leaks the wrapper (F6).
                message = described
            } else {
                message = String(describing: error)
            }
            return CallTool.Result(content: [.text(message)], isError: true)
        }
    }

    func dispatch(name: String, arguments args: [String: Value]) async throws -> String {
        switch name {
        case "transcribe":
            // Parse synchronously OUTSIDE the gate: a malformed call fails fast
            // and in parallel — only real transcriptions queue (F1/F2).
            let audioPath = try requiredString("audio_path", in: args)
            let selection = SelectionRequest(
                profileName: args["profile"]?.stringValue ?? "auto",
                backendOverride: args["backend"]?.stringValue,
                modelOverride: args["model"]?.stringValue,
                requestedLanguage: languageOrNil(args["language"]?.stringValue),
                contextDir: args["context_dir"]?.stringValue
            )
            let format = args["format"]?.stringValue ?? "txt"
            let outputWasProvided = args["output_path"]?.stringValue != nil
            let output = args["output_path"]?.stringValue
                ?? FileManager.default.temporaryDirectory
                    .appendingPathComponent("bestasr-mcp-\(UUID().uuidString).\(format)").path
            let diarize = args["diarize"]?.boolValue ?? false
            // Parse the filter mode outside the gate too — an unknown value is a
            // usage error that should fail fast, not queue behind a transcription.
            let hallucinationFilter: HallucinationFilterMode
            if let raw = args["hallucination_filter"]?.stringValue {
                guard let mode = HallucinationFilterMode(rawValue: raw) else {
                    throw BestASRError.usage(
                        "unknown hallucination_filter: '\(raw)'; valid values are "
                            + HallucinationFilterMode.allCases.map(\.rawValue).joined(separator: ", "))
                }
                hallucinationFilter = mode
            } else {
                hallucinationFilter = .denylist
            }
            let isAsync = args["async"]?.boolValue ?? false
            let core = self.core
            let gate = self.transcribeGate
            // The actual transcription, wrapped so the sync and async paths share
            // it. Runs through SingleFlight so at most one transcription hits the
            // single-model engine at a time (#80 F1/F2) — true for async jobs too.
            let work: @Sendable () async throws -> String = {
                try await gate.run {
                    let outcome = try await core.transcribe(
                        audioPath: audioPath,
                        selection: selection,
                        formatName: format,
                        outputPath: output,
                        diarize: diarize,
                        hallucinationFilter: hallucinationFilter
                    )
                    // Clean up only the temp file WE created (output_path omitted);
                    // a caller-supplied path is theirs to keep (F3). Runs after
                    // read-back, and on the error path too — so no leak either way.
                    defer {
                        if !outputWasProvided {
                            try? FileManager.default.removeItem(atPath: outcome.outputPath)
                        }
                    }
                    // A produced-but-unreadable transcript is a loud runtime failure,
                    // not an empty success (F4 / spec: errors are never swallowed).
                    guard
                        let content = try? String(
                            contentsOfFile: outcome.outputPath, encoding: .utf8)
                    else {
                        throw BestASRError.runtime(
                            "transcript written to \(outcome.outputPath) but could not be read back")
                    }
                    var reply = content + "\n---\n" + outcome.explanation
                    // Only report a file path when the caller asked for one; the temp
                    // is deleted above, so pointing at it would dangle.
                    if outputWasProvided {
                        reply += "\ntranscript file: \(outcome.outputPath)"
                    }
                    return reply
                }
            }
            // Opt-in async (#86): kick the work off in the background and return a
            // job id at once. Sync default runs the work inline (unchanged).
            if isAsync {
                let jobId = await jobs.start(work)
                return Self.json(["job_id": jobId, "status": "running"])
            }
            return try await work()

        case "transcribe_status":
            let jobId = try requiredString("job_id", in: args)
            guard let state = await jobs.status(jobId) else {
                throw BestASRError.usage("unknown job: \(jobId)")
            }
            switch state {
            case .running: return Self.json(["job_id": jobId, "status": "running"])
            case .done: return Self.json(["job_id": jobId, "status": "done"])
            case .failed(let message):
                return Self.json(["job_id": jobId, "status": "failed", "error": message])
            }

        case "transcribe_result":
            let jobId = try requiredString("job_id", in: args)
            switch await jobs.awaitResult(jobId, cap: Self.resultWaitCap) {
            case .result(let transcript): return transcript
            case .stillRunning: return Self.json(["job_id": jobId, "status": "still_running"])
            case .failed(let message): throw BestASRError.runtime(message)
            case .unknown: throw BestASRError.usage("unknown job: \(jobId)")
            }

        case "recommend":
            let audioPath = try requiredString("audio_path", in: args)
            let selection = SelectionRequest(
                profileName: args["profile"]?.stringValue ?? "auto",
                backendOverride: nil,
                modelOverride: nil,
                requestedLanguage: languageOrNil(args["language"]?.stringValue)
            )
            return try await core.recommendJSON(audioPath: audioPath, selection: selection)

        case "list_backends":
            return await core.listBackends()

        case "list_models":
            return core.listModels()

        case "corpus_add":
            let row = try CorpusRegistry.add(
                audioPath: try requiredString("audio_path", in: args),
                referencePath: try requiredString("reference_path", in: args),
                language: try requiredString("language", in: args),
                name: args["name"]?.stringValue,
                store: BenchmarkStore()
            )
            return "registered corpus '\(row.name)' (\(row.language))"

        default:
            throw BestASRError.usage("unknown tool: \(name)")
        }
    }

    private func requiredString(_ key: String, in args: [String: Value]) throws -> String {
        guard let value = args[key]?.stringValue, !value.isEmpty else {
            throw BestASRError.usage("missing required argument: \(key)")
        }
        return value
    }

    /// "auto" and absence both mean nil (detect).
    private func languageOrNil(_ raw: String?) -> String? {
        guard let raw, raw != "auto" else { return nil }
        return raw
    }

    /// Serialize a small string→string reply as JSON (correct escaping via
    /// JSONSerialization — job error messages may contain quotes/newlines).
    static func json(_ obj: [String: String]) -> String {
        guard
            let data = try? JSONSerialization.data(
                withJSONObject: obj, options: [.sortedKeys]),
            let string = String(data: data, encoding: .utf8)
        else { return "{}" }
        return string
    }
}
