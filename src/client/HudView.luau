-- Candy Crush style HUD. Presentation only; gameplay actions are supplied as callbacks.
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

local BOOSTER_INFO = {
	tongs = { icon = "✦", shortName = "Tongs", unlockLevel = 3, description = "Pluck a piece or weaken a crate" },
	slingshot = { icon = "➶", shortName = "Shot", unlockLevel = 6, description = "Make a free neighbour swap" },
	whisk = { icon = "⟳", shortName = "Whisk", unlockLevel = 9, description = "Shuffle loose pieces" },
	extra_batch = { icon = "+5", shortName = "Moves", unlockLevel = 12, description = "Add five moves" },
}

local CANDY_NAMES = {
	[1] = "Moon Mint",
	[2] = "Comet Toffee",
	[3] = "Nova Berry",
	[4] = "Ring Nougat",
	[5] = "Planet Plum",
	[6] = "Meteor Cocoa",
}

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

local function formatNumber(value)
	local number = tonumber(value) or 0
	if number >= 1000000 then
		return string.format("%.1fM", number / 1000000)
	elseif number >= 10000 then
		return string.format("%.1fK", number / 1000)
	end
	return tostring(math.floor(number))
end

local function objectiveRows(state)
	local objectives = state.objectives or state.goals or state.objective
	if type(objectives) ~= "table" then
		return {}
	end
	if objectives.kind or objectives.type or objectives.name then
		return { objectives }
	end
	return objectives
end

local function objectiveText(objective)
	if type(objective) == "string" then
		return objective
	end
	local title = objective.label
		or objective.title
		or objective.name
		or objective.kind
		or objective.type
		or "Collect candies"
	if not objective.label and not objective.title and not objective.name then
		local kind = objective.kind or objective.type
		local names = { score = "Score", dust = "Clear dust", deliver = "Deliver parcels", collect = "Collect" }
		title = names[kind] or title
		if kind == "collect" and objective.candy then
			title ..= " " .. (CANDY_NAMES[objective.candy] or ("candy " .. tostring(objective.candy)))
		end
	end
	local current = tonumber(objective.current or objective.progress or objective.collected) or 0
	local target = tonumber(objective.target or objective.required or objective.total)
	if target then
		return string.format("%s  %d / %d", tostring(title), current, target)
	end
	return tostring(title)
end

local function objectiveProgress(objective)
	if type(objective) ~= "table" then
		return 0
	end
	local current = tonumber(objective.current or objective.progress or objective.collected) or 0
	local target = tonumber(objective.target or objective.required or objective.total) or 0
	if target <= 0 then
		return 0
	end
	return math.clamp(current / target, 0, 1)
end

