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
local SoundService = game:GetService("SoundService")
local TweenService = game:GetService("TweenService")

local player = Players.LocalPlayer
local gui = script.Parent
local Remotes = ReplicatedStorage:WaitForChild("Remotes")
local Data = ReplicatedStorage:WaitForChild("Data")
local Characters = require(Data:WaitForChild("Characters"))
local Summon = require(Data:WaitForChild("Summon"))
local Genetics = require(Data:WaitForChild("Genetics"))
local AwakeningVfx = require(ReplicatedStorage:WaitForChild("AwakeningVfx"))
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
		Subtitle = "Mostrando apenas c\u{f3}pias de " .. tDef.Name .. " dispon\u{ed}veis para sacrif\u{ed}cio",
		EmptyMessage = "Nenhuma c\u{f3}pia livre de " .. tDef.Name .. " dispon\u{ed}vel (Favoritos, Time e Despertos s\u{e3}o protegidos).",
		ActionLabel = "SACRIFICAR ESTA",
		ActionColor = "red",
		ReturnTo = "StarEvolution",
		SelectedUid = sacUids[slotIdx],
		Filter = function(uid, m)
			return sacrificeBlockReason(uid, m, tm.CharacterId, slotIdx) == nil
		end,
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

--------------------------------------------------------------------
-- Animacao classica de Evolucao de Estrela (sincronizada com a musica)
--------------------------------------------------------------------
local evoSfxPlayers: { [string]: Sound } = {}
local function playEvoSfx(soundKey: string, pitchOverride: number?)
	pcall(function()
		local def = UI.Sounds[soundKey]
		if not def then
			return
		end
		local s = evoSfxPlayers[soundKey]
		if not s or not s.Parent then
			s = Instance.new("Sound")
			s.Name = "EvoSfx_" .. soundKey
			s.SoundId = "rbxassetid://" .. tostring(def.Id)
			s.Volume = def.Volume or 0.65
			s.SoundGroup = SoundService:FindFirstChild("Efeitos")
			s.Parent = SoundService
			evoSfxPlayers[soundKey] = s
		end
		s.PlaybackSpeed = pitchOverride or def.Pitch or 1
		s.TimePosition = 0
		s:Play()
	end)
end

local function stopAllEvoSfx()
	for _, s in pairs(evoSfxPlayers) do
		pcall(function()
			if s.IsPlaying then
				s:Stop()
			end
		end)
	end
end

local evoShowcase = UI.frame(canvas, { Name = "EvolutionShowcase", Size = UDim2.fromScale(1, 1), Position = UDim2.fromScale(0, 0), Visible = false, ZIndex = 50 })
local evoScrim = Instance.new("Frame")
evoScrim.Name = "Scrim"
evoScrim.Size = UDim2.fromScale(3, 3)
evoScrim.Position = UDim2.fromScale(0.5, 0.5)
evoScrim.AnchorPoint = Vector2.new(0.5, 0.5)
evoScrim.BackgroundColor3 = Color3.fromRGB(10, 8, 28)
evoScrim.BackgroundTransparency = 1
evoScrim.BorderSizePixel = 0
evoScrim.ZIndex = 50
evoScrim.Active = true
evoScrim.Parent = evoShowcase

local evoBurstMain = Instance.new("ImageLabel")
evoBurstMain.Name = "SunburstMain"
evoBurstMain.BackgroundTransparency = 1
evoBurstMain.Image = "rbxassetid://" .. tostring(UI.Icons.summon_sunburst)
evoBurstMain.ImageColor3 = Color3.fromRGB(255, 224, 92)
evoBurstMain.ImageTransparency = 1
evoBurstMain.Size = UDim2.fromScale(0.92, 0.92)
evoBurstMain.Position = UDim2.fromScale(0.5, 0.45)
evoBurstMain.AnchorPoint = Vector2.new(0.5, 0.5)
evoBurstMain.ZIndex = 51
evoBurstMain.Parent = evoShowcase
do
	local ar = Instance.new("UIAspectRatioConstraint")
	ar.AspectRatio = 1
	ar.Parent = evoBurstMain
