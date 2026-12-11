--[[
	SummonClient (Invocacao estilo Anime Vanguards + Palco 3D ao vivo + Album + Repetidos)
	- Abre no ProximityPrompt dos portais (Estrela Comum / Estrela Premium).
	- Na aba PORTAL: exibe o Palco 3D ao vivo (SummonBannerStage) com cenario tematico por anime
	  (Todos Comum/Premium, Naruto, One Piece), os 3 personagens principais em poses heroicas
	  (1 Lendario no centro + 2 Epicos/Destaques nas laterais) e HUD translucido estilo Anime Vanguards
	  com placas de nome flutuantes sincronizadas em tempo real.
	- Nas abas ALBUM e REPETIDOS: alterna suavemente para a janela padrao preservando toda a colecao,
	  premios, fusao e venda de repetidos.
	- Preserva integralmente: SummonService, PolicyService (PaidRandomRestricted), InvocacaoRapida,
	  SorteEmDobro, Tickets gratis, SummonBanner semanal, playShowcase, showCards e Announce.
]]

local RunService = game:GetService("RunService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local SoundService = game:GetService("SoundService")
local ProximityPromptService = game:GetService("ProximityPromptService")
local TextChatService = game:GetService("TextChatService")
local StarterGui = game:GetService("StarterGui")

local gui = script.Parent
local Remotes = ReplicatedStorage:WaitForChild("Remotes")
local Data = ReplicatedStorage:WaitForChild("Data")
local Characters = require(Data:WaitForChild("Characters"))
local Summon = require(Data:WaitForChild("Summon"))
local Gyms = require(Data:WaitForChild("Gyms"))
local TypeChart = require(Data:WaitForChild("TypeChart"))
local Benefits = require(Data:WaitForChild("Benefits"))
local StageThemes = require(Data:WaitForChild("SummonStageThemes"))
local BannerStage = require(ReplicatedStorage:WaitForChild("SummonBannerStage"))
local SummonChamber = require(ReplicatedStorage:WaitForChild("SummonChamber"))
local CS = require(ReplicatedStorage:WaitForChild("ClientSettings"))
local UI = require(ReplicatedStorage:WaitForChild("UI"))
local TeamCards = require(ReplicatedStorage:WaitForChild("TeamCards"))
local T = UI.Theme
local player = Players.LocalPlayer
CS.start()

local PORTAL = "Comum"
local portal = Summon.Portals[PORTAL]
local selectedBannerId = "Todos"
local bannerName = nil -- nome exibido do destaque da semana (Premium)
local weeklyCharId = nil -- id resolvido para o Palco 3D
local profile = nil
local busy = false

local function pct(x)
	local p = x * 100
	if p > 0 and p < 0.01 then
		local s = string.format("%.4f", p):gsub("0+$", ""):gsub("%.$", "")
		return s .. "%"
	end
	if p > 0 and p < 0.1 then
		local s = string.format("%.3f", p):gsub("0+$", ""):gsub("%.$", "")
		return s .. "%"
	end
	local s = string.format("%.1f", p):gsub("%.0$", "")
	return s .. "%"
end

local function typeName(t)
	return (TypeChart.DisplayName and TypeChart.DisplayName[t]) or t
end

local function rarityColor(r)
	return T.Rarity[r] or Summon.RarityColor[r] or T.Palette.comum
end

local function resolveCharacterIdByName(nameOrId: string?): string?
	if not nameOrId or nameOrId == "" then
		return nil
	end
	if Characters.List[nameOrId] then
		return nameOrId
	end
	for id, def in pairs(Characters.List) do
		if def.Name == nameOrId then
			return id
		end
	end
	return nil
end

local canvas = UI.screen(gui)
gui.DisplayOrder = 9

--------------------------------------------------------------------
-- Janela principal (controla o ciclo de vida no UI.window + Aba Album)
--------------------------------------------------------------------
local bannerHud: Frame
local nameplateConn: RBXScriptConnection? = nil
local currentTab = "Portal"
local refreshMain, refreshAlbum, refreshBadges, releaseAllAlbumCards, refreshSlotNameplates, startNameplateSync
local albumClaimBusy = false

local function stopNameplateSync()
	if nameplateConn then
		nameplateConn:Disconnect()
		nameplateConn = nil
	end
end

local savedSiblingGuis: { [ScreenGui]: boolean } = {}
local function setWorldHudHidden(hide: boolean)
	pcall(function()
		local pg = player:FindFirstChildOfClass("PlayerGui")
		if not pg then
			return
		end
		if hide then
			for _, gName in ipairs({ "HudGui", "TeamBarGui", "ProximityPrompts" }) do
				local g = pg:FindFirstChild(gName)
				if g and g:IsA("ScreenGui") and savedSiblingGuis[g] == nil then
					savedSiblingGuis[g] = g.Enabled
					g.Enabled = false
				end
			end
		else
			for g, wasOn in pairs(savedSiblingGuis) do
				if g and g.Parent then
					g.Enabled = wasOn
				end
			end
			table.clear(savedSiblingGuis)
		end
	end)
end

local win = UI.window(canvas, {
	Name = "SummonWindow",
	Title = "PORTAL COMUM",
	Icon = "portal",
	Size = UDim2.fromScale(0.92, 0.86),
	Aspect = 1.95,
	OnClose = function()
		stopNameplateSync()
		if releaseAllAlbumCards then
			releaseAllAlbumCards()
		end
		if bannerHud then
			bannerHud.Visible = false
		end
		BannerStage.Close()
		setWorldHudHidden(false)
	end,
})
local body = win.Body
local winScrim = win.Root:FindFirstChild("Scrim")
local pages = {}

local function syncPortalStageMode()
	local isPortal = win.IsOpen() and currentTab == "Portal"
	if isPortal then
		win.Panel.Visible = false
		if winScrim then
			winScrim.Visible = false
		end
		setWorldHudHidden(true)
		bannerHud.Visible = true
		BannerStage.Open(selectedBannerId, PORTAL, weeklyCharId)
		if refreshSlotNameplates then refreshSlotNameplates() end
		if startNameplateSync then startNameplateSync() end
	else
		stopNameplateSync()
		bannerHud.Visible = false
		BannerStage.Close()
		setWorldHudHidden(false)
		win.Panel.Visible = true
		if winScrim then
			winScrim.Visible = true
		end
	end
end

local walletHolder, walletLabel = UI.pill(body, "coin", "gold", { Name = "Wallet", Size = UDim2.fromScale(0.3, 0.095), Position = UDim2.fromScale(1, 0), AnchorPoint = Vector2.new(1, 0), Aspect = 3.2, MaxSize = Vector2.new(math.huge, 46) })
local msg = UI.text(body, "", { Name = "Message", Size = UDim2.fromScale(1, 0.055), Position = UDim2.fromScale(0, 0.945), Role = "Small", Color = "hpLow" })

local selectTab, tabButtons
local function updateAlbumTabBadges()
	if not tabButtons or not profile then
		return
	end
	local owned = (profile.Album and profile.Album.Owned) or {}
	local claimed = (profile.Album and profile.Album.Claimed) or {}
	local clearedMap = profile.GymsCleared or {}
	local pendChars = 0
	for id, def in pairs(Characters.List) do
		if not def.Prototype and owned[id] ~= nil and not claimed["Char:" .. id] then
			pendChars += 1
		end
	end
	local pendBadges = 0
	for _, gymId in ipairs(Gyms.Order) do
		if clearedMap[gymId] == true and not claimed["Badge:" .. gymId] then
			pendBadges += 1
		end
	end
	if tabButtons.Album then
		UI.badge(tabButtons.Album, pendChars > 0)
	end
	if tabButtons.Badges then
		UI.badge(tabButtons.Badges, pendBadges > 0)
	end
end

selectTab, tabButtons = UI.tabs(body, {
	{ Id = "Album", Text = "PERSONAGENS", Icon = "book" },
	{ Id = "Badges", Text = "INS\u{cd}GNIAS", Icon = "trophy" },
}, { Size = UDim2.fromScale(0.56, 0.095), MaxWidth = 0.56 }, function(id)
	currentTab = id
	msg.Text = ""
	for name, f in pairs(pages) do
		f.Visible = name == id
	end
	if id ~= "Album" and releaseAllAlbumCards then
		releaseAllAlbumCards()
	end
	syncPortalStageMode()
	if id == "Album" then
		win.Title.Text = "\u{c1}LBUM DE PERSONAGENS"
		UI.paint(win.Header, "purple")
		refreshAlbum()
	elseif id == "Badges" then
		win.Title.Text = "\u{c1}LBUM DE INS\u{cd}GNIAS"
		UI.paint(win.Header, "gold")
		if refreshBadges then
			refreshBadges()
		end
	else
		refreshMain()
	end
	updateAlbumTabBadges()
end)

local function page(name)
	local f = UI.frame(body, { Name = name, Size = UDim2.fromScale(1, 0.78), Position = UDim2.fromScale(0, 0.16), Visible = name == "Album" })
	UI.fillBetween(f, body:FindFirstChild("Tabs"), msg, 8)
	pages[name] = f
	return f
end

-- Pagina placeholder (o Portal usa exclusivamente o Palco 3D bannerHud; o Album nunca abre o Portal)
page("Portal")

--------------------------------------------------------------------
-- HUD ESTILO ANIME VANGUARDS SOBRE O PALCO 3D AO VIVO (Aba Portal)
--------------------------------------------------------------------
bannerHud = UI.frame(win.Root, { Name = "BannerStageHUD", Size = UDim2.fromScale(1, 1), Position = UDim2.fromScale(0, 0), Visible = false, ZIndex = 22 })

local function makeGlassCard(parent: Instance, name: string, size: UDim2, pos: UDim2, anchor: Vector2?, cornerPx: number?, zIndex: number?): (Frame, UIStroke)
	local z = zIndex or 24
	local rScale = if cornerPx and cornerPx <= 12 then 0.16 else 0.12
	local f = Instance.new("Frame")
	f.Name = name
	f.Size = size
	f.Position = pos
	f.AnchorPoint = anchor or Vector2.zero
	f.BackgroundColor3 = Color3.new(1, 1, 1)
	f.BackgroundTransparency = 0.06
	f.BorderSizePixel = 0
	f.ZIndex = z
	f.Parent = parent

	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(rScale, 0)
	c.Parent = f

	local st = UI.stroke(f, T.GoldTrim, 0.85)

	local topCol, botCol = UI.pair("panel")
	local g = Instance.new("UIGradient")
	g.Rotation = 90
	g.Color = ColorSequence.new(topCol, botCol)
	g.Parent = f

	if UI.sheen then
		UI.sheen(f, rScale, 0.10)
	end
	return f, st
end

-- Flash suave ao trocar de banner de anime
local swapFlash = Instance.new("Frame")
swapFlash.Name = "SwapFlash"
swapFlash.Size = UDim2.fromScale(3, 3)
swapFlash.Position = UDim2.fromScale(-1, -1)
swapFlash.BackgroundColor3 = Color3.fromRGB(255, 224, 130)
swapFlash.BackgroundTransparency = 1
swapFlash.BorderSizePixel = 0
swapFlash.ZIndex = 36
swapFlash.Parent = bannerHud

local function pulseSwapFlash(col: Color3)
	swapFlash.BackgroundColor3 = col:Lerp(Color3.new(1, 1, 1), 0.35)
	swapFlash.BackgroundTransparency = 0.66
	TweenService:Create(swapFlash, TweenInfo.new(0.24, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		BackgroundTransparency = 1,
	}):Play()
end

-- === 1. BARRA SUPERIOR (Fita Ribbon Central INVOCACAO estilo arte conceitual + Carteira + X Circular) ===
local topBar = UI.frame(bannerHud, { Name = "TopBar", Size = UDim2.fromScale(0.96, 0.105), Position = UDim2.fromScale(0.02, 0.014), ZIndex = 25 })
UI.clampHeight(topBar, 46, 62)

-- Fita Ribbon centralizada no topo com pontas dobradas e frisos dourados (fiel a arte INVOCACAO!)
local titleCard, titleCardFace = UI.panel(topBar, {
	Name = "TitleCard",
	Size = UDim2.fromScale(0.42, 0.96),
	Position = UDim2.fromScale(0.5, 0.5),
	AnchorPoint = Vector2.new(0.5, 0.5),
	Color = "ribbonIndigo",
	Corner = 0.28,
	Shadow = false,
	Sheen = false,
	StrokeColor = T.Outline,
	StrokeMult = 1.0,
	ZIndex = 26,
})
local titleCardStroke = UI.stroke(titleCardFace, T.GoldTrim, 0.85)
for _, side in ipairs({ -1, 1 }) do
	local tail = Instance.new("Frame")
	tail.Name = if side == -1 then "TailL" else "TailR"
	tail.Size = UDim2.fromScale(0.11, 0.78)
	tail.Position = UDim2.fromScale(if side == -1 then -0.045 else 1.045, 0.62)
	tail.AnchorPoint = Vector2.new(0.5, 0.5)
	tail.Rotation = side * 5
	tail.BackgroundColor3 = Color3.fromRGB(38, 46, 108)
	tail.BorderSizePixel = 0
	tail.ZIndex = 25
	UI.corner(tail, 0.22)
	UI.stroke(tail, T.Outline, 0.85)
	tail.Parent = titleCard
end
local titleAccentBar = Instance.new("Frame")
titleAccentBar.Name = "AccentBar"
titleAccentBar.Size = UDim2.new(0.92, 0, 0, 3)
titleAccentBar.Position = UDim2.new(0.04, 0, 0, 2)
titleAccentBar.BackgroundColor3 = T.GoldTrim
titleAccentBar.BorderSizePixel = 0
titleAccentBar.ZIndex = 28
UI.corner(titleAccentBar, 0.5)
titleAccentBar.Parent = titleCardFace
do
	local botGold = titleAccentBar:Clone()
	botGold.Name = "GoldBot"
	botGold.Position = UDim2.new(0.04, 0, 1, -5)
	botGold.Parent = titleCardFace
end
UI.icon(titleCardFace, "star", {
	Name = "PortalIcon",
	Size = UDim2.fromScale(0.12, 0.70),
	Position = UDim2.fromScale(0.05, 0.5),
	AnchorPoint = Vector2.new(0, 0.5),
	AspectAxis = Enum.DominantAxis.Height,
	ZIndex = 28,
})
local hudTitleLabel = UI.text(titleCardFace, "INVOCA\u{c7}\u{c3}O", {
	Name = "Title",
	Size = UDim2.fromScale(0.76, 0.56),
	Position = UDim2.fromScale(0.54, 0.06),
	AnchorPoint = Vector2.new(0.5, 0),
	Role = "Heading",
	Color = Color3.fromRGB(255, 250, 234),
	ZIndex = 28,
})
local hudTaglineLabel = UI.text(titleCardFace, "TODOS OS ANIMES", {
	Name = "Tagline",
	Size = UDim2.fromScale(0.76, 0.34),
	Position = UDim2.fromScale(0.54, 0.60),
	AnchorPoint = Vector2.new(0.5, 0),
	Role = "Small",
	Color = "gold",
	StrokeMult = 0.5,
	ZIndex = 28,
})

-- NavTabs oculto no Portal (Album fica separado no botao do HUD, sem link direto para o Portal)
local hudTabsBox = UI.frame(topBar, { Name = "NavTabs", Size = UDim2.fromScale(0.35, 0.90), Position = UDim2.fromScale(0.5, 0.5), AnchorPoint = Vector2.new(0.5, 0.5), Visible = false, ZIndex = 26 })
do
	local hl = Instance.new("UIListLayout")
	hl.FillDirection = Enum.FillDirection.Horizontal
	hl.HorizontalAlignment = Enum.HorizontalAlignment.Center
	hl.VerticalAlignment = Enum.VerticalAlignment.Center
	hl.Padding = UDim.new(0.025, 0)
	hl.SortOrder = Enum.SortOrder.LayoutOrder
	hl.Parent = hudTabsBox
end
local hudNavTabs = {
	{ Id = "Portal", Text = "PORTAL", Icon = "portal", Color = "lendario" },
	{ Id = "Album", Text = "\u{c1}LBUM", Icon = "book", Color = "slot" },
}
for i, def in ipairs(hudNavTabs) do
	local tb = UI.button(hudTabsBox, {
		Name = "HudTab_" .. def.Id,
		Text = def.Text,
		Icon = def.Icon,
		Layout = "row",
		Color = def.Color,
		Size = UDim2.fromScale(0.46, 0.94),
		Role = "Small",
		Corner = 0.32,
		LayoutOrder = i,
		ZIndex = 27,
		OnClick = function()
			if busy then
				return
			end
			selectTab(def.Id)
		end,
	})
	local existingSc = tb:FindFirstChildOfClass("UISizeConstraint")
	if existingSc then
		existingSc.MinSize = Vector2.new(52, T.TouchMin)
	end
end

-- Carteira + Botao Fechar circular vermelho glossy (direita)
local hudRightTop = UI.frame(topBar, { Name = "RightTop", Size = UDim2.fromScale(0.28, 1), Position = UDim2.fromScale(1, 0.5), AnchorPoint = Vector2.new(1, 0.5), ZIndex = 26 })
local hudWalletHolder, hudWalletLabel = UI.pill(hudRightTop, "coin", "gold", {
	Name = "HudWallet",
	Size = UDim2.new(1, -56, 0.84, 0),
	Position = UDim2.new(1, -52, 0.5, 0),
	AnchorPoint = Vector2.new(1, 0.5),
	Aspect = 3.1,
	StrokeColor = T.GoldTrim,
	StrokeMult = 0.72,
	MaxSize = Vector2.new(220, 44),
	ZIndex = 27,
})
local hudCloseBtn = UI.button(hudRightTop, {
	Name = "HudClose",
	Icon = "close",
	Color = "red",
	Circular = true,
	AnimatedBg = false,
	Size = UDim2.fromScale(0.22, 0.90),
	Position = UDim2.fromScale(1, 0.5),
	AnchorPoint = Vector2.new(1, 0.5),
	Aspect = 1,
	ZIndex = 28,
	Sound = "close",
	OnClick = function()
		if not busy then
			win.Close()
		end
	end,
})

-- === 2. TRILHO LATERAL ESQUERDO: SELECAO DE BANNER POR ANIME (estilo Anime Vanguards) ===
local leftRail, leftRailStroke = makeGlassCard(bannerHud, "BannerRail", UDim2.fromScale(0.168, 0.68), UDim2.fromScale(0.018, 0.132), Vector2.zero, 16, 25)
UI.icon(leftRail, "portal", {
	Name = "HeaderIcon",
	Size = UDim2.fromScale(0.15, 0.075),
	Position = UDim2.fromScale(0.05, 0.022),
	AspectAxis = Enum.DominantAxis.Height,
	ZIndex = 26,
})
UI.text(leftRail, "BANNERS", {
	Name = "Header",
	Size = UDim2.fromScale(0.72, 0.075),
	Position = UDim2.fromScale(0.22, 0.022),
	Role = "Small",
	Color = "gold",
	AlignX = Enum.TextXAlignment.Left,
	StrokeMult = 0.5,
	ZIndex = 26,
})
local bannersList = Instance.new("ScrollingFrame")
bannersList.Name = "BannersList"
bannersList.Size = UDim2.fromScale(0.90, 0.875)
bannersList.Position = UDim2.fromScale(0.05, 0.105)
bannersList.BackgroundTransparency = 1
bannersList.BorderSizePixel = 0
bannersList.CanvasSize = UDim2.new(0, 0, 0, 0)
bannersList.AutomaticCanvasSize = Enum.AutomaticSize.Y
bannersList.ScrollBarThickness = 3
bannersList.ScrollBarImageColor3 = Color3.fromRGB(160, 148, 220)
bannersList.ScrollingDirection = Enum.ScrollingDirection.Y
bannersList.ZIndex = 26
bannersList.Parent = leftRail
do
	local pad = Instance.new("UIPadding")
	pad.PaddingTop = UDim.new(0, 2)
	pad.PaddingBottom = UDim.new(0, 4)
	pad.PaddingLeft = UDim.new(0, 2)
	pad.PaddingRight = UDim.new(0, 4)
	pad.Parent = bannersList

	local vl = Instance.new("UIListLayout")
	vl.FillDirection = Enum.FillDirection.Vertical
	vl.HorizontalAlignment = Enum.HorizontalAlignment.Center
	vl.VerticalAlignment = Enum.VerticalAlignment.Top
	vl.Padding = UDim.new(0, 6)
	vl.SortOrder = Enum.SortOrder.LayoutOrder
	vl.Parent = bannersList
end

local bannerButtons = {}
local function fitBannerButtons()
	local w = bannersList.AbsoluteSize.X - 10
	if w <= 1 then
		return
	end
	local h = math.max(44, math.floor(w / 2.38 + 0.5))
	for _, entry in pairs(bannerButtons) do
		entry.Button.Size = UDim2.new(1, 0, 0, h)
	end
end
bannersList:GetPropertyChangedSignal("AbsoluteSize"):Connect(fitBannerButtons)

local function isBannerUnlocked(bannerId: string): boolean
	local gym = Gyms.ForBanner(bannerId)
	if not gym then
		return true
	end
	return profile ~= nil and profile.UnlockedBanners ~= nil and profile.UnlockedBanners[gym.Anime] == true
end

local function lockedBannerReason(bannerId: string): string?
	local gym = Gyms.ForBanner(bannerId)
	if not gym or isBannerUnlocked(bannerId) then
		return nil
	end
	return string.format("Banner trancado! Ven\u{e7}a o %s na Torre para desbloquear.", gym.Name)
end

local function updateBannerSelection()
	if not Summon.BannerAllowedOnPortal(selectedBannerId, PORTAL) then
		selectedBannerId = "Todos"
	end
	for id, entry in pairs(bannerButtons) do
		local allowed = Summon.BannerAllowedOnPortal(id, PORTAL)
		entry.Button.Visible = allowed
		local isSel = id == selectedBannerId
		local unlocked = isBannerUnlocked(id)
		local accent = entry.Config.Accent or T.Palette.gold
		entry.Stroke.Color = if isSel
			then (if unlocked then accent:Lerp(Color3.new(1, 1, 1), 0.35) else T.Palette.red)
			else Color3.fromRGB(64, 52, 112)
		entry.Stroke.Thickness = if isSel then 3 else 1.5
		entry.Scale.Scale = if isSel then 1.02 else 1.0
		entry.ActiveTag.Visible = isSel and unlocked
		entry.LockedTag.Visible = not unlocked
		entry.Artwork.ImageColor3 = if unlocked then Color3.new(1, 1, 1) else Color3.fromRGB(130, 125, 148)
		entry.ShadeGrad.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, if not unlocked then 0.25 elseif isSel then 0.22 else 0.48),
			NumberSequenceKeypoint.new(0.55, if not unlocked then 0.42 elseif isSel then 0.36 else 0.62),
			NumberSequenceKeypoint.new(1, 0.12),
		})
	end
