--[[
	LoadingScreen (ReplicatedFirst):
	- Substitui a tela padrao do Roblox imediatamente ao entrar no servidor.
	- Pre-carrega em lotes com ContentProvider:PreloadAsync:
	    1. Todos os icones e banners de interface (UI.Icons)
	    2. Todos os sons de UI/gacha e musicas de fundo (UI.Sounds + Audio.Music)
	    3. Todas as texturas e malhas 3D dos 39 personagens (ReplicatedStorage/CharacterPreviews)
	- Aguarda brevemente o teleporte inicial para a Base (PlotId) para evitar o "salto" visual.
	- Seguranca contra travamento: botao PULAR aparece apos 2.5s e timeout maximo de 10s garante
	  entrada limpa mesmo em conexoes lentas.
	- Sinaliza PlayerGui:SetAttribute("LoadingDone", true) ao concluir.
]]

local ContentProvider = game:GetService("ContentProvider")
local Lighting = game:GetService("Lighting")
local LocalizationService = game:GetService("LocalizationService")
local Players = game:GetService("Players")
local ReplicatedFirst = game:GetService("ReplicatedFirst")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local IS_EN = (function(): boolean
	local ok, loc = pcall(function()
		return LocalizationService.RobloxLocaleId
	end)
	local id = if ok and typeof(loc) == "string" then string.lower(loc) else ""
	return string.sub(id, 1, 2) ~= "pt"
end)()

local function L(pt: string, en: string): string
	return if IS_EN then en else pt
end

pcall(function()
	ReplicatedFirst:RemoveDefaultLoadingScreen()
end)

local player = Players.LocalPlayer
if not player then
	return
end
local pg = player:WaitForChild("PlayerGui", 15)
if not pg then
	return
end

-- Limpa instancia duplicada caso recarregue
local existing = pg:FindFirstChild("LoadingScreenGui")
if existing then
	existing:Destroy()
end

pg:SetAttribute("LoadingDone", false)

-- Paleta oficial Midnight-Blue Anime (sem dependencia de ReplicatedStorage no frame 0)
local COL_BG_TOP = Color3.fromRGB(32, 42, 92)
local COL_BG_BOT = Color3.fromRGB(11, 14, 34)
local COL_CARD_TOP = Color3.fromRGB(39, 48, 102)
local COL_CARD_BOT = Color3.fromRGB(22, 27, 61)
local COL_TRACK = Color3.fromRGB(16, 20, 46)
local COL_BAR_TOP = Color3.fromRGB(72, 178, 255)
local COL_BAR_BOT = Color3.fromRGB(27, 100, 216)
local COL_GOLD = Color3.fromRGB(255, 208, 64)
local COL_OUTLINE = Color3.fromRGB(11, 14, 34)
local COL_SOFT = Color3.fromRGB(182, 198, 238)
local FONT_MAIN = Font.fromEnum(Enum.Font.FredokaOne)

local TIPS = if IS_EN then {
	"Tip: Place heroes in your Base to earn Gold & Ores even while offline!",
	"Tip: Beat Gyms in the Tower to earn Badges and unlock new Banners!",
	"Tip: Enter the cave in your Base to battle and capture wild heroes in the Refuge!",
	"Tip: Use code BETATEST in Rewards > Codes for a welcome starter kit!",
	"Tip: Visit the Passive Machine via the East Gate to roll passives for your heroes!",
	"Tip: 4v1 Global Raids open every hour at the Central Plaza Rift!",
} else {
	"Dica: Coloque her\u{f3}is na sua Base para gerar Gold e Min\u{e9}rios mesmo offline!",
	"Dica: Ven\u{e7}a Gin\u{e1}sios na Torre para conquistar Ins\u{ed}gnias e liberar novos Banners!",
	"Dica: Entre na caverna da sua Base para enfrentar e capturar selvagens no Ref\u{fa}gio!",
	"Dica: Use o c\u{f3}digo BETATEST em Pr\u{ea}mios > C\u{f3}digos para receber um kit de boas-vindas!",
	"Dica: Visite a M\u{e1}quina de Passivas pelo Port\u{e3}o Leste para roletar passivas nos seus her\u{f3}is!",
	"Dica: Raids Globais 4x1 abrem de hora em hora na Fenda da Pra\u{e7}a Central!",
}

