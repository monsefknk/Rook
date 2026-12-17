import Foundation
import RookKit

let usage = """
Rook \(Rook.version) · a small chess engine you can play in your terminal or plug into a chess GUI.

USAGE
  rook play [--black] [--time SECONDS | --depth N] [--fen FEN] [--no-color]
        Play a game in the terminal. Moves in algebraic notation (Nf3, exd5, O-O, e8=Q) or as squares (g1f3).
  rook analyze [FEN] [--time SECONDS | --depth N]
        What Rook thinks of a position, depth by depth (default: the starting position, 5 seconds).
  rook
        Speak UCI on standard input and output. Add this binary to Cute Chess, Arena, En Croissant or BanksiaGUI.
  rook perft DEPTH [FEN]      Count the positions DEPTH moves deep, to test the move generator.
  rook divide DEPTH [FEN]     The same, split by first move.
  rook verify [--deep]        Check the move generator against published perft counts.
  rook bench [--depth N]      Search a fixed set of positions and report the speed.
  rook --version
"""

let arguments = Array(CommandLine.arguments.dropFirst())
let rest = Array(arguments.dropFirst())
do {
    let code: Int32
    switch arguments.first ?? "" {
    case "", "uci":
        code = UCI().run()
    case "play":
        code = try Play.run(rest)
    case "analyze", "analyse":
        code = try Tools.analyze(rest)
    case "perft":
        code = try Tools.perft(rest, divide: false)
    case "divide":
        code = try Tools.perft(rest, divide: true)
    case "verify":
        code = try Tools.verify(rest)
    case "bench":
        code = try Tools.bench(rest)
    case "--version", "-v", "version":
        Out.say("rook \(Rook.version)")
        code = 0
    case "help", "--help", "-h":
        Out.say(usage)
        code = 0
    default:
        throw CLIError.usage("unknown command “\(arguments[0])”. Run 'rook help' to see what Rook can do.")
    }
    exit(code)
} catch CLIError.usage(let message) {
    Out.fail(message)
    exit(2)
}
