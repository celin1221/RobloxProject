--!strict
--[[
	ReplicatedStorage/SummonChamber.luau
	Camara de Invocacao 3D Cinematografica ("Santuario Flutuante no Ceu Noturno"):
	  - Santuario de pedra escura flutuando em espaco isolado (CHAMBER_ORIGIN = 0, 1480, -1480),
	    com circulo magico no chao (piso 100% opaco no G-buffer para zero corte de Z-sorting),
	    cercado por 8 pilares quebrados articulados, mar de nuvens embaixo e um ceu estrelado
	    enorme intencionalmente escuro para que a luz de cada raridade brilhe ao maximo.

	Coreografia por Raridade (RenderStepped + dt, com suporte a Skip instantaneo e 0 vazamentos):
	  - Carga (Todos): Uma estrela despenca do ceu deixando rastro luminoso e crava no centro
	    do circulo magico, que acende e comeca a girar.
	  - Comum: Luz estelar prateada acende o circulo e abre a estrela revelando o personagem.
	  - Raro: Energia fica azul, 8 colunas de luz azul sobem dos pilares quebrados e a estrela
	    se abre expelindo cristais azuis 3D flutuantes.
	  - Epico: Passa pelo azul -> plataforma e pedras tremem -> energia vira vermelha intensa ->
	    a estrela racha com fissuras de luz vermelha e explode em fogo volumetrico de 4 camadas.
	  - Lendario: Silencio subito -> o ceu inteiro vira dourado -> um selo gigante se desenha
	    nas nuvens/ceu -> os 8 pilares quebrados viram ouro reluzente -> explosao com chuva
	    majestosa de particulas douradas.
	  - Secreto: Comeca exatamente como Lendario -> o dourado e "engolido" pela escuridao ->
	    a musica corta a zero -> o ceu racha com fendas escarlates -> tudo fica preto com veios
	    de vermelho-sangue brilhando -> os 8 pilares desabam no abismo -> um Olho Vermelho
	    colossal se abre no ceu encarando o altar antes da revelacao!
]]

local ContentProvider = game:GetService("ContentProvider")
local Lighting = game:GetService("Lighting")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")
local TweenService = game:GetService("TweenService")

local Data = ReplicatedStorage:WaitForChild("Data")
local Themes = require(Data:WaitForChild("SummonStageThemes"))
local ClientSettings = require(ReplicatedStorage:WaitForChild("ClientSettings"))
local VariantController = require(ReplicatedStorage:WaitForChild("VariantController"))

local SummonChamber = {}

SummonChamber.ORIGIN = Vector3.new(0, 1480, -1480)
local ORIGIN = SummonChamber.ORIGIN
local ASSETS = Themes.Assets

local EXTRA_TEX = {
	Fire = "rbxasset://textures/particles/fire_main.dds",
	Smoke = "rbxasset://textures/particles/smoke_main.dds",
	Streak = "rbxassetid://122479098668481",
	Trail = "rbxassetid://115075243133786",
	Puff = "rbxassetid://82305102124278",
}

local SFX_IDS = {
	StarFall = "rbxassetid://12222200",
	StarImpact = "rbxassetid://98753363372264",
	CircleHum = "rbxassetid://6456542119",
	Shimmer = "rbxassetid://9116394545",
	CrystalBurst = "rbxassetid://9126073001",
	Crack = "rbxassetid://126546670067885",
	HeavyCrack = "rbxassetid://92846408037360",
	EpicFanfare = "rbxassetid://1844692556",
	LegendaryFanfare = "rbxassetid://1845411858",
	AbyssBoom = "rbxassetid://99881515803650",
}

local COLORS = {
	NightSkyTop = Color3.fromRGB(3, 5, 14),
	NightSkyMid = Color3.fromRGB(7, 12, 28),
	NightSkyHorizon = Color3.fromRGB(14, 22, 48),
	DarkStone = Color3.fromRGB(54, 64, 92),
	DarkStoneDeep = Color3.fromRGB(36, 44, 66),
	DarkRuneIdle = Color3.fromRGB(92, 114, 168),
	NightCloud = Color3.fromRGB(38, 52, 92),

	CommonSilver = Color3.fromRGB(205, 222, 250),
	CommonWhite = Color3.fromRGB(245, 250, 255),

	RareBlue = Color3.fromRGB(45, 158, 255),
	RareCyan = Color3.fromRGB(145, 228, 255),

	EpicRed = Color3.fromRGB(255, 38, 48),
	EpicOrange = Color3.fromRGB(255, 118, 24),
	EpicCore = Color3.fromRGB(255, 244, 214),

	GoldPure = Color3.fromRGB(255, 204, 52),
	GoldBright = Color3.fromRGB(255, 246, 185),
	GoldSkyTop = Color3.fromRGB(48, 28, 6),
	GoldSkyMid = Color3.fromRGB(128, 82, 14),
	GoldSkyHorizon = Color3.fromRGB(206, 146, 32),

	SecretBlack = Color3.fromRGB(6, 4, 8),
	SecretObsidian = Color3.fromRGB(10, 6, 12),
	BloodRed = Color3.fromRGB(228, 14, 36),
	BloodBright = Color3.fromRGB(255, 58, 72),
	BloodDark = Color3.fromRGB(96, 4, 16),
}

export type PillarNode = {
	Index: number,
	Angle: number,
	BasePos: Vector3,
	OutDir: Vector3,
	Pedestal: Part,
	LowerShaft: Part,
	UpperShaft: Part,
	JaggedCapA: Part,
	JaggedCapB: Part,
	RuneVein: Part,
	FloatingShard: Part,
	ShardBaseCF: CFrame,
	LowerBaseCF: CFrame,
	UpperBaseCF: CFrame,
	CapABaseCF: CFrame,
	CapBBaseCF: CFrame,
	VeinBaseCF: CFrame,
	LightBeam: Beam,
	PillarParticles: ParticleEmitter,
	CollapseDelay: number,
}

type CrystalNode = {
	Cluster: Model,
	Part: Part,
	Origin: Vector3,
	TargetPos: Vector3,
	BaseRot: CFrame,
	RotSpeed: number,
}

export type PlayOptions = {
	Hero: { [string]: any },
	Results: { { [string]: any } }?,
	IsSkipRequested: (() -> boolean)?,
	WaitForExit: (() -> boolean)?,
	OnRevealMoment: (() -> ())?,
	EditModelProvider: ((string) -> Model?)?,
	SnapshotTargetTime: number?,
}

-- Estado ativo unico da Camara (garante limpeza deterministica mesmo em chamadas seguidas ou Skip)
local activeRoot: Folder? = nil
local activeStepFn: ((number) -> ())? = nil
local activeConns: { RBXScriptConnection } = {}
local activeSounds: { Sound } = {}
local savedCamera: {
	Type: Enum.CameraType,
	CFrame: CFrame,
	Focus: CFrame,
	FieldOfView: number,
}? = nil
local savedLighting: {
	Ambient: Color3,
	OutdoorAmbient: Color3,
	Brightness: number,
	ClockTime: number,
	ExposureCompensation: number,
	ColorShift_Top: Color3,
	ColorShift_Bottom: Color3,
	FogEnd: number,
}? = nil
local savedPostFx: { { Inst: Instance, Enabled: boolean } } = {}
local savedAtmosphere: {
	Inst: Atmosphere,
	Density: number,
	Haze: number,
	Glare: number,
	Color: Color3,
	Decay: Color3,
}? = nil
local savedMusicVol: number? = nil
local musicCutActive = false

local function isLowQuality(): boolean
	-- Camara isolada no espaco sem custo de mapa: mantem densidade visual completa mesmo no Studio em modo Automatico
	return false
end

-- Pre-carrega texturas da camara e malhas 3D dos personagens em background para zero atraso na revelacao
if RunService:IsClient() then
	task.spawn(function()
		pcall(function()
			local assetsToPreload: { Instance } = {}
			for _, texId in pairs(EXTRA_TEX) do
				if texId:find("^rbxassetid://") then
					local d = Instance.new("Decal")
					d.Texture = texId
					table.insert(assetsToPreload, d)
				end
			end
			if #assetsToPreload > 0 then
				ContentProvider:PreloadAsync(assetsToPreload)
			end
		end)
	end)
end

local function qCount(n: number): number
	return if isLowQuality() then math.max(1, math.floor(n * 0.55)) else n
end

local function makePart(props: {
	Name: string,
	Size: Vector3,
	CFrame: CFrame,
	Color: Color3?,
	Material: Enum.Material?,
	Transparency: number?,
	Reflectance: number?,
	Shape: Enum.PartType?,
	Parent: Instance,
}): Part
	local p = Instance.new("Part")
	p.Name = props.Name
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.Massless = true
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Size = props.Size
	p.CFrame = props.CFrame
	if props.Shape then
		p.Shape = props.Shape
	end
	p.Color = props.Color or COLORS.DarkStone
	p.Material = props.Material or Enum.Material.Slate
	p.Transparency = props.Transparency or 0
	p.Reflectance = props.Reflectance or 0
	p.Parent = props.Parent
	return p
end

local function makeCarrier(parent: Instance, cf: CFrame, name: string?): Part
	return makePart({
		Name = name or "ChamberCarrier",
		Size = Vector3.new(0.2, 0.2, 0.2),
		CFrame = cf,
		Transparency = 1,
		Material = Enum.Material.SmoothPlastic,
		Parent = parent,
	})
end

local function makeSurfaceImage(
	parent: BasePart,
	face: Enum.NormalId,
	texture: string,
	color: Color3,
	brightness: number,
	transp: number,
	canvasRes: number?
): (SurfaceGui, ImageLabel)
	local sg = Instance.new("SurfaceGui")
	sg.Name = "ChamberGui_" .. face.Name
	sg.Face = face
	sg.SizingMode = Enum.SurfaceGuiSizingMode.FixedSize
	local res = canvasRes or 512
	sg.CanvasSize = Vector2.new(res, res)
	sg.LightInfluence = 0
	sg.Brightness = brightness
	sg.AlwaysOnTop = false
	sg.ClipsDescendants = true
	sg.Parent = parent

	local img = Instance.new("ImageLabel")
	img.Name = "Img"
	img.Size = UDim2.fromScale(1, 1)
	img.Position = UDim2.fromScale(0.5, 0.5)
	img.AnchorPoint = Vector2.new(0.5, 0.5)
	img.BackgroundTransparency = 1
	img.Image = texture
	img.ImageColor3 = color
	img.ImageTransparency = transp
	img.ScaleType = Enum.ScaleType.Fit
	img.Parent = sg
	return sg, img
end

local function playChamberSfx(soundId: string, volume: number, pitch: number, looped: boolean?): Sound?
	local s: Sound? = nil
	pcall(function()
		if not activeRoot then
			return
		end
		local snd = Instance.new("Sound")
		snd.Name = "ChamberSfx"
		snd.SoundId = soundId
		snd.Volume = volume
		snd.PlaybackSpeed = pitch
		snd.Looped = looped == true
		snd.SoundGroup = SoundService:FindFirstChild("Efeitos")
		snd.Parent = activeRoot
		snd:Play()
		table.insert(activeSounds, snd)
		s = snd
	end)
	return s
end

local function setMusicMultiplier(mult: number)
	pcall(function()
		local mGroup = SoundService:FindFirstChild("Musica")
		if mGroup and mGroup:IsA("SoundGroup") then
			if savedMusicVol == nil then
				savedMusicVol = mGroup.Volume
			end
			musicCutActive = true
			mGroup.Volume = (savedMusicVol or 0.5) * math.clamp(mult, 0, 1)
		end
	end)
end

local function restoreMusic()
	if not musicCutActive then
		return
	end
	musicCutActive = false
	pcall(function()
		if ClientSettings and ClientSettings.applySound then
			ClientSettings.applySound()
		else
			local mGroup = SoundService:FindFirstChild("Musica")
			if mGroup and mGroup:IsA("SoundGroup") and savedMusicVol ~= nil then
				mGroup.Volume = savedMusicVol
			end
		end
	end)
	savedMusicVol = nil
end

local function captureEnvironmentState()
	pcall(function()
		local cam = workspace.CurrentCamera
		if cam and not savedCamera then
			savedCamera = {
				Type = cam.CameraType,
				CFrame = cam.CFrame,
				Focus = cam.Focus,
				FieldOfView = cam.FieldOfView,
			}
		end
		if not savedLighting then
			savedLighting = {
				Ambient = Lighting.Ambient,
				OutdoorAmbient = Lighting.OutdoorAmbient,
				Brightness = Lighting.Brightness,
				ClockTime = Lighting.ClockTime,
				ExposureCompensation = Lighting.ExposureCompensation,
				ColorShift_Top = Lighting.ColorShift_Top,
				ColorShift_Bottom = Lighting.ColorShift_Bottom,
				FogEnd = Lighting.FogEnd,
			}
			table.clear(savedPostFx)
			for _, child in ipairs(Lighting:GetChildren()) do
				if child:IsA("PostEffect") and not child.Name:find("^_Chamber") then
					table.insert(savedPostFx, { Inst = child, Enabled = child.Enabled })
					child.Enabled = false
				end
			end
			local atmo = Lighting:FindFirstChildOfClass("Atmosphere")
			if atmo and not savedAtmosphere then
				savedAtmosphere = {
					Inst = atmo,
					Density = atmo.Density,
					Haze = atmo.Haze,
					Glare = atmo.Glare,
					Color = atmo.Color,
					Decay = atmo.Decay,
				}
			end
		end
		-- Zera a neblina atmosferica do mapa para o ceu estrelado, selo gigante e olho vermelho ficarem 100% nitidos!
		if savedAtmosphere and savedAtmosphere.Inst.Parent then
			savedAtmosphere.Inst.Density = 0
			savedAtmosphere.Inst.Haze = 0
			savedAtmosphere.Inst.Glare = 0
		end
		-- Luar prateado nitido sobre o santuario de pedra desde 0.00s, mantendo o domo de ceu estrelado (LightInfluence=0) bem escuro!
		Lighting.ClockTime = 0
		Lighting.Brightness = 0.96
		Lighting.Ambient = Color3.fromRGB(64, 78, 118)
		Lighting.OutdoorAmbient = Color3.fromRGB(52, 66, 104)
		Lighting.ExposureCompensation = 0.02
		Lighting.ColorShift_Top = Color3.fromRGB(145, 178, 238)
		Lighting.ColorShift_Bottom = Color3.fromRGB(24, 32, 58)
		Lighting.FogEnd = 100000
	end)
end

