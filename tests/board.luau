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
-- Horizontal top and third rows plus the vertical red run share one cell.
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

print("board tests passed")
