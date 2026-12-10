--[[
	EquipeClient (GDD secao 10 - tela de Equipe)
	- Em cima: os 6 espacos do time (mesmos cartoes 3D da barra, maiores). Embaixo: a colecao em grade com rolagem,
	  selo "No time" em quem ja esta no time. Filtros por raridade e tipo; ordem por raridade, nivel ou mais recente.
	- Trocar: tocar no espaco e depois no personagem (ou o contrario), ou arrastar da colecao para o espaco
	  (segurar 0,3 s e arrastar). Arrastar entre espacos troca a ordem; o 1o espaco entra primeiro na batalha.
	- Remover: tocar no espaco e no botao vermelho. Minimo de 1 personagem.
	- Tudo vai ao servidor pelo RemoteEvent SetTeam; a tela so mostra o time que o servidor confirmou.
	- Desempenho: a grade so cria os cartoes que aparecem na rolagem (reaproveita os que saem); ao fechar,
	  os modelos da grade sao apagados. Nada gira aqui (o giro fica so na barra).
]]
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local GuiService = game:GetService("GuiService")

local player = Players.LocalPlayer
local gui = script.Parent
local Remotes = ReplicatedStorage:WaitForChild("Remotes")
local Data = ReplicatedStorage:WaitForChild("Data")
local Characters = require(Data:WaitForChild("Characters"))
local Progression = require(Data:WaitForChild("Progression"))
local Summon = require(Data:WaitForChild("Summon"))
local Benefits = require(Data:WaitForChild("Benefits"))
local Genetics = require(Data:WaitForChild("Genetics"))
local Tower = require(Data:WaitForChild("Tower"))
local CharacterFilter = require(ReplicatedStorage:WaitForChild("CharacterFilter"))
local UI = require(ReplicatedStorage:WaitForChild("UI"))
local TeamCards = require(ReplicatedStorage:WaitForChild("TeamCards"))
local T = UI.Theme

local MAX = 6

local profile = nil
local selectedSlot, pickedUid = nil, nil
local picker = nil -- modo seletor visual para maquinas/base/mochila (UI.pickCharacter)
local pickerUid = nil
local pickerBusy = false
local sellMode = false
local sellSelected: { [string]: boolean } = {}
local sellBusy = false
local favMode = false
local favPending: { [string]: boolean } = {}

local canvas = UI.screen(gui)
gui.DisplayOrder = 8

local onWindowClose
local win = UI.window(canvas, {
	Name = "EquipeWindow",
	Title = "EQUIPE",
	Icon = "team",
	HeaderColor = "blue",
	Size = UDim2.fromScale(0.92, 0.88),
	MaxSize = Vector2.new(1120, 580),
	OnClose = function(silent)
		if onWindowClose then
			onWindowClose(silent)
		end
	end,
})
local body = win.Body

local function applyHeader(title: string, color: string, iconName: string, borderColor: Color3?)
	win.Title.Text = title
	UI.paint(win.Header, color)
	local hi = win.Header:FindFirstChild("Icon")
	if hi and hi:IsA("ImageLabel") then
		UI.setIcon(hi, iconName)
	end
	local pFace = win.Panel and win.Panel:FindFirstChild("Face")
	local st = pFace and pFace:FindFirstChildOfClass("UIStroke")
	if st then
		st.Color = borderColor or T.Outline
	end
end

-- topo (modo seletor): barra contextual com Voltar, resumo do personagem e botao da funcao
local pickerBar, pickerFace = UI.panel(body, { Name = "PickerBar", Color = "slot", Corner = 0.22, Shadow = false, Visible = false, ZIndex = 4 })
local onPickerBack, onPickerConfirm
local pickerBackBtn = UI.button(pickerFace, {
	Name = "PickerBack", Text = "VOLTAR", Color = "grey", Role = "Small", Corner = 0.28, ZIndex = 5,
	OnClick = function()
		if onPickerBack then
			onPickerBack()
		end
	end,
})
local pickerInfo = UI.text(pickerFace, "", { Name = "PickerInfo", Role = "Small", Rich = true, AlignX = Enum.TextXAlignment.Left, StrokeMult = 0.45, ZIndex = 5 })
local pickerActionBtn = UI.button(pickerFace, {
	Name = "PickerConfirm", Text = "SELECIONAR", Color = "green", Role = "Small", Corner = 0.28, Sound = false, ZIndex = 5,
	OnClick = function()
		if onPickerConfirm then
			onPickerConfirm()
		end
	end,
})

-- topo (modo vender): barra contextual vermelha para selecionar multiplos e vender nao-favoritos
local sellBar, sellBarFace = UI.panel(body, { Name = "SellModeBar", Color = "slot", Corner = 0.22, Shadow = false, StrokeColor = T.Palette.red, StrokeMult = 1.1, Visible = false, ZIndex = 4 })
local onExitSellMode, onSellSelected, onOpenSellAllModal
local sellBackBtn = UI.button(sellBarFace, {
	Name = "SellBack", Text = "VOLTAR", Color = "grey", Role = "Small", Corner = 0.28, ZIndex = 5,
	OnClick = function()
		if onExitSellMode then
			onExitSellMode()
		end
	end,
})
local sellInfoLbl = UI.text(sellBarFace, "", { Name = "SellInfo", Role = "Small", Rich = true, AlignX = Enum.TextXAlignment.Left, StrokeMult = 0.45, ZIndex = 5 })
sellInfoLbl.TextWrapped = false
local sellSelectedBtn = UI.button(sellBarFace, {
	Name = "SellSelectedBtn", Text = "VENDER (0)", Icon = "coin", Layout = "row", Color = "red", Role = "Small", Corner = 0.28, Sound = false, ZIndex = 5,
	OnClick = function()
		if onSellSelected then
			onSellSelected()
		end
	end,
})
local sellAllUnfavBtn = UI.button(sellBarFace, {
	Name = "SellAllUnfavBtn", Text = "N\u{c3}O-FAV (0)", Icon = "coin", Layout = "row", Color = "orange", Role = "Small", Corner = 0.28, Sound = false, ZIndex = 5,
	OnClick = function()
		if onOpenSellAllModal then
			onOpenSellAllModal()
		end
	end,
})
for _, sb in ipairs({ sellBackBtn, sellSelectedBtn, sellAllUnfavBtn }) do
	local sc = sb:FindFirstChildOfClass("UISizeConstraint")
	if sc then
		sc.MinSize = Vector2.new(60, 36)
	end
end

-- topo (modo favoritar): barra contextual roxa para marcar/desmarcar favoritos rapidamente com 1 toque
local favBar, favBarFace = UI.panel(body, { Name = "FavModeBar", Color = "slot", Corner = 0.22, Shadow = false, StrokeColor = T.Palette.purple, StrokeMult = 1.1, Visible = false, ZIndex = 4 })
local onExitFavMode
local favBackBtn = UI.button(favBarFace, {
	Name = "FavBack", Text = "VOLTAR", Color = "grey", Role = "Small", Corner = 0.28, ZIndex = 5,
	OnClick = function()
		if onExitFavMode then
			onExitFavMode()
		end
	end,
})
local favInfoLbl = UI.text(favBarFace, "", { Name = "FavInfo", Role = "Small", Rich = true, AlignX = Enum.TextXAlignment.Left, StrokeMult = 0.45, ZIndex = 5 })
favInfoLbl.TextWrapped = false
local favDoneBtn = UI.button(favBarFace, {
	Name = "FavDoneBtn", Text = "CONCLUIR", Icon = "tick", Layout = "row", Color = "green", Role = "Small", Corner = 0.28, ZIndex = 5,
	OnClick = function()
		if onExitFavMode then
			onExitFavMode()
		end
	end,
})
for _, fb in ipairs({ favBackBtn, favDoneBtn }) do
	local fc = fb:FindFirstChildOfClass("UISizeConstraint")
	if fc then
		fc.MinSize = Vector2.new(64, 36)
	end
end

-- Modal de confirmacao de venda em lote dentro do proprio HUD de Equipe
local sellAllOverlay = Instance.new("TextButton")
sellAllOverlay.Name = "EquipeSellAllModal"
sellAllOverlay.Size = UDim2.fromScale(1, 1)
sellAllOverlay.BackgroundColor3 = Color3.fromRGB(6, 8, 22)
sellAllOverlay.BackgroundTransparency = 0.3
sellAllOverlay.Text = ""
sellAllOverlay.AutoButtonColor = false
sellAllOverlay.Visible = false
sellAllOverlay.ZIndex = 30
sellAllOverlay.Parent = body
UI.corner(sellAllOverlay, 0.04)

