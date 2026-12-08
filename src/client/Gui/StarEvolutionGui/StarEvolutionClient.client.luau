--[[
	StarEvolutionClient (Maquina 3D de Evolucao de Estrelas - Portao Oeste)
	- Abre pelo ProximityPrompt da Maquina de Estrelas (StarEvolutionOpen) ou UI.open("StarEvolution").
	- Escolha a dedo via HUD unificada de Equipe 3D (UI.pickCharacter):
	    * Esquerda: Heroi Principal que vai subir +1 estrela (ate 5 estrelas, +5% atributos/estrela).
	    * Direita: 2 slots de copias iguais sacrificadas (escolhidas a dedo) + botao AUTOPREENCHER.
	- Custo em Gold proporcional a raridade e ao nivel de estrela (Summon.StarEvolutionCost).
	- Zero emojis (100% UI.Icons), tema Midnight-Blue Anime, validacao total no servidor (StarEvolve).
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local player = Players.LocalPlayer
local gui = script.Parent
local Remotes = ReplicatedStorage:WaitForChild("Remotes")
local Data = ReplicatedStorage:WaitForChild("Data")
local Characters = require(Data:WaitForChild("Characters"))
local Summon = require(Data:WaitForChild("Summon"))
local Genetics = require(Data:WaitForChild("Genetics"))
local UI = require(ReplicatedStorage:WaitForChild("UI"))
local TeamCards = require(ReplicatedStorage:WaitForChild("TeamCards"))
local T = UI.Theme

local NEED_SAC = Summon.Stars.SacrificesPerStar or 2

local profile = nil
local targetUid: string? = nil
local sacUids: { string? } = { nil, nil }
local busy = false

local canvas = UI.screen(gui)
gui.DisplayOrder = 10

local win = UI.window(canvas, {
	Name = "StarEvolutionWindow",
	Title = "EVOLU\u{c7}\u{c3}O DE ESTRELAS",
	Icon = "star",
	HeaderColor = "gold",
	Size = UDim2.fromScale(0.92, 0.86),
	Aspect = 1.82,
})
local body = win.Body

-- Topo: explicacao + carteira de Gold
local topRow = UI.frame(body, { Name = "TopRow", Size = UDim2.fromScale(1, 0.11), Position = UDim2.fromScale(0, 0) })
local subLbl = UI.text(topRow, "Escolha o her\u{f3}i principal e 2 c\u{f3}pias iguais para subir +1 estrela (+5% atributos).", {
	Name = "Sub",
	Size = UDim2.fromScale(0.68, 0.90),
	Position = UDim2.fromScale(0, 0.05),
	Role = "Small",
	Color = "inkSoft",
	AlignX = Enum.TextXAlignment.Left,
	StrokeMult = 0.45,
})
local _, goldLabel = UI.pill(topRow, "coin", "gold", {
	Name = "Gold",
	Size = UDim2.fromScale(0.29, 0.92),
	Position = UDim2.fromScale(1, 0.5),
	AnchorPoint = Vector2.new(1, 0.5),
	Aspect = 3.2,
	Role = "Body",
})

-- Area central: Coluna Esquerda (Heroi Principal) + Coluna Direita (2 Copias Sacrificadas)
local mainArea = UI.frame(body, {
	Name = "MainArea",
	Size = UDim2.fromScale(1, 0.67),
	Position = UDim2.fromScale(0, 0.125),
})

-- ESQUERDA: HERÓI PRINCIPAL
local leftCol, leftFace = UI.panel(mainArea, {
	Name = "TargetCol",
	Size = UDim2.fromScale(0.45, 1),
	Position = UDim2.fromScale(0, 0),
	Color = "panelAlt",
	Corner = T.Corner.Card,
	Shadow = false,
})
UI.stroke(leftFace, T.Palette.gold, 1.3)
UI.text(leftFace, "1. HER\u{d3}I QUE VAI EVOLUIR", {
	Name = "Title",
	Size = UDim2.fromScale(0.92, 0.10),
	Position = UDim2.fromScale(0.04, 0.03),
	Role = "Small",
	Color = "gold",
	AlignX = Enum.TextXAlignment.Left,
})
local targetSlotHolder = UI.frame(leftFace, {
	Name = "TargetPortrait",
	Size = UDim2.fromScale(0.54, 0.46),
	Position = UDim2.fromScale(0.5, 0.145),
	AnchorPoint = Vector2.new(0.5, 0),
	Aspect = 1,
	AspectAxis = Enum.DominantAxis.Height,
})
local targetCard = TeamCards.new(targetSlotHolder, { Name = "TargetCard", Size = UDim2.fromScale(1, 1), ZIndex = 4 })

local targetNameLbl = UI.text(leftFace, "Nenhum her\u{f3}i selecionado", {
	Name = "TargetName",
	Size = UDim2.fromScale(0.92, 0.095),
	Position = UDim2.fromScale(0.04, 0.62),
	Role = "Body",
	Color = "onDark",
})
local targetBonusLbl = UI.text(leftFace, "Toque no card ou no bot\u{e3}o abaixo para escolher na Equipe 3D.", {
	Name = "TargetBonus",
	Size = UDim2.fromScale(0.92, 0.09),
	Position = UDim2.fromScale(0.04, 0.72),
	Role = "Small",
	Color = "gold",
	StrokeMult = 0.45,
})
local pickTargetBtn = UI.button(leftFace, {
	Name = "PickTargetBtn",
	Text = "ESCOLHER HER\u{d3}I",
	Icon = "team",
	Layout = "row",
	Color = "blue",
	Size = UDim2.fromScale(0.84, 0.145),
	Position = UDim2.fromScale(0.5, 0.96),
	AnchorPoint = Vector2.new(0.5, 1),
	Role = "Small",
})

-- DIREITA: 2 CÓPIAS SACRIFICADAS + AUTOPREENCHER
local rightCol, rightFace = UI.panel(mainArea, {
	Name = "SacrificeCol",
	Size = UDim2.fromScale(0.525, 1),
	Position = UDim2.fromScale(0.475, 0),
	Color = "panelAlt",
	Corner = T.Corner.Card,
	Shadow = false,
})
UI.stroke(rightFace, T.Palette.blue, 1.1)
UI.text(rightFace, "2. C\u{d3}PIAS SACRIFICADAS (2 IGUAIS)", {
	Name = "Title",
	Size = UDim2.fromScale(0.92, 0.10),
	Position = UDim2.fromScale(0.04, 0.03),
	Role = "Small",
	Color = "onDark",
	AlignX = Enum.TextXAlignment.Left,
})
local sacHintLbl = UI.text(rightFace, "Escolha a dedo pela Equipe 3D ou use AUTOPREENCHER.", {
	Name = "Hint",
	Size = UDim2.fromScale(0.92, 0.08),
	Position = UDim2.fromScale(0.04, 0.13),
	Role = "Small",
	Color = "inkSoft",
	AlignX = Enum.TextXAlignment.Left,
	StrokeMult = 0.4,
})

local sacCards = {}
local sacSubLbls = {}
for idx = 1, NEED_SAC do
	local slotX = if idx == 1 then 0.27 else 0.73
	local wrap = UI.frame(rightFace, {
		Name = "SacSlot" .. idx,
		Size = UDim2.fromScale(0.42, 0.48),
		Position = UDim2.fromScale(slotX, 0.23),
		AnchorPoint = Vector2.new(0.5, 0),
		Aspect = 1,
		AspectAxis = Enum.DominantAxis.Height,
	})
	local card = TeamCards.new(wrap, { Name = "SacCard" .. idx, Size = UDim2.fromScale(1, 1), ZIndex = 4 })
	sacCards[idx] = card
	sacSubLbls[idx] = UI.text(rightFace, "C\u{f3}pia #" .. idx, {
		Name = "SacLbl" .. idx,
		Size = UDim2.fromScale(0.44, 0.08),
		Position = UDim2.fromScale(slotX, 0.725),
		AnchorPoint = Vector2.new(0.5, 0),
		Role = "Small",
		Color = "inkSoft",
		StrokeMult = 0.4,
	})
end

local autoFillBtn = UI.button(rightFace, {
	Name = "AutoFillBtn",
	Text = "AUTOPREENCHER",
	Icon = "sparkle",
	Layout = "row",
	Color = "purple",
	Size = UDim2.fromScale(0.58, 0.145),
	Position = UDim2.fromScale(0.04, 0.96),
	AnchorPoint = Vector2.new(0, 1),
	Role = "Small",
})
local clearSacBtn = UI.button(rightFace, {
	Name = "ClearSacBtn",
	Text = "LIMPAR",
	Icon = "close",
	Layout = "row",
	Color = "grey",
	Size = UDim2.fromScale(0.30, 0.145),
	Position = UDim2.fromScale(0.96, 0.96),
	AnchorPoint = Vector2.new(1, 1),
	Role = "Small",
})

-- Rodape: custo em Gold + botao EVOLUIR ESTRELA + feedback
local footRow = UI.frame(body, {
	Name = "Footer",
	Size = UDim2.fromScale(1, 0.13),
	Position = UDim2.fromScale(0, 0.81),
})
local costPanel, costFace = UI.panel(footRow, {
	Name = "CostBox",
	Size = UDim2.fromScale(0.45, 0.92),
	Position = UDim2.fromScale(0, 0.5),
	AnchorPoint = Vector2.new(0, 0.5),
	Color = "slot",
	Corner = T.Corner.Card,
	Shadow = false,
})
UI.icon(costFace, "coin", {
	Name = "CoinIcon",
	Size = UDim2.fromScale(0.14, 0.68),
	Position = UDim2.fromScale(0.05, 0.5),
	AnchorPoint = Vector2.new(0, 0.5),
	AspectAxis = Enum.DominantAxis.Height,
})
local costLbl = UI.text(costFace, "Custo: -- Gold", {
	Name = "CostText",
	Size = UDim2.fromScale(0.76, 0.76),
	Position = UDim2.fromScale(0.21, 0.12),
	Role = "Body",
	Color = "gold",
	AlignX = Enum.TextXAlignment.Left,
})
local evolveBtn = UI.button(footRow, {
	Name = "EvolveBtn",
	Text = "EVOLUIR ESTRELA",
	Icon = "star",
	Layout = "row",
	Color = "green",
	Size = UDim2.fromScale(0.525, 0.94),
	Position = UDim2.fromScale(1, 0.5),
	AnchorPoint = Vector2.new(1, 0.5),
	Role = "Body",
	Sound = false,
})

local msgLbl = UI.text(body, "", {
	Name = "Message",
	Size = UDim2.fromScale(1, 0.055),
	Position = UDim2.fromScale(0, 0.948),
	Role = "Small",
	Color = "gold",
})

local function showMsg(ok: boolean, text: string)
	msgLbl.TextColor3 = if ok then T.Palette.gold else T.Palette.hpLow
	msgLbl.Text = text
end

--------------------------------------------------------------------
-- Regras de elegibilidade para sacrificio (espelha o servidor)
--------------------------------------------------------------------
local function sacrificeBlockReason(uid: string, m, targetCharId: string, skipSlot: number?): string?
	if uid == targetUid then
		return "Este \u{e9} o her\u{f3}i principal."
	end
	if m.CharacterId ~= targetCharId then
		return "Precisa ser uma c\u{f3}pia do mesmo her\u{f3}i."
	end
	for i = 1, NEED_SAC do
		if i ~= skipSlot and sacUids[i] == uid then
			return "C\u{f3}pia j\u{e1} escolhida no outro espa\u{e7}o."
		end
	end
	if m.Favorite == true then
		return "Favoritos s\u{e3}o protegidos contra sacrif\u{ed}cio."
	end
	if m.Awakened == true then
		return "Personagens Despertos s\u{e3}o protegidos."
	end
	if profile and typeof(profile.Team) == "table" and table.find(profile.Team, uid) ~= nil then
		return "Remova do Time antes de sacrificar."
	end
	local job = profile and profile.TrainingMachine and profile.TrainingMachine.Job
	if typeof(job) == "table" and job.Uid == uid then
		return "Est\u{e1} treinando na C\u{e1}psula."
	end
	return nil
end

local function clearCardsVisual()
	targetCard.Clear()
	for i = 1, NEED_SAC do
		sacCards[i].Clear()
	end
end

local function sanitizeSelection()
	if not profile or typeof(profile.Collection) ~= "table" then
		targetUid = nil
		sacUids = { nil, nil }
		return
	end
	if targetUid and not profile.Collection[targetUid] then
		targetUid = nil
		sacUids = { nil, nil }
		return
	end
	local tm = targetUid and profile.Collection[targetUid]
	if not tm then
		sacUids = { nil, nil }
		return
	end
	for i = 1, NEED_SAC do
		local su = sacUids[i]
		if su then
			local sm = profile.Collection[su]
			if not sm or sacrificeBlockReason(su, sm, tm.CharacterId, i) ~= nil then
				sacUids[i] = nil
			end
		end
	end
end

local function refresh()
	if not profile then
		return
	end
	sanitizeSelection()
	goldLabel.Text = UI.fmt(profile.Gold or 0)

	local tm = targetUid and profile.Collection and profile.Collection[targetUid]
	local tDef = tm and Characters.Get(tm.CharacterId)
	if tm and tDef then
		local curStars = math.floor(tonumber(tm.Stars) or 0)
		local maxed = curStars >= Summon.Stars.Max
		targetCard.Set(targetUid, tm)
		targetNameLbl.Text = string.format("%s (Nv. %d)", tDef.Name, tm.Level or 1)
		if maxed then
			targetBonusLbl.Text = string.format("ESTRELA M\u{c1}XIMA (%d/%d · +%d%% atributos)", curStars, Summon.Stars.Max, curStars * 5)
			targetBonusLbl.TextColor3 = T.Palette.hpMid
		else
			targetBonusLbl.Text = string.format("Estrelas: %d -> %d (+%d%% -> +%d%% atributos)", curStars, curStars + 1, curStars * 5, (curStars + 1) * 5)
			targetBonusLbl.TextColor3 = T.Palette.gold
		end

		-- Conta quantas copias elegiveis livres existem
		local freeCount = 0
		for uid, m in pairs(profile.Collection) do
			if uid ~= targetUid and m.CharacterId == tm.CharacterId and sacrificeBlockReason(uid, m, tm.CharacterId, nil) == nil then
				freeCount += 1
			end
		end
		sacHintLbl.Text = string.format("C\u{f3}pias eleg\u{ed}veis de %s dispon\u{ed}veis: %d (Favoritos/Time protegidos)", tDef.Name, freeCount)

		for i = 1, NEED_SAC do
			local su = sacUids[i]
			local sm = su and profile.Collection[su]
			if su and sm then
				sacCards[i].Set(su, sm)
				sacSubLbls[i].Text = string.format("Nv. %d · GEN %d%%", sm.Level or 1, math.floor(Genetics.Average(sm.Genetics) + 0.5))
				sacSubLbls[i].TextColor3 = T.Palette.gold
			else
				sacCards[i].Clear()
				sacSubLbls[i].Text = "Toque para escolher"
				sacSubLbls[i].TextColor3 = T.Palette.inkSoft
			end
		end

		if maxed then
			costLbl.Text = "Estrela m\u{e1}xima atingida"
			costLbl.TextColor3 = T.Palette.inkSoft
			UI.paint(evolveBtn, "grey")
			evolveBtn:SetAttribute("Disabled", true)
		else
			local cost = Summon.StarEvolutionCost(tDef.Rarity, curStars)
			local hasGold = profile.DevInfinite == true or (profile.Gold or 0) >= cost
			costLbl.Text = string.format("Custo: %s Gold (%s)", UI.fmt(cost), Summon.RarityName[tDef.Rarity] or tDef.Rarity)
			costLbl.TextColor3 = if hasGold then T.Palette.gold else T.Palette.hpLow
			local allSac = sacUids[1] ~= nil and sacUids[2] ~= nil
			local ready = allSac and hasGold and not busy
			UI.paint(evolveBtn, if ready then "green" else "slot")
			evolveBtn:SetAttribute("Disabled", not ready)
		end
	else
		targetCard.Clear()
		targetNameLbl.Text = "Nenhum her\u{f3}i selecionado"
		targetBonusLbl.Text = "Escolha seu her\u{f3}i principal na Equipe 3D."
		targetBonusLbl.TextColor3 = T.Palette.inkSoft
		sacHintLbl.Text = "Primeiro escolha o her\u{f3}i principal \u{e0} esquerda."
		for i = 1, NEED_SAC do
			sacCards[i].Clear()
			sacSubLbls[i].Text = "C\u{f3}pia #" .. i
			sacSubLbls[i].TextColor3 = T.Palette.inkSoft
		end
		costLbl.Text = "Custo: -- Gold"
		costLbl.TextColor3 = T.Palette.inkSoft
		UI.paint(evolveBtn, "slot")
		evolveBtn:SetAttribute("Disabled", true)
	end
end

--------------------------------------------------------------------
-- Selecao via HUD Unificada de Equipe 3D (UI.pickCharacter)
--------------------------------------------------------------------
local function openTargetPicker()
	if not profile or busy then
		return
	end
	win.Close(true)
	UI.pickCharacter({
		Title = "ESCOLHER HER\u{d3}I PARA EVOLUIR",
		HeaderColor = "gold",
		Icon = "star",
		Subtitle = "Escolha o personagem principal que receber\u{e1} +1 estrela (+5% atributos)",
		ActionLabel = "ESCOLHER ESTE",
		ActionColor = "gold",
		ReturnTo = "StarEvolution",
		SelectedUid = targetUid,
		GetBadge = function(uid, m, _def, prof)
			if uid == targetUid then
				return "SELECIONADO", "gold"
			end
			if (m.Stars or 0) >= Summon.Stars.Max then
				return "M\u{c1}X 5", "grey"
			end
			if typeof(prof.Team) == "table" and table.find(prof.Team, uid) ~= nil then
				return "NO TIME", "green"
			end
			return nil, nil
		end,
		IsEligible = function(_uid, m)
			if (m.Stars or 0) >= Summon.Stars.Max then
				return false, "Este her\u{f3}i j\u{e1} atingiu o m\u{e1}ximo de 5 estrelas."
			end
			return true, nil
		end,
		OnPick = function(uid)
			if targetUid ~= uid then
				targetUid = uid
				sacUids = { nil, nil }
			end
			showMsg(true, "")
			UI.play("click")
			return true, nil, true
		end,
	})
end

local function openSacrificePicker(slotIdx: number)
	if not profile or busy then
		return
	end
	local tm = targetUid and profile.Collection and profile.Collection[targetUid]
	local tDef = tm and Characters.Get(tm.CharacterId)
	if not tm or not tDef then
		showMsg(false, "Escolha primeiro o her\u{f3}i principal \u{e0} esquerda!")
		UI.play("error")
		return
	end
	win.Close(true)
	UI.pickCharacter({
		Title = "ESCOLHER C\u{d3}PIA #" .. slotIdx .. " DE " .. UI.upper(tDef.Name),
		HeaderColor = "purple",
		Icon = "star",
		Subtitle = "Escolha a c\u{f3}pia de " .. tDef.Name .. " que ser\u{e1} sacrificada (Favoritos e Time s\u{e3}o protegidos)",
		ActionLabel = "SACRIFICAR ESTA",
		ActionColor = "red",
		ReturnTo = "StarEvolution",
		SelectedUid = sacUids[slotIdx],
		GetBadge = function(uid, m, _def, _prof)
			if uid == targetUid then
				return "PRINCIPAL", "gold"
			end
			if sacUids[slotIdx] == uid then
				return "NO SLOT " .. slotIdx, "purple"
			end
			for i = 1, NEED_SAC do
				if i ~= slotIdx and sacUids[i] == uid then
					return "USADA", "grey"
				end
			end
			if m.CharacterId ~= tm.CharacterId then
				return "OUTRO", "grey"
			end
			if m.Favorite == true then
				return "FAVORITO", "red"
			end
			if profile and typeof(profile.Team) == "table" and table.find(profile.Team, uid) ~= nil then
				return "NO TIME", "blue"
			end
			return "C\u{d3}PIA OK", "green"
		end,
		IsEligible = function(uid, m)
			local reason = sacrificeBlockReason(uid, m, tm.CharacterId, slotIdx)
			if reason then
				return false, reason
			end
			return true, nil
		end,
		OnPick = function(uid)
			sacUids[slotIdx] = uid
			showMsg(true, "")
			UI.play("click")
			return true, nil, true
		end,
	})
end

local function autoFillSacrifices()
	if not profile or busy then
		return
	end
	local tm = targetUid and profile.Collection and profile.Collection[targetUid]
	local tDef = tm and Characters.Get(tm.CharacterId)
	if not tm or not tDef then
		showMsg(false, "Escolha primeiro o her\u{f3}i principal que vai evoluir!")
		UI.play("error")
		return
	end
	local candidates = {}
	for uid, m in pairs(profile.Collection) do
		if sacrificeBlockReason(uid, m, tm.CharacterId, nil) == nil then
			table.insert(candidates, {
				Uid = uid,
				Stars = m.Stars or 0,
				Level = m.Level or 1,
				Gen = Genetics.Average(m.Genetics),
			})
		end
	end
	-- Prioriza sacrificar copias sem estrelas, nivel mais baixo e menor genetica
	table.sort(candidates, function(a, b)
		if a.Stars ~= b.Stars then return a.Stars < b.Stars end
		if a.Level ~= b.Level then return a.Level < b.Level end
		if a.Gen ~= b.Gen then return a.Gen < b.Gen end
		return a.Uid < b.Uid
	end)
	local filled = 0
	for i = 1, NEED_SAC do
		if not sacUids[i] then
			for _, cand in ipairs(candidates) do
				local alreadyUsed = false
				for j = 1, NEED_SAC do
					if sacUids[j] == cand.Uid then
						alreadyUsed = true
						break
					end
				end
				if not alreadyUsed then
					sacUids[i] = cand.Uid
					filled += 1
					break
				end
			end
		end
	end
	refresh()
	if sacUids[1] and sacUids[2] then
		showMsg(true, "C\u{f3}pias preenchidas automaticamente! Confira e clique em EVOLUIR ESTRELA.")
		UI.play("click")
	else
		showMsg(false, string.format("Voc\u{ea} precisa de %d c\u{f3}pias livres de %s (n\u{e3}o favoritas e fora do Time).", NEED_SAC, tDef.Name))
		UI.play("error")
	end
end

pickTargetBtn.Activated:Connect(openTargetPicker)
targetCard.Root.Activated:Connect(openTargetPicker)
for i = 1, NEED_SAC do
	sacCards[i].Root.Activated:Connect(function()
		openSacrificePicker(i)
	end)
end
autoFillBtn.Activated:Connect(autoFillSacrifices)
clearSacBtn.Activated:Connect(function()
	sacUids = { nil, nil }
	showMsg(true, "Espa\u{e7}os de sacrif\u{ed}cio limpos.")
	UI.play("click")
	refresh()
end)

evolveBtn.Activated:Connect(function()
	if busy or evolveBtn:GetAttribute("Disabled") or not targetUid or not sacUids[1] or not sacUids[2] then
		return
	end
	busy = true
	refresh()
	local rf = Remotes:FindFirstChild("StarEvolve")
	local ok, msg = false, "Servi\u{e7}o indispon\u{ed}vel."
	if rf and rf:IsA("RemoteFunction") then
		local callOk, rOk, rMsg = pcall(rf.InvokeServer, rf, targetUid, { sacUids[1], sacUids[2] })
		if callOk then
			ok, msg = rOk == true, tostring(rMsg or "")
		end
	end
	busy = false
	if ok then
		sacUids = { nil, nil }
		UI.play("summon_legendary")
		showMsg(true, msg)
	else
		UI.play("error")
		showMsg(false, msg)
	end
	refresh()
end)

win.CloseButton.Activated:Connect(clearCardsVisual)

local function openWindow()
	if not profile or not profile.StarterChosen or UI.inBattle() then
		return
	end
	win.Open()
	refresh()
end

UI.onOpen("StarEvolution", function()
	if win.IsOpen() then
		clearCardsVisual()
		win.Close()
		return
	end
	openWindow()
end)

task.spawn(function()
	local ev = Remotes:WaitForChild("StarEvolutionOpen", 15)
	if ev and ev:IsA("RemoteEvent") then
		ev.OnClientEvent:Connect(openWindow)
	end
end)

Remotes:WaitForChild("ProfileUpdated").OnClientEvent:Connect(function(p)
	if typeof(p) == "table" then
		profile = p
		if win.IsOpen() then
			refresh()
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

UI.onBattle(function(inBattle)
	if inBattle and win.IsOpen() then
		clearCardsVisual()
		win.Close(true)
	end
end)

-- Giro suave dos retratos 3D enquanto a janela esta aberta
local tSpin = 0
RunService.RenderStepped:Connect(function(dt)
	if not win.IsOpen() then
		return
	end
	tSpin += dt
	if targetCard.Uid then
		targetCard.SetAngle(math.sin(tSpin * 0.85) * 0.35)
	end
	for i = 1, NEED_SAC do
		if sacCards[i].Uid then
			sacCards[i].SetAngle(math.sin(tSpin * 0.85 + i * 1.2) * 0.35)
		end
	end
end)