--------------------------------------------------------------------
-- Construcao imediata da UI (Frame 0, IgnoreGuiInset = true)
--------------------------------------------------------------------
local screen = Instance.new("ScreenGui")
screen.Name = "LoadingScreenGui"
screen.DisplayOrder = 100
screen.IgnoreGuiInset = true
screen.ResetOnSpawn = false
screen.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
screen.Parent = pg

local root = Instance.new("Frame")
root.Name = "Backdrop"
root.Size = UDim2.fromScale(1, 1)
root.BackgroundColor3 = Color3.new(1, 1, 1)
root.BorderSizePixel = 0
root.Active = true
root.Parent = screen

local bgGrad = Instance.new("UIGradient")
bgGrad.Rotation = 90
bgGrad.Color = ColorSequence.new(COL_BG_TOP, COL_BG_BOT)
bgGrad.Parent = root

-- Cartao central responsivo
local card = Instance.new("Frame")
card.Name = "CenterCard"
card.Size = UDim2.fromScale(0.76, 0.56)
card.Position = UDim2.fromScale(0.5, 0.5)
card.AnchorPoint = Vector2.new(0.5, 0.5)
card.BackgroundColor3 = Color3.new(1, 1, 1)
card.BorderSizePixel = 0
card.Parent = root

local cardLimit = Instance.new("UISizeConstraint")
cardLimit.MinSize = Vector2.new(300, 220)
cardLimit.MaxSize = Vector2.new(620, 340)
cardLimit.Parent = card

local cardCorner = Instance.new("UICorner")
cardCorner.CornerRadius = UDim.new(0.08, 0)
cardCorner.Parent = card

local cardGrad = Instance.new("UIGradient")
cardGrad.Rotation = 90
cardGrad.Color = ColorSequence.new(COL_CARD_TOP, COL_CARD_BOT)
cardGrad.Parent = card

local cardStroke = Instance.new("UIStroke")
cardStroke.Color = COL_BAR_TOP
cardStroke.Thickness = 2.4
cardStroke.LineJoinMode = Enum.LineJoinMode.Round
cardStroke.Parent = card

-- Selo superior (icone estrela do jogo)
local emblem = Instance.new("ImageLabel")
emblem.Name = "Emblem"
emblem.Size = UDim2.fromOffset(64, 64)
emblem.Position = UDim2.fromScale(0.5, 0.16)
emblem.AnchorPoint = Vector2.new(0.5, 0.5)
emblem.BackgroundTransparency = 1
emblem.Image = "rbxassetid://99213987791020"
emblem.ScaleType = Enum.ScaleType.Fit
emblem.Parent = card

local titleLbl = Instance.new("TextLabel")
titleLbl.Name = "Title"
titleLbl.Size = UDim2.fromScale(0.9, 0.17)
titleLbl.Position = UDim2.fromScale(0.5, 0.36)
titleLbl.AnchorPoint = Vector2.new(0.5, 0.5)
titleLbl.BackgroundTransparency = 1
titleLbl.FontFace = FONT_MAIN
titleLbl.Text = L("CARREGANDO AVENTURA", "LOADING ADVENTURE")
titleLbl.TextColor3 = COL_GOLD
titleLbl.TextScaled = true
titleLbl.Parent = card
local titleStroke = Instance.new("UIStroke")
titleStroke.Color = COL_OUTLINE
titleStroke.Thickness = 2.4
titleStroke.Parent = titleLbl