end

local function fetchBannerFeatured()
	if not portal.Banner then
		bannerName = nil
		weeklyCharId = nil
		if win.IsOpen() and currentTab == "Portal" then
			BannerStage.SetBanner(selectedBannerId, PORTAL, nil)
		end
		refreshMain()
		return
	end
	local curPortal = PORTAL
	local curBanner = selectedBannerId
	task.spawn(function()
		local ok, name = pcall(function()
			return Remotes:WaitForChild("SummonBanner"):InvokeServer(curPortal, curBanner)
		end)
		if ok and PORTAL == curPortal and selectedBannerId == curBanner then
			bannerName = name
			weeklyCharId = resolveCharacterIdByName(name)
			if win.IsOpen() and currentTab == "Portal" then
				BannerStage.SetBanner(selectedBannerId, PORTAL, weeklyCharId)
			end
			refreshMain()
		end
	end)
end

for idx, bannerId in ipairs(Summon.BannerOrder) do
	local cfg = Summon.Banners[bannerId]
	local btn = Instance.new("TextButton")
	btn.Name = "BannerTab_" .. bannerId
	btn.Text = ""
	btn.AutoButtonColor = false
	btn.BackgroundColor3 = Color3.fromRGB(22, 16, 48)
	btn.BorderSizePixel = 0
	btn.Size = UDim2.new(1, 0, 0, 68)
	btn.ClipsDescendants = true
	btn.LayoutOrder = idx
	btn.ZIndex = 27
	btn.Parent = bannersList

	local minTouch = Instance.new("UISizeConstraint")
	minTouch.MinSize = Vector2.new(44, 44)
	minTouch.Parent = btn

	local bCorner = Instance.new("UICorner")
	bCorner.CornerRadius = UDim.new(0, 12)
	bCorner.Parent = btn

	local bScale = Instance.new("UIScale")
	bScale.Parent = btn

	local bStroke = Instance.new("UIStroke")
	bStroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	bStroke.Color = Color3.fromRGB(64, 52, 112)
	bStroke.Thickness = 1.5
	bStroke.Parent = btn

	local art = Instance.new("ImageLabel")
	art.Name = "Artwork"
	art.BackgroundTransparency = 1
	art.Image = "rbxassetid://" .. tostring(cfg.ImageId)
	art.ScaleType = Enum.ScaleType.Crop
	art.Size = UDim2.fromScale(1, 1)
	art.ZIndex = 27
	art.Parent = btn

	local shade = Instance.new("Frame")
	shade.Name = "Shade"
	shade.Size = UDim2.fromScale(1, 1)
	shade.BackgroundColor3 = Color3.fromRGB(12, 8, 28)
	shade.BorderSizePixel = 0
	shade.ZIndex = 28
	shade.Parent = btn
	local shadeGrad = Instance.new("UIGradient")
	shadeGrad.Rotation = 90
	shadeGrad.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.35),
		NumberSequenceKeypoint.new(0.55, 0.48),
		NumberSequenceKeypoint.new(1, 0.14),
	})
	shadeGrad.Parent = shade

	local activePill, activeFace = UI.panel(btn, {
		Name = "SelectedTag",
		Size = UDim2.fromScale(0.52, 0.28),
		Position = UDim2.fromScale(0.95, 0.08),
		AnchorPoint = Vector2.new(1, 0),
		Color = cfg.Accent or "gold",
		Corner = T.Corner.Pill,
		Shadow = false,
		Visible = false,
		ZIndex = 30,
	})
	UI.icon(activeFace, "tick", {
		Name = "Icon",
		Size = UDim2.fromScale(0.26, 0.78),
		Position = UDim2.fromScale(0.07, 0.5),
		AnchorPoint = Vector2.new(0, 0.5),
		AspectAxis = Enum.DominantAxis.Height,
		ZIndex = 31,
	})
	UI.text(activeFace, "ATIVO", { Name = "Label", Size = UDim2.fromScale(0.60, 0.8), Position = UDim2.fromScale(0.35, 0.1), Role = "Small", AlignX = Enum.TextXAlignment.Left, StrokeMult = 0.5, ZIndex = 31 })

	local lockedPill, lockedFace = UI.panel(btn, {
		Name = "LockedTag",
		Size = UDim2.fromScale(0.68, 0.29),
		Position = UDim2.fromScale(0.95, 0.08),
		AnchorPoint = Vector2.new(1, 0),
		Color = "red",
		Corner = T.Corner.Pill,
		Shadow = false,
		Visible = false,
		ZIndex = 30,
	})
	UI.icon(lockedFace, "lock", { Name = "Icon", Size = UDim2.fromScale(0.22, 0.78), Position = UDim2.fromScale(0.06, 0.11), DominantAxis = Enum.DominantAxis.Height, ZIndex = 31 })
	UI.text(lockedFace, "TRANCADO", { Name = "Label", Size = UDim2.fromScale(0.68, 0.8), Position = UDim2.fromScale(0.28, 0.1), Role = "Small", AlignX = Enum.TextXAlignment.Left, StrokeMult = 0.45, ZIndex = 31 })

	local titleRow = UI.frame(btn, { Name = "BottomRow", Size = UDim2.fromScale(0.92, 0.38), Position = UDim2.fromScale(0.04, 0.58), ZIndex = 30 })
	UI.icon(titleRow, cfg.Icon or "star", { Name = "Icon", Size = UDim2.fromScale(0.22, 0.88), Position = UDim2.fromScale(0, 0.06), DominantAxis = Enum.DominantAxis.Height, ZIndex = 31 })
	UI.text(titleRow, UI.upper(cfg.Short or cfg.Name), { Name = "Name", Size = UDim2.fromScale(0.75, 0.9), Position = UDim2.fromScale(0.24, 0.05), Role = "Small", AlignX = Enum.TextXAlignment.Left, ZIndex = 31 })

	btn.Activated:Connect(function()
		if busy or selectedBannerId == bannerId then
			return
		end
		selectedBannerId = bannerId
		UI.play("click")
		updateBannerSelection()
		local th = StageThemes.GetTheme(selectedBannerId, PORTAL)
		pulseSwapFlash(th.Primary)
		if win.IsOpen() and currentTab == "Portal" then
			BannerStage.SetBanner(selectedBannerId, PORTAL, nil)
		end
		refreshMain()
		fetchBannerFeatured()
	end)

	bannerButtons[bannerId] = {
		Button = btn,
		Config = cfg,
		Artwork = art,
		Stroke = bStroke,
		Scale = bScale,
		ActiveTag = activePill,
		LockedTag = lockedPill,
		ShadeGrad = shadeGrad,
	}
