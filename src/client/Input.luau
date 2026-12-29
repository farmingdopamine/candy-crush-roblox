--[[
	Mouse, touch, keyboard and gamepad input. Turns gestures into board intents.

	local input = Input.new(worldView, {
		onSwap = function(first, second) end,
		-- target is the chosen cell, with x2 and y2 added for a pair, in the shape
		-- Simulation:useBooster takes. It is nil when the booster needs no cell.
		onBooster = function(boosterKey, target) end,
		onPause = function() end,

		-- Optional
		canUseBooster = function(key): boolean end,
		getState = function() end, -- cached simulation snapshot
		isEnabled = function(): boolean end, -- false while animating or paused
		isCell = function(column, row): boolean end, -- false for holes
		boosters = { "tongs" }, -- shortcut order; default LevelData.Boosters
		onBoosterArmed = function(boosterKey?) end, -- waiting for a cell; nil when done
	})
	input:start()

	Cells are { column, row, x, y } where x = column, y = row, both from 1 with
	row 1 at the top. onSwap fires for any adjacent pair; whether the swap is
	legal belongs to the simulation. A HUD booster button should call
	input:useBooster(key), which waits for the player to pick a cell (or a pair)
	when BOOSTER_TARGETS says the booster needs one. Call input:reset() on a new level.

	Controls
	  Mouse/touch: drag a piece toward a neighbour, or tap one then its neighbour.
	  Gamepad: stick/d-pad moves, A picks up (then a direction swaps), B cancels,
	           L1/R1/L2/R2 are boosters 1-4, Y pauses (Roblox reserves Start).
	  Keyboard: arrows/WASD, Space/Enter, Q/Backspace, 1-4, P.
]]
local ContextActionService = game:GetService("ContextActionService")
local GuiService = game:GetService("GuiService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local LevelData = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("LevelData"))

local ACTION_NAME = "StarbakeInput"
local ACTION_PRIORITY = Enum.ContextActionPriority.High.Value

local REPEAT_DELAY = 0.32
local REPEAT_INTERVAL = 0.11
local STICK_PRESS = 0.6
local STICK_RELEASE = 0.35

-- Drag distance that commits a swap, relative to the short side of the screen.
local DRAG_FRACTION = 0.03
local DRAG_MIN_PIXELS = 12
local DRAG_MAX_PIXELS = 40

local CURSOR_COLOR = Color3.fromRGB(255, 255, 255)

-- Screen-space directions: y = 1 is down.
local DIRECTIONS = {
	[Enum.KeyCode.Left] = Vector2.new(-1, 0),
	[Enum.KeyCode.A] = Vector2.new(-1, 0),
	[Enum.KeyCode.DPadLeft] = Vector2.new(-1, 0),
	[Enum.KeyCode.Right] = Vector2.new(1, 0),
	[Enum.KeyCode.D] = Vector2.new(1, 0),
	[Enum.KeyCode.DPadRight] = Vector2.new(1, 0),
	[Enum.KeyCode.Up] = Vector2.new(0, -1),
	[Enum.KeyCode.W] = Vector2.new(0, -1),
	[Enum.KeyCode.DPadUp] = Vector2.new(0, -1),
	[Enum.KeyCode.Down] = Vector2.new(0, 1),
	[Enum.KeyCode.S] = Vector2.new(0, 1),
	[Enum.KeyCode.DPadDown] = Vector2.new(0, 1),
}

local BUTTONS = {
	[Enum.KeyCode.ButtonA] = "confirm",
	[Enum.KeyCode.Space] = "confirm",
	[Enum.KeyCode.Return] = "confirm",
	[Enum.KeyCode.ButtonB] = "cancel",
	[Enum.KeyCode.Q] = "cancel",
	[Enum.KeyCode.Backspace] = "cancel",
	[Enum.KeyCode.ButtonY] = "pause",
	[Enum.KeyCode.P] = "pause",
}

-- What the player must pick first; boosters not listed are used at once.
local BOOSTER_TARGETS = {}
local DEFAULT_BOOSTERS = {}
for _, booster in ipairs(LevelData.Boosters) do
	table.insert(DEFAULT_BOOSTERS, booster.key)
	if booster.target == "cell" or booster.target == "pair" then
		BOOSTER_TARGETS[booster.key] = booster.target
	end
end

local BOOSTER_SLOTS = {
	[Enum.KeyCode.One] = 1,
	[Enum.KeyCode.Two] = 2,
	[Enum.KeyCode.Three] = 3,
	[Enum.KeyCode.Four] = 4,
	[Enum.KeyCode.ButtonL1] = 1,
	[Enum.KeyCode.ButtonR1] = 2,
	[Enum.KeyCode.ButtonL2] = 3,
	[Enum.KeyCode.ButtonR2] = 4,
}

type Cell = { column: number, row: number, x: number, y: number }

local function makeCell(column: number, row: number): Cell
	return { column = column, row = row, x = column, y = row }
end

local Input = {}
Input.__index = Input

function Input.new(worldView, callbacks)
	local self = setmetatable({}, Input)
	self.view = worldView
	self.callbacks = callbacks or {}
	self.connections = {}
	self.selected = nil :: Cell?
	self.cursor = nil :: Cell? -- remembered while hidden
	self.cursorVisible = false
	self.pointer = nil -- the one press being tracked
	self.held = nil -- the direction being repeated
	self.armed = nil -- the booster waiting for a cell or pair
	self.started = false
	return self
end

function Input:_emit(name: string, ...)
	local callback = self.callbacks[name]
	if callback then
		callback(...)
	end
end

function Input:_isEnabled(): boolean
	local isEnabled = self.callbacks.isEnabled
	return isEnabled == nil or isEnabled() == true
end

function Input:_isTargeting(): boolean
	return self.armed ~= nil and BOOSTER_TARGETS[self.armed] == "cell"
end

function Input:_isCell(column: number, row: number): boolean
	if column < 1 or row < 1 or column > self.view.Width or row > self.view.Height then
		return false
	end
	local isCell = self.callbacks.isCell
	return isCell == nil or isCell(column, row) == true
end

-- Position is as in InputObject.Position, which is what ScreenPointToRay takes.
function Input:_pick(position: Vector2): Cell?
	local column, row = self.view:ScreenToCell(position)
	if column and row and self:_isCell(column, row) then
		return makeCell(column, row)
	end
	return nil
end

function Input:_select(cell: Cell?)
	if cell == nil and self.selected == nil then
		return
	end
	self.selected = cell
	if cell then
		self.view:SetSelected(cell.row, cell.column)
	else
		self.view:SetSelected(nil, nil)
	end
end

function Input:_drawCursor()
	local cursor = if self.cursorVisible then self.cursor else nil
	if self.cursorBox then
		self.cursorBox.Adornee = if cursor then self.view:GetCellPart(cursor.row, cursor.column) else nil
	end
end

function Input:_showCursor()
	local cursor = self.cursor
	if cursor == nil or not self:_isCell(cursor.column, cursor.row) then
		cursor = self:_firstCell()
		self.cursor = cursor
	end
	self.cursorVisible = cursor ~= nil
	self:_drawCursor()
end

function Input:_hideCursor()
	self.cursorVisible = false
	self:_drawCursor()
end

function Input:_disarm()
	if self.armed then
		self.armed = nil
		self:_emit("onBoosterArmed", nil)
	end
end

function Input:_useOnCell(cell: Cell)
	local booster = self.armed
	local state = self.callbacks.getState and self.callbacks.getState()
	if state and booster == "tongs" and state.board[cell.y][cell.x].parcel then
		return
	end
	self:_disarm()
	self:_emit("onBooster", booster, cell)
end

function Input:_swap(first: Cell, second: Cell)
	local booster = self.armed
	if booster then
		local state = self.callbacks.getState and self.callbacks.getState()
		if state and (state.board[first.y][first.x].blocker or state.board[second.y][second.x].blocker) then
			return
		end
		self:_disarm()
		local target = makeCell(first.column, first.row) :: any
		target.x2, target.y2 = second.x, second.y
		self:_emit("onBooster", booster, target)
	else
		self:_emit("onSwap", first, second)
	end
end

-- The playable cell closest to the middle, where the cursor first appears.
function Input:_firstCell(): Cell?
	local best, bestDistance = nil, math.huge
	for row = 1, self.view.Height do
		for column = 1, self.view.Width do
			local distance = math.abs(column - (self.view.Width + 1) / 2) + math.abs(row - (self.view.Height + 1) / 2)
			if distance < bestDistance and self:_isCell(column, row) then
				best, bestDistance = makeCell(column, row), distance
			end
		end
	end
	return best
end

-- Swaps a cell with its neighbour in a screen direction, if there is one.
function Input:_swapToward(cell: Cell, direction: Vector2)
	local column = cell.column + direction.X
	local row = cell.row + direction.Y
	self:_select(nil)
	if self:_isCell(column, row) then
		self.cursor = makeCell(column, row)
		self:_drawCursor()
		self:_swap(cell, self.cursor)
	end
end

-- Mouse and touch ------------------------------------------------------------

local function isAdjacent(a: Cell, b: Cell): boolean
	return math.abs(a.column - b.column) + math.abs(a.row - b.row) == 1
end

local function dragThreshold(): number
	local camera = Workspace.CurrentCamera
	local size = if camera then camera.ViewportSize else Vector2.new(1280, 720)
	return math.clamp(math.min(size.X, size.Y) * DRAG_FRACTION, DRAG_MIN_PIXELS, DRAG_MAX_PIXELS)
end

function Input:_pointerBegan(inputObject)
	-- One finger at a time: extra touches must not start a second swap.
	if self.pointer or not self:_isEnabled() then
		return
	end
	self.held = nil
	self:_hideCursor()
	local position = Vector2.new(inputObject.Position.X, inputObject.Position.Y)
	local cell = self:_pick(position)
	if cell == nil then
		self:_select(nil)
		return
	end

	local pointer =
		{ input = inputObject, cell = cell, origin = position, targeting = self:_isTargeting(), fresh = false }
	self.pointer = pointer
	if pointer.targeting then
		return
	end
	-- Highlight on press. A press on the selected candy or beside it waits for
	-- release, because it may be a deselect, a tap-swap or the start of a drag.
	local selected = self.selected
	local same = selected and selected.column == cell.column and selected.row == cell.row
	if selected == nil or not (same or isAdjacent(selected, cell)) then
		pointer.fresh = true
		self:_select(cell)
	end
end

function Input:_pointerMoved(position: Vector2)
	local pointer = self.pointer
	if pointer == nil or pointer.targeting then
		return
	end
	local delta = position - pointer.origin
	if delta.Magnitude < dragThreshold() then
		return
	end
	self.pointer = nil -- one swap per drag
	if not self:_isEnabled() then
		self:_select(nil)
		return
	end
	local direction
	if math.abs(delta.X) >= math.abs(delta.Y) then
		direction = Vector2.new(math.sign(delta.X), 0)
	else
		direction = Vector2.new(0, math.sign(delta.Y))
	end
	self:_swapToward(pointer.cell, direction)
end

function Input:_pointerEnded(position: Vector2)
	-- A fast flick can end without a move event past the threshold.
	self:_pointerMoved(position)
	local pointer = self.pointer
	if pointer == nil then
		return
	end
	self.pointer = nil
	if not self:_isEnabled() then
		self:_select(nil)
		return
	end

	local cell = pointer.cell
	if pointer.targeting then
		-- Sliding off the candy before release backs out of using the booster.
		local released = self:_pick(position)
		if released and released.column == cell.column and released.row == cell.row and self:_isTargeting() then
			self:_useOnCell(cell)
		end
		return
	end
	local selected = self.selected
	if pointer.fresh or selected == nil then
		return
	end
	self:_select(nil)
	if isAdjacent(selected, cell) then
		self:_swap(selected, cell)
	end
end

function Input:_cancelPointer()
	if self.pointer then
		self.pointer = nil
		self:_select(nil)
	end
end

-- Gamepad and keyboard -------------------------------------------------------

function Input:_step(direction: Vector2)
	if not self:_isEnabled() then
		return
	end
	if not self.cursorVisible then
		-- The first press only reveals the cursor, on the selected candy if any.
		self.cursor = self.selected or self.cursor
		self:_showCursor()
		return
	end
	if self.selected and not self:_isTargeting() then
		self.held = nil -- holding the direction must not keep moving after a swap
		self:_swapToward(self.selected, direction)
		return
	end
	local column, row = self.cursor.column, self.cursor.row
	repeat
		column += direction.X
		row += direction.Y
		if column < 1 or row < 1 or column > self.view.Width or row > self.view.Height then
			return
		end
	until self:_isCell(column, row)
	self.cursor = makeCell(column, row)
	self:_drawCursor()
end

function Input:_pressDirection(source, direction: Vector2)
	self.held = { source = source, direction = direction, nextAt = os.clock() + REPEAT_DELAY }
	self:_step(direction)
end

function Input:_releaseDirection(source)
	if self.held and self.held.source == source then
		self.held = nil
	end
end

function Input:_confirm()
	if not self:_isEnabled() then
		return
	end
	if not self.cursorVisible then
		self.cursor = self.selected or self.cursor
		self:_showCursor()
		return
	end
	local cursor = self.cursor
	if not self:_isCell(cursor.column, cursor.row) then
		self:_showCursor()
	elseif self:_isTargeting() then
		self:_select(nil)
		self:_useOnCell(cursor)
	elseif self.selected then
		self:_select(nil)
	else
		self:_select(cursor)
	end
end

function Input:_cancel()
	if self.selected then
		self:_select(nil)
	else
		self:_disarm()
	end
end

function Input:_stickMoved(position: Vector3)
	-- Stick up is positive Y, screen up is negative.
	local x, y = position.X, -position.Y
	local size = math.max(math.abs(x), math.abs(y))
	if size < STICK_RELEASE then
		self.stickDirection = nil
		self:_releaseDirection(Enum.KeyCode.Thumbstick1)
		return
	end
	if size < STICK_PRESS then
		return
	end
	local direction = if math.abs(x) >= math.abs(y) then Vector2.new(math.sign(x), 0) else Vector2.new(0, math.sign(y))
	if direction ~= self.stickDirection then
		self.stickDirection = direction
		self:_pressDirection(Enum.KeyCode.Thumbstick1, direction)
	end
end

function Input:_onAction(inputState, inputObject)
	local key = inputObject.KeyCode
	local released = inputState == Enum.UserInputState.End or inputState == Enum.UserInputState.Cancel
	if released then
		self:_releaseDirection(key)
		if key == Enum.KeyCode.Thumbstick1 then
			self.stickDirection = nil
		end
		return Enum.ContextActionResult.Pass
	end

	if UserInputService:GetFocusedTextBox() or GuiService.MenuIsOpen then
		self.held = nil
		return Enum.ContextActionResult.Pass
	end
	if BUTTONS[key] == "pause" then
		if inputState == Enum.UserInputState.Begin then
			self:reset()
			self:_emit("onPause")
		end
		return Enum.ContextActionResult.Sink
	end
	-- A menu owns navigation while one of its buttons is selected.
	if GuiService.SelectedObject then
		self.held = nil
		return Enum.ContextActionResult.Pass
	end
	if not self:_isEnabled() then
		self.held = nil
		local slot = BOOSTER_SLOTS[key]
		if slot and inputState == Enum.UserInputState.Begin then
			local booster = (self.callbacks.boosters or DEFAULT_BOOSTERS)[slot]
			if booster == "extra_batch" then
				self:useBooster(booster)
			end
		end
		return Enum.ContextActionResult.Pass
	end
	if self.pointer then
		return Enum.ContextActionResult.Pass
	end
	if key == Enum.KeyCode.Thumbstick1 then
		self:_stickMoved(inputObject.Position)
		return Enum.ContextActionResult.Sink
	end
	if inputState ~= Enum.UserInputState.Begin then
		return Enum.ContextActionResult.Pass
	end

	if DIRECTIONS[key] then
		self:_pressDirection(key, DIRECTIONS[key])
	elseif BUTTONS[key] == "confirm" then
		self:_confirm()
	elseif BUTTONS[key] == "cancel" then
		self:_cancel()
	elseif BOOSTER_SLOTS[key] then
		local booster = (self.callbacks.boosters or DEFAULT_BOOSTERS)[BOOSTER_SLOTS[key]]
		if booster then
			self:useBooster(booster)
		end
	end
	return Enum.ContextActionResult.Sink
end

function Input:_repeatHeld()
	local held = self.held
	if held == nil then
		return
	end
	if GuiService.SelectedObject then
		self.held = nil
		return
	end
	local now = os.clock()
	if now >= held.nextAt then
		held.nextAt = now + REPEAT_INTERVAL
		self:_step(held.direction)
	end
end

-- Lifecycle ------------------------------------------------------------------

-- Uses a booster now, or arms it if it needs a cell or pair. Using the armed
-- booster again puts it away.
function Input:useBooster(key: string)
	-- Extra Batch can rescue an out-of-moves board through the HUD.
	local state = self.callbacks.getState and self.callbacks.getState()
	local rescue = state and key == "extra_batch" and state.status == "lost" and state.reason == "outOfMoves"
	if not rescue and not self:_isEnabled() then
		return
	end
	if self.callbacks.canUseBooster and not self.callbacks.canUseBooster(key) then
		return
	end
	self.held = nil
	local wasArmed = self.armed == key
	self.pointer = nil
	self:_select(nil)
	self:_disarm()
	if wasArmed then
		return
	end
	if BOOSTER_TARGETS[key] then
		self.armed = key
		-- Return gamepad navigation to the board after a HUD button activation.
		if GuiService.SelectedObject then
			GuiService.SelectedObject = nil
			self:_showCursor()
		end
		self:_emit("onBoosterArmed", key)
		return
	end
	self:_emit("onBooster", key)
end

function Input:start()
	if self.started then
		return
	end
	self.started = true

	local cursorBox = Instance.new("SelectionBox")
	cursorBox.Name = "InputCursor"
	cursorBox.Color3 = CURSOR_COLOR
	cursorBox.LineThickness = 0.12
	cursorBox.Parent = self.view.Model
	self.cursorBox = cursorBox

	local function connect(signal, handler)
		table.insert(self.connections, signal:Connect(handler))
	end
	connect(UserInputService.InputBegan, function(inputObject, gameProcessed)
		local inputType = inputObject.UserInputType
		if gameProcessed then
			return
		end
		if inputType == Enum.UserInputType.MouseButton1 or inputType == Enum.UserInputType.Touch then
			self:_pointerBegan(inputObject)
		end
	end)
	-- Moves and releases ignore gameProcessed: a drag may pass over the HUD.
	connect(UserInputService.InputChanged, function(inputObject)
		local pointer = self.pointer
		if pointer == nil then
			return
		end
		local isMouse = pointer.input.UserInputType == Enum.UserInputType.MouseButton1
			and inputObject.UserInputType == Enum.UserInputType.MouseMovement
		if isMouse or inputObject == pointer.input then
			self:_pointerMoved(Vector2.new(inputObject.Position.X, inputObject.Position.Y))
		end
	end)
	connect(UserInputService.InputEnded, function(inputObject)
		local pointer = self.pointer
		if not pointer then
			return
		end
		local mouse = inputObject.UserInputType == Enum.UserInputType.MouseButton1
			and pointer.input.UserInputType == Enum.UserInputType.MouseButton1
		if not mouse and inputObject ~= pointer.input then
			return
		end
		if inputObject.UserInputState == Enum.UserInputState.Cancel then
			self:_cancelPointer()
		else
			self:_pointerEnded(Vector2.new(inputObject.Position.X, inputObject.Position.Y))
		end
	end)
	connect(UserInputService.WindowFocusReleased, function()
		self:reset()
	end)
	connect(UserInputService.GamepadDisconnected, function()
		self.held = nil
		self.stickDirection = nil
	end)
	connect(RunService.Heartbeat, function()
		if self.pointer or self.held or self.selected or self.armed then
			if GuiService.MenuIsOpen or UserInputService:GetFocusedTextBox() or not self:_isEnabled() then
				self:reset()
				return
			end
		end
		self:_repeatHeld()
	end)

	local keys = { Enum.KeyCode.Thumbstick1 }
	for _, map in { DIRECTIONS, BUTTONS, BOOSTER_SLOTS } :: { { [any]: any } } do
		for key in map do
			table.insert(keys, key)
		end
	end
	ContextActionService:BindActionAtPriority(ACTION_NAME, function(_, inputState, inputObject)
		return self:_onAction(inputState, inputObject)
	end, false, ACTION_PRIORITY, table.unpack(keys))
end

-- Drops any gesture, selection, armed booster and cursor; call when the board is replaced.
function Input:reset()
	self.pointer = nil
	self.held = nil
	self.stickDirection = nil
	self:_select(nil)
	self:_disarm()
	self:_hideCursor()
	self.cursor = nil
end

function Input:destroy()
	if not self.started then
		return
	end
	self.started = false
	for _, connection in self.connections do
		connection:Disconnect()
	end
	table.clear(self.connections)
	ContextActionService:UnbindAction(ACTION_NAME)
	self:reset()
	if self.cursorBox then
		self.cursorBox:Destroy()
	end
	self.cursorBox = nil
end

return Input
