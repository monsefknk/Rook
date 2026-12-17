/// A chess position with everything needed to make and unmake moves quickly.
public struct Position: Sendable {
    /// pieces[side * 6 + kind]
    var pieces = [UInt64](repeating: 0, count: 12)
    var occupancy: [UInt64] = [0, 0]
    /// The piece on each square, or -1.
    var board = [Int8](repeating: -1, count: 64)
    public private(set) var side = Side.white
    /// 1 white king side, 2 white queen side, 4 black king side, 8 black queen side.
    public private(set) var castling = 0
    /// The en passant target square, set only when a capture there is possible; -1 otherwise.
    public private(set) var epSquare = -1
    public private(set) var halfmove = 0
    public private(set) var fullmove = 1
    public private(set) var hash: UInt64 = 0

    struct Undo: Sendable {
        var move: Move
        var captured: Int8
        var castling: Int
        var epSquare: Int
        var halfmove: Int
        var hash: UInt64
    }

    var undos: [Undo] = []
    /// Hashes of earlier positions in the game, for spotting repetitions.
    var past: [UInt64] = []

    public static let startFEN = "rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1"
    public static let start = try! Position(fen: startFEN)

    public enum FENError: Error, CustomStringConvertible {
        case invalid(String)
        public var description: String { if case .invalid(let why) = self { return "Invalid FEN: \(why)" }; return "" }
    }

    public init(fen: String) throws {
        let fields = fen.split(separator: " ")
        guard fields.count >= 2 else { throw FENError.invalid("expected at least the board and the side to move") }
        let ranks = fields[0].split(separator: "/", omittingEmptySubsequences: false)
        guard ranks.count == 8 else { throw FENError.invalid("expected 8 ranks") }
        for (i, rank) in ranks.enumerated() {
            var file = 0
            for c in rank {
                if let n = c.wholeNumberValue {
                    file += n
                } else {
                    guard let kind = "pnbrqk".firstIndex(of: Character(c.lowercased())), file < 8 else {
                        throw FENError.invalid("unexpected “\(c)”")
                    }
                    var piece: Int = "pnbrqk".distance(from: "pnbrqk".startIndex, to: kind)
                    if c.isLowercase { piece += 6 }
                    put(piece, (7 - i) * 8 + file)
                    file += 1
                }
            }
            guard file == 8 else { throw FENError.invalid("rank \(8 - i) doesn't have 8 squares") }
        }
        for s in [Side.white, .black] where pieces[s.rawValue * 6 + 5].nonzeroBitCount != 1 {
            throw FENError.invalid("each side needs exactly one king")
        }
        switch fields[1] {
        case "w": side = .white
        case "b": side = .black
        default: throw FENError.invalid("side to move must be w or b")
        }
        if fields.count > 2 {
            for c in fields[2] {
                switch c {
                case "K": castling |= 1
                case "Q": castling |= 2
                case "k": castling |= 4
                case "q": castling |= 8
                case "-": break
                default: throw FENError.invalid("bad castling field")
                }
            }
        }
        // Drop rights the pieces can't have (a king or rook that isn't home).
        if board[4] != 5 { castling &= ~3 }
        if board[7] != 3 { castling &= ~1 }
        if board[0] != 3 { castling &= ~2 }
        if board[60] != 11 { castling &= ~12 }
        if board[63] != 9 { castling &= ~4 }
        if board[56] != 9 { castling &= ~8 }
        if fields.count > 3, fields[3] != "-" {
            guard let ep = Square.parse(fields[3]) else { throw FENError.invalid("bad en passant square") }
            let us = side.rawValue
            if Tables.pawn[1 - us][ep] & pieces[us * 6] != 0 { epSquare = ep }
        }
        if fields.count > 4, let h = Int(fields[4]) { halfmove = h }
        if fields.count > 5, let f = Int(fields[5]) { fullmove = max(1, f) }
        if (pieces[0] | pieces[6]) & (Tables.rank1 | Tables.rank8) != 0 {
            throw FENError.invalid("pawns can't stand on the first or last rank")
        }
        if isAttacked(kingSquare(side.other), by: side) {
            throw FENError.invalid("the side that just moved is still in check")
        }
        hash = computeHash()
    }

