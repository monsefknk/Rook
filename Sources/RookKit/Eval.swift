/// Static evaluation in centipawns, from the side to move's point of view.
/// Middlegame and endgame scores are blended by how much material is left.
public enum Eval {
    static let mgValue = [100, 320, 330, 500, 950, 0]
    static let egValue = [120, 300, 320, 540, 1000, 0]
    static let phaseWeight = [0, 1, 1, 2, 4, 0]

    /// 0 on the edge of the board up to 3 on the four centre squares.
    static func centrality(_ sq: Int) -> Int {
        let f = sq & 7, r = sq >> 3
        return min(min(f, 7 - f), min(r, 7 - r))
    }

    /// Manhattan distance from the centre, 0...6: how far a king has been pushed into a corner.
    static func cornerness(_ sq: Int) -> Int {
        let f = sq & 7, r = sq >> 3
        return max(3 - f, f - 4) + max(3 - r, r - 4)
    }

    /// Piece-square bonuses for White, indexed kind * 64 + square and built from a few rules
    /// rather than copied tables. Black reads them mirrored.
    static let mgTable: [Int] = (0..<6).flatMap { kind in
        (0..<64).map { sq -> Int in
            let f = sq & 7, r = sq >> 3, c = centrality(sq)
            switch kind {
            case 0:
                var bonus = (r - 1) * 5
                if (3...4).contains(f) && (3...4).contains(r) { bonus += 12 }
                if (2...5).contains(f) && (3...4).contains(r) { bonus += 4 }
                if (3...4).contains(f) && r == 1 { bonus -= 10 }
                if r == 0 || r == 7 { return 0 }
                return bonus
            case 1: return c * 10 - 20 - (r == 0 ? 10 : 0)
            case 2: return c * 5 - 5 - (r == 0 ? 10 : 0)
            case 3:
                var bonus = 0
                if r == 6 { bonus += 15 }
                if r == 0 && (3...4).contains(f) { bonus += 5 }
                return bonus
            case 4: return c * 3 - 5
            default:
                if r == 0 { return [15, 25, 10, 0, 0, 5, 25, 15][f] }
                if r == 1 { return -10 }
                return -25 * min(r - 1, 3)
            }
        }
    }

    static let egTable: [Int] = (0..<6).flatMap { kind in
        (0..<64).map { sq -> Int in
            let r = sq >> 3, c = centrality(sq)
            switch kind {
            case 0:
                if r == 0 || r == 7 { return 0 }
                return (r - 1) * (r - 1) * 3
            case 1: return c * 8 - 12
            case 2, 4: return c * 5 - 8
            case 3: return 0
            default: return c * 12 - 18
            }
        }
    }

    static let fileMask: [UInt64] = (0..<8).map { Tables.fileA << UInt64($0) }
    static let adjacentFiles: [UInt64] = (0..<8).map { (f: Int) -> UInt64 in
        var mask: UInt64 = 0
        if f > 0 { mask |= fileMask[f - 1] }
        if f < 7 { mask |= fileMask[f + 1] }
        return mask
    }

    /// side * 64 + square: the squares ahead of a pawn on its own and neighbouring files.
    /// No enemy pawn there means the pawn is passed.
    static let passedMask: [UInt64] = (0..<2).flatMap { side in
        (0..<64).map { sq -> UInt64 in
            let f = sq & 7, r = sq >> 3
            var mask: UInt64 = 0
            for rr in 0..<8 where side == 0 ? rr > r : rr < r {
                for ff in max(0, f - 1)...min(7, f + 1) { mask |= 1 << UInt64(rr * 8 + ff) }
            }
            return mask
        }
    }

    /// side * 64 + square: the two ranks of pawns in front of a castled king.
    static let shieldMask: [UInt64] = (0..<2).flatMap { side in
        (0..<64).map { sq -> UInt64 in
            let f = sq & 7, r = sq >> 3
            var mask: UInt64 = 0
            for step in 1...2 {
                let rr = side == 0 ? r + step : r - step
                guard (0..<8).contains(rr) else { continue }
                for ff in max(0, f - 1)...min(7, f + 1) { mask |= 1 << UInt64(rr * 8 + ff) }
            }
            return mask
        }
    }

