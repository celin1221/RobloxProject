--[[
	RewardPopupClient (StarterGui/RewardPopupGui/RewardPopupClient)
	HUD rapido e minimalista global de ganhos/drops de batalha.
	Aparece apos vitorias (Torre Infinita a cada andar, Torre Classica, Ginasios,
	Refugio/Selvagem, Raid Global e PvP) e fecha com 1 clique em qualquer lugar.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local gui = script.Parent
local Remotes = ReplicatedStorage:WaitForChild("Remotes")
local ShowRewardPopup = Remotes:WaitForChild("ShowRewardPopup")
local RewardPopupAck = Remotes:WaitForChild("RewardPopupAck")

local UI = require(ReplicatedStorage:WaitForChild("UI"))
local T = UI.Theme

gui.DisplayOrder = 48
local canvas = UI.screen(gui)

-- Backdrop clicavel em tela cheia (1 clique em qualquer lugar fecha o HUD)
local backdrop = Instance.new("TextButton")
backdrop.Name = "DismissBackdrop"
backdrop.Size = UDim2.fromScale(1, 1)
backdrop.Position = UDim2.fromScale(0, 0)
backdrop.BackgroundColor3 = Color3.fromRGB(7, 10, 26)
backdrop.BackgroundTransparency = 0.44
backdrop.BorderSizePixel = 0
backdrop.AutoButtonColor = false
backdrop.Text = ""
backdrop.Visible = false
backdrop.ZIndex = 1
backdrop.Parent = canvas

local card, cardFace = UI.panel(backdrop, {
	Name = "RewardCard",
	Size = UDim2.fromScale(0.56, 0.48),
	Position = UDim2.fromScale(0.5, 0.5),
	AnchorPoint = Vector2.new(0.5, 0.5),
	MaxSize = Vector2.new(660, 360),
	MinSize = Vector2.new(300, 210),
	Color = "panel",
	Corner = 0.08,
	StrokeColor = T.Palette.gold,
	StrokeMult = 1.35,
	ZIndex = 2,
})
local cardScale = Instance.new("UIScale")
cardScale.Scale = 1
cardScale.Parent = card

local headerPanel, headerFace = UI.panel(cardFace, {
	Name = "Header",
	Size = UDim2.fromScale(0.94, 0.17),
	Position = UDim2.fromScale(0.5, 0.045),
	AnchorPoint = Vector2.new(0.5, 0),
	Color = "purple",
	Corner = 0.28,
	Shadow = false,
	ZIndex = 3,
})
local titleLbl = UI.text(headerFace, "GANHOS DA BATALHA", {
	Name = "Title",
	Size = UDim2.fromScale(0.94, 0.82),
	Position = UDim2.fromScale(0.03, 0.09),
	Role = "Heading",
	Color = "onDark",
	ZIndex = 4,
})
local subLbl = UI.text(cardFace, "", {
	Name = "Subtitle",
	Size = UDim2.fromScale(0.92, 0.08),
	Position = UDim2.fromScale(0.5, 0.225),
	AnchorPoint = Vector2.new(0.5, 0),
	Role = "Small",
	Color = "inkSoft",
	StrokeMult = 0.4,
	ZIndex = 3,
})

local gridScroll = UI.scroll(cardFace, {
	Name = "ItemsList",
	Size = UDim2.fromScale(0.94, 0.54),
	Position = UDim2.fromScale(0.03, 0.315),
	Gap = 0.025,
	Flat = true,
	ZIndex = 3,
})
-- Substitui o UIListLayout padrao por UIGridLayout para mostrar chips lado a lado
do
	local oldList = gridScroll:FindFirstChildOfClass("UIListLayout")
	if oldList then
		oldList:Destroy()
	end
	local grid = Instance.new("UIGridLayout")
	grid.Name = "Grid"
	grid.CellSize = UDim2.new(0.485, 0, 0, 52)
	grid.CellPadding = UDim2.new(0.03, 0, 0, 8)
	grid.HorizontalAlignment = Enum.HorizontalAlignment.Center
	grid.SortOrder = Enum.SortOrder.LayoutOrder
	grid.Parent = gridScroll
	grid:GetPropertyChangedSignal("AbsoluteContentSize"):Connect(function()
		gridScroll.CanvasSize = UDim2.fromOffset(0, grid.AbsoluteContentSize.Y + 8)
	end)
end

local hintLbl = UI.text(cardFace, "Clique em qualquer lugar para fechar", {
	Name = "DismissHint",
	Size = UDim2.fromScale(0.92, 0.085),
	Position = UDim2.fromScale(0.5, 0.965),
	AnchorPoint = Vector2.new(0.5, 1),
	Role = "Small",
	Color = "gold",
	StrokeMult = 0.45,
	ZIndex = 3,
})

local queue = {}
local activePayload = nil
local openAt = 0
local dismissBusy = false

local showNext

local function dismissActive(action: string?)
	if not activePayload or dismissBusy then
		return
	end
	if os.clock() - openAt < 0.22 then
		return
	end
	dismissBusy = true
	local donePayload = activePayload
	activePayload = nil
	local act = if typeof(action) == "string" then action else "Continue"
	UI.play("click")
	backdrop.Visible = false
	if donePayload.WaitClick and donePayload.Id then
		RewardPopupAck:FireServer(donePayload.Id, act)
	end
	dismissBusy = false
	if #queue > 0 then
		task.defer(showNext)
	end
end

local pausePopupBtn = UI.button(cardFace, {
	Name = "PausePopupBtn",
	Text = "PAUSAR E SAIR",
	Color = "orange",
	Role = "Small",
	Size = UDim2.fromScale(0.38, 0.115),
	Position = UDim2.fromScale(0.5, 0.865),
	AnchorPoint = Vector2.new(0.5, 1),
	Corner = 0.30,
	Shadow = false,
	Visible = false,
	ZIndex = 12,
	OnClick = function()
		dismissActive("Pause")
	end,
})

showNext = function()
	if activePayload or #queue == 0 then
		return
	end
	local payload = table.remove(queue, 1)
	if typeof(payload) ~= "table" or typeof(payload.Items) ~= "table" or #payload.Items == 0 then
		if #queue > 0 then
			showNext()
		end
		return
	end
	activePayload = payload
	openAt = os.clock()

	local accent = payload.Accent or "purple"
	UI.paint(headerPanel, accent)
	titleLbl.Text = tostring(payload.Title or "GANHOS DA BATALHA")
	local sub = tostring(payload.Subtitle or "")
	subLbl.Text = sub
	subLbl.Visible = sub ~= ""
	hintLbl.Text = tostring(payload.Hint or "Clique em qualquer lugar para fechar")
	local showPause = payload.ShowPause == true
	pausePopupBtn.Visible = showPause
	gridScroll.Size = if showPause then UDim2.fromScale(0.94, 0.42) else UDim2.fromScale(0.94, 0.54)

	-- Limpa chips anteriores (mantendo o UIGridLayout)
	for _, ch in ipairs(gridScroll:GetChildren()) do
		if ch:IsA("GuiObject") then
			ch:Destroy()
		end
	end

	local grid = gridScroll:FindFirstChildOfClass("UIGridLayout")
	local count = #payload.Items
	if grid then
		if count == 1 then
			grid.CellSize = UDim2.new(0.86, 0, 0, 58)
		elseif count <= 4 then
			grid.CellSize = UDim2.new(0.485, 0, 0, 56)
		else
			grid.CellSize = UDim2.new(0.485, 0, 0, 48)
		end
	end

	for idx, item in ipairs(payload.Items) do
		local tone = item.Tone or "panelAlt"
		local chip, cface = UI.panel(gridScroll, {
			Name = "Reward_" .. idx,
			Class = "TextButton",
			Color = tone,
			Corner = 0.24,
			Shadow = false,
			LayoutOrder = idx,
			ZIndex = 4,
		})
		UI.icon(cface, item.Icon or "sparkle", {
			Name = "Icon",
			Size = UDim2.fromScale(0.18, 0.78),
			Position = UDim2.fromScale(0.04, 0.5),
			AnchorPoint = Vector2.new(0, 0.5),
			AspectAxis = Enum.DominantAxis.Height,
			ZIndex = 5,
		})
		local hasTag = typeof(item.Tag) == "string" and item.Tag ~= ""
		UI.text(cface, tostring(item.Label or ""), {
			Name = "Label",
			Size = UDim2.fromScale(if hasTag then 0.52 else 0.74, 0.78),
			Position = UDim2.fromScale(0.22, 0.11),
			Role = "Small",
			Color = "onDark",
			AlignX = Enum.TextXAlignment.Left,
			Wrap = true,
			StrokeMult = 0.45,
			ZIndex = 5,
		})
		if hasTag then
			UI.chip(cface, item.Tag, "slot", {
				Name = "Tag",
				Size = UDim2.fromScale(0.22, 0.48),
				Position = UDim2.fromScale(0.97, 0.5),
				AnchorPoint = Vector2.new(1, 0.5),
				ZIndex = 5,
			})
		end
		chip.Activated:Connect(function()
			dismissActive("Continue")
		end)
	end

	backdrop.Visible = true
	cardScale.Scale = 0.80
	TweenService:Create(cardScale, TweenInfo.new(0.22, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()
	UI.play("reward")
end

backdrop.Activated:Connect(function()
	dismissActive("Continue")
end)

UserInputService.InputBegan:Connect(function(input, gp)
	if not activePayload or gp then
		return
	end
	if input.KeyCode == Enum.KeyCode.Space or input.KeyCode == Enum.KeyCode.Return or input.KeyCode == Enum.KeyCode.E then
		dismissActive("Continue")
	end
end)

ShowRewardPopup.OnClientEvent:Connect(function(payload)
	if typeof(payload) ~= "table" then
		return
	end
	table.insert(queue, payload)
	if not activePayload then
		showNext()
	end
end)
