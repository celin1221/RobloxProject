--[[
	SettingsClient (GDD secao 10 - Configuracoes + Aba GamePasses)
	Abre pelo botao de engrenagem do HUD (UI.open("Settings")).
	- Aba GERAL: Musica (liga/volume), Efeitos sonoros (liga/volume), Efeitos do mapa e Auras dos personagens.
	- Aba GAMEPASSES: ativa/desativa recursos ativos de GamePasses (Invocacao Rapida 3x, Pular Animacao,
	  Roletar Passivas Rapido e Cura Automatica). Beneficios passivos (2x Gold, 2x XP, 2x Sorte, VIP,
	  Mochila/Deposito/Minerador) ficam sempre ativos e nao aparecem aqui.
	Aplica na hora (ClientSettings) e salva no perfil (servidor valida em SettingsService).
]]
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local gui = script.Parent
local Remotes = ReplicatedStorage:WaitForChild("Remotes")
local Data = ReplicatedStorage:WaitForChild("Data")
local Benefits = require(Data:WaitForChild("Benefits"))
local UI = require(ReplicatedStorage:WaitForChild("UI"))
local CS = require(ReplicatedStorage:WaitForChild("ClientSettings"))
local T = UI.Theme

CS.start()

local profile = nil
local currentTab = "Geral"

local canvas = UI.screen(gui)
gui.DisplayOrder = 10
local win = UI.window(canvas, {
	Name = "SettingsWindow",
	Title = "CONFIGURA\u{c7}\u{d5}ES",
	Icon = "gear",
	HeaderColor = "ribbonBlue",
	Size = UDim2.fromScale(0.84, 0.86),
	Aspect = 1.65,
	MaxSize = Vector2.new(920, 620),
})
local body = win.Body

-- Container das paginas (com bandeja rebaixada dourada, fiel ao visual da Loja/Torre)
local trayHolder, trayFace = UI.panel(body, {
	Name = "Tray",
	Size = UDim2.fromScale(1, 0.85),
	Position = UDim2.fromScale(0, 0.145),
	Color = "slot",
	Corner = 0.05,
	Shadow = false,
	StrokeColor = Color3.fromRGB(76, 92, 168),
	StrokeMult = 0.85,
})
local _ = trayHolder

local geralPage = UI.frame(trayFace, { Name = "Page_Geral", Size = UDim2.fromScale(0.97, 0.96), Position = UDim2.fromScale(0.015, 0.02), Visible = true })
local passesPage = UI.frame(trayFace, { Name = "Page_GamePasses", Size = UDim2.fromScale(0.97, 0.96), Position = UDim2.fromScale(0.015, 0.02), Visible = false })

local refreshers = {}
local function refresh()
	for _, fn in ipairs(refreshers) do
		fn()
	end
end

local selectTab = UI.tabs(body, {
	{ Id = "Geral", Text = "GERAL" },
	{ Id = "GamePasses", Text = "GAMEPASSES" },
}, {
	Size = UDim2.fromScale(1, 0.12),
	MaxHeight = 46,
	MaxWidth = 0.34,
	ActiveColor = "orange",
	GoldDivider = true,
}, function(id)
	currentTab = id
	geralPage.Visible = id == "Geral"
	passesPage.Visible = id == "GamePasses"
	refresh()
end)
UI.fillBetween(trayHolder, body:FindFirstChild("Tabs"), nil, 8)

--------------------------------------------------------------------
-- ABA 1: GERAL (Audio + Graficos / FPS)
--------------------------------------------------------------------
local geralScroll = UI.scroll(geralPage, { Name = "Rows", Size = UDim2.fromScale(1, 1), Gap = 0.03, Flat = true })

