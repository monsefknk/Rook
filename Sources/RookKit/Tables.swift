/// Precomputed attack sets and hashing keys, built once.
enum Tables {
    static let fileA: UInt64 = 0x0101_0101_0101_0101
    static let fileH: UInt64 = fileA << 7
    static let rank1: UInt64 = 0xFF, rank2: UInt64 = 0xFF << 8, rank3: UInt64 = 0xFF << 16
    static let rank6: UInt64 = 0xFF << 40, rank7: UInt64 = 0xFF << 48, rank8: UInt64 = 0xFF << 56

    static let knight: [UInt64] = (0..<64).map { leaper($0, [(1, 2), (2, 1), (2, -1), (1, -2), (-1, -2), (-2, -1), (-2, 1), (-1, 2)]) }
    static let king: [UInt64] = (0..<64).map { leaper($0, [(1, 0), (1, 1), (0, 1), (-1, 1), (-1, 0), (-1, -1), (0, -1), (1, -1)]) }
    /// pawnAttacks[side][sq]: the squares a pawn of `side` on `sq` attacks.
    static let pawn: [[UInt64]] = [(0..<64).map { leaper($0, [(-1, 1), (1, 1)]) }, (0..<64).map { leaper($0, [(-1, -1), (1, -1)]) }]

    /// Directions: 0 N, 1 NE, 2 E, 3 NW (towards higher squares), 4 S, 5 SW, 6 W, 7 SE (towards lower squares).
    static let steps = [(0, 1), (1, 1), (1, 0), (-1, 1), (0, -1), (-1, -1), (-1, 0), (1, -1)]
    static let rays: [[UInt64]] = steps.map { step in
        (0..<64).map { sq in
            var bits: UInt64 = 0
            var (f, r) = (sq & 7 + step.0, sq >> 3 + step.1)
            while (0..<8).contains(f) && (0..<8).contains(r) {
                bits |= 1 << UInt64(r * 8 + f)
                f += step.0
                r += step.1
            }
            return bits
        }
    }

    static func leaper(_ sq: Int, _ offsets: [(Int, Int)]) -> UInt64 {
        var bits: UInt64 = 0
        for (df, dr) in offsets {
            let f = sq & 7 + df, r = sq >> 3 + dr
            if (0..<8).contains(f) && (0..<8).contains(r) { bits |= 1 << UInt64(r * 8 + f) }
        }
        return bits
    }

    @inline(__always) static func ray(_ dir: Int, _ sq: Int, _ occupied: UInt64) -> UInt64 {
        var attacks = rays[dir][sq]
        let blockers = attacks & occupied
        if blockers != 0 {
            let first = dir < 4 ? blockers.trailingZeroBitCount : 63 - blockers.leadingZeroBitCount
            attacks ^= rays[dir][first]
        }
        return attacks
    }

    @inline(__always) static func bishop(_ sq: Int, _ occupied: UInt64) -> UInt64 {
        ray(1, sq, occupied) | ray(3, sq, occupied) | ray(5, sq, occupied) | ray(7, sq, occupied)
    }

    @inline(__always) static func rook(_ sq: Int, _ occupied: UInt64) -> UInt64 {
        ray(0, sq, occupied) | ray(2, sq, occupied) | ray(4, sq, occupied) | ray(6, sq, occupied)
    }

    // Zobrist keys from a fixed-seed splitmix64, so hashes are the same on every run and platform.
    static let zobrist: [UInt64] = {
        var state: UInt64 = 0x9E37_79B9_7F4A_7C15
        return (0..<(12 * 64 + 16 + 8 + 1)).map { _ in
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
    }()
    @inline(__always) static func pieceKey(_ piece: Int, _ sq: Int) -> UInt64 { zobrist[piece * 64 + sq] }
    @inline(__always) static func castleKey(_ rights: Int) -> UInt64 { zobrist[768 + rights] }
    @inline(__always) static func epKey(_ sq: Int) -> UInt64 { zobrist[784 + sq & 7] }
    static var sideKey: UInt64 { zobrist[792] }

    /// Castling rights that survive a move touching each square (a rook or king moving or being captured).
    static let castleMask: [Int] = (0..<64).map { sq in
        switch sq {
        case 0: 15 & ~2      // a1: white queen side
        case 7: 15 & ~1      // h1: white king side
        case 4: 15 & ~3      // e1: both white
        case 56: 15 & ~8     // a8
        case 63: 15 & ~4     // h8
        case 60: 15 & ~12    // e8
        default: 15
        }
    }
}
