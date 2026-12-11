--[[
	UI: kit de interface do jogo (cliente). Visual definido em ReplicatedStorage/UITheme (gerado de C:\Blender\UI\tema.json).

	Regras que o kit garante:
	- Tamanho e posicao sempre em ESCALA; UIAspectRatioConstraint onde a forma importa. So o contorno (UIStroke)
	  e a sombra usam pixel, recalculados pela altura da tela.
	- Botao com area de toque minima de 44 px (UISizeConstraint).
	- Profundidade: sombra embaixo, face com degrade (claro em cima), contorno escuro grosso igual na tela toda.
	- Texto Fredoka One com contorno; tamanho por papel (Title, Heading, Body, Small) proporcional a altura da tela.
	- Animacao: botao afunda ao tocar e volta com quique; janelas crescem e deslizam; numeros sobem contando; brilho nos raros.
	- Sons por nome (UI.play): click, open, close, purchase, reward, coin, error. Ids verificados no Studio (IsLoaded e TimeLength).
	- Teste de tamanho de tela: atributo DeviceEmu ("667x375") no PlayerGui redimensiona todas as telas como se fossem esse aparelho.
]]

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local SoundService = game:GetService("SoundService")
local UserInputService = game:GetService("UserInputService")
local ContentProvider = game:GetService("ContentProvider")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local T = require(ReplicatedStorage:WaitForChild("UITheme"))

local UI = {}
UI.Theme = T
UI.P = T.Palette

-- Icones (desenhados para o jogo; arquivos em C:\Blender\UI\icones)
-- tower_token usa a arte dedicada aprovada pela conta dona do Universo (132438269579323).
UI.TowerTokenCustomId = 132438269579323
UI.Icons = {
	coin = 118743113406257, gem = 83435521270134, ore = 115504640219833, tower_token = 132438269579323, team = 100176500204648,
	bag = 107691528595488, house = 129625179805204, shop = 82571282997846, gift = 135394029545926,
	portal = 124302809506337, tower = 99196332730743, sword = 116765767066122, swap = 118546365097162,
	run = 138859658767837, flag = 114050251606888, chest = 140132787874352, clock = 77329952900195,
	trophy = 100747540702207, scroll = 94268206956988, ticket = 84773317662173, potion = 77045254388514,
	seal = 81304980847817, book = 109857484040738, pickaxe = 96250656030165, heal = 73529231091642,
	close = 98854359589958, tick = 110236645052598, star = 99213987791020, lock = 75275569622835,
	heart = 106988462112017, plus = 101956040454774, minus = 71760513326498, arrow = 75508355730640,
	seal_basic = 100621042868382, seal_superior = 132984291965815,
	doce_comum = 135488822674293, doce_raro = 132697637242766, doce_epico = 140556027915418, gear = 80957102713866,
	ore_hp = 98190850262557, ore_def = 81379071551950, ore_vel = 131534143692832, ore_atq = 94276779585364,
	music = 95544281526372, speaker = 136399284995956, sparkle = 84255360310628,
	summon_sunburst = 139837721546408, banner_todos = 80124787437807, banner_recrutas = 101527404037740, banner_onepiece = 88088550646321, banner_naruto = 90282977605958, banner_bleach = 77274797232236, banner_jujutsu = 140680943806077, banner_dragonball = 127052899928956,
	-- classes (selos redondos: Blender/UI/icones/classe_*.png)
	classe_espadachim = 107664037444284, classe_lutador = 116069555686683,
	classe_mago = 139698755747879, classe_atirador = 123518987490984,
	-- insignias dos ginasios de anime (Blender/UI/icones/insignia_*.png)
	insignia_naruto = 78965692677391, insignia_onepiece = 112911216601734, insignia_bleach = 102949134179674, insignia_jujutsu = 82094936324685, insignia_dragonball = 96132453111119,
	-- tipos antigos (mantidos por compatibilidade visual)
	tipo_fogo = 75267357253313, tipo_agua = 80328198116962, tipo_natureza = 114992050529106,
	tipo_raio = 72227189979725, tipo_luz = 109203429684282, tipo_trevas = 109541332454865,
}
UI.TypeIcon = {
	Espadachim = "classe_espadachim",
	Lutador = "classe_lutador",
	Mago = "classe_mago",
	Atirador = "classe_atirador",
	Fogo = "tipo_fogo", Agua = "tipo_agua", Natureza = "tipo_natureza", Raio = "tipo_raio", Luz = "tipo_luz", Trevas = "tipo_trevas",
}

-- Sons (Creator Store, gratis; medidos no Studio)
UI.Sounds = {
	click = { Id = 127036696152728, Volume = 0.5 }, -- 0,11 s
	open = { Id = 78897892629188, Volume = 0.45 }, -- 0,20 s
	close = { Id = 78897892629188, Volume = 0.35, Pitch = 0.8 },
	purchase = { Id = 10066947742, Volume = 0.55 }, -- 0,87 s (Roblox)
	reward = { Id = 96102213526905, Volume = 0.55 }, -- 1,41 s
	coin = { Id = 607665037, Volume = 0.4 }, -- 0,52 s
	error = { Id = 87519554692663, Volume = 0.45 }, -- 0,31 s
	-- invocacao (gacha): carga rapida + brilho + revelacao estimulante por raridade
	summon_charge = { Id = 12222200, Volume = 0.5, Pitch = 0.72 }, -- 0,20 s (Roblox swoosh)
	summon_shimmer = { Id = 9116394545, Volume = 0.55, Pitch = 1.15 }, -- 1,43 s (ProSoundEffects Magic Glow Chime)
	summon_reveal = { Id = 9126073001, Volume = 0.68, Pitch = 1.05 }, -- 1,16 s (ProSoundEffects Synth Sparkle Bell)
	summon_epic = { Id = 1844692556, Volume = 0.66, Pitch = 1.0 }, -- 2,17 s (APMOfficial Game Show fanfare)
	summon_legendary = { Id = 1845411858, Volume = 0.72, Pitch = 1.0 }, -- 4,81 s (APMOfficial Top Prize fanfare)
	-- doces de XP: o mesmo brilho, cada vez mais grave e mais alto
	candy_comum = { Id = 96102213526905, Volume = 0.4, Pitch = 1.35 },
	candy_raro = { Id = 96102213526905, Volume = 0.6, Pitch = 1.1 },
	candy_epico = { Id = 96102213526905, Volume = 0.8, Pitch = 0.85 },
}

local player = Players.LocalPlayer
local clickers = setmetatable({}, { __mode = "k" }) -- botao -> OnClick (gancho de teste do Studio)
local tokenIconRefs = setmetatable({}, { __mode = "k" }) -- ImageLabels usando tower_token

-- Tenta ativar automaticamente o icone customizado da Moeda da Torre se liberado no Universo
task.spawn(function()
	local probe = Instance.new("ImageLabel")
	probe.Image = "rbxassetid://" .. tostring(UI.TowerTokenCustomId)
	local status = nil
	pcall(function()
		ContentProvider:PreloadAsync({ probe }, function(_, s)
			status = s
		end)
	end)
	probe:Destroy()
	if status == Enum.AssetFetchStatus.Success then
		UI.Icons.tower_token = UI.TowerTokenCustomId
		local url = "rbxassetid://" .. tostring(UI.TowerTokenCustomId)
		for img in pairs(tokenIconRefs) do
			if img and img.Parent then
				img.Image = url
			end
		end
	end
end)

--------------------------------------------------------------------
-- Utilidades
--------------------------------------------------------------------
function UI.fmt(n: number): string
	local s = tostring(math.floor(n or 0))
	local neg = s:sub(1, 1) == "-"
	if neg then
		s = s:sub(2)
	end
	s = (s:reverse():gsub("(%d%d%d)", "%1."):reverse():gsub("^%.", ""))
	return (if neg then "-" else "") .. s
end

local function colorOf(c)
	if typeof(c) == "string" then
		c = T.Palette[c] or T.Types[c] or T.Rarity[c] or T.Palette.panel
	end
	return c
end

local function singleColorOf(c): Color3
	c = colorOf(c)
	if typeof(c) == "table" then
		return c[1]
	end
	return c
end

-- Degrade (topo, base) a partir de uma cor ou par de cores
local function pair(c)
	c = colorOf(c)
	if typeof(c) == "table" then
		return c[1], c[2]
	end
	local h, s, v = c:ToHSV()
	return Color3.fromHSV(h, math.max(0, s - 0.12), math.min(1, v + 0.18)), c
end
UI.pair = pair

-- Sombra: mais escura e puxada para o azul-abissal profundo
local function shadeOf(c)
	local _, bottom = pair(c)
	local h, s, v = bottom:ToHSV()
	h = (h + (if h < 0.6 then 0.04 else -0.04)) % 1
	return Color3.fromHSV(h, math.min(1, s + 0.12), math.max(0.06, v * 0.48))
end

--------------------------------------------------------------------
-- Motor de Fundos Animados de Icones (unico RenderStepped a 60 FPS)
--------------------------------------------------------------------
local animatedBgs = {} -- [container] = { Rays = ImageLabel?, WaveGrad = UIGradient?, Pulse = Frame?, Speed = number, Phase = number }
local animBgClock = 0
local animBgStarted = false

local function isHierarchyVisible(obj: Instance?): boolean
	local cur = obj
	while cur do
		if cur:IsA("GuiObject") and not cur.Visible then
			return false
		elseif cur:IsA("ScreenGui") then
			return cur.Enabled
		end
		cur = cur.Parent
	end
	return false
end

local function ensureAnimBgLoop()
	if animBgStarted then
		return
	end
	animBgStarted = true
	RunService.RenderStepped:Connect(function(dt)
		animBgClock += math.min(dt, 0.05)
		local pg = player and player:FindFirstChildOfClass("PlayerGui")
		local fxEnabled = (not pg) or (pg:GetAttribute("MapFx") ~= false)
		for holder, entry in pairs(animatedBgs) do
			if not holder.Parent then
				animatedBgs[holder] = nil
			elseif fxEnabled and isHierarchyVisible(holder) then
				local t = animBgClock + entry.Phase
				if entry.Rays and entry.Rays.Parent then
					entry.Rays.Rotation = (t * entry.Speed) % 360
				end
				if entry.WaveGrad and entry.WaveGrad.Parent then
					-- onda diagonal suave passando periodicamente sobre o icone
					local cycle = (t * 0.55) % 2.4
					local u = if cycle < 1.1 then (cycle / 1.1) * 2.2 - 1.1 else 1.2
					entry.WaveGrad.Offset = Vector2.new(u, 0)
				end
				if entry.Pulse and entry.Pulse.Parent then
					entry.Pulse.BackgroundTransparency = 0.78 + 0.14 * (0.5 + 0.5 * math.sin(t * 2.6))
				end
			end
		end
	end)
end

