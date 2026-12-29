-- Client composition root. Simulation owns gameplay; client modules present it.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local LevelData = require(Shared:WaitForChild("LevelData"))
local Simulation = require(Shared:WaitForChild("Simulation"))

local Client = script.Parent
local WorldView = require(Client:WaitForChild("WorldView"))
local EntityView = require(Client:WaitForChild("EntityView"))
local HudView = require(Client:WaitForChild("HudView"))
local Input = require(Client:WaitForChild("Input"))
local Audio = require(Client:WaitForChild("Audio"))

local simulation = Simulation.new({
	levels = LevelData,
	config = Config,
	level = 1,
})
local worldView = WorldView.new(workspace, Config.Board)
local entityView = EntityView.new(worldView, LevelData.CandyTypes, { Manual = true })
local audio = Audio.new(Config)
local state = simulation:getState()
local hudView
local input
local cleanedUp = false

local function getState()
	return state
end

local function runAction(method, ...)
	local events = method(simulation, ...)
	local previous = state
	state = simulation:getState()
	local replaced = state.levelIndex ~= previous.levelIndex or state.attempt ~= previous.attempt
	if replaced or state.paused or state.status ~= "playing" then
		input:reset()
	end
	if replaced then
		entityView:Reset()
		worldView:Reset()
		audio:playMusic()
	end

	-- Pause preserves the current replay, including any pending final frame.
	if replaced or (events and events.steps and state.paused == previous.paused) then
		entityView:update(state, worldView, events and events.steps)
	end
	hudView:update(state)
	audio:setPaused(state.paused)
	-- Simulation returns an ordered event array with separate animation metadata.
	for _, event in ipairs(events or {}) do
		audio:play(event)
	end
end

local function setPaused(paused)
	if state.status == "playing" and state.paused ~= paused then
		runAction(simulation.togglePause)
	else
		hudView:update(state)
	end
end

hudView = HudView.new(nil, {
	onBooster = function(boosterKey)
		input:useBooster(boosterKey)
	end,
	onPause = function()
		setPaused(true)
	end,
	onResume = function()
		setPaused(false)
	end,
	onRestart = function()
		runAction(simulation.restart)
	end,
	onNextLevel = function()
		runAction(simulation.nextLevel)
	end,
})

input = Input.new(worldView, {
	getState = getState,
	canUseBooster = function(key)
		if state.paused or entityView:IsAnimating() or (state.boosters[key] or 0) <= 0 then
			return false
		end
		for _, booster in ipairs(LevelData.getUnlockedBoosters(state.levelIndex)) do
			if booster.key == key then
				return true
			end
		end
		return false
	end,
	isEnabled = function()
		return state.status == "playing" and not state.paused and not entityView:IsAnimating()
	end,
	isCell = function(column, row)
		local cells = state.board[row]
		local cell = cells and cells[column]
		return cell ~= nil and not cell.void
	end,
	onSwap = function(first, second)
		runAction(simulation.swap, first, second)
	end,
	onBooster = function(boosterKey, target)
		runAction(simulation.useBooster, boosterKey, target)
	end,
	onPause = function()
		setPaused(not state.paused)
	end,
})

entityView:update(state, worldView)
hudView:update(state)
local renderConnection = RunService.RenderStepped:Connect(function(dt)
	if not state.paused then
		entityView:Step(dt)
	end
end)
input:start()

local function cleanup()
	if cleanedUp then
		return
	end
	cleanedUp = true
	renderConnection:Disconnect()
	input:destroy()
	entityView:Destroy()
	hudView:destroy()
	audio:destroy()
	worldView:Destroy()
end

script.Destroying:Connect(cleanup)