local function toggleButton(face, key: string)
	local b
	b = UI.button(face, {
		Name = "Toggle",
		Text = "LIGADO",
		Color = "green",
		Corner = T.Corner.Pill,
		Size = UDim2.fromScale(0.20, 0.62),
		Position = UDim2.fromScale(0.975, 0.5),
		AnchorPoint = Vector2.new(1, 0.5),
		Role = "Small",
		OnClick = function()
			CS.set(key, not CS.Current[key])
		end,
	})
	UI.clampHeight(b, T.TouchMin, 48)
	table.insert(refreshers, function()
		local on = CS.Current[key] ~= false
		UI.setText(b, if on then "LIGADO" else "DESLIGADO")
		UI.paint(b, if on then "green" else "grey")
	end)
	return b
end

local function generalRow(order: number, icon: string, title: string, desc: string, color: string)
	local _, face = UI.panel(geralScroll, {
		Name = "Row" .. order,
		Size = UDim2.fromScale(1, 0),
		Aspect = 7.4,
		RowMax = 88,
		Color = "panelAlt",
		Corner = 0.22,
		Shadow = false,
		StrokeColor = Color3.fromRGB(82, 98, 178),
		StrokeMult = 0.78,
		LayoutOrder = order,
	})
	UI.orb(face, icon, color, {
		Name = "IconOrb",
		Size = UDim2.fromScale(0.10, 0.76),
		Position = UDim2.fromScale(0.02, 0.5),
		AnchorPoint = Vector2.new(0, 0.5),
		AnimatedBg = true,
		ZIndex = face.ZIndex + 1,
	})
	UI.text(face, title, {
		Name = "Title",
		Size = UDim2.fromScale(0.32, 0.42),
		Position = UDim2.fromScale(0.135, 0.08),
		Role = "Body",
		AlignX = Enum.TextXAlignment.Left,
	})
	UI.text(face, desc, {
		Name = "Desc",
		Size = UDim2.fromScale(0.32, 0.36),
		Position = UDim2.fromScale(0.135, 0.54),
		Role = "Small",
		Color = "inkSoft",
		AlignX = Enum.TextXAlignment.Left,
		StrokeMult = 0.4,
		Wrap = true,
	})
	return face
end

local function volumeRow(order: number, icon: string, title: string, desc: string, onKey: string, volKey: string, color: string)
	local face = generalRow(order, icon, title, desc, color)
	local pct = UI.text(face, "", {
		Name = "Percent",
		Size = UDim2.fromScale(0.085, 0.44),
		Position = UDim2.fromScale(0.765, 0.5),
		AnchorPoint = Vector2.new(1, 0.5),
		Role = "Small",
		Color = "goldSoft",
		AlignX = Enum.TextXAlignment.Center,
	})
	local _, setSlider = UI.slider(face, {
		Name = "Volume",
		Size = UDim2.fromScale(0.22, 0.50),
		Position = UDim2.fromScale(0.67, 0.5),
		AnchorPoint = Vector2.new(1, 0.5),
		Color = color,
	}, function(v, done)
		pct.Text = math.floor(v * 100 + 0.5) .. "%"
		CS.set(volKey, v * 100)
		if done then
			UI.play("click")
		end
	end)
	toggleButton(face, onKey)
	table.insert(refreshers, function()
		local v = (CS.Current[volKey] or 0) / 100
		setSlider(v)
		pct.Text = tostring(CS.Current[volKey] or 0) .. "%"
	end)
end

volumeRow(1, "music", "M\u{fa}sica", "Trilha do mapa e batalha", "MusicOn", "MusicVolume", "gems")
volumeRow(2, "speaker", "Efeitos sonoros", "Golpes, bot\u{f5}es e alertas", "SfxOn", "SfxVolume", "blue")

local fxFace = generalRow(3, "sparkle", "Efeitos do mapa", "Part\u{ed}culas, luzes e anima\u{e7}\u{f5}es do cen\u{e1}rio. Desligue em PC fraco ou celular.", "purple")
fxFace.Desc.Size = UDim2.fromScale(0.60, 0.40)
toggleButton(fxFace, "MapFx")