local sellModalCard, sellModalFace = UI.panel(sellAllOverlay, {
	Name = "Card",
	Size = UDim2.fromScale(0.80, 0.84),
	Position = UDim2.fromScale(0.5, 0.5),
	AnchorPoint = Vector2.new(0.5, 0.5),
	MaxSize = Vector2.new(540, 310),
	Color = "panel",
	Corner = 0.09,
	ZIndex = 31,
})
UI.stroke(sellModalFace, T.Palette.red, 1.35)
UI.icon(sellModalFace, "coin", {
	Name = "Icon",
	Size = UDim2.fromScale(0.11, 0.14),
	Position = UDim2.fromScale(0.04, 0.04),
	AspectAxis = Enum.DominantAxis.Height,
	ZIndex = 32,
})
UI.text(sellModalFace, "VENDER N\u{c3}O-FAVORITOS", {
	Name = "Title",
	Size = UDim2.fromScale(0.78, 0.14),
	Position = UDim2.fromScale(0.16, 0.04),
	Role = "Heading",
	Color = "gold",
	AlignX = Enum.TextXAlignment.Left,
	ZIndex = 32,
})
local sellModalSummary = UI.text(sellModalFace, "", {
	Name = "Summary",
	Size = UDim2.fromScale(0.92, 0.14),
	Position = UDim2.fromScale(0.04, 0.20),
	Role = "Body",
	Color = "onDark",
	Rich = true,
	AlignX = Enum.TextXAlignment.Left,
	ZIndex = 32,
})
local sellModalBreakdown = UI.text(sellModalFace, "", {
	Name = "Breakdown",
	Size = UDim2.fromScale(0.92, 0.11),
	Position = UDim2.fromScale(0.04, 0.35),
	Role = "Small",
	Color = "inkSoft",
	AlignX = Enum.TextXAlignment.Left,
	StrokeMult = 0.4,
	ZIndex = 32,
})
local sellModalWarn = UI.text(sellModalFace, "", {
	Name = "Warning",
	Size = UDim2.fromScale(0.92, 0.10),
	Position = UDim2.fromScale(0.04, 0.47),
	Role = "Small",
	Color = "hpLow",
	AlignX = Enum.TextXAlignment.Left,
	StrokeMult = 0.45,
	ZIndex = 32,
})
UI.text(sellModalFace, "Protegidos: Time, Favoritos, Treino e Despertos (sempre sobra ao menos 1).", {
	Name = "ProtectNote",
	Size = UDim2.fromScale(0.92, 0.10),
	Position = UDim2.fromScale(0.04, 0.58),
	Role = "Small",
	Color = "inkSoft",
	AlignX = Enum.TextXAlignment.Left,
	StrokeMult = 0.35,
	ZIndex = 32,
})
local sellModalCancelBtn = UI.button(sellModalFace, {
	Name = "CancelSellAll",
	Text = "CANCELAR",
	Color = "grey",
	Size = UDim2.fromScale(0.42, 0.17),
	Position = UDim2.fromScale(0.04, 0.96),
	AnchorPoint = Vector2.new(0, 1),
	Corner = 0.24,
	Role = "Small",
	ZIndex = 33,
	OnClick = function()
		sellAllOverlay.Visible = false
	end,
})
local onConfirmSellAll
local sellModalConfirmBtn = UI.button(sellModalFace, {
	Name = "ConfirmSellAll",
	Text = "CONFIRMAR VENDA",
	Icon = "coin",
	Layout = "row",
	Color = "red",
	Size = UDim2.fromScale(0.48, 0.17),
	Position = UDim2.fromScale(0.96, 0.96),
	AnchorPoint = Vector2.new(1, 1),
	Corner = 0.24,
	Role = "Small",
	Sound = false,
	ZIndex = 33,
	OnClick = function()
		if onConfirmSellAll then
			onConfirmSellAll()
		end
	end,
})
for _, mb in ipairs({ sellModalCancelBtn, sellModalConfirmBtn }) do
	local mc = mb:FindFirstChildOfClass("UISizeConstraint")
	if mc then
		mc.MinSize = Vector2.new(100, 32)
	end
end
sellAllOverlay.Activated:Connect(function()
	if not sellBusy then
		sellAllOverlay.Visible = false
	end
end)

-- topo: 6 espacos
local slotsRow = UI.frame(body, { Name = "Slots" })
local slots = {}
for i = 1, MAX do
	slots[i] = TeamCards.new(slotsRow, { Name = "Slot" .. i, ZIndex = 3 })
end
local removeBtn = UI.button(slotsRow, { Name = "RemoveSlot", Icon = "minus", Color = "red", Layout = "icon", Size = UDim2.fromOffset(44, 44), Corner = 0.5, ZIndex = 9, Visible = false })
local inspectSlotBtn = UI.button(slotsRow, { Name = "InspectSlot", Icon = "star", Color = "teal", Layout = "icon", Size = UDim2.fromOffset(44, 44), Corner = 0.5, ZIndex = 9, Visible = false,
	OnClick = function()
		if not profile or not selectedSlot then
			return
		end
		local uid = profile.Team[selectedSlot]
		if uid then
			UI.open("CharacterDetail", uid)
		end
	end,
})

-- filtros (busca por nome, anime, raridade, tipo e ordenacao por status)
local filterRow = UI.frame(body, { Name = "Filters" })
local filterState = CharacterFilter.CreateState()
local searchBox, animeBtn, rarityBtn, typeBtn, sortBtn, equipBestBtn, favModeBtn, inspectBtn, sellBagBtn
local inspectMode = false
local pendingSuccessMsg: string? = nil
local message = UI.text(filterRow, "", { Name = "Message", Size = UDim2.fromScale(0.38, 1), Position = UDim2.fromScale(1, 0), AnchorPoint = Vector2.new(1, 0), Role = "Small", Color = "gold", AlignX = Enum.TextXAlignment.Right })

-- grade
local grid = Instance.new("ScrollingFrame")
grid.Name = "Collection"
grid.BackgroundTransparency = 1
grid.BorderSizePixel = 0
grid.ScrollBarThickness = 6
grid.ScrollBarImageColor3 = Color3.fromRGB(200, 190, 255)
grid.ScrollingDirection = Enum.ScrollingDirection.Y
grid.CanvasSize = UDim2.new()
grid.Parent = body

local pending, pendingAt = false, 0
local list = {} -- uids filtrados e ordenados
local cell, gap, cols = 60, 6, 6
local active = {} -- [uid] = card visivel na grade
local free = {}

local function setMessage(text, ok)
	message.Text = text or ""
	message.TextColor3 = if ok == false then T.Palette.hpLow else T.Palette.gold
end

