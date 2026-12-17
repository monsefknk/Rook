/// Squares are 0...63: a1 = 0, h1 = 7, a8 = 56.
public enum Side: Int, Sendable {
    case white = 0, black = 1
    public var other: Side { self == .white ? .black : .white }
}

/// Piece kinds; a piece index is `side * 6 + kind`.
public enum Kind: Int, Sendable, CaseIterable {
    case pawn = 0, knight, bishop, rook, queen, king
    var letter: Character { Array("pnbrqk")[rawValue] }
}

public enum Square {
    public static func name(_ sq: Int) -> String {
        "\(Character(UnicodeScalar(UInt8(97 + sq & 7))))\(sq >> 3 + 1)"
    }

    public static func parse<S: StringProtocol>(_ s: S) -> Int? {
        let chars = Array(s.utf8)
        guard chars.count == 2, (97...104).contains(chars[0]), (49...56).contains(chars[1]) else { return nil }
        return Int(chars[1] - 49) * 8 + Int(chars[0] - 97)
    }
}

/// A move packed in 16 bits: from (6), to (6), flags (4), as on the Chess Programming Wiki.
public struct Move: Hashable, Sendable, CustomStringConvertible {
    public let raw: UInt16

    static let quiet = 0, doublePush = 1, kingCastle = 2, queenCastle = 3, capture = 4, enPassant = 5
    static let promotion = 8   // + 0...3 for N, B, R, Q; + 4 for a capturing promotion

    init(_ from: Int, _ to: Int, _ flags: Int) { raw = UInt16(from | to << 6 | flags << 12) }
    init(raw: UInt16) { self.raw = raw }

    public static let none = Move(raw: 0)

    public var from: Int { Int(raw & 63) }
    public var to: Int { Int(raw >> 6 & 63) }
    var flags: Int { Int(raw >> 12) }
    public var isCapture: Bool { flags & 4 != 0 }
    public var isPromotion: Bool { flags & 8 != 0 }
    public var isCastle: Bool { flags == Move.kingCastle || flags == Move.queenCastle }
    /// The kind a pawn promotes to, if any.
    public var promotionKind: Kind? { isPromotion ? Kind(rawValue: (flags & 3) + 1) : nil }

    /// Long algebraic notation, as UCI uses: e2e4, e7e8q.
    public var description: String {
        Square.name(from) + Square.name(to) + (promotionKind.map { String($0.letter) } ?? "")
    }
}