local function restoreEnvironmentState()
	pcall(function()
		for _, child in ipairs(Lighting:GetChildren()) do
			if child.Name:find("^_Chamber") then
				child:Destroy()
			end
		end
		if savedAtmosphere then
			if savedAtmosphere.Inst and savedAtmosphere.Inst.Parent then
				savedAtmosphere.Inst.Density = savedAtmosphere.Density
				savedAtmosphere.Inst.Haze = savedAtmosphere.Haze
				savedAtmosphere.Inst.Glare = savedAtmosphere.Glare
				savedAtmosphere.Inst.Color = savedAtmosphere.Color
				savedAtmosphere.Inst.Decay = savedAtmosphere.Decay
			end
			savedAtmosphere = nil
		end
		if savedLighting then
			Lighting.Ambient = savedLighting.Ambient
			Lighting.OutdoorAmbient = savedLighting.OutdoorAmbient
			Lighting.Brightness = savedLighting.Brightness
			Lighting.ClockTime = savedLighting.ClockTime
			Lighting.ExposureCompensation = savedLighting.ExposureCompensation
			Lighting.ColorShift_Top = savedLighting.ColorShift_Top
			Lighting.ColorShift_Bottom = savedLighting.ColorShift_Bottom
			Lighting.FogEnd = savedLighting.FogEnd
			savedLighting = nil
		end
		for _, entry in ipairs(savedPostFx) do
			if entry.Inst and entry.Inst.Parent then
				(entry.Inst :: PostEffect).Enabled = entry.Enabled
			end
		end
		table.clear(savedPostFx)

		local cam = workspace.CurrentCamera
		if cam and savedCamera then
			cam.FieldOfView = savedCamera.FieldOfView
			cam.CameraType = savedCamera.Type
			if savedCamera.Type == Enum.CameraType.Scriptable then
				cam.CFrame = savedCamera.CFrame
				cam.Focus = savedCamera.Focus
			end
			savedCamera = nil
		end
	end)
end

-- ============================================================================
-- RIG HEROICO DO PERSONAGEM REVELADO NO CENTRO DO CIRCULO MAGICO
-- ============================================================================
local JOINT_MAP: { [string]: string } = {
	Root = "LowerTorso",
	Waist = "UpperTorso",
	Neck = "Head",
	LeftShoulder = "LeftUpperArm",
	LeftElbow = "LeftLowerArm",
	LeftWrist = "LeftHand",
	RightShoulder = "RightUpperArm",
	RightElbow = "RightLowerArm",
	RightWrist = "RightHand",
	LeftHip = "LeftUpperLeg",
	LeftKnee = "LeftLowerLeg",
	LeftAnkle = "LeftFoot",
	RightHip = "RightUpperLeg",
	RightKnee = "RightLowerLeg",
	RightAnkle = "RightFoot",
}

local function measureBodyBounds(model: Model): (number, number)
	local auraFolder = model:FindFirstChild("AuraVfx")
	local mfFolder = model:FindFirstChild("Marineford3D")
	local minY = math.huge
	local maxY = -math.huge
	for _, d in ipairs(model:GetDescendants()) do
		if d:IsA("BasePart") and d.Transparency < 0.96 then
			if (not auraFolder or not d:IsDescendantOf(auraFolder)) and (not mfFolder or not d:IsDescendantOf(mfFolder)) then
				local cf = d.CFrame
				local half = d.Size * 0.5
				local extentY = math.abs(cf.RightVector.Y) * half.X
					+ math.abs(cf.UpVector.Y) * half.Y
					+ math.abs(cf.LookVector.Y) * half.Z
				minY = math.min(minY, cf.Position.Y - extentY)
				maxY = math.max(maxY, cf.Position.Y + extentY)
			end
		end
	end
	if minY == math.huge then
		local cf, sz = model:GetBoundingBox()
		return cf.Position.Y - sz.Y * 0.5, cf.Position.Y + sz.Y * 0.5
	end
	return minY, maxY
end

local function cloneHeroModel(hero: { [string]: any }, editProvider: ((string) -> Model?)?): Model?
	local charId = tostring(hero.CharacterId or "")
	local modelName = tostring(hero.ModelName or charId)
	if editProvider then
		return editProvider(modelName) or editProvider(charId)
	end
	local showcaseFolder = ReplicatedStorage:FindFirstChild("SummonShowcaseModels")
	if showcaseFolder then
		local tpl = showcaseFolder:FindFirstChild(charId) or showcaseFolder:FindFirstChild(modelName)
		if tpl and tpl:IsA("Model") then
			return tpl:Clone()
		end
	end
	local previews = ReplicatedStorage:FindFirstChild("CharacterPreviews")
	if previews then
		local tpl = previews:FindFirstChild(modelName) or previews:FindFirstChild(charId) or previews:FindFirstChild("Kaen")
		if tpl and tpl:IsA("Model") then
			return tpl:Clone()
		end
	end
	return nil
end

local function spawnRevealedHeroOnAltar(
	parent: Instance,
	hero: { [string]: any },
	floorTopY: number,
	editProvider: ((string) -> Model?)?,
	preStageHidden: boolean?
): (Model?, ((number) -> ())?, (() -> ())?)
	local model = cloneHeroModel(hero, editProvider)
	if not model then
		return nil, nil, nil
	end
	local finalName = "SummonedHero_" .. tostring(hero.CharacterId or "Hero")
	model.Name = if preStageHidden then ("_PrestageHero_" .. tostring(hero.CharacterId or "Hero")) else finalName

	local isLiveRuntime = RunService:IsRunning() and RunService:IsClient()
	local hrp = model:FindFirstChild("HumanoidRootPart")
	local hum = model:FindFirstChildOfClass("Humanoid")
	local useLiveIdle = isLiveRuntime and hrp ~= nil and hrp:IsA("BasePart") and hum ~= nil

	for _, d in ipairs(model:GetDescendants()) do
		if d:IsA("BasePart") then
			d.Anchored = if useLiveIdle then (d == hrp) else true
			d.CanCollide = false
			d.CanQuery = false
			d.CanTouch = false
		elseif d:IsA("Humanoid") then
			d.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
			d.AutoRotate = false
			pcall(function()
				d:SetStateEnabled(Enum.HumanoidStateType.FallingDown, false)
				d:SetStateEnabled(Enum.HumanoidStateType.Ragdoll, false)
			end)
		end
	end

	if hero.Variant then
		pcall(function()
			VariantController.Apply(model, tostring(hero.Variant), tostring(hero.CharacterId or model.Name))
		end)
	end

	-- Posiciona olhando para +Z (em direcao a camera frontal da camara)
	local spawnPos = Vector3.new(ORIGIN.X, floorTopY + 3.2, ORIGIN.Z)
	model:PivotTo(CFrame.new(spawnPos) * CFrame.Angles(0, math.rad(180), 0))
	model.Parent = parent

	local minY0, maxY0 = measureBodyBounds(model)
	local bodyH = math.max(2.0, maxY0 - minY0)
	local targetH = 6.2
	if bodyH > targetH * 1.15 or bodyH < targetH * 0.84 then
		pcall(function()
			model:ScaleTo(math.clamp(targetH / bodyH, 0.78, 1.14))
		end)
	end

	-- Prepara pose heroica viva
	local isIPose = (model:FindFirstChild("LeftArm_Mesh") ~= nil) or (model:FindFirstChild("Torso_Mesh") ~= nil)
	local motors: { [string]: { motor: Motor6D, baseC0: CFrame } } = {}
	local bones: { [string]: { bone: Bone, baseCF: CFrame } } = {}
	local boneCount = 0
	for _, d in ipairs(model:GetDescendants()) do
		if d:IsA("Motor6D") then
			local key = JOINT_MAP[d.Name] or (d.Part1 and d.Part1.Name)
			if key and not motors[key] then
				d.Transform = CFrame.identity
				motors[key] = { motor = d, baseC0 = d.C0 }
			end
		elseif d:IsA("Bone") then
			boneCount += 1
			if not bones[d.Name] then
				d.Transform = CFrame.identity
				bones[d.Name] = { bone = d, baseCF = d.CFrame }
			end
		end
	end
	local isSkinned = (boneCount >= 8) and (motors.LeftUpperArm == nil)
	local pose = Themes.Poses.Center_HeroPower

	local function setJoint(jName: string, delta: CFrame)
		if isSkinned then
			local b = bones[jName]
			if b and b.bone.Parent then
				b.bone.CFrame = b.baseCF * delta
			end
		else
			local m = motors[jName]
			if m and m.motor.Parent then
				m.motor.C0 = m.baseC0 * delta
			end
		end
	end

	local liveIdleTrack: AnimationTrack? = nil
	if useLiveIdle and hum then
		pcall(function()
			local animator = hum:FindFirstChildOfClass("Animator")
			if not animator then
				animator = Instance.new("Animator")
				animator.Parent = hum
			end
			local animFolder = model:FindFirstChild("Animations")
			local idleAnim = animFolder and animFolder:FindFirstChild("Idle")
			local animObj: Animation
			if idleAnim and idleAnim:IsA("Animation") and idleAnim.AnimationId ~= "" then
				animObj = idleAnim
			else
				animObj = Instance.new("Animation")
				animObj.Name = "_ChamberIdle"
				animObj.AnimationId = "rbxassetid://95978454415689"
				animObj.Parent = model
			end
			local track = animator:LoadAnimation(animObj)
			track.Looped = true
			track.Priority = Enum.AnimationPriority.Idle
			track:Play(0.15)
			liveIdleTrack = track
		end)
	end

	local function stepPose(t: number)
		if not model.Parent or liveIdleTrack ~= nil then
			return
		end
		local breath = math.sin(t * 2.3)
		local sway = math.sin(t * 1.15)
		local aL = if isIPose then CFrame.identity else CFrame.Angles(0, 0, math.rad(40))
		local aR = if isIPose then CFrame.identity else CFrame.Angles(0, 0, math.rad(-40))
		local armXScale = if isIPose then 0.78 else 1.0
		local legScale = if isIPose then 0.72 else 1.0

		local lt = pose.LowerTorso
		setJoint(
			"LowerTorso",
			CFrame.new(0, (lt and lt.Y or 0) + 0.04 * breath, 0)
				* CFrame.Angles(math.rad(lt and lt.RX or 0), math.rad((lt and lt.RY or 0) + 1.4 * sway), math.rad(0.6 * sway))
		)
		local ut = pose.UpperTorso
		setJoint("UpperTorso", CFrame.Angles(math.rad((ut and ut.RX or 0) + 2.0 * breath), math.rad((ut and ut.RY or 0) - 1.1 * sway), 0))
		local hd = pose.Head
		setJoint("Head", CFrame.Angles(math.rad((hd and hd.RX or 0) - 1.5 * breath), math.rad((hd and hd.RY or 0) + 2.0 * sway), 0))

		local la = pose.LeftUpperArm
		local ra = pose.RightUpperArm
		setJoint(
			"LeftUpperArm",
			CFrame.Angles(
				math.rad((la and la.RX or 0) * armXScale + 2.0 * breath),
				math.rad(la and la.RY or 0),
				math.rad((la and la.RZ or 0) - 1.6 * breath)
			) * aL
		)
		setJoint(
			"RightUpperArm",
			CFrame.Angles(
				math.rad((ra and ra.RX or 0) * armXScale - 2.0 * breath),
				math.rad(ra and ra.RY or 0),
				math.rad((ra and ra.RZ or 0) + 1.6 * breath)
			) * aR
		)
		local ll = pose.LeftUpperLeg
		local rl = pose.RightUpperLeg
		setJoint("LeftUpperLeg", CFrame.Angles(math.rad((ll and ll.RX or 0) * legScale), math.rad((ll and ll.RY or 0) * legScale), math.rad(ll and ll.RZ or 0)))
		setJoint("RightUpperLeg", CFrame.Angles(math.rad((rl and rl.RX or 0) * legScale), math.rad((rl and rl.RY or 0) * legScale), math.rad(rl and rl.RZ or 0)))
	end

	stepPose(0)
	local minY, _ = measureBodyBounds(model)
	local liftY = (floorTopY + 0.04) - minY
	local finalAltarPivot = model:GetPivot() + Vector3.new(0, liftY, 0)
	model:PivotTo(finalAltarPivot)

	-- Dispara preload assincrono das MeshParts e texturas para upload imediato na GPU
	if RunService:IsClient() then
		task.spawn(function()
			pcall(function()
				ContentProvider:PreloadAsync({ model })
			end)
		end)
	end

	if preStageHidden then
		local preFolder = Instance.new("Folder")
		preFolder.Name = "_PreloadStage"
		preFolder.Parent = parent
		model.Parent = preFolder
		model:PivotTo(finalAltarPivot - Vector3.new(0, 62, 0))

		local function revealOnAltar()
			if model.Parent then
				model.Name = finalName
				model.Parent = parent
				model:PivotTo(finalAltarPivot)
				stepPose(0)
			end
			if preFolder.Parent then
				preFolder:Destroy()
			end
		end
		return model, stepPose, revealOnAltar
	end

	return model, stepPose, function() end
end

