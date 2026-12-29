-- Client composition root. Simulation owns gameplay; client modules present it.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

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
local entityView = EntityView.new(worldView, LevelData.CandyTypes)
local audio = Audio.new(Config)
local hudView
local input
local cleanedUp = false
local lastStatus = "playing"

local function getState()
	return simulation:getState()
end

local function sync(result)
	local state = getState()
	entityView:update(state, nil, result and result.steps)
	hudView:update(state)
	if state.paused then
		audio:setPaused(true)
	elseif lastStatus == "playing" and state.status == "playing" then
		audio:setPaused(false)
	end
	if state.status ~= lastStatus then
		if state.status == "won" then
			audio:play("levelComplete")
		elseif state.status == "lost" then
			audio:play("levelFailed")
		end
		lastStatus = state.status
	end
end

local function playResult(result)
	if type(result) ~= "table" then
		return
	end
	for _, step in ipairs(result.steps or {}) do
		audio:play(step)
	end
end

local function runAction(method, ...)
	local result = method(simulation, ...)
	playResult(result)
	sync(result)
	return result
end

local function resetPresentation()
	if input then
		input:reset()
	end
	entityView:Reset()
	lastStatus = "playing"
	sync()
	audio:playMusic()
end

local function targetCoordinates(target)
	if type(target) ~= "table" then
		return nil
	end
	local coordinates = {
		x = target.x or target.column,
		y = target.y or target.row,
	}
	if target.x2 or target.y2 then
		coordinates.x2 = target.x2
		coordinates.y2 = target.y2
	end
	return coordinates
end

hudView = HudView.new(nil, {
	onBooster = function(boosterKey)
		if input then
			input:useBooster(boosterKey)
		end
	end,
	onPause = function(paused)
		simulation:setPaused(paused)
		audio:setPaused(paused)
		audio:play(paused and "pause" or "resume")
		sync()
	end,
	onResume = function(paused)
		simulation:setPaused(paused)
		audio:setPaused(paused)
		audio:play("resume")
		sync()
	end,
	onRestart = function()
		simulation:restart()
		resetPresentation()
	end,
	onNextLevel = function()
		local result = simulation:nextLevel()
		if result then
			resetPresentation()
		end
	end,
})

input = Input.new(worldView, {
	isEnabled = function()
		local state = getState()
		return state.status == "playing" and not state.paused and not entityView:IsAnimating()
	end,
	isCell = function(column, row)
		local cell = simulation:getCell(column, row)
		return cell ~= nil and not cell.void
	end,
	onSwap = function(first, second)
		local result = runAction(simulation.swap, first, second)
		if result.accepted then
			audio:play("swap")
		elseif result.reason == "illegal" or result.reason == "noMatch" then
			audio:play("invalidSwap")
		end
	end,
	onBooster = function(boosterKey, target)
		local result = runAction(simulation.useBooster, boosterKey, targetCoordinates(target))
		if result.accepted then
			audio:play(boosterKey)
		end
	end,
	onPause = function()
		local paused = simulation:togglePause()
		audio:setPaused(paused)
		audio:play(paused and "pause" or "resume")
		sync()
	end,
})

input:start()
sync()

local function cleanup()
	if cleanedUp then
		return
	end
	cleanedUp = true
	input:destroy()
	entityView:Destroy()
	hudView:destroy()
	audio:destroy()
	worldView:Destroy()
end

script.Destroying:Connect(cleanup)
