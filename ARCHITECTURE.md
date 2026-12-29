# Candy Crush Roblox architecture

Single-player match-3 with deterministic boards, cascades, objectives, boosters, and level progression. Pure shared modules own gameplay; client modules own presentation and input.

## Modules

- `src/shared/Config.luau`: tuning constants and palette.
- `src/shared/LevelData.luau`: candy types, levels, objectives, and board layouts.
- `src/shared/Board.luau`: pure grid, matching, gravity, and refill helpers.
- `src/shared/Simulation.luau`: deterministic match-3 state machine.
- `src/client/Game.client.luau`: composition root.
- `src/client/WorldView.luau`: candy board, lighting, camera, and effects.
- `src/client/EntityView.luau`: candies, particles, and pooled effects.
- `src/client/HudView.luau`: moves, score, objectives, boosters, pause, and level UI.
- `src/client/Input.luau`: mouse, touch, and gamepad input.
- `src/client/Audio.luau`: music and sound cues.

Agents must only edit assigned files and run targeted checks where possible.