end

local evoBurstInner = Instance.new("ImageLabel")
evoBurstInner.Name = "SunburstInner"
evoBurstInner.BackgroundTransparency = 1
evoBurstInner.Image = "rbxassetid://" .. tostring(UI.Icons.summon_sunburst)
evoBurstInner.ImageColor3 = Color3.fromRGB(255, 248, 200)
evoBurstInner.ImageTransparency = 1
evoBurstInner.Size = UDim2.fromScale(0.64, 0.64)
evoBurstInner.Position = UDim2.fromScale(0.5, 0.45)
evoBurstInner.AnchorPoint = Vector2.new(0.5, 0.5)
evoBurstInner.ZIndex = 52
evoBurstInner.Parent = evoShowcase
do
	local ar = Instance.new("UIAspectRatioConstraint")
	ar.AspectRatio = 1
	ar.Parent = evoBurstInner
end

local evoRing = Instance.new("Frame")
evoRing.Name = "PulseRing"
evoRing.Size = UDim2.fromScale(0.22, 0.22)
evoRing.Position = UDim2.fromScale(0.5, 0.45)
evoRing.AnchorPoint = Vector2.new(0.5, 0.5)
evoRing.BackgroundTransparency = 1
evoRing.Visible = false
evoRing.ZIndex = 53
evoRing.Parent = evoShowcase
do
	local ar = Instance.new("UIAspectRatioConstraint")
	ar.AspectRatio = 1
	ar.Parent = evoRing
	local rc = Instance.new("UICorner")
	rc.CornerRadius = UDim.new(0.5, 0)
	rc.Parent = evoRing
end
local evoRingStroke = Instance.new("UIStroke")
evoRingStroke.Thickness = 6
evoRingStroke.Color = T.Palette.gold
evoRingStroke.Parent = evoRing

local function makeEvoOrb(name: string, sizeScale: number, col: Color3, zIdx: number)
	local orb = Instance.new("Frame")
	orb.Name = name
	orb.Size = UDim2.fromScale(sizeScale, sizeScale)
	orb.Position = UDim2.fromScale(0.5, 0.45)
	orb.AnchorPoint = Vector2.new(0.5, 0.5)
	orb.BackgroundColor3 = col
	orb.BorderSizePixel = 0
	orb.Visible = false
	orb.ZIndex = zIdx
	local ar = Instance.new("UIAspectRatioConstraint")
	ar.AspectRatio = 1
	ar.Parent = orb
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0.5, 0)
	c.Parent = orb
	local sc = Instance.new("UIScale")
	sc.Parent = orb
	orb.Parent = evoShowcase
	return orb, sc
end

local evoCoreOrb, evoCoreScale = makeEvoOrb("CoreOrb", 0.16, Color3.fromRGB(255, 248, 200), 54)
local evoSacOrbL, evoSacScaleL = makeEvoOrb("SacOrbL", 0.10, Color3.fromRGB(255, 210, 72), 54)
local evoSacOrbR, evoSacScaleR = makeEvoOrb("SacOrbR", 0.10, Color3.fromRGB(255, 210, 72), 54)

local evoFxLayer = UI.frame(evoShowcase, { Name = "Particles", Size = UDim2.fromScale(1, 1), ZIndex = 53 })

local evoHeroHolder = UI.frame(evoShowcase, {
	Name = "HeroStage",
	Size = UDim2.fromScale(0.46, 0.54),
	Position = UDim2.fromScale(0.5, 0.44),
	AnchorPoint = Vector2.new(0.5, 0.5),
	Aspect = 0.92,
	Visible = false,
	ZIndex = 55,
})
local evoHeroScale = Instance.new("UIScale")
evoHeroScale.Scale = 0.1
evoHeroScale.Parent = evoHeroHolder

local evoHeroView = Instance.new("ViewportFrame")
evoHeroView.Name = "HeroViewport"
evoHeroView.Size = UDim2.fromScale(1, 1)
evoHeroView.BackgroundTransparency = 1
evoHeroView.Ambient = Color3.fromRGB(215, 210, 232)
evoHeroView.LightColor = Color3.fromRGB(255, 250, 236)
evoHeroView.LightDirection = Vector3.new(-0.35, -0.9, -0.55)
evoHeroView.ZIndex = 56
evoHeroView.Parent = evoHeroHolder