local auraFace = generalRow(4, "star", "Auras dos personagens", "Auras, raios e efeitos nos personagens. Desative para mais FPS.", "gold")
auraFace.Desc.Size = UDim2.fromScale(0.60, 0.40)
toggleButton(auraFace, "CharacterAuras")

local afkFace = generalRow(5, "clock", "Anti-AFK Autom\u{e1}tico", "Reconecta automaticamente aos 18 min inativo para manter Base e Treino a 100% sem cair do servidor.", "teal")
afkFace.Desc.Size = UDim2.fromScale(0.60, 0.40)
toggleButton(afkFace, "AutoAfkRejoin")

local spdFace = generalRow(6, "sword", "Velocidade 2x em Batalha", "Acelera anima\u{e7}\u{f5}es e turnos em batalhas PvE solo (desativado no PvP e Raid).", "orange")
spdFace.Desc.Size = UDim2.fromScale(0.60, 0.40)
toggleButton(spdFace, "BattleSpeed2x")

-- Seletor de idioma (AUTO / PT-BR / EN) — troca ao vivo toda a interface e placas 3D do mapa
local langFace = generalRow(7, "book", "Idioma / Language", "Escolha o idioma do jogo (AUTO segue o idioma da sua conta Roblox).", "blue")
langFace.Desc.Size = UDim2.fromScale(0.42, 0.40)
local langOpts = {
	{ Id = "auto", Text = "AUTO" },
	{ Id = "pt", Text = "PT-BR" },
	{ Id = "en", Text = "EN" },
}
local langButtons = {}
local langRow = UI.frame(langFace, {
	Name = "LangButtons",
	Size = UDim2.fromScale(0.39, 0.64),
	Position = UDim2.fromScale(0.975, 0.5),
	AnchorPoint = Vector2.new(1, 0.5),
})
do
	local ll = Instance.new("UIListLayout")
	ll.FillDirection = Enum.FillDirection.Horizontal
	ll.HorizontalAlignment = Enum.HorizontalAlignment.Right
	ll.VerticalAlignment = Enum.VerticalAlignment.Center
	ll.Padding = UDim.new(0.03, 0)
	ll.SortOrder = Enum.SortOrder.LayoutOrder
	ll.Parent = langRow
	for idx, opt in ipairs(langOpts) do
		local lb = UI.button(langRow, {
			Name = "Lang_" .. opt.Id,
			Text = opt.Text,
			Color = "grey",
			Corner = T.Corner.Pill,
			Size = UDim2.fromScale(0.31, 1),
			Role = "Small",
			LayoutOrder = idx,
			OnClick = function()
				CS.set("Language", opt.Id)
			end,
		})
		lb:SetAttribute("NoLocalize", true)
		UI.clampHeight(lb, T.TouchMin, 46)
		langButtons[opt.Id] = lb
	end
end
table.insert(refreshers, function()
	local cur = CS.Current.Language or "auto"
	for id, lb in pairs(langButtons) do
		UI.paint(lb, if cur == id then "green" else "grey")
	end
end)

--------------------------------------------------------------------
-- ABA 2: GAMEPASSES (Somente recursos ativos/QoL; passivas como 2x Gold/XP sempre ligadas)
--------------------------------------------------------------------
local passInfoBar, passInfoFace = UI.panel(passesPage, {
	Name = "PassInfo",
	Size = UDim2.fromScale(1, 0.13),
	Position = UDim2.fromScale(0, 0),
	Color = "panel",
	Corner = 0.24,
	Shadow = false,
	StrokeColor = T.GoldTrim,
	StrokeMult = 0.72,
})
UI.icon(passInfoFace, "star", {
	Name = "Icon",
	Size = UDim2.fromScale(0.06, 0.68),
	Position = UDim2.fromScale(0.02, 0.5),
	AnchorPoint = Vector2.new(0, 0.5),
	AspectAxis = Enum.DominantAxis.Height,
})
UI.text(passInfoFace, "Ligue ou desligue recursos das suas GamePasses ativas. B\u{f4}nus passivos (2x Gold, 2x XP, 2x Sorte, VIP) ficam sempre ativos.", {
	Name = "Hint",
	Size = UDim2.fromScale(0.90, 0.82),
	Position = UDim2.fromScale(0.085, 0.5),
	AnchorPoint = Vector2.new(0, 0.5),
	Role = "Small",
	Color = "goldSoft",
	AlignX = Enum.TextXAlignment.Left,
	StrokeMult = 0.35,
	Wrap = true,
})