-- ============================================================================
-- CONSTRUCAO COMPLETA DO SANTUARIO FLUTUANTE NO CEU NOTURNO
-- ============================================================================
local function buildSanctuaryScene(root: Folder)
	-- 1. DOMO ENORME DE CEU ESTRELADO NOTURNO (360 graus, escuro de proposito!)
	local skyFolder = Instance.new("Folder")
	skyFolder.Name = "StarryNightSky"
	skyFolder.Parent = root

	local skyPanels: { Part } = {}
	local skyGrads: { UIGradient } = {}
	local numPanels = 16
	local domeRadius = 115.0
	local panelW = (2 * math.pi * domeRadius / numPanels) + 3.0
	local panelH = 128.0

	for i = 1, numPanels do
		local ang = (i - 1) * (2 * math.pi / numPanels)
		local pos = ORIGIN + Vector3.new(math.sin(ang) * domeRadius, 24.0, -math.cos(ang) * domeRadius)
		local cf = CFrame.lookAt(pos, Vector3.new(ORIGIN.X, pos.Y, ORIGIN.Z))
		local p = makePart({
			Name = "NightSkyWall_" .. i,
			Size = Vector3.new(panelW, panelH, 1.0),
			CFrame = cf,
			Color = COLORS.NightSkyTop,
			Material = Enum.Material.SmoothPlastic,
			Parent = skyFolder,
		})
		table.insert(skyPanels, p)

		local sg = Instance.new("SurfaceGui")
		sg.Face = Enum.NormalId.Front
		sg.SizingMode = Enum.SurfaceGuiSizingMode.FixedSize
		sg.CanvasSize = Vector2.new(256, 512)
		sg.LightInfluence = 0
		sg.Brightness = 1.0
		sg.Parent = p

		local bg = Instance.new("Frame")
		bg.Size = UDim2.fromScale(1, 1)
		bg.BorderSizePixel = 0
		bg.BackgroundColor3 = Color3.new(1, 1, 1)
		bg.Parent = sg

		local grad = Instance.new("UIGradient")
		grad.Rotation = 90
		grad.Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0.00, COLORS.NightSkyTop),
			ColorSequenceKeypoint.new(0.55, COLORS.NightSkyMid),
			ColorSequenceKeypoint.new(0.88, COLORS.NightSkyHorizon),
			ColorSequenceKeypoint.new(1.00, COLORS.NightSkyTop),
		})
		grad.Parent = bg
		table.insert(skyGrads, grad)
	end

	local skyCap = makePart({
		Name = "NightSkyZenithCap",
		Size = Vector3.new(250, 2, 250),
		CFrame = CFrame.new(ORIGIN + Vector3.new(0, 86, 0)),
		Color = COLORS.NightSkyTop,
		Material = Enum.Material.SmoothPlastic,
		Parent = skyFolder,
	})

	-- Piso abissal OPACO (Transparency = 0 — regra anti Z-sorting!)
	local abyssFloor = makePart({
		Name = "AbyssOpaqueBase",
		Size = Vector3.new(260, 2, 260),
		CFrame = CFrame.new(ORIGIN + Vector3.new(0, -32, 0)),
		Color = Color3.fromRGB(4, 6, 14),
		Material = Enum.Material.SmoothPlastic,
		Transparency = 0,
		Parent = skyFolder,
	})

	-- Campo imenso de estrelas cintilantes no ceu noturno (~132 estrelas 3D + glints 4 pontas!)
	local starNodes: { { part: Part, baseTrans: number, speed: number, phase: number } } = {}
	local rng = Random.new(772026)
	local starCount = if isLowQuality() then 68 else 132
	for i = 1, starCount do
		local az = rng:NextNumber(0, math.pi * 2)
		local elev = rng:NextNumber(0.05, 1.32)
		local r = rng:NextNumber(74, 106)
		local pos = ORIGIN + Vector3.new(
			math.sin(az) * math.cos(elev) * r,
			3.5 + math.sin(elev) * 72.0,
			-math.cos(az) * math.cos(elev) * r
		)
		local sz = rng:NextNumber(0.28, 0.85)
		local starCol = if i % 4 == 0
			then Color3.fromRGB(165, 215, 255)
			elseif i % 6 == 0 then Color3.fromRGB(255, 232, 175)
			else Color3.fromRGB(245, 250, 255)
		local sp = makePart({
			Name = "Star_" .. i,
			Size = Vector3.new(sz, sz, sz),
			CFrame = CFrame.new(pos) * CFrame.Angles(math.rad(45), math.rad(i * 23), math.rad(45)),
			Color = starCol,
			Material = Enum.Material.Neon,
			Transparency = 0.08,
			Parent = skyFolder,
		})
		if i % 4 == 0 then
			local bb = Instance.new("BillboardGui")
			bb.Size = UDim2.fromScale(2.4, 2.4)
			bb.AlwaysOnTop = false
			bb.LightInfluence = 0
			bb.Brightness = 2.2
			bb.Parent = sp
			local fl = Instance.new("ImageLabel")
			fl.Size = UDim2.fromScale(1, 1)
			fl.BackgroundTransparency = 1
			fl.Image = ASSETS.StarFlare
			fl.ImageColor3 = starCol
			fl.ImageTransparency = 0.15
			fl.Parent = bb
		end
		table.insert(starNodes, {
			part = sp,
			baseTrans = rng:NextNumber(0.02, 0.28),
			speed = rng:NextNumber(1.8, 4.6),
			phase = rng:NextNumber(0, math.pi * 2),
		})
	end

	-- 2. MAR DE NUVENS EMBAIXO DO SANTUARIO FLUTUANTE (estritamente abaixo da ilha e fora do corredor da camera!)
	local cloudFolder = Instance.new("Folder")
	cloudFolder.Name = "CloudSeaBelow"
	cloudFolder.Parent = root

	local cloudEmitters: { ParticleEmitter } = {}
	local cloudSprites: { ImageLabel } = {}
	local cloudArcCount = 11
	for i = 1, cloudArcCount do
		-- Arco de -110 a +110 graus voltado para -Z (frente da camera), bem abaixo da plataforma (Y = -12..-17)
		local frac = (i - 1) / (cloudArcCount - 1)
		local ang = math.rad(-110 + frac * 220)
		local dist = if i % 2 == 0 then 28.0 else 42.0
		local cy = -12.5 - (i % 3) * 2.2
		local cCarrier = makeCarrier(
			cloudFolder,
			CFrame.new(ORIGIN + Vector3.new(math.sin(ang) * dist, cy, -math.cos(ang) * dist)),
			"CloudBank_" .. i
		)
		cCarrier.Size = Vector3.new(22, 2, 22)

		local ce = Instance.new("ParticleEmitter")
		ce.Name = "SeaCloudEmitter"
		ce.Texture = EXTRA_TEX.Smoke
		ce.Color = ColorSequence.new(COLORS.NightCloud, Color3.fromRGB(10, 14, 28))
		ce.Size = NumberSequence.new({
			NumberSequenceKeypoint.new(0.0, 9.0),
			NumberSequenceKeypoint.new(0.5, 14.5),
			NumberSequenceKeypoint.new(1.0, 18.0),
		})
		ce.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0.00, 1.00),
			NumberSequenceKeypoint.new(0.25, 0.42),
			NumberSequenceKeypoint.new(0.75, 0.48),
			NumberSequenceKeypoint.new(1.00, 1.00),
		})
		ce.Lifetime = NumberRange.new(5.0, 7.5)
		ce.Rate = if isLowQuality() then 3 else 6
		ce.Speed = NumberRange.new(0.4, 1.2)
		ce.SpreadAngle = Vector2.new(180, 6)
		ce.RotSpeed = NumberRange.new(-8, 8)
		ce.Rotation = NumberRange.new(0, 360)
		ce.LightEmission = 0.16
		ce.LightInfluence = 0.28
		ce.ZOffset = -3
		ce.Parent = cCarrier
		ce:Emit(qCount(6))
		table.insert(cloudEmitters, ce)
	end

	-- 3. PLATAFORMA DE PEDRA FLUTUANTE + CIRCULO MAGICO NO CHAO
	local sanctuaryFolder = Instance.new("Folder")
	sanctuaryFolder.Name = "FloatingSanctuary"
	sanctuaryFolder.Parent = root

	-- Massa rochosa invertida sob a ilha flutuante + rochas levitando
	local underTiers = {
		{ y = -1.2, w = 29.0, h = 1.8 },
		{ y = -3.1, w = 22.5, h = 2.4 },
		{ y = -5.6, w = 15.0, h = 3.0 },
		{ y = -8.4, w = 8.2, h = 3.2 },
	}
	local islandStones: { Part } = {}
	for idx, ut in ipairs(underTiers) do
		local rock = makePart({
			Name = "FloatingIslandUnder_" .. idx,
			Size = Vector3.new(ut.w, ut.h, ut.w),
			CFrame = CFrame.new(ORIGIN + Vector3.new(0, ut.y, 0)) * CFrame.Angles(0, math.rad(idx * 22.5), 0),
			Color = COLORS.DarkStoneDeep,
			Material = Enum.Material.Rock,
			Transparency = 0,
			Parent = sanctuaryFolder,
		})
		table.insert(islandStones, rock)
	end

	local floatingPebbles: { { part: Part, baseCF: CFrame, phase: number } } = {}
	for i = 1, 14 do
		local a = (i / 14) * math.pi * 2
		local r = 16.2 + (i % 3) * 2.8
		local py = -1.8 - (i % 4) * 1.4
		local pCF = CFrame.new(ORIGIN + Vector3.new(math.cos(a) * r, py, math.sin(a) * r))
			* CFrame.Angles(math.rad(i * 19), math.rad(i * 37), math.rad(i * 13))
		local peb = makePart({
			Name = "FloatingRockShard_" .. i,
			Size = Vector3.new(1.4 + (i % 3) * 0.7, 0.9 + (i % 2) * 0.6, 1.3 + (i % 3) * 0.5),
			CFrame = pCF,
			Color = COLORS.DarkStone,
			Material = Enum.Material.Slate,
			Parent = sanctuaryFolder,
		})
		table.insert(islandStones, peb)
		table.insert(floatingPebbles, { part = peb, baseCF = pCF, phase = i * 0.7 })
	end

	-- Piso principal OPACO de pedra esculpida (Transparency = 0!)
	local floorTopY = ORIGIN.Y + 0.5
	local altarMain = makePart({
		Name = "AltarStonePlatform",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(1.0, 31.0, 31.0),
		CFrame = CFrame.new(ORIGIN + Vector3.new(0, 0.0, 0)) * CFrame.Angles(0, 0, math.rad(90)),
		Color = COLORS.DarkStone,
		Material = Enum.Material.Slate,
		Transparency = 0,
		Parent = sanctuaryFolder,
	})
	table.insert(islandStones, altarMain)

	local altarInner = makePart({
		Name = "AltarInnerDais",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(0.28, 22.0, 22.0),
		CFrame = CFrame.new(ORIGIN + Vector3.new(0, 0.42, 0)) * CFrame.Angles(0, 0, math.rad(90)),
		Color = Color3.fromRGB(44, 54, 80),
		Material = Enum.Material.Slate,
		Transparency = 0,
		Parent = sanctuaryFolder,
	})
	table.insert(islandStones, altarInner)
	floorTopY = ORIGIN.Y + 0.56

	-- Rede de Veios Runicos radiais + ramificacoes diagonais ACIMA da pedra (viram vermelho-sangue vivo no Secreto!)
	local floorVeins: { Part } = {}
	for i = 1, 12 do
		local a = (i - 1) * (2 * math.pi / 12)
		local vCF = CFrame.new(ORIGIN.X + math.cos(a) * 9.8, floorTopY + 0.025, ORIGIN.Z + math.sin(a) * 9.8)
			* CFrame.Angles(0, -a, 0)
		local vein = makePart({
			Name = "AltarRuneVein_" .. i,
			Size = Vector3.new(10.2, 0.05, 0.34),
			CFrame = vCF,
			Color = COLORS.DarkRuneIdle,
			Material = Enum.Material.SmoothPlastic,
			Parent = sanctuaryFolder,
		})
		table.insert(floorVeins, vein)

		-- Ramificacao irregular em forquilha como veios rachados na rocha!
		local bAng = a + (if i % 2 == 0 then 0.36 else -0.36)
		local bPos = Vector3.new(ORIGIN.X + math.cos(a) * 11.4, floorTopY + 0.025, ORIGIN.Z + math.sin(a) * 11.4)
		local branch = makePart({
			Name = "AltarBranchVein_" .. i,
			Size = Vector3.new(3.8, 0.05, 0.22),
			CFrame = CFrame.new(bPos) * CFrame.Angles(0, -bAng, 0),
			Color = COLORS.DarkRuneIdle,
			Material = Enum.Material.SmoothPlastic,
			Parent = sanctuaryFolder,
		})
		table.insert(floorVeins, branch)
	end

	-- CIRCULO MAGICO NO CHAO (2 aneis giratorios independentes sob controle de brilho/cor!)
	local outerCirclePlate = makePart({
		Name = "MagicCircleOuter",
		Size = Vector3.new(19.5, 0.04, 19.5),
		CFrame = CFrame.new(ORIGIN.X, floorTopY + 0.03, ORIGIN.Z),
		Transparency = 1,
		Material = Enum.Material.SmoothPlastic,
		Parent = sanctuaryFolder,
	})
	local outerGui, outerCircleImg = makeSurfaceImage(
		outerCirclePlate,
		Enum.NormalId.Top,
		ASSETS.CelestialSeal,
		COLORS.CommonSilver,
		1.55,
		0.30,
		1024
	)

	local innerCirclePlate = makePart({
		Name = "MagicCircleInner",
		Size = Vector3.new(11.8, 0.04, 11.8),
		CFrame = CFrame.new(ORIGIN.X, floorTopY + 0.05, ORIGIN.Z),
		Transparency = 1,
		Material = Enum.Material.SmoothPlastic,
		Parent = sanctuaryFolder,
	})
	local innerGui, innerCircleImg = makeSurfaceImage(
		innerCirclePlate,
		Enum.NormalId.Top,
		ASSETS.CelestialSeal,
		COLORS.CommonWhite,
		1.75,
		0.32,
		512
	)

	-- Luz central no chao do circulo + luar zenital revelando os pilares quebrados desde 0.00s!
	local altarCoreCarrier = makeCarrier(sanctuaryFolder, CFrame.new(ORIGIN.X, floorTopY + 1.2, ORIGIN.Z), "AltarLightCore")
	local altarLight = Instance.new("PointLight")
	altarLight.Name = "MagicCircleLight"
	altarLight.Color = COLORS.CommonSilver
	altarLight.Brightness = 1.75
	altarLight.Range = 46
	altarLight.Shadows = false
	altarLight.Parent = altarCoreCarrier

	local moonCarrier = makeCarrier(sanctuaryFolder, CFrame.new(ORIGIN + Vector3.new(0, 21.0, 11.0)), "SanctuaryMoonLight")
	local moonLight = Instance.new("PointLight")
	moonLight.Name = "MoonRimLight"
	moonLight.Color = Color3.fromRGB(185, 212, 255)
	moonLight.Brightness = 1.45
	moonLight.Range = 58
	moonLight.Shadows = false
	moonLight.Parent = moonCarrier

	-- 4. 8 PILARES QUEBRADOS CERCANDO A PLATAFORMA (articulados para virar ouro no Lendario e DESABAR no Secreto!)
	local pillarsFolder = Instance.new("Folder")
	pillarsFolder.Name = "BrokenPillars"
	pillarsFolder.Parent = sanctuaryFolder

	local pillars: { PillarNode } = {}
	local pillarAnglesDeg = { 24, 64, 112, 154, 206, 248, 296, 336 }
	local pillarHeights = { 9.2, 12.4, 10.6, 13.5, 13.2, 10.8, 12.2, 8.8 }

	for idx, deg in ipairs(pillarAnglesDeg) do
		local rad = math.rad(deg)
		local pRadius = 13.8
		local basePos = Vector3.new(ORIGIN.X + math.sin(rad) * pRadius, floorTopY - 0.1, ORIGIN.Z - math.cos(rad) * pRadius)
		local outDir = Vector3.new(math.sin(rad), 0, -math.cos(rad)).Unit
		local faceCenterYaw = math.atan2(-outDir.X, -outDir.Z)
		local totalH = pillarHeights[idx]
		local lowerH = totalH * 0.52
		local upperH = totalH * 0.48

		local ped = makePart({
			Name = "PillarPedestal_" .. idx,
			Size = Vector3.new(2.7, 1.1, 2.7),
			CFrame = CFrame.new(basePos + Vector3.new(0, 0.55, 0)) * CFrame.Angles(0, faceCenterYaw, 0),
			Color = COLORS.DarkStoneDeep,
			Material = Enum.Material.Slate,
			Parent = pillarsFolder,
		})

		local lowerCF = CFrame.new(basePos + Vector3.new(0, 1.1 + lowerH * 0.5, 0)) * CFrame.Angles(0, faceCenterYaw, 0)
		local lower = makePart({
			Name = "PillarLower_" .. idx,
			Size = Vector3.new(1.95, lowerH, 1.95),
			CFrame = lowerCF,
			Color = COLORS.DarkStone,
			Material = Enum.Material.Slate,
			Parent = pillarsFolder,
		})

		local upperCF = CFrame.new(basePos + Vector3.new(0, 1.1 + lowerH + upperH * 0.5, 0))
			* CFrame.Angles(math.rad((idx % 2 == 0 and 1.8 or -1.8)), faceCenterYaw, math.rad((idx % 3 - 1) * 1.5))
		local upper = makePart({
			Name = "PillarUpper_" .. idx,
			Size = Vector3.new(1.85, upperH, 1.85),
			CFrame = upperCF,
			Color = COLORS.DarkStone,
			Material = Enum.Material.Slate,
			Parent = pillarsFolder,
		})

		-- Topo quebrado irregular (2 blocos angulados simulando fratura antiga de ruina!)
		local topY = 1.1 + totalH
		local capACF = CFrame.new(basePos + Vector3.new(0.28, topY + 0.35, -0.18))
			* CFrame.Angles(math.rad(18), faceCenterYaw, math.rad(-22))
		local capA = makePart({
			Name = "PillarFractureA_" .. idx,
			Size = Vector3.new(1.15, 1.15, 1.35),
			CFrame = capACF,
			Color = COLORS.DarkStone,
			Material = Enum.Material.Slate,
			Parent = pillarsFolder,
		})
		local capBCF = CFrame.new(basePos + Vector3.new(-0.36, topY + 0.12, 0.24))
			* CFrame.Angles(math.rad(-14), faceCenterYaw, math.rad(25))
		local capB = makePart({
			Name = "PillarFractureB_" .. idx,
			Size = Vector3.new(1.05, 0.85, 1.15),
			CFrame = capBCF,
			Color = COLORS.DarkStoneDeep,
			Material = Enum.Material.Slate,
			Parent = pillarsFolder,
		})

		-- Veio vertical voltado para o centro do altar
		local veinCF = CFrame.new(basePos - outDir * 0.96 + Vector3.new(0, 1.1 + totalH * 0.46, 0))
			* CFrame.Angles(0, faceCenterYaw, 0)
		local vein = makePart({
			Name = "PillarRuneVein_" .. idx,
			Size = Vector3.new(0.24, totalH * 0.82, 0.14),
			CFrame = veinCF,
			Color = COLORS.DarkRuneIdle,
			Material = Enum.Material.SmoothPlastic,
			Parent = pillarsFolder,
		})

		-- Fragmento de pedra quebrada flutuando acima da ruina do pilar
		local shardCF = CFrame.new(basePos + Vector3.new(0, topY + 1.85, 0))
			* CFrame.Angles(math.rad(32), math.rad(idx * 47), math.rad(24))
		local shard = makePart({
			Name = "PillarFloatingRubble_" .. idx,
			Size = Vector3.new(0.85, 0.85, 0.85),
			CFrame = shardCF,
			Color = COLORS.DarkStone,
			Material = Enum.Material.Slate,
			Parent = pillarsFolder,
		})

		-- Coluna de Luz vertical no topo do pilar (Raro = Azul, Lendario = Ouro!)
		local beamHolder = makeCarrier(pillarsFolder, CFrame.new(basePos + Vector3.new(0, topY + 0.2, 0)), "PillarBeamNode_" .. idx)
		local a0 = Instance.new("Attachment")
		a0.Position = Vector3.new(0, 0, 0)
		a0.Parent = beamHolder
		local a1 = Instance.new("Attachment")
		a1.Position = Vector3.new(0, 56.0, 0)
		a1.Parent = beamHolder

		local colBeam = Instance.new("Beam")
		colBeam.Name = "PillarLightColumn"
		colBeam.Attachment0 = a0
		colBeam.Attachment1 = a1
		colBeam.Texture = ASSETS.PillarGlow
		colBeam.TextureMode = Enum.TextureMode.Stretch
		colBeam.TextureSpeed = 0.8
		colBeam.Width0 = 0
		colBeam.Width1 = 0
		colBeam.LightEmission = 1
		colBeam.LightInfluence = 0
		colBeam.FaceCamera = true
		colBeam.Color = ColorSequence.new(COLORS.RareBlue, COLORS.RareCyan)
		colBeam.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0.00, 0.15),
			NumberSequenceKeypoint.new(0.35, 0.08),
			NumberSequenceKeypoint.new(0.85, 0.55),
			NumberSequenceKeypoint.new(1.00, 1.00),
		})
		colBeam.Enabled = false
		colBeam.Parent = beamHolder

		local pEmit = Instance.new("ParticleEmitter")
		pEmit.Name = "PillarRisingMotes"
		pEmit.Texture = ASSETS.StarFlare
		pEmit.Color = ColorSequence.new(COLORS.RareCyan, COLORS.RareBlue)
		pEmit.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.55), NumberSequenceKeypoint.new(1, 0.05) })
		pEmit.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.05), NumberSequenceKeypoint.new(1, 1) })
		pEmit.Lifetime = NumberRange.new(0.8, 1.5)
		pEmit.Rate = if isLowQuality() then 10 else 20
		pEmit.Speed = NumberRange.new(10, 22)
		pEmit.SpreadAngle = Vector2.new(14, 14)
		pEmit.LightEmission = 1
		pEmit.Enabled = false
		pEmit.Parent = beamHolder

		table.insert(pillars, {
			Index = idx,
			Angle = rad,
			BasePos = basePos,
			OutDir = outDir,
			Pedestal = ped,
			LowerShaft = lower,
			UpperShaft = upper,
			JaggedCapA = capA,
			JaggedCapB = capB,
			RuneVein = vein,
			FloatingShard = shard,
			ShardBaseCF = shardCF,
			LowerBaseCF = lowerCF,
			UpperBaseCF = upperCF,
			CapABaseCF = capACF,
			CapBBaseCF = capBCF,
			VeinBaseCF = veinCF,
			LightBeam = colBeam,
			PillarParticles = pEmit,
			CollapseDelay = (idx % 4) * 0.045,
		})
	end

	return {
		SkyPanels = skyPanels,
		SkyGrads = skyGrads,
		SkyCap = skyCap,
		AbyssFloor = abyssFloor,
		StarNodes = starNodes,
		CloudEmitters = cloudEmitters,
		CloudSprites = cloudSprites,
		IslandStones = islandStones,
		FloatingPebbles = floatingPebbles,
		AltarMain = altarMain,
		AltarInner = altarInner,
		FloorTopY = floorTopY,
		FloorVeins = floorVeins,
		OuterCirclePlate = outerCirclePlate,
		OuterCircleGui = outerGui,
		OuterCircleImg = outerCircleImg,
		InnerCirclePlate = innerCirclePlate,
		InnerCircleGui = innerGui,
		InnerCircleImg = innerCircleImg,
		AltarCoreCarrier = altarCoreCarrier,
		AltarLight = altarLight,
		MoonLight = moonLight,
		Pillars = pillars,
	}
