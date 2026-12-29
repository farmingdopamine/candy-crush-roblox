--!nonstrict
--[[
	Deterministic, presentation-free Candy Crush state machine.

	Coordinates are 1-based; y = 1 is the top row and candies fall towards larger y.
	Every action resolves synchronously and returns { accepted, reason?, steps, status, score }.
	Presentation replays `steps` in order:
		swap       { from, to, reverted? }
		clear      { cascade, removed, activated, created, transformed, blockers, jelly, points, score, objectives }
		fall       { moves, spawns, collected, score, objectives }
		sugarCrush { converted }
		shuffle    { moves }
		boost      { name, transformed }

	Level fields (all optional except moves):
		id, name, seed, width, height, moves, stars = { one, two, three },
		candyCount (candy ids 1..n spawn) or colors (explicit id list),
		objectives = { { type, target, ... } } with type one of
			"score"; "collect" (candy = id); "special" (special = "striped" | "wrapped" | "colorBomb");
			"dust", "deliver", "crate" (dust and crate targets default to everything in the layout),
		layout  = row strings using the LevelData legend: "." candy, "#" hole, "1"/"2" dust (jelly) layers,
		          "c"/"C" crate (frosting) layers, "x" crate over dust, "P" parcel (ingredient),
		          plus "L" for a candy held by a lock,
		candies = row strings using R O Y G B P to pin starting colors (anything else is random),
		exits   = parcel exit columns (default: all), maxIngredients = simultaneous parcels (default 2)
]]
local Board, LevelData
if script then
	Board = require(script.Parent.Board)
	LevelData = require(script.Parent.LevelData)
else
	Board = require("./Board")
	LevelData = require("./LevelData")
end

local Simulation = {}
Simulation.__index = Simulation

Simulation.Colors = { "red", "orange", "yellow", "green", "blue", "purple" }
Simulation.Special = {
	Beam = "beam",
	Pulse = "pulse",
	Eclipse = "eclipse",
	StripedRow = "stripedRow",
	StripedColumn = "stripedColumn",
	Wrapped = "wrapped",
	ColorBomb = "colorBomb",
}
-- The first four are LevelData's boosters: hammer, free swap, shuffle and +5 moves.
Simulation.Boosters = { "tongs", "slingshot", "whisk", "extra_batch", "color_bomb", "striped_wrapped" }

local DEFAULT_SIZE, DEFAULT_MAX_CASCADES, DEFAULT_BOOSTERS = 8, 100, 3
local EXTRA_MOVES = 5
local MODULUS, MULTIPLIER = 2147483647, 48271
local CANDY_POINTS, JELLY_POINTS, FROSTING_POINTS, INGREDIENT_POINTS = 60, 1000, 100, 10000
local SHUFFLE_ATTEMPTS, SUGAR_CRUSH_PASSES = 100, 50

local COLOR_LETTERS = { R = 1, O = 2, Y = 3, G = 4, B = 5, P = 6 }
local COLOR_INDEX = {}
for index, name in ipairs(Simulation.Colors) do
	COLOR_INDEX[name] = index
end
local LEGEND = {
	["."] = {},
	["#"] = { void = true },
	["1"] = { jelly = 1 },
	["2"] = { jelly = 2 },
	["c"] = { frosting = 1 },
	["C"] = { frosting = 2 },
	["x"] = { frosting = 1, jelly = 1 },
	["P"] = { ingredient = true },
	["L"] = { lock = true },
}
local OBJECTIVE_TYPES = { score = true, collect = true, special = true, dust = true, deliver = true, crate = true }
local SPECIAL_NAMES = {}
for _, name in pairs(Simulation.Special) do
	SPECIAL_NAMES[name] = true
end
local SPECIAL_ITEMS = { striped = true, wrapped = true, colorBomb = true }
-- EntityView's names for the two striped directions.
local BOARD_SPECIALS = { stripedRow = "beam", stripedColumn = "beam", wrapped = "pulse", colorBomb = "eclipse" }
local NEIGHBORS = { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }

local DEFAULT_LEVELS = {
	{
		id = 1,
		moves = 20,
		colors = 5,
		objectives = { { type = "score", target = 3000 } },
		stars = { 3000, 8000, 15000 },
	},
	{
		id = 2,
		moves = 25,
		colors = 5,
		objectives = { { type = "collect", candy = 1, target = 25 }, { type = "collect", candy = 5, target = 25 } },
	},
	{
		id = 3,
		moves = 30,
		colors = 5,
		layout = { "........", "........", "........", "..1111..", "..1221..", "..1221..", "..1111..", "........" },
		objectives = { { type = "dust" } },
	},
	{ id = 4, moves = 35, colors = 5, objectives = { { type = "deliver", target = 2 } } },
	{
		id = 5,
		moves = 30,
		colors = 5,
		layout = { "........", "........", "........", "........", "........", "........", "ccCCCCcc", "cccccccc" },
		objectives = { { type = "crate" } },
	},
}

local function isStriped(special)
	return special == "stripedRow" or special == "stripedColumn"
end

local function isInteger(value)
	return type(value) == "number" and value % 1 == 0
end

local function copyCandy(candy)
	return candy and table.clone(candy) or nil
end

