--!nonstrict
-- Renders Starbake pieces, cell layers, particles, and pooled effects from
-- simulation state. Piece names, shapes, and rules are described in
-- docs/content.md. Every kind has its own silhouette, so the board reads
-- without color.
--
--   local view = EntityView.new(worldView, LevelData.CandyTypes)
--   view:update(state, nil, result.steps)  -- state from Simulation:getState()
--   view:IsAnimating()                     -- gate input while pieces are moving
--   view:PlayEffect("Row", { y = 3 })      -- optional extra effects
--
-- `steps` is the list returned by Simulation:swap or :useBooster. With it, each
-- swap, clear, and fall of a cascade plays in order. Without it, the view moves
-- straight to `state`. Neither argument is mutated.
--
-- Animation runs on RenderStepped. Pass `{ Manual = true }` as the third
-- argument to `new` to drive it with view:Step(dt) instead.
--
-- `state.board` is `rows[y][x]`, row 1 at the top. A cell is an id or key such
-- as 1 or "moon", false for a hole, or a table with any of: kind, special, id
-- (identity, which motion follows), void, jelly (dust), blocker (crate layers),
-- locked. Without ids, motion is inferred by comparing boards.
-- `state.selected` ({x, y}) and `state.hint` (from getHint) are optional.
--
-- x grows right and rows grow toward +Z, matching WorldView.

local RunService = game:GetService("RunService")

local EntityView = {}
EntityView.__index = EntityView

local DEFAULT_CELL_SIZE = 5.2
local DEFAULT_BOARD_SIZE = 8
local TILE_TOP = 0.69 -- top face of WorldView tiles above its board origin
local SWAP_TIME = 0.16
local POP_TIME = 0.16
local FALL_DELAY = 0.1
local FALL_GRAVITY = 62 -- rows per second squared
local LAND_TIME = 0.14
local GROW_TIME = 0.2
local MAX_DT = 0.1
local MAX_PARTICLES = 180
local PARTICLE_GRAVITY = 9 -- cells per second squared
local PIECE_HEIGHT = 0.34 -- cells above the tile
local PARKED = CFrame.new(0, 10000, 0)

type Cell = {
	void: boolean,
	kind: string?,
	special: string?,
	id: any,
	dust: number,
	crate: number,
	locked: boolean,
}
type PartSpec = {
	shape: string,
	size: Vector3,
	offset: CFrame,
	color: Color3,
	material: Enum.Material?,
	transparency: number?,
}
type Rig = { name: string, specs: { PartSpec }, parts: { Part }, scale: number }
type Piece = {
	kind: string,
	special: string?,
	id: any,
	x: number,
	y: number,
	col: number,
	row: number,
	fromCol: number,
	fromRow: number,
	time: number,
	delay: number,
	duration: number,
	falling: boolean,
	land: number,
	grow: number,
	pop: number?,
	pulseRadius: number?,
	nudge: number,
	nudgeX: number,
	nudgeY: number,
	dirty: boolean,
	body: Rig,
	overlay: Rig?,
}

local function rgb(r: number, g: number, b: number): Color3
	return Color3.fromRGB(r, g, b)
end

local WHITE = rgb(255, 255, 255)

local ACCENT = rgb(255, 196, 87)
local HOLE_COLOR = rgb(35, 20, 55)
local TILE_COLOR = rgb(105, 68, 145)
local DUST_COLOR = rgb(236, 226, 255)

-- Index is the LevelData candy id. Colors are replaced by the passed types.
local KIND_ORDER = { "moon", "comet", "nova", "ring", "planet", "meteor" }
local DEFAULT_COLORS: { [string]: Color3 } = {
	moon = rgb(126, 226, 200),
	comet = rgb(224, 142, 62),
	nova = rgb(226, 62, 98),
	ring = rgb(245, 232, 206),
	planet = rgb(122, 84, 206),
	meteor = rgb(72, 104, 178),
	eclipse = rgb(255, 206, 110),
	parcel = rgb(214, 160, 104),
	crate = rgb(150, 100, 62),
}

local function spec(
	shape: string,
	size: Vector3,
	offset: CFrame,
	color: Color3,
	material: Enum.Material?,
	transparency: number?
): PartSpec
	return {
		shape = shape,
		size = size,
		offset = offset,
		color = color,
		material = material,
		transparency = transparency,
	}
end