local betaBadge = Instance.new("TextLabel")
betaBadge.Name = "BetaTag"
betaBadge.Size = UDim2.fromScale(0.32, 0.085)
betaBadge.Position = UDim2.fromScale(0.5, 0.475)
betaBadge.AnchorPoint = Vector2.new(0.5, 0.5)
betaBadge.BackgroundColor3 = Color3.fromRGB(108, 56, 214)
betaBadge.FontFace = FONT_MAIN
betaBadge.Text = L("VERS\u{c3}O BETA", "BETA VERSION")
betaBadge.TextColor3 = Color3.new(1, 1, 1)
betaBadge.TextScaled = true
betaBadge.Parent = card
local betaCorner = Instance.new("UICorner")
betaCorner.CornerRadius = UDim.new(0.5, 0)
betaCorner.Parent = betaBadge
local betaStroke = Instance.new("UIStroke")
betaStroke.Color = COL_OUTLINE
betaStroke.Thickness = 1.6
betaStroke.Parent = betaBadge

-- Barra de progresso real
local track = Instance.new("Frame")
track.Name = "ProgressTrack"
track.Size = UDim2.fromScale(0.84, 0.105)
track.Position = UDim2.fromScale(0.5, 0.62)
track.AnchorPoint = Vector2.new(0.5, 0.5)
track.BackgroundColor3 = COL_TRACK
track.BorderSizePixel = 0
track.ClipsDescendants = true
track.Parent = card
local trackCorner = Instance.new("UICorner")
trackCorner.CornerRadius = UDim.new(0.5, 0)
trackCorner.Parent = track
local trackStroke = Instance.new("UIStroke")
trackStroke.Color = COL_OUTLINE
trackStroke.Thickness = 2
trackStroke.Parent = track

local fill = Instance.new("Frame")
fill.Name = "ProgressFill"
fill.Size = UDim2.fromScale(0.05, 1)
fill.BackgroundColor3 = Color3.new(1, 1, 1)
fill.BorderSizePixel = 0
fill.Parent = track
local fillCorner = Instance.new("UICorner")
fillCorner.CornerRadius = UDim.new(0.5, 0)
fillCorner.Parent = fill
local fillGrad = Instance.new("UIGradient")
fillGrad.Rotation = 90
fillGrad.Color = ColorSequence.new(COL_BAR_TOP, COL_BAR_BOT)
fillGrad.Parent = fill

local pctLbl = Instance.new("TextLabel")
pctLbl.Name = "Percent"
pctLbl.Size = UDim2.fromScale(1, 0.85)
pctLbl.Position = UDim2.fromScale(0.5, 0.5)
pctLbl.AnchorPoint = Vector2.new(0.5, 0.5)
pctLbl.BackgroundTransparency = 1
pctLbl.FontFace = FONT_MAIN
pctLbl.Text = "5%"
pctLbl.TextColor3 = Color3.new(1, 1, 1)
pctLbl.TextScaled = true
pctLbl.ZIndex = 3
pctLbl.Parent = track
local pctStroke = Instance.new("UIStroke")
pctStroke.Color = COL_OUTLINE
pctStroke.Thickness = 1.5
pctStroke.Parent = pctLbl

local statusLbl = Instance.new("TextLabel")
statusLbl.Name = "Status"
statusLbl.Size = UDim2.fromScale(0.86, 0.085)
statusLbl.Position = UDim2.fromScale(0.5, 0.74)
statusLbl.AnchorPoint = Vector2.new(0.5, 0.5)
statusLbl.BackgroundTransparency = 1
statusLbl.FontFace = FONT_MAIN
statusLbl.Text = L("Conectando ao servidor...", "Connecting to server...")
statusLbl.TextColor3 = Color3.new(1, 1, 1)
statusLbl.TextScaled = true
statusLbl.Parent = card
local stStroke = Instance.new("UIStroke")
stStroke.Color = COL_OUTLINE
stStroke.Thickness = 1.4
stStroke.Parent = statusLbl

