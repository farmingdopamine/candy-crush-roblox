# Starbake content

Starbake is an original match-3 set in an orbital bakery. Its name, pieces,
boosters and levels are its own; other modules should use these names and
shapes in the UI and art too. All data lives in `src/shared/LevelData.luau`,
which is pure, validated on load and deeply frozen.

## Pieces (`CandyTypes`)

| Id | Key | Name | Shape |
| --- | --- | --- | --- |
| 1 | `moon` | Moon Mint | crescent |
| 2 | `comet` | Comet Toffee | teardrop |
| 3 | `nova` | Nova Berry | star |
| 4 | `ring` | Ring Nougat | torus |
| 5 | `planet` | Planet Plum | banded sphere |
| 6 | `meteor` | Meteor Cocoa | rough hexagon |

A level spawns ids `1..candyCount`. Every silhouette differs, so pieces can be
told apart without color.

## Specials (`Specials`, `SpecialCombos`)

| Special | Made by | Effect |
| --- | --- | --- |
| Beam | 4 in a line | Clears the row or column the match ran along |
| Pulse | Intersecting runs in an L, T or plus | Clears a diamond, radius 2 |
| Eclipse | 5 or more in a line | Clears every piece of the kind it is swapped with |

A line of five or more takes precedence over an intersection, which takes
precedence over a line of four. An Eclipse hit by a blast picks a remaining
kind on the board. Combo keys use alphabetical order.

| Combo | Effect |
| --- | --- |
| `beam+beam` | Clears one row and one column |
| `beam+pulse` | Clears three adjacent rows and three adjacent columns |
| `beam+eclipse` | Turns plain pieces of the Beam’s kind into Beams, then clears that kind |
| `eclipse+eclipse` | Hits the whole board |
| `eclipse+pulse` | Turns plain pieces of the Pulse’s kind into Pulses, then clears that kind |
| `pulse+pulse` | Clears a diamond of radius 4 |

Diamond radius counts horizontal plus vertical steps from the center.

## Layout symbols (`Legend`)

Rows run top to bottom, columns left to right, both 1-based.

| Symbol | Cell |
| --- | --- |
| `.` | Normal |
| `#` | Hole, never holds a piece |
| `1` / `2` | Dust, one or two layers; a clear on the cell removes one |
| `c` / `C` | Crate, one or two layers; an adjacent clear removes one |
| `x` | One-layer crate over one layer of dust |
| `P` | Parcel start |

- Crates hold no piece, do not fall, and block falling pieces until broken.
  Pieces must still be able to reach open cells below a crate, by sliding
  diagonally or an equivalent refill rule.
- Parcels fall like pieces, can be swapped, and never match or get cleared.
  One is delivered when it settles in the lowest playable cell of its column.

## Objectives

All objectives must be met before moves run out.

| Type | Progress |
| --- | --- |
| `score` | Points earned |
| `collect` | Pieces of kind `candy` cleared |
| `dust` | Dust layers removed |
| `deliver` | Parcels delivered |

`dust` and `deliver` targets are counted from the layout automatically.

## Boosters

| Key | Name | Effect | Unlocks | Start |
| --- | --- | --- | --- | --- |
| `tongs` | Star Tongs | Removes one piece or one crate layer | 3 | 3 |
| `slingshot` | Slingshot | Free swap of two neighbours, no match needed | 6 | 2 |
| `whisk` | Cosmic Whisk | Shuffles loose pieces | 9 | 2 |
| `extra_batch` | Extra Batch | Adds 5 moves | 12 | 1 |

Star Tongs cannot remove parcels. Cosmic Whisk leaves parcels in place.

## Levels

Twenty levels in four chapters of five.

| Chapter | Levels | Introduces |
| --- | --- | --- |
| Launchpad Bakery | 1–5 | Matching, collecting, board shapes |
| Dustlit Pantry | 6–10 | Dust |
| Cargo Kitchen | 11–15 | Crates, parcels |
| Midnight Oven | 16–20 | Sixth piece, mixed objectives |

Loading the module checks chapter sizes, candy IDs, shapes and RGB values,
special pair coverage, booster targets and unlocks, moves, star thresholds,
collection targets and 8×8 layout symbols. A parcel cannot start at the
lowest playable cell in its column, even if holes follow it.

Run `lune run tests/campaign.luau` to check the opening moves of every level.
This does not establish that each level can be won within its move budget.
Move counts, collection targets and star thresholds still need playtesting.

## API

- `getLevel(id)`: level or `nil`.
- `getCell(level, row, column)`: shared frozen cell, or `nil` out of bounds.
- `getStars(level, score)`: 0–3.
- `getUnlockedBoosters(levelId)`: boosters available at that level.
