import XCTest
@testable import RookKit

final class EvalTests: XCTestCase {
    /// The same position with colours swapped and the board flipped must score the same for the side to move.
    static func mirrored(_ fen: String) -> String {
        let f = fen.split(separator: " ").map(String.init)
        let ranks: [String] = f[0].split(separator: "/").reversed().map { (rank: Substring) -> String in
            String(rank.map { (c: Character) -> Character in c.isUppercase ? Character(c.lowercased()) : Character(c.uppercased()) })
        }
        let board = ranks.joined(separator: "/")
        let side = f[1] == "w" ? "b" : "w"
        var castling = "-"
        if f[2] != "-" {
            let swapped = f[2].map { (c: Character) -> Character in c.isUppercase ? Character(c.lowercased()) : Character(c.uppercased()) }
            castling = String("KQkq".filter { swapped.contains($0) })
        }
        var ep = f.count > 3 ? f[3] : "-"
        if ep != "-" {
            let rank = ep.hasSuffix("3") ? "6" : "3"
            ep = String(ep.prefix(1)) + rank
        }
        return ([board, side, castling, ep] + f.dropFirst(4)).joined(separator: " ")
    }

    func testEvaluationIsSymmetric() throws {
        for fen in [Position.startFEN, PerftTests.kiwipete, PerftTests.position3, PerftTests.position4,
                    PerftTests.position5, PerftTests.position6, "8/8/4k3/8/8/2R5/4K3/8 w - - 0 1"] {
            let a = Eval.evaluate(try Position(fen: fen))
            let b = Eval.evaluate(try Position(fen: Self.mirrored(fen)))
            XCTAssertEqual(a, b, fen)
        }
    }

    func testStartPositionIsLevel() {
        XCTAssertLessThan(abs(Eval.evaluate(Position.start)), 30)
    }

    func testMaterialCounts() throws {
        let upAQueen = try Position(fen: "rnb1kbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1")
        XCTAssertGreaterThan(Eval.evaluate(upAQueen), 800)
    }
}

final class SearchTests: XCTestCase {
    func best(_ fen: String, depth: Int) throws -> SearchResult {
        Engine(hashMB: 4).search(try Position(fen: fen), limits: Limits(depth: depth))
    }

    func testMateInOne() throws {
        let r = try best("6k1/5ppp/8/8/8/8/5PPP/3R2K1 w - - 0 1", depth: 3)
        XCTAssertEqual(r.move?.description, "d1d8")
        XCTAssertEqual(r.report?.score, .mate(1))
    }

    func testMateInTwo() throws {
        // 1. Kb6 Kb8 2. Rh8#
        let r = try best("k7/8/2K5/8/8/8/8/7R w - - 0 1", depth: 5)
        XCTAssertEqual(r.report?.score, .mate(2))
        XCTAssertEqual(r.move?.description, "c6b6")
    }

    func testSeesBeingMated() throws {
        // Black to move can't stop Rh8#.
        let r = try best("k7/8/1K6/8/8/8/8/7R b - - 0 1", depth: 4)
        XCTAssertEqual(r.report?.score, .mate(-1))
    }

    func testKnightFork() throws {
        // Nd6+ forks the king and the queen.
        let r = try best("4k3/1q6/8/8/4N3/8/8/4K3 w - - 0 1", depth: 4)
        XCTAssertEqual(r.move?.description, "e4d6")
    }

    func testTakesAHangingQueen() throws {
        let r = try best("3k4/8/8/3q4/8/8/8/3RK3 w - - 0 1", depth: 3)
        XCTAssertEqual(r.move?.description, "d1d5")
    }

    func testNoMovesNoResult() throws {
        // Stalemate: Black has no legal move and isn't in check.
        let r = try best("7k/5Q2/6K1/8/8/8/8/8 b - - 0 1", depth: 3)
        XCTAssertNil(r.move)
    }

    func testAvoidsStalemateWhenWinning() throws {
        // Qf7 would be stalemate; Qe8, Qc8 and Qf8 all mate.
        let r = try best("7k/8/4Q1K1/8/8/8/8/8 w - - 0 1", depth: 3)
        XCTAssertEqual(r.report?.score, .mate(1))
        XCTAssertNotEqual(r.move?.description, "e6f7")
    }

    func testStopsAtTheNodeLimit() throws {
        let r = Engine(hashMB: 4).search(Position.start, limits: Limits(nodes: 20_000))
        XCTAssertNotNil(r.move)
        XCTAssertLessThan(r.report?.nodes ?? .max, 30_000)
    }

    func testReportsLegalPrincipalVariation() throws {
        var pos = try Position(fen: PerftTests.kiwipete)
        let r = Engine(hashMB: 4).search(pos, limits: Limits(depth: 4))
        let pv = try XCTUnwrap(r.report?.pv)
        XCTAssertFalse(pv.isEmpty)
        for m in pv {
            XCTAssertTrue(pos.legalMoves().contains(m), "\(m) in \(pv)")
            pos.make(m)
        }
    }

    func testScoreText() {
        XCTAssertEqual(Score.centipawns(35).description, "+0.35")
        XCTAssertEqual(Score.centipawns(-120).description, "-1.20")
        XCTAssertEqual(Score.mate(3).description, "#3")
        XCTAssertEqual(Score.mate(-2).description, "#-2")
        XCTAssertEqual(Score(internal: Search.mate - 1), .mate(1))
        XCTAssertEqual(Score(internal: -Search.mate + 2), .mate(-1))
    }
}
