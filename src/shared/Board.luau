--!strict
-- Pure board helpers. A board is stored as rows: board[y][x], with (1, 1)
-- at the top-left and increasing y moving down the board.

local Board = {}

export type Cell = { x: number, y: number }
export type Grid<T> = { { T? } }

local function dimensions(grid: { { any } }): (number, number)
	local width = rawget(grid, "_width") or 0
	local height = rawget(grid, "_height") or 0
	if width > 0 and height > 0 then
		return width, height
	end
	-- Also support ordinary row literals. Scanning numeric keys handles rows
	-- containing empty cells, where the length operator is not reliable.
	for y, row in pairs(grid) do
		if type(y) == "number" then
			height = math.max(height, y)
			for x in pairs(row) do
				if type(x) == "number" then
					width = math.max(width, x)
				end
			end
		end
	end
	if width > 0 and height > 0 then
		rawset(grid, "_width", width)
		rawset(grid, "_height", height)
	end
	return width, height
end

function Board.Create<T>(width: number, height: number, initial: T?): Grid<T>
	assert(width >= 0 and width % 1 == 0, "width must be a non-negative integer")
	assert(height >= 0 and height % 1 == 0, "height must be a non-negative integer")
	local grid = {}
	for y = 1, height do
		local row = {}
		for x = 1, width do
			row[x] = initial
		end
		grid[y] = row
	end
	rawset(grid, "_width", width)
	rawset(grid, "_height", height)
	return grid
end

function Board.Clone<T>(grid: Grid<T>): Grid<T>
	local width, height = dimensions(grid)
	local copy = {}
	for y = 1, height do
		local newRow = {}
		for x = 1, width do
			newRow[x] = grid[y][x]
		end
		copy[y] = newRow
	end
	rawset(copy, "_width", width)
	rawset(copy, "_height", height)
	return copy
end

function Board.Dimensions(grid: { { any } }): (number, number)
	return dimensions(grid)
end

function Board.InBounds(grid: { { any } }, x: number, y: number): boolean
	local width, height = dimensions(grid)
	return x >= 1 and x <= width and y >= 1 and y <= height and x % 1 == 0 and y % 1 == 0
end

function Board.Get<T>(grid: Grid<T>, x: number, y: number): T?
	if not Board.InBounds(grid, x, y) then
		return nil
	end
	return grid[y][x]
end

function Board.Set<T>(grid: Grid<T>, x: number, y: number, value: T?)
	assert(Board.InBounds(grid, x, y), "cell is outside the board")
	grid[y][x] = value
end

-- Returns the union of all horizontal and vertical runs of length three or more.
-- Coordinates occur once even when a cell belongs to both a horizontal and
-- vertical run.
function Board.FindMatches<T>(grid: Grid<T>): { Cell }
	local width, height = dimensions(grid)
	local found = {}
	local matches = {}

	local function addRun(x0: number, y0: number, dx: number, dy: number, length: number)
		if length < 3 then
			return
		end
		for offset = 0, length - 1 do
			local x = x0 + dx * offset
			local y = y0 + dy * offset
			local key = tostring(x) .. ":" .. tostring(y)
			if not found[key] then
				found[key] = true
				table.insert(matches, { x = x, y = y })
			end
		end
	end

	for y = 1, height do
		local x = 1
		while x <= width do
			local value = grid[y][x]
			local endX = x + 1
			if value ~= nil then
				while endX <= width and grid[y][endX] == value do
					endX += 1
				end
			end
			addRun(x, y, 1, 0, endX - x)
			x = endX
		end
	end

	for x = 1, width do
		local y = 1
		while y <= height do
			local value = grid[y][x]
			local endY = y + 1
			if value ~= nil then
				while endY <= height and grid[endY][x] == value do
					endY += 1
				end
			end
			addRun(x, y, 0, 1, endY - y)
			y = endY
		end
	end

	return matches
end

function Board.ClearMatches<T>(grid: Grid<T>, matches: { Cell }): number
	local cleared = 0
	for _, cell in ipairs(matches) do
		if Board.InBounds(grid, cell.x, cell.y) and grid[cell.y][cell.x] ~= nil then
			grid[cell.y][cell.x] = nil
			cleared += 1
		end
	end
	return cleared
end

-- Compacts every column downward, preserving the relative order of candies.
-- Returns moved cell records { fromX, fromY, x, y, value }.
function Board.ApplyGravity<T>(grid: Grid<T>): { any }
	local width, height = dimensions(grid)
	local moved = {}
	for x = 1, width do
		local writeY = height
		for readY = height, 1, -1 do
			local value = grid[readY][x]
			if value ~= nil then
				if readY ~= writeY then
					grid[writeY][x] = value
					grid[readY][x] = nil
					table.insert(moved, {
						fromX = x,
						fromY = readY,
						x = x,
						y = writeY,
						value = value,
					})
				end
				writeY -= 1
			end
		end
	end
	return moved
end

-- Fills empty cells from top to bottom. The callback receives (x, y) and must
-- return a candy value; keeping randomness outside this module makes boards
-- deterministic and easy to test.
function Board.Refill<T>(grid: Grid<T>, createCandy: (x: number, y: number) -> T): { Cell }
	local width, height = dimensions(grid)
	local created = {}
	for y = 1, height do
		for x = 1, width do
			if grid[y][x] == nil then
				grid[y][x] = createCandy(x, y)
				table.insert(created, { x = x, y = y })
			end
		end
	end
	return created
end

return Board