-- All rig measurements are fractions of a cell. -Z is up on screen.
local function buildRigSpecs(colors: { [string]: Color3 }, accents: { [string]: Color3 }): { [string]: { PartSpec } }
	local rigs: { [string]: { PartSpec } } = {}
	local neon = Enum.Material.Neon

	local function yaw(angle: number): CFrame
		return CFrame.Angles(0, angle, 0)
	end
	local function glint(x: number, y: number, z: number): PartSpec
		return spec("Oval", Vector3.new(0.13, 0.06, 0.09), CFrame.new(x, y, z), WHITE, neon, 0.15)
	end

	-- Moon Mint: beads along an arc, thick in the middle, opening to the right.
	local moon = {}
	for index = -4, 4 do
		local width = 0.3 - math.abs(index) * 0.048
		local offset = yaw(index * 0.5) * CFrame.new(-0.27, 0, 0) + Vector3.new(0.06, 0, 0)
		table.insert(moon, spec("Oval", Vector3.new(width, 0.24, 0.27), offset, colors.moon))
	end
	table.insert(moon, spec("Oval", Vector3.new(0.09, 0.05, 0.24), CFrame.new(-0.23, 0.11, 0), accents.moon))
	rigs.moon = moon

	-- Comet Toffee: a round head low on the left, tapering up to the right.
	local comet = {}
	for index = 0, 4 do
		local size = 0.48 - index * 0.085
		table.insert(
			comet,
			spec(
				"Oval",
				Vector3.new(size, size * 0.7, size),
				CFrame.new(-0.13 + index * 0.105, 0, 0.13 - index * 0.105),
				colors.comet:Lerp(accents.comet, index / 5)
			)
		)
	end
	table.insert(comet, glint(-0.2, 0.15, 0.08))
	rigs.comet = comet

	-- Nova Berry: five-pointed star with a bright core.
	local nova = { spec("Oval", Vector3.new(0.36, 0.32, 0.36), CFrame.new(), accents.nova) }
	for index = 0, 4 do
		local turn = yaw(index * math.pi * 2 / 5)
		table.insert(nova, spec("Oval", Vector3.new(0.27, 0.24, 0.52), turn * CFrame.new(0, 0, -0.16), colors.nova))
		table.insert(nova, spec("Oval", Vector3.new(0.13, 0.16, 0.34), turn * CFrame.new(0, 0, -0.27), colors.nova))
	end
	rigs.nova = nova

	-- Ring Nougat: a torus with an open middle and a few nut flecks.
	local ring = {}
	for index = 0, 9 do
		local turn = yaw(index * math.pi / 5)
		table.insert(ring, spec("Oval", Vector3.new(0.3, 0.24, 0.22), turn * CFrame.new(0, 0, -0.25), colors.ring))
		if index % 3 == 0 then
			table.insert(
				ring,
				spec("Oval", Vector3.new(0.09, 0.06, 0.06), turn * CFrame.new(0, 0.12, -0.25), accents.ring)
			)
		end
	end
	rigs.ring = ring

	-- Planet Plum: thin slices poke just out of the sphere to form its bands.
	rigs.planet = {
		spec("Oval", Vector3.new(0.68, 0.6, 0.68), CFrame.new(), colors.planet),
		spec("Oval", Vector3.new(0.72, 0.64, 0.12), yaw(0.35), accents.planet),
		spec("Oval", Vector3.new(0.63, 0.56, 0.07), yaw(0.35) * CFrame.new(0, 0, -0.19), accents.planet),
		spec("Oval", Vector3.new(0.63, 0.56, 0.07), yaw(0.35) * CFrame.new(0, 0, 0.19), accents.planet),
	}

	-- Meteor Cocoa: three crossed blocks make a hexagon, dented with craters.
	local meteor = {}
	for index = 0, 2 do
		table.insert(
			meteor,
			spec(
				"Block",
				Vector3.new(0.38, 0.26 + index * 0.02, 0.66),
				yaw(index * math.pi / 3),
				colors.meteor:Lerp(WHITE, index * 0.04),
				Enum.Material.Slate
			)
		)
	end
	for _, crater in { Vector3.new(-0.13, 0.16, -0.09), Vector3.new(0.13, 0.16, 0.03), Vector3.new(-0.04, 0.16, 0.18) } do
		table.insert(meteor, spec("Oval", Vector3.new(0.14, 0.05, 0.14), CFrame.new(crater), accents.meteor))
	end
	rigs.meteor = meteor

	-- Eclipse: a dark disc in front of a spinning corona.
	local eclipse = {
		spec("Oval", Vector3.new(0.7, 0.16, 0.7), CFrame.new(0, -0.04, 0), colors.eclipse, neon),
		spec("Oval", Vector3.new(0.56, 0.36, 0.56), CFrame.new(0, 0.05, 0), rgb(28, 18, 48)),
	}
	for index = 0, 7 do
		local length = if index % 2 == 0 then 0.2 else 0.12
		table.insert(
			eclipse,
			spec(
				"Oval",
				Vector3.new(0.09, 0.08, length),
				yaw(index * math.pi / 4) * CFrame.new(0, 0, -0.34 - length / 4),
				colors.eclipse,
				neon
			)
		)
	end
	rigs.eclipse = eclipse

	rigs.parcel = {
		spec("Block", Vector3.new(0.64, 0.36, 0.56), CFrame.new(), colors.parcel),
		spec("Block", Vector3.new(0.12, 0.38, 0.58), CFrame.new(), accents.parcel),
		spec("Block", Vector3.new(0.66, 0.38, 0.12), CFrame.new(), accents.parcel),
		spec("Oval", Vector3.new(0.24, 0.12, 0.13), CFrame.new(-0.1, 0.22, 0) * yaw(0.5), accents.parcel),
		spec("Oval", Vector3.new(0.24, 0.12, 0.13), CFrame.new(0.1, 0.22, 0) * yaw(-0.5), accents.parcel),
	}

	local wood = Enum.Material.WoodPlanks
	rigs.crate = {
		spec("Block", Vector3.new(0.84, 0.44, 0.84), CFrame.new(), colors.crate, wood),
		spec("Block", Vector3.new(0.9, 0.5, 0.12), CFrame.new(0, 0, -0.38), accents.crate, wood),
		spec("Block", Vector3.new(0.9, 0.5, 0.12), CFrame.new(0, 0, 0.38), accents.crate, wood),
		spec("Block", Vector3.new(0.12, 0.48, 0.9), yaw(math.pi / 4), accents.crate, wood),
	}

	-- Overlays sit on top of a piece and show what it will do. `reinforced` is
	-- the second layer of a crate.
	local metal = Enum.Material.Metal
	rigs.reinforced = {
		spec("Block", Vector3.new(0.94, 0.54, 0.1), CFrame.new(0, 0.01, -0.16), rgb(176, 184, 204), metal),
		spec("Block", Vector3.new(0.94, 0.54, 0.1), CFrame.new(0, 0.01, 0.16), rgb(176, 184, 204), metal),
	}
	rigs.beamRow = { spec("Block", Vector3.new(0.5, 0.05, 0.07), CFrame.new(0, 0.34, 0), WHITE, neon, 0.1) }
	for _, side in { -1, 1 } do
		for _, tilt in { -1, 1 } do
			table.insert(
				rigs.beamRow,
				spec(
					"Block",
					Vector3.new(0.2, 0.07, 0.07),
					CFrame.new(side * 0.38, 0.28, tilt * 0.065) * yaw(side * tilt * 0.75),
					WHITE,
					neon
				)
			)
		end
	end
	rigs.beamColumn = {}
	for _, item in rigs.beamRow do
		table.insert(
			rigs.beamColumn,
			spec(item.shape, item.size, yaw(math.pi / 2) * item.offset, item.color, item.material, item.transparency)
		)
	end
	-- Pulse clears a diamond, so its marker is a diamond outline.
	rigs.pulse = {}
	for index = 0, 3 do
		table.insert(
			rigs.pulse,
			spec(
				"Block",
				Vector3.new(0.62, 0.08, 0.07),
				yaw(math.pi / 4 + index * math.pi / 2) * CFrame.new(0, 0.24, -0.31),
				WHITE,
				neon,
				0.1
			)
		)
	end
	return rigs
