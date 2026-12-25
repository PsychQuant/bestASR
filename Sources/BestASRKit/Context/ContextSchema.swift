import Foundation

/// The context.json v1 document — the frozen contract between the core and
/// the plugin workflows (spec context-calibration: Load and validate the
/// context.json schema; design D2). `names` absorbs speakers: a speaker is a
/// name with a role.
public struct ContextDocument: Codable, Sendable, Equatable {
    public struct Name: Codable, Sendable, Equatable {
        public let name: String
        public let aliases: [String]?
        public let role: String?

        public init(name: String, aliases: [String]? = nil, role: String? = nil) {
            self.name = name
            self.aliases = aliases
            self.role = role
        }
    }

    public static let supportedVersion = 1

    public let version: Int
    public let language: String?
    public let terms: [String]?
    public let names: [Name]?
    public let phrases: [String]?
    /// Free text for the proofreading agent only — never rendered into the prompt.
    public let notes: String?

    public init(
        version: Int = ContextDocument.supportedVersion,
        language: String? = nil,
        terms: [String]? = nil,
        names: [Name]? = nil,
        phrases: [String]? = nil,
        notes: String? = nil
    ) {
        self.version = version
        self.language = language
        self.terms = terms
        self.names = names
        self.phrases = phrases
        self.notes = notes
    }

    private enum CodingKeys: String, CodingKey {
        case version, language, terms, names, phrases, notes
    }

    /// A file without `version` predates the field and is read as version 1
    /// (#209): early context-ingest runs wrote v1 documents without it. Only an
    /// absent key qualifies — an explicit `null` is a malformed value, so it is
    /// decoded as an Int and refused like any other wrong type.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        version = container.contains(.version)
            ? try container.decode(Int.self, forKey: .version)
            : ContextDocument.supportedVersion
        language = try container.decodeIfPresent(String.self, forKey: .language)
        terms = try container.decodeIfPresent([String].self, forKey: .terms)
        names = try container.decodeIfPresent([Name].self, forKey: .names)
        phrases = try container.decodeIfPresent([String].self, forKey: .phrases)
        notes = try container.decodeIfPresent(String.self, forKey: .notes)
    }

    /// Decode + validate a context.json payload. Malformed JSON and unknown
    /// versions are usage errors naming the file (spec scenarios); a field
    /// that is missing or has the wrong type is named in the message.
    public static func load(data: Data, fileName: String) throws -> ContextDocument {
        do {
            return try validate(data: data, fileName: fileName)
        } catch let unusable as UnusableContext {
            throw unusable.usageError
        }
    }

    /// `load` without the way out: what is wrong, naming the file. Which way
    /// out applies depends on how the directory was found (#209), so the
    /// caller adds it.
    static func validate(data: Data, fileName: String) throws -> ContextDocument {
        let document: ContextDocument
        do {
            document = try JSONDecoder().decode(ContextDocument.self, from: data)
        } catch {
            throw UnusableContext(
                problem: "cannot parse \(fileName): \(describe(error, data: data)); "
                    + "expected a version-\(supportedVersion) context document"
            )
        }
        guard document.version == supportedVersion else {
            throw UnusableContext(
                problem: "\(fileName) declares version \(document.version); "
                    + "version \(supportedVersion) is supported"
            )
        }
        return document
    }

    /// The way out when a context.json cannot be used (#209).
    static let otherDirectoryHint =
        "To transcribe without it, pass another folder as the context directory "
        + "(--context-dir, or context_dir over MCP)"

    /// Say which field is at fault. Foundation's own description of a
    /// missing key reads "The data couldn't be read because it is missing.",
    /// which sounds like a missing file (#209).
    ///
    /// Foundation reports a number that does not fit the expected integer
    /// (`1.5`, or one beyond `Int`) exactly like broken syntax, without a path.
    /// `data` is what tells the two apart.
    static func describe(_ error: Error, data: Data? = nil) -> String {
        guard let decodingError = error as? DecodingError else {
            return error.localizedDescription
        }
        func path(_ codingPath: [CodingKey], _ last: CodingKey? = nil) -> String {
            let keys = codingPath + (last.map { [$0] } ?? [])
            let parts = keys.map { key in key.intValue.map { "[\($0)]" } ?? key.stringValue }
            let joined = parts.joined(separator: ".").replacingOccurrences(of: ".[", with: "[")
            return joined.isEmpty ? "the top level" : "`\(joined)`"
        }
        switch decodingError {
        case .keyNotFound(let key, let context):
            return "required field \(path(context.codingPath, key)) is missing"
        case .typeMismatch(let type, let context):
            return "field \(path(context.codingPath)) has the wrong type (expected \(type))"
        case .valueNotFound(let type, let context):
            return "field \(path(context.codingPath)) is null (expected \(type))"
        case .dataCorrupted(let context):
            if context.codingPath.isEmpty {
                if let data, (try? JSONSerialization.jsonObject(with: data)) != nil {
                    // `version` is the only integer in the schema.
                    return "field `version` is not a whole number bestasr can read"
                }
                return "the file is not valid JSON"
            }
            return "field \(path(context.codingPath)) is invalid: \(context.debugDescription)"
        @unknown default:
            return error.localizedDescription
        }
    }
}

/// A context file that cannot be used, described without the way out (#209).
///
/// A directory the caller named is a usage error that says how to run without
/// it; one found by the working-directory or global layer is skipped with a
/// warning instead (spec context-calibration: Load and validate the
/// context.json schema).
struct UnusableContext: Error, Equatable {
    let problem: String

    var usageError: BestASRError {
        .usage(problem + ". " + ContextDocument.otherDirectoryHint)
    }
}