-- Anexa um fundo animado tematico (raios giratorios + onda de brilho + brilho glossy de orbe/botao)
function UI.attachAnimatedBg(face: GuiObject, opts)
	opts = opts or {}
	local existing = face:FindFirstChild("_AnimBg")
	if existing then
		existing:Destroy()
	end
	local cornerR = opts.Corner or T.Corner.Button
	local bg = Instance.new("Frame")
	bg.Name = "_AnimBg"
	bg.Size = UDim2.fromScale(1, 1)
	bg.Position = UDim2.fromScale(0, 0)
	bg.BackgroundTransparency = 1
	bg.BorderSizePixel = 0
	bg.ClipsDescendants = true
	bg.ZIndex = face.ZIndex
	local bc = Instance.new("UICorner")
	bc.CornerRadius = UDim.new(cornerR, 0)
	bc.Parent = bg

	-- Camada 1: Raios celestiais girando suavemente atras do icone
	local rays = Instance.new("ImageLabel")
	rays.Name = "Rays"
	rays.BackgroundTransparency = 1
	rays.BorderSizePixel = 0
	rays.AnchorPoint = Vector2.new(0.5, 0.5)
	rays.Position = UDim2.fromScale(0.5, 0.5)
	rays.Size = UDim2.fromScale(1.9, 1.9)
	rays.Image = "rbxassetid://" .. tostring(UI.Icons.summon_sunburst)
	rays.ImageColor3 = opts.RayColor or Color3.fromRGB(255, 248, 224)
	rays.ImageTransparency = opts.RayTransparency or 0.72
	rays.ScaleType = Enum.ScaleType.Stretch
	rays.ZIndex = face.ZIndex
	rays.Parent = bg

	-- Camada 2: Brilho interno pulsante
	local pulse = Instance.new("Frame")
	pulse.Name = "Pulse"
	pulse.Size = UDim2.fromScale(1, 1)
	pulse.BackgroundColor3 = opts.PulseColor or Color3.fromRGB(255, 244, 210)
	pulse.BackgroundTransparency = 0.84
	pulse.BorderSizePixel = 0
	pulse.ZIndex = face.ZIndex
	local pc = Instance.new("UICorner")
	pc.CornerRadius = UDim.new(cornerR, 0)
	pc.Parent = pulse
	local pg = Instance.new("UIGradient")
	pg.Rotation = 90
	pg.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.25),
		NumberSequenceKeypoint.new(0.55, 0.75),
		NumberSequenceKeypoint.new(1, 1),
	})
	pg.Parent = pulse
	pulse.Parent = bg

	-- Camada 3: Faixa de reflexo diagonal animada
	local wave = Instance.new("Frame")
	wave.Name = "Wave"
	wave.Size = UDim2.fromScale(1, 1)
	wave.BackgroundColor3 = Color3.new(1, 1, 1)
	wave.BackgroundTransparency = 0
	wave.BorderSizePixel = 0
	wave.ZIndex = face.ZIndex
	local wc = Instance.new("UICorner")
	wc.CornerRadius = UDim.new(cornerR, 0)
	wc.Parent = wave
	local wg = Instance.new("UIGradient")
	wg.Rotation = 34
	wg.Offset = Vector2.new(-1.1, 0)
	wg.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 1),
		NumberSequenceKeypoint.new(0.38, 1),
		NumberSequenceKeypoint.new(0.5, opts.WaveTransparency or 0.62),
		NumberSequenceKeypoint.new(0.62, 1),
		NumberSequenceKeypoint.new(1, 1),
	})
	wg.Parent = wave
	wave.Parent = bg

	-- Camada 4: Brilho especular glossy no topo (estilo orbe/botao anime)
	if opts.Gloss ~= false then
		local gloss = Instance.new("Frame")
		gloss.Name = "TopGloss"
		if opts.Circular then
			gloss.Size = UDim2.fromScale(0.46, 0.24)
			gloss.Position = UDim2.fromScale(0.32, 0.19)
			gloss.AnchorPoint = Vector2.new(0.5, 0.5)
			gloss.Rotation = -28
			gloss.BackgroundTransparency = 0.28
		else
			gloss.Size = UDim2.fromScale(0.84, 0.30)
			gloss.Position = UDim2.fromScale(0.5, 0.06)
			gloss.AnchorPoint = Vector2.new(0.5, 0)
			gloss.BackgroundTransparency = 0.58
		end
		gloss.BackgroundColor3 = Color3.new(1, 1, 1)
		gloss.BorderSizePixel = 0
		gloss.ZIndex = face.ZIndex
		local gc = Instance.new("UICorner")
		gc.CornerRadius = UDim.new(0.5, 0)
		gc.Parent = gloss
		local gg = Instance.new("UIGradient")
		gg.Rotation = 90
		gg.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0),
			NumberSequenceKeypoint.new(1, 0.85),
		})
		gg.Parent = gloss
		gloss.Parent = bg

		if opts.Circular then
			local dot = Instance.new("Frame")
			dot.Name = "SpecDot"
			dot.Size = UDim2.fromScale(0.14, 0.14)
			dot.Position = UDim2.fromScale(0.18, 0.34)
			dot.AnchorPoint = Vector2.new(0.5, 0.5)
			dot.BackgroundColor3 = Color3.new(1, 1, 1)
			dot.BackgroundTransparency = 0.32
			dot.BorderSizePixel = 0
			dot.ZIndex = face.ZIndex
			local dc = Instance.new("UICorner")
			dc.CornerRadius = UDim.new(0.5, 0)
			dc.Parent = dot
			dot.Parent = bg
		end
	end

	bg.Parent = face
	face.ChildAdded:Connect(function(ch)
		if ch:IsA("UIGridStyleLayout") and bg.Parent then
			bg:Destroy()
		end
	end)

	animatedBgs[bg] = {
		Rays = rays,
		WaveGrad = wg,
		Pulse = pulse,
		Speed = opts.Speed or 28,
		Phase = (opts.Phase ~= nil and opts.Phase) or (math.random() * 6.28),
	}
	ensureAnimBgLoop()
	return bg
end

-- Textura diagonal de luz (3 bandas a 38 graus, padrao patterns.py da skill roblox-ui)
local function addSheenLayer(face: GuiObject, cornerRadius: number, alpha: number?)
	local a = alpha or 0.13
	local t1 = math.clamp(1 - a, 0, 1)
	local t2 = math.clamp(1 - a * 0.72, 0, 1)
	local t3 = math.clamp(1 - a * 0.55, 0, 1)
	local sheen = Instance.new("Frame")
	sheen.Name = "_Sheen"
	sheen.Size = UDim2.fromScale(1, 1)
	sheen.BackgroundColor3 = Color3.new(1, 1, 1)
	sheen.BackgroundTransparency = 0
	sheen.BorderSizePixel = 0
	sheen.ZIndex = face.ZIndex
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(cornerRadius, 0)
	c.Parent = sheen
	local g = Instance.new("UIGradient")
	g.Rotation = 38
	g.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0.00, 1),
		NumberSequenceKeypoint.new(0.13, 1),
		NumberSequenceKeypoint.new(0.17, t1),
		NumberSequenceKeypoint.new(0.28, t1),
		NumberSequenceKeypoint.new(0.32, 1),
		NumberSequenceKeypoint.new(0.38, 1),
		NumberSequenceKeypoint.new(0.41, t2),
		NumberSequenceKeypoint.new(0.46, t2),
		NumberSequenceKeypoint.new(0.49, 1),
		NumberSequenceKeypoint.new(0.64, 1),
		NumberSequenceKeypoint.new(0.68, t3),
		NumberSequenceKeypoint.new(0.82, t3),
		NumberSequenceKeypoint.new(0.86, 1),
		NumberSequenceKeypoint.new(1.00, 1),
	})
	g.Parent = sheen
	sheen.Parent = face
	-- Se um layout automatico (UIListLayout/UIGridLayout) for adicionado direto na face, remove o sheen para nao ocupar slot
	face.ChildAdded:Connect(function(ch)
		if ch:IsA("UIGridStyleLayout") and sheen.Parent then
			sheen:Destroy()
		end
	end)
	return sheen
end
UI.sheen = addSheenLayer

local function gradient(top, bottom)
	local g = Instance.new("UIGradient")
	g.Color = ColorSequence.new(top, bottom)
	g.Rotation = 90
	return g
end

local function corner(obj, r)
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(r or T.Corner.Panel, 0)
	c.Parent = obj
	return c
end
UI.corner = corner

--------------------------------------------------------------------
-- Metricas por tela (canvas): contorno e texto acompanham a altura
--------------------------------------------------------------------
local canvases = {} -- [canvas] = { Strokes = {}, Texts = {}, Shadows = {} }

local function canvasOf(obj)
	local o = obj
	while o do
		if canvases[o] then
			return o
		end
		o = o.Parent
	end
	return nil
end

function UI.height(obj): number
	local c = obj and canvasOf(obj)
	local h = c and c.AbsoluteSize.Y or 0
	if h <= 1 then
		local cam = workspace.CurrentCamera
		h = cam and cam.ViewportSize.Y or 720
	end
	return h
end

local function strokePx(h, mult)
	return math.max(1, math.floor(T.StrokeFor(h) * (mult or 1) + 0.5))
end

local function shadowPxFor(h: number): number
	return math.clamp(math.floor(h * 0.0065 + 0.5), 2, 6)
end

local function applyMetrics(c)
	local reg = canvases[c]
	if not reg then
		return
	end
	local h = UI.height(c)
	for s, mult in pairs(reg.Strokes) do
		if s.Parent then
			s.Thickness = strokePx(h, mult)
		else
			reg.Strokes[s] = nil
		end
	end
	for lim, role in pairs(reg.Texts) do
		if lim.Parent then
			local r = T.Text[role] or T.Text.Body
			lim.MaxTextSize = math.clamp(math.floor(h * r.Scale + 0.5), r.Min, r.Max)
			lim.MinTextSize = math.min(r.Min, lim.MaxTextSize)
		else
			reg.Texts[lim] = nil
		end
	end
	for sh in pairs(reg.Shadows) do
		if sh.Parent then
			if sh.AnchorPoint.Y == 0.5 then
				sh.Position = UDim2.new(0.5, 0, 0.5, shadowPxFor(h))
			else
				sh.Position = UDim2.new(0, 0, 0, shadowPxFor(h))
			end
		else
			reg.Shadows[sh] = nil
		end
	end
end

local function register(obj, kind, key, value)
	-- registra no canvas assim que o objeto estiver dentro de um
	local function try()
		local c = canvasOf(obj)
		if c then
			canvases[c][kind][key] = value
			local h = UI.height(c)
			if kind == "Strokes" then
				key.Thickness = strokePx(h, value)
			elseif kind == "Texts" then
				local r = T.Text[value] or T.Text.Body
				key.MaxTextSize = math.clamp(math.floor(h * r.Scale + 0.5), r.Min, r.Max)
				key.MinTextSize = math.min(r.Min, key.MaxTextSize)
			else
				if key.AnchorPoint.Y == 0.5 then
					key.Position = UDim2.new(0.5, 0, 0.5, shadowPxFor(h))
				else
					key.Position = UDim2.new(0, 0, 0, shadowPxFor(h))
				end
			end
			return true
		end
		return false
	end
	if not try() then
		local conn
		conn = obj.AncestryChanged:Connect(function()
			if try() then
				conn:Disconnect()
			end
		end)
	end
end

function UI.stroke(obj, color, mult)
	local s = Instance.new("UIStroke")
	s.Color = color or T.Outline
	s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	s.LineJoinMode = Enum.LineJoinMode.Round
	s.Thickness = 3
	s.Parent = obj
	register(s, "Strokes", s, mult or 1)
	return s
end

--------------------------------------------------------------------
-- Telas e emulacao de aparelho
--------------------------------------------------------------------
-- Area segura do aparelho emulado: barra do Roblox (58 px) no topo e entalhe nas laterais
UI.Devices = {
	["667x375"] = { W = 667, H = 375, Top = 58, Side = 0 }, -- celular pequeno (iPhone SE)
	["932x430"] = { W = 932, H = 430, Top = 58, Side = 47 }, -- celular grande (iPhone Pro Max, com entalhe)
	["1024x768"] = { W = 1024, H = 768, Top = 58, Side = 0 }, -- tablet (iPad)
}

