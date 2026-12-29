local Simulation = require("../src/shared/Simulation")

-- A stable 8x8 pattern: no matches anywhere, with a legal swap at (2, 1) and (2, 2) so setup preserves the pattern.
local QUIET = {
	"RORGBPRO",
	"YRBPROYG",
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

function tests.pauseBlocksActionsWithoutReplacingReplay()
	local game = make({}, { level = 9 })
	local before = signature(game)
	local pause = game:togglePause()
	equal(pause[1].type, "pause", "pause cue")
	equal(pause.steps, nil, "pause preserves replay")
	equal(game:swap(2, 1, 2, 2).reason, "paused", "paused swap")
	equal(game:useBooster("whisk").reason, "paused", "paused booster")
	equal(signature(game), before, "pause preserves board")
	equal(game:togglePause()[1].type, "resume", "resume cue")
	assert(game:swap({ x = 2, y = 1 }, { x = 2, y = 2 }).accepted, "swap accepted after resume")
	game:togglePause()
	game:restart()
	assert(not game:getState().paused, "restart clears pause")
end

function tests.specialCreationUsesMatchedShape()
	for _, case in ipairs({
		{ cue = "createBeam", cells = { { 4, 1 } } },
		{ cue = "createEclipse", cells = { { 4, 1 }, { 5, 1 } } },
		{ cue = "createPulse", cells = { { 1, 2 }, { 1, 3 } } },
	}) do
		local game = make()
		for _, point in ipairs(case.cells) do
			game:setCandy(point[1], point[2], 1)
		end
		local result = game:swap(2, 1, 2, 2)
		firstStep(result, case.cue)
		local created = result.steps[2].created[1]
		if case.cue == "createBeam" then
			equal(created.candy.special, "stripedRow", "horizontal beam")
		end
		assertStable(game, case.cue)
	end
end

function tests.pulseClearsDiamondOnce()
	for _, radius in ipairs({ 2, 4 }) do
		local game = make({}, { level = 3 })
		game:setCandy(4, 4, 2, "pulse")
		local result
		if radius == 4 then
			game:setCandy(3, 4, 1, "pulse")
			result = game:swap(3, 4, 4, 4)
		else
			result = game:useBooster("tongs", { x = 4, y = 4 })
		end
		local clear = result.steps[radius == 4 and 2 or 1]
		equal(#clear.removed, radius == 4 and 39 or 13, "diamond size")
		for _, item in ipairs(clear.removed) do
			assert(math.abs(item.x - 4) + math.abs(item.y - 4) <= radius, "outside diamond")
		end
		equal(countEvents(result, "pulse"), radius == 4 and 2 or 1, "one cue per pulse")
		assertStable(game, "pulse")
	end
end

function tests.eclipseClearsOnlyPartnerKind()
	local game = make()
	game:setCandy(1, 1, nil, "eclipse")
	local result = game:swap(1, 1, 2, 1)
	firstStep(result, "eclipse")
	for _, item in ipairs(result.steps[2].removed) do
		assert(item.candy.special == "colorBomb" or item.candy.color == 2, "unrelated kind cleared")
	end
	assertStable(game, "eclipse")
end

function tests.parcelDeliveryAndIsolatedRefill()
	local game = make({
		layout = { "........", "........", "........", "........", "........", "...P....", "........", "...#...." },
		objectives = { { type = "deliver", target = 1 }, { type = "score", target = 1e9 } },
	}, { level = 6 })
	equal(game:useBooster("tongs", { x = 4, y = 6 }).reason, "invalidCell", "parcel protected")
	local result = game:useBooster("slingshot", { x = 4, y = 6, x2 = 4, y2 = 7 })
	firstStep(result, "deliver")
	equal(game:getState().objectives[1].progress, 1, "delivered above hole")
	equal(result.status, "playing", "remaining objective")
	local pocket = make(
		{ layout = { "........", "........", "..#c#...", "........", "........", "........", "........", "........" } },
		{ level = 3 }
	)
	assert(pocket:useBooster("tongs", { x = 4, y = 4 }).accepted, "pocket target accepted")
	assert(pocket:getCell(4, 4).candy, "isolated pocket refilled")
	assertStable(pocket, "refilled pocket")
end

function tests.lastMoveUnlocksNextAndPersistsProgress()
	local level = { moves = 1, candies = QUIET, objectives = { { type = "score", target = 60 } } }
	local levels = { level, level }
	local game = Simulation.new({ levels = levels })
	local ok, reason = game:startLevel(2)
	assert(not ok and reason == "locked", "level initially locked")
	for index = 1, 2 do
		local result = game:swap(2, 1, 2, 2)
		equal(result.status, "won", "last move victory")
		firstStep(result, "levelComplete")
		if index == 1 then
			assert(game:nextLevel(), "next level starts")
			equal(game:getState().levelIndex, 2, "advanced")
		end
	end
	local advanced, last = game:nextLevel()
	assert(not advanced and last == "lastLevel", "campaign stops at final level")
	local restored = Simulation.new({ levels = levels, progress = game:getProgress() })
	assert(restored:startLevel(2), "restored unlock")
	equal(restored:getProgress().totalStars, game:getProgress().totalStars, "stars restored")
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