end
fitBannerButtons()
task.defer(fitBannerButtons)
updateBannerSelection()

-- === 3. PAINEL LATERAL DIREITO COMPACTO: CHANCES + DESTAQUE SEMANAL + TICKETS + AUTO-SELL ===
local rightRail, rightRailStroke = makeGlassCard(bannerHud, "RatesRail", UDim2.fromScale(0.175, 0.56), UDim2.fromScale(0.982, 0.145), Vector2.new(1, 0), 16, 25)
local autoSellBtn, autoSellBtnFace = UI.button(bannerHud, {
	Name = "AutoSellBtn",
	Text = "AUTO-SELL",
	Icon = "coin",
	Layout = "row",
	Color = "panelAlt",
	Role = "Small",
	Corner = 0.24,
	ZIndex = 27,
	Sound = false,
})
local autoSellPanel, autoSellStroke = makeGlassCard(bannerHud, "AutoSellPanel", UDim2.fromScale(0.24, 0.37), UDim2.fromScale(0.795, 0.72), Vector2.new(1, 1), 16, 36)
autoSellPanel.Visible = false
autoSellPanel.BackgroundTransparency = 0.05
autoSellStroke.Color = Color3.fromRGB(255, 206, 74)
autoSellStroke.Thickness = 2
do
	local sc = Instance.new("UISizeConstraint")
	sc.MinSize = Vector2.new(210, 210)
	sc.MaxSize = Vector2.new(310, 290)
	sc.Parent = autoSellPanel
end

UI.icon(autoSellPanel, "coin", {
	Name = "Icon",
	Size = UDim2.fromScale(0.10, 0.10),
	Position = UDim2.fromScale(0.05, 0.05),
	AspectAxis = Enum.DominantAxis.Height,
	ZIndex = 37,
})
UI.text(autoSellPanel, "AUTO-SELL", {
	Name = "Title",
	Size = UDim2.fromScale(0.62, 0.11),
	Position = UDim2.fromScale(0.18, 0.045),
	Role = "Body",
	Color = "gold",
	AlignX = Enum.TextXAlignment.Left,
	ZIndex = 37,
})
local autoSellClose = UI.button(autoSellPanel, {
	Name = "Close",
	Text = "X",
	Color = "red",
	Size = UDim2.fromScale(0.15, 0.12),
	Position = UDim2.fromScale(0.95, 0.04),
	AnchorPoint = Vector2.new(1, 0),
	Role = "Small",
	Corner = 0.28,
	ZIndex = 38,
})
autoSellClose.Activated:Connect(function()
	autoSellPanel.Visible = false
end)

local autoSellRows: { [string]: { Button: TextButton, Label: TextLabel } } = {}
local autoSellBusy = false
local function currentAutoSell()
	return Summon.SanitizeAutoSell(profile and profile.AutoSell)
end
local refreshAutoSellUi
local function saveAutoSell(nextCfg)
	if autoSellBusy then
		return
	end
	autoSellBusy = true
	UI.play("click")
	local ok, saved = Remotes:WaitForChild("SetAutoSell"):InvokeServer(nextCfg)
	if ok and typeof(saved) == "table" and profile then
		profile.AutoSell = saved
	end
	autoSellBusy = false
	if refreshAutoSellUi then
		refreshAutoSellUi()
	end
end

local autoSellItems = {
	{ Key = "Comum", Label = "Comum", Sub = "+" .. tostring(Summon.SellPrice.Comum or 50) .. "g", Color = "comum" },
	{ Key = "Raro", Label = "Raro", Sub = "+" .. tostring(Summon.SellPrice.Raro or 150) .. "g", Color = "raro" },
	{ Key = "Epico", Label = "\u{c9}pico", Sub = "+" .. tostring(Summon.SellPrice.Epico or 600) .. "g", Color = "epico" },
	{ Key = "KeepNew", Label = "Manter in\u{e9}ditos", Sub = "\u{c1}lbum", Color = "teal" },
}
for idx, it in ipairs(autoSellItems) do
	local rowY = 0.19 + (idx - 1) * 0.165
	local row = UI.frame(autoSellPanel, {
		Name = "Row_" .. it.Key,
		Size = UDim2.fromScale(0.90, 0.145),
		Position = UDim2.fromScale(0.05, rowY),
		ZIndex = 37,
	})
	local dot, _ = UI.panel(row, {
		Name = "Tag",
		Size = UDim2.fromScale(0.58, 0.92),
		Position = UDim2.fromScale(0, 0.04),
		Color = it.Color,
		Corner = 0.24,
		Shadow = false,
		ZIndex = 37,
	})
	UI.text(dot.Face, it.Label .. " (" .. it.Sub .. ")", {
		Name = "Txt",
		Size = UDim2.fromScale(0.92, 0.86),
		Position = UDim2.fromScale(0.04, 0.07),
		Role = "Small",
		AlignX = Enum.TextXAlignment.Left,
		ZIndex = 38,
	})
	local togBtn = UI.button(row, {
		Name = "Toggle_" .. it.Key,
		Text = "OFF",
		Color = "grey",
		Size = UDim2.fromScale(0.38, 0.92),
		Position = UDim2.fromScale(1, 0.04),
		AnchorPoint = Vector2.new(1, 0),
		Role = "Small",
		Corner = 0.26,
		ZIndex = 38,
		Sound = false,
	})
	togBtn.Activated:Connect(function()
		local cfg = currentAutoSell()
		cfg[it.Key] = not (cfg[it.Key] == true)
		saveAutoSell(cfg)
	end)
	autoSellRows[it.Key] = { Button = togBtn }
end

local shinyGuardRow = UI.frame(autoSellPanel, {
	Name = "ShinyGuard",
	Size = UDim2.fromScale(0.90, 0.12),
	Position = UDim2.fromScale(0.05, 0.86),
	ZIndex = 37,
})
UI.icon(shinyGuardRow, "sparkle", {
	Name = "Icon",
	Size = UDim2.fromScale(0.11, 0.82),
	Position = UDim2.fromScale(0, 0.5),
	AnchorPoint = Vector2.new(0, 0.5),
	AspectAxis = Enum.DominantAxis.Height,
	ZIndex = 38,
})
UI.text(shinyGuardRow, "Brilhantes (Shiny) sempre protegidos", {
	Name = "Txt",
	Size = UDim2.fromScale(0.86, 0.92),
	Position = UDim2.fromScale(0.13, 0.04),
	Role = "Small",
	Color = "gold",
	AlignX = Enum.TextXAlignment.Left,
	StrokeMult = 0.4,
	ZIndex = 38,
})

refreshAutoSellUi = function()
	local cfg = currentAutoSell()
	local activeCount = 0
	for _, rar in ipairs(Summon.AutoSellRarities) do
		if cfg[rar] == true then
			activeCount += 1
		end
	end
	for _, it in ipairs(autoSellItems) do
		local entry = autoSellRows[it.Key]
		if entry then
			local on = cfg[it.Key] == true
			UI.setText(entry.Button, if on then "ON" else "OFF")
			UI.paint(entry.Button, if on then "green" else "grey")
		end
	end
	if activeCount > 0 then
		UI.setText(autoSellBtn, "AUTO-SELL (" .. activeCount .. ")")
		UI.paint(autoSellBtn, "gold")
	else
		UI.setText(autoSellBtn, "AUTO-SELL")
		UI.paint(autoSellBtn, "panelAlt")
	end
end

autoSellBtn.Activated:Connect(function()
	if busy then
		return
	end
	UI.play("click")
	autoSellPanel.Visible = not autoSellPanel.Visible
	if autoSellPanel.Visible then
		refreshAutoSellUi()
	end
end)

-- Garante que BannerRail, RatesRail e BottomDock fiquem impecaveis tanto no PC quanto no celular
local function layoutBannerRails()
	local W, H = bannerHud.AbsoluteSize.X, bannerHud.AbsoluteSize.Y
	if H < 40 then
		return
	end
	local compact = (H <= 460 or W <= 840)
	local topBottom = math.floor(H * 0.014) + math.max(46, math.floor(topBar.AbsoluteSize.Y)) + 6
	local railH = math.max(120, H - topBottom - math.floor(H * 0.04))
	local leftW = if compact then 0.185 else 0.168
	local rightW = if compact then 0.185 else 0.175
	leftRail.Position = UDim2.new(0.014, 0, 0, topBottom)
	leftRail.Size = UDim2.new(leftW, 0, 0, math.min(math.floor(H * (if compact then 0.72 else 0.68)), railH))
	local rightH = math.min(math.floor(H * (if compact then 0.56 else 0.55)), math.max(120, railH - 48))
	rightRail.Position = UDim2.new(0.986, 0, 0, topBottom)
	rightRail.Size = UDim2.new(rightW, 0, 0, rightH)
	autoSellBtn.AnchorPoint = Vector2.new(1, 0)
	autoSellBtn.Position = UDim2.new(0.986, 0, 0, topBottom + rightH + 6)
	autoSellBtn.Size = UDim2.new(rightW, 0, 0, math.clamp(math.floor(H * 0.068), 34, 46))
	autoSellPanel.Position = UDim2.new(1 - rightW - 0.025, 0, 0, topBottom + rightH + 44)
	local dock = bannerHud:FindFirstChild("BottomDock")
	if dock and dock:IsA("GuiObject") then
		dock.Size = UDim2.fromScale(if compact then 0.56 else 0.54, if compact then 0.22 else 0.185)
	end
end
bannerHud:GetPropertyChangedSignal("AbsoluteSize"):Connect(layoutBannerRails)
topBar:GetPropertyChangedSignal("AbsoluteSize"):Connect(layoutBannerRails)
task.defer(layoutBannerRails)

UI.icon(rightRail, "sparkle", {
	Name = "HeaderIcon",
	Size = UDim2.fromScale(0.15, 0.08),
	Position = UDim2.fromScale(0.05, 0.025),
	AspectAxis = Enum.DominantAxis.Height,
	ZIndex = 26,
})
UI.text(rightRail, "CHANCES", {
	Name = "Header",
	Size = UDim2.fromScale(0.72, 0.09),
	Position = UDim2.fromScale(0.22, 0.025),
	Role = "Small",
	Color = "gold",
	AlignX = Enum.TextXAlignment.Left,
	StrokeMult = 0.5,
	ZIndex = 26,
})
local rateRows = {}
local rateCount = #Summon.RarityOrder
local rowStep = if rateCount >= 5 then 0.108 else 0.142
local rowHeight = if rateCount >= 5 then 0.096 else 0.125
local rowStartY = if rateCount >= 5 then 0.110 else 0.125
for i, r in ipairs(Summon.RarityOrder) do
	local row, rface = UI.panel(rightRail, {
		Name = "Rate_" .. r,
		Size = UDim2.fromScale(0.90, rowHeight),
		Position = UDim2.fromScale(0.05, rowStartY + (i - 1) * rowStep),
		Color = rarityColor(r),
		Corner = T.Corner.Pill,
		Shadow = false,
		ZIndex = 26,
	})
	local nameLbl = UI.text(rface, UI.upper(Summon.RarityName[r]), { Name = "Name", Size = UDim2.fromScale(0.48, 0.78), Position = UDim2.fromScale(0.06, 0.11), Role = "Small", AlignX = Enum.TextXAlignment.Left, ZIndex = 27 })
	local valLbl = UI.text(rface, "", { Name = "Value", Size = UDim2.fromScale(0.42, 0.78), Position = UDim2.fromScale(0.94, 0.11), AnchorPoint = Vector2.new(1, 0), Role = "Small", AlignX = Enum.TextXAlignment.Right, ZIndex = 27 })
	if r == "Lendario" or r == "Secreto" then
		UI.shine(row, if r == "Secreto" then Color3.fromRGB(230, 232, 245) else nil)
	end
	rateRows[r] = { Name = nameLbl, Value = valLbl }
end

local shinyRow = UI.frame(rightRail, { Name = "ShinyRow", Size = UDim2.fromScale(0.90, 0.072), Position = UDim2.fromScale(0.05, 0.660), ZIndex = 26 })
UI.icon(shinyRow, "sparkle", {
	Name = "Icon",
	Size = UDim2.fromScale(0.16, 0.88),
	Position = UDim2.fromScale(0, 0.5),
	AnchorPoint = Vector2.new(0, 0.5),
	AspectAxis = Enum.DominantAxis.Height,
	ZIndex = 27,
})
UI.text(shinyRow, "Brilhante: " .. pct(Summon.ShinyChance), {
	Name = "Shiny",
	Size = UDim2.fromScale(0.80, 1),
	Position = UDim2.fromScale(0.18, 0),
	Role = "Small",
	Color = "gold",
	AlignX = Enum.TextXAlignment.Left,
	StrokeMult = 0.5,
	ZIndex = 27,
})

local featuredRow = UI.frame(rightRail, { Name = "FeaturedRow", Size = UDim2.fromScale(0.90, 0.095), Position = UDim2.fromScale(0.05, 0.745), ZIndex = 26 })
UI.icon(featuredRow, "star", {
	Name = "Icon",
	Size = UDim2.fromScale(0.16, 0.84),
	Position = UDim2.fromScale(0, 0.5),
	AnchorPoint = Vector2.new(0, 0.5),
	AspectAxis = Enum.DominantAxis.Height,
	ZIndex = 27,
})
local bannerLabel = UI.text(featuredRow, "", {
	Name = "WeeklyFeatured",
	Size = UDim2.fromScale(0.80, 1),
	Position = UDim2.fromScale(0.18, 0),
	Role = "Small",
	Color = "lendario",
	AlignX = Enum.TextXAlignment.Left,
	StrokeMult = 0.5,
	ZIndex = 27,
})

local freeHolder, freeFace = UI.panel(rightRail, {
	Name = "FreeTickets",
	Size = UDim2.fromScale(0.90, 0.110),
	Position = UDim2.fromScale(0.05, 0.860),
	Color = "green",
	Corner = T.Corner.Pill,
	Shadow = false,
	Visible = false,
	ZIndex = 26,
})
UI.icon(freeFace, "ticket", { Size = UDim2.fromScale(0.18, 0.84), Position = UDim2.fromScale(0.05, 0.5), AnchorPoint = Vector2.new(0, 0.5), AspectAxis = Enum.DominantAxis.Height, ZIndex = 28 })
local freeLabel = UI.text(freeFace, "", { Name = "Text", Size = UDim2.fromScale(0.72, 0.8), Position = UDim2.fromScale(0.26, 0.1), Role = "Small", AlignX = Enum.TextXAlignment.Left, ZIndex = 28 })

