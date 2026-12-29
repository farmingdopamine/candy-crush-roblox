local Simulation = require("../src/shared/Simulation")
local LevelData = require("../src/shared/LevelData")

assert(#LevelData.Levels > 0, "campaign has no levels")
for levelId, level in ipairs(LevelData.Levels) do
	local game = Simulation.new({ levels = LevelData, level = levelId })
	local state = game:getState()
	local context = string.format("level %d (%s): ", levelId, level.name)
	assert(state.levelIndex == levelId and state.level == level.id, context .. "wrong level started")
	assert(state.width == #level.layout[1] and state.height == #level.layout, context .. "wrong board dimensions")
	assert(state.moves == level.moves, context .. "wrong starting moves")
	assert(#state.objectives == #level.objectives, context .. "wrong objective count")
	assert(state.status == "playing", context .. "level did not start")

	for turn = 1, 3 do
		local message = context .. "turn " .. turn .. ": "
		local hint = game:getHint()
		assert(hint, message .. "no legal move")
		local result = game:swap(hint.x1, hint.y1, hint.x2, hint.y2)
		assert(result.accepted, message .. "hint rejected: " .. tostring(result.reason))
		assert(result.steps[1] and result.steps[1].type == "swap", message .. "missing opening swap step")

		local previousMoves = state.moves
		state = game:getState()
		assert(result.status == state.status and result.score == state.score, message .. "stale swap result")
		if state.status == "won" then
			assert(state.objectivesComplete, message .. "won with incomplete objectives")
			break
		end
		assert(state.status == "playing", message .. "unexpected end: " .. tostring(state.reason))
		assert(state.moves == previousMoves - 1, message .. "swap should cost one move")
	end
end

print(string.format("campaign tests passed (%d levels)", #LevelData.Levels))