end

-- ============================================================================
-- HELPERS DE EFEITOS ESPECIAIS DAS RARIDADES (CRISTAIS, FOGO, SELO GIGANTE, OLHO VERMELHO)
-- ============================================================================
local function createFallingStar(root: Folder, startPos: Vector3)
	local carrier = makeCarrier(root, CFrame.new(startPos), "FallingStarMeteor")

	local coreVisual = makePart({
		Name = "StarCore",
		Size = Vector3.new(1.35, 1.35, 1.35),
		CFrame = CFrame.new(startPos) * CFrame.Angles(math.rad(45), math.rad(45), 0),
		Color = COLORS.CommonWhite,
		Material = Enum.Material.Neon,
		Parent = root,
	})

	local flarePlate = makeCarrier(root, CFrame.new(startPos), "StarFlareBillboard")
	local bb = Instance.new("BillboardGui")
	bb.Size = UDim2.fromScale(6.8, 6.8)
	bb.AlwaysOnTop = false
	bb.LightInfluence = 0
	bb.Brightness = 2.6
	bb.Parent = flarePlate
	local flareImg = Instance.new("ImageLabel")
	flareImg.Size = UDim2.fromScale(1, 1)
	flareImg.BackgroundTransparency = 1
	flareImg.Image = ASSETS.StarFlare
	flareImg.ImageColor3 = COLORS.CommonWhite
	flareImg.Parent = bb

	local light = Instance.new("PointLight")
	light.Color = COLORS.CommonSilver
	light.Brightness = 4.5
	light.Range = 42
	light.Shadows = false
	light.Parent = carrier

	local a0 = Instance.new("Attachment")
	a0.Position = Vector3.new(-0.85, 0, 0)
	a0.Parent = carrier
	local a1 = Instance.new("Attachment")
	a1.Position = Vector3.new(0.85, 0, 0)
	a1.Parent = carrier

	local cometTrail = Instance.new("Trail")
	cometTrail.Attachment0 = a0
	cometTrail.Attachment1 = a1
	cometTrail.Texture = EXTRA_TEX.Trail
	cometTrail.Color = ColorSequence.new(COLORS.CommonWhite, Color3.fromRGB(120, 185, 255))
	cometTrail.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0.0, 0.0),
		NumberSequenceKeypoint.new(0.5, 0.22),
		NumberSequenceKeypoint.new(1.0, 1.0),
	})
	cometTrail.WidthScale = NumberSequence.new({
		NumberSequenceKeypoint.new(0.0, 1.5),
		NumberSequenceKeypoint.new(1.0, 0.05),
	})
	cometTrail.Lifetime = 0.42
	cometTrail.LightEmission = 1
	cometTrail.FaceCamera = true
	cometTrail.Parent = carrier

	local tailSparks = Instance.new("ParticleEmitter")
	tailSparks.Texture = ASSETS.StarFlare
	tailSparks.Color = ColorSequence.new(COLORS.CommonWhite, COLORS.RareCyan)
	tailSparks.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.85), NumberSequenceKeypoint.new(1, 0.05) })
	tailSparks.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0), NumberSequenceKeypoint.new(1, 1) })
	tailSparks.Lifetime = NumberRange.new(0.25, 0.55)
	tailSparks.Rate = if isLowQuality() then 45 else 95
	tailSparks.Speed = NumberRange.new(4, 14)
	tailSparks.SpreadAngle = Vector2.new(65, 65)
	tailSparks.LightEmission = 1
	tailSparks.Parent = carrier

	return {
		Carrier = carrier,
		CoreVisual = coreVisual,
		FlarePlate = flarePlate,
		FlareGui = bb,
		FlareImg = flareImg,
		Light = light,
		Trail = cometTrail,
		Sparks = tailSparks,
		SetPos = function(pos: Vector3, lookAtPos: Vector3, rotT: number)
			local cf = CFrame.lookAt(pos, lookAtPos)
			carrier.CFrame = cf
			flarePlate.CFrame = cf
			coreVisual.CFrame = CFrame.new(pos) * CFrame.Angles(rotT * 4.2, rotT * 5.6, rotT * 3.1)
		end,
	}
end

-- Cristais azuis 3D pontiagudos quando a estrela se abre no Raro (em arco de coroa atras/lados, deixando a frente do personagem 100% livre!)
local function spawnRareBlueCrystals(root: Folder, center: Vector3): { CrystalNode }
	local crystals: { CrystalNode } = {}
	local count = 12
	for i = 1, count do
		-- Arco de -140 a +140 graus voltado para -Z (laterais e fundo do altar; corredor +Z da camera fica 100% limpo!)
		local frac = (i - 1) / (count - 1)
		local yaw = math.rad(-135 + frac * 270)
		local radius = if i % 2 == 0 then 6.4 else 8.4
		local heightLift = if i % 2 == 0 then 1.55 else 2.85
		local targetPos = center + Vector3.new(math.sin(yaw) * radius, heightLift, -math.cos(yaw) * radius)
		local outDir = (targetPos - (center - Vector3.new(0, 1.5, 0))).Unit
		local baseRot = CFrame.lookAt(Vector3.zero, outDir) * CFrame.Angles(math.rad(-68), 0, 0)

		local cluster = Instance.new("Model")
		cluster.Name = "RareBlueCrystalCluster_" .. i
		cluster.Parent = root

		local col = if i % 2 == 0 then COLORS.RareCyan else COLORS.RareBlue
		local bodyLen = 1.65 + (i % 3) * 0.45
		local w = 0.44
		local shard = makePart({
			Name = "RareBlueCrystal_" .. i,
			Size = Vector3.new(w, bodyLen, w),
			CFrame = CFrame.new(center) * baseRot,
			Color = col,
			Material = Enum.Material.Neon,
			Transparency = 0.06,
			Parent = cluster,
		})
		cluster.PrimaryPart = shard
		-- Mantem ponteiro direto na raiz no indice 1 para inspecao imediata
		if i == 1 then
			local marker = makeCarrier(root, CFrame.new(targetPos), "RareBlueCrystal_1")
			local _ = marker
		end

		-- Duas pontas piramidais lapidadas (topo e base do cristal!)
		for _, sgn in ipairs({ 1, -1 }) do
			local tipLen = 0.95
			for half = 1, 2 do
				local wp = Instance.new("WedgePart")
				wp.Name = "CrystalTip"
				wp.Anchored = true
				wp.CanCollide = false
				wp.CanQuery = false
				wp.CanTouch = false
				wp.CastShadow = false
				wp.Size = Vector3.new(w, tipLen, w * 0.5)
				local flipY = if half == 1 then 0 else math.pi
				local flipZ = if sgn == 1 then 0 else math.pi
				wp.CFrame = shard.CFrame
					* CFrame.new(0, sgn * (bodyLen * 0.5 + tipLen * 0.5), 0)
					* CFrame.Angles(0, flipY, flipZ)
					* CFrame.new(0, 0, -w * 0.25)
				wp.Color = COLORS.CommonWhite:Lerp(col, 0.45)
				wp.Material = Enum.Material.Neon
				wp.Transparency = 0.04
				wp.Parent = cluster
			end
		end

		table.insert(crystals, {
			Cluster = cluster,
			Part = shard,
			Origin = center,
			TargetPos = targetPos,
			BaseRot = baseRot,
			RotSpeed = (if i % 2 == 0 then 1.8 else -1.8),
		})
	end
	return crystals
end

