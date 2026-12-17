import Foundation

/// Lets another thread stop a search.
public final class StopFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var flag = false
    public init() {}
    public var isSet: Bool { lock.lock(); defer { lock.unlock() }; return flag }
    public func set() { lock.lock(); flag = true; lock.unlock() }
    public func reset() { lock.lock(); flag = false; lock.unlock() }
}

/// How long to think. With nothing set, the search runs until it's stopped.
public struct Limits: Sendable {
    public var depth: Int?
    public var nodes: Int?
    /// Milliseconds for this move.
    public var moveTime: Int?
    /// Milliseconds left on the clock of the side to move, its increment, and moves until the next time control.
    public var timeLeft: Int?
    public var increment = 0
    public var movesToGo: Int?
    public var infinite = false

    public init(depth: Int? = nil, moveTime: Int? = nil, nodes: Int? = nil) {
        self.depth = depth
        self.moveTime = moveTime
        self.nodes = nodes
    }
}

public enum Score: Equatable, Sendable, CustomStringConvertible {
    case centipawns(Int)
    /// Moves until mate: positive when the side to move mates, negative when it is mated.
    case mate(Int)

    init(internal s: Int) {
        if s >= Search.mateBound {
            self = .mate((Search.mate - s + 1) / 2)
        } else if s <= -Search.mateBound {
            self = .mate(-(Search.mate + s) / 2)
        } else {
            self = .centipawns(s)
        }
    }

    public var uci: String {
        switch self {
        case .centipawns(let cp): "cp \(cp)"
        case .mate(let n): "mate \(n)"
        }
    }

    /// +0.35, -1.20, #3 (mates in 3), #-2 (is mated in 2).
    public var description: String {
        switch self {
        case .centipawns(let cp): (cp >= 0 ? "+" : "-") + String(format: "%.2f", Double(abs(cp)) / 100)
        case .mate(let n): "#\(n)"
        }
    }

    /// The same score seen from the other side.
    public var negated: Score {
        switch self {
        case .centipawns(let cp): .centipawns(-cp)
        case .mate(let n): .mate(-n)
        }
    }
}

/// One finished iteration of the search.
public struct Report: Sendable {
    public var depth: Int
    public var seldepth: Int
    public var score: Score
    public var nodes: Int
    public var milliseconds: Int
    /// How full the transposition table is, in thousandths.
    public var hashfull: Int
    public var pv: [Move]
    public var nps: Int { nodes * 1000 / max(1, milliseconds) }
}

public struct SearchResult: Sendable {
    public var move: Move?
    public var ponder: Move?
    public var report: Report?
}

/// The engine: a transposition table and move-ordering memory that last from one move to the next.
public final class Engine: @unchecked Sendable {
    var state: SearchState

    public init(hashMB: Int = 32) { state = SearchState(hashMB: hashMB) }

    public func setHash(megabytes: Int) { state.allocate(megabytes: megabytes) }

    /// Forgets everything learned, for a new game.
    public func newGame() { state.clear() }

    /// Finds the best move. `info` is called after each completed depth.
    public func search(_ position: Position, limits: Limits, stop: StopFlag = StopFlag(),
                       info: (Report) -> Void = { _ in }) -> SearchResult {
        var pos = position
        return state.think(&pos, limits: limits, stop: stop, info: info)
    }
}

enum Search {
    static let infinity = 32_000
    static let mate = 31_000
    static let mateBound = 30_000
    static let maxPly = 100
}

struct TTEntry {
    var key: UInt64 = 0
    var move: UInt16 = 0
    var score: Int16 = 0
    var depth: Int8 = 0
    var bound: UInt8 = 0
}

/// Principal variation search with iterative deepening, aspiration windows, a transposition table,
/// null-move pruning, reverse futility pruning, late move reductions, check extensions and a
/// quiescence search; moves ordered by hash move, MVV-LVA, killers and history.
struct SearchState {
    static let exact: UInt8 = 1, lowerBound: UInt8 = 2, upperBound: UInt8 = 3

    var table: [TTEntry] = []
    var mask = 0
    var killers = [Move](repeating: .none, count: 2 * Search.maxPly)
    var history = [Int](repeating: 0, count: 2 * 64 * 64)
    var pvTable = [Move](repeating: .none, count: Search.maxPly * Search.maxPly)
    var pvLength = [Int](repeating: 0, count: Search.maxPly + 1)
    var moveBuffers = [[Move]](repeating: [], count: Search.maxPly + 1)
    var scoreBuffers = [[Int]](repeating: [], count: Search.maxPly + 1)
    var nodes = 0
    var seldepth = 0
    var aborted = false
    var canAbort = false
    var nodeLimit = Int.max
    var start: UInt64 = 0
    var hardDeadline: UInt64 = 0
    var stop = StopFlag()