local evoBanner, evoBannerFace = UI.panel(evoShowcase, {
	Name = "EvoBanner",
	Size = UDim2.fromScale(0.42, 0.088),
	Position = UDim2.fromScale(0.5, 0.085),
	AnchorPoint = Vector2.new(0.5, 0.5),
	Color = "lendario",
	Corner = T.Corner.Pill,
	MaxSize = Vector2.new(460, 56),
	Visible = false,
	ZIndex = 57,
})
local evoBannerScale = Instance.new("UIScale")
evoBannerScale.Parent = evoBanner
UI.icon(evoBannerFace, "star", { Name = "IconL", Size = UDim2.fromScale(0.11, 0.78), Position = UDim2.fromScale(0.045, 0.5), AnchorPoint = Vector2.new(0, 0.5), AspectAxis = Enum.DominantAxis.Height, ZIndex = 58 })
UI.icon(evoBannerFace, "star", { Name = "IconR", Size = UDim2.fromScale(0.11, 0.78), Position = UDim2.fromScale(0.955, 0.5), AnchorPoint = Vector2.new(1, 0.5), AspectAxis = Enum.DominantAxis.Height, ZIndex = 58 })
local evoBannerText = UI.text(evoBannerFace, "EVOLU\u{c7}\u{c3}O DE ESTRELA!", {
	Name = "Text",
	Size = UDim2.fromScale(0.70, 0.78),
	Position = UDim2.fromScale(0.15, 0.11),
	Role = "Heading",
	ZIndex = 58,
})

local evoInfoBox = UI.frame(evoShowcase, {
	Name = "InfoBox",
	Size = UDim2.fromScale(0.66, 0.21),
	Position = UDim2.fromScale(0.5, 0.775),
	AnchorPoint = Vector2.new(0.5, 0.5),
	Visible = false,
	ZIndex = 57,
})
local evoStarsRow = UI.frame(evoInfoBox, {
	Name = "StarsRow",
	Size = UDim2.fromScale(0.46, 0.34),
	Position = UDim2.fromScale(0.5, 0.02),
	AnchorPoint = Vector2.new(0.5, 0),
	ZIndex = 58,
})
local evoStarIcons = {}
local evoStarScales = {}
for sIdx = 1, Summon.Stars.Max do
	local holder = UI.frame(evoStarsRow, {
		Name = "Star" .. sIdx,
		Size = UDim2.fromScale(0.18, 1),
		Position = UDim2.fromScale((sIdx - 1) * 0.205, 0),
		Aspect = 1,
		AspectAxis = Enum.DominantAxis.Height,
		ZIndex = 58,
	})
	local sc = Instance.new("UIScale")
	sc.Parent = holder
	local ic = UI.icon(holder, "star", {
		Name = "Icon",
		Size = UDim2.fromScale(1, 1),
		ZIndex = 59,
	})
	evoStarIcons[sIdx] = ic
	evoStarScales[sIdx] = sc
end
local evoHeroNameLbl = UI.text(evoInfoBox, "", {
	Name = "HeroName",
	Size = UDim2.fromScale(1, 0.36),
	Position = UDim2.fromScale(0, 0.38),
	Role = "Title",
	Color = "onDark",
	ZIndex = 58,
})
local evoBonusLbl = UI.text(evoInfoBox, "", {
	Name = "Bonus",
	Size = UDim2.fromScale(1, 0.24),
	Position = UDim2.fromScale(0, 0.76),
	Role = "Body",
	Color = "gold",
	ZIndex = 58,
})

local evoFlash = Instance.new("Frame")
evoFlash.Name = "Flash"
evoFlash.Size = UDim2.fromScale(1, 1)
evoFlash.BackgroundColor3 = Color3.fromRGB(255, 248, 210)
evoFlash.BackgroundTransparency = 1
evoFlash.BorderSizePixel = 0
evoFlash.ZIndex = 60
evoFlash.Parent = evoShowcase

