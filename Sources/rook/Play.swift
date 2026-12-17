import Foundation
import RookKit

/// A game against Rook in the terminal.
struct Play {
    var pos: Position
    let human: Side
    let limits: Limits
    let color: Bool
    var flipped: Bool
    var played: [String] = []
    var lastMove: Move?
    let startSide: Side
    let startNumber: Int
    let engine = Engine()

    static let help = """
    Type a move in algebraic notation (e4, Nf3, exd5, O-O, e8=Q) or as squares (e2e4).
    Other commands:
      moves    list your legal moves         hint     ask Rook for a suggestion
      undo     take back your last move      flip     turn the board around
      fen      print the position as FEN     pgn      print the game so far
      resign   give up the game              quit     leave
    """

    static func run(_ args: [String]) throws -> Int32 {
        let o = try Options(args, values: ["time", "depth", "fen"], flags: ["black", "white", "no-color"])
        if !o.positional.isEmpty { throw CLIError.usage("play doesn't take \(o.positional.joined(separator: " ")); use --fen for a position") }
        var limits = Limits(depth: try o.int("depth", in: 1...60))
        if limits.depth == nil { limits.moveTime = try o.milliseconds("time") ?? 1000 }
        let human: Side = o.flags.contains("black") ? .black : .white
        var game = Play(pos: try o.position(), human: human, limits: limits, color: Out.colorEnabled(disabled: o.flags.contains("no-color")),
                        flipped: human == .black)
        game.loop()
        return 0
    }

    init(pos: Position, human: Side, limits: Limits, color: Bool, flipped: Bool) {
        self.pos = pos
        self.human = human
        self.limits = limits
        self.color = color
        self.flipped = flipped
        startSide = pos.side
        startNumber = pos.fullmove
    }

    var thinking: String {
        if let depth = limits.depth { return "searches to depth \(depth)" }
        return "thinks \(Out.seconds(limits.moveTime ?? 1000).replacingOccurrences(of: ".0 s", with: " s")) a move"
    }

    func show() {
        let you = "You (\(human == .white ? "White" : "Black"))", rook = "Rook (\(human == .white ? "Black" : "White"))"
        // The top row is Black's side unless the board is flipped.
        let whiteRow = flipped ? 0 : 7
        let humanRow = human == .white ? whiteRow : 7 - whiteRow
        var notes: [Int: String] = [humanRow: you, 7 - humanRow: rook]
        if pos.inCheck {
            let row = pos.side == .white ? whiteRow : 7 - whiteRow
            notes[row, default: ""] += "  · in check"
        }
        Out.say()
        Out.say(BoardView.render(pos, flipped: flipped, color: color, lastMove: lastMove, notes: notes))
        Out.say()
    }

    /// "12. Nf3" or "12... Nf6" for the move about to be played.
    var number: String { pos.side == .white ? "\(pos.fullmove). " : "\(pos.fullmove)... " }

    var outcome: (text: String, result: String)? {
        if pos.legalMoves().isEmpty {
            if !pos.inCheck { return ("Stalemate. It's a draw.", "1/2-1/2") }
            let winner = pos.side.other
            return (winner == human ? "Checkmate. You win!" : "Checkmate. Rook wins.", winner == .white ? "1-0" : "0-1")
        }
        if pos.halfmove >= 100 { return ("Draw by the fifty-move rule.", "1/2-1/2") }
        if pos.repetitionCount >= 2 { return ("Draw by threefold repetition.", "1/2-1/2") }
        if pos.isInsufficientMaterial { return ("Draw: neither side has enough to mate.", "1/2-1/2") }
        return nil
    }

    func pgn(result: String = "*") -> String {
        var parts: [String] = []
        var number = startNumber
        var side = startSide
        for (i, san) in played.enumerated() {
            if side == .white {
                parts.append("\(number). \(san)")
            } else {
                parts.append(i == 0 ? "\(number)... \(san)" : san)
                number += 1
            }
            side = side.other
        }
        return (parts + [result]).joined(separator: " ")
    }

    mutating func loop() {
        Out.say("Rook \(Rook.version) · you play \(human == .white ? "White" : "Black") · Rook \(thinking) · type 'help' for commands")
        show()
        while true {
            if let end = outcome {
                Out.say(end.text)
                Out.say(pgn(result: end.result))
                return
            }
            if pos.side == human {
                Out.write("Your move: ")
                guard let line = readLine() else {
                    Out.say()
                    return
                }
                if !Out.interactive { Out.say(line) }
                if !command(line.trimmingCharacters(in: .whitespaces)) { return }
            } else {
                reply()
            }
        }
    }

    /// Handles what the player typed; false to end the game.
    mutating func command(_ input: String) -> Bool {
        switch input.lowercased() {
        case "":
            break
        case "help", "?":
            Out.say(Self.help)
        case "quit", "exit", "q":
            return false
        case "resign":
            Out.say("You resign. Rook wins.")
            Out.say(pgn(result: human == .white ? "0-1" : "1-0"))
            return false
        case "moves":
            Out.say(pos.legalMoves().map { pos.san($0) }.sorted().joined(separator: " "))
        case "undo", "takeback":
            let plies = played.count >= 2 ? 2 : 0
            guard plies > 0, pos.side == human else {
                Out.say("There's nothing of yours to take back yet.")
                break
            }
            for _ in 0..<plies { pos.unmake() }
            played.removeLast(plies)
            lastMove = nil
            show()
        case "flip":
            flipped.toggle()
            show()
        case "board":
            show()
        case "fen":
            Out.say(pos.fen)
        case "pgn":
            Out.say(pgn())
        case "hint":
            let r = engine.search(pos, limits: Limits(moveTime: 500))
            if let m = r.move { Out.say("Rook would play \(pos.san(m)).") }
        default:
            guard let m = pos.move(parsing: input) else {
                Out.say("“\(input)” isn't a legal move here. Type 'moves' to see yours, or 'help'.")
                break
            }
            played.append(pos.san(m))
            pos.make(m)
            lastMove = m
        }
        return true
    }

    mutating func reply() {
        let engineSide = pos.side
        let started = Tools.now()
        let result = engine.search(pos, limits: limits)
        let thought = Tools.ms(since: started)
        guard let m = result.move else { return }
        let text = number + pos.san(m)
        played.append(pos.san(m))
        pos.make(m)
        lastMove = m
        show()
        if let r = result.report {
            // Shown from White's side, as chess sites do.
            let score = engineSide == .white ? r.score : r.score.negated
            Out.say("Rook played \(text)    eval \(score) · depth \(r.depth) · \(Out.seconds(thought))")
        } else {
            Out.say("Rook played \(text)")
        }
    }
}
