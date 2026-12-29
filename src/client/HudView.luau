-- Starbake HUD. Presentation only; gameplay actions are supplied as callbacks.
local HudView = {}
HudView.__index = HudView

local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")

local COLORS = {
	ink = Color3.fromRGB(45, 27, 68),
	inkLight = Color3.fromRGB(75, 48, 104),
	cream = Color3.fromRGB(255, 247, 226),
	pink = Color3.fromRGB(245, 76, 143),
	pinkDark = Color3.fromRGB(203, 44, 112),
	yellow = Color3.fromRGB(255, 199, 76),
	blue = Color3.fromRGB(81, 174, 238),
	green = Color3.fromRGB(80, 202, 132),
	muted = Color3.fromRGB(195, 177, 211),
	white = Color3.fromRGB(255, 255, 255),
}

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local LevelData = require(Shared:WaitForChild("LevelData"))
local ICONS = { tongs = "✦", slingshot = "➶", whisk = "⟳", extra_batch = "+5" }

local function corner(parent, radius)
	local item = Instance.new("UICorner")
	item.CornerRadius = UDim.new(0, radius or 14)
	item.Parent = parent
	return item
end

local function stroke(parent, color, thickness, transparency)
	local item = Instance.new("UIStroke")
	item.Color = color
	item.Thickness = thickness or 1
	item.Transparency = transparency or 0
	item.Parent = parent
	return item
end

local function label(parent, name, text, size, color, font)
	local item = Instance.new("TextLabel")
	item.Name = name
	item.BackgroundTransparency = 1
	item.Text = text or ""
	item.TextColor3 = color or COLORS.cream
	item.TextSize = size or 18
	item.Font = font or Enum.Font.GothamBold
	item.TextWrapped = true
	item.Parent = parent
	return item
end

local function button(parent, name, text, fill, textColor)
	local item = Instance.new("TextButton")
	item.Name = name
	item.Text = text
	item.TextColor3 = textColor or COLORS.white
	item.TextSize = 17
	item.Font = Enum.Font.GothamBold
	item.AutoButtonColor = false
	item.BackgroundColor3 = fill
	item.Parent = parent
	corner(item, 13)
	stroke(item, Color3.new(1, 1, 1), 1.5, 0.72)
	item.MouseEnter:Connect(function()
		TweenService:Create(item, TweenInfo.new(0.12), { BackgroundColor3 = fill:Lerp(Color3.new(1, 1, 1), 0.12) })
			:Play()
	end)
	item.MouseLeave:Connect(function()
		TweenService:Create(item, TweenInfo.new(0.12), { BackgroundColor3 = fill }):Play()
	end)
	return item
end

local function objectiveText(goal)
	local title = goal.type
	if goal.type == "collect" then
		title = LevelData.CandyTypes[goal.candy].name
	elseif goal.type == "score" then
		title = "Score"
	elseif goal.type == "dust" then
		title = "Dust"
	elseif goal.type == "deliver" then
		title = "Parcels"
	elseif goal.type == "crate" then
		title = "Crates"
	end
	return string.format("%s  %d/%d", title, goal.progress, goal.target)
end

local function fitText(item, maximum)
	item.TextScaled = true
	item.TextWrapped = false
	local limit = Instance.new("UITextSizeConstraint")
	limit.MaxTextSize = maximum
	limit.Parent = item
end