    public var fen: String {
        var out = ""
        for r in (0..<8).reversed() {
            var empty = 0
            for f in 0..<8 {
                let p = Int(board[r * 8 + f])
                if p < 0 { empty += 1; continue }
                if empty > 0 { out += "\(empty)"; empty = 0 }
                let letter = Kind(rawValue: p % 6)!.letter
                out.append(p < 6 ? Character(letter.uppercased()) : letter)
            }
            if empty > 0 { out += "\(empty)" }
            if r > 0 { out += "/" }
        }
        var rights = ""
        for (bit, c) in [(1, "K"), (2, "Q"), (4, "k"), (8, "q")] where castling & bit != 0 { rights += c }
        return "\(out) \(side == .white ? "w" : "b") \(rights.isEmpty ? "-" : rights) "
            + "\(epSquare >= 0 ? Square.name(epSquare) : "-") \(halfmove) \(fullmove)"
    }

    func computeHash() -> UInt64 {
        var h: UInt64 = 0
        for sq in 0..<64 where board[sq] >= 0 { h ^= Tables.pieceKey(Int(board[sq]), sq) }
        h ^= Tables.castleKey(castling)
        if epSquare >= 0 { h ^= Tables.epKey(epSquare) }
        if side == .black { h ^= Tables.sideKey }
        return h
    }

    // MARK: Board edits (each keeps the hash in step)

    @inline(__always) mutating func put(_ piece: Int, _ sq: Int) {
        let bit: UInt64 = 1 << UInt64(sq)
        pieces[piece] |= bit
        occupancy[piece / 6] |= bit
        board[sq] = Int8(piece)
        hash ^= Tables.pieceKey(piece, sq)
    }

    @inline(__always) mutating func remove(_ sq: Int) {
        let piece = Int(board[sq])
        let bit: UInt64 = 1 << UInt64(sq)
        pieces[piece] &= ~bit
        occupancy[piece / 6] &= ~bit
        board[sq] = -1
        hash ^= Tables.pieceKey(piece, sq)
    }

    @inline(__always) mutating func shift(_ from: Int, _ to: Int) {
        let piece = Int(board[from])
        remove(from)
        put(piece, to)
    }

    // MARK: Making moves

    /// Plays a move generated for this position (legal or pseudo-legal).
    public mutating func make(_ m: Move) {
        let from = m.from, to = m.to, flags = m.flags
        let us = side.rawValue
        let mover = Int(board[from])
        undos.append(Undo(move: m, captured: -1, castling: castling, epSquare: epSquare, halfmove: halfmove, hash: hash))
        past.append(hash)
        if epSquare >= 0 { hash ^= Tables.epKey(epSquare) }
        hash ^= Tables.castleKey(castling)

        var captured: Int8 = -1
        if flags == Move.enPassant {
            let victim = to + (us == 0 ? -8 : 8)
            captured = board[victim]
            remove(victim)
        } else if m.isCapture {
            captured = board[to]
            remove(to)
        }
        shift(from, to)
        if let kind = m.promotionKind {
            remove(to)
            put(us * 6 + kind.rawValue, to)
        } else if flags == Move.kingCastle {
            shift(from + 3, from + 1)
        } else if flags == Move.queenCastle {
            shift(from - 4, from - 1)
        }
        castling &= Tables.castleMask[from] & Tables.castleMask[to]
        epSquare = -1
        if flags == Move.doublePush {
            let target = (from + to) / 2
            if Tables.pawn[us][target] & pieces[(1 - us) * 6] != 0 { epSquare = target }
        }
        halfmove = (mover % 6 == 0 || captured >= 0) ? 0 : halfmove + 1
        if us == 1 { fullmove += 1 }
        side = side.other
        hash ^= Tables.sideKey ^ Tables.castleKey(castling)
        if epSquare >= 0 { hash ^= Tables.epKey(epSquare) }
        undos[undos.count - 1].captured = captured
    }

