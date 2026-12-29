local Simulation = require("../src/shared/Simulation")

-- A stable 8x8 pattern: no matches anywhere, and only the edits below create any.
local QUIET = {
	"ROYGBPRO",
	"YGBPROYG",
	"BPROYGBP",
	"ROYGBPRO",
	"YGBPROYG",
	"BPROYGBP",
	"ROYGBPRO",
	"YGBPROYG",
}

local function equal(actual, expected, label)
	assert(actual == expected, `{label}: expected {expected}, got {actual}`)
end

local function make(overrides, options)
	local level = { moves = 20, candies = QUIET, objectives = { { type = "score", target = 1e9 } } }
	for key, value in overrides or {} do
		level[key] = value
	end
	local settings = { seed = 7, levels = { level } }
	for key, value in options or {} do
		settings[key] = value
	end
	while #settings.levels < (settings.level or 1) do
		table.insert(settings.levels, level)
	end
	return Simulation.new(settings)
end

local function firstStep(result, kind)
	for index = 1, #result do
		local event = result[index]
		if event.type == kind then
			return event
		end
	end
	error("no " .. kind .. " step")
end

local function countEvents(result, kind)
	local count = 0
	for index = 1, #result do
		local event = result[index]
		if event.type == kind then
			count += 1
		end
	end
	return count
end

local function signature(game)
	local parts = {}
	local state = game:getState()
	for _, cell in state.cells do
		local candy = cell.candy
		table.insert(parts, candy and `{candy.id}:{candy.color}:{candy.special}:{candy.ingredient}` or "-")
		table.insert(parts, `{cell.jelly}{cell.frosting}{cell.lock}`)
	end
	table.insert(parts, `{state.score}/{state.moves}/{state.status}/{state.stars}`)
	return table.concat(parts, ",")
end

local function assertStable(game, label)
	local function color(x, y)
		local cell = game:getCell(x, y)
		return cell and cell.candy and cell.candy.color
	end
	local ids = {}
	for _, cell in game:getState().cells do
		local value = color(cell.x, cell.y)
		assert(
			not value or value ~= color(cell.x + 1, cell.y) or value ~= color(cell.x + 2, cell.y),
			label .. " row match"
		)
		assert(
			not value or value ~= color(cell.x, cell.y + 1) or value ~= color(cell.x, cell.y + 2),
			label .. " column match"
		)
		if cell.candy then
			assert(not ids[cell.candy.id], label .. " duplicate candy id")
			assert(not cell.candy.primed, label .. " primed candy left over")
			ids[cell.candy.id] = true
		end
	end
end

local tests = {}

function tests.boardGenerationIsDeterministicAndPlayable()
	for seed = 1, 20 do
		local first, second = Simulation.new(seed), Simulation.new(seed)
		equal(signature(first), signature(second), "same seed board")
		assert(first:getHint(), "opening board has a legal move")
		assertStable(first, "opening board")
	end
	assert(signature(Simulation.new(1)) ~= signature(Simulation.new(2)), "different seeds vary the board")
end

function tests.matchClearsScoresCollectsAndSpendsAMove()
	local game = make({ objectives = { { type = "collect", candy = 1, target = 4 } } })
	game:setCandy(1, 8, "red")
	game:setCandy(2, 8, "red")
	game:setCandy(3, 7, "red")
	local result = game:swap(3, 7, 3, 8)
	assert(countEvents(result, "match") >= 1, "match event emitted")
	equal(game:getState().score, 60, "score total")
	equal(game:getState().moves, 19, "move spent")
	equal(game:getState().objectives[1].progress, 3, "collect progress")
	equal(game:getState().status, "playing", "incomplete objective keeps level active")
end