    static let passedMg = [0, 5, 5, 10, 20, 35, 60, 0], passedEg = [0, 10, 15, 25, 45, 75, 120, 0]

    public static func evaluate(_ pos: Position) -> Int {
        var mg = 0, eg = 0, phase = 0   // White minus Black
        var material = [0, 0]
        let occ = pos.occupied
        let whitePawns = pos.pieces[0], blackPawns = pos.pieces[6]
        for s in 0..<2 {
            let own = pos.occupancy[s]
            let ownPawns = s == 0 ? whitePawns : blackPawns
            let theirPawns = s == 0 ? blackPawns : whitePawns
            var smg = 0, seg = 0
            for kind in 0..<6 {
                var b = pos.pieces[s * 6 + kind]
                while b != 0 {
                    let sq = b.trailingZeroBitCount
                    b &= b - 1
                    let rel = s == 0 ? sq : sq ^ 56
                    smg += mgValue[kind] + mgTable[kind * 64 + rel]
                    seg += egValue[kind] + egTable[kind * 64 + rel]
                    material[s] += egValue[kind]
                    phase += phaseWeight[kind]
                    let f = sq & 7
                    switch kind {
                    case 0:
                        if theirPawns & passedMask[s * 64 + sq] == 0 {
                            smg += passedMg[rel >> 3]
                            seg += passedEg[rel >> 3]
                        }
                        if ownPawns & adjacentFiles[f] == 0 {
                            smg -= 12
                            seg -= 10
                        }
                    case 1:
                        let n = (Tables.knight[sq] & ~own).nonzeroBitCount - 4
                        smg += 4 * n
                        seg += 4 * n
                    case 2:
                        let n = (Tables.bishop(sq, occ) & ~own).nonzeroBitCount - 7
                        smg += 5 * n
                        seg += 5 * n
                    case 3:
                        let n = (Tables.rook(sq, occ) & ~own).nonzeroBitCount - 7
                        smg += 2 * n
                        seg += 4 * n
                        if (whitePawns | blackPawns) & fileMask[f] == 0 {
                            smg += 20
                            seg += 10
                        } else if ownPawns & fileMask[f] == 0 {
                            smg += 10
                            seg += 5
                        }
                    case 4:
                        let n = ((Tables.bishop(sq, occ) | Tables.rook(sq, occ)) & ~own).nonzeroBitCount - 14
                        smg += n
                        seg += 2 * n
                    default:
                        if rel >> 3 <= 1 {
                            smg += 12 * min((shieldMask[s * 64 + sq] & ownPawns).nonzeroBitCount, 3)
                        }
                    }
                }
            }
            for f in 0..<8 {
                let onFile = (ownPawns & fileMask[f]).nonzeroBitCount
                if onFile > 1 {
                    smg -= 10 * (onFile - 1)
                    seg -= 20 * (onFile - 1)
                }
            }
            if pos.pieces[s * 6 + 2].nonzeroBitCount >= 2 {
                smg += 30
                seg += 50
            }
            mg += s == 0 ? smg : -smg
            eg += s == 0 ? seg : -seg
        }

        // Mop-up: with a winning material edge against a bare king, herd it into a corner and close in.
        for strong in 0..<2 {
            let weak = 1 - strong
            if material[strong] - material[weak] >= 400 && pos.pieces[weak * 6] == 0 && material[weak] <= 320 {
                let weakKing = pos.kingSquare(Side(rawValue: weak)!), strongKing = pos.kingSquare(Side(rawValue: strong)!)
                let distance = abs((weakKing & 7) - (strongKing & 7)) + abs((weakKing >> 3) - (strongKing >> 3))
                let bonus = 10 * cornerness(weakKing) + 4 * (14 - distance)
                eg += strong == 0 ? bonus : -bonus
            }
        }

        let p = min(phase, 24)
        let white = (mg * p + eg * (24 - p)) / 24
        return (pos.side == .white ? white : -white) + 10
    }
}