local function applyDevice(canvas)
	local pg = player and player:FindFirstChildOfClass("PlayerGui")
	local emu = pg and pg:GetAttribute("DeviceEmu")
	local d = emu and UI.Devices[emu]
	if d then
		-- aparelho centralizado na janela do Studio (mesmo centro da camera); a area util fica abaixo da barra do aparelho
		local inset = game:GetService("GuiService"):GetGuiInset()
		canvas.AnchorPoint = Vector2.new(0.5, 1)
		canvas.Position = UDim2.new(0.5, 0, 0.5, math.floor(d.H / 2 - inset.Y / 2))
		canvas.Size = UDim2.fromOffset(d.W - 2 * d.Side, d.H - d.Top)
	else
		canvas.AnchorPoint = Vector2.zero
		canvas.Position = UDim2.fromScale(0, 0)
		canvas.Size = UDim2.fromScale(1, 1)
	end
end

-- ScreenGui padrao + Canvas (toda a interface vai dentro do Canvas, em escala)
function UI.screen(gui: ScreenGui)
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = false
	gui.ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	local canvas = gui:FindFirstChild("Canvas") or Instance.new("Frame")
	canvas.Name = "Canvas"
	canvas.BackgroundTransparency = 1
	canvas.BorderSizePixel = 0
	canvas.Parent = gui
	canvases[canvas] = {
		Strokes = setmetatable({}, { __mode = "k" }),
		Texts = setmetatable({}, { __mode = "k" }),
		Shadows = setmetatable({}, { __mode = "k" }),
	}
	applyDevice(canvas)
	canvas:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
		applyMetrics(canvas)
	end)
	local pg = player and player:FindFirstChildOfClass("PlayerGui")
	if pg then
		pg:GetAttributeChangedSignal("DeviceEmu"):Connect(function()
			applyDevice(canvas)
		end)
	end
	return canvas
end

--------------------------------------------------------------------
-- Pecas basicas
--------------------------------------------------------------------
local function ancestorScale(obj: Instance?): number
	local scale = 1
	local cur = obj
	while cur and not cur:IsA("ScreenGui") do
		local sc = cur:FindFirstChildOfClass("UIScale")
		if sc then
			scale *= sc.Scale
		end
		cur = cur.Parent
	end
	return scale
end

function UI.unscaledSize(obj: GuiObject): (number, number)
	local sc = ancestorScale(obj)
	if sc < 0.05 then
		return 0, 0
	end
	return obj.AbsoluteSize.X / sc, obj.AbsoluteSize.Y / sc
end

local function setCommon(obj, p, parent)
	obj.Name = p.Name or obj.Name
	obj.Size = p.Size or UDim2.fromScale(1, 1)
	obj.Position = p.Position or UDim2.fromScale(0, 0)
	obj.AnchorPoint = p.AnchorPoint or Vector2.zero
	if p.ZIndex then
		obj.ZIndex = p.ZIndex
	end
	if p.LayoutOrder then
		obj.LayoutOrder = p.LayoutOrder
	end
	if p.Visible ~= nil then
		obj.Visible = p.Visible
	end
	if p.MaxSize then
		-- teto em telas grandes (no celular a escala manda)
		local c = Instance.new("UISizeConstraint")
		c.Name = "MaxSize"
		c.MaxSize = p.MaxSize
		c.Parent = obj
	end
	if p.Aspect and obj.Size.Y.Scale == 0 and obj.Size.Y.Offset == 0 and not p.AspectType then
		-- linha de lista: largura em escala, altura = largura / Aspect (calculada, nao some com altura 0)
		local aspect = p.Aspect
		local rowMax = p.RowMax or math.huge -- teto da altura da linha (tablet)
		obj:SetAttribute("_RowAspect", aspect)
		if p.RowMax then
			obj:SetAttribute("_RowMax", p.RowMax)
		end
		local function fit()
			local sc = ancestorScale(obj)
			if sc < 0.05 then
				return
			end
			local w = obj.AbsoluteSize.X / sc
			if w <= 1 then
				local pObj = obj.Parent or parent
				if pObj and pObj:IsA("GuiObject") then
					local psc = ancestorScale(pObj)
					if psc >= 0.05 then
						local pw = pObj.AbsoluteSize.X / psc
						local pad = pObj:FindFirstChildOfClass("UIPadding")
						if pad then
							pw -= pad.PaddingLeft.Offset + pad.PaddingRight.Offset + pw * (pad.PaddingLeft.Scale + pad.PaddingRight.Scale)
						end
						if pObj:IsA("ScrollingFrame") then
							pw -= pObj.ScrollBarThickness
						end
						w = math.max(0, pw * obj.Size.X.Scale + obj.Size.X.Offset)
					end
				end
			end
			if w > 1 then
				local h = math.min(rowMax, math.floor(w / aspect + 0.5))
				if obj.Size.Y.Offset ~= h then
					obj.Size = UDim2.new(obj.Size.X.Scale, obj.Size.X.Offset, 0, h)
				end
			end
		end
		fit()
		obj:GetPropertyChangedSignal("AbsoluteSize"):Connect(fit)
		task.defer(fit)
	elseif p.Aspect then
		local a = Instance.new("UIAspectRatioConstraint")
		a.AspectRatio = p.Aspect
		a.DominantAxis = p.AspectAxis or Enum.DominantAxis.Width
		a.AspectType = p.AspectType or Enum.AspectType.FitWithinMaxSize
		a.Parent = obj
	end
end

function UI.frame(parent, p)
	p = p or {}
	local f = Instance.new("Frame")
	f.BorderSizePixel = 0
	f.BackgroundTransparency = 1
	setCommon(f, p, parent)
	if p.Color then
		f.BackgroundTransparency = p.Transparency or 0
		local top, bottom = pair(p.Color)
		f.BackgroundColor3 = Color3.new(1, 1, 1)
		gradient(top, bottom).Parent = f
		corner(f, p.Corner or T.Corner.Pill)
		if p.Stroke then
			UI.stroke(f)
		end
	end
	f.Parent = parent
	return f
end

-- Texto: role = "Title" | "Heading" | "Body" | "Small"
function UI.text(parent, text, p)
	p = p or {}
	local l = Instance.new("TextLabel")
	l.BackgroundTransparency = 1
	l.BorderSizePixel = 0
	l.FontFace = T.Font
	l.TextScaled = true
	l.TextWrapped = p.Wrap ~= false
	l.RichText = p.Rich == true
	l.Text = text or ""
	l.TextColor3 = singleColorOf(p.Color or "onDark")
	l.TextXAlignment = p.AlignX or Enum.TextXAlignment.Center
	l.TextYAlignment = p.AlignY or Enum.TextYAlignment.Center
	setCommon(l, p, parent)
	local lim = Instance.new("UITextSizeConstraint")
	lim.Parent = l
	register(l, "Texts", lim, p.Role or "Body")
	if p.Stroke ~= false then
		local s = Instance.new("UIStroke")
		s.Color = T.Outline
		s.LineJoinMode = Enum.LineJoinMode.Bevel
		s.ApplyStrokeMode = Enum.ApplyStrokeMode.Contextual
		s.Parent = l
		register(l, "Strokes", s, p.StrokeMult or 0.7)
	end
	l.Parent = parent
	return l
end

function UI.icon(parent, name, p)
	p = p or {}
	local i = Instance.new("ImageLabel")
	i.BackgroundTransparency = 1
	i.Image = "rbxassetid://" .. tostring(UI.Icons[name] or name)
	i.ScaleType = Enum.ScaleType.Fit
	if name == "tower_token" then
		tokenIconRefs[i] = true
	end
	if p.Aspect == nil then
		p.Aspect = 1
	end
	setCommon(i, p, parent)
	if p.Tint then
		i.ImageColor3 = p.Tint
	end
	i.Parent = parent
	return i
end

function UI.setIcon(img, name)
	img.Image = "rbxassetid://" .. tostring(UI.Icons[name] or name)
	tokenIconRefs[img] = if name == "tower_token" then true else nil
end

-- Painel com profundidade: sombra + face (degrade) + contorno. Retorna (container, face).
function UI.panel(parent, p)
	p = p or {}
	local holder = Instance.new(p.Class or "Frame")
	holder.BackgroundTransparency = 1
	holder.BorderSizePixel = 0
	if holder:IsA("GuiButton") then
		holder.AutoButtonColor = false
		if holder:IsA("TextButton") then
			holder.Text = ""
		end
	end
	setCommon(holder, p, parent)
	local r = p.Corner or T.Corner.Panel
	local top, bottom = pair(p.Color or "panel")
	if p.Shadow ~= false then
		local sh = Instance.new("Frame")
		sh.Name = "Shadow"
		sh.Size = UDim2.fromScale(1, 1)
		sh.BackgroundColor3 = shadeOf(p.Color or "panel")
		sh.BackgroundTransparency = p.Transparency or 0
		sh.BorderSizePixel = 0
		sh.ZIndex = holder.ZIndex
		corner(sh, r)
		UI.stroke(sh, nil, p.StrokeMult or 1)
		sh.Parent = holder
		register(sh, "Shadows", sh, true)
	end
	local face = Instance.new("Frame")
	face.Name = "Face"
	face.Size = UDim2.fromScale(1, 1)
	face.BackgroundColor3 = Color3.new(1, 1, 1)
	face.BackgroundTransparency = p.Transparency or 0
	face.BorderSizePixel = 0
	face.ZIndex = holder.ZIndex
	corner(face, r)
	local g = gradient(top, bottom)
	g.Name = "Fill"
	g.Parent = face
	if p.Stroke ~= false then
		UI.stroke(face, p.StrokeColor, p.StrokeMult)
	end
	if p.Sheen ~= false then
		local isDarkSlot = (p.Color == "slot" or p.Color == "track")
		addSheenLayer(face, r, if p.Class == "TextButton" then 0.15 elseif isDarkSlot then 0.06 else 0.11)
	end
	face.Parent = holder
	holder.Parent = parent
	return holder, face
end

-- Troca a cor de um painel/botao/frame ja criado (inclui fitas de cabecalho Ribbon)
function UI.paint(holder, color)
	local face = holder:FindFirstChild("Face")
	local top, bottom = pair(color)
	if face and face:FindFirstChild("Fill") then
		face.Fill.Color = ColorSequence.new(top, bottom)
	else
		local grad = holder:FindFirstChildOfClass("UIGradient")
		if grad then
			grad.Color = ColorSequence.new(top, bottom)
		elseif holder:IsA("GuiObject") then
			holder.BackgroundColor3 = top
		end
	end
	local sh = holder:FindFirstChild("Shadow")
	if sh then
		sh.BackgroundColor3 = shadeOf(color)
	end
	-- Se for um cabecalho em fita (Ribbon), atualiza tambem as pontas dobradas
	for _, tailName in ipairs({ "TailL", "TailR" }) do
		local tail = holder:FindFirstChild(tailName)
		if tail and tail:IsA("Frame") then
			tail.BackgroundColor3 = shadeOf(color)
		end
	end
end

--------------------------------------------------------------------
-- Sons
--------------------------------------------------------------------
local soundCache = {}
function UI.play(name: string)
	local def = UI.Sounds[name]
	if not def then
		return
	end
	pcall(function()
		local s = soundCache[name]
		if not s then
			s = Instance.new("Sound")
			s.Name = "UI_" .. name
			s.SoundId = "rbxassetid://" .. def.Id
			s.Volume = def.Volume or 0.5
			s.PlaybackSpeed = def.Pitch or 1
			s.SoundGroup = SoundService:FindFirstChild("Efeitos") -- volume e liga/desliga dos efeitos
			s.Parent = SoundService
			soundCache[name] = s
		end
		SoundService:PlayLocalSound(s)
	end)
end