end

local function field(source: any, ...: string): any
	if type(source) ~= "table" then
		return nil
	end
	for index = 1, select("#", ...) do
		local value = source[(select(index, ...))]
		if value ~= nil then
			return value
		end
	end
	return nil
end

local function toColor(value: any, fallback: Color3): Color3
	if typeof(value) == "Color3" then
		return value
	elseif type(value) == "table" and value[1] and value[2] and value[3] then
		return rgb(value[1], value[2], value[3])
	end
	return fallback
end

local function toCell(value: any): (number?, number?)
	if type(value) ~= "table" then
		return nil, nil
	end
	return tonumber(field(value, "x", "X", "column", "col") or value[1]),
		tonumber(field(value, "y", "Y", "row") or value[2])
end

local function layerCount(value: any): number
	return if type(value) == "number" then math.max(0, value) elseif value then 1 else 0
end

local function newPart(parent: Instance, name: string, shape: string, color: Color3): Part
	local part = Instance.new("Part")
	part.Name = name
	part.Anchored = true
	part.CanCollide = false
	part.CanTouch = false
	part.CanQuery = false
	part.CastShadow = false
	part.Material = Enum.Material.SmoothPlastic
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
	part.Color = color
	if shape == "Oval" then
		-- Ball parts cannot be stretched, but a sphere mesh follows Part.Size.
		local mesh = Instance.new("SpecialMesh")
		mesh.MeshType = Enum.MeshType.Sphere
		mesh.Parent = part
	end
	part.CFrame = PARKED
	part.Parent = parent
	return part
end

-- `world` is a WorldView, or any Instance to parent under.
function EntityView.new(world: any?, candyTypes: any?, options: any?): any
	local settings = options or {}
	local worldView = if type(world) == "table" then world else nil
	local folder = Instance.new("Folder")
	folder.Name = "EntityView"
	folder.Parent = if worldView then worldView.Model else (world or workspace)

	local colors = table.clone(DEFAULT_COLORS)
	local accents = {}
	for key, color in colors do
		accents[key] = color:Lerp(WHITE, 0.45)
	end
	accents.parcel = rgb(255, 92, 160)
	local kindsById = table.clone(KIND_ORDER)
	for id, candy in candyTypes or {} do
		local key = candy.key or KIND_ORDER[candy.id or id]
		if key and colors[key] then
			kindsById[candy.id or id] = key
			colors[key] = toColor(candy.color, colors[key])
			accents[key] = toColor(candy.accent, accents[key])
		end
	end

	local self = setmetatable({
		folder = folder,
		origin = settings.Origin or CFrame.new(0, if worldView then TILE_TOP else 0, 0),
		cellSize = settings.CellSize or (worldView and worldView.CellSize) or DEFAULT_CELL_SIZE,
		-- WorldView already draws plain tiles; holes and layers are drawn here.
		drawTiles = worldView == nil,
		colors = colors,
		kindsById = kindsById,
		rigSpecs = buildRigSpecs(colors, accents),
		defaultWidth = (worldView and worldView.Width) or DEFAULT_BOARD_SIZE,
		defaultHeight = (worldView and worldView.Height) or DEFAULT_BOARD_SIZE,
		width = 0,
		height = 0,
		clock = 0,
		cells = {},
		grid = {},
		popping = {},
		rigPool = {},
		particles = {},
		particlePool = {},
		flashes = {},
		flashPool = {},
		random = Random.new(),
		queue = {},
		frame = {},
		finalFrame = nil,
		replaying = false,
		rendered = false,
		destroyed = false,
		connection = nil,
	}, EntityView)
	if not settings.Manual then
		self.connection = RunService.RenderStepped:Connect(function(dt)
			self:Step(dt)
		end)
	end
	return self
end

-- Coordinates ---------------------------------------------------------------

function EntityView:_local(col: number, row: number, height: number): Vector3
	local size = self.cellSize
	return Vector3.new((col - (self.width + 1) / 2) * size, height * size, (row - (self.height + 1) / 2) * size)
end

function EntityView:CellToWorld(x: number, y: number): Vector3
	return self.origin:PointToWorldSpace(self:_local(x, y, PIECE_HEIGHT))
end

-- Returns nil outside the board and over holes.
function EntityView:WorldToCell(position: Vector3): (number?, number?)
	local point = self.origin:PointToObjectSpace(position)
	local x = math.floor(point.X / self.cellSize + (self.width + 1) / 2 + 0.5)
	local y = math.floor(point.Z / self.cellSize + (self.height + 1) / 2 + 0.5)
	if x < 1 or y < 1 or x > self.width or y > self.height or self.cells[self:_index(x, y)].void then
		return nil, nil
	end
	return x, y
end

function EntityView:_index(x: number, y: number): number
	return (y - 1) * self.width + x
end

-- Rigs ----------------------------------------------------------------------