function HudView.new(parent, callbacks)
	local self = setmetatable({}, HudView)
	self.callbacks = callbacks or {}
	self.state = {}
	self.gui = Instance.new("ScreenGui")
	self.gui.Name = "CandyCrushHUD"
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
	local goalBadge = label(objective, "GoalBadge", "★", 24, COLORS.yellow)
	goalBadge.Position = UDim2.new(0, 12, 0, 8)
	goalBadge.Size = UDim2.fromOffset(38, 40)
	self.objectiveTitle = label(objective, "ObjectiveTitle", "LEVEL OBJECTIVE", 10, COLORS.muted)
	self.objectiveTitle.TextXAlignment = Enum.TextXAlignment.Left
	self.objectiveTitle.Position = UDim2.new(0, 54, 0, 7)
	self.objectiveTitle.Size = UDim2.new(1, -66, 0, 17)
	self.objectiveText = label(objective, "ObjectiveText", "Collect the candies!", 16, COLORS.cream)
	self.objectiveText.TextXAlignment = Enum.TextXAlignment.Left
	self.objectiveText.Position = UDim2.new(0, 54, 0, 24)
	self.objectiveText.Size = UDim2.new(1, -70, 0, 22)
	local progressTrack = Instance.new("Frame")
	progressTrack.Name = "ObjectiveProgressTrack"
	progressTrack.Position = UDim2.new(0, 54, 1, -15)
	progressTrack.Size = UDim2.new(1, -70, 0, 6)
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
	local boosters = {
		{ id = "tongs", icon = BOOSTER_INFO.tongs.icon, shortName = BOOSTER_INFO.tongs.shortName, name = "Star Tongs" },
		{
			id = "slingshot",
			icon = BOOSTER_INFO.slingshot.icon,
			shortName = BOOSTER_INFO.slingshot.shortName,
			name = "Slingshot",
		},
		{
			id = "whisk",
			icon = BOOSTER_INFO.whisk.icon,
			shortName = BOOSTER_INFO.whisk.shortName,
			name = "Cosmic Whisk",
		},
		{
			id = "extra_batch",
			icon = BOOSTER_INFO.extra_batch.icon,
			shortName = BOOSTER_INFO.extra_batch.shortName,
			name = "Extra Batch",
		},
	}
	for index, info in ipairs(boosters) do
		local b = button(boosterDock, "Booster_" .. info.id, info.icon, COLORS.inkLight, COLORS.cream)
		b.Position = UDim2.new((index - 1) * 0.245, 7, 0, 9)
		b.Size = UDim2.new(0.235, -7, 0, 48)
		b.TextSize = 11
		b:SetAttribute("BoosterId", info.id)
		b:SetAttribute("BoosterName", info.name)
		b:SetAttribute("UnlockLevel", BOOSTER_INFO[info.id].unlockLevel)
		b:SetAttribute("Description", BOOSTER_INFO[info.id].description)
		b.Activated:Connect(function()
			local available = self.state.boosters
			local count = type(available) == "table" and available[info.id]
			local currentLevel = tonumber(self.state.levelIndex or self.state.level) or 1
			if currentLevel < BOOSTER_INFO[info.id].unlockLevel then
				return
			end
			if count == false or tonumber(count) == nil or tonumber(count) <= 0 then
				return
			end
			local callback = self.callbacks.onBooster or self.callbacks.useBooster
			if callback then
				callback(info.id)
			end
		end)
		self.boosterButtons[info.id] = b
	end

	self.pauseOverlay = Instance.new("Frame")
	self.pauseOverlay.Name = "PauseOverlay"
	self.pauseOverlay.Size = UDim2.fromScale(1, 1)
	self.pauseOverlay.BackgroundColor3 = Color3.fromRGB(18, 11, 29)
	self.pauseOverlay.BackgroundTransparency = 0.28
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
	restartButton.Position = UDim2.new(0.12, 0, 0, 142)
	restartButton.Size = UDim2.new(0.76, 0, 0, 42)
	restartButton.ZIndex = 12
	restartButton.Activated:Connect(function()
		self:_setPaused(false)
		if self.callbacks.onRestart then
			self.callbacks.onRestart()
		end
	end)
	local quitButton = button(panel, "QuitButton", "Back to map", COLORS.inkLight, COLORS.cream)
	quitButton.Position = UDim2.new(0.12, 0, 0, 193)
	quitButton.Size = UDim2.new(0.76, 0, 0, 38)
	quitButton.ZIndex = 12
	quitButton.Activated:Connect(function()
		self:_setPaused(false)
		if self.callbacks.onQuit then
			self.callbacks.onQuit()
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
	endLimit.MaxSize = Vector2.new(370, 174)
	endLimit.MinSize = Vector2.new(280, 174)
	endLimit.Parent = self.endPanel
	self.endTitle = label(self.endPanel, "ResultTitle", "SWEET!", 26, COLORS.yellow)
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
		if self.endPanel:GetAttribute("Won") and not self.endPanel:GetAttribute("FinalLevel") then
			if self.callbacks.onNextLevel then
				self.callbacks.onNextLevel()
			end
		else
			if self.callbacks.onRestart then
				self.callbacks.onRestart()
			end
		end
		self.endPanel.Visible = false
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
	local callback = paused and self.callbacks.onPause or self.callbacks.onResume
	if notify ~= false and callback then
		callback(paused)
	end
end

function HudView:_togglePause()
	self:_setPaused(not self.pauseOverlay.Visible, true)
end

function HudView:update(state)
	state = state or {}
	self.state = state
	local level = state.level or state.levelNumber or 1
	if type(level) == "table" then
		self.levelNumber.Text = tostring(level.id or level.number or 1)
		self.levelLabel.Text = string.upper(level.name or "LEVEL")
	else
		self.levelNumber.Text = tostring(level)
		self.levelLabel.Text = string.upper(state.levelName or "LEVEL")
	end
	self.scoreValue.Text = formatNumber(state.score or 0)
	self.movesValue.Text = tostring(state.moves or state.movesRemaining or 0)
	local moves = tonumber(state.moves or state.movesRemaining) or 0
	self.movesValue.TextColor3 = moves <= 5 and COLORS.pink or COLORS.yellow

	local objectives = objectiveRows(state)
	if #objectives == 0 then
		self.objectiveText.Text = "Complete the level objective!"
		self.progressFill.Size = UDim2.fromScale(0, 1)
	elseif #objectives == 1 then
		self.objectiveText.Text = objectiveText(objectives[1])
		self.progressFill.Size = UDim2.fromScale(objectiveProgress(objectives[1]), 1)
	else
		local parts = {}
		local progress = 0
		for _, item in ipairs(objectives) do
			table.insert(parts, objectiveText(item))
			progress += objectiveProgress(item)
		end
		self.objectiveText.Text = table.concat(parts, "  •  ")
		self.progressFill.Size = UDim2.fromScale(math.clamp(progress / #objectives, 0, 1), 1)
	end

	for id, boosterButton in pairs(self.boosterButtons) do
		local count = type(state.boosters) == "table" and state.boosters[id]
		local info = BOOSTER_INFO[id]
		local currentLevel = tonumber(state.levelIndex or state.level) or 1
		local locked = currentLevel < info.unlockLevel
		local unavailable = locked or count == false or tonumber(count) == nil or tonumber(count) <= 0
		local countText = if locked then "LOCK" else tostring(math.max(0, tonumber(count) or 0))
		boosterButton.Text = (if locked then "🔒" else info.icon) .. "\n" .. info.shortName .. " " .. countText
		boosterButton.TextColor3 = if unavailable then COLORS.muted else COLORS.cream
		boosterButton.BackgroundTransparency = if unavailable then 0.48 else 0
		boosterButton.Active = not unavailable
		boosterButton.Selectable = not unavailable
	end
	if state.paused ~= nil and state.paused ~= self.pauseOverlay.Visible then
		self:_setPaused(state.paused, false)
	end
	if state.status == "won" or state.won then
		self.footer.Text = "Sweet! Level complete!"
		self.endTitle.Text = "SWEET!"
		local stars = tonumber(state.stars) or 0
		local starText = if stars > 0 then string.rep("★", stars) else "★"
		local levelIndex = tonumber(state.levelIndex or state.level) or 1
		local levelCount = tonumber(state.levelCount)
		local finalLevel = levelCount ~= nil and levelIndex >= levelCount
		self.endDetail.Text = starText .. "  " .. formatNumber(state.score or 0) .. " points"
		self.endButton.Text = if finalLevel then "Play again" else "Next level"
		self.endPanel:SetAttribute("Won", true)
		self.endPanel:SetAttribute("FinalLevel", finalLevel)
		self.endPanel.Visible = true
	elseif state.status == "lost" or state.gameOver then
		self.footer.Text = "Out of moves! Try again."
		self.endTitle.Text = "OH NO!"
		self.endDetail.Text = "Out of moves. Give it another go!"
		self.endButton.Text = "Try again"
		self.endPanel:SetAttribute("Won", false)
		self.endPanel:SetAttribute("FinalLevel", false)
		self.endPanel.Visible = true
	else
		self.footer.Text = "Match 3 or more candies!"
		self.endPanel.Visible = false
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