-- === 4. PLACAS DE NOME FLUTUANTES DOS 3 PERSONAGENS DO PALCO ===
local nameplatesLayer = UI.frame(bannerHud, { Name = "Nameplates", Size = UDim2.fromScale(1, 1), ZIndex = 24 })
local slotCards = {}
for i = 1, 3 do
	local isHero = (i == 2)
	local w = if isHero then 0.175 else 0.145
	local h = if isHero then 0.098 else 0.084
	local defaultX = if i == 1 then 0.295 elseif i == 2 then 0.50 else 0.705
	local defaultY = if isHero then 0.655 else 0.675

	local card, stroke = makeGlassCard(nameplatesLayer, "SlotPlate_" .. i, UDim2.fromScale(w, h), UDim2.fromScale(defaultX, defaultY), Vector2.new(0.5, 0.2), 12, if isHero then 26 else 25)
	UI.clampHeight(card, if isHero then 46 else 40, if isHero then 82 else 68)
	card.BackgroundTransparency = 0.16

	local topStripe = Instance.new("Frame")
	topStripe.Name = "RarityBar"
	topStripe.Size = UDim2.new(0.76, 0, 0, 4)
	topStripe.Position = UDim2.new(0.5, 0, 0, 4)
	topStripe.AnchorPoint = Vector2.new(0.5, 0)
	topStripe.BorderSizePixel = 0
	topStripe.ZIndex = 27
	topStripe.Parent = card
	do
		local rc = Instance.new("UICorner")
		rc.CornerRadius = UDim.new(1, 0)
		rc.Parent = topStripe
	end

	-- Selo dourado flutuante acima da placa do Lendario Central (com icone trophy personalizado)
	local crownPill, crownText = nil, nil
	if isHero then
		local cp, cface = UI.panel(card, {
			Name = "HeroCrown",
			Size = UDim2.fromScale(0.82, 0.36),
			Position = UDim2.fromScale(0.5, -0.06),
			AnchorPoint = Vector2.new(0.5, 0.5),
			Color = "lendario",
			Corner = T.Corner.Pill,
			Shadow = false,
			ZIndex = 29,
		})
		crownPill = cp
		UI.icon(cface, "trophy", {
			Name = "Icon",
			Size = UDim2.fromScale(0.16, 0.80),
			Position = UDim2.fromScale(0.05, 0.5),
			AnchorPoint = Vector2.new(0, 0.5),
			AspectAxis = Enum.DominantAxis.Height,
			ZIndex = 30,
		})
		crownText = UI.text(cface, "DESTAQUE PRINCIPAL", {
			Name = "Txt",
			Size = UDim2.fromScale(0.74, 0.84),
			Position = UDim2.fromScale(0.22, 0.08),
			Role = "Small",
			AlignX = Enum.TextXAlignment.Left,
			StrokeMult = 0.5,
			ZIndex = 30,
		})
	end

	local typeIcon = UI.icon(card, "classe_espadachim", {
		Name = "TypeIcon",
		Size = UDim2.fromScale(0.22, 0.62),
		Position = UDim2.fromScale(0.05, if isHero then 0.56 else 0.52),
		AnchorPoint = Vector2.new(0, 0.5),
		AspectAxis = Enum.DominantAxis.Height,
		ZIndex = 27,
	})
	local nameLbl = UI.text(card, "", {
		Name = "CharName",
		Size = UDim2.fromScale(0.68, 0.40),
		Position = UDim2.new(0.28, 0, if isHero then 0.24 else 0.22, 2),
		Role = if isHero then "Heading" else "Body",
		AlignX = Enum.TextXAlignment.Left,
		ZIndex = 27,
	})
	local metaLbl = UI.text(card, "", {
		Name = "CharMeta",
		Size = UDim2.fromScale(0.68, 0.28),
		Position = UDim2.fromScale(0.28, 0.68),
		Role = "Small",
		Color = "gold",
		AlignX = Enum.TextXAlignment.Left,
		StrokeMult = 0.5,
		ZIndex = 27,
	})

	slotCards[i] = {
		Card = card,
		Stroke = stroke,
		TopStripe = topStripe,
		CrownPill = crownPill,
		CrownText = crownText,
		TypeIcon = typeIcon,
		NameLabel = nameLbl,
		MetaLabel = metaLbl,
		DefaultX = defaultX,
		DefaultY = defaultY,
		IsHero = isHero,
	}
end

refreshSlotNameplates = function()
	local featured = BannerStage.GetFeatured()
	if #featured == 0 then
		featured = StageThemes.ResolveFeatured(selectedBannerId, PORTAL, weeklyCharId)
	end
	for i = 1, 3 do
		local sc = slotCards[i]
		local pick = featured[i]
		if pick and pick.Def then
			sc.Card.Visible = true
			local rInfo = StageThemes.RarityColors[pick.Def.Rarity] or StageThemes.RarityColors.Epico
			sc.Stroke.Color = rInfo.Main
			sc.TopStripe.BackgroundColor3 = rInfo.Main
			sc.NameLabel.Text = UI.upper(pick.Def.Name or pick.Id)
			local tKey = pick.Def.Type or "Neutro"
			UI.setIcon(sc.TypeIcon, UI.TypeIcon[tKey] or "star")
			sc.MetaLabel.Text = rInfo.Label .. " \u{b7} " .. UI.upper(typeName(tKey))
			sc.MetaLabel.TextColor3 = rInfo.Glow
			if sc.CrownText then
				local bCfgCur = Summon.GetBanner(selectedBannerId)
				if bCfgCur and bCfgCur.CommonOnly then
					sc.CrownText.Text = "RECRUTA EM DESTAQUE"
				elseif portal.Banner and bannerName and (pick.Def.Name == bannerName or pick.Id == weeklyCharId) then
					sc.CrownText.Text = "DESTAQUE SEMANAL"
				else
					sc.CrownText.Text = "LEND\u{c1}RIO DO BANNER"
				end
			end
		else
			sc.Card.Visible = false
		end
	end
end

startNameplateSync = function()
	stopNameplateSync()
	nameplateConn = RunService.RenderStepped:Connect(function()
		if not bannerHud.Visible then
			return
		end
		local cam = workspace.CurrentCamera
		if not cam then
			return
		end
		local vs = cam.ViewportSize
		if vs.X < 10 or vs.Y < 10 then
			return
		end
		local anchors = BannerStage.GetSlotScreenAnchors()
		for i = 1, 3 do
			local sc = slotCards[i]
			local a = anchors[i]
			if a and a.Visible then
				local sx = math.clamp(a.Pos.X / vs.X, 0.295, 0.705)
				local sy = math.clamp(a.Pos.Y / vs.Y, 0.56, 0.675)
				sc.Card.Position = UDim2.fromScale(sx, sy)
			else
				sc.Card.Position = UDim2.fromScale(sc.DefaultX, sc.DefaultY)
			end
		end
	end)
end

-- === 5. DOCA INFERIOR: GARANTIA DE LENDARIO + BOTOES DE INVOCAR ===
local bottomDock, bottomDockStroke = makeGlassCard(bannerHud, "BottomDock", UDim2.fromScale(0.58, 0.185), UDim2.fromScale(0.5, 0.982), Vector2.new(0.5, 1), 16, 26)
UI.clampHeight(bottomDock, 92, 134)
local bannerMsg = UI.text(bannerHud, "", {
	Name = "BannerMessage",
	Size = UDim2.fromScale(0.56, 0.042),
	Position = UDim2.fromScale(0.5, 0.785),
	AnchorPoint = Vector2.new(0.5, 1),
	Role = "Small",
	Color = "hpLow",
	ZIndex = 29,
})

local pityRow = UI.frame(bottomDock, { Name = "PityRow", Size = UDim2.fromScale(0.93, 0.25), Position = UDim2.fromScale(0.035, 0.07), ZIndex = 27 })
UI.icon(pityRow, "trophy", {
	Name = "PityIcon",
	Size = UDim2.fromScale(0.055, 0.88),
	Position = UDim2.fromScale(0, 0.5),
	AnchorPoint = Vector2.new(0, 0.5),
	AspectAxis = Enum.DominantAxis.Height,
	ZIndex = 28,
})
UI.text(pityRow, "GARANTIA LEND\u{c1}RIO", {
	Name = "PityTitle",
	Size = UDim2.fromScale(0.30, 1),
	Position = UDim2.fromScale(0.065, 0),
	Role = "Small",
	Color = "gold",
	AlignX = Enum.TextXAlignment.Left,
	StrokeMult = 0.5,
	ZIndex = 28,
})
local pityBar = UI.bar(pityRow, { Name = "Pity", Size = UDim2.fromScale(0.62, 0.74), Position = UDim2.fromScale(0.38, 0.13), FillColor = "lendario", Value = 0, ZIndex = 28 })
local pityValue = UI.text(pityBar, "", {
	Name = "PityValue",
	Size = UDim2.fromScale(0.92, 0.90),
	Position = UDim2.fromScale(0.5, 0.5),
	AnchorPoint = Vector2.new(0.5, 0.5),
	Role = "Small",
	Color = "onDark",
	ZIndex = 30,
})

local actionsRow = UI.frame(bottomDock, { Name = "ActionsRow", Size = UDim2.fromScale(0.93, 0.51), Position = UDim2.fromScale(0.035, 0.37), ZIndex = 27 })

local function summonButton(name, x, w, colorKey, shine, bonusTag)
	local b, face = UI.button(actionsRow, {
		Name = name,
		Color = colorKey or "blue",
		AnimatedBg = true,
		Size = UDim2.fromScale(w, 1),
		Position = UDim2.fromScale(x, 0),
		Corner = 0.36,
		Sound = false,
		ZIndex = 28,
	})
	local minTouch = Instance.new("UISizeConstraint")
	minTouch.MinSize = Vector2.new(88, 44)
	minTouch.Parent = b
	UI.text(face, "", {
		Name = "Title",
		Size = UDim2.fromScale(0.92, 0.44),
		Position = UDim2.fromScale(0.5, 0.06),
		AnchorPoint = Vector2.new(0.5, 0),
		AlignX = Enum.TextXAlignment.Center,
		Role = "Body",
		ZIndex = 29,
	})
	local price = UI.frame(face, {
		Name = "Price",
		Size = UDim2.fromScale(0.92, 0.42),
		Position = UDim2.fromScale(0.5, 0.51),
		AnchorPoint = Vector2.new(0.5, 0),
		ZIndex = 29,
	})
	local iconImg = UI.icon(price, "coin", {
		Name = "Icon",
		Size = UDim2.fromScale(0.90, 0.90),
		Position = UDim2.fromScale(0.35, 0.5),
		AnchorPoint = Vector2.new(0, 0.5),
		AspectAxis = Enum.DominantAxis.Height,
		ZIndex = 30,
	})
	local t = UI.text(price, "", {
		Name = "Value",
		Size = UDim2.fromScale(0.72, 0.92),
		Position = UDim2.fromScale(0.5, 0.5),
		AnchorPoint = Vector2.new(0, 0.5),
		Role = "Body",
		AlignX = Enum.TextXAlignment.Left,
		ZIndex = 30,
	})
	local function centerPriceGroup()
		local pw, ph = UI.unscaledSize(price)
		if pw <= 1 or ph <= 1 then
			return
		end
		local sc = price.AbsoluteSize.X / pw
		local iconW = math.floor(ph * 0.90 + 0.5)
		local textW = if sc > 0.05 then math.ceil(t.TextBounds.X / sc) else math.floor(ph * 1.6)
		local gap = math.clamp(math.floor(ph * 0.22), 5, 8)
		local totalW = iconW + gap + textW
		local startX = math.max(0, math.floor((pw - totalW) / 2 + 0.5))
		iconImg.Position = UDim2.new(0, startX, 0.5, 0)
		t.Position = UDim2.new(0, startX + iconW + gap, 0.5, 0)
	end
	t:GetPropertyChangedSignal("TextBounds"):Connect(centerPriceGroup)
	t:GetPropertyChangedSignal("Text"):Connect(function()
		task.defer(centerPriceGroup)
	end)
	price:GetPropertyChangedSignal("AbsoluteSize"):Connect(centerPriceGroup)
	task.defer(centerPriceGroup)
	if shine then
		UI.shine(b)
	end
	-- Etiqueta inclinada "+1 bonus" no canto superior direito do botao INVOCAR 10 (fiel a arte INVOCACAO!)
	if bonusTag then
		local tag, tface = UI.panel(b, {
			Name = "BonusTag",
			Color = "ribbonPink",
			Corner = 0.38,
			Shadow = false,
			Size = UDim2.fromScale(0.36, 0.42),
			Position = UDim2.fromScale(0.98, -0.18),
			AnchorPoint = Vector2.new(0.82, 0.2),
			StrokeColor = T.GoldTrim,
			StrokeMult = 0.72,
			ZIndex = 33,
		})
		tag.Rotation = 10
		UI.text(tface, bonusTag, { Name = "Text", Size = UDim2.fromScale(0.92, 0.84), Position = UDim2.fromScale(0.04, 0.08), Role = "Small", Color = "goldSoft", ZIndex = 34 })
	end
	return b
end
local one = summonButton("Summon1", 0, 0.485, "blue", false, nil)
local three = summonButton("Summon3", 0.345, 0.31, "purple", false, nil)
three.Visible = false
local ten = summonButton("Summon10", 0.515, 0.485, "lendario", true, "10x B\u{d4}NUS")

local lockedDock, lockedDockFace = UI.panel(actionsRow, {
	Name = "LockedBannerDock",
	Size = UDim2.fromScale(1, 1),
	Color = "slot",
	Corner = 0.24,
	Shadow = false,
	Visible = false,
	ZIndex = 30,
})
UI.stroke(lockedDockFace, T.Palette.red, 1.2)
UI.icon(lockedDockFace, "lock", {
	Name = "LockIcon",
	Size = UDim2.fromScale(0.09, 0.72),
	Position = UDim2.fromScale(0.03, 0.5),
	AnchorPoint = Vector2.new(0, 0.5),
	DominantAxis = Enum.DominantAxis.Height,
	ZIndex = 31,
})
local lockedDockText = UI.text(lockedDockFace, "", {
	Name = "Label",
	Size = UDim2.fromScale(0.84, 0.84),
	Position = UDim2.fromScale(0.13, 0.08),
	Role = "Body",
	Color = "gold",
	AlignX = Enum.TextXAlignment.Left,
	ZIndex = 31,
})

local function setSummonButton(b, title, cost, icon, free)
	local face = b.Face
	face.Title.Text = title
	UI.setIcon(face.Price.Icon, if free then "ticket" else icon)
	face.Price.Value.Text = if free then "GR\u{c1}TIS" else UI.fmt(cost)
end

