# Rook — a chess engine you can play in your terminal or plug into a chess GUI

[![CI](https://github.com/monsefknk/Rook/actions/workflows/ci.yml/badge.svg)](https://github.com/monsefknk/Rook/actions/workflows/ci.yml)
![Swift 6](https://img.shields.io/badge/Swift-6-orange)
![macOS | Linux](https://img.shields.io/badge/platform-macOS%20%7C%20Linux-blue)
![License: MIT](https://img.shields.io/badge/license-MIT-green)

Rook is a small, readable chess engine in Swift: about 1,300 lines for the engine and no dependencies. Play it in your terminal, ask it what it thinks of a position, or add it to a chess GUI as a UCI engine. Its move generator matches the published perft counts (119,060,324 positions six moves deep from the start, in 5.3 s), and it searches about 2.5 million positions a second on a MacBook Air.

![Playing Rook in the terminal](screenshots/play.png)

<!-- GIF placeholder: a short game in the terminal, ending in mate -->

## Features

- **Play in the terminal.** A coloured board with the last move highlighted. Type moves the way you'd write them (`e4`, `Nf3`, `exd5`, `O-O`, `e8=Q`) or as squares (`e2e4`). There are commands for `hint`, `undo`, `flip`, `moves` and `pgn`, and it spots checkmate, stalemate, threefold repetition, the fifty-move rule and dead positions.
- **Analyze a position.** `rook analyze` prints Rook's evaluation and best line, in algebraic notation, at each depth.
- **Use it from a chess GUI.** Rook speaks UCI, the protocol chess GUIs use to talk to engines.
- **A move generator you can trust.** Bitboards, checked against the Chess Programming Wiki's published perft counts for seven test positions. `rook verify` runs the check on your machine.
- **A real search:** principal variation search with iterative deepening, aspiration windows, a Zobrist-hashed transposition table, null-move and reverse-futility pruning, late move reductions, check extensions, a quiescence search, and moves ordered by hash move, MVV-LVA, killers and history.
- **A tapered evaluation** that blends middlegame and endgame scores by the material left. It covers piece-square tables built from a few rules, mobility, passed, isolated and doubled pawns, rooks on open files, the pawn shield in front of a castled king, the bishop pair, and herding a bare king into a corner.
- **One binary for macOS and Linux**, with no dependencies.

![Rook analysing a position](screenshots/analyze.png)

That's Légal's trap: Black's last move, 4...g6, lets White take on e5. Rook finds 5. Nxe5! in under a second. Black can't keep the extra queen: 5...Bxd1 6. Bxf7+ Ke7 7. Nd5 is mate.

## Install

With [Homebrew](https://brew.sh):

```bash
brew install monsefknk/tap/rook
```

**Or download:** grab `rook-macos-universal.tar.gz` (Apple silicon and Intel) or `rook-linux-x86_64.tar.gz` from the [latest release](https://github.com/monsefknk/Rook/releases/latest), then:

```bash
tar -xzf rook-macos-universal.tar.gz
sudo mv rook /usr/local/bin/
xattr -d com.apple.quarantine /usr/local/bin/rook   # macOS only, see Known limitations
```

**From source:** needs Swift 6 (Xcode 16 or later on a Mac, or a [Swift toolchain](https://www.swift.org/install/) on Linux):

```bash
git clone https://github.com/monsefknk/Rook.git && cd Rook
swift build -c release
.build/release/rook play
```

## Usage

```bash
rook play                          # you play White; Rook thinks 1 second a move
rook play --black --time 5         # you play Black; Rook takes 5 seconds
rook play --depth 8                # a fixed depth, which plays the same way every time
rook play --fen "8/8/4k3/8/8/4K3/4P3/8 w - - 0 1"   # start from a position

rook analyze                       # the starting position, 5 seconds
rook analyze "<FEN>" --depth 16

rook perft 6                       # 119060324 nodes
rook divide 3 "<FEN>"              # perft split by first move, for debugging a move generator
rook verify                        # check the move generator (add --deep for the full counts)
rook bench                         # search 11 positions and report the speed
```

In a game, type `help` for the commands. `--no-color` switches to a plain board (uppercase White, lowercase Black), as does the `NO_COLOR` environment variable.

### In a chess GUI

Add a new UCI engine in your GUI's engine settings and point it at the `rook` binary. Rook supports `go` with `wtime`/`btime`/`winc`/`binc`/`movestogo`, `movetime`, `depth`, `nodes` and `infinite`, plus `stop`. It has two options, **Hash** (1–1024 MB, default 32) and **Clear Hash**, and two debugging commands, `d` (show the board) and `perft N`.

```
$ rook
uci
id name Rook 0.1.0
...
uciok
position startpos moves e2e4 e7e5
go movetime 1000
info depth 1 seldepth 3 score cp 45 nodes 39 nps 39000 hashfull 0 time 0 pv d2d4
...
bestmove g1f3 ponder g8f6
```

## How it works

| File | What's in it |
|---|---|
| `Sources/RookKit/Position.swift` | The board as 12 bitboards plus a square-by-square array; FEN; make and unmake with an incrementally updated Zobrist hash; repetition and draw rules |
| `Sources/RookKit/MoveGen.swift` | Pseudo-legal moves (pawns shifted as a whole set, sliders by ray), legality by making the move and asking whether the king is attacked; perft |
| `Sources/RookKit/Search.swift` | Iterative deepening, PVS, transposition table, pruning and reductions, quiescence, time management |
| `Sources/RookKit/Eval.swift` | The tapered evaluation |
| `Sources/RookKit/SAN.swift` | Writing and reading algebraic notation |
| `Sources/rook/` | The command line: UCI, the terminal game, analysis and the perft tools |

```bash
swift test   # 26 tests
```

The tests cover perft on seven positions. A walk two plies deep checks that the incremental hash always matches one computed from scratch and that unmaking restores the position exactly. Others check FEN round trips, writing and reading notation, that the evaluation of a position equals the evaluation of its mirror image, mates in one and two, a knight fork, a hanging queen, and that Rook mates rather than stalemates when it can.

## Build from source

```bash
swift build -c release   # .build/release/rook
swift test
```

The README images are rendered from Rook's real output by `scripts/terminal-png.swift` (macOS).

## Roadmap

- Measure its strength: gauntlets in Cute Chess against engines with known ratings
- Static exchange evaluation, to prune losing captures
- An evaluation tuned on real games (Texel tuning)
- Pondering, and more than one thread (Lazy SMP)
- Opening book and endgame tablebases
- Chess960

## Known limitations

- **Its playing strength hasn't been measured yet.** It beats casual players and finds short tactics, but there's no rating.
- One thread, no pondering, no opening book, no endgame tablebases.
- UCI was tested by scripting the protocol, not yet in every GUI. Please open an issue if yours doesn't get along with Rook.
- The coloured board needs a font with the Unicode chess symbols; use `--no-color` if yours doesn't have them.
- **The macOS binary isn't signed or notarized** (that needs a paid Apple Developer account), so macOS quarantines the download. Clear it with `xattr -d com.apple.quarantine /usr/local/bin/rook`, or build from source.

## Contributing

Bug reports and pull requests are welcome. See [CONTRIBUTING.md](CONTRIBUTING.md). If you change the move generator, run `rook verify --deep` in a release build before sending it.

## License

MIT © Monsef Kounka
