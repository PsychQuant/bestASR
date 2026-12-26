import Foundation

/// Everything the context directory yielded, ready for rendering and
/// disclosure (design D4/D9).
/// One enrollment voice sample: `<label>.<ext>` under `voices/` (#26).
public struct EnrollmentVoice: Sendable, Equatable {
    public let label: String
    public let path: String
    public init(label: String, path: String) {
        self.label = label
        self.path = path
    }
}

public struct LoadedContext: Sendable, Equatable {
    public let directory: String
    public let document: ContextDocument?
    /// Terms merged from plain-text term lists, after context.json terms.
    public let termListTerms: [String]
    /// Unsupported files that were loudly ignored (spec: Loudly ignore
    /// unsupported document formats).
    public let ignoredFiles: [String]
    /// Enrollment voice samples in `voices/`, sorted by label (#26). Reserved
    /// + local-only: never parsed as terms, never in ignoredFiles, never leaves
    /// the machine (spec context-calibration).
    public var voices: [EnrollmentVoice] = []

    /// All terms: context.json terms first, then term-list terms.
    public var allTerms: [String] {
        (document?.terms ?? []) + termListTerms
    }

    public var names: [ContextDocument.Name] { document?.names ?? [] }
    public var phrases: [String] { document?.phrases ?? [] }

    /// A context with no values behaves exactly like no context at all
    /// (spec: Zero impact when context is absent).
    public var isEmpty: Bool {
        allTerms.isEmpty && names.isEmpty && phrases.isEmpty
    }

    public static let ingestGuidance =
        "run the context-ingest skill (bestasr plugin) to convert it into context.json"
}

/// Resolves and loads the context directory (spec context-calibration:
/// Resolve the context directory by three-layer precedence; design D1/D4).
public enum ContextLoader {
    public static let cwdDirectoryName = ".bestasr/context"

    static let termListExtensions: Set<String> = ["txt", "md"]

    /// Three-layer resolution, first hit wins, no merging:
    /// explicit flag > ./.bestasr/context/ > ~/.bestasr/context/.
    /// The legacy ./bestasr-context/ layer was removed (breaking); migrate by
    /// renaming the directory to ./.bestasr/context/.
    public static func resolveDirectory(
        flag: String?,
        cwd: URL = URL(fileURLWithPath: FileManager.default.currentDirectoryPath),
        home: URL = FileManager.default.homeDirectoryForCurrentUser
    ) -> URL? {
        if let flag {
            return URL(fileURLWithPath: (flag as NSString).expandingTildeInPath)
        }
        let cwdCandidate = cwd.appendingPathComponent(cwdDirectoryName, isDirectory: true)
        if directoryExists(cwdCandidate) { return cwdCandidate }
        let globalCandidate = home.appendingPathComponent(".bestasr/context", isDirectory: true)
        if directoryExists(globalCandidate) { return globalCandidate }
        return nil
    }

    /// Load the resolved directory's contents. Returns nil when nothing
    /// resolves; an explicitly flagged directory that does not exist is a
    /// usage error (the caller named it — silence would hide a typo), and so
    /// is an unusable context.json in any resolved directory. A run calls
    /// `loadForRun`, which skips an unusable directory the caller did not name.
    public static func load(
        flag: String?,
        cwd: URL = URL(fileURLWithPath: FileManager.default.currentDirectoryPath),
        home: URL = FileManager.default.homeDirectoryForCurrentUser
    ) throws -> LoadedContext? {
        guard let directory = resolveDirectory(flag: flag, cwd: cwd, home: home) else {
            return nil
        }
        if flag != nil, !directoryExists(directory) {
            throw BestASRError.usage("context directory not found: \(directory.path)")
        }
        do {
            return try load(directory: directory)
        } catch let unusable as UnusableContext {
            throw unusable.usageError
        }
    }