refreshMain = function()
	if not profile then
		return
	end
	local gems = portal.Currency == "Gems"
	local icon = if gems then "gem" else "coin"
	local bCfg = Summon.GetBanner(selectedBannerId)
	local theme = StageThemes.GetTheme(selectedBannerId, PORTAL)

	-- Titulo e cores tematicas tanto na janela padrao quanto no HUD 3D
	local fullTitle = UI.upper(portal.Name) .. " \u{b7} " .. UI.upper(bCfg.Short or bCfg.Name)
	if currentTab == "Portal" then
		win.Title.Text = fullTitle
		UI.paint(win.Header, if gems then "lendario" else "header")
	end
	hudTitleLabel.Text = fullTitle
	hudTaglineLabel.Text = theme.Tagline
	hudTaglineLabel.TextColor3 = theme.Accent
	titleAccentBar.BackgroundColor3 = theme.Primary
	titleCardStroke.Color = theme.Primary
	leftRailStroke.Color = theme.Primary:Lerp(Color3.fromRGB(90, 74, 150), 0.35)
	rightRailStroke.Color = theme.Primary:Lerp(Color3.fromRGB(90, 74, 150), 0.35)
	bottomDockStroke.Color = theme.Primary

	-- Carteira nas duas vistas
	local amount = if gems then (profile.Gems or 0) else (profile.Gold or 0)
	local amtColor = if gems then T.Palette.gems else T.Palette.gold
	UI.setIcon(walletHolder.Icon, icon)
	walletLabel.TextColor3 = amtColor
	UI.countTo(walletLabel, amount)
	UI.setIcon(hudWalletHolder.Icon, icon)
	hudWalletLabel.TextColor3 = amtColor
	UI.countTo(hudWalletLabel, amount)

	-- Chances
	local accLevel = (profile.Account and profile.Account.Level) or 1
	local ratesNow = Summon.RatesFor(PORTAL, profile.Benefits, accLevel, selectedBannerId)
	local lucky = PORTAL == "Comum" and not bCfg.CommonOnly and Benefits.Has(profile, "SorteEmDobro")
	for _, r in ipairs(Summon.RarityOrder) do
		local text
		if r == "Secreto" then
			if bCfg.NoSecret or bCfg.CommonOnly then
				text = "0%"
			elseif accLevel >= (Summon.SecretMinAccountLevel or 15) then
				text = pct(ratesNow.Secreto or Summon.SecretChanceFor(PORTAL))
				if (portal.SecretChanceMultiplier or 1) > 1 then
					text ..= string.format(" x%d", portal.SecretChanceMultiplier)
				end
			else
				text = "Nv." .. tostring(Summon.SecretMinAccountLevel or 15) .. "+"
			end
		else
			text = pct(ratesNow[r] or 0)
			if lucky and (r == "Epico" or r == "Lendario") then
				text ..= " x2"
			end
		end
		rateRows[r].Value.Text = text
	end
	if portal.Banner and not bCfg.CommonOnly then
		bannerLabel.Text = if bannerName
			then string.format("%s (%s)", bannerName, pct((ratesNow.Lendario or 0) * portal.Banner.Share))
			else "Banner " .. (bCfg.Short or bCfg.Name)
	else
		bannerLabel.Text = bCfg.Subtitle or bCfg.Name
	end

	-- Pity & Tickets
	local pity = (profile.SummonPity and profile.SummonPity[portal.PityKey]) or 0
	if bCfg.NoPity then
		pityValue.Text = "100% COMUM \u{b7} SEM PITY"
		UI.setBar(pityBar, 0, "comum")
	else
		pityValue.Text = string.format("%d/%d", pity, portal.PityAt)
		UI.setBar(pityBar, pity / portal.PityAt, "lendario")
	end
	local free = (profile.Tickets and profile.Tickets[portal.PityKey]) or 0
	local allowTicket = free > 0 and not bCfg.NoTickets
	freeHolder.Visible = allowTicket
	freeLabel.Text = free .. " gr\u{e1}tis"

	-- Botoes de invocacao (ou aviso de banner trancado pelo Ginasio)
	local cost1, cost10 = Summon.CostsFor(PORTAL, selectedBannerId)
	local lockReason = lockedBannerReason(selectedBannerId)
	local quick = Benefits.Has(profile, "InvocacaoRapida") and CS.Current.FastSummon3x ~= false
	if lockReason then
		one.Visible = false
		three.Visible = false
		ten.Visible = false
		lockedDock.Visible = true
		lockedDockText.Text = lockReason
	else
		lockedDock.Visible = false
		one.Visible = true
		ten.Visible = true
		three.Visible = quick
		if quick then
			one.Size = UDim2.fromScale(0.315, 1)
			one.Position = UDim2.fromScale(0, 0)
			three.Size = UDim2.fromScale(0.315, 1)
			three.Position = UDim2.fromScale(0.342, 0)
			ten.Size = UDim2.fromScale(0.315, 1)
			ten.Position = UDim2.fromScale(0.685, 0)
		else
			one.Size = UDim2.fromScale(0.485, 1)
			one.Position = UDim2.fromScale(0, 0)
			ten.Size = UDim2.fromScale(0.485, 1)
			ten.Position = UDim2.fromScale(0.515, 0)
		end
		setSummonButton(one, "INVOCAR 1", cost1, icon, allowTicket)
		setSummonButton(three, "INVOCAR " .. Benefits.QuickSummonCount, cost1 * Benefits.QuickSummonCount, icon, false)
		setSummonButton(ten, "INVOCAR 10", cost10, icon, false)
	end
	updateBannerSelection()
	if refreshAutoSellUi then
		refreshAutoSellUi()
	end

	-- Placas dos 3 personagens em destaque
	refreshSlotNameplates()
	if win.IsOpen() and currentTab == "Portal" and not nameplateConn then
		startNameplateSync()
	end
end

--------------------------------------------------------------------
-- Animacao de Destaque 3D na Frente da Tela + Efeitos Sonoros + Portal
--------------------------------------------------------------------
local function portalModel()
	local folder = workspace:FindFirstChild("Map") and workspace.Map:FindFirstChild("Portals")
	return folder and folder:FindFirstChild("Portal" .. PORTAL)
end

local function clonePreviewModel(modelName: string): Model?
	local folder = ReplicatedStorage:FindFirstChild("CharacterPreviews")
	local src = folder and (folder:FindFirstChild(modelName) or folder:FindFirstChild("Kaen"))
	if not src then
		return nil
	end
	return src:Clone()
end

local function frameFullBodyCamera(view: ViewportFrame, model: Model)
	local cf, size = model:GetBoundingBox()
	local root = model:FindFirstChild("HumanoidRootPart") or model:FindFirstChild("Head")
	local front = if root then root.CFrame.LookVector else Vector3.new(0, 0, -1)
	front = Vector3.new(front.X, 0, front.Z)
	front = if front.Magnitude > 0.01 then front.Unit else Vector3.new(0, 0, -1)
	local target = cf.Position + Vector3.new(0, size.Y * 0.03, 0)
	local radius = math.max(size.Y * 0.56, math.max(size.X, size.Z) * 0.62)
	local dist = radius / math.tan(math.rad(18))
	local cam = view:FindFirstChildOfClass("Camera") or Instance.new("Camera")
	cam.FieldOfView = 36
	cam.Parent = view
	view.CurrentCamera = cam
	return { Cam = cam, Target = target, Front = front, Dist = dist, Height = size.Y }
end

local function frameChestCamera(view: ViewportFrame, model: Model)
	local head = model:FindFirstChild("Head")
	local root = model:FindFirstChild("HumanoidRootPart") or head
	if not head or not root then
		return frameFullBodyCamera(view, model)
	end
	local front = root.CFrame.LookVector
	front = Vector3.new(front.X, 0, front.Z)
	front = if front.Magnitude > 0.01 then front.Unit else Vector3.new(0, 0, -1)
	local target = head.Position - Vector3.new(0, head.Size.Y * 0.35, 0)
	local dist = head.Size.Y * 1.65 / math.tan(math.rad(17))
	local cam = view:FindFirstChildOfClass("Camera") or Instance.new("Camera")
	cam.FieldOfView = 34
	cam.Parent = view
	view.CurrentCamera = cam
	return { Cam = cam, Target = target, Front = front, Dist = dist, Height = 0 }
end

local sfxPlayers = {}
local function playControlledSfx(soundKey: string)
	local def = UI.Sounds[soundKey]
	if not def then
		return
	end
	pcall(function()
		local s = sfxPlayers[soundKey]
		if not s then
			s = Instance.new("Sound")
			s.Name = "GachaSfx_" .. soundKey
			s.SoundId = "rbxassetid://" .. def.Id
			s.Volume = def.Volume or 0.6
			s.PlaybackSpeed = def.Pitch or 1
			s.SoundGroup = SoundService:FindFirstChild("Efeitos")
			s.Parent = SoundService
			sfxPlayers[soundKey] = s
		end
		s.TimePosition = 0
		s:Play()
	end)
end

local function stopShowcaseSfx()
	for _, s in pairs(sfxPlayers) do
		pcall(function()
			if s.IsPlaying then
				s:Stop()
			end
		end)
	end
end

-- Overlay de revelacao com personagem 3D girando na frente da tela
local showcase = UI.frame(canvas, { Name = "SummonShowcase", Size = UDim2.fromScale(1, 1), Position = UDim2.fromScale(0, 0), Visible = false, ZIndex = 40 })
local showScrim = Instance.new("Frame")
showScrim.Name = "Scrim"
showScrim.Size = UDim2.fromScale(3, 3)
showScrim.Position = UDim2.fromScale(0.5, 0.5)
showScrim.AnchorPoint = Vector2.new(0.5, 0.5)
showScrim.BackgroundColor3 = Color3.fromRGB(10, 6, 26)
showScrim.BackgroundTransparency = 1
showScrim.BorderSizePixel = 0
showScrim.ZIndex = 40
showScrim.Parent = showcase

local showBurstBg = Instance.new("ImageLabel")
showBurstBg.Name = "Sunburst"
showBurstBg.BackgroundTransparency = 1
showBurstBg.Image = "rbxassetid://" .. tostring(UI.Icons.summon_sunburst)
showBurstBg.ImageTransparency = 1
showBurstBg.Size = UDim2.fromScale(0.85, 0.85)
showBurstBg.Position = UDim2.fromScale(0.5, 0.47)
showBurstBg.AnchorPoint = Vector2.new(0.5, 0.5)
showBurstBg.ZIndex = 41
showBurstBg.Parent = showcase
do
	local ar = Instance.new("UIAspectRatioConstraint")
	ar.AspectRatio = 1
	ar.Parent = showBurstBg
end

local showRing = Instance.new("Frame")
showRing.Name = "PulseRing"
showRing.Size = UDim2.fromScale(0.28, 0.28)
showRing.Position = UDim2.fromScale(0.5, 0.47)
showRing.AnchorPoint = Vector2.new(0.5, 0.5)
showRing.BackgroundTransparency = 1
showRing.Visible = false
showRing.ZIndex = 42
showRing.Parent = showcase
do
	local ar = Instance.new("UIAspectRatioConstraint")
	ar.AspectRatio = 1
	ar.Parent = showRing
	local rc = Instance.new("UICorner")
	rc.CornerRadius = UDim.new(0.5, 0)
	rc.Parent = showRing
end
local showRingStroke = Instance.new("UIStroke")
showRingStroke.Thickness = 5
showRingStroke.Color = T.Palette.gold
showRingStroke.Parent = showRing

local orbCore = Instance.new("Frame")
orbCore.Name = "ChargeOrb"
orbCore.Size = UDim2.fromScale(0.18, 0.18)
orbCore.Position = UDim2.fromScale(0.5, 0.47)
orbCore.AnchorPoint = Vector2.new(0.5, 0.5)
orbCore.BackgroundColor3 = Color3.new(1, 1, 1)
orbCore.BorderSizePixel = 0
orbCore.Visible = false
orbCore.ZIndex = 43
orbCore.Parent = showcase
do
	local ar = Instance.new("UIAspectRatioConstraint")
	ar.AspectRatio = 1
	ar.Parent = orbCore
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0.5, 0)
	c.Parent = orbCore
end
local orbScale = Instance.new("UIScale")
orbScale.Parent = orbCore

local fxLayer = UI.frame(showcase, { Name = "Particles", Size = UDim2.fromScale(1, 1), ZIndex = 42 })

local heroHolder = UI.frame(showcase, { Name = "HeroStage", Size = UDim2.fromScale(0.46, 0.58), Position = UDim2.fromScale(0.5, 0.46), AnchorPoint = Vector2.new(0.5, 0.5), Aspect = 0.9, ZIndex = 44 })
local heroScale = Instance.new("UIScale")
heroScale.Scale = 0.1
heroScale.Parent = heroHolder

local showView = Instance.new("ViewportFrame")
showView.Name = "HeroViewport"
showView.Size = UDim2.fromScale(1, 1)
showView.BackgroundTransparency = 1
showView.Ambient = Color3.fromRGB(205, 200, 224)
showView.LightColor = Color3.fromRGB(255, 250, 238)
showView.LightDirection = Vector3.new(-0.35, -0.9, -0.55)
showView.ZIndex = 45
showView.Parent = heroHolder

local rarityBanner, rarityBannerFace = UI.panel(showcase, { Name = "RarityBanner", Size = UDim2.fromScale(0.38, 0.085), Position = UDim2.fromScale(0.5, 0.09), AnchorPoint = Vector2.new(0.5, 0.5), Color = "lendario", Corner = T.Corner.Pill, ZIndex = 46, Visible = false })
local rarityIconL = UI.icon(rarityBannerFace, "star", { Name = "IconL", Size = UDim2.fromScale(0.12, 0.78), Position = UDim2.fromScale(0.05, 0.5), AnchorPoint = Vector2.new(0, 0.5), AspectAxis = Enum.DominantAxis.Height, ZIndex = 47 })
local rarityIconR = UI.icon(rarityBannerFace, "star", { Name = "IconR", Size = UDim2.fromScale(0.12, 0.78), Position = UDim2.fromScale(0.95, 0.5), AnchorPoint = Vector2.new(1, 0.5), AspectAxis = Enum.DominantAxis.Height, ZIndex = 47 })
local rarityBannerLabel = UI.text(rarityBannerFace, "", { Name = "Text", Size = UDim2.fromScale(0.68, 0.78), Position = UDim2.fromScale(0.16, 0.11), Role = "Heading", ZIndex = 47 })

local nameBanner = UI.frame(showcase, { Name = "NameBanner", Size = UDim2.fromScale(0.68, 0.17), Position = UDim2.fromScale(0.5, 0.76), AnchorPoint = Vector2.new(0.5, 0.5), Visible = false, ZIndex = 46 })
local heroNameLabel = UI.text(nameBanner, "", { Name = "HeroName", Size = UDim2.fromScale(1, 0.44), Position = UDim2.fromScale(0, 0), Role = "Title", Color = "onDark", ZIndex = 47 })
local heroSubLabel = UI.text(nameBanner, "", { Name = "HeroMeta", Size = UDim2.fromScale(1, 0.28), Position = UDim2.fromScale(0, 0.46), Role = "Body", Color = "gold", ZIndex = 47 })
local heroTagsLabel = UI.text(nameBanner, "", { Name = "HeroTags", Size = UDim2.fromScale(1, 0.22), Position = UDim2.fromScale(0, 0.76), Role = "Small", Color = "inkSoft", ZIndex = 47 })