local passesScroll = UI.scroll(passesPage, {
	Name = "PassRows",
	Size = UDim2.fromScale(1, 0.84),
	Position = UDim2.fromScale(0, 0.155),
	Gap = 0.03,
	Flat = true,
})
UI.fillBetween(passesScroll, passInfoBar, nil, 8)

local GAMEPASS_TOGGLES = {
	{
		Key = "FastPassiveRoll",
		PassId = "InvocacaoRapida",
		Icon = "star",
		Color = "gold",
		Title = "Roletar Passivas R\u{e1}pido",
		Desc = "Acelera o giro na M\u{e1}quina de Passivas e o Auto-Roll para revelar quase na hora.",
	},
	{
		Key = "SkipSummonAnim",
		PassId = "InvocacaoRapida",
		Icon = "sparkle",
		Color = "purple",
		Title = "Pular Anima\u{e7}\u{e3}o de Invoca\u{e7}\u{e3}o",
		Desc = "Pula a c\u{e2}mara de invoca\u{e7}\u{e3}o em Comum, Raro e \u{c9}pico (Lend\u{e1}rio e Secreto sempre exibem).",
	},
	{
		Key = "FastSummon3x",
		PassId = "InvocacaoRapida",
		Icon = "portal",
		Color = "orange",
		Title = "Invoca\u{e7}\u{e3}o R\u{e1}pida (3x)",
		Desc = "Exibe e libera o bot\u{e3}o de invocar 3 personagens de uma vez nos Portais.",
	},
	{
		Key = "AutoHealOn",
		PassId = "CuraAutomatica",
		Icon = "heal",
		Color = "green",
		Title = "Cura Autom\u{e1}tica P\u{f3}s-Batalha",
		Desc = "Cura todo o seu time automaticamente ao terminar batalhas fora da Torre.",
	},
}