    init(hashMB: Int) { allocate(megabytes: hashMB) }

    mutating func allocate(megabytes: Int) {
        let bytes = max(1, megabytes) << 20
        var count = 1
        while count * 2 * MemoryLayout<TTEntry>.stride <= bytes { count *= 2 }
        table = []
        table = [TTEntry](repeating: TTEntry(), count: count)
        mask = count - 1
    }

    mutating func clear() {
        table = []
        table = [TTEntry](repeating: TTEntry(), count: mask + 1)
        for i in history.indices { history[i] = 0 }
        for i in killers.indices { killers[i] = .none }
    }

    static func now() -> UInt64 { DispatchTime.now().uptimeNanoseconds }

    static func toTT(_ s: Int, _ ply: Int) -> Int {
        s >= Search.mateBound ? s + ply : (s <= -Search.mateBound ? s - ply : s)
    }

    static func fromTT(_ s: Int, _ ply: Int) -> Int {
        s >= Search.mateBound ? s - ply : (s <= -Search.mateBound ? s + ply : s)
    }

    mutating func think(_ pos: inout Position, limits: Limits, stop: StopFlag, info: (Report) -> Void) -> SearchResult {
        self.stop = stop
        start = Self.now()
        nodes = 0
        aborted = false
        canAbort = false
        nodeLimit = limits.nodes ?? .max
        for i in history.indices { history[i] /= 8 }
        for i in killers.indices { killers[i] = .none }

        let rootMoves = pos.legalMoves()
        guard !rootMoves.isEmpty else { return SearchResult(move: nil, ponder: nil, report: nil) }

        // Time: a fixed time per move is used in full; with a clock, plan a share of what's left.
        hardDeadline = 0
        var softLimit: UInt64 = 0
        if let moveTime = limits.moveTime {
            hardDeadline = start + UInt64(max(1, moveTime - min(30, moveTime / 10))) * 1_000_000
        } else if let left = limits.timeLeft, !limits.infinite {
            let available = max(1, left - 30)
            let togo = max(1, min(limits.movesToGo ?? 30, 50))
            let base = max(1, min(available / togo + limits.increment * 3 / 4, available * 8 / 10))
            let hard = max(1, min(base * 3, available * 9 / 10))
            hardDeadline = start + UInt64(hard) * 1_000_000
            softLimit = UInt64(base / 2) * 1_000_000
        }
        let timed = hardDeadline != 0
        let maxDepth = min(limits.depth ?? (Search.maxPly - 4), Search.maxPly - 4)

        var best = SearchResult(move: rootMoves[0], ponder: nil, report: nil)
        var score = 0
        var depth = 1
        while depth <= maxDepth {
            seldepth = 0
            var delta = 30
            var alpha = -Search.infinity, beta = Search.infinity
            if depth >= 5 && abs(score) < Search.mateBound {
                alpha = score - delta
                beta = score + delta
            }
            var result = 0
            while true {
                result = negamax(&pos, depth, alpha, beta, 0, nullAllowed: false)
                if aborted { break }
                if result <= alpha {
                    beta = (alpha + beta) / 2
                    alpha = max(-Search.infinity, result - delta)
                } else if result >= beta {
                    beta = min(Search.infinity, result + delta)
                } else {
                    break
                }
                delta += delta / 2 + 10
                if delta > 600 {
                    alpha = -Search.infinity
                    beta = Search.infinity
                }
            }
            if aborted {
                // A move that finished searching in the cut-short iteration is at least as good as the last one.
                if pvLength[0] > 0 {
                    best.move = pvTable[0]
                    best.ponder = pvLength[0] > 1 ? pvTable[1] : nil
                }
                break
            }
            canAbort = true
            score = result
            let report = Report(depth: depth, seldepth: max(seldepth, depth), score: Score(internal: score), nodes: nodes,
                                milliseconds: Int((Self.now() - start) / 1_000_000), hashfull: hashfull(),
                                pv: Array(pvTable[0..<pvLength[0]]))
            best = SearchResult(move: pvTable[0], ponder: pvLength[0] > 1 ? pvTable[1] : nil, report: report)
            info(report)

            if timed && rootMoves.count == 1 { break }
            if limits.depth == nil && !limits.infinite && abs(score) >= Search.mateBound && depth >= Search.mate - abs(score) { break }
            if softLimit > 0 && Self.now() - start >= softLimit { break }
            depth += 1
        }
        if let report = best.report { best.report?.nodes = max(report.nodes, nodes) }
        return best
    }

    func hashfull() -> Int {
        var used = 0
        for i in 0..<min(1000, table.count) where table[i].key != 0 { used += 1 }
        return used * 1000 / min(1000, table.count)
    }