function HudView.new(parent, callbacks)
	local self = setmetatable({}, HudView)
	self.callbacks = callbacks or {}

	self.gui = Instance.new("ScreenGui")
	self.gui.Name = "StarbakeHUD"
	self.gui.ResetOnSpawn = false
	self.gui.IgnoreGuiInset = false
	self.gui.DisplayOrder = 20
	self.gui.Parent = parent or Players.LocalPlayer:WaitForChild("PlayerGui")

	local root = Instance.new("Frame")
	root.Name = "HUDRoot"
	root.Size = UDim2.fromScale(1, 1)
	root.BackgroundTransparency = 1
	root.Parent = self.gui
	self.root = root

	local top = Instance.new("Frame")
	top.Name = "TopBar"
	top.AnchorPoint = Vector2.new(0.5, 0)
	top.Position = UDim2.new(0.5, 0, 0, 12)
	top.Size = UDim2.new(0.94, 0, 0, 86)
	top.BackgroundColor3 = COLORS.ink
	top.Parent = root
	corner(top, 20)
	stroke(top, COLORS.yellow, 2, 0.15)
	self.top = top
	local topLimit = Instance.new("UISizeConstraint")
	topLimit.MaxSize = Vector2.new(760, 86)
	topLimit.MinSize = Vector2.new(310, 76)
	topLimit.Parent = top

	local levelCard = Instance.new("Frame")
	levelCard.Name = "LevelCard"
	levelCard.Position = UDim2.new(0, 12, 0, 10)
	levelCard.Size = UDim2.new(0.25, -14, 1, -20)
	levelCard.BackgroundColor3 = COLORS.inkLight
	levelCard.Parent = top
	corner(levelCard, 14)
	self.levelLabel = label(levelCard, "LevelLabel", "LEVEL", 11, COLORS.muted)
	self.levelLabel.Position = UDim2.new(0, 4, 0, 7)
	self.levelLabel.Size = UDim2.new(1, -8, 0, 18)
	self.levelNumber = label(levelCard, "LevelNumber", "1", 27, COLORS.yellow)
	self.levelNumber.Position = UDim2.new(0, 4, 0, 22)
	self.levelNumber.Size = UDim2.new(1, -8, 0, 34)

	local stats = Instance.new("Frame")
	stats.Name = "Stats"
	stats.Position = UDim2.new(0.25, 5, 0, 9)
	stats.Size = UDim2.new(0.54, -8, 1, -18)
	stats.BackgroundTransparency = 1
	stats.Parent = top
	self.scoreLabel = label(stats, "ScoreLabel", "SCORE", 11, COLORS.muted)
	self.scoreLabel.Position = UDim2.new(0, 0, 0, 4)
	self.scoreLabel.Size = UDim2.new(0.55, 0, 0, 18)
	self.movesLabel = label(stats, "MovesLabel", "MOVES", 11, COLORS.muted)
	self.movesLabel.Position = UDim2.new(0.58, 0, 0, 4)
	self.movesLabel.Size = UDim2.new(0.42, 0, 0, 18)
	self.scoreValue = label(stats, "ScoreValue", "0", 23, COLORS.cream)
	self.scoreValue.Position = UDim2.new(0, 0, 0, 24)
	self.scoreValue.Size = UDim2.new(0.55, 0, 0, 35)
	fitText(self.scoreValue, 23)
	self.movesValue = label(stats, "MovesValue", "30", 26, COLORS.yellow)
	self.movesValue.Position = UDim2.new(0.58, 0, 0, 22)
	self.movesValue.Size = UDim2.new(0.42, 0, 0, 38)

	self.pauseButton = button(top, "PauseButton", "Ⅱ", COLORS.pink, COLORS.white)
	self.pauseButton.AnchorPoint = Vector2.new(1, 0.5)
	self.pauseButton.Position = UDim2.new(1, -11, 0.5, 0)
	self.pauseButton.Size = UDim2.fromOffset(48, 48)
	self.pauseButton.TextSize = 22
	self.pauseButton.Activated:Connect(function()
		self:_togglePause()
	end)

	local objective = Instance.new("Frame")
	objective.Name = "ObjectivePanel"
	objective.AnchorPoint = Vector2.new(0.5, 0)
	objective.Position = UDim2.new(0.5, 0, 0, 108)
	objective.Size = UDim2.new(0.9, 0, 0, 74)
	objective.BackgroundColor3 = COLORS.ink
	objective.Parent = root
	corner(objective, 17)
	stroke(objective, COLORS.pink, 1.5, 0.25)
	local objectiveLimit = Instance.new("UISizeConstraint")
	objectiveLimit.MaxSize = Vector2.new(520, 74)
	objectiveLimit.MinSize = Vector2.new(280, 68)
	objectiveLimit.Parent = objective
	self.objectiveTitle = label(objective, "ObjectiveTitle", "", 12, COLORS.muted)
	self.objectiveTitle.Position = UDim2.fromOffset(8, 3)
	self.objectiveTitle.Size = UDim2.new(1, -16, 0, 16)
	fitText(self.objectiveTitle, 12)
	self.goals = {}
	for index = 1, 4 do
		local row = label(objective, "Goal" .. index, "", 15, COLORS.cream)
		fitText(row, 15)
		self.goals[index] = row
	end
	local progressTrack = Instance.new("Frame")
	progressTrack.Name = "ObjectiveProgressTrack"
	progressTrack.Position = UDim2.new(0, 12, 1, -11)
	progressTrack.Size = UDim2.new(1, -24, 0, 5)
	progressTrack.BackgroundColor3 = COLORS.inkLight
	progressTrack.Parent = objective
	corner(progressTrack, 4)
	self.progressFill = Instance.new("Frame")
	self.progressFill.Name = "Fill"
	self.progressFill.Size = UDim2.fromScale(0, 1)
	self.progressFill.BackgroundColor3 = COLORS.green
	self.progressFill.Parent = progressTrack
	corner(self.progressFill, 4)

	local boosterDock = Instance.new("Frame")
	boosterDock.Name = "BoosterDock"
	boosterDock.AnchorPoint = Vector2.new(0.5, 1)
	boosterDock.Position = UDim2.new(0.5, 0, 1, -18)
	boosterDock.Size = UDim2.new(0.92, 0, 0, 68)
	boosterDock.BackgroundColor3 = COLORS.ink
	boosterDock.Parent = root
	corner(boosterDock, 19)
	stroke(boosterDock, COLORS.yellow, 1.5, 0.35)
	local dockLimit = Instance.new("UISizeConstraint")
	dockLimit.MaxSize = Vector2.new(560, 68)
	dockLimit.MinSize = Vector2.new(280, 64)
	dockLimit.Parent = boosterDock
	self.boosterButtons = {}
	for index, info in ipairs(LevelData.Boosters) do
		local id = info.key
		local b = button(boosterDock, "Booster_" .. id, "", COLORS.inkLight, COLORS.cream)
		b.Position = UDim2.new((index - 1) * 0.245, 7, 0, 9)
		b.Size = UDim2.new(0.235, -7, 0, 48)
		b.TextSize = 11
		b.TextWrapped = true
		b:SetAttribute("BoosterId", id)
		b:SetAttribute("BoosterName", info.name)
		b:SetAttribute("UnlockLevel", info.unlockLevel)
		b:SetAttribute("Description", info.description)
		b.Activated:Connect(function()
			if b.Active and self.callbacks.onBooster then
				self.callbacks.onBooster(id)
			end
		end)
		self.boosterButtons[id] = b
	end

	self.pauseOverlay = Instance.new("Frame")
	self.pauseOverlay.Name = "PauseOverlay"
	self.pauseOverlay.Size = UDim2.fromScale(1, 1)
	self.pauseOverlay.BackgroundColor3 = Color3.fromRGB(18, 11, 29)
	self.pauseOverlay.BackgroundTransparency = 0.28
	self.pauseOverlay.Active = true
	self.pauseOverlay.Visible = false
	self.pauseOverlay.ZIndex = 10
	self.pauseOverlay.Parent = root
	local panel = Instance.new("Frame")
	panel.Name = "PausePanel"
	panel.AnchorPoint = Vector2.new(0.5, 0.5)
	panel.Position = UDim2.fromScale(0.5, 0.5)
	panel.Size = UDim2.new(0.82, 0, 0, 250)
	panel.BackgroundColor3 = COLORS.ink
	panel.ZIndex = 11
	panel.Parent = self.pauseOverlay
	corner(panel, 22)
	stroke(panel, COLORS.yellow, 2, 0.12)
	local panelLimit = Instance.new("UISizeConstraint")
	panelLimit.MaxSize = Vector2.new(350, 250)
	panelLimit.MinSize = Vector2.new(270, 250)
	panelLimit.Parent = panel
	local pauseTitle = label(panel, "PauseTitle", "PAUSED", 27, COLORS.yellow)
	pauseTitle.Position = UDim2.new(0, 0, 0, 19)
	pauseTitle.Size = UDim2.new(1, 0, 0, 42)
	pauseTitle.ZIndex = 12
	local resumeButton = button(panel, "ResumeButton", "Keep playing", COLORS.green)
	resumeButton.Position = UDim2.new(0.12, 0, 0, 82)
	resumeButton.Size = UDim2.new(0.76, 0, 0, 48)
	resumeButton.ZIndex = 12
	resumeButton.Activated:Connect(function()
		self:_setPaused(false)
	end)
	local restartButton = button(panel, "RestartButton", "Restart level", COLORS.pink)
	restartButton.Position = UDim2.new(0.12, 0, 0, 151)
	restartButton.Size = UDim2.new(0.76, 0, 0, 48)
	restartButton.ZIndex = 12
	restartButton.Activated:Connect(function()
		if self.pauseOverlay.Visible and self.callbacks.onRestart then
			self.callbacks.onRestart()
		end
	end)
	self.endPanel = Instance.new("Frame")
	self.endPanel.Name = "LevelResult"
	self.endPanel.AnchorPoint = Vector2.new(0.5, 0.5)
	self.endPanel.Position = UDim2.fromScale(0.5, 0.5)
	self.endPanel.Size = UDim2.new(0.84, 0, 0, 174)
	self.endPanel.BackgroundColor3 = COLORS.ink
	self.endPanel.Visible = false
	self.endPanel.ZIndex = 20
	self.endPanel.Parent = root
	corner(self.endPanel, 22)
	stroke(self.endPanel, COLORS.yellow, 2, 0.08)
	local endLimit = Instance.new("UISizeConstraint")
	endLimit.MaxSize = Vector2.new(370, 216)
	endLimit.MinSize = Vector2.new(280, 174)
	endLimit.Parent = self.endPanel
	self.endTitle = label(self.endPanel, "ResultTitle", "SWEET!", 26, COLORS.yellow)
	fitText(self.endTitle, 26)
	self.endTitle.Position = UDim2.new(0, 8, 0, 21)
	self.endTitle.Size = UDim2.new(1, -16, 0, 40)
	self.endTitle.ZIndex = 21
	self.endDetail = label(self.endPanel, "ResultDetail", "Level complete", 14, COLORS.cream)
	self.endDetail.Position = UDim2.new(0, 8, 0, 60)
	self.endDetail.Size = UDim2.new(1, -16, 0, 24)
	self.endDetail.ZIndex = 21
	self.endButton = button(self.endPanel, "ResultButton", "Continue", COLORS.green)
	self.endButton.Position = UDim2.new(0.12, 0, 0, 102)
	self.endButton.Size = UDim2.new(0.76, 0, 0, 48)
	self.endButton.ZIndex = 21
	self.endButton.Activated:Connect(function()
		if not self.endPanel.Visible then
			return
		end
		if self.advance then
			self.callbacks.onNextLevel()
		elseif self.callbacks.onRestart then
			self.callbacks.onRestart()
		end
	end)
	self.rescue = button(self.endPanel, "ExtraBatch", "Extra Batch  +5 moves", COLORS.blue, COLORS.ink)
	self.rescue.Position = UDim2.new(0.12, 0, 0, 92)
	self.rescue.Size = UDim2.new(0.76, 0, 0, 42)
	self.rescue.ZIndex = 21
	self.rescue.Activated:Connect(function()
		if self.endPanel.Visible and self.rescue.Visible then
			self.callbacks.onBooster("extra_batch")
		end
	end)

	local footer = label(root, "FooterHint", "Match 3 or more candies!", 12, COLORS.muted)
	footer.AnchorPoint = Vector2.new(0.5, 1)
	footer.Position = UDim2.new(0.5, 0, 1, -91)
	footer.Size = UDim2.new(0.8, 0, 0, 18)
	self.footer = footer
	return self
