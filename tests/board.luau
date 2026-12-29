-- Run with: lune run tests/board.luau
local Board = require("../src/shared/Board")

local function same(actual, expected, message)
	assert(
		actual == expected,
		(message or "values differ") .. ": expected " .. tostring(expected) .. ", got " .. tostring(actual)
	)
end

local grid = Board.Create(5, 4, 0)
same(select(1, Board.Dimensions(grid)), 5, "width")
same(select(2, Board.Dimensions(grid)), 4, "height")
Board.Set(grid, 2, 3, "blue")
same(Board.Get(grid, 2, 3), "blue", "get/set")
assert(not Board.InBounds(grid, 0, 1), "zero column should be out of bounds")

local copied = Board.Clone(grid)
Board.Set(copied, 2, 3, "green")
same(Board.Get(grid, 2, 3), "blue", "clone should have independent rows")

local matchesGrid = {
	{ "red", "red", "red", "blue", "green" },
	{ "blue", "green", "red", "blue", "green" },
	{ "green", "blue", "red", "red", "red" },
	{ "yellow", "green", "red", "blue", "green" },
}
local matches = Board.FindMatches(matchesGrid)
-- Horizontal top and third rows share two cells with the vertical run.
same(#matches, 8, "matches are deduplicated")
same(Board.ClearMatches(matchesGrid, matches), 8, "clear count")
same(#Board.FindMatches(matchesGrid), 0, "cleared cells no longer match")

local gravityGrid = {
	{ "a", nil, "x" },
	{ nil, "b", "y" },
	{ "c", nil, nil },
	{ nil, "d", "z" },
}
local moves = Board.ApplyGravity(gravityGrid)
same(#moves, 5, "gravity moved count")
same(gravityGrid[4][1], "c", "gravity preserves bottom-most relative ordering")
same(gravityGrid[3][1], "a", "gravity stacks above")
same(gravityGrid[4][2], "d", "bottom remains fixed")
same(gravityGrid[3][2], "b", "upper candy falls to lowest empty cell")

local sparseCopy = Board.Clone(gravityGrid)
local sparseWidth, sparseHeight = Board.Dimensions(sparseCopy)
same(sparseWidth, 3, "clone keeps sparse width")
same(sparseHeight, 4, "clone keeps sparse height")
same(sparseCopy[4][3], "z", "clone keeps cells after holes")

local serial = 0
local refill = Board.Refill(gravityGrid, function(x, y)
	serial += 1
	return tostring(x) .. "," .. tostring(y)
end)
same(#refill, 5, "refilled empty cell count")
same(serial, 5, "refill callback count")
same(#Board.Refill(gravityGrid, function()
	error("full board should not call refill callback")
end), 0, "full board needs no refill")

local legend = require("../src/shared/LevelData").Legend
local rules = {
	terrain = {
		{ legend["."], legend["."] },
		{ legend["#"], legend.C },
		{ legend["1"], legend["."] },
		{ legend.x, legend["#"] },
		{ legend["."], legend["."] },
	},
	isParcel = function(value)
		return value == "P"
	end,
}

local function settle()
	local pieces = Board.Create(2, 5)
	pieces[1] = { "P", "a" }
	pieces[3][2] = "b"
	local falls = Board.ApplyGravity(pieces, rules)
	same(#falls, 2, "only movable pieces fall")
	same(falls[1].fromY, 1, "parcel origin")
	same(falls[1].y, 3, "parcel crosses hole and stops above crate")
	same(falls[1].value, "P", "parcel move record")
	same(falls[2].x, 2, "gravity visits columns in order")
	same(falls[2].y, 5, "lower segment compacts through hole")
	same(pieces[1][2], "a", "crate blocks upper candy")
	same(#Board.ApplyGravity(pieces, rules), 0, "settled gravity is stable")

	local calls = {}
	local spawned = Board.Refill(pieces, function(x, y)
		table.insert(calls, x .. "," .. y)
		return #calls
	end, rules)
	same(table.concat(calls, " "), "1,1 2,3 1,5", "row-major refill includes isolated cells")
	same(#spawned, 3, "refill count")
	for i, cell in ipairs(spawned) do
		same(pieces[cell.y][cell.x], i, "spawn records follow callback order")
	end
	same(pieces[2][1], nil, "hole stays empty")
	same(pieces[4][1], nil, "crate stays empty")
	return pieces
end

local first, second = settle(), settle()
for y = 1, 5 do
	for x = 1, 2 do
		same(first[y][x], second[y][x], "repeatable settlement")
	end
end

local line = { { 1, 1, 1, 1, 1 }, { "P", "P", "P", nil, 1 }, { nil, nil, nil, nil, 1 } }
rules.terrain = { { [3] = legend["#"] } }
same(#Board.FindMatches(line, rules), 3, "hole splits horizontal run and parcels never match")
rules.terrain[1][3] = legend.c
same(#Board.FindMatches(line, rules), 3, "crate splits run")
same(
	Board.ClearMatches(line, { { x = 1, y = 2 }, { x = 3, y = 1 } }, rules),
	0,
	"protected cells survive explicit clears"
)
rules.terrain[1][3] = legend["2"]
local union = Board.FindMatches(line, rules)
same(#union, 7, "dust allows intersecting edge runs")
table.insert(union, union[1])
same(Board.ClearMatches(line, union, rules), 7, "duplicate clear counts once")
same(line[2][1], "P", "parcel survives")
assert(not pcall(function()
	Board.Refill(Board.Create(1, 1), function()
		return nil
	end)
end), "nil cannot count as a spawn")

print("board tests passed")