    public mutating func unmake() {
        let u = undos.removeLast()
        past.removeLast()
        side = side.other
        let us = side.rawValue
        let m = u.move, from = m.from, to = m.to, flags = m.flags
        if m.isPromotion {
            remove(to)
            put(us * 6, to)
        }
        shift(to, from)
        if flags == Move.enPassant {
            put(Int(u.captured), to + (us == 0 ? -8 : 8))
        } else if u.captured >= 0 {
            put(Int(u.captured), to)
        }
        if flags == Move.kingCastle { shift(from + 1, from + 3) }
        if flags == Move.queenCastle { shift(from - 1, from - 4) }
        castling = u.castling
        epSquare = u.epSquare
        halfmove = u.halfmove
        hash = u.hash
        if us == 1 { fullmove -= 1 }
    }

    /// Passes the turn (for null-move pruning).
    mutating func makeNull() {
        undos.append(Undo(move: .none, captured: -1, castling: castling, epSquare: epSquare, halfmove: halfmove, hash: hash))
        past.append(hash)
        if epSquare >= 0 { hash ^= Tables.epKey(epSquare) }
        epSquare = -1
        side = side.other
        hash ^= Tables.sideKey
        // Repetitions are never looked for across a null move.
        halfmove = 0
    }

    mutating func unmakeNull() {
        let u = undos.removeLast()
        past.removeLast()
        side = side.other
        epSquare = u.epSquare
        halfmove = u.halfmove
        hash = u.hash
    }

    // MARK: Questions

    @inline(__always) func kingSquare(_ s: Side) -> Int { pieces[s.rawValue * 6 + 5].trailingZeroBitCount }
    var occupied: UInt64 { occupancy[0] | occupancy[1] }

    /// Is `sq` attacked by any piece of `by`?
    public func isAttacked(_ sq: Int, by: Side) -> Bool {
        let s = by.rawValue * 6, occ = occupied
        if Tables.pawn[1 - by.rawValue][sq] & pieces[s] != 0 { return true }
        if Tables.knight[sq] & pieces[s + 1] != 0 { return true }
        if Tables.king[sq] & pieces[s + 5] != 0 { return true }
        let diagonal = pieces[s + 2] | pieces[s + 4]
        if diagonal != 0 && Tables.bishop(sq, occ) & diagonal != 0 { return true }
        let straight = pieces[s + 3] | pieces[s + 4]
        return straight != 0 && Tables.rook(sq, occ) & straight != 0
    }

    public var inCheck: Bool { isAttacked(kingSquare(side), by: side.other) }

    /// After a pseudo-legal move: did the side that just moved leave its king attacked?
    @inline(__always) var leftKingInCheck: Bool { isAttacked(kingSquare(side.other), by: side) }

    /// The same position seen earlier in the game, within the reach of the fifty-move rule.
    public var isRepetition: Bool {
        var i = past.count - 2
        let stop = max(0, past.count - halfmove)
        while i >= stop {
            if past[i] == hash { return true }
            i -= 2
        }
        return false
    }

    public var isInsufficientMaterial: Bool {
        if (pieces[0] | pieces[6] | pieces[3] | pieces[9] | pieces[4] | pieces[10]) != 0 { return false }
        let minors = (pieces[1] | pieces[2] | pieces[7] | pieces[8]).nonzeroBitCount
        return minors <= 1
    }

    func hasPieces(_ s: Side) -> Bool {
        let b = s.rawValue * 6
        return (pieces[b + 1] | pieces[b + 2] | pieces[b + 3] | pieces[b + 4]) != 0
    }

    /// The piece kind and side on a square, if any.
    public func piece(at sq: Int) -> (side: Side, kind: Kind)? {
        let p = Int(board[sq])
        return p < 0 ? nil : (Side(rawValue: p / 6)!, Kind(rawValue: p % 6)!)
    }
}
