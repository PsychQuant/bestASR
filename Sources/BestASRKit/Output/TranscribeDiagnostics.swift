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
        let lines = lines(for: outcome, explain: explain)
        guard !lines.isEmpty else { return }
        // The transcript is already on disk when this runs. If whatever read
        // the diagnostics has gone away, the write must fail, not end the
        // process with SIGPIPE and turn a finished run into exit 141.
        //
        // The setting belongs to the open file, which other processes may
        // share (a shell group's common `2>` pipe), so it is put back.
        // `ConsoleLine` flushes, so nothing is left to write by then.
        let fd = fileno(stream)
        let previous = fcntl(fd, F_GETNOSIGPIPE)
        _ = fcntl(fd, F_SETNOSIGPIPE, 1)
        defer { if previous == 0 { _ = fcntl(fd, F_SETNOSIGPIPE, 0) } }
        for line in lines {
            ConsoleLine.write(line + "\n", to: stream)
        }
    }

    /// Everything a completed `transcribe` run reports: the success line, then
    /// the diagnostics.
    ///
    /// The success line is deliberately *not* flushed. It goes through stdio's
    /// own buffer, as the `print` it replaces did, and that is what keeps
    /// `--explain` output unchanged: on a terminal the line appears first; when
    /// stdout is a file or a pipe it is written as the process exits, after the
    /// diagnostics. It also means that a stdout whose reader has gone raises
    /// SIGPIPE only then, when the diagnostics are already out.
    public static func report(
        _ outcome: TranscribeOutcome, explain: Bool,
        out: UnsafeMutablePointer<FILE> = stdout,
        err: UnsafeMutablePointer<FILE> = destination
    ) {
        fputs("Wrote \(outcome.format) transcript to \(outcome.outputPath)\n", out)
        emit(for: outcome, explain: explain, to: err)
    }
}
