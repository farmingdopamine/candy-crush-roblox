-- 3D presentation for the match-3 board. Gameplay state stays in shared modules;
-- this module owns only the board's Roblox instances and presentation effects.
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
	self.SelectedCell = nil
	self.Destroyed = false
	self._cameraState = nil
	self._tweens = {}

	local old = workspace:FindFirstChild("CandyCrushWorld")
	if old then
		old:Destroy()
	end
	self.Model = Instance.new("Model")
	self.Model.Name = "CandyCrushWorld"
	self.Model.Parent = parent or workspace

	self:_configureLighting()
	self:_createBoard()
	self:_configureCamera()
	return self
end

function WorldView:_configureLighting()
	Lighting.ClockTime = 14
	Lighting.Brightness = 2.25
	Lighting.Ambient = Color3.fromRGB(142, 116, 173)
	Lighting.OutdoorAmbient = Color3.fromRGB(166, 135, 201)
	Lighting.EnvironmentDiffuseScale = 0.35
	Lighting.EnvironmentSpecularScale = 0.65

	local atmosphere = Lighting:FindFirstChild("CandyCrushAtmosphere")
	if not atmosphere then
		atmosphere = Instance.new("Atmosphere")
		atmosphere.Name = "CandyCrushAtmosphere"
		atmosphere.Parent = Lighting
	end
	atmosphere.Color = Color3.fromRGB(211, 190, 255)
	atmosphere.Decay = Color3.fromRGB(106, 75, 154)
	atmosphere.Density = 0.16
	atmosphere.Glare = 0.12
	atmosphere.Haze = 0.8

	local bloom = Lighting:FindFirstChild("CandyCrushBloom")
	if not bloom then
		bloom = Instance.new("BloomEffect")
		bloom.Name = "CandyCrushBloom"
		bloom.Parent = Lighting
	end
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
				CFrame.new(position + Vector3.new(0, 0.31, 0)),
				insetColor,
				Enum.Material.SmoothPlastic
			)
			local tile = makePart(
				self.Model,
				"Cell_" .. row .. "_" .. column,
				Vector3.new(tileSize, 0.42, tileSize),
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
		Vector3.new(width * 3, 1, depth * 3),
		CFrame.new(0, -2.15, 0),
		backdropColor,
		Enum.Material.SmoothPlastic
	)
end

function WorldView:_configureCamera()
	local camera = workspace.CurrentCamera
	if not camera then
		return
	end
	if self._cameraState == nil then
		self._cameraState = {
			CameraType = camera.CameraType,
			CFrame = camera.CFrame,
			Focus = camera.Focus,
			FieldOfView = camera.FieldOfView,
		}
	end
	local width = self.Width * self.CellSize
	local depth = self.Height * self.CellSize
	local height = Config.Camera.Height or 70
	local offsetZ = Config.Camera.OffsetZ or 34
	local target = Vector3.new(0, 0, 0)
	camera.CameraType = Enum.CameraType.Scriptable
	camera.FieldOfView = Config.Camera.FieldOfView or 55
	-- Keep the configured elevated view while stepping back as needed for larger boards.
	local distance = math.max(offsetZ, math.max(width, depth) * 1.15)
	camera.CFrame = CFrame.lookAt(Vector3.new(0, height, distance), target)
	camera.Focus = CFrame.new(target)
end

-- Convert a screen position (InputObject.Position / Vector2) to the nearest
-- board cell. Returns column, row, or nil when the ray misses the board, which
-- matches the coordinate order used by Input cell records.
function WorldView:ScreenToCell(screenPosition, height)
	if self.Destroyed or typeof(screenPosition) ~= "Vector2" then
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
	if distance <= 0 then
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
	return CFrame.new(self:GetCellPosition(row, column) + Vector3.new(0, 0.72, 0))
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
			self._tweens[previous] =
				tween(previous, 0.12, { Color = previous:GetAttribute("BaseColor") or previous.Color })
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
	self._tweens[tile] = tween(tile, 0.12, { Color = Color3.fromRGB(255, 220, 111) })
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
	self._tweens[tile] = tween(tile, 0.08, { Color = flash, Size = tile.Size * 1.08 })
	task.delay(0.1, function()
		if tile.Parent then
			self._tweens[tile] = tween(
				tile,
				0.16,
				{ Color = base, Size = Vector3.new(self.CellSize - self.CellGap, 0.42, self.CellSize - self.CellGap) }
			)
		end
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
	tween(sparkle, 0.28, { Size = Vector3.new(2.7, 2.7, 2.7), Transparency = 1 }, Enum.EasingStyle.Back)
	task.delay(0.34, function()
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
	self:SetSelected(nil, nil)
	for _, tile in pairs(self.CellParts) do
		if tile.Parent then
			local active = self._tweens[tile]
			if active then
				active:Cancel()
			end
			tile.Size = Vector3.new(self.CellSize - self.CellGap, 0.42, self.CellSize - self.CellGap)
			tile.Color = tile:GetAttribute("BaseColor") or tile.Color
		end
	end
end

function WorldView:Destroy()
	if self.Destroyed then
		return
	end
	self.Destroyed = true
	self.SelectedCell = nil
	for _, active in pairs(self._tweens) do
		active:Cancel()
	end
	table.clear(self._tweens)
	if self.Model then
		self.Model:Destroy()
	end
	local camera = Workspace.CurrentCamera
	if camera and self._cameraState then
		camera.CameraType = self._cameraState.CameraType
		camera.CFrame = self._cameraState.CFrame
		camera.Focus = self._cameraState.Focus
		camera.FieldOfView = self._cameraState.FieldOfView
	end
end

function WorldView:destroy()
	self:Destroy()
end

return WorldView