local evoSkipFlag = false
local evoExitFlag = false
local evoSkipBtn = UI.button(evoShowcase, {
	Name = "SkipEvo",
	Text = "PULAR",
	Icon = "arrow",
	Layout = "row",
	Color = "slot",
	Size = UDim2.fromScale(0.16, 0.082),
	Position = UDim2.fromScale(0.97, 0.945),
	AnchorPoint = Vector2.new(1, 1),
	MaxSize = Vector2.new(170, 48),
	Role = "Small",
	ZIndex = 62,
	Visible = false,
	OnClick = function()
		evoSkipFlag = true
	end,
})
local evoContinueBtn = UI.button(evoShowcase, {
	Name = "ContinueEvo",
	Text = "CONTINUAR",
	Icon = "tick",
	Layout = "row",
	Color = "green",
	Size = UDim2.fromScale(0.24, 0.085),
	Position = UDim2.fromScale(0.5, 0.95),
	AnchorPoint = Vector2.new(0.5, 1),
	MaxSize = Vector2.new(240, 52),
	Role = "Body",
	ZIndex = 62,
	Visible = false,
	OnClick = function()
		evoExitFlag = true
	end,
})

local function spawnEvoSparkles(color: Color3, count: number, centerY: number?)
	local cy = centerY or 0.45
	for i = 1, count do
		local angle = (i / count) * math.pi * 2 + math.rad((i * 23) % 29)
		local star = Instance.new("ImageLabel")
		star.BackgroundTransparency = 1
		star.Image = "rbxassetid://" .. tostring(UI.Icons.sparkle)
		star.ImageColor3 = if i % 3 == 0 then Color3.fromRGB(255, 250, 210) else color
		star.Size = UDim2.fromScale(0.055, 0.055)
		star.Position = UDim2.fromScale(0.5, cy)
		star.AnchorPoint = Vector2.new(0.5, 0.5)
		star.ZIndex = 54
		star.Parent = evoFxLayer
		local ar = Instance.new("UIAspectRatioConstraint")
		ar.AspectRatio = 1
		ar.Parent = star
		local dist = 0.26 + (i % 4) * 0.075
		local tx = 0.5 + math.cos(angle) * dist
		local ty = cy + math.sin(angle) * (dist * 1.15)
		local tw = TweenService:Create(star, TweenInfo.new(0.9, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
			Position = UDim2.fromScale(tx, ty),
			ImageTransparency = 1,
			Size = UDim2.fromScale(0.014, 0.014),
			Rotation = if i % 2 == 0 then 200 else -200,
		})
		tw:Play()
		tw.Completed:Connect(function()
			if star and star.Parent then
				star:Destroy()
			end
		end)
	end
end

local function frameEvoModel(view: ViewportFrame, model: Model)
	local cf, size = model:GetBoundingBox()
	local rootPart = model:FindFirstChild("HumanoidRootPart") or model:FindFirstChild("Head")
	local front = if rootPart and rootPart:IsA("BasePart") then rootPart.CFrame.LookVector else Vector3.new(0, 0, -1)
	front = Vector3.new(front.X, 0, front.Z)
	front = if front.Magnitude > 0.01 then front.Unit else Vector3.new(0, 0, -1)
	local fov = 32
	local span = math.max(size.Y, size.X * 1.12, 3.2)
	local dist = (span * 0.62) / math.tan(math.rad(fov * 0.5))
	local target = cf.Position + Vector3.new(0, size.Y * 0.02, 0)
	local cam = view:FindFirstChildOfClass("Camera") or Instance.new("Camera")
	cam.FieldOfView = fov
	cam.Parent = view
	view.CurrentCamera = cam
	return { Cam = cam, Target = target, Front = front, Dist = dist, Lift = size.Y * 0.06 }
end

local function waitEvo(seconds: number): boolean
	local t0 = os.clock()
	while (os.clock() - t0) < seconds do
		if evoSkipFlag or evoExitFlag then
			return false
		end
		RunService.RenderStepped:Wait()
	end
	return true
