--[[
	ShopClient (GDD secoes 7, 8, 9 e 10 - Loja)
	Abas: Itens (gold) + Vender Minerio, Beneficios (Robux ou gemas) e Gemas (pacotes em Robux).
	Abre no prompt da loja da praca ou no botao Loja do HUD. O servidor valida tudo;
	compras em Robux passam pelo MarketplaceService (IDs em Data/ProductIds; 0 = ainda nao criado).
	Preco sempre em botao verde com o icone da moeda.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ProximityPromptService = game:GetService("ProximityPromptService")
local MarketplaceService = game:GetService("MarketplaceService")

local player = Players.LocalPlayer

local gui = script.Parent
local Remotes = ReplicatedStorage:WaitForChild("Remotes")
local Items = require(ReplicatedStorage:WaitForChild("Data"):WaitForChild("Items"))
local Base = require(ReplicatedStorage.Data:WaitForChild("Base"))
local Benefits = require(ReplicatedStorage.Data:WaitForChild("Benefits"))
local Passives = require(ReplicatedStorage.Data:WaitForChild("Passives"))
local Summon = require(ReplicatedStorage.Data:WaitForChild("Summon"))
local ProductIds = require(ReplicatedStorage.Data:WaitForChild("ProductIds"))
local UI = require(ReplicatedStorage:WaitForChild("UI"))
local T = UI.Theme

local profile = nil
local ITEM_ICON = { Pocao = "potion", Superpocao = "potion", Hiperpocao = "potion", CuraStatus = "heal", Eter = "potion", Reviver = "heal", SeloContrato = "seal_basic", SeloSuperior = "seal_superior" }
-- Visual por item: cartoes pergaminho/creme estilo arte conceitual LOJA + cor do medalhao animado do icone
local ITEM_STYLE = {
	Pocao = { Orb = "red" },
	Superpocao = { Orb = "blue" },
	Hiperpocao = { Orb = "purple", Tag = "FORTE" },
	CuraStatus = { Orb = "green" },
	Eter = { Orb = "teal" },
	Reviver = { Orb = "orange", Tag = "RARO" },
	SeloContrato = { Orb = "silver" },
	SeloSuperior = { Orb = "lendario", Frame = Color3.fromRGB(246, 202, 86), FrameMult = 1.35, Shine = true, Tag = "NOVO" },
}
local BENEFIT_ICON = { MochilaAmpliada = "bag", GoldEmDobro = "coin", CuraAutomatica = "heal", XpEmDobro = "star", VIP = "trophy", MineradorExtra = "pickaxe", InvocacaoRapida = "portal", SorteEmDobro = "star", DepositoAmpliado = "house" }
-- Estilo promocional dos cards quadrados de GamePass (orb brilhante, tag de promocao e ancora de Robux)
local BENEFIT_STYLE = {
	MochilaAmpliada = { Orb = "teal", Accent = Color3.fromRGB(48, 224, 210), Tag = "OFERTA", TagColor = "ribbonBlue", OldRobux = 79, Discount = "-38%" },
	DepositoAmpliado = { Orb = "blue", Accent = Color3.fromRGB(76, 174, 255), Tag = "PROMO", TagColor = "ribbonBlue", OldRobux = 149, Discount = "-34%" },
	CuraAutomatica = { Orb = "green", Accent = Color3.fromRGB(64, 238, 126), Tag = "POPULAR", TagColor = "green", OldRobux = 149, Discount = "-34%", Configurable = true },
	InvocacaoRapida = { Orb = "orange", Accent = Color3.fromRGB(255, 168, 52), Tag = "MAIS VENDIDO", TagColor = "ribbonRed", OldRobux = 229, Discount = "-35%", Featured = true, Configurable = true },
	VIP = { Orb = "lendario", Accent = Color3.fromRGB(255, 214, 72), Tag = "VIP", TagColor = "ribbonGold", OldRobux = 249, Discount = "-40%", Featured = true },
	GoldEmDobro = { Orb = "lendario", Accent = Color3.fromRGB(255, 206, 62), Tag = "2X GOLD", TagColor = "ribbonOrange", OldRobux = 349, Discount = "-29%" },
	XpEmDobro = { Orb = "purple", Accent = Color3.fromRGB(186, 102, 255), Tag = "2X XP", TagColor = "ribbonPurple", OldRobux = 349, Discount = "-29%" },
	MineradorExtra = { Orb = "ore", Accent = Color3.fromRGB(255, 134, 58), Tag = "PROMO", TagColor = "ribbonOrange", OldRobux = 599, Discount = "-25%" },
	SorteEmDobro = { Orb = "ribbonPink", Accent = Color3.fromRGB(255, 86, 176), Tag = "EXCLUSIVO", TagColor = "ribbonPink", OldRobux = 749, Discount = "-27%", Featured = true },
}

local canvas = UI.screen(gui)
gui.DisplayOrder = 9
local win = UI.window(canvas, { Name = "ShopWindow", Title = "LOJA", Icon = "shop", HeaderColor = "ribbonPink", Size = UDim2.fromScale(0.92, 0.86), Aspect = 1.92 })
local body = win.Body
local tab = "Itens"
local refresh
local pages = {}
local selectTab = UI.tabs(body, { { Id = "Itens", Text = "ITENS" }, { Id = "Beneficios", Text = "BENEF\u{cd}CIOS" }, { Id = "Gemas", Text = "GEMAS" } }, { Size = UDim2.fromScale(0.58, 0.11), MaxWidth = 0.32, ActiveColor = "orange" }, function(id)
	tab = id
	for name, f in pairs(pages) do
		f.Visible = name == id
	end
	refresh()
end)
-- carteira (gold e gemas estilo pilulas escuras do topo)
local wallet = UI.frame(body, { Name = "Wallet", Size = UDim2.fromScale(0.38, 0.11), Position = UDim2.fromScale(1, 0), AnchorPoint = Vector2.new(1, 0) })
UI.clampHeight(wallet, T.TouchMin, 50) -- mesma altura e alinhamento das abas
local _, goldLabel = UI.pill(wallet, "coin", "gold", { Name = "Gold", Size = UDim2.fromScale(0.52, 1), Aspect = 3.2, Role = "Body", StrokeColor = T.GoldTrim, StrokeMult = 0.72 })
local _, gemsLabel = UI.pill(wallet, "gem", "gems", { Name = "Gems", Size = UDim2.fromScale(0.44, 1), Position = UDim2.fromScale(1, 0), AnchorPoint = Vector2.new(1, 0), Aspect = 2.8, Role = "Body", StrokeColor = T.Palette.gems, StrokeMult = 0.72 })

-- Bandeja interna indigo profunda com linha dourada no topo (estilo arte LOJA)
local tray, trayFace = UI.panel(body, {
	Name = "ShopTray",
	Color = "slot",
	Corner = 0.045,
	Shadow = false,
	Sheen = false,
	StrokeColor = T.Outline,
	StrokeMult = 0.9,
	Size = UDim2.fromScale(1, 0.78),
	Position = UDim2.fromScale(0, 0.14),
})
local goldDivider = Instance.new("Frame")
goldDivider.Name = "GoldDivider"
goldDivider.Size = UDim2.new(0.98, 0, 0, 3)
goldDivider.Position = UDim2.new(0.01, 0, 0, 1)
goldDivider.BackgroundColor3 = T.GoldTrim
goldDivider.BorderSizePixel = 0
goldDivider.ZIndex = trayFace.ZIndex + 2
UI.corner(goldDivider, 0.5)
goldDivider.Parent = trayFace

local msg = UI.text(body, "", { Name = "Message", Size = UDim2.fromScale(1, 0.06), Position = UDim2.fromScale(0, 0.945), Role = "Small", Color = "gold" })
UI.fillBetween(tray, body:FindFirstChild("Tabs"), msg, 6)

local function show(ok, text, sound)
	msg.TextColor3 = if ok then T.Palette.gold else T.Palette.hpLow
	msg.Text = text or ""
	if not ok then
		UI.play("error")
	elseif sound then
		UI.play(sound)
	end
end

local function page(name, columns, aspect)
	local s = UI.scroll(trayFace, { Name = name, Size = UDim2.fromScale(1, 1), Position = UDim2.fromScale(0, 0), Columns = columns, CellAspect = aspect, Gap = 0.025, Flat = true, Visible = name == "Itens", ZIndex = trayFace.ZIndex + 1 })
	pages[name] = s
	return s
end
local list = page("Itens", 4, 0.74)

-- Pagina Beneficios (GamePasses): faixa de promocao no topo + grade de cards quadrados grandes
local benefitPage = UI.frame(trayFace, { Name = "Beneficios", Size = UDim2.fromScale(1, 1), Visible = false, ZIndex = trayFace.ZIndex + 1 })
pages["Beneficios"] = benefitPage
local promoBar, promoFace = UI.panel(benefitPage, {
	Name = "PromoBanner",
	Size = UDim2.fromScale(0.98, 0.115),
	Position = UDim2.fromScale(0.01, 0.012),
	Color = "ribbonRed",
	Corner = 0.28,
	Shadow = false,
	StrokeColor = T.GoldTrim,
	StrokeMult = 1.0,
	ZIndex = benefitPage.ZIndex + 1,
})
UI.shine(promoBar)
UI.icon(promoFace, "sparkle", { Name = "IconL", Size = UDim2.fromScale(0.055, 0.76), Position = UDim2.fromScale(0.025, 0.5), AnchorPoint = Vector2.new(0, 0.5), AspectAxis = Enum.DominantAxis.Height, ZIndex = promoFace.ZIndex + 1 })
UI.icon(promoFace, "sparkle", { Name = "IconR", Size = UDim2.fromScale(0.055, 0.76), Position = UDim2.fromScale(0.975, 0.5), AnchorPoint = Vector2.new(1, 0.5), AspectAxis = Enum.DominantAxis.Height, ZIndex = promoFace.ZIndex + 1 })
UI.text(promoFace, "PROMO\u{c7}\u{c3}O DE LAN\u{c7}AMENTO  \u{b7}  AT\u{c9} 40% OFF EM GAMEPASSES DE ROBUX", {
	Name = "PromoText",
	Size = UDim2.fromScale(0.84, 0.80),
	Position = UDim2.fromScale(0.5, 0.5),
	AnchorPoint = Vector2.new(0.5, 0.5),
	Role = "Small",
	Color = "goldSoft",
	ZIndex = promoFace.ZIndex + 1,
})
local benefitList = UI.scroll(benefitPage, {
	Name = "BenefitGrid",
	Size = UDim2.fromScale(1, 0.85),
	Position = UDim2.fromScale(0, 0.145),
	Columns = 3,
	CellAspect = 1.04,
	Gap = 0.028,
	Flat = true,
	ZIndex = benefitPage.ZIndex + 1,
})
UI.fillBetween(benefitList, promoBar, nil, 6)

local gemsPage = UI.frame(trayFace, { Name = "Gemas", Size = UDim2.fromScale(1, 1), Visible = false, ZIndex = trayFace.ZIndex + 1 })
pages["Gemas"] = gemsPage

-- Card promocional de boas-vindas (Starter Pack 24h — some automaticamente apos comprar ou expirar)
local spBanner, spFace = UI.panel(gemsPage, {
	Name = "StarterPackBanner",
	Size = UDim2.fromScale(0.98, 0.30),
	Position = UDim2.fromScale(0.01, 0.015),
	Color = "panel",
	Corner = 0.14,
	Shadow = false,
	StrokeColor = T.GoldTrim,
	StrokeMult = 1.35,
	Visible = false,
	ZIndex = gemsPage.ZIndex + 1,
})
UI.shine(spBanner)
UI.orb(spFace, "gift", "lendario", {
	Name = "StarterOrb",
	Size = UDim2.fromScale(0.11, 0.72),
	Position = UDim2.fromScale(0.02, 0.5),
	AnchorPoint = Vector2.new(0, 0.5),
	AnimatedBg = true,
	GoldRim = true,
	ZIndex = spFace.ZIndex + 1,
})
UI.text(spFace, "PACOTE DE BOAS-VINDAS \u{b7} OFERTA \u{da}NICA", {
	Name = "Title",
	Size = UDim2.fromScale(0.54, 0.26),
	Position = UDim2.fromScale(0.135, 0.08),
	Role = "Body",
	Color = "gold",
	AlignX = Enum.TextXAlignment.Left,
	ZIndex = spFace.ZIndex + 1,
})
local spTimerLabel = UI.text(spFace, "24:00:00", {
	Name = "Countdown",
	Size = UDim2.fromScale(0.18, 0.24),
	Position = UDim2.fromScale(0.74, 0.09),
	AnchorPoint = Vector2.new(1, 0),
	Role = "Small",
	Color = "goldSoft",
	AlignX = Enum.TextXAlignment.Right,
	ZIndex = spFace.ZIndex + 1,
})
local spRewardsRow = UI.frame(spFace, {
	Name = "RewardsRow",
	Size = UDim2.fromScale(0.60, 0.52),
	Position = UDim2.fromScale(0.135, 0.39),
	ZIndex = spFace.ZIndex + 1,
})
do
	local rl = Instance.new("UIListLayout")
	rl.FillDirection = Enum.FillDirection.Horizontal
	rl.HorizontalAlignment = Enum.HorizontalAlignment.Left
	rl.VerticalAlignment = Enum.VerticalAlignment.Center
	rl.Padding = UDim.new(0.015, 0)
	rl.SortOrder = Enum.SortOrder.LayoutOrder
	rl.Parent = spRewardsRow
	local spItems = {
		{ Icon = "coin", Text = "3.000 Gold", Color = "gold" },
		{ Icon = "ticket", Text = "1 Premium", Color = "lendario" },
		{ Icon = "sparkle", Text = "5 Passivas", Color = "purple" },
		{ Icon = "doce_raro", Text = "3 Doces R.", Color = "blue" },
		{ Icon = "seal_superior", Text = "2 Selos Sup.", Color = "orange" },
	}
	for idx, it in ipairs(spItems) do
		local chip, cface = UI.panel(spRewardsRow, {
			Name = "Item_" .. idx,
			Color = "slot",
			Corner = 0.22,
			Shadow = false,
			StrokeColor = T.Palette[it.Color] or T.GoldTrim,
			StrokeMult = 0.65,
			Size = UDim2.fromScale(0.186, 0.92),
			LayoutOrder = idx,
			ZIndex = spRewardsRow.ZIndex + 1,
		})
		local _ = chip
		UI.icon(cface, it.Icon, {
			Name = "Icon",
			Size = UDim2.fromScale(0.54, 0.52),
			Position = UDim2.fromScale(0.5, 0.08),
			AnchorPoint = Vector2.new(0.5, 0),
			AspectAxis = Enum.DominantAxis.Height,
			ZIndex = cface.ZIndex + 1,
		})
		UI.text(cface, it.Text, {
			Name = "Lbl",
			Size = UDim2.fromScale(0.94, 0.36),
			Position = UDim2.fromScale(0.03, 0.60),
			Role = "Small",
			Color = "onDark",
			StrokeMult = 0.4,
			ZIndex = cface.ZIndex + 1,
		})
	end
end
local spBuyBtn = UI.button(spFace, {
	Name = "BuyStarterPack",
	Text = "79 R$",
	Color = "green",
	Corner = T.Corner.Pill,
	Size = UDim2.fromScale(0.22, 0.56),
	Position = UDim2.fromScale(0.975, 0.5),
	AnchorPoint = Vector2.new(1, 0.5),
	Role = "Body",
	Sound = false,
	ZIndex = spFace.ZIndex + 2,
	OnClick = function()
		local curId = ProductIds.DevProducts.StarterPack or 0
		if curId == 0 then
			show(false, "Pacote de Boas-Vindas dispon\u{ed}vel assim que o produto for publicado no Creator Hub!")
			return
		end
		UI.play("click")
		MarketplaceService:PromptProductPurchase(player, curId)
	end,
})

local packList = UI.scroll(gemsPage, {
	Name = "PackGrid",
	Size = UDim2.fromScale(1, 0.67),
	Position = UDim2.fromScale(0, 0.33),
	Columns = 3,
	CellAspect = 0.98,
	Gap = 0.025,
	Flat = true,
	ZIndex = gemsPage.ZIndex + 1,
})

local function formatCountdown(sec: number): string
	sec = math.max(0, math.floor(sec))
	local h = sec // 3600
	local m = (sec % 3600) // 60
	local s = sec % 60
	return string.format("%02d:%02d:%02d", h, m, s)
end

local function updateStarterPackBanner()
	if not profile then
		spBanner.Visible = false
		packList.Position = UDim2.fromScale(0, 0)
		packList.Size = UDim2.fromScale(1, 1)
		return
	end
	local nowTs = os.time() + (ReplicatedStorage:GetAttribute("ClockOffset") or 0)
	local rem = Benefits.StarterPackRemaining(profile, nowTs)
	local showSp = rem > 0
	spBanner.Visible = showSp
	if showSp then
		spTimerLabel.Text = "RESTA " .. formatCountdown(rem)
		local prodId = ProductIds.DevProducts.StarterPack or 0
		if prodId > 0 then
			UI.setText(spBuyBtn, tostring(Benefits.StarterPack.Robux) .. " R$")
			UI.paint(spBuyBtn, "green")
		else
			UI.setText(spBuyBtn, "EM BREVE")
			UI.paint(spBuyBtn, "grey")
		end
		packList.Position = UDim2.fromScale(0, 0.335)
		packList.Size = UDim2.fromScale(1, 0.665)
	else
		packList.Position = UDim2.fromScale(0, 0)
		packList.Size = UDim2.fromScale(1, 1)
	end
end

task.spawn(function()
	while true do
		task.wait(1)
		if win.IsOpen() and tab == "Gemas" and profile then
			updateStarterPackBanner()
		end
	end
end)

-- Adapta colunas das grades no celular (Itens: 3 celular / 4 PC; GamePasses: 2 celular / 3 PC)
local function adaptGridCols(scrollObj: ScrollingFrame, compactCols: number, desktopCols: number)
	local g = scrollObj:FindFirstChildOfClass("UIGridLayout")
	if not g then
		return
	end
	local want = if UI.isCompact(canvas) then compactCols else desktopCols
	if g.FillDirectionMaxCells ~= want then
		g.FillDirectionMaxCells = want
		scrollObj.Size = UDim2.new(scrollObj.Size.X.Scale, scrollObj.Size.X.Offset - 1, scrollObj.Size.Y.Scale, scrollObj.Size.Y.Offset)
		task.defer(function()
			scrollObj.Size = UDim2.new(scrollObj.Size.X.Scale, scrollObj.Size.X.Offset + 1, scrollObj.Size.Y.Scale, scrollObj.Size.Y.Offset)
		end)
	end
end

local function adaptShopColumns()
	adaptGridCols(list, 3, 4)
	adaptGridCols(benefitList, 2, 3)
end
canvas:GetPropertyChangedSignal("AbsoluteSize"):Connect(adaptShopColumns)
task.defer(adaptShopColumns)

-- Tag inclinada rosa "NOVO" / destaque no canto superior direito do cartao (igual a arte LOJA)
local function addCornerRibbonTag(parent: GuiObject, text: string, colorKey: string?)
	local tag, tface = UI.panel(parent, {
		Name = "RibbonTag",
		Color = colorKey or "ribbonPink",
		Corner = 0.35,
		Shadow = false,
		Size = UDim2.fromScale(0.36, 0.105),
		Position = UDim2.fromScale(0.99, 0.02),
		AnchorPoint = Vector2.new(1, 0),
		StrokeColor = T.Outline,
		StrokeMult = 0.65,
		ZIndex = parent.ZIndex + 6,
	})
	tag.Rotation = 8
	UI.text(tface, text, { Name = "Text", Size = UDim2.fromScale(0.92, 0.82), Position = UDim2.fromScale(0.04, 0.09), Role = "Small", ZIndex = tface.ZIndex + 1 })
	return tag
end

-- botao de preco: verde glossy em pilula com o icone da moeda
local function priceButton(parent, p)
	local b, face = UI.button(parent, { Name = p.Name, Color = p.Color or "green", Size = p.Size, Position = p.Position, AnchorPoint = p.AnchorPoint, Corner = T.Corner.Pill, Sound = false, OnClick = p.OnClick, ZIndex = (parent.ZIndex or 2) + 2 })
	local row = UI.frame(face, { Name = "Row", Size = UDim2.fromScale(0.92, 0.78), Position = UDim2.fromScale(0.04, 0.11), ZIndex = face.ZIndex + 1 })
	local l = Instance.new("UIListLayout")
	l.FillDirection = Enum.FillDirection.Horizontal
	l.HorizontalAlignment = Enum.HorizontalAlignment.Center
	l.VerticalAlignment = Enum.VerticalAlignment.Center
	l.Padding = UDim.new(0.04, 0)
	l.SortOrder = Enum.SortOrder.LayoutOrder
	l.Parent = row
	if p.Icon then
		UI.icon(row, p.Icon, { Name = "Icon", Size = UDim2.fromScale(0.28, 0.92), LayoutOrder = 1, ZIndex = face.ZIndex + 2 })
	end
	UI.text(row, p.Text, { Name = "Label", Size = UDim2.fromScale(if p.Icon then 0.64 else 1, 1), Role = p.Role or "Small", LayoutOrder = 2, AlignX = if p.Icon then Enum.TextXAlignment.Left else Enum.TextXAlignment.Center, ZIndex = face.ZIndex + 2 })
	return b
end

-- Beneficios (GamePasses): cards quadrados grandes com orbes brilhantes, efeitos e promocao de Robux
local function refreshBenefits()
	UI.clear(benefitList)
	for i, id in ipairs(Benefits.Sorted()) do
		local def = Benefits.List[id]
		local owned = Benefits.Has(profile, id)
		local style = BENEFIT_STYLE[id] or {}
		local accent = if owned then T.Palette.hpHigh else (style.Accent or T.GoldTrim)
		local cardColor = if owned then "panel" elseif style.Featured then "panel" else "panelAlt"

		local card, face = UI.panel(benefitList, {
			Name = "Row_" .. id,
			Color = cardColor,
			Corner = 0.09,
			Shadow = false,
			StrokeColor = accent,
			StrokeMult = if owned or style.Featured then 1.35 else 1.05,
			LayoutOrder = i,
		})
		UI.shine(card)

		-- Fundo radiante animado na metade superior do card para destacar o icone brilhando
		local glowStage = Instance.new("Frame")
		glowStage.Name = "GlowStage"
		glowStage.Size = UDim2.fromScale(1, 0.45)
		glowStage.Position = UDim2.fromScale(0, 0)
		glowStage.BackgroundColor3 = accent
		glowStage.BackgroundTransparency = if owned then 0.72 else 0.62
		glowStage.BorderSizePixel = 0
		glowStage.ClipsDescendants = true
		glowStage.ZIndex = face.ZIndex + 1
		UI.corner(glowStage, 0.09)
		do
			local gg = Instance.new("UIGradient")
			gg.Rotation = 90
			gg.Transparency = NumberSequence.new({
				NumberSequenceKeypoint.new(0, 0.12),
				NumberSequenceKeypoint.new(0.68, 0.58),
				NumberSequenceKeypoint.new(1, 1),
			})
			gg.Parent = glowStage
		end
		glowStage.Parent = face
		UI.attachAnimatedBg(glowStage, {
			Corner = 0.09,
			Speed = if style.Featured then 38 else 26,
			RayTransparency = 0.58,
			WaveTransparency = 0.62,
		})

		-- Selo de desconto (-35% OFF) no canto superior esquerdo ou chip ATIVO se ja possui
		if owned then
			UI.chip(face, "ATIVO", "green", {
				Name = "OwnedTag",
				Icon = "tick",
				Size = UDim2.fromScale(0.36, 0.105),
				Position = UDim2.fromScale(0.035, 0.035),
				Role = "Small",
				ZIndex = face.ZIndex + 6,
			})
		elseif style.Discount then
			local discChip = UI.chip(face, style.Discount .. " OFF", "red", {
				Name = "DiscountTag",
				Size = UDim2.fromScale(0.36, 0.105),
				Position = UDim2.fromScale(0.035, 0.035),
				Role = "Small",
				ZIndex = face.ZIndex + 6,
			})
			discChip.Rotation = -4
		end

		-- Faixa inclinada de destaque no canto superior direito (MAIS VENDIDO / VIP / PROMO / EXCLUSIVO)
		if style.Tag then
			local rTag = addCornerRibbonTag(face, style.Tag, style.TagColor or "ribbonPink")
			rTag.Size = UDim2.fromScale(0.45, 0.105)
			rTag.Position = UDim2.fromScale(0.985, 0.03)
		end

		-- Orbe gigante brilhante no centro com aro dourado e raios giratorios
		UI.orb(face, BENEFIT_ICON[id] or "star", style.Orb or "gold", {
			Name = "IconOrb",
			Size = UDim2.fromScale(0.36, 0.35),
			Position = UDim2.fromScale(0.5, 0.27),
			AnchorPoint = Vector2.new(0.5, 0.5),
			GoldRim = true,
			AnimatedBg = true,
			AnimSpeed = if style.Featured then 44 else 32,
			RayTransparency = 0.42,
			ZIndex = face.ZIndex + 4,
		})

		-- Nome da GamePass em destaque
		local nameLbl = UI.text(face, UI.upper(def.Name), {
			Name = "Name",
			Size = UDim2.fromScale(0.92, 0.115),
			Position = UDim2.fromScale(0.04, 0.465),
			Role = "Heading",
			Color = if style.Featured or owned then "goldSoft" else "onDark",
			Wrap = false,
			ZIndex = face.ZIndex + 4,
		})
		nameLbl.TextWrapped = false

		-- Descricao objetiva do efeito
		UI.text(face, def.Effect, {
			Name = "Effect",
			Size = UDim2.fromScale(0.92, 0.13),
			Position = UDim2.fromScale(0.04, 0.58),
			Role = "Small",
			Color = "inkSoft",
			StrokeMult = 0.38,
			Wrap = true,
			ZIndex = face.ZIndex + 4,
		})

		if owned then
			if style.Configurable then
				UI.chip(face, "DESBLOQUEADO", "green", {
					Name = "Owned",
					Icon = "tick",
					Size = UDim2.fromScale(0.54, 0.165),
					Position = UDim2.fromScale(0.04, 0.785),
					Role = "Small",
					ZIndex = face.ZIndex + 4,
				})
				UI.button(face, {
					Name = "ConfigBtn",
					Text = "CONFIG",
					Icon = "gear",
					Layout = "row",
					Color = "blue",
					Corner = T.Corner.Pill,
					Size = UDim2.fromScale(0.36, 0.165),
					Position = UDim2.fromScale(0.96, 0.785),
					AnchorPoint = Vector2.new(1, 0),
					Role = "Small",
					ZIndex = face.ZIndex + 4,
					OnClick = function()
						win.Close(true)
						UI.open("Settings", "GamePasses")
					end,
				})
			else
				UI.chip(face, "PASSIVA ATIVA", "green", {
					Name = "Owned",
					Icon = "tick",
					Size = UDim2.fromScale(0.88, 0.165),
					Position = UDim2.fromScale(0.5, 0.785),
					AnchorPoint = Vector2.new(0.5, 0),
					Role = "Body",
					ZIndex = face.ZIndex + 4,
				})
			end
		else
			-- Ancoragem visual de promocao de Robux (preco original riscado + tag PROMO)
			local promoLine = if style.OldRobux
				then string.format("<font color='#A7B2E0'><s>DE %d R$</s></font>  <font color='#5CFF8D'><b>PROMO ROBUX</b></font>", style.OldRobux)
				else "<font color='#FFD84A'><b>OFERTA ESPECIAL</b></font>"
			UI.text(face, promoLine, {
				Name = "PromoAnchor",
				Size = UDim2.fromScale(0.92, 0.075),
				Position = UDim2.fromScale(0.04, 0.71),
				Role = "Small",
				Rich = true,
				StrokeMult = 0.35,
				ZIndex = face.ZIndex + 4,
			})

			local passId = ProductIds.GamePasses[id] or 0
			local hasPass = passId > 0
			local hasGems = def.Gems ~= nil
			local robuxBtn = priceButton(face, {
				Name = "Robux",
				Text = if hasPass then (def.Robux .. " R$") else "EM BREVE",
				Color = if hasPass then "green" else "grey",
				Role = if hasGems then "Small" else "Body",
				Size = UDim2.fromScale(if hasGems then 0.50 else 0.90, 0.165),
				Position = UDim2.fromScale(if hasGems then 0.04 else 0.05, 0.79),
				OnClick = function()
					local curId = ProductIds.GamePasses[id] or 0
					if curId == 0 then
						show(false, "Dispon\u{ed}vel no lan\u{e7}amento oficial! Compras em Gemas e Gold j\u{e1} funcionam.")
						return
					end
					UI.play("click")
					MarketplaceService:PromptGamePassPurchase(player, curId)
				end,
			})
			if hasPass then
				UI.shine(robuxBtn)
			end
			if hasGems then
				priceButton(face, {
					Name = "Gems",
					Icon = "gem",
					Text = UI.fmt(def.Gems),
					Color = "purple",
					Role = "Small",
					Size = UDim2.fromScale(0.40, 0.165),
					Position = UDim2.fromScale(0.96, 0.79),
					AnchorPoint = Vector2.new(1, 0),
					OnClick = function()
						local ok, text = Remotes.BuyBenefit:InvokeServer(id)
						show(ok, text, "purchase")
					end,
				})
			end
		end
	end
end

-- Pacotes de gemas e Tokens de Passiva (Developer Products em Robux).
local function refreshPacks()
	updateStarterPackBanner()
	UI.clear(packList)
	local ids = Benefits.SortedPacks()
	for i, id in ipairs(ids) do
		local pack = Benefits.GemPacks[id]
		local best = i == #ids
		local card, face = UI.panel(packList, { Name = "Pack_" .. id, Color = if best then "lendario" else "panelAlt", Corner = T.Corner.Card, Shadow = false, StrokeMult = 0.85, LayoutOrder = i })
		if best then
			UI.shine(card)
			UI.chip(face, "MELHOR VALOR", "red", { Name = "Best", Size = UDim2.fromScale(0.7, 0.11), Position = UDim2.fromScale(0.5, 0.03), AnchorPoint = Vector2.new(0.5, 0) })
		end
		UI.icon(face, "gem", { Name = "Icon", Size = UDim2.fromScale(0.3 + i * 0.05, 0.3 + i * 0.03), Position = UDim2.fromScale(0.5, 0.32), AnchorPoint = Vector2.new(0.5, 0.5) })
		UI.text(face, pack.Name, { Name = "Name", Size = UDim2.fromScale(0.9, 0.15), Position = UDim2.fromScale(0.05, 0.5), Role = "Heading", Color = "gems" })
		local prodId = ProductIds.DevProducts[id] or 0
		local hasProd = prodId > 0
		priceButton(face, { Name = "Robux", Text = if hasProd then (pack.Robux .. " R$") else "EM BREVE", Color = if hasProd then "green" else "grey", Size = UDim2.fromScale(0.8, 0.27), Position = UDim2.fromScale(0.1, 0.68), Role = "Body",
			OnClick = function()
				local curId = ProductIds.DevProducts[id] or 0
				if curId == 0 then
					show(false, "Dispon\u{ed}vel no lan\u{e7}amento oficial! Ganhe Gemas minerando, na Torre e nas Miss\u{f5}es.")
					return
				end
				UI.play("click")
				MarketplaceService:PromptProductPurchase(player, curId)
			end,
		})
	end
	local tokenIds = Benefits.SortedTokenPacks()
	for i, id in ipairs(tokenIds) do
		local pack = Benefits.TokenPacks[id]
		local best = i == #tokenIds
		local card, face = UI.panel(packList, { Name = "TokenPack_" .. id, Color = if best then "purple" else "panelAlt", Corner = T.Corner.Card, Shadow = false, StrokeColor = T.Palette.gems, StrokeMult = 0.9, LayoutOrder = 10 + i })
		if best then
			UI.shine(card)
			UI.chip(face, "MAIS TOKENS", "gold", { Name = "Best", Size = UDim2.fromScale(0.7, 0.11), Position = UDim2.fromScale(0.5, 0.03), AnchorPoint = Vector2.new(0.5, 0) })
		end
		UI.icon(face, "sparkle", { Name = "Icon", Size = UDim2.fromScale(0.3 + i * 0.04, 0.3 + i * 0.03), Position = UDim2.fromScale(0.5, 0.32), AnchorPoint = Vector2.new(0.5, 0.5) })
		UI.text(face, pack.Name, { Name = "Name", Size = UDim2.fromScale(0.92, 0.15), Position = UDim2.fromScale(0.04, 0.5), Role = "Body", Color = "gold" })
		local tokProdId = ProductIds.DevProducts[id] or 0
		local hasTokProd = tokProdId > 0
		priceButton(face, { Name = "Robux", Text = if hasTokProd then (pack.Robux .. " R$") else "EM BREVE", Color = if hasTokProd then "green" else "grey", Size = UDim2.fromScale(0.8, 0.27), Position = UDim2.fromScale(0.1, 0.68), Role = "Body",
			OnClick = function()
				local curId = ProductIds.DevProducts[id] or 0
				if curId == 0 then
					show(false, "Dispon\u{ed}vel no lan\u{e7}amento oficial! Voc\u{ea} pode comprar Tokens por Gemas na aba Itens.")
					return
				end
				UI.play("click")
				MarketplaceService:PromptProductPurchase(player, curId)
			end,
		})
	end
end

-- Itens + venda de minerio (cartoes pergaminho creme estilo arte LOJA + orbes com fundo animado)
local function refreshItems()
	UI.clear(list)
	local sold = if profile.GemsSold and profile.GemsSold.Day == Base.Day(os.time() + (ReplicatedStorage:GetAttribute("ClockOffset") or 0)) then profile.GemsSold.Amount else 0
	local ore, oface = UI.panel(list, { Name = "Row_Ore", Color = "parchment", Corner = T.Corner.Card, Shadow = false, StrokeColor = T.Palette.ore, StrokeMult = 1.0, LayoutOrder = -1 })
	UI.text(oface, "Vender Min\u{e9}rio", { Name = "Name", Size = UDim2.fromScale(0.92, 0.11), Position = UDim2.fromScale(0.04, 0.04), Role = "Small", Color = "parchmentInk", Stroke = false })
	UI.orb(oface, "ore", "ore", { Name = "IconOrb", Size = UDim2.fromScale(0.40, 0.29), Position = UDim2.fromScale(0.5, 0.31), AnchorPoint = Vector2.new(0.5, 0.5), ZIndex = oface.ZIndex + 1 })
	UI.text(oface, string.format("Min\u{e9}rio %s/%s\nGemas hoje %d/%d", UI.fmt(profile.Ore or 0), UI.fmt(Base.OreMax), sold, Base.DailyGemCap), { Name = "Owned", Size = UDim2.fromScale(0.90, 0.20), Position = UDim2.fromScale(0.05, 0.49), Role = "Small", Color = "parchmentSub", Stroke = false })
	priceButton(oface, { Name = "SellOre", Icon = "gem", Text = Base.OrePerGem .. " = 1", Color = "purple", Size = UDim2.fromScale(0.86, 0.21), Position = UDim2.fromScale(0.07, 0.74),
		OnClick = function()
			local ok, text = Remotes.SellOre:InvokeServer()
			show(ok, text, "purchase")
		end,
	})
	-- Cartao de Token de Passiva (compra direta por Gemas: 1x = 15 Gemas / 10x = 135 Gemas)
	local tokCard, tface = UI.panel(list, { Name = "Row_PassiveToken", Color = "parchment", Corner = T.Corner.Card, Shadow = false, StrokeColor = T.GoldTrim, StrokeMult = 1.15, LayoutOrder = 0 })
	UI.shine(tokCard)
	addCornerRibbonTag(tface, "NOVO", "ribbonPink")
	UI.text(tface, "Token Passiva", { Name = "Name", Size = UDim2.fromScale(0.68, 0.11), Position = UDim2.fromScale(0.05, 0.04), Role = "Small", Color = "parchmentInk", Stroke = false, AlignX = Enum.TextXAlignment.Left })
	UI.orb(tface, "sparkle", "purple", { Name = "IconOrb", Size = UDim2.fromScale(0.36, 0.26), Position = UDim2.fromScale(0.5, 0.29), AnchorPoint = Vector2.new(0.5, 0.5), GoldRim = true, ZIndex = tface.ZIndex + 1 })
	UI.text(tface, "Tem " .. UI.fmt(profile.PassiveTokens or 0) .. " \u{b7} Roleta Leste", { Name = "Owned", Size = UDim2.fromScale(0.92, 0.09), Position = UDim2.fromScale(0.04, 0.43), Role = "Small", Color = "parchmentSub", Stroke = false })
	for k, offer in ipairs(Passives.SortedGemOffers()) do
		priceButton(tface, {
			Name = "Buy_" .. offer.Id,
			Icon = "gem",
			Text = (if offer.Tokens > 1 then ("x" .. offer.Tokens .. " ") else "") .. UI.fmt(offer.Gems),
			Size = UDim2.fromScale(0.86, 0.19),
			Position = UDim2.fromScale(0.07, 0.54 + (k - 1) * 0.22),
			Color = if k == 1 then "purple" else "orange",
			OnClick = function()
				local ok, text = Remotes.BuyPassiveTokens:InvokeServer(offer.Id)
				show(ok, text, "purchase")
			end,
		})
	end
	-- Cartao de Token Shiny (compra direta por Gemas: 1x = 50 Gemas / 5x = 225 Gemas)
	local sTokCard, stface = UI.panel(list, { Name = "Row_ShinyToken", Color = "parchment", Corner = T.Corner.Card, Shadow = false, StrokeColor = T.Palette.teal, StrokeMult = 1.15, LayoutOrder = 0 })
	UI.shine(sTokCard)
	addCornerRibbonTag(stface, "SHINY", "ribbonBlue")
	UI.text(stface, "Token Shiny", { Name = "Name", Size = UDim2.fromScale(0.68, 0.11), Position = UDim2.fromScale(0.05, 0.04), Role = "Small", Color = "parchmentInk", Stroke = false, AlignX = Enum.TextXAlignment.Left })
	UI.orb(stface, "sparkle", "teal", { Name = "IconOrb", Size = UDim2.fromScale(0.36, 0.26), Position = UDim2.fromScale(0.5, 0.29), AnchorPoint = Vector2.new(0.5, 0.5), GoldRim = true, ZIndex = stface.ZIndex + 1 })
	UI.text(stface, "Tem " .. UI.fmt(profile.ShinyTokens or 0) .. " \u{b7} Port\u{e3}o Oeste", { Name = "Owned", Size = UDim2.fromScale(0.92, 0.09), Position = UDim2.fromScale(0.04, 0.43), Role = "Small", Color = "parchmentSub", Stroke = false })
	for k, offer in ipairs(Summon.SortedShinyTokenOffers()) do
		priceButton(stface, {
			Name = "Buy_" .. offer.Id,
			Icon = "gem",
			Text = (if offer.Tokens > 1 then ("x" .. offer.Tokens .. " ") else "") .. UI.fmt(offer.Gems),
			Size = UDim2.fromScale(0.86, 0.19),
			Position = UDim2.fromScale(0.07, 0.54 + (k - 1) * 0.22),
			Color = if k == 1 then "purple" else "orange",
			OnClick = function()
				local ok, res = Remotes:WaitForChild("BuyShinyTokens"):InvokeServer(offer.Id)
				local txt = if typeof(res) == "table" then (res.Message or "Token Shiny adquirido!") else tostring(res or "")
				show(ok, txt, "purchase")
			end,
		})
	end
	for _, id in ipairs(Items.Sorted()) do
		local item = Items.Get(id)
		if not item.Price then
			continue -- doces e outros itens que nao se compram
		end
		local style = ITEM_STYLE[id] or {}
		local card, face = UI.panel(list, { Name = "Row_" .. id, Color = "parchment", Corner = T.Corner.Card, Shadow = false, StrokeColor = style.Frame or T.Outline, StrokeMult = if style.Frame then math.min(style.FrameMult or 1, 1.2) else 0.9, LayoutOrder = item.Order or 99 })
		if style.Shine then
			UI.shine(card)
		end
		if style.Tag then
			addCornerRibbonTag(face, style.Tag, "ribbonPink")
		end
		UI.text(face, item.Name, {
			Name = "Name",
			Size = UDim2.fromScale(if style.Tag then 0.60 else 0.90, 0.11),
			Position = UDim2.fromScale(0.05, 0.035),
			Role = "Small",
			Color = "parchmentInk",
			AlignX = if style.Tag then Enum.TextXAlignment.Left else Enum.TextXAlignment.Center,
			Stroke = false,
		})
		UI.orb(face, ITEM_ICON[id] or "bag", style.Orb or "blue", { Name = "IconOrb", Size = UDim2.fromScale(0.36, 0.26), Position = UDim2.fromScale(0.5, 0.285), AnchorPoint = Vector2.new(0.5, 0.5), ZIndex = face.ZIndex + 1 })
		UI.text(face, "Tem " .. (profile.Bag[id] or 0) .. " \u{b7} " .. (item.Description or ""), { Name = "Owned", Size = UDim2.fromScale(0.92, 0.095), Position = UDim2.fromScale(0.04, 0.43), Role = "Small", Color = "parchmentSub", Stroke = false })
		for k, qty in ipairs({ 1, 10 }) do
			priceButton(face, { Name = "Buy" .. qty .. "_" .. id, Icon = "coin", Text = (if qty == 10 then "x10 " else "") .. UI.fmt(item.Price * qty), Size = UDim2.fromScale(0.86, 0.19), Position = UDim2.fromScale(0.07, 0.54 + (k - 1) * 0.22),
				Color = if qty == 1 then "green" else "teal",
				OnClick = function()
					local ok, text = Remotes.BuyItem:InvokeServer(id, qty)
					show(ok, text, "purchase")
				end,
			})
		end
	end
end

refresh = function()
	if not profile then
		return
	end
	UI.countTo(goldLabel, profile.Gold or 0)
	UI.countTo(gemsLabel, profile.Gems or 0)
	if tab == "Beneficios" then
		UI.keepScroll(benefitList, refreshBenefits)
	elseif tab == "Gemas" then
		UI.keepScroll(packList, refreshPacks)
	else
		UI.keepScroll(list, refreshItems)
	end
end

Remotes:WaitForChild("ProfileUpdated").OnClientEvent:Connect(function(p)
	profile = p
	if win.IsOpen() then
		refresh()
	end
end)
task.spawn(function()
	local ok, p = pcall(function()
		return Remotes:WaitForChild("GetProfile"):InvokeServer()
	end)
	if ok and p then
		profile = p
	end
end)

local function openShop(initialTab: string?)
	if UI.inBattle() then
		return
	end
	msg.Text = ""
	if initialTab and pages[initialTab] then
		tab = initialTab
	end
	win.Open()
	selectTab(tab)
end

ProximityPromptService.PromptTriggered:Connect(function(prompt)
	if prompt.Name == "ShopPrompt" then
		openShop()
	end
end)

-- botao Loja do HUD (aceita aba inicial opcional, ex: UI.open("Shop", "Beneficios"))
UI.onOpen("Shop", function(initialTab: string?)
	if win.IsOpen() and not initialTab then
		win.Close()
	else
		openShop(initialTab)
	end
end)