local showFlash = Instance.new("Frame")
showFlash.Name = "Flash"
showFlash.Size = UDim2.fromScale(1, 1)
showFlash.Position = UDim2.fromScale(0, 0)
showFlash.BackgroundColor3 = Color3.new(1, 1, 1)
showFlash.BackgroundTransparency = 1
showFlash.BorderSizePixel = 0
showFlash.ZIndex = 48
showFlash.Parent = showcase

local skipFlag = false
local exitShowcaseFlag = false
local skipBtn = UI.button(showcase, {
	Name = "SkipShowcase",
	Text = "PULAR",
	Icon = "arrow",
	Layout = "row",
	Color = "slot",
	Size = UDim2.fromScale(0.16, 0.085),
	Position = UDim2.fromScale(0.97, 0.94),
	AnchorPoint = Vector2.new(1, 1),
	Role = "Small",
	ZIndex = 50,
	Visible = false,
	OnClick = function()
		skipFlag = true
	end,
})
local exitShowcaseBtn = UI.button(showcase, {
	Name = "ExitShowcase",
	Text = "CONTINUAR",
	Icon = "tick",
	Layout = "row",
	Color = "green",
	Size = UDim2.fromScale(0.24, 0.085),
	Position = UDim2.fromScale(0.5, 0.945),
	AnchorPoint = Vector2.new(0.5, 1),
	MaxSize = Vector2.new(240, 52),
	Role = "Body",
	ZIndex = 50,
	Visible = false,
	OnClick = function()
		exitShowcaseFlag = true
	end,
})

local function triggerWorldPortalBeam(rarity: string, shiny: boolean)
	task.spawn(function()
		local model = portalModel()
		local core = model and model:FindFirstChild("Core")
		if not core then
			return
		end
		local color = rarityColor(rarity)
		local baseColor = core.Color
		local light = core:FindFirstChild("Glow")
		TweenService:Create(core, TweenInfo.new(0.25), { Color = color }):Play()
		if light then
			light.Color = color
			TweenService:Create(light, TweenInfo.new(0.25), { Brightness = 3, Range = 22 }):Play()
		end
		local beam = Instance.new("Part")
		beam.Name = "SummonBeam"
		beam.Shape = Enum.PartType.Cylinder
		beam.Anchored = true
		beam.CanCollide = false
		beam.CanQuery = false
		beam.CanTouch = false
		beam.CastShadow = false
		beam.Material = Enum.Material.Neon
		beam.Color = color
		beam.Transparency = 0.2
		local base = core.Position
		beam.Size = Vector3.new(1, 3, 3)
		beam.CFrame = CFrame.new(base) * CFrame.Angles(0, 0, math.rad(90))
		beam.Parent = workspace
		TweenService:Create(beam, TweenInfo.new(0.45, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
			Size = Vector3.new(80, 3, 3),
			CFrame = CFrame.new(base + Vector3.new(0, 40, 0)) * CFrame.Angles(0, 0, math.rad(90)),
		}):Play()
		task.delay(1.1, function()
			TweenService:Create(beam, TweenInfo.new(0.4), { Transparency = 1, Size = Vector3.new(80, 0.2, 0.2) }):Play()
			TweenService:Create(core, TweenInfo.new(0.5), { Color = baseColor }):Play()
			if light then
				TweenService:Create(light, TweenInfo.new(0.5), { Brightness = 1.5, Range = 16, Color = baseColor }):Play()
			end
			task.delay(0.55, function()
				beam:Destroy()
			end)
		end)
	end)
end

local function pickShowcaseHero(results)
	local best = results[1]
	local bestRank = 0
	for _, r in ipairs(results) do
		local rank = (table.find(Summon.RarityOrder, r.Rarity) or 1) * 10
		if r.Variant then
			rank += 4
		end
		if r.New then
			rank += 1
		end
		if rank > bestRank then
			bestRank = rank
			best = r
		end
	end
	return best
end

local function spawnUiSparkles(color: Color3, count: number)
	UI.clear(fxLayer)
	for i = 1, count do
		local angle = (i / count) * math.pi * 2 + math.rad((i * 19) % 25)
		local star = Instance.new("ImageLabel")
		star.BackgroundTransparency = 1
		star.Image = "rbxassetid://" .. tostring(UI.Icons.sparkle)
		star.ImageColor3 = if i % 3 == 0 then Color3.fromRGB(255, 248, 185) else color
		star.Size = UDim2.fromScale(0.05, 0.05)
		star.Position = UDim2.fromScale(0.5, 0.46)
		star.AnchorPoint = Vector2.new(0.5, 0.5)
		star.ZIndex = 43
		star.Parent = fxLayer
		local ar = Instance.new("UIAspectRatioConstraint")
		ar.AspectRatio = 1
		ar.Parent = star
		local dist = 0.28 + (i % 4) * 0.06
		local tx = 0.5 + math.cos(angle) * dist
		local ty = 0.46 + math.sin(angle) * (dist * 1.1)
		TweenService:Create(star, TweenInfo.new(0.85, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
			Position = UDim2.fromScale(tx, ty),
			ImageTransparency = 1,
			Size = UDim2.fromScale(0.015, 0.015),
			Rotation = (i % 2 == 0 and 180 or -180),
		}):Play()
	end
end

