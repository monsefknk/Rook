extension Position {
    /// Pseudo-legal moves (they may leave the king in check), appended to `list`.
    /// With `tacticalOnly`, just captures and queen promotions, for the quiescence search.
    public func generate(into list: inout [Move], tacticalOnly: Bool = false) {
        let us = side.rawValue, them = 1 - us
        let own = occupancy[us], enemy = occupancy[them], occ = own | enemy, empty = ~occ
        let targets = tacticalOnly ? enemy : ~own

        // Pawns, by shifting the whole set at once.
        let pawns = pieces[us * 6]
        let up = us == 0 ? 8 : -8
        let lastRank = us == 0 ? Tables.rank8 : Tables.rank1
        func shifted(_ b: UInt64, _ by: Int) -> UInt64 { by > 0 ? b << UInt64(by) : b >> UInt64(-by) }
        func addPawn(_ set: UInt64, _ by: Int, capture: Bool) {
            var b = set
            while b != 0 {
                let to = b.trailingZeroBitCount
                b &= b - 1
                let from = to - by
                if (1 << UInt64(to)) & lastRank != 0 {
                    let base = Move.promotion | (capture ? 4 : 0)
                    list.append(Move(from, to, base + 3))
                    if !tacticalOnly {
                        for k in 0..<3 { list.append(Move(from, to, base + k)) }
                    }
                } else if !tacticalOnly || capture {
                    list.append(Move(from, to, capture ? Move.capture : Move.quiet))
                }
            }
        }
        let single = shifted(pawns, up) & empty
        addPawn(single, up, capture: false)
        if !tacticalOnly {
            let double = shifted(single & (us == 0 ? Tables.rank3 : Tables.rank6), up) & empty
            var b = double
            while b != 0 {
                let to = b.trailingZeroBitCount
                b &= b - 1
                list.append(Move(to - 2 * up, to, Move.doublePush))
            }
        }
        // Captures towards the a-file and towards the h-file, without wrapping round the board edge.
        let towardsA = us == 0 ? 7 : -9, towardsH = us == 0 ? 9 : -7
        addPawn(shifted(pawns, towardsA) & enemy & ~Tables.fileH, towardsA, capture: true)
        addPawn(shifted(pawns, towardsH) & enemy & ~Tables.fileA, towardsH, capture: true)
        if epSquare >= 0 {
            var b = Tables.pawn[them][epSquare] & pawns
            while b != 0 {
                let from = b.trailingZeroBitCount
                b &= b - 1
                list.append(Move(from, epSquare, Move.enPassant))
            }
        }

        // Pieces.
        for kind in 1...5 {
            var b = pieces[us * 6 + kind]
            while b != 0 {
                let from = b.trailingZeroBitCount
                b &= b - 1
                let attacks: UInt64
                switch kind {
                case 1: attacks = Tables.knight[from]
                case 2: attacks = Tables.bishop(from, occ)
                case 3: attacks = Tables.rook(from, occ)
                case 4: attacks = Tables.bishop(from, occ) | Tables.rook(from, occ)
                default: attacks = Tables.king[from]
                }
                var t = attacks & targets
                while t != 0 {
                    let to = t.trailingZeroBitCount
                    t &= t - 1
                    list.append(Move(from, to, enemy & (1 << UInt64(to)) != 0 ? Move.capture : Move.quiet))
                }
            }
        }

        // Castling: the squares between empty, and the king never passing through check.
        guard !tacticalOnly, castling != 0 else { return }
        let home = us == 0 ? 4 : 60
        let kingSide = us == 0 ? 1 : 4, queenSide = us == 0 ? 2 : 8
        let opponent = side.other
        if castling & kingSide != 0, occ & (UInt64(0b11) << UInt64(home + 1)) == 0,
           !isAttacked(home, by: opponent), !isAttacked(home + 1, by: opponent), !isAttacked(home + 2, by: opponent) {
            list.append(Move(home, home + 2, Move.kingCastle))
        }
        if castling & queenSide != 0, occ & (UInt64(0b111) << UInt64(home - 3)) == 0,
           !isAttacked(home, by: opponent), !isAttacked(home - 1, by: opponent), !isAttacked(home - 2, by: opponent) {
            list.append(Move(home, home - 2, Move.queenCastle))
        }
    }

    /// Every legal move.
    public func legalMoves() -> [Move] {
        var list: [Move] = []
        list.reserveCapacity(64)
        generate(into: &list)
        var copy = self
        return list.filter { m in
            copy.make(m)
            defer { copy.unmake() }
            return !copy.leftKingInCheck
        }
    }

    /// Counts the leaf nodes of the legal move tree: the standard test of a move generator.
    public mutating func perft(_ depth: Int) -> UInt64 {
        guard depth > 0 else { return 1 }
        var list: [Move] = []
        list.reserveCapacity(64)
        generate(into: &list)
        var nodes: UInt64 = 0
        for m in list {
            make(m)
            if !leftKingInCheck { nodes += depth == 1 ? 1 : perft(depth - 1) }
            unmake()
        }
        return nodes
    }

    /// perft for each root move, for finding where two generators disagree.
    public mutating func divide(_ depth: Int) -> [(Move, UInt64)] {
        legalMoves().map { m in
            make(m)
            defer { unmake() }
            return (m, perft(depth - 1))
        }
    }

    /// How many times this exact position has occurred before in the game.
    public var repetitionCount: Int {
        var count = 0, i = past.count - 2
        let stop = max(0, past.count - halfmove)
        while i >= stop {
            if past[i] == hash { count += 1 }
            i -= 2
        }
        return count
    }

    /// Finds the legal move written in UCI notation (e2e4, e7e8q).
    public func move(uci: String) -> Move? {
        legalMoves().first { $0.description == uci.lowercased() }
    }
}
