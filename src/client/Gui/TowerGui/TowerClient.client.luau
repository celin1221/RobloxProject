--[[
	TowerClient (Torre 1x1 & 2x2, Ginasios de Anime com Insignias e Modo Treino)
	- Aba TORRE: seletor 1x1 / 2x2 com progresso e placares da temporada do Infinito independentes.
	- Aba GINASIOS: Porta-Insignias + 3 Ginasios de Anime (mini-trilha de 3 lutas em 1x1 ou 2x2)
	  que concedem Insignias e desbloqueiam os respectivos banners no Portal de Invocacao.
	- Aba TREINO: simulador livre (1x1 ou 2x2, IA Facil/Medio/Dificil, Nivel 50 igualado ou Nivel Real)
	  sem alterar HP, PP, itens, XP ou gold do perfil.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local gui = script.Parent
local Remotes = ReplicatedStorage:WaitForChild("Remotes")
local Data = ReplicatedStorage:WaitForChild("Data")
local Characters = require(Data:WaitForChild("Characters"))
local Tower = require(Data:WaitForChild("Tower"))
local TowerRelics = require(Data:WaitForChild("TowerRelics"))
local Gyms = require(Data:WaitForChild("Gyms"))
local Items = require(Data:WaitForChild("Items"))
local AwakeningVfx = require(ReplicatedStorage:WaitForChild("AwakeningVfx"))
local UI = require(ReplicatedStorage:WaitForChild("UI"))
local T = UI.Theme

local MODE_COLOR = { Facil = "green", Medio = "orange", Dificil = "red", Infinito = "purple" }
local MODE_ICON = { Facil = "sword", Medio = "trophy", Dificil = "flag", Infinito = "sparkle" }

local canvas = UI.screen(gui)
gui.DisplayOrder = 8
local win = UI.window(canvas, {
	Name = "TowerWindow",
	Title = "TORRE",
	Icon = "tower",
	HeaderColor = "ribbonPurple",
	Size = UDim2.fromScale(0.94, 0.88),
	Aspect = 1.9,
	OnClose = function()
		Remotes.TowerClose:FireServer()
	end,
})
local body = win.Body
local msg = UI.text(body, "", {
	Name = "Message",
	Size = UDim2.fromScale(1, 0.065),
	Position = UDim2.fromScale(0, 0.935),
	Role = "Small",
	Color = "hpLow",
	AlignX = Enum.TextXAlignment.Left,
})
local content = UI.frame(body, { Name = "Content", Size = UDim2.fromScale(1, 0.78), Position = UDim2.fromScale(0, 0.14) })

-- Estado compartilhado da tela
local currentMainTab = "Torre"
local towerFormat = "1x1"
local gymFormat = "1x1"
local boardScope = "Server" -- "Server" | "Global"
local latestInfo = nil
local boardByFormat = { ["1x1"] = nil, ["2x2"] = nil, PvP1x1 = nil, PvP2x2 = nil }
local openTutorialForInfinito, showRunSummary

local practiceFormat = "1x1"
local practiceAI = "Medio"
local practiceLevel = "Equal50"

local function setError(text: string?)
	msg.TextColor3 = T.Palette.hpLow
	msg.Text = text or "N\u{e3}o foi poss\u{ed}vel iniciar."
	UI.play("error")
end

local function rewardText(m): string
	if m.Battles == nil then
		return string.format("%d+%d/andar Gold | Doces e Tokens | Ba\u{fa} a cada 10", m.GoldPerFloor or 150, m.GoldStepPerFloor or 15)
	end
	local parts = { m.Reward.Gold .. " gold" }
	for _, id in ipairs(m.Reward.Items) do
		local item = Items.Get(id)
		table.insert(parts, if item then item.Name else id)
	end
	if m.Reward.DailyGems then
		table.insert(parts, m.Reward.DailyGems .. " gemas/dia")
	end
	return table.concat(parts, ", ")
end

local function gymRewardText(gym, cleared: boolean): string
	if cleared then
		local r = gym.RepeatReward or {}
		return string.format("%d gold (revanche)", r.Gold or 150)
	end
	local r = gym.FirstReward or {}
	local parts = {}
	if r.Gold and r.Gold > 0 then
		table.insert(parts, r.Gold .. " gold")
	end
	if r.Gems and r.Gems > 0 then
		table.insert(parts, r.Gems .. " gemas")
	end
	for _, itemId in ipairs(r.Items or {}) do
		local item = Items.Get(itemId)
		table.insert(parts, if item then item.Name else itemId)
	end
	table.insert(parts, gym.BadgeName)
	return table.concat(parts, " + ")
end

--------------------------------------------------------------------
-- Paginas das 3 abas principais
--------------------------------------------------------------------
local torrePage = UI.frame(content, { Name = "Page_Torre", Size = UDim2.fromScale(1, 1), Visible = true })
local ginasiosPage = UI.frame(content, { Name = "Page_Ginasios", Size = UDim2.fromScale(1, 1), Visible = false })
local treinoPage = UI.frame(content, { Name = "Page_Treino", Size = UDim2.fromScale(1, 1), Visible = false })

local pages = {
	Torre = torrePage,
	Ginasios = ginasiosPage,
	Treino = treinoPage,
}

--------------------------------------------------------------------
-- ABA 1: TORRE (1x1 e 2x2 + Placar do Infinito separado)
--------------------------------------------------------------------
local leftCol = UI.frame(torrePage, { Name = "LeftCol", Size = UDim2.fromScale(0.64, 1) })
local towerFmtSelected
local fetchBoard
local refreshTowerView

local selectTowerFormat = UI.tabs(leftCol, {
	{ Id = "1x1", Text = "1x1 CL\u{c1}SSICO" },
	{ Id = "2x2", Text = "2x2 EM DUPLA" },
}, { Size = UDim2.fromScale(1, 0.14), MaxHeight = 44, MaxWidth = 0.486, ActiveColor = "orange" }, function(id)
	towerFormat = id
	msg.Text = ""
	if refreshTowerView then
		refreshTowerView()
	end
	if fetchBoard then
		fetchBoard(if boardScope == "PvP" then ("PvP" .. id) else id)
	end
end)
local towerFmtBar = leftCol:FindFirstChild("Tabs")

local modesScroll = UI.scroll(leftCol, { Name = "Modes", Size = UDim2.fromScale(1, 0.82), Gap = 0.03, Flat = true })
UI.fillBetween(modesScroll, towerFmtBar, nil, 8)

local modeRows = {}
for i, id in ipairs(Tower.Order) do
	local m = Tower.Modes[id]
	local modeColor = select(2, UI.pair(MODE_COLOR[id]))
	local row, face = UI.panel(modesScroll, {
		Name = "Row_" .. id,
		Size = UDim2.fromScale(1, 0),
		Aspect = 6.6,
		RowMax = 74,
		Color = "slot",
		Corner = 0.24,
		Shadow = false,
		StrokeColor = modeColor,
		StrokeMult = 1.35,
		LayoutOrder = i,
	})
	-- Medalhao circular com fundo animado para cada modo (estilo orbe tematico)
	UI.orb(face, MODE_ICON[id] or "sword", MODE_COLOR[id], {
		Name = "ModeOrb",
		Size = UDim2.fromScale(0.11, 0.72),
		Position = UDim2.fromScale(0.025, 0.5),
		AnchorPoint = Vector2.new(0, 0.5),
		ZIndex = face.ZIndex + 1,
	})

	UI.text(face, UI.upper(m.Name), {
		Name = "Name",
		Size = UDim2.fromScale(0.46, 0.36),
		Position = UDim2.fromScale(0.135, 0.08),
		Role = "Heading",
		Color = modeColor,
		AlignX = Enum.TextXAlignment.Left,
	})
	local infTokenPill, infTokenLbl = nil, nil
	if id == "Infinito" then
		infTokenPill, infTokenLbl = UI.pill(face, "tower_token", "gold", {
			Name = "InfTokensPill",
			Size = UDim2.fromScale(0.16, 0.30),
			Position = UDim2.fromScale(0.42, 0.09),
			Role = "Small",
			Visible = false,
		})
	end
	local infoLabel = UI.text(face, "", {
		Name = "Info",
		Size = UDim2.fromScale(0.56, 0.22),
		Position = UDim2.fromScale(0.135, 0.44),
		Role = "Small",
		Color = "inkSoft",
		AlignX = Enum.TextXAlignment.Left,
		StrokeMult = 0.4,
	})
	UI.icon(face, "trophy", { Size = UDim2.fromScale(0.036, 0.24), Position = UDim2.fromScale(0.135, 0.70) })
	UI.icon(face, "coin", { Size = UDim2.fromScale(0.036, 0.24), Position = UDim2.fromScale(0.175, 0.70) })
	UI.text(face, rewardText(m), {
		Name = "Reward",
		Size = UDim2.fromScale(0.50, 0.23),
		Position = UDim2.fromScale(0.22, 0.70),
		Role = "Small",
		Color = "gold",
		AlignX = Enum.TextXAlignment.Left,
		StrokeMult = 0.5,
	})
	local b = UI.button(face, {
		Name = "Enter_" .. id,
		Text = "ENTRAR",
		Color = MODE_COLOR[id],
		AnimatedBg = true,
		Corner = T.Corner.Pill,
		Size = UDim2.fromScale(0.25, 0.66),
		Position = UDim2.fromScale(0.975, 0.5),
		AnchorPoint = Vector2.new(1, 0.5),
		Role = "Body",
		OnClick = function()
			if not modeRows[id].Open then
				setError("Conclua o modo anterior na Torre " .. towerFormat .. " para desbloquear.")
				return
			end
			if id == "Infinito" and latestInfo and latestInfo.InfiniteTutorialSeen == false then
				local hasActive = if towerFormat == "2x2" then latestInfo.ActiveRun2x2 ~= nil else latestInfo.ActiveRun1x1 ~= nil
				if not hasActive and openTutorialForInfinito then
					openTutorialForInfinito()
					return
				end
			end
			msg.Text = ""
			local ok, err = Remotes.TowerStart:InvokeServer({ Kind = "Tower", Mode = id, Format = towerFormat })
			if ok then
				win.Close(true)
			else
				setError(err)
			end
		end,
	})
	local abandonBtn = nil
	if id == "Infinito" then
		abandonBtn = UI.button(face, {
			Name = "Abandon_" .. id,
			Text = "ENCERRAR",
			Color = "red",
			Corner = T.Corner.Pill,
			Size = UDim2.fromScale(0.14, 0.64),
			Position = UDim2.fromScale(0.715, 0.5),
			AnchorPoint = Vector2.new(1, 0.5),
			Role = "Small",
			Visible = false,
			OnClick = function()
				local ok, res = Remotes:WaitForChild("TowerRunAction"):InvokeServer({ Action = "Abandon", Format = towerFormat })
				if ok and typeof(res) == "table" then
					if showRunSummary then
						showRunSummary(res)
					end
					if fetchBoard then
						fetchBoard(towerFormat)
					end
				else
					setError(tostring(res or "Erro ao encerrar."))
				end
			end,
		})
	end
	-- Cadeado sobreposto no canto superior direito do botao ENTRAR bloqueado (fiel a arte TORRE)
	local lockIcon = UI.icon(b, "lock", {
		Name = "Lock",
		Size = UDim2.fromScale(0.32, 0.64),
		Position = UDim2.fromScale(1.02, -0.14),
		AnchorPoint = Vector2.new(0.65, 0.2),
		AspectAxis = Enum.DominantAxis.Height,
		ZIndex = b.ZIndex + 6,
		Visible = false,
	})
	modeRows[id] = { Button = b, Abandon = abandonBtn, Lock = lockIcon, Info = infoLabel, TokenPill = infTokenPill, TokenLbl = infTokenLbl, Open = false, Mode = m }
end

-- Placar da temporada do Infinito (painel rebaixado com medalhas 1o/2o/3o, igual a arte TORRE)
local board, boardFace = UI.panel(torrePage, {
	Name = "Board",
	Size = UDim2.fromScale(0.34, 1),
	Position = UDim2.fromScale(0.66, 0),
	Color = "slot",
	Corner = 0.06,
	Shadow = false,
	StrokeColor = Color3.fromRGB(78, 92, 168),
	StrokeMult = 0.95,
})
local boardTitle = UI.text(boardFace, "PLACAR DO INFINITO", {
	Name = "Title",
	Size = UDim2.fromScale(0.92, 0.14),
	Position = UDim2.fromScale(0.04, 0.025),
	Role = "Body",
	Color = "goldSoft",
	AlignX = Enum.TextXAlignment.Center,
	Wrap = true,
})
local bestLabel = UI.text(boardFace, "", {
	Name = "Best",
	Size = UDim2.fromScale(0.92, 0.08),
	Position = UDim2.fromScale(0.04, 0.175),
	Role = "Small",
	Color = "inkSoft",
	AlignX = Enum.TextXAlignment.Center,
	StrokeMult = 0.4,
})
local listBox = UI.scroll(boardFace, { Name = "List", Size = UDim2.fromScale(0.94, 0.48), Position = UDim2.fromScale(0.03, 0.48), Gap = 0.028, Flat = true })

local function makeMedalEntry(parent, i: number, leftText: string, rightText: string)
	local medalCol = if i == 1 then "lendario" elseif i == 2 then "silver" elseif i == 3 then "orange" else "panelAlt"
	local rowCol = if i <= 3 then "panelAlt" else "slot"
	local rowStroke = if i == 1 then T.GoldTrim elseif i == 2 then Color3.fromRGB(196, 206, 228) elseif i == 3 then Color3.fromRGB(224, 134, 58) else T.Outline
	local _, f = UI.panel(parent, {
		Name = "Entry" .. i,
		Size = UDim2.fromScale(1, 0),
		Aspect = 5.4,
		Color = rowCol,
		Corner = 0.28,
		Shadow = false,
		StrokeColor = rowStroke,
		StrokeMult = if i <= 3 then 0.85 else 0.65,
		LayoutOrder = i,
	})
	-- Medalha circular (1 Ouro, 2 Prata, 3 Bronze) a esquerda igual a arte TORRE
	local _, mface = UI.orb(f, nil, medalCol, {
		Name = "Medal",
		Size = UDim2.fromScale(0.16, 0.76),
		Position = UDim2.fromScale(0.03, 0.5),
		AnchorPoint = Vector2.new(0, 0.5),
		AnimatedBg = i <= 3,
		ZIndex = f.ZIndex + 1,
	})
	UI.text(mface, tostring(i), {
		Name = "Rank",
		Size = UDim2.fromScale(0.86, 0.86),
		Position = UDim2.fromScale(0.5, 0.5),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Role = "Small",
		ZIndex = mface.ZIndex + 2,
	})
	UI.text(f, leftText, { Name = "Name", Size = UDim2.fromScale(0.46, 0.72), Position = UDim2.fromScale(0.20, 0.14), Role = "Small", AlignX = Enum.TextXAlignment.Left })
	UI.text(f, rightText, { Name = "Floor", Size = UDim2.fromScale(0.30, 0.72), Position = UDim2.fromScale(0.95, 0.14), AnchorPoint = Vector2.new(1, 0), Role = "Small", Color = if i == 1 then "gold" else "onDark", AlignX = Enum.TextXAlignment.Right })
end

local function renderBoard()
	UI.clear(listBox)
	if boardScope == "PvP" then
		local pvpKey = "PvP" .. towerFormat
		local pvpData = boardByFormat[pvpKey]
		local me = pvpData and pvpData.MyPvP
		if me then
			boardTitle.Text = string.format("PVP %s \u{b7} %s (%d)", towerFormat, me.Tier or "Bronze", me.Rating or 1000)
			bestLabel.Text = string.format("Vit\u{f3}rias: %d \u{b7} B\u{f4}nus: %d/%d", me.Wins or 0, me.DailyRewards or 0, me.DailyCap or 3)
		else
			boardTitle.Text = "RANKING PVP " .. towerFormat
			bestLabel.Text = "Carregando patentes..."
		end
		local list = pvpData and (if #(pvpData.Global or {}) > 0 then pvpData.Global else pvpData.Server) or {}
		if #list == 0 then
			UI.text(listBox, "Ningu\u{e9}m no ranking PvP ainda.", {
				Name = "Empty",
				Size = UDim2.fromScale(1, 0),
				Aspect = 5.5,
				Role = "Small",
				Color = "inkSoft",
			})
			return
		end
		for i, e in ipairs(list) do
			makeMedalEntry(listBox, i, e.Name, string.format("%s %d", e.Tier or "", e.Rating or 1000))
		end
		return
	end

	local bData = boardByFormat[towerFormat]
	local list = bData and bData[boardScope] or {}
	if #list == 0 then
		UI.text(listBox, "Ningu\u{e9}m no placar " .. towerFormat .. " ainda.", {
			Name = "Empty",
			Size = UDim2.fromScale(1, 0),
			Aspect = 5.5,
			Role = "Small",
			Color = "inkSoft",
		})
		return
	end
	for i, e in ipairs(list) do
		makeMedalEntry(listBox, i, e.Name, "andar " .. e.Floor)
	end
end

local selectBoardScope = UI.tabs(boardFace, {
	{ Id = "Server", Text = "SERV." },
	{ Id = "Global", Text = "GLOBAL" },
	{ Id = "PvP", Text = "PVP" },
}, { Size = UDim2.fromScale(0.92, 0.16), Position = UDim2.fromScale(0.04, 0.295), MaxHeight = 44, MaxWidth = 0.315, ActiveColor = "purple" }, function(id)
	boardScope = id
	if id == "PvP" and fetchBoard then
		fetchBoard("PvP" .. towerFormat)
	end
	if refreshTowerView then
		refreshTowerView()
	else
		renderBoard()
	end
end)
UI.fillBetween(listBox, boardFace:FindFirstChild("Tabs"), nil, 8)

refreshTowerView = function()
	local slot = nil
	if latestInfo then
		slot = if towerFormat == "2x2" then latestInfo.Tower2x2 else latestInfo.Tower1x1
	end
	local unlocked = (slot and slot.Unlocked) or (latestInfo and latestInfo.Unlocked) or "Facil"
	local bestFloor = (slot and slot.BestFloor) or (latestInfo and latestInfo.BestFloor) or 0
	local seasonBest = (slot and slot.SeasonBest) or (latestInfo and latestInfo.SeasonBest) or 0

	if boardScope ~= "PvP" then
		if latestInfo and latestInfo.Season then
			local days = math.max(0, math.ceil(((latestInfo.SeasonEnd or 0) - (os.time() + (ReplicatedStorage:GetAttribute("RetentionOffset") or 0))) / 86400))
			boardTitle.Text = string.format("Infinito %s \u{b7} Temp. %s \u{b7} %d dia%s", towerFormat, tostring(latestInfo.Season), days, if days == 1 then "" else "s")
			bestLabel.Text = string.format("Temp.: %d \u{b7} Recorde %s: %d", seasonBest, towerFormat, bestFloor)
		else
			boardTitle.Text = "Placar do Infinito " .. towerFormat
			bestLabel.Text = string.format("Recorde %s: andar %d", towerFormat, bestFloor)
		end
	end

	local suffix2x2 = if towerFormat == "2x2" then " \u{b7} m\u{ed}n. 2 vivos" else ""
	local activeRun = if latestInfo then (if towerFormat == "2x2" then latestInfo.ActiveRun2x2 else latestInfo.ActiveRun1x1) else nil
	for id, r in pairs(modeRows) do
		local m = r.Mode
		if m.Battles then
			r.Info.Text = string.format("%d lutas \u{b7} %d/NPC \u{b7} nv. %d-%d \u{b7} sem cura%s", m.Battles, m.TeamSize, m.MinLevel, m.MaxLevel, suffix2x2)
		elseif activeRun then
			r.Info.Text = string.format("RUN ATIVA: Andar %d | %d Gold na Bolsa%s", activeRun.Floor or 1, activeRun.Gold or 0, suffix2x2)
		else
			r.Info.Text = string.format("Rogue-like | Rel\u{ed}quias a cada 5 | Chefe (4) a cada 10%s", suffix2x2)
		end
		if r.TokenPill and r.TokenLbl then
			local showTok = id == "Infinito" and activeRun ~= nil
			r.TokenPill.Visible = showTok
			if showTok then
				r.TokenLbl.Text = tostring(activeRun.Tokens or 0)
			end
		end
		local open = Tower.IsUnlocked(unlocked, id)
		r.Open = open
		local enterText = if (open and id == "Infinito" and activeRun) then ("ANDAR " .. tostring(activeRun.Floor or 1)) else "ENTRAR"
		UI.setText(r.Button, enterText)
		local lbl = r.Button.Face:FindFirstChild("Label")
		if lbl then
			lbl.Visible = true
		end
		UI.setDisabled(r.Button, not open, if id == "Infinito" and activeRun then "green" else MODE_COLOR[id])
		r.Lock.Visible = not open
		if r.Abandon then
			r.Abandon.Visible = open and activeRun ~= nil
		end
	end
	renderBoard()
end

fetchBoard = function(format: string)
	task.spawn(function()
		local ok, data = pcall(function()
			return Remotes.TowerBoard:InvokeServer(format)
		end)
		if ok and data then
			boardByFormat[format] = data
			if data.Info then
				latestInfo = data.Info
			end
			if (format == "PvP" or format == "PvP1x1" or format == "PvP2x2") and boardScope == "PvP" then
				renderBoard()
			elseif towerFormat == format then
				refreshTowerView()
			end
		end
	end)
end

--------------------------------------------------------------------
-- ABA 2: GINASIOS DE ANIME (Porta-Insignias + 3 Ginasios)
--------------------------------------------------------------------
local gymTopBar = UI.frame(ginasiosPage, { Name = "GymTopBar", Size = UDim2.fromScale(1, 0.16) })
UI.clampHeight(gymTopBar, 46, 56)

local gymFmtWrap = UI.frame(gymTopBar, { Name = "FmtWrap", Size = UDim2.fromScale(0.36, 1) })
local selectGymFormat = UI.tabs(gymFmtWrap, {
	{ Id = "1x1", Text = "1x1" },
	{ Id = "2x2", Text = "2x2" },
}, { Size = UDim2.fromScale(1, 1), MaxHeight = 52, MaxWidth = 0.49, ActiveColor = "orange" }, function(id)
	gymFormat = id
	msg.Text = ""
end)

local shelfPanel, shelfFace = UI.panel(gymTopBar, {
	Name = "BadgesShelf",
	Size = UDim2.fromScale(0.62, 1),
	Position = UDim2.fromScale(0.38, 0),
	Color = "slot",
	Corner = 0.24,
	Shadow = false,
})
local badgesTitle = UI.text(shelfFace, "INS\u{cd}GNIAS 0/" .. tostring(#Gyms.Order), {
	Name = "Title",
	Size = UDim2.fromScale(0.35, 0.78),
	Position = UDim2.fromScale(0.03, 0.11),
	Role = "Small",
	Color = "gold",
	AlignX = Enum.TextXAlignment.Left,
})
local badgesRow = UI.frame(shelfFace, { Name = "BadgesRow", Size = UDim2.fromScale(0.60, 0.86), Position = UDim2.fromScale(0.38, 0.07) })
do
	local hl = Instance.new("UIListLayout")
	hl.FillDirection = Enum.FillDirection.Horizontal
	hl.HorizontalAlignment = Enum.HorizontalAlignment.Right
	hl.VerticalAlignment = Enum.VerticalAlignment.Center
	hl.Padding = UDim.new(0.024, 0)
	hl.SortOrder = Enum.SortOrder.LayoutOrder
	hl.Parent = badgesRow
end

local badgeSlots = {}
for idx, gymId in ipairs(Gyms.Order) do
	local gym = Gyms.List[gymId]
	local slot, slotFace = UI.panel(badgesRow, {
		Name = "Badge_" .. gymId,
		Size = UDim2.fromScale(0.18, 1),
		Aspect = 1,
		AspectAxis = Enum.DominantAxis.Height,
		Color = "panelAlt",
		Corner = 0.5,
		Shadow = false,
		LayoutOrder = idx,
	})
	local stroke = UI.stroke(slotFace, T.Palette.grey, 1.1)
	local img = UI.icon(slotFace, gym.BadgeIcon, {
		Name = "Icon",
		Size = UDim2.fromScale(0.84, 0.84),
		Position = UDim2.fromScale(0.5, 0.5),
		AnchorPoint = Vector2.new(0.5, 0.5),
	})
	local lock = UI.icon(slotFace, "lock", {
		Name = "Lock",
		Size = UDim2.fromScale(0.45, 0.45),
		Position = UDim2.fromScale(0.86, 0.86),
		AnchorPoint = Vector2.new(1, 1),
		ZIndex = 3,
	})
	local tick = UI.icon(slotFace, "tick", {
		Name = "Tick",
		Size = UDim2.fromScale(0.45, 0.45),
		Position = UDim2.fromScale(0.92, 0.92),
		AnchorPoint = Vector2.new(1, 1),
		Visible = false,
		ZIndex = 3,
	})
	badgeSlots[gymId] = { Frame = slot, Stroke = stroke, Icon = img, Lock = lock, Tick = tick, Gym = gym }
end

local gymsScroll = UI.scroll(ginasiosPage, { Name = "GymsList", Size = UDim2.fromScale(1, 0.8), Gap = 0.032, Flat = true })
UI.fillBetween(gymsScroll, gymTopBar, nil, 8)

local gymCards = {}
for idx, gymId in ipairs(Gyms.Order) do
	local gym = Gyms.List[gymId]
	local gymColor = gym.Accent or select(2, UI.pair(gym.Color))
	local card, face = UI.panel(gymsScroll, {
		Name = "Gym_" .. gymId,
		Size = UDim2.fromScale(1, 0),
		Aspect = 6.8,
		RowMax = 84,
		Color = "panelAlt",
		Corner = 0.18,
		Shadow = false,
		StrokeColor = gymColor,
		StrokeMult = 0.85,
		LayoutOrder = idx,
	})

	-- Emblema da insignia a esquerda
	local emblem, emblemFace = UI.panel(face, {
		Name = "Emblem",
		Size = UDim2.fromScale(0.11, 0.82),
		Position = UDim2.fromScale(0.02, 0.5),
		AnchorPoint = Vector2.new(0, 0.5),
		Aspect = 1,
		AspectAxis = Enum.DominantAxis.Height,
		Color = "slot",
		Corner = 0.5,
		Shadow = false,
	})
	local emblemIcon = UI.icon(emblemFace, gym.BadgeIcon, {
		Name = "Badge",
		Size = UDim2.fromScale(0.86, 0.86),
		Position = UDim2.fromScale(0.5, 0.5),
		AnchorPoint = Vector2.new(0.5, 0.5),
	})

	-- Informacoes centrais
	UI.text(face, UI.upper(gym.Name), {
		Name = "Title",
		Size = UDim2.fromScale(0.42, 0.30),
		Position = UDim2.fromScale(0.145, 0.07),
		Role = "Heading",
		Color = gym.Accent or "onDark",
		AlignX = Enum.TextXAlignment.Left,
	})
	local statusChip = UI.chip(face, "TRANCADO", "grey", {
		Name = "BannerChip",
		Size = UDim2.fromScale(0.195, 0.25),
		Position = UDim2.fromScale(0.575, 0.09),
	})
	local firstLvl = gym.Stages[1] and gym.Stages[1].Level or 12
	local lastLvl = gym.Stages[#gym.Stages] and gym.Stages[#gym.Stages].Level or gym.RecommendedLevel
	UI.text(
		face,
		string.format("3 lutas (2 / 4 / 6) \u{b7} L\u{ed}der: %s \u{b7} Nv. %d a %d", gym.LeaderName, firstLvl, lastLvl),
		{
			Name = "Trail",
			Size = UDim2.fromScale(0.62, 0.24),
			Position = UDim2.fromScale(0.145, 0.40),
			Role = "Small",
			Color = "inkSoft",
			AlignX = Enum.TextXAlignment.Left,
			StrokeMult = 0.4,
		}
	)
	UI.icon(face, "trophy", { Size = UDim2.fromScale(0.032, 0.24), Position = UDim2.fromScale(0.145, 0.69) })
	local rewardLbl = UI.text(face, gymRewardText(gym, false), {
		Name = "Reward",
		Size = UDim2.fromScale(0.58, 0.24),
		Position = UDim2.fromScale(0.185, 0.69),
		Role = "Small",
		Color = "gold",
		AlignX = Enum.TextXAlignment.Left,
		StrokeMult = 0.45,
	})

	local challengeBtn = UI.button(face, {
		Name = "Challenge_" .. gymId,
		Text = "DESAFIAR",
		Color = gym.Color or "orange",
		Size = UDim2.fromScale(0.19, 0.68),
		Position = UDim2.fromScale(0.98, 0.5),
		AnchorPoint = Vector2.new(1, 0.5),
		Role = "Body",
		OnClick = function()
			msg.Text = ""
			local ok, err = Remotes.TowerStart:InvokeServer({ Kind = "Gym", GymId = gym.Id, Format = gymFormat })
			if ok then
				win.Close(true)
			else
				setError(err)
			end
		end,
	})

	gymCards[gymId] = {
		Gym = gym,
		EmblemIcon = emblemIcon,
		StatusChip = statusChip,
		RewardLabel = rewardLbl,
		Button = challengeBtn,
	}
end

local function refreshGymsView()
	local clearedMap = (latestInfo and latestInfo.GymsCleared) or {}
	local bannersMap = (latestInfo and latestInfo.UnlockedBanners) or {}
	local count = 0

	for _, gymId in ipairs(Gyms.Order) do
		local cleared = clearedMap[gymId] == true
		if cleared then
			count += 1
		end
		local slot = badgeSlots[gymId]
		if slot then
			slot.Icon.ImageColor3 = if cleared then Color3.new(1, 1, 1) else Color3.fromRGB(115, 115, 130)
			slot.Icon.ImageTransparency = if cleared then 0 else 0.55
			slot.Stroke.Color = if cleared then T.Palette.gold else T.Palette.grey
			slot.Lock.Visible = not cleared
			slot.Tick.Visible = cleared
		end

		local card = gymCards[gymId]
		if card then
			local unlocked, prevGym = Gyms.IsUnlocked(clearedMap, gymId)
			local bannerOpen = bannersMap[card.Gym.Anime] == true
			card.EmblemIcon.ImageColor3 = if cleared then Color3.new(1, 1, 1) elseif unlocked then Color3.fromRGB(165, 175, 200) else Color3.fromRGB(85, 88, 102)
			card.EmblemIcon.ImageTransparency = if cleared then 0 elseif unlocked then 0.25 else 0.65
			if not unlocked then
				local prevName = if prevGym then prevGym.Name else "Gin\u{e1}sio anterior"
				card.StatusChip.Face.Label.Text = "BLOQUEADO"
				UI.paint(card.StatusChip, "red")
				UI.setText(card.Button, "TRANCADO")
				UI.setDisabled(card.Button, true, "grey")
				card.RewardLabel.Text = "Ven\u{e7}a o " .. prevName .. " primeiro para liberar."
			elseif cleared then
				card.StatusChip.Face.Label.Text = "CONQUISTADO"
				UI.paint(card.StatusChip, "green")
				UI.setText(card.Button, "REVANCHE")
				UI.setDisabled(card.Button, false, card.Gym.Color or "orange")
				card.RewardLabel.Text = gymRewardText(card.Gym, cleared)
			elseif bannerOpen then
				card.StatusChip.Face.Label.Text = "BANNER ABERTO"
				UI.paint(card.StatusChip, "blue")
				UI.setText(card.Button, "DESAFIAR")
				UI.setDisabled(card.Button, false, card.Gym.Color or "orange")
				card.RewardLabel.Text = gymRewardText(card.Gym, cleared)
			else
				card.StatusChip.Face.Label.Text = "LIBERA BANNER"
				UI.paint(card.StatusChip, "orange")
				UI.setText(card.Button, "DESAFIAR")
				UI.setDisabled(card.Button, false, card.Gym.Color or "orange")
				card.RewardLabel.Text = gymRewardText(card.Gym, cleared)
			end
		end
	end
	badgesTitle.Text = string.format("INS\u{cd}GNIAS %d/%d", count, #Gyms.Order)
end

--------------------------------------------------------------------
-- ABA 3: MODO TREINO (Simulador livre 1x1 e 2x2)
--------------------------------------------------------------------
local startRow, startRowFace = UI.panel(treinoPage, {
	Name = "StartRow",
	Size = UDim2.fromScale(1, 0.18),
	Position = UDim2.fromScale(0, 1),
	AnchorPoint = Vector2.new(0, 1),
	Color = "slot",
	Corner = 0.22,
	Shadow = false,
	StrokeMult = 0.8,
})
UI.clampHeight(startRow, 52, 64)

local treinoScroll = UI.scroll(treinoPage, { Name = "TreinoScroll", Size = UDim2.fromScale(1, 0.78), Gap = 0.036, Flat = true })
UI.fillBetween(treinoScroll, nil, startRow, 10)

do
	local _, f = UI.panel(treinoScroll, {
		Name = "TreinoInfo",
		Size = UDim2.fromScale(1, 0),
		Aspect = 16,
		RowMax = 38,
		Color = "slot",
		Corner = 0.24,
		Shadow = false,
		StrokeMult = 0.75,
		LayoutOrder = 1,
	})
	UI.text(f, "Simulador livre: entra com HP e PP cheios, sem gastar itens e sem alterar seu time salvo. Ideal para testar combos 1x1 e 2x2!", {
		Name = "Desc",
		Size = UDim2.fromScale(0.95, 0.82),
		Position = UDim2.fromScale(0.025, 0.09),
		Role = "Small",
		Color = "inkSoft",
		StrokeMult = 0.4,
	})
end

local summaryLabel
local function updatePracticeSummary()
	if not summaryLabel then
		return
	end
	local aiText = if practiceAI == "Facil" then "IA F\u{e1}cil" elseif practiceAI == "Dificil" then "IA Dif\u{ed}cil" else "IA M\u{e9}dio"
	local lvlText = if practiceLevel == "Equal50" then "N\u{ed}vel 50 (PvP)" else "N\u{ed}vel Real"
	summaryLabel.Text = string.format("Treino %s \u{b7} %s \u{b7} %s \u{b7} Fuga livre", practiceFormat, lvlText, aiText)
end

local function makeOptionRow(order: number, label: string, choices: { { Id: string, Text: string } }, activeColor: string, onPick: (string) -> ())
	local _, f = UI.panel(treinoScroll, {
		Name = "Opt_" .. order,
		Size = UDim2.fromScale(1, 0),
		Aspect = 9.5,
		RowMax = 64,
		Color = "panelAlt",
		Corner = 0.2,
		Shadow = false,
		StrokeMult = 0.75,
		LayoutOrder = order,
	})
	UI.text(f, label, {
		Name = "Label",
		Size = UDim2.fromScale(0.23, 0.56),
		Position = UDim2.fromScale(0.03, 0.5),
		AnchorPoint = Vector2.new(0, 0.5),
		Role = "Body",
		Color = "gold",
		AlignX = Enum.TextXAlignment.Left,
	})
	local wrap = UI.frame(f, {
		Name = "Choices",
		Size = UDim2.fromScale(0.705, 0.68),
		Position = UDim2.fromScale(0.27, 0.5),
		AnchorPoint = Vector2.new(0, 0.5),
	})
	local maxW = math.min(0.48, (1 - 0.028 * (#choices - 1)) / #choices)
	local sel = UI.tabs(wrap, choices, {
		Size = UDim2.fromScale(1, 1),
		MaxHeight = 44,
		MaxWidth = maxW,
		ActiveColor = activeColor,
	}, function(id)
		onPick(id)
		updatePracticeSummary()
	end)
	return sel
end

local selectPracticeFmt = makeOptionRow(2, "FORMATO", {
	{ Id = "1x1", Text = "1x1 CL\u{c1}SSICO" },
	{ Id = "2x2", Text = "2x2 EM DUPLA" },
}, "orange", function(id)
	practiceFormat = id
end)

local selectPracticeLvl = makeOptionRow(3, "N\u{cd}VEL", {
	{ Id = "Equal50", Text = "NV. 50 (SIMULADOR PVP)" },
	{ Id = "Real", Text = "N\u{cd}VEL REAL" },
}, "blue", function(id)
	practiceLevel = id
end)

local selectPracticeAI = makeOptionRow(4, "DIFICULDADE", {
	{ Id = "Facil", Text = "F\u{c1}CIL" },
	{ Id = "Medio", Text = "M\u{c9}DIO" },
	{ Id = "Dificil", Text = "DIF\u{cd}CIL" },
}, "purple", function(id)
	practiceAI = id
end)

do
	summaryLabel = UI.text(startRowFace, "", {
		Name = "Summary",
		Size = UDim2.fromScale(0.62, 0.74),
		Position = UDim2.fromScale(0.03, 0.13),
		Role = "Body",
		Color = "onDark",
		AlignX = Enum.TextXAlignment.Left,
	})
	UI.button(startRowFace, {
		Name = "StartPractice",
		Text = "INICIAR TREINO",
		Icon = "sword",
		Layout = "row",
		Color = "green",
		Size = UDim2.fromScale(0.32, 0.74),
		Position = UDim2.fromScale(0.98, 0.5),
		AnchorPoint = Vector2.new(1, 0.5),
		Role = "Body",
		OnClick = function()
			msg.Text = ""
			local ok, err = Remotes.TowerStart:InvokeServer({
				Kind = "Practice",
				Format = practiceFormat,
				AI = practiceAI,
				LevelMode = practiceLevel,
			})
			if ok then
				win.Close(true)
			else
				setError(err)
			end
		end,
	})
end

--------------------------------------------------------------------
-- Barra de abas principais no topo
--------------------------------------------------------------------
local selectMainTab = UI.tabs(body, {
	{ Id = "Torre", Text = "TORRE", Icon = "tower" },
	{ Id = "Ginasios", Text = "GIN\u{c1}SIOS", Icon = "trophy" },
	{ Id = "Treino", Text = "TREINO", Icon = "sword" },
}, { Size = UDim2.fromScale(1, 0.12), MaxHeight = 48, MaxWidth = 0.32, ActiveColor = "purple" }, function(id)
	currentMainTab = id
	msg.Text = ""
	for pid, page in pairs(pages) do
		page.Visible = pid == id
	end
	if id == "Torre" then
		refreshTowerView()
		fetchBoard(towerFormat)
	elseif id == "Ginasios" then
		refreshGymsView()
	else
		updatePracticeSummary()
	end
end)
UI.fillBetween(content, body:FindFirstChild("Tabs"), msg, 8)

-- Inicializacao dos seletores internos
selectTowerFormat("1x1")
selectBoardScope("Server")
selectGymFormat("1x1")
selectPracticeFmt("1x1")
selectPracticeLvl("Equal50")
selectPracticeAI("Medio")
updatePracticeSummary()

local function applyInfo(info)
	if not info then
		return
	end
	latestInfo = info
	refreshTowerView()
	refreshGymsView()
end

local function open(info)
	if UI.inBattle() then
		return
	end
	msg.Text = ""
	applyInfo(info)
	win.Open()
	selectMainTab(currentMainTab)
	fetchBoard(towerFormat)
end

Remotes:WaitForChild("TowerOpen").OnClientEvent:Connect(open)

--------------------------------------------------------------------
-- Tutorial basico da 1a vez na Torre Infinita Rogue-like
--------------------------------------------------------------------
local tutWin = UI.window(canvas, {
	Name = "TowerTutorialWindow",
	Title = "COMO FUNCIONA A TORRE",
	Icon = "book",
	HeaderColor = "purple",
	Size = UDim2.fromScale(0.76, 0.72),
	Aspect = 1.65,
})
do
	local tb = tutWin.Body
	local tips = {
		{ "1. Sobreviv\u{ea}ncia", "HP, PP e status continuam entre TODOS os andares (sem cura autom\u{e1}tica, nem ap\u{f3}s Chefes de 4 inimigos). Gerencie suas Fichas!", "heart", "green" },
		{ "2. Escolha & Loja (a cada 5)", "Escolha 1 de 3 Rel\u{ed}quias e gaste Fichas da Torre em curas/PP usados na hora da compra (sem mochila em batalha).", "tower_token", "purple" },
		{ "3. Time Trancado na Run", "Seus her\u{f3}is ainda podem lutar em Raids e PvP, mas n\u{e3}o ganham XP nem evoluem fora da torre at\u{e9} encerrar a run.", "lock", "orange" },
		{ "4. Bolsa 100% Segura", "Todo Gold, Doces e Tokens ficam na Bolsa da Run e s\u{e3}o entregues 100% quando voc\u{ea} perder ou encerrar.", "gift", "gold" },
	}
	for idx, t in ipairs(tips) do
		local _, rf = UI.panel(tb, {
			Name = "Tip_" .. idx,
			Size = UDim2.fromScale(1, 0.17),
			Position = UDim2.fromScale(0, (idx - 1) * 0.19),
			Color = "panelAlt",
			Corner = 0.20,
			Shadow = false,
		})
		UI.icon(rf, t[3], { Size = UDim2.fromScale(0.08, 0.72), Position = UDim2.fromScale(0.02, 0.5), AnchorPoint = Vector2.new(0, 0.5), AspectAxis = Enum.DominantAxis.Height })
		UI.text(rf, t[1], { Name = "T", Size = UDim2.fromScale(0.86, 0.36), Position = UDim2.fromScale(0.11, 0.08), Role = "Body", Color = t[4], AlignX = Enum.TextXAlignment.Left })
		UI.text(rf, t[2], { Name = "D", Size = UDim2.fromScale(0.86, 0.48), Position = UDim2.fromScale(0.11, 0.46), Role = "Small", Color = "onDark", AlignX = Enum.TextXAlignment.Left, Wrap = true, StrokeMult = 0.35 })
	end
	UI.button(tb, {
		Name = "StartAfterTutorial",
		Text = "ENTENDI, COME\u{c7}AR!",
		Icon = "tick",
		Layout = "row",
		Color = "green",
		Size = UDim2.fromScale(0.46, 0.15),
		Position = UDim2.fromScale(0.5, 0.96),
		AnchorPoint = Vector2.new(0.5, 1),
		Role = "Body",
		OnClick = function()
			if latestInfo then
				latestInfo.InfiniteTutorialSeen = true
			end
			pcall(function()
				Remotes:WaitForChild("TowerTutorialSeen"):InvokeServer()
			end)
			tutWin.Close(true)
			local ok, err = Remotes.TowerStart:InvokeServer({ Kind = "Tower", Mode = "Infinito", Format = towerFormat })
			if ok then
				win.Close(true)
			else
				win.Open()
				setError(err)
			end
		end,
	})
end
openTutorialForInfinito = function()
	tutWin.Open()
end

--------------------------------------------------------------------
-- Resumo da Run Encerrada (100% da Bolsa entregue)
--------------------------------------------------------------------
local sumWin = UI.window(canvas, {
	Name = "RunSummaryWindow",
	Title = "FIM DA RUN",
	Icon = "trophy",
	HeaderColor = "gold",
	Size = UDim2.fromScale(0.68, 0.68),
	Aspect = 1.55,
})
local sumScroll = UI.scroll(sumWin.Body, { Name = "List", Size = UDim2.fromScale(1, 0.78), Position = UDim2.fromScale(0, 0), Gap = 0.03, Flat = true })
UI.button(sumWin.Body, {
	Name = "CloseSummary",
	Text = "FECHAR",
	Color = "green",
	Size = UDim2.fromScale(0.36, 0.14),
	Position = UDim2.fromScale(0.5, 0.96),
	AnchorPoint = Vector2.new(0.5, 1),
	Role = "Body",
	OnClick = function()
		sumWin.Close()
	end,
})

showRunSummary = function(payload)
	UI.clear(sumScroll)
	local cleared = tonumber(payload.FloorsCleared) or 0
	local reasonTxt = if payload.Reason == "Abandon" then "Run encerrada pelo jogador" else "Derrota na Torre Infinita"
	UI.text(sumScroll, string.format("%s (%s) | Andares vencidos: %d", reasonTxt, tostring(payload.Format or "1x1"), cleared), {
		Name = "Hdr", Size = UDim2.fromScale(1, 0), Aspect = 10, RowMax = 36, Role = "Body", Color = "gold", LayoutOrder = 1,
	})
	local items = payload.SummaryItems
	if typeof(items) == "table" and #items > 0 then
		for i, it in ipairs(items) do
			local _, rf = UI.panel(sumScroll, {
				Name = "Loot_" .. i, Size = UDim2.fromScale(1, 0), Aspect = 9, RowMax = 44, Color = it.Tone or "panelAlt", Corner = 0.22, Shadow = false, LayoutOrder = i + 1,
			})
			UI.icon(rf, it.Icon or "sparkle", {
				Name = "Icon",
				Size = UDim2.fromScale(0.08, 0.78),
				Position = UDim2.fromScale(0.025, 0.5),
				AnchorPoint = Vector2.new(0, 0.5),
				AspectAxis = Enum.DominantAxis.Height,
			})
			UI.text(rf, tostring(it.Label or ""), {
				Name = "T",
				Size = UDim2.fromScale(0.86, 0.8),
				Position = UDim2.fromScale(0.12, 0.1),
				Role = "Small",
				Color = "onDark",
				AlignX = Enum.TextXAlignment.Left,
				StrokeMult = 0.45,
			})
		end
	else
		local lines = payload.SummaryLines or {}
		if #lines == 0 then
			UI.text(sumScroll, "Nenhuma recompensa acumulada nesta run.", {
				Name = "Empty", Size = UDim2.fromScale(1, 0), Aspect = 10, RowMax = 32, Role = "Small", Color = "inkSoft", LayoutOrder = 2,
			})
		else
			for i, ln in ipairs(lines) do
				local _, rf = UI.panel(sumScroll, {
					Name = "Loot_" .. i, Size = UDim2.fromScale(1, 0), Aspect = 9, RowMax = 40, Color = "panelAlt", Corner = 0.22, Shadow = false, LayoutOrder = i + 1,
				})
				UI.text(rf, ln, { Name = "T", Size = UDim2.fromScale(0.94, 0.8), Position = UDim2.fromScale(0.03, 0.1), Role = "Small", Color = "onDark", AlignX = Enum.TextXAlignment.Left })
			end
		end
	end
	sumWin.Open()
end

--------------------------------------------------------------------
-- Tela da Escolha da Run (a cada 5 andares)
--------------------------------------------------------------------
local choiceWin = UI.window(canvas, {
	Name = "RunChoiceWindow",
	Title = "ESCOLHA DA RUN",
	Icon = "star",
	HeaderColor = "purple",
	Size = UDim2.fromScale(0.94, 0.88),
	Aspect = 1.9,
})
choiceWin.CloseButton.Visible = false

local cBody = choiceWin.Body
local cTop = UI.text(cBody, "", { Name = "Top", Size = UDim2.fromScale(0.68, 0.095), Position = UDim2.fromScale(0, 0), Role = "Body", Color = "gold", AlignX = Enum.TextXAlignment.Left })
local cTokPill, cTokLbl = UI.pill(cBody, "tower_token", "gold", {
	Name = "ChoiceTokenPill",
	Size = UDim2.fromScale(0.29, 0.095),
	Position = UDim2.fromScale(1, 0),
	AnchorPoint = Vector2.new(1, 0),
	Aspect = 4.2,
	Role = "Heading",
})
local cCardsBox = UI.frame(cBody, { Name = "Cards", Size = UDim2.fromScale(0.61, 0.61), Position = UDim2.fromScale(0, 0.115) })
local cSidePanel = UI.panel(cBody, { Name = "Side", Size = UDim2.fromScale(0.37, 0.725), Position = UDim2.fromScale(0.63, 0.115), Color = "slot", Corner = 0.08, Shadow = false })
local cSideScroll = UI.scroll(cSidePanel:FindFirstChild("Face"), { Name = "Scroll", Size = UDim2.fromScale(0.94, 0.94), Position = UDim2.fromScale(0.03, 0.03), Gap = 0.025, Flat = true })
local cMsg = UI.text(cBody, "", { Name = "Msg", Size = UDim2.fromScale(0.62, 0.07), Position = UDim2.fromScale(0, 0.74), Role = "Small", Color = "hpLow", AlignX = Enum.TextXAlignment.Left })

local cRerollBtn = UI.button(cBody, { Name = "RerollBtn", Text = "REROLL", Icon = "swap", Layout = "row", Color = "blue", Size = UDim2.fromScale(0.19, 0.11), Position = UDim2.fromScale(0, 0.86), Role = "Small" })
local cPauseBtn = UI.button(cBody, { Name = "PauseRunBtn", Text = "PAUSAR", Color = "grey", Size = UDim2.fromScale(0.16, 0.11), Position = UDim2.fromScale(0.205, 0.86), Role = "Small" })
local cAbandonBtn = UI.button(cBody, { Name = "AbandonBtn", Text = "ENCERRAR RUN", Color = "red", Size = UDim2.fromScale(0.22, 0.11), Position = UDim2.fromScale(0.38, 0.86), Role = "Small" })
local cContinueBtn = UI.button(cBody, { Name = "ContinueBtn", Text = "CONTINUAR", Icon = "arrow", Layout = "row", Color = "green", Size = UDim2.fromScale(0.36, 0.11), Position = UDim2.fromScale(1, 0.86), AnchorPoint = Vector2.new(1, 0), Role = "Body" })

local currentChoiceState = nil
local pendingEquipRelicId: string? = nil
local pendingShopBuy: any = nil
local choiceBusy = false

-- Tela de Equipe estilo Batalha (grade 3x2 com ViewportFrame 3D, barra de HP e status)
-- exibida ao escolher quem recebe Pocao/Item da Loja ou Reliquia Equipavel!
local RUN_STATUS_BADGE = {
	Burn = "QUE", Poison = "VEN", Toxic = "TOX", Paralysis = "PAR", Sleep = "SON", Freeze = "CON",
}
local teamPickOverlay, teamPickFace = UI.panel(cBody, {
	Name = "BattleTeamPicker",
	Size = UDim2.fromScale(1, 0.90),
	Position = UDim2.fromScale(0, 0.10),
	Color = "panel",
	Corner = 0.06,
	Visible = false,
	ZIndex = 12,
})
local teamPickTitle = UI.text(teamPickFace, "Usar em quem?", {
	Name = "Title",
	Size = UDim2.fromScale(0.74, 0.11),
	Position = UDim2.fromScale(0.03, 0.03),
	Role = "Heading",
	Color = "gold",
	AlignX = Enum.TextXAlignment.Left,
	ZIndex = 13,
})
local teamPickBack = UI.button(teamPickFace, {
	Name = "Back",
	Text = "VOLTAR",
	Color = "grey",
	Size = UDim2.fromScale(0.19, 0.11),
	Position = UDim2.fromScale(0.97, 0.03),
	AnchorPoint = Vector2.new(1, 0),
	Corner = 0.3,
	Role = "Body",
	ZIndex = 13,
})
local teamPickGrid = UI.frame(teamPickFace, {
	Name = "Team",
	Size = UDim2.fromScale(0.94, 0.80),
	Position = UDim2.fromScale(0.03, 0.17),
	ZIndex = 13,
})

local pickButtons = {}
local pickPreviews = {}
local pickCallbacks = {}

local function framePickModel(view: ViewportFrame, model: Model)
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

local function clearPickPreview(index: number)
	local entry = pickPreviews[index]
	if not entry then
		return
	end
	if entry.Model then
		entry.Model:Destroy()
	end
	if entry.View then
		entry.View:Destroy()
	end
	pickPreviews[index] = nil
end

local function setPickPreview(index: number, box: Frame, charId: string?, awakened: boolean)
	local def = if charId then Characters.Get(charId) else nil
	if not def then
		clearPickPreview(index)
		return
	end
	local key = def.ModelName .. "|" .. tostring(awakened)
	local cur = pickPreviews[index]
	if cur and cur.Key == key and cur.Model and cur.View then
		return
	end
	clearPickPreview(index)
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
	local framing = framePickModel(view, clone)
	local pos = framing.Target + framing.Front * framing.Dist + Vector3.new(0, framing.Lift, 0)
	framing.Cam.CFrame = CFrame.lookAt(pos, framing.Target)
	pickPreviews[index] = { Key = key, View = view, Model = clone, Framing = framing }
end

for i = 1, 6 do
	local col, row = (i - 1) % 3, (i - 1) // 3
	local b, face = UI.button(teamPickGrid, {
		Name = "PickMember" .. i,
		Color = "panelAlt",
		Size = UDim2.fromScale(0.315, 0.46),
		Position = UDim2.fromScale(col * 0.3425, row * 0.53),
		Corner = 0.14,
		ZIndex = 14,
	})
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

	UI.text(face, "", { Name = "MemberName", Size = UDim2.fromScale(0.56, 0.24), Position = UDim2.fromScale(0.41, 0.06), Role = "Body", AlignX = Enum.TextXAlignment.Left, ZIndex = face.ZIndex + 1 })
	UI.text(face, "", { Name = "Level", Size = UDim2.fromScale(0.56, 0.17), Position = UDim2.fromScale(0.41, 0.29), Role = "Small", Color = "gold", AlignX = Enum.TextXAlignment.Left, ZIndex = face.ZIndex + 1 })
	UI.bar(face, { Name = "Hp", Size = UDim2.fromScale(0.55, 0.14), Position = UDim2.fromScale(0.41, 0.50), FillColor = "hpHigh", ZIndex = face.ZIndex + 1 })
	UI.text(face, "", { Name = "Info", Size = UDim2.fromScale(0.56, 0.22), Position = UDim2.fromScale(0.41, 0.68), Role = "Small", AlignX = Enum.TextXAlignment.Left, ZIndex = face.ZIndex + 1 })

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

	b.Activated:Connect(function()
		local cb = pickCallbacks[i]
		if cb then
			cb()
		end
	end)
	pickButtons[i] = b
end

RunService.RenderStepped:Connect(function()
	if not teamPickOverlay.Visible then
		return
	end
	local angle = math.sin(os.clock() * 0.9) * 0.42
	for i = 1, 6 do
		local entry = pickPreviews[i]
		if entry and entry.Framing then
			local f = entry.Framing
			local dir = (CFrame.fromAxisAngle(Vector3.yAxis, angle) * f.Front)
			local pos = f.Target + dir * f.Dist + Vector3.new(0, f.Lift, 0)
			f.Cam.CFrame = CFrame.lookAt(pos, f.Target)
		end
	end
end)

local function pickHpColor(ratio: number)
	return if ratio > 0.5 then "hpHigh" elseif ratio > 0.25 then "hpMid" else "hpLow"
end

local function invokeChoiceAction(req)
	if choiceBusy then
		return nil
	end
	choiceBusy = true
	local ok, res = Remotes:WaitForChild("TowerRunAction"):InvokeServer(req)
	choiceBusy = false
	if not ok then
		cMsg.TextColor3 = T.Palette.hpLow
		cMsg.Text = tostring(res or "Erro.")
		UI.play("error")
		return nil
	end
	UI.play("click")
	cMsg.Text = ""
	return res
end

local renderChoiceState
renderChoiceState = function(payload)
	currentChoiceState = payload
	local run = payload.Run or {}
	cTop.Text = string.format("Andar %d vencido!  |  Pr\u{f3}ximo: Andar %d (%s)",
		tonumber(payload.ClearedFloor) or 5, tonumber(payload.NextFloor) or 6, tostring(run.BiomeName or ""))
	cTokLbl.Text = tostring(tonumber(run.Tokens) or 0) .. " Fichas"
	if typeof(payload.ShopMessage) == "string" and payload.ShopMessage ~= "" then
		cMsg.TextColor3 = T.Palette.hpHigh
		cMsg.Text = payload.ShopMessage
	end

	UI.clear(cCardsBox)
	local showTeamPicker = (pendingEquipRelicId ~= nil) or (pendingShopBuy ~= nil)
	teamPickOverlay.Visible = showTeamPicker
	cCardsBox.Visible = not showTeamPicker
	cSidePanel.Visible = not showTeamPicker
	if showTeamPicker then
		table.clear(pickCallbacks)
		local isEquipMode = pendingEquipRelicId ~= nil
		local sDef = pendingShopBuy
		if isEquipMode then
			local rDef = TowerRelics.Get(pendingEquipRelicId)
			teamPickTitle.Text = "Equipar " .. (rDef and rDef.Name or "Rel\u{ed}quia") .. " em quem? (m\u{e1}x. 2)"
		else
			teamPickTitle.Text = string.format("Usar %s (%d Fichas) em quem?", sDef.Name, sDef.Cost or 0)
		end
		local members = run.Members or {}
		for i = 1, 6 do
			local btn = pickButtons[i]
			local mem = members[i]
			btn.Visible = mem ~= nil
			if mem then
				local face = btn.Face
				local maxH = math.max(1, tonumber(mem.MaxHp) or 1)
				local curH = if mem.Hp == nil then maxH else math.max(0, tonumber(mem.Hp) or 0)
				local ratio = math.clamp(curH / maxH, 0, 1)
				local isDead = curH <= 0
				local eqCnt = #(mem.Equipped or {})
				local eqFull = eqCnt >= TowerRelics.MaxEquippedPerMember
				local stShort = mem.Status and RUN_STATUS_BADGE[mem.Status]

				local color = if isDead then "red" elseif (isEquipMode and eqFull) then "grey" else "panelAlt"
				UI.paint(btn, color)
				face.MemberName.Text = mem.Name
				face.Level.Text = string.format("Nv. %d%s", mem.Level or 1, if eqCnt > 0 then string.format("  ·  %d/2 itens", eqCnt) else "")
				UI.setBar(face.Hp, ratio, pickHpColor(ratio), true)
				local infoTxt = if isDead then "DERROTADO" else string.format("HP %d/%d", curH, maxH)
				if stShort then
					infoTxt ..= "  " .. stShort
				end
				if mem.HasLowPp then
					infoTxt ..= "  PP!"
				end
				face.Info.Text = infoTxt

				local modelBox = face:FindFirstChild("ModelBox")
				if modelBox and modelBox:IsA("Frame") then
					setPickPreview(i, modelBox, mem.CharacterId, mem.Awakened == true)
				end
				local deadOverlay = face:FindFirstChild("DeadOverlay")
				if deadOverlay and deadOverlay:IsA("Frame") then
					deadOverlay.Visible = isDead
					local tagFrame = deadOverlay:FindFirstChild("Tag")
					local txt = tagFrame and tagFrame:FindFirstChild("Text")
					if txt and txt:IsA("TextLabel") then
						txt.Text = if (not isEquipMode and sDef and sDef.Kind == "Revive") then "DERROTADO - REVIVER" else "DERROTADO"
					end
				end

				pickCallbacks[i] = function()
					if isEquipMode then
						if eqFull then
							cMsg.TextColor3 = T.Palette.hpLow
							cMsg.Text = mem.Name .. " j\u{e1} est\u{e1} com 2 itens equipados."
							UI.play("error")
							return
						end
						local rId = pendingEquipRelicId
						pendingEquipRelicId = nil
						local res = invokeChoiceAction({ Action = "PickRelic", Format = payload.Format, RelicId = rId, TargetUid = mem.Uid })
						if res then
							renderChoiceState(res)
						else
							renderChoiceState(currentChoiceState)
						end
					else
						local shopId = sDef.Id
						pendingShopBuy = nil
						local res = invokeChoiceAction({ Action = "BuyShop", Format = payload.Format, ShopId = shopId, TargetUid = mem.Uid })
						if res then
							UI.play("purchase")
							renderChoiceState(res)
						else
							renderChoiceState(currentChoiceState)
						end
					end
				end
			else
				clearPickPreview(i)
			end
		end
	else
		local offers = payload.Offers or {}
		local n = math.max(1, #offers)
		local gap = 0.03
		local cw = (1 - gap * (n - 1)) / n
		for i, off in ipairs(offers) do
			local rTone = TowerRelics.RarityColor[off.Rarity] or "panelAlt"
			local isChosen = payload.Picked == true and payload.PickedRelicId == off.Id
			local card, cface = UI.panel(cCardsBox, {
				Name = "RelicCard_" .. off.Id,
				Class = "TextButton",
				Size = UDim2.fromScale(cw, 1),
				Position = UDim2.fromScale((i - 1) * (cw + gap), 0),
				Color = if isChosen then "green" elseif payload.Picked then "slot" else "panelAlt",
				Corner = 0.10,
				StrokeColor = if isChosen then T.Palette.gold else select(2, UI.pair(rTone)),
				StrokeMult = if isChosen then 2.0 else 1.4,
			})
			UI.chip(cface, if isChosen then "ESCOLHIDA" else string.upper(off.RarityName or off.Rarity), if isChosen then "gold" else rTone, { Name = "Rar", Size = UDim2.fromScale(0.86, 0.11), Position = UDim2.fromScale(0.5, 0.05), AnchorPoint = Vector2.new(0.5, 0) })
			UI.icon(cface, off.Icon or "star", { Name = "Icon", Size = UDim2.fromScale(0.36, 0.24), Position = UDim2.fromScale(0.5, 0.22), AnchorPoint = Vector2.new(0.5, 0), AspectAxis = Enum.DominantAxis.Height })
			UI.text(cface, off.Name, { Name = "Title", Size = UDim2.fromScale(0.92, 0.14), Position = UDim2.fromScale(0.04, 0.47), Role = "Body", Color = "gold" })
			UI.text(cface, string.format("[%s] %d/%d", off.CategoryLabel, off.CurrentStacks or 0, off.MaxStacks or 1), { Name = "Cat", Size = UDim2.fromScale(0.92, 0.08), Position = UDim2.fromScale(0.04, 0.61), Role = "Small", Color = "inkSoft" })
			UI.text(cface, off.Desc, { Name = "Desc", Size = UDim2.fromScale(0.90, 0.26), Position = UDim2.fromScale(0.05, 0.70), Role = "Small", Color = "onDark", Wrap = true, StrokeMult = 0.35 })

			card.Activated:Connect(function()
				if payload.Picked then
					return
				end
				if off.Category == "Equip" then
					pendingShopBuy = nil
					pendingEquipRelicId = off.Id
					renderChoiceState(currentChoiceState)
					return
				end
				local res = invokeChoiceAction({ Action = "PickRelic", Format = payload.Format, RelicId = off.Id })
				if res then
					renderChoiceState(res)
				end
			end)
		end
	end

	-- Lateral: Loja de Uso Imediato + Ordem do Time (sem Desafio Elite e Pactos)
	UI.clear(cSideScroll)
	local ord = 0
	local function addHdr(txt, col)
		ord += 1
		UI.text(cSideScroll, txt, { Name = "H_" .. ord, Size = UDim2.fromScale(1, 0), Aspect = 8.4, RowMax = 34, Role = "Body", Color = col or "gold", AlignX = Enum.TextXAlignment.Left, LayoutOrder = ord })
	end

	addHdr("LOJA · " .. tostring(run.Tokens or 0) .. " FICHAS", "gold")
	for _, sItem in ipairs(payload.Shop or {}) do
		ord += 1
		local canBuy = (run.Tokens or 0) >= sItem.Cost
		UI.button(cSideScroll, {
			Name = "Shop_" .. sItem.Id,
			Text = string.format("%s · %d Fichas", sItem.Name, sItem.Cost),
			Icon = "tower_token",
			Layout = "row",
			Color = if canBuy then (if sItem.Target == "Team" then "green" elseif sItem.Kind == "FullRestore" then "purple" else "teal") else "grey",
			Size = UDim2.fromScale(1, 0),
			Aspect = 5.4,
			RowMax = 52,
			Role = "Body",
			LayoutOrder = ord,
			OnClick = function()
				if not canBuy then
					cMsg.TextColor3 = T.Palette.hpLow
					cMsg.Text = "Fichas insuficientes (" .. tostring(sItem.Cost) .. " necess\u{e1}rias)."
					UI.play("error")
					return
				end
				if sItem.Target == "Team" then
					local res = invokeChoiceAction({ Action = "BuyShop", Format = payload.Format, ShopId = sItem.Id })
					if res then
						UI.play("purchase")
						renderChoiceState(res)
					end
				else
					pendingEquipRelicId = nil
					pendingShopBuy = sItem
					renderChoiceState(currentChoiceState)
				end
			end,
		})
	end

	addHdr("ORDEM DO TIME (SUBIR POSI\u{c7}\u{c3}O)", "inkSoft")
	for idx, mem in ipairs(run.Members or {}) do
		ord += 1
		local maxH = tonumber(mem.MaxHp)
		local hpTxt = if mem.Hp == 0 then "KO"
			elseif mem.Hp == nil then (if maxH then (maxH .. "/" .. maxH) else "100%")
			else (if maxH then (tostring(mem.Hp) .. "/" .. maxH) else tostring(mem.Hp))
		UI.button(cSideScroll, {
			Name = "Ord_" .. idx,
			Text = string.format("%d. %s (%s)", idx, mem.Name, hpTxt),
			Color = if idx == 1 then "panelAlt" else "slot",
			Size = UDim2.fromScale(1, 0),
			Aspect = 9,
			RowMax = 34,
			Role = "Small",
			LayoutOrder = ord,
			OnClick = function()
				if idx > 1 then
					local res = invokeChoiceAction({ Action = "SwapOrder", Format = payload.Format, IndexA = idx, IndexB = idx - 1 })
					if res then
						renderChoiceState(res)
					end
				end
			end,
		})
	end

	local rerollCost = tonumber(payload.RerollCost) or 0
	local rerollTxt = if (payload.FreeRerolls or 0) > 0 then "REROLL (GR\u{c1}TIS)" else string.format("REROLL (%d FICHAS)", rerollCost)
	UI.setText(cRerollBtn, rerollTxt)
	UI.setDisabled(cRerollBtn, payload.Picked == true or ((payload.FreeRerolls or 0) <= 0 and (run.Tokens or 0) < rerollCost), "blue")
	UI.setText(cContinueBtn, "CONTINUAR (ANDAR " .. tostring(payload.NextFloor or 1) .. ")")
	UI.setDisabled(cContinueBtn, payload.Picked ~= true, "green")
	choiceWin.Open()
end

teamPickBack.Activated:Connect(function()
	pendingEquipRelicId = nil
	pendingShopBuy = nil
	if currentChoiceState then
		renderChoiceState(currentChoiceState)
	end
end)

cRerollBtn.Activated:Connect(function()
	if not currentChoiceState then
		return
	end
	local res = invokeChoiceAction({ Action = "Reroll", Format = currentChoiceState.Format })
	if res then
		renderChoiceState(res)
	end
end)

local function triggerPlazaCurtain(prevReadyAt: number?)
	local pgRef = player:FindFirstChildOfClass("PlayerGui")
	if pgRef then
		pgRef:SetAttribute("PlazaCurtainPrevReadyAt", prevReadyAt or (tonumber(player:GetAttribute("PlazaReadyAt")) or 0))
		pgRef:SetAttribute("PlazaCurtainTrigger", (tonumber(pgRef:GetAttribute("PlazaCurtainTrigger")) or 0) + 1)
	end
end

cPauseBtn.Activated:Connect(function()
	if not currentChoiceState then
		return
	end
	local prevReadyAt = tonumber(player:GetAttribute("PlazaReadyAt")) or 0
	local res = invokeChoiceAction({ Action = "Pause", Format = currentChoiceState.Format })
	if res then
		choiceWin.Close(true)
		triggerPlazaCurtain(prevReadyAt)
	end
end)

cAbandonBtn.Activated:Connect(function()
	if not currentChoiceState then
		return
	end
	local prevReadyAt = tonumber(player:GetAttribute("PlazaReadyAt")) or 0
	local res = invokeChoiceAction({ Action = "Abandon", Format = currentChoiceState.Format })
	if res then
		choiceWin.Close(true)
		triggerPlazaCurtain(prevReadyAt)
		showRunSummary(res)
	end
end)

cContinueBtn.Activated:Connect(function()
	if not currentChoiceState then
		return
	end
	local res = invokeChoiceAction({ Action = "Continue", Format = currentChoiceState.Format })
	if res then
		choiceWin.Close(true)
	end
end)

--------------------------------------------------------------------
-- Tela de Evento da Run (Etapa 2: Fonte, Mercador, Altar, Bau)
--------------------------------------------------------------------
local eventWin = UI.window(canvas, {
	Name = "RunEventWindow",
	Title = "EVENTO DA TORRE",
	Icon = "sparkle",
	HeaderColor = "purple",
	Size = UDim2.fromScale(0.74, 0.72),
	Aspect = 1.65,
})
eventWin.CloseButton.Visible = false
local evBody = eventWin.Body
local evHeader = UI.text(evBody, "", { Name = "Hdr", Size = UDim2.fromScale(0.68, 0.11), Position = UDim2.fromScale(0, 0), Role = "Heading", Color = "gold", AlignX = Enum.TextXAlignment.Left })
local evTokPill, evTokLbl = UI.pill(evBody, "tower_token", "gold", {
	Name = "EventTokenPill",
	Size = UDim2.fromScale(0.29, 0.11),
	Position = UDim2.fromScale(1, 0),
	AnchorPoint = Vector2.new(1, 0),
	Aspect = 3.8,
	Role = "Heading",
})
local evDesc = UI.text(evBody, "", { Name = "Desc", Size = UDim2.fromScale(1, 0.16), Position = UDim2.fromScale(0, 0.11), Role = "Body", Color = "onDark", AlignX = Enum.TextXAlignment.Left, Wrap = true, StrokeMult = 0.35 })
local evExtraScroll = UI.scroll(evBody, { Name = "Extra", Size = UDim2.fromScale(1, 0.46), Position = UDim2.fromScale(0, 0.29), Gap = 0.03, Flat = true })
local evMsg = UI.text(evBody, "", { Name = "Msg", Size = UDim2.fromScale(1, 0.07), Position = UDim2.fromScale(0, 0.77), Role = "Small", Color = "hpLow", AlignX = Enum.TextXAlignment.Left })
local evPauseBtn = UI.button(evBody, { Name = "PauseEventBtn", Text = "PAUSAR", Color = "slot", Size = UDim2.fromScale(0.18, 0.13), Position = UDim2.fromScale(0, 0.86), Role = "Small" })
local evSkipBtn = UI.button(evBody, { Name = "SkipEventBtn", Text = "IGNORAR", Color = "grey", Size = UDim2.fromScale(0.24, 0.13), Position = UDim2.fromScale(0.20, 0.86), Role = "Small" })
local evAcceptBtn = UI.button(evBody, { Name = "AcceptEventBtn", Text = "ACEITAR", Icon = "tick", Layout = "row", Color = "green", Size = UDim2.fromScale(0.53, 0.13), Position = UDim2.fromScale(1, 0.86), AnchorPoint = Vector2.new(1, 0), Role = "Body" })

local currentEventPayload = nil
local selectedSacrificeRelicId: string? = nil
local altarButtons: { [string]: TextButton } = {}

local function renderEventState(payload)
	currentEventPayload = payload
	selectedSacrificeRelicId = nil
	table.clear(altarButtons)
	evMsg.Text = ""
	local ev = payload.Event or {}
	evHeader.Text = string.format("Andar %d  |  %s", tonumber(payload.Floor) or 1, tostring(ev.Name or "Evento"))
	evTokLbl.Text = tostring(tonumber(payload.Tokens) or 0) .. " Fichas"
	evDesc.Text = tostring(ev.Desc or "")
	UI.clear(evExtraScroll)

	if ev.Id == "MercadorAmbulante" and payload.OfferRelic then
		local off = payload.OfferRelic
		local _, f = UI.panel(evExtraScroll, { Name = "OfferCard", Size = UDim2.fromScale(1, 0), Aspect = 5.5, RowMax = 76, Color = "panelAlt", Corner = 0.20, Shadow = false, LayoutOrder = 1 })
		UI.icon(f, off.Icon or "star", { Size = UDim2.fromScale(0.10, 0.72), Position = UDim2.fromScale(0.02, 0.5), AnchorPoint = Vector2.new(0, 0.5), AspectAxis = Enum.DominantAxis.Height })
		UI.text(f, string.format("%s (%s)", off.Name, off.Rarity or "Rara"), { Name = "T", Size = UDim2.fromScale(0.84, 0.40), Position = UDim2.fromScale(0.14, 0.08), Role = "Body", Color = "gold", AlignX = Enum.TextXAlignment.Left })
		UI.text(f, off.Desc or "", { Name = "D", Size = UDim2.fromScale(0.84, 0.44), Position = UDim2.fromScale(0.14, 0.48), Role = "Small", Color = "onDark", AlignX = Enum.TextXAlignment.Left, Wrap = true })
		UI.setDisabled(evAcceptBtn, (payload.Tokens or 0) < (TowerRelics.MerchantCost or 8), "teal")
	elseif ev.Id == "AltarMisterioso" then
		local ups = payload.Upgradeables or {}
		for idx, u in ipairs(ups) do
			local btn = UI.button(evExtraScroll, {
				Name = "AltarPick_" .. u.Id,
				Text = string.format("Trocar %s (%s -> %s)", u.Name, u.Rarity, u.NextRarity),
				Color = "panelAlt",
				Size = UDim2.fromScale(1, 0),
				Aspect = 8.5,
				RowMax = 42,
				Role = "Small",
				LayoutOrder = idx,
				OnClick = function()
					selectedSacrificeRelicId = u.Id
					for otherId, ob in pairs(altarButtons) do
						UI.paint(ob, if otherId == u.Id then "green" else "panelAlt")
					end
					evMsg.TextColor3 = T.Palette.gold
					evMsg.Text = "Selecionada: " .. u.Name .. ". Clique em ACEITAR para trocar!"
				end,
			})
			altarButtons[u.Id] = btn
		end
		UI.setDisabled(evAcceptBtn, #ups == 0, "purple")
	else
		UI.setDisabled(evAcceptBtn, false, ev.Color or "green")
	end

	UI.setText(evAcceptBtn, tostring(ev.AcceptText or "ACEITAR"))
	eventWin.Open()
end

local function invokeEventAction(req)
	if choiceBusy then
		return nil
	end
	choiceBusy = true
	local ok, res = Remotes:WaitForChild("TowerRunAction"):InvokeServer(req)
	choiceBusy = false
	if not ok then
		evMsg.TextColor3 = T.Palette.hpLow
		evMsg.Text = tostring(res or "Erro no evento.")
		UI.play("error")
		return nil
	end
	UI.play("click")
	evMsg.Text = ""
	return res
end

evPauseBtn.Activated:Connect(function()
	if not currentEventPayload then
		return
	end
	local prevReadyAt = tonumber(player:GetAttribute("PlazaReadyAt")) or 0
	local res = invokeEventAction({ Action = "Pause", Format = currentEventPayload.Format })
	if res then
		eventWin.Close(true)
		triggerPlazaCurtain(prevReadyAt)
	end
end)

evSkipBtn.Activated:Connect(function()
	if not currentEventPayload then
		return
	end
	local res = invokeEventAction({ Action = "ResolveEvent", Format = currentEventPayload.Format, Accept = false })
	if res then
		eventWin.Close(true)
	end
end)

evAcceptBtn.Activated:Connect(function()
	if not currentEventPayload then
		return
	end
	local ev = currentEventPayload.Event or {}
	if ev.Id == "AltarMisterioso" and not selectedSacrificeRelicId then
		evMsg.TextColor3 = T.Palette.hpLow
		evMsg.Text = "Selecione primeiro qual Rel\u{ed}quia deseja trocar!"
		return
	end
	local res = invokeEventAction({
		Action = "ResolveEvent",
		Format = currentEventPayload.Format,
		Accept = true,
		SacrificeRelicId = selectedSacrificeRelicId,
	})
	if res then
		eventWin.Close(true)
		if typeof(res) == "table" and typeof(res.Message) == "string" and res.Message ~= "" then
			UI.toast(res.Message, "good")
		end
	end
end)

Remotes:WaitForChild("TowerRunChoice").OnClientEvent:Connect(function(payload)
	if typeof(payload) ~= "table" then
		return
	end
	pendingEquipRelicId = nil
	pendingShopBuy = nil
	if payload.Mode == "Summary" then
		choiceWin.Close(true)
		eventWin.Close(true)
		showRunSummary(payload)
	elseif payload.Mode == "Event" then
		choiceWin.Close(true)
		renderEventState(payload)
	elseif payload.Mode == "Choice" then
		eventWin.Close(true)
		renderChoiceState(payload)
	end
end)