--------------------------------------------------------------------
-- Layout
--------------------------------------------------------------------
local updateGrid
local lastLayoutW, lastLayoutH, lastLayoutMode = 0, 0, nil
local function layout(forceLayout)
	local rawW, rawH = UI.unscaledSize(body)
	local W, H = math.floor(rawW + 0.5), math.floor(rawH + 0.5)
	if W < 10 or H < 10 then
		return
	end
	local isPick = picker ~= nil
	local isSell = (not isPick) and sellMode
	local isFav = (not isPick) and (not isSell) and favMode
	local modeKey = if isPick then "pick" elseif isSell then "sell" elseif isFav then "fav" else "team"
	if not forceLayout and W == lastLayoutW and H == lastLayoutH and lastLayoutMode == modeKey then
		return
	end
	lastLayoutW, lastLayoutH, lastLayoutMode = W, H, modeKey
	local twoRows = (not isPick) or (W < 820)
	local g = math.max(4, math.floor(W * 0.008))
	local bh = T.TouchMin
	local fy

	if isPick then
		slotsRow.Visible = false
		sellBar.Visible = false
		favBar.Visible = false
		pickerBar.Visible = true
		local pbh = math.max(bh, math.min(54, math.floor(H * 0.14)))
		pickerBar.Size = UDim2.fromOffset(W, pbh)
		pickerBar.Position = UDim2.fromOffset(0, 0)
		local by = math.floor((pbh - bh) / 2)
		local backW = math.clamp(math.floor(W * 0.14), 84, 114)
		local actW = math.clamp(math.floor(W * 0.28), 136, 224)
		pickerBackBtn.Position = UDim2.fromOffset(4, by)
		pickerBackBtn.Size = UDim2.fromOffset(backW, bh)
		pickerActionBtn.AnchorPoint = Vector2.new(1, 0)
		pickerActionBtn.Position = UDim2.fromOffset(W - 4, by)
		pickerActionBtn.Size = UDim2.fromOffset(actW, bh)
		local ix = backW + 12
		pickerInfo.Position = UDim2.fromOffset(ix, 2)
		pickerInfo.Size = UDim2.fromOffset(math.max(60, W - ix - actW - 12), pbh - 4)
		fy = pbh + g
	elseif isSell then
		slotsRow.Visible = false
		pickerBar.Visible = false
		favBar.Visible = false
		sellBar.Visible = true
		local pbh = math.max(46, math.min(56, math.floor(H * 0.145)))
		sellBar.Size = UDim2.fromOffset(W, pbh)
		sellBar.Position = UDim2.fromOffset(0, 0)
		local sbh = math.max(36, pbh - 8)
		local by = math.floor((pbh - sbh) / 2)
		local padX = 6
		local sg = 6
		local backW = math.clamp(math.floor(W * 0.12), 68, 96)
		local selW = math.clamp(math.floor(W * 0.21), 108, 174)
		local allW = math.clamp(math.floor(W * 0.22), 114, 186)

		sellBackBtn.Position = UDim2.fromOffset(padX, by)
		sellBackBtn.Size = UDim2.fromOffset(backW, sbh)

		local rx = W - padX
		sellAllUnfavBtn.AnchorPoint = Vector2.new(1, 0)
		sellAllUnfavBtn.Position = UDim2.fromOffset(rx, by)
		sellAllUnfavBtn.Size = UDim2.fromOffset(allW, sbh)
		rx -= allW + sg

		sellSelectedBtn.AnchorPoint = Vector2.new(1, 0)
		sellSelectedBtn.Position = UDim2.fromOffset(rx, by)
		sellSelectedBtn.Size = UDim2.fromOffset(selW, sbh)
		rx -= selW + sg

		local ix = padX + backW + sg
		sellInfoLbl.Position = UDim2.fromOffset(ix, 2)
		sellInfoLbl.Size = UDim2.fromOffset(math.max(50, rx - ix), pbh - 4)
		fy = pbh + g
	elseif isFav then
		slotsRow.Visible = false
		pickerBar.Visible = false
		sellBar.Visible = false
		favBar.Visible = true
		local pbh = math.max(46, math.min(56, math.floor(H * 0.145)))
		favBar.Size = UDim2.fromOffset(W, pbh)
		favBar.Position = UDim2.fromOffset(0, 0)
		local fbh = math.max(36, pbh - 8)
		local by = math.floor((pbh - fbh) / 2)
		local padX = 6
		local sg = 8
		local backW = math.clamp(math.floor(W * 0.12), 68, 96)
		local doneW = math.clamp(math.floor(W * 0.18), 108, 152)

		favBackBtn.Position = UDim2.fromOffset(padX, by)
		favBackBtn.Size = UDim2.fromOffset(backW, fbh)

		favDoneBtn.AnchorPoint = Vector2.new(1, 0)
		favDoneBtn.Position = UDim2.fromOffset(W - padX, by)
		favDoneBtn.Size = UDim2.fromOffset(doneW, fbh)

		local ix = padX + backW + sg
		favInfoLbl.Position = UDim2.fromOffset(ix, 2)
		favInfoLbl.Size = UDim2.fromOffset(math.max(60, W - padX - doneW - sg - ix), pbh - 4)
		fy = pbh + g
	else
		pickerBar.Visible = false
		sellBar.Visible = false
		favBar.Visible = false
		slotsRow.Visible = true
		local s = math.min(math.floor(H * 0.25), math.floor((W - g * (MAX - 1)) / MAX))
		s = math.max(s, if W < 820 then 60 else T.TouchMin)
		local rowW = s * MAX + g * (MAX - 1)
		slotsRow.Size = UDim2.fromOffset(W, s + 6)
		slotsRow.Position = UDim2.fromOffset(0, 0)
		for i, c in ipairs(slots) do
			c.Root.Size = UDim2.fromOffset(s, s)
			c.Root.Position = UDim2.fromOffset(math.floor((W - rowW) / 2) + (i - 1) * (s + g), 0)
		end
		fy = s + 6 + g
	end

	local fh = if twoRows then (bh * 2 + 4) else bh
	filterRow.Size = UDim2.fromOffset(W, fh)
	filterRow.Position = UDim2.fromOffset(0, fy)

	if animeBtn and rarityBtn and typeBtn and sortBtn and searchBox and equipBestBtn and favModeBtn and inspectBtn and sellBagBtn then
		local showBest = (not isPick) and (not isSell) and (not isFav)
		equipBestBtn.Visible = showBest
		favModeBtn.Visible = not isPick
		sellBagBtn.Visible = not isPick
		if isPick then
			if twoRows then
				local sw = math.max(88, math.floor(W * 0.42))
				local iw = math.max(82, math.floor(W * 0.18))
				searchBox.Root.Size = UDim2.fromOffset(sw, bh)
				searchBox.Root.Position = UDim2.fromOffset(0, 0)
				inspectBtn.Size = UDim2.fromOffset(iw, bh)
				inspectBtn.Position = UDim2.fromOffset(sw + g, 0)
				local msgUsed = sw + iw + g * 2
				message.AnchorPoint = Vector2.new(1, 0)
				message.Size = UDim2.fromOffset(math.max(40, W - msgUsed), bh)
				message.Position = UDim2.fromOffset(W, 0)

				local bg = g
				local avail = W - bg * 3
				local wA = math.floor(avail * 0.28)
				local wR = math.floor(avail * 0.21)
				local wT = math.floor(avail * 0.21)
				local wS = avail - wA - wR - wT
				local y2 = bh + 4
				animeBtn.Size = UDim2.fromOffset(wA, bh)
				animeBtn.Position = UDim2.fromOffset(0, y2)
				rarityBtn.Size = UDim2.fromOffset(wR, bh)
				rarityBtn.Position = UDim2.fromOffset(wA + bg, y2)
				typeBtn.Size = UDim2.fromOffset(wT, bh)
				typeBtn.Position = UDim2.fromOffset(wA + wR + bg * 2, y2)
				sortBtn.Size = UDim2.fromOffset(wS, bh)
				sortBtn.Position = UDim2.fromOffset(wA + wR + wT + bg * 3, y2)
			else
				local bg = g
				local avail = W - bg * 6
				local wSearch = math.floor(avail * 0.18)
				local wA = math.floor(avail * 0.145)
				local wR = math.floor(avail * 0.115)
				local wT = math.floor(avail * 0.115)
				local wS = math.floor(avail * 0.165)
				local wI = math.max(96, math.floor(avail * 0.115))
				local wMsg = avail - wSearch - wA - wR - wT - wS - wI
				local x = 0
				searchBox.Root.Size = UDim2.fromOffset(wSearch, bh)
				searchBox.Root.Position = UDim2.fromOffset(x, 0)
				x += wSearch + bg
				animeBtn.Size = UDim2.fromOffset(wA, bh)
				animeBtn.Position = UDim2.fromOffset(x, 0)
				x += wA + bg
				rarityBtn.Size = UDim2.fromOffset(wR, bh)
				rarityBtn.Position = UDim2.fromOffset(x, 0)
				x += wR + bg
				typeBtn.Size = UDim2.fromOffset(wT, bh)
				typeBtn.Position = UDim2.fromOffset(x, 0)
				x += wT + bg
				sortBtn.Size = UDim2.fromOffset(wS, bh)
				sortBtn.Position = UDim2.fromOffset(x, 0)
				x += wS + bg
				inspectBtn.Size = UDim2.fromOffset(wI, bh)
				inspectBtn.Position = UDim2.fromOffset(x, 0)
				message.AnchorPoint = Vector2.new(1, 0)
				message.Size = UDim2.fromOffset(math.max(60, wMsg), bh)
				message.Position = UDim2.fromOffset(W, 0)
			end
		else
			-- Linha 1: Busca + 4 filtros com largura confortavel em Desktop e Mobile
			local bg = g
			local avail1 = W - bg * 4
			local wSearch = math.max(88, math.floor(avail1 * 0.24))
			local wA = math.floor(avail1 * 0.21)
			local wR = math.floor(avail1 * 0.17)
			local wT = math.floor(avail1 * 0.18)
			local wS = math.max(64, avail1 - wSearch - wA - wR - wT)
			local x1 = 0
			searchBox.Root.Size = UDim2.fromOffset(wSearch, bh)
			searchBox.Root.Position = UDim2.fromOffset(x1, 0)
			x1 += wSearch + bg
			animeBtn.Size = UDim2.fromOffset(wA, bh)
			animeBtn.Position = UDim2.fromOffset(x1, 0)
			x1 += wA + bg
			rarityBtn.Size = UDim2.fromOffset(wR, bh)
			rarityBtn.Position = UDim2.fromOffset(x1, 0)
			x1 += wR + bg
			typeBtn.Size = UDim2.fromOffset(wT, bh)
			typeBtn.Position = UDim2.fromOffset(x1, 0)
			x1 += wT + bg
			sortBtn.Size = UDim2.fromOffset(wS, bh)
			sortBtn.Position = UDim2.fromOffset(x1, 0)

			-- Linha 2: Acoes (MELHORES, FAVORITAR, VER INFO, VENDER) + Mensagem ampla a direita
			local y2 = bh + 4
			local x2 = 0
			if showBest then
				local wB = math.clamp(math.floor(W * 0.14), 88, 134)
				local wF = math.clamp(math.floor(W * 0.145), 92, 138)
				local wI = math.clamp(math.floor(W * 0.13), 84, 124)
				local wV = math.clamp(math.floor(W * 0.125), 82, 120)
				equipBestBtn.Size = UDim2.fromOffset(wB, bh)
				equipBestBtn.Position = UDim2.fromOffset(x2, y2)
				x2 += wB + bg
				favModeBtn.Size = UDim2.fromOffset(wF, bh)
				favModeBtn.Position = UDim2.fromOffset(x2, y2)
				x2 += wF + bg
				inspectBtn.Size = UDim2.fromOffset(wI, bh)
				inspectBtn.Position = UDim2.fromOffset(x2, y2)
				x2 += wI + bg
				sellBagBtn.Size = UDim2.fromOffset(wV, bh)
				sellBagBtn.Position = UDim2.fromOffset(x2, y2)
				x2 += wV + bg
			else
				local wF = math.clamp(math.floor(W * 0.155), 96, 148)
				local wI = math.clamp(math.floor(W * 0.135), 88, 128)
				local wV = math.clamp(math.floor(W * 0.145), 94, 140)
				favModeBtn.Size = UDim2.fromOffset(wF, bh)
				favModeBtn.Position = UDim2.fromOffset(x2, y2)
				x2 += wF + bg
				inspectBtn.Size = UDim2.fromOffset(wI, bh)
				inspectBtn.Position = UDim2.fromOffset(x2, y2)
				x2 += wI + bg
				sellBagBtn.Size = UDim2.fromOffset(wV, bh)
				sellBagBtn.Position = UDim2.fromOffset(x2, y2)
				x2 += wV + bg
			end
			message.AnchorPoint = Vector2.new(1, 0)
			message.Size = UDim2.fromOffset(math.max(0, W - x2), bh)
			message.Position = UDim2.fromOffset(W, y2)
		end
	end

	local gy = fy + fh + math.max(8, g * 2)
	grid.Position = UDim2.fromOffset(0, gy)
	grid.Size = UDim2.fromOffset(W, math.max(T.TouchMin, H - gy))
	-- colunas: no maximo 7 por linha para manter poucos ViewportFrames simultaneos (evita cartoes 3D em branco)
	local gw = W - grid.ScrollBarThickness - 4
	gap = g
	cols = math.clamp(math.floor((gw + gap) / (92 + gap)), 4, 7)
	cell = math.floor((gw - gap * (cols - 1)) / cols)
	if updateGrid then
		updateGrid(true)
	end