function EntityView:_acquireRig(name: string): Rig
	local pool = self.rigPool[name]
	if pool and #pool > 0 then
		return table.remove(pool) :: Rig
	end
	local parts = {}
	for index, item in self.rigSpecs[name] do
		local part = newPart(self.folder, name, item.shape, item.color)
		part.Material = item.material or Enum.Material.SmoothPlastic
		part.Transparency = item.transparency or 0
		parts[index] = part
	end
	return { name = name, specs = self.rigSpecs[name], parts = parts, scale = -1 }
end

function EntityView:_releaseRig(rig: Rig)
	for _, part in rig.parts do
		part.CFrame = PARKED
	end
	local pool = self.rigPool[rig.name]
	if not pool then
		pool = {}
		self.rigPool[rig.name] = pool
	end
	table.insert(pool, rig)
end

function EntityView:_placeRig(rig: Rig, pivot: CFrame, scale: number)
	if scale <= 0.01 then
		for _, part in rig.parts do
			part.CFrame = PARKED
		end
		return
	end
	local unit = self.cellSize * scale
	local resize = rig.scale ~= scale
	rig.scale = scale
	for index, item in rig.specs do
		local part = rig.parts[index]
		if resize then
			part.Size = item.size * unit
		end
		part.CFrame = pivot * (item.offset.Rotation + item.offset.Position * unit)
	end
end

-- State parsing -------------------------------------------------------------

local function kindName(self: any, value: any): string?
	if type(value) == "number" then
		return self.kindsById[value]
	end
	local key = string.lower(tostring(value))
	return if DEFAULT_COLORS[key] then key else nil
end

-- Simulation names first, then the LevelData names.
local OVERLAYS: { [string]: string } = {
	stripedRow = "beamRow",
	stripedColumn = "beamColumn",
	wrapped = "pulse",
	pulse = "pulse",
	beam = "beamRow",
}

-- Returns the kind and overlay for a piece.
local function parseCandy(self: any, kind: any, special: any, axis: any): (string?, string?)
	if special == "colorBomb" or special == "eclipse" then
		return "eclipse", nil
	end
	local name = if kind ~= nil then kindName(self, kind) else nil
	local overlay = if name and special then OVERLAYS[special] else nil
	if special == "beam" and (axis == "column" or axis == "vertical") then
		overlay = "beamColumn"
	end
	return name, overlay
end

local function parseCell(self: any, source: any): Cell
	local cell: Cell = {
		void = source == false or source == "#" or field(source, "void") == true or field(source, "playable") == false,
		kind = nil,
		special = nil,
		id = nil,
		dust = layerCount(field(source, "jelly", "dust")),
		crate = layerCount(field(source, "blocker", "crate", "frosting")),
		locked = layerCount(field(source, "locked", "lock")) > 0,
	}
	if cell.void or cell.crate > 0 then
		return cell
	elseif type(source) == "table" then
		cell.id = source.id
		cell.kind, cell.special = parseCandy(
			self,
			if source.parcel then "parcel" else field(source, "kind", "candy", "color"),
			source.special,
			source.axis
		)
	elseif source then
		cell.kind = kindName(self, source)
	end
	return cell
end

-- Board cells ---------------------------------------------------------------

function EntityView:_resize(width: number, height: number)
	self:Reset()
	for _, cell in self.cells do
		for _, key in { "tile", "hole", "dust", "net" } do
			if cell[key] then
				cell[key]:Destroy()
			end
		end
	end
	self.cells = {}
	self.width = width
	self.height = height
	for y = 1, height do
		for x = 1, width do
			self.cells[self:_index(x, y)] = { void = false, look = "", dustLayers = 0 }
		end
	end
end

function EntityView:_placeSlab(
	cell: any,
	key: string,
	x: number,
	y: number,
	size: Vector3,
	level: number,
	visible: boolean
)
	local part = cell[key]
	if not visible then
		if part then
			part.CFrame = PARKED
		end
		return nil
	end
	if not part then
		part = newPart(self.folder, key, "Block", WHITE)
		cell[key] = part
	end
	part.Size = size * self.cellSize
	part.CFrame = self.origin * CFrame.new(self:_local(x, y, level))
	return part
end

function EntityView:_renderCell(x: number, y: number, source: Cell)
	local void, dust, locked = source.void, source.dust, source.locked
	local cell = self.cells[self:_index(x, y)]
	-- Cells rarely change, so skip all property writes unless something did.
	local look = `{void}|{dust}|{locked}`
	if cell.look == look then
		return
	end
	if self.rendered and cell.dustLayers > dust then
		self:_burst(x, y, DUST_COLOR, 5)
	end
	cell.look = look
	cell.void = void
	cell.dustLayers = dust

	local tile = self:_placeSlab(cell, "tile", x, y, Vector3.new(0.96, 0.08, 0.96), -0.04, self.drawTiles and not void)
	if tile then
		tile.Color = TILE_COLOR:Lerp(WHITE, if (x + y) % 2 == 0 then 0.08 else 0)
	end
	local hole = self:_placeSlab(cell, "hole", x, y, Vector3.new(1, 0.04, 1), 0.01, void and not self.drawTiles)
	if hole then
		hole.Color = HOLE_COLOR
	end
	local dustPart = self:_placeSlab(cell, "dust", x, y, Vector3.new(0.9, 0.04, 0.9), 0.02, dust > 0 and not void)
	if dustPart then
		dustPart.Color = DUST_COLOR
		dustPart.Material = Enum.Material.Sand
		dustPart.Transparency = if dust > 1 then 0.1 else 0.5
	end
	local net = self:_placeSlab(cell, "net", x, y, Vector3.new(0.92, 0.05, 0.92), 0.76, locked and not void)
	if net then
		net.Color = rgb(205, 178, 130)
		net.Material = Enum.Material.DiamondPlate
		net.Transparency = 0.42
	end
end

-- Pieces --------------------------------------------------------------------