local function normalizeLevel(source, config)
	local board = config.Board or {}
	local layout, candies = source.layout, source.candies
	local rows = layout or candies
	local level = {
		id = source.id,
		name = source.name,
		width = source.width or (rows and #rows[1]) or board.Width or DEFAULT_SIZE,
		height = source.height or (rows and #rows) or board.Height or DEFAULT_SIZE,
		moves = source.moves,
		layout = layout,
		candies = candies,
		maxIngredients = source.maxIngredients or 2,
		colors = {},
		exits = nil,
		objectives = {},
	}
	assert(isInteger(level.moves) and level.moves > 0, "level.moves must be a positive integer")
	assert(level.width >= 3 and level.height >= 3, "boards must be at least 3x3")
	for name, grid in pairs({ layout = layout, candies = candies }) do
		assert(#grid == level.height, name .. " row count must match the board height")
		for _, row in ipairs(grid) do
			assert(#row == level.width, name .. " row length must match the board width")
		end
	end

	local colors = source.colors or source.candyCount or #Simulation.Colors
	if type(colors) == "number" then
		for color = 1, colors do
			table.insert(level.colors, color)
		end
	else
		level.colors = table.clone(colors)
	end
	assert(#level.colors >= 3 and #level.colors <= #Simulation.Colors, "levels need 3 to 6 candy colors")

	if source.exits then
		level.exits = {}
		for _, x in ipairs(source.exits) do
			level.exits[x] = true
		end
	end

	for _, objective in ipairs(source.objectives or { { type = "score", target = 1000 } }) do
		local kind, item, target = objective.type, nil, objective.target
		assert(OBJECTIVE_TYPES[kind], "unknown objective type " .. tostring(kind))
		assert(target or kind == "dust" or kind == "crate", kind .. " objectives need a target")
		if kind == "collect" then
			item = COLOR_INDEX[objective.candy] or objective.candy
			assert(table.find(level.colors, item), "collect objectives need a candy that spawns")
		elseif kind == "special" then
			item = objective.special
			assert(SPECIAL_ITEMS[item], "unknown special objective " .. tostring(item))
		end
		table.insert(level.objectives, {
			type = kind,
			candy = kind == "collect" and item or nil,
			special = kind == "special" and item or nil,
			item = item,
			target = target,
			progress = 0,
			complete = false,
		})
	end

	local first = 1000
	for _, objective in ipairs(level.objectives) do
		if objective.type == "score" then
			first = objective.target
		end
	end
	level.stars = source.stars and table.clone(source.stars) or { first, first * 2, first * 3 }
	return level
end

--[[
	Simulation.new(level, Config) plays one level.
	Simulation.new({ ... }) plays a campaign; options: seed, config (Config module),
	levels (LevelData module or level list), level (start index), boosters ({ [name] = count }),
	progress (a previous getProgress() result).
]]
function Simulation.new(options, singleLevelConfig)
	if type(options) == "number" then
		options = { seed = options }
	elseif options and options.moves then
		options = { levels = { options }, config = singleLevelConfig }
	end
	options = options or {}
	local config = options.config or {}
	local source = options.levels or DEFAULT_LEVELS
	source = source.Levels or source.levels or source
	if source == LevelData.Levels then
		options.levels = LevelData
	end
	assert(#source > 0, "at least one level is required")

	local self = setmetatable({}, Simulation)
	self._config = config
	self._levels = source
	self._seed = options.seed and math.floor(options.seed) or nil
	self._maxCascades = (config.Board and config.Board.MaxCascades) or DEFAULT_MAX_CASCADES
	self._attempts = {}
	self._boosters = {}
	self._boosterUnlocks = {}
	for _, name in ipairs(Simulation.Boosters) do
		self._boosters[name] = options.boosters and (options.boosters[name] or 0) or DEFAULT_BOOSTERS
	end
	for _, booster in ipairs(LevelData.Boosters or {}) do
		if not options.boosters and self._boosters[booster.key] then
			self._boosters[booster.key] = booster.startingCount
		end
		self._boosterUnlocks[booster.key] = booster.unlockLevel
	end
	local progress = options.progress or {}
	self._progress = {
		unlocked = math.clamp(progress.unlocked or 1, 1, #source),
		stars = table.clone(progress.stars or {}),
		best = table.clone(progress.best or {}),
	}
	local start = options.level or 1
	assert(source[start], "unknown starting level")
	self._progress.unlocked = math.max(self._progress.unlocked, start)
	self:_begin(start)
	return self
end

---------------------------------------------------------------------------------------------------
-- Random numbers and board access

function Simulation:_random(count)
	self._rng = (self._rng * MULTIPLIER) % MODULUS
	return math.floor((self._rng - 1) / (MODULUS - 1) * count) + 1
end

function Simulation:_at(x, y)
	if x < 1 or y < 1 or x > self._level.width or y > self._level.height then
		return nil
	end
	return self._cells[(y - 1) * self._level.width + x]
end

function Simulation:_newCandy(color, special)
	self._nextId += 1
	return { id = self._nextId, color = color, special = special }
end

local function isMovable(cell)
	return cell ~= nil and cell.candy ~= nil and not cell.lock
end

local function isPlain(cell)
	return isMovable(cell) and not cell.candy.special and not cell.candy.ingredient
end

function Simulation:_colorAt(x, y)
	local cell = self:_at(x, y)
	return cell and cell.candy and cell.candy.color
end

function Simulation:_matchAt(x, y)
	local color = self:_colorAt(x, y)
	if not color then
		return false
	end
	for _, axis in ipairs({ { 1, 0 }, { 0, 1 } }) do
		local count = 1
		for _, sign in ipairs({ -1, 1 }) do
			local distance = 1
			while self:_colorAt(x + axis[1] * distance * sign, y + axis[2] * distance * sign) == color do
				count += 1
				distance += 1
			end
		end
		if count >= 3 then
			return true
		end
	end
	return false
end

function Simulation:_hasMatches()
	local grid = Board.Create(self._level.width, self._level.height)
	for _, cell in ipairs(self._cells) do
		if
			cell.candy
			and not cell.candy.ingredient
			and not cell.candy.special
			and not cell.void
			and cell.frosting == 0
		then
			Board.Set(grid, cell.x, cell.y, cell.candy.color)
		end
	end
	return #Board.FindMatches(grid) > 0
end

local function isCombo(a, b)
	if a.ingredient or b.ingredient then
		return false
	end
	return a.special == "colorBomb" or b.special == "colorBomb" or (a.special ~= nil and b.special ~= nil)
end

function Simulation:_isLegalSwap(a, b)
	if not isMovable(a) or not isMovable(b) then
		return false
	end
	if isCombo(a.candy, b.candy) then
		return true
	end
	a.candy, b.candy = b.candy, a.candy
	local legal = self:_matchAt(a.x, a.y) or self:_matchAt(b.x, b.y)
	a.candy, b.candy = b.candy, a.candy
	return legal
end

---------------------------------------------------------------------------------------------------
-- Level setup

function Simulation:_begin(index)
	local level = normalizeLevel(self._levels[index], self._config)
	local attempt = (self._attempts[index] or 0) + 1
	self._attempts[index] = attempt
	self._level, self._levelIndex = level, index
	-- An explicit seed varies the whole campaign; otherwise each level uses its authored seed.
	local seed = self._seed or self._levels[index].seed or 1
	self._rng = (math.abs(seed) + index * 7919 + attempt * 104729) % (MODULUS - 1) + 1
	self:_random(1)
	self._nextId = 0
	self._score, self._moves, self._stars = 0, level.moves, 0
	self._status, self._reason, self._paused = "playing", nil, false
	self._ingredients = { target = 0, collected = 0, onBoard = 0 }

	local jelly, blockers = 0, 0
	self._cells = {}
	for y = 1, level.height do
		for x = 1, level.width do
			local symbol = level.layout and string.sub(level.layout[y], x, x) or "."
			local kind = assert(LEGEND[symbol], "unknown layout symbol " .. symbol)
			local cell = {
				x = x,
				y = y,
				void = kind.void or false,
				jelly = kind.jelly or 0,
				frosting = kind.frosting or 0,
				lock = kind.lock or false,
				candy = nil,
			}
			if kind.ingredient then
				cell.candy = self:_newCandy()
				cell.candy.ingredient = true
				self._ingredients.onBoard += 1
			end
			jelly += cell.jelly
			blockers += cell.frosting + (cell.lock and 1 or 0)
			table.insert(self._cells, cell)
		end
	end

	for _, objective in ipairs(level.objectives) do
		if objective.type == "dust" then
			objective.target = objective.target or jelly
			assert(objective.target > 0 and objective.target <= jelly, "dust target must fit the layout")
		elseif objective.type == "crate" then
			objective.target = objective.target or blockers
			assert(objective.target > 0 and objective.target <= blockers, "crate target must fit the layout")
		elseif objective.type == "deliver" then
			self._ingredients.target = objective.target
		end
	end

	self:_fillInitialBoard()
	if (self:_hasMatches() or not self:getHint()) and not self:_shuffle() then
		error("level " .. tostring(level.id or index) .. " has no playable starting board")
	end
end

function Simulation:_fillInitialBoard()
	local level = self._level
	local open = {}
	for _, cell in ipairs(self._cells) do
		if not cell.void and cell.frosting == 0 and not cell.candy then
			table.insert(open, cell)
		end
	end
	if self._ingredients.target > 0 and self._ingredients.onBoard == 0 then
		local tops = {}
		for _, cell in ipairs(open) do
			if cell.y == 1 and not cell.lock then
				table.insert(tops, cell)
			end
		end
		if #tops > 0 then
			local cell = tops[self:_random(#tops)]
			cell.candy = self:_newCandy(nil, nil)
			cell.candy.ingredient = true
			self._ingredients.onBoard = 1
			table.remove(open, table.find(open, cell))
		end
	end

	for _ = 1, SHUFFLE_ATTEMPTS do
		local random = {}
		for _, cell in ipairs(open) do
			local letter = level.candies and string.sub(level.candies[cell.y], cell.x, cell.x)
			local color = letter and COLOR_LETTERS[letter]
			cell.candy = color and self:_newCandy(color) or nil
			if not color then
				table.insert(random, cell)
			end
		end
		for _, cell in ipairs(random) do
			local allowed = {}
			cell.candy = self:_newCandy()
			for _, color in ipairs(level.colors) do
				cell.candy.color = color
				if not self:_matchAt(cell.x, cell.y) then
					table.insert(allowed, color)
				end
			end
			local choices = #allowed > 0 and allowed or level.colors
			cell.candy.color = choices[self:_random(#choices)]
		end
		if not self:_hasMatches() and self:getHint() then
			return
		end
	end
end

-- Permutes loose candies until the board is stable and has a move. Restores the board on failure.
function Simulation:_shuffle(steps)
	local cells, original, colors = {}, {}, {}
	for _, cell in ipairs(self._cells) do
		if isMovable(cell) and not cell.candy.ingredient then
			table.insert(cells, cell)
			table.insert(original, cell.candy)
			table.insert(colors, cell.candy.color or 0)
		end
	end
	local candies = table.clone(original)
	for attempt = 1, SHUFFLE_ATTEMPTS * 2 do
		for index = #candies, 2, -1 do
			local other = self:_random(index)
			candies[index], candies[other] = candies[other], candies[index]
		end
		for index, cell in ipairs(cells) do
			cell.candy = candies[index]
			-- The existing mix may be unsolvable, so later attempts also recolor plain candies.
			if attempt > SHUFFLE_ATTEMPTS and not cell.candy.special then
				cell.candy.color = self._level.colors[self:_random(#self._level.colors)]
			end
		end
		if not self:_hasMatches() and self:getHint() then
			if steps then
				local moves = {}
				for _, cell in ipairs(cells) do
					table.insert(moves, { x = cell.x, y = cell.y, candy = copyCandy(cell.candy) })
				end
				table.insert(steps, { type = "shuffle", moves = moves })
			end
			return true
		end
	end
	for index, cell in ipairs(cells) do
		cell.candy = original[index]
		cell.candy.color = colors[index] ~= 0 and colors[index] or nil
	end
	return false
end

---------------------------------------------------------------------------------------------------
-- Objectives

function Simulation:_advance(kind, amount, item)
	for _, objective in ipairs(self._level.objectives) do
		if objective.type == kind and objective.item == item then
			objective.progress = math.min(objective.target, objective.progress + amount)
			objective.complete = objective.progress >= objective.target
		end
	end
end

function Simulation:_addScore(points)
	self._score += points
	self:_advance("score", points)
	self._stars = 0
	for index, threshold in ipairs(self._level.stars) do
		if self._score >= threshold then
			self._stars = index
		end
	end
end

function Simulation:_objectivesComplete()
	for _, objective in ipairs(self._level.objectives) do
		if not objective.complete then
			return false
		end
	end
	return true
end

function Simulation:_copyObjectives()
	local result = {}
	for index, objective in ipairs(self._level.objectives) do
		result[index] = table.clone(objective)
	end
	return result
end

---------------------------------------------------------------------------------------------------
-- Clearing

function Simulation:_newClear(cascade)
	return {
		hit = {},
		queue = {},
		cascade = cascade,
		startScore = self._score,
		step = {
			type = "clear",
			cascade = cascade,
			removed = {},
			activated = {},
			created = {},
			transformed = {},
			blockers = {},
			jelly = {},
		},
	}
end

function Simulation:_hitFrosting(clear, cell)
	if clear.hit[cell] then
		return
	end
	clear.hit[cell] = true
	cell.frosting -= 1
	self:_addScore(FROSTING_POINTS)
	self:_advance("crate", 1)
	table.insert(clear.step.blockers, { x = cell.x, y = cell.y, type = "frosting", layers = cell.frosting })
end

-- inert: consume a special without firing it. splash: also chip orthogonally adjacent frosting.
function Simulation:_hit(clear, cell, points, inert, splash)
	if not cell or cell.void or clear.hit[cell] then
		return
	end
	if cell.frosting > 0 then
		self:_hitFrosting(clear, cell)
		return
	end
	local candy = cell.candy
	if not candy then
		return
	end
	clear.hit[cell] = true

	if splash then
		for _, offset in ipairs(NEIGHBORS) do
			local neighbor = self:_at(cell.x + offset[1], cell.y + offset[2])
			if neighbor and neighbor.frosting > 0 then
				self:_hitFrosting(clear, neighbor)
			end
		end
	end
	if cell.lock then
		cell.lock = false
		self:_advance("crate", 1)
		table.insert(clear.step.blockers, { x = cell.x, y = cell.y, type = "lock", layers = 0 })
		return
	end
	if cell.jelly > 0 then
		cell.jelly -= 1
		self:_addScore(JELLY_POINTS)
		self:_advance("dust", 1)
		table.insert(clear.step.jelly, { x = cell.x, y = cell.y, layers = cell.jelly })
	end
	if candy.ingredient then
		return
	end

	self:_addScore(points * clear.cascade)
	if candy.special and not inert then
		table.insert(clear.queue, {
			x = cell.x,
			y = cell.y,
			special = candy.special,
			radius = candy.radius or 1,
		})
		if candy.special == "wrapped" and not candy.primed then
			-- Wrapped candies survive their first blast, fall, then explode again.
			candy.primed = true
			return
		end
	end

	cell.candy = nil
	table.insert(clear.step.removed, { x = cell.x, y = cell.y, candy = copyCandy(candy) })
	if candy.color then
		self:_advance("collect", 1, candy.color)
	end
	if candy.special then
		self:_advance("special", 1, isStriped(candy.special) and "striped" or candy.special)
	end
end

function Simulation:_hitRow(clear, y)
	for x = 1, self._level.width do
		self:_hit(clear, self:_at(x, y), CANDY_POINTS)
	end
end

function Simulation:_hitColumn(clear, x)
	for y = 1, self._level.height do
		self:_hit(clear, self:_at(x, y), CANDY_POINTS)
	end
end

function Simulation:_hitSquare(clear, x, y, radius)
	for row = y - radius, y + radius do
		for column = x - radius, x + radius do
			self:_hit(clear, self:_at(column, row), CANDY_POINTS)
		end
	end
end

function Simulation:_hitColor(clear, color)
	for _, cell in ipairs(self._cells) do
		if cell.candy and cell.candy.color == color then
			self:_hit(clear, cell, CANDY_POINTS, false, true)
		end
	end
end

function Simulation:_runActivations(clear)
	local index = 1
	while clear.queue[index] do
		local blast = clear.queue[index]
		index += 1
		if blast.special == "stripedRow" then
			self:_hitRow(clear, blast.y)
		elseif blast.special == "stripedColumn" then
			self:_hitColumn(clear, blast.x)
		elseif blast.special == "wrapped" then
			self:_hitSquare(clear, blast.x, blast.y, blast.radius)
		else
			-- A color bomb caught in a blast picks one of the colors still on the board.
			local present, seen = {}, {}
			for _, cell in ipairs(self._cells) do
				local color = cell.candy and not clear.hit[cell] and cell.candy.color
				if color and not seen[color] then
					seen[color] = true
					table.insert(present, color)
				end
			end
			if #present > 0 then
				table.sort(present)
				blast.color = present[self:_random(#present)]
				self:_hitColor(clear, blast.color)
			end
		end
		table.insert(clear.step.activated, blast)
	end
end

function Simulation:_fireCombo(clear, target, source)
	local a, b = target.candy, source.candy
	local x, y = target.x, target.y
	local combo
	if a.special == "colorBomb" and b.special == "colorBomb" then
		combo = "bombBomb"
		self:_hit(clear, target, CANDY_POINTS, true)
		self:_hit(clear, source, CANDY_POINTS, true)
		for _, cell in ipairs(self._cells) do
			self:_hit(clear, cell, CANDY_POINTS)
		end
	elseif a.special == "colorBomb" or b.special == "colorBomb" then
		local bombCell = a.special == "colorBomb" and target or source
		local other = a.special == "colorBomb" and b or a
		combo = other.special and (isStriped(other.special) and "bombStriped" or "bombWrapped") or "bombColor"
		self:_hit(clear, bombCell, CANDY_POINTS, true)
		if other.special then
			for _, cell in ipairs(self._cells) do
				if isPlain(cell) and cell.candy.color == other.color then
					local special = "wrapped"
					if isStriped(other.special) then
						special = self:_random(2) == 1 and "stripedRow" or "stripedColumn"
					end
					cell.candy.special = special
					table.insert(clear.step.transformed, { x = cell.x, y = cell.y, candy = copyCandy(cell.candy) })
				end
			end
		end
		self:_hitColor(clear, other.color)
	elseif a.special == "wrapped" and b.special == "wrapped" then
		combo = "wrappedWrapped"
		self:_hit(clear, source, CANDY_POINTS, true)
		a.radius = 2
		self:_hit(clear, target, CANDY_POINTS)
	else
		local reach = 0
		combo = "stripedStriped"
		if a.special == "wrapped" or b.special == "wrapped" then
			reach = 1
			combo = "stripedWrapped"
		end
		self:_hit(clear, target, CANDY_POINTS, true)
		self:_hit(clear, source, CANDY_POINTS, true)
		for offset = -reach, reach do
			self:_hitRow(clear, y + offset)
			self:_hitColumn(clear, x + offset)
		end
	end
	clear.step.combo = combo
end

-- Returns connected match groups, each { color, cells, longest, horizontal, corner }.
function Simulation:_findGroups()
	local parent, runs = {}, {}
	local rowRun, columnRun = {}, {}
	local function root(cell)
		while parent[cell] ~= cell do
			cell = parent[cell]
		end
		return cell
	end
	local function scan(outer, inner, horizontal)
		for line = 1, outer do
			local start = 1
			while start <= inner do
				local function cellAt(position)
					return horizontal and self:_at(position, line) or self:_at(line, position)
				end
				local first = cellAt(start)
				local color = first.candy and first.candy.color
				local finish = start
				while color and finish < inner do
					local following = cellAt(finish + 1)
					if not following.candy or following.candy.color ~= color then
						break
					end
					finish += 1
				end
				if finish - start >= 2 then
					local run = { cells = {}, horizontal = horizontal }
					for position = start, finish do
						local cell = cellAt(position)
						table.insert(run.cells, cell)
						parent[cell] = parent[cell] or cell
						parent[root(cell)] = root(run.cells[1]);
						(horizontal and rowRun or columnRun)[cell] = true
					end
					table.insert(runs, run)
				end
				start = finish + 1
			end
		end
	end
	scan(self._level.height, self._level.width, true)
	scan(self._level.width, self._level.height, false)

	local groups, byRoot = {}, {}
	for _, run in ipairs(runs) do
		local key = root(run.cells[1])
		local group = byRoot[key]
		if not group then
			group = { color = run.cells[1].candy.color, cells = {}, longest = {}, horizontal = true, corner = nil }
			byRoot[key] = group
			table.insert(groups, group)
		end
		for _, cell in ipairs(run.cells) do
			if not table.find(group.cells, cell) then
				table.insert(group.cells, cell)
			end
			if rowRun[cell] and columnRun[cell] then
				group.corner = group.corner or cell
			end
		end
		if #run.cells > #group.longest then
			group.longest, group.horizontal = run.cells, run.horizontal
		end
	end
	return groups
end

function Simulation:_clearGroups(clear, groups, swapped)
	local creations = {}
	for _, group in ipairs(groups) do
		local special
		local candidates = {}
		if #group.longest >= 5 then
			special = "colorBomb"
		elseif group.corner then
			special = "wrapped"
			table.insert(candidates, group.corner)
		elseif #group.longest == 4 then
			-- A horizontal line of four yields vertical stripes, and vice versa.
			special = group.horizontal and "stripedRow" or "stripedColumn"
		end
		if special then
			for _, cell in ipairs(swapped or {}) do
				if table.find(group.cells, cell) then
					table.insert(candidates, cell)
				end
			end
			table.insert(candidates, group.longest[math.ceil(#group.longest / 2)])
			for _, cell in ipairs(group.cells) do
				table.insert(candidates, cell)
			end
			for _, cell in ipairs(candidates) do
				if isPlain(cell) then
					table.insert(creations, { cell = cell, color = group.color, special = special })
					break
				end
			end
		end
		local size = #group.cells
		local points = size == 3 and 60 or size == 4 and 120 or 200 + (size - 5) * CANDY_POINTS
		self:_addScore(points * clear.cascade)
	end
	for _, group in ipairs(groups) do
		for _, cell in ipairs(group.cells) do
			self:_hit(clear, cell, 0, false, true)
		end
	end
	return creations
end

---------------------------------------------------------------------------------------------------
-- Gravity

function Simulation:_settle(steps)
	local level = self._level
	local origins, order, spawnDepth = {}, {}, {}
	local step = { type = "fall", moves = {}, spawns = {}, collected = {} }

	local function track(candy, x, y, spawned)
		if not origins[candy] then
			origins[candy] = { x = x, y = y, spawned = spawned }
			table.insert(order, candy)
		end
		return origins[candy]
	end
	local function spawn(x)
		spawnDepth[x] = (spawnDepth[x] or 0) + 1
		local ingredients = self._ingredients
		local candy
		if
			ingredients.onBoard < level.maxIngredients
			and ingredients.collected + ingredients.onBoard < ingredients.target
		then
			candy = self:_newCandy()
			candy.ingredient = true
			ingredients.onBoard += 1
		else
			candy = self:_newCandy(level.colors[self:_random(#level.colors)])
		end
		track(candy, x, 1 - spawnDepth[x], true)
		return candy
	end
	-- Drops everything straight down and returns empty cells cut off by a blocker, top row first.
	local function fallStraight()
		local starved = {}
		for x = 1, level.width do
			for y = level.height, 1, -1 do
				local cell = self:_at(x, y)
				if not cell.void and cell.frosting == 0 and not cell.candy then
					local blocked = false
					for above = y - 1, 1, -1 do
						local source = self:_at(x, above)
						if source.frosting > 0 or source.lock then
							blocked = true
							break
						elseif source.candy then
							track(source.candy, x, above)
							cell.candy, source.candy = source.candy, nil
							break
						end
					end
					if blocked then
						table.insert(starved, cell)
					elseif not cell.candy then
						cell.candy = spawn(x)
					end
				end
			end
		end
		table.sort(starved, function(a, b)
			return a.y < b.y or (a.y == b.y and a.x < b.x)
		end)
		return starved
	end
	local function slideOne(starved)
		for _, cell in ipairs(starved) do
			for _, side in ipairs({ -1, 1 }) do
				local source = self:_at(cell.x + side, cell.y - 1)
				if isMovable(source) then
					track(source.candy, source.x, source.y).diagonal = true
					cell.candy, source.candy = source.candy, nil
					return true
				end
			end
		end
		return false
	end
	local function collect()
		local found = false
		for x = 1, level.width do
			if not level.exits or level.exits[x] then
				local y = level.height
				while y > 1 and self:_at(x, y).void do
					y -= 1
				end
				local cell = self:_at(x, y)
				if isMovable(cell) and cell.candy.ingredient then
					track(cell.candy, x, y).collected = true
					table.insert(step.collected, { x = x, y = y, id = cell.candy.id })
					cell.candy = nil
					self._ingredients.onBoard -= 1
					self._ingredients.collected += 1
					self:_addScore(INGREDIENT_POINTS)
					self:_advance("deliver", 1)
					found = true
				end
			end
		end
		return found
	end

	repeat
		local sliding
		repeat
			sliding = slideOne(fallStraight())
		until not sliding
	until not collect()

	local positions = {}
	for _, cell in ipairs(self._cells) do
		if cell.candy then
			positions[cell.candy] = cell
		end
	end
	for _, exit in ipairs(step.collected) do
		for _, candy in ipairs(order) do
			if candy.id == exit.id then
				positions[candy] = exit
			end
		end
	end
	for _, candy in ipairs(order) do
		local from, to = origins[candy], positions[candy]
		if from.spawned or from.x ~= to.x or from.y ~= to.y then
			table.insert(from.spawned and step.spawns or step.moves, {
				id = candy.id,
				candy = copyCandy(candy),
				from = { x = from.x, y = from.y },
				to = { x = to.x, y = to.y },
				diagonal = from.diagonal or false,
			})
		end
	end
	if #order > 0 then
		step.score, step.objectives = self._score, self:_copyObjectives()
		table.insert(steps, step)
	end
end

-- Runs clear/fall cycles until stable. `opening(clear)` replaces matching on the first cycle.
function Simulation:_resolve(steps, opening, swapped)
	for cascade = 1, self._maxCascades do
		local clear = self:_newClear(cascade)
		local primed = {}
		for _, cell in ipairs(self._cells) do
			if cell.candy and cell.candy.primed then
				table.insert(primed, cell)
			end
		end
		local creations = {}
		if opening then
			opening(clear)
			opening = nil
		else
			local groups = self:_findGroups()
			if #groups == 0 and #primed == 0 then
				return
			end
			creations = self:_clearGroups(clear, groups, swapped)
		end
		swapped = nil
		for _, cell in ipairs(primed) do
			self:_hit(clear, cell, CANDY_POINTS)
		end
		self:_runActivations(clear)
		for _, creation in ipairs(creations) do
			local cell = creation.cell
			cell.candy = self:_newCandy(creation.special ~= "colorBomb" and creation.color or nil, creation.special)
			table.insert(clear.step.created, { x = cell.x, y = cell.y, candy = copyCandy(cell.candy) })
		end
		clear.step.points = self._score - clear.startScore
		clear.step.score, clear.step.objectives = self._score, self:_copyObjectives()
		table.insert(steps, clear.step)
		self:_settle(steps)
	end
	-- Cascade cap reached: disarm leftovers; _finish reshuffles away any standing matches.
	for _, cell in ipairs(self._cells) do
		if cell.candy then
			cell.candy.primed = nil
			cell.candy.radius = nil
		end
	end
end

---------------------------------------------------------------------------------------------------
-- End of turn

function Simulation:_sugarCrush(steps)
	for _ = 1, SUGAR_CRUSH_PASSES do
		local plain, armed = {}, false
		for _, cell in ipairs(self._cells) do
			if isPlain(cell) then
				table.insert(plain, cell)
			elseif isMovable(cell) and cell.candy.special then
				armed = true
			end
		end
		if self._moves > 0 and #plain > 0 then
			local converted = {}
			while self._moves > 0 and #plain > 0 do
				local cell = table.remove(plain, self:_random(#plain))
				cell.candy.special = self:_random(2) == 1 and "stripedRow" or "stripedColumn"
				self._moves -= 1
				table.insert(converted, { x = cell.x, y = cell.y, candy = copyCandy(cell.candy) })
			end
			table.insert(steps, { type = "sugarCrush", converted = converted, moves = self._moves })
		elseif not armed then
			break
		end
		self:_resolve(steps, function(clear)
			for _, cell in ipairs(self._cells) do
				if isMovable(cell) and cell.candy.special then
					self:_hit(clear, cell, CANDY_POINTS)
				end
			end
		end)
	end
	self._moves = 0
end

function Simulation:_finish(steps)
	if self:_objectivesComplete() then
		self:_sugarCrush(steps)
		self._status, self._reason = "won", "objectivesComplete"
		self._stars = math.max(1, self._stars)
		local progress, index = self._progress, self._levelIndex
		progress.stars[index] = math.max(progress.stars[index] or 0, self._stars)
		progress.best[index] = math.max(progress.best[index] or 0, self._score)
		progress.unlocked = math.max(progress.unlocked, math.min(index + 1, #self._levels))
	elseif self._moves <= 0 then
		self._status, self._reason = "lost", "outOfMoves"
	elseif (self:_hasMatches() or not self:getHint()) and not self:_shuffle(steps) then
		self._status, self._reason = "lost", "noMoves"
	end
	return self:_result(true, nil, steps)
end

function Simulation:_result(accepted, reason, steps)
	local events = {}
	local function emit(name, cascade)
		table.insert(events, { type = name, cascade = cascade or 1 })
	end
	if not accepted then
		if reason == "noMatch" then
			emit("invalidSwap")
		end
		events.accepted, events.reason = false, reason
		events.status, events.score = self._status, self._score
		events.steps = steps or {}
		return events
	end
	for _, step in ipairs(steps or {}) do
		if step.type == "swap" then
			emit(if step.reverted then "invalidSwap" else "swap")
		elseif step.type == "clear" then
			if #step.removed > 0 then
				emit("match", step.cascade)
			end
			for _, activation in ipairs(step.activated) do
				local special = activation.special
				emit(
					if special == "stripedRow" or special == "stripedColumn"
						then "beam"
						elseif special == "wrapped" then "pulse"
						else "eclipse",
					step.cascade
				)
			end
			for _, created in ipairs(step.created) do
				local special = created.candy.special
				emit(
					if special == "stripedRow" or special == "stripedColumn"
						then "createBeam"
						elseif special == "wrapped" then "createPulse"
						else "createEclipse",
					step.cascade
				)
			end
		elseif step.type == "fall" and #step.collected > 0 then
			emit("deliver")
		elseif step.type == "shuffle" then
			emit("shuffle")
		elseif step.type == "boost" then
			emit(step.name)
		end
	end
	if self._status == "won" then
		emit("levelComplete")
	elseif self._status == "lost" then
		emit("levelFailed")
	end
	events.accepted, events.reason = true, reason
	events.status, events.score = self._status, self._score
	events.steps = steps or {}
	return events
end

function Simulation:_blockedReason()
	if self._status ~= "playing" then
		return "notPlaying"
	end
	return self._paused and "paused" or nil
end

function Simulation:_swapCells(a, b, isFree)
	local steps = {
		{ type = "swap", from = { x = a.x, y = a.y }, to = { x = b.x, y = b.y }, reverted = false },
	}
	local legal = self:_isLegalSwap(a, b)
	if not legal and not isFree then
		steps[1].reverted = true
		return self:_result(false, "noMatch", steps)
	end
	if isFree then
		self._boosters.slingshot -= 1
	else
		self._moves -= 1
	end
	a.candy, b.candy = b.candy, a.candy
	if isCombo(a.candy, b.candy) then
		self:_resolve(steps, function(clear)
			self:_fireCombo(clear, b, a)
		end)
	elseif legal then
		self:_resolve(steps, nil, { b, a })
	else
		self:_settle(steps) -- a free switch may have dropped an ingredient onto its exit
		self:_resolve(steps)
	end
	return self:_finish(steps)
end

function Simulation:_adjacentPair(x1, y1, x2, y2)
	if not (isInteger(x1) and isInteger(y1) and isInteger(x2) and isInteger(y2)) then
		return nil, nil, "invalidCell"
	end
	local a, b = self:_at(x1, y1), self:_at(x2, y2)
	if not a or not b then
		return nil, nil, "invalidCell"
	elseif math.abs(x1 - x2) + math.abs(y1 - y2) ~= 1 then
		return nil, nil, "notAdjacent"
	elseif not isMovable(a) or not isMovable(b) then
		return nil, nil, "immovable"
	end
	return a, b, nil
end

---------------------------------------------------------------------------------------------------
-- Public actions

-- Accepts swap(x1, y1, x2, y2) or swap({ x, y }, { x, y }).
function Simulation:swap(x1, y1, x2, y2)
	if type(x1) == "table" and type(y1) == "table" then
		x1, y1, x2, y2 = x1.x, x1.y, y1.x, y1.y
	end
	local reason = self:_blockedReason()
	if reason then
		return self:_result(false, reason)
	end
	local a, b, invalid = self:_adjacentPair(x1, y1, x2, y2)
	if invalid then
		return self:_result(false, invalid)
	end
	return self:_swapCells(a, b, false)
end

--[[
	target: tongs { x, y }; slingshot { x, y, x2, y2 }; color_bomb optional { x, y }; others ignore it.
	extra_batch also rescues a level that was just lost by running out of moves.
]]
function Simulation:useBooster(name, target)
	local count = self._boosters[name]
	if not count then
		return self:_result(false, "unknownBooster")
	end
	local rescue = name == "extra_batch" and self._status == "lost" and self._reason == "outOfMoves"
	local reason = self:_blockedReason()
	if reason and not rescue then
		return self:_result(false, reason)
	elseif self._levelIndex < (self._boosterUnlocks[name] or 1) then
		return self:_result(false, "locked")
	elseif count <= 0 then
		return self:_result(false, "noBoosters")
	end

	local steps = {}
	local cell
	if name == "tongs" or (name == "color_bomb" and target) then
		if type(target) ~= "table" or not isInteger(target.x) or not isInteger(target.y) then
			return self:_result(false, "invalidCell")
		end
		cell = self:_at(target.x, target.y)
		if not cell then
			return self:_result(false, "invalidCell")
		end
	end

	if name == "slingshot" then
		if type(target) ~= "table" then
			return self:_result(false, "invalidCell")
		end
		local a, b, invalid = self:_adjacentPair(target.x, target.y, target.x2, target.y2)
		if invalid then
			return self:_result(false, invalid)
		end
		return self:_swapCells(a, b, true)
	elseif name == "extra_batch" then
		self._moves += EXTRA_MOVES
		self._status, self._reason = "playing", nil
		table.insert(steps, { type = "boost", name = name, transformed = {} })
	elseif name == "whisk" then
		if not self:_shuffle(steps) then
			return self:_result(false, "cannotShuffle")
		end
	elseif name == "tongs" then
		if cell.frosting == 0 and (not cell.candy or cell.candy.ingredient) then
			return self:_result(false, "invalidCell")
		end
		self:_resolve(steps, function(clear)
			self:_hit(clear, cell, CANDY_POINTS)
		end)
	else
		local plain = {}
		for _, candidate in ipairs(self._cells) do
			if isPlain(candidate) then
				table.insert(plain, candidate)
			end
		end
		local specials = name == "color_bomb" and { "colorBomb" }
			or { self:_random(2) == 1 and "stripedRow" or "stripedColumn", "wrapped" }
		if (cell and not isPlain(cell)) or #plain < #specials then
			return self:_result(false, "invalidCell")
		end
		local transformed = {}
		for _, special in ipairs(specials) do
			local chosen = cell or table.remove(plain, self:_random(#plain))
			chosen.candy.special = special
			if special == "colorBomb" then
				chosen.candy.color = nil
			end
			table.insert(transformed, { x = chosen.x, y = chosen.y, candy = copyCandy(chosen.candy) })
		end
		table.insert(steps, { type = "boost", name = name, transformed = transformed })
	end
	self._boosters[name] -= 1
	return self:_finish(steps)
end

function Simulation:addBooster(name, count)
	assert(self._boosters[name], "unknown booster")
	assert(isInteger(count) and count > 0, "booster count must be a positive integer")
	self._boosters[name] += count
end

-- First legal swap in reading order, or nil when the board is stuck.
function Simulation:getHint()
	for _, cell in ipairs(self._cells) do
		for _, offset in ipairs({ { 1, 0 }, { 0, 1 } }) do
			local other = self:_at(cell.x + offset[1], cell.y + offset[2])
			if other and self:_isLegalSwap(cell, other) then
				return { x1 = cell.x, y1 = cell.y, x2 = other.x, y2 = other.y }
			end
		end
	end
	return nil
end

function Simulation:setPaused(paused)
	if self._status == "playing" then
		self._paused = paused == true
	end
	return self._paused
end

function Simulation:togglePause()
	local paused = self:setPaused(not self._paused)
	return { { type = if paused then "pause" else "resume" } }
end

-- Replays the level on a fresh board. The board depends only on seed, level and attempt number.
function Simulation:restart()
	self:_begin(self._levelIndex)
	return { { type = "button" } }
end

function Simulation:startLevel(index)
	if not self._levels[index] then
		return false, "unknownLevel"
	elseif index > self._progress.unlocked then
		return false, "locked"
	end
	self:_begin(index)
	return true
end

function Simulation:nextLevel()
	if self._status ~= "won" then
		return false, "notWon"
	elseif not self._levels[self._levelIndex + 1] then
		return false, "lastLevel"
	end
	local ok, reason = self:startLevel(self._levelIndex + 1)
	if not ok then
		return { { type = "levelFailed", reason = reason } }
	end
	return { { type = "star" } }
end

---------------------------------------------------------------------------------------------------
-- Snapshots (always copies, safe for presentation code to keep)

function Simulation:getCell(x, y)
	local cell = self:_at(x, y)
	if not cell then
		return nil
	end
	local copy = table.clone(cell)
	copy.candy = copyCandy(cell.candy)
	return copy
end

-- Editor/test hook: replaces the candy in a cell. Does not resolve any matches it creates.
function Simulation:setCandy(x, y, color, special)
	local cell = self:_at(x, y)
	assert(cell and not cell.void and cell.frosting == 0, "cell cannot hold a candy")
	local aliases = { beam = "stripedRow", pulse = "wrapped", eclipse = "colorBomb" }
	special = aliases[special] or special
	assert(not special or SPECIAL_NAMES[special], "unknown special")
	assert(not (cell.candy and cell.candy.ingredient), "cannot replace an ingredient")
	if special == "colorBomb" then
		color = nil
	else
		color = COLOR_INDEX[color] or color
		assert(Simulation.Colors[color], "unknown color")
	end
	cell.candy = self:_newCandy(color, special)
end

function Simulation:getProgress()
	local progress = self._progress
	local total = 0
	for _, stars in pairs(progress.stars) do
		total += stars
	end
	return {
		unlocked = progress.unlocked,
		stars = table.clone(progress.stars),
		best = table.clone(progress.best),
		totalStars = total,
	}
end

function Simulation:getState()
	local cells = {}
	local board = {}
	for y = 1, self._level.height do
		board[y] = {}
	end
	for index, cell in ipairs(self._cells) do
		cells[index] = self:getCell(cell.x, cell.y)
		local candy = cell.candy
		board[cell.y][cell.x] = {
			playable = not cell.void,
			dust = cell.jelly,
			crate = cell.frosting,
			parcel = candy and candy.ingredient or false,
			void = cell.void,
			id = candy and candy.id,
			uid = candy and candy.id,
			kind = candy and (candy.ingredient and "parcel" or candy.color),
			special = candy and (candy.special and BOARD_SPECIALS[candy.special] or candy.special),
			axis = if candy and candy.special == "stripedColumn"
				then "column"
				elseif candy and candy.special == "stripedRow" then "row"
				else nil,
			jelly = cell.jelly,
			locked = cell.lock,
			blocker = cell.frosting > 0 and cell.frosting or nil,
		}
	end
	return {
		board = board, -- board[y][x], flattened for rendering
		level = self._level.id or self._levelIndex,
		levelIndex = self._levelIndex,
		levelCount = #self._levels,
		levelName = self._level.name,
		attempt = self._attempts[self._levelIndex],
		width = self._level.width,
		height = self._level.height,
		cells = cells, -- row-major: cells[(y - 1) * width + x]
		score = self._score,
		moves = self._moves,
		stars = self._stars,
		starThresholds = table.clone(self._level.stars),
		objectives = self:_copyObjectives(),
		boosters = table.clone(self._boosters),
		status = self._status, -- "playing" | "won" | "lost"
		reason = self._reason,
		paused = self._paused,
		objectivesComplete = self:_objectivesComplete(),
		progress = self:getProgress(),
	}
end

return Simulation
