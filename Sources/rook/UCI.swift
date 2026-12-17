import Foundation
import RookKit

/// The Universal Chess Interface, spoken on standard input and output, so any chess GUI can use Rook.
final class UCI {
    let engine = Engine()
    var position = Position.start
    let queue = DispatchQueue(label: "rook.search")
    var stop = StopFlag()

    func run() -> Int32 {
        if Out.interactive {
            Out.say("Rook \(Rook.version) · a UCI chess engine. Type 'uci' to begin, or 'quit' and then 'rook play' to play a game.")
        }
        while let line = readLine() {
            if !handle(line.trimmingCharacters(in: .whitespaces)) { break }
        }
        stop.set()
        queue.sync {}
        return 0
    }

    /// Waits for a running search to finish (one with a limit) before changing anything it reads.
    func settle() { queue.sync {} }

    func handle(_ line: String) -> Bool {
        let words = line.split(whereSeparator: { $0 == " " || $0 == "\t" }).map(String.init)
        guard let command = words.first else { return true }
        switch command {
        case "uci":
            Out.say("id name Rook \(Rook.version)")
            Out.say("id author Monsef Kounka")
            Out.say("option name Hash type spin default 32 min 1 max 1024")
            Out.say("option name Clear Hash type button")
            Out.say("uciok")
        case "isready":
            Out.say("readyok")
        case "ucinewgame":
            settle()
            engine.newGame()
            position = .start
        case "setoption":
            settle()
            setOption(words)
        case "position":
            settle()
            setPosition(words)
        case "go":
            settle()
            go(words)
        case "stop":
            stop.set()
            settle()
        case "ponderhit":
            break
        case "quit":
            return false
        case "d":
            settle()
            Out.say(BoardView.render(position, flipped: false, color: false, lastMove: nil))
            Out.say("FEN: \(position.fen)")
        case "eval":
            settle()
            Out.say("Static evaluation: \(Score.centipawns(Eval.evaluate(position))) for \(position.side == .white ? "White" : "Black")")
        case "perft":
            settle()
            if words.count > 1, let depth = Int(words[1]), (1...8).contains(depth) {
                var pos = position
                Out.say("Nodes searched: \(pos.perft(depth))")
            }
        default:
            Out.say("info string Unknown command: \(line)")
        }
        return true
    }

    func setOption(_ words: [String]) {
        guard let nameAt = words.firstIndex(of: "name") else { return }
        let valueAt = words.firstIndex(of: "value") ?? words.endIndex
        let name = words[(nameAt + 1)..<valueAt].joined(separator: " ").lowercased()
        let value = valueAt < words.endIndex ? words[(valueAt + 1)...].joined(separator: " ") : ""
        switch name {
        case "hash":
            if let mb = Int(value), (1...1024).contains(mb) { engine.setHash(megabytes: mb) }
        case "clear hash":
            engine.newGame()
        default:
            Out.say("info string Unknown option: \(name)")
        }
    }

    func setPosition(_ words: [String]) {
        let movesAt = words.firstIndex(of: "moves") ?? words.endIndex
        var pos: Position
        if words.count > 1 && words[1] == "fen" {
            do {
                pos = try Position(fen: words[2..<movesAt].joined(separator: " "))
            } catch {
                Out.say("info string \(error)")
                return
            }
        } else {
            pos = .start
        }
        for text in words.dropFirst(movesAt + 1) {
            guard let m = pos.move(uci: text) else {
                Out.say("info string Illegal move: \(text)")
                break
            }
            pos.make(m)
        }
        position = pos
    }

    func go(_ words: [String]) {
        var limits = Limits()
        let white = position.side == .white
        var i = 1
        func next() -> Int? { i + 1 < words.count ? Int(words[i + 1]) : nil }
        while i < words.count {
            switch words[i] {
            case "wtime": if white { limits.timeLeft = next() }
            case "btime": if !white { limits.timeLeft = next() }
            case "winc": if white { limits.increment = next() ?? 0 }
            case "binc": if !white { limits.increment = next() ?? 0 }
            case "movestogo": limits.movesToGo = next()
            case "depth": limits.depth = next()
            case "nodes": limits.nodes = next()
            case "movetime": limits.moveTime = next()
            case "infinite": limits.infinite = true
            default: break
            }
            i += 1
        }
        let unlimited = limits.depth == nil && limits.nodes == nil && limits.moveTime == nil && limits.timeLeft == nil
        if unlimited { limits.infinite = true }
        let stop = StopFlag()
        self.stop = stop
        let pos = position, engine = engine, infinite = limits.infinite
        queue.async { [limits] in
            let result = engine.search(pos, limits: limits, stop: stop) { r in
                let pv = r.pv.map(\.description).joined(separator: " ")
                Out.say("info depth \(r.depth) seldepth \(r.seldepth) score \(r.score.uci) nodes \(r.nodes) nps \(r.nps) hashfull \(r.hashfull) time \(r.milliseconds) pv \(pv)")
            }
            // In infinite mode the answer waits for "stop", even when the search has nothing left to do.
            while infinite && !stop.isSet { Thread.sleep(forTimeInterval: 0.002) }
            if let move = result.move {
                var text = "bestmove \(move)"
                if let ponder = result.ponder { text += " ponder \(ponder)" }
                Out.say(text)
            } else {
                Out.say("bestmove 0000")
            }
        }
    }
}
