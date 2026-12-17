import RookKit

/// Draws the board for a terminal: coloured squares and chess glyphs, or letters when colour is off.
enum BoardView {
    static let glyphs: [Side: [Kind: String]] = [
        .white: [.king: "♔", .queen: "♕", .rook: "♖", .bishop: "♗", .knight: "♘", .pawn: "♙"],
        .black: [.king: "♚", .queen: "♛", .rook: "♜", .bishop: "♝", .knight: "♞", .pawn: "♟"],
    ]
    static let letters: [Kind: Character] = [.king: "k", .queen: "q", .rook: "r", .bishop: "b", .knight: "n", .pawn: "p"]

    /// One line per row, with `notes` printed to the right of the rows they're keyed to (0 is the top row).
    static func render(_ pos: Position, flipped: Bool, color: Bool, lastMove: Move?, notes: [Int: String] = [:]) -> String {
        let files = flipped ? Array("hgfedcba") : Array("abcdefgh")
        let ranks = flipped ? Array(0..<8) : Array((0..<8).reversed())
        let dim = color ? "\u{1B}[2m" : "", reset = color ? "\u{1B}[0m" : ""
        let header = "    " + (color ? files.map { " \($0) " }.joined() : files.map(String.init).joined(separator: " "))
        var lines = [dim + header + reset]
        for (row, rank) in ranks.enumerated() {
            var line = dim + " \(rank + 1)  " + reset
            var cells: [String] = []
            for col in 0..<8 {
                let file = flipped ? 7 - col : col
                let sq = rank * 8 + file
                let piece = pos.piece(at: sq)
                if color {
                    let light = (rank + file) % 2 == 1
                    let highlighted = lastMove.map { $0.from == sq || $0.to == sq } ?? false
                    let background: Int
                    if highlighted {
                        background = light ? 229 : 185
                    } else {
                        background = light ? 223 : 137
                    }
                    let glyph = piece.map { glyphs[$0.side]![$0.kind]! } ?? " "
                    cells.append("\u{1B}[48;5;\(background)m\u{1B}[38;5;16m \(glyph) ")
                } else {
                    let letter = piece.map { $0.side == .white ? Character(letters[$0.kind]!.uppercased()) : letters[$0.kind]! } ?? "·"
                    cells.append(String(letter))
                }
            }
            line += cells.joined(separator: color ? "" : " ") + reset
            if let note = notes[row] { line += "   " + note }
            lines.append(line)
        }
        return lines.joined(separator: "\n")
    }
}