function EntityView:_newPiece(kind: string, special: string?, id: any, x: number, y: number): Piece
	return {
		kind = kind,
		special = special,
		id = id,
		x = x,
		y = y,
		col = x,
		row = y,
		fromCol = x,
		fromRow = y,
		time = 0,
		delay = 0,
		duration = 0,
		falling = false,
		land = 0,
		grow = 0,
		pop = nil,
		nudge = 0,
		nudgeX = 0,
		nudgeY = 0,
		dirty = true,
		body = self:_acquireRig(kind),
		overlay = if special then self:_acquireRig(special) else nil,
	}
end

function EntityView:_releasePiece(piece: Piece)
	self:_releaseRig(piece.body)
	if piece.overlay then
		self:_releaseRig(piece.overlay)
		piece.overlay = nil
	end
end

function EntityView:_setSpecial(piece: Piece, special: string?)
	if piece.special == special then
		return
	end
	if piece.overlay then
		self:_releaseRig(piece.overlay)
	end
	piece.special = special
	piece.overlay = if special then self:_acquireRig(special) else nil
	piece.dirty = true
	if special then
		piece.grow = GROW_TIME
		self:_ring(piece.x, piece.y, 0.8, self.colors[piece.kind])
	elseif piece.kind == "crate" then
		self:_burst(piece.x, piece.y, self.colors.crate, 6)
	end
end

function EntityView:_move(piece: Piece, x: number, y: number, delay: number)
	piece.falling = x == piece.x and y > piece.row
	piece.x = x
	piece.y = y
	piece.fromCol = piece.col
	piece.fromRow = piece.row
	piece.time = 0
	piece.delay = delay
	piece.duration = if piece.falling
		then math.sqrt(2 * (y - piece.row) / FALL_GRAVITY)
		else math.max(SWAP_TIME, math.sqrt(2 * math.abs(y - piece.row) / FALL_GRAVITY))
	piece.dirty = true
end

function EntityView:_popPiece(piece: Piece)
	piece.pop = POP_TIME
	piece.dirty = true -- a resting piece is otherwise skipped every frame
	table.insert(self.popping, piece)
	self:_burst(piece.x, piece.y, self.colors[piece.kind], 6)
	if piece.special == "beamRow" then
		self:_streak(piece.x, piece.y, true, self.colors[piece.kind])
	elseif piece.special == "beamColumn" then
		self:_streak(piece.x, piece.y, false, self.colors[piece.kind])
	elseif piece.special == "pulse" then
		self:_ring(piece.x, piece.y, 2 * (piece.pulseRadius or 2) + 1, self.colors[piece.kind])
	elseif piece.kind == "eclipse" then
		self:_ring(piece.x, piece.y, math.max(self.width, self.height), self.colors.eclipse)
	end
end

-- Matches a changed board against the pieces already on screen.
function EntityView:_reconcile(wanted: { [number]: any }, changed: { number })
	local old = self.grid
	local nextGrid: { [number]: Piece } = {}
	-- Replayed falls start after their clear has finished, so need no delay.
	local fallDelay = if self.replaying then 0 else FALL_DELAY
	local used: { [Piece]: boolean } = {}

	local function accepts(piece: Piece, want: any): boolean
		if want.id ~= nil or piece.id ~= nil then
			return piece.id == want.id and piece.kind == want.kind
		end
		if want.kind == "crate" then
			return false -- crates never move; they are matched in place below
		end
		return piece.kind == want.kind and (piece.special == want.special or piece.special == nil)
	end

	local function claim(piece: Piece, want: any, index: number, delay: number)
		used[piece] = true
		nextGrid[index] = piece
		if piece.x ~= want.x or piece.y ~= want.y then
			self:_move(piece, want.x, want.y, delay)
		end
		self:_setSpecial(piece, want.special)
	end

	-- Two neighbors trading places is a player swap, not gravity.
	local swapped = false
	if #changed == 2 then
		local a, b = changed[1], changed[2]
		local pieceA, pieceB, wantA, wantB = old[a], old[b], wanted[a], wanted[b]
		if pieceA and pieceB and wantA and wantB then
			local adjacent = math.abs(wantA.x - wantB.x) + math.abs(wantA.y - wantB.y) == 1
			if
				adjacent
				and accepts(pieceA, wantB)
				and accepts(pieceB, wantA)
				and pieceA.special == wantB.special
				and pieceB.special == wantA.special
			then
				claim(pieceA, wantB, b, 0)
				claim(pieceB, wantA, a, 0)
				-- A vertical swap must slide, not drop.
				for _, piece in { pieceA, pieceB } do
					piece.falling = false
					piece.duration = SWAP_TIME
				end
				swapped = true
			end
		end
	end

	local byId: { [any]: Piece } = {}
	for _, piece in old do
		if piece.id ~= nil then
			byId[piece.id] = piece
		end
	end

	for index, want in wanted do
		local piece = old[index]
		if piece and piece.kind == "crate" and want.kind == "crate" then
			claim(piece, want, index, 0)
		end
	end

	if swapped then
		for index, piece in old do
			if not used[piece] then
				nextGrid[index] = piece
				used[piece] = true
			end
		end
	else
		for x = 1, self.width do
			-- Survivors keep their order, so walk both columns from the bottom.
			local scan = self.height
			for y = self.height, 1, -1 do
				local index = self:_index(x, y)
				local want = wanted[index]
				if want and not nextGrid[index] then
					if want.id ~= nil then
						local piece = byId[want.id]
						if piece and not used[piece] and accepts(piece, want) then
							claim(piece, want, index, fallDelay)
						end
					else
						for row = math.min(scan, y), 1, -1 do
							local piece = old[self:_index(x, row)]
							if piece and not used[piece] and accepts(piece, want) then
								claim(piece, want, index, fallDelay)
								scan = row - 1
								break
							end
						end
					end
				end
			end
		end
	end

	for _, piece in old do
		if not used[piece] then
			self:_popPiece(piece)
		end
	end

	for x = 1, self.width do
		local deepest = 0
		for y = self.height, 1, -1 do
			local index = self:_index(x, y)
			local want = wanted[index]
			if want and not nextGrid[index] then
				local piece = self:_newPiece(want.kind, want.special, want.id, x, y)
				nextGrid[index] = piece
				if want.kind == "crate" then
					continue
				end
				-- A known id with a new kind was changed where it stands.
				local covered = want.id ~= nil and byId[want.id] ~= nil
				for row = 1, y - 1 do
					local above = wanted[self:_index(x, row)]
					covered = covered or (above ~= nil and above.kind == "crate")
				end
				if self.rendered and (covered or want.special or want.kind == "eclipse") then
					-- Specials are made in place, and pieces below a crate slid in
					-- from the side. Only plain refills fall from the top.
					piece.grow = GROW_TIME
					self:_ring(x, y, 0.8, self.colors[want.kind])
				else
					deepest = math.max(deepest, y)
					piece.row = y - deepest
					self:_move(piece, x, y, if self.rendered then fallDelay else x * 0.02)
				end
			end
		end
	end
	self.grid = nextGrid
