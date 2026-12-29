--[[
	Music and sound cues.

	local audio = Audio.new(Config) -- plays music at once; reads Config.Audio if set
	audio:play("match") -- see CUES and ALIASES for the names
	audio:play(step) -- one of the Simulation's steps, as the board replays it
	audio:setPaused(true) -- hushes the music; "pause"/"resume" cues do it too
	audio:setMusicEnabled(false) / audio:setEffectsEnabled(false)
	audio:playMusic() / audio:stopMusic()

	Names ignore case, "_", "-" and spaces; an unknown name is silent. `cascade`
	(1 = the player's own match) raises a cue one scale step per cascade.
	"levelComplete" and "levelFailed" end the music, which returns with
	playMusic() or the next swap.

	Cues and music are original tunes sequenced from sounds bundled with the
	Roblox client, so nothing has to be uploaded. To use recorded audio instead:
	Config.Audio = {
		MusicId = "rbxassetid://...",
		Cues = { match = "rbxassetid://...", sweet = "rbxassetid://..." },
		MusicVolume = 0.5, EffectsVolume = 1,
	}
]]
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")

local BELL = "rbxasset://sounds/electronicpingshort.wav"
local SWOOSH = "rbxasset://sounds/swordlunge.wav"
local CLICK = "rbxasset://sounds/clickfast.wav"

local EFFECT_VOICES = 6 -- overlapping plays per sample; the oldest is reused
local MUSIC_VOICES = 8
local MIN_CUE_GAP = 0.04 -- many candies doing the same thing make one sound
local PAUSED_MUSIC_SCALE = 0.3
local SCALE = { 0, 2, 4, 5, 7, 9, 11, 12, 14, 16, 17, 19 }

-- Each note is { delay in seconds, semitones, volume, sample (default BELL) }.
local CUES = {
	-- Moves
	select = { { 0, 12, 0.18 } },
	swap = { { 0, 5, 0.3, SWOOSH }, { 0, 7, 0.16 } },
	invalidSwap = { { 0, -5, 0.35 }, { 0.11, -9, 0.35 } },
	land = { { 0, -6, 0.2, CLICK } },
	-- Matches
	match = { { 0, 0, 0.4 }, { 0.05, 4, 0.35 }, { 0.1, 7, 0.35 } },
	-- Special candies: being made
	createStriped = { { 0, 7, 0.35 }, { 0.05, 12, 0.35 }, { 0.1, 19, 0.3 } },
	createWrapped = { { 0, 0, 0.4 }, { 0.06, 7, 0.35 }, { 0.12, 12, 0.35 }, { 0.12, 16, 0.3 } },
	createColorBomb = {
		{ 0, 0, 0.4 },
		{ 0.05, 4, 0.35 },
		{ 0.1, 8, 0.35 },
		{ 0.15, 12, 0.35 },
		{ 0.2, 16, 0.35 },
		{ 0.25, 20, 0.35 },
	},
	-- Special candies: going off
	striped = { { 0, -4, 0.55, SWOOSH }, { 0, 12, 0.3 }, { 0.05, 19, 0.25 } },
	wrapped = { { 0, -12, 0.5, SWOOSH }, { 0, -24, 0.7 }, { 0.05, -19, 0.55 } },
	colorBomb = {
		{ 0, -24, 0.5 },
		{ 0, 0, 0.35 },
		{ 0.06, 3, 0.35 },
		{ 0.12, 6, 0.35 },
		{ 0.18, 9, 0.35 },
		{ 0.24, 12, 0.35 },
		{ 0.3, 15, 0.35 },
	},
	-- Blockers and ingredients
	jelly = { { 0, -9, 0.4 }, { 0.05, -4, 0.3 } },
	blocker = { { 0, -10, 0.45, CLICK }, { 0, -14, 0.4 } },
	ingredient = { { 0, 12, 0.35 }, { 0.08, 7, 0.35 }, { 0.16, 16, 0.4 } },
	-- Boosters and board
	booster = { { 0, 0, 0.45, SWOOSH }, { 0.08, 12, 0.4 }, { 0.14, 17, 0.35 } },
	shuffle = { { 0, -3, 0.4, SWOOSH }, { 0.12, 0, 0.4, SWOOSH }, { 0.24, 3, 0.4, SWOOSH } },
	-- Praise
	sweet = { { 0, 0, 0.4 }, { 0.1, 7, 0.45 } },
	tasty = { { 0, 0, 0.4 }, { 0.09, 4, 0.4 }, { 0.18, 9, 0.45 } },
	delicious = { { 0, 0, 0.4 }, { 0.08, 4, 0.4 }, { 0.16, 7, 0.4 }, { 0.24, 12, 0.5 } },
	divine = {
		{ 0, 0, 0.4 },
		{ 0.08, 4, 0.4 },
		{ 0.16, 7, 0.4 },
		{ 0.24, 12, 0.45 },
		{ 0.32, 16, 0.5 },
		{ 0.32, 7, 0.35 },
	},
	sugarCrush = {
		{ 0, 0, 0.5 },
		{ 0, -12, 0.5 },
		{ 0.12, 4, 0.45 },
		{ 0.24, 7, 0.45 },
		{ 0.36, 12, 0.5 },
		{ 0.54, 9, 0.45 },
		{ 0.66, 12, 0.45 },
		{ 0.78, 19, 0.5 },
		{ 0.78, 12, 0.4 },
		{ 0.78, 4, 0.4 },
	},
	-- Level flow
	star = { { 0, 12, 0.45 }, { 0.07, 16, 0.4 }, { 0.14, 24, 0.4 } },
	objective = { { 0, 7, 0.4 }, { 0.1, 12, 0.45 } },
	lowMoves = { { 0, 9, 0.45 }, { 0.16, 5, 0.45 }, { 0.32, 9, 0.45 } },
	levelComplete = {
		{ 0, 0, 0.5 },
		{ 0.14, 0, 0.4 },
		{ 0.28, 4, 0.45 },
		{ 0.42, 7, 0.5 },
		{ 0.7, 5, 0.45 },
		{ 0.84, 7, 0.45 },
		{ 0.98, 12, 0.55 },
		{ 0.98, 7, 0.4 },
		{ 0.98, 4, 0.4 },
		{ 0.98, -12, 0.5 },
	},
	levelFailed = { { 0, 4, 0.45 }, { 0.25, 2, 0.45 }, { 0.5, 0, 0.45 }, { 0.8, -5, 0.5 }, { 0.8, -8, 0.4 } },
	-- Interface
	button = { { 0, 0, 0.4, CLICK } },
	pause = { { 0, 7, 0.3 }, { 0.08, 0, 0.3 } },
	resume = { { 0, 0, 0.3 }, { 0.08, 7, 0.3 } },
}

-- Other names for the cues, written the way normalize() leaves them.
local ALIASES = {
	matched = "match",
	cascade = "match",
	swapped = "swap",
	invalid = "invalidSwap",
	rejected = "invalidSwap",
	swaprejected = "invalidSwap",
	settle = "land",
	-- Starbake content names (see docs/content.md)
	beam = "striped",
	pulse = "wrapped",
	eclipse = "colorBomb",
	createbeam = "createStriped",
	createpulse = "createWrapped",
	createeclipse = "createColorBomb",
	dust = "jelly",
	crate = "blocker",
	parcel = "ingredient",
	deliver = "ingredient",
	tongs = "booster",
	slingshot = "booster",
	whisk = "shuffle",
	extrabatch = "booster",
	stripedrow = "striped",
	stripedcolumn = "striped",
	win = "levelComplete",
	won = "levelComplete",
	lose = "levelFailed",
	lost = "levelFailed",
	gameover = "levelFailed",
	paused = "pause",
	resumed = "resume",
}

local CREATED_CUES = {
	beam = "createStriped",
	pulse = "createWrapped",
	eclipse = "createColorBomb",
	stripedRow = "createStriped",
	stripedColumn = "createStriped",
	wrapped = "createWrapped",
	colorBomb = "createColorBomb",
}

-- Praise for long chains, spoken once as the chain reaches that cascade.
local PRAISE = { [3] = "sweet", [4] = "tasty", [5] = "delicious", [6] = "divine" }

local MUSIC_ENDING_CUES = { levelComplete = true, levelFailed = true }

-- An original tune in eighth notes, eight per bar. "." is a rest.
local STEP_SECONDS = 0.21
local MELODY = {
	"7 . 4 . 7 . 12 .",
	"11 . 9 7 9 . . .",
	"5 . 9 . 12 . 9 .",
	"7 . 5 4 2 . . .",
	"4 . 7 . 12 . 14 .",
	"16 . 14 12 9 . . .",
	"5 . 9 . 7 . 2 .",
	"4 . 2 . 0 . . .",
}
-- { bass, chord third, chord fifth } per bar: C Am F G C Am Dm-G C
local CHORDS = {
	{ -12, 4, 7 },
	{ -15, 0, 4 },
	{ -19, 0, 5 },
	{ -17, 2, 5 },
	{ -12, 4, 7 },
	{ -15, 0, 4 },
	{ -17, 2, 5 },
	{ -12, 4, 7 },
}

-- Flattens the tune to one list of { semitones, volume } notes per step.
local function buildTune()
	local steps = {}
	for bar, line in MELODY do
		local chord = CHORDS[bar]
		for index, token in string.split(line, " ") do
			local notes = {}
			local melody = tonumber(token)
			if melody then
				table.insert(notes, { melody, 0.3 })
			end
			if index == 1 or index == 5 then
				table.insert(notes, { chord[1], 0.3 })
			elseif index == 3 or index == 7 then
				table.insert(notes, { chord[2] - 12, 0.12 })
				table.insert(notes, { chord[3] - 12, 0.12 })
			end
			table.insert(steps, notes)
		end
	end
	return steps
end

local TUNE = buildTune()

local function normalize(name: string): string
	return (string.gsub(string.lower(name), "[_%-%s]", ""))
end

for name in CUES do
	ALIASES[normalize(name)] = name
end

local function speedFor(semitones: number): number
	return 2 ^ (semitones / 12)
end

local function normalizeSoundId(value: any): string?
	if type(value) == "number" and value > 0 then
		return "rbxassetid://" .. tostring(math.floor(value))
	end
	if type(value) == "string" and value ~= "" then
		return value
	end
	return nil
end

local Audio = {}
Audio.__index = Audio

function Audio.new(config)
	local options = if type(config) == "table" and type(config.Audio) == "table" then config.Audio else {}
	local self = setmetatable({}, Audio)
	self.musicId = normalizeSoundId(options.MusicId)
	self.cueIds = {}
	for key, id in pairs(if type(options.Cues) == "table" then options.Cues else {}) do
		if type(key) == "string" then
			self.cueIds[normalize(key)] = normalizeSoundId(id)
		end
	end
	self.musicVolume = math.clamp(tonumber(options.MusicVolume) or 0.5, 0, 1)
	self.effectsVolume = math.clamp(tonumber(options.EffectsVolume) or 1, 0, 1)
	self.musicEnabled = true
	self.effectsEnabled = true
	self.paused = false
	self.musicPlaying = false
	self.step = 0
	self.nextStepAt = 0
	self.pools = {}
	self.queue = {} -- notes waiting for their delay
	self.lastPlayed = {}
	self:_start()
	return self
end

function Audio:_group(name: string): SoundGroup
	local group = Instance.new("SoundGroup")
	group.Name = name
	group.Parent = self.folder
	return group
end

function Audio:_sound(soundId: string, group: SoundGroup): Sound
	local sound = Instance.new("Sound")
	sound.SoundId = soundId
	sound.SoundGroup = group
	sound.Parent = self.folder
	return sound
end

function Audio:_pool(soundId: string, group: SoundGroup, size: number)
	local key = group.Name .. soundId
	local pool = self.pools[key]
	if pool == nil then
		pool = { sounds = {}, next = 1 }
		for _ = 1, size do
			table.insert(pool.sounds, self:_sound(soundId, group))
		end
		self.pools[key] = pool
	end
	return pool
end

local function strike(pool, semitones: number, volume: number)
	if not pool or #pool.sounds == 0 then
		return
	end
	local sound = pool.sounds[pool.next]
	pool.next = pool.next % #pool.sounds + 1
	if not sound or not sound.Parent then
		return
	end
	pcall(function()
		sound:Stop()
		sound.PlaybackSpeed = speedFor(semitones)
		sound.Volume = math.clamp(volume, 0, 1)
		sound:Play()
	end)
end

function Audio:_refreshVolumes()
	if self.folder == nil then
		return
	end
	local music = if self.musicEnabled then self.musicVolume else 0
	self.musicGroup.Volume = if self.paused then music * PAUSED_MUSIC_SCALE else music
	self.effectsGroup.Volume = if self.effectsEnabled then self.effectsVolume else 0
end

function Audio:_start()
	self.folder = Instance.new("Folder")
	self.folder.Name = "StarbakeAudio"
	self.folder.Parent = SoundService
	self.musicGroup = self:_group("Music")
	self.effectsGroup = self:_group("Effects")
	self:_refreshVolumes()

	-- Creating the voices now starts loading them before the first match.
	for _, soundId in { BELL, SWOOSH, CLICK } do
		self:_pool(soundId, self.effectsGroup, EFFECT_VOICES)
	end
	for _, configuredId in pairs(self.cueIds) do
		local id = normalizeSoundId(configuredId)
		if id then
			self:_pool(id, self.effectsGroup, EFFECT_VOICES)
		end
	end

	if self.musicId then
		self.track = self:_sound(self.musicId, self.musicGroup)
		self.track.Looped = true
		self.track.Volume = 1
	end
	self.connection = RunService.Heartbeat:Connect(function()
		self:_update(os.clock())
	end)
	self:playMusic()
end

function Audio:_update(now: number)
	for index = #self.queue, 1, -1 do
		local note = self.queue[index]
		if now >= note.at then
			table.remove(self.queue, index)
			strike(note.pool, note.semitones, note.volume)
		end
	end

	if not self.musicPlaying or self.track or now < self.nextStepAt then
		return
	end
	self.nextStepAt += STEP_SECONDS
	if self.nextStepAt < now then
		self.nextStepAt = now + STEP_SECONDS -- after a stall, resume rather than catch up
	end
	self.step = self.step % #TUNE + 1
	if self.musicEnabled then
		local pool = self:_pool(BELL, self.musicGroup, MUSIC_VOICES)
		for _, note in TUNE[self.step] do
			strike(pool, note[1], note[2])
		end
	end
end

local function hasItems(list: any): boolean
	return type(list) == "table" and next(list) ~= nil
end

-- Simulation steps that make several sounds, or a different one by content.
local STEPS = {
	swap = function(self, step)
		return self:_playCue(if step.reverted then "invalidSwap" else "swap", 1)
	end,
	clear = function(self, step)
		local cascade = step.cascade or 1
		local played = hasItems(step.removed) and self:_playCue("match", cascade)
		for _, item in step.activated or {} do
			played = self:play(item.special, step) or played
		end
		for _, item in step.created or {} do
			local special = item.candy and item.candy.special
			if CREATED_CUES[special] then
				played = self:_playCue(CREATED_CUES[special], cascade) or played
			end
		end
		if hasItems(step.blockers) then
			played = self:_playCue("blocker", 1) or played
		end
		if hasItems(step.jelly) then
			played = self:_playCue("jelly", 1) or played
		end
		if PRAISE[cascade] then
			self:_playCue(PRAISE[cascade], 1)
		end
		return played
	end,
	fall = function(self, step)
		return self:_playCue(if hasItems(step.collected) then "ingredient" else "land", 1)
	end,
	boost = function(self, step)
		return self:play(step.name or "booster")
	end,
	sugarCrush = function(self)
		return self:_playCue("sugarCrush", 1)
	end,
	shuffle = function(self)
		return self:_playCue("shuffle", 1)
	end,
}

-- Accepts a cue name or an event table; `params` may give the cascade for a name.
-- Returns false if the cue is unknown, muted or was played a moment ago.
function Audio:play(event: any, params: { cascade: number? }?): boolean
	if self.folder == nil then
		return false
	end
	if type(event) == "table" then
		-- Prefer the same ordered events consumed by the composition root.
		if #event > 0 then
			local played = false
			for _, cue in ipairs(event) do
				played = self:play(cue) or played
			end
			return played
		end
		if event.accepted == false then
			return false
		end
		if type(event.steps) == "table" then
			local played = false
			for _, step in ipairs(event.steps) do
				played = self:play(step) or played
			end
			if event.status == "won" then
				played = self:_playCue("levelComplete", 1) or played
			elseif event.status == "lost" then
				played = self:_playCue("levelFailed", 1) or played
			end
			return played
		end
		if event.type == "sugarCrush" or event.type == "shuffle" then
			return STEPS[event.type](self, event)
		end
	end
	local name = event
	if type(event) == "table" then
		name = event.type or event.name or event.kind
		params = params or event
	end
	if type(name) ~= "string" then
		return false
	end
	if type(event) == "table" and STEPS[name] then
		return STEPS[name](self, event)
	end
	local key = normalize(name)
	local cue = ALIASES[key]
	if cue == nil then
		return false
	end
	local cascade = if params and type(params.cascade) == "number" then params.cascade else 1
	if key == "extrabatch" and not self.musicPlaying then
		self:playMusic()
	end
	return self:_playCue(cue, cascade, key)
end

function Audio:_playCue(name: string, cascade: number, key: string?): boolean
	if self.folder == nil then
		return false
	end
	local notes = CUES[name]
	local customId = self.cueIds[key or normalize(name)] or self.cueIds[normalize(name)]

	if MUSIC_ENDING_CUES[name] then
		self:stopMusic()
	elseif name == "swap" and not self.musicPlaying then
		self:playMusic()
	elseif name == "pause" or name == "resume" then
		self:setPaused(name == "pause")
	end
	local now = os.clock()
	-- Simulation emits every cascade synchronously. Space successive clears
	-- apart and deduplicate only within the same cascade.
	local depth = math.clamp(math.floor(cascade), 1, #SCALE)
	local stamp = name .. tostring(depth)
	local last = self.lastPlayed[stamp]
	if not self.effectsEnabled or (last and now - last < MIN_CUE_GAP) then
		return false
	end
	self.lastPlayed[stamp] = now
	local delay = (depth - 1) * 0.16

	local shift = SCALE[depth]
	if customId then
		notes = { { 0, 0, 1, customId } }
	end
	if notes == nil then
		return false
	end
	for _, note in notes do
		local pool = self:_pool(note[4] or BELL, self.effectsGroup, EFFECT_VOICES)
		if note[1] + delay == 0 then
			strike(pool, note[2] + shift, note[3])
		else
			table.insert(
				self.queue,
				{ at = now + delay + note[1], pool = pool, semitones = note[2] + shift, volume = note[3] }
			)
		end
	end
	return true
end

-- Starts the music from the top; does nothing if it is already playing.
function Audio:playMusic()
	if self.folder == nil or self.musicPlaying then
		return
	end
	table.clear(self.queue)
	table.clear(self.lastPlayed)
	self.musicPlaying = true
	self.step = 0
	self.nextStepAt = os.clock()
	if self.track then
		self.track:Play()
	end
end

function Audio:stopMusic()
	self.musicPlaying = false
	if self.track then
		self.track:Stop()
	end
end

function Audio:setPaused(paused: boolean)
	if paused ~= self.paused then
		table.clear(self.queue)
	end
	self.paused = paused
	self:_refreshVolumes()
end

function Audio:setMusicEnabled(enabled: boolean)
	self.musicEnabled = enabled
	self:_refreshVolumes()
end

function Audio:setEffectsEnabled(enabled: boolean)
	self.effectsEnabled = enabled
	if not enabled then
		table.clear(self.queue)
	end
	self:_refreshVolumes()
end

function Audio:destroy()
	if self.folder == nil then
		return
	end
	self:stopMusic()
	self.connection:Disconnect()
	self.folder:Destroy()
	self.folder = nil
	self.connection = nil
	self.musicGroup = nil
	self.effectsGroup = nil
	self.track = nil
	table.clear(self.pools)
	table.clear(self.queue)
end

return Audio