end

local function playEvolutionShowcase(info: { CharacterId: string, OldStars: number, NewStars: number, Level: number, Awakened: boolean, Rarity: string })
	local def = Characters.Get(info.CharacterId)
	if not def then
		return
	end
	local rCol = T.Rarity[info.Rarity] or T.Palette.gold
	local goldCol = Color3.fromRGB(255, 214, 68)
	local isMax = info.NewStars >= Summon.Stars.Max

	evoSkipFlag = false
	evoExitFlag = false
	evoShowcase.Visible = true
	evoScrim.BackgroundTransparency = 1
	evoFlash.BackgroundTransparency = 1
	evoBurstMain.ImageTransparency = 1
	evoBurstInner.ImageTransparency = 1
	evoRing.Visible = false
	evoHeroHolder.Visible = false
	evoBanner.Visible = false
	evoInfoBox.Visible = false
	evoSkipBtn.Visible = false
	evoContinueBtn.Visible = false
	UI.clear(evoHeroView)
	UI.clear(evoFxLayer)

	-- Pre-carrega o modelo 3D completo durante a carga para zero pop-in no clarão
	local evoModel: Model? = nil
	local evoFraming = nil
	local folder = ReplicatedStorage:FindFirstChild("CharacterPreviews")
	local src = folder and (folder:FindFirstChild(def.ModelName) or folder:FindFirstChild("Kaen"))
	if src then
		evoModel = src:Clone()
		evoModel.Parent = evoHeroView
		if info.Awakened then
			AwakeningVfx.ApplyViewportPreview(evoModel, info.CharacterId, true)
		end
		evoFraming = frameEvoModel(evoHeroView, evoModel)
	end

	-- Loop de rotacao suave do Sunburst + modelo 3D durante o showcase
	local rotAngle = 0
	local spinConn = RunService.RenderStepped:Connect(function(dt)
		evoBurstMain.Rotation = (evoBurstMain.Rotation + dt * 32) % 360
		evoBurstInner.Rotation = (evoBurstInner.Rotation - dt * 52) % 360
		if evoFraming and evoHeroHolder.Visible then
			rotAngle += dt * 0.95
			local dir = (CFrame.fromAxisAngle(Vector3.yAxis, rotAngle) * evoFraming.Front)
			local pos = evoFraming.Target + dir * evoFraming.Dist + Vector3.new(0, evoFraming.Lift, 0)
			evoFraming.Cam.CFrame = CFrame.lookAt(pos, evoFraming.Target)
		end
	end)

	-- FASE 1 (0.00s .. 1.25s): Convergencia das 2 copias + crescendo musical (summon_charge + summon_shimmer)
	playEvoSfx("summon_charge", 0.88)
	playEvoSfx("summon_shimmer", 1.12)
	TweenService:Create(evoScrim, TweenInfo.new(0.26, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { BackgroundTransparency = 0.22 }):Play()

	evoCoreOrb.Visible = true
	evoCoreOrb.BackgroundColor3 = Color3.fromRGB(255, 245, 195)
	evoCoreScale.Scale = 0.25
	TweenService:Create(evoCoreScale, TweenInfo.new(1.22, Enum.EasingStyle.Quad, Enum.EasingDirection.In), { Scale = 1.45 }):Play()

	evoSacOrbL.Visible = true
	evoSacOrbL.Position = UDim2.fromScale(0.18, 0.45)
	evoSacScaleL.Scale = 1
	evoSacOrbR.Visible = true
	evoSacOrbR.Position = UDim2.fromScale(0.82, 0.45)
	evoSacScaleR.Scale = 1
	TweenService:Create(evoSacOrbL, TweenInfo.new(1.18, Enum.EasingStyle.Cubic, Enum.EasingDirection.In), { Position = UDim2.fromScale(0.5, 0.45) }):Play()
	TweenService:Create(evoSacOrbR, TweenInfo.new(1.18, Enum.EasingStyle.Cubic, Enum.EasingDirection.In), { Position = UDim2.fromScale(0.5, 0.45) }):Play()
	TweenService:Create(evoSacScaleL, TweenInfo.new(1.18, Enum.EasingStyle.Quad, Enum.EasingDirection.In), { Scale = 0.35 }):Play()
	TweenService:Create(evoSacScaleR, TweenInfo.new(1.18, Enum.EasingStyle.Quad, Enum.EasingDirection.In), { Scale = 0.35 }):Play()

	task.delay(0.32, function()
		if evoShowcase.Visible and not evoSkipFlag and not evoContinueBtn.Visible then
			evoSkipBtn.Visible = true
		end
	end)

	waitEvo(1.22)

	-- FASE 2 (t = 1.22s): Climax! Dispara a musica da evolucao (summon_legendary 4.81s) sincronizada com flash + sunburst + heroi 3D!
	evoCoreOrb.Visible = false
	evoSacOrbL.Visible = false
	evoSacOrbR.Visible = false

	if not evoSkipFlag then
		playEvoSfx("summon_legendary", 1.0)
		playEvoSfx("summon_reveal", 1.05)

		-- Flash radiante na tela
		evoFlash.BackgroundColor3 = Color3.fromRGB(255, 248, 210)
		evoFlash.BackgroundTransparency = 0.08
		TweenService:Create(evoFlash, TweenInfo.new(0.65, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { BackgroundTransparency = 1 }):Play()

		-- Anel expansivo
		evoRing.Visible = true
		evoRing.Size = UDim2.fromScale(0.18, 0.18)
		evoRingStroke.Color = goldCol
		evoRingStroke.Transparency = 0.05
		TweenService:Create(evoRing, TweenInfo.new(0.75, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { Size = UDim2.fromScale(0.98, 0.98) }):Play()
		TweenService:Create(evoRingStroke, TweenInfo.new(0.75), { Transparency = 1 }):Play()

		-- Explosao de brilhos + Sunburst duplo giratorio
		spawnEvoSparkles(goldCol, 18, 0.45)
		evoBurstMain.ImageColor3 = if isMax then Color3.fromRGB(255, 224, 92) else rCol:Lerp(goldCol, 0.65)
		evoBurstMain.ImageTransparency = 0.14
		evoBurstInner.ImageTransparency = 0.24

		-- Heroi 3D explode em destaque no centro da tela
		evoHeroHolder.Visible = true
		evoHeroScale.Scale = 0.12
		TweenService:Create(evoHeroScale, TweenInfo.new(0.52, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()

		-- Banner superior entra no compasso seguinte (0.28s)
		waitEvo(0.28)
	end

	-- Preenche textos e estrelas (tambem usado se o jogador pulou)
	evoHeroHolder.Visible = true
	evoHeroScale.Scale = 1
	evoBurstMain.ImageTransparency = 0.16
	evoBurstInner.ImageTransparency = 0.28

	evoBannerText.Text = if isMax then "ESTRELA M\u{c1}XIMA ALCAN\u{c7}ADA!" else "EVOLU\u{c7}\u{c3}O DE ESTRELA!"
	evoBanner.Visible = true
	evoBannerScale.Scale = if evoSkipFlag then 1 else 0.4
	if not evoSkipFlag then
		TweenService:Create(evoBannerScale, TweenInfo.new(0.38, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()
	end

	evoHeroNameLbl.Text = UI.upper(def.Name)
	evoBonusLbl.Text = string.format(
		"%d -> %d ESTRELAS  |  +%d%% ATRIBUTOS (Nv. %d)",
		info.OldStars, info.NewStars, info.NewStars * 5, info.Level
	)
	for sIdx = 1, Summon.Stars.Max do
		local ic = evoStarIcons[sIdx]
		local sc = evoStarScales[sIdx]
		if sIdx <= info.OldStars then
			ic.ImageColor3 = Color3.fromRGB(255, 214, 68)
			ic.ImageTransparency = 0
			sc.Scale = 1
		elseif sIdx == info.NewStars and not evoSkipFlag then
			-- Nova estrela comeca apagada e acende explodindo no 2o pico da fanfarra!
			ic.ImageColor3 = Color3.fromRGB(95, 102, 138)
			ic.ImageTransparency = 0.55
			sc.Scale = 0.72
		elseif sIdx == info.NewStars then
			ic.ImageColor3 = Color3.fromRGB(255, 228, 95)
			ic.ImageTransparency = 0
			sc.Scale = 1.15
		else
			ic.ImageColor3 = Color3.fromRGB(85, 92, 128)
			ic.ImageTransparency = 0.62
			sc.Scale = 0.85
		end
	end
	evoInfoBox.Visible = true

	-- FASE 3 (t = ~2.05s): Segundo pico da musica summon_legendary -> Nova Estrela acende explodindo!
	if not evoSkipFlag and waitEvo(0.62) then
		local newIc = evoStarIcons[info.NewStars]
		local newSc = evoStarScales[info.NewStars]
		if newIc and newSc then
			newIc.ImageColor3 = Color3.fromRGB(255, 232, 96)
			newIc.ImageTransparency = 0
			newSc.Scale = 1.75
			TweenService:Create(newSc, TweenInfo.new(0.46, Enum.EasingStyle.Elastic, Enum.EasingDirection.Out), { Scale = 1.14 }):Play()
		end
		playEvoSfx("reward", 1.12)
		evoFlash.BackgroundColor3 = Color3.fromRGB(255, 238, 150)
		evoFlash.BackgroundTransparency = 0.55
		TweenService:Create(evoFlash, TweenInfo.new(0.45, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { BackgroundTransparency = 1 }):Play()
		spawnEvoSparkles(Color3.fromRGB(255, 224, 92), 14, 0.72)

		-- Segundo anel no clímax da nova estrela
		evoRing.Visible = true
		evoRing.Size = UDim2.fromScale(0.24, 0.24)
		evoRingStroke.Color = Color3.fromRGB(255, 240, 145)
		evoRingStroke.Transparency = 0.15
		TweenService:Create(evoRing, TweenInfo.new(0.65, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { Size = UDim2.fromScale(0.86, 0.86) }):Play()
		TweenService:Create(evoRingStroke, TweenInfo.new(0.65), { Transparency = 1 }):Play()
		waitEvo(0.55)
	end

	-- Libera botao CONTINUAR (fica brilhando ate o jogador clicar)
	evoSkipBtn.Visible = false
	evoContinueBtn.Visible = true
	if evoSkipFlag then
		stopAllEvoSfx()
	end
	while not evoExitFlag and evoShowcase.Visible do
		RunService.RenderStepped:Wait()
	end

	spinConn:Disconnect()
	if evoModel then
		evoModel:Destroy()
	end
	UI.clear(evoHeroView)
	UI.clear(evoFxLayer)
	evoShowcase.Visible = false
end

evolveBtn.Activated:Connect(function()
	if busy or evolveBtn:GetAttribute("Disabled") or not targetUid or not sacUids[1] or not sacUids[2] then
		return
	end
	local tmSnap = profile and profile.Collection and profile.Collection[targetUid]
	local tDefSnap = tmSnap and Characters.Get(tmSnap.CharacterId)
	local evoInfo = if tmSnap and tDefSnap then {
		CharacterId = tmSnap.CharacterId,
		OldStars = math.floor(tonumber(tmSnap.Stars) or 0),
		NewStars = math.floor(tonumber(tmSnap.Stars) or 0) + 1,
		Level = math.floor(tonumber(tmSnap.Level) or 1),
		Awakened = tmSnap.Awakened == true,
		Rarity = tDefSnap.Rarity,
	} else nil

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
	if ok then
		sacUids = { nil, nil }
		showMsg(true, msg)
		if evoInfo then
			playEvolutionShowcase(evoInfo)
		else
			UI.play("summon_legendary")
		end
	else
		UI.play("error")
		showMsg(false, msg)
	end
	busy = false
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
	if inBattle then
		evoExitFlag = true
		evoShowcase.Visible = false
		stopAllEvoSfx()
		if win.IsOpen() then
			clearCardsVisual()
			win.Close(true)
		end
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