end

function EntityView:_updatePiece(piece: Piece, dt: number, selected: boolean, hinted: boolean)
	local spinning = piece.kind == "eclipse"
	if not (piece.dirty or selected or hinted or spinning) then
		return
	end
	-- Render once more after highlighting ends, so the piece settles back down.
	piece.dirty = selected or hinted

	if piece.duration > 0 then
		piece.dirty = true
		piece.time += dt
		local alpha = math.clamp((piece.time - piece.delay) / piece.duration, 0, 1)
		local eased = if piece.falling then alpha * alpha else alpha * alpha * (3 - 2 * alpha)
		piece.col = piece.fromCol + (piece.x - piece.fromCol) * eased
		piece.row = piece.fromRow + (piece.y - piece.fromRow) * eased
		if alpha >= 1 then
			piece.duration = 0
			piece.land = if piece.falling then LAND_TIME else 0
		end
	elseif piece.land > 0 then
		piece.dirty = true
		piece.land = math.max(0, piece.land - dt)
	end

	-- Refills scale in as they cross the top edge of the board.
	local scale = math.clamp(piece.row, 0, 1)
	if piece.grow > 0 then
		piece.dirty = true
		piece.grow = math.max(0, piece.grow - dt)
		local alpha = 1 - piece.grow / GROW_TIME
		scale *= alpha + math.sin(alpha * math.pi) * 0.3
	end
	if piece.pop then
		piece.dirty = true
		piece.pop -= dt
		local alpha = math.clamp(1 - piece.pop / POP_TIME, 0, 1)
		scale *= if alpha < 0.3 then 1 + alpha * 0.6 else 1.18 * (1 - alpha) / 0.7
	end
	scale *= 1 - math.sin(piece.land / LAND_TIME * math.pi) * 0.1

	local col, row = piece.col, piece.row
	if piece.nudge > 0 then
		piece.dirty = true
		piece.nudge = math.max(0, piece.nudge - dt)
		local reach = math.sin((1 - piece.nudge / (SWAP_TIME * 2)) * math.pi) * 0.45
		col += piece.nudgeX * reach
		row += piece.nudgeY * reach
	end

	local lift, turn = 0, 0
	if selected then
		lift = 0.12 + math.sin(self.clock * 7) * 0.05
		turn = math.sin(self.clock * 5) * 0.16
	elseif hinted then
		scale *= 1 + math.sin(self.clock * 6) * 0.07
	end
	if spinning then
		turn = self.clock * 1.8
	end
	local pivot = self.origin * CFrame.new(self:_local(col, row, PIECE_HEIGHT + lift))
	self:_placeRig(piece.body, pivot * CFrame.Angles(0, turn, 0), scale)
	if piece.overlay then
		self:_placeRig(piece.overlay, pivot, scale)
	end
end

-- Pooled effects ------------------------------------------------------------

function EntityView:_burst(x: number, y: number, color: Color3, count: number)
	local center = self:_local(x, y, PIECE_HEIGHT)
	for _ = 1, count do
		if #self.particles >= MAX_PARTICLES then
			return
		end
		local part = table.remove(self.particlePool) or newPart(self.folder, "Droplet", "Oval", WHITE)
		local angle = self.random:NextNumber(0, math.pi * 2)
		local speed = self.random:NextNumber(1.2, 3) * self.cellSize
		part.Color = color:Lerp(WHITE, self.random:NextNumber(0, 0.5))
		part.Material = Enum.Material.Neon
		table.insert(self.particles, {
			part = part,
			position = center,
			velocity = Vector3.new(
				math.cos(angle) * speed,
				self.random:NextNumber(1.5, 3.5) * self.cellSize,
				math.sin(angle) * speed
			),
			size = self.random:NextNumber(0.08, 0.17) * self.cellSize,
			age = 0,
			life = self.random:NextNumber(0.35, 0.65),
		})
	end
end

-- A flash is one neon part tweened from one size to another while it fades.
function EntityView:_flash(cframe: CFrame, from: Vector3, to: Vector3, life: number, color: Color3)
	local part = table.remove(self.flashPool) or newPart(self.folder, "Flash", "Oval", WHITE)
	part.Color = color:Lerp(WHITE, 0.35)
	part.Material = Enum.Material.Neon
	table.insert(self.flashes, { part = part, cframe = cframe, from = from, to = to, age = 0, life = life })
end

function EntityView:_ring(x: number, y: number, diameter: number, color: Color3)
	local size = self.cellSize
	local cframe = CFrame.new(self:_local(x, y, 0.12))
	self:_flash(cframe, Vector3.new(0.3, 0.05, 0.3) * size, Vector3.new(diameter, 0.05, diameter) * size, 0.32, color)
end

