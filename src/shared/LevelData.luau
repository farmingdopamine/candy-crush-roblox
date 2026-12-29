--!strict
-- Starbake: original match-3 content (pieces, boosters, levels).
-- Pure data: no Roblox services or datatypes. See docs/content.md for the rules
-- each field implies. Colors are { r, g, b } arrays, matching Config.Colors.

export type Color = { number }

export type CandyType = {
	id: number,
	key: string,
	name: string,
	shape: string,
	color: Color,
	accent: Color,
}

export type Special = {
	key: string,
	name: string,
	createdBy: string,
	effect: string,
	radius: number?,
}

export type Booster = {
	key: string,
	name: string,
	description: string,
	target: "cell" | "pair" | "board" | "none",
	amount: number?,
	unlockLevel: number,
	startingCount: number,
}

export type Cell = {
	playable: boolean,
	dust: number,
	crate: number,
	parcel: boolean,
}

export type Objective = {
	type: "score" | "dust" | "collect" | "deliver",
	target: number,
	candy: number?,
}

export type Level = {
	id: number,
	name: string,
	chapter: number,
	moves: number,
	seed: number,
	candyCount: number,
	stars: { number },
	objectives: { Objective },
	layout: { string },
}

type LevelSpec = {
	name: string,
	moves: number,
	candyCount: number,
	stars: { number },
	score: number?,
	collect: { { number } }?, -- { candy id, amount }
	layout: { string },
}

local LevelData = {}

LevelData.Title = "Starbake"
LevelData.Width = 8
LevelData.Height = 8

LevelData.CandyTypes = {
	{
		id = 1,
		key = "moon",
		name = "Moon Mint",
		shape = "crescent",
		color = { 126, 226, 200 },
		accent = { 232, 255, 247 },
	},
	{
		id = 2,
		key = "comet",
		name = "Comet Toffee",
		shape = "teardrop",
		color = { 224, 142, 62 },
		accent = { 255, 221, 158 },
	},
	{
		id = 3,
		key = "nova",
		name = "Nova Berry",
		shape = "star",
		color = { 226, 62, 98 },
		accent = { 255, 178, 190 },
	},
	{
		id = 4,
		key = "ring",
		name = "Ring Nougat",
		shape = "torus",
		color = { 245, 232, 206 },
		accent = { 196, 160, 120 },
	},
	{
		id = 5,
		key = "planet",
		name = "Planet Plum",
		shape = "banded_sphere",
		color = { 122, 84, 206 },
		accent = { 204, 180, 255 },
	},
	{
		id = 6,
		key = "meteor",
		name = "Meteor Cocoa",
		shape = "rough_hexagon",
		color = { 72, 104, 178 },
		accent = { 166, 200, 255 },
	},
} :: { CandyType }

LevelData.Specials = {
	beam = {
		key = "beam",
		name = "Beam",
		createdBy = "line4",
		effect = "clear_line", -- along the axis of the match that made it
	},
	pulse = {
		key = "pulse",
		name = "Pulse",
		createdBy = "corner5", -- L, T or plus
		effect = "clear_diamond", -- |dx| + |dy| <= radius
		radius = 2,
	},
	eclipse = {
		key = "eclipse",
		name = "Eclipse",
		createdBy = "line5", -- five or more, takes precedence over intersections
		effect = "clear_kind",
	},
} :: { [string]: Special }

-- Keys are the two special keys in alphabetical order, joined by "+".
LevelData.SpecialCombos = {
	["beam+beam"] = "clear_cross",
	["beam+pulse"] = "clear_wide_cross",
	["beam+eclipse"] = "kind_becomes_beams",
	["eclipse+eclipse"] = "clear_board",
	["eclipse+pulse"] = "kind_becomes_pulses",
	["pulse+pulse"] = "clear_large_diamond", -- radius 4
} :: { [string]: string }

LevelData.Boosters = {
	{
		key = "tongs",
		name = "Star Tongs",
		description = "Pluck one piece, or knock one layer off a crate.",
		target = "cell",
		unlockLevel = 3,
		startingCount = 3,
	},
	{
		key = "slingshot",
		name = "Slingshot",
		description = "Swap two neighbours without needing a match or spending a move.",
		target = "pair",
		unlockLevel = 6,
		startingCount = 2,
	},
	{
		key = "whisk",
		name = "Cosmic Whisk",
		description = "Shuffle every loose piece on the board.",
		target = "board",
		unlockLevel = 9,
		startingCount = 2,
	},
	{
		key = "extra_batch",
		name = "Extra Batch",
		description = "Add five moves.",
		target = "none",
		amount = 5,
		unlockLevel = 12,
		startingCount = 1,
	},
} :: { Booster }