end

function HudView:_setPaused(paused, notify)
	self.pauseOverlay.Visible = paused
	self.pauseButton.Text = paused and "×" or "Ⅱ"
	local callback = if paused then self.callbacks.onPause else self.callbacks.onResume
	if notify ~= false and callback then
		callback(paused)
	end
end

function HudView:_togglePause()
	if self.pauseButton.Active then
		self:_setPaused(true)
	end
end

function HudView:update(state)
	local playing = state.status == "playing"
	local won = state.status == "won"
	local paused = playing and state.paused
	self:_setPaused(paused, false)
	self.pauseButton.Active = playing and not paused
	self.pauseButton.Selectable = self.pauseButton.Active
	self.pauseButton.Visible = playing
	self.levelNumber.Text = tostring(state.levelIndex)
	self.scoreValue.Text = tostring(state.score)
	self.movesValue.Text = tostring(state.moves)
	self.movesValue.TextColor3 = if state.moves <= 5 then COLORS.pink else COLORS.yellow

	self.objectiveTitle.Text = string.upper(state.levelName or "Level goals")
	local count = #state.objectives
	local columns = if count > 1 then 2 else 1
	local height = if count > 2 then 21 else 42
	local progress = 0
	for index, row in ipairs(self.goals) do
		local goal = state.objectives[index]
		row.Visible = goal ~= nil
		if goal then
			row.Position =
				UDim2.new(((index - 1) % columns) / columns, 6, 0, 19 + math.floor((index - 1) / columns) * height)
			row.Size = UDim2.new(1 / columns, -12, 0, height)
			row.Text = objectiveText(goal)
			row.TextColor3 = if goal.complete then COLORS.green else COLORS.cream
			progress += math.clamp(goal.progress / goal.target, 0, 1)
		end
	end
	self.progressFill.Size = UDim2.fromScale(progress / math.max(count, 1), 1)

	local rescue = false
	for _, info in ipairs(LevelData.Boosters) do
		local id = info.key
		local b = self.boosterButtons[id]
		local stock = state.boosters[id] or 0
		local locked = state.levelIndex < info.unlockLevel
		local available = not locked and stock > 0 and self.callbacks.onBooster ~= nil
		if id == "extra_batch" then
			rescue = available and state.status == "lost" and state.reason == "outOfMoves"
		end
		b.Text = info.name .. "\n" .. (if locked then "Lv. " .. info.unlockLevel else ICONS[id] .. "  ×" .. stock)
		b.Active = playing and not paused and available
		b.Selectable = b.Active
		b.TextColor3 = if b.Active then COLORS.cream else COLORS.muted
		b.BackgroundTransparency = if b.Active then 0 else 0.48
	end

	self.endPanel.Visible = not playing
	self.rescue.Visible = rescue
	self.advance = won and state.levelIndex < state.levelCount and self.callbacks.onNextLevel ~= nil
	if playing then
		self.footer.Text = "Swap neighbours to match 3 or more"
		return
	end
	self.endPanel.Size = UDim2.new(0.84, 0, 0, if rescue then 216 else 174)
	self.endButton.Position = UDim2.new(0.12, 0, 0, if rescue then 148 else 102)
	if won then
		local final = state.levelIndex >= state.levelCount
		self.endTitle.Text = if final then "ALL LEVELS CLEAR!" else "LEVEL CLEAR!"
		self.endDetail.Text = string.rep("★", state.stars) .. "   " .. state.score .. " points"
		self.endButton.Text = if self.advance then "Next level" else "Replay level"
		self.footer.Text = if final then "Starbake complete!" else "Level complete!"
	else
		self.endTitle.Text = if state.reason == "noMoves" then "NO VALID SWAPS" else "OUT OF MOVES"
		self.endDetail.Text = "Level " .. state.levelIndex .. "   •   " .. state.score .. " points"
		self.endButton.Text = "Try again"
		self.footer.Text = if rescue then "Use Extra Batch to keep playing" else "Restart to try again"
	end
end

function HudView:setState(state)
	self:update(state)
end

function HudView:destroy()
	if self.gui then
		self.gui:Destroy()
	end
end

return HudView