end
body:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
	layout(false)
end)

--------------------------------------------------------------------
-- Lista da colecao
--------------------------------------------------------------------
local function buildList()
	if not profile then
		list = {}
		return
	end
	local raw = filterState.Apply(profile.Collection)
	if picker and typeof(picker.Filter) == "function" then
		local filtered = {}
		for _, uid in ipairs(raw) do
			local m = profile.Collection[uid]
			local def = m and Characters.Get(m.CharacterId)
			if m and def and picker.Filter(uid, m, def, profile) == true then
				table.insert(filtered, uid)
			end
		end
		list = filtered
	else
		list = raw
	end
end

local function release(uid)
	local c = active[uid]
	if c then
		active[uid] = nil
		c.Clear()
		c.Root.Visible = false
		table.insert(free, c)
	end
end

local function releaseAll()
	for uid in pairs(active) do
		release(uid)
	end
end

local onCardTap, beginTrack
updateGrid = function(force)
	if not win.IsOpen() then
		return
	end
	local step = cell + gap
	local rows = math.ceil(#list / cols)
	grid.CanvasSize = UDim2.fromOffset(0, math.max(0, rows * step - gap + 8))
	local _, gridH = UI.unscaledSize(grid)
	local y0 = grid.CanvasPosition.Y
	-- virtualiza estritamente as linhas visiveis (evita estourar o orcamento de ViewportFrames do Roblox)
	local first = math.max(0, math.floor(y0 / step))
	local last = math.max(first, math.floor((y0 + math.max(1, gridH) - 1) / step))
	local want = {}
	for r = first, last do
		for c = 0, cols - 1 do
			local idx = r * cols + c + 1
			local uid = list[idx]
			if uid then
				want[uid] = idx
			end
		end
	end
	for uid in pairs(active) do
		if not want[uid] then
			release(uid)
		end
	end
	for uid, idx in pairs(want) do
		local card = active[uid]
		if not card then
			card = table.remove(free)
			if not card then
				card = TeamCards.new(grid, { Name = "Card", ZIndex = 3 })
				card.Root.Activated:Connect(function()
					if card.Uid then
						onCardTap(card.Uid)
					end
				end)
				card.Root.InputBegan:Connect(function(input)
					if card.Uid then
						beginTrack("card", card.Uid, input, card.Root)
					end
				end)
			end
			active[uid] = card
			card.Root.Visible = true
			card.Set(uid, profile.Collection[uid])
		elseif force then
			card.Set(uid, profile.Collection[uid])
		end
		card.Root.Name = "Card_" .. uid
		local i0 = idx - 1
		card.Root.Size = UDim2.fromOffset(cell, cell)
		card.Root.Position = UDim2.fromOffset((i0 % cols) * step, (i0 // cols) * step)
		if picker then
			local m = profile.Collection[uid]
			local def = m and Characters.Get(m.CharacterId)
			if picker.GetBadge and m and def then
				local bText, bColor = picker.GetBadge(uid, m, def, profile)
				card.SetBadge(bText, bColor)
			else
				card.SetInTeam(table.find(profile.Team, uid) ~= nil)
			end
			local eligible = true
			if picker.IsEligible and m and def then
				local okElig = picker.IsEligible(uid, m, def, profile)
				eligible = okElig ~= false
			end
			card.SetDimmed(not eligible)
			card.SetSelected(pickerUid == uid)
		elseif sellMode then
			local m = profile.Collection[uid]
			local def = m and Characters.Get(m.CharacterId)
			local prot = nil
			if m then
				if table.find(profile.Team, uid) ~= nil then
					prot = "TIME"
				elseif profile.TrainingMachine and profile.TrainingMachine.Job and profile.TrainingMachine.Job.Uid == uid then
					prot = "TREINO"
				elseif Tower.IsMemberLockedInRun(profile, uid) then
					prot = "EM RUN"
				elseif m.Favorite == true then
					prot = "FAV"
				elseif m.Awakened == true then
					prot = "DESPERTO"
				end
			end
			if prot then
				card.SetBadge(prot, if prot == "FAV" then "purple" else "slot")
				card.SetDimmed(true)
				card.SetSelected(false)
			else
				local price = (def and Summon.SellPrice[def.Rarity]) or Summon.SellPrice.Comum or 50
				local isSel = sellSelected[uid] == true
				card.SetBadge("+" .. UI.fmt(price), if isSel then "red" else "slot")
				card.SetDimmed(false)
				card.SetSelected(isSel)
			end
		elseif favMode then
			local m = profile.Collection[uid]
			local isFav = m ~= nil and m.Favorite == true
			card.SetDimmed(false)
			if isFav then
				card.SetBadge("FAVORITO", "purple")
			elseif table.find(profile.Team, uid) ~= nil then
				card.SetBadge("NO TIME", "green")
			else
				card.SetBadge(nil, nil)
			end
			card.SetSelected(isFav)
		else
			card.SetDimmed(false)
			if Tower.IsMemberLockedInRun(profile, uid) then
				card.SetBadge("EM RUN", "orange")
			else
				card.SetInTeam(table.find(profile.Team, uid) ~= nil)
			end
			card.SetSelected(pickedUid == uid)
		end
	end
end
grid:GetPropertyChangedSignal("CanvasPosition"):Connect(function()
	updateGrid(false)
end)

local function refreshPickerBar()
	if not picker or not profile then
		return
	end
	local actionLabel = picker.ActionLabel or "SELECIONAR"
	local actionColor = picker.ActionColor or "green"
	UI.setText(pickerActionBtn, actionLabel)

	if pickerUid and not profile.Collection[pickerUid] then
		pickerUid = nil
	end

	local sub = if picker.SubtitleFn then picker.SubtitleFn(profile) else (picker.Subtitle or "Toque em um personagem abaixo.")
	if #list == 0 and picker.EmptyMessage then
		pickerInfo.Text = string.format("<font color='#FFD84A'>%s</font>", picker.EmptyMessage)
		pickerInfo.TextColor3 = T.Palette.gold
		UI.setDisabled(pickerActionBtn, true, actionColor)
		return
	end
	if not pickerUid then
		pickerInfo.Text = sub
		pickerInfo.TextColor3 = T.Palette.inkSoft
		UI.setDisabled(pickerActionBtn, true, actionColor)
		return
	end

	local m = profile.Collection[pickerUid]
	local def = m and Characters.Get(m.CharacterId)
	if not m or not def then
		pickerInfo.Text = sub
		pickerInfo.TextColor3 = T.Palette.inkSoft
		UI.setDisabled(pickerActionBtn, true, actionColor)
		return
	end

	local eligible, reason = true, nil
	if picker.IsEligible then
		eligible, reason = picker.IsEligible(pickerUid, m, def, profile)
		eligible = eligible ~= false
	end

	local infoStr
	if picker.FormatSelected then
		infoStr = picker.FormatSelected(pickerUid, m, def, profile)
	else
		local genAvg = math.floor(Genetics.Average(m.Genetics) + 0.5)
		local trnAvg = math.floor(Genetics.Average(m.Training) + 0.5)
		infoStr = string.format("<b>%s</b> Nv.%d · GEN %d%% · TRN %d%%", def.Name, m.Level or 1, genAvg, trnAvg)
	end

	if not eligible and reason then
		pickerInfo.Text = infoStr .. string.format("  <font color='#FF6B7A'>(%s)</font>", reason)
		pickerInfo.TextColor3 = T.Palette.onDark
		UI.setDisabled(pickerActionBtn, true, actionColor)
	else
		local extra = if sub and sub ~= "" then ("  <font color='#B8B2E0'>· " .. sub .. "</font>") else ""
		pickerInfo.Text = infoStr .. extra
		pickerInfo.TextColor3 = T.Palette.onDark
		UI.setDisabled(pickerActionBtn, pickerBusy, actionColor)
	end
end

local function sellProtectReason(m, uid: string): string?
	if not profile or not m then
		return "BLOQ."
	end
	if table.find(profile.Team, uid) ~= nil then
		return "TIME"
	end
	if profile.TrainingMachine and profile.TrainingMachine.Job and profile.TrainingMachine.Job.Uid == uid then
		return "TREINO"
	end
	if m.Favorite == true then
		return "FAV"
	end
	if m.Awakened == true then
		return "DESPERTO"
	end
	return nil
end

local function computeSellSummary()
	local totalCount, favCount = 0, 0
	local sellable = {}
	if profile and typeof(profile.Collection) == "table" then
		for uid, m in pairs(profile.Collection) do
			totalCount += 1
			if m.Favorite == true then
				favCount += 1
			end
			if sellProtectReason(m, uid) == nil then
				local def = Characters.Get(m.CharacterId)
				if def then
					table.insert(sellable, { Uid = uid, Member = m, Def = def })
				end
			end
		end
	end
	if #sellable >= totalCount and #sellable > 0 then
		table.remove(sellable)
	end
	local allGold, highWarn = 0, 0
	local byRarity = { Comum = 0, Raro = 0, Epico = 0, Lendario = 0, Secreto = 0 }
	for _, e in ipairs(sellable) do
		local r = e.Def.Rarity or "Comum"
		byRarity[r] = (byRarity[r] or 0) + 1
		allGold += Summon.SellPrice[r] or Summon.SellPrice.Comum or 50
		if r == "Lendario" or r == "Secreto" or e.Member.Variant == "Brilhante" then
			highWarn += 1
		end
	end
	local selCount, selGold = 0, 0
	for uid in pairs(sellSelected) do
		local m = profile and profile.Collection and profile.Collection[uid]
		local def = m and Characters.Get(m.CharacterId)
		if m and def and sellProtectReason(m, uid) == nil then
			selCount += 1
			selGold += Summon.SellPrice[def.Rarity] or Summon.SellPrice.Comum or 50
		else
			sellSelected[uid] = nil
		end
	end
	return {
		TotalCount = totalCount,
		MaxCap = if profile then Benefits.CollectionMax(profile) else Benefits.CollectionBase,
		FavCount = favCount,
		AllCount = #sellable,
		AllGold = allGold,
		ByRarity = byRarity,
		HighWarn = highWarn,
		SelCount = selCount,
		SelGold = selGold,
	}
end

local function refreshSellBar()
	if not sellMode or not profile then
		return
	end
	local sum = computeSellSummary()
	if sum.SelCount > 0 then
		sellInfoLbl.Text = string.format("<b>%d/%d</b>  \u{b7}  Sel: <b>%d</b> (<font color='#FFD154'>+%s</font>)", sum.TotalCount, sum.MaxCap, sum.SelCount, UI.fmt(sum.SelGold))
	else
		sellInfoLbl.Text = string.format("<b>%d/%d</b>  \u{b7}  Fav: %d  \u{b7}  Toque para selecionar", sum.TotalCount, sum.MaxCap, sum.FavCount)
	end
	sellInfoLbl.TextColor3 = T.Palette.onDark

	UI.setText(sellSelectedBtn, string.format("VENDER (%d)", sum.SelCount))
	UI.setDisabled(sellSelectedBtn, sum.SelCount <= 0 or sellBusy, "red")

	UI.setText(sellAllUnfavBtn, string.format("N\u{c3}O-FAV (%d)", sum.AllCount))
	UI.setDisabled(sellAllUnfavBtn, sum.AllCount <= 0 or sellBusy, "orange")
end

local function refreshFavBar()
	if not favMode or not profile then
		return
	end
	local totalCount, favCount = 0, 0
	if typeof(profile.Collection) == "table" then
		for _, m in pairs(profile.Collection) do
			totalCount += 1
			if m and m.Favorite == true then
				favCount += 1
			end
		end
	end
	favInfoLbl.Text = string.format("<b>Favoritos: %d</b> / %d  \u{b7}  Toque nos personagens para marcar ou desmarcar", favCount, totalCount)
	favInfoLbl.TextColor3 = T.Palette.onDark
end

local function refreshSlots()
	if not profile then
		return
	end
	if picker then
		for i = 1, MAX do
			slots[i].Clear()
		end
		removeBtn.Visible = false
		inspectSlotBtn.Visible = false
		refreshPickerBar()
		return
	end
	if sellMode then
		for i = 1, MAX do
			slots[i].Clear()
		end
		removeBtn.Visible = false
		inspectSlotBtn.Visible = false
		refreshSellBar()
		return
	end
	if favMode then
		for i = 1, MAX do
			slots[i].Clear()
		end
		removeBtn.Visible = false
		inspectSlotBtn.Visible = false
		refreshFavBar()
		return
	end
	for i = 1, MAX do
		local uid = profile.Team[i]
		slots[i].Set(uid, uid and profile.Collection[uid] or nil)
		slots[i].SetSelected(selectedSlot == i)
	end
	local sel = selectedSlot and slots[selectedSlot]
	local rowW = UI.unscaledSize(body)
	removeBtn.Visible = sel ~= nil and sel.Uid ~= nil and #profile.Team > 1
	inspectSlotBtn.Visible = sel ~= nil and sel.Uid ~= nil
	if sel and sel.Uid then
		local r = sel.Root
		if removeBtn.Visible then
			removeBtn.Position = UDim2.fromOffset(math.min(math.max(0, rowW - 44), r.Position.X.Offset + r.Size.X.Offset - 30), -4)
		end
		inspectSlotBtn.Position = UDim2.fromOffset(math.max(0, r.Position.X.Offset - 14), -4)
	end
end

local function refreshAll()
	buildList()
	refreshSlots()
	updateGrid(true)
end

--------------------------------------------------------------------
-- Pedidos ao servidor
--------------------------------------------------------------------
local function send(team)
	if pending and os.clock() - pendingAt < 3 then
		setMessage("Aguarde...", false)
		return
	end
	pending, pendingAt = true, os.clock()
	Remotes:WaitForChild("SetTeam"):FireServer(team)
end

local function proposePlace(uid: string, s: number)
	local team = table.clone(profile.Team)
	local k = table.find(team, uid)
	if k then
		s = math.min(s, #team)
		team[k], team[s] = team[s], team[k]
	elseif s <= #team then
		team[s] = uid
	else
		table.insert(team, uid)
	end
	return team
end

local function proposeSwap(a: number, b: number)
	local team = table.clone(profile.Team)
	if not team[a] then
		return nil
	end
	b = math.min(b, #team)
	team[a], team[b] = team[b], team[a]
	return team
end

local function selectSlot(i)
	selectedSlot = i
	refreshSlots()
end

local function finishPicker(returnTo: string?)
	picker = nil
	pickerUid = nil
	pickerBusy = false
	win.Close(true)
	if returnTo then
		task.defer(function()
			UI.open(returnTo)
		end)
	end
end

onPickerBack = function()
	if not picker then
		win.Close()
		return
	end
	local activePicker = picker
	picker = nil
	pickerUid = nil
	pickerBusy = false
	win.Close(true)
	if activePicker.OnCancel then
		activePicker.OnCancel()
	end
	if activePicker.ReturnTo then
		task.defer(function()
			UI.open(activePicker.ReturnTo)
		end)
	end
end

onPickerConfirm = function()
	if not picker or not profile or not pickerUid or pickerBusy then
		return
	end
	local activePicker = picker
	local uid = pickerUid
	local m = profile.Collection[uid]
	local def = m and Characters.Get(m.CharacterId)
	if not m or not def then
		return
	end
	if activePicker.IsEligible then
		local okElig, reason = activePicker.IsEligible(uid, m, def, profile)
		if okElig == false then
			setMessage(reason or "Indispon\u{ed}vel.", false)
			UI.play("error")
			return
		end
	end
	if not activePicker.OnPick then
		finishPicker(activePicker.ReturnTo)
		return
	end
	pickerBusy = true
	refreshPickerBar()
	local ok, feedback, shouldClose = activePicker.OnPick(uid, m, def)
	pickerBusy = false
	if picker ~= activePicker then
		return
	end
	if ok == false then
		setMessage(feedback or "N\u{e3}o foi poss\u{ed}vel.", false)
		UI.play("error")
		refreshPickerBar()
		updateGrid(false)
		return
	end
	if activePicker.Sound ~= false then
		UI.play(activePicker.Sound or "click")
	end
	local closeNow = if shouldClose ~= nil then shouldClose else (not activePicker.KeepOpen)
	if closeNow then
		finishPicker(activePicker.ReturnTo)
	else
		if feedback and feedback ~= "" then
			setMessage(feedback, true)
		end
		refreshPickerBar()
		updateGrid(false)
	end
end

onCardTap = function(uid)
	if not profile then
		return
	end
	if sellMode then
		local m = profile.Collection[uid]
		if not m then
			return
		end
		local prot = sellProtectReason(m, uid)
		if prot then
			UI.play("click")
			if prot == "FAV" then
				setMessage("Favorito protegido. Use FAVORITAR para desmarcar.", true)
			else
				setMessage("Protegido (" .. prot .. ").", false)
			end
		else
			UI.play("click")
			if sellSelected[uid] then
				sellSelected[uid] = nil
			else
				sellSelected[uid] = true
			end
			setMessage("")
		end
		refreshSellBar()
		updateGrid(false)
		return
	end
	if favMode then
		local m = profile.Collection[uid]
		if not m or favPending[uid] then
			return
		end
		favPending[uid] = true
		local def = Characters.Get(m.CharacterId)
		local charName = (def and def.Name) or m.CharacterId
		task.spawn(function()
			local rf = Remotes:FindFirstChild("ToggleFavorite")
			local callOk, srvOk, srvVal = false, false, nil
			if rf and rf:IsA("RemoteFunction") then
				callOk, srvOk, srvVal = pcall(function()
					return rf:InvokeServer(uid)
				end)
			end
			favPending[uid] = nil
			if callOk and srvOk then
				if profile and profile.Collection and profile.Collection[uid] then
					profile.Collection[uid].Favorite = if srvVal then true else nil
				end
				UI.play("click")
				setMessage(if srvVal then (charName .. " marcado como Favorito!") else (charName .. " removido dos Favoritos."), true)
			else
				UI.play("error")
				setMessage(tostring(srvVal or "N\u{e3}o foi poss\u{ed}vel favoritar."), false)
			end
			if favMode then
				refreshFavBar()
			end
			updateGrid(true)
		end)
		return
	end
	if inspectMode then
		UI.play("click")
		UI.open("CharacterDetail", uid)
		return
	end
	if picker then
		UI.play("click")
		if pickerUid == uid then
			local m = profile.Collection[uid]
			local def = m and Characters.Get(m.CharacterId)
			local eligible = true
			if picker.IsEligible and m and def then
				local okElig = picker.IsEligible(uid, m, def, profile)
				eligible = okElig ~= false
			end
			if eligible then
				onPickerConfirm()
				return
			end
		end
		pickerUid = uid
		setMessage("")
		refreshPickerBar()
		updateGrid(false)
		return
	end
	UI.play("click")
	if selectedSlot then
		local s = selectedSlot
		selectedSlot, pickedUid = nil, nil
		send(proposePlace(uid, s))
		refreshSlots()
		updateGrid(false)
	else
		pickedUid = if pickedUid == uid then nil else uid
		setMessage(if pickedUid then "Toque num espa\u{e7}o do time." else "")
		updateGrid(false)
	end
end

local function onSlotTap(i)
	if not profile then
		return
	end
	if inspectMode and profile.Team[i] then
		UI.play("click")
		UI.open("CharacterDetail", profile.Team[i])
		return
	end
	UI.play("click")
	if pickedUid then
		local uid = pickedUid
		pickedUid, selectedSlot = nil, nil
		send(proposePlace(uid, i))
		updateGrid(false)
		refreshSlots()
		return
	end
	if selectedSlot == i then
		selectSlot(nil)
		setMessage("")
	elseif selectedSlot and profile.Team[selectedSlot] and (profile.Team[i] or i > #profile.Team) then
		-- dois toques em espacos: troca a ordem
		local a = selectedSlot
		selectSlot(nil)
		local team = proposeSwap(a, i)
		if team then
			send(team)
		end
	else
		selectSlot(i)
		setMessage("Escolha um personagem da cole\u{e7}\u{e3}o.")
	end
end

removeBtn.Activated:Connect(function()
	if not profile or not selectedSlot then
		return
	end
	local uid = profile.Team[selectedSlot]
	if not uid then
		return
	end
	if #profile.Team <= 1 then
		setMessage("O time precisa de pelo menos 1.", false)
		UI.play("error")
		return
	end
	local team = {}
	for _, u in ipairs(profile.Team) do
		if u ~= uid then
			table.insert(team, u)
		end
	end
	selectSlot(nil)
	send(team)
end)

--------------------------------------------------------------------
-- Arrastar
--------------------------------------------------------------------
local drag = nil
local suppressUntil = 0
local ghost = TeamCards.new(canvas, { Name = "DragGhost", ZIndex = 60 })
ghost.Root.Visible = false
ghost.Root.Active = false

local function toCanvas(pos: Vector2, offset: Vector2): Vector2
	return pos + offset - canvas.AbsolutePosition
end

local function slotAt(pos: Vector2, offset: Vector2): number?
	local p = pos + offset
	for i, c in ipairs(slots) do
		local a, s = c.Root.AbsolutePosition, c.Root.AbsoluteSize
		if p.X >= a.X and p.X <= a.X + s.X and p.Y >= a.Y and p.Y <= a.Y + s.Y then
			return i
		end
	end
	return nil
end

local function startDrag(pos: Vector2)
	if not drag or drag.Started then
		return
	end
	drag.Started = true
	grid.ScrollingEnabled = false
	local uid = if drag.Kind == "card" then drag.Value else profile.Team[drag.Value]
	ghost.Set(uid, profile.Collection[uid])
	local size = slots[1].Root.AbsoluteSize.X
	ghost.Root.Size = UDim2.fromOffset(size, size)
	ghost.Root.AnchorPoint = Vector2.new(0.5, 0.5)
	local p = toCanvas(pos, drag.Offset)
	ghost.Root.Position = UDim2.fromOffset(p.X, p.Y)
	ghost.Root.Visible = true
	ghost.SetSelected(true)
end

beginTrack = function(kind: string, value, input: InputObject, rootObj: GuiObject)
	if input.UserInputType ~= Enum.UserInputType.MouseButton1 and input.UserInputType ~= Enum.UserInputType.Touch then
		return
	end
	if not profile or pending or picker or sellMode or favMode then
		return
	end
	local pos = Vector2.new(input.Position.X, input.Position.Y)
	-- calibra o espaco de coordenadas do toque com o da interface (barra do Roblox)
	local a, s = rootObj.AbsolutePosition, rootObj.AbsoluteSize
	local offset = Vector2.zero
	local inset = GuiService:GetGuiInset()
	local function inside(p)
		return p.X >= a.X - 2 and p.X <= a.X + s.X + 2 and p.Y >= a.Y - 2 and p.Y <= a.Y + s.Y + 2
	end
	if not inside(pos) and inside(pos - inset) then
		offset = -inset
	end
	drag = { Kind = kind, Value = value, Start = pos, Offset = offset, Started = false, Moved = false }
	local d = drag
	if kind == "card" then
		task.delay(0.3, function()
			if drag == d and not d.Started and not d.Moved then
				startDrag(d.Start)
			end
		end)
	end
end

for i, c in ipairs(slots) do
	c.Root.Activated:Connect(function()
		if os.clock() < suppressUntil then
			return
		end
		onSlotTap(i)
	end)
	c.Root.InputBegan:Connect(function(input)
		if c.Uid then
			beginTrack("slot", i, input, c.Root)
		end
	end)
end

UserInputService.InputChanged:Connect(function(input)
	if not drag then
		return
	end
	if input.UserInputType ~= Enum.UserInputType.MouseMovement and input.UserInputType ~= Enum.UserInputType.Touch then
		return
	end
	local pos = Vector2.new(input.Position.X, input.Position.Y)
	if drag.Started then
		local p = toCanvas(pos, drag.Offset)
		ghost.Root.Position = UDim2.fromOffset(p.X, p.Y)
		local over = slotAt(pos, drag.Offset)
		for i, c in ipairs(slots) do
			c.SetSelected(i == over)
		end
	elseif (pos - drag.Start).Magnitude > 10 then
		if drag.Kind == "slot" then
			startDrag(pos)
		else
			drag.Moved = true -- e rolagem, nao arraste
		end
	end
end)

UserInputService.InputEnded:Connect(function(input)
	if not drag then
		return
	end
	if input.UserInputType ~= Enum.UserInputType.MouseButton1 and input.UserInputType ~= Enum.UserInputType.Touch then
		return
	end
	local d = drag
	drag = nil
	grid.ScrollingEnabled = true
	if not d.Started then
		return
	end
	suppressUntil = os.clock() + 0.15
	ghost.Root.Visible = false
	ghost.Clear()
	local pos = Vector2.new(input.Position.X, input.Position.Y)
	local target = slotAt(pos, d.Offset)
	selectedSlot, pickedUid = nil, nil
	refreshSlots()
	if not target or not profile then
		updateGrid(false)
		return
	end
	local team
	if d.Kind == "slot" then
		if target ~= d.Value then
			team = proposeSwap(d.Value, target)
		end
	else
		team = proposePlace(d.Value, target)
	end
	if team then
		send(team)
	end
	updateGrid(false)
end)

--------------------------------------------------------------------
-- Filtros
--------------------------------------------------------------------
local function filterText()
	UI.setText(animeBtn, CharacterFilter.LabelFor("Anime", filterState.Anime()))
	UI.setText(rarityBtn, CharacterFilter.LabelFor("Rarity", filterState.Rarity()))
	UI.setText(typeBtn, CharacterFilter.LabelFor("Type", filterState.Type()))
	UI.setText(sortBtn, CharacterFilter.LabelFor("Sort", filterState.Sort()))
end

local function applyFilterChange()
	filterText()
	grid.CanvasPosition = Vector2.zero
	releaseAll()
	refreshAll()
end

searchBox = UI.searchBox(filterRow, {
	Name = "SearchBox",
	Placeholder = "Buscar nome...",
	Role = "Small",
	OnChanged = function(text)
		filterState.SetSearch(text)
		grid.CanvasPosition = Vector2.zero
		releaseAll()
		refreshAll()
	end,
})

animeBtn = UI.button(filterRow, { Name = "AnimeFilter", Text = "ANIME: TODOS", Icon = "book", Layout = "row", Color = "blue", Size = UDim2.fromOffset(120, T.TouchMin), Role = "Small",
	OnClick = function()
		filterState.NextAnime()
		applyFilterChange()
	end,
})
rarityBtn = UI.button(filterRow, { Name = "RarityFilter", Text = "TODAS", Icon = "star", Layout = "row", Color = "purple", Size = UDim2.fromOffset(100, T.TouchMin), Role = "Small",
	OnClick = function()
		filterState.NextRarity()
		applyFilterChange()
	end,
})
typeBtn = UI.button(filterRow, { Name = "TypeFilter", Text = "CLASSE: TODAS", Icon = "classe_espadachim", Layout = "row", Color = "teal", Size = UDim2.fromOffset(100, T.TouchMin), Role = "Small",
	OnClick = function()
		local nextType = filterState.NextType()
		local ti = UI.TypeIcon[nextType]
		local icon = typeBtn.Face:FindFirstChild("Icon")
		if icon then
			UI.setIcon(icon, ti or "classe_espadachim")
			icon.ImageTransparency = if ti then 0 else 0.5
		end
		applyFilterChange()
	end,
})
sortBtn = UI.button(filterRow, { Name = "Sort", Text = "RARIDADE", Icon = "arrow", Layout = "row", Color = "orange", Size = UDim2.fromOffset(120, T.TouchMin), Role = "Small",
	OnClick = function()
		filterState.NextSort()
		applyFilterChange()
	end,
})
local function updateInspectBtn()
	local c = if inspectMode then "teal" else "panelAlt"
	UI.paint(inspectBtn, c)
	inspectBtn:SetAttribute("BaseColor", c)
	UI.setText(inspectBtn, if inspectMode then "INFO: ON" else "VER INFO")
end
local function updateFavModeBtn()
	local c = if favMode then "teal" else "purple"
	UI.paint(favModeBtn, c)
	favModeBtn:SetAttribute("BaseColor", c)
	UI.setText(favModeBtn, if favMode then "SAIR FAV" else "FAVORITAR")
end
local function updateSellModeBtn()
	local c = if sellMode then "orange" else "red"
	UI.paint(sellBagBtn, c)
	sellBagBtn:SetAttribute("BaseColor", c)
	UI.setText(sellBagBtn, if sellMode then "SAIR VENDA" else "VENDER")
end
local function syncHeaderForMode()
	if picker then
		return
	end
	if sellMode then
		applyHeader("VENDER PERSONAGENS", "red", "coin", T.Palette.red)
	elseif favMode then
		applyHeader("FAVORITAR PERSONAGENS", "purple", "heart", T.Palette.purple)
	elseif inspectMode then
		applyHeader("VER ATRIBUTOS", "teal", "star", T.Palette.teal)
	else
		applyHeader("EQUIPE", "blue", "team", nil)
	end
end

onExitSellMode = function()
	sellMode = false
	table.clear(sellSelected)
	sellAllOverlay.Visible = false
	updateSellModeBtn()
	syncHeaderForMode()
	setMessage("")
	layout(true)
	refreshAll()
end

onExitFavMode = function()
	favMode = false
	table.clear(favPending)
	updateFavModeBtn()
	syncHeaderForMode()
	setMessage("")
	layout(true)
	refreshAll()
end

onSellSelected = function()
	if sellBusy or not profile then
		return
	end
	local uids = {}
	for uid in pairs(sellSelected) do
		if profile.Collection[uid] and sellProtectReason(profile.Collection[uid], uid) == nil then
			table.insert(uids, uid)
		end
	end
	if #uids == 0 then
		UI.play("error")
		setMessage("Selecione ao menos 1 personagem.", false)
		return
	end
	sellBusy = true
	refreshSellBar()
	local rf = Remotes:FindFirstChild("SellCharacter")
	local soldCount, lastErr = 0, nil
	if rf and rf:IsA("RemoteFunction") then
		for _, uid in ipairs(uids) do
			local callOk, srvOk, srvMsg = pcall(function()
				return rf:InvokeServer(uid)
			end)
			if callOk and srvOk then
				soldCount += 1
				sellSelected[uid] = nil
			else
				lastErr = srvMsg
			end
		end
	end
	sellBusy = false
	if soldCount > 0 then
		UI.play("coin")
		setMessage(string.format("%d %s!", soldCount, if soldCount == 1 then "personagem vendido" else "personagens vendidos"), true)
	else
		UI.play("error")
		setMessage(tostring(lastErr or "N\u{e3}o foi poss\u{ed}vel vender."), false)
	end
	refreshAll()
end

onOpenSellAllModal = function()
	if sellBusy or not profile then
		return
	end
	local sum = computeSellSummary()
	if sum.AllCount <= 0 then
		UI.play("error")
		setMessage("Nenhum personagem eleg\u{ed}vel para vender.", false)
		return
	end
	sellModalSummary.Text = string.format(
		"Vender <b>%d %s</b> por <font color='#FFD154'><b>+%s Gold</b></font>?",
		sum.AllCount,
		if sum.AllCount == 1 then "personagem" else "personagens",
		UI.fmt(sum.AllGold)
	)
	local parts = {}
	for _, r in ipairs(Summon.RarityOrder) do
		local n = sum.ByRarity[r] or 0
		if n > 0 then
			table.insert(parts, string.format("%s: %d", Summon.RarityName[r] or r, n))
		end
	end
	sellModalBreakdown.Text = table.concat(parts, "  \u{b7}  ")
	if sum.HighWarn > 0 then
		sellModalWarn.Visible = true
		sellModalWarn.Text = string.format("ATEN\u{c7}\u{c3}O: inclui %d Lend\u{e1}rio/Secreto/Brilhante sem Favorito!", sum.HighWarn)
	else
		sellModalWarn.Visible = false
		sellModalWarn.Text = ""
	end
	UI.setText(sellModalConfirmBtn, "VENDER (+" .. UI.fmt(sum.AllGold) .. ")")
	sellAllOverlay.Visible = true
	UI.play("open")
end

onConfirmSellAll = function()
	if sellBusy then
		return
	end
	sellBusy = true
	UI.setDisabled(sellModalConfirmBtn, true, "red")
	local rf = Remotes:FindFirstChild("SellUnfavorited")
	local callOk, srvOk, srvMsg = false, false, "Servi\u{e7}o indispon\u{ed}vel."
	if rf and rf:IsA("RemoteFunction") then
		callOk, srvOk, srvMsg = pcall(function()
			return rf:InvokeServer()
		end)
	end
	sellBusy = false
	UI.setDisabled(sellModalConfirmBtn, false, "red")
	sellAllOverlay.Visible = false
	table.clear(sellSelected)
	if callOk and srvOk then
		UI.play("coin")
		setMessage(tostring(srvMsg or "Personagens vendidos!"), true)
	else
		UI.play("error")
		setMessage(tostring(srvMsg or "N\u{e3}o foi poss\u{ed}vel vender."), false)
	end
	refreshAll()
end

local function equipBestByBst()
	if not profile or typeof(profile.Collection) ~= "table" or picker or sellMode or favMode then
		return
	end
	if inspectMode then
		inspectMode = false
		updateInspectBtn()
		syncHeaderForMode()
	end
	local busyUid = profile.TrainingMachine and profile.TrainingMachine.Job and profile.TrainingMachine.Job.Uid
	local candidates = {}
	for uid, m in pairs(profile.Collection) do
		if uid ~= busyUid and typeof(m) == "table" then
			local def = Characters.Get(m.CharacterId)
			if def then
				local memberBst = Characters.BstOf(Progression.MemberStats(m))
				local baseBst = Characters.BstOf(def.BaseStats)
				table.insert(candidates, {
					uid = uid,
					memberBst = memberBst,
					baseBst = baseBst,
					level = m.Level or 1,
					stars = m.Stars or 0,
					genAvg = Genetics.Average(m.Genetics),
				})
			end
		end
	end
	if #candidates == 0 then
		UI.play("error")
		setMessage("Nenhum personagem dispon\u{ed}vel.", false)
		return
	end
	table.sort(candidates, function(a, b)
		if a.memberBst ~= b.memberBst then
			return a.memberBst > b.memberBst
		end
		if a.baseBst ~= b.baseBst then
			return a.baseBst > b.baseBst
		end
		if a.level ~= b.level then
			return a.level > b.level
		end
		if a.stars ~= b.stars then
			return a.stars > b.stars
		end
		if a.genAvg ~= b.genAvg then
			return a.genAvg > b.genAvg
		end
		return a.uid < b.uid
	end)
	local bestTeam = {}
	local limit = math.min(MAX, #candidates)
	for i = 1, limit do
		bestTeam[i] = candidates[i].uid
	end
	local curTeam = profile.Team or {}
	local same = (#bestTeam == #curTeam)
	if same then
		for i = 1, #bestTeam do
			if bestTeam[i] ~= curTeam[i] then
				same = false
				break
			end
		end
	end
	if same then
		UI.play("click")
		setMessage("Melhores por BST j\u{e1} equipados!", true)
		return
	end
	selectedSlot = nil
	pickedUid = nil
	pendingSuccessMsg = "Melhores por BST equipados!"
	send(bestTeam)
end

equipBestBtn = UI.button(filterRow, { Name = "EquipBestButton", Text = "MELHORES", Icon = "star", Layout = "row", Color = "gold", Size = UDim2.fromOffset(96, T.TouchMin), Role = "Small", Sound = false,
	OnClick = equipBestByBst,
})

favModeBtn = UI.button(filterRow, { Name = "FavModeButton", Text = "FAVORITAR", Icon = "heart", Layout = "row", Color = "purple", Size = UDim2.fromOffset(96, T.TouchMin), Role = "Small",
	OnClick = function()
		if favMode then
			onExitFavMode()
			return
		end
		if sellMode then
			sellMode = false
			table.clear(sellSelected)
			sellAllOverlay.Visible = false
			updateSellModeBtn()
		end
		inspectMode = false
		updateInspectBtn()
		favMode = true
		table.clear(favPending)
		pickedUid = nil
		selectedSlot = nil
		updateFavModeBtn()
		syncHeaderForMode()
		setMessage("Toque nos personagens para marcar ou desmarcar Favorito.")
		layout(true)
		refreshAll()
	end,
})

inspectBtn = UI.button(filterRow, { Name = "InspectMode", Text = "VER INFO", Icon = "star", Layout = "row", Color = "panelAlt", Size = UDim2.fromOffset(96, T.TouchMin), Role = "Small",
	OnClick = function()
		if sellMode then
			sellMode = false
			table.clear(sellSelected)
			sellAllOverlay.Visible = false
			updateSellModeBtn()
		end
		if favMode then
			favMode = false
			table.clear(favPending)
			updateFavModeBtn()
		end
		inspectMode = not inspectMode
		pickedUid = nil
		selectSlot(nil)
		updateInspectBtn()
		syncHeaderForMode()
		setMessage(if inspectMode then "Toque para ver atributos." else "")
		layout(true)
		refreshAll()
	end,
})
sellBagBtn = UI.button(filterRow, { Name = "SellBagButton", Text = "VENDER", Icon = "coin", Layout = "row", Color = "red", Size = UDim2.fromOffset(96, T.TouchMin), Role = "Small",
	OnClick = function()
		if sellMode then
			onExitSellMode()
			return
		end
		if favMode then
			favMode = false
			table.clear(favPending)
			updateFavModeBtn()
		end
		inspectMode = false
		updateInspectBtn()
		sellMode = true
		table.clear(sellSelected)
		sellAllOverlay.Visible = false
		pickedUid = nil
		selectedSlot = nil
		updateSellModeBtn()
		syncHeaderForMode()
		setMessage("Selecione personagens para vender.")
		layout(true)
		refreshAll()
	end,
})
do
	local icon = typeBtn.Face:FindFirstChild("Icon")
	if icon then
		icon.ImageTransparency = 0.5
	end
end

--------------------------------------------------------------------
-- Abrir, fechar e dados
--------------------------------------------------------------------
onWindowClose = function(silent)
	selectedSlot, pickedUid = nil, nil
	sellMode = false
	favMode = false
	table.clear(sellSelected)
	table.clear(favPending)
	sellAllOverlay.Visible = false
	if picker then
		local activePicker = picker
		picker = nil
		pickerUid = nil
		pickerBusy = false
		if not silent then
			if activePicker.OnCancel then
				activePicker.OnCancel()
			end
			if activePicker.ReturnTo then
				task.defer(function()
					UI.open(activePicker.ReturnTo)
				end)
			end
		end
	end
end

UI.onOpen("Equipe", function(slot)
	if not profile or not profile.StarterChosen then
		return
	end
	if UI.inBattle() then
		return
	end
	local wantSell = slot == "Sell"
	local wantFav = slot == "Fav"
	if win.IsOpen() and slot == nil and not picker and not sellMode and not favMode then
		win.Close()
		return
	end
	picker = nil
	pickerUid = nil
	pickerBusy = false
	sellMode = wantSell
	favMode = wantFav
	table.clear(sellSelected)
	table.clear(favPending)
	sellAllOverlay.Visible = false
	pickedUid = nil
	inspectMode = false
	updateInspectBtn()
	updateFavModeBtn()
	updateSellModeBtn()
	syncHeaderForMode()
	selectedSlot = if typeof(slot) == "number" and slot >= 1 and slot <= MAX then slot else nil
	setMessage(if wantSell then "Selecione personagens para vender." elseif wantFav then "Toque nos personagens para marcar ou desmarcar Favorito." elseif selectedSlot then "Escolha um personagem da cole\u{e7}\u{e3}o." else "")
	if not win.IsOpen() then
		win.Open()
	end
	task.defer(function()
		layout(true)
		refreshAll()
	end)
end)

UI.onPickCharacter(function(opts)
	if not profile or not profile.StarterChosen or typeof(opts) ~= "table" then
		return
	end
	if UI.inBattle() then
		return
	end
	picker = opts
	pickerUid = if typeof(opts.SelectedUid) == "string" and profile.Collection[opts.SelectedUid] then opts.SelectedUid else nil
	pickerBusy = false
	sellMode = false
	favMode = false
	table.clear(sellSelected)
	table.clear(favPending)
	sellAllOverlay.Visible = false
	selectedSlot, pickedUid = nil, nil
	inspectMode = false
	updateInspectBtn()
	updateFavModeBtn()
	updateSellModeBtn()
	if searchBox and searchBox.Get() ~= "" then
		searchBox.Clear()
	end
	if typeof(opts.Filter) == "function" or opts.ResetFilters == true then
		filterState.ResetFilters()
		filterText()
		local ti = UI.TypeIcon[filterState.Type()] or "classe_espadachim"
		local ic = typeBtn and typeBtn:FindFirstChild("Face") and typeBtn.Face:FindFirstChild("Icon")
		if ic and ic:IsA("ImageLabel") then
			UI.setIcon(ic, ti)
		end
	end
	applyHeader(opts.Title or "ESCOLHER PERSONAGEM", opts.HeaderColor or "teal", opts.Icon or "team", nil)
	setMessage("")
	grid.CanvasPosition = Vector2.zero
	if not win.IsOpen() then
		win.Open()
	end
	task.defer(function()
		layout(true)
		refreshAll()
	end)
end)

-- ao fechar, a grade solta os modelos (so os 6 espacos ficam)
win.CloseButton.Activated:Connect(function()
	selectedSlot, pickedUid = nil, nil
end)
task.spawn(function()
	while true do
		task.wait(0.5)
		if not win.IsOpen() and next(active) then
			releaseAll()
		end
	end
end)

UI.onBattle(function(on)
	if on and win.IsOpen() then
		picker = nil
		pickerUid = nil
		pickerBusy = false
		win.Close(true)
	end
end)

Remotes:WaitForChild("ProfileUpdated").OnClientEvent:Connect(function(p)
	if typeof(p) == "table" then
		profile = p
		if win.IsOpen() then
			refreshAll()
		end
	end
end)
task.spawn(function()
	local ok, p = pcall(function()
		return Remotes:WaitForChild("GetProfile"):InvokeServer()
	end)
	if ok and typeof(p) == "table" then
		profile = p
	end
end)
task.spawn(function()
	Remotes:WaitForChild("TeamResult").OnClientEvent:Connect(function(r)
		pending = false
		local customMsg = pendingSuccessMsg
		pendingSuccessMsg = nil
		if typeof(r) ~= "table" then
			return
		end
		if profile and typeof(r.Team) == "table" then
			profile.Team = r.Team -- o time oficial do servidor
		end
		if win.IsOpen() then
			setMessage(r.Message or (if r.Ok then (customMsg or "Time salvo.") else ""), r.Ok)
			if r.Ok then
				UI.play(if customMsg then "reward" else "click")
			end
			refreshAll()
		end
	end)
end)

-- Os 6 espacos de cima ficam parados (de frente): com a grade aberta o Roblox limita a atualizacao das
-- previas 3D, e as que giravam ficavam em branco. O giro fica so na barra (no maximo 6 previas).