LevelData.Chapters = {
	"Launchpad Bakery",
	"Dustlit Pantry",
	"Cargo Kitchen",
	"Midnight Oven",
}
LevelData.LevelsPerChapter = 5

-- Layout legend. Rows run top to bottom, columns left to right.
LevelData.Legend = {
	["."] = { playable = true, dust = 0, crate = 0, parcel = false },
	["#"] = { playable = false, dust = 0, crate = 0, parcel = false },
	["1"] = { playable = true, dust = 1, crate = 0, parcel = false },
	["2"] = { playable = true, dust = 2, crate = 0, parcel = false },
	["c"] = { playable = true, dust = 0, crate = 1, parcel = false },
	["C"] = { playable = true, dust = 0, crate = 2, parcel = false },
	["x"] = { playable = true, dust = 1, crate = 1, parcel = false },
	["P"] = { playable = true, dust = 0, crate = 0, parcel = true },
} :: { [string]: Cell }

local specs: { LevelSpec } = {
	-- Chapter 1: matching, collecting, board shapes
	{
		name = "First Light",
		moves = 18,
		candyCount = 4,
		stars = { 1500, 3000, 5000 },
		score = 1500,
		layout = {
			"##....##",
			"#......#",
			"........",
			"........",
			"........",
			"........",
			"#......#",
			"##....##",
		},
	},
	{
		name = "Mint Condition",
		moves = 18,
		candyCount = 4,
		stars = { 2000, 3800, 6000 },
		collect = { { 1, 24 } },
		layout = {
			"........",
			"........",
			".##..##.",
			"........",
			"........",
			".##..##.",
			"........",
			"........",
		},
	},
	{
		name = "Twin Boosters",
		moves = 20,
		candyCount = 5,
		stars = { 2200, 4200, 6500 },
		collect = { { 2, 18 }, { 3, 18 } },
		layout = {
			"...##...",
			"...##...",
			"...##...",
			"........",
			"........",
			"...##...",
			"...##...",
			"...##...",
		},
	},
	{
		name = "Arrowhead",
		moves = 22,
		candyCount = 5,
		stars = { 3500, 5500, 8000 },
		score = 3500,
		layout = {
			"###..###",
			"##....##",
			"#......#",
			"........",
			"........",
			"..#..#..",
			"..#..#..",
			"..#..#..",
		},
	},
	{
		name = "Ring Road",
		moves = 24,
		candyCount = 5,
		stars = { 3000, 5500, 8500 },
		collect = { { 4, 26 }, { 5, 20 } },
		layout = {
			"........",
			"........",
			"........",
			"...##...",
			"...##...",
			"........",
			"........",
			"........",
		},
	},
	-- Chapter 2: dust
	{
		name = "Light Dusting",
		moves = 20,
		candyCount = 5,
		stars = { 2500, 4500, 7000 },
		layout = {
			"........",
			"........",
			"..1111..",
			"..1..1..",
			"..1..1..",
			"..1111..",
			"........",
			"........",
		},
	},
	{
		name = "Hourglass",
		moves = 24,
		candyCount = 5,
		stars = { 3000, 5500, 8500 },
		layout = {
			"........",
			"#......#",
			"##....##",
			"##.11.##",
			"##.11.##",
			"##1111##",
			"#111111#",
			"11111111",
		},
	},
	{
		name = "Two Shelves",
		moves = 25,
		candyCount = 5,
		stars = { 3500, 6000, 9000 },
		layout = {
			"........",
			"........",
			"111..111",
			"........",
			"........",
			"222..222",
			"........",
			"........",
		},
	},
	{
		name = "Falling Star",
		moves = 26,
		candyCount = 5,
		stars = { 4000, 7000, 10000 },
		collect = { { 3, 24 } },
		layout = {
			"......12",
			".....121",
			"....121.",
			"...121..",
			"..121...",
			".121....",
			"#.1....#",
			"##....##",
		},
	},
	{
		name = "Spring Clean",
		moves = 30,
		candyCount = 5,
		stars = { 5000, 8500, 12000 },
		layout = {
			"1......1",
			".1....1.",
			"..1111..",
			"..1221..",
			"..1221..",
			"..1111..",
			".1....1.",
			"1......1",
		},
	},
	-- Chapter 3: crates and parcels
	{
		name = "Loading Bay",
		moves = 22,
		candyCount = 5,
		stars = { 3000, 5500, 8500 },
		score = 3000,
		layout = {
			"........",
			"........",
			"........",
			"........",
			"cc.cc.cc",
			"........",
			"........",
			"........",
		},
	},
	{
		name = "Special Delivery",
		moves = 22,
		candyCount = 5,
		stars = { 3000, 5500, 8500 },
		layout = {
			"..P..P..",
			"........",
			"........",
			"........",
			"#......#",
			"#......#",
			"........",
			"........",
		},
	},
	{
		name = "Boxed In",
		moves = 26,
		candyCount = 5,
		stars = { 4000, 7000, 10000 },
		layout = {
			"........",
			"........",
			"........",
			".cccccc.",
			".cx11xc.",
			".cx11xc.",
			"........",
			"........",
		},
	},
	{
		name = "Freight Lift",
		moves = 28,
		candyCount = 5,
		stars = { 4500, 7500, 11000 },
		layout = {
			"P..##..P",
			"...##...",
			"...##...",
			"........",
			"c......c",
			"c......c",
			"........",
			"........",
		},
	},
	{
		name = "Sorting Office",
		moves = 30,
		candyCount = 5,
		stars = { 5000, 8500, 12500 },
		collect = { { 2, 28 } },
		layout = {
			".P....P.",
			"........",
			"........",
			"11.cc.11",
			"11.CC.11",
			"........",
			"........",
			"........",
		},
	},
	-- Chapter 4: six pieces, mixed objectives
	{
		name = "Lights Out",
		moves = 28,
		candyCount = 6,
		stars = { 3500, 6000, 9000 },
		collect = { { 6, 20 }, { 5, 20 } },
		layout = {
			"#......#",
			"........",
			"..#..#..",
			"........",
			"........",
			"........",
			"..####..",
			"#......#",
		},
	},
	{
		name = "Honeycomb",
		moves = 30,
		candyCount = 6,
		stars = { 4000, 7000, 10500 },
		layout = {
			"........",
			"........",
			"1.1..1.1",
			".1.11.1.",
			"1.1..1.1",
			".1.11.1.",
			"........",
			"........",
		},
	},
	{
		name = "Vault Door",
		moves = 32,
		candyCount = 6,
		stars = { 5000, 8000, 12000 },
		layout = {
			"........",
			"........",
			"..CccC..",
			"..cxxc..",
			"..cxxc..",
			"..CccC..",
			"........",
			"........",
		},
	},
	{
		name = "Night Shift",
		moves = 34,
		candyCount = 6,
		stars = { 5500, 9000, 13000 },
		layout = {
			"P..P..P.",
			"........",
			"........",
			"..1111..",
			"cc1..1cc",
			"..1111..",
			"........",
			"........",
		},
	},
	{
		name = "Grand Opening",
		moves = 38,
		candyCount = 6,
		stars = { 8000, 12000, 17000 },
		score = 8000,
		collect = { { 1, 25 } },
		layout = {
			"#.P..P.#",
			"........",
			"........",
			"1.c..c.1",
			"11.xx.11",
			"1.c..c.1",
			"........",
			"#......#",
		},
	},
}

