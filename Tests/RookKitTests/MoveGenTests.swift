import XCTest
@testable import RookKit

/// Reference counts from the Chess Programming Wiki's "Perft Results" page. Shallow depths here, because
/// tests run unoptimised; `rook perft` checks the deeper ones in a release build.
final class PerftTests: XCTestCase {
    static let kiwipete = "r3k2r/p1ppqpb1/bn2pnp1/3PN3/1p2P3/2N2Q1p/PPPBBPPP/R3K2R w KQkq -"
    static let position3 = "8/2p5/3p4/KP5r/1R3p1k/8/4P1P1/8 w - - 0 1"
    static let position4 = "r3k2r/Pppp1ppp/1b3nbN/nP6/BBP1P3/q4N2/Pp1P2PP/R2Q1RK1 w kq - 0 1"
    static let position4Mirrored = "r2q1rk1/pP1p2pp/Q4n2/bbp1p3/Np6/1B3NBn/pPPP1PPP/R3K2R b KQ - 0 1"
    static let position5 = "rnbq1k1r/pp1Pbppp/2p5/8/2B5/8/PPP1NnPP/RNBQK2R w KQ - 1 8"
    static let position6 = "r4rk1/1pp1qppp/p1np1n2/2b1p1B1/2B1P1b1/P1NP1N2/1PP1QPPP/R4RK1 w - - 0 10"

    func check(_ fen: String, _ expected: [UInt64], file: StaticString = #filePath, line: UInt = #line) throws {
        var pos = try Position(fen: fen)
        for (i, count) in expected.enumerated() {
            XCTAssertEqual(pos.perft(i + 1), count, "depth \(i + 1) of \(fen)", file: file, line: line)
        }
    }

    func testStartPosition() throws { try check(Position.startFEN, [20, 400, 8902]) }
    func testKiwipete() throws { try check(Self.kiwipete, [48, 2039, 97862]) }
    func testPosition3() throws { try check(Self.position3, [14, 191, 2812, 43238]) }
    func testPosition4() throws { try check(Self.position4, [6, 264, 9467]) }
    func testPosition4Mirrored() throws { try check(Self.position4Mirrored, [6, 264, 9467]) }
    func testPosition5() throws { try check(Self.position5, [44, 1486, 62379]) }
    func testPosition6() throws { try check(Self.position6, [46, 2079, 89890]) }
}

final class PositionTests: XCTestCase {
    func testFENRoundTrips() throws {
        for fen in [Position.startFEN, PerftTests.position5, PerftTests.position6, "4k3/8/8/3pP3/8/8/8/4K3 w - d6 0 3"] {
            XCTAssertEqual(try Position(fen: fen).fen, fen)
        }
    }

    func testRejectsBadFEN() {
        XCTAssertThrowsError(try Position(fen: "rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP w KQkq - 0 1"))
        XCTAssertThrowsError(try Position(fen: "8/8/8/8/8/8/8/8 w - - 0 1"), "no kings")
        XCTAssertThrowsError(try Position(fen: "rnbqkbnr/pppppppp/9/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1"))
        XCTAssertThrowsError(try Position(fen: "7k/8/5QK1/8/8/8/8/8 w - - 0 1"), "Black is in check with White to move")
        XCTAssertThrowsError(try Position(fen: "P6k/8/8/8/8/8/8/K7 w - - 0 1"), "a pawn on the last rank")
    }

    /// Walks the whole tree two plies deep: the incremental hash must always match one computed from scratch,
    /// and unmaking must restore the position exactly.
    func testMakeUnmakeKeepsHashAndBoard() throws {
        for fen in [PerftTests.kiwipete, PerftTests.position4, PerftTests.position5] {
            var pos = try Position(fen: fen)
            let before = pos.fen
            for m in pos.legalMoves() {
                pos.make(m)
                XCTAssertEqual(pos.hash, pos.computeHash(), "after \(m) in \(fen)")
                for reply in pos.legalMoves() {
                    pos.make(reply)
                    XCTAssertEqual(pos.hash, pos.computeHash(), "after \(m) \(reply) in \(fen)")
                    pos.unmake()
                }
                pos.unmake()
                XCTAssertEqual(pos.fen, before)
            }
        }
    }

    func testRepetitionAndDraws() throws {
        var pos = Position.start
        for uci in ["g1f3", "g8f6", "f3g1", "f6g8", "g1f3", "g8f6", "f3g1", "f6g8"] {
            pos.make(try XCTUnwrap(pos.move(uci: uci)))
        }
        XCTAssertTrue(pos.isRepetition)
        XCTAssertEqual(pos.repetitionCount, 2, "the start position, for the third time")
        XCTAssertTrue(try Position(fen: "8/8/4k3/8/8/2N5/4K3/8 w - - 0 1").isInsufficientMaterial)
        XCTAssertFalse(try Position(fen: "8/8/4k3/8/8/2R5/4K3/8 w - - 0 1").isInsufficientMaterial)
    }
}

final class SANTests: XCTestCase {
    func testWritesAlgebraicNotation() throws {
        let start = Position.start
        XCTAssertEqual(start.san(try XCTUnwrap(start.move(uci: "e2e4"))), "e4")
        XCTAssertEqual(start.san(try XCTUnwrap(start.move(uci: "g1f3"))), "Nf3")
        let kiwi = try Position(fen: PerftTests.kiwipete)
        XCTAssertEqual(kiwi.san(try XCTUnwrap(kiwi.move(uci: "e1g1"))), "O-O")
        XCTAssertEqual(kiwi.san(try XCTUnwrap(kiwi.move(uci: "e1c1"))), "O-O-O")
        XCTAssertEqual(kiwi.san(try XCTUnwrap(kiwi.move(uci: "e5f7"))), "Nxf7")
        XCTAssertEqual(kiwi.san(try XCTUnwrap(kiwi.move(uci: "d5e6"))), "dxe6")
        // Two knights can reach d2: name the file.
        let knights = try Position(fen: "4k3/8/8/8/8/8/8/1N2KN2 w - - 0 1")
        XCTAssertEqual(knights.san(try XCTUnwrap(knights.move(uci: "b1d2"))), "Nbd2")
        let promo = try Position(fen: "8/4P1k1/8/8/8/8/8/4K3 w - - 0 1")
        XCTAssertEqual(promo.san(try XCTUnwrap(promo.move(uci: "e7e8q"))), "e8=Q")
        let mate = try Position(fen: "6k1/5ppp/8/8/8/8/5PPP/3R2K1 w - - 0 1")
        XCTAssertEqual(mate.san(try XCTUnwrap(mate.move(uci: "d1d8"))), "Rd8#")
    }

    func testReadsWhatPeopleType() throws {
        let kiwi = try Position(fen: PerftTests.kiwipete)
        XCTAssertEqual(kiwi.move(parsing: "0-0")?.description, "e1g1")
        XCTAssertEqual(kiwi.move(parsing: "Nxf7+")?.description, "e5f7")
        XCTAssertEqual(kiwi.move(parsing: "e5f7")?.description, "e5f7")
        let promo = try Position(fen: "8/4P1k1/8/8/8/8/8/4K3 w - - 0 1")
        XCTAssertEqual(promo.move(parsing: "e8=N")?.description, "e7e8n")
        XCTAssertEqual(promo.move(parsing: "e8q")?.description, "e7e8q")
        XCTAssertNil(kiwi.move(parsing: "Ke3"))
    }
}
