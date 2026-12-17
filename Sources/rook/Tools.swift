import Foundation
import RookKit

enum Tools {
    static func now() -> UInt64 { DispatchTime.now().uptimeNanoseconds }
    static func ms(since start: UInt64) -> Int { Int((now() - start) / 1_000_000) }

    static func perft(_ args: [String], divide: Bool) throws -> Int32 {
        let o = try Options(args, values: ["fen"], flags: [])
        guard let first = o.positional.first, let depth = Int(first), (1...10).contains(depth) else {
            throw CLIError.usage("\(divide ? "divide" : "perft") needs a depth from 1 to 10, like: rook \(divide ? "divide" : "perft") 5")
        }
        var pos = try o.position(skipping: 1)
        let start = now()
        var nodes: UInt64 = 0
        if divide {
            for (m, n) in pos.divide(depth).sorted(by: { $0.0.description < $1.0.description }) {
                Out.say("\(m): \(n)")
                nodes += n
            }
            Out.say()
        } else {
            nodes = pos.perft(depth)
        }
        let elapsed = max(1, ms(since: start))
        Out.say("\(nodes) nodes · \(Out.seconds(elapsed)) · \(Out.count(Int(nodes) * 1000 / elapsed)) nodes/s")
        return 0
    }

    /// Published counts from the Chess Programming Wiki's "Perft Results" page.
    static let suite: [(name: String, fen: String, counts: [UInt64])] = [
        ("Start position", Position.startFEN, [20, 400, 8902, 197_281, 4_865_609, 119_060_324]),
        ("Kiwipete", "r3k2r/p1ppqpb1/bn2pnp1/3PN3/1p2P3/2N2Q1p/PPPBBPPP/R3K2R w KQkq -", [48, 2039, 97862, 4_085_603, 193_690_690]),
        ("Position 3", "8/2p5/3p4/KP5r/1R3p1k/8/4P1P1/8 w - - 0 1", [14, 191, 2812, 43238, 674_624, 11_030_083]),
        ("Position 4", "r3k2r/Pppp1ppp/1b3nbN/nP6/BBP1P3/q4N2/Pp1P2PP/R2Q1RK1 w kq - 0 1", [6, 264, 9467, 422_333, 15_833_292]),
        ("Position 4, mirrored", "r2q1rk1/pP1p2pp/Q4n2/bbp1p3/Np6/1B3NBn/pPPP1PPP/R3K2R b KQ - 0 1", [6, 264, 9467, 422_333, 15_833_292]),
        ("Position 5", "rnbq1k1r/pp1Pbppp/2p5/8/2B5/8/PPP1NnPP/RNBQK2R w KQ - 1 8", [44, 1486, 62379, 2_103_487, 89_941_194]),
        ("Position 6", "r4rk1/1pp1qppp/p1np1n2/2b1p1B1/2B1P1b1/P1NP1N2/1PP1QPPP/R4RK1 w - - 0 10", [46, 2079, 89890, 3_894_594, 164_075_551]),
    ]

    static func verify(_ args: [String]) throws -> Int32 {
        let o = try Options(args, values: [], flags: ["deep"])
        let deep = o.flags.contains("deep")
        var failures = 0
        var total: UInt64 = 0
        let start = now()
        for test in suite {
            // The quick check stops where a position passes about a million nodes; --deep goes to the last published depth.
            var depth = test.counts.count
            if !deep, let big = test.counts.firstIndex(where: { $0 > 1_000_000 }) { depth = big + 1 }
            var pos = try Position(fen: test.fen)
            let t = now()
            let nodes = pos.perft(depth)
            total += nodes
            let ok = nodes == test.counts[depth - 1]
            if !ok { failures += 1 }
            let name = test.name.padding(toLength: 22, withPad: " ", startingAt: 0)
            let mark = ok ? "✓" : "✗"
            var text = "\(mark) \(name) depth \(depth)  \(String(nodes).leftPad(11))"
            if !ok { text += "  expected \(test.counts[depth - 1])" }
            text += "  \(Out.seconds(ms(since: t)))"
            Out.say(text)
        }
        let elapsed = max(1, ms(since: start))
        Out.say()
        Out.say(failures == 0
            ? "All \(suite.count) positions match · \(Out.count(Int(total))) nodes in \(Out.seconds(elapsed)) · \(Out.count(Int(total) * 1000 / elapsed)) nodes/s"
            : "\(failures) of \(suite.count) positions don't match.")
        return failures == 0 ? 0 : 1
    }

    static let benchPositions = suite.map(\.fen) + [
        "r1bqkb1r/pppp1ppp/2n2n2/4p3/2B1P3/5N2/PPPP1PPP/RNBQK2R w KQkq - 4 4",
        "r2q1rk1/pp2bppp/2n1pn2/3p4/2PP4/2N1PN2/PP3PPP/R2QKB1R w KQ - 0 9",
        "8/8/3k4/8/2PK4/8/8/8 w - - 0 1",
        "6k1/5ppp/8/8/8/2Q5/5PPP/6K1 w - - 0 1",
    ]

    static func bench(_ args: [String]) throws -> Int32 {
        let o = try Options(args, values: ["depth"], flags: [])
        let depth = try o.int("depth", in: 1...30) ?? 9
        var total = 0
        let start = now()
        for (i, fen) in benchPositions.enumerated() {
            let engine = Engine(hashMB: 16)
            let r = engine.search(try Position(fen: fen), limits: Limits(depth: depth))
            let nodes = r.report?.nodes ?? 0
            total += nodes
            Out.say("Position \(String(i + 1).leftPad(2))  \(String(nodes).leftPad(9)) nodes  best \(r.move?.description ?? "-")")
        }
        let elapsed = max(1, ms(since: start))
        Out.say()
        Out.say("\(total) nodes · \(Out.seconds(elapsed)) · \(Out.count(total * 1000 / elapsed)) nodes/s (depth \(depth))")
        return 0
    }

    static func analyze(_ args: [String]) throws -> Int32 {
        let o = try Options(args, values: ["time", "depth", "fen"], flags: ["no-color"])
        let pos = try o.position()
        var limits = Limits(depth: try o.int("depth", in: 1...60))
        if limits.depth == nil { limits.moveTime = try o.milliseconds("time") ?? 5000 }
        Out.say(BoardView.render(pos, flipped: false, color: Out.colorEnabled(disabled: o.flags.contains("no-color")), lastMove: nil))
        Out.say()
        guard !pos.legalMoves().isEmpty else {
            Out.say(pos.inCheck ? "Checkmate: \(pos.side == .white ? "White" : "Black") has been mated." : "Stalemate: no legal moves.")
            return 0
        }
        Out.say("depth  eval      nodes   time    best line")
        let result = Engine().search(pos, limits: limits) { r in
            let score = pos.side == .white ? r.score : r.score.negated
            let eval = score.description.padding(toLength: 6, withPad: " ", startingAt: 0)
            let columns = [String(r.depth).leftPad(5), eval, Out.count(r.nodes).leftPad(7), Out.seconds(r.milliseconds).leftPad(6)]
            Out.say(columns.joined(separator: "  ") + "   " + pos.line(r.pv))
        }
        if let m = result.move {
            let score = result.report.map { pos.side == .white ? $0.score : $0.score.negated }
            Out.say()
            var text = "Best move: \(pos.san(m))"
            if let score { text += "  (\(score), from White's side)" }
            Out.say(text)
        }
        return 0
    }
}

extension String {
    func leftPad(_ width: Int) -> String { count >= width ? self : String(repeating: " ", count: width - count) + self }
}
