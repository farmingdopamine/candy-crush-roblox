# Starbake

Starbake is a single-player Roblox match-3 game set in an orbital bakery. Swap neighboring pieces to form lines of three or more. Complete every objective within the move limit to advance through 20 levels across four chapters. The [content guide](docs/content.md) covers special pieces, dust, crates, parcels and scoring targets.

## Play in Roblox Studio

1. Install Rokit and the Rojo plugin for Roblox Studio.
2. From the repository root, run `rokit install`, then `rojo serve`. Leave the server running.
3. Open a new Baseplate in Studio, connect the Rojo plugin and press **Play**.

Each play session starts at level 1. Progress stays on the client and resets when you leave.

## Controls

With a mouse or touchscreen, drag a piece toward a neighbor or click or tap two neighboring pieces in sequence. Use the HUD to pause or choose a booster.

| Action | Keyboard | Gamepad |
| --- | --- | --- |
| Reveal or move the cursor | Arrow keys or WASD | D-pad or left stick |
| Select or deselect a piece, or confirm a target | Enter or Space | A |
| Swap a selected piece | Press a direction | Push the stick or press the D-pad |
| Cancel selection or booster targeting | Q or Backspace | B |
| Pause or resume | P | Y |

The first directional input reveals the cursor. Once a piece is selected, the next direction attempts a swap immediately.

| Campaign booster | Unlock level | Keyboard | Gamepad | How to use |
| --- | --- | --- | --- | --- |
| Star Tongs | 3 | 1 | L1 | Pick a piece or crate to remove a piece or one crate layer. |
| Slingshot | 6 | 2 | R1 | Swap neighbors for free, even without a match. |
| Cosmic Whisk | 9 | 3 | L2 | Shuffle loose pieces immediately. |
| Extra Batch | 12 | 4 | R2 | Add five moves immediately. |

## Validate changes

Run `./scripts/check.sh` after `rokit install`. The [check script](scripts/check.sh) checks formatting with StyLua, runs Selene, executes every Lune test in [tests](tests) and builds a temporary Rojo place.

To run a single suite, use one of these commands from the repository root.

```sh
lune run tests/board.luau
lune run tests/simulation.luau
lune run tests/campaign.luau
```

Check input, animations, HUD and audio in Studio. See the [architecture guide](ARCHITECTURE.md) for module responsibilities and action flow.
