--[[
	PassiveRerollClient (StarterGui/PassiveRerollGui/PassiveRerollClient)
	Tela da Maquina de Passivas localizada na extensao do Portao Leste (Workspace.Map.PassiveRerollShrine).
	- Aberta pelo servidor via Remotes.PassiveRerollOpen ao pressionar E na Maquina.
	- Permite roletar passivas (Comum 55% / Raro 30% / Epico 12% / Lendario 3%, sem pity)
	  gastando 1 Token de Passiva, com substituicao direta e botao de Cadeado (trava manual).
	- Personagens Despertos podem alternar entre Passiva Secreta e Passiva Roletada (1 ativa por vez).
	- Inclui atalho de compra de Tokens por Gemas e catalogo completo de passivas/chances.
	- Anima suavemente o cristal central da Maquina 3D quando o jogador esta proximo.
	- Padrao visual Midnight-Blue Anime, 100% UI.Icons (zero emojis).
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local gui = script.Parent
local Remotes = ReplicatedStorage:WaitForChild("Remotes")
local Data = ReplicatedStorage:WaitForChild("Data")
local Characters = require(Data:WaitForChild("Characters"))
local Passives = require(Data:WaitForChild("Passives"))
local TypeChart = require(Data:WaitForChild("TypeChart"))
local Tower = require(Data:WaitForChild("Tower"))
local Benefits = require(Data:WaitForChild("Benefits"))
local CS = require(ReplicatedStorage:WaitForChild("ClientSettings"))
local UI = require(ReplicatedStorage:WaitForChild("UI"))
local TeamCards = require(ReplicatedStorage:WaitForChild("TeamCards"))
local T = UI.Theme
CS.start()

local profile = nil
local selectedUid: string? = nil
local busy = false
local listCards = {}
local activeOverlay: string? = nil -- "Catalog" | "Buy" | "AutoTargets" | nil
local autoTargets: { [string]: boolean } = {}
local autoRolling = false
local autoRollCancel = false

local function countAutoTargets(): number
	local n = 0
	for _, on in pairs(autoTargets) do
		if on then
			n += 1
		end
	end
	return n
end

local RARITY_PANEL = {
	Comum = "panelAlt",
	Raro = "blue",
	Epico = "purple",
	Lendario = "lendario",
	Secreta = "purple",
}

local canvas = UI.screen(gui)
gui.DisplayOrder = 14

local win = UI.window(canvas, {
	Name = "PassiveRerollWindow",
	Title = "M\u{c1}QUINA DE PASSIVAS",
	Icon = "sparkle",
	HeaderColor = "teal",
	Size = UDim2.fromScale(0.92, 0.88),
	MaxSize = Vector2.new(1100, 590),
})
local body = win.Body

-- Painel esquerdo: todos os personagens da colecao
local leftPanel, leftFace = UI.panel(body, { Name = "Left", Color = "slot", Corner = 0.06, Shadow = false, ZIndex = 2 })
local leftTitle = UI.text(leftFace, "SEUS PERSONAGENS", {
	Name = "Title", Role = "Small", Color = "inkSoft", AlignX = Enum.TextXAlignment.Left, StrokeMult = 0.45, ZIndex = 3,
})
local charScroll = UI.scroll(leftFace, { Name = "CharList", Gap = 0.022, Flat = true })

-- Painel direito: Tokens, personagem selecionado, passiva roletada, cadeado, chances e botao de girar
local rightPanel, rightFace = UI.panel(body, { Name = "Right", Color = "slot", Corner = 0.06, Shadow = false, ZIndex = 2 })

-- Barra superior direita: saldo de Tokens + botoes Comprar & Ver Passivas
local topBar = UI.frame(rightFace, { Name = "TopBar", ZIndex = 3 })
local tokenPill, tokenLabel = UI.pill(topBar, "sparkle", "purple", { Name = "TokenPill", Role = "Body", ZIndex = 4 })
local buyShortcutBtn = UI.button(topBar, {
	Name = "BuyTokensBtn",
	Text = "+ TOKENS",
	Icon = "gem",
	Layout = "row",
	Color = "green",
	Role = "Small",
	Corner = 0.28,
	ZIndex = 4,
	Sound = false,
})
local catalogBtn = UI.button(topBar, {
	Name = "CatalogBtn",
	Text = "PASSIVAS",
	Icon = "book",
	Layout = "row",
	Color = "blue",
	Role = "Small",
	Corner = 0.28,
	ZIndex = 4,
	Sound = false,
})

-- Cartao do personagem selecionado
local charCard, charFace = UI.panel(rightFace, { Name = "CharCard", Color = "panelAlt", Corner = 0.10, Shadow = false, ZIndex = 3 })
local portrait = TeamCards.new(charFace, { Name = "Portrait", CompactPortrait = true, ZIndex = 4 })
portrait.Root.Active = false
portrait.Root.Selectable = false
local charNameLbl = UI.text(charFace, "", { Name = "CharName", Role = "Body", AlignX = Enum.TextXAlignment.Left, Rich = true, ZIndex = 4 })
local charMetaLbl = UI.text(charFace, "", { Name = "CharMeta", Role = "Small", Color = "inkSoft", AlignX = Enum.TextXAlignment.Left, StrokeMult = 0.4, ZIndex = 4 })
local lockBtn = UI.button(charFace, {
	Name = "LockBtn",
	Text = "DESTRAVADA",
	Icon = "lock",
	Layout = "row",
	Color = "grey",
	Role = "Small",
	Corner = 0.26,
	ZIndex = 5,
	Sound = false,
})

-- Cartao da Passiva Roletada (destaque central com animacao de giro)
local passCard, passFace = UI.panel(rightFace, { Name = "PassiveCard", Color = "panelAlt", Corner = 0.10, Shadow = false, ZIndex = 3 })
local passIcon = UI.icon(passFace, "sparkle", { Name = "PassIcon", ZIndex = 4 })
local passRarityLbl = UI.text(passFace, "", { Name = "PassRarity", Role = "Small", AlignX = Enum.TextXAlignment.Left, Rich = true, StrokeMult = 0.45, ZIndex = 4 })
local passNameLbl = UI.text(passFace, "", { Name = "PassName", Role = "Heading", AlignX = Enum.TextXAlignment.Left, Rich = true, ZIndex = 4 })
local passDescLbl = UI.text(passFace, "", { Name = "PassDesc", Role = "Small", Color = "inkSoft", AlignX = Enum.TextXAlignment.Left, AlignY = Enum.TextYAlignment.Top, Wrap = true, StrokeMult = 0.35, ZIndex = 4 })

-- Barra condicional para Despertos (troca entre Passiva Secreta e Roletada)
local awakeBar, awakeFace = UI.panel(rightFace, { Name = "AwakeModeBar", Color = "purple", Corner = 0.18, Shadow = false, Visible = false, ZIndex = 3 })
local awakeLbl = UI.text(awakeFace, "", { Name = "AwakeLbl", Role = "Small", AlignX = Enum.TextXAlignment.Left, Rich = true, StrokeMult = 0.4, ZIndex = 4 })
local awakeToggleBtn = UI.button(awakeFace, {
	Name = "AwakeToggleBtn",
	Text = "USAR ROLETADA",
	Icon = "swap",
	Layout = "row",
	Color = "teal",
	Role = "Small",
	Corner = 0.26,
	ZIndex = 5,
	Sound = false,
})

-- Faixa de chances (transparente, sem pity)
local oddsLbl = UI.text(rightFace,
	"<font color='#A8BEDF'>Comum 55%</font>  \u{b7}  <font color='#5EC4FF'>Raro 30%</font>  \u{b7}  <font color='#D48CFF'>\u{c9}pico 12%</font>  \u{b7}  <font color='#FFD254'><b>Lend\u{e1}rio 3%</b></font>",
	{ Name = "OddsStrip", Role = "Small", Rich = true, StrokeMult = 0.4, ZIndex = 3 }
)

local statusMsg = UI.text(rightFace, "", { Name = "Message", Role = "Small", Color = "gold", StrokeMult = 0.45, ZIndex = 4 })
local rollBtn = UI.button(rightFace, {
	Name = "RollButton",
	Text = "ROLETAR (1 TOKEN)",
	Icon = "sparkle",
	Layout = "row",
	Color = "teal",
	Role = "Small",
	Corner = 0.24,
	ZIndex = 5,
	Sound = false,
})
local autoRollBtn = UI.button(rightFace, {
	Name = "AutoRollBtn",
	Text = "AUTO-ROLL",
	Icon = "swap",
	Layout = "row",
	Color = "purple",
	Role = "Small",
	Corner = 0.24,
	ZIndex = 5,
	Sound = false,
})

-- Overlay interno para Catalogo de Passivas, Compra Rapida ou Selecao do Auto-Roll
local overlayPanel, overlayFace = UI.panel(rightFace, { Name = "Overlay", Color = "panel", Corner = 0.08, Shadow = true, Visible = false, ZIndex = 12 })
local overlayTitle = UI.text(overlayFace, "", { Name = "Title", Role = "Body", Color = "gold", AlignX = Enum.TextXAlignment.Left, ZIndex = 13 })
local overlayCloseBtn = UI.button(overlayFace, { Name = "CloseOverlay", Text = "VOLTAR", Color = "red", Role = "Small", Corner = 0.26, ZIndex = 13 })
local overlayScroll = UI.scroll(overlayFace, { Name = "Scroll", Gap = 0.025, Flat = true, ZIndex = 13 })
local overlayFooter = UI.frame(overlayFace, { Name = "AutoFooter", Visible = false, ZIndex = 13 })
local overlayClearBtn = UI.button(overlayFooter, {
	Name = "ClearTargetsBtn",
	Text = "LIMPAR",
	Color = "grey",
	Role = "Small",
	Corner = 0.26,
	ZIndex = 14,
	Sound = false,
})
local overlayStartAutoBtn = UI.button(overlayFooter, {
	Name = "StartAutoRollBtn",
	Text = "INICIAR AUTO-ROLL (0)",
	Icon = "swap",
	Layout = "row",
	Color = "purple",
	Role = "Small",
	Corner = 0.26,
	ZIndex = 14,
	Sound = false,
})

local function layout()
	local rawW, rawH = UI.unscaledSize(body)
	local W, H = math.floor(rawW + 0.5), math.floor(rawH + 0.5)
	if W < 20 or H < 20 then
		return
	end
	local gap = math.max(8, math.floor(W * 0.014))
	local leftW = math.floor(W * 0.36)
	local rightW = math.max(180, W - leftW - gap)

	leftPanel.Position = UDim2.fromOffset(0, 0)
	leftPanel.Size = UDim2.fromOffset(leftW, H)
	rightPanel.Position = UDim2.fromOffset(leftW + gap, 0)
	rightPanel.Size = UDim2.fromOffset(rightW, H)

	-- Esquerda
	local pad = 8
	local hdrH = 20
	leftTitle.Position = UDim2.fromOffset(pad, 6)
	leftTitle.Size = UDim2.fromOffset(leftW - pad * 2, hdrH)
	charScroll.Position = UDim2.fromOffset(pad, 6 + hdrH + 4)
	charScroll.Size = UDim2.fromOffset(leftW - pad * 2, math.max(40, H - hdrH - 16))

	-- Direita
	local rw = rightW - pad * 2
	local barH = math.clamp(math.floor(H * 0.095), 34, 44)
	topBar.Position = UDim2.fromOffset(pad, 6)
	topBar.Size = UDim2.fromOffset(rw, barH)

	local btnW = math.clamp(math.floor(rw * 0.24), 86, 130)
	local catW = math.clamp(math.floor(rw * 0.24), 86, 130)
	local pillW = math.max(96, rw - btnW - catW - 12)
	tokenPill.Position = UDim2.fromOffset(0, 0)
	tokenPill.Size = UDim2.fromOffset(pillW, barH)
	buyShortcutBtn.Position = UDim2.fromOffset(pillW + 6, 0)
	buyShortcutBtn.Size = UDim2.fromOffset(btnW, barH)
	catalogBtn.Position = UDim2.fromOffset(pillW + btnW + 12, 0)
	catalogBtn.Size = UDim2.fromOffset(catW, barH)

	local y = 6 + barH + 8
	local charH = math.clamp(math.floor(H * 0.20), 74, 102)
	charCard.Position = UDim2.fromOffset(pad, y)
	charCard.Size = UDim2.fromOffset(rw, charH)

	local portS = math.min(charH - 12, 76)
	portrait.Root.Position = UDim2.fromOffset(8, math.floor((charH - portS) / 2))
	portrait.Root.Size = UDim2.fromOffset(portS, portS)

	local lockW = math.clamp(math.floor(rw * 0.27), 96, 140)
	local lockH = math.clamp(charH - 26, 34, 42)
	lockBtn.Position = UDim2.fromOffset(rw - lockW - 8, math.floor((charH - lockH) / 2))
	lockBtn.Size = UDim2.fromOffset(lockW, lockH)

	local tx = 8 + portS + 10
	local tw = math.max(60, rw - tx - lockW - 16)
	charNameLbl.Position = UDim2.fromOffset(tx, math.floor(charH * 0.16))
	charNameLbl.Size = UDim2.fromOffset(tw, math.floor(charH * 0.34))
	charMetaLbl.Position = UDim2.fromOffset(tx, math.floor(charH * 0.52))
	charMetaLbl.Size = UDim2.fromOffset(tw, math.floor(charH * 0.32))

	y += charH + 8
	local btnH = math.max(T.TouchMin + 4, math.min(54, math.floor(H * 0.11)))
	local msgH = 18
	local oddsH = 18
	local btnY = H - btnH - 6
	local actGap = 8
	local autoW = math.clamp(math.floor(rw * 0.39), 116, 185)
	local rollW = math.max(120, rw - autoW - actGap)
	rollBtn.Position = UDim2.fromOffset(pad, btnY)
	rollBtn.Size = UDim2.fromOffset(rollW, btnH)
	autoRollBtn.Position = UDim2.fromOffset(pad + rollW + actGap, btnY)
	autoRollBtn.Size = UDim2.fromOffset(autoW, btnH)

	statusMsg.Position = UDim2.fromOffset(pad, btnY - msgH - 3)
	statusMsg.Size = UDim2.fromOffset(rw, msgH)

	oddsLbl.Position = UDim2.fromOffset(pad, btnY - msgH - oddsH - 6)
	oddsLbl.Size = UDim2.fromOffset(rw, oddsH)

	local bottomLimit = btnY - msgH - oddsH - 12
	local awakeH = if awakeBar.Visible then math.clamp(math.floor(H * 0.105), 38, 48) else 0
	if awakeBar.Visible then
		awakeBar.Position = UDim2.fromOffset(pad, bottomLimit - awakeH)
		awakeBar.Size = UDim2.fromOffset(rw, awakeH)
		local togW = math.clamp(math.floor(rw * 0.32), 112, 160)
		awakeToggleBtn.Position = UDim2.fromOffset(rw - togW - 6, 4)
		awakeToggleBtn.Size = UDim2.fromOffset(togW, awakeH - 8)
		awakeLbl.Position = UDim2.fromOffset(10, 4)
		awakeLbl.Size = UDim2.fromOffset(math.max(60, rw - togW - 22), awakeH - 8)
		bottomLimit -= awakeH + 8
	end

	local passH = math.max(76, bottomLimit - y)
	passCard.Position = UDim2.fromOffset(pad, y)
	passCard.Size = UDim2.fromOffset(rw, passH)

	local pIconS = math.clamp(math.floor(passH * 0.38), 32, 52)
	passIcon.Position = UDim2.fromOffset(12, 12)
	passIcon.Size = UDim2.fromOffset(pIconS, pIconS)

	local ptx = 12 + pIconS + 10
	local ptw = math.max(80, rw - ptx - 12)
	passRarityLbl.Position = UDim2.fromOffset(ptx, 10)
	passRarityLbl.Size = UDim2.fromOffset(ptw, 18)
	passNameLbl.Position = UDim2.fromOffset(ptx, 28)
	passNameLbl.Size = UDim2.fromOffset(ptw, 28)
	passDescLbl.Position = UDim2.fromOffset(12, math.max(12 + pIconS + 8, 60))
	passDescLbl.Size = UDim2.fromOffset(rw - 24, math.max(24, passH - math.max(12 + pIconS + 8, 60) - 8))

	-- Overlay interno (Catalogo, Compra ou Auto-Roll)
	overlayPanel.Position = UDim2.fromOffset(pad, 6)
	overlayPanel.Size = UDim2.fromOffset(rw, H - 12)
	overlayTitle.Position = UDim2.fromOffset(10, 8)
	overlayTitle.Size = UDim2.fromOffset(rw - 110, 30)
	overlayCloseBtn.Position = UDim2.fromOffset(rw - 94, 6)
	overlayCloseBtn.Size = UDim2.fromOffset(86, 32)
	local footH = if activeOverlay == "AutoTargets" then 46 else 0
	overlayScroll.Position = UDim2.fromOffset(8, 44)
	overlayScroll.Size = UDim2.fromOffset(rw - 16, math.max(60, H - 64 - footH))
	overlayFooter.Visible = activeOverlay == "AutoTargets"
	if overlayFooter.Visible then
		local fw = rw - 16
		overlayFooter.Position = UDim2.fromOffset(8, H - 12 - footH - 4)
		overlayFooter.Size = UDim2.fromOffset(fw, 40)
		local clrW = math.clamp(math.floor(fw * 0.28), 80, 120)
		overlayClearBtn.Position = UDim2.fromOffset(0, 0)
		overlayClearBtn.Size = UDim2.fromOffset(clrW, 40)
		overlayStartAutoBtn.Position = UDim2.fromOffset(clrW + 8, 0)
		overlayStartAutoBtn.Size = UDim2.fromOffset(math.max(100, fw - clrW - 8), 40)
	end
end
body:GetPropertyChangedSignal("AbsoluteSize"):Connect(layout)

local function inTeamSet(): { [string]: boolean }
	local set = {}
	for _, uid in ipairs((profile and profile.Team) or {}) do
		set[uid] = true
	end
	return set
end

local function collectCharacters()
	local out = {}
	if not profile or not profile.Collection then
		return out
	end
	local teamSet = inTeamSet()
	for uid, m in pairs(profile.Collection) do
		local def = Characters.Get(m.CharacterId)
		if def then
			table.insert(out, {
				Uid = uid,
				Member = m,
				Def = def,
				InTeam = teamSet[uid] == true,
			})
		end
	end
	table.sort(out, function(a, b)
		if a.InTeam ~= b.InTeam then
			return a.InTeam
		end
		if (a.Member.Level or 1) ~= (b.Member.Level or 1) then
			return (a.Member.Level or 1) > (b.Member.Level or 1)
		end
		return a.Def.Name < b.Def.Name
	end)
	return out
end

local refresh, refreshRight, startAutoRoll
local autoPickRows: { [string]: { Button: TextButton, Badge: Frame } } = {}

local function syncAutoTargetHeaderAndButtons()
	local selCount = countAutoTargets()
	if activeOverlay == "AutoTargets" then
		overlayTitle.Text = string.format("AUTO-ROLL - ALVOS (%d SELECIONADAS)", selCount)
		UI.setText(overlayClearBtn, "LIMPAR (" .. selCount .. ")")
		UI.setDisabled(overlayClearBtn, selCount == 0, if selCount > 0 then "red" else "grey")
		local m = profile and selectedUid and profile.Collection and profile.Collection[selectedUid]
		local locked = m ~= nil and m.PassiveLocked == true
		local tokens = (profile and profile.PassiveTokens) or 0
		local canAfford = (profile and profile.DevInfinite == true) or tokens >= (Passives.TokenCost or 1)
		if locked then
			UI.setText(overlayStartAutoBtn, "PASSIVA TRAVADA")
			UI.setDisabled(overlayStartAutoBtn, true, "grey")
		elseif not canAfford then
			UI.setText(overlayStartAutoBtn, string.format("SEM TOKENS (%d ALVOS)", selCount))
			UI.setDisabled(overlayStartAutoBtn, true, "grey")
		else
			UI.setText(overlayStartAutoBtn, string.format("INICIAR AUTO-ROLL (%d)", selCount))
			UI.setDisabled(overlayStartAutoBtn, selCount == 0, if selCount > 0 then "purple" else "grey")
		end
	end
	if not autoRolling then
		local lbl = if selCount > 0 then ("AUTO-ROLL (" .. selCount .. ")") else "AUTO-ROLL"
		UI.setText(autoRollBtn, lbl)
	end
end

local function renderOverlay()
	UI.clear(overlayScroll)
	table.clear(autoPickRows)
	if not activeOverlay then
		overlayPanel.Visible = false
		overlayFooter.Visible = false
		return
	end
	overlayPanel.Visible = true
	overlayFooter.Visible = activeOverlay == "AutoTargets"
	layout()
	if activeOverlay == "Catalog" then
		overlayTitle.Text = "CAT\u{c1}LOGO DE PASSIVAS (18 NA ROLETA)"
		local orderIdx = 0
		for _, rateInfo in ipairs(Passives.RollRates) do
			local rar = rateInfo.Rarity
			local pct = math.floor(rateInfo.Weight * 100 + 0.5)
			local rarLabel = Passives.RarityLabels[rar] or rar
			local rarHex = Passives.RarityHex[rar] or "#FFFFFF"
			orderIdx += 1
			UI.text(overlayScroll,
				string.format("<font color='%s'><b>%s  \u{b7}  %d%%</b></font>", rarHex, string.upper(rarLabel), pct),
				{ Name = "Hdr_" .. rar, Size = UDim2.fromScale(0.98, 0), Aspect = 15, RowMax = 26, Role = "Small", AlignX = Enum.TextXAlignment.Left, Rich = true, LayoutOrder = orderIdx, ZIndex = 14 }
			)
			for _, p in ipairs(Passives.ListByRarity(rar)) do
				orderIdx += 1
				local _, rface = UI.panel(overlayScroll, {
					Name = "Cat_" .. p.Id,
					Color = "panelAlt",
					Size = UDim2.fromScale(0.98, 0),
					Aspect = 8.4,
					RowMax = 56,
					Corner = 0.20,
					Shadow = false,
					StrokeColor = p.Color,
					StrokeMult = 0.65,
					LayoutOrder = orderIdx,
					ZIndex = 14,
				})
				UI.text(rface, string.format("<font color='%s'><b>%s</b></font>", rarHex, p.Name), {
					Name = "Name", Size = UDim2.fromScale(0.95, 0.42), Position = UDim2.fromScale(0.025, 0.06), Role = "Small", AlignX = Enum.TextXAlignment.Left, Rich = true, ZIndex = 15,
				})
				UI.text(rface, p.Short or p.Description, {
					Name = "Desc", Size = UDim2.fromScale(0.95, 0.46), Position = UDim2.fromScale(0.025, 0.48), Role = "Small", Color = "inkSoft", AlignX = Enum.TextXAlignment.Left, Wrap = true, StrokeMult = 0.3, ZIndex = 15,
				})
			end
		end
	elseif activeOverlay == "Buy" then
		overlayTitle.Text = "COMPRAR TOKENS DE PASSIVA"
		local gemsNow = (profile and profile.Gems) or 0
		UI.text(overlayScroll,
			string.format("Suas Gemas: <font color='#C982FF'><b>%s</b></font>  \u{b7}  Tokens atuais: <font color='#FFD254'><b>%s</b></font>", UI.fmt(gemsNow), UI.fmt((profile and profile.PassiveTokens) or 0)),
			{ Name = "WalletInfo", Size = UDim2.fromScale(0.98, 0), Aspect = 14, RowMax = 28, Role = "Small", Rich = true, LayoutOrder = 1, ZIndex = 14 }
		)
		for i, offer in ipairs(Passives.SortedGemOffers()) do
			local _, oface = UI.panel(overlayScroll, {
				Name = "Offer_" .. offer.Id,
				Color = "panelAlt",
				Size = UDim2.fromScale(0.98, 0),
				Aspect = 7.2,
				RowMax = 66,
				Corner = 0.22,
				Shadow = false,
				StrokeColor = T.Palette.gems,
				StrokeMult = 0.75,
				LayoutOrder = i + 1,
				ZIndex = 14,
			})
			UI.icon(oface, "sparkle", { Name = "Icon", Size = UDim2.fromScale(0.11, 0.72), Position = UDim2.fromScale(0.02, 0.14), ZIndex = 15 })
			local badgeTxt = if offer.Badge then ("  <font color='#FFD254'>[" .. offer.Badge .. "]</font>") else ""
			UI.text(oface, "<b>" .. offer.Name .. "</b>" .. badgeTxt, {
				Name = "Title", Size = UDim2.fromScale(0.52, 0.48), Position = UDim2.fromScale(0.15, 0.08), Role = "Body", AlignX = Enum.TextXAlignment.Left, Rich = true, ZIndex = 15,
			})
			UI.text(oface, "Use na M\u{e1}quina de Passivas para roletar.", {
				Name = "Sub", Size = UDim2.fromScale(0.52, 0.36), Position = UDim2.fromScale(0.15, 0.56), Role = "Small", Color = "inkSoft", AlignX = Enum.TextXAlignment.Left, StrokeMult = 0.3, ZIndex = 15,
			})
			UI.button(oface, {
				Name = "BuyBtn",
				Text = UI.fmt(offer.Gems),
				Icon = "gem",
				Layout = "row",
				Color = if gemsNow >= offer.Gems or (profile and profile.DevInfinite == true) then "purple" else "grey",
				Size = UDim2.fromScale(0.28, 0.70),
				Position = UDim2.fromScale(0.97, 0.5),
				AnchorPoint = Vector2.new(1, 0.5),
				Role = "Small",
				Corner = 0.28,
				ZIndex = 15,
				OnClick = function()
					if busy then
						return
					end
					busy = true
					local ok, msg = Remotes.BuyPassiveTokens:InvokeServer(offer.Id)
					busy = false
					statusMsg.TextColor3 = if ok then T.Palette.gold else T.Palette.hpLow
					statusMsg.Text = tostring(msg or "")
					UI.play(if ok then "purchase" else "error")
					if ok then
						local okP, fresh = pcall(function()
							return Remotes.GetProfile:InvokeServer()
						end)
						if okP and typeof(fresh) == "table" then
							profile = fresh
						end
						refresh()
					end
				end,
			})
		end
		UI.text(overlayScroll,
			"Tamb\u{e9}m dropa gr\u{e1}tis nas Torres F\u{e1}cil, M\u{e9}dio, Dif\u{ed}cil e Infinito, Raids Globais, Login e Miss\u{f5}es Di\u{e1}rias (e pacotes Robux na Loja).",
			{ Name = "Hint", Size = UDim2.fromScale(0.98, 0), Aspect = 10, RowMax = 44, Role = "Small", Color = "inkSoft", Wrap = true, LayoutOrder = 10, ZIndex = 14 }
		)
	elseif activeOverlay == "AutoTargets" then
		syncAutoTargetHeaderAndButtons()
		local curMember = profile and selectedUid and profile.Collection and profile.Collection[selectedUid]
		local synPassiveId = if curMember then Characters.ThematicSynergyPassiveId(curMember.CharacterId) else nil
		UI.text(overlayScroll,
			"Marque as passivas desejadas abaixo e clique em INICIAR AUTO-ROLL. O giro para somente ao obter um alvo ou acabar os Tokens.",
			{ Name = "AutoHint", Size = UDim2.fromScale(0.98, 0), Aspect = 12, RowMax = 38, Role = "Small", Color = "inkSoft", AlignX = Enum.TextXAlignment.Left, Wrap = true, LayoutOrder = 1, ZIndex = 14 }
		)
		local orderIdx = 1
		-- Mostra de Lendario para Comum para facilitar selecionar as mais raras primeiro
		for idx = #Passives.RollRates, 1, -1 do
			local rateInfo = Passives.RollRates[idx]
			local rar = rateInfo.Rarity
			local pct = math.floor(rateInfo.Weight * 100 + 0.5)
			local rarLabel = Passives.RarityLabels[rar] or rar
			local rarHex = Passives.RarityHex[rar] or "#FFFFFF"
			orderIdx += 1
			UI.text(overlayScroll,
				string.format("<font color='%s'><b>%s  \u{b7}  %d%%</b></font>", rarHex, string.upper(rarLabel), pct),
				{ Name = "AutoHdr_" .. rar, Size = UDim2.fromScale(0.98, 0), Aspect = 15, RowMax = 24, Role = "Small", AlignX = Enum.TextXAlignment.Left, Rich = true, LayoutOrder = orderIdx, ZIndex = 14 }
			)
			for _, p in ipairs(Passives.ListByRarity(rar)) do
				orderIdx += 1
				local picked = autoTargets[p.Id] == true
				local isSyn = synPassiveId == p.Id
				local synTag = if isSyn then "  <font color='#FFD254'><b>[SINERGIA +8%]</b></font>" else ""
				local rowBtn, rface = UI.button(overlayScroll, {
					Name = "AutoPick_" .. p.Id,
					Color = if picked then "green" else "panelAlt",
					Size = UDim2.fromScale(0.98, 0),
					Aspect = 8.8,
					RowMax = 52,
					Corner = 0.20,
					Shadow = false,
					LayoutOrder = orderIdx,
					ZIndex = 14,
					Sound = false,
				})
				UI.text(rface, string.format("<font color='%s'><b>%s</b></font>%s", rarHex, p.Name, synTag), {
					Name = "Name", Size = UDim2.fromScale(0.74, 0.44), Position = UDim2.fromScale(0.03, 0.06), Role = "Small", AlignX = Enum.TextXAlignment.Left, Rich = true, ZIndex = 15,
				})
				UI.text(rface, p.Short or p.Description, {
					Name = "Desc", Size = UDim2.fromScale(0.74, 0.44), Position = UDim2.fromScale(0.03, 0.50), Role = "Small", Color = "inkSoft", AlignX = Enum.TextXAlignment.Left, Wrap = true, StrokeMult = 0.3, ZIndex = 15,
				})
				local badge = UI.chip(rface, if picked then "ALVO" else "MARCAR", if picked then "gold" else "slot", {
					Name = "Badge",
					Size = UDim2.fromScale(0.20, 0.60),
					Position = UDim2.fromScale(0.97, 0.5),
					AnchorPoint = Vector2.new(1, 0.5),
					ZIndex = 15,
				})
				autoPickRows[p.Id] = { Button = rowBtn, Badge = badge }
				rowBtn.Activated:Connect(function()
					if inRunLock then
		UI.setText(rollBtn, "EM RUN NA TORRE")
		UI.setDisabled(rollBtn, true, "grey")
		UI.setText(autoRollBtn, "TRANCADO")
		UI.setDisabled(autoRollBtn, true, "grey")
		UI.setDisabled(lockBtn, true, "grey")
		UI.setDisabled(awakeToggleBtn, true, "grey")
	elseif autoRolling then
						return
					end
					local nextOn = not (autoTargets[p.Id] == true)
					autoTargets[p.Id] = if nextOn then true else nil
					UI.play("click")
					UI.paint(rowBtn, if nextOn then "green" else "panelAlt")
					UI.paint(badge, if nextOn then "gold" else "slot")
					local bl = badge:FindFirstChild("Face") and badge.Face:FindFirstChild("Label")
					if bl and bl:IsA("TextLabel") then
						bl.Text = if nextOn then "ALVO" else "MARCAR"
					end
					syncAutoTargetHeaderAndButtons()
				end)
			end
		end
	end
	layout()
end

refreshRight = function()
	local tokens = (profile and profile.PassiveTokens) or 0
	tokenLabel.Text = if profile and profile.DevInfinite == true then "INF" else (UI.fmt(tokens) .. " Tokens")

	local m = profile and selectedUid and profile.Collection and profile.Collection[selectedUid]
	local def = m and Characters.Get(m.CharacterId)

	if not m or not def then
		portrait.Clear()
		charNameLbl.Text = "Nenhum personagem selecionado"
		charMetaLbl.Text = "Escolha um personagem na lista \u{e0} esquerda."
		lockBtn.Visible = false
		awakeBar.Visible = false
		UI.paint(passCard, "panelAlt")
		passRarityLbl.Text = "PASSIVA ROLETADA"
		passNameLbl.Text = "Nenhuma"
		passDescLbl.Text = "Selecione um personagem para roletar uma passiva."
		UI.setText(rollBtn, "SELECIONE UM PERSONAGEM")
		UI.setDisabled(rollBtn, true, "grey")
		layout()
		return
	end

	portrait.Set(selectedUid, m)
	local inRunLock, inRunFmt = Tower.IsMemberLockedInRun(profile, selectedUid)
	local awakened = m.Awakened == true
	local clsName = TypeChart.DisplayName[def.Type] or def.Type
	charNameLbl.Text = string.format("<b>%s</b>  <font color='#C9C4E8'>Nv. %d</font>%s%s",
		def.Name, m.Level or 1,
		if awakened then "  <font color='#F578FF'>[DESPERTO]</font>" else "",
		if inRunLock then ("  <font color='#FF9A40'>[EM RUN " .. tostring(inRunFmt or "1x1") .. "]</font>") else "")
	charMetaLbl.Text = if inRunLock
		then "Trancado em run do Infinito. Encerre a run na Torre para alterar."
		else string.format("%s  \u{b7}  %s", clsName, Characters.AnimeDisplay(Characters.AnimeOf(def.Id)))

	local rolledDef = if typeof(m.PassiveId) == "string" then Passives.Get(m.PassiveId) else nil
	local locked = m.PassiveLocked == true
	lockBtn.Visible = rolledDef ~= nil
	if rolledDef then
		UI.setText(lockBtn, if locked then "TRAVADA" else "TRAVAR")
		UI.setDisabled(lockBtn, false, if locked then "gold" else "grey")
	end

	if rolledDef then
		local pCol = RARITY_PANEL[rolledDef.Rarity] or "panelAlt"
		local hasSyn = Characters.HasThematicSynergy(m)
		local synBadge = if hasSyn then "  <font color='#FFD254'><b>[SINERGIA TEM\u{c1}TICA +8%]</b></font>" else ""
		UI.paint(passCard, pCol)
		UI.setIcon(passIcon, if rolledDef.Rarity == "Lendario" then "star" else "sparkle")
		passRarityLbl.Text = string.format("<font color='%s'><b>PASSIVA %s</b></font>%s%s",
			rolledDef.Hex or "#FFFFFF", string.upper(rolledDef.RarityLabel or rolledDef.Rarity),
			synBadge,
			if locked then "  <font color='#FFD254'>[CADEADO]</font>" else "")
		passNameLbl.Text = rolledDef.Name
		local synDesc = if hasSyn then "\nSinergia Tem\u{e1}tica ativa: +8% em HP, Ataque, Defesa e Velocidade!" else ""
		passDescLbl.Text = (rolledDef.Description or "") .. synDesc
	else
		UI.paint(passCard, "panelAlt")
		UI.setIcon(passIcon, "sparkle")
		passRarityLbl.Text = "<font color='#A8BEDF'>PASSIVA ROLETADA</font>"
		passNameLbl.Text = "Sem Passiva"
		passDescLbl.Text = "Este personagem nasceu sem passiva. Gaste 1 Token de Passiva para sortear entre Comum, Raro, \u{c9}pico e Lend\u{e1}rio!"
	end

	-- Se for Desperto, mostra qual slot esta ativo e permite alternar Secreta <-> Roletada
	local secDef = if awakened then Characters.SecretPassiveOf(def.Id) else nil
	awakeBar.Visible = secDef ~= nil
	if secDef then
		local activeId, activeSrc = Characters.MemberPassiveId(m)
		local activeDef = if activeId then Passives.Get(activeId) else secDef
		local isUsingSecret = activeSrc == "Secret"
		awakeLbl.Text = string.format("Ativa em batalha: <font color='%s'><b>%s</b></font> (%s)",
			if isUsingSecret then "#F578FF" else (activeDef and activeDef.Hex or "#FFD254"),
			activeDef and activeDef.Name or secDef.Name,
			if isUsingSecret then "Secreta" else "Roletada"
		)
		if rolledDef then
			UI.setText(awakeToggleBtn, if isUsingSecret then "USAR ROLETADA" else "USAR SECRETA")
			UI.setDisabled(awakeToggleBtn, false, if isUsingSecret then "teal" else "purple")
		else
			UI.setText(awakeToggleBtn, "SECRETA ATIVA")
			UI.setDisabled(awakeToggleBtn, true, "grey")
		end
	end

	local canAfford = (profile and profile.DevInfinite == true) or tokens >= (Passives.TokenCost or 1)
	local targetCount = countAutoTargets()
	local autoIdleLbl = if targetCount > 0 then ("AUTO-ROLL (" .. targetCount .. ")") else "AUTO-ROLL"

	if inRunLock then
		UI.setText(rollBtn, "EM RUN NA TORRE")
		UI.setDisabled(rollBtn, true, "grey")
		UI.setText(autoRollBtn, "TRANCADO")
		UI.setDisabled(autoRollBtn, true, "grey")
		UI.setDisabled(lockBtn, true, "grey")
		UI.setDisabled(awakeToggleBtn, true, "grey")
	elseif autoRolling then
		UI.setText(rollBtn, "EM AUTO-ROLL...")
		UI.setDisabled(rollBtn, true, "grey")
		UI.setText(autoRollBtn, if autoRollCancel then "PARANDO..." else "PARAR")
		UI.setDisabled(autoRollBtn, autoRollCancel, "red")
	elseif locked then
		UI.setText(rollBtn, "PASSIVA TRAVADA")
		UI.setDisabled(rollBtn, true, "grey")
		UI.setText(autoRollBtn, autoIdleLbl)
		UI.setDisabled(autoRollBtn, false, "purple")
	elseif not canAfford then
		UI.setText(rollBtn, "SEM TOKENS")
		UI.setDisabled(rollBtn, true, "grey")
		UI.setText(autoRollBtn, autoIdleLbl)
		UI.setDisabled(autoRollBtn, false, "purple")
	else
		UI.setText(rollBtn, "ROLETAR (1 TOKEN)")
		UI.setDisabled(rollBtn, false, "teal")
		UI.setText(autoRollBtn, autoIdleLbl)
		UI.setDisabled(autoRollBtn, false, "purple")
	end

	renderOverlay()
	layout()
end

local function clearListCards()
	for _, c in ipairs(listCards) do
		c.Clear()
	end
	table.clear(listCards)
	UI.clear(charScroll)
end

refresh = function()
	if not profile then
		return
	end
	clearListCards()
	local chars = collectCharacters()
	if not selectedUid or not profile.Collection[selectedUid] then
		selectedUid = if chars[1] then chars[1].Uid else nil
	end

	for i, item in ipairs(chars) do
		local isSel = item.Uid == selectedUid
		local m = item.Member
		local activeDef, activeSrc = Characters.MemberPassive(m)
		local rowBtn, rface = UI.button(charScroll, {
			Name = "Char_" .. item.Uid,
			Color = if isSel then "blue" else "panelAlt",
			Size = UDim2.fromScale(0.98, 0),
			Aspect = 4.4,
			RowMax = 64,
			Corner = 0.20,
			Shadow = false,
			LayoutOrder = i,
			OnClick = function()
				if busy then
					return
				end
				selectedUid = item.Uid
				statusMsg.Text = ""
				activeOverlay = nil
				refresh()
			end,
		})
		rowBtn.ZIndex = 3
		local tc = TeamCards.new(rface, {
			Name = "Port",
			CompactPortrait = true,
			Size = UDim2.fromScale(0.20, 0.84),
			Position = UDim2.fromScale(0.02, 0.08),
			ZIndex = 4,
		})
		tc.Root.Active = false
		tc.Root.Selectable = false
		tc.Set(item.Uid, m)
		table.insert(listCards, tc)

		local teamTag = if item.InTeam then "  <font color='#73F5FF'>[TIME]</font>" else ""
		local lockTag = if m.PassiveLocked == true then "  <font color='#FFD254'>[TRAVA]</font>" else ""
		UI.text(rface, string.format("<b>%s</b> <font color='#C9C4E8'>Nv.%d</font>%s%s", item.Def.Name, m.Level or 1, teamTag, lockTag), {
			Name = "Name", Size = UDim2.fromScale(0.74, 0.44), Position = UDim2.fromScale(0.24, 0.08), Role = "Small", AlignX = Enum.TextXAlignment.Left, Rich = true, ZIndex = 4,
		})
		local pSub: string
		if activeDef then
			local srcTag = if activeSrc == "Secret" then "Secreta" else (activeDef.RarityLabel or activeDef.Rarity)
			pSub = string.format("<font color='%s'>%s (%s)</font>", activeDef.Hex or "#A8BEDF", activeDef.Name, srcTag)
		else
			pSub = "<font color='#8D96B2'>Sem Passiva</font>"
		end
		UI.text(rface, pSub, {
			Name = "Passive", Size = UDim2.fromScale(0.74, 0.38), Position = UDim2.fromScale(0.24, 0.54), Role = "Small", AlignX = Enum.TextXAlignment.Left, Rich = true, StrokeMult = 0.3, ZIndex = 4,
		})
	end

	refreshRight()
end

local function isFastRollOn(): boolean
	return Benefits.Has(profile, "InvocacaoRapida") and CS.Current.FastPassiveRoll ~= false
end

-- Animacao de giro passiva por passiva (respeita GamePass InvocacaoRapida + Configuracoes -> GamePasses -> Roletar Rapido)
local function playSpinPreview(speedMult: number?)
	local pool = Passives.RollableList()
	if #pool == 0 then
		return
	end
	local spd = math.max(0.25, tonumber(speedMult) or 1.0)
	local fast = isFastRollOn()
	UI.play("summon_charge")
	local steps = if fast then 2 else 6
	for step = 1, steps do
		local pick = pool[math.random(1, #pool)]
		passRarityLbl.Text = string.format("<font color='%s'><b>SORTEANDO...</b></font>", pick.Hex or "#FFFFFF")
		passNameLbl.Text = pick.Name
		passDescLbl.Text = pick.Short or ""
		UI.paint(passCard, RARITY_PANEL[pick.Rarity] or "panelAlt")
		local waitSec = if fast then (0.022 / spd) else ((0.045 + step * 0.008) / spd)
		task.wait(waitSec)
	end
end

local function applyRolledCardVisual(res)
	if typeof(res) ~= "table" then
		return
	end
	local pCol = RARITY_PANEL[res.Rarity] or "panelAlt"
	UI.paint(passCard, pCol)
	UI.setIcon(passIcon, if res.Rarity == "Lendario" then "star" else "sparkle")
	passRarityLbl.Text = string.format("<font color='%s'><b>PASSIVA %s</b></font>",
		res.RarityHex or "#FFFFFF", string.upper(res.RarityLabel or res.Rarity or ""))
	passNameLbl.Text = res.PassiveName or ""
	passDescLbl.Text = res.PassiveDesc or res.PassiveShort or ""
	if res.TokensLeft ~= nil and profile and profile.DevInfinite ~= true then
		profile.PassiveTokens = res.TokensLeft
		tokenLabel.Text = UI.fmt(res.TokensLeft) .. " Tokens"
	end
end

overlayClearBtn.Activated:Connect(function()
	if inRunLock then
		UI.setText(rollBtn, "EM RUN NA TORRE")
		UI.setDisabled(rollBtn, true, "grey")
		UI.setText(autoRollBtn, "TRANCADO")
		UI.setDisabled(autoRollBtn, true, "grey")
		UI.setDisabled(lockBtn, true, "grey")
		UI.setDisabled(awakeToggleBtn, true, "grey")
	elseif autoRolling then
		return
	end
	table.clear(autoTargets)
	UI.play("click")
	for _, entry in pairs(autoPickRows) do
		UI.paint(entry.Button, "panelAlt")
		UI.paint(entry.Badge, "slot")
		local bl = entry.Badge:FindFirstChild("Face") and entry.Badge.Face:FindFirstChild("Label")
		if bl and bl:IsA("TextLabel") then
			bl.Text = "MARCAR"
		end
	end
	syncAutoTargetHeaderAndButtons()
end)

startAutoRoll = function()
	if autoRolling or busy or not selectedUid then
		return
	end
	local m = profile and profile.Collection and profile.Collection[selectedUid]
	if not m then
		return
	end
	if m.PassiveLocked == true then
		statusMsg.TextColor3 = T.Palette.hpLow
		statusMsg.Text = "Destrave o cadeado antes de iniciar o Auto-Roll."
		UI.play("error")
		return
	end
	if countAutoTargets() == 0 then
		statusMsg.TextColor3 = T.Palette.gold
		statusMsg.Text = "Marque pelo menos 1 passiva alvo para iniciar o Auto-Roll!"
		UI.play("error")
		return
	end
	local tokens = (profile and profile.PassiveTokens) or 0
	if profile.DevInfinite ~= true and tokens < (Passives.TokenCost or 1) then
		statusMsg.TextColor3 = T.Palette.hpLow
		statusMsg.Text = "Sem Tokens de Passiva para iniciar o Auto-Roll."
		UI.play("error")
		return
	end
	if typeof(m.PassiveId) == "string" and autoTargets[m.PassiveId] == true then
		local curDef = Passives.Get(m.PassiveId)
		activeOverlay = nil
		renderOverlay()
		statusMsg.TextColor3 = T.Palette.gold
		statusMsg.Text = "Este personagem j\u{e1} possui o alvo: " .. (curDef and curDef.Name or m.PassiveId) .. "!"
		UI.play("click")
		return
	end

	activeOverlay = nil
	renderOverlay()
	busy = true
	autoRolling = true
	autoRollCancel = false
	refreshRight()

	local targetUid = selectedUid
	local rollsDone = 0
	local speedMult = math.max(0.25, tonumber(Passives.AutoRollSpeedMult) or 1.0)
	local stopReason = "Parado pelo jogador."
	local hitTarget = false

	while autoRolling and not autoRollCancel and win.IsOpen() and selectedUid == targetUid do
		local curTok = (profile and profile.PassiveTokens) or 0
		if profile and profile.DevInfinite ~= true and curTok < (Passives.TokenCost or 1) then
			stopReason = string.format("Tokens esgotados ap\u{f3}s %d giro%s.", rollsDone, if rollsDone == 1 then "" else "s")
			break
		end

		rollsDone += 1
		statusMsg.TextColor3 = T.Palette.gold
		statusMsg.Text = string.format("AUTO-ROLL · Giro #%d · buscando passiva alvo...", rollsDone)

		local resultOk, resultPayload
		local done = false
		task.spawn(function()
			resultOk, resultPayload = Remotes.RollPassive:InvokeServer(targetUid)
			done = true
		end)

		playSpinPreview(speedMult)
		while not done do
			task.wait(0.03)
		end

		if not resultOk or typeof(resultPayload) ~= "table" then
			stopReason = tostring(resultPayload or "Auto-Roll interrompido.")
			UI.play("error")
			break
		end

		applyRolledCardVisual(resultPayload)
		if resultPayload.Rarity == "Lendario" then
			UI.play("summon_legendary")
		elseif resultPayload.Rarity == "Epico" then
			UI.play("summon_epic")
		else
			UI.play("summon_reveal")
		end

		-- Para EXCLUSIVAMENTE se caiu em uma das passivas marcadas pelo usuario
		if autoTargets[resultPayload.PassiveId] == true then
			hitTarget = true
			stopReason = string.format("Alvo obtido: %s (%s) em %d giro%s!",
				resultPayload.PassiveName or resultPayload.PassiveId,
				resultPayload.RarityLabel or resultPayload.Rarity or "",
				rollsDone,
				if rollsDone == 1 then "" else "s"
			)
			break
		end

		if profile and profile.DevInfinite ~= true and (resultPayload.TokensLeft or 0) < (Passives.TokenCost or 1) then
			stopReason = string.format("Tokens esgotados ap\u{f3}s %d giro%s.", rollsDone, if rollsDone == 1 then "" else "s")
			break
		end

		-- Pausa breve para o jogador ler a passiva sorteada antes do proximo giro (controlada por speedMult e Roletar Rapido)
		task.wait(if isFastRollOn() then (0.06 / speedMult) else (0.24 / speedMult))
	end

	autoRolling = false
	autoRollCancel = false
	local okP, fresh = pcall(function()
		return Remotes.GetProfile:InvokeServer()
	end)
	if okP and typeof(fresh) == "table" then
		profile = fresh
	end
	busy = false
	statusMsg.TextColor3 = if hitTarget then T.Palette.hpHigh else T.Palette.gold
	statusMsg.Text = stopReason
	refresh()
end

overlayStartAutoBtn.Activated:Connect(function()
	task.spawn(startAutoRoll)
end)

autoRollBtn.Activated:Connect(function()
	if inRunLock then
		UI.setText(rollBtn, "EM RUN NA TORRE")
		UI.setDisabled(rollBtn, true, "grey")
		UI.setText(autoRollBtn, "TRANCADO")
		UI.setDisabled(autoRollBtn, true, "grey")
		UI.setDisabled(lockBtn, true, "grey")
		UI.setDisabled(awakeToggleBtn, true, "grey")
	elseif autoRolling then
		autoRollCancel = true
		UI.setText(autoRollBtn, "PARANDO...")
		UI.setDisabled(autoRollBtn, true, "red")
		UI.play("click")
		return
	end
	if busy or not selectedUid then
		return
	end
	UI.play("click")
	activeOverlay = if activeOverlay == "AutoTargets" then nil else "AutoTargets"
	renderOverlay()
end)

rollBtn.Activated:Connect(function()
	if busy or not selectedUid then
		return
	end
	local m = profile and profile.Collection and profile.Collection[selectedUid]
	if not m then
		return
	end
	if m.PassiveLocked == true then
		statusMsg.TextColor3 = T.Palette.hpLow
		statusMsg.Text = "Destrave o cadeado antes de roletar."
		UI.play("error")
		return
	end
	local tokens = (profile and profile.PassiveTokens) or 0
	if profile.DevInfinite ~= true and tokens < (Passives.TokenCost or 1) then
		statusMsg.TextColor3 = T.Palette.hpLow
		statusMsg.Text = "Sem Tokens! Clique em + TOKENS ou ven\u{e7}a Raids/Torre/Miss\u{f5}es."
		UI.play("error")
		return
	end

	busy = true
	UI.setText(rollBtn, "ROLETANDO...")
	UI.setDisabled(rollBtn, true, "grey")

	local resultOk, resultPayload
	local done = false
	task.spawn(function()
		resultOk, resultPayload = Remotes.RollPassive:InvokeServer(selectedUid)
		done = true
	end)

	playSpinPreview()
	while not done do
		task.wait(0.03)
	end

	local okP, fresh = pcall(function()
		return Remotes.GetProfile:InvokeServer()
	end)
	if okP and typeof(fresh) == "table" then
		profile = fresh
	end
	busy = false

	if resultOk and typeof(resultPayload) == "table" then
		statusMsg.TextColor3 = if resultPayload.Rarity == "Lendario" then T.Palette.gold else T.Palette.hpHigh
		statusMsg.Text = resultPayload.Message or "Nova passiva obtida!"
		if resultPayload.Rarity == "Lendario" then
			UI.play("summon_legendary")
		elseif resultPayload.Rarity == "Epico" then
			UI.play("summon_epic")
		else
			UI.play("summon_reveal")
		end
	else
		statusMsg.TextColor3 = T.Palette.hpLow
		statusMsg.Text = tostring(resultPayload or "N\u{e3}o foi poss\u{ed}vel roletar.")
		UI.play("error")
	end
	refresh()
end)

lockBtn.Activated:Connect(function()
	if busy or not selectedUid then
		return
	end
	local m = profile and profile.Collection and profile.Collection[selectedUid]
	if not m or not m.PassiveId then
		return
	end
	busy = true
	local ok, res = Remotes.SetPassiveLock:InvokeServer(selectedUid, m.PassiveLocked ~= true)
	local okP, fresh = pcall(function()
		return Remotes.GetProfile:InvokeServer()
	end)
	if okP and typeof(fresh) == "table" then
		profile = fresh
	end
	busy = false
	statusMsg.TextColor3 = if ok then T.Palette.gold else T.Palette.hpLow
	statusMsg.Text = if typeof(res) == "table" then (res.Message or "") else tostring(res or "")
	UI.play(if ok then "click" else "error")
	refresh()
end)

awakeToggleBtn.Activated:Connect(function()
	if busy or not selectedUid then
		return
	end
	local m = profile and profile.Collection and profile.Collection[selectedUid]
	if not m or m.Awakened ~= true or not m.PassiveId then
		return
	end
	local _, curSrc = Characters.MemberPassiveId(m)
	local nextMode = if curSrc == "Secret" then "Rolled" else "Secret"
	busy = true
	local ok, res = Remotes.SetActivePassiveMode:InvokeServer(selectedUid, nextMode)
	local okP, fresh = pcall(function()
		return Remotes.GetProfile:InvokeServer()
	end)
	if okP and typeof(fresh) == "table" then
		profile = fresh
	end
	busy = false
	statusMsg.TextColor3 = if ok then T.Palette.gold else T.Palette.hpLow
	statusMsg.Text = if typeof(res) == "table" then (res.Message or "") else tostring(res or "")
	UI.play(if ok then "click" else "error")
	refresh()
end)

buyShortcutBtn.Activated:Connect(function()
	UI.play("click")
	activeOverlay = if activeOverlay == "Buy" then nil else "Buy"
	renderOverlay()
end)

catalogBtn.Activated:Connect(function()
	UI.play("click")
	activeOverlay = if activeOverlay == "Catalog" then nil else "Catalog"
	renderOverlay()
end)

overlayCloseBtn.Activated:Connect(function()
	activeOverlay = nil
	renderOverlay()
end)

win.CloseButton.Activated:Connect(function()
	autoRollCancel = true
	autoRolling = false
	activeOverlay = nil
	portrait.Clear()
	clearListCards()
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
	statusMsg.Text = ""
	activeOverlay = nil
	if not win.IsOpen() then
		win.Open()
	end
	task.defer(function()
		layout()
		refresh()
	end)
end

Remotes:WaitForChild("PassiveRerollOpen").OnClientEvent:Connect(openMachine)

UI.onOpen("PassiveReroll", function()
	if win.IsOpen() then
		win.Close()
	else
		openMachine()
	end
end)

UI.onBattle(function(on)
	if on and win.IsOpen() then
		autoRollCancel = true
		autoRolling = false
		activeOverlay = nil
		portrait.Clear()
		clearListCards()
		win.Close(true)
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

-- Animacao leve 60 FPS do cristal e aneis da Maquina de Passivas 3D quando o jogador esta proximo
local coreBaseCF: CFrame? = nil
local ringABaseCF: CFrame? = nil
local ringBBaseCF: CFrame? = nil
local animT = 0

RunService.RenderStepped:Connect(function(dt)
	local map = workspace:FindFirstChild("Map")
	local shrine = map and map:FindFirstChild("PassiveRerollShrine")
	local mach = shrine and shrine:FindFirstChild("PassiveMachine")
	local core = mach and mach:FindFirstChild("SpinningCore") :: BasePart?
	if not core then
		return
	end
	local lp = Players.LocalPlayer
	local hrp = lp and lp.Character and lp.Character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if hrp and (hrp.Position - core.Position).Magnitude > 110 then
		return
	end
	if not coreBaseCF then
		coreBaseCF = core.CFrame
	end
	local ringA = mach:FindFirstChild("CoreFrameA") :: BasePart?
	local ringB = mach:FindFirstChild("CoreFrameB") :: BasePart?
	if ringA and not ringABaseCF then
		ringABaseCF = ringA.CFrame
	end
	if ringB and not ringBBaseCF then
		ringBBaseCF = ringB.CFrame
	end
	animT += math.min(dt, 0.05)
	local bob = math.sin(animT * 2.2) * 0.45
	local basePos = (coreBaseCF :: CFrame).Position + Vector3.new(0, bob, 0)
	core.CFrame = CFrame.new(basePos) * CFrame.Angles(animT * 0.9, animT * 1.4, math.rad(45))
	if ringA then
		ringA.CFrame = CFrame.new(basePos) * CFrame.Angles(math.rad(28), animT * 1.8, math.rad(18))
	end
	if ringB then
		ringB.CFrame = CFrame.new(basePos) * CFrame.Angles(math.rad(-32), -animT * 1.35, math.rad(-20))
	end
end)
