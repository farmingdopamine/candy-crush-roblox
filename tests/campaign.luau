local Simulation = require("../src/shared/Simulation")
local LevelData = require("../src/shared/LevelData")

for levelId = 1, #LevelData.Levels do
	local game = Simulation.new({ levels = LevelData, level = levelId })
	local state = game:getState()
	assert(state.levelIndex == levelId, "wrong level started")
	assert(state.width == 8 and state.height == 8, "wrong board dimensions")
	assert(game:getHint(), "level has no legal opening move")
	for _ = 1, 3 do
		local hint = game:getHint()
		assert(hint, "level stopped with no legal move")
		local result = game:swap(hint.x1, hint.y1, hint.x2, hint.y2)
		assert(type(result) == "table", "swap did not return a result")
		assert(type(result.steps) == "table", "swap did not return ordered steps")
	end
end

print("campaign tests passed")
