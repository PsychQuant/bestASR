import Foundation

/// What a `transcribe` run tells the reader besides the transcript path, and
/// where it goes (#136).
///
/// Three separate properties, each with its own test, because a test of one
/// cannot see a regression in another:
///
/// - *what* is rendered: `lines(for:explain:)`, which is pure;
/// - *where* it goes: `emit` and `destination`. The same strings sent to stdout
///   would be #136 again for anyone piping a transcript;
/// - *whether the command says it at all*: `report`, which the CLI calls with no
///   stream arguments. `bestasr-diagnostics-probe` runs the real `transcribe`
///   command body in a subprocess and the tests read both descriptors, so a
///   guard around the call, a changed default stream or a deleted call shows up
///   as missing bytes. It does not go through the root command's dispatch.
public enum TranscribeDiagnostics {

    /// The lines a run should surface, in order. Pure: no I/O, no globals.
    ///
    /// `--explain` renders the explanation block, which already contains the
    /// warnings inline and in context with the reasons; printing them again
    /// would duplicate. The default path renders the warnings alone, prefixed.
    /// The two are mutually exclusive by construction rather than by content
    /// comparison, so duplication is not merely absent, it is unrepresentable.
    public static func lines(for outcome: TranscribeOutcome, explain: Bool) -> [String] {
        if explain {
            return outcome.explanation.isEmpty ? [] : [outcome.explanation]
        }
        return outcome.warnings.map { "warning: \($0)" }
    }

    /// Where diagnostics go.
    ///
    /// Named rather than inlined so a test can assert it — the destination is
    /// precisely the half that a pure test of `lines(for:explain:)` cannot see,
    /// and a one-word change to `stdout` would reintroduce #136 for anyone
    /// piping a transcript while every string-level assertion stayed green.
    ///
    /// That protection was fitted one level away from where production reads,
    /// though, and the gap it left was real: `report` names this constant as its
    /// `err:` default, the CLI passes no streams, and *changing the default*
    /// leaves this assertion green because the constant itself is untouched.
    /// Measured: **461/461 green** with every warning on stdout. Asserting a
    /// constant only helps where something asserts that the constant is what
    /// runs — which is now `TranscribeDiagnosticsDefaultStreamTests`.
    ///
    /// The alternative — redirecting the process's real fd 2 around a call —
    /// tests the same property more directly and must not be used *here*:
    /// inside a test bundle, `close(2)` hands fd 2 to whatever the harness opens
    /// next, and restoring it then closes that resource out from under the
    /// harness. Correct technique, wrong host.
    public static let destination: UnsafeMutablePointer<FILE> = stderr

    /// Writes those lines to `stream`.
    ///
    /// Through `ConsoleLine`, which documents why neither
    /// `FileHandle.write(_:)` nor `fputs` is usable here and what the choice
    /// does not buy. The misuse it replaces predates #136, but #136 promoted it
    /// from `--explain`-only to the default path, and this repo ships skill
    /// templates that gate on `$?`. An exit code that stops describing what
    /// happened is the same defect this issue is named after, one layer out.
    public static func emit(
        for outcome: TranscribeOutcome, explain: Bool,
        to stream: UnsafeMutablePointer<FILE> = destination
    ) {
        for line in lines(for: outcome, explain: explain) {
            ConsoleLine.write(line + "\n", to: stream)
        }
    }

    /// Everything a completed `transcribe` run reports: the success line and
    /// the diagnostics.
    ///
    /// The success line comes first on a terminal and last everywhere else.
    /// That is the order `--explain` has always had: `print` buffered the line
    /// until exit whenever stdout was not a terminal. Written out here so that
    /// it does not depend on buffering, and so that a stdout whose reader has
    /// gone cannot end the process before the diagnostics are out.
    ///
    /// `protecting` runs the write of the diagnostics, and only that: the CLI
    /// passes `ignoringSIGPIPE`. It is not called when there are none.
    public static func report(
        _ outcome: TranscribeOutcome, explain: Bool,
        out: UnsafeMutablePointer<FILE> = stdout,
        err: UnsafeMutablePointer<FILE> = destination,
        protecting: (() -> Void) -> Void = { $0() }
    ) {
        let onTerminal = isatty(fileno(out)) != 0
        let success = "Wrote \(outcome.format) transcript to \(outcome.outputPath)\n"
        if onTerminal {
            fputs(success, out)
            fflush(out)
        }
        if !lines(for: outcome, explain: explain).isEmpty {
            protecting { emit(for: outcome, explain: explain, to: err) }
        }
        if !onTerminal { fputs(success, out) }
    }
}