for idx, cfg in ipairs(GAMEPASS_TOGGLES) do
	local passDef = Benefits.List[cfg.PassId]
	local passName = if passDef then passDef.Name else cfg.PassId
	local _, face = UI.panel(passesScroll, {
		Name = "PassRow_" .. cfg.Key,
		Size = UDim2.fromScale(1, 0),
		Aspect = 7.0,
		RowMax = 92,
		Color = "panelAlt",
		Corner = 0.22,
		Shadow = false,
		StrokeColor = T.GoldTrim,
		StrokeMult = 0.78,
		LayoutOrder = idx,
	})
	local faceStroke = face:FindFirstChildOfClass("UIStroke")

	local orbHolder = UI.orb(face, cfg.Icon, cfg.Color, {
		Name = "PassOrb",
		Size = UDim2.fromScale(0.10, 0.76),
		Position = UDim2.fromScale(0.02, 0.5),
		AnchorPoint = Vector2.new(0, 0.5),
		GoldRim = true,
		AnimatedBg = true,
		ZIndex = face.ZIndex + 1,
	})
	local lockBadge = UI.icon(orbHolder, "lock", {
		Name = "LockBadge",
		Size = UDim2.fromScale(0.46, 0.46),
		Position = UDim2.fromScale(1.04, 1.04),
		AnchorPoint = Vector2.new(0.85, 0.85),
		ZIndex = orbHolder.ZIndex + 5,
		Visible = false,
	})

	UI.text(face, cfg.Title, {
		Name = "Title",
		Size = UDim2.fromScale(0.54, 0.36),
		Position = UDim2.fromScale(0.135, 0.08),
		Role = "Body",
		AlignX = Enum.TextXAlignment.Left,
	})
	UI.text(face, cfg.Desc, {
		Name = "Desc",
		Size = UDim2.fromScale(0.56, 0.34),
		Position = UDim2.fromScale(0.135, 0.44),
		Role = "Small",
		Color = "inkSoft",
		AlignX = Enum.TextXAlignment.Left,
		StrokeMult = 0.38,
		Wrap = true,
	})
	local reqLabel = UI.text(face, "GamePass: " .. passName, {
		Name = "Req",
		Size = UDim2.fromScale(0.54, 0.20),
		Position = UDim2.fromScale(0.135, 0.77),
		Role = "Small",
		Color = "gold",
		AlignX = Enum.TextXAlignment.Left,
		StrokeMult = 0.35,
	})

	local actionBtn
	actionBtn = UI.button(face, {
		Name = "Toggle",
		Text = "LIGADO",
		Color = "green",
		Corner = T.Corner.Pill,
		Size = UDim2.fromScale(0.22, 0.62),
		Position = UDim2.fromScale(0.975, 0.5),
		AnchorPoint = Vector2.new(1, 0.5),
		Role = "Small",
		OnClick = function()
			if Benefits.Has(profile, cfg.PassId) then
				CS.set(cfg.Key, not (CS.Current[cfg.Key] ~= false))
			else
				win.Close(true)
				UI.open("Shop", "Beneficios")
			end
		end,
	})
	UI.clampHeight(actionBtn, T.TouchMin, 48)

	table.insert(refreshers, function()
		local owned = Benefits.Has(profile, cfg.PassId)
		lockBadge.Visible = not owned
		if owned then
			local on = CS.Current[cfg.Key] ~= false
			UI.setText(actionBtn, if on then "LIGADO" else "DESLIGADO")
			UI.paint(actionBtn, if on then "green" else "grey")
			reqLabel.Text = "GamePass ativa: " .. passName
			reqLabel.TextColor3 = if on then T.Palette.hpHigh else T.Palette.inkSoft
			if faceStroke then
				faceStroke.Color = if on then T.GoldTrim else Color3.fromRGB(78, 88, 146)
			end
		else
			UI.setText(actionBtn, "VER NA LOJA")
			UI.paint(actionBtn, "orange")
			reqLabel.Text = "Requer GamePass: " .. passName
			reqLabel.TextColor3 = T.Palette.gold
			if faceStroke then
				faceStroke.Color = Color3.fromRGB(72, 82, 134)
			end
		end
	end)
end

local function syncProfileAsync()
	task.spawn(function()
		local ok, p = pcall(function()
			return Remotes:WaitForChild("GetProfile"):InvokeServer()
		end)
		if ok and typeof(p) == "table" then
			profile = p
			if win.IsOpen() then
				refresh()
			end
		end
	end)
end

Remotes:WaitForChild("ProfileUpdated").OnClientEvent:Connect(function(p)
	if typeof(p) == "table" then
		profile = p
		if win.IsOpen() then
			refresh()
		end
	end
end)

CS.Changed:Connect(function()
	if win.IsOpen() then
		refresh()
	end
end)

UI.onOpen("Settings", function(initialTab: string?)
	if win.IsOpen() and not initialTab then
		win.Close()
		return
	end
	if initialTab == "GamePasses" or initialTab == "Geral" then
		selectTab(initialTab)
	else
		selectTab(currentTab)
	end
	syncProfileAsync()
	refresh()
	win.Open()
end)

UI.onBattle(function(inBattle)
	if inBattle then
		win.Close(true)
	end
end)

syncProfileAsync()
