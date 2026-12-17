import Foundation
import RookKit

enum Rook {
    static let version = "0.1.0"
}

enum Out {
    static func say(_ s: String = "") { FileHandle.standardOutput.write(Data((s + "\n").utf8)) }
    static func write(_ s: String) { FileHandle.standardOutput.write(Data(s.utf8)) }
    static func fail(_ s: String) { FileHandle.standardError.write(Data(("rook: " + s + "\n").utf8)) }

    /// Is a person typing, rather than a GUI or a pipe?
    static var interactive: Bool { isatty(0) == 1 }

    static func colorEnabled(disabled: Bool) -> Bool {
        if disabled { return false }
        let env = ProcessInfo.processInfo.environment
        if let force = env["CLICOLOR_FORCE"], force != "0", !force.isEmpty { return true }
        if env["NO_COLOR"] != nil || env["TERM"] == "dumb" { return false }
        return isatty(1) == 1
    }

    static func seconds(_ ms: Int) -> String { String(format: "%.1f s", Double(ms) / 1000) }

    static func count(_ n: Int) -> String {
        switch n {
        case ..<10_000: return "\(n)"
        case ..<1_000_000: return String(format: "%.1fk", Double(n) / 1_000)
        case ..<1_000_000_000: return String(format: "%.1fM", Double(n) / 1_000_000)
        default: return String(format: "%.2fG", Double(n) / 1_000_000_000)
        }
    }
}

enum CLIError: Error {
    case usage(String)
}

/// `--name value` options, `--flag` switches and positional words.
struct Options {
    var positional: [String] = []
    var values: [String: String] = [:]
    var flags: Set<String> = []

    init(_ args: [String], values valued: Set<String>, flags known: Set<String>) throws {
        var i = 0
        while i < args.count {
            let a = args[i]
            if a.hasPrefix("--") {
                let name = String(a.dropFirst(2))
                if valued.contains(name) {
                    guard i + 1 < args.count else { throw CLIError.usage("--\(name) needs a value") }
                    values[name] = args[i + 1]
                    i += 2
                    continue
                }
                guard known.contains(name) else { throw CLIError.usage("unknown option \(a)") }
                flags.insert(name)
            } else {
                positional.append(a)
            }
            i += 1
        }
    }

    func int(_ name: String, in range: ClosedRange<Int>) throws -> Int? {
        guard let text = values[name] else { return nil }
        guard let n = Int(text), range.contains(n) else {
            throw CLIError.usage("--\(name) must be a whole number from \(range.lowerBound) to \(range.upperBound)")
        }
        return n
    }

    /// Seconds, given as a decimal; returned in milliseconds.
    func milliseconds(_ name: String) throws -> Int? {
        guard let text = values[name] else { return nil }
        guard let s = Double(text), s > 0, s <= 3600 else { throw CLIError.usage("--\(name) must be a number of seconds, like 2 or 0.5") }
        return Int(s * 1000)
    }

    /// A FEN from --fen or from the positional words, or the start position.
    func position(skipping: Int = 0) throws -> Position {
        let words = positional.dropFirst(skipping)
        let fen = values["fen"] ?? (words.isEmpty ? Position.startFEN : words.joined(separator: " "))
        do {
            return try Position(fen: fen)
        } catch {
            throw CLIError.usage("\(error)")
        }
    }
}

extension Position {
    /// A line of moves in SAN with move numbers: "12... Qd7 13. Rfe1 Rad8".
    func line(_ moves: [Move]) -> String {
        var pos = self
        var parts: [String] = []
        for (i, m) in moves.enumerated() {
            guard pos.legalMoves().contains(m) else { break }
            if pos.side == .white {
                parts.append("\(pos.fullmove). \(pos.san(m))")
            } else {
                parts.append(i == 0 ? "\(pos.fullmove)... \(pos.san(m))" : pos.san(m))
            }
            pos.make(m)
        }
        return parts.joined(separator: " ")
    }
}