function UI.preloadSounds()
	for name in pairs(UI.Sounds) do
		if not soundCache[name] then
			local def = UI.Sounds[name]
			local s = Instance.new("Sound")
			s.Name = "UI_" .. name
			s.SoundId = "rbxassetid://" .. def.Id
			s.Volume = def.Volume or 0.5
			s.PlaybackSpeed = def.Pitch or 1
			s.SoundGroup = SoundService:FindFirstChild("Efeitos")
			s.Parent = SoundService
			soundCache[name] = s
		end
	end
end

--------------------------------------------------------------------
-- Botao
--------------------------------------------------------------------
-- p: Text, Icon, Color, Role, Layout ("row" icone a esquerda | "stack" icone em cima | "icon"),
--    OnClick, Sound (nome; false = mudo), Disabled, AnimatedBg, Circular
function UI.button(parent, p)
	p = p or {}
	p.Class = "TextButton"
	if p.Circular then
		p.Corner = 0.5
		p.Aspect = p.Aspect or 1
	else
		p.Corner = p.Corner or T.Corner.Button
	end
	local layout = p.Layout or (if p.Icon and p.Text then "row" elseif p.Icon then "icon" else "text")
	local wantsAnimBg = if p.AnimatedBg ~= nil then p.AnimatedBg else (layout == "stack" or layout == "icon" or p.Circular == true)
	if wantsAnimBg then
		p.Sheen = false
	end
	local holder, face = UI.panel(parent, p)
	if not (parent and parent:FindFirstChildOfClass("UIGridLayout")) then
		-- em grade a celula ja garante o tamanho (constraint dentro de grade encolhe a celula)
		local min = Instance.new("UISizeConstraint")
		min.MinSize = Vector2.new(T.TouchMin, T.TouchMin)
		min.Parent = holder
	end
	-- Escala visual aplicada APENAS em Face/Shadow (NUNCA no TextButton holder),
	-- mantendo a hitbox 100% estavel nas bordas para que cliques na borda sempre funcionem!
	face.AnchorPoint = Vector2.new(0.5, 0.5)
	face.Position = UDim2.fromScale(0.5, 0.5)
	local faceScale = Instance.new("UIScale")
	faceScale.Parent = face

	local sh = holder:FindFirstChild("Shadow")
	local shScale: UIScale? = nil
	if sh and sh:IsA("GuiObject") then
		sh.AnchorPoint = Vector2.new(0.5, 0.5)
		sh.Position = UDim2.new(0.5, 0, 0.5, shadowPxFor(UI.height(holder)))
		local s = Instance.new("UIScale")
		s.Parent = sh
		shScale = s
	end

	-- Fundo animado tematico nos botoes de icone / orbes / destaque (e brilho glossy sutil nos demais)
	if wantsAnimBg then
		UI.attachAnimatedBg(face, {
			Corner = p.Corner,
			Circular = p.Circular == true,
			Speed = p.AnimSpeed or 28,
			RayTransparency = p.RayTransparency or 0.72,
			WaveTransparency = 0.60,
		})
	elseif p.Gloss ~= false then
		local gloss = Instance.new("Frame")
		gloss.Name = "_TopGloss"
		gloss.Size = UDim2.fromScale(0.86, 0.28)
		gloss.Position = UDim2.fromScale(0.5, 0.06)
		gloss.AnchorPoint = Vector2.new(0.5, 0)
		gloss.BackgroundColor3 = Color3.new(1, 1, 1)
		gloss.BackgroundTransparency = 0.66
		gloss.BorderSizePixel = 0
		gloss.ZIndex = face.ZIndex
		local gc = Instance.new("UICorner")
		gc.CornerRadius = UDim.new(0.5, 0)
		gc.Parent = gloss
		local gg = Instance.new("UIGradient")
		gg.Rotation = 90
		gg.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0),
			NumberSequenceKeypoint.new(1, 0.9),
		})
		gg.Parent = gloss
		gloss.Parent = face
		face.ChildAdded:Connect(function(ch)
			if ch:IsA("UIGridStyleLayout") and gloss.Parent then
				gloss:Destroy()
			end
		end)
	end

	local iconImg: ImageLabel? = nil
	if p.Icon then
		local ip
		if layout == "stack" then
			ip = { Name = "Icon", Size = UDim2.fromScale(0.74, 0.60), Position = UDim2.fromScale(0.5, 0.08), AnchorPoint = Vector2.new(0.5, 0), ZIndex = face.ZIndex + 2 }
		elseif layout == "row" then
			ip = { Name = "Icon", Size = UDim2.fromScale(0.28, 0.78), Position = UDim2.fromScale(0.05, 0.5), AnchorPoint = Vector2.new(0, 0.5), AspectAxis = Enum.DominantAxis.Height, ZIndex = face.ZIndex + 2 }
		else
			ip = { Name = "Icon", Size = UDim2.fromScale(0.74, 0.74), Position = UDim2.fromScale(0.5, 0.5), AnchorPoint = Vector2.new(0.5, 0.5), ZIndex = face.ZIndex + 2 }
		end
		iconImg = UI.icon(face, p.Icon, ip)
	end
	if p.Text then
		local tp
		if layout == "stack" then
			tp = { Name = "Label", Size = UDim2.fromScale(1.12, 0.33), Position = UDim2.fromScale(0.5, 1.03), AnchorPoint = Vector2.new(0.5, 1), Role = p.Role or "Small", ZIndex = face.ZIndex + 3 }
		elseif layout == "row" then
			tp = { Name = "Label", Size = UDim2.fromScale(0.61, 0.72), Position = UDim2.fromScale(0.35, 0.14), Role = p.Role or "Body", AlignX = Enum.TextXAlignment.Left, ZIndex = face.ZIndex + 3 }
		else
			tp = { Name = "Label", Size = UDim2.fromScale(0.9, 0.72), Position = UDim2.fromScale(0.05, 0.14), Role = p.Role or "Body", ZIndex = face.ZIndex + 3 }
		end
		tp.Wrap = p.Wrap
		if p.TextColor then
			tp.Color = p.TextColor
		end
		UI.text(face, p.Text, tp)
	end

	local hovering = false
	local function tween(s, t, style)
		local ti = TweenInfo.new(t, style or Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
		TweenService:Create(faceScale, ti, { Scale = s }):Play()
		if shScale then
			TweenService:Create(shScale, ti, { Scale = s }):Play()
		end
	end
	local function pressFace(down: boolean)
		local yOff = if down then 2 else 0
		TweenService:Create(face, TweenInfo.new(if down then T.Motion.PressTime else T.Motion.ReleaseTime, if down then Enum.EasingStyle.Quad else T.Motion.ReleaseStyle, Enum.EasingDirection.Out), {
			Position = UDim2.new(0.5, 0, 0.5, yOff),
		}):Play()
	end
	holder.MouseEnter:Connect(function()
		hovering = true
		if not holder:GetAttribute("Disabled") then
			tween(T.Motion.HoverScale, T.Motion.HoverTime)
			if iconImg and iconImg.Parent then
				TweenService:Create(iconImg, TweenInfo.new(0.16, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Rotation = -5 }):Play()
			end
		end
	end)
	holder.MouseLeave:Connect(function()
		hovering = false
		tween(1, T.Motion.HoverTime)
		pressFace(false)
		if iconImg and iconImg.Parent then
			TweenService:Create(iconImg, TweenInfo.new(0.16, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { Rotation = 0 }):Play()
		end
	end)
	holder.InputBegan:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			tween(T.Motion.PressScale, T.Motion.PressTime)
			if not holder:GetAttribute("Disabled") then
				pressFace(true)
			end
		end
	end)
	holder.InputEnded:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			tween(if hovering and input.UserInputType ~= Enum.UserInputType.Touch then T.Motion.HoverScale else 1, T.Motion.ReleaseTime, T.Motion.ReleaseStyle)
			pressFace(false)
		end
	end)
	holder.Activated:Connect(function()
		if holder:GetAttribute("Disabled") then
			UI.play("error")
			return
		end
		if p.Sound ~= false then
			UI.play(p.Sound or "click")
		end
		if p.OnClick then
			p.OnClick(holder)
		end
	end)
	if p.OnClick then
		clickers[holder] = p.OnClick
	end
	if p.Disabled then
		UI.setDisabled(holder, true)
	end
	return holder, face
end

-- Helper de tela compacta (celular / landscape baixo)
function UI.isCompact(obj: Instance?): boolean
	local c = obj and canvasOf(obj) or nil
	local w = if c and c.AbsoluteSize.X > 1 then c.AbsoluteSize.X else (workspace.CurrentCamera and workspace.CurrentCamera.ViewportSize.X or 1280)
	local h = if c and c.AbsoluteSize.Y > 1 then c.AbsoluteSize.Y else (workspace.CurrentCamera and workspace.CurrentCamera.ViewportSize.Y or 720)
	return h <= 460 or w <= 840
end

-- Orbe glossy circular tematico (fiel a arte conceitual dos orbes elementais/classes)
function UI.orb(parent, iconName, color, p)
	p = p or {}
	local holder, face = UI.panel(parent, {
		Name = p.Name or "Orb",
		Class = p.Class or "Frame",
		Size = p.Size or UDim2.fromScale(1, 1),
		Position = p.Position,
		AnchorPoint = p.AnchorPoint,
		Color = color or "blue",
		Corner = 0.5,
		Aspect = 1,
		AspectAxis = p.AspectAxis or Enum.DominantAxis.Height,
		Shadow = if p.Shadow ~= nil then p.Shadow else false,
		Sheen = false,
		StrokeColor = p.StrokeColor or T.Outline,
		StrokeMult = p.StrokeMult or 1.0,
		ZIndex = p.ZIndex,
		LayoutOrder = p.LayoutOrder,
		Visible = p.Visible,
	})
	if p.GoldRim then
		local rim = Instance.new("Frame")
		rim.Name = "GoldRim"
		rim.Size = UDim2.new(1, 4, 1, 4)
		rim.Position = UDim2.fromScale(0.5, 0.5)
		rim.AnchorPoint = Vector2.new(0.5, 0.5)
		rim.BackgroundTransparency = 1
		rim.ZIndex = face.ZIndex + 1
		local rc = Instance.new("UICorner")
		rc.CornerRadius = UDim.new(0.5, 0)
		rc.Parent = rim
		UI.stroke(rim, T.GoldTrim, 0.75)
		rim.Parent = holder
	end
	if p.AnimatedBg ~= false then
		UI.attachAnimatedBg(face, {
			Corner = 0.5,
			Circular = true,
			Speed = p.Speed or 32,
			RayTransparency = 0.68,
		})
	end
	local iconImg = nil
	if iconName then
		local isz = p.IconScale or 0.64
		iconImg = UI.icon(face, iconName, {
			Name = "Icon",
			Size = UDim2.fromScale(isz, isz),
			Position = UDim2.fromScale(0.5, 0.52),
			AnchorPoint = Vector2.new(0.5, 0.5),
			ZIndex = face.ZIndex + 2,
		})
	end
	return holder, face, iconImg
end