local function deepFreeze(value: any)
	if type(value) ~= "table" or table.isfrozen(value) then
		return
	end
	for _, child in value do
		deepFreeze(child)
	end
	table.freeze(value)
end

local function positiveInteger(n: number): boolean
	return n > 0 and n % 1 == 0
end

local function validateCatalog()
	assert(#specs == #LevelData.Chapters * LevelData.LevelsPerChapter, "incomplete campaign")
	local keys: { [string]: boolean } = {}
	local shapes: { [string]: boolean } = {}
	for id, candy in LevelData.CandyTypes do
		assert(candy.id == id and candy.name ~= "" and candy.key ~= "" and not keys[candy.key], `invalid candy {id}`)
		assert(candy.shape ~= "" and not shapes[candy.shape], `invalid or duplicate shape for {candy.key}`)
		keys[candy.key], shapes[candy.shape] = true, true
		for _, rgb in { candy.color, candy.accent } do
			assert(#rgb == 3, `expected RGB for {candy.key}`)
			for _, channel in rgb do
				assert(channel % 1 == 0 and channel >= 0 and channel <= 255, `invalid RGB for {candy.key}`)
			end
		end
	end

	assert(LevelData.Specials.pulse.radius == 2, "Pulse requires a two-step diamond")
	local comboCount = 0
	for key, special in LevelData.Specials do
		assert(key == special.key and special.createdBy ~= "" and special.effect ~= "", `invalid special {key}`)
		for other in LevelData.Specials do
			if key <= other then
				local pair = key .. "+" .. other
				assert(LevelData.SpecialCombos[pair], `missing combo {pair}`)
				comboCount += 1
			end
		end
	end
	for _ in LevelData.SpecialCombos do
		comboCount -= 1
	end
	assert(comboCount == 0, "unexpected special combo")

	local targets: { [string]: string } = { tongs = "cell", slingshot = "pair", whisk = "board", extra_batch = "none" }
	for _, booster in LevelData.Boosters do
		local key = booster.key
		assert(targets[key] == booster.target, `unknown, duplicate or mistargeted booster {key}`)
		targets[key] = nil
		assert(positiveInteger(booster.unlockLevel) and booster.unlockLevel <= #specs, `invalid unlock for {key}`)
		assert(positiveInteger(booster.startingCount), `invalid inventory for {key}`)
		if key == "extra_batch" then
			assert(booster.amount == 5, "Extra Batch must match the simulation")
		end
	end
	assert(next(targets) == nil, "missing booster")
end

validateCatalog()

-- Dust and delivery targets are counted from the layout so they cannot drift.
local function buildLevel(id: number, spec: LevelSpec): Level
	assert(positiveInteger(spec.moves), `level {id}: invalid moves`)
	assert(
		positiveInteger(spec.candyCount) and spec.candyCount >= 3 and spec.candyCount <= #LevelData.CandyTypes,
		`level {id}: invalid candy count`
	)
	assert(#spec.stars == 3, `level {id}: expected three star thresholds`)
	local previous = 0
	for _, threshold in ipairs(spec.stars) do
		assert(positiveInteger(threshold) and threshold > previous, `level {id}: invalid star thresholds`)
		previous = threshold
	end
	assert(#spec.layout == LevelData.Height, `level {id}: wrong row count`)
	local dust, parcels = 0, 0
	local pendingParcel: { [number]: number } = {}
	for row, line in spec.layout do
		assert(#line == LevelData.Width, `level {id} row {row}: wrong width`)
		for column = 1, #line do
			local symbol = string.sub(line, column, column)
			local cell = LevelData.Legend[symbol]
			assert(cell, `level {id} row {row}: unknown symbol "{symbol}"`)
			dust += cell.dust
			if cell.playable then
				if cell.parcel then
					parcels += 1
					pendingParcel[column] = row
				else
					pendingParcel[column] = nil
				end
			end
		end
	end

	for column, row in pendingParcel do
		error(`level {id}: parcel starts at exit ({row}, {column})`)
	end

	local objectives: { Objective } = {}
	if spec.score then
		assert(positiveInteger(spec.score), `level {id}: invalid score target`)
		table.insert(objectives, { type = "score", target = spec.score } :: Objective)
	end
	local collect: { { number } } = spec.collect or {}
	local seen: { [number]: boolean } = {}
	for _, entry in collect do
		assert(
			#entry == 2 and positiveInteger(entry[1]) and positiveInteger(entry[2]),
			`level {id}: invalid collection target`
		)
		assert(not seen[entry[1]], `level {id}: duplicate collection target`)
		seen[entry[1]] = true
		assert(entry[1] <= spec.candyCount, `level {id}: collects a piece that never spawns`)
		table.insert(objectives, { type = "collect", candy = entry[1], target = entry[2] } :: Objective)
	end
	if dust > 0 then
		table.insert(objectives, { type = "dust", target = dust } :: Objective)
	end
	if parcels > 0 then
		table.insert(objectives, { type = "deliver", target = parcels } :: Objective)
	end
	assert(#objectives > 0, `level {id}: no objective`)

	return {
		id = id,
		name = spec.name,
		chapter = math.ceil(id / LevelData.LevelsPerChapter),
		moves = spec.moves,
		seed = 7000 + id * 101,
		candyCount = spec.candyCount,
		stars = spec.stars,
		objectives = objectives,
		layout = spec.layout,
	}
end

local levels: { Level } = {}
for id, spec in specs do
	levels[id] = buildLevel(id, spec)
end
LevelData.Levels = levels

function LevelData.getLevel(id: number): Level?
	return LevelData.Levels[id]
end

-- Row 1 is the top. Returned cells are shared and frozen: copy before mutating.
function LevelData.getCell(level: Level, row: number, column: number): Cell?
	local line = level.layout[row]
	if not line or column < 1 or column > #line then
		return nil
	end
	return LevelData.Legend[string.sub(line, column, column)]
end

function LevelData.getStars(level: Level, score: number): number
	local earned = 0
	for _, threshold in level.stars do
		if score >= threshold then
			earned += 1
		end
	end
	return earned
end

function LevelData.getUnlockedBoosters(levelId: number): { Booster }
	local unlocked: { Booster } = {}
	for _, booster in LevelData.Boosters do
		if levelId >= booster.unlockLevel then
			table.insert(unlocked, booster)
		end
	end
	return unlocked
end

deepFreeze(LevelData)

return LevelData
