--[[
	ShinyTransferClient (Maquina 3D de Transferencia Shiny - Portao Oeste)
	- Abre pelo ProximityPrompt da Maquina Shiny (ShinyTransferOpen) ou UI.open("ShinyTransfer").
	- Escolha a dedo via HUD unificada de Equipe 3D (UI.pickCharacter):
	    * Esquerda: Heroi Receptor (nao-Shiny) que vai receber o brilho (+10% atributos) mantendo
	      100% do Nivel, Genetica, Treino, Estrelas, Passiva e Despertar.
	    * Direita: 1 Doador Shiny (Brilhante) da MESMA especie que sera sacrificado + AUTOPREENCHER.
	- Custo: 1 Token Shiny + Gold proporcional a raridade (Summon.ShinyTransferCost).
	- Inclui compra rapida de Token Shiny (50 Gemas / 5 por 225 Gemas) e animacao de showcase prismatico.
	- Zero emojis (100% UI.Icons), tema Midnight-Blue Anime, 100% validado no servidor.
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
local UI = require(ReplicatedStorage:WaitForChild("UI"))
local TeamCards = require(ReplicatedStorage:WaitForChild("TeamCards"))
local T = UI.Theme

local profile = nil
local targetUid: string? = nil
local donorUid: string? = nil
local busy = false
local buyOpen = false

local canvas = UI.screen(gui)
gui.DisplayOrder = 10

local win = UI.window(canvas, {
	Name = "ShinyTransferWindow",
	Title = "TRANSFER\u{ca}NCIA SHINY",
	Icon = "sparkle",
	HeaderColor = "teal",
	Size = UDim2.fromScale(0.92, 0.86),
	Aspect = 1.82,
})
local body = win.Body

-- Topo: saldo de Token Shiny, atalho de compra por Gemas e carteira de Gold
local topRow = UI.frame(body, { Name = "TopRow", Size = UDim2.fromScale(1, 0.115), Position = UDim2.fromScale(0, 0) })
local subLbl = UI.text(topRow, "Transfira o brilho (+10% stats) de 1 Shiny da mesma esp\u{e9}cie para o seu melhor her\u{f3}i.", {
	Name = "Sub",
	Size = UDim2.fromScale(0.42, 0.90),
	Position = UDim2.fromScale(0, 0.05),
	Role = "Small",
	Color = "inkSoft",
	AlignX = Enum.TextXAlignment.Left,
	Wrap = true,
	StrokeMult = 0.4,
})
local _, tokenLabel = UI.pill(topRow, "sparkle", "teal", {
	Name = "ShinyTokens",
	Size = UDim2.fromScale(0.19, 0.90),
	Position = UDim2.fromScale(0.44, 0.5),
	AnchorPoint = Vector2.new(0, 0.5),
	Role = "Small",
})
local buyTokBtn = UI.button(topRow, {
	Name = "BuyShinyTokenBtn",
	Text = "+ TOKEN",
	Icon = "gem",
	Layout = "row",
	Color = "purple",
	Size = UDim2.fromScale(0.15, 0.90),
	Position = UDim2.fromScale(0.645, 0.5),
	AnchorPoint = Vector2.new(0, 0.5),
	Role = "Small",
	Corner = 0.28,
	Sound = false,
})
local _, goldLabel = UI.pill(topRow, "coin", "gold", {
	Name = "Gold",
	Size = UDim2.fromScale(0.19, 0.90),
	Position = UDim2.fromScale(1, 0.5),
	AnchorPoint = Vector2.new(1, 0.5),
	Role = "Small",
})

-- Area central: Receptor (Esquerda) + Doador Shiny (Direita)
local mainArea = UI.frame(body, {
	Name = "MainArea",
	Size = UDim2.fromScale(1, 0.665),
	Position = UDim2.fromScale(0, 0.13),
})

-- ESQUERDA: HERÓI RECEPTOR (NÃO-SHINY)
local leftCol, leftFace = UI.panel(mainArea, {
	Name = "TargetCol",
	Size = UDim2.fromScale(0.47, 1),
	Position = UDim2.fromScale(0, 0),
	Color = "panelAlt",
	Corner = T.Corner.Card,
	Shadow = false,
})
UI.stroke(leftFace, Color3.fromRGB(96, 238, 255), 1.3)
UI.text(leftFace, "1. HER\u{d3}I RECEPTOR (RECEBE SHINY)", {
	Name = "Title",
	Size = UDim2.fromScale(0.92, 0.10),
	Position = UDim2.fromScale(0.04, 0.03),
	Role = "Small",
	Color = "teal",
	AlignX = Enum.TextXAlignment.Left,
})
local targetSlotHolder = UI.frame(leftFace, {
	Name = "TargetPortrait",
	Size = UDim2.fromScale(0.52, 0.44),
	Position = UDim2.fromScale(0.5, 0.145),
	AnchorPoint = Vector2.new(0.5, 0),
	Aspect = 1,
	AspectAxis = Enum.DominantAxis.Height,
})
local targetCard = TeamCards.new(targetSlotHolder, { Name = "TargetCard", Size = UDim2.fromScale(1, 1), ZIndex = 4 })

local targetNameLbl = UI.text(leftFace, "Nenhum her\u{f3}i selecionado", {
	Name = "TargetName",
	Size = UDim2.fromScale(0.92, 0.095),
	Position = UDim2.fromScale(0.04, 0.605),
	Role = "Body",
	Color = "onDark",
})
local targetKeepLbl = UI.text(leftFace, "Mant\u{e9}m 100%: N\u{ed}vel, Gen\u{e9}tica, Treino, Estrelas, Passiva e Despertar.", {
	Name = "TargetKeep",
	Size = UDim2.fromScale(0.92, 0.105),
	Position = UDim2.fromScale(0.04, 0.70),
	Role = "Small",
	Color = "gold",
	Wrap = true,
	StrokeMult = 0.4,
})
local pickTargetBtn = UI.button(leftFace, {
	Name = "PickTargetBtn",
	Text = "ESCOLHER RECEPTOR",
	Icon = "team",
	Layout = "row",
	Color = "blue",
	Size = UDim2.fromScale(0.84, 0.145),
	Position = UDim2.fromScale(0.5, 0.96),
	AnchorPoint = Vector2.new(0.5, 1),
	Role = "Small",
})

-- ICONE CENTRAL DE TRANSFERENCIA
local midBadge = UI.frame(mainArea, {
	Name = "MidArrow",
	Size = UDim2.fromScale(0.06, 0.24),
	Position = UDim2.fromScale(0.5, 0.45),
	AnchorPoint = Vector2.new(0.5, 0.5),
	ZIndex = 6,
})
UI.icon(midBadge, "sparkle", {
	Name = "PrismIcon",
	Size = UDim2.fromScale(0.95, 0.95),
	Position = UDim2.fromScale(0.5, 0.5),
	AnchorPoint = Vector2.new(0.5, 0.5),
	AspectAxis = Enum.DominantAxis.Width,
	ZIndex = 6,
})

-- DIREITA: DOADOR SHINY (SACRIFÍCIO)
local rightCol, rightFace = UI.panel(mainArea, {
	Name = "DonorCol",
	Size = UDim2.fromScale(0.47, 1),
	Position = UDim2.fromScale(0.53, 0),
	Color = "panelAlt",
	Corner = T.Corner.Card,
	Shadow = false,
})
UI.stroke(rightFace, T.Palette.gold, 1.3)
UI.text(rightFace, "2. DOADOR SHINY (SACRIFICADO)", {
	Name = "Title",
	Size = UDim2.fromScale(0.92, 0.10),
	Position = UDim2.fromScale(0.04, 0.03),
	Role = "Small",
	Color = "gold",
	AlignX = Enum.TextXAlignment.Left,
})
local donorSlotHolder = UI.frame(rightFace, {
	Name = "DonorPortrait",
	Size = UDim2.fromScale(0.52, 0.44),
	Position = UDim2.fromScale(0.5, 0.145),
	AnchorPoint = Vector2.new(0.5, 0),
	Aspect = 1,
	AspectAxis = Enum.DominantAxis.Height,
})
local donorCard = TeamCards.new(donorSlotHolder, { Name = "DonorCard", Size = UDim2.fromScale(1, 1), ZIndex = 4 })

local donorNameLbl = UI.text(rightFace, "Nenhum doador Shiny selecionado", {
	Name = "DonorName",
	Size = UDim2.fromScale(0.92, 0.095),
	Position = UDim2.fromScale(0.04, 0.605),
	Role = "Body",
	Color = "onDark",
})
local donorHintLbl = UI.text(rightFace, "Mesma esp\u{e9}cie, Brilhante e livre (Favoritos/Time protegidos).", {
	Name = "DonorHint",
	Size = UDim2.fromScale(0.92, 0.105),
	Position = UDim2.fromScale(0.04, 0.70),
	Role = "Small",
	Color = "inkSoft",
	Wrap = true,
	StrokeMult = 0.4,
})
local pickDonorBtn = UI.button(rightFace, {
	Name = "PickDonorBtn",
	Text = "ESCOLHER SHINY",
	Icon = "sparkle",
	Layout = "row",
	Color = "purple",
	Size = UDim2.fromScale(0.46, 0.145),
	Position = UDim2.fromScale(0.05, 0.96),
	AnchorPoint = Vector2.new(0, 1),
	Role = "Small",
})
local autoFillBtn = UI.button(rightFace, {
	Name = "AutoFillBtn",
	Text = "AUTO",
	Icon = "star",
	Layout = "row",
	Color = "gold",
	Size = UDim2.fromScale(0.42, 0.145),
	Position = UDim2.fromScale(0.95, 0.96),
	AnchorPoint = Vector2.new(1, 1),
	Role = "Small",
})

-- Rodape: custo (1 Token Shiny + Gold) + feedback + botao TRANSFERIR
local footer = UI.frame(body, {
	Name = "Footer",
	Size = UDim2.fromScale(1, 0.185),
	Position = UDim2.fromScale(0, 0.815),
})
local costLbl = UI.text(footer, "Custo: 1 Token Shiny + Gold por raridade", {
	Name = "Cost",
	Size = UDim2.fromScale(0.56, 0.48),
	Position = UDim2.fromScale(0, 0.04),
	Role = "Body",
	Color = "gold",
	AlignX = Enum.TextXAlignment.Left,
})
local msgLbl = UI.text(footer, "", {
	Name = "Message",
	Size = UDim2.fromScale(0.56, 0.46),
	Position = UDim2.fromScale(0, 0.52),
	Role = "Small",
	Color = "hpHigh",
	AlignX = Enum.TextXAlignment.Left,
	StrokeMult = 0.4,
})
local transferBtn = UI.button(footer, {
	Name = "TransferBtn",
	Text = "TRANSFERIR SHINY",
	Icon = "sparkle",
	Layout = "row",
	Color = "teal",
	Size = UDim2.fromScale(0.41, 0.88),
	Position = UDim2.fromScale(1, 0.5),
	AnchorPoint = Vector2.new(1, 0.5),
	Role = "Body",
	Sound = false,
})

-- Overlay de compra rapida de Token Shiny por Gemas
local buyPanel, buyFace = UI.panel(body, {
	Name = "BuyOverlay",
	Color = "panel",
	Size = UDim2.fromScale(0.76, 0.78),
	Position = UDim2.fromScale(0.5, 0.5),
	AnchorPoint = Vector2.new(0.5, 0.5),
	Corner = 0.06,
	Shadow = true,
	Visible = false,
	ZIndex = 16,
})
UI.stroke(buyFace, Color3.fromRGB(96, 238, 255), 1.6)
UI.text(buyFace, "ADQUIRIR TOKEN SHINY", {
	Name = "Title",
	Size = UDim2.fromScale(0.72, 0.12),
	Position = UDim2.fromScale(0.04, 0.04),
	Role = "Heading",
	Color = "teal",
	AlignX = Enum.TextXAlignment.Left,
	ZIndex = 17,
})
local buyCloseBtn = UI.button(buyFace, {
	Name = "CloseBuy",
	Text = "VOLTAR",
	Color = "red",
	Size = UDim2.fromScale(0.20, 0.12),
	Position = UDim2.fromScale(0.96, 0.04),
	AnchorPoint = Vector2.new(1, 0),
	Role = "Small",
	Corner = 0.28,
	ZIndex = 17,
})
local buyWalletLbl = UI.text(buyFace, "", {
	Name = "Wallet",
	Size = UDim2.fromScale(0.92, 0.09),
	Position = UDim2.fromScale(0.04, 0.18),
	Role = "Small",
	Rich = true,
	AlignX = Enum.TextXAlignment.Left,
	ZIndex = 17,
})
local buyScroll = UI.scroll(buyFace, {
	Name = "Offers",
	Size = UDim2.fromScale(0.92, 0.52),
	Position = UDim2.fromScale(0.04, 0.29),
	Gap = 0.05,
	Flat = true,
	ZIndex = 17,
})
UI.text(buyFace, "Tamb\u{e9}m dropa gr\u{e1}tis em Raids 5 Estrelas (10%) / 6 Estrelas (20%), Chefes do Infinito andar 15+ (10%, garantido a cada 30 andares) e N\u{ed}vel da Conta (Nv. 20, 40 e 50).", {
	Name = "DropHint",
	Size = UDim2.fromScale(0.92, 0.14),
	Position = UDim2.fromScale(0.04, 0.83),
	Role = "Small",
	Color = "inkSoft",
	AlignX = Enum.TextXAlignment.Left,
	Wrap = true,
	ZIndex = 17,
})

-- Showcase celebratorio ao transferir Shiny
local showcase = UI.frame(canvas, {
	Name = "ShinyShowcase",
	Size = UDim2.fromScale(1, 1),
	Position = UDim2.fromScale(0, 0),
	Visible = false,
	ZIndex = 50,
})
local showScrim = Instance.new("Frame")
showScrim.Size = UDim2.fromScale(3, 3)
showScrim.Position = UDim2.fromScale(0.5, 0.5)
showScrim.AnchorPoint = Vector2.new(0.5, 0.5)
showScrim.BackgroundColor3 = Color3.fromRGB(6, 14, 30)
showScrim.BackgroundTransparency = 0.08
showScrim.BorderSizePixel = 0
showScrim.ZIndex = 50
showScrim.Parent = showcase

local showBurst = Instance.new("ImageLabel")
showBurst.Size = UDim2.fromScale(0.85, 0.85)
showBurst.Position = UDim2.fromScale(0.5, 0.44)
showBurst.AnchorPoint = Vector2.new(0.5, 0.5)
showBurst.BackgroundTransparency = 1
showBurst.Image = UI.Icons.summon_sunburst or ""
showBurst.ImageColor3 = Color3.fromRGB(100, 240, 255)
showBurst.ImageTransparency = 0.25
showBurst.ZIndex = 51
showBurst.Parent = showcase
do
	local ar = Instance.new("UIAspectRatioConstraint")
	ar.AspectRatio = 1
	ar.Parent = showBurst
end

local showCardHolder = UI.frame(showcase, {
	Name = "HeroHolder",
	Size = UDim2.fromScale(0.28, 0.40),
	Position = UDim2.fromScale(0.5, 0.43),
	AnchorPoint = Vector2.new(0.5, 0.5),
	Aspect = 1,
	AspectAxis = Enum.DominantAxis.Height,
	ZIndex = 54,
})
local showHeroCard = TeamCards.new(showCardHolder, { Name = "HeroCard", Size = UDim2.fromScale(1, 1), ZIndex = 54 })

local showTitleLbl = UI.text(showcase, "BRILHO TRANSFERIDO!", {
	Name = "ShowTitle",
	Size = UDim2.fromScale(0.86, 0.09),
	Position = UDim2.fromScale(0.5, 0.10),
	AnchorPoint = Vector2.new(0.5, 0),
	Role = "Title",
	Color = "teal",
	ZIndex = 55,
})
local showSubLbl = UI.text(showcase, "", {
	Name = "ShowSub",
	Size = UDim2.fromScale(0.86, 0.07),
	Position = UDim2.fromScale(0.5, 0.72),
	AnchorPoint = Vector2.new(0.5, 0),
	Role = "Heading",
	Color = "gold",
	ZIndex = 55,
})
local showContinueBtn = UI.button(showcase, {
	Name = "ContinueBtn",
	Text = "CONTINUAR",
	Color = "teal",
	Size = UDim2.fromScale(0.26, 0.095),
	Position = UDim2.fromScale(0.5, 0.88),
	AnchorPoint = Vector2.new(0.5, 0.5),
	Role = "Body",
	ZIndex = 56,
})

local showSpinConn: RBXScriptConnection? = nil
local function closeShowcase()
	if showSpinConn then
		showSpinConn:Disconnect()
		showSpinConn = nil
	end
	showHeroCard.Clear()
	showcase.Visible = false
end
showContinueBtn.Activated:Connect(closeShowcase)

local function playShinyShowcase(uid: string, member, charName: string)
	closeShowcase()
	showTitleLbl.Text = "BRILHO TRANSFERIDO!"
	showSubLbl.Text = charName .. " agora \u{e9} BRILHANTE (+10% atributos)!"
	showHeroCard.Set(uid, member)
	showcase.Visible = true
	UI.play("summon_legendary")
	local t0 = os.clock()
	showSpinConn = RunService.RenderStepped:Connect(function()
		showBurst.Rotation = (os.clock() - t0) * 32
	end)
end

local function showMsg(ok: boolean, text: string)
	msgLbl.TextColor3 = if ok then T.Palette.hpHigh else T.Palette.hpLow
	msgLbl.Text = text
end

local function donorBlockReason(uid: string, m, wantedCharId: string?): string?
	if not m then
		return "N\u{e3}o encontrado."
	end
	if uid == targetUid then
		return "Este \u{e9} o receptor."
	end
	if wantedCharId and m.CharacterId ~= wantedCharId then
		return "Precisa ser da mesma esp\u{e9}cie."
	end
	if m.Variant ~= "Brilhante" then
		return "Precisa ser Brilhante (Shiny)."
	end
	if m.Favorite == true then
		return "Favorito protegido."
	end
	if m.Awakened == true then
		return "Desperto protegido."
	end
	if profile and typeof(profile.Team) == "table" and table.find(profile.Team, uid) ~= nil then
		return "Est\u{e1} no Time."
	end
	local job = profile and profile.TrainingMachine and profile.TrainingMachine.Job
	if typeof(job) == "table" and job.Uid == uid then
		return "Est\u{e1} na C\u{e1}psula."
	end
	return nil
end

local function sanitizeSelection()
	if not profile or typeof(profile.Collection) ~= "table" then
		targetUid = nil
		donorUid = nil
		return
	end
	local tm = targetUid and profile.Collection[targetUid]
	if not tm or tm.Variant == "Brilhante" then
		targetUid = nil
		donorUid = nil
		return
	end
	local dm = donorUid and profile.Collection[donorUid]
	if not dm or donorBlockReason(donorUid :: string, dm, tm.CharacterId) ~= nil then
		donorUid = nil
	end
end

local refresh
local function renderBuyOverlay()
	buyPanel.Visible = buyOpen
	if not buyOpen or not profile then
		return
	end
	UI.clear(buyScroll)
	local gemsNow = profile.Gems or 0
	local tokNow = profile.ShinyTokens or 0
	buyWalletLbl.Text = string.format(
		"Suas Gemas: <font color='#C982FF'><b>%s</b></font>  \u{b7}  Tokens Shiny atuais: <font color='#73F5FF'><b>%s</b></font>",
		UI.fmt(gemsNow),
		if profile.DevInfinite == true then "INF" else UI.fmt(tokNow)
	)
	for i, offer in ipairs(Summon.SortedShinyTokenOffers()) do
		local _, oface = UI.panel(buyScroll, {
			Name = "Offer_" .. offer.Id,
			Color = "panelAlt",
			Size = UDim2.fromScale(0.98, 0),
			Aspect = 7.4,
			RowMax = 64,
			Corner = 0.22,
			Shadow = false,
			StrokeColor = Color3.fromRGB(96, 238, 255),
			StrokeMult = 0.75,
			LayoutOrder = i,
			ZIndex = 18,
		})
		UI.icon(oface, "sparkle", { Name = "Icon", Size = UDim2.fromScale(0.11, 0.72), Position = UDim2.fromScale(0.02, 0.14), ZIndex = 19 })
		local badgeTxt = if offer.Badge then ("  <font color='#FFD254'>[" .. offer.Badge .. "]</font>") else ""
		UI.text(oface, "<b>" .. offer.Name .. "</b>" .. badgeTxt, {
			Name = "Title", Size = UDim2.fromScale(0.54, 0.48), Position = UDim2.fromScale(0.15, 0.08), Role = "Body", AlignX = Enum.TextXAlignment.Left, Rich = true, ZIndex = 19,
		})
		UI.text(oface, "Necess\u{e1}rio na M\u{e1}quina de Transfer\u{ea}ncia Shiny.", {
			Name = "Sub", Size = UDim2.fromScale(0.54, 0.36), Position = UDim2.fromScale(0.15, 0.56), Role = "Small", Color = "inkSoft", AlignX = Enum.TextXAlignment.Left, StrokeMult = 0.3, ZIndex = 19,
		})
		UI.button(oface, {
			Name = "BuyBtn",
			Text = UI.fmt(offer.Gems),
			Icon = "gem",
			Layout = "row",
			Color = if gemsNow >= offer.Gems or profile.DevInfinite == true then "purple" else "grey",
			Size = UDim2.fromScale(0.26, 0.72),
			Position = UDim2.fromScale(0.97, 0.5),
			AnchorPoint = Vector2.new(1, 0.5),
			Role = "Small",
			Corner = 0.28,
			ZIndex = 19,
			OnClick = function()
				if busy then
					return
				end
				busy = true
				local ok, res = Remotes:WaitForChild("BuyShinyTokens"):InvokeServer(offer.Id)
				local okP, fresh = pcall(function()
					return Remotes.GetProfile:InvokeServer()
				end)
				if okP and typeof(fresh) == "table" then
					profile = fresh
				end
				busy = false
				local txt = if typeof(res) == "table" then (res.Message or "Token Shiny adquirido!") else tostring(res or "")
				showMsg(ok, txt)
				UI.play(if ok then "purchase" else "error")
				refresh()
			end,
		})
	end
end

refresh = function()
	if not profile then
		return
	end
	sanitizeSelection()
	local tokens = math.max(0, math.floor(tonumber(profile.ShinyTokens) or 0))
	tokenLabel.Text = if profile.DevInfinite == true then "INF Shiny" else (UI.fmt(tokens) .. " Shiny")
	goldLabel.Text = if profile.DevInfinite == true then "INF" else UI.fmt(profile.Gold or 0)

	local tm = targetUid and profile.Collection and profile.Collection[targetUid]
	local tDef = tm and Characters.Get(tm.CharacterId)
	if tm and tDef then
		targetCard.Set(targetUid, tm)
		targetNameLbl.Text = string.format("%s (Nv. %d · GEN %d%%)", tDef.Name, tm.Level or 1, math.floor(Genetics.Average(tm.Genetics) + 0.5))
		targetKeepLbl.Text = "Mant\u{e9}m 100% do N\u{ed}vel, Gen\u{e9}tica, Treino, Estrelas, Passiva e Despertar!"
		targetKeepLbl.TextColor3 = T.Palette.gold

		local freeShinyCount = 0
		for uid, m in pairs(profile.Collection) do
			if donorBlockReason(uid, m, tm.CharacterId) == nil then
				freeShinyCount += 1
			end
		end

		local dm = donorUid and profile.Collection[donorUid]
		if dm then
			donorCard.Set(donorUid, dm)
			donorNameLbl.Text = string.format("%s BRILHANTE (Nv. %d)", tDef.Name, dm.Level or 1)
			donorHintLbl.Text = string.format("GEN %d%% · Este Shiny ser\u{e1} sacrificado na transfer\u{ea}ncia.", math.floor(Genetics.Average(dm.Genetics) + 0.5))
			donorHintLbl.TextColor3 = T.Palette.hpMid
		else
			donorCard.Clear()
			donorNameLbl.Text = "Nenhum doador Shiny selecionado"
			donorHintLbl.Text = string.format("Shinies livres de %s dispon\u{ed}veis: %d (Favoritos/Time protegidos)", tDef.Name, freeShinyCount)
			donorHintLbl.TextColor3 = if freeShinyCount > 0 then T.Palette.gold else T.Palette.inkSoft
		end

		local goldCost = Summon.ShinyTransferCost(tDef.Rarity)
		local hasGold = profile.DevInfinite == true or (profile.Gold or 0) >= goldCost
		local hasTok = profile.DevInfinite == true or tokens >= 1
		costLbl.Text = string.format("Custo: 1 Token Shiny + %s Gold (%s)", UI.fmt(goldCost), Summon.RarityName[tDef.Rarity] or tDef.Rarity)
		costLbl.TextColor3 = if hasGold and hasTok then T.Palette.gold else T.Palette.hpLow

		local ready = dm ~= nil and hasGold and hasTok
		UI.setDisabled(transferBtn, not ready, if ready then "teal" else "grey")
		UI.setDisabled(autoFillBtn, freeShinyCount == 0, if freeShinyCount > 0 then "gold" else "grey")
	else
		targetCard.Clear()
		donorCard.Clear()
		targetNameLbl.Text = "Nenhum her\u{f3}i selecionado"
		targetKeepLbl.Text = "Toque em ESCOLHER RECEPTOR para escolher um her\u{f3}i n\u{e3}o-Shiny."
		targetKeepLbl.TextColor3 = T.Palette.inkSoft
		donorNameLbl.Text = "Nenhum doador Shiny selecionado"
		donorHintLbl.Text = "Escolha o receptor primeiro para filtrar Shinies da mesma esp\u{e9}cie."
		donorHintLbl.TextColor3 = T.Palette.inkSoft
		costLbl.Text = "Custo: 1 Token Shiny + 2.000g a 50.000g (por raridade)"
		costLbl.TextColor3 = T.Palette.gold
		UI.setDisabled(transferBtn, true, "grey")
		UI.setDisabled(autoFillBtn, true, "grey")
	end

	renderBuyOverlay()
end

local function openTargetPicker()
	if not profile or busy then
		return
	end
	win.Close(true)
	UI.pickCharacter({
		Title = "ESCOLHER RECEPTOR (N\u{c3}O-SHINY)",
		HeaderColor = "teal",
		Icon = "sparkle",
		Subtitle = "Mostrando apenas personagens que ainda n\u{e3}o s\u{e3}o Brilhantes (Shiny)",
		EmptyMessage = "Todos os seus personagens j\u{e1} s\u{e3}o Brilhantes ou sua cole\u{e7}\u{e3}o est\u{e1} vazia.",
		ActionLabel = "ESCOLHER RECEPTOR",
		ActionColor = "teal",
		ReturnTo = "ShinyTransfer",
		SelectedUid = targetUid,
		Filter = function(_uid, m)
			return m.Variant ~= "Brilhante"
		end,
		GetBadge = function(uid, m, _def, prof)
			if uid == targetUid then
				return "RECEPTOR", "teal"
			end
			if typeof(prof.Team) == "table" and table.find(prof.Team, uid) ~= nil then
				return "NO TIME", "green"
			end
			return nil, nil
		end,
		OnPick = function(uid)
			if targetUid ~= uid then
				targetUid = uid
				donorUid = nil
			end
			showMsg(true, "")
			UI.play("click")
			return true, nil, true
		end,
	})
end

local function openDonorPicker()
	if not profile or busy then
		return
	end
	local tm = targetUid and profile.Collection and profile.Collection[targetUid]
	local tDef = tm and Characters.Get(tm.CharacterId)
	if not tm or not tDef then
		showMsg(false, "Escolha primeiro o her\u{f3}i receptor \u{e0} esquerda!")
		UI.play("error")
		return
	end
	win.Close(true)
	UI.pickCharacter({
		Title = "ESCOLHER SHINY DE " .. UI.upper(tDef.Name),
		HeaderColor = "gold",
		Icon = "sparkle",
		Subtitle = "Apenas c\u{f3}pias Brilhantes livres de " .. tDef.Name .. " (ser\u{e1} sacrificada)",
		EmptyMessage = "Nenhum " .. tDef.Name .. " Brilhante livre dispon\u{ed}vel (Favoritos, Time e Despertos s\u{e3}o protegidos).",
		ActionLabel = "SACRIFICAR SHINY",
		ActionColor = "red",
		ReturnTo = "ShinyTransfer",
		SelectedUid = donorUid,
		Filter = function(uid, m)
			return donorBlockReason(uid, m, tm.CharacterId) == nil
		end,
		GetBadge = function(uid)
			if uid == donorUid then
				return "DOADOR", "gold"
			end
			return "SHINY", "purple"
		end,
		OnPick = function(uid)
			donorUid = uid
			showMsg(true, "")
			UI.play("click")
			return true, nil, true
		end,
	})
end

pickTargetBtn.Activated:Connect(openTargetPicker)
targetCard.Root.Activated:Connect(openTargetPicker)
pickDonorBtn.Activated:Connect(openDonorPicker)
donorCard.Root.Activated:Connect(openDonorPicker)

autoFillBtn.Activated:Connect(function()
	if not profile or busy or not targetUid then
		return
	end
	local tm = profile.Collection and profile.Collection[targetUid]
	if not tm then
		return
	end
	local candidates = {}
	for uid, m in pairs(profile.Collection) do
		if donorBlockReason(uid, m, tm.CharacterId) == nil then
			table.insert(candidates, { Uid = uid, Member = m })
		end
	end
	if #candidates == 0 then
		showMsg(false, "Nenhuma c\u{f3}pia Shiny livre dispon\u{ed}vel para autopreencher.")
		UI.play("error")
		return
	end
	-- Escolhe a copia Shiny mais fraca (menor nivel / menor genetica) para proteger a mais forte
	table.sort(candidates, function(a, b)
		if (a.Member.Level or 1) ~= (b.Member.Level or 1) then
			return (a.Member.Level or 1) < (b.Member.Level or 1)
		end
		return Genetics.Total(a.Member.Genetics) < Genetics.Total(b.Member.Genetics)
	end)
	donorUid = candidates[1].Uid
	UI.play("click")
	showMsg(true, "Doador Shiny preenchido automaticamente (c\u{f3}pia mais fraca).")
	refresh()
end)

buyTokBtn.Activated:Connect(function()
	if busy then
		return
	end
	UI.play("click")
	buyOpen = not buyOpen
	renderBuyOverlay()
end)

buyCloseBtn.Activated:Connect(function()
	buyOpen = false
	renderBuyOverlay()
end)

transferBtn.Activated:Connect(function()
	if busy or not profile or not targetUid or not donorUid then
		return
	end
	local tUid = targetUid
	local dUid = donorUid
	local tm = profile.Collection and profile.Collection[tUid]
	local tDef = tm and Characters.Get(tm.CharacterId)
	if not tm or not tDef then
		return
	end

	busy = true
	UI.setDisabled(transferBtn, true, "grey")
	UI.setText(transferBtn, "TRANSFERINDO...")
	UI.play("summon_charge")

	local ok, msg, payload = Remotes:WaitForChild("ShinyTransfer"):InvokeServer(tUid, dUid)
	local okP, fresh = pcall(function()
		return Remotes.GetProfile:InvokeServer()
	end)
	if okP and typeof(fresh) == "table" then
		profile = fresh
	end
	busy = false
	UI.setText(transferBtn, "TRANSFERIR SHINY")

	if ok then
		local updatedMember = profile and profile.Collection and profile.Collection[tUid]
		targetUid = nil
		donorUid = nil
		showMsg(true, tostring(msg or "Brilho transferido com sucesso!"))
		refresh()
		if updatedMember then
			playShinyShowcase(tUid, updatedMember, (payload and payload.CharacterName) or tDef.Name)
		end
	else
		showMsg(false, tostring(msg or "N\u{e3}o foi poss\u{ed}vel transferir o brilho."))
		UI.play("error")
		refresh()
	end
end)

local function openMachine()
	if UI.inBattle() then
		return
	end
	local okP, fresh = pcall(function()
		return Remotes.GetProfile:InvokeServer()
	end)
	if okP and typeof(fresh) == "table" then
		profile = fresh
	end
	buyOpen = false
	showMsg(true, "")
	if not win.IsOpen() then
		win.Open()
	end
	refresh()
end

win.CloseButton.Activated:Connect(function()
	buyOpen = false
	targetCard.Clear()
	donorCard.Clear()
end)

Remotes:WaitForChild("ShinyTransferOpen").OnClientEvent:Connect(openMachine)

UI.onOpen("ShinyTransfer", function()
	if win.IsOpen() then
		win.Close()
	else
		openMachine()
	end
end)

UI.onBattle(function(on)
	if on then
		closeShowcase()
		if win.IsOpen() then
			buyOpen = false
			targetCard.Clear()
			donorCard.Clear()
			win.Close(true)
		end
	end
end)

Remotes:WaitForChild("ProfileUpdated").OnClientEvent:Connect(function(p)
	if typeof(p) == "table" then
		profile = p
		if win.IsOpen() and not busy then
			refresh()
		end
	end
end)

-- Animacao leve 60 FPS do nucleo prismatico da Maquina Shiny 3D quando o jogador esta perto
local coreBaseCF: CFrame? = nil
local animT = 0
RunService.RenderStepped:Connect(function(dt)
	local map = workspace:FindFirstChild("Map")
	local shrine = map and map:FindFirstChild("ShinyTransferShrine")
	local mach = shrine and shrine:FindFirstChild("ShinyMachine")
	local core = mach and mach:FindFirstChild("ShinyCore") :: BasePart?
	if not core then
		return
	end
	local hrp = player and player.Character and player.Character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if hrp and (hrp.Position - core.Position).Magnitude > 110 then
		return
	end
	if not coreBaseCF then
		coreBaseCF = core.CFrame
	end
	animT += math.min(dt, 0.05)
	local bob = math.sin(animT * 2.4) * 0.45
	local basePos = (coreBaseCF :: CFrame).Position + Vector3.new(0, bob, 0)
	core.CFrame = CFrame.new(basePos) * CFrame.Angles(animT * 0.85, animT * 1.6, math.rad(45))
end)
