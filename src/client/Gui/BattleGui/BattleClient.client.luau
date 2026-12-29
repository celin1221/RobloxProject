--[[
	BattleClient (GDD secoes 5 e 10)
	So mostra a batalha e envia a escolha do jogador. Nenhum calculo acontece aqui.

	Suporta batalhas 1x1 (classico) e 2x2 (Em Dupla, estilo Pokemon):
	  - 1x1: 1 cartao por lado, menu Lutar / Mochila / Time / Fugir, golpes 2x2.
	  - 2x2: 2 cartoes de inimigo em cima a direita (escalonados) e 2 cartoes do jogador embaixo a esquerda
	         (destaque dourado no lutador que esta escolhendo), selecao sequencial Slot 1 -> Slot 2 com
	         botao VOLTAR, seletor de alvo com indicador de efetividade de tipo (2x / 0.5x) e opcao de aliado,
	         badge AREA em golpes que atingem ambos os adversarios, e substituicao dupla.
	Visual: ReplicatedStorage/UI (escala relativa, toque minimo 44 px, animacoes e sons).
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local Debris = game:GetService("Debris")
local GuiService = game:GetService("GuiService")
local ContentProvider = game:GetService("ContentProvider")

local player = Players.LocalPlayer
local gui = script.Parent
local Remotes = ReplicatedStorage:WaitForChild("Remotes")
local StartBattle = Remotes:WaitForChild("StartBattle")
local SubmitAction = Remotes:WaitForChild("SubmitAction")
local BattleUpdate = Remotes:WaitForChild("BattleUpdate")
local BattleEnd = Remotes:WaitForChild("BattleEnd")
local TowerRunAction = Remotes:WaitForChild("TowerRunAction")
local DataFolder = ReplicatedStorage:WaitForChild("Data")
local Characters = require(DataFolder:WaitForChild("Characters"))
local TypeChart = require(DataFolder:WaitForChild("TypeChart"))
local Moves = require(DataFolder:WaitForChild("Moves"))
local Items = require(DataFolder:WaitForChild("Items"))
local DamageCalc = require(ReplicatedStorage:WaitForChild("Core"):WaitForChild("DamageCalc"))
local VfxController = require(ReplicatedStorage:WaitForChild("VfxController"))
local StatusVfx = require(ReplicatedStorage:WaitForChild("StatusVfx"))
local AwakeningVfx = require(ReplicatedStorage:WaitForChild("AwakeningVfx"))
local CombatAnimator = require(ReplicatedStorage:WaitForChild("CombatAnimator"))
local BattleCameraDirector = require(ReplicatedStorage:WaitForChild("BattleCameraDirector"))
local UI = require(ReplicatedStorage:WaitForChild("UI"))
local CS = require(ReplicatedStorage:WaitForChild("ClientSettings"))
local T = UI.Theme

local BATTLE_FOV = 50
local SKIP_PRELOAD_ANIMS = { Idle = true, Walk = true, Mine = true }

-- Carrega antes as animacoes do modelo em campo (ignora Idle/Walk/Mine e procedurais do CombatAnimator)
local function preloadModel(model)
	local folder = model and model:FindFirstChild("Animations")
	if folder then
		local list = {}
		for _, child in ipairs(folder:GetChildren()) do
			if child:IsA("Animation") and not SKIP_PRELOAD_ANIMS[child.Name] and not CombatAnimator.Has(child.Name) then
				table.insert(list, child)
			end
		end
		if #list > 0 then
			task.spawn(function()
				pcall(ContentProvider.PreloadAsync, ContentProvider, list)
			end)
		end
	end
end

local STATUS_BADGE = {
	Burn = { "QUE", Color3.fromRGB(255, 110, 40) },
	Poison = { "VEN", Color3.fromRGB(168, 85, 247) },
	Toxic = { "TOX", Color3.fromRGB(142, 36, 224) },
	Paralysis = { "PAR", Color3.fromRGB(230, 190, 30) },
	Sleep = { "SON", Color3.fromRGB(125, 130, 160) },
	Freeze = { "CON", Color3.fromRGB(80, 190, 240) },
}

local STAT_ORDER = { "Attack", "Defense", "Speed", "Accuracy" }
local STAT_SHORT = {
	Attack = "ATQ",
	Defense = "DEF",
	Speed = "VEL",
	Accuracy = "PRE",
}

local function formatStageText(stat: string, stage: number): string
	local short = STAT_SHORT[stat] or stat
	if stage == 0 then
		return short .. " 0%"
	end
	local mult = DamageCalc.StageMultiplier(stage)
	local pct = math.floor((mult - 1) * 100 + (if mult >= 1 then 0.5 else -0.5))
	local sign = if pct > 0 then "+" else ""
	return string.format("%s %s%d%%", short, sign, pct)
end

local function typeColor(t)
	return T.Types[t] or TypeChart.Color[t] or T.Palette.grey
end

--------------------------------------------------------------------
-- Montagem da tela
--------------------------------------------------------------------
local canvas = UI.screen(gui)

-- HUD minimalista da Torre Infinita Rogue-like (centralizado logo abaixo do Log de batalha + linha de Modificadores)
local runHudBar = UI.panel(canvas, {
	Name = "TowerRunHud",
	Size = UDim2.fromScale(0.46, 0.110),
	Position = UDim2.fromScale(0.5, 0.145),
	AnchorPoint = Vector2.new(0.5, 0),
	MaxSize = Vector2.new(560, 74),
	Color = "panel",
	Corner = 0.18,
	StrokeColor = T.GoldTrim,
	StrokeMult = 0.72,
	Visible = false,
	ZIndex = 12,
})
local runHudFace = runHudBar:FindFirstChild("Face") :: Frame
local runHudHeader = UI.text(runHudFace, "", {
	Name = "RunHeader",
	Size = UDim2.fromScale(0.47, 0.38),
	Position = UDim2.fromScale(0.03, 0.10),
	Role = "Small",
	Color = "gold",
	AlignX = Enum.TextXAlignment.Left,
	StrokeMult = 0.4,
	ZIndex = 13,
})
local runHudTokBox = UI.frame(runHudFace, {
	Name = "TokenBox",
	Size = UDim2.fromScale(0.20, 0.40),
	Position = UDim2.fromScale(0.715, 0.09),
	AnchorPoint = Vector2.new(1, 0),
	ZIndex = 13,
})
UI.icon(runHudTokBox, "tower_token", {
	Name = "TokenIcon",
	Size = UDim2.fromScale(0.36, 0.92),
	Position = UDim2.fromScale(0.02, 0.5),
	AnchorPoint = Vector2.new(0, 0.5),
	AspectAxis = Enum.DominantAxis.Height,
	ZIndex = 14,
})
local runHudTokensLbl = UI.text(runHudTokBox, "0", {
	Name = "TokenQty",
	Size = UDim2.fromScale(0.62, 0.94),
	Position = UDim2.fromScale(0.98, 0.5),
	AnchorPoint = Vector2.new(1, 0.5),
	Role = "Body",
	Color = "gold",
	AlignX = Enum.TextXAlignment.Right,
	StrokeMult = 0.45,
	ZIndex = 14,
})
local pauseConfirmUntil = 0
local pauseBusy = false
local pauseBattleBtn = UI.button(runHudFace, {
	Name = "PauseBattleBtn",
	Text = "PAUSAR RUN",
	Color = "orange",
	Role = "Small",
	Size = UDim2.fromScale(0.235, 0.37),
	Position = UDim2.fromScale(0.968, 0.10),
	AnchorPoint = Vector2.new(1, 0),
	Corner = 0.24,
	Shadow = false,
	ZIndex = 14,
})
local runHudChips = UI.frame(runHudFace, {
	Name = "Chips",
	Size = UDim2.fromScale(0.94, 0.42),
	Position = UDim2.fromScale(0.03, 0.52),
	ZIndex = 13,
})
do
	local hl = Instance.new("UIListLayout")
	hl.FillDirection = Enum.FillDirection.Horizontal
	hl.VerticalAlignment = Enum.VerticalAlignment.Center
	hl.Padding = UDim.new(0, 5)
	hl.SortOrder = Enum.SortOrder.LayoutOrder
	hl.Parent = runHudChips
end
-- Linha leve de modificadores/buffs gerais do time (logo abaixo do HUD de itens/reliquias)
local runModifiersLabel = UI.text(canvas, "", {
	Name = "TowerRunModifiers",
	Size = UDim2.fromScale(0.48, 0.050),
	Position = UDim2.fromScale(0.5, 0.264),
	AnchorPoint = Vector2.new(0.5, 0),
	MaxSize = Vector2.new(560, 36),
	Role = "Small",
	Color = "inkSoft",
	AlignX = Enum.TextXAlignment.Center,
	Wrap = true,
	Rich = true,
	StrokeMult = 0.65,
	Visible = false,
	ZIndex = 12,
})
local runTooltip, runTooltipFace = UI.panel(canvas, {
	Name = "TowerRunTooltip",
	Size = UDim2.fromScale(0.32, 0.14),
	Position = UDim2.fromScale(0.5, 0.29),
	MaxSize = Vector2.new(380, 96),
	Color = "slot",
	Corner = 0.20,
	StrokeColor = T.GoldTrim,
	StrokeMult = 0.72,
	Visible = false,
	ZIndex = 24,
})
local runTooltipTitle = UI.text(runTooltipFace, "", {
	Name = "Title",
	Size = UDim2.fromScale(0.94, 0.36),
	Position = UDim2.fromScale(0.03, 0.06),
	Role = "Small",
	Color = "gold",
	AlignX = Enum.TextXAlignment.Left,
	Rich = true,
	ZIndex = 25,
})
local runTooltipDesc = UI.text(runTooltipFace, "", {
	Name = "Desc",
	Size = UDim2.fromScale(0.94, 0.54),
	Position = UDim2.fromScale(0.03, 0.42),
	Role = "Small",
	Color = "onDark",
	AlignX = Enum.TextXAlignment.Left,
	Wrap = true,
	StrokeMult = 0.35,
	ZIndex = 25,
})

local function showRunTooltip(title: string, desc: string, anchor: GuiObject?)
	runTooltipTitle.Text = title
	runTooltipDesc.Text = desc
	if anchor then
		local pos = anchor.AbsolutePosition
		local sz = anchor.AbsoluteSize
		local cSz = canvas.AbsoluteSize
		local tipW = math.max(240, runTooltip.AbsoluteSize.X)
		local tipH = math.max(96, runTooltip.AbsoluteSize.Y)
		local x = math.clamp(pos.X, 8, math.max(8, cSz.X - tipW - 8))
		local y = pos.Y + sz.Y + 6
		if cSz.Y > 0 and y + tipH + 8 > cSz.Y then
			y = math.max(8, pos.Y - tipH - 6)
		end
		runTooltip.Position = UDim2.fromOffset(x, y)
	end
	runTooltip.Visible = true
end

local function hideRunTooltip()
	runTooltip.Visible = false
end

local currentRunHudData = nil

local function updateTowerRunHud(hudData)
	UI.clear(runHudChips)
	hideRunTooltip()
	currentRunHudData = if typeof(hudData) == "table" then hudData else nil
	if not currentRunHudData then
		runHudBar.Visible = false
		runModifiersLabel.Visible = false
		return
	end
	runHudBar.Visible = true
	local kindTag = if hudData.IsElite then " [ELITE]" elseif hudData.FloorKind == "Boss" then " [CHEFE]" elseif hudData.FloorKind == "Trainer" then " [TREINADOR]" else ""
	local curseTag = if (hudData.CurseFloors or 0) > 0 then (" | Mald." .. tostring(hudData.CurseFloors)) else ""
	runHudHeader.Text = string.format("ANDAR %d%s  |  %s%s",
		tonumber(hudData.Floor) or 1, kindTag, tostring(hudData.BiomeName or ""), curseTag)
	runHudTokensLbl.Text = tostring(tonumber(hudData.Tokens) or 0)

	local order = 0
	local function addChip(iconName: string, badgeTxt: string, colorTone: string, tipTitle: string, tipDesc: string)
		order += 1
		if order > 12 then
			return
		end
		local chip, cface = UI.panel(runHudChips, {
			Name = "Chip_" .. order,
			Class = "TextButton",
			Size = UDim2.fromOffset(30, 26),
			Color = colorTone,
			Corner = 0.30,
			Shadow = false,
			LayoutOrder = order,
			ZIndex = 14,
		})
		UI.icon(cface, iconName, {
			Name = "Icon",
			Size = UDim2.fromScale(0.70, 0.78),
			Position = UDim2.fromScale(0.5, 0.5),
			AnchorPoint = Vector2.new(0.5, 0.5),
			AspectAxis = Enum.DominantAxis.Height,
			ZIndex = 15,
		})
		if badgeTxt ~= "" then
			UI.text(cface, badgeTxt, {
				Name = "Qty",
				Size = UDim2.fromScale(0.58, 0.45),
				Position = UDim2.fromScale(0.98, 0.98),
				AnchorPoint = Vector2.new(1, 1),
				Role = "Small",
				Color = "gold",
				StrokeMult = 0.6,
				ZIndex = 16,
			})
		end
		chip.MouseEnter:Connect(function()
			showRunTooltip(tipTitle, tipDesc, chip)
		end)
		chip.MouseLeave:Connect(hideRunTooltip)
		chip.Activated:Connect(function()
			if runTooltip.Visible and runTooltipTitle.Text == tipTitle then
				hideRunTooltip()
			else
				showRunTooltip(tipTitle, tipDesc, chip)
			end
		end)
	end

	for _, rel in ipairs(hudData.Relics or {}) do
		local tone = if rel.Rarity == "Lendaria" then "lendario" elseif rel.Rarity == "Epica" then "epico" elseif rel.Rarity == "Rara" then "raro" else "panelAlt"
		local cntTxt = if (rel.Count or 1) > 1 then ("x" .. tostring(rel.Count)) else ""
		local holdersTxt = if typeof(rel.Holders) == "table" and #rel.Holders > 0
			then ("\nPortador: " .. table.concat(rel.Holders, ", "))
			else ""
		addChip(rel.Icon or "star", cntTxt, tone, string.format("<b>%s</b> (%s)", rel.Name, rel.Rarity or "Comum"), (rel.Desc or "") .. holdersTxt)
	end
	for _, pact in ipairs(hudData.Pacts or {}) do
		addChip(pact.Icon or "sword", "P", "red", string.format("<b>%s</b> (Pacto de Risco)", pact.Name), pact.Desc or "")
	end
	for itemId, qty in pairs(hudData.RunItems or {}) do
		if qty > 0 then
			local it = Items.Get(itemId)
			addChip("potion", "x" .. tostring(qty), "teal", string.format("<b>%s</b> (Item da Run)", it and it.Name or itemId), it and it.Description or "Consum\u{ed}vel da run.")
		end
	end
	if order == 0 then
		UI.text(runHudChips, "Sem rel\u{ed}quias ainda (Escolha no Andar 5)", {
			Name = "EmptyHint",
			Size = UDim2.fromScale(1, 0.9),
			Role = "Small",
			Color = "inkSoft",
			AlignX = Enum.TextXAlignment.Left,
			StrokeMult = 0.3,
			ZIndex = 14,
		})
	end
	local mods = hudData.Modifiers
	if typeof(mods) == "table" and #mods > 0 then
		runModifiersLabel.Text = "<font color='#FFD84A'><b>Modificadores:</b></font> " .. table.concat(mods, "  \u{b7}  ")
		runModifiersLabel.Visible = true
	else
		runModifiersLabel.Text = ""
		runModifiersLabel.Visible = false
	end
end
gui.DisplayOrder = 10
local root = UI.frame(canvas, { Name = "Root", Visible = false })

-- Cartao de vida estilo arte conceitual BATALHA (badge NV lateral + barra HP glossy + orbe animado de classe)
local function makeCard(name, anchor, position, isEnemy: boolean?)
	local holder, face = UI.panel(root, {
		Name = name, Size = UDim2.fromScale(0.30, 0.145), Position = position, AnchorPoint = anchor,
		Color = "panel", Corner = 0.22, Aspect = 3.1, MaxSize = Vector2.new(390, 126),
		StrokeColor = T.GoldTrim, StrokeMult = 0.85,
	})
	local scale = Instance.new("UIScale")
	scale.Parent = holder
	local borderStroke = face:FindFirstChildOfClass("UIStroke")
	local defaultStrokeColor = if borderStroke then borderStroke.Color else T.GoldTrim
	local defaultStrokeThick = if borderStroke then borderStroke.Thickness else 2

	-- Badge de Nivel proeminente na borda externa (azul para jogador, dourado/laranja para inimigo)
	local lvBadge, lvFace = UI.panel(holder, {
		Name = "LevelBadge",
		Color = if isEnemy then "orange" else "blue",
		Corner = 0.34,
		Shadow = false,
		StrokeColor = T.Outline,
		StrokeMult = 0.9,
		Size = UDim2.fromScale(0.18, 0.68),
		Position = UDim2.fromScale(if isEnemy then 0.96 else 0.04, 0.56),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Aspect = 1,
		AspectAxis = Enum.DominantAxis.Height,
		ZIndex = face.ZIndex + 4,
	})
	local _ = lvBadge
	UI.text(lvFace, "NV.", {
		Name = "LvTag",
		Size = UDim2.fromScale(0.9, 0.32),
		Position = UDim2.fromScale(0.5, 0.08),
		AnchorPoint = Vector2.new(0.5, 0),
		Role = "Small",
		Color = "goldSoft",
		StrokeMult = 0.5,
		ZIndex = lvFace.ZIndex + 1,
	})
	local level = UI.text(lvFace, "1", {
		Name = "Level",
		Size = UDim2.fromScale(0.92, 0.58),
		Position = UDim2.fromScale(0.5, 0.38),
		AnchorPoint = Vector2.new(0.5, 0),
		Role = "Heading",
		Color = "onDark",
		ZIndex = lvFace.ZIndex + 1,
	})
	level.TextWrapped = false

	-- Nome do personagem no topo do cartao
	local title = UI.text(face, "", {
		Name = "Title",
		Size = UDim2.fromScale(0.66, 0.34),
		Position = UDim2.fromScale(if isEnemy then 0.16 else 0.18, 0.08),
		Role = "Heading",
		AlignX = Enum.TextXAlignment.Center,
	})
	title.TextWrapped = false

	-- Orbe glossy animado da classe/elemento na borda interna (igual a arte conceitual dos orbes + BATALHA)
	local typeOrb, _, typeOrbIcon = UI.orb(face, "classe_espadachim", "grey", {
		Name = "TypeOrb",
		Size = UDim2.fromScale(0.16, 0.42),
		Position = UDim2.fromScale(if isEnemy then 0.06 else 0.94, 0.65),
		AnchorPoint = Vector2.new(if isEnemy then 0 else 1, 0.5),
		ZIndex = face.ZIndex + 3,
	})

	-- Barra de HP glossy centralizada com numeros sobrepostos (850 / 850)
	local bar = UI.bar(face, {
		Name = "Hp",
		Size = UDim2.fromScale(0.64, 0.32),
		Position = UDim2.fromScale(if isEnemy then 0.21 else 0.17, 0.49),
		FillColor = if isEnemy then "hpLow" else "hpHigh",
		ZIndex = face.ZIndex + 2,
	})
	local hpText = UI.text(bar, "", {
		Name = "HpText",
		Size = UDim2.fromScale(0.92, 0.84),
		Position = UDim2.fromScale(0.5, 0.5),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Role = "Small",
		Color = "onDark",
		StrokeMult = 0.65,
		ZIndex = bar.ZIndex + 3,
	})

	-- Chip de Status (QUE/VEN/TOX/PAR/SON/CON) abaixo do cartao
	local status = UI.chip(holder, "", "grey", {
		Name = "Status",
		Size = UDim2.fromScale(0.22, 0.24),
		Position = UDim2.fromScale(if isEnemy then 0.04 else 0.96, 1.04),
		AnchorPoint = Vector2.new(if isEnemy then 0 else 1, 0),
		Visible = false,
		ZIndex = face.ZIndex + 4,
	})

	-- Faixa externa de alteracoes de atributo (ATQ/DEF/VEL/PRE): sempre abaixo dos cartoes do topo
	local stagesBar = UI.frame(holder, {
		Name = "StagesBar",
		Size = UDim2.fromScale(0.96, 0.26),
		Position = UDim2.fromScale(if isEnemy then 0.04 else 0.02, 1.06),
		AnchorPoint = Vector2.new(0, 0),
		Visible = false,
		ZIndex = holder.ZIndex + 2,
	})
	local sl = Instance.new("UIListLayout")
	sl.FillDirection = Enum.FillDirection.Horizontal
	sl.HorizontalAlignment = if isEnemy then Enum.HorizontalAlignment.Right else Enum.HorizontalAlignment.Left
	sl.VerticalAlignment = Enum.VerticalAlignment.Top
	sl.Padding = UDim.new(0.02, 0)
	sl.SortOrder = Enum.SortOrder.LayoutOrder
	sl.Parent = stagesBar

	local stageChips = {}
	for idx, statKey in ipairs(STAT_ORDER) do
		local chip = UI.chip(stagesBar, "", "green", {
			Name = "Stage_" .. statKey,
			Size = UDim2.fromScale(0.31, 1),
			LayoutOrder = idx,
			Visible = false,
			ZIndex = holder.ZIndex + 3,
		})
		local lbl = chip.Face.Label
		lbl.TextWrapped = false
		lbl.Size = UDim2.fromScale(0.90, 0.82)
		lbl.Position = UDim2.fromScale(0.05, 0.09)
		local popScale = Instance.new("UIScale")
		popScale.Name = "PopScale"
		popScale.Parent = chip
		stageChips[statKey] = chip
	end

	local equipBar = nil
	if not isEnemy then
		equipBar = UI.frame(holder, {
			Name = "EquipBar",
			Size = UDim2.fromScale(0.96, 0.26),
			Position = UDim2.fromScale(0.02, 1.06),
			AnchorPoint = Vector2.new(0, 0),
			Visible = false,
			ZIndex = holder.ZIndex + 2,
		})
		local el = Instance.new("UIListLayout")
		el.FillDirection = Enum.FillDirection.Horizontal
		el.HorizontalAlignment = Enum.HorizontalAlignment.Left
		el.VerticalAlignment = Enum.VerticalAlignment.Top
		el.Padding = UDim.new(0.02, 0)
		el.SortOrder = Enum.SortOrder.LayoutOrder
		el.Parent = equipBar
	end

	return {
		Frame = holder, Face = face, Scale = scale,
		BorderStroke = borderStroke, DefaultStrokeColor = defaultStrokeColor, DefaultStrokeThick = defaultStrokeThick,
		Title = title, Level = level, TypeOrb = typeOrb, TypeIcon = typeOrbIcon, Status = status, Bar = bar, HpText = hpText,
		StagesBar = stagesBar, StageChips = stageChips, HasStages = false,
		EquipBar = equipBar, HasEquip = false,
	}
end

-- Barra vertical externa com as bolinhas do time (nas laterais superiores externas)
local function makeTeamPipsBar(name: string, anchor: Vector2, position: UDim2)
	local holder, face = UI.panel(root, {
		Name = name,
		Size = UDim2.fromScale(0.022, 0.145),
		Position = position,
		AnchorPoint = anchor,
		Color = "slot",
		Corner = T.Corner.Pill,
		Shadow = false,
		StrokeColor = T.GoldTrim,
		StrokeMult = 0.6,
		MaxSize = Vector2.new(26, 126),
		MinSize = Vector2.new(18, 72),
	})
	local pad = Instance.new("UIPadding")
	pad.PaddingTop = UDim.new(0, 5)
	pad.PaddingBottom = UDim.new(0, 5)
	pad.PaddingLeft = UDim.new(0, 3)
	pad.PaddingRight = UDim.new(0, 3)
	pad.Parent = face
	local vl = Instance.new("UIListLayout")
	vl.FillDirection = Enum.FillDirection.Vertical
	vl.HorizontalAlignment = Enum.HorizontalAlignment.Center
	vl.VerticalAlignment = Enum.VerticalAlignment.Center
	vl.Padding = UDim.new(0.04, 0)
	vl.SortOrder = Enum.SortOrder.LayoutOrder
	vl.Parent = face
	return { Frame = holder, Container = face }
end

local playerTeamPips = makeTeamPipsBar("PlayerTeamPips", Vector2.new(0, 0), UDim2.fromScale(0.008, 0.018))
local enemyTeamPips = makeTeamPipsBar("EnemyTeamPips", Vector2.new(1, 0), UDim2.fromScale(0.992, 0.018))

-- Cartoes de batalha no topo (Jogador na esquerda, Inimigo na direita — fiel a arte BATALHA!)
local enemyCards = {
	makeCard("EnemyCard1", Vector2.new(1, 0), UDim2.fromScale(0.958, 0.018), true),
	makeCard("EnemyCard2", Vector2.new(1, 0), UDim2.fromScale(0.958, 0.018), true),
}
enemyCards[2].Frame.Visible = false

local playerCards = {
	makeCard("PlayerCard1", Vector2.new(0, 0), UDim2.fromScale(0.042, 0.018), false),
	makeCard("PlayerCard2", Vector2.new(0, 0), UDim2.fromScale(0.042, 0.175), false),
}
playerCards[2].Frame.Visible = false

-- Faixas compactas de efeitos de campo/hazards por lado (visiveis apenas quando algum efeito esta ativo)
local function makeFieldBar(name: string, anchor: Vector2, position: UDim2, vertical: boolean)
	local bar = UI.frame(root, {
		Name = name,
		Size = if vertical then UDim2.fromScale(0.13, 0.19) else UDim2.fromScale(0.28, 0.038),
		Position = position,
		AnchorPoint = anchor,
		Visible = false,
		ZIndex = 3,
	})
	local ll = Instance.new("UIListLayout")
	ll.FillDirection = if vertical then Enum.FillDirection.Vertical else Enum.FillDirection.Horizontal
	ll.HorizontalAlignment = if vertical then Enum.HorizontalAlignment.Right else Enum.HorizontalAlignment.Left
	ll.VerticalAlignment = if vertical then Enum.VerticalAlignment.Top else Enum.VerticalAlignment.Center
	ll.Padding = UDim.new(0, 4)
	ll.SortOrder = Enum.SortOrder.LayoutOrder
	ll.Parent = bar
	return { Frame = bar, Vertical = vertical }
end

local playerFieldBar = makeFieldBar("PlayerFieldBar", Vector2.new(0, 0), UDim2.fromScale(0.042, 0.21), false)
local enemyFieldBar = makeFieldBar("EnemyFieldBar", Vector2.new(1, 0), UDim2.fromScale(0.958, 0.21), true)

-- Mensagem do turno (topo central entre os cartoes do jogador e do inimigo)
local logHolder, logFace = UI.panel(root, {
	Name = "Log",
	Size = UDim2.fromScale(0.32, 0.12),
	Position = UDim2.fromScale(0.5, 0.018),
	AnchorPoint = Vector2.new(0.5, 0),
	Color = "slot",
	Corner = 0.24,
	Transparency = 0.10,
	Shadow = false,
	StrokeColor = Color3.fromRGB(84, 98, 174),
	StrokeMult = 0.72,
	MaxSize = Vector2.new(440, 82),
})
local logLabel = UI.text(logFace, "", { Name = "Text", Size = UDim2.fromScale(0.94, 0.84), Position = UDim2.fromScale(0.03, 0.08), Role = "Small", AlignX = Enum.TextXAlignment.Center, Rich = true, StrokeMult = 0.5 })

-- Banner rapido estilo Pokemon quando uma Passiva dispara em batalha
local passiveBanner, passiveBannerFace = UI.panel(root, {
	Name = "PassiveCallout",
	Size = UDim2.fromScale(0.28, 0.075),
	Position = UDim2.fromScale(0.015, 0.22),
	Color = "panelAlt",
	Corner = 0.32,
	Shadow = false,
	Visible = false,
	MaxSize = Vector2.new(340, 52),
	ZIndex = 12,
})
local passiveBannerIcon = UI.icon(passiveBannerFace, "sparkle", {
	Name = "Icon",
	Size = UDim2.fromScale(0.14, 0.68),
	Position = UDim2.fromScale(0.04, 0.16),
	ZIndex = 13,
})
local passiveBannerTitle = UI.text(passiveBannerFace, "", {
	Name = "Title",
	Size = UDim2.fromScale(0.78, 0.84),
	Position = UDim2.fromScale(0.20, 0.08),
	Role = "Small",
	AlignX = Enum.TextXAlignment.Left,
	Rich = true,
	StrokeMult = 0.45,
	ZIndex = 13,
})
local passiveBannerToken = 0
local function showPassiveBanner(side: string?, actorName: string?, passiveName: string?, tier: string?)
	passiveBannerToken += 1
	local tok = passiveBannerToken
	local isEnemy = side == "Enemy"
	local tierHex = if tier == "Secret" then "#F578FF" elseif tier == "Unique" then "#FFD154" else "#76C8FF"
	local panelCol = if tier == "Secret" then "purple" else "panelAlt"
	UI.paint(passiveBanner, panelCol)
	UI.setIcon(passiveBannerIcon, if tier == "Secret" or tier == "Unique" then "star" else "sparkle")
	passiveBannerTitle.Text = string.format("<font color='%s'><b>%s</b></font>  \u{b7}  %s", tierHex, passiveName or "Passiva", actorName or "")
	passiveBanner.AnchorPoint = Vector2.new(if isEnemy then 1 else 0, 0)
	local bannerY = if (not isEnemy and runHudBar.Visible) then 0.345 else 0.22
	local startPos = UDim2.fromScale(if isEnemy then 1.04 else -0.04, bannerY)
	local endPos = UDim2.fromScale(if isEnemy then 0.985 else 0.015, bannerY)
	passiveBanner.Position = startPos
	passiveBanner.Visible = true
	TweenService:Create(passiveBanner, TweenInfo.new(0.18, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { Position = endPos }):Play()
	task.delay(1.35, function()
		if passiveBannerToken == tok then
			local outTw = TweenService:Create(passiveBanner, TweenInfo.new(0.2, Enum.EasingStyle.Quad, Enum.EasingDirection.In), { Position = startPos })
			outTw:Play()
			outTw.Completed:Connect(function()
				if passiveBannerToken == tok then
					passiveBanner.Visible = false
				end
			end)
		end
	end)
end

-- Banner de aviso destacado na tela para Veneno Grave (2x Estrepes Toxicos) e alertas criticos de status
local statusAlertBanner, statusAlertFace = UI.panel(root, {
	Name = "StatusAlertBanner",
	Size = UDim2.fromScale(0.42, 0.088),
	Position = UDim2.fromScale(0.5, 0.22),
	AnchorPoint = Vector2.new(0.5, 0.5),
	Color = "purple",
	Corner = 0.30,
	Shadow = true,
	Visible = false,
	MaxSize = Vector2.new(520, 62),
	ZIndex = 14,
})
UI.stroke(statusAlertFace, Color3.fromRGB(224, 108, 255), 2.2)
UI.icon(statusAlertFace, "sparkle", {
	Name = "Icon",
	Size = UDim2.fromScale(0.11, 0.68),
	Position = UDim2.fromScale(0.03, 0.16),
	AspectAxis = Enum.DominantAxis.Height,
	ZIndex = 15,
})
local statusAlertTitle = UI.text(statusAlertFace, "VENENO GRAVE!", {
	Name = "Title",
	Size = UDim2.fromScale(0.82, 0.48),
	Position = UDim2.fromScale(0.14, 0.06),
	Role = "Body",
	Color = "gold",
	AlignX = Enum.TextXAlignment.Left,
	StrokeMult = 0.55,
	ZIndex = 15,
})
local statusAlertSub = UI.text(statusAlertFace, "", {
	Name = "Sub",
	Size = UDim2.fromScale(0.82, 0.40),
	Position = UDim2.fromScale(0.14, 0.54),
	Role = "Small",
	Color = "onDark",
	AlignX = Enum.TextXAlignment.Left,
	StrokeMult = 0.45,
	ZIndex = 15,
})
local statusAlertScale = Instance.new("UIScale")
statusAlertScale.Parent = statusAlertBanner
local statusAlertToken = 0
local function showStatusAlert(title: string, sub: string)
	statusAlertToken += 1
	local tok = statusAlertToken
	statusAlertTitle.Text = title
	statusAlertSub.Text = sub
	statusAlertBanner.Visible = true
	statusAlertScale.Scale = 0.65
	TweenService:Create(statusAlertScale, TweenInfo.new(0.22, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()
	task.delay(2.3, function()
		if statusAlertToken == tok then
			local outTw = TweenService:Create(statusAlertScale, TweenInfo.new(0.20, Enum.EasingStyle.Quad, Enum.EasingDirection.In), { Scale = 0.75 })
			outTw:Play()
			outTw.Completed:Connect(function()
				if statusAlertToken == tok then
					statusAlertBanner.Visible = false
				end
			end)
		end
	end)
end

-- Botao Velocidade 1x / 2x (exclusivo em batalhas PvE solo; sempre acessivel sem sobrepor cards ou deck)
local battleSpeed2x = false
local battleSpeedBtn = UI.button(root, {
	Name = "BattleSpeedBtn",
	Text = "1x",
	Color = "slot",
	Corner = T.Corner.Pill,
	Role = "Body",
	Size = UDim2.fromOffset(78, 38),
	Position = UDim2.fromScale(0.985, 0.675),
	AnchorPoint = Vector2.new(1, 1),
	StrokeColor = T.GoldTrim,
	StrokeMult = 0.85,
	Visible = false,
	ZIndex = 14,
})
local function syncBattleSpeedButton()
	UI.setText(battleSpeedBtn, if battleSpeed2x then "2x" else "1x")
	UI.paint(battleSpeedBtn, if battleSpeed2x then "orange" else "slot")
end
battleSpeedBtn.Activated:Connect(function()
	if not current or not current.AllowSpeed then
		return
	end
	battleSpeed2x = not battleSpeed2x
	syncBattleSpeedButton()
	CS.Current.BattleSpeed2x = battleSpeed2x
	local speedRemote = Remotes:FindFirstChild("BattleSpeed")
	if speedRemote and speedRemote:IsA("RemoteEvent") then
		speedRemote:FireServer(battleSpeed2x)
	end
end)

--------------------------------------------------------------------
-- Deck Inferior Unificado (estilo arte conceitual BATALHA: moldura dourada + nuvens/sakura +
-- 4 golpes 2x2 em 1 toque + 3 botoes circulares MOCHILA / TIME / FUGIR + Timer circular no canto!)
--------------------------------------------------------------------
local deckWrap = UI.frame(root, {
	Name = "CommandDeckWrap",
	Size = UDim2.fromScale(0.84, 0.275),
	Position = UDim2.fromScale(0.5, 0.978),
	AnchorPoint = Vector2.new(0.5, 1),
	MaxSize = Vector2.new(960, 210),
	ZIndex = 3,
})
local deckHolder, deckFace = UI.panel(deckWrap, {
	Name = "CommandDeck",
	Size = UDim2.fromScale(1, 1),
	Color = "panel",
	Corner = 0.14,
	Shadow = true,
	StrokeColor = T.Outline,
	StrokeMult = 1.0,
	ZIndex = 4,
})
-- Moldura dourada externa do deck de batalha
local deckGold = Instance.new("Frame")
deckGold.Name = "GoldFrame"
deckGold.Size = UDim2.new(1, 8, 1, 8)
deckGold.Position = UDim2.fromScale(0.5, 0.5)
deckGold.AnchorPoint = Vector2.new(0.5, 0.5)
deckGold.BackgroundColor3 = Color3.new(1, 1, 1)
deckGold.BorderSizePixel = 0
deckGold.ZIndex = 3
UI.corner(deckGold, 0.14)
do
	local dg = Instance.new("UIGradient")
	dg.Rotation = 90
	dg.Color = ColorSequence.new(Color3.fromRGB(255, 232, 134), T.GoldTrimDark)
	dg.Parent = deckGold
end
UI.stroke(deckGold, T.Outline, 1.1)
deckGold.Parent = deckHolder
UI.addSakuraCorners(deckHolder, 10)

local waitingHolder, waitingFace = UI.panel(root, {
	Name = "Waiting",
	Size = UDim2.fromScale(0.32, 0.08),
	Position = UDim2.fromScale(0.5, 0.96),
	AnchorPoint = Vector2.new(0.5, 1),
	Color = "slot",
	Corner = T.Corner.Pill,
	Shadow = false,
	StrokeColor = T.GoldTrim,
	StrokeMult = 0.72,
	MaxSize = Vector2.new(340, 52),
	ZIndex = 4,
})
local waitingLabel = UI.text(waitingFace, "...", { Name = "Text", Size = UDim2.fromScale(0.9, 0.74), Position = UDim2.fromScale(0.05, 0.13), Role = "Body", ZIndex = 5 })

-- Chip do lutador ativo no 2x2 e botao VOLTAR (acima da borda superior esquerda do deck)
local mainActorChip = UI.chip(deckWrap, "", "orange", { Name = "ActorChip", Size = UDim2.fromScale(0.34, 0.20), Position = UDim2.fromScale(0.06, -0.06), AnchorPoint = Vector2.new(0, 1), Visible = false, ZIndex = 11 })
local mainStepBack = UI.button(deckWrap, { Name = "StepBack", Text = "VOLTAR", Color = "silver", Size = UDim2.fromScale(0.16, 0.20), Position = UDim2.fromScale(0.42, -0.06), AnchorPoint = Vector2.new(0, 1), Corner = T.Corner.Pill, Role = "Small", Visible = false, ZIndex = 11 })

-- Conteudo principal dentro do deck (Golpes 2x2 a esquerda + Divisoria + 3 orbes circulares a direita)
local mainPage = UI.frame(deckFace, { Name = "Main", Size = UDim2.fromScale(0.96, 0.86), Position = UDim2.fromScale(0.02, 0.07), Visible = true, ZIndex = 5 })
local movesGrid = UI.frame(mainPage, { Name = "MovesGrid", Size = UDim2.fromScale(0.695, 1), Position = UDim2.fromScale(0, 0), ZIndex = 5 })

local moveButtons = {}
for i = 1, 4 do
	local col, row = (i - 1) % 2, (i - 1) // 2
	local b, face = UI.button(movesGrid, {
		Name = "Move" .. i,
		Color = "grey",
		Size = UDim2.fromScale(0.486, 0.465),
		Position = UDim2.fromScale(col * 0.514, row * 0.535),
		Corner = 0.44,
		ZIndex = 6,
	})
	-- Orbe glossy animado do tipo do golpe a esquerda (igual a arte BATALHA!)
	local mOrb, _, mOrbIcon = UI.orb(face, "sword", "slot", {
		Name = "MoveOrb",
		Size = UDim2.fromScale(0.18, 0.76),
		Position = UDim2.fromScale(0.035, 0.5),
		AnchorPoint = Vector2.new(0, 0.5),
		ZIndex = face.ZIndex + 2,
	})
	local _ = mOrb
	local _2 = mOrbIcon
	UI.text(face, "", {
		Name = "MoveName",
		Size = UDim2.fromScale(0.56, 0.54),
		Position = UDim2.fromScale(0.22, 0.08),
		Role = "Body",
		AlignX = Enum.TextXAlignment.Left,
		ZIndex = face.ZIndex + 2,
	})
	UI.chip(face, "\u{c1}REA", "gold", {
		Name = "ScopeChip",
		Size = UDim2.fromScale(0.22, 0.34),
		Position = UDim2.fromScale(0.96, 0.09),
		AnchorPoint = Vector2.new(1, 0),
		Visible = false,
		ZIndex = face.ZIndex + 3,
	})
	-- Pilula discreta de PP no canto inferior direito (igual a "PP 15/20" da arte BATALHA)
	local ppPill, ppFace = UI.panel(face, {
		Name = "PpPill",
		Color = "slot",
		Transparency = 0.25,
		Corner = T.Corner.Pill,
		Shadow = false,
		Sheen = false,
		Stroke = false,
		Size = UDim2.fromScale(0.32, 0.34),
		Position = UDim2.fromScale(0.96, 0.90),
		AnchorPoint = Vector2.new(1, 1),
		ZIndex = face.ZIndex + 2,
	})
	local _3 = ppPill
	UI.text(ppFace, "", {
		Name = "Pp",
		Size = UDim2.fromScale(0.90, 0.88),
		Position = UDim2.fromScale(0.5, 0.5),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Role = "Small",
		Color = "onDark",
		StrokeMult = 0.5,
		ZIndex = ppFace.ZIndex + 1,
	})
	-- Chip secundario de tipo discreto embaixo do nome
	UI.text(face, "", {
		Name = "TypeText",
		Size = UDim2.fromScale(0.42, 0.30),
		Position = UDim2.fromScale(0.22, 0.62),
		Role = "Small",
		Color = "goldSoft",
		AlignX = Enum.TextXAlignment.Left,
		StrokeMult = 0.45,
		ZIndex = face.ZIndex + 2,
	})
	moveButtons[i] = b
end

-- Divisoria vertical sutil entre golpes e acoes circulares
local deckDiv = Instance.new("Frame")
deckDiv.Name = "Divider"
deckDiv.Size = UDim2.new(0, 2, 0.86, 0)
deckDiv.Position = UDim2.fromScale(0.710, 0.5)
deckDiv.AnchorPoint = Vector2.new(0.5, 0.5)
deckDiv.BackgroundColor3 = Color3.fromRGB(92, 108, 186)
deckDiv.BackgroundTransparency = 0.35
deckDiv.BorderSizePixel = 0
deckDiv.ZIndex = 6
deckDiv.Parent = mainPage

-- 3 Botoes Circulares Glossy a direita (MOCHILA marrom, TIME roxo, FUGIR/DESISTIR prata — espacamento matematico sem sobreposicao!)
local actionsBox = UI.frame(mainPage, { Name = "ActionsBox", Size = UDim2.fromScale(0.275, 1), Position = UDim2.fromScale(0.725, 0), ZIndex = 5 })
local function makeCircleAction(name: string, text: string, icon: string, color: string, pos: UDim2, sizeUDim: UDim2)
	local b, face = UI.button(actionsBox, {
		Name = name,
		Icon = icon,
		Color = color,
		Circular = true,
		AnimatedBg = true,
		Layout = "icon",
		Size = sizeUDim,
		Position = pos,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Aspect = 1,
		AspectType = Enum.AspectType.FitWithinMaxSize,
		AspectAxis = Enum.DominantAxis.Height,
		ZIndex = 6,
	})
	local iconObj = face:FindFirstChild("Icon")
	if iconObj and iconObj:IsA("GuiObject") then
		iconObj.Size = UDim2.fromScale(0.52, 0.52)
		iconObj.Position = UDim2.fromScale(0.5, 0.37)
	end
	UI.text(face, text, {
		Name = "Label",
		Size = UDim2.fromScale(0.92, 0.25),
		Position = UDim2.fromScale(0.5, 0.79),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Role = "Small",
		Color = "onDark",
		StrokeMult = 0.65,
		ZIndex = face.ZIndex + 3,
	})
	return b
end

-- Celulas disjuntas garantem folga vertical (>=12%) e horizontal (>=7%) em qualquer resolucao/proporcao
local bagButton = makeCircleAction("Bag", "MOCHILA", "bag", "brown", UDim2.fromScale(0.24, 0.23), UDim2.fromScale(0.44, 0.42))
local fleeButton = makeCircleAction("Flee", "FUGIR", "run", "silver", UDim2.fromScale(0.24, 0.77), UDim2.fromScale(0.44, 0.42))
local teamButton = makeCircleAction("Team", "TIME", "team", "purple", UDim2.fromScale(0.76, 0.50), UDim2.fromScale(0.46, 0.52))

-- Seletor de Alvo (2x2): sobrepoe o interior do CommandDeck quando escolhe alvo unico no 2x2
local targetPage = UI.frame(deckFace, { Name = "Targets", Size = UDim2.fromScale(0.96, 0.86), Position = UDim2.fromScale(0.02, 0.07), Visible = false, ZIndex = 8 })
local targetHeaderChip = UI.chip(deckWrap, "ESCOLHA O ALVO", "orange", { Name = "TargetHeaderChip", Size = UDim2.fromScale(0.38, 0.20), Position = UDim2.fromScale(0.06, -0.06), AnchorPoint = Vector2.new(0, 1), Visible = false, ZIndex = 11 })
local targetBack = UI.button(deckWrap, { Name = "TargetBack", Text = "VOLTAR", Color = "silver", Size = UDim2.fromScale(0.18, 0.20), Position = UDim2.fromScale(0.92, -0.06), AnchorPoint = Vector2.new(1, 1), Corner = T.Corner.Pill, Role = "Small", Visible = false, ZIndex = 11 })

local function makeTargetEnemyBtn(name: string, xScale: number)
	local b, face = UI.button(targetPage, { Name = name, Color = "panelAlt", Size = UDim2.fromScale(0.485, 0.64), Position = UDim2.fromScale(xScale, 0), Corner = 0.20, ZIndex = 9 })
	UI.text(face, "", { Name = "TargetName", Size = UDim2.fromScale(0.55, 0.34), Position = UDim2.fromScale(0.05, 0.06), Role = "Body", AlignX = Enum.TextXAlignment.Left })
	local tc = UI.chip(face, "", "grey", { Name = "TypeChip", Size = UDim2.fromScale(0.34, 0.28), Position = UDim2.fromScale(0.95, 0.08), AnchorPoint = Vector2.new(1, 0) })
	tc.Face.Label.TextWrapped = false
	UI.bar(face, { Name = "Hp", Size = UDim2.fromScale(0.88, 0.17), Position = UDim2.fromScale(0.06, 0.46), FillColor = "hpHigh" })
	UI.chip(face, "", "slot", { Name = "EffChip", Size = UDim2.fromScale(0.56, 0.25), Position = UDim2.fromScale(0.06, 0.70) })
	UI.text(face, "", { Name = "HpText", Size = UDim2.fromScale(0.32, 0.25), Position = UDim2.fromScale(0.94, 0.70), AnchorPoint = Vector2.new(1, 0), Role = "Small", AlignX = Enum.TextXAlignment.Right })
	return b
end

-- Ordem visual esquerda -> direita na arena: Enemy Slot 2 a esquerda, Enemy Slot 1 a direita
local targetEnemyBtns = {
	[2] = makeTargetEnemyBtn("TargetEnemyLeft", 0),
	[1] = makeTargetEnemyBtn("TargetEnemyRight", 0.515),
}
local targetAllyBtn, targetAllyFace = UI.button(targetPage, {
	Name = "TargetAlly", Color = "slot", Size = UDim2.fromScale(1, 0.30), Position = UDim2.fromScale(0, 0.70), Corner = 0.26, Visible = false, ZIndex = 9,
})
local targetAllyLabel = UI.text(targetAllyFace, "", { Name = "Label", Size = UDim2.fromScale(0.92, 0.76), Position = UDim2.fromScale(0.04, 0.12), Role = "Small", Color = "inkSoft" })

-- Painel central (Time e Mochila), com moldura dourada igual as janelas
local sheet, sheetFace = UI.panel(root, { Name = "Sheet", Size = UDim2.fromScale(0.76, 0.80), Position = UDim2.fromScale(0.5, 0.5), AnchorPoint = Vector2.new(0.5, 0.5), Color = "panel", Corner = 0.06, Visible = false, ZIndex = 15, Aspect = 1.75, MaxSize = Vector2.new(980, 560), StrokeColor = T.GoldTrim, StrokeMult = 1.1 })
local sheetScale = Instance.new("UIScale")
sheetScale.Parent = sheet
local sheetTitle = UI.text(sheetFace, "", { Name = "Title", Size = UDim2.fromScale(0.7, 0.12), Position = UDim2.fromScale(0.04, 0.03), Role = "Heading", Color = "goldSoft", AlignX = Enum.TextXAlignment.Left, ZIndex = 16 })
local sheetBack = UI.button(sheetFace, { Name = "Back", Text = "VOLTAR", Color = "red", Size = UDim2.fromScale(0.2, 0.12), Position = UDim2.fromScale(0.96, 0.03), AnchorPoint = Vector2.new(1, 0), Corner = T.Corner.Pill, Role = "Body", ZIndex = 16 })
local teamPage = UI.frame(sheetFace, { Name = "Team", Size = UDim2.fromScale(0.92, 0.76), Position = UDim2.fromScale(0.04, 0.2), Visible = false, ZIndex = 16 })
local bagPage = UI.scroll(sheetFace, { Name = "Bag", Size = UDim2.fromScale(0.94, 0.76), Position = UDim2.fromScale(0.03, 0.2), Columns = 3, CellAspect = 2.4, Visible = false, ZIndex = 16 })

-- Time: 6 cartoes 3x2 com modelo 3D de corpo inteiro e destaque vermelho DERROTADO
local memberButtons = {}
local memberPreviews = {} -- [i] = { Key, View, Model, Framing }

local function frameFullBodyModel(view: ViewportFrame, model: Model)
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

local function clearMemberPreview(index: number)
	local entry = memberPreviews[index]
	if not entry then
		return
	end
	if entry.Model then
		entry.Model:Destroy()
	end
	if entry.View then
		entry.View:Destroy()
	end
	memberPreviews[index] = nil
end

local function clearAllMemberPreviews()
	for i = 1, 6 do
		clearMemberPreview(i)
	end
end

local function setMemberPreview(index: number, box: Frame, charId: string?, awakened: boolean)
	local def = if charId then Characters.Get(charId) else nil
	if not def then
		clearMemberPreview(index)
		return
	end
	local key = def.ModelName .. "|" .. tostring(awakened)
	local cur = memberPreviews[index]
	if cur and cur.Key == key and cur.Model and cur.View then
		return
	end
	clearMemberPreview(index)
	local folder = ReplicatedStorage:FindFirstChild("CharacterPreviews")
	local src = folder and (folder:FindFirstChild(def.ModelName) or folder:FindFirstChild("Kaen"))
	if not src then
		return
	end
	local view = Instance.new("ViewportFrame")
	view.Name = "ModelView"
	view.Size = UDim2.fromScale(1, 1)
	view.BackgroundTransparency = 1
	view.Ambient = Color3.fromRGB(178, 174, 202)
	view.LightColor = Color3.fromRGB(255, 248, 236)
	view.LightDirection = Vector3.new(-0.35, -1, -0.55)
	view.ZIndex = box.ZIndex + 1
	local vc = Instance.new("UICorner")
	vc.CornerRadius = UDim.new(0.14, 0)
	vc.Parent = view
	view.Parent = box

	local clone = src:Clone()
	clone.Parent = view
	if awakened then
		AwakeningVfx.ApplyViewportPreview(clone, charId, true)
	end
	local framing = frameFullBodyModel(view, clone)
	local pos = framing.Target + framing.Front * framing.Dist + Vector3.new(0, framing.Lift, 0)
	framing.Cam.CFrame = CFrame.lookAt(pos, framing.Target)
	memberPreviews[index] = { Key = key, View = view, Model = clone, Framing = framing }
end

for i = 1, 6 do
	local col, row = (i - 1) % 3, (i - 1) // 3
	local b, face = UI.button(teamPage, { Name = "Member" .. i, Color = "panelAlt", Size = UDim2.fromScale(0.315, 0.46), Position = UDim2.fromScale(col * 0.3425, row * 0.53), Corner = 0.14 })

	local modelBox = Instance.new("Frame")
	modelBox.Name = "ModelBox"
	modelBox.Size = UDim2.fromScale(0.35, 0.88)
	modelBox.Position = UDim2.fromScale(0.03, 0.06)
	modelBox.BackgroundColor3 = Color3.fromRGB(18, 23, 52)
	modelBox.BorderSizePixel = 0
	modelBox.ZIndex = face.ZIndex + 1
	local mbc = Instance.new("UICorner")
	mbc.CornerRadius = UDim.new(0.14, 0)
	mbc.Parent = modelBox
	UI.stroke(modelBox, nil, 0.7)
	modelBox.Parent = face

	UI.text(face, "", { Name = "MemberName", Size = UDim2.fromScale(0.56, 0.25), Position = UDim2.fromScale(0.41, 0.07), Role = "Body", AlignX = Enum.TextXAlignment.Left })
	UI.text(face, "", { Name = "Level", Size = UDim2.fromScale(0.56, 0.18), Position = UDim2.fromScale(0.41, 0.31), Role = "Small", Color = "gold", AlignX = Enum.TextXAlignment.Left })
	UI.bar(face, { Name = "Hp", Size = UDim2.fromScale(0.55, 0.14), Position = UDim2.fromScale(0.41, 0.54), FillColor = "hpHigh" })
	UI.text(face, "", { Name = "Info", Size = UDim2.fromScale(0.56, 0.21), Position = UDim2.fromScale(0.41, 0.73), Role = "Small", AlignX = Enum.TextXAlignment.Left })

	local deadOverlay = Instance.new("Frame")
	deadOverlay.Name = "DeadOverlay"
	deadOverlay.Size = UDim2.fromScale(1, 1)
	deadOverlay.BackgroundColor3 = Color3.fromRGB(185, 22, 34)
	deadOverlay.BackgroundTransparency = 0.22
	deadOverlay.BorderSizePixel = 0
	deadOverlay.ZIndex = face.ZIndex + 8
	deadOverlay.Visible = false
	local doc = Instance.new("UICorner")
	doc.CornerRadius = UDim.new(0.14, 0)
	doc.Parent = deadOverlay
	local deadTag = Instance.new("Frame")
	deadTag.Name = "Tag"
	deadTag.Size = UDim2.fromScale(0.84, 0.3)
	deadTag.Position = UDim2.fromScale(0.5, 0.5)
	deadTag.AnchorPoint = Vector2.new(0.5, 0.5)
	deadTag.BackgroundColor3 = Color3.fromRGB(145, 14, 24)
	deadTag.BorderSizePixel = 0
	deadTag.ZIndex = deadOverlay.ZIndex + 1
	local dtc = Instance.new("UICorner")
	dtc.CornerRadius = UDim.new(0.35, 0)
	dtc.Parent = deadTag
	UI.stroke(deadTag, nil, 0.85)
	UI.text(deadTag, "DERROTADO", {
		Name = "Text",
		Size = UDim2.fromScale(0.92, 0.8),
		Position = UDim2.fromScale(0.04, 0.1),
		Role = "Body",
		Color = "onDark",
		ZIndex = deadTag.ZIndex + 1,
		StrokeMult = 0.7,
	})
	deadTag.Parent = deadOverlay
	deadOverlay.Parent = face

	memberButtons[i] = b
end

RunService.RenderStepped:Connect(function()
	if not sheet.Visible or not teamPage.Visible then
		return
	end
	local angle = math.sin(os.clock() * 0.9) * 0.42
	for i = 1, 6 do
		local entry = memberPreviews[i]
		if entry and entry.Framing then
			local f = entry.Framing
			local dir = (CFrame.fromAxisAngle(Vector3.yAxis, angle) * f.Front)
			local pos = f.Target + dir * f.Dist + Vector3.new(0, f.Lift, 0)
			f.Cam.CFrame = CFrame.lookAt(pos, f.Target)
		end
	end
end)
local bagItemButtons = {}

-- PvP: relogio circular do turno sobreposto no canto superior direito do deck (fiel a arte BATALHA!)
local timerHolder, timerFace = UI.panel(deckWrap, {
	Name = "Timer",
	Size = UDim2.fromOffset(58, 58),
	Position = UDim2.new(1, 8, 0, -24),
	AnchorPoint = Vector2.new(0.8, 0.2),
	Color = "slot",
	Corner = 0.5,
	Aspect = 1,
	StrokeColor = T.GoldTrim,
	StrokeMult = 1.15,
	Visible = false,
	ZIndex = 14,
})
local timerLabel = UI.text(timerFace, "30s", { Name = "Text", Size = UDim2.fromScale(0.84, 0.72), Position = UDim2.fromScale(0.08, 0.14), Role = "Body", Color = "gold", ZIndex = 15 })

-- Responsividade mobile do deck de comandos (mais largo e confortavel no celular)
local function adaptDeckMobile()
	if UI.isCompact(canvas) then
		deckWrap.Size = UDim2.fromScale(0.95, 0.305)
	else
		deckWrap.Size = UDim2.fromScale(0.84, 0.275)
	end
end
canvas:GetPropertyChangedSignal("AbsoluteSize"):Connect(adaptDeckMobile)
task.defer(adaptDeckMobile)

-- Resultado (vitoria/derrota)
local resultLabel = UI.text(root, "", { Name = "Result", Size = UDim2.fromScale(0.6, 0.22), Position = UDim2.fromScale(0.5, 0.36), AnchorPoint = Vector2.new(0.5, 0.5), Role = "Title", Visible = false, StrokeMult = 1.2, ZIndex = 8 })
local resultScale = Instance.new("UIScale")
resultScale.Parent = resultLabel

--------------------------------------------------------------------
-- Estado do cliente
--------------------------------------------------------------------
local current = nil -- { Id, State, Models, SlotModels, Awaiting, Deadline }
local logLines = {}
local fleeConfirmUntil = 0
local teamMode = "Switch" -- "Switch" | "Replace" | "ItemTarget"
local pendingItemId = nil
local pendingItemKind = nil

-- Plano do turno em 2x2 (Slot 1 -> Slot 2) e selecao de alvo/substituicao
local turnPlan = nil -- { SlotOrder = { ... }, Step = 1, Actions = { [fieldSlot] = action } }
local pendingMoveIndex: number? = nil
local pendingTargetAllySlot: number? = nil
local replacePlan = nil -- { PendingSlots = { ... }, Step = 1, Replacements = { { FieldSlot, Index }, ... } }

local function isDouble(): boolean
	return current ~= nil and current.State ~= nil and (current.State.Format == "2x2" or (current.State.SlotsPerSide or 1) > 1)
end

local function slotsPerSide(): number
	return if isDouble() then 2 else 1
end

local function activeIndexAt(sideState, fieldSlot: number?): number?
	local fs = fieldSlot or 1
	if sideState.ActiveSlots then
		local idx = sideState.ActiveSlots[fs]
		if typeof(idx) == "number" and idx > 0 then
			return idx
		end
		return nil
	end
	return if fs == 1 then sideState.Active else nil
end

local function memberAt(sideState, fieldSlot: number?)
	local idx = activeIndexAt(sideState, fieldSlot)
	return if idx then sideState.Team[idx] else nil
end

local function isOnField(sideState, teamIndex: number): boolean
	for fs = 1, slotsPerSide() do
		if activeIndexAt(sideState, fs) == teamIndex then
			return true
		end
	end
	return false
end

local function aliveFieldSlots(sideState): { number }
	local out = {}
	for fs = 1, slotsPerSide() do
		local m = memberAt(sideState, fs)
		if m and m.Hp > 0 then
			table.insert(out, fs)
		end
	end
	return out
end

local function currentChoosingSlot(): number
	if turnPlan and turnPlan.SlotOrder[turnPlan.Step] then
		return turnPlan.SlotOrder[turnPlan.Step]
	end
	if current and current.State then
		local alive = aliveFieldSlots(current.State.Player)
		return alive[1] or 1
	end
	return 1
end

local function activeOf(sideState, fieldSlot: number?)
	if fieldSlot ~= nil then
		return memberAt(sideState, fieldSlot)
	end
	local fs = currentChoosingSlot()
	return memberAt(sideState, fs) or sideState.Team[sideState.Active]
end

local function slotModelFor(side: string?, fieldSlot: number?): Model?
	if not current or not side then
		return nil
	end
	local fs = fieldSlot or 1
	local sm = current.SlotModels and current.SlotModels[side]
	if sm and sm[fs] then
		return sm[fs]
	end
	if fs == 1 then
		return current.Models and current.Models[side]
	end
	return nil
end

local function setSlotModel(side: string, fieldSlot: number, model: Model?)
	if not current then
		return
	end
	current.SlotModels = current.SlotModels or { Player = {}, Enemy = {} }
	current.SlotModels[side] = current.SlotModels[side] or {}
	current.SlotModels[side][fieldSlot] = model
	if fieldSlot == 1 then
		current.Models[side] = model
	end
end

local function cardFor(side: string, fieldSlot: number?)
	local fs = fieldSlot or 1
	if side == "Player" then
		return playerCards[fs] or playerCards[1]
	end
	return enemyCards[fs] or enemyCards[1]
end

local function updateCardHighlights()
	local choosing = if current and current.Awaiting and isDouble() and turnPlan then currentChoosingSlot() else nil
	for fs = 1, 2 do
		local card = playerCards[fs]
		local active = choosing == fs
		if card.BorderStroke then
			card.BorderStroke.Color = if active then T.Palette.gold else card.DefaultStrokeColor
			card.BorderStroke.Thickness = if active then math.max(4, card.DefaultStrokeThick * 1.8) else card.DefaultStrokeThick
		end
		local targetScale = if active then 1.04 else 1
		if math.abs(card.Scale.Scale - targetScale) > 0.005 then
			TweenService:Create(card.Scale, TweenInfo.new(0.18, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { Scale = targetScale }):Play()
		end
	end
end

-- Desloca EnemyCard1 no 2x2 para abrir espaco limpo quando EnemyCard2 tiver badges de atributo ativos
local function updateEnemyCardsStack(instant: boolean?)
	if not isDouble() then
		return
	end
	local y = if enemyCards[2].Frame.Visible and enemyCards[2].HasStages then 0.225 else 0.175
	local targetPos = UDim2.fromScale(0.958, y)
	if instant then
		enemyCards[1].Frame.Position = targetPos
	elseif enemyCards[1].Frame.Position ~= targetPos then
		TweenService:Create(enemyCards[1].Frame, TweenInfo.new(0.18, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { Position = targetPos }):Play()
	end
end

-- Ajusta tamanho/posicao dos cartoes, barras de bolinhas e log para 1x1 vs 2x2 (topo esquerdo/direito + deck inferior unificado)
local function applyFormatLayout(double: boolean)
	local logMax = logHolder:FindFirstChildOfClass("UISizeConstraint")
	if double then
		logHolder.Size = UDim2.fromScale(0.32, 0.11)
		if logMax then
			logMax.MaxSize = Vector2.new(420, 78)
		end
		playerTeamPips.Frame.Size = UDim2.fromScale(0.022, 0.13)
		enemyTeamPips.Frame.Size = UDim2.fromScale(0.022, 0.13)
		for _, bar in ipairs({ playerTeamPips, enemyTeamPips }) do
			local sc = bar.Frame:FindFirstChildOfClass("UISizeConstraint")
			if sc then
				sc.MaxSize = Vector2.new(26, 108)
			end
		end
		-- Inimigos empilhados no topo direito; Jogador empilhado no topo esquerdo (deixa centro e deck 100% livres!)
		enemyCards[2].Frame.Size = UDim2.fromScale(0.27, 0.125)
		enemyCards[2].Frame.Position = UDim2.fromScale(0.958, 0.018)
		enemyCards[1].Frame.Size = UDim2.fromScale(0.27, 0.125)
		enemyCards[1].Frame.Position = UDim2.fromScale(0.958, if enemyCards[2].HasStages then 0.225 else 0.175)

		playerCards[1].Frame.Size = UDim2.fromScale(0.27, 0.125)
		playerCards[1].Frame.Position = UDim2.fromScale(0.042, 0.018)
		playerCards[2].Frame.Size = UDim2.fromScale(0.27, 0.125)
		playerCards[2].Frame.Position = UDim2.fromScale(0.042, 0.175)

		playerFieldBar.Frame.Position = UDim2.fromScale(0.042, 0.345)
		enemyFieldBar.Frame.Position = UDim2.fromScale(0.958, 0.345)
		for _, list in ipairs({ enemyCards, playerCards }) do
			for _, card in ipairs(list) do
				local sc = card.Frame:FindFirstChildOfClass("UISizeConstraint")
				if sc then
					sc.MaxSize = Vector2.new(330, 102)
				end
			end
		end
	else
		logHolder.Size = UDim2.fromScale(0.32, 0.12)
		if logMax then
			logMax.MaxSize = Vector2.new(440, 82)
		end
		playerTeamPips.Frame.Size = UDim2.fromScale(0.022, 0.145)
		enemyTeamPips.Frame.Size = UDim2.fromScale(0.022, 0.145)
		for _, bar in ipairs({ playerTeamPips, enemyTeamPips }) do
			local sc = bar.Frame:FindFirstChildOfClass("UISizeConstraint")
			if sc then
				sc.MaxSize = Vector2.new(26, 126)
			end
		end
		enemyCards[1].Frame.Size = UDim2.fromScale(0.30, 0.145)
		enemyCards[1].Frame.Position = UDim2.fromScale(0.958, 0.018)
		enemyCards[2].Frame.Visible = false
		playerCards[1].Frame.Size = UDim2.fromScale(0.30, 0.145)
		playerCards[1].Frame.Position = UDim2.fromScale(0.042, 0.018)
		playerCards[2].Frame.Visible = false
		playerFieldBar.Frame.Position = UDim2.fromScale(0.042, 0.21)
		enemyFieldBar.Frame.Position = UDim2.fromScale(0.958, 0.21)
		for _, card in ipairs({ enemyCards[1], playerCards[1] }) do
			local sc = card.Frame:FindFirstChildOfClass("UISizeConstraint")
			if sc then
				sc.MaxSize = Vector2.new(390, 126)
			end
		end
	end
end

-- O item pode ser usado neste membro? (mensagem quando nao)
local function itemTargetOk(m)
	if pendingItemKind == "Revive" then
		return m.Hp <= 0, m.Name .. " n\u{e3}o est\u{e1} desmaiado."
	end
	if m.Hp <= 0 then
		return false, m.Name .. " est\u{e1} desmaiado."
	end
	if pendingItemKind == "CureStatus" then
		return m.Status ~= nil, m.Name .. " n\u{e3}o tem status."
	elseif pendingItemKind == "RestorePP" then
		for _, mv in ipairs(m.Moves or {}) do
			if not mv.OncePerBattle and not mv.DomainExclusive and mv.Pp < mv.MaxPp then
				return true
			end
		end
		return false, m.Name .. " est\u{e1} com o PP cheio."
	end
	return m.Hp < m.MaxHp, m.Name .. " j\u{e1} est\u{e1} com o HP cheio."
end

local function openSheet(name)
	if not sheet.Visible then
		sheet.Visible = true
		sheetScale.Scale = T.Motion.OpenFrom
		TweenService:Create(sheetScale, TweenInfo.new(T.Motion.OpenTime, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()
		UI.play("open")
	end
	teamPage.Visible = name == "Team"
	bagPage.Visible = name == "Bag"
end

local function showPage(name: string?)
	local showMain = (name == "Main" or name == "Moves")
	local showTargets = (name == "Targets")
	deckWrap.Visible = showMain or showTargets
	mainPage.Visible = showMain
	targetPage.Visible = showTargets
	targetHeaderChip.Visible = showTargets
	targetBack.Visible = showTargets
	if showTargets then
		mainActorChip.Visible = false
		mainStepBack.Visible = false
	end
	if name == "Team" or name == "Bag" then
		openSheet(name)
	else
		sheet.Visible = false
	end
	waitingHolder.Visible = name == nil
	updateCardHighlights()
end

local function log(text: string)
	table.insert(logLines, text)
	while #logLines > 2 do
		table.remove(logLines, 1)
	end
	logLabel.Text = table.concat(logLines, "\n")
end

local function hpColor(ratio: number)
	return if ratio > 0.5 then "hpHigh" elseif ratio > 0.2 then "hpMid" else "hpLow"
end

local function setHp(card, hp: number, maxHp: number, instant: boolean?)
	local ratio = math.clamp(hp / math.max(1, maxHp), 0, 1)
	UI.setBar(card.Bar, ratio, hpColor(ratio), instant)
	card.HpText.Text = string.format("%d/%d", hp, maxHp)
end

local function setStatus(card, status: string?)
	local badge = status and STATUS_BADGE[status]
	card.Status.Visible = badge ~= nil
	if badge then
		card.Status.Face.Label.Text = badge[1]
		UI.paint(card.Status, badge[2])
	end
end

local function layoutCardTopBars(card)
	if not card or not card.EquipBar then
		return
	end
	if card.HasStages and card.HasEquip then
		card.EquipBar.Position = UDim2.fromScale(0.02, 1.35)
	else
		card.EquipBar.Position = UDim2.fromScale(0.02, 1.06)
	end
end

local function setEquippedBadges(card, uid: string?)
	if not card or not card.EquipBar then
		return
	end
	UI.clear(card.EquipBar)
	local byUid = currentRunHudData and currentRunHudData.EquippedByUid
	local list = if uid and typeof(byUid) == "table" then byUid[uid] else nil
	if typeof(list) ~= "table" or #list == 0 then
		card.HasEquip = false
		card.EquipBar.Visible = false
		layoutCardTopBars(card)
		return
	end
	card.HasEquip = true
	card.EquipBar.Visible = true
	local chipW = if #list >= 2 then 0.48 else 0.56
	local baseZ = card.Frame.ZIndex + 3
	for idx, rel in ipairs(list) do
		if idx > 2 then
			break
		end
		local tone = if rel.Rarity == "Lendaria" then "lendario"
			elseif rel.Rarity == "Epica" then "epico"
			elseif rel.Rarity == "Rara" then "raro"
			else "blue"
		local chip, eface = UI.panel(card.EquipBar, {
			Name = "Equip_" .. idx,
			Class = "TextButton",
			Size = UDim2.fromScale(chipW, 1),
			Color = tone,
			Corner = 0.34,
			Shadow = false,
			LayoutOrder = idx,
			ZIndex = baseZ,
		})
		UI.icon(eface, rel.Icon or "star", {
			Name = "Icon",
			Size = UDim2.fromScale(0.22, 0.80),
			Position = UDim2.fromScale(0.05, 0.5),
			AnchorPoint = Vector2.new(0, 0.5),
			AspectAxis = Enum.DominantAxis.Height,
			ZIndex = baseZ + 1,
		})
		local lbl = UI.text(eface, tostring(rel.ShortBuff or rel.Name or ""), {
			Name = "Buff",
			Size = UDim2.fromScale(0.70, 0.86),
			Position = UDim2.fromScale(0.27, 0.07),
			Role = "Small",
			Color = "onDark",
			AlignX = Enum.TextXAlignment.Left,
			StrokeMult = 0.45,
			ZIndex = baseZ + 1,
		})
		lbl.TextWrapped = false
		local tipTitle = string.format("<b>%s</b> (%s)", tostring(rel.Name or ""), tostring(rel.Rarity or "Comum"))
		local tipDesc = tostring(rel.Desc or "")
		chip.MouseEnter:Connect(function()
			showRunTooltip(tipTitle, tipDesc, chip)
		end)
		chip.MouseLeave:Connect(hideRunTooltip)
		chip.Activated:Connect(function()
			if runTooltip.Visible and runTooltipTitle.Text == tipTitle then
				hideRunTooltip()
			else
				showRunTooltip(tipTitle, tipDesc, chip)
			end
		end)
	end
	layoutCardTopBars(card)
end

-- Atualiza a faixa de alteracoes de atributos (buffs verdes / debuffs vermelhos) no cartao do lutador
local function setStages(card, stages: { [string]: number }?, highlightStat: string?, instant: boolean?)
	local activeCount = 0
	if stages then
		for _, statKey in ipairs(STAT_ORDER) do
			if (stages[statKey] or 0) ~= 0 then
				activeCount += 1
			end
		end
	end
	card.HasStages = activeCount > 0
	card.StagesBar.Visible = activeCount > 0
	local chipW = if activeCount >= 4 then 0.235 else 0.31
	for _, statKey in ipairs(STAT_ORDER) do
		local chip = card.StageChips[statKey]
		local st = if stages then (stages[statKey] or 0) else 0
		if st ~= 0 then
			chip.Visible = true
			chip.Size = UDim2.fromScale(chipW, 1)
			chip.Face.Label.Text = formatStageText(statKey, st)
			UI.paint(chip, if st > 0 then "green" else "red")
			if highlightStat == statKey then
				local pop = chip:FindFirstChild("PopScale")
				if pop and pop:IsA("UIScale") then
					pop.Scale = 1.28
					TweenService:Create(pop, TweenInfo.new(0.28, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()
				end
			end
		else
			chip.Visible = false
		end
	end
	layoutCardTopBars(card)
	if card == enemyCards[2] then
		updateEnemyCardsStack(instant)
	end
end

-- Bolinhas do time na barra vertical externa: verde = de pe, vermelho = desmaiado
local function setTeamPips(side: string, sideState)
	local bar = if side == "Player" then playerTeamPips else enemyTeamPips
	UI.clear(bar.Container)
	local n = #sideState.Team
	bar.Frame.Visible = n > 0
	for i, m in ipairs(sideState.Team) do
		local dot = UI.frame(bar.Container, {
			Name = "Pip" .. i,
			Size = UDim2.fromScale(0.76, 0.135),
			Color = if m.Hp > 0 then "hpHigh" else "hpLow",
			Aspect = 1,
			Corner = T.Corner.Pill,
			LayoutOrder = i,
		})
		UI.stroke(dot, nil, 0.6)
	end
end

-- Chips de efeitos de campo/hazards ativos no lado (Spikes, ToxicSpikes, StickyWeb, Barrier, Tailwind)
local function setFieldBadges(side: string, sideState)
	local bar = if side == "Player" then playerFieldBar else enemyFieldBar
	UI.clear(bar.Frame)
	if not sideState then
		bar.Frame.Visible = false
		return
	end
	local items = {}
	local se = sideState.SideEffects
	if se then
		if (se.MalevolentShrine or 0) > 0 then
			table.insert(items, { Text = "TEMPLO " .. se.MalevolentShrine .. "t", Color = "red" })
		end
		if (se.Barrier or 0) > 0 then
			table.insert(items, { Text = "BARREIRA " .. se.Barrier .. "t", Color = "blue" })
		end
		if (se.Tailwind or 0) > 0 then
			table.insert(items, { Text = "VENTO " .. se.Tailwind .. "t", Color = "teal" })
		end
	end
	local h = sideState.Hazards
	if h then
		if (h.Spikes or 0) > 0 then
			table.insert(items, { Text = "ESPINHOS x" .. h.Spikes, Color = "orange" })
		end
		if (h.ToxicSpikes or 0) > 0 then
			local toxLbl = if h.ToxicSpikes >= 2 then "T\u{d3}XICO x2 (GRAVE)" else "T\u{d3}XICO x1"
			table.insert(items, { Text = toxLbl, Color = "purple" })
		end
		if h.StickyWeb then
			table.insert(items, { Text = "REDE", Color = "red" })
		end
	end
	bar.Frame.Visible = #items > 0
	for idx, item in ipairs(items) do
		local chipSize = if bar.Vertical then UDim2.fromScale(0.98, 0.175) else UDim2.fromScale(0.21, 1)
		local chip = UI.chip(bar.Frame, item.Text, item.Color, {
			Name = "FieldChip" .. idx,
			Size = chipSize,
			LayoutOrder = idx,
		})
		chip.Face.Label.TextWrapped = false
	end
end

local function refreshSide(side: string, instant: boolean?)
	local sideState = current.State[side]
	local count = slotsPerSide()
	setTeamPips(side, sideState)
	setFieldBadges(side, sideState)
	for fs = 1, 2 do
		local card = cardFor(side, fs)
		local m = if fs <= count then memberAt(sideState, fs) else nil
		card.Frame.Visible = m ~= nil
		if m then
			card.Title.Text = UI.upper(m.Name)
			card.Level.Text = tostring(m.Level)
			UI.paint(card.TypeOrb, typeColor(m.Type))
			if card.TypeIcon then
				UI.setIcon(card.TypeIcon, UI.TypeIcon[m.Type] or "sword")
			end
			setHp(card, m.Hp, m.MaxHp, instant)
			setStatus(card, m.Status)
			setStages(card, m.Stages, nil, instant)
			if side == "Player" then
				setEquippedBadges(card, m.Uid)
			end
		else
			setStages(card, nil, nil, instant)
			if side == "Player" then
				setEquippedBadges(card, nil)
			end
		end
	end
end

local function submit(action)
	if not current or not current.Awaiting then
		return
	end
	current.Awaiting = false
	turnPlan = nil
	replacePlan = nil
	pendingMoveIndex = nil
	showPage(nil)
	SubmitAction:FireServer(current.Id, action)
end

local refreshMoves
local refreshBag
local refreshTeam
local refreshActorPrompt

-- Atualiza cabecalho de qual lutador esta escolhendo no 2x2
function refreshActorPrompt()
	if not current or not current.State then
		return
	end
	local double = isDouble() and turnPlan ~= nil
	mainActorChip.Visible = double and not targetPage.Visible
	mainStepBack.Visible = double and turnPlan.Step > 1 and not targetPage.Visible
	if double then
		local fs = currentChoosingSlot()
		local m = memberAt(current.State.Player, fs)
		local name = if m then UI.upper(m.Name) else ("SLOT " .. fs)
		local txt = string.format("%s (%d/%d)", name, turnPlan.Step, #turnPlan.SlotOrder)
		mainActorChip.Face.Label.Text = txt
		local col = if fs == 1 then "orange" else "blue"
		UI.paint(mainActorChip, col)
	end
	updateCardHighlights()
end

-- Registra a acao escolhida para o slot atual (1x1 envia na hora; 2x2 avanca para o proximo slot ou envia o pacote)
local function commitSlotAction(action)
	if not current or not current.Awaiting then
		return
	end
	if not isDouble() or not turnPlan then
		submit(action)
		return
	end
	local fs = currentChoosingSlot()
	action.FieldSlot = fs
	turnPlan.Actions[fs] = action
	turnPlan.Step += 1
	if turnPlan.Step > #turnPlan.SlotOrder then
		local dense = {}
		for _, slotNum in ipairs(turnPlan.SlotOrder) do
			if turnPlan.Actions[slotNum] then
				table.insert(dense, turnPlan.Actions[slotNum])
			end
		end
		submit({ Kind = "Double", Actions = dense })
		return
	end
	-- Avanca para o 2o lutador
	pendingMoveIndex = nil
	teamMode = "Switch"
	refreshMoves()
	refreshBag()
	refreshTeam()
	refreshActorPrompt()
	local nextM = memberAt(current.State.Player, currentChoosingSlot())
	if nextM then
		log("Agora: o que " .. nextM.Name .. " vai fazer?")
	end
	showPage("Main")
end

-- Conta quantos itens de um tipo ja foram reservados pelo Slot 1 neste turno 2x2
local function reservedItemCount(itemId: string): number
	if not turnPlan then
		return 0
	end
	local n = 0
	local curSlot = currentChoosingSlot()
	for fs, act in pairs(turnPlan.Actions) do
		if fs ~= curSlot and act.Kind == "Item" and act.ItemId == itemId then
			n += 1
		end
	end
	return n
end

-- Verifica se um membro do banco ja foi reservado para troca (ou substituicao) por outro slot
local function isReservedBench(teamIdx: number): boolean
	if teamMode == "Replace" and replacePlan then
		for _, entry in ipairs(replacePlan.Replacements) do
			if entry.Index == teamIdx then
				return true
			end
		end
		return false
	end
	if turnPlan then
		local curSlot = currentChoosingSlot()
		for fs, act in pairs(turnPlan.Actions) do
			if fs ~= curSlot and act.Kind == "Switch" and act.Index == teamIdx then
				return true
			end
		end
	end
	return false
end

function refreshMoves()
	local fs = currentChoosingSlot()
	local active = activeOf(current.State.Player, fs)
	if not active then
		return
	end
	local double = isDouble()
	local mustStruggle = if current.State.MustStruggleSlots
		then current.State.MustStruggleSlots[fs] == true
		else current.State.MustStruggle == true
	local singleDomainOnly = (not mustStruggle) and active.Moves ~= nil and #active.Moves == 1 and active.Moves[1].DomainExclusive == true
	for i, button in ipairs(moveButtons) do
		local move = active.Moves and active.Moves[i]
		if mustStruggle then
			button.Visible = (i == 1)
			if i == 1 then
				button.Size = UDim2.fromScale(1.0, 0.58)
				button.Position = UDim2.fromScale(0, 0.21)
				UI.paint(button, "red")
				button:SetAttribute("Disabled", nil)
				local face = button.Face
				face.MoveName.Text = "ESFOR\u{c7}O (SEM PP)"
				face.MoveName.Size = UDim2.fromScale(0.72, 0.54)
				face.TypeText.Text = "ATAQUE DE EMERG\u{ca}NCIA"
				face.PpPill.Face.Pp.Text = "PP --"
				local mOrb = face:FindFirstChild("MoveOrb")
				if mOrb then
					UI.paint(mOrb, "red")
					local ic = mOrb:FindFirstChild("Face") and mOrb.Face:FindFirstChild("Icon")
					if ic then
						UI.setIcon(ic, "sword")
					end
				end
				local scope = face:FindFirstChild("ScopeChip")
				if scope then
					scope.Visible = false
				end
			end
			continue
		end

		button.Visible = move ~= nil
		if move then
			if singleDomainOnly and i == 1 then
				button.Size = UDim2.fromScale(1.0, 0.58)
				button.Position = UDim2.fromScale(0, 0.21)
			else
				local col, row = (i - 1) % 2, (i - 1) // 2
				button.Size = UDim2.fromScale(0.486, 0.465)
				button.Position = UDim2.fromScale(col * 0.514, row * 0.535)
			end
			local usable = move.Pp > 0
			local btnCol = if not usable then "grey" elseif move.DomainExclusive then "orange" else typeColor(move.Type)
			UI.paint(button, btnCol)
			button:SetAttribute("Disabled", (not usable) or nil)
			local face = button.Face
			face.MoveName.Text = UI.upper(move.Name)
			face.TypeText.Text = UI.upper(move.TypeName or TypeChart.DisplayName[move.Type] or move.Type or "")
			face.PpPill.Face.Pp.Text = string.format("PP %d/%d", move.Pp, move.MaxPp)
			local mOrb = face:FindFirstChild("MoveOrb")
			if mOrb then
				UI.paint(mOrb, btnCol)
				local ic = mOrb:FindFirstChild("Face") and mOrb.Face:FindFirstChild("Icon")
				if ic then
					UI.setIcon(ic, UI.TypeIcon[move.Type] or "sword")
				end
			end
			local scope = face:FindFirstChild("ScopeChip")
			if scope then
				local chipText, chipColor = nil, nil
				local effKind = move.EffectKind
				local prio = move.Priority or 0
				if move.DomainExclusive then
					chipText, chipColor = "DOM\u{cd}NIO", "red"
				elseif effKind == "DomainExpansion" then
					chipText, chipColor = "DOM\u{cd}NIO", "purple"
				elseif effKind == "Protect" or effKind == "WideProtect" then
					chipText, chipColor = "PROT.", "teal"
				elseif move.Target == "EnemySide" or effKind == "Hazard" or effKind == "SideEffect" or effKind == "ClearHazards" then
					chipText, chipColor = "CAMPO", "purple"
				elseif move.Target == "AllAllies" then
					chipText, chipColor = "TIME", "green"
				elseif move.Target == "AllEnemies" or move.Target == "AllOthers" then
					if double then
						chipText, chipColor = "\u{c1}REA", "gold"
					end
				elseif prio > 0 then
					chipText, chipColor = "R\u{c1}PIDO", "teal"
				elseif double and move.Target == "Self" then
					chipText, chipColor = "SI", "blue"
				end
				local showScope = chipText ~= nil
				scope.Visible = showScope
				face.MoveName.Size = UDim2.fromScale(if showScope then 0.50 else 0.72, 0.54)
				if showScope then
					scope.Face.Label.Text = chipText
					UI.paint(scope, chipColor)
				end
			end
		end
	end
end

local function effectivenessBadge(move, _target)
	if move.Category ~= "Damage" then
		return "STATUS", "blue"
	end
	local def = move.Id and Moves.Get(move.Id)
	if def and (def.CritChance or 0) >= 0.15 then
		return "CR\u{cd}TICO+", "gold"
	elseif def and def.Status then
		return "EFEITO", "purple"
	end
	return "ALVO \u{b7} ATQ", "orange"
end

-- Abre seletor de alvo para golpe de alvo unico no 2x2
local function openTargetPicker(moveIdx: number, move)
	pendingMoveIndex = moveIdx
	targetHeaderChip.Face.Label.Text = "ALVO: " .. UI.upper(move.Name)

	local enemyState = current.State.Enemy
	local aliveEnemies = aliveFieldSlots(enemyState)
	local onlyOneEnemy = #aliveEnemies == 1

	for _, fs in ipairs({ 2, 1 }) do
		local btn = targetEnemyBtns[fs]
		local m = memberAt(enemyState, fs)
		local alive = m ~= nil and m.Hp > 0
		btn.Visible = alive
		if alive then
			if onlyOneEnemy then
				btn.Size = UDim2.fromScale(1, 0.62)
				btn.Position = UDim2.fromScale(0, 0)
			else
				btn.Size = UDim2.fromScale(0.485, 0.62)
				btn.Position = UDim2.fromScale(if fs == 2 then 0 else 0.515, 0)
			end
			local face = btn.Face
			face.TargetName.Text = m.Name
			face.TypeChip.Face.Label.Text = UI.upper(TypeChart.DisplayName[m.Type] or m.Type or "")
			UI.paint(face.TypeChip, typeColor(m.Type))
			local ratio = math.clamp(m.Hp / math.max(1, m.MaxHp), 0, 1)
			UI.setBar(face.Hp, ratio, hpColor(ratio), true)
			face.HpText.Text = string.format("%d/%d", m.Hp, m.MaxHp)
			local effText, effColor = effectivenessBadge(move, m)
			face.EffChip.Face.Label.Text = effText
			UI.paint(face.EffChip, effColor)
		end
	end

	-- Opcao secundaria: mirar no aliado (regras oficiais de Pokemon Doubles)
	local mySlot = currentChoosingSlot()
	local otherSlot = if mySlot == 1 then 2 else 1
	local ally = memberAt(current.State.Player, otherSlot)
	if ally and ally.Hp > 0 then
		pendingTargetAllySlot = otherSlot
		targetAllyBtn.Visible = true
		targetAllyLabel.Text = string.format("Atingir aliado: %s (HP %d/%d)", ally.Name, ally.Hp, ally.MaxHp)
	else
		pendingTargetAllySlot = nil
		targetAllyBtn.Visible = false
	end

	showPage("Targets")
end

local ITEM_ICON = { HealHP = "potion", Revive = "heal", CureStatus = "heal", RestorePP = "potion", Capture = "seal" }

function refreshBag()
	for _, b in ipairs(bagItemButtons) do
		b:Destroy()
	end
	table.clear(bagItemButtons)
	for i, item in ipairs(current.State.Bag) do
		local avail = math.max(0, item.Count - reservedItemCount(item.Id))
		local b = UI.button(bagPage, {
			Name = "Item_" .. item.Id, Text = item.Name .. "  x" .. avail, Icon = ITEM_ICON[item.Kind] or "bag",
			Color = if avail > 0 then "green" else "grey", Layout = "row", Role = "Small", LayoutOrder = i, Corner = 0.24,
			OnClick = function()
				if not current or not current.Awaiting or avail <= 0 then
					return
				end
				if item.Kind == "HealHP" or item.Kind == "CureStatus" or item.Kind == "RestorePP" or item.Kind == "Revive" then
					pendingItemId = item.Id
					pendingItemKind = item.Kind
					teamMode = "ItemTarget"
					refreshTeam()
					showPage("Team")
					log("Em quem usar " .. item.Name .. "?")
				else
					commitSlotAction({ Kind = "Item", ItemId = item.Id })
				end
			end,
		})
		b.Size = UDim2.fromScale(1, 1)
		table.insert(bagItemButtons, b)
	end
end

-- Lista do time. Em campo fica marcado; reservado por outro slot fica marcado; desmaiado fica cinza.
function refreshTeam()
	local sideState = current.State.Player
	if teamMode == "Replace" then
		if replacePlan and #replacePlan.PendingSlots > 1 then
			sheetTitle.Text = string.format("Escolha quem entra (%d/%d)", replacePlan.Step, #replacePlan.PendingSlots)
		else
			sheetTitle.Text = "Escolha quem entra"
		end
	elseif teamMode == "ItemTarget" then
		sheetTitle.Text = "Usar em quem?"
	else
		sheetTitle.Text = "Time"
	end
	for i, button in ipairs(memberButtons) do
		local m = sideState.Team[i]
		button.Visible = m ~= nil
		local face = button.Face
		if m then
			local badge = m.Status and STATUS_BADGE[m.Status]
			local onField = isOnField(sideState, i)
			local reserved = isReservedBench(i)
			local usable
			if teamMode == "ItemTarget" then
				usable = itemTargetOk(m)
			else
				usable = m.Hp > 0 and not onField and not reserved
			end
			local color = if m.Hp <= 0 then "red" elseif onField then "blue" elseif reserved then "orange" else "panelAlt"
			UI.paint(button, color)
			face.MemberName.Text = m.Name
			face.Level.Text = "Nv. " .. m.Level
			local ratio = math.clamp(m.Hp / math.max(1, m.MaxHp), 0, 1)
			UI.setBar(face.Hp, ratio, hpColor(ratio), true)
			local tag = if m.Hp <= 0 then "DERROTADO"
				elseif onField then "Em campo"
				elseif reserved then "Escolhido"
				else string.format("HP %d/%d", m.Hp, m.MaxHp)
			local eqShort = ""
			local byUid = currentRunHudData and currentRunHudData.EquippedByUid
			if m.Uid and typeof(byUid) == "table" and typeof(byUid[m.Uid]) == "table" and #byUid[m.Uid] > 0 then
				local parts = {}
				for _, rel in ipairs(byUid[m.Uid]) do
					table.insert(parts, tostring(rel.ShortBuff or rel.Name or ""))
				end
				eqShort = " | " .. table.concat(parts, ", ")
			end
			face.Info.Text = tag .. (if badge then "  " .. badge[1] else "") .. eqShort
			local modelBox = face:FindFirstChild("ModelBox")
			if modelBox and modelBox:IsA("Frame") then
				setMemberPreview(i, modelBox, m.Id, m.Awakened == true)
			end
			local deadOverlay = face:FindFirstChild("DeadOverlay")
			if deadOverlay and deadOverlay:IsA("Frame") then
				deadOverlay.Visible = m.Hp <= 0
				local tagFrame = deadOverlay:FindFirstChild("Tag")
				local txt = tagFrame and tagFrame:FindFirstChild("Text")
				if txt and txt:IsA("TextLabel") then
					txt.Text = if teamMode == "ItemTarget" and pendingItemKind == "Revive"
						then "DERROTADO - REVIVER"
						else "DERROTADO"
				end
			end
			button:SetAttribute("Usable", usable or nil)
		else
			clearMemberPreview(i)
		end
	end
	local canGoBack = teamMode ~= "Replace" or (replacePlan ~= nil and replacePlan.Step > 1)
	sheetBack.Visible = canGoBack
end

local function refreshAll(instant: boolean?)
	refreshSide("Player", instant)
	refreshSide("Enemy", instant)
	refreshMoves()
	refreshBag()
	refreshTeam()
	refreshActorPrompt()
	UI.setText(fleeButton, if current.State.CanFlee then "FUGIR" else "DESISTIR")
	UI.setIcon(fleeButton.Face.Icon, if current.State.CanFlee then "run" else "flag")
	local noItems = current.State.Mode == "PvP" or current.State.Mode == "Practice" or current.State.NoItems == true
	UI.setDisabled(bagButton, noItems, "brown")
end

-- Numero flutuante sobre o personagem (dano, cura, erro)
local function popNumber(model: Model?, text: string, color: Color3)
	local anchor = model and model.Parent and (model:FindFirstChild("Head") or model:FindFirstChild("HumanoidRootPart"))
	if not anchor then
		return
	end
	local billboard = Instance.new("BillboardGui")
	billboard.Adornee = anchor
	billboard.Size = UDim2.fromScale(3.2, 1.6)
	billboard.StudsOffset = Vector3.new(0, 2.2, 0)
	billboard.AlwaysOnTop = true
	billboard.LightInfluence = 0
	billboard.Parent = player:WaitForChild("PlayerGui")
	local label = Instance.new("TextLabel")
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundTransparency = 1
	label.FontFace = T.Font
	label.TextScaled = true
	label.Text = text
	label.TextColor3 = color
	label.Parent = billboard
	local s = Instance.new("UIStroke")
	s.Color = T.Outline
	s.Thickness = 3
	s.Parent = label
	local sc = Instance.new("UIScale")
	sc.Scale = 0.4
	sc.Parent = label
	TweenService:Create(sc, TweenInfo.new(0.25, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()
	TweenService:Create(billboard, TweenInfo.new(1, Enum.EasingStyle.Quad), { StudsOffset = Vector3.new(0, 4.2, 0) }):Play()
	TweenService:Create(label, TweenInfo.new(1, Enum.EasingStyle.Quad, Enum.EasingDirection.In), { TextTransparency = 1 }):Play()
	TweenService:Create(s, TweenInfo.new(1, Enum.EasingStyle.Quad, Enum.EasingDirection.In), { Transparency = 1 }):Play()
	Debris:AddItem(billboard, 1.1)
end

--------------------------------------------------------------------
-- Camera e controles
--------------------------------------------------------------------
local controls = nil
task.spawn(function()
	local module = player:WaitForChild("PlayerScripts"):WaitForChild("PlayerModule", 10)
	if module then
		local ok, result = pcall(require, module)
		if ok and result then
			controls = result:GetControls()
		end
	end
end)

local function setControls(enabled: boolean)
	pcall(function()
		GuiService.TouchControlsEnabled = enabled
	end)
	if controls then
		if enabled then
			controls:Enable()
		else
			controls:Disable()
		end
	end
end

local savedFov = nil
local function setBattleCamera(cf: CFrame?)
	local camera = workspace.CurrentCamera
	if cf then
		camera.CameraType = Enum.CameraType.Scriptable
		BattleCameraDirector.SetContext("Battle")
		BattleCameraDirector.SetBasePose(cf, BATTLE_FOV)
		camera.CFrame = cf
		savedFov = savedFov or camera.FieldOfView
		camera.FieldOfView = BATTLE_FOV
	end
end

local function restoreCamera()
	BattleCameraDirector.SetContext(nil)
	local camera = workspace.CurrentCamera
	camera:SetAttribute("BattleBaseCFrame", nil)
	camera:SetAttribute("BattleBaseFov", nil)
	camera.CameraType = Enum.CameraType.Custom
	if savedFov then
		camera.FieldOfView = savedFov
		savedFov = nil
	end
	local humanoid = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
	if humanoid then
		camera.CameraSubject = humanoid
	end
end

local PLAZA_LIGHTING_FALLBACK = {
	Brightness = 1.32,
	Exposure = 0.02,
	Atmos = {
		Color = Color3.fromRGB(58, 72, 138),
		Decay = Color3.fromRGB(24, 28, 66),
		Glare = 0,
		Haze = 0.65,
	},
	Bloom = {
		Enabled = true,
		Intensity = 0.42,
		Size = 24,
		Threshold = 1.25,
	},
	SunRays = {
		Enabled = false,
		Intensity = 0.1,
	},
}

local savedLighting = nil
local function setInBattle(on: boolean)
	root.Visible = on
	local pg = player:FindFirstChildOfClass("PlayerGui")
	if pg then
		pg:SetAttribute("InBattle", on)
	end
	local lighting = game:GetService("Lighting")
	local atmos = lighting:FindFirstChildOfClass("Atmosphere")
	local bloom = lighting:FindFirstChildOfClass("BloomEffect")
	local sunRays = lighting:FindFirstChildOfClass("SunRaysEffect")
	if on then
		if not savedLighting then
			savedLighting = {
				Brightness = math.max(lighting.Brightness, PLAZA_LIGHTING_FALLBACK.Brightness),
				Exposure = math.max(lighting.ExposureCompensation, PLAZA_LIGHTING_FALLBACK.Exposure),
				Atmos = atmos and { Color = atmos.Color, Decay = atmos.Decay, Glare = atmos.Glare, Haze = atmos.Haze } or PLAZA_LIGHTING_FALLBACK.Atmos,
				Bloom = bloom and { Enabled = true, Intensity = math.max(0.35, bloom.Intensity), Size = bloom.Size, Threshold = bloom.Threshold } or PLAZA_LIGHTING_FALLBACK.Bloom,
				SunRays = sunRays and { Enabled = sunRays.Enabled, Intensity = sunRays.Intensity } or PLAZA_LIGHTING_FALLBACK.SunRays,
			}
		end
		lighting.Brightness = math.min(savedLighting.Brightness, 0.88)
		lighting.ExposureCompensation = math.min(savedLighting.Exposure, -0.35)
		if atmos then
			atmos.Color = Color3.fromRGB(8, 4, 14)
			atmos.Decay = Color3.fromRGB(14, 8, 22)
			atmos.Glare = 0
			atmos.Haze = 0
		end
		if bloom then
			-- Battle Bloom contido: preserva 100% da nitidez das rachaduras de ar, golpes e flipbooks sem estourar em branco
			bloom.Enabled = true
			bloom.Intensity = 0.22
			bloom.Size = 14
			bloom.Threshold = 1.95
		end
		if sunRays then
			sunRays.Enabled = false
		end
	else
		local restore = savedLighting or PLAZA_LIGHTING_FALLBACK
		lighting.Brightness = restore.Brightness
		lighting.ExposureCompensation = restore.Exposure
		if atmos and restore.Atmos then
			atmos.Color = restore.Atmos.Color
			atmos.Decay = restore.Atmos.Decay
			atmos.Glare = restore.Atmos.Glare
			atmos.Haze = restore.Atmos.Haze
		end
		if bloom and restore.Bloom then
			bloom.Enabled = true
			bloom.Intensity = restore.Bloom.Intensity
			bloom.Size = restore.Bloom.Size
			bloom.Threshold = restore.Bloom.Threshold
		end
		if sunRays and restore.SunRays then
			sunRays.Enabled = restore.SunRays.Enabled
			sunRays.Intensity = restore.SunRays.Intensity
		end
		savedLighting = nil
	end
end

-- Cortina rapida de transicao entre lutas consecutivas (Torre / Ginasio) para eliminar zoom-out/zoom-in da camera
local transitionOverlay = Instance.new("Frame")
transitionOverlay.Name = "StageTransitionOverlay"
transitionOverlay.Size = UDim2.fromScale(1.2, 1.2)
transitionOverlay.Position = UDim2.fromScale(0.5, 0.5)
transitionOverlay.AnchorPoint = Vector2.new(0.5, 0.5)
transitionOverlay.BackgroundColor3 = Color3.fromRGB(16, 21, 52)
transitionOverlay.BackgroundTransparency = 1
transitionOverlay.BorderSizePixel = 0
transitionOverlay.Visible = false
transitionOverlay.ZIndex = 90
transitionOverlay.Parent = gui
do
	local grad = Instance.new("UIGradient")
	grad.Rotation = 90
	grad.Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0, Color3.fromRGB(14, 18, 46)),
		ColorSequenceKeypoint.new(0.5, Color3.fromRGB(28, 38, 92)),
		ColorSequenceKeypoint.new(1, Color3.fromRGB(11, 14, 34)),
	})
	grad.Parent = transitionOverlay
end

local transCenter = Instance.new("Frame")
transCenter.Name = "Center"
transCenter.Size = UDim2.fromScale(0.66, 0.28)
transCenter.Position = UDim2.fromScale(0.5, 0.5)
transCenter.AnchorPoint = Vector2.new(0.5, 0.5)
transCenter.BackgroundTransparency = 1
transCenter.ZIndex = 91
transCenter.Parent = transitionOverlay

local transLineTop = Instance.new("Frame")
transLineTop.Name = "LineTop"
transLineTop.Size = UDim2.new(0.45, 0, 0, 3)
transLineTop.Position = UDim2.fromScale(0.5, 0.14)
transLineTop.AnchorPoint = Vector2.new(0.5, 0.5)
transLineTop.BackgroundColor3 = Color3.fromRGB(90, 215, 255)
transLineTop.BackgroundTransparency = 1
transLineTop.BorderSizePixel = 0
transLineTop.ZIndex = 92
transLineTop.Parent = transCenter

local transBadgeLbl = UI.text(transCenter, "", {
	Name = "Badge",
	Size = UDim2.fromScale(0.94, 0.22),
	Position = UDim2.fromScale(0.5, 0.20),
	AnchorPoint = Vector2.new(0.5, 0),
	Role = "Small",
	Color = "gold",
	ZIndex = 92,
})
transBadgeLbl.TextTransparency = 1

local transTitleLbl = UI.text(transCenter, "", {
	Name = "Title",
	Size = UDim2.fromScale(0.94, 0.36),
	Position = UDim2.fromScale(0.5, 0.42),
	AnchorPoint = Vector2.new(0.5, 0),
	Role = "Title",
	Color = "onDark",
	ZIndex = 92,
})
transTitleLbl.TextTransparency = 1

local transSubLbl = UI.text(transCenter, "", {
	Name = "Subtitle",
	Size = UDim2.fromScale(0.94, 0.22),
	Position = UDim2.fromScale(0.5, 0.78),
	AnchorPoint = Vector2.new(0.5, 0),
	Role = "Body",
	Color = "teal",
	ZIndex = 92,
})
transSubLbl.TextTransparency = 1

local transLineBot = Instance.new("Frame")
transLineBot.Name = "LineBot"
transLineBot.Size = UDim2.new(0.45, 0, 0, 3)
transLineBot.Position = UDim2.fromScale(0.5, 0.99)
transLineBot.AnchorPoint = Vector2.new(0.5, 0.5)
transLineBot.BackgroundColor3 = Color3.fromRGB(255, 210, 82)
transLineBot.BackgroundTransparency = 1
transLineBot.BorderSizePixel = 0
transLineBot.ZIndex = 92
transLineBot.Parent = transCenter

local transitionActive = false
local transitionToken = 0

local function showStageTransition(info)
	transitionToken += 1
	local myTok = transitionToken
	transitionActive = true
	transBadgeLbl.Text = tostring((info and info.Badge) or "PR\u{d3}XIMA LUTA")
	transTitleLbl.Text = tostring((info and info.Title) or "PREPARANDO OPONENTE")
	transSubLbl.Text = tostring((info and info.Subtitle) or "")
	transitionOverlay.Visible = true
	transitionOverlay.BackgroundTransparency = 1
	transBadgeLbl.TextTransparency = 1
	transTitleLbl.TextTransparency = 1
	transSubLbl.TextTransparency = 1
	transLineTop.BackgroundTransparency = 1
	transLineBot.BackgroundTransparency = 1
	local tw = TweenInfo.new(0.24, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
	TweenService:Create(transitionOverlay, tw, { BackgroundTransparency = 0.02 }):Play()
	TweenService:Create(transBadgeLbl, tw, { TextTransparency = 0 }):Play()
	TweenService:Create(transTitleLbl, tw, { TextTransparency = 0 }):Play()
	TweenService:Create(transSubLbl, tw, { TextTransparency = 0 }):Play()
	TweenService:Create(transLineTop, tw, { BackgroundTransparency = 0 }):Play()
	TweenService:Create(transLineBot, tw, { BackgroundTransparency = 0 }):Play()
	-- Failsafe: se o servidor nao iniciar a proxima luta em 6s, libera a cortina e a camera com seguranca
	task.delay(6, function()
		if transitionToken == myTok and transitionActive then
			transitionActive = false
			transitionOverlay.Visible = false
			if not current then
				setInBattle(false)
				restoreCamera()
				setControls(true)
			end
		end
	end)
end

local function fadeOutStageTransition()
	if not transitionActive and not transitionOverlay.Visible then
		return
	end
	transitionToken += 1
	local myTok = transitionToken
	transitionActive = false
	local tw = TweenInfo.new(0.28, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
	TweenService:Create(transitionOverlay, tw, { BackgroundTransparency = 1 }):Play()
	TweenService:Create(transBadgeLbl, tw, { TextTransparency = 1 }):Play()
	TweenService:Create(transTitleLbl, tw, { TextTransparency = 1 }):Play()
	TweenService:Create(transSubLbl, tw, { TextTransparency = 1 }):Play()
	TweenService:Create(transLineTop, tw, { BackgroundTransparency = 1 }):Play()
	TweenService:Create(transLineBot, tw, { BackgroundTransparency = 1 }):Play()
	task.delay(0.30, function()
		if transitionToken == myTok then
			transitionOverlay.Visible = false
		end
	end)
end

local function applyPlazaLightingBaseline()
	local lighting = game:GetService("Lighting")
	local atmos = lighting:FindFirstChildOfClass("Atmosphere")
	local bloom = lighting:FindFirstChildOfClass("BloomEffect")
	local sunRays = lighting:FindFirstChildOfClass("SunRaysEffect")
	local cc = lighting:FindFirstChildOfClass("ColorCorrectionEffect")
	lighting.Brightness = PLAZA_LIGHTING_FALLBACK.Brightness
	lighting.ExposureCompensation = PLAZA_LIGHTING_FALLBACK.Exposure
	if atmos then
		atmos.Color = PLAZA_LIGHTING_FALLBACK.Atmos.Color
		atmos.Decay = PLAZA_LIGHTING_FALLBACK.Atmos.Decay
		atmos.Glare = PLAZA_LIGHTING_FALLBACK.Atmos.Glare
		atmos.Haze = PLAZA_LIGHTING_FALLBACK.Atmos.Haze
	end
	if bloom then
		bloom.Enabled = true
		bloom.Intensity = PLAZA_LIGHTING_FALLBACK.Bloom.Intensity
		bloom.Size = PLAZA_LIGHTING_FALLBACK.Bloom.Size
		bloom.Threshold = PLAZA_LIGHTING_FALLBACK.Bloom.Threshold
	end
	if cc then
		cc.Enabled = true
	end
	if sunRays then
		sunRays.Enabled = PLAZA_LIGHTING_FALLBACK.SunRays.Enabled
	end
end

-- Cortina sincronizada com o servidor: aguarda o jogador realmente chegar a Praca (PlazaReadyAt / posicao) + aquecimento do grid de iluminacao/Bloom antes de abrir!
local function runPlazaReturnCurtain(prevReadyAt: number)
	showStageTransition({
		Badge = "RETORNANDO \u{c0} PRA\u{c7}A",
		Title = "CARREGANDO ILUMINA\u{c7}\u{c3}O",
		Subtitle = "Aguardando luzes, lanternas e brilho da Pra\u{e7}a...",
	})
	-- Forca opacidade imediata para esconder qualquer frame escuro no teleporte
	transitionOverlay.BackgroundTransparency = 0
	local myTok = transitionToken
	task.spawn(function()
		-- 1) Aguarda o servidor terminar RequestStreamAroundAsync + PivotTo na Praca (ate 4.5s de seguranca)
		local arriveDeadline = os.clock() + 4.5
		while transitionToken == myTok and os.clock() < arriveDeadline do
			local readyAt = tonumber(player:GetAttribute("PlazaReadyAt")) or 0
			local char = player.Character
			local hrp = char and char:FindFirstChild("HumanoidRootPart")
			local inPlaza = hrp ~= nil and hrp:IsA("BasePart") and math.abs(hrp.Position.X) < 350 and math.abs(hrp.Position.Z) < 350
			if readyAt > prevReadyAt and inPlaza then
				break
			end
			if inPlaza and (os.clock() - (arriveDeadline - 4.5)) > 0.8 then
				break
			end
			RunService.RenderStepped:Wait()
		end
		if transitionToken ~= myTok then
			return
		end
		-- 2) Restaura iluminacao/Bloom da Praca + camera ja posicionada na Praca e garante luzes MapFx ativas
		applyPlazaLightingBaseline()
		if not current then
			restoreCamera()
			setControls(true)
		end
		pcall(function()
			local cs = require(ReplicatedStorage:WaitForChild("ClientSettings"))
			if cs and cs.applyMapFx then
				cs.applyMapFx()
			end
		end)
		-- 3) Aguarda 1.4s de frames reais na Praca para o Future Lighting / Auto-Exposure / PointLights estabilizarem 100% atras da cortina
		local bakeEnd = os.clock() + 1.40
		while transitionToken == myTok and os.clock() < bakeEnd do
			RunService.RenderStepped:Wait()
		end
		if transitionToken == myTok then
			fadeOutStageTransition()
		end
	end)
end

-- Permite que TowerClient e RaidClient acionem a mesma cortina sincronizada ao retornar para a Praca
do
	local pgRef = player:WaitForChild("PlayerGui", 10)
	if pgRef then
		pgRef:GetAttributeChangedSignal("PlazaCurtainTrigger"):Connect(function()
			if current then
				return
			end
			local prevReadyAt = tonumber(pgRef:GetAttribute("PlazaCurtainPrevReadyAt")) or (tonumber(player:GetAttribute("PlazaReadyAt")) or 0)
			runPlazaReturnCurtain(prevReadyAt)
		end)
	end
end

local function closeBattle(returningToPlaza: boolean?, prevReadyAtOverride: number?)
	local useCurtain = returningToPlaza == true
	local prevReadyAt = prevReadyAtOverride or (tonumber(player:GetAttribute("PlazaReadyAt")) or 0)
	if not useCurtain then
		transitionToken += 1
		transitionActive = false
		transitionOverlay.Visible = false
	end
	current = nil
	turnPlan = nil
	replacePlan = nil
	pendingMoveIndex = nil
	timerHolder.Visible = false
	setFieldBadges("Player", nil)
	setFieldBadges("Enemy", nil)
	statusAlertBanner.Visible = false
	clearAllMemberPreviews()
	StatusVfx.Cleanup()
	VfxController.Cleanup()
	setInBattle(false)
	resultLabel.Visible = false
	runHudBar.Visible = false
	runModifiersLabel.Visible = false
	pauseConfirmUntil = 0
	pauseBusy = false
	for _, c in ipairs(playerCards) do
		setEquippedBadges(c, nil)
	end
	hideRunTooltip()
	restoreCamera()
	setControls(true)
	if useCurtain then
		runPlazaReturnCurtain(prevReadyAt)
	end
end

--------------------------------------------------------------------
-- Botoes (Deck Unificado em 1 toque + Acoes circulares)
--------------------------------------------------------------------
pauseBattleBtn.Activated:Connect(function()
	if not currentRunHudData or pauseBusy then
		return
	end
	if os.clock() > pauseConfirmUntil then
		pauseConfirmUntil = os.clock() + 4
		log("<font color=\"#ffcc66\">Pausar e salvar a run agora? Clique de novo em PAUSAR.</font>")
		return
	end
	pauseConfirmUntil = 0
	pauseBusy = true
	log("Pausando run e salvando progresso...")
	local fmt = currentRunHudData.Format or "1x1"
	local callOk, actOk, actRes = pcall(function()
		return TowerRunAction:InvokeServer({ Action = "PauseBattle", Format = fmt })
	end)
	pauseBusy = false
	if not callOk or not actOk then
		log(tostring((if not callOk then actOk else actRes) or "N\u{e3}o foi poss\u{ed}vel pausar agora."))
		UI.play("error")
	elseif current then
		closeBattle(true)
	end
end)

bagButton.Activated:Connect(function()
	if current and current.Awaiting then
		if current.State.Mode == "PvP" then
			log("Itens desativados no PvP.")
			return
		elseif current.State.Mode == "Practice" then
			log("Itens desativados no Treino.")
			return
		elseif current.State.NoItems == true then
			log("Itens desativados na Torre Infinita (use a Loja entre andares).")
			return
		end
		refreshBag()
		showPage("Bag")
	end
end)

teamButton.Activated:Connect(function()
	if current and current.Awaiting then
		teamMode = "Switch"
		refreshTeam()
		showPage("Team")
	end
end)

fleeButton.Activated:Connect(function()
	if not current or not current.Awaiting then
		return
	end
	if not current.State.CanFlee and os.clock() > fleeConfirmUntil then
		fleeConfirmUntil = os.clock() + 4
		if currentRunHudData then
			log("<font color=\"#ffcc66\">Desistir encerra a run como derrota (use PAUSAR RUN acima para salvar). Toque de novo para confirmar.</font>")
		else
			log("<font color=\"#ffcc66\">Desistir conta como derrota. Toque de novo para confirmar.</font>")
		end
		return
	end
	fleeConfirmUntil = 0
	submit({ Kind = "Flee" })
end)

mainStepBack.Activated:Connect(function()
	if not current or not current.Awaiting or not turnPlan or turnPlan.Step <= 1 then
		return
	end
	turnPlan.Step -= 1
	local fs = currentChoosingSlot()
	turnPlan.Actions[fs] = nil
	refreshMoves()
	refreshBag()
	refreshTeam()
	refreshActorPrompt()
	local m = memberAt(current.State.Player, fs)
	if m then
		log("Voltou: o que " .. m.Name .. " vai fazer?")
	end
	showPage("Main")
end)

for i, button in ipairs(moveButtons) do
	button.Activated:Connect(function()
		if not current or not current.Awaiting then
			return
		end
		local fs = currentChoosingSlot()
		local mustStruggle = if current.State.MustStruggleSlots
			then current.State.MustStruggleSlots[fs] == true
			else current.State.MustStruggle == true
		if mustStruggle then
			commitSlotAction({ Kind = "Move", Index = 0 })
			return
		end
		local active = activeOf(current.State.Player, fs)
		local move = active and active.Moves and active.Moves[i]
		if not move then
			return
		end
		if move.Pp <= 0 then
			log("Esse golpe est\u{e1} sem PP.")
			return
		end
		if isDouble() and (move.Target or "Single") == "Single" then
			local aliveEnemies = aliveFieldSlots(current.State.Enemy)
			local mySlot = currentChoosingSlot()
			local otherSlot = if mySlot == 1 then 2 else 1
			local ally = memberAt(current.State.Player, otherSlot)
			local hasAliveAlly = ally ~= nil and ally.Hp > 0
			if #aliveEnemies == 1 and not hasAliveAlly then
				commitSlotAction({ Kind = "Move", Index = i, TargetSide = "Enemy", TargetSlot = aliveEnemies[1] })
			else
				openTargetPicker(i, move)
			end
			return
		end
		commitSlotAction({ Kind = "Move", Index = i })
	end)
end

for _, fs in ipairs({ 1, 2 }) do
	targetEnemyBtns[fs].Activated:Connect(function()
		if not current or not current.Awaiting or not pendingMoveIndex then
			return
		end
		local m = memberAt(current.State.Enemy, fs)
		if not m or m.Hp <= 0 then
			return
		end
		local moveIdx = pendingMoveIndex
		pendingMoveIndex = nil
		commitSlotAction({ Kind = "Move", Index = moveIdx, TargetSide = "Enemy", TargetSlot = fs })
	end)
end

targetAllyBtn.Activated:Connect(function()
	if not current or not current.Awaiting or not pendingMoveIndex or not pendingTargetAllySlot then
		return
	end
	local moveIdx = pendingMoveIndex
	local allySlot = pendingTargetAllySlot
	pendingMoveIndex = nil
	commitSlotAction({ Kind = "Move", Index = moveIdx, TargetSide = "Ally", TargetSlot = allySlot })
end)

targetBack.Activated:Connect(function()
	if current and current.Awaiting then
		pendingMoveIndex = nil
		showPage("Main")
		refreshActorPrompt()
	end
end)

for i, button in ipairs(memberButtons) do
	button.Activated:Connect(function()
		if not current or not current.Awaiting then
			return
		end
		local sideState = current.State.Player
		local m = sideState.Team[i]
		if not m then
			return
		end
		if teamMode == "ItemTarget" then
			local ok, why = itemTargetOk(m)
			if ok then
				commitSlotAction({ Kind = "Item", ItemId = pendingItemId, TargetIndex = i })
			else
				log(why)
				UI.play("error")
			end
			return
		end
		if m.Hp <= 0 then
			log(m.Name .. " est\u{e1} desmaiado.")
			UI.play("error")
			return
		end
		if isOnField(sideState, i) then
			log(m.Name .. " j\u{e1} est\u{e1} em campo.")
			return
		end
		if isReservedBench(i) then
			log(m.Name .. " j\u{e1} foi escolhido.")
			UI.play("error")
			return
		end
		if teamMode == "Replace" then
			if isDouble() and replacePlan and #replacePlan.PendingSlots > 0 then
				local fs = replacePlan.PendingSlots[replacePlan.Step]
				table.insert(replacePlan.Replacements, { FieldSlot = fs, Index = i })
				replacePlan.Step += 1
				if replacePlan.Step > #replacePlan.PendingSlots then
					submit({ Kind = "Replace", Replacements = replacePlan.Replacements })
				else
					refreshTeam()
					log("Escolha o pr\u{f3}ximo substituto.")
				end
				return
			end
			submit({ Kind = "Replace", Index = i })
			return
		end
		commitSlotAction({ Kind = "Switch", Index = i })
	end)
end

sheetBack.Activated:Connect(function()
	if not current or not current.Awaiting then
		return
	end
	if teamMode == "Replace" then
		if replacePlan and replacePlan.Step > 1 then
			replacePlan.Step -= 1
			table.remove(replacePlan.Replacements)
			refreshTeam()
		end
		return
	end
	teamMode = "Switch"
	showPage("Main")
	refreshActorPrompt()
end)

--------------------------------------------------------------------
-- Remotes
--------------------------------------------------------------------
local function unpackSlotModels(payload)
	local out = { Player = {}, Enemy = {} }
	if payload.SlotModels then
		for _, side in ipairs({ "Player", "Enemy" }) do
			local src = payload.SlotModels[side]
			if src then
				out[side][1] = src.Slot1
				out[side][2] = src.Slot2
			end
		end
	end
	if payload.Models then
		out.Player[1] = out.Player[1] or payload.Models.Player
		out.Enemy[1] = out.Enemy[1] or payload.Models.Enemy
	end
	return out
end

local function beginTurnPrompt()
	local state = current.State
	if isDouble() then
		turnPlan = { SlotOrder = aliveFieldSlots(state.Player), Step = 1, Actions = {} }
	else
		turnPlan = nil
	end
	replacePlan = nil
	pendingMoveIndex = nil
	teamMode = "Switch"
	refreshAll()
	local m = memberAt(state.Player, currentChoosingSlot()) or activeOf(state.Player)
	if m then
		log("O que " .. m.Name .. " vai fazer?")
	end
	showPage("Main")
end

local function beginReplacePrompt()
	local state = current.State
	turnPlan = nil
	pendingMoveIndex = nil
	teamMode = "Replace"
	if isDouble() and state.PendingReplaceSlots and #state.PendingReplaceSlots > 0 then
		replacePlan = { PendingSlots = table.clone(state.PendingReplaceSlots), Step = 1, Replacements = {} }
	else
		replacePlan = nil
	end
	refreshAll()
	if replacePlan and #replacePlan.PendingSlots > 1 then
		log("Dois personagens desmaiaram! Escolha quem entra (" .. #replacePlan.PendingSlots .. ").")
	else
		log("Escolha quem entra agora.")
	end
	showPage("Team")
end

StartBattle.OnClientEvent:Connect(function(battleId, payload)
	StatusVfx.Cleanup()
	VfxController.Cleanup()
	clearAllMemberPreviews()
	current = {
		Id = battleId,
		State = payload.State,
		Models = payload.Models or {},
		SlotModels = unpackSlotModels(payload),
		AllowSpeed = payload.AllowSpeed == true,
		Awaiting = false,
	}
	battleSpeed2x = current.AllowSpeed and ((typeof(payload.SpeedMult) == "number" and payload.SpeedMult > 1.05) or CS.Current.BattleSpeed2x == true)
	battleSpeedBtn.Visible = current.AllowSpeed
	syncBattleSpeedButton()
	turnPlan = nil
	replacePlan = nil
	pendingMoveIndex = nil
	waitingLabel.Text = "..."
	timerHolder.Visible = false
	table.clear(logLines)
	logLabel.Text = ""
	resultLabel.Visible = false
	fleeConfirmUntil = 0
	pauseConfirmUntil = 0
	pauseBusy = false
	teamMode = "Switch"
	applyFormatLayout(isDouble())
	local okHud, errHud = pcall(updateTowerRunHud, payload.TowerRunHud)
	if not okHud then
		warn("[BattleClient] TowerRunHud: " .. tostring(errHud))
	end
	refreshAll(true)
	setInBattle(true)
	showPage(nil)
	setControls(false)
	setBattleCamera(payload.Camera)
	for sideName, slots in pairs(current.SlotModels) do
		for fsIdx, m in pairs(slots) do
			preloadModel(m)
			local mem = current.State and current.State[sideName] and memberAt(current.State[sideName], fsIdx)
			if mem and mem.Status then
				StatusVfx.Set(m, mem.Status)
			end
		end
	end
	if transitionActive or transitionOverlay.Visible then
		task.delay(0.08, fadeOutStageTransition)
	end
end)

-- Atualiza o membro em campo de um lado/slot com os campos do evento
local function patchActive(side: string, fieldSlot: number?, fields)
	local m = memberAt(current.State[side], fieldSlot or 1)
	if not m then
		return
	end
	for k, v in pairs(fields) do
		m[k] = v
	end
end

BattleUpdate.OnClientEvent:Connect(function(battleId, data)
	if not current or current.Id ~= battleId then
		return
	end

	if data.Deadline then
		current.Deadline = data.Deadline
	end
	if data.Waiting then
		current.Awaiting = false
		turnPlan = nil
		replacePlan = nil
		waitingLabel.Text = data.Waiting
		showPage(nil)
		if data.State then
			current.State = data.State
			refreshAll()
		end
		return
	end

	if data.Error then
		log("<font color=\"#ff8080\">" .. data.Error .. "</font>")
		UI.play("error")
		if data.State then
			current.State = data.State
			current.Awaiting = true
			if data.State.State == "WaitingForReplacement" then
				beginReplacePrompt()
			else
				beginTurnPrompt()
			end
		end
		return
	end

	local ev = data.Event
	if ev then
		current.Deadline = nil
		waitingLabel.Text = "..."
		if ev.Text then
			log(ev.Text)
		end
		local side = ev.Side
		local fs = ev.FieldSlot or 1
		local model = side and slotModelFor(side, fs)
		if ev.Kind == "UseMove" then
			local attackerModel = ev.Model or model
			current.LastAttackerModel = attackerModel
			local targetSide = ev.TargetSide or (if side == "Player" then "Enemy" else "Player")
			local targetModel = ev.TargetModel or slotModelFor(targetSide, ev.TargetFieldSlot or 1)
			local targetModels = ev.TargetModels
			if not targetModels and typeof(ev.Targets) == "table" and #ev.Targets > 1 then
				targetModels = {}
				for _, ref in ipairs(ev.Targets) do
					local tm = ref.Side and slotModelFor(ref.Side, ref.FieldSlot or 1)
					if tm then
						table.insert(targetModels, tm)
					end
				end
			end
			VfxController.PlayMove(ev.MoveId, attackerModel, targetModel, targetModels, ev.SpeedMult)
		elseif ev.Kind == "Damage" or ev.Kind == "StatusDamage" then
			if ev.Crit then
				VfxController.CritFlash()
			end
			if ev.Kind == "Damage" and model and not ev.Recoil then
				VfxController.PlayHitReaction(model, current.LastAttackerModel, ev.Crit == true, (ev.Amount or 0) >= math.max(1, (ev.MaxHp or 100) * 0.28))
			end
			patchActive(side, fs, { Hp = ev.Hp })
			setHp(cardFor(side, fs), ev.Hp, ev.MaxHp)
			if ev.Kind == "StatusDamage" then
				StatusVfx.PlayTick(model, ev.Status)
				local popCol = if ev.Status == "Burn"
					then Color3.fromRGB(255, 120, 60)
					elseif ev.Status == "Toxic" then Color3.fromRGB(214, 78, 255)
					else Color3.fromRGB(186, 102, 255)
				local popTxt = if ev.Status == "Toxic" and ev.ToxicCounter
					then string.format("-%d (TOX x%d)", ev.Amount, ev.ToxicCounter)
					else ("-" .. ev.Amount)
				popNumber(model, popTxt, popCol)
			else
				popNumber(model, "-" .. ev.Amount, if ev.Crit then Color3.fromRGB(255, 176, 32) else Color3.new(1, 1, 1))
			end
		elseif ev.Kind == "Message" and ev.BlockedStatus then
			StatusVfx.PlayTick(model, ev.BlockedStatus)
		elseif ev.Kind == "DomainStart" then
			local sideState = side and current.State[side]
			if sideState then
				sideState.SideEffects = sideState.SideEffects or {}
				sideState.SideEffects.MalevolentShrine = ev.Turns or 2
				setFieldBadges(side, sideState)
			end
		elseif ev.Kind == "DomainSlash" then
			patchActive(side, fs, { Hp = ev.Hp })
			setHp(cardFor(side, fs), ev.Hp, ev.MaxHp)
			popNumber(model, "-" .. ev.Amount, Color3.fromRGB(255, 42, 74))
			local hitModel = ev.Model or model
			if hitModel and not ev.Invocation then
				VfxController.PlayDomainSlash({ hitModel })
			end
		elseif ev.Kind == "DomainEnd" then
			local sideState = side and current.State[side]
			if sideState and sideState.SideEffects then
				sideState.SideEffects.MalevolentShrine = 0
				setFieldBadges(side, sideState)
			end
			VfxController.CloseDomain()
		elseif ev.Kind == "Heal" then
			local m = current.State[side].Team[ev.Slot]
			if m then
				m.Hp = ev.Hp
				if ev.Revived then
					m.Fainted = false
					m.Status = nil
				end
			end
			if ev.Active then
				local healSlot = ev.FieldSlot or 1
				setHp(cardFor(side, healSlot), ev.Hp, ev.MaxHp)
				if ev.Revived then
					setStatus(cardFor(side, healSlot), nil)
					StatusVfx.Clear(slotModelFor(side, healSlot))
				end
				popNumber(slotModelFor(side, healSlot), "+" .. ev.Amount, T.Palette.hpHigh)
			end
			if side == "Player" and ev.ItemId and currentRunHudData and currentRunHudData.RunItems and currentRunHudData.RunItems[ev.ItemId] then
				currentRunHudData.RunItems[ev.ItemId] = math.max(0, currentRunHudData.RunItems[ev.ItemId] - 1)
				if currentRunHudData.RunItems[ev.ItemId] <= 0 then
					currentRunHudData.RunItems[ev.ItemId] = nil
				end
				updateTowerRunHud(currentRunHudData)
			end
		elseif ev.Kind == "ItemUsed" then
			if side == "Player" and ev.ItemId and currentRunHudData and currentRunHudData.RunItems and currentRunHudData.RunItems[ev.ItemId] then
				currentRunHudData.RunItems[ev.ItemId] = math.max(0, currentRunHudData.RunItems[ev.ItemId] - 1)
				if currentRunHudData.RunItems[ev.ItemId] <= 0 then
					currentRunHudData.RunItems[ev.ItemId] = nil
				end
				updateTowerRunHud(currentRunHudData)
			end
		elseif ev.Kind == "Miss" then
			local targetSide = ev.TargetSide or (if side == "Player" then "Enemy" else "Player")
			local targetModel = slotModelFor(targetSide, ev.TargetFieldSlot or 1)
			popNumber(targetModel, "Errou", Color3.fromRGB(210, 210, 225))
		elseif ev.Kind == "Passive" then
			local tierCol = if ev.PassiveTier == "Secret"
				then Color3.fromRGB(245, 115, 255)
				elseif ev.PassiveTier == "Unique" then Color3.fromRGB(255, 206, 72)
				else Color3.fromRGB(115, 210, 255)
			local mActor = side and memberAt(current.State[side], fs)
			showPassiveBanner(side, mActor and mActor.Name or "", ev.PassiveName, ev.PassiveTier)
			popNumber(model, ev.PassiveName or "Passiva!", tierCol)
			if ev.PassiveTier == "Secret" then
				pcall(AwakeningVfx.PlayPassiveBurst, model, ev.PassiveId)
			end
			UI.play("click")
		elseif ev.Kind == "Protected" then
			popNumber(model, "Protegido!", T.Palette.teal)
		elseif ev.Kind == "FieldUpdate" then
			local sideState = side and current.State[side]
			if sideState then
				if ev.Hazards then
					sideState.Hazards = ev.Hazards
				end
				if ev.SideEffects then
					sideState.SideEffects = ev.SideEffects
				end
				setFieldBadges(side, sideState)
			end
		elseif ev.Kind == "Status" then
			patchActive(side, fs, { Status = ev.Status })
			setStatus(cardFor(side, fs), ev.Status)
			StatusVfx.Set(model, ev.Status)
			StatusVfx.PlayTick(model, ev.Status)
			if ev.Status == "Toxic" or ev.Severe == true then
				local mActor = side and memberAt(current.State[side], fs)
				local actorName = if mActor then mActor.Name else "Lutador"
				showStatusAlert("VENENO GRAVE!", actorName .. " sofre dano crescente a cada turno (1/16, 2/16, 3/16...)")
				popNumber(model, "VENENO GRAVE!", Color3.fromRGB(214, 78, 255))
				UI.play("error")
			end
		elseif ev.Kind == "StatusCured" then
			patchActive(side, fs, { Status = nil })
			setStatus(cardFor(side, fs), nil)
			StatusVfx.Clear(model)
		elseif ev.Kind == "StatStage" then
			local m = memberAt(current.State[side], fs)
			local prev = 0
			if m then
				m.Stages = m.Stages or {}
				prev = m.Stages[ev.Stat] or 0
				m.Stages[ev.Stat] = ev.Stage
				setStages(cardFor(side, fs), m.Stages, ev.Stat, false)
			end
			local popCol = if ev.Stage > prev then T.Palette.hpHigh elseif ev.Stage < prev then T.Palette.hpLow else T.Palette.onDark
			popNumber(model, formatStageText(ev.Stat, ev.Stage), popCol)
		elseif ev.Kind == "Faint" then
			patchActive(side, fs, { Hp = 0, Status = nil, Stages = {}, Fainted = true })
			setStatus(cardFor(side, fs), nil)
			setStages(cardFor(side, fs), nil, nil, true)
			StatusVfx.Clear(model)
			refreshSide(side, true)
		elseif ev.Kind == "ClearSlot" then
			local sideState = current.State[side]
			if sideState.ActiveSlots then
				sideState.ActiveSlots[fs] = 0
			end
			StatusVfx.Clear(model)
			setSlotModel(side, fs, nil)
			refreshSide(side, true)
		elseif ev.Kind == "Switch" then
			local sideState = current.State[side]
			if sideState.ActiveSlots then
				sideState.ActiveSlots[fs] = ev.ToIndex
			end
			if fs == 1 then
				sideState.Active = ev.ToIndex
			end
			if ev.Member then
				local old = sideState.Team[ev.ToIndex]
				if old and old.Moves and not ev.Member.Moves then
					ev.Member.Moves = old.Moves
				end
				if old and old.Uid and not ev.Member.Uid then
					ev.Member.Uid = old.Uid
				end
				sideState.Team[ev.ToIndex] = ev.Member
			end
			if ev.Model then
				if model and model ~= ev.Model then
					StatusVfx.Clear(model)
				end
				setSlotModel(side, fs, ev.Model)
				preloadModel(ev.Model)
				StatusVfx.Set(ev.Model, ev.Member and ev.Member.Status)
			end
			refreshSide(side, true)
		end
	end

	if data.State and (data.Await or data.AwaitReplacement) then
		current.State = data.State
		current.Awaiting = true
		if data.AwaitReplacement then
			beginReplacePrompt()
		else
			beginTurnPrompt()
		end
	end
end)

-- Relogio do turno (PvP)
task.spawn(function()
	while true do
		task.wait(0.2)
		local deadline = current and current.Deadline
		if deadline then
			local left = math.max(0, math.ceil(deadline - workspace:GetServerTimeNow()))
			timerLabel.Text = left .. " s"
			timerLabel.TextColor3 = if left <= 5 then T.Palette.hpLow else Color3.new(1, 1, 1)
			timerHolder.Visible = true
		else
			timerHolder.Visible = false
		end
	end
end)

BattleEnd.OnClientEvent:Connect(function(battleId, data)
	if not current or current.Id ~= battleId then
		return
	end
	current.Awaiting = false
	current.Deadline = nil
	showPage(nil)
	waitingHolder.Visible = false
	local endPrevReadyAt = tonumber(player:GetAttribute("PlazaReadyAt")) or 0
	if data.Result == "Cancelled" then
		closeBattle(data.ReturningToPlaza ~= false, endPrevReadyAt)
		return
	end
	local text = if data.Result == "Win" then "VIT\u{d3}RIA!" elseif data.Result == "Lose" then "DERROTA..." else "FIM DA BATALHA"
	if data.Reason == "Disconnect" then
		text ..= if data.Result == "Win" then "\nO advers\u{e1}rio saiu" else "\nVoc\u{ea} saiu da batalha"
	elseif data.Reason == "Forfeit" then
		text ..= if data.Result == "Win" then "\nO advers\u{e1}rio desistiu" else "\nVoc\u{ea} desistiu"
	end
	resultLabel.Text = text
	resultLabel.TextColor3 = if data.Result == "Win" then T.Palette.gold else Color3.fromRGB(230, 230, 240)
	resultLabel.Visible = true
	resultScale.Scale = 0.3
	TweenService:Create(resultScale, TweenInfo.new(0.45, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()
	UI.play(if data.Result == "Win" then "reward" else "close")
	local id = battleId
	if typeof(data.NextTransition) == "table" then
		-- Transicao continua (Torre/Ginasio): cobre a arena com cortina rapida e mantem a camera travada ate a proxima luta!
		local nextInfo = data.NextTransition
		task.delay(0.32, function()
			if current and current.Id == id then
				resultLabel.Visible = false
				showStageTransition(nextInfo)
			end
		end)
	else
		local closeDelay = math.max(0.4, tonumber(data.CloseDelay) or 3)
		local willReturn = data.ReturningToPlaza == true
		task.delay(closeDelay, function()
			if current and current.Id == id then
				closeBattle(willReturn, endPrevReadyAt)
			end
		end)
	end
end)

UI.preloadSounds()
