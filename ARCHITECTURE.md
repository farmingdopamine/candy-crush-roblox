# Starbake architecture

Starbake runs one game per client. [Rojo](default.project.json) maps shared modules to `ReplicatedStorage.Shared` and client scripts to `StarterPlayerScripts.Client`. Character spawning is disabled. The [server entry point](src/server/Game.server.luau) is a placeholder. There is no server validation or persistent save system.

## Shared gameplay

- [Config](src/shared/Config.luau) defines board dimensions, the cascade limit, camera settings and colors.
- [LevelData](src/shared/LevelData.luau) validates and freezes the campaign data. It defines pieces, specials, boosters, layouts, objectives and star thresholds. See the [content guide](docs/content.md) for the layout legend.
- [Board](src/shared/Board.luau) provides generic grid operations, match detection, clearing, gravity and refill helpers.
- [Simulation](src/shared/Simulation.luau) owns the deterministic game state. It validates swaps and booster use, resolves cascades and special effects, tracks objectives and moves, and handles hints, shuffles, pause, restart and level transitions.

Coordinates are one-based. The top-left cell is `(1, 1)`, and gravity increases `y`. Board helpers take `(x, y)` or `(column, row)`. The content lookup reverses that order to `LevelData.getCell(level, row, column)`.

## Client action flow

1. [Game.client](src/client/Game.client.luau) creates the level 1 simulation, views, audio and input controller. It connects their callbacks and releases resources when the script is destroyed.
2. [WorldView](src/client/WorldView.luau) manages the 3D board, lighting, camera and screen-to-cell picking. [Input](src/client/Input.luau) tracks pointer gestures, cursor movement, selection and booster targets. The game disables board input during animations, while paused and after a win or loss.
3. The client passes swaps and booster requests to the simulation. Each resolves synchronously and returns an action result with `accepted`, an optional `reason`, ordered `steps`, `status` and `score`.
4. The client sends ordered gameplay events to [Audio](src/client/Audio.luau) for cues and passes the latest state and animation steps to [EntityView](src/client/EntityView.luau) for piece rendering and effects. The render loop advances the replay only while unpaused. Audio also manages music and pause behavior.
5. [HudView](src/client/HudView.luau) displays the latest state and routes booster, pause, resume, restart and next-level requests through the client. Restarting or advancing resets input and piece presentation before the next board is shown.

## Verification

Run `./scripts/check.sh` from the repository root. The [board](tests/board.luau) and [simulation](tests/simulation.luau) suites exercise shared logic under Lune. The [campaign suite](tests/campaign.luau) checks each level's initial board and plays opening moves. It does not establish that every level can be won within its move limit.

Use [Studio Play](README.md#play-in-roblox-studio) to check the client integration. Try a rejected swap, a cascade, pause and resume, then restart and verify the board and HUD agree.