function tests.invalidSwapsDoNotChangeState()
	local game = make({
		layout = { "#L......", "1.......", "........", "........", "........", "........", "........", "........" },
	})
	local before = signature(game)
	equal(#game:swap(4, 4, 6, 4), 0, "distant swap rejected")
	equal(#game:swap(4, 4, 5, 5), 0, "diagonal swap rejected")
	equal(#game:swap(0, 4, 1, 4), 0, "out of bounds rejected")
	equal(#game:swap(0 / 0, 4, 1, 4), 0, "NaN coordinate rejected")
	equal(#game:swap(2, 1, 3, 1), 0, "locked cell rejected")
	equal(#game:swap(1, 1, 1, 2), 0, "hole rejected")
	local result = game:swap(4, 5, 5, 5)
	equal(firstStep(result, "invalidSwap").type, "invalidSwap", "non-matching swap reverts")
	equal(signature(game), before, "invalid swaps preserve state")
end

function tests.cascadesResolveInOrderAndMultiplyPoints()
	local sawCascade = false
	for seed = 1, 40 do
		local game = Simulation.new(seed)
		local hint = game:getHint()
		local result = game:swap(hint.x1, hint.y1, hint.x2, hint.y2)
		local secondCascade
		for index = 1, #result do
			local event = result[index]
			if event.type == "match" and event.cascade == 2 then
				secondCascade = event
			end
		end
		if secondCascade then
			assert(game:getState().score >= 120, "cascade contributes points")
			sawCascade = true
			break
		end
	end
	assert(sawCascade, "fixed seed range includes a deterministic cascade")
end

function tests.dustObjectiveAdvancesWhenDustIsCleared()
	local game = make({
		layout = { "1.......", "........", "........", "........", "........", "........", "........", "........" },
		objectives = { { type = "dust" } },
	}, { level = 3 })
	game:useBooster("tongs", { x = 1, y = 1 })
	equal(game:getCell(1, 1).jelly, 0, "dust layer removed")
	equal(game:getState().objectives[1].progress, 1, "dust objective progress")
	equal(game:getState().status, "won", "dust objective wins")
end

function tests.boostersApplyTheirDefinedEffects()
	local tongs = make({}, { level = 3 })
	local before = tongs:getState().boosters.tongs
	tongs:useBooster("tongs", { x = 4, y = 4 })
	equal(tongs:getState().boosters.tongs, before - 1, "tongs consumed")
	assert(tongs:getState().score > 0, "tongs clears and scores a candy")

	local slingshot = make({}, { level = 6 })
	local moves = slingshot:getState().moves
	local slingshotCount = slingshot:getState().boosters.slingshot
	local freeSwap = slingshot:useBooster("slingshot", { x = 1, y = 1, x2 = 2, y2 = 1 })
	assert(#freeSwap > 0, "free swap emits an event")
	equal(slingshot:getState().moves, moves, "free swap preserves move count")
	equal(slingshot:getState().boosters.slingshot, slingshotCount - 1, "free swap consumed")

	local extra = make({ moves = 1 }, { level = 12 })
	extra:useBooster("extra_batch")
	equal(extra:getState().moves, 6, "extra batch adds five moves")
	local whisk = make({}, { level = 9 })
	local whiskCount = whisk:getState().boosters.whisk
	local whiskResult = whisk:useBooster("whisk")
	assert(countEvents(whiskResult, "shuffle") >= 1, "whisk emits shuffle event")
	equal(whisk:getState().boosters.whisk, whiskCount - 1, "whisk consumed")
	assert(whisk:getHint(), "whisk leaves a playable board")
end

function tests.outOfMovesLosesAndActionsAreBlocked()
	local game = make({ moves = 1 }, { level = 12 })
	game:setCandy(1, 8, "red")
	game:setCandy(2, 8, "red")
	game:setCandy(3, 7, "red")
	game:swap(3, 7, 3, 8)
	equal(game:getState().status, "lost", "out of moves loses")
	equal(game:getState().reason, "outOfMoves", "loss reason")
	equal(#game:swap(1, 1, 2, 1), 0, "actions blocked after loss")
	local rescue = game:useBooster("extra_batch")
	assert(countEvents(rescue, "extra_batch") >= 1, "extra batch rescues a lost level")
	equal(game:getState().status, "playing", "rescue returns to play")
	equal(game:getState().moves, 5, "rescue grants five moves")
end

function tests.restartResetsLevelAndAdvancesAttempt()
	local game = make()
	local attempt = game:getState().attempt
	game:setCandy(1, 8, "red")
	game:setCandy(2, 8, "red")
	game:setCandy(3, 7, "red")
	game:swap(3, 7, 3, 8)
	assert(game:getState().score > 0, "test action scored")
	game:restart()
	local state = game:getState()
	equal(state.score, 0, "restart resets score")
	equal(state.moves, 20, "restart resets moves")
	equal(state.status, "playing", "restart returns to play")
	equal(state.attempt, attempt + 1, "restart advances attempt")
	assertStable(game, "restarted board")
end

function tests.scoreObjectiveUpdatesStarsAndProgress()
	local levels = {
		{ moves = 20, candies = QUIET, objectives = { { type = "score", target = 60 } }, stars = { 60, 100, 200 } },
		{ moves = 10, candies = QUIET, objectives = { { type = "score", target = 9999 } } },
	}
	local game = Simulation.new({ seed = 7, levels = levels })
	game:setCandy(1, 8, "red")
	game:setCandy(2, 8, "red")
	game:setCandy(3, 7, "red")
	game:swap(3, 7, 3, 8)
	equal(game:getState().status, "won", "score target wins")
	assert(game:getState().score >= 60, "score reached target")
	equal(game:getProgress().unlocked, 2, "next level unlocked")
	assert(game:getProgress().stars[1] >= 1, "earned stars recorded")
	assert(game:getProgress().best[1] >= 60, "best score recorded")
end

local testCount = 0
for name, test in tests do
	testCount += 1
	local ok, message = pcall(test)
	if not ok then
		error(`{name} failed: {message}`)
	end
end

print(`simulation tests passed ({testCount})`)