local tipLbl = Instance.new("TextLabel")
tipLbl.Name = "Tip"
tipLbl.Size = UDim2.fromScale(0.88, 0.115)
tipLbl.Position = UDim2.fromScale(0.5, 0.88)
tipLbl.AnchorPoint = Vector2.new(0.5, 0.5)
tipLbl.BackgroundTransparency = 1
tipLbl.FontFace = FONT_MAIN
tipLbl.Text = TIPS[math.random(1, #TIPS)]
tipLbl.TextColor3 = COL_SOFT
tipLbl.TextScaled = true
tipLbl.TextWrapped = true
tipLbl.Parent = card

-- Botao PULAR discreto abaixo do card (aparece apos 2.5s)
local skipBtn = Instance.new("TextButton")
skipBtn.Name = "SkipBtn"
skipBtn.Size = UDim2.fromOffset(144, 42)
skipBtn.Position = UDim2.new(0.5, 0, 0.90, 0)
skipBtn.AnchorPoint = Vector2.new(0.5, 0.5)
skipBtn.BackgroundColor3 = Color3.fromRGB(39, 48, 102)
skipBtn.FontFace = FONT_MAIN
skipBtn.Text = L("PULAR", "SKIP")
skipBtn.TextColor3 = COL_GOLD
skipBtn.TextScaled = true
skipBtn.Visible = false
skipBtn.Parent = root
local skipCorner = Instance.new("UICorner")
skipCorner.CornerRadius = UDim.new(0.4, 0)
skipCorner.Parent = skipBtn
local skipStroke = Instance.new("UIStroke")
skipStroke.Color = COL_GOLD
skipStroke.Thickness = 1.8
skipStroke.Parent = skipBtn
local skipPad = Instance.new("UIPadding")
skipPad.PaddingTop = UDim.new(0.16, 0)
skipPad.PaddingBottom = UDim.new(0.16, 0)
skipPad.PaddingLeft = UDim.new(0.18, 0)
skipPad.PaddingRight = UDim.new(0.18, 0)
skipPad.Parent = skipBtn

--------------------------------------------------------------------
-- Animacao leve do emblema + controle de progresso e encerramento
--------------------------------------------------------------------
local skipped = false
local closed = false
local currentFrac = 0.05
local targetFrac = 0.05
local startTime = os.clock()
local MAX_DURATION = 10.0

local spinConn: RBXScriptConnection? = nil
spinConn = RunService.RenderStepped:Connect(function(dt: number)
	if closed then
		return
	end
	emblem.Rotation = (emblem.Rotation + dt * 36) % 360
	currentFrac += (targetFrac - currentFrac) * math.min(1, dt * 8)
	fill.Size = UDim2.fromScale(math.clamp(currentFrac, 0.04, 1), 1)
	pctLbl.Text = tostring(math.clamp(math.floor(currentFrac * 100 + 0.5), 1, 100)) .. "%"
end)

local function setProgress(frac: number, text: string)
	if closed then
		return
	end
	targetFrac = math.max(targetFrac, math.clamp(frac, 0.05, 1))
	statusLbl.Text = text
end

local function finishLoading()
	if closed then
		return
	end
	closed = true
	targetFrac = 1
	fill.Size = UDim2.fromScale(1, 1)
	pctLbl.Text = "100%"
	statusLbl.Text = L("Pronto!", "Ready!")
	skipBtn.Visible = false

	if spinConn then
		spinConn:Disconnect()
		spinConn = nil
	end

	pg:SetAttribute("LoadingDone", true)

	local fadeInfo = TweenInfo.new(0.42, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
	TweenService:Create(root, fadeInfo, { BackgroundTransparency = 1 }):Play()
	for _, desc in ipairs(root:GetDescendants()) do
		if desc:IsA("TextLabel") or desc:IsA("TextButton") then
			TweenService:Create(desc, fadeInfo, { TextTransparency = 1, BackgroundTransparency = 1 }):Play()
		elseif desc:IsA("ImageLabel") then
			TweenService:Create(desc, fadeInfo, { ImageTransparency = 1, BackgroundTransparency = 1 }):Play()
		elseif desc:IsA("Frame") then
			TweenService:Create(desc, fadeInfo, { BackgroundTransparency = 1 }):Play()
		elseif desc:IsA("UIStroke") then
			TweenService:Create(desc, fadeInfo, { Transparency = 1 }):Play()
		end
	end
	task.delay(0.48, function()
		if screen.Parent then
			screen:Destroy()
		end
	end)
end

skipBtn.Activated:Connect(function()
	skipped = true
	finishLoading()
end)

-- Rotacao de dicas e botao PULAR apos 2.5s
task.spawn(function()
	local idx = math.random(1, #TIPS)
	while not closed do
		task.wait(2.5)
		if closed then
			break
		end
		if not skipBtn.Visible and (os.clock() - startTime) >= 2.4 then
			skipBtn.Visible = true
		end
		idx = (idx % #TIPS) + 1
		tipLbl.Text = TIPS[idx]
	end
end)

-- Timeout de seguranca: nunca prende o jogador alem de MAX_DURATION
task.delay(MAX_DURATION, function()
	if not closed then
		skipped = true
		finishLoading()
	end
end)

--------------------------------------------------------------------
-- Pipeline de Pre-Carregamento Real (UI + Sons + Personagens 3D)
--------------------------------------------------------------------
local function preloadBatches(assets: { any }, batchSize: number, startF: number, endF: number, label: string)
	local total = #assets
	if total == 0 or skipped or closed then
		setProgress(endF, label)
		return
	end
	local done = 0
	for i = 1, total, batchSize do
		if skipped or closed or (os.clock() - startTime) >= (MAX_DURATION - 1.0) then
			break
		end
		local batch = {}
		local lastIdx = math.min(total, i + batchSize - 1)
		for j = i, lastIdx do
			table.insert(batch, assets[j])
		end
		pcall(function()
			ContentProvider:PreloadAsync(batch)
		end)
		done = lastIdx
		local frac = startF + (endF - startF) * (done / total)
		setProgress(frac, string.format("%s (%d/%d)", label, done, total))
	end
end

task.spawn(function()
	if not game:IsLoaded() then
		setProgress(0.08, L("Carregando mapa...", "Loading map..."))
		game.Loaded:Wait()
	end
	if skipped or closed then
		return
	end

	-- 0) Pre-carrega Lighting (Sky, Atmosphere, Bloom, ColorCorrection) e garante Bloom da Praca ativo desde o 1o frame
	setProgress(0.14, L("Carregando ilumina\u{e7}\u{e3}o e efeitos...", "Loading lighting & effects..."))
	pcall(function()
		local lightKids = Lighting:GetChildren()
		if #lightKids > 0 then
			ContentProvider:PreloadAsync(lightKids)
		end
		local bloom = Lighting:FindFirstChildOfClass("BloomEffect")
		if bloom then
			bloom.Enabled = true
			bloom.Intensity = 0.42
			bloom.Size = 24
			bloom.Threshold = 1.25
		end
		local cc = Lighting:FindFirstChildOfClass("ColorCorrectionEffect")
		if cc then
			cc.Enabled = true
		end
		Lighting.Brightness = 1.32
		Lighting.ExposureCompensation = 0.02
	end)
	if skipped or closed then
		return
	end

	setProgress(0.18, L("Preparando interface...", "Preparing interface..."))
	local uiMod = ReplicatedStorage:WaitForChild("UI", 5)
	local dataFolder = ReplicatedStorage:WaitForChild("Data", 5)
	local audioMod = dataFolder and dataFolder:WaitForChild("Audio", 4)

	-- 1) Coleta icones, banners e sons oficiais do jogo
	local uiAssetIds: { string } = {}
	local seen: { [string]: boolean } = {}
	local function addId(numId: any)
		if typeof(numId) == "number" and numId > 0 then
			local uri = "rbxassetid://" .. tostring(numId)
			if not seen[uri] then
				seen[uri] = true
				table.insert(uiAssetIds, uri)
			end
		end
	end

	if uiMod and uiMod:IsA("ModuleScript") then
		local okUi, UI = pcall(require, uiMod)
		if okUi and typeof(UI) == "table" then
			for _, id in pairs(UI.Icons or {}) do
				addId(id)
			end
			for _, sDef in pairs(UI.Sounds or {}) do
				if typeof(sDef) == "table" then
					addId(sDef.Id)
				end
			end
		end
	end
	if audioMod and audioMod:IsA("ModuleScript") then
		local okAud, Audio = pcall(require, audioMod)
		if okAud and typeof(Audio) == "table" then
			for _, mDef in pairs(Audio.Music or {}) do
				if typeof(mDef) == "table" then
					addId(mDef.Id)
				end
			end
		end
	end

	preloadBatches(uiAssetIds, 12, 0.20, 0.58, L("Carregando \u{ed}cones e sons", "Loading icons & sounds"))
	if skipped or closed then
		return
	end

	-- 2) Pre-carrega modelos 3D dos personagens (CharacterPreviews) e meshes VFX (VfxMeshes)
	setProgress(0.60, L("Preparando personagens e VFX 3D...", "Preparing 3D heroes & VFX..."))
	local previews = ReplicatedStorage:WaitForChild("CharacterPreviews", 4)
	local vfxMeshes = ReplicatedStorage:FindFirstChild("VfxMeshes")
	local modelAssets: { any } = {}
	if previews then
		for _, ch in ipairs(previews:GetChildren()) do
			table.insert(modelAssets, ch)
		end
	end
	if vfxMeshes then
		for _, ch in ipairs(vfxMeshes:GetChildren()) do
			table.insert(modelAssets, ch)
		end
	end
	if #modelAssets > 0 then
		preloadBatches(modelAssets, 6, 0.62, 0.88, L("Carregando modelos 3D", "Loading 3D models"))
	end
	if skipped or closed then
		return
	end

	-- 3) Aguarda o servidor concluir TeleportHome + streaming da Base/Praca (HomeSpawned) e aquece o grid de iluminacao/Bloom atras da tela
	setProgress(0.90, L("Preparando sua Base e a Pra\u{e7}a...", "Preparing your Base & Plaza..."))
	local waitStart = os.clock()
	while not skipped and not closed and (os.clock() - waitStart) < 4.2 do
		local char = player.Character
		local hrp = char and char:FindFirstChild("HumanoidRootPart")
		if player:GetAttribute("HomeSpawned") == true and hrp and hrp:IsA("BasePart") and math.abs(hrp.Position.X) < 350 then
			break
		end
		task.wait(0.08)
	end
	if not skipped and not closed then
		setProgress(0.95, L("Carregando ilumina\u{e7}\u{e3}o e brilho do cen\u{e1}rio...", "Loading plaza lighting & bloom..."))
		pcall(function()
			Lighting.Brightness = 1.32
			Lighting.ExposureCompensation = 0.02
			local bloom = Lighting:FindFirstChildOfClass("BloomEffect")
			if bloom then
				bloom.Enabled = true
				bloom.Intensity = 0.42
				bloom.Size = 24
				bloom.Threshold = 1.25
			end
			local atmos = Lighting:FindFirstChildOfClass("Atmosphere")
			if atmos then
				atmos.Color = Color3.fromRGB(58, 72, 138)
				atmos.Decay = Color3.fromRGB(24, 28, 66)
				atmos.Haze = 0.65
			end
		end)
		-- Aguarda frames reais ja na Base/Praca para o grid de Future Lighting, lanternas e Bloom estabilizarem 100% atras do loading
		local settleEnd = os.clock() + 1.45
		while not skipped and not closed and os.clock() < settleEnd do
			RunService.RenderStepped:Wait()
		end
	end

	if not closed then
		setProgress(1.0, L("Pronto!", "Ready!"))
		task.wait(0.15)
		finishLoading()
	end
end)