-- Detalhes decorativos de nuvens douradas e petalas sakura nos cantos (como na Batalha e Invocacao)
function UI.addSakuraCorners(parent: GuiObject, zIndex: number?)
	local z = zIndex or (parent.ZIndex + 4)
	local function makeCloud(name: string, pos: UDim2, anchor: Vector2)
		local g = Instance.new("Frame")
		g.Name = name
		g.BackgroundTransparency = 1
		g.Size = UDim2.fromOffset(54, 28)
		g.Position = pos
		g.AnchorPoint = anchor
		g.ZIndex = z
		g.Parent = parent
		local puffs = {
			{ UDim2.fromScale(0.28, 0.56), UDim2.fromScale(0.46, 0.74) },
			{ UDim2.fromScale(0.54, 0.42), UDim2.fromScale(0.52, 0.86) },
			{ UDim2.fromScale(0.76, 0.60), UDim2.fromScale(0.40, 0.66) },
		}
		for i, pf in ipairs(puffs) do
			local f = Instance.new("Frame")
			f.Name = "Puff" .. i
			f.Size = pf[2]
			f.Position = pf[1]
			f.AnchorPoint = Vector2.new(0.5, 0.5)
			f.BackgroundColor3 = T.CloudCream
			f.BorderSizePixel = 0
			f.ZIndex = z + (if i == 2 then 1 else 0)
			local c = Instance.new("UICorner")
			c.CornerRadius = UDim.new(0.5, 0)
			c.Parent = f
			UI.stroke(f, T.Outline, 0.55)
			local gr = Instance.new("UIGradient")
			gr.Rotation = 90
			gr.Color = ColorSequence.new(Color3.fromRGB(255, 250, 232), Color3.fromRGB(246, 212, 138))
			gr.Parent = f
			f.Parent = g
		end
		return g
	end
	local function makeFlower(name: string, pos: UDim2, sz: number)
		local fl = Instance.new("Frame")
		fl.Name = name
		fl.BackgroundTransparency = 1
		fl.Size = UDim2.fromOffset(sz, sz)
		fl.Position = pos
		fl.AnchorPoint = Vector2.new(0.5, 0.5)
		fl.ZIndex = z + 2
		fl.Parent = parent
		for i = 0, 4 do
			local ang = math.rad(i * 72)
			local pet = Instance.new("Frame")
			pet.Name = "P" .. i
			pet.Size = UDim2.fromScale(0.46, 0.46)
			pet.Position = UDim2.fromScale(0.5 + math.cos(ang) * 0.25, 0.5 + math.sin(ang) * 0.25)
			pet.AnchorPoint = Vector2.new(0.5, 0.5)
			pet.BackgroundColor3 = T.Sakura
			pet.BorderSizePixel = 0
			pet.ZIndex = z + 2
			local pc = Instance.new("UICorner")
			pc.CornerRadius = UDim.new(0.5, 0)
			pc.Parent = pet
			pet.Parent = fl
		end
		local core = Instance.new("Frame")
		core.Name = "Core"
		core.Size = UDim2.fromScale(0.32, 0.32)
		core.Position = UDim2.fromScale(0.5, 0.5)
		core.AnchorPoint = Vector2.new(0.5, 0.5)
		core.BackgroundColor3 = T.GoldTrim
		core.BorderSizePixel = 0
		core.ZIndex = z + 3
		local cc = Instance.new("UICorner")
		cc.CornerRadius = UDim.new(0.5, 0)
		cc.Parent = core
		core.Parent = fl
		return fl
	end
	makeCloud("CloudTL", UDim2.new(0, 6, 0, -4), Vector2.new(0.25, 0.45))
	makeFlower("SakuraTL", UDim2.new(0, 6, 0, 22), 14)
	makeFlower("SakuraBL", UDim2.new(0, 8, 1, -10), 13)
	makeCloud("CloudBR", UDim2.new(1, -4, 1, 2), Vector2.new(0.75, 0.55))
	makeFlower("SakuraBR", UDim2.new(1, -6, 1, -22), 14)
end

-- Botao apagado (cinza), ainda clicavel para mostrar o motivo
function UI.setDisabled(btn, on: boolean, color)
	btn:SetAttribute("Disabled", on or nil)
	if on then
		UI.paint(btn, "grey")
	elseif color then
		UI.paint(btn, color)
	end
end

function UI.setText(btn, text)
	local l = btn:FindFirstChild("Face") and btn.Face:FindFirstChild("Label")
	if l then
		l.Text = text
	end
end

--------------------------------------------------------------------
-- Componentes
--------------------------------------------------------------------
-- Contador de moeda: icone grande saindo pela esquerda + numero. Retorna (holder, label)
function UI.pill(parent, iconName, color, p)
	p = p or {}
	p.Color = p.Color or "slot"
	p.Corner = T.Corner.Pill
	local aspect = p.Aspect or 3
	local holder, face = UI.panel(parent, p)
	local baseZ = holder.ZIndex or 1
	-- icone 1,3x a altura, saindo um pouco pela esquerda (ZIndex sempre ACIMA da face!)
	local iw = 1.3 / aspect
	UI.icon(holder, iconName, { Name = "Icon", Size = UDim2.fromScale(iw, 1.3), Position = UDim2.fromScale(-iw * 0.22, 0.5), AnchorPoint = Vector2.new(0, 0.5), ZIndex = baseZ + 3 })
	local start = iw * 0.86
	local l = UI.text(face, p.Text or "0", { Name = "Value", Size = UDim2.fromScale(0.95 - start, 0.72), Position = UDim2.fromScale(start, 0.14), Color = color, Role = p.Role or "Heading", AlignX = p.AlignX or Enum.TextXAlignment.Left, Wrap = false, ZIndex = baseZ + 2 })
	return holder, l
end

-- Barra de progresso (HP, garantia, missoes). Retorna o container; use UI.setBar
function UI.bar(parent, p)
	p = p or {}
	local track = UI.frame(parent, { Name = p.Name or "Bar", Size = p.Size, Position = p.Position, AnchorPoint = p.AnchorPoint, Color = "track", Corner = T.Corner.Pill, LayoutOrder = p.LayoutOrder, ZIndex = p.ZIndex })
	UI.stroke(track, nil, 0.85)
	track.ClipsDescendants = true
	local fill = UI.frame(track, { Name = "Fill", Size = UDim2.fromScale(p.Value or 1, 1), Color = p.FillColor or "green", Corner = T.Corner.Pill, ZIndex = (p.ZIndex or 1) + 1 })
	fill.ClipsDescendants = false
	addSheenLayer(fill, T.Corner.Pill, 0.16)
	return track
end