    /// What a run gets from the context directory: the loaded context, or —
    /// when a directory the caller did not name cannot be used — no context
    /// and the warning that says so (#209).
    public struct Resolution: Sendable, Equatable {
        public let context: LoadedContext?
        public let warning: String?
    }

    /// `load(flag:)` for a run. A directory passed explicitly keeps every
    /// error. A directory found by the working-directory or global layer that
    /// cannot be read is skipped with a warning and the run continues without
    /// context (spec context-calibration: Load and validate the context.json
    /// schema): one stale file up the tree used to stop every transcription
    /// beneath it, whatever the audio. The next layer is not consulted — first
    /// hit wins, and a broken hit means no context, not a different one.
    public static func loadForRun(
        flag: String?,
        cwd: URL = URL(fileURLWithPath: FileManager.default.currentDirectoryPath),
        home: URL = FileManager.default.homeDirectoryForCurrentUser
    ) throws -> Resolution {
        if flag != nil {
            return Resolution(context: try load(flag: flag, cwd: cwd, home: home), warning: nil)
        }
        guard let directory = resolveDirectory(flag: nil, cwd: cwd, home: home) else {
            return Resolution(context: nil, warning: nil)
        }
        do {
            return Resolution(context: try load(directory: directory), warning: nil)
        } catch {
            let problem = (error as? UnusableContext)?.problem ?? error.localizedDescription
            return Resolution(context: nil, warning: skippedWarning(directory: directory, problem: problem))
        }
    }

    static func skippedWarning(directory: URL, problem: String) -> String {
        "context in \(directory.path) was found automatically but cannot be used, "
            + "so this run continues without context: \(problem). "
            + "Fix or remove the file to use this context again, or pass a context directory "
            + "explicitly (--context-dir, or context_dir over MCP)"
    }

    static func load(directory: URL) throws -> LoadedContext {
        let entries = (try? FileManager.default.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: nil)) ?? []

        var document: ContextDocument?
        var termListTerms: [String] = []
        var ignored: [String] = []
        var voices: [EnrollmentVoice] = []

        for entry in entries.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
            let ext = entry.pathExtension.lowercased()
            let fileName = entry.lastPathComponent
            if fileName == "context.json" {
                let data = try Data(contentsOf: entry)
                document = try ContextDocument.validate(data: data, fileName: entry.path)
            } else if termListExtensions.contains(ext) {
                termListTerms += parseTermList(try String(contentsOf: entry, encoding: .utf8))
            } else if ext.isEmpty && directoryExists(entry) {
                if fileName == "voices" { voices = collectVoices(in: entry) }
                continue  // other subdirectories are out of scope for v1
            } else {
                ignored.append(fileName)
            }
        }

        return LoadedContext(
            directory: directory.path,
            document: document,
            termListTerms: termListTerms,
            ignoredFiles: ignored,
            voices: voices
        )
    }

    static let voiceExtensions: Set<String> = ["wav", "m4a", "mp3"]

    /// Enrollment samples under `voices/` — reserved + local-only (#26). The
    /// filename stem is the verbatim speaker label; sorted by label for
    /// deterministic ordering.
    static func collectVoices(in dir: URL) -> [EnrollmentVoice] {
        let entries = (try? FileManager.default.contentsOfDirectory(
            at: dir, includingPropertiesForKeys: nil)) ?? []
        return entries
            .filter { voiceExtensions.contains($0.pathExtension.lowercased()) }
            .map { EnrollmentVoice(label: $0.deletingPathExtension().lastPathComponent, path: $0.path) }
            .sorted { $0.label < $1.label }
    }

    /// One term per line; blank lines and `#` comment lines are skipped
    /// (spec: Merge plain-text term lists).
    static func parseTermList(_ content: String) -> [String] {
        content.split(separator: "\n", omittingEmptySubsequences: true)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && !$0.hasPrefix("#") }
    }

    private static func directoryExists(_ url: URL) -> Bool {
        var isDirectory: ObjCBool = false
        return FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory)
            && isDirectory.boolValue
    }
}