    mutating func checkLimits() {
        guard canAbort else { return }
        if nodes >= nodeLimit || stop.isSet || (hardDeadline != 0 && Self.now() >= hardDeadline) {
            aborted = true
        }
    }

    mutating func negamax(_ pos: inout Position, _ depthIn: Int, _ alphaIn: Int, _ beta: Int, _ ply: Int, nullAllowed: Bool) -> Int {
        pvLength[ply] = ply
        if aborted { return 0 }
        let pvNode = beta - alphaIn > 1
        var alpha = alphaIn
        if ply > 0 {
            if pos.halfmove >= 100 || pos.isRepetition || pos.isInsufficientMaterial { return 0 }
            // A mate found closer to the root can't be beaten from here.
            alpha = max(alpha, -Search.mate + ply)
            if alpha >= min(beta, Search.mate - ply - 1) { return alpha }
        }
        let inCheck = pos.inCheck
        let depth = depthIn + (inCheck ? 1 : 0)
        if depth <= 0 { return quiesce(&pos, alpha, beta, ply) }

        nodes += 1
        if nodes & 2047 == 0 { checkLimits() }
        if ply >= Search.maxPly - 1 { return Eval.evaluate(pos) }

        let hash = pos.hash
        let slot = Int(truncatingIfNeeded: hash) & mask
        let entry = table[slot]
        var ttMove = Move.none
        if entry.key == hash {
            ttMove = Move(raw: entry.move)
            if !pvNode && Int(entry.depth) >= depth {
                let s = Self.fromTT(Int(entry.score), ply)
                if entry.bound == Self.exact || (entry.bound == Self.lowerBound && s >= beta)
                    || (entry.bound == Self.upperBound && s <= alpha) {
                    return s
                }
            }
        }

        if !pvNode && !inCheck {
            let staticEval = Eval.evaluate(pos)
            // Reverse futility: so far ahead that a shallow search won't change anything.
            if depth <= 3 && staticEval - 100 * depth >= beta && abs(beta) < Search.mateBound {
                return staticEval
            }
            // Null move: if passing still beats beta, a real move surely would.
            if nullAllowed && depth >= 3 && staticEval >= beta && pos.hasPieces(pos.side) {
                pos.makeNull()
                let s = -negamax(&pos, depth - 1 - (2 + depth / 6), -beta, -beta + 1, ply + 1, nullAllowed: false)
                pos.unmakeNull()
                if aborted { return 0 }
                if s >= beta { return s >= Search.mateBound ? beta : s }
            }
        }

        var moves = moveBuffers[ply]
        moveBuffers[ply] = []
        var scores = scoreBuffers[ply]
        scoreBuffers[ply] = []
        moves.removeAll(keepingCapacity: true)
        scores.removeAll(keepingCapacity: true)
        pos.generate(into: &moves)

        let us = pos.side.rawValue
        let killer1 = killers[2 * ply], killer2 = killers[2 * ply + 1]
        for m in moves {
            var s: Int
            if m == ttMove {
                s = 2_000_000
            } else if m.isCapture || m.isPromotion {
                let victim = Int(pos.board[m.to])
                s = 1_000_000
                if m.isCapture { s += Eval.mgValue[victim >= 0 ? victim % 6 : 0] * 10 - Int(pos.board[m.from]) % 6 }
                if let kind = m.promotionKind { s += kind == .queen ? 9_000 : -1_100_000 }
            } else if m == killer1 {
                s = 900_000
            } else if m == killer2 {
                s = 800_000
            } else {
                s = min(history[us * 4096 + m.from * 64 + m.to], 700_000)
            }
            scores.append(s)
        }

        var best = -Search.infinity
        var bestMove = Move.none
        var legal = 0
        let count = moves.count
        var i = 0
        while i < count {
            var pick = i
            var j = i + 1
            while j < count {
                if scores[j] > scores[pick] { pick = j }
                j += 1
            }
            if pick != i {
                moves.swapAt(i, pick)
                scores.swapAt(i, pick)
            }
            let m = moves[i]
            i += 1

            pos.make(m)
            if pos.leftKingInCheck {
                pos.unmake()
                continue
            }
            legal += 1
            let quiet = !m.isCapture && !m.isPromotion
            var score: Int
            if legal == 1 {
                score = -negamax(&pos, depth - 1, -beta, -alpha, ply + 1, nullAllowed: true)
            } else {
                // Late quiet moves are probably bad: look at them less deeply unless they surprise us.
                var reduction = 0
                if depth >= 3 && quiet && legal > 3 && !inCheck && !pos.inCheck && m != killer1 && m != killer2 {
                    reduction = 1
                    if legal > 8 { reduction += 1 }
                    if depth >= 8 { reduction += 1 }
                    if pvNode { reduction -= 1 }
                    reduction = max(0, min(reduction, depth - 2))
                }
                score = -negamax(&pos, depth - 1 - reduction, -alpha - 1, -alpha, ply + 1, nullAllowed: true)
                if score > alpha && reduction > 0 {
                    score = -negamax(&pos, depth - 1, -alpha - 1, -alpha, ply + 1, nullAllowed: true)
                }
                if score > alpha && score < beta {
                    score = -negamax(&pos, depth - 1, -beta, -alpha, ply + 1, nullAllowed: true)
                }
            }
            pos.unmake()
            if aborted { break }

            if score > best {
                best = score
                if score > alpha {
                    alpha = score
                    bestMove = m
                    let row = ply * Search.maxPly, next = (ply + 1) * Search.maxPly
                    pvTable[row + ply] = m
                    let end = max(pvLength[ply + 1], ply + 1)
                    var k = ply + 1
                    while k < end {
                        pvTable[row + k] = pvTable[next + k]
                        k += 1
                    }
                    pvLength[ply] = end
                    if score >= beta {
                        if quiet {
                            if killers[2 * ply] != m {
                                killers[2 * ply + 1] = killers[2 * ply]
                                killers[2 * ply] = m
                            }
                            history[us * 4096 + m.from * 64 + m.to] += depth * depth
                        }
                        break
                    }
                }
            }
        }
        moveBuffers[ply] = moves
        scoreBuffers[ply] = scores
        if aborted { return 0 }
        if legal == 0 { return inCheck ? -Search.mate + ply : 0 }

        let bound = best >= beta ? Self.lowerBound : (bestMove != .none ? Self.exact : Self.upperBound)
        table[slot] = TTEntry(key: hash, move: (bestMove != .none ? bestMove : ttMove).raw,
                              score: Int16(Self.toTT(best, ply)), depth: Int8(min(depth, 127)), bound: bound)
        return best
    }