local function playShowcase(results)
	local hero = pickShowcaseHero(results)
	if not hero then
		return
	end
	local rCol = rarityColor(hero.Rarity)
	local fxCol = if hero.Rarity == "Secreto"
		then Color3.fromRGB(228, 18, 42)
		elseif hero.Rarity == "Epico" then Color3.fromRGB(255, 48, 58)
		else rCol
	local shiny = hero.Variant ~= nil
	local tierIdx = table.find(Summon.RarityOrder, hero.Rarity) or 1
	local def = Characters.Get(hero.CharacterId)

	skipFlag = false
	exitShowcaseFlag = false
	setWorldHudHidden(true)
	showcase.Visible = true
	-- Fundo 100% transparente para exibir a Camara de Invocacao 3D ao vivo no espaco!
	showScrim.BackgroundTransparency = 1
	showFlash.BackgroundTransparency = 1
	showBurstBg.ImageTransparency = 1
	showRing.Visible = false
	orbCore.Visible = false
	heroHolder.Visible = false
	rarityBanner.Visible = false
	nameBanner.Visible = false
	skipBtn.Visible = false
	exitShowcaseBtn.Visible = false
	UI.clear(showView)
	UI.clear(fxLayer)

	triggerWorldPortalBeam(hero.Rarity, shiny)
	task.delay(0.24, function()
		if showcase.Visible and not skipFlag and not exitShowcaseBtn.Visible then
			skipBtn.Visible = true
		end
	end)

	SummonChamber.Play({
		Hero = hero,
		Results = results,
		IsSkipRequested = function()
			return skipFlag
		end,
		WaitForExit = function()
			return exitShowcaseFlag
		end,
		OnRevealMoment = function()
			if skipFlag or not showcase.Visible then
				return
			end
			skipBtn.Visible = false
			exitShowcaseBtn.Visible = true

			showFlash.BackgroundColor3 = if hero.Rarity == "Secreto"
				then Color3.fromRGB(228, 18, 42)
				elseif shiny then Color3.fromRGB(255, 246, 200)
				else fxCol:Lerp(Color3.new(1, 1, 1), 0.25)
			showFlash.BackgroundTransparency = if hero.Rarity == "Secreto" then 0.42 else 0.52
			TweenService:Create(showFlash, TweenInfo.new(0.55, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
				BackgroundTransparency = 1,
			}):Play()

			showRing.Visible = true
			showRing.Size = UDim2.fromScale(0.18, 0.18)
			showRingStroke.Color = fxCol
			showRingStroke.Transparency = 0.08
			TweenService:Create(showRing, TweenInfo.new(0.65, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
				Size = UDim2.fromScale(0.92, 0.92),
			}):Play()
			TweenService:Create(showRingStroke, TweenInfo.new(0.65), { Transparency = 1 }):Play()

			spawnUiSparkles(fxCol, if tierIdx >= 3 or shiny then 16 else 10)

			local bannerTone = if hero.Rarity == "Epico" then "red" else hero.Rarity:lower()
			UI.paint(rarityBanner, bannerTone)
			local bannerStroke = rarityBannerFace:FindFirstChildOfClass("UIStroke")
			if bannerStroke and hero.Rarity == "Secreto" then
				bannerStroke.Color = Color3.fromRGB(228, 22, 46)
			end
			UI.setIcon(rarityIconL, if shiny then "sparkle" else "star")
			UI.setIcon(rarityIconR, if shiny then "sparkle" else "star")
			rarityBannerLabel.Text = UI.upper(Summon.RarityName[hero.Rarity] or hero.Rarity) .. (if shiny then " BRILHANTE" else "")
			rarityBanner.Visible = true

			local animeName = Characters.AnimeDisplay(hero.Anime or (def and def.Anime) or "Generico")
			heroNameLabel.Text = UI.upper(hero.Name)
			heroSubLabel.Text = animeName .. " \u{b7} " .. UI.upper(typeName(hero.Type))
			heroSubLabel.TextColor3 = if hero.Rarity == "Secreto" then Color3.fromRGB(255, 82, 98) else T.Palette.gold
			local metaTags = {}
			if #results > 1 then
				table.insert(metaTags, "DESTAQUE DE " .. #results .. " INVOCA\u{c7}\u{d5}ES")
			end
			if hero.New then
				table.insert(metaTags, "NOVO NA COLE\u{c7}\u{c3}O!")
			end
			if hero.Banner then
				table.insert(metaTags, "DESTAQUE DA ESTRELA")
			end
			heroTagsLabel.Text = table.concat(metaTags, "  \u{b7}  ")
			nameBanner.Visible = true
		end,
	})

	if skipFlag then
		stopShowcaseSfx()
	end
	SummonChamber.Close()
	UI.clear(fxLayer)
	showcase.Visible = false
	setWorldHudHidden(false)
end

--------------------------------------------------------------------
-- Cartas reveladas (com previa 3D dos personagens obtidos)
--------------------------------------------------------------------
local reveal = UI.window(canvas, {
	Name = "RevealWindow",
	Title = "RESULTADO",
	Icon = "star",
	HeaderColor = "lendario",
	Size = UDim2.fromScale(0.92, 0.86),
	Aspect = 1.95,
	OnClose = function(silent)
		if not silent then
			task.defer(function()
				win.Open()
				selectTab("Portal")
			end)
		end
	end,
})
local cardsBox = UI.frame(reveal.Body, { Name = "Cards", Size = UDim2.fromScale(1, 0.76), Position = UDim2.fromScale(0, 0) })
local grid = Instance.new("UIGridLayout")
grid.CellSize = UDim2.fromScale(0.18, 0.45)
grid.CellPadding = UDim2.fromScale(0.02, 0.04)
grid.FillDirectionMaxCells = 5
grid.HorizontalAlignment = Enum.HorizontalAlignment.Center
grid.VerticalAlignment = Enum.VerticalAlignment.Center
grid.SortOrder = Enum.SortOrder.LayoutOrder
grid.Parent = cardsBox
local gridAspect = Instance.new("UIAspectRatioConstraint")
gridAspect.AspectRatio = 0.90
gridAspect.Parent = grid
local revealInfo = UI.text(reveal.Body, "", { Name = "Info", Size = UDim2.fromScale(0.72, 0.18), Position = UDim2.fromScale(0, 0.80), Role = "Small", Color = "gold", AlignX = Enum.TextXAlignment.Left, StrokeMult = 0.5 })
UI.button(reveal.Body, {
	Name = "OK",
	Text = "OK",
	Icon = "tick",
	Layout = "row",
	Color = "green",
	Size = UDim2.fromScale(0.24, 0.17),
	Position = UDim2.fromScale(1, 0.81),
	AnchorPoint = Vector2.new(1, 0),
	Role = "Heading",
	OnClick = function()
		reveal.Close()
	end,
})

local cardFramesToSpin = {}
local cardSpinConn: RBXScriptConnection? = nil
local function stopCardSpins()
	if cardSpinConn then
		cardSpinConn:Disconnect()
		cardSpinConn = nil
	end
	table.clear(cardFramesToSpin)
end

reveal.Root:GetPropertyChangedSignal("Visible"):Connect(function()
	if not reveal.Root.Visible then
		stopCardSpins()
	end
end)

local function showCards(results)
	stopCardSpins()
	UI.clear(cardsBox)
	local info = {}
	grid.CellSize = if #results <= 3 then UDim2.fromScale(0.26, 0.92) else UDim2.fromScale(0.18, 0.45)
	reveal.Open()
	local autoSoldCount = 0
	local autoSoldGoldTotal = 0
	for i, r in ipairs(results) do
		local rare = r.Rarity == "Epico" or r.Rarity == "Lendario" or r.Rarity == "Secreto" or r.Variant ~= nil
		local card, face = UI.panel(cardsBox, { Name = "Card" .. i, Color = rarityColor(r.Rarity), Corner = T.Corner.Card, LayoutOrder = i, Visible = false })
		if r.Variant then
			UI.stroke(face, Color3.fromRGB(255, 245, 170), 1.4)
		end

		local _, vpFace = UI.panel(face, { Name = "PreviewBg", Size = UDim2.fromScale(0.86, 0.48), Position = UDim2.fromScale(0.07, 0.06), Color = "slot", Corner = 0.14, Shadow = false })
		local vp = Instance.new("ViewportFrame")
		vp.Name = "View"
		vp.Size = UDim2.fromScale(1, 1)
		vp.BackgroundTransparency = 1
		vp.Ambient = Color3.fromRGB(190, 185, 215)
		vp.LightColor = Color3.fromRGB(255, 248, 235)
		vp.LightDirection = Vector3.new(-0.4, -1, -0.6)
		vp.ZIndex = 4
		vp.Parent = vpFace
		local def = Characters.Get(r.CharacterId)
		local pModel = clonePreviewModel(r.ModelName or (def and def.ModelName) or r.CharacterId)
		if pModel then
			pModel.Parent = vp
			local f = frameChestCamera(vp, pModel)
			if f then
				table.insert(cardFramesToSpin, f)
			end
		end

		UI.text(face, r.Name, { Name = "Name", Size = UDim2.fromScale(0.92, 0.14), Position = UDim2.fromScale(0.04, 0.55), Role = "Body" })
		UI.chip(face, UI.upper(Summon.RarityName[r.Rarity]), "slot", { Name = "Rarity", Size = UDim2.fromScale(0.45, 0.12), Position = UDim2.fromScale(0.04, 0.71) })
		UI.chip(face, UI.upper(typeName(r.Type)), T.Types[r.Type] or TypeChart.Color[r.Type] or T.Palette.grey, { Name = "Type", Size = UDim2.fromScale(0.47, 0.12), Position = UDim2.fromScale(0.50, 0.71) })
		local tags = {}
		if r.Variant then
			table.insert(tags, UI.upper(r.Variant))
			UI.icon(face, "sparkle", { Name = "ShinyIcon", Size = UDim2.fromScale(0.16, 0.13), Position = UDim2.fromScale(0.84, 0.06), ZIndex = 6 })
		end
		if r.AutoSold == true then
			autoSoldCount += 1
			autoSoldGoldTotal += (r.SoldGold or 0)
			table.insert(tags, "VENDIDO +" .. UI.fmt(r.SoldGold or 0) .. "G")
		end
		if r.New then
			table.insert(tags, "NOVO")
		end
		if r.Banner then
			table.insert(tags, "DESTAQUE")
		end
		UI.text(face, table.concat(tags, " \u{b7} "), {
			Name = "Tags",
			Size = UDim2.fromScale(0.9, 0.12),
			Position = UDim2.fromScale(0.05, 0.85),
			Role = "Small",
			Color = if r.AutoSold == true then "hpHigh" else "gold",
			StrokeMult = 0.45,
		})
		if rare then
			UI.shine(card)
		end
		if r.Rolled ~= r.Rarity then
			table.insert(info, "Sorteado " .. Summon.RarityName[r.Rolled] .. ": o elenco ainda n\u{e3}o tem essa raridade, veio " .. r.Name .. ".")
		end
		for _, line in ipairs(r.Album or {}) do
			table.insert(info, line)
		end
		task.delay(0.045 * (i - 1), function()
			card.Visible = true
			vp.Size = UDim2.new(1, 1, 1, 1)
			task.defer(function()
				if vp.Parent then
					vp.Size = UDim2.fromScale(1, 1)
				end
			end)
			local sc = Instance.new("UIScale")
			sc.Scale = 0.2
			sc.Parent = card
			TweenService:Create(sc, TweenInfo.new(0.32, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()
			UI.play(if rare then "reward" else "click")
		end)
	end
	if #cardFramesToSpin > 0 then
		local tStart = os.clock()
		cardSpinConn = RunService.RenderStepped:Connect(function()
			local t = os.clock() - tStart
			for idx, f in ipairs(cardFramesToSpin) do
				local a = math.sin(t * 1.5 + idx * 0.45) * 0.34
				local dir = CFrame.fromAxisAngle(Vector3.yAxis, a) * f.Front
				f.Cam.CFrame = CFrame.lookAt(f.Target + dir * f.Dist, f.Target)
			end
		end)
	end
	if autoSoldCount > 0 then
		table.insert(info, 1, string.format("Auto-Sell: %d vendido%s automaticamente (+%s gold).", autoSoldCount, if autoSoldCount > 1 then "s" else "", UI.fmt(autoSoldGoldTotal)))
	end
	revealInfo.Text = table.concat(info, "\n")
end

local function doSummon(count)
	if busy then
		return
	end
	local lockReason = lockedBannerReason(selectedBannerId)
	if lockReason then
		msg.Text = lockReason
		bannerMsg.Text = lockReason
		UI.play("error")
		return
	end
	busy = true
	autoSellPanel.Visible = false
	msg.Text = ""
	bannerMsg.Text = ""
	local ok, res = Remotes.Summon:InvokeServer(PORTAL, count, selectedBannerId)
	if not ok then
		local errTxt = res or "N\u{e3}o foi poss\u{ed}vel invocar."
		msg.Text = errTxt
		bannerMsg.Text = errTxt
		UI.play("error")
		busy = false
		return
	end
	UI.play("purchase")
	win.Close(true)
	local topHero = pickShowcaseHero(res)
	local highRarity = topHero ~= nil and (topHero.Rarity == "Lendario" or topHero.Rarity == "Secreto")
	local skipAnim = Benefits.Has(profile, "InvocacaoRapida") and CS.Current.SkipSummonAnim ~= false
	if not skipAnim or highRarity then
		playShowcase(res)
	end
	showCards(res)
	busy = false
end
one.Activated:Connect(function()
	doSummon(1)
end)
ten.Activated:Connect(function()
	doSummon(10)
end)
three.Activated:Connect(function()
	doSummon(Benefits.QuickSummonCount)
end)

--------------------------------------------------------------------
-- Aba Album (cartoes 3D iguais aos da Equipe + silhueta/sombra para nao obtidos)
--------------------------------------------------------------------
local albumPage = page("Album")
local albumGrid = Instance.new("ScrollingFrame")
albumGrid.Name = "Grid"
albumGrid.Size = UDim2.fromScale(0.64, 1)
albumGrid.Position = UDim2.fromScale(0, 0)
albumGrid.BackgroundTransparency = 1
albumGrid.BorderSizePixel = 0
albumGrid.ScrollBarThickness = 6
albumGrid.ScrollBarImageColor3 = Color3.fromRGB(200, 190, 255)
albumGrid.ScrollingDirection = Enum.ScrollingDirection.Y
albumGrid.CanvasSize = UDim2.new()
albumGrid.Parent = albumPage

local goals, goalsFace = UI.panel(albumPage, { Name = "Goals", Size = UDim2.fromScale(0.34, 1), Position = UDim2.fromScale(0.66, 0), Color = "slot", Corner = 0.06, Shadow = false, StrokeMult = 0.8 })
local goalsList = UI.scroll(goalsFace, { Name = "List", Size = UDim2.fromScale(0.96, 0.96), Position = UDim2.fromScale(0.02, 0.02), Gap = 0.022, Flat = true })

local albumIds: { string } = {}
local albumActive: { [string]: any } = {}
local albumFree: { any } = {}

local function releaseAlbumCard(id: string)
	local c = albumActive[id]
	if c then
		albumActive[id] = nil
		c.Clear()
		c.Root.Visible = false
		table.insert(albumFree, c)
	end
end

releaseAllAlbumCards = function()
	for id in pairs(albumActive) do
		releaseAlbumCard(id)
	end
end

local function formatPrizeShort(prize): string
	if not prize then
		return ""
	end
	local parts = {}
	if prize.Gold and prize.Gold > 0 then
		table.insert(parts, UI.fmt(prize.Gold) .. "g")
	end
	if prize.Gems and prize.Gems > 0 then
		table.insert(parts, UI.fmt(prize.Gems) .. " Gemas")
	end
	if prize.PassiveTokens and prize.PassiveTokens > 0 then
		table.insert(parts, "+" .. prize.PassiveTokens .. " Passiva")
	end
	if prize.ShinyTokens and prize.ShinyTokens > 0 then
		table.insert(parts, "+" .. prize.ShinyTokens .. " Shiny")
	end
	return table.concat(parts, " \u{b7} ")
end

local function claimAlbumReward(kind: string, targetId: string?)
	if albumClaimBusy then
		return
	end
	albumClaimBusy = true
	local ok, text = Remotes:WaitForChild("ClaimAlbumReward"):InvokeServer(kind, targetId)
	local okP, fresh = pcall(function()
		return Remotes.GetProfile:InvokeServer()
	end)
	if okP and typeof(fresh) == "table" then
		profile = fresh
	end
	albumClaimBusy = false
	msg.TextColor3 = if ok then T.Palette.hpHigh else T.Palette.hpLow
	msg.Text = tostring(text or "")
	UI.play(if ok then "reward" else "error")
	if currentTab == "Badges" and refreshBadges then
		refreshBadges()
	elseif currentTab == "Album" and refreshAlbum then
		refreshAlbum()
	end
	updateAlbumTabBadges()
end

local function onAlbumCardClick(charId: string)
	local def = Characters.Get(charId)
	if not def then
		return
	end
	local owned = profile and profile.Album and profile.Album.Owned or {}
	local claimed = profile and profile.Album and profile.Album.Claimed or {}
	local entry = owned[charId]
	if entry and not claimed["Char:" .. charId] then
		claimAlbumReward("Char", charId)
		return
	end
	UI.play("click")
	if entry then
		local variants = {}
		for vName, ok in pairs(entry.Variants or {}) do
			if ok then
				table.insert(variants, vName)
			end
		end
		table.sort(variants)
		local extra = if #variants > 0 then (" \u{b7} " .. table.concat(variants, ", ")) else ""
		msg.TextColor3 = T.Palette.gold
		msg.Text = string.format("%s \u{b7} %s \u{b7} %s \u{b7} %s%s (Recompensa resgatada)", def.Name, Characters.AnimeDisplay(def.Anime), typeName(def.Type), Summon.RarityName[def.Rarity] or def.Rarity, extra)
	else
		local prize = Summon.AlbumCharacterReward(def.Rarity)
		msg.TextColor3 = T.Palette.inkSoft
		msg.Text = string.format("??? \u{b7} %s \u{b7} %s \u{b7} Pr\u{ea}mio ao desbloquear: %s", typeName(def.Type), Summon.RarityName[def.Rarity] or def.Rarity, formatPrizeShort(prize))
	end
end

local function ensureAlbumClaimBadge(card)
	local existing = card.Root:FindFirstChild("AlbumClaimTag")
	if existing then
		return existing
	end
	local pill, face = UI.panel(card.Root, {
		Name = "AlbumClaimTag",
		Size = UDim2.fromScale(0.88, 0.24),
		Position = UDim2.fromScale(0.5, 0.94),
		AnchorPoint = Vector2.new(0.5, 1),
		Color = "green",
		Corner = T.Corner.Pill,
		Shadow = false,
		Visible = false,
		ZIndex = 12,
	})
	UI.text(face, "RESGATAR", {
		Name = "Label",
		Size = UDim2.fromScale(0.92, 0.86),
		Position = UDim2.fromScale(0.04, 0.07),
		Role = "Small",
		Color = "onDark",
		ZIndex = 13,
	})
	return pill
end

local function updateAlbumGrid(force: boolean?)
	if not win.IsOpen() or currentTab ~= "Album" or not profile then
		return
	end
	local rawW, rawH = UI.unscaledSize(albumGrid)
	local W, H = math.floor(rawW + 0.5), math.floor(rawH + 0.5)
	if W < 20 or H < 20 then
		return
	end
	local padX = 8
	local padY = 8
	local gw = math.max(120, W - albumGrid.ScrollBarThickness - padX * 2 - 4)
	local cols = if gw >= 520 then 4 else 3
	local gapX = math.clamp(math.floor(gw * 0.025 + 0.5), 8, 14)
	local gapY = gapX + 8
	local cell = math.max(64, math.floor((gw - gapX * (cols - 1)) / cols))
	local stepX = cell + gapX
	local stepY = cell + gapY
	local rows = math.ceil(#albumIds / cols)
	local canvasH = math.max(0, padY + rows * stepY - gapY + padY + 12)
	if albumGrid.CanvasSize.Y.Offset ~= canvasH then
		albumGrid.CanvasSize = UDim2.fromOffset(0, canvasH)
	end

	local y0 = albumGrid.CanvasPosition.Y
	-- virtualiza apenas as linhas visiveis (mantem ViewportFrames 3D leves e sempre nitidos)
	local first = math.max(0, math.floor((y0 - padY) / stepY))
	local last = math.max(first, math.floor((y0 + math.max(1, H) - padY) / stepY))
	local want: { [string]: number } = {}
	for r = first, last do
		for c = 0, cols - 1 do
			local idx = r * cols + c + 1
			local id = albumIds[idx]
			if id then
				want[id] = idx
			end
		end
	end

	for id in pairs(albumActive) do
		if not want[id] then
			releaseAlbumCard(id)
		end
	end

	local owned = profile.Album and profile.Album.Owned or {}
	local claimed = profile.Album and profile.Album.Claimed or {}
	for id, idx in pairs(want) do
		local card = albumActive[id]
		local entry = owned[id]
		local canClaim = entry ~= nil and not claimed["Char:" .. id]
		if not card then
			card = table.remove(albumFree)
			if not card then
				card = TeamCards.new(albumGrid, { Name = "Entry", ZIndex = 3 })
				card.Root.Activated:Connect(function()
					if card.Uid then
						onAlbumCardClick(card.Uid)
					end
				end)
			end
			albumActive[id] = card
			card.Root.Visible = true
			card.SetAlbum(id, { Owned = entry ~= nil, Variants = entry and entry.Variants })
		elseif force then
			card.SetAlbum(id, { Owned = entry ~= nil, Variants = entry and entry.Variants })
		end
		local claimTag = ensureAlbumClaimBadge(card)
		claimTag.Visible = canClaim
		card.Root.Name = "Entry_" .. id
		local i0 = idx - 1
		card.Root.Size = UDim2.fromOffset(cell, cell)
		card.Root.Position = UDim2.fromOffset(padX + (i0 % cols) * stepX, padY + (i0 // cols) * stepY)
	end
end

albumGrid:GetPropertyChangedSignal("CanvasPosition"):Connect(function()
	updateAlbumGrid(false)
end)
albumGrid:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
	updateAlbumGrid(true)
end)

refreshAlbum = function()
	UI.clear(goalsList)
	if not profile then
		releaseAllAlbumCards()
		return
	end
	local owned = profile.Album and profile.Album.Owned or {}
	local claimed = profile.Album and profile.Album.Claimed or {}
	local ids = {}
	for id, def in pairs(Characters.List) do
		if not def.Prototype then
			table.insert(ids, id)
		end
	end
	table.sort(ids, function(a, b)
		local ra = table.find(Summon.RarityOrder, Characters.List[a].Rarity) or 0
		local rb = table.find(Summon.RarityOrder, Characters.List[b].Rarity) or 0
		if ra ~= rb then
			return ra < rb
		end
		return a < b
	end)
	albumIds = ids

	local totalOwned = 0
	local pendingChars = 0
	local byType, byRarity = {}, {}
	for _, id in ipairs(ids) do
		local def = Characters.List[id]
		byType[def.Type] = byType[def.Type] or { 0, 0 }
		byRarity[def.Rarity] = byRarity[def.Rarity] or { 0, 0 }
		byType[def.Type][2] += 1
		byRarity[def.Rarity][2] += 1
		if owned[id] ~= nil then
			totalOwned += 1
			byType[def.Type][1] += 1
			byRarity[def.Rarity][1] += 1
			if not claimed["Char:" .. id] then
				pendingChars += 1
			end
		end
	end

	-- Atualiza carteira de Gold na janela do Album
	UI.setIcon(walletHolder.Icon, "coin")
	walletLabel.TextColor3 = T.Palette.gold
	UI.countTo(walletLabel, profile.Gold or 0)

	updateAlbumGrid(true)
	task.defer(function()
		updateAlbumGrid(true)
	end)

	local order = 0
	local function goalRow(text, color, done)
		order += 1
		local row, f = UI.panel(goalsList, { Name = "Goal" .. order, Size = UDim2.fromScale(1, 0), Aspect = 5.4, RowMax = 44, Color = color or "panelAlt", Corner = T.Corner.Pill, Shadow = false, StrokeMult = 0.7, LayoutOrder = order })
		UI.text(f, text, { Name = "Text", Size = UDim2.fromScale(0.86, 0.72), Position = UDim2.fromScale(0.06, 0.14), Role = "Small", AlignX = Enum.TextXAlignment.Left })
		if done then
			UI.icon(row, "tick", { Size = UDim2.fromScale(0.18, 0.84), Position = UDim2.fromScale(0.96, 0.5), AnchorPoint = Vector2.new(1, 0.5), ZIndex = 3 })
		end
	end
	local function header(text, col)
		order += 1
		local h = UI.text(goalsList, text, { Name = "H" .. order, Size = UDim2.fromScale(1, 0), Role = "Small", Color = col or "inkSoft", AlignX = Enum.TextXAlignment.Left, LayoutOrder = order, Aspect = 8.5, RowMax = 28 })
		return h
	end
	order += 1
	local claimAllBtn = UI.button(goalsList, {
		Name = "ClaimAllCharsBtn",
		Text = if pendingChars > 0 then string.format("RESGATAR TUDO (%d)", pendingChars) else "NADA PENDENTE",
		Icon = "gift",
		Layout = "row",
		Color = if pendingChars > 0 then "green" else "grey",
		Size = UDim2.fromScale(1, 0),
		Aspect = 6.0,
		RowMax = 44,
		Role = "Small",
		Corner = 0.28,
		LayoutOrder = order,
		OnClick = function()
			if pendingChars > 0 then
				claimAlbumReward("AllChars", nil)
			end
		end,
	})
	UI.setDisabled(claimAllBtn, pendingChars == 0, if pendingChars > 0 then "green" else "grey")

	header(string.format("COLE\u{c7}\u{c3}O: %d/%d", totalOwned, #ids), "gold")
	header("POR PERSONAGEM NOVO", "gold")
	for _, r in ipairs(Summon.RarityOrder) do
		local pr = Summon.AlbumCharacterReward(r)
		goalRow(string.format("%s: %s", Summon.RarityName[r], formatPrizeShort(pr)), rarityColor(r), false)
	end
	header("PR\u{ca}MIO POR GRUPO: " .. Summon.AlbumReward.Gold .. "g + " .. Summon.AlbumReward.Gems .. " Gemas")
	header("CLASSES")
	local types = {}
	for t in pairs(byType) do
		table.insert(types, t)
	end
	table.sort(types)
	for _, t in ipairs(types) do
		local v = byType[t]
		goalRow(string.format("%s  %d/%d", typeName(t), v[1], v[2]), T.Types[t], claimed["Classe:" .. t])
	end
	header("RARIDADES")
	for _, r in ipairs(Summon.RarityOrder) do
		local v = byRarity[r]
		if v then
			goalRow(string.format("%s  %d/%d", Summon.RarityName[r], v[1], v[2]), rarityColor(r), claimed["Raridade:" .. r])
		else
			goalRow(Summon.RarityName[r] .. ": nenhum ainda", "slot", false)
		end
	end
end

--------------------------------------------------------------------
-- Aba Insignias (Estojo de Insignias de Ginasio + Recompensas por Insignia)
--------------------------------------------------------------------
local badgesPage = page("Badges")
local badgesTopBar = UI.frame(badgesPage, { Name = "TopBar", Size = UDim2.fromScale(1, 0.13), Position = UDim2.fromScale(0, 0) })
local badgesSummaryLbl = UI.text(badgesTopBar, "INS\u{cd}GNIAS CONQUISTADAS: 0/0", {
	Name = "Summary",
	Size = UDim2.fromScale(0.62, 0.90),
	Position = UDim2.fromScale(0.01, 0.05),
	Role = "Body",
	Color = "gold",
	AlignX = Enum.TextXAlignment.Left,
})
local claimAllBadgesBtn = UI.button(badgesTopBar, {
	Name = "ClaimAllBadgesBtn",
	Text = "RESGATAR TUDO (0)",
	Icon = "gift",
	Layout = "row",
	Color = "grey",
	Size = UDim2.fromScale(0.34, 0.90),
	Position = UDim2.fromScale(1, 0.5),
	AnchorPoint = Vector2.new(1, 0.5),
	Role = "Small",
	Corner = 0.28,
})
claimAllBadgesBtn.Activated:Connect(function()
	claimAlbumReward("AllBadges", nil)
end)

local badgesScroll = UI.scroll(badgesPage, {
	Name = "BadgesList",
	Size = UDim2.fromScale(1, 0.85),
	Position = UDim2.fromScale(0, 0.15),
	Gap = 0.028,
	Flat = true,
})

refreshBadges = function()
	UI.clear(badgesScroll)
	if not profile then
		return
	end
	UI.setIcon(walletHolder.Icon, "coin")
	walletLabel.TextColor3 = T.Palette.gold
	UI.countTo(walletLabel, profile.Gold or 0)

	local clearedMap = profile.GymsCleared or {}
	local claimed = (profile.Album and profile.Album.Claimed) or {}
	local conqueredCount = 0
	local pendingBadges = 0

	for idx, gymId in ipairs(Gyms.Order) do
		local gym = Gyms.List[gymId]
		if not gym then
			continue
		end
		local hasBadge = clearedMap[gymId] == true
		local isClaimed = claimed["Badge:" .. gymId] == true
		if hasBadge then
			conqueredCount += 1
			if not isClaimed then
				pendingBadges += 1
			end
		end
		local prize = Summon.AlbumBadgeReward(gym.Tier or idx)
		local accent = gym.Accent or T.Palette.gold

		local row, rface = UI.panel(badgesScroll, {
			Name = "BadgeRow_" .. gymId,
			Color = if hasBadge then "panelAlt" else "slot",
			Size = UDim2.fromScale(0.99, 0),
			Aspect = 8.4,
			RowMax = 88,
			Corner = 0.18,
			Shadow = false,
			StrokeColor = if hasBadge then accent else T.Palette.grey,
			StrokeMult = if hasBadge then 1.25 else 0.7,
			LayoutOrder = idx,
		})
		if hasBadge and not isClaimed then
			UI.shine(row)
		end

		local emblemBg, eface = UI.panel(rface, {
			Name = "EmblemBox",
			Size = UDim2.fromScale(0.11, 0.82),
			Position = UDim2.fromScale(0.015, 0.5),
			AnchorPoint = Vector2.new(0, 0.5),
			Aspect = 1,
			AspectAxis = Enum.DominantAxis.Height,
			Color = if hasBadge then (gym.Color or "gold") else "slot",
			Corner = 0.24,
			Shadow = false,
		})
		local embIcon = UI.icon(eface, gym.BadgeIcon or "trophy", {
			Name = "BadgeIcon",
			Size = UDim2.fromScale(0.84, 0.84),
			Position = UDim2.fromScale(0.5, 0.5),
			AnchorPoint = Vector2.new(0.5, 0.5),
			ZIndex = 4,
		})
		embIcon.ImageColor3 = if hasBadge then Color3.new(1, 1, 1) else Color3.fromRGB(95, 98, 118)
		embIcon.ImageTransparency = if hasBadge then 0 else 0.55
		if not hasBadge then
			UI.icon(eface, "lock", {
				Name = "LockIcon",
				Size = UDim2.fromScale(0.42, 0.42),
				Position = UDim2.fromScale(0.92, 0.92),
				AnchorPoint = Vector2.new(1, 1),
				ZIndex = 6,
			})
		end

		UI.text(rface, string.format("<b>%s</b>  <font color='#C9C4E8'>(%s - Tier %d)</font>", gym.BadgeName, gym.Name, gym.Tier or idx), {
			Name = "Title",
			Size = UDim2.fromScale(0.58, 0.36),
			Position = UDim2.fromScale(0.145, 0.10),
			Role = "Body",
			Color = if hasBadge then "gold" else "inkSoft",
			AlignX = Enum.TextXAlignment.Left,
			Rich = true,
		})
		UI.text(rface, string.format("L\u{ed}der: %s | Recompensa: %s", gym.LeaderName or gym.AnimeName, formatPrizeShort(prize)), {
			Name = "Sub",
			Size = UDim2.fromScale(0.58, 0.34),
			Position = UDim2.fromScale(0.145, 0.52),
			Role = "Small",
			Color = if hasBadge then "onDark" else "inkSoft",
			AlignX = Enum.TextXAlignment.Left,
			StrokeMult = 0.35,
		})

		if hasBadge and not isClaimed then
			UI.button(rface, {
				Name = "ClaimBadge_" .. gymId,
				Text = "RESGATAR",
				Icon = "gift",
				Layout = "row",
				Color = "green",
				Size = UDim2.fromScale(0.22, 0.66),
				Position = UDim2.fromScale(0.98, 0.5),
				AnchorPoint = Vector2.new(1, 0.5),
				Role = "Small",
				Corner = 0.28,
				OnClick = function()
					claimAlbumReward("Badge", gymId)
				end,
			})
		elseif hasBadge and isClaimed then
			UI.chip(rface, "RESGATADA", "gold", {
				Name = "ClaimedChip",
				Size = UDim2.fromScale(0.22, 0.56),
				Position = UDim2.fromScale(0.98, 0.5),
				AnchorPoint = Vector2.new(1, 0.5),
			})
		else
			UI.chip(rface, "BLOQUEADA", "grey", {
				Name = "LockedChip",
				Size = UDim2.fromScale(0.22, 0.56),
				Position = UDim2.fromScale(0.98, 0.5),
				AnchorPoint = Vector2.new(1, 0.5),
			})
		end
	end

	badgesSummaryLbl.Text = string.format("INS\u{cd}GNIAS CONQUISTADAS: %d/%d", conqueredCount, #Gyms.Order)
	UI.setText(claimAllBadgesBtn, if pendingBadges > 0 then string.format("RESGATAR TUDO (%d)", pendingBadges) else "NADA PENDENTE")
	UI.setDisabled(claimAllBadgesBtn, pendingBadges == 0, if pendingBadges > 0 then "green" else "grey")
end

--------------------------------------------------------------------
-- Perfil, portal e chat
--------------------------------------------------------------------
local function apply(p)
	if typeof(p) ~= "table" then
		return
	end
	profile = p
	updateBannerSelection()
	updateAlbumTabBadges()
	if win.IsOpen() then
		if currentTab == "Album" then
			refreshAlbum()
		elseif currentTab == "Badges" and refreshBadges then
			refreshBadges()
		else
			refreshMain()
		end
	end
end
Remotes:WaitForChild("ProfileUpdated").OnClientEvent:Connect(apply)
task.spawn(function()
	local ok, p = pcall(function()
		return Remotes:WaitForChild("GetProfile"):InvokeServer()
	end)
	if ok then
		apply(p)
	end
end)

local function restricted(): boolean
	return player:GetAttribute("PaidRandomRestricted") ~= false
end

-- Portal Premium some onde item aleatorio pago e restrito (fica so o Portal Comum)
local origCollide = {}
local function applyPolicy()
	local folder = workspace:FindFirstChild("Map") and workspace.Map:FindFirstChild("Portals")
	if not folder then
		return
	end
	for _, model in folder:GetChildren() do
		local prompt = model:FindFirstChild("SummonPrompt", true)
		local id = prompt and prompt:GetAttribute("Portal")
		local def = id and Summon.Portals[id]
		if def and def.PaidRandom then
			local hide = restricted()
			local fxOn = player.PlayerGui:GetAttribute("MapFx") ~= false
			prompt.Enabled = not hide
			model:SetAttribute("HiddenLocal", hide)
			for _, d in model:GetDescendants() do
				if d:IsA("ParticleEmitter") or d:IsA("Beam") or d:IsA("LayerCollector") then
					d.Enabled = not hide and fxOn
				elseif d:IsA("Decal") then
					if d:GetAttribute("FxT") == nil then
						d:SetAttribute("FxT", d.Transparency)
					end
					d.Transparency = if hide or not fxOn then 1 else d:GetAttribute("FxT")
				end
				if d:IsA("BasePart") then
					d.LocalTransparencyModifier = if hide then 1 else 0
					if origCollide[d] == nil then
						origCollide[d] = d.CanCollide
					end
					d.CanCollide = not hide and origCollide[d]
				elseif d:IsA("Light") then
					d.Enabled = not hide and fxOn
				end
			end
		end
	end
end
player:GetAttributeChangedSignal("PaidRandomRestricted"):Connect(applyPolicy)
task.defer(applyPolicy)

local function openPortal(id, tab)
	local def = Summon.Portals[id]
	if not def or (def.PaidRandom and restricted()) then
		return
	end
	PORTAL = id
	portal = def
	bannerName = nil
	weeklyCharId = nil
	msg.Text = ""
	bannerMsg.Text = ""
	reveal.Close(true)
	showcase.Visible = false
	skipFlag = true
	SummonChamber.Close()
	updateBannerSelection()
	win.Open()
	if (tab or "Portal") == "Portal" then
		currentTab = "Portal"
		for name, f in pairs(pages) do
			f.Visible = name == "Portal"
		end
		if releaseAllAlbumCards then
			releaseAllAlbumCards()
		end
		syncPortalStageMode()
		refreshMain()
		fetchBannerFeatured()
	else
		selectTab(tab)
	end
end

ProximityPromptService.PromptTriggered:Connect(function(prompt)
	if prompt.Name == "SummonPrompt" and not UI.inBattle() then
		openPortal(prompt:GetAttribute("Portal") or "Comum", "Portal")
	end
end)

-- botao Album do HUD (abre exclusivamente o Album: abas PERSONAGENS e INSIGNIAS, sem acesso ao Portal)
UI.onOpen("Album", function()
	if win.IsOpen() and (currentTab == "Album" or currentTab == "Badges") then
		win.Close()
		return
	end
	openPortal("Comum", "Album")
end)

CS.Changed:Connect(function()
	if win.IsOpen() and currentTab == "Portal" then
		refreshMain()
	end
end)

UI.onBattle(function(inBattle)
	if inBattle then
		skipFlag = true
		stopShowcaseSfx()
		stopCardSpins()
		stopNameplateSync()
		if releaseAllAlbumCards then
			releaseAllAlbumCards()
		end
		if releaseAllDupeCards then
			releaseAllDupeCards()
		end
		showcase.Visible = false
		SummonChamber.Close()
		BannerStage.Close()
		win.Close(true)
		reveal.Close(true)
	end
end)
