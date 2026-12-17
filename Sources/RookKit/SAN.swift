extension Position {
    /// Standard algebraic notation for a legal move: Nf3, exd5, O-O, e8=Q+, Qh7#.
    public func san(_ m: Move) -> String {
        var s: String
        if m.flags == Move.kingCastle {
            s = "O-O"
        } else if m.flags == Move.queenCastle {
            s = "O-O-O"
        } else {
            let p = Int(board[m.from]), kind = p % 6
            let target = Square.name(m.to)
            if kind == 0 {
                s = m.isCapture ? "\(Square.name(m.from).prefix(1))x\(target)" : target
                if let promo = m.promotionKind { s += "=\(promo.letter.uppercased())" }
            } else {
                // Disambiguate when another piece of the same kind could also go there.
                let rivals = legalMoves().filter { $0.to == m.to && $0.from != m.from && Int(board[$0.from]) == p }
                var from = ""
                if !rivals.isEmpty {
                    let sameFile = rivals.contains { $0.from & 7 == m.from & 7 }
                    let sameRank = rivals.contains { $0.from >> 3 == m.from >> 3 }
                    let name = Square.name(m.from)
                    from = !sameFile ? String(name.prefix(1)) : (!sameRank ? String(name.suffix(1)) : name)
                }
                s = "\(Kind(rawValue: kind)!.letter.uppercased())\(from)\(m.isCapture ? "x" : "")\(target)"
            }
        }
        var after = self
        after.make(m)
        if after.inCheck { s += after.legalMoves().isEmpty ? "#" : "+" }
        return s
    }

    /// Reads a move in SAN (Nf3, exd5, O-O, e8=Q) or UCI notation (g1f3), forgiving about check marks and 0-0.
    public func move(parsing input: String) -> Move? {
        let cleaned = input.trimmingCharacters(in: .whitespaces)
            .replacingOccurrences(of: "0", with: "O")
            .filter { !"+#!?".contains($0) }
            .replacingOccurrences(of: "e.p.", with: "")
        if let m = move(uci: cleaned) { return m }
        let legal = legalMoves()
        let bySAN = legal.filter { san($0).filter { !"+#".contains($0) } == cleaned }
        if bySAN.count == 1 { return bySAN[0] }
        // "e8Q" or "e8q" for a promotion.
        let withEquals = cleaned.count >= 3 && cleaned.last!.isLetter && !cleaned.contains("=")
            ? String(cleaned.dropLast()) + "=" + cleaned.last!.uppercased() : cleaned
        let promo = legal.filter { san($0).filter { !"+#".contains($0) } == withEquals }
        return promo.count == 1 ? promo[0] : nil
    }
}

import Foundation