-- Explosao de Fogo Volumetrico de 4 Camadas no Epico!
local function emitEpicFireExplosion(root: Folder, center: Vector3): { ParticleEmitter }
	local carrier = makeCarrier(root, CFrame.new(center), "EpicFireExplosion")

	-- Camada 1: Nucleo Incandescente (ZOffset = 2)
	local core = Instance.new("ParticleEmitter")
	core.Texture = EXTRA_TEX.Fire
	core.ZOffset = 2
	core.LightEmission = 1
	core.Color = ColorSequence.new(COLORS.EpicCore, COLORS.EpicOrange)
	core.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0.0, 2.5),
		NumberSequenceKeypoint.new(0.4, 7.2),
		NumberSequenceKeypoint.new(1.0, 0.8),
	})
	core.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0), NumberSequenceKeypoint.new(0.65, 0.2), NumberSequenceKeypoint.new(1, 1) })
	core.Lifetime = NumberRange.new(0.32, 0.58)
	core.Speed = NumberRange.new(16, 38)
	core.SpreadAngle = Vector2.new(180, 120)
	core.Acceleration = Vector3.new(0, 18, 0)
	core.Rate = if isLowQuality() then 24 else 48
	core.Parent = carrier
	core:Emit(qCount(38))

	-- Camada 2: Corpo da Chama Vermelha/Laranja (ZOffset = 1)
	local flames = Instance.new("ParticleEmitter")
	flames.Texture = ASSETS.FlameGlow
	flames.ZOffset = 1
	flames.LightEmission = 0.82
	flames.Color = ColorSequence.new(COLORS.EpicRed, Color3.fromRGB(168, 12, 18))
	flames.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0.0, 3.8),
		NumberSequenceKeypoint.new(0.45, 10.4),
		NumberSequenceKeypoint.new(1.0, 1.5),
	})
	flames.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.06), NumberSequenceKeypoint.new(0.6, 0.28), NumberSequenceKeypoint.new(1, 1) })
	flames.Lifetime = NumberRange.new(0.45, 0.85)
	flames.Speed = NumberRange.new(14, 34)
	flames.SpreadAngle = Vector2.new(180, 140)
	flames.RotSpeed = NumberRange.new(-140, 140)
	flames.Acceleration = Vector3.new(0, 22, 0)
	flames.Rate = if isLowQuality() then 28 else 56
	flames.Parent = carrier
	flames:Emit(qCount(46))

	-- Camada 3: Fumaca Piroclastica Escura (ZOffset = -1, LightEmission = 0)
	local smoke = Instance.new("ParticleEmitter")
	smoke.Texture = EXTRA_TEX.Smoke
	smoke.ZOffset = -1
	smoke.LightEmission = 0
	smoke.Color = ColorSequence.new(Color3.fromRGB(32, 18, 20), Color3.fromRGB(10, 8, 12))
	smoke.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 4.5), NumberSequenceKeypoint.new(1, 14.5) })
	smoke.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.34), NumberSequenceKeypoint.new(0.7, 0.55), NumberSequenceKeypoint.new(1, 1) })
	smoke.Lifetime = NumberRange.new(0.75, 1.35)
	smoke.Speed = NumberRange.new(10, 24)
	smoke.SpreadAngle = Vector2.new(180, 120)
	smoke.Drag = 1.6
	smoke.Rate = 0
	smoke.Parent = carrier
	smoke:Emit(qCount(28))

	-- Camada 4: Brasas Esticadas VelocityParallel
	local sparks = Instance.new("ParticleEmitter")
	sparks.Texture = EXTRA_TEX.Streak
	sparks.Orientation = Enum.ParticleOrientation.VelocityParallel
	sparks.ZOffset = 2
	sparks.LightEmission = 1
	sparks.Color = ColorSequence.new(COLORS.EpicCore, COLORS.EpicRed)
	sparks.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.65), NumberSequenceKeypoint.new(1, 0.05) })
	sparks.Squash = NumberSequence.new(1.8, 3.0)
	sparks.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0), NumberSequenceKeypoint.new(1, 1) })
	sparks.Lifetime = NumberRange.new(0.35, 0.78)
	sparks.Speed = NumberRange.new(28, 68)
	sparks.SpreadAngle = Vector2.new(180, 180)
	sparks.Drag = 2.4
	sparks.Rate = if isLowQuality() then 20 else 42
	sparks.Parent = carrier
	sparks:Emit(qCount(64))

	return { core, flames, sparks }
end

-- Selo Gigante nas Nuvens / Ceu no Lendario (e inicio do Secreto!)
local function createGiantCloudSeal(root: Folder)
	local skySealPlate = makePart({
		Name = "LegendaryGiantCloudSeal",
		Size = Vector3.new(2.0, 0.1, 2.0),
		CFrame = CFrame.new(ORIGIN + Vector3.new(0, 31.0, -22.0)) * CFrame.Angles(math.rad(62), 0, 0),
		Transparency = 1,
		Material = Enum.Material.SmoothPlastic,
		Parent = root,
	})
	local _, skySealImg = makeSurfaceImage(skySealPlate, Enum.NormalId.Bottom, ASSETS.CelestialSeal, COLORS.GoldBright, 2.8, 1.0, 1024)
	local _, skySealBack = makeSurfaceImage(skySealPlate, Enum.NormalId.Top, ASSETS.CelestialSeal, COLORS.GoldBright, 2.8, 1.0, 1024)

	local lowerCloudSealPlate = makePart({
		Name = "LegendaryLowerCloudSeal",
		Size = Vector3.new(2.0, 0.1, 2.0),
		CFrame = CFrame.new(ORIGIN + Vector3.new(0, -3.4, 0)),
		Transparency = 1,
		Material = Enum.Material.SmoothPlastic,
		Parent = root,
	})
	local _, lowerSealImg = makeSurfaceImage(lowerCloudSealPlate, Enum.NormalId.Top, ASSETS.CelestialSeal, COLORS.GoldPure, 2.2, 1.0, 1024)

	return {
		SkyPlate = skySealPlate,
		SkyImg = skySealImg,
		SkyBack = skySealBack,
		LowerPlate = lowerCloudSealPlate,
		LowerImg = lowerSealImg,
		SetState = function(scaleAlpha: number, color: Color3, transp: number, spinRad: number)
			local skyDiam = math.max(1.0, 78.0 * scaleAlpha)
			local lowDiam = math.max(1.0, 64.0 * scaleAlpha)
			skySealPlate.Size = Vector3.new(skyDiam, 0.1, skyDiam)
			skySealPlate.CFrame = CFrame.new(ORIGIN + Vector3.new(0, 31.0, -22.0))
				* CFrame.Angles(math.rad(62), 0, 0)
				* CFrame.Angles(0, spinRad, 0)
			skySealImg.ImageColor3 = color
			skySealBack.ImageColor3 = color
			skySealImg.ImageTransparency = transp
			skySealBack.ImageTransparency = transp

			lowerCloudSealPlate.Size = Vector3.new(lowDiam, 0.1, lowDiam)
			lowerCloudSealPlate.CFrame = CFrame.new(ORIGIN + Vector3.new(0, -3.4, 0)) * CFrame.Angles(0, -spinRad * 0.7, 0)
			lowerSealImg.ImageColor3 = color
			lowerSealImg.ImageTransparency = math.clamp(transp + 0.14, 0, 1)
		end,
	}
end

-- Rachaduras Vermelho-Sangue Rasgando o Ceu Escuro no Secreto!
local function createSecretSkyCracks(root: Folder): { Part }
	local crackFolder = Instance.new("Folder")
	crackFolder.Name = "SecretSkyFissures"
	crackFolder.Parent = root

	local crackParts: { Part } = {}
	local bolts = {
		-- Fenda esquerda rasgando o ceu
		{ Vector3.new(-36, 31, -28), Vector3.new(-25, 25, -28), 0.42 },
		{ Vector3.new(-25, 25, -28), Vector3.new(-19, 27, -27.5), 0.34 },
		{ Vector3.new(-19, 27, -27.5), Vector3.new(-12, 21, -27), 0.38 },
		{ Vector3.new(-25, 25, -28), Vector3.new(-31, 15, -28), 0.24 },
		{ Vector3.new(-31, 15, -28), Vector3.new(-24, 9, -27.5), 0.20 },
		-- Fenda direita rasgando o ceu
		{ Vector3.new(37, 30, -28), Vector3.new(26, 23, -28), 0.42 },
		{ Vector3.new(26, 23, -28), Vector3.new(19, 25, -27.5), 0.34 },
		{ Vector3.new(19, 25, -27.5), Vector3.new(12, 20, -27), 0.38 },
		{ Vector3.new(26, 23, -28), Vector3.new(32, 13, -28), 0.24 },
		{ Vector3.new(32, 13, -28), Vector3.new(25, 7, -27.5), 0.20 },
		-- Fendas superiores acima do Olho Vermelho
		{ Vector3.new(-14, 36, -28.5), Vector3.new(-6, 29, -28), 0.30 },
		{ Vector3.new(-6, 29, -28), Vector3.new(-2, 25.5, -27.5), 0.24 },
		{ Vector3.new(15, 35, -28.5), Vector3.new(7, 28.5, -28), 0.30 },
		{ Vector3.new(7, 28.5, -28), Vector3.new(2, 25.5, -27.5), 0.24 },
	}
	for idx, seg in ipairs(bolts) do
		local p0 = ORIGIN + seg[1]
		local p1 = ORIGIN + seg[2]
		local thick = seg[3]
		local len = (p1 - p0).Magnitude + 0.18
		local mid = (p0 + p1) * 0.5
		local cf = CFrame.lookAt(mid, p1)

		local outer = makePart({
			Name = "SkyBloodFissure_" .. idx,
			Size = Vector3.new(thick * 2.1, thick * 2.1, len),
			CFrame = cf,
			Color = COLORS.BloodRed,
			Material = Enum.Material.Neon,
			Transparency = 1,
			Parent = crackFolder,
		})
		local core = makePart({
			Name = "SkyBloodFissureCore_" .. idx,
			Size = Vector3.new(thick * 0.65, thick * 0.65, len),
			CFrame = cf,
			Color = Color3.fromRGB(255, 205, 210),
			Material = Enum.Material.Neon,
			Transparency = 1,
			Parent = crackFolder,
		})
		table.insert(crackParts, outer)
		table.insert(crackParts, core)
	end
	return crackParts
end

-- OLHO VERMELHO COLOSSAL QUE SE ABRE NO CEU ANTES DA REVELACAO DO SECRETO!
local function createSecretColossalRedEye(root: Folder)
	local eyeCenter = ORIGIN + Vector3.new(0, 17.5, -26.0)
	local lookTarget = ORIGIN + Vector3.new(0, 4.0, 22.0)
	local eyeCF = CFrame.lookAt(eyeCenter, lookTarget)

	local eyeFolder = Instance.new("Folder")
	eyeFolder.Name = "SecretColossalRedEye"
	eyeFolder.Parent = root

	local halfW = 19.0
	local maxArchH = 7.6
	local segCount = 12
	local upperSegs: { Part } = {}
	local lowerSegs: { Part } = {}

	for i = 1, segCount do
		local upSeg = makePart({
			Name = "UpperEyelidSeg_" .. i,
			Size = Vector3.new(3.6, 0.55, 0.35),
			CFrame = eyeCF,
			Color = COLORS.BloodBright,
			Material = Enum.Material.Neon,
			Transparency = 1,
			Parent = eyeFolder,
		})
		table.insert(upperSegs, upSeg)

		local loSeg = makePart({
			Name = "LowerEyelidSeg_" .. i,
			Size = Vector3.new(3.6, 0.55, 0.35),
			CFrame = eyeCF,
			Color = COLORS.BloodBright,
			Material = Enum.Material.Neon,
			Transparency = 1,
			Parent = eyeFolder,
		})
		table.insert(lowerSegs, loSeg)
	end

	-- Esclera e Iris Carmesim Brilhante + Pupila Vertical Abissal Preta!
	local irisPlate = makePart({
		Name = "RedEyeIris",
		Size = Vector3.new(36.0, 0.2, 0.1),
		CFrame = eyeCF,
		Transparency = 1,
		Material = Enum.Material.SmoothPlastic,
		Parent = root,
	})
	local irisGui = Instance.new("SurfaceGui")
	irisGui.Face = Enum.NormalId.Front
	irisGui.SizingMode = Enum.SurfaceGuiSizingMode.FixedSize
	irisGui.CanvasSize = Vector2.new(1024, 512)
	irisGui.LightInfluence = 0
	irisGui.Brightness = 3.4
	irisGui.ClipsDescendants = true
	irisGui.Enabled = false
	irisGui.Parent = irisPlate

	-- Brilho escarlate da esclera em formato de olho
	local scleraGlow = Instance.new("ImageLabel")
	scleraGlow.Size = UDim2.fromScale(0.96, 1.25)
	scleraGlow.Position = UDim2.fromScale(0.5, 0.5)
	scleraGlow.AnchorPoint = Vector2.new(0.5, 0.5)
	scleraGlow.BackgroundTransparency = 1
	scleraGlow.Image = ASSETS.GlowFalloff
	scleraGlow.ImageColor3 = COLORS.BloodRed
	scleraGlow.ImageTransparency = 0.04
	scleraGlow.Parent = irisGui

	-- Iris amaldicoada concentrica
	local irisRing = Instance.new("ImageLabel")
	irisRing.Size = UDim2.fromOffset(390, 390)
	irisRing.Position = UDim2.fromScale(0.5, 0.5)
	irisRing.AnchorPoint = Vector2.new(0.5, 0.5)
	irisRing.BackgroundTransparency = 1
	irisRing.Image = ASSETS.CelestialSeal
	irisRing.ImageColor3 = Color3.fromRGB(255, 84, 92)
	irisRing.Parent = irisGui

	local irisOuterRing = Instance.new("Frame")
	irisOuterRing.Size = UDim2.fromOffset(408, 408)
	irisOuterRing.Position = UDim2.fromScale(0.5, 0.5)
	irisOuterRing.AnchorPoint = Vector2.new(0.5, 0.5)
	irisOuterRing.BackgroundTransparency = 1
	irisOuterRing.Parent = irisGui
	do
		local rc = Instance.new("UICorner")
		rc.CornerRadius = UDim.new(0.5, 0)
		rc.Parent = irisOuterRing
		local rst = Instance.new("UIStroke")
		rst.Thickness = 8
		rst.Color = Color3.fromRGB(255, 185, 190)
		rst.Transparency = 0.08
		rst.Parent = irisOuterRing
	end

	-- Fenda vertical preta da pupila (contrai ao encarar o jogador!)
	local pupilRim = Instance.new("Frame")
	pupilRim.Size = UDim2.fromOffset(86, 350)
	pupilRim.Position = UDim2.fromScale(0.5, 0.5)
	pupilRim.AnchorPoint = Vector2.new(0.5, 0.5)
	pupilRim.BackgroundColor3 = Color3.fromRGB(255, 224, 224)
	pupilRim.BorderSizePixel = 0
	pupilRim.Parent = irisGui
	do
		local c = Instance.new("UICorner")
		c.CornerRadius = UDim.new(0.5, 0)
		c.Parent = pupilRim
	end

	local pupilCore = Instance.new("Frame")
	pupilCore.Size = UDim2.fromOffset(68, 336)
	pupilCore.Position = UDim2.fromScale(0.5, 0.5)
	pupilCore.AnchorPoint = Vector2.new(0.5, 0.5)
	pupilCore.BackgroundColor3 = Color3.fromRGB(3, 0, 2)
	pupilCore.BorderSizePixel = 0
	pupilCore.Parent = irisGui
	do
		local c = Instance.new("UICorner")
		c.CornerRadius = UDim.new(0.5, 0)
		c.Parent = pupilCore
	end

	-- Feixe de olhar escarlate descendo do Olho ate o Circulo Magico!
	local gazeHolder = makeCarrier(eyeFolder, eyeCF, "GazeBeamHolder")
	local attEyeCenter = Instance.new("Attachment")
	attEyeCenter.Position = Vector3.zero
	attEyeCenter.Parent = gazeHolder
	local attGazeTarget = Instance.new("Attachment")
	attGazeTarget.WorldPosition = ORIGIN + Vector3.new(0, 0.8, 0)
	attGazeTarget.Parent = gazeHolder

	local gazeBeam = Instance.new("Beam")
	gazeBeam.Attachment0 = attEyeCenter
	gazeBeam.Attachment1 = attGazeTarget
	gazeBeam.Texture = ASSETS.PillarGlow
	gazeBeam.TextureSpeed = 1.4
	gazeBeam.Color = ColorSequence.new(COLORS.BloodRed, COLORS.BloodDark)
	gazeBeam.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0.0, 0.52),
		NumberSequenceKeypoint.new(0.6, 0.74),
		NumberSequenceKeypoint.new(1.0, 0.94),
	})
	gazeBeam.Width0 = 12.0
	gazeBeam.Width1 = 18.0
	gazeBeam.LightEmission = 1
	gazeBeam.FaceCamera = true
	gazeBeam.Enabled = false
	gazeBeam.Parent = gazeHolder

	return {
		Holder = gazeHolder,
		IrisPlate = irisPlate,
		IrisGui = irisGui,
		SetOpen = function(openAlpha: number, pupilContract: number, t: number)
			local on = openAlpha > 0.005
			irisGui.Enabled = on
			gazeBeam.Enabled = openAlpha > 0.35

			for i = 1, segCount do
				local u0 = (i - 1) / segCount
				local u1 = i / segCount
				local x0 = -halfW + (2 * halfW) * u0
				local x1 = -halfW + (2 * halfW) * u1
				local y0 = math.sin(u0 * math.pi) * maxArchH * openAlpha
				local y1 = math.sin(u1 * math.pi) * maxArchH * openAlpha
				local midX = (x0 + x1) * 0.5
				local midY = (y0 + y1) * 0.5
				local dx = x1 - x0
				local dy = y1 - y0
				local segLen = math.sqrt(dx * dx + dy * dy) + 0.25
				local angZ = math.atan2(dy, dx)

				local upPart = upperSegs[i]
				upPart.Transparency = if on then 0.02 else 1
				upPart.Size = Vector3.new(segLen, 0.52, 0.35)
				upPart.CFrame = eyeCF * CFrame.new(midX, midY, -0.08) * CFrame.Angles(0, 0, angZ)

				local loPart = lowerSegs[i]
				loPart.Transparency = if on then 0.02 else 1
				loPart.Size = Vector3.new(segLen, 0.52, 0.35)
				loPart.CFrame = eyeCF * CFrame.new(midX, -midY, -0.08) * CFrame.Angles(0, 0, -angZ)
			end

			if not on then
				return
			end
			irisPlate.Size = Vector3.new(35.0, math.max(0.3, (maxArchH * 1.92) * openAlpha), 0.1)
			irisRing.Rotation = (t * 28.0) % 360

			local slitW = math.floor(82 - 58 * math.clamp(pupilContract, 0, 1))
			pupilRim.Size = UDim2.fromOffset(slitW + 14, 346)
			pupilCore.Size = UDim2.fromOffset(slitW, 332)
		end,
	}
