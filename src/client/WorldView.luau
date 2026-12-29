-- 3D presentation for the match-3 board. Gameplay state stays in shared modules;
-- this module owns only the board's Roblox instances and presentation effects.
local GuiService = game:GetService("GuiService")
local Lighting = game:GetService("Lighting")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config"))

local WorldView = {}
WorldView.__index = WorldView

local CELL_SIZE = 5.2
local CELL_GAP = 0.16
local BOARD_Y = 0

local function colorFromRgb(rgb)
	return Color3.fromRGB(rgb[1], rgb[2], rgb[3])
end

local function makePart(parent, name, size, cframe, color, material, shape)
	local part = Instance.new("Part")
	part.Name = name
	part.Size = size
	part.CFrame = cframe
	part.Color = color
	part.Material = material or Enum.Material.SmoothPlastic
	part.Shape = shape or Enum.PartType.Block
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
	part.Parent = parent
	return part
end

local function tween(instance, duration, properties, style)
	local animation = TweenService:Create(
		instance,
		TweenInfo.new(duration, style or Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
		properties
	)
	animation:Play()
	return animation
end

local function cellKey(row, column)
	return tostring(row) .. ":" .. tostring(column)
end

function WorldView.new(parent, options)
	options = options or {}
	local self = setmetatable({}, WorldView)
	self.Width = options.Width or Config.Board.Width
	self.Height = options.Height or Config.Board.Height
	self.CellSize = options.CellSize or CELL_SIZE
	self.CellGap = options.CellGap or CELL_GAP
	self.CellParts = {}
	local side = self.CellSize - self.CellGap
	self._tileSize = Vector3.new(side, 0.42, side)
	self._effects = {}
	self.SelectedCell = nil
	self.Destroyed = false
	self._cameraState = nil
	self._tweens = {}

	self.Model = Instance.new("Model")
	self.Model.Name = "CandyCrushWorld"
	self.Model.Parent = parent or Workspace

	self:_configureLighting()
	self:_createBoard()
	self._cameraChanged = Workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(function()
		self:_configureCamera()
	end)
	self:_configureCamera()
	return self
end

function WorldView:_configureLighting()
	local settings = {
		ClockTime = 14,
		Brightness = 2.25,
		Ambient = Color3.fromRGB(142, 116, 173),
		OutdoorAmbient = Color3.fromRGB(166, 135, 201),
		EnvironmentDiffuseScale = 0.35,
		EnvironmentSpecularScale = 0.65,
	}
	self._lighting = {}
	for key, value in pairs(settings) do
		self._lighting[key] = Lighting[key]
		Lighting[key] = value
	end

	local atmosphere = Instance.new("Atmosphere")
	self._atmosphere = atmosphere
	atmosphere.Name = "StarbakeAtmosphere"
	atmosphere.Parent = Lighting
	atmosphere.Color = Color3.fromRGB(211, 190, 255)
	atmosphere.Decay = Color3.fromRGB(106, 75, 154)
	atmosphere.Density = 0.16
	atmosphere.Glare = 0.12
	atmosphere.Haze = 0.8

	local bloom = Instance.new("BloomEffect")
	self._bloom = bloom
	bloom.Name = "StarbakeBloom"
	bloom.Parent = Lighting
	bloom.Intensity = 0.22
	bloom.Size = 20
	bloom.Threshold = 1.1
end

function WorldView:_createBoard()
	local width = self.Width * self.CellSize
	local depth = self.Height * self.CellSize
	local boardColor = colorFromRgb(Config.Colors.Board)
	local backdropColor = colorFromRgb(Config.Colors.Background)
	local gold = colorFromRgb(Config.Colors.Gold)
	local center = Vector3.new(0, BOARD_Y, 0)

	-- Soft shadow plate and raised frame make the grid read clearly against the backdrop.
	makePart(
		self.Model,
		"BoardShadow",
		Vector3.new(width + 4.5, 1.1, depth + 4.5),
		CFrame.new(center + Vector3.new(0, -1.05, 0)),
		Color3.fromRGB(27, 14, 47),
		Enum.Material.SmoothPlastic
	)
	makePart(
		self.Model,
		"BoardBacking",
		Vector3.new(width + 2.4, 1.4, depth + 2.4),
		CFrame.new(center + Vector3.new(0, -0.2, 0)),
		boardColor,
		Enum.Material.SmoothPlastic
	)

	-- Four metallic rails add a candy-box edge without blocking the playable cells.
	local railY = 0.66
	local railThickness = 0.58
	makePart(
		self.Model,
		"FrameNorth",
		Vector3.new(width + 2, 0.72, railThickness),
		CFrame.new(0, railY, -(depth + railThickness) / 2),
		gold,
		Enum.Material.Metal
	)
	makePart(
		self.Model,
		"FrameSouth",
		Vector3.new(width + 2, 0.72, railThickness),
		CFrame.new(0, railY, (depth + railThickness) / 2),
		gold,
		Enum.Material.Metal
	)
	makePart(
		self.Model,
		"FrameWest",
		Vector3.new(railThickness, 0.72, depth),
		CFrame.new(-(width + railThickness) / 2, railY, 0),
		gold,
		Enum.Material.Metal
	)
	makePart(
		self.Model,
		"FrameEast",
		Vector3.new(railThickness, 0.72, depth),
		CFrame.new((width + railThickness) / 2, railY, 0),
		gold,
		Enum.Material.Metal
	)

	local tileSize = self.CellSize - self.CellGap
	for row = 1, self.Height do
		for column = 1, self.Width do
			local position = self:GetCellPosition(row, column)
			local color = if (row + column) % 2 == 0 then Color3.fromRGB(128, 91, 169) else Color3.fromRGB(111, 76, 154)
			local insetColor = if (row + column) % 2 == 0
				then Color3.fromRGB(221, 164, 242)
				else Color3.fromRGB(188, 139, 226)
			makePart(
				self.Model,
				"CellInset_" .. row .. "_" .. column,
				Vector3.new(tileSize + 0.12, 0.14, tileSize + 0.12),
				CFrame.new(position + Vector3.new(0, 0.52, 0)),
				insetColor,
				Enum.Material.SmoothPlastic
			)
			local tile = makePart(
				self.Model,
				"Cell_" .. row .. "_" .. column,
				self._tileSize,
				CFrame.new(position + Vector3.new(0, 0.48, 0)),
				color,
				Enum.Material.SmoothPlastic
			)
			tile:SetAttribute("Row", row)
			tile:SetAttribute("Column", column)
			tile:SetAttribute("BaseColor", color)
			self.CellParts[cellKey(row, column)] = tile
		end
	end

	-- Decorative star lights around the board are subtle and stay outside the grid.
	local accents = {
		Vector3.new(-width / 2 - 3, 1.2, -depth / 2 - 2),
		Vector3.new(width / 2 + 3, 1.2, -depth / 2 - 2),
		Vector3.new(-width / 2 - 3, 1.2, depth / 2 + 2),
		Vector3.new(width / 2 + 3, 1.2, depth / 2 + 2),
	}
	for index, position in ipairs(accents) do
		local orb = makePart(
			self.Model,
			"CornerSparkle" .. index,
			Vector3.new(1.15, 1.15, 1.15),
			CFrame.new(position),
			gold,
			Enum.Material.Neon,
			Enum.PartType.Ball
		)
		local light = Instance.new("PointLight")
		light.Color = gold
		light.Brightness = 0.7
		light.Range = 9
		light.Parent = orb
	end

	-- The background plane is large enough to fill the camera and gives the board a clean color field.
	makePart(
		self.Model,
		"Backdrop",
		Vector3.new(2048, 1, 2048),
		CFrame.new(0, -2.15, 0),
		backdropColor,
		Enum.Material.SmoothPlastic
	)
end

function WorldView:_releaseCamera()
	if self._viewportChanged then
		self._viewportChanged:Disconnect()
		self._viewportChanged = nil
	end
	local camera, state = self._camera, self._cameraState
	self._camera, self._cameraState = nil, nil
	if camera and state then
		camera.FieldOfViewMode = state.FieldOfViewMode
		camera.FieldOfView = state.FieldOfView
		camera.CFrame = state.CFrame
		camera.Focus = state.Focus
		camera.CameraType = state.CameraType
	end
end

function WorldView:_fitCamera()
	local camera = self._camera
	if not camera then
		return
	end
	local size = camera.ViewportSize
	if size.X <= 1 or size.Y <= 1 then
		return
	end

	-- Reserve the objective panel and booster dock, including the GUI insets.
	local inset, bottomInset = GuiService:GetGuiInset()
	local top = math.min(190 + inset.Y, size.Y * 0.42)
	local bottom = math.min(94 + bottomInset.Y, size.Y * 0.26)
	local focal = size.Y / (2 * math.tan(math.rad(camera.FieldOfView / 2)))
	local back = Vector3.new(0, Config.Camera.Height, Config.Camera.OffsetZ).Unit
	local up = Vector3.new(0, back.Z, -back.Y)
	local halfWidth = self.Width * self.CellSize / 2 + 2.4
	local halfDepth = self.Height * self.CellSize / 2 + 2.4
	-- Bound the frame and raised pieces in camera space. Fit even the nearest edge.
	local extent = halfDepth * back.Z + 2.5 * back.Y
	local halfHeight = halfDepth * back.Y + 2.5 * back.Z
	local scale = math.max(2 * halfWidth / (size.X * 0.94), 2 * halfHeight / (size.Y - top - bottom))
	local distance = extent + focal * scale
	local target = Vector3.new(0, BOARD_Y + 1.5, 0) + up * ((top - bottom) * scale / 2)
	camera.CFrame = CFrame.lookAt(target + back * distance, target, up)
	camera.Focus = CFrame.new(target)
end

function WorldView:_configureCamera()
	self:_releaseCamera()
	local camera = Workspace.CurrentCamera
	if not camera or self.Destroyed then
		return
	end
	self._camera = camera
	self._cameraState = {
		CameraType = camera.CameraType,
		CFrame = camera.CFrame,
		Focus = camera.Focus,
		FieldOfView = camera.FieldOfView,
		FieldOfViewMode = camera.FieldOfViewMode,
	}
	camera.CameraType = Enum.CameraType.Scriptable
	camera.FieldOfViewMode = Enum.FieldOfViewMode.Vertical
	camera.FieldOfView = Config.Camera.FieldOfView
	self._viewportChanged = camera:GetPropertyChangedSignal("ViewportSize"):Connect(function()
		self:_fitCamera()
	end)
	self:_fitCamera()
end

-- Convert a screen position (InputObject.Position / Vector2) to the nearest
-- board cell. Returns column, row, or nil when the ray misses the board, which
-- matches the coordinate order used by Input cell records.
function WorldView:ScreenToCell(screenPosition, height)
	if self.Destroyed or (typeof(screenPosition) ~= "Vector2" and typeof(screenPosition) ~= "Vector3") then
		return nil
	end
	local camera = Workspace.CurrentCamera
	if camera == nil then
		return nil
	end
	local ray = camera:ScreenPointToRay(screenPosition.X, screenPosition.Y)
	local planeY = BOARD_Y + (height or 1.5)
	if math.abs(ray.Direction.Y) < 1e-5 then
		return nil
	end
	local distance = (planeY - ray.Origin.Y) / ray.Direction.Y
	if not (distance > 0 and distance < math.huge) then
		return nil
	end
	local point = ray.Origin + ray.Direction * distance
	local first = self:GetCellPosition(1, 1)
	local column = math.floor((point.X - first.X) / self.CellSize + 0.5) + 1
	local row = math.floor((point.Z - first.Z) / self.CellSize + 0.5) + 1
	if row < 1 or row > self.Height or column < 1 or column > self.Width then
		return nil
	end
	return column, row
end

-- Alias for callers that phrase picking as a getter.
function WorldView:GetCellFromScreen(screenPosition, height)
	return self:ScreenToCell(screenPosition, height)
end

function WorldView:GetCellPosition(row, column)
	local x = (column - (self.Width + 1) / 2) * self.CellSize
	local z = (row - (self.Height + 1) / 2) * self.CellSize
	return Vector3.new(x, BOARD_Y, z)
end

function WorldView:GetCellCFrame(row, column)
	return CFrame.new(self:GetCellPosition(row, column) + Vector3.new(0, 0.69, 0))
end

function WorldView:GetCellPart(row, column)
	return self.CellParts[cellKey(row, column)]
end

function WorldView:SetSelected(row, column)
	if self.Destroyed then
		return
	end
	if self.SelectedCell then
		local previous = self:GetCellPart(self.SelectedCell.Row, self.SelectedCell.Column)
		if previous and previous.Parent then
			local active = self._tweens[previous]
			if active then
				active:Cancel()
			end
			self._tweens[previous] = tween(
				previous,
				0.12,
				{ Size = self._tileSize, Color = previous:GetAttribute("BaseColor") or previous.Color }
			)
		end
	end
	self.SelectedCell = nil
	if row == nil or column == nil then
		return
	end
	local tile = self:GetCellPart(row, column)
	if not tile then
		return
	end
	if not tile:GetAttribute("BaseColor") then
		tile:SetAttribute("BaseColor", tile.Color)
	end
	self.SelectedCell = { Row = row, Column = column }
	local active = self._tweens[tile]
	if active then
		active:Cancel()
	end
	self._tweens[tile] = tween(tile, 0.12, { Size = self._tileSize, Color = Color3.fromRGB(255, 220, 111) })
end

function WorldView:PulseCell(row, column, color)
	if self.Destroyed then
		return
	end
	local tile = self:GetCellPart(row, column)
	if not tile then
		return
	end
	local base = tile:GetAttribute("BaseColor") or tile.Color
	local flash = color or colorFromRgb(Config.Colors.Candy)
	local active = self._tweens[tile]
	if active then
		active:Cancel()
	end
	local pulse = tween(tile, 0.08, { Color = flash, Size = self._tileSize * 1.08 })
	self._tweens[tile] = pulse
	task.delay(0.1, function()
		if self._tweens[tile] ~= pulse or not tile.Parent then
			return
		end
		local selected = self.SelectedCell
		if selected and selected.Row == row and selected.Column == column then
			base = Color3.fromRGB(255, 220, 111)
		end
		self._tweens[tile] = tween(tile, 0.16, { Color = base, Size = self._tileSize })
	end)
end

function WorldView:PlayClearEffect(row, column, color)
	if self.Destroyed then
		return
	end
	local position = self:GetCellPosition(row, column) + Vector3.new(0, 1.25, 0)
	local sparkle = makePart(
		self.Model,
		"ClearSparkle",
		Vector3.new(0.45, 0.45, 0.45),
		CFrame.new(position),
		color or colorFromRgb(Config.Colors.Gold),
		Enum.Material.Neon,
		Enum.PartType.Ball
	)
	local light = Instance.new("PointLight")
	light.Color = sparkle.Color
	light.Brightness = 2
	light.Range = 10
	light.Parent = sparkle
	self._effects[sparkle] =
		tween(sparkle, 0.28, { Size = Vector3.new(2.7, 2.7, 2.7), Transparency = 1 }, Enum.EasingStyle.Back)
	task.delay(0.34, function()
		self._effects[sparkle] = nil
		if sparkle.Parent then
			sparkle:Destroy()
		end
	end)
end

-- Restore the static board presentation after a restart or level transition.
function WorldView:Reset()
	if self.Destroyed then
		return
	end
	self.SelectedCell = nil
	for sparkle, animation in pairs(self._effects) do
		animation:Cancel()
		sparkle:Destroy()
	end
	table.clear(self._effects)
	for _, tile in pairs(self.CellParts) do
		if tile.Parent then
			local active = self._tweens[tile]
			if active then
				active:Cancel()
			end
			tile.Size = self._tileSize
			tile.Color = tile:GetAttribute("BaseColor") or tile.Color
		end
	end
	table.clear(self._tweens)
end

function WorldView:Destroy()
	if self.Destroyed then
		return
	end
	self:Reset()
	self.Destroyed = true
	self._cameraChanged:Disconnect()
	self:_releaseCamera()
	self._atmosphere:Destroy()
	self._bloom:Destroy()
	for key, value in pairs(self._lighting) do
		Lighting[key] = value
	end
	self.Model:Destroy()
	table.clear(self.CellParts)
end

function WorldView:destroy()
	self:Destroy()
end

return WorldView