    /// Captures only (every move when in check), until the position is quiet.
    mutating func quiesce(_ pos: inout Position, _ alphaIn: Int, _ beta: Int, _ ply: Int) -> Int {
        pvLength[ply] = ply
        nodes += 1
        if nodes & 2047 == 0 { checkLimits() }
        if aborted { return 0 }
        if ply > seldepth { seldepth = ply }
        if ply >= Search.maxPly - 1 { return Eval.evaluate(pos) }

        let inCheck = pos.inCheck
        var alpha = alphaIn
        var best = -Search.infinity
        var standPat = 0
        if !inCheck {
            standPat = Eval.evaluate(pos)
            if standPat >= beta { return standPat }
            if standPat > alpha { alpha = standPat }
            best = standPat
        }

        var moves = moveBuffers[ply]
        moveBuffers[ply] = []
        var scores = scoreBuffers[ply]
        scoreBuffers[ply] = []
        moves.removeAll(keepingCapacity: true)
        scores.removeAll(keepingCapacity: true)
        pos.generate(into: &moves, tacticalOnly: !inCheck)
        for m in moves {
            var s = 0
            if m.isCapture {
                let victim = Int(pos.board[m.to])
                s = 1_000 + Eval.mgValue[victim >= 0 ? victim % 6 : 0] * 10 - Int(pos.board[m.from]) % 6
            }
            if let kind = m.promotionKind { s += kind == .queen ? 9_000 : -9_000 }
            scores.append(s)
        }

        var legal = 0
        let count = moves.count
        var i = 0
        while i < count {
            var pick = i
            var j = i + 1
            while j < count {
                if scores[j] > scores[pick] { pick = j }
                j += 1
            }
            if pick != i {
                moves.swapAt(i, pick)
                scores.swapAt(i, pick)
            }
            let m = moves[i]
            i += 1
            // Delta pruning: even winning this piece for free wouldn't reach alpha.
            if !inCheck && m.isCapture && !m.isPromotion {
                let victim = Int(pos.board[m.to])
                if standPat + Eval.egValue[victim >= 0 ? victim % 6 : 0] + 200 <= alpha { continue }
            }
            pos.make(m)
            if pos.leftKingInCheck {
                pos.unmake()
                continue
            }
            legal += 1
            let score = -quiesce(&pos, -beta, -alpha, ply + 1)
            pos.unmake()
            if aborted { break }
            if score > best {
                best = score
                if score > alpha {
                    alpha = score
                    if score >= beta { break }
                }
            }
        }
        moveBuffers[ply] = moves
        scoreBuffers[ply] = scores
        if aborted { return 0 }
        if inCheck && legal == 0 { return -Search.mate + ply }
        return best
    }
}