end

-- ============================================================================
-- EXECUCAO SINCRONA / CINEMATOGRAFICA DA CAMARA DE INVOCACAO
-- ============================================================================
function SummonChamber.Close()
	activeStepFn = nil
	for _, conn in ipairs(activeConns) do
		if conn.Connected then
			conn:Disconnect()
		end
	end
	table.clear(activeConns)

	for _, snd in ipairs(activeSounds) do
		pcall(function()
			if snd.Parent then
				snd:Stop()
				snd:Destroy()
			end
		end)
	end
	table.clear(activeSounds)

	if activeRoot then
		activeRoot:Destroy()
		activeRoot = nil
	end
	local stray = workspace:FindFirstChild("_SummonChamber")
	if stray then
		stray:Destroy()
	end

	restoreMusic()
	restoreEnvironmentState()
end

function SummonChamber.IsOpen(): boolean
	return activeRoot ~= nil and activeRoot.Parent ~= nil
end

function SummonChamber.Play(opts: PlayOptions)
	SummonChamber.Close()

	local hero = opts.Hero
	if not hero then
		return
	end
	local rarity = tostring(hero.Rarity or "Comum")
	local isShiny = hero.Variant ~= nil

	captureEnvironmentState()

	local root = Instance.new("Folder")
	root.Name = "_SummonChamber"
	root.Parent = workspace
	activeRoot = root

	-- Pos-processamento dedicado da Camara (Threshold alto para brilhar apenas Neon/particulas e nunca estourar pele/roupa do personagem!)
	local chamberBloom = Instance.new("BloomEffect")
	chamberBloom.Name = "_ChamberBloom"
	chamberBloom.Intensity = 0.22
	chamberBloom.Size = 18
	chamberBloom.Threshold = 2.45
	chamberBloom.Parent = Lighting

	local chamberCC = Instance.new("ColorCorrectionEffect")
	chamberCC.Name = "_ChamberCC"
	chamberCC.Brightness = 0
	chamberCC.Contrast = 0.08
	chamberCC.Saturation = 0.06
	chamberCC.TintColor = Color3.new(1, 1, 1)
	chamberCC.Parent = Lighting

	local scene = buildSanctuaryScene(root)
	local floorTopY = scene.FloorTopY
	local impactCenter = Vector3.new(ORIGIN.X, floorTopY + 1.05, ORIGIN.Z)
	local starStartPos = ORIGIN + Vector3.new(13.5, 25.5, -14.0)
	local starObj = createFallingStar(root, starStartPos)
	local giantSeal = createGiantCloudSeal(root)
	local skyCracks = createSecretSkyCracks(root)
	local redEye = createSecretColossalRedEye(root)

	-- Duracoes ageis por raridade (ritmo cinematografico sem espera morta):
	--   Carga universal: 0.00s..0.55s (queda da estrela) + 0.55s..0.88s (crava e gira circulo)
	local T_IMPACT = 0.55
	local T_CHARGE_END = 0.88
	local T_REVEAL = if rarity == "Secreto"
		then 4.85
		elseif rarity == "Lendario" then 3.35
		elseif rarity == "Epico" then 2.45
		elseif rarity == "Raro" then 1.78
		else 1.18
	local HOLD_AFTER_REVEAL = if rarity == "Secreto"
		then 2.15
		elseif rarity == "Lendario" or isShiny then 1.85
		elseif rarity == "Epico" then 1.55
		else 1.30
	local TOTAL_DURATION = T_REVEAL + HOLD_AFTER_REVEAL

	-- Pre-instancia o personagem 3D oculto sob a ilha opaca ja em t=0.00s para upload imediato de MeshParts/Texturas na GPU!
	local preStagedModel, preStagedStepPose, revealPreStagedNow =
		spawnRevealedHeroOnAltar(root, hero, floorTopY, opts.EditModelProvider, true)

	-- Estado dinamico frame a frame
	local elapsed = 0.0
	local circleAngle = 0.0
	local circleSpinSpeed = 0.45
	local trauma = 0.0

	local firedImpact = false
	local firedBranchA = false
	local firedBranchB = false
	local firedBranchC = false
	local firedBranchD = false
	local firedReveal = false

	local chargeHumSnd: Sound? = nil
	local rareCrystals: { CrystalNode } = {}
	local epicFireEmitters: { ParticleEmitter } = {}
	local goldRainEmitter: ParticleEmitter? = nil
	local revealedHeroModel: Model? = preStagedModel
	local stepRevealedPose: ((number) -> ())? = preStagedStepPose

	-- Funcoes auxiliares para tingir o ceu, nuvens, circulo e pilares
	local function tintSky(topCol: Color3, midCol: Color3, horCol: Color3)
		scene.SkyCap.Color = topCol
		local seq = ColorSequence.new({
			ColorSequenceKeypoint.new(0.00, topCol),
			ColorSequenceKeypoint.new(0.55, midCol),
			ColorSequenceKeypoint.new(0.88, horCol),
			ColorSequenceKeypoint.new(1.00, topCol),
		})
		for _, g in ipairs(scene.SkyGrads) do
			g.Color = seq
		end
	end

	local function tintClouds(colA: Color3, colB: Color3, lightEm: number)
		local seq = ColorSequence.new(colA, colB)
		for _, ce in ipairs(scene.CloudEmitters) do
			ce.Color = seq
			ce.LightEmission = lightEm
		end
		for _, sp in ipairs(scene.CloudSprites) do
			sp.ImageColor3 = colA
		end
	end

	local function paintCircleAndVeins(circleCol: Color3, veinCol: Color3, veinNeon: boolean, circleAlpha: number, brightness: number)
		scene.OuterCircleImg.ImageColor3 = circleCol
		scene.InnerCircleImg.ImageColor3 = circleCol:Lerp(Color3.new(1, 1, 1), 0.32)
		scene.OuterCircleImg.ImageTransparency = 1 - circleAlpha
		scene.InnerCircleImg.ImageTransparency = math.clamp(1 - circleAlpha * 0.95, 0, 1)
		scene.OuterCircleGui.Brightness = brightness
		scene.InnerCircleGui.Brightness = brightness + 0.3
		for _, v in ipairs(scene.FloorVeins) do
			v.Color = veinCol
			v.Material = if veinNeon then Enum.Material.Neon else Enum.Material.SmoothPlastic
		end
	end

	local function paintPillars(stoneCol: Color3, stoneMat: Enum.Material, reflectance: number, veinCol: Color3, veinNeon: boolean)
		for _, p in ipairs(scene.Pillars) do
			for _, part in ipairs({ p.Pedestal, p.LowerShaft, p.UpperShaft, p.JaggedCapA, p.JaggedCapB, p.FloatingShard }) do
				part.Color = stoneCol
				part.Material = stoneMat
				part.Reflectance = reflectance
			end
			p.RuneVein.Color = veinCol
			p.RuneVein.Material = if veinNeon then Enum.Material.Neon else Enum.Material.SmoothPlastic
		end
	end

	local function setPillarBeams(enabled: boolean, col0: Color3, col1: Color3, width: number)
		local seq = ColorSequence.new(col0, col1)
		for _, p in ipairs(scene.Pillars) do
			p.LightBeam.Enabled = enabled
			p.PillarParticles.Enabled = enabled
			if enabled then
				p.LightBeam.Color = seq
				p.LightBeam.Width0 = width
				p.LightBeam.Width1 = width * 1.35
				p.PillarParticles.Color = seq
			end
		end
	end

	-- Inicia o som da estrela despencando do ceu!
	playChamberSfx(SFX_IDS.StarFall, 0.62, 0.78)
	playChamberSfx(SFX_IDS.Shimmer, 0.45, 1.10)

	local function stepChamber(dt: number)
		local speedMult = if opts.SnapshotTargetTime ~= nil then 1.0 else 0.65
		local stepDt = math.clamp(dt, 0.0001, 0.25) * speedMult
		elapsed += stepDt
		trauma = math.max(0, trauma - stepDt * 1.45)

		-- Cintilacao das estrelas do ceu noturno
		for _, st in ipairs(scene.StarNodes) do
			if st.part.Parent then
				st.part.Transparency = math.clamp(st.baseTrans + 0.32 * math.sin(elapsed * st.speed + st.phase), 0, 0.95)
			end
		end

		-- Flutuacao das pedras sob a ilha e acima dos pilares (com tremor extra no Epico/Secreto!)
		local platformJitter = Vector3.zero
		if rarity == "Epico" and elapsed >= 1.30 and elapsed < T_REVEAL then
			local jAmp = 0.22
			platformJitter = Vector3.new(
				math.noise(elapsed * 42, 1.3, 0) * jAmp,
				math.noise(elapsed * 42, 5.7, 0) * jAmp * 0.7,
				math.noise(elapsed * 42, 9.1, 0) * jAmp
			)
		end
		for _, peb in ipairs(scene.FloatingPebbles) do
			if peb.part.Parent then
				local bob = math.sin(elapsed * 1.7 + peb.phase) * 0.42
				peb.part.CFrame = peb.baseCF + Vector3.new(0, bob, 0) + platformJitter * 1.8
			end
		end
		for _, p in ipairs(scene.Pillars) do
			if not (rarity == "Secreto" and elapsed >= 3.05) and p.FloatingShard.Parent then
				local bob = math.sin(elapsed * 2.1 + p.Index) * 0.36
				p.FloatingShard.CFrame = p.ShardBaseCF * CFrame.Angles(0, elapsed * 0.8, 0) + Vector3.new(0, bob, 0) + platformJitter * 1.5
			end
		end

		-- Rotacao progressiva do Circulo Magico no chao
		circleAngle += circleSpinSpeed * stepDt
		scene.OuterCirclePlate.CFrame = CFrame.new(ORIGIN.X, floorTopY + 0.03, ORIGIN.Z) * CFrame.Angles(0, circleAngle, 0)
		scene.InnerCirclePlate.CFrame = CFrame.new(ORIGIN.X, floorTopY + 0.05, ORIGIN.Z) * CFrame.Angles(0, -circleAngle * 1.65, 0)

		-- ====================================================================
		-- FASE 1: CARGA UNIVERSAL (0.00s a 0.88s) — ESTRELA DESPENCA E CRAVA NO CIRCULO
		-- ====================================================================
		local camPos = ORIGIN + Vector3.new(0, 8.5, 28.0)
		local camLook = ORIGIN + Vector3.new(0, 3.0, 0)
		local camFov = 54.0

		if elapsed < T_IMPACT then
			local u = math.clamp(elapsed / T_IMPACT, 0, 1)
			local easeIn = u ^ 1.80
			local curStarPos = starStartPos:Lerp(impactCenter, easeIn)
			starObj.SetPos(curStarPos, impactCenter, elapsed)

			-- Camera enquadra desde 0.00s TANTO o santuario/circulo/pilares iluminados pelo luar QUANTO a estrela despencando do ceu!
			camPos = (ORIGIN + Vector3.new(-5.5, 8.8, 29.5)):Lerp(ORIGIN + Vector3.new(0, 6.6, 24.5), u)
			camLook = (ORIGIN + Vector3.new(2.2, 5.8, -2.0)):Lerp(impactCenter + Vector3.new(0, 1.0, 0), u)
			camFov = 58.0 - 5.0 * u

		elseif elapsed < T_CHARGE_END then
			if not firedImpact then
				firedImpact = true
				starObj.SetPos(impactCenter, impactCenter + Vector3.new(0, -1, 0), elapsed)
				starObj.Trail.Enabled = false
				starObj.Sparks:Emit(qCount(45))
				starObj.Sparks.Rate = 36
				playChamberSfx(SFX_IDS.StarImpact, 0.72, 1.05)
				chargeHumSnd = playChamberSfx(SFX_IDS.CircleHum, 0.45, 0.92, true)
				trauma = 0.55
			end
			local cProg = math.clamp((elapsed - T_IMPACT) / (T_CHARGE_END - T_IMPACT), 0, 1)
			circleSpinSpeed = 0.7 + cProg * 2.6
			paintCircleAndVeins(COLORS.CommonSilver, COLORS.CommonSilver, true, 0.68 + cProg * 0.30, 1.85 + cProg * 1.15)
			scene.AltarLight.Color = COLORS.CommonSilver
			scene.AltarLight.Brightness = 2.4 + cProg * 2.6
			starObj.SetPos(impactCenter + Vector3.new(0, math.sin(elapsed * 9.0) * 0.12, 0), impactCenter + Vector3.new(0, 1, 0), elapsed)

			camPos = ORIGIN + Vector3.new(math.sin(cProg * 0.6) * 2.4, 6.4 - cProg * 1.2, 24.5 - cProg * 3.5)
			camLook = impactCenter + Vector3.new(0, 0.6, 0)
			camFov = 52.0 - cProg * 4.0

		-- ====================================================================
		-- FASE 2: PROGRESSAO ESPECIFICA DE CADA RARIDADE (0.88s ate T_REVEAL)
		-- ====================================================================
		elseif elapsed < T_REVEAL then
			if rarity == "Comum" then
				local p = math.clamp((elapsed - T_CHARGE_END) / (T_REVEAL - T_CHARGE_END), 0, 1)
				circleSpinSpeed = 3.2 + p * 3.0
				paintCircleAndVeins(COLORS.CommonWhite, COLORS.CommonSilver, true, 0.98, 2.8 + p * 1.2)
				scene.AltarLight.Brightness = 4.6 + p * 2.4
				starObj.CoreVisual.Size = Vector3.new(1, 1, 1) * (1.35 + p * 0.95)
				camPos = ORIGIN + Vector3.new(0, 4.8 - p * 1.0, 21.0 - p * 5.2)
				camLook = impactCenter + Vector3.new(0, 1.1, 0)
				camFov = 48.0 - p * 6.0

			elseif rarity == "Raro" then
				-- RARO: Energia fica azul, colunas de luz azul sobem dos pilares e a estrela abre com cristais azuis!
				local p = math.clamp((elapsed - T_CHARGE_END) / (T_REVEAL - T_CHARGE_END), 0, 1)
				if not firedBranchA then
					firedBranchA = true
					playChamberSfx(SFX_IDS.Shimmer, 0.65, 1.25)
					paintCircleAndVeins(COLORS.RareBlue, COLORS.RareBlue, true, 1.0, 3.0)
					paintPillars(COLORS.DarkStone, Enum.Material.Slate, 0, COLORS.RareBlue, true)
					tintClouds(Color3.fromRGB(32, 92, 185), COLORS.NightCloud, 0.28)
					scene.AltarLight.Color = COLORS.RareBlue
					scene.MoonLight.Color = COLORS.RareCyan
					starObj.CoreVisual.Color = COLORS.RareCyan
					starObj.FlareImg.ImageColor3 = COLORS.RareBlue
					starObj.Light.Color = COLORS.RareBlue
				end
				if elapsed >= 1.05 and not firedBranchB then
					firedBranchB = true
					playChamberSfx(SFX_IDS.Crack, 0.55, 1.32)
					setPillarBeams(true, COLORS.RareCyan, COLORS.RareBlue, 2.9)
					trauma = 0.35
				end
				if elapsed >= 1.42 and not firedBranchC then
					firedBranchC = true
					playChamberSfx(SFX_IDS.CrystalBurst, 0.72, 1.15)
					rareCrystals = spawnRareBlueCrystals(root, impactCenter + Vector3.new(0, 0.5, 0))
					starObj.CoreVisual.Transparency = 1
					starObj.FlareGui.Enabled = false
					trauma = 0.48
				end
				circleSpinSpeed = 3.4 + p * 3.8
				scene.AltarLight.Brightness = 4.2 + p * 2.0
				chamberBloom.Intensity = 0.44 + p * 0.16
				camPos = ORIGIN + Vector3.new(math.sin(p * 1.1) * 4.5, 6.2 - p * 2.0, 23.5 - p * 6.5)
				camLook = impactCenter + Vector3.new(0, 1.8, 0)
				camFov = 50.0 - p * 8.0

			elseif rarity == "Epico" then
				-- EPICO: Passa pelo azul -> plataforma treme -> energia vira vermelha -> estrela racha com luz vermelha -> explode em fogo!
				if not firedBranchA then
					firedBranchA = true
					-- 0.88s..1.30s: Passa pelo azul (fake-out Raro!)
					paintCircleAndVeins(COLORS.RareBlue, COLORS.RareBlue, true, 0.96, 2.8)
					paintPillars(COLORS.DarkStone, Enum.Material.Slate, 0, COLORS.RareBlue, true)
					setPillarBeams(true, COLORS.RareCyan, COLORS.RareBlue, 2.2)
					scene.AltarLight.Color = COLORS.RareBlue
					starObj.CoreVisual.Color = COLORS.RareCyan
					starObj.FlareImg.ImageColor3 = COLORS.RareBlue
					starObj.Light.Color = COLORS.RareBlue
				end
				if elapsed >= 1.30 and not firedBranchB then
					firedBranchB = true
					-- Plataforma treme e a energia vira VERMELHA!
					playChamberSfx(SFX_IDS.HeavyCrack, 0.68, 0.95)
					setPillarBeams(true, COLORS.EpicOrange, COLORS.EpicRed, 2.8)
					paintCircleAndVeins(COLORS.EpicRed, COLORS.EpicRed, true, 1.0, 3.4)
					paintPillars(COLORS.DarkStone, Enum.Material.Slate, 0, COLORS.EpicRed, true)
					tintClouds(Color3.fromRGB(165, 30, 36), Color3.fromRGB(36, 12, 18), 0.32)
					scene.AltarLight.Color = COLORS.EpicRed
					scene.AltarLight.Brightness = 6.5
					scene.MoonLight.Color = COLORS.EpicOrange
					starObj.CoreVisual.Color = COLORS.EpicRed
					starObj.FlareImg.ImageColor3 = COLORS.EpicRed
					starObj.Light.Color = COLORS.EpicRed
					trauma = 0.72

					-- Estrela racha com fissuras de luz vermelha!
					for c = 1, 6 do
						local ang = (c / 6) * math.pi * 2
						local dir = Vector3.new(math.cos(ang), 0.35 * ((c % 3) - 1), math.sin(ang)).Unit
						local a0 = Instance.new("Attachment")
						a0.Position = Vector3.zero
						a0.Parent = starObj.Carrier
						local a1 = Instance.new("Attachment")
						a1.Position = dir * 4.8
						a1.Parent = starObj.Carrier
						local fissure = Instance.new("Beam")
						fissure.Attachment0 = a0
						fissure.Attachment1 = a1
						fissure.Texture = EXTRA_TEX.Streak
						fissure.Color = ColorSequence.new(COLORS.EpicCore, COLORS.EpicRed)
						fissure.Width0 = 0.65
						fissure.Width1 = 0.05
						fissure.CurveSize0 = 1.2
						fissure.LightEmission = 1
						fissure.FaceCamera = true
						fissure.Parent = starObj.Carrier
					end
				end
				if elapsed >= 2.08 and not firedBranchC then
					firedBranchC = true
					-- Explode em Fogo Volumetrico!
					playChamberSfx(SFX_IDS.StarImpact, 0.85, 0.85)
					playChamberSfx(SFX_IDS.EpicFanfare, 0.72, 1.0)
					epicFireEmitters = emitEpicFireExplosion(root, impactCenter)
					starObj.CoreVisual.Transparency = 1
					starObj.FlareGui.Enabled = false
					trauma = 0.95
					chamberBloom.Intensity = 0.62
				end
				local epP = math.clamp((elapsed - T_CHARGE_END) / (T_REVEAL - T_CHARGE_END), 0, 1)
				circleSpinSpeed = 3.5 + epP * 5.2
				if elapsed >= 1.30 and elapsed < 2.08 then
					trauma = math.max(trauma, 0.32)
					starObj.CoreVisual.Size = Vector3.new(1, 1, 1) * (1.5 + math.sin(elapsed * 38) * 0.25)
				end
				camPos = ORIGIN + Vector3.new(math.sin(epP * 1.6) * 5.2, 5.8 - epP * 1.8, 22.5 - epP * 6.0)
				camLook = impactCenter + Vector3.new(0, 1.4, 0)
				camFov = 50.0 - epP * 8.0

			elseif rarity == "Lendario" or rarity == "Secreto" then
				-- LENDARIO (e fase inicial identica do SECRETO!):
				-- 0.88s..1.40s: Passa rapido pelo azul/vermelho
				-- 1.40s..1.80s: SILENCIO ABSOLUTO!
				-- 1.80s..2.55s: O ceu inteiro vira dourado, um selo gigante se desenha nas nuvens e os pilares viram OURO!
				if not firedBranchA then
					firedBranchA = true
					paintCircleAndVeins(COLORS.RareBlue, COLORS.RareBlue, true, 0.96, 2.7)
					scene.AltarLight.Color = COLORS.RareBlue
				end
				if elapsed >= 1.14 and elapsed < 1.40 then
					paintCircleAndVeins(COLORS.EpicRed, COLORS.EpicRed, true, 1.0, 3.1)
					scene.AltarLight.Color = COLORS.EpicRed
					starObj.CoreVisual.Color = COLORS.EpicRed
					starObj.FlareImg.ImageColor3 = COLORS.EpicRed
				end

				-- 1.40s: SILENCIO!
				if elapsed >= 1.40 and not firedBranchB then
					firedBranchB = true
					if chargeHumSnd and chargeHumSnd.Parent then
						chargeHumSnd:Stop()
					end
					setMusicMultiplier(0.18)
					circleSpinSpeed = 0.2
					paintCircleAndVeins(COLORS.GoldBright, COLORS.GoldPure, true, 0.55, 2.0)
					scene.AltarLight.Color = COLORS.GoldBright
					scene.AltarLight.Brightness = 1.6
					starObj.Sparks.Enabled = false
					starObj.CoreVisual.Size = Vector3.new(0.55, 0.55, 0.55)
					starObj.CoreVisual.Color = COLORS.GoldBright
					starObj.FlareImg.ImageColor3 = COLORS.GoldBright
				end

				-- 1.80s: CEU INTEIRO DOURADO + SELO GIGANTE NAS NUVENS + PILARES VIRAM OURO!
				if elapsed >= 1.80 and not firedBranchC then
					firedBranchC = true
					playChamberSfx(SFX_IDS.Shimmer, 0.78, 0.92)
					if rarity == "Lendario" then
						playChamberSfx(SFX_IDS.LegendaryFanfare, 0.80, 1.0)
					end
					tintSky(COLORS.GoldSkyTop, COLORS.GoldSkyMid, COLORS.GoldSkyHorizon)
					tintClouds(COLORS.GoldPure, COLORS.GoldSkyTop, 0.30)
					paintCircleAndVeins(COLORS.GoldBright, COLORS.GoldPure, true, 1.0, 3.1)
					paintPillars(COLORS.GoldPure, Enum.Material.Metal, 0.38, COLORS.GoldBright, true)
					setPillarBeams(true, COLORS.GoldBright, COLORS.GoldPure, 2.4)

					Lighting.ColorShift_Top = COLORS.GoldBright
					Lighting.OutdoorAmbient = Color3.fromRGB(112, 84, 30)
					chamberBloom.Intensity = 0.54
					chamberCC.TintColor = Color3.fromRGB(255, 248, 226)
					scene.AltarLight.Color = COLORS.GoldPure
					scene.AltarLight.Brightness = 4.8
					scene.MoonLight.Color = COLORS.GoldBright
					scene.MoonLight.Brightness = 2.2
					trauma = 0.62
				end

				if elapsed >= 1.80 and (rarity == "Lendario" or elapsed < 2.55) then
					local gProg = math.clamp((elapsed - 1.80) / 0.75, 0, 1)
					local sealEase = 1 - (1 - gProg) ^ 3
					circleSpinSpeed = 4.2 + gProg * 3.5
					giantSeal.SetState(sealEase, COLORS.GoldBright, 0.06, elapsed * 0.55)

					-- Camera contra-plongee epica mostrando o ceu dourado, o selo gigante e os pilares de ouro!
					camPos = ORIGIN + Vector3.new(math.sin(gProg * 0.8) * 5.0, 3.4 + gProg * 1.4, 26.5 - gProg * 4.5)
					camLook = ORIGIN + Vector3.new(0, 11.5 - gProg * 4.0, -8.0)
					camFov = 58.0 - gProg * 6.0
				elseif elapsed < 1.80 then
					-- Durante o silencio (1.40..1.80): close-up tenso na estrela dourada parada!
					local sProg = math.clamp((elapsed - 1.40) / 0.40, 0, 1)
					camPos = ORIGIN + Vector3.new(0, 3.6, 15.5 - sProg * 2.5)
					camLook = impactCenter
					camFov = 42.0 - sProg * 5.0
				end

				-- Final exclusivo do LENDARIO (2.92s): Explosao dourada + Chuva de Particulas Douradas!
				if rarity == "Lendario" and elapsed >= 2.92 and not firedBranchD then
					firedBranchD = true
					playChamberSfx(SFX_IDS.CrystalBurst, 0.80, 0.95)
					starObj.CoreVisual.Transparency = 1
					starObj.FlareGui.Enabled = false
					trauma = 0.85

					local canopy = makeCarrier(root, CFrame.new(ORIGIN + Vector3.new(0, 28, 0)), "LegendaryGoldenRainCanopy")
					canopy.Size = Vector3.new(54, 1, 54)
					local gRain = Instance.new("ParticleEmitter")
					gRain.Name = "GoldenParticleRain"
					gRain.Texture = ASSETS.StarFlare
					gRain.Color = ColorSequence.new(COLORS.GoldBright, COLORS.GoldPure)
					gRain.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.72), NumberSequenceKeypoint.new(1, 0.12) })
					gRain.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0), NumberSequenceKeypoint.new(0.8, 0.18), NumberSequenceKeypoint.new(1, 1) })
					gRain.Lifetime = NumberRange.new(1.8, 3.0)
					gRain.Rate = 120
					gRain.Speed = NumberRange.new(6, 14)
					gRain.SpreadAngle = Vector2.new(25, 25)
					gRain.EmissionDirection = Enum.NormalId.Bottom
					gRain.Acceleration = Vector3.new(0, -4.5, 0)
					gRain.LightEmission = 1
					gRain.Parent = canopy
					gRain:Emit(qCount(85))
					goldRainEmitter = gRain
				end

				-- ============================================================
				-- RAMO SECRETO (2.55s a 4.85s): O DOURADO E "ENGOLIDO", CEU RACHA,
				-- VEIOS VERMELHO-SANGUE, PILARES DESABAM, MUSICA CORTA E OLHO VERMELHO ABRE!
				-- ============================================================
				if rarity == "Secreto" and elapsed >= 2.55 then
					if not firedBranchD then
						firedBranchD = true
						-- 1. A MUSICA CORTA A ZERO & O DOURADO E ENGOLIDO!
						setMusicMultiplier(0.0)
						playChamberSfx(SFX_IDS.HeavyCrack, 0.88, 0.68)
						playChamberSfx(SFX_IDS.AbyssBoom, 0.92, 0.76)

						tintSky(COLORS.SecretBlack, COLORS.SecretObsidian, Color3.fromRGB(26, 4, 12))
						tintClouds(Color3.fromRGB(28, 5, 12), COLORS.SecretBlack, 0.08)

						-- Plataforma e circulo ficam PRETOS com VEIOS VERMELHO-SANGUE BRILHANDO!
						scene.AltarMain.Color = COLORS.SecretBlack
						scene.AltarInner.Color = COLORS.SecretObsidian
						for _, st in ipairs(scene.IslandStones) do
							st.Color = COLORS.SecretBlack
						end
						paintCircleAndVeins(COLORS.BloodRed, COLORS.BloodBright, true, 1.0, 4.0)
						paintPillars(COLORS.SecretObsidian, Enum.Material.Slate, 0, COLORS.BloodBright, true)
						setPillarBeams(false, COLORS.BloodRed, COLORS.BloodDark, 0)

						-- Selo dourado e corrompido/engolido em vermelho-sangue e some quando o ceu racha!
						giantSeal.SetState(1.05, COLORS.BloodRed, 0.35, -elapsed * 1.4)

						-- O CEU RACHA com fissuras vermelho-sangue e apaga/corrompe as estrelas!
						for _, cp in ipairs(skyCracks) do
							cp.Transparency = if cp.Name:find("Core") then 0.0 else 0.15
						end
						for _, sn in ipairs(scene.StarNodes) do
							sn.part.Color = COLORS.BloodRed
							sn.baseTrans = 0.72
							local bb = sn.part:FindFirstChildOfClass("BillboardGui")
							if bb then
								bb.Enabled = false
							end
						end

						Lighting.Ambient = Color3.fromRGB(28, 8, 14)
						Lighting.OutdoorAmbient = Color3.fromRGB(20, 6, 10)
						Lighting.ColorShift_Top = COLORS.BloodBright
						chamberCC.Contrast = 0.24
						chamberCC.Saturation = 0.14
						chamberCC.TintColor = Color3.fromRGB(255, 220, 224)
						chamberBloom.Intensity = 0.58
						scene.AltarLight.Color = COLORS.BloodRed
						scene.AltarLight.Brightness = 4.6
						scene.MoonLight.Color = COLORS.BloodRed
						scene.MoonLight.Brightness = 2.0
						starObj.CoreVisual.Color = COLORS.SecretBlack
						starObj.FlareImg.ImageColor3 = COLORS.BloodRed
						starObj.Light.Color = COLORS.BloodRed
						trauma = 1.05
					end

					local secT = elapsed - 2.55
					circleSpinSpeed = -7.5

					-- Engole o selo dourado ate sumir (2.55s..3.10s)
					if secT < 0.55 then
						local sw = math.clamp(secT / 0.55, 0, 1)
						giantSeal.SetState(math.max(0.02, 1.0 - sw), COLORS.BloodRed, 0.25 + sw * 0.75, -elapsed * 2.2)
					else
						giantSeal.SetState(0.01, COLORS.BloodRed, 1.0, 0)
					end

					-- 3.05s+: OS 8 PILARES DESABAM NO ABISMO!
					if elapsed >= 3.05 then
						for _, p in ipairs(scene.Pillars) do
							local colT = math.max(0, (elapsed - 3.05) - p.CollapseDelay)
							if colT > 0 then
								local fallAngle = math.min(math.rad(108), (colT ^ 1.75) * 2.15)
								local dropY = (colT ^ 2.1) * 18.0
								local pushOut = colT * 6.5
								local tiltAxis = Vector3.new(-p.OutDir.Z, 0, p.OutDir.X)
								local tiltRot = CFrame.fromAxisAngle(tiltAxis, fallAngle)

								local function collapseCF(baseCF: CFrame, multY: number, multOut: number): CFrame
									local rel = baseCF.Position - p.BasePos
									local rotatedRel = tiltRot * rel
									local worldP = p.BasePos + rotatedRel + p.OutDir * (pushOut * multOut) - Vector3.new(0, dropY * multY, 0)
									return CFrame.new(worldP) * tiltRot * (baseCF - baseCF.Position)
								end

								p.LowerShaft.CFrame = collapseCF(p.LowerBaseCF, 0.65, 0.55)
								p.UpperShaft.CFrame = collapseCF(p.UpperBaseCF, 1.15, 1.15)
								p.JaggedCapA.CFrame = collapseCF(p.CapABaseCF, 1.35, 1.40)
								p.JaggedCapB.CFrame = collapseCF(p.CapBBaseCF, 1.30, 1.30)
								p.RuneVein.CFrame = collapseCF(p.VeinBaseCF, 0.90, 0.85)
								p.FloatingShard.CFrame = collapseCF(p.ShardBaseCF, 1.55, 1.65)
							end
						end
					end

					-- 3.75s..4.85s: UM OLHO VERMELHO COLOSSAL SE ABRE NO CEU ANTES DA REVELACAO!
					if elapsed >= 3.75 then
						local eyeT = math.clamp((elapsed - 3.75) / 0.62, 0, 1)
						local openEase = 1 - (1 - eyeT) ^ 3
						local pupilSnap = math.clamp((elapsed - 4.28) / 0.32, 0, 1)
						redEye.SetOpen(openEase, pupilSnap, elapsed)
						if pupilSnap > 0 and pupilSnap < 0.12 then
							trauma = math.max(trauma, 0.52)
						end
					end

					-- Camera dramatica baixa enquadrando a plataforma preta com veios vermelho-sangue, pilares desabando e o Olho Vermelho no ceu!
					local camU = math.clamp(secT / (T_REVEAL - 2.55), 0, 1)
					camPos = ORIGIN + Vector3.new(math.sin(camU * 1.1) * 2.4, 5.2 - camU * 0.6, 26.5 - camU * 2.0)
					camLook = ORIGIN + Vector3.new(0, 6.2 + camU * 2.8, -6.5)
					camFov = 58.0 - camU * 4.0
				end
			end

		-- ====================================================================
		-- FASE 3: REVELACAO INSTANTANEA DO PERSONAGEM 3D NO CENTRO DO SANTUARIO (T_REVEAL..FIM)
		-- ====================================================================
		else
			if not firedReveal then
				firedReveal = true
				if chargeHumSnd and chargeHumSnd.Parent then
					chargeHumSnd:Stop()
				end
				starObj.CoreVisual.Transparency = 1
				starObj.FlareGui.Enabled = false
				starObj.Sparks.Enabled = false
				starObj.Light.Brightness = 0

				-- Desliga emissores continuos pesados de pre-explosao mantendo o clima do santuario
				for _, em in ipairs(epicFireEmitters) do
					em.Rate = 16
				end
				if goldRainEmitter then
					goldRainEmitter.Rate = 68
				end
				if rarity == "Secreto" then
					playChamberSfx(SFX_IDS.AbyssBoom, 0.95, 0.92)
					playChamberSfx(SFX_IDS.LegendaryFanfare, 0.78, 0.76)
					redEye.SetOpen(1.0, 1.0, elapsed)
				elseif rarity == "Comum" or rarity == "Raro" then
					playChamberSfx(SFX_IDS.CrystalBurst, 0.74, if rarity == "Raro" then 1.08 else 1.0)
				end

				-- Equilibra a iluminacao final para destacar o personagem 3D sem estourar brancos nem ofuscar!
				scene.AltarLight.Brightness = if rarity == "Secreto" then 1.05 else 0.72
				scene.AltarLight.Range = 20
				scene.MoonLight.Brightness = 0.65
				scene.OuterCircleGui.Brightness = 1.25
				scene.InnerCircleGui.Brightness = 1.35
				chamberBloom.Intensity = 0.10
				chamberBloom.Threshold = 2.85
				Lighting.ExposureCompensation = -0.06

				-- Move instantaneamente o personagem ja pre-carregado na GPU para o centro do Circulo Magico (0.00s pop-in)!
				if revealPreStagedNow then
					revealPreStagedNow()
				else
					revealedHeroModel, stepRevealedPose = spawnRevealedHeroOnAltar(root, hero, floorTopY, opts.EditModelProvider, false)
				end

				-- Luz frontal suave e equilibrada para destacar o rosto e a malha 3D sem superexposicao
				local keyCarrier = makeCarrier(root, CFrame.new(ORIGIN + Vector3.new(2.8, 5.8, 8.5)), "HeroKeyLight")
				local keyLight = Instance.new("PointLight")
				keyLight.Color = Color3.fromRGB(246, 244, 240)
				keyLight.Brightness = 0.55
				keyLight.Range = 22
				keyLight.Shadows = false
				keyLight.Parent = keyCarrier

				-- Se for invocacao multipla (3x ou 10x), cria orbes sutis de luz das outras raridades na borda do circulo!
				local allRes = opts.Results
				if allRes and #allRes > 1 then
					for rIdx, item in ipairs(allRes) do
						if item ~= hero then
							local a = (rIdx / #allRes) * math.pi * 2
							local rInfo = Themes.RarityColors[tostring(item.Rarity or "Comum")] or Themes.RarityColors.Comum
							local wCol = if item.Rarity == "Secreto" then COLORS.BloodBright else rInfo.Main
							local wisp = makePart({
								Name = "MultiPullWisp_" .. rIdx,
								Shape = Enum.PartType.Block,
								Size = Vector3.new(0.42, 0.42, 0.42),
								CFrame = CFrame.new(ORIGIN.X + math.cos(a) * 7.2, floorTopY + 1.4 + (rIdx % 3) * 0.5, ORIGIN.Z + math.sin(a) * 7.2)
									* CFrame.Angles(math.rad(45), math.rad(rIdx * 30), math.rad(45)),
								Color = wCol,
								Material = Enum.Material.Neon,
								Transparency = 0.12,
								Parent = root,
							})
							local _ = wisp
						end
					end
				end

				trauma = 0.45
				if opts.OnRevealMoment then
					task.spawn(opts.OnRevealMoment)
				end
			end

			local revT = elapsed - T_REVEAL
			local revAlpha = math.clamp(revT / 0.65, 0, 1)
			local revEase = 1 - (1 - revAlpha) ^ 3
			circleSpinSpeed = if rarity == "Secreto" then -1.8 else 1.4

			if stepRevealedPose then
				stepRevealedPose(elapsed)
			end
			if rarity == "Secreto" then
				redEye.SetOpen(1.0, 1.0, elapsed)
			end

			-- Enquadramento heroico em orbita suave mostrando o personagem E o Santuario transformado ao fundo!
			local orbitYaw = (1 - revEase) * math.rad(28) + math.sin(revT * 0.65) * math.rad(8)
			local dist = 16.5 - 4.8 * revEase
			local camOffset = CFrame.fromAxisAngle(Vector3.yAxis, orbitYaw) * Vector3.new(0, 3.35, dist)
			camPos = Vector3.new(ORIGIN.X, floorTopY, ORIGIN.Z) + camOffset
			camLook = Vector3.new(ORIGIN.X, floorTopY + (if rarity == "Secreto" then 3.8 else 3.3), ORIGIN.Z)
			camFov = 42.0 - 4.0 * revEase
		end

		-- Move cristais azuis 3D pontiagudos do Raro (abrem rapido em coroa e levitam girando ao redor do altar!)
		for idx, cr in ipairs(rareCrystals) do
			if cr.Cluster.Parent then
				local cAge = math.max(0, elapsed - 1.42)
				local burstU = math.clamp(cAge / 0.16, 0, 1)
				local burstEase = 1 - (1 - burstU) ^ 3
				local curPos = cr.Origin:Lerp(cr.TargetPos, burstEase)
				local floatY = math.sin(elapsed * 2.8 + idx) * 0.28 * burstEase
				cr.Cluster:PivotTo(
					CFrame.new(curPos + Vector3.new(0, floatY, 0))
						* cr.BaseRot
						* CFrame.Angles(0, elapsed * cr.RotSpeed, 0)
				)
			end
		end

		-- Aplica Camera 3D com Perlin Trauma Shake
		local cam = workspace.CurrentCamera
		if cam then
			local shakeOffset = Vector3.zero
			local shakeRoll = 0
			if trauma > 0.001 then
				local mag = trauma * trauma
				shakeOffset = Vector3.new(
					math.noise(elapsed * 32, 1.1, 0) * 1.15 * mag,
					math.noise(elapsed * 32, 4.7, 0) * 0.95 * mag,
					math.noise(elapsed * 32, 8.3, 0) * 0.65 * mag
				)
				shakeRoll = math.rad(math.noise(elapsed * 28, 12.5, 0) * 3.8 * mag)
			end
			cam.CameraType = Enum.CameraType.Scriptable
			cam.FieldOfView = camFov
			cam.CFrame = CFrame.lookAt(camPos + shakeOffset, camLook) * CFrame.Angles(0, 0, shakeRoll)
			cam.Focus = CFrame.new(camLook)
		end
	end

	-- Modo snapshot instantaneo para testes e preview no Edit Mode (sem loop assincrono concorrente)
	if opts.SnapshotTargetTime ~= nil then
		local rem = math.max(0.016, opts.SnapshotTargetTime)
		while rem > 0.0001 do
			local chunk = math.min(0.05, rem)
			stepChamber(chunk)
			rem -= chunk
		end
		return
	end

	-- Conecta RenderStepped (com fallback Heartbeat caso Studio esteja sem foco / headless)
	activeStepFn = stepChamber
	local lastStepClock = os.clock()
	if RunService:IsClient() then
		table.insert(activeConns, RunService.RenderStepped:Connect(function(dt)
			lastStepClock = os.clock()
			stepChamber(dt)
		end))
		table.insert(activeConns, RunService.Heartbeat:Connect(function(dt)
			if os.clock() - lastStepClock > 0.12 then
				stepChamber(dt)
			end
		end))
	else
		table.insert(activeConns, RunService.Heartbeat:Connect(stepChamber))
	end

	stepChamber(0.016)

	while true do
		if opts.IsSkipRequested and opts.IsSkipRequested() then
			break
		end
		if not root.Parent then
			break
		end
		if opts.WaitForExit then
			if firedReveal and opts.WaitForExit() then
				break
			end
		elseif elapsed >= TOTAL_DURATION then
			break
		end
		task.wait()
	end

	SummonChamber.Close()
end

-- Helper dedicado para inspecao / testes automatizados no modo Edit (avanca o tempo para qualquer instante das 5 raridades!)
function SummonChamber.BuildSnapshotForTest(
	rarity: string,
	targetTime: number,
	heroOverride: { [string]: any }?,
	editProvider: ((string) -> Model?)?
)
	SummonChamber.Close()
	local hero = heroOverride or {
		CharacterId = if rarity == "Secreto"
			then "Sukuna"
			elseif rarity == "Lendario" then "Setero"
			elseif rarity == "Epico" then "Freeza"
			elseif rarity == "Raro" then "Vegeta"
			else "Kaen",
		Rarity = rarity,
	}

	SummonChamber.Play({
		Hero = hero,
		EditModelProvider = editProvider,
		SnapshotTargetTime = targetTime,
	})

	return activeRoot, function()
		SummonChamber.Close()
	end
end

return SummonChamber