function EntityView:_streak(x: number, y: number, horizontal: boolean, color: Color3)
	local size = self.cellSize
	local length = (if horizontal then self.width else self.height) * size
	local center = if horizontal
		then self:_local((self.width + 1) / 2, y, 0.6)
		else self:_local(x, (self.height + 1) / 2, 0.6)
	local turn = if horizontal then CFrame.new() else CFrame.Angles(0, math.pi / 2, 0)
	self:_flash(
		CFrame.new(center) * turn,
		Vector3.new(length * 0.2, 0.2 * size, 0.6 * size),
		Vector3.new(length * 1.1, 0.05 * size, 0.1 * size),
		0.35,
		color
	)
end

function EntityView:_updateEffects(dt: number)
	for index = #self.particles, 1, -1 do
		local particle = self.particles[index]
		particle.age += dt
		if particle.age >= particle.life then
			particle.part.CFrame = PARKED
			table.insert(self.particlePool, particle.part)
			self.particles[index] = self.particles[#self.particles]
			table.remove(self.particles)
		else
			particle.velocity -= Vector3.new(0, PARTICLE_GRAVITY * self.cellSize * dt, 0)
			particle.position += particle.velocity * dt
			local size = math.max(0.05, particle.size * (1 - particle.age / particle.life))
			particle.part.Size = Vector3.new(size, size, size)
			particle.part.CFrame = self.origin * CFrame.new(particle.position)
		end
	end
	for index = #self.flashes, 1, -1 do
		local flash = self.flashes[index]
		flash.age += dt
		local alpha = flash.age / flash.life
		if alpha >= 1 then
			flash.part.CFrame = PARKED
			table.insert(self.flashPool, flash.part)
			self.flashes[index] = self.flashes[#self.flashes]
			table.remove(self.flashes)
		else
			flash.part.Size = flash.from:Lerp(flash.to, 1 - (1 - alpha) ^ 2)
			flash.part.Transparency = 0.25 + alpha * 0.75
			flash.part.CFrame = self.origin * flash.cframe
		end
	end
end

-- Effects: "Burst" {x, y, kind?, count?}, "Ring" {x, y, diameter?, kind?},
-- "Row" {y, kind?}, "Column" {x, kind?}, and "Reject" {from, to}, which nudges
-- two pieces together and back after an illegal swap. Unknown names are ignored.
function EntityView:PlayEffect(name: string, payload: any?): boolean
	if self.destroyed or self.width == 0 then
		return false
	end
	local effect = string.lower(name)
	local kind = field(payload, "kind", "Kind", "color")
	local color = self.colors[kind ~= nil and kindName(self, kind) or ""] or ACCENT
	local x, y = toCell(payload)
	if effect == "burst" and x and y then
		self:_burst(x, y, color, field(payload, "count") or 10)
	elseif effect == "ring" and x and y then
		self:_ring(x, y, field(payload, "diameter") or 3, color)
	elseif effect == "row" and y then
		self:_streak(1, y, true, color)
	elseif effect == "column" and x then
		self:_streak(x, 1, false, color)
	elseif effect == "reject" then
		local ax, ay = toCell(field(payload, "from"))
		local bx, by = toCell(field(payload, "to"))
		if not (ax and ay and bx and by) then
			return false
		end
		for _, move in { { ax, ay, bx - ax, by - ay }, { bx, by, ax - bx, ay - by } } do
			local piece = self.grid[self:_index(move[1], move[2])]
			if piece then
				piece.nudge = SWAP_TIME * 2
				piece.nudgeX = move[3]
				piece.nudgeY = move[4]
				piece.dirty = true
			end
		end
	else
		return false
	end
	return true
end

-- Frame ---------------------------------------------------------------------

-- Shows a frame: one Cell per board position, indexed like self.cells.
function EntityView:_applyFrame(frame: { Cell })
	self.frame = frame
	local wanted: { [number]: any } = {}
	local changed: { number } = {}
	for y = 1, self.height do
		for x = 1, self.width do
			local index = self:_index(x, y)
			local cell = frame[index]
			self:_renderCell(x, y, cell)

			local kind, special, id = cell.kind, cell.special, cell.id
			if cell.crate > 0 then
				kind, special, id = "crate", if cell.crate > 1 then "reinforced" else nil, nil
			end
			if kind then
				wanted[index] = { kind = kind, special = special, id = id, x = x, y = y }
			end
			local piece = self.grid[index]
			local same = piece == nil and kind == nil
			if piece then
				same = piece.kind == kind and piece.special == special and piece.id == id
			end
			if not same then
				table.insert(changed, index)
			end
		end
	end
	if #changed > 0 then
		self:_reconcile(wanted, changed)
	end
	self.rendered = true
end

-- Replays one simulation step on top of the frame currently shown.
function EntityView:_applyStep(step: any)
	if step.type == "swap" and step.reverted then
		self:PlayEffect("Reject", step)
		return
	end
	local frame = table.clone(self.frame)

	-- Frames share cells, so replace a cell instead of writing to it.
	local function edit(at: any): Cell
		local index = self:_index(at.x, at.y)
		local cell = table.clone(frame[index])
		frame[index] = cell
		return cell
	end
	local function put(at: any, candy: any?)
		local cell = edit(at)
		cell.kind, cell.special, cell.id = nil, nil, nil
		if candy then
			cell.id = candy.id
			cell.kind, cell.special =
				parseCandy(self, if candy.ingredient then "parcel" else candy.color, candy.special)
		end
	end
	local function onBoard(at: any): boolean
		return at.x >= 1 and at.y >= 1 and at.x <= self.width and at.y <= self.height
	end

	if step.type == "swap" then
		local a, b = edit(step.from), edit(step.to)
		a.kind, b.kind = b.kind, a.kind
		a.special, b.special = b.special, a.special
		a.id, b.id = b.id, a.id
	elseif step.type == "clear" then
		for _, item in step.removed or {} do
			put(item)
		end
		-- A double Pulse has a larger blast than a single Pulse.
		for _, blast in step.activated or {} do
			local piece = self.grid[self:_index(blast.x, blast.y)]
			if piece and blast.special == "wrapped" then
				piece.pulseRadius = blast.radius
			end
		end
		for _, item in step.blockers or {} do
			local cell = edit(item)
			if item.type == "lock" then
				cell.locked = false
			else
				cell.crate = item.layers
			end
			self:_burst(item.x, item.y, self.colors.crate, 4)
		end
		for _, item in step.jelly or {} do
			edit(item).dust = item.layers
		end
	elseif step.type == "fall" then
		-- Lift every moving piece first: one may land where another started.
		for _, move in step.moves or {} do
			if onBoard(move.from) then
				put(move.from)
			end
		end
		local delivered = {}
		for _, item in step.collected or {} do
			put(item)
			self:_ring(item.x, item.y, 2, self.colors.parcel)
			delivered[item.id] = true
		end
		for _, list in { step.moves or {}, step.spawns or {} } do
			for _, move in list do
				if not delivered[move.id] then
					put(move.to, move.candy)
				end
			end
		end
	end
	for _, list in { step.created or {}, step.transformed or {}, step.converted or {} } do
		for _, item in list do
			if item.candy then
				put(item, item.candy)
			end
		end
	end
	if step.type == "shuffle" then
		for _, item in step.moves or {} do
			put(item, item.candy)
		end
	end
	self:_applyFrame(frame)
end

function EntityView:update(state: any, _worldView: any?, steps: { any }?)
	if self.destroyed or type(state) ~= "table" or type(state.board) ~= "table" then
		return
	end
	local width = state.width or self.defaultWidth
	local height = state.height or self.defaultHeight
	local resized = width ~= self.width or height ~= self.height
	local restarted = self.rendered and (state.level ~= self.level or state.attempt ~= self.attempt)
	self.level = state.level
	self.attempt = state.attempt
	if resized then
		self:_resize(width, height)
	elseif restarted then
		self:Reset()
	end

	self.selectedX, self.selectedY = toCell(state.selected)
	local hint = if type(state.hint) == "table" then state.hint else {}
	self.hintAX, self.hintAY = toCell(hint.from or { hint.x1, hint.y1 })
	self.hintBX, self.hintBY = toCell(hint.to or { hint.x2, hint.y2 })

	local frame: { Cell } = {}
	for y = 1, height do
		local row = state.board[y] or {}
		for x = 1, width do
			frame[self:_index(x, y)] = parseCell(self, row[x])
		end
	end
	if self.rendered and steps then
		for _, step in steps do
			-- Eclipse combos transform pieces before hitting them in the same
			-- clear. Show the new overlays first, then remove the pieces once.
			if step.type == "clear" and step.transformed and #step.transformed > 0 then
				table.insert(self.queue, { type = "transform", transformed = step.transformed })
				local clear = table.clone(step)
				clear.transformed = nil
				table.insert(self.queue, clear)
			else
				table.insert(self.queue, step)
			end
		end
	end
	if #self.queue > 0 or self.finalFrame then
		-- The real state is always shown last, whatever the steps contained.
		self.finalFrame = frame
	else
		self:_applyFrame(frame)
	end
end

function EntityView:_advanceQueue()
	while not self:_isMoving() do
		if #self.queue > 0 then
			self.replaying = true
			self:_applyStep(table.remove(self.queue, 1))
		elseif self.finalFrame then
			local frame = self.finalFrame
			self.finalFrame = nil
			self:_applyFrame(frame)
			self.replaying = false
		else
			return
		end
	end
end

function EntityView:Step(dt: number)
	if self.destroyed then
		return
	end
	local step = math.clamp(dt, 0, MAX_DT)
	self.clock += step
	self:_advanceQueue()
	for _, piece in self.grid do
		local x, y = piece.x, piece.y
		local selected = x == self.selectedX and y == self.selectedY
		local hinted = (x == self.hintAX and y == self.hintAY) or (x == self.hintBX and y == self.hintBY)
		self:_updatePiece(piece, step, selected, hinted)
	end
	for index = #self.popping, 1, -1 do
		local piece = self.popping[index]
		self:_updatePiece(piece, step, false, false)
		if piece.pop <= 0 then
			self:_releasePiece(piece)
			table.remove(self.popping, index)
		end
	end
	self:_updateEffects(step)
end

-- True while pieces are moving or steps are waiting. Particles do not count.
function EntityView:IsAnimating(): boolean
	return #self.queue > 0 or self.finalFrame ~= nil or self:_isMoving()
end

function EntityView:_isMoving(): boolean
	if #self.popping > 0 then
		return true
	end
	for _, piece in self.grid do
		if piece.duration > 0 or piece.nudge > 0 or piece.grow > 0 then
			return true
		end
	end
	return false
end

-- Clears pieces and effects without popping them, for restarts and new levels.
function EntityView:Reset()
	for _, piece in self.grid do
		self:_releasePiece(piece)
	end
	for _, piece in self.popping do
		self:_releasePiece(piece)
	end
	self.grid = {}
	self.popping = {}
	for _, particle in self.particles do
		particle.part.CFrame = PARKED
		table.insert(self.particlePool, particle.part)
	end
	for _, flash in self.flashes do
		flash.part.CFrame = PARKED
		table.insert(self.flashPool, flash.part)
	end
	self.particles = {}
	self.flashes = {}
	self.queue = {}
	self.frame = {}
	self.finalFrame = nil
	self.replaying = false
	self.rendered = false
end

function EntityView:Destroy()
	if self.destroyed then
		return
	end
	self.destroyed = true
	self:Reset()
	if self.connection then
		self.connection:Disconnect()
		self.connection = nil
	end
	self.folder:Destroy()
	self.cells = {}
	self.rigPool = {}
	self.particlePool = {}
	self.flashPool = {}
end

return EntityView