function UI.setBar(track, frac, color, instant)
	local fill = track:FindFirstChild("Fill")
	if not fill then
		return
	end
	frac = math.clamp(frac or 0, 0, 1)
	fill.Visible = frac > 0.001
	if color then
		local top, bottom = pair(color)
		local g = fill:FindFirstChildOfClass("UIGradient")
		if g then
			g.Color = ColorSequence.new(top, bottom)
		end
	end
	if instant then
		fill.Size = UDim2.fromScale(frac, 1)
	else
		TweenService:Create(fill, TweenInfo.new(0.45, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { Size = UDim2.fromScale(frac, 1) }):Play()
	end
end

-- Numero subindo contando ate o valor
local counting = {}
function UI.countTo(label: TextLabel, value: number, format)
	format = format or UI.fmt
	local from = counting[label] or tonumber(label:GetAttribute("Value")) or value
	label:SetAttribute("Value", value)
	if from == value then
		label.Text = format(value)
		counting[label] = value
		return
	end
	local nv = Instance.new("NumberValue")
	nv.Value = from
	nv.Changed:Connect(function(v)
		counting[label] = v
		label.Text = format(math.floor(v + 0.5))
	end)
	local tw = TweenService:Create(nv, TweenInfo.new(T.Motion.CountTime, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { Value = value })
	tw.Completed:Connect(function()
		counting[label] = value
		label.Text = format(value)
		nv:Destroy()
	end)
	tw:Play()
	-- pulinho no numero
	local sc = label:FindFirstChildOfClass("UIScale") or Instance.new("UIScale")
	sc.Parent = label
	sc.Scale = 1.18
	TweenService:Create(sc, TweenInfo.new(0.35, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()
end

-- Brilho passando (itens raros)
function UI.shine(obj: GuiObject, color)
	local holder = obj:FindFirstChild("Face") or obj
	local f = Instance.new("Frame")
	f.Name = "Shine"
	f.Size = UDim2.fromScale(1, 1)
	f.BackgroundColor3 = color or Color3.new(1, 1, 1)
	f.BackgroundTransparency = 0
	f.BorderSizePixel = 0
	f.ZIndex = holder.ZIndex + 1
	corner(f, (holder:FindFirstChildOfClass("UICorner") and holder:FindFirstChildOfClass("UICorner").CornerRadius.Scale) or T.Corner.Button)
	local g = Instance.new("UIGradient")
	g.Rotation = 25
	g.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 1),
		NumberSequenceKeypoint.new(0.42, 1),
		NumberSequenceKeypoint.new(0.5, 0.55),
		NumberSequenceKeypoint.new(0.58, 1),
		NumberSequenceKeypoint.new(1, 1),
	})
	g.Offset = Vector2.new(-1, 0)
	g.Parent = f
	f.Parent = holder
	task.spawn(function()
		while f.Parent do
			g.Offset = Vector2.new(-1, 0)
			local tw = TweenService:Create(g, TweenInfo.new(0.9, Enum.EasingStyle.Sine), { Offset = Vector2.new(1, 0) })
			tw:Play()
			task.wait(T.Motion.ShinePeriod)
		end
	end)
	return f
end

-- Lista rolavel. Columns > 0 = grade (celulas com proporcao CellAspect); senao lista vertical.
function UI.scroll(parent, p)
	p = p or {}
	local s = Instance.new("ScrollingFrame")
	s.BackgroundTransparency = 1
	s.BorderSizePixel = 0
	s.ScrollBarThickness = 6
	s.ScrollBarImageColor3 = Color3.fromRGB(200, 190, 255)
	-- altura da lista calculada em pixels (nunca usar Scale vertical em UIPadding/UIListLayout dentro de
	-- ScrollingFrame: no Roblox Scale vertical multiplica CanvasSize.Y e cria loop exponencial com muitos itens)
	s.AutomaticCanvasSize = Enum.AutomaticSize.None
	s.CanvasSize = UDim2.new()
	s.ScrollingDirection = Enum.ScrollingDirection.Y
	setCommon(s, p, parent)

	local topPx, botPx, leftPx, rightPx = 8, 12, 8, 16
	local pad = Instance.new("UIPadding")
	pad.PaddingTop = UDim.new(0, topPx)
	pad.PaddingBottom = UDim.new(0, botPx)
	pad.PaddingLeft = UDim.new(0, leftPx)
	pad.PaddingRight = UDim.new(0, rightPx)
	pad.Parent = s

	local cols, aspect = p.Columns, p.CellAspect or 1
	local gap = if p.Gap ~= nil then p.Gap else 0.025
	local isFlat = p.Flat == true
	local layout: UIGridStyleLayout
	if cols then
		local g = Instance.new("UIGridLayout")
		g.SortOrder = Enum.SortOrder.LayoutOrder
		g.FillDirectionMaxCells = cols
		g.Parent = s
		layout = g
	else
		local l = Instance.new("UIListLayout")
		l.Padding = UDim.new(0, if gap <= 0 then 0 else 10)
		l.SortOrder = Enum.SortOrder.LayoutOrder
		l.HorizontalAlignment = Enum.HorizontalAlignment.Center
		l.Parent = s
		layout = l
	end

	-- canvas = conteudo + margens em pixels + sombra/borda do ultimo item (o ultimo sempre aparece inteiro)
	local function fitCanvas()
		local sc = ancestorScale(s)
		if sc < 0.05 then
			return
		end
		local contentY = layout.AbsoluteContentSize.Y / sc
		local ch = UI.height(s)
		local sh = shadowPxFor(ch)
		local st = strokePx(ch, 1)
		local h = math.ceil(contentY + topPx + botPx + sh + st + 4)
		if s.CanvasSize.Y.Scale ~= 0 or s.CanvasSize.Y.Offset ~= h then
			s.CanvasSize = UDim2.fromOffset(0, h)
		end
	end

	local function fitMetrics()
		local sc = ancestorScale(s)
		if sc < 0.05 then
			return
		end
		local w = s.AbsoluteSize.X / sc
		local h = s.AbsoluteSize.Y / sc
		if w <= 1 or h <= 1 then
			return
		end
		local ch = UI.height(s)
		local st = strokePx(ch, 1)
		local sh = shadowPxFor(ch)
		topPx = math.clamp(math.floor(h * 0.02 + 0.5), st + 4, 14)
		botPx = math.clamp(math.floor(h * 0.03 + 0.5), sh + st + 6, 20)
		leftPx = math.clamp(math.floor(w * 0.02 + 0.5), st + 4, 16)
		rightPx = math.clamp(math.floor(w * 0.03 + 0.5), st + s.ScrollBarThickness + 6, 24)
		pad.PaddingTop = UDim.new(0, topPx)
		pad.PaddingBottom = UDim.new(0, botPx)
		pad.PaddingLeft = UDim.new(0, leftPx)
		pad.PaddingRight = UDim.new(0, rightPx)

		local innerW = w - leftPx - rightPx
		if cols then
			local g = layout :: UIGridLayout
			local curCols = math.max(1, g.FillDirectionMaxCells or cols)
			if innerW > 0 then
				local minGapX = st * 2 + 4
				local maxGapX = math.max(minGapX, math.floor(innerW * 0.08))
				local gapX = math.clamp(math.floor(innerW * math.max(gap, 0.028) + 0.5), minGapX, maxGapX)
				local gapY = if isFlat then gapX else math.max(gapX, sh + st * 2 + 4)
				local cw = math.max(1, math.floor((innerW - gapX * (curCols - 1)) / curCols))
				local cellH = math.max(1, math.floor(cw / aspect))
				if g.CellPadding.X.Offset ~= gapX or g.CellPadding.Y.Offset ~= gapY then
					g.CellPadding = UDim2.fromOffset(gapX, gapY)
				end
				if g.CellSize.X.Offset ~= cw or g.CellSize.Y.Offset ~= cellH then
					g.CellSize = UDim2.fromOffset(cw, cellH)
				end
			end
		else
			local l = layout :: UIListLayout
			local minGap = if gap <= 0 then 0 elseif isFlat then (st * 2 + 3) else (sh + st * 2 + 3)
			local gapPx = if gap <= 0
				then 0
				else math.clamp(math.floor(math.max(h * gap, ch * (gap * 0.55), minGap) + 0.5), minGap, math.max(minGap, 22))
			if l.Padding.Scale ~= 0 or l.Padding.Offset ~= gapPx then
				l.Padding = UDim.new(0, gapPx)
			end
			-- Atualiza altura de todas as linhas (inclusive fora da area visivel, onde AbsoluteSize pode ser adiado)
			if innerW > 1 then
				for _, child in ipairs(s:GetChildren()) do
					if child:IsA("GuiObject") then
						local a = child:GetAttribute("_RowAspect")
						if typeof(a) == "number" and a > 0 then
							local rmax = child:GetAttribute("_RowMax")
							local cw = math.max(0, innerW * child.Size.X.Scale + child.Size.X.Offset)
							if cw > 1 then
								local rh = math.min(if typeof(rmax) == "number" then rmax else math.huge, math.floor(cw / a + 0.5))
								if child.Size.Y.Offset ~= rh then
									child.Size = UDim2.new(child.Size.X.Scale, child.Size.X.Offset, 0, rh)
								end
							end
						end
					end
				end
			end
		end
		fitCanvas()
	end

	layout:GetPropertyChangedSignal("AbsoluteContentSize"):Connect(fitCanvas)
	s:GetPropertyChangedSignal("AbsoluteSize"):Connect(fitMetrics)
	s.Parent = parent
	task.defer(fitMetrics)
	return s
end

-- Linha de lista com altura proporcional a largura da lista (AspectRatio largura/altura)
function UI.row(parent, p)
	p = p or {}
	p.Size = p.Size or UDim2.fromScale(1, 0)
	p.Aspect = p.Aspect or 7
	return UI.panel(parent, p)
end

function UI.clear(container)
	for _, c in ipairs(container:GetChildren()) do
		if c:IsA("GuiObject") then
			c:Destroy()
		end
	end
end

--------------------------------------------------------------------
-- Janela (tela cheia modal): fundo escuro + painel que cresce e desliza
--------------------------------------------------------------------
local openWindows = {}
local windowsSignal = Instance.new("BindableEvent")

-- Alguma janela (tela cheia) aberta? A barra do time se esconde enquanto houver uma.
function UI.anyWindowOpen(): boolean
	return next(openWindows) ~= nil
end

function UI.onWindows(fn)
	return windowsSignal.Event:Connect(fn)
end

-- Mapeia cores simples de cabecalho para fitas (Ribbons) tematicas com degrade rico
local RIBBON_MAP = {
	purple = "ribbonPurple",
	pink = "ribbonPink",
	teal = "ribbonPink",
	header = "ribbonIndigo",
	blue = "ribbonBlue",
	orange = "ribbonOrange",
	gold = "ribbonGold",
	lendario = "ribbonGold",
	red = "ribbonRed",
}

-- p: Title, Icon, HeaderColor, Size (escala do canvas), Aspect, OnClose
-- retorna objeto { Root, Panel, Body, Open(), Close(), IsOpen() }
function UI.window(canvas, p)
	p = p or {}
	local win = {}
	local root = UI.frame(canvas, { Name = p.Name or "Window", Size = UDim2.fromScale(1, 1), Visible = false, ZIndex = p.ZIndex or 20 })
	local scrim = Instance.new("TextButton")
	scrim.Name = "Scrim"
	scrim.Text = ""
	scrim.AutoButtonColor = false
	-- cobre a tela toda, inclusive a faixa da barra do Roblox e as bordas seguras fora do Canvas
	scrim.Size = UDim2.fromScale(3, 3)
	scrim.Position = UDim2.fromScale(-1, -1)
	scrim.BackgroundColor3 = Color3.fromRGB(8, 10, 26)
	scrim.BackgroundTransparency = 0.42
	scrim.BorderSizePixel = 0
	scrim.Parent = root

	local cornerR = p.Corner or 0.055
	local holder, face = UI.panel(root, {
		Name = "Panel",
		MaxSize = p.MaxSize or Vector2.new(1150, 640),
		Size = p.Size or UDim2.fromScale(0.9, 0.84),
		Position = UDim2.fromScale(0.5, 0.55),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Color = "panel",
		Corner = cornerR,
		Aspect = p.Aspect,
		AspectType = Enum.AspectType.FitWithinMaxSize,
		AspectAxis = Enum.DominantAxis.Height,
		StrokeColor = T.Outline,
		StrokeMult = 1.0,
		ZIndex = 3,
	})
	-- Sombra atras da moldura dourada
	local panelShadow = holder:FindFirstChild("Shadow")
	if panelShadow and panelShadow:IsA("GuiObject") then
		panelShadow.ZIndex = 1
		panelShadow.Size = UDim2.new(1, 10, 1, 10)
		panelShadow.AnchorPoint = Vector2.new(0.5, 0.5)
		panelShadow.Position = UDim2.new(0.5, 0, 0.5, shadowPxFor(UI.height(holder)) + 2)
	end
	-- Moldura dourada dupla ao redor do painel (estilo TORRE / LOJA das artes conceituais)
	local goldFrame = Instance.new("Frame")
	goldFrame.Name = "GoldFrame"
	goldFrame.Size = UDim2.new(1, 10, 1, 10)
	goldFrame.Position = UDim2.fromScale(0.5, 0.5)
	goldFrame.AnchorPoint = Vector2.new(0.5, 0.5)
	goldFrame.BackgroundColor3 = Color3.new(1, 1, 1)
	goldFrame.BorderSizePixel = 0
	goldFrame.ZIndex = 2
	corner(goldFrame, cornerR)
	local gfGrad = Instance.new("UIGradient")
	gfGrad.Rotation = 90
	gfGrad.Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0, Color3.fromRGB(255, 232, 134)),
		ColorSequenceKeypoint.new(0.45, T.GoldTrim),
		ColorSequenceKeypoint.new(1, T.GoldTrimDark),
	})
	gfGrad.Parent = goldFrame
	UI.stroke(goldFrame, T.Outline, 1.15)
	goldFrame.Parent = holder
	face.ZIndex = 3

	local sc = Instance.new("UIScale")
	sc.Parent = holder

	-- Cabecalho em FITA (Ribbon) saindo pela borda superior com pontas dobradas e friso dourado
	local hdrColor = RIBBON_MAP[p.HeaderColor or "header"] or (p.HeaderColor or "ribbonIndigo")
	local header, hface = UI.panel(holder, {
		Name = "Header",
		Size = UDim2.fromScale(0.50, 0.145),
		Position = UDim2.fromScale(0.5, -0.01),
		AnchorPoint = Vector2.new(0.5, 0.48),
		Color = hdrColor,
		Corner = 0.24,
		Shadow = false,
		Sheen = false,
		StrokeColor = T.Outline,
		StrokeMult = 1.0,
		ZIndex = face.ZIndex + 3,
	})
	-- Pontas dobradas da fita atras do cabecalho (esquerda e direita)
	local tailCol = shadeOf(hdrColor)
	for _, side in ipairs({ -1, 1 }) do
		local tail = Instance.new("Frame")
		tail.Name = if side == -1 then "TailL" else "TailR"
		tail.Size = UDim2.fromScale(0.14, 0.78)
		tail.Position = UDim2.fromScale(if side == -1 then -0.055 else 1.055, 0.62)
		tail.AnchorPoint = Vector2.new(0.5, 0.5)
		tail.Rotation = side * 4
		tail.BackgroundColor3 = tailCol
		tail.BorderSizePixel = 0
		tail.ZIndex = header.ZIndex - 1
		corner(tail, 0.22)
		UI.stroke(tail, T.Outline, 0.9)
		local tailGold = Instance.new("Frame")
		tailGold.Name = "GoldTrim"
		tailGold.Size = UDim2.new(0.84, 0, 0, 3)
		tailGold.Position = UDim2.new(0.08, 0, 1, -5)
		tailGold.BackgroundColor3 = T.GoldTrim
		tailGold.BorderSizePixel = 0
		tailGold.ZIndex = tail.ZIndex + 1
		tailGold.Parent = tail
		tail.Parent = header
	end
	-- Frisos dourados no topo e na base da fita + brilho glossy sutil
	for _, barDef in ipairs({ { "GoldTop", 0, 2 }, { "GoldBot", 1, -5 } }) do
		local bar = Instance.new("Frame")
		bar.Name = barDef[1]
		bar.Size = UDim2.new(0.94, 0, 0, 3)
		bar.Position = UDim2.new(0.03, 0, barDef[2], barDef[3])
		bar.BackgroundColor3 = T.GoldTrim
		bar.BorderSizePixel = 0
		bar.ZIndex = hface.ZIndex + 1
		corner(bar, 0.5)
		bar.Parent = hface
	end
	local hGloss = Instance.new("Frame")
	hGloss.Name = "Gloss"
	hGloss.Size = UDim2.fromScale(0.88, 0.34)
	hGloss.Position = UDim2.fromScale(0.5, 0.10)
	hGloss.AnchorPoint = Vector2.new(0.5, 0)
	hGloss.BackgroundColor3 = Color3.new(1, 1, 1)
	hGloss.BackgroundTransparency = 0.68
	hGloss.BorderSizePixel = 0
	hGloss.ZIndex = hface.ZIndex + 1
	corner(hGloss, 0.5)
	hGloss.Parent = hface

	if p.Icon then
		UI.icon(hface, p.Icon, {
			Name = "Icon",
			Size = UDim2.fromScale(0.18, 0.88),
			Position = UDim2.fromScale(0.06, 0.5),
			AnchorPoint = Vector2.new(0, 0.5),
			AspectAxis = Enum.DominantAxis.Height,
			ZIndex = hface.ZIndex + 2,
		})
	end
	win.Title = UI.text(hface, p.Title or "", {
		Name = "Title",
		Size = UDim2.fromScale(if p.Icon then 0.72 else 0.88, 0.72),
		Position = UDim2.fromScale(if p.Icon then 0.56 else 0.5, 0.5),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Role = "Title",
		Color = Color3.fromRGB(255, 250, 232),
		ZIndex = hface.ZIndex + 2,
	})

	-- Botao fechar circular vermelho glossy (sobreposto no canto superior direito da moldura dourada)
	local close = UI.button(holder, {
		Name = "Close",
		Icon = "close",
		Color = "red",
		Circular = true,
		AnimatedBg = false,
		Size = UDim2.fromScale(0.088, 0.145),
		Position = UDim2.fromScale(1.01, -0.01),
		AnchorPoint = Vector2.new(0.58, 0.42),
		Aspect = 1,
		ZIndex = face.ZIndex + 6,
		Sound = "close",
		OnClick = function()
			win.Close()
		end,
	})
	-- Reflexo glossy de orbe no botao X vermelho
	do
		local cFace = close:FindFirstChild("Face")
		if cFace then
			local cg = Instance.new("Frame")
			cg.Name = "OrbGloss"
			cg.Size = UDim2.fromScale(0.46, 0.24)
			cg.Position = UDim2.fromScale(0.32, 0.20)
			cg.AnchorPoint = Vector2.new(0.5, 0.5)
			cg.Rotation = -26
			cg.BackgroundColor3 = Color3.new(1, 1, 1)
			cg.BackgroundTransparency = 0.28
			cg.BorderSizePixel = 0
			cg.ZIndex = cFace.ZIndex + 1
			corner(cg, 0.5)
			cg.Parent = cFace
		end
	end
	win.CloseButton = close

	local body = UI.frame(face, { Name = "Body", Size = UDim2.fromScale(0.94, 0.82), Position = UDim2.fromScale(0.03, 0.135), ZIndex = face.ZIndex + 1 })
	win.Root, win.Panel, win.Face, win.Body, win.Header = root, holder, face, body, header

	-- Responsividade mobile: amplia levemente a janela em telas pequenas para maximo conforto de toque
	local baseSize = p.Size or UDim2.fromScale(0.9, 0.84)
	local function fitWindowSize()
		if UI.isCompact(canvas) then
			holder.Size = UDim2.fromScale(math.max(baseSize.X.Scale, 0.95), math.max(baseSize.Y.Scale, 0.88))
		else
			holder.Size = baseSize
		end
	end
	canvas:GetPropertyChangedSignal("AbsoluteSize"):Connect(fitWindowSize)
	task.defer(fitWindowSize)

	local isOpen = false
	function win.IsOpen()
		return isOpen
	end
	function win.Open()
		if isOpen then
			return
		end
		for other in pairs(openWindows) do
			if other ~= win and not p.Stack then
				other.Close(true)
			end
		end
		isOpen = true
		openWindows[win] = true
		windowsSignal:Fire()
		root.Visible = true
		sc.Scale = T.Motion.OpenFrom
		holder.Position = UDim2.fromScale(0.5, 0.55 + T.Motion.OpenSlide)
		scrim.BackgroundTransparency = 1
		TweenService:Create(sc, TweenInfo.new(T.Motion.OpenTime, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()
		TweenService:Create(holder, TweenInfo.new(T.Motion.OpenTime, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Position = UDim2.fromScale(0.5, 0.55) }):Play()
		TweenService:Create(scrim, TweenInfo.new(0.2), { BackgroundTransparency = 0.42 }):Play()
		UI.play("open")
		if p.OnOpen then
			p.OnOpen()
		end
	end
	function win.Close(silent)
		if not isOpen then
			return
		end
		isOpen = false
		openWindows[win] = nil
		windowsSignal:Fire()
		local tw = TweenService:Create(sc, TweenInfo.new(0.14, Enum.EasingStyle.Quad, Enum.EasingDirection.In), { Scale = 0.82 })
		tw.Completed:Connect(function()
			if not isOpen then
				root.Visible = false
			end
		end)
		tw:Play()
		TweenService:Create(scrim, TweenInfo.new(0.14), { BackgroundTransparency = 1 }):Play()
		if p.OnClose then
			p.OnClose(silent)
		end
	end
	function win.Toggle()
		if isOpen then
			win.Close()
		else
			win.Open()
		end
	end
	return win
end

function UI.closeAllWindows()
	for w in pairs(openWindows) do
		w.Close(true)
	end
end

function UI.anyWindowOpen(): boolean
	return next(openWindows) ~= nil
end

-- Abas: lista de { Id, Text, Icon? }. Retorna funcao select(id)
local DEFAULT_TAB_ICONS = {
	Login = "gift", Baus = "chest", Missoes = "scroll", Temporada = "trophy", Codigos = "ticket",
	Itens = "bag", Beneficios = "star", Gemas = "gem",
	Portal = "portal", Album = "book", Dupes = "swap",
	Todos = "star",
	Torre = "tower", Ginasios = "trophy", Treino = "sword",
}
function UI.tabs(parent, list, p, onSelect)
	p = p or {}
	local bar = UI.frame(parent, { Name = "Tabs", Size = p.Size or UDim2.fromScale(1, 0.11), Position = p.Position or UDim2.fromScale(0, 0) })
	-- altura das abas: no minimo o toque (44 px), no maximo 50 px (nao crescem no tablet)
	UI.clampHeight(bar, T.TouchMin, p.MaxHeight or 50)
	local n = #list
	local gap = if n <= 3 then 0.028 else 0.02
	local w = math.min(p.MaxWidth or 0.3, (1 - gap * (n - 1)) / n)
	local buttons = {}
	local current
	local function select(id)
		current = id
		for bid, b in pairs(buttons) do
			local active = (bid == id)
			UI.paint(b, if active then (p.ActiveColor or "orange") else "slot")
			local bFace = b:FindFirstChild("Face")
			local lbl = bFace and bFace:FindFirstChild("Label")
			if lbl and lbl:IsA("TextLabel") then
				lbl.TextColor3 = if active then T.Palette.onDark else T.Palette.inkSoft
			end
			local barGlow = bFace and bFace:FindFirstChild("ActiveBar")
			if barGlow and barGlow:IsA("Frame") then
				barGlow.Visible = active
			end
		end
		if onSelect then
			onSelect(id)
		end
	end
	for i, t in ipairs(list) do
		local iconName = if t.Icon ~= false then (t.Icon or DEFAULT_TAB_ICONS[t.Id]) else nil
		local tabBtn, tabFace = UI.button(bar, {
			Name = "Tab_" .. t.Id,
			Text = t.Text,
			Icon = iconName,
			Layout = if iconName then "row" else "text",
			Color = "slot",
			Size = UDim2.fromScale(w, 1),
			Position = UDim2.fromScale((i - 1) * (w + gap), 0),
			Corner = 0.28,
			Role = "Small",
			OnClick = function()
				if current ~= t.Id then
					select(t.Id)
				end
			end,
		})
		local activeBar = Instance.new("Frame")
		activeBar.Name = "ActiveBar"
		activeBar.Size = UDim2.new(0.76, 0, 0, 3)
		activeBar.Position = UDim2.new(0.12, 0, 1, -4)
		activeBar.BackgroundColor3 = T.GoldTrim
		activeBar.BorderSizePixel = 0
		activeBar.Visible = false
		activeBar.ZIndex = tabFace.ZIndex + 3
		corner(activeBar, 0.5)
		activeBar.Parent = tabFace
		buttons[t.Id] = tabBtn
	end
	return select, buttons
end

-- Marca "!" vermelha no canto de cima de um botao (ex.: aba com recompensa para pegar)
function UI.badge(button: GuiObject, visible: boolean)
	local b = button:FindFirstChild("Badge")
	if not b then
		if not visible then
			return
		end
		b = UI.frame(button, { Name = "Badge", Size = UDim2.fromScale(0.3, 0.62), Position = UDim2.fromScale(0.97, -0.22), AnchorPoint = Vector2.new(0.5, 0), Color = "red", Aspect = 1, ZIndex = (button.ZIndex or 1) + 4 })
		UI.stroke(b)
		UI.text(b, "!", { Size = UDim2.fromScale(1, 1), Role = "Small", ZIndex = (button.ZIndex or 1) + 5 })
	end
	b.Visible = visible
end

--------------------------------------------------------------------
-- Comunicacao entre telas (mesmo cliente: o modulo e compartilhado)
--------------------------------------------------------------------
local screenSignal = Instance.new("BindableEvent")

-- So no Studio: gancho de teste para abrir telas e acionar botoes do kit sem clicar
if game:GetService("RunService"):IsStudio() and player then
	task.spawn(function()
		local pg = player:WaitForChild("PlayerGui")
		if pg:FindFirstChild("_UITest") then
			return
		end
		local hook = Instance.new("BindableFunction")
		hook.Name = "_UITest"
		hook.OnInvoke = function(action, a, ...)
			if action == "open" then
				screenSignal:Fire(a, ...)
			elseif action == "click" then
				local fn = clickers[a]
				if fn then
					task.spawn(fn, a)
					return true
				end
				return false
			end
			return nil
		end
		hook.Parent = pg
	end)
end

-- Abre uma tela pelo nome: "Team", "Bag", "Base", "Shop", "Rewards", "Album", "Toast"
function UI.open(id: string, ...)
	screenSignal:Fire(id, ...)
end

function UI.onOpen(id: string, fn)
	return screenSignal.Event:Connect(function(x, ...)
		if x == id then
			fn(...)
		end
	end)
end

-- Seletor visual unificado de personagem (reutiliza a tela Equipe com filtros e cartoes 3D;
-- chamada direta em Luau para preservar callbacks como OnPick, GetBadge e IsEligible)
local characterPickerHandler = nil
function UI.onPickCharacter(fn)
	characterPickerHandler = fn
end

function UI.pickCharacter(opts)
	if characterPickerHandler then
		characterPickerHandler(opts)
	end
end

function UI.toast(text: string, kind: string?)
	UI.open("Toast", text, kind)
end

-- Batalha aberta? (o BattleClient marca o atributo InBattle no PlayerGui)
function UI.inBattle(): boolean
	local pg = player and player:FindFirstChildOfClass("PlayerGui")
	return pg ~= nil and pg:GetAttribute("InBattle") == true
end

function UI.onBattle(fn)
	task.spawn(function()
		local pg = player:WaitForChild("PlayerGui")
		pg:GetAttributeChangedSignal("InBattle"):Connect(function()
			fn(pg:GetAttribute("InBattle") == true)
		end)
	end)
end

-- Controle deslizante 0..1 (arrastar ou tocar). onChange(valor, terminou)
-- A area de toque tem no minimo 44 px de altura.
function UI.slider(parent, p, onChange)
	p = p or {}
	local holder = UI.frame(parent, { Name = p.Name or "Slider", Size = p.Size, Position = p.Position, AnchorPoint = p.AnchorPoint, LayoutOrder = p.LayoutOrder })
	local track = UI.frame(holder, { Name = "Track", Size = UDim2.fromScale(1, 0.32), Position = UDim2.fromScale(0, 0.5), AnchorPoint = Vector2.new(0, 0.5), Color = "track", Corner = T.Corner.Pill })
	UI.stroke(track)
	local fill = UI.frame(track, { Name = "Fill", Size = UDim2.fromScale(0.5, 1), Color = p.Color or "teal", Corner = T.Corner.Pill })
	local knob = UI.frame(holder, { Name = "Knob", Size = UDim2.fromScale(0.9, 0.9), Position = UDim2.fromScale(0.5, 0.5), AnchorPoint = Vector2.new(0.5, 0.5), Color = "onDark", Corner = T.Corner.Pill, Aspect = 1, AspectAxis = Enum.DominantAxis.Height, ZIndex = 3 })
	UI.stroke(knob)
	local hit = Instance.new("TextButton")
	hit.Name = "Hit"
	hit.Text = ""
	hit.BackgroundTransparency = 1
	hit.Size = UDim2.fromScale(1, 1)
	hit.Position = UDim2.fromScale(0.5, 0.5)
	hit.AnchorPoint = Vector2.new(0.5, 0.5)
	hit.ZIndex = 5
	hit.Parent = holder
	UI.clampHeight(hit, T.TouchMin, math.huge)
	local value = 0.5
	local function set(v)
		value = math.clamp(v, 0, 1)
		fill.Size = UDim2.fromScale(value, 1)
		knob.Position = UDim2.fromScale(value, 0.5)
	end
	local dragging = false
	local function fromX(x)
		local a, w = track.AbsolutePosition.X, track.AbsoluteSize.X
		if w <= 0 then
			return value
		end
		return (x - a) / w
	end
	hit.InputBegan:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			dragging = true
			set(fromX(input.Position.X))
			if onChange then
				onChange(value, false)
			end
		end
	end)
	UserInputService.InputChanged:Connect(function(input)
		if dragging and (input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch) then
			set(fromX(input.Position.X))
			if onChange then
				onChange(value, false)
			end
		end
	end)
	UserInputService.InputEnded:Connect(function(input)
		if dragging and (input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch) then
			dragging = false
			if onChange then
				onChange(value, true)
			end
		end
	end)
	set(p.Value or 0.5)
	return holder, set
end

-- Recria o conteudo de uma lista sem perder a rolagem (atualizacao do perfil nao volta ao topo)
function UI.keepScroll(sf, rebuild)
	local pos = sf.CanvasPosition
	rebuild()
	local function restore()
		if not sf.Parent then
			return
		end
		local maxY = math.max(0, sf.AbsoluteCanvasSize.Y - sf.AbsoluteWindowSize.Y)
		sf.CanvasPosition = Vector2.new(pos.X, math.clamp(pos.Y, 0, maxY))
	end
	task.defer(function()
		restore()
		task.defer(restore)
	end)
end

-- Altura limitada (em escala, com piso e teto em pixels)
function UI.clampHeight(obj, minH, maxH)
	local c = obj:FindFirstChild("HeightClamp") or Instance.new("UISizeConstraint")
	c.Name = "HeightClamp"
	c.MinSize = Vector2.new(0, minH or 0)
	c.MaxSize = Vector2.new(math.huge, maxH or math.huge)
	c.Parent = obj
	return obj
end

-- Ocupa o espaco entre a borda de baixo de 'topObj' e a de cima de 'bottomObj' (irmaos, mesmo pai).
-- Usado para listas abaixo das abas: as abas tem altura limitada e a lista acompanha.
-- Desconta automaticamente sombra + contorno de 'topObj'/'bottomObj' para nada encostar ou cortar.
local function hasShadowChild(inst: Instance?): boolean
	if not inst then
		return false
	end
	return inst:FindFirstChild("Shadow", true) ~= nil
end

function UI.fillBetween(obj, topObj, bottomObj, gapPx)
	local baseGap = gapPx or 8
	local parent = obj.Parent
	local pending = false
	local function fit()
		pending = false
		local sc = ancestorScale(parent)
		if sc < 0.05 then
			return
		end
		local pTop, pH = parent.AbsolutePosition.Y, parent.AbsoluteSize.Y
		if pH <= 0 then
			return
		end
		local ch = UI.height(parent)
		local st = strokePx(ch, 1)
		local sh = shadowPxFor(ch)
		local topExtra = if topObj and hasShadowChild(topObj) then (sh + st) elseif topObj then math.floor(st * 0.6) else 0
		local botExtra = if bottomObj then math.floor(st * 0.6) else 0
		-- tudo em fracao da altura do pai: nao muda com o UIScale das animacoes de abrir
		local y0 = if topObj then topObj.AbsolutePosition.Y + topObj.AbsoluteSize.Y - pTop + (baseGap + topExtra) * sc else 0
		local y1 = if bottomObj then bottomObj.AbsolutePosition.Y - pTop - (baseGap + botExtra) * sc else pH
		obj.Position = UDim2.new(obj.Position.X.Scale, obj.Position.X.Offset, y0 / pH, 0)
		obj.Size = UDim2.new(obj.Size.X.Scale, obj.Size.X.Offset, math.max(0, y1 - y0) / pH, 0)
	end
	local function queue()
		if not pending then
			pending = true
			task.defer(fit)
		end
	end
	for _, o in ipairs({ parent, topObj, bottomObj }) do
		if o then
			o:GetPropertyChangedSignal("AbsoluteSize"):Connect(queue)
			o:GetPropertyChangedSignal("AbsolutePosition"):Connect(queue)
		end
	end
	queue()
	return obj
end

-- Maiusculas com acento (string.upper nao converte á, é, ç...)
local ACCENT_UP = { ["á"] = "Á", ["à"] = "À", ["â"] = "Â", ["ã"] = "Ã", ["é"] = "É", ["ê"] = "Ê", ["í"] = "Í", ["ó"] = "Ó", ["ô"] = "Ô", ["õ"] = "Õ", ["ú"] = "Ú", ["ç"] = "Ç" }
function UI.upper(s: string): string
	s = string.upper(s)
	for a, b in pairs(ACCENT_UP) do
		s = string.gsub(s, a, b)
	end
	return s
end

-- Chip pequeno (tipo, raridade, "NOVO", com suporte opcional a icone personalizado p.Icon)
function UI.chip(parent, text, color, p)
	p = p or {}
	p.Color = color
	p.Corner = T.Corner.Pill
	p.Shadow = false
	local holder, face = UI.panel(parent, p)
	if p.Icon then
		UI.icon(face, p.Icon, {
			Name = "Icon",
			Size = UDim2.fromScale(0.28, 0.78),
			Position = UDim2.fromScale(0.06, 0.5),
			AnchorPoint = Vector2.new(0, 0.5),
			AspectAxis = Enum.DominantAxis.Height,
			ZIndex = face.ZIndex + 1,
		})
		UI.text(face, text, {
			Name = "Label",
			Size = UDim2.fromScale(0.62, 0.8),
			Position = UDim2.fromScale(0.34, 0.1),
			Role = p.Role or "Small",
			AlignX = Enum.TextXAlignment.Left,
			ZIndex = face.ZIndex + 1,
		})
	else
		UI.text(face, text, { Name = "Label", Size = UDim2.fromScale(0.86, 0.8), Position = UDim2.fromScale(0.07, 0.1), Role = p.Role or "Small", ZIndex = face.ZIndex + 1 })
	end
	return holder
end

-- Campo de pesquisa de texto (altura minima de toque e botao limpar opcional)
function UI.searchBox(parent, p)
	p = p or {}
	local holder, face = UI.panel(parent, {
		Name = p.Name or "SearchBox",
		Color = p.Color or "slot",
		Corner = p.Corner or T.Corner.Button,
		Shadow = false,
		Size = p.Size,
		Position = p.Position,
		AnchorPoint = p.AnchorPoint,
		LayoutOrder = p.LayoutOrder,
		ZIndex = p.ZIndex,
		Visible = p.Visible,
	})
	local min = Instance.new("UISizeConstraint")
	min.MinSize = Vector2.new(88, T.TouchMin)
	min.Parent = holder

	local z = holder.ZIndex
	local input = Instance.new("TextBox")
	input.Name = "Input"
	input.BackgroundTransparency = 1
	input.BorderSizePixel = 0
	input.ClearTextOnFocus = false
	input.FontFace = T.Font
	input.TextScaled = true
	input.TextWrapped = false
	input.TextTruncate = Enum.TextTruncate.AtEnd
	input.TextXAlignment = Enum.TextXAlignment.Left
	input.TextYAlignment = Enum.TextYAlignment.Center
	input.TextColor3 = colorOf("onDark")
	input.PlaceholderColor3 = colorOf("inkSoft")
	input.PlaceholderText = p.Placeholder or "Buscar nome..."
	input.Text = p.Text or ""
	input.Position = UDim2.new(0, 10, 0.5, 0)
	input.AnchorPoint = Vector2.new(0, 0.5)
	input.ZIndex = z + 1
	local lim = Instance.new("UITextSizeConstraint")
	lim.Parent = input
	register(input, "Texts", lim, p.Role or "Small")
	local stroke = Instance.new("UIStroke")
	stroke.Color = T.Outline
	stroke.LineJoinMode = Enum.LineJoinMode.Round
	stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Contextual
	stroke.Parent = input
	register(input, "Strokes", stroke, 0.5)
	input.Parent = face

	local clearBtn = Instance.new("TextButton")
	clearBtn.Name = "Clear"
	clearBtn.Text = "X"
	clearBtn.AutoButtonColor = false
	clearBtn.BackgroundTransparency = 1
	clearBtn.BorderSizePixel = 0
	clearBtn.FontFace = T.Font
	clearBtn.TextScaled = true
	clearBtn.TextColor3 = colorOf("inkSoft")
	clearBtn.Size = UDim2.fromOffset(T.TouchMin, T.TouchMin)
	clearBtn.Position = UDim2.fromScale(1, 0.5)
	clearBtn.AnchorPoint = Vector2.new(1, 0.5)
	clearBtn.ZIndex = z + 2
	clearBtn.Visible = false
	local cMin = Instance.new("UISizeConstraint")
	cMin.MinSize = Vector2.new(T.TouchMin, T.TouchMin)
	cMin.Parent = clearBtn
	local cLim = Instance.new("UITextSizeConstraint")
	cLim.Parent = clearBtn
	register(clearBtn, "Texts", cLim, "Small")
	local cStroke = Instance.new("UIStroke")
	cStroke.Color = T.Outline
	cStroke.LineJoinMode = Enum.LineJoinMode.Round
	cStroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Contextual
	cStroke.Parent = clearBtn
	register(clearBtn, "Strokes", cStroke, 0.5)
	clearBtn.Parent = face

	local function syncClearState()
		local hasText = input.Text ~= ""
		clearBtn.Visible = hasText
		input.Size = UDim2.new(1, if hasText then -(T.TouchMin + 12) else -18, 0.72, 0)
	end
	syncClearState()

	clearBtn.Activated:Connect(function()
		UI.play("click")
		input.Text = ""
	end)
	clickers[clearBtn] = function()
		UI.play("click")
		input.Text = ""
	end
	input:GetPropertyChangedSignal("Text"):Connect(function()
		syncClearState()
		if p.OnChanged then
			p.OnChanged(input.Text)
		end
	end)

	return {
		Root = holder,
		Face = face,
		Input = input,
		ClearButton = clearBtn,
		Get = function(): string
			return input.Text
		end,
		Set = function(value: string?)
			input.Text = value or ""
		end,
		Clear = function()
			input.Text = ""
		end,
	}
end

return UI
