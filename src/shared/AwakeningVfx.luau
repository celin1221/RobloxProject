--!strict
--[[
	AwakeningVfx (ReplicatedStorage/AwakeningVfx — Camada 4 / Shared Client Visuals)
	Visuais exclusivos das Passivas Secretas / Despertar para os 3 Epicos Iniciais:
	  1. Naruto (`MantoDaRaposa`): Manto da Kyuubi com EXATAMENTE 4 CAUDAS ondulantes de chakra
	     laranja-carmesim (Beams volumetricos em 2 camadas + particulas fluidas + brasa/Highlight).
	  2. Ichigo (`DespertarHollow`): Meia Mascara Hollow 3D esculpida sob medida no Head_Mesh
	     (ReplicatedStorage/AwakeningAssets/IchigoHollowMask) + aura fluida de Reiatsu sombria/carmesim.
	  3. Luffy (`VontadeDeD`): Hagoromo de Fumaca flutuante em arco ao redor do pescoco e ombros
	     (Beams volumetricos de nuvem branca + nuvens fluidas acopladas + vapor ascendente).
	  + Fallback limpo em particulas puras para futuros personagens despertos.

	Regras permanentes preservadas (AGENTS.md):
	  - Zero discos/circulos no chao, zero SurfaceGui/BillboardGui/Decals, zero cones/cubos/esferas rigidas.
	  - Escala automaticamente para personagens normais, Gigante (1.5x) e Raid Bosses.
	  - Limpeza absoluta (0 instancias vazadas ao destruir ou desligar Awakened).
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local Awakening = require(ReplicatedStorage:WaitForChild("Data"):WaitForChild("Awakening"))

local AwakeningVfx = {}

-- Texturas nativas/verificadas do projeto (zero erro de carregamento)
local TEX = {
	Fire = "rbxasset://textures/particles/fire_main.dds",
	Smoke = "rbxasset://textures/particles/smoke_main.dds",
	Flame = "rbxassetid://79477996185324",
	Spark = "rbxassetid://111340920948521",
	Puff = "rbxassetid://82305102124278",
	Trail = "rbxassetid://115075243133786",
	SoftGlow = "rbxassetid://83184852649242",
}

-- Fallback de proporcao exata medida no Blender para a Meia Mascara Hollow do Ichigo
local DEFAULT_MASK_REL_FRAC = Vector3.new(-0.17546, -0.23650, -0.28238)
local DEFAULT_MASK_SIZE_FRAC = Vector3.new(0.45662, 0.50870, 0.36486)

-- Configuracao canonica das 4 CAUDAS da Kyuubi do Naruto (angulo horizontal, elevacao, alcance, fase)
local KYUUBI_TAILS = {
	{ Name = "Tail1", YawDeg = -52, PitchDeg = 14, Length = 4.65, Phase = 0.00, SwayAmp = 0.52 },
	{ Name = "Tail2", YawDeg = -18, PitchDeg = 34, Length = 5.05, Phase = 1.55, SwayAmp = 0.44 },
	{ Name = "Tail3", YawDeg = 18, PitchDeg = 34, Length = 5.05, Phase = 3.10, SwayAmp = 0.44 },
	{ Name = "Tail4", YawDeg = 52, PitchDeg = 14, Length = 4.65, Phase = 4.65, SwayAmp = 0.52 },
}

-- 7 pontos de controle do Hagoromo de Fumaca do Luffy (arco continuo: ponta esq -> ombro esq -> nuca -> ombro dir -> ponta dir)
-- Em espaco local do UpperTorso (+Z = costas, -Z = frente, +Y = cima, -X = esquerda, +X = direita)
local HAGOROMO_POINTS = {
	{ Pos = Vector3.new(-2.36, 0.84, -0.06), AmpY = 0.22, AmpX = 0.14, AmpZ = 0.12, Phase = 0.00 },
	{ Pos = Vector3.new(-2.14, 0.16, 0.44), AmpY = 0.15, AmpX = 0.09, AmpZ = 0.09, Phase = 0.85 },
	{ Pos = Vector3.new(-1.38, 0.96, 0.86), AmpY = 0.11, AmpX = 0.06, AmpZ = 0.08, Phase = 1.70 },
	{ Pos = Vector3.new(0.00, 1.24, 1.14), AmpY = 0.10, AmpX = 0.00, AmpZ = 0.08, Phase = 2.55 },
	{ Pos = Vector3.new(1.38, 0.96, 0.86), AmpY = 0.11, AmpX = -0.06, AmpZ = 0.08, Phase = 3.40 },
	{ Pos = Vector3.new(2.14, 0.16, 0.44), AmpY = 0.15, AmpX = -0.09, AmpZ = 0.09, Phase = 4.25 },
	{ Pos = Vector3.new(2.36, 0.84, -0.06), AmpY = 0.22, AmpX = -0.14, AmpZ = 0.12, Phase = 5.10 },
}

-- Larguras de cada no do Hagoromo (mais cheio atras dos ombros/nuca, afinando nas pontas flutuantes)
local HAGOROMO_WIDTHS = { 0.34, 0.58, 0.72, 0.78, 0.72, 0.58, 0.34 }

type TailRig = {
	BaseAtt: Attachment,
	MidAtt: Attachment,
	TipAtt: Attachment,
	Dir: Vector3,
	Right: Vector3,
	Up: Vector3,
	Length: number,
	Phase: number,
	SwayAmp: number,
	BasePos: Vector3,
}

type HagoNode = {
	Att: Attachment,
	BasePos: Vector3,
	AmpY: number,
	AmpX: number,
	AmpZ: number,
	Phase: number,
}

export type AwakenedRig = {
	Model: Model,
	CharacterId: string,
	Scale: number,
	Seed: number,
	Instances: { Instance },
	FxToggle: { Instance },
	MaskPart: BasePart?,
	Light: PointLight?,
	BaseLightBr: number,
	Highlight: Highlight?,
	BaseOutlineT: number,
	Tails: { TailRig }?,
	HagoNodes: { HagoNode }?,
	FxEnabled: boolean,
	Hidden: boolean,
}

AwakeningVfx.TailCountNaruto = #KYUUBI_TAILS

local function getTorsoAnchor(model: Model): BasePart?
	return (model:FindFirstChild("UpperTorso")
		or model:FindFirstChild("Torso_Mesh")
		or model:FindFirstChild("Torso")
		or model:FindFirstChild("HumanoidRootPart")) :: BasePart?
end

local function getLowerTorsoAnchor(model: Model): BasePart?
	return (model:FindFirstChild("LowerTorso")
		or model:FindFirstChild("UpperTorso")
		or model:FindFirstChild("Torso_Mesh")
		or model:FindFirstChild("HumanoidRootPart")) :: BasePart?
end

local function getHeadAnchor(model: Model): BasePart?
	return (model:FindFirstChild("Head_Mesh", true)
		or model:FindFirstChild("Head")) :: BasePart?
end

local function computeScale(model: Model): number
	local ut = model:FindFirstChild("UpperTorso")
	if ut and ut:IsA("BasePart") and ut.Size.Y > 0.1 then
		return ut.Size.Y / 1.802
	end
	local hrp = model:FindFirstChild("HumanoidRootPart")
	if hrp and hrp:IsA("BasePart") and hrp.Size.Y > 0.1 then
		return hrp.Size.Y / 2.122
	end
	local ok, s = pcall(function()
		return model:GetScale()
	end)
	if ok and typeof(s) == "number" and s > 0.1 then
		return s / 1.061154
	end
	return 1.0
end

local function track(rig: AwakenedRig, inst: Instance, isFx: boolean?)
	table.insert(rig.Instances, inst)
	if isFx then
		table.insert(rig.FxToggle, inst)
	end
end

local function makeHighlight(rig: AwakenedRig, fillCol: Color3, fillT: number, outCol: Color3, outT: number)
	-- Evita sobrepor Highlight ja existente (ex.: contorno de RaidBoss)
	if rig.Model:FindFirstChildOfClass("Highlight") then
		return
	end
	local hl = Instance.new("Highlight")
	hl.Name = "AwakeningHighlight"
	hl.DepthMode = Enum.HighlightDepthMode.Occluded
	hl.FillColor = fillCol
	hl.FillTransparency = fillT
	hl.OutlineColor = outCol
	hl.OutlineTransparency = outT
	hl.Enabled = rig.FxEnabled and not rig.Hidden
	hl.Parent = rig.Model
	rig.Highlight = hl
	rig.BaseOutlineT = outT
	track(rig, hl, false)
end

local function makeLight(rig: AwakenedRig, parent: Instance, col: Color3, br: number, range: number)
	local light = Instance.new("PointLight")
	light.Name = "AwakeningLight"
	light.Color = col
	light.Brightness = br
	light.Range = range
	light.Shadows = false
	light.Enabled = rig.FxEnabled and not rig.Hidden
	light.Parent = parent
	rig.Light = light
	rig.BaseLightBr = br
	track(rig, light, true)
end

local function getHollowMaskTemplate(): MeshPart?
	local assets = ReplicatedStorage:FindFirstChild("AwakeningAssets")
	local tmpl = assets and assets:FindFirstChild("IchigoHollowMask")
	if tmpl and tmpl:IsA("MeshPart") then
		return tmpl
	end
	return nil
end

-- Cria e posiciona a Meia Mascara Hollow 3D no Head_Mesh do Ichigo (usado tanto no mundo 3D quanto em ViewportFrames)
local function attachIchigoMaskPart(model: Model, anchoredForViewport: boolean): MeshPart?
	local tmpl = getHollowMaskTemplate()
	local headMesh = getHeadAnchor(model)
	if not tmpl or not headMesh then
		return nil
	end
	-- Limpa eventual duplicata
	local prev = model:FindFirstChild("AwakeningHollowMask")
	if prev then
		prev:Destroy()
	end

	local mask = tmpl:Clone()
	mask.Name = "AwakeningHollowMask"
	mask.Material = Enum.Material.SmoothPlastic
	mask.Color = Color3.fromRGB(255, 255, 255)
	mask.Transparency = 0
	mask.CanCollide = false
	mask.CanQuery = false
	mask.CanTouch = false
	mask.Massless = true
	mask.CastShadow = false
	mask.DoubleSided = true

	local rf = tmpl:GetAttribute("RelFrac")
	local sf = tmpl:GetAttribute("SizeFrac")
	local relFrac = if typeof(rf) == "Vector3" then rf else DEFAULT_MASK_REL_FRAC
	local sizeFrac = if typeof(sf) == "Vector3" then sf else DEFAULT_MASK_SIZE_FRAC

	local hs = headMesh.Size
	mask.Size = Vector3.new(hs.X * sizeFrac.X, hs.Y * sizeFrac.Y, hs.Z * sizeFrac.Z)
	mask.CFrame = headMesh.CFrame * CFrame.new(hs.X * relFrac.X, hs.Y * relFrac.Y, hs.Z * relFrac.Z)
	mask.Anchored = anchoredForViewport

	if not anchoredForViewport then
		local weld = Instance.new("WeldConstraint")
		weld.Name = "HollowMaskWeld"
		weld.Part0 = headMesh
		weld.Part1 = mask
		weld.Parent = mask
	end

	mask.Parent = model
	return mask
end

--------------------------------------------------------------------
-- 1. NARUTO: MANTO DA KYUUBI COM 4 CAUDAS ONDULANTES
--------------------------------------------------------------------
local function buildNarutoKyuubi(rig: AwakenedRig)
	local torso = getTorsoAnchor(rig.Model)
	local lower = getLowerTorsoAnchor(rig.Model)
	if not torso or not lower then
		return
	end
	local s = rig.Scale
	local on = rig.FxEnabled and not rig.Hidden

	-- A. Manto de Chakra fluido envolvendo o corpo (particulas puras, zero formas rigidas)
	local cloakAtt = Instance.new("Attachment")
	cloakAtt.Name = "KyuubiCloakAttachment"
	cloakAtt.Position = Vector3.new(0, 0.05 * s, 0)
	cloakAtt.Parent = torso
	track(rig, cloakAtt, false)

	-- Camada 1: manto quente colado ao torso (LockedToPart = true -> acompanha movimentos/batalha)
	local bodyCloak = Instance.new("ParticleEmitter")
	bodyCloak.Name = "KyuubiCloakBody"
	bodyCloak.Texture = TEX.Flame
	bodyCloak.Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0.0, Color3.fromRGB(255, 224, 96)),
		ColorSequenceKeypoint.new(0.35, Color3.fromRGB(255, 102, 16)),
		ColorSequenceKeypoint.new(0.75, Color3.fromRGB(218, 28, 14)),
		ColorSequenceKeypoint.new(1.0, Color3.fromRGB(130, 12, 8)),
	})
	bodyCloak.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0.0, 0.35 * s),
		NumberSequenceKeypoint.new(0.35, 1.05 * s),
		NumberSequenceKeypoint.new(0.8, 0.72 * s),
		NumberSequenceKeypoint.new(1.0, 0.0),
	})
	bodyCloak.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0.0, 0.82),
		NumberSequenceKeypoint.new(0.25, 0.36),
		NumberSequenceKeypoint.new(0.72, 0.56),
		NumberSequenceKeypoint.new(1.0, 1.0),
	})
	bodyCloak.Lifetime = NumberRange.new(0.42, 0.78)
	bodyCloak.Rate = 20
	bodyCloak.Speed = NumberRange.new(1.2 * s, 2.8 * s)
	bodyCloak.SpreadAngle = Vector2.new(38, 38)
	bodyCloak.Acceleration = Vector3.new(0, 3.6 * s, 0)
	bodyCloak.Rotation = NumberRange.new(0, 360)
	bodyCloak.RotSpeed = NumberRange.new(-90, 90)
	bodyCloak.LightEmission = 0.90
	bodyCloak.Drag = 2.0
	bodyCloak.LockedToPart = true
	bodyCloak.Enabled = on
	bodyCloak.Parent = cloakAtt
	track(rig, bodyCloak, true)

	-- Camada 2: chamas vermelhas/laranja subindo soltas no ar (rastro ao andar)
	local risingFlames = Instance.new("ParticleEmitter")
	risingFlames.Name = "KyuubiChakraWisps"
	risingFlames.Texture = TEX.Fire
	risingFlames.Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0.0, Color3.fromRGB(255, 168, 36)),
		ColorSequenceKeypoint.new(0.5, Color3.fromRGB(242, 54, 12)),
		ColorSequenceKeypoint.new(1.0, Color3.fromRGB(165, 16, 12)),
	})
	risingFlames.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0.0, 0.22 * s),
		NumberSequenceKeypoint.new(0.45, 0.70 * s),
		NumberSequenceKeypoint.new(1.0, 0.0),
	})
	risingFlames.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0.0, 0.78),
		NumberSequenceKeypoint.new(0.3, 0.42),
		NumberSequenceKeypoint.new(0.8, 0.70),
		NumberSequenceKeypoint.new(1.0, 1.0),
	})
	risingFlames.Lifetime = NumberRange.new(0.60, 1.10)
	risingFlames.Rate = 14
	risingFlames.Speed = NumberRange.new(1.4 * s, 3.0 * s)
	risingFlames.SpreadAngle = Vector2.new(32, 32)
	risingFlames.Acceleration = Vector3.new(0, 3.8 * s, 0)
	risingFlames.Rotation = NumberRange.new(0, 360)
	risingFlames.RotSpeed = NumberRange.new(-70, 70)
	risingFlames.LightEmission = 0.88
	risingFlames.Drag = 1.6
	risingFlames.Enabled = on
	risingFlames.Parent = cloakAtt
	track(rig, risingFlames, true)

	-- Camada 3: brasas dourado-alaranjadas
	local embers = Instance.new("ParticleEmitter")
	embers.Name = "KyuubiEmbers"
	embers.Texture = TEX.Spark
	embers.Color = ColorSequence.new(Color3.fromRGB(255, 232, 115), Color3.fromRGB(255, 76, 18))
	embers.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0.0, 0.08 * s),
		NumberSequenceKeypoint.new(0.5, 0.17 * s),
		NumberSequenceKeypoint.new(1.0, 0.0),
	})
	embers.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0.0, 0.25),
		NumberSequenceKeypoint.new(0.75, 0.2),
		NumberSequenceKeypoint.new(1.0, 1.0),
	})
	embers.Lifetime = NumberRange.new(0.65, 1.20)
	embers.Rate = 10
	embers.Speed = NumberRange.new(2.0 * s, 4.2 * s)
	embers.SpreadAngle = Vector2.new(55, 55)
	embers.Acceleration = Vector3.new(0, 3.4 * s, 0)
	embers.LightEmission = 1.0
	embers.Enabled = on
	embers.Parent = cloakAtt
	track(rig, embers, true)

	-- B. EXATAMENTE 4 CAUDAS DE CHAKRA DA KYUUBI (cada cauda = 2 segmentos fluidos curvos em 2 camadas de Beam + particulas)
	local tails: { TailRig } = {}
	local rootOffsetY = if lower.Name == "LowerTorso" then 0.12 * s else -0.68 * s
	local rootOffsetZ = 0.56 * s

	local outerColor = ColorSequence.new({
		ColorSequenceKeypoint.new(0.0, Color3.fromRGB(255, 115, 18)),
		ColorSequenceKeypoint.new(0.45, Color3.fromRGB(240, 42, 12)),
		ColorSequenceKeypoint.new(1.0, Color3.fromRGB(190, 18, 10)),
	})
	local coreColor = ColorSequence.new({
		ColorSequenceKeypoint.new(0.0, Color3.fromRGB(255, 235, 120)),
		ColorSequenceKeypoint.new(0.55, Color3.fromRGB(255, 138, 28)),
		ColorSequenceKeypoint.new(1.0, Color3.fromRGB(255, 62, 14)),
	})
	local outerTransSeg1 = NumberSequence.new({
		NumberSequenceKeypoint.new(0.0, 0.26),
		NumberSequenceKeypoint.new(0.5, 0.12),
		NumberSequenceKeypoint.new(1.0, 0.14),
	})
	local outerTransSeg2 = NumberSequence.new({
		NumberSequenceKeypoint.new(0.0, 0.14),
		NumberSequenceKeypoint.new(0.65, 0.28),
		NumberSequenceKeypoint.new(1.0, 0.72),
	})
	local coreTransSeg1 = NumberSequence.new({
		NumberSequenceKeypoint.new(0.0, 0.20),
		NumberSequenceKeypoint.new(0.5, 0.08),
		NumberSequenceKeypoint.new(1.0, 0.12),
	})
	local coreTransSeg2 = NumberSequence.new({
		NumberSequenceKeypoint.new(0.0, 0.12),
		NumberSequenceKeypoint.new(0.6, 0.30),
		NumberSequenceKeypoint.new(1.0, 0.85),
	})

	for idx, cfg in ipairs(KYUUBI_TAILS) do
		local yaw = math.rad(cfg.YawDeg)
		local pitch = math.rad(cfg.PitchDeg)
		-- Direcao base saindo das costas (+Z), abrindo em leque no eixo X e subindo em Y
		local dir = Vector3.new(
			math.sin(yaw) * math.cos(pitch),
			math.sin(pitch),
			math.cos(yaw) * math.cos(pitch)
		).Unit
		local right = Vector3.new(math.cos(yaw), 0, -math.sin(yaw)).Unit
		local up = right:Cross(dir).Unit
		local len = cfg.Length * s

		local spreadX = math.sin(yaw) * 0.24 * s
		local basePos = Vector3.new(spreadX, rootOffsetY, rootOffsetZ)

		local baseAtt = Instance.new("Attachment")
		baseAtt.Name = "Kyuubi" .. cfg.Name .. "_Base"
		baseAtt.Position = basePos
		baseAtt.Axis = dir
		baseAtt.Parent = lower
		track(rig, baseAtt, false)

		local midAtt = Instance.new("Attachment")
		midAtt.Name = "Kyuubi" .. cfg.Name .. "_Mid"
		midAtt.Position = basePos + dir * (len * 0.50) + up * (0.28 * s)
		midAtt.Axis = dir
		midAtt.Parent = lower
		track(rig, midAtt, false)

		local tipAtt = Instance.new("Attachment")
		tipAtt.Name = "Kyuubi" .. cfg.Name .. "_Tip"
		tipAtt.Position = basePos + dir * len + up * (0.65 * s)
		tipAtt.Axis = dir
		tipAtt.Parent = lower
		track(rig, tipAtt, false)

		-- Segmento 1 (Base -> Mid): raiz firme engrossando no corpo da cauda
		local outer1 = Instance.new("Beam")
		outer1.Name = "Kyuubi" .. cfg.Name .. "_Outer1"
		outer1.Attachment0 = baseAtt
		outer1.Attachment1 = midAtt
		outer1.Texture = TEX.Trail
		outer1.TextureMode = Enum.TextureMode.Stretch
		outer1.TextureSpeed = 2.3
		outer1.TextureLength = 1.4
		outer1.Color = outerColor
		outer1.Transparency = outerTransSeg1
		outer1.Width0 = 0.52 * s
		outer1.Width1 = 0.92 * s
		outer1.CurveSize0 = 0.35 * s
		outer1.CurveSize1 = -0.25 * s
		outer1.Segments = 10
		outer1.FaceCamera = true
		outer1.LightEmission = 0.92
		outer1.LightInfluence = 0.1
		outer1.Enabled = on
		outer1.Parent = lower
		track(rig, outer1, true)

		local core1 = Instance.new("Beam")
		core1.Name = "Kyuubi" .. cfg.Name .. "_Core1"
		core1.Attachment0 = baseAtt
		core1.Attachment1 = midAtt
		core1.Texture = TEX.SoftGlow
		core1.TextureMode = Enum.TextureMode.Stretch
		core1.TextureSpeed = 2.8
		core1.Color = coreColor
		core1.Transparency = coreTransSeg1
		core1.Width0 = 0.24 * s
		core1.Width1 = 0.44 * s
		core1.CurveSize0 = 0.35 * s
		core1.CurveSize1 = -0.25 * s
		core1.Segments = 10
		core1.FaceCamera = true
		core1.LightEmission = 1.0
		core1.LightInfluence = 0
		core1.Enabled = on
		core1.Parent = lower
		track(rig, core1, true)

		-- Segmento 2 (Mid -> Tip): afinando em chama chicoteante na ponta da cauda
		local outer2 = Instance.new("Beam")
		outer2.Name = "Kyuubi" .. cfg.Name .. "_Outer2"
		outer2.Attachment0 = midAtt
		outer2.Attachment1 = tipAtt
		outer2.Texture = TEX.Trail
		outer2.TextureMode = Enum.TextureMode.Stretch
		outer2.TextureSpeed = 2.6
		outer2.TextureLength = 1.4
		outer2.Color = outerColor
		outer2.Transparency = outerTransSeg2
		outer2.Width0 = 0.92 * s
		outer2.Width1 = 0.16 * s
		outer2.CurveSize0 = 0.35 * s
		outer2.CurveSize1 = -0.30 * s
		outer2.Segments = 10
		outer2.FaceCamera = true
		outer2.LightEmission = 0.92
		outer2.LightInfluence = 0.1
		outer2.Enabled = on
		outer2.Parent = lower
		track(rig, outer2, true)

		local core2 = Instance.new("Beam")
		core2.Name = "Kyuubi" .. cfg.Name .. "_Core2"
		core2.Attachment0 = midAtt
		core2.Attachment1 = tipAtt
		core2.Texture = TEX.SoftGlow
		core2.TextureMode = Enum.TextureMode.Stretch
		core2.TextureSpeed = 3.1
		core2.Color = coreColor
		core2.Transparency = coreTransSeg2
		core2.Width0 = 0.44 * s
		core2.Width1 = 0.06 * s
		core2.CurveSize0 = 0.35 * s
		core2.CurveSize1 = -0.30 * s
		core2.Segments = 10
		core2.FaceCamera = true
		core2.LightEmission = 1.0
		core2.LightInfluence = 0
		core2.Enabled = on
		core2.Parent = lower
		track(rig, core2, true)

		-- Particulas vivas de fogo/chakra emanando do meio e ponta de cada cauda
		local midFlame = Instance.new("ParticleEmitter")
		midFlame.Name = "Kyuubi" .. cfg.Name .. "_MidFlame"
		midFlame.Texture = TEX.Flame
		midFlame.Color = outerColor
		midFlame.Size = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.25 * s),
			NumberSequenceKeypoint.new(0.4, 0.56 * s),
			NumberSequenceKeypoint.new(1, 0),
		})
		midFlame.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.72),
			NumberSequenceKeypoint.new(0.3, 0.36),
			NumberSequenceKeypoint.new(1, 1),
		})
		midFlame.Lifetime = NumberRange.new(0.35, 0.65)
		midFlame.Rate = 6
		midFlame.Speed = NumberRange.new(0.6 * s, 1.6 * s)
		midFlame.SpreadAngle = Vector2.new(35, 35)
		midFlame.Acceleration = Vector3.new(0, 2.8 * s, 0)
		midFlame.Rotation = NumberRange.new(0, 360)
		midFlame.LightEmission = 0.92
		midFlame.Enabled = on
		midFlame.Parent = midAtt
		track(rig, midFlame, true)

		local tipFlame = Instance.new("ParticleEmitter")
		tipFlame.Name = "Kyuubi" .. cfg.Name .. "_TipFlame"
		tipFlame.Texture = TEX.Spark
		tipFlame.Color = coreColor
		tipFlame.Size = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.16 * s),
			NumberSequenceKeypoint.new(0.5, 0.26 * s),
			NumberSequenceKeypoint.new(1, 0),
		})
		tipFlame.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.28),
			NumberSequenceKeypoint.new(0.7, 0.45),
			NumberSequenceKeypoint.new(1, 1),
		})
		tipFlame.Lifetime = NumberRange.new(0.32, 0.60)
		tipFlame.Rate = 5
		tipFlame.Speed = NumberRange.new(0.9 * s, 2.2 * s)
		tipFlame.SpreadAngle = Vector2.new(40, 40)
		tipFlame.Acceleration = Vector3.new(0, 2.5 * s, 0)
		tipFlame.LightEmission = 1.0
		tipFlame.Enabled = on
		tipFlame.Parent = tipAtt
		track(rig, tipFlame, true)

		tails[idx] = {
			BaseAtt = baseAtt,
			MidAtt = midAtt,
			TipAtt = tipAtt,
			Dir = dir,
			Right = right,
			Up = up,
			Length = len,
			Phase = cfg.Phase,
			SwayAmp = cfg.SwayAmp * s,
			BasePos = basePos,
		}
	end

	rig.Tails = tails
	makeLight(rig, cloakAtt, Color3.fromRGB(255, 92, 22), 1.35, 10.5 * s)
	makeHighlight(rig, Color3.fromRGB(255, 82, 16), 0.87, Color3.fromRGB(255, 128, 28), 0.22)
end

--------------------------------------------------------------------
-- 2. ICHIGO: MEIA MASCARA HOLLOW 3D + REIATSU SOMBRIA/CARMESIM
--------------------------------------------------------------------
local function buildIchigoHollow(rig: AwakenedRig)
	local torso = getTorsoAnchor(rig.Model)
	if not torso then
		return
	end
	local s = rig.Scale
	local on = rig.FxEnabled and not rig.Hidden

	-- A. Meia Mascara Hollow 3D soldada no Head_Mesh (segue todas as animacoes da cabeca)
	local mask = attachIchigoMaskPart(rig.Model, false)
	if mask then
		mask.LocalTransparencyModifier = if rig.Hidden then 1 else 0
		rig.MaskPart = mask
		track(rig, mask, false)

		-- Sutil faisca espiritual dourado-carmesim saindo do olho Hollow da mascara
		local eyeAtt = Instance.new("Attachment")
		eyeAtt.Name = "HollowEyeGlowAtt"
		eyeAtt.Position = Vector3.new(0.02 * s, 0.11 * s, -0.26 * s)
		eyeAtt.Parent = mask
		track(rig, eyeAtt, false)

		local eyeWisp = Instance.new("ParticleEmitter")
		eyeWisp.Name = "HollowEyeWisp"
		eyeWisp.Texture = TEX.SoftGlow
		eyeWisp.Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0.0, Color3.fromRGB(255, 224, 72)),
			ColorSequenceKeypoint.new(0.55, Color3.fromRGB(235, 36, 56)),
			ColorSequenceKeypoint.new(1.0, Color3.fromRGB(110, 12, 28)),
		})
		eyeWisp.Size = NumberSequence.new({
			NumberSequenceKeypoint.new(0.0, 0.08 * s),
			NumberSequenceKeypoint.new(0.45, 0.18 * s),
			NumberSequenceKeypoint.new(1.0, 0.0),
		})
		eyeWisp.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0.0, 0.45),
			NumberSequenceKeypoint.new(0.45, 0.55),
			NumberSequenceKeypoint.new(1.0, 1.0),
		})
		eyeWisp.Lifetime = NumberRange.new(0.28, 0.50)
		eyeWisp.Rate = 4
		eyeWisp.Speed = NumberRange.new(0.4 * s, 1.1 * s)
		eyeWisp.SpreadAngle = Vector2.new(25, 25)
		eyeWisp.Acceleration = Vector3.new(0, 1.8 * s, 0.4 * s)
		eyeWisp.LightEmission = 0.95
		eyeWisp.Enabled = on
		eyeWisp.Parent = eyeAtt
		track(rig, eyeWisp, true)
	end

	-- B. Aura fluida de Reiatsu Hollow (100% particulas puras — nevoa escura + chamas carmesim + faiscas)
	local att = Instance.new("Attachment")
	att.Name = "HollowReiatsuAttachment"
	att.Position = Vector3.new(0, 0.05 * s, 0)
	att.Parent = torso
	track(rig, att, false)

	-- Camada 1: pressao espiritual escura (preto/vinho abissal)
	local darkMist = Instance.new("ParticleEmitter")
	darkMist.Name = "HollowReiatsuDark"
	darkMist.Texture = TEX.Smoke
	darkMist.Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0.0, Color3.fromRGB(28, 8, 18)),
		ColorSequenceKeypoint.new(0.5, Color3.fromRGB(16, 6, 14)),
		ColorSequenceKeypoint.new(1.0, Color3.fromRGB(8, 4, 10)),
	})
	darkMist.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0.0, 0.45 * s),
		NumberSequenceKeypoint.new(0.45, 1.15 * s),
		NumberSequenceKeypoint.new(1.0, 0.30 * s),
	})
	darkMist.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0.0, 0.88),
		NumberSequenceKeypoint.new(0.30, 0.48),
		NumberSequenceKeypoint.new(0.78, 0.72),
		NumberSequenceKeypoint.new(1.0, 1.0),
	})
	darkMist.Lifetime = NumberRange.new(0.75, 1.25)
	darkMist.Rate = 13
	darkMist.Speed = NumberRange.new(1.1 * s, 2.3 * s)
	darkMist.SpreadAngle = Vector2.new(34, 34)
	darkMist.Acceleration = Vector3.new(0, 2.6 * s, 0)
	darkMist.Rotation = NumberRange.new(0, 360)
	darkMist.RotSpeed = NumberRange.new(-55, 55)
	darkMist.LightEmission = 0.05
	darkMist.Drag = 1.7
	darkMist.Enabled = on
	darkMist.Parent = att
	track(rig, darkMist, true)

	-- Camada 2: chamas carmesim vibrantes da Reiatsu Hollow
	local crimsonFlame = Instance.new("ParticleEmitter")
	crimsonFlame.Name = "HollowReiatsuCrimson"
	crimsonFlame.Texture = TEX.Flame
	crimsonFlame.Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0.0, Color3.fromRGB(255, 86, 102)),
		ColorSequenceKeypoint.new(0.4, Color3.fromRGB(228, 22, 48)),
		ColorSequenceKeypoint.new(1.0, Color3.fromRGB(92, 6, 22)),
	})
	crimsonFlame.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0.0, 0.24 * s),
		NumberSequenceKeypoint.new(0.4, 0.78 * s),
		NumberSequenceKeypoint.new(1.0, 0.0),
	})
	crimsonFlame.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0.0, 0.80),
		NumberSequenceKeypoint.new(0.28, 0.34),
		NumberSequenceKeypoint.new(0.80, 0.65),
		NumberSequenceKeypoint.new(1.0, 1.0),
	})
	crimsonFlame.Lifetime = NumberRange.new(0.55, 1.05)
	crimsonFlame.Rate = 16
	crimsonFlame.Speed = NumberRange.new(1.8 * s, 3.6 * s)
	crimsonFlame.SpreadAngle = Vector2.new(30, 30)
	crimsonFlame.Acceleration = Vector3.new(0, 4.2 * s, 0)
	crimsonFlame.Rotation = NumberRange.new(0, 360)
	crimsonFlame.RotSpeed = NumberRange.new(-80, 80)
	crimsonFlame.LightEmission = 0.90
	crimsonFlame.Drag = 1.6
	crimsonFlame.Enabled = on
	crimsonFlame.Parent = att
	track(rig, crimsonFlame, true)

	-- Camada 3: faiscas carmesim e ciano espectral (assinatura do Despertar)
	local sparks = Instance.new("ParticleEmitter")
	sparks.Name = "HollowReiatsuSparks"
	sparks.Texture = TEX.Spark
	sparks.Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0.0, Color3.fromRGB(255, 76, 98)),
		ColorSequenceKeypoint.new(0.55, Color3.fromRGB(255, 206, 86)),
		ColorSequenceKeypoint.new(1.0, Color3.fromRGB(72, 214, 255)),
	})
	sparks.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0.0, 0.08 * s),
		NumberSequenceKeypoint.new(0.5, 0.17 * s),
		NumberSequenceKeypoint.new(1.0, 0.0),
	})
	sparks.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0.0, 0.25),
		NumberSequenceKeypoint.new(0.75, 0.25),
		NumberSequenceKeypoint.new(1.0, 1.0),
	})
	sparks.Lifetime = NumberRange.new(0.60, 1.15)
	sparks.Rate = 9
	sparks.Speed = NumberRange.new(2.2 * s, 4.4 * s)
	sparks.SpreadAngle = Vector2.new(48, 48)
	sparks.Acceleration = Vector3.new(0, 3.6 * s, 0)
	sparks.LightEmission = 1.0
	sparks.Enabled = on
	sparks.Parent = att
	track(rig, sparks, true)

	makeLight(rig, att, Color3.fromRGB(232, 34, 62), 1.15, 9.5 * s)
	makeHighlight(rig, Color3.fromRGB(145, 10, 28), 0.93, Color3.fromRGB(238, 38, 64), 0.24)
end

--------------------------------------------------------------------
-- 3. LUFFY: HAGOROMO DE FUMACA FLUTUANTE (FAIXA DE NUVEM BRANCA)
--------------------------------------------------------------------
local function buildLuffyHagoromo(rig: AwakenedRig)
	local torso = getTorsoAnchor(rig.Model)
	if not torso then
		return
	end
	local s = rig.Scale
	local on = rig.FxEnabled and not rig.Hidden

	local nodes: { HagoNode } = {}
	for i, pt in ipairs(HAGOROMO_POINTS) do
		local att = Instance.new("Attachment")
		att.Name = "HagoromoPt" .. tostring(i)
		local scaledPos = pt.Pos * s
		att.Position = scaledPos
		att.Parent = torso
		track(rig, att, false)

		nodes[i] = {
			Att = att,
			BasePos = scaledPos,
			AmpY = pt.AmpY * s,
			AmpX = pt.AmpX * s,
			AmpZ = pt.AmpZ * s,
			Phase = pt.Phase,
		}
	end

	-- Orienta os eixos tangentes de cada Attachment para criar uma curva S/U organica e continua!
	for i = 1, #nodes do
		local prevP = nodes[math.max(1, i - 1)].BasePos
		local nextP = nodes[math.min(#nodes, i + 1)].BasePos
		local tang = nextP - prevP
		if tang.Magnitude > 0.01 then
			nodes[i].Att.Axis = tang.Unit
		end
	end

	-- 6 segmentos encadeados de nuvem volumetrica (Camada externa de fumaça + nucleo branco luminoso)
	local cloudColor = ColorSequence.new({
		ColorSequenceKeypoint.new(0.0, Color3.fromRGB(246, 250, 255)),
		ColorSequenceKeypoint.new(0.5, Color3.fromRGB(255, 255, 255)),
		ColorSequenceKeypoint.new(1.0, Color3.fromRGB(236, 244, 255)),
	})
	local coreCloudColor = ColorSequence.new(Color3.fromRGB(255, 254, 248), Color3.fromRGB(245, 248, 255))

	for i = 1, #nodes - 1 do
		local n0 = nodes[i]
		local n1 = nodes[i + 1]
		local segLen = (n1.BasePos - n0.BasePos).Magnitude
		local curveMag = segLen * 0.30
		local w0 = HAGOROMO_WIDTHS[i] * s
		local w1 = HAGOROMO_WIDTHS[i + 1] * s
		local isStartTip = (i == 1)
		local isEndTip = (i == #nodes - 1)

		local outerTrans = NumberSequence.new({
			NumberSequenceKeypoint.new(0.0, if isStartTip then 0.62 else 0.24),
			NumberSequenceKeypoint.new(0.5, 0.20),
			NumberSequenceKeypoint.new(1.0, if isEndTip then 0.62 else 0.24),
		})
		local innerTrans = NumberSequence.new({
			NumberSequenceKeypoint.new(0.0, if isStartTip then 0.78 else 0.30),
			NumberSequenceKeypoint.new(0.5, 0.24),
			NumberSequenceKeypoint.new(1.0, if isEndTip then 0.78 else 0.30),
		})

		local outerBeam = Instance.new("Beam")
		outerBeam.Name = "HagoromoCloud_" .. tostring(i)
		outerBeam.Attachment0 = n0.Att
		outerBeam.Attachment1 = n1.Att
		outerBeam.Texture = TEX.Smoke
		outerBeam.TextureMode = Enum.TextureMode.Wrap
		outerBeam.TextureLength = 2.0 * s
		outerBeam.TextureSpeed = 0.55
		outerBeam.Color = cloudColor
		outerBeam.Transparency = outerTrans
		outerBeam.Width0 = w0
		outerBeam.Width1 = w1
		outerBeam.CurveSize0 = curveMag
		outerBeam.CurveSize1 = -curveMag
		outerBeam.Segments = 10
		outerBeam.FaceCamera = true
		outerBeam.LightEmission = 0.42
		outerBeam.LightInfluence = 0.45
		outerBeam.Enabled = on
		outerBeam.Parent = torso
		track(rig, outerBeam, true)

		local innerBeam = Instance.new("Beam")
		innerBeam.Name = "HagoromoCore_" .. tostring(i)
		innerBeam.Attachment0 = n0.Att
		innerBeam.Attachment1 = n1.Att
		innerBeam.Texture = TEX.Puff
		innerBeam.TextureMode = Enum.TextureMode.Wrap
		innerBeam.TextureLength = 1.5 * s
		innerBeam.TextureSpeed = 0.90
		innerBeam.Color = coreCloudColor
		innerBeam.Transparency = innerTrans
		innerBeam.Width0 = w0 * 0.58
		innerBeam.Width1 = w1 * 0.58
		innerBeam.CurveSize0 = curveMag
		innerBeam.CurveSize1 = -curveMag
		innerBeam.Segments = 10
		innerBeam.FaceCamera = true
		innerBeam.LightEmission = 0.72
		innerBeam.LightInfluence = 0.20
		innerBeam.Enabled = on
		innerBeam.Parent = torso
		track(rig, innerBeam, true)
	end

	-- Nuvens fofas acopladas ao arco do Hagoromo (LockedToPart = true -> mantem o cachecol de nuvem coeso em movimento!)
	for _, nodeIdx in ipairs({ 1, 2, 3, 4, 5, 6, 7 }) do
		local isTip = (nodeIdx == 1 or nodeIdx == 7)
		local puff = Instance.new("ParticleEmitter")
		puff.Name = "HagoromoPuff_" .. tostring(nodeIdx)
		puff.Texture = TEX.Puff
		puff.Color = cloudColor
		local baseSz = if isTip then 0.42 * s else 0.62 * s
		puff.Size = NumberSequence.new({
			NumberSequenceKeypoint.new(0.0, baseSz * 0.45),
			NumberSequenceKeypoint.new(0.42, baseSz),
			NumberSequenceKeypoint.new(0.82, baseSz * 0.85),
			NumberSequenceKeypoint.new(1.0, 0.0),
		})
		puff.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0.0, 0.85),
			NumberSequenceKeypoint.new(0.28, 0.32),
			NumberSequenceKeypoint.new(0.75, 0.50),
			NumberSequenceKeypoint.new(1.0, 1.0),
		})
		puff.Lifetime = NumberRange.new(0.55, 0.95)
		puff.Rate = if isTip then 5 else 7
		puff.Speed = NumberRange.new(0.18 * s, 0.55 * s)
		puff.SpreadAngle = Vector2.new(180, 180)
		puff.Acceleration = Vector3.new(0, 0.45 * s, 0)
		puff.Rotation = NumberRange.new(0, 360)
		puff.RotSpeed = NumberRange.new(-42, 42)
		puff.LightEmission = 0.45
		puff.LightInfluence = 0.45
		puff.Drag = 2.6
		puff.LockedToPart = true
		puff.Enabled = on
		puff.Parent = nodes[nodeIdx].Att
		track(rig, puff, true)
	end

	-- Vapor branco delicado subindo livremente no ar + raras faiscas douradas da Vontade do Rei
	local centerAtt = Instance.new("Attachment")
	centerAtt.Name = "HagoromoSteamCenter"
	centerAtt.Position = Vector3.new(0, 0.45 * s, 0.35 * s)
	centerAtt.Parent = torso
	track(rig, centerAtt, false)

	local steam = Instance.new("ParticleEmitter")
	steam.Name = "HagoromoRisingSteam"
	steam.Texture = TEX.Smoke
	steam.Color = cloudColor
	steam.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0.0, 0.30 * s),
		NumberSequenceKeypoint.new(0.5, 0.82 * s),
		NumberSequenceKeypoint.new(1.0, 1.05 * s),
	})
	steam.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0.0, 0.90),
		NumberSequenceKeypoint.new(0.3, 0.58),
		NumberSequenceKeypoint.new(0.8, 0.80),
		NumberSequenceKeypoint.new(1.0, 1.0),
	})
	steam.Lifetime = NumberRange.new(0.85, 1.45)
	steam.Rate = 10
	steam.Speed = NumberRange.new(0.9 * s, 1.9 * s)
	steam.SpreadAngle = Vector2.new(36, 36)
	steam.Acceleration = Vector3.new(0, 2.2 * s, 0)
	steam.Rotation = NumberRange.new(0, 360)
	steam.RotSpeed = NumberRange.new(-35, 35)
	steam.LightEmission = 0.38
	steam.LightInfluence = 0.55
	steam.Drag = 1.5
	steam.Enabled = on
	steam.Parent = centerAtt
	track(rig, steam, true)

	local sparks = Instance.new("ParticleEmitter")
	sparks.Name = "HagoromoWillSparks"
	sparks.Texture = TEX.Spark
	sparks.Color = ColorSequence.new(Color3.fromRGB(255, 255, 255), Color3.fromRGB(255, 218, 108))
	sparks.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0.0, 0.07 * s),
		NumberSequenceKeypoint.new(0.5, 0.14 * s),
		NumberSequenceKeypoint.new(1.0, 0.0),
	})
	sparks.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0.0, 0.35),
		NumberSequenceKeypoint.new(0.75, 0.30),
		NumberSequenceKeypoint.new(1.0, 1.0),
	})
	sparks.Lifetime = NumberRange.new(0.65, 1.25)
	sparks.Rate = 6
	sparks.Speed = NumberRange.new(1.4 * s, 3.0 * s)
	sparks.SpreadAngle = Vector2.new(55, 55)
	sparks.Acceleration = Vector3.new(0, 2.4 * s, 0)
	sparks.LightEmission = 0.95
	sparks.Enabled = on
	sparks.Parent = centerAtt
	track(rig, sparks, true)

	rig.HagoNodes = nodes
	makeLight(rig, centerAtt, Color3.fromRGB(255, 248, 232), 0.95, 9.0 * s)
	makeHighlight(rig, Color3.fromRGB(255, 255, 255), 0.92, Color3.fromRGB(240, 246, 255), 0.28)
end

--------------------------------------------------------------------
-- 4. FALLBACK GENERICO (futuros personagens Despertos)
--------------------------------------------------------------------
local function buildGenericAwakened(rig: AwakenedRig)
	local torso = getTorsoAnchor(rig.Model)
	if not torso then
		return
	end
	local s = rig.Scale
	local on = rig.FxEnabled and not rig.Hidden
	local recipe = Awakening.RecipeFor(rig.CharacterId)
	local c1 = (recipe and recipe.AuraColor) or Color3.fromRGB(245, 130, 255)
	local c2 = (recipe and recipe.AuraSecondary) or Color3.fromRGB(255, 212, 85)

	local att = Instance.new("Attachment")
	att.Name = "AwakenedAuraAttachment"
	att.Position = Vector3.new(0, 0.15 * s, 0)
	att.Parent = torso
	track(rig, att, false)

	local wisps = Instance.new("ParticleEmitter")
	wisps.Name = "AwakenedWisps"
	wisps.Texture = TEX.Flame
	wisps.Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0, c2),
		ColorSequenceKeypoint.new(0.45, c1),
		ColorSequenceKeypoint.new(1, Color3.fromRGB(255, 255, 255)),
	})
	wisps.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.14 * s),
		NumberSequenceKeypoint.new(0.4, 0.45 * s),
		NumberSequenceKeypoint.new(1, 0),
	})
	wisps.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.85),
		NumberSequenceKeypoint.new(0.25, 0.35),
		NumberSequenceKeypoint.new(0.8, 0.65),
		NumberSequenceKeypoint.new(1, 1),
	})
	wisps.Lifetime = NumberRange.new(0.85, 1.45)
	wisps.Rate = 11
	wisps.Speed = NumberRange.new(1.4 * s, 2.8 * s)
	wisps.SpreadAngle = Vector2.new(26, 26)
	wisps.Acceleration = Vector3.new(0, 2.2 * s, 0)
	wisps.LightEmission = 0.85
	wisps.Drag = 1.6
	wisps.Enabled = on
	wisps.Parent = att
	track(rig, wisps, true)

	local sparks = Instance.new("ParticleEmitter")
	sparks.Name = "AwakenedSparks"
	sparks.Texture = TEX.Spark
	sparks.Color = ColorSequence.new(c2, c1)
	sparks.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.08 * s),
		NumberSequenceKeypoint.new(0.5, 0.16 * s),
		NumberSequenceKeypoint.new(1, 0),
	})
	sparks.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.4),
		NumberSequenceKeypoint.new(0.75, 0.25),
		NumberSequenceKeypoint.new(1, 1),
	})
	sparks.Lifetime = NumberRange.new(0.7, 1.3)
	sparks.Rate = 7
	sparks.Speed = NumberRange.new(1.8 * s, 3.6 * s)
	sparks.SpreadAngle = Vector2.new(45, 45)
	sparks.Acceleration = Vector3.new(0, 3.0 * s, 0)
	sparks.LightEmission = 0.95
	sparks.Enabled = on
	sparks.Parent = att
	track(rig, sparks, true)
end

--------------------------------------------------------------------
-- API PUBLICA
--------------------------------------------------------------------
function AwakeningVfx.Attach(model: Model, initialFxOn: boolean?): AwakenedRig?
	if not model or not model.Parent then
		return nil
	end
	local charIdAttr = model:GetAttribute("CharacterId")
	local charId = if typeof(charIdAttr) == "string" then charIdAttr else model.Name
	local hidden = model:GetAttribute("HiddenLocal") == true
	local fxOn = if initialFxOn == nil then true else initialFxOn

	local rig: AwakenedRig = {
		Model = model,
		CharacterId = charId,
		Scale = computeScale(model),
		Seed = math.random() * 100,
		Instances = {},
		FxToggle = {},
		MaskPart = nil,
		Light = nil,
		BaseLightBr = 0,
		Highlight = nil,
		BaseOutlineT = 0.25,
		Tails = nil,
		HagoNodes = nil,
		FxEnabled = fxOn,
		Hidden = hidden,
	}

	if charId == "Naruto" then
		buildNarutoKyuubi(rig)
	elseif charId == "Ichigo" then
		buildIchigoHollow(rig)
	elseif charId == "Luffy" then
		buildLuffyHagoromo(rig)
	else
		buildGenericAwakened(rig)
	end

	if #rig.Instances == 0 then
		return nil
	end
	return rig
end

function AwakeningVfx.SetVisibility(rig: AwakenedRig, fxOn: boolean, modelHidden: boolean)
	if rig.FxEnabled == fxOn and rig.Hidden == modelHidden then
		return
	end
	rig.FxEnabled = fxOn
	rig.Hidden = modelHidden
	local showFx = fxOn and not modelHidden

	for _, inst in ipairs(rig.FxToggle) do
		if inst.Parent then
			if inst:IsA("ParticleEmitter") or inst:IsA("Beam") or inst:IsA("PointLight") or inst:IsA("Trail") then
				(inst :: any).Enabled = showFx
			end
		end
	end
	if rig.Highlight and rig.Highlight.Parent then
		rig.Highlight.Enabled = showFx
	end
	if rig.MaskPart and rig.MaskPart.Parent then
		-- Mascara 3D do Ichigo permanece visivel mesmo com particulas desligadas, oculta apenas quando o modelo e escondido
		rig.MaskPart.LocalTransparencyModifier = if modelHidden then 1 else 0
	end
end

function AwakeningVfx.Update(rig: AwakenedRig, elapsed: number)
	if not rig.FxEnabled or rig.Hidden then
		return
	end
	local t = elapsed + rig.Seed

	-- 1. Ondulacao organica das 4 Caudas da Kyuubi (onda viajante base -> meio -> ponta)
	local tails = rig.Tails
	if tails then
		for _, tail in ipairs(tails) do
			if tail.MidAtt.Parent and tail.TipAtt.Parent then
				local wMid = math.sin(t * 2.65 + tail.Phase) * tail.SwayAmp * 0.58
				local vMid = math.cos(t * 1.95 + tail.Phase * 1.2) * tail.SwayAmp * 0.34
				local wTip = math.sin(t * 2.65 + tail.Phase - 1.15) * tail.SwayAmp * 1.25
				local vTip = math.cos(t * 1.95 + tail.Phase - 0.85) * tail.SwayAmp * 0.65

				local midPos = tail.BasePos
					+ tail.Dir * (tail.Length * 0.50)
					+ tail.Up * (0.28 * rig.Scale + vMid)
					+ tail.Right * wMid
				local tipPos = tail.BasePos
					+ tail.Dir * tail.Length
					+ tail.Up * (0.62 * rig.Scale + vTip)
					+ tail.Right * wTip

				tail.MidAtt.Position = midPos
				tail.TipAtt.Position = tipPos
			end
		end
	end

	-- 2. Flutuacao leve de nuvem no Hagoromo de Fumaca do Luffy
	local hago = rig.HagoNodes
	if hago then
		for _, node in ipairs(hago) do
			if node.Att.Parent then
				local dy = math.sin(t * 2.05 + node.Phase) * node.AmpY
				local dx = math.cos(t * 1.55 + node.Phase * 0.9) * node.AmpX
				local dz = math.sin(t * 1.35 + node.Phase * 1.3) * node.AmpZ
				node.Att.Position = node.BasePos + Vector3.new(dx, dy, dz)
			end
		end
	end

	-- 3. Pulso sutil de luz e contorno (< 3 Hz, confortavel e cinematografico)
	local pulse = 0.5 + 0.5 * math.sin(t * 4.4)
	local flicker = 0.5 + 0.5 * math.noise(elapsed * 2.4, rig.Seed)
	local energy = 0.62 * pulse + 0.38 * flicker

	if rig.Light and rig.Light.Parent then
		rig.Light.Brightness = rig.BaseLightBr * (0.80 + 0.38 * energy)
	end
	if rig.Highlight and rig.Highlight.Parent then
		rig.Highlight.OutlineTransparency = math.clamp(rig.BaseOutlineT + 0.14 * (1 - energy), 0.08, 0.92)
	end
end

function AwakeningVfx.Detach(rig: AwakenedRig)
	for _, inst in ipairs(rig.Instances) do
		if inst and inst.Parent then
			inst:Destroy()
		end
	end
	table.clear(rig.Instances)
	table.clear(rig.FxToggle)
	rig.MaskPart = nil
	rig.Light = nil
	rig.Highlight = nil
	rig.Tails = nil
	rig.HagoNodes = nil
end

-- Aplicacao leve em ViewportFrame (TeamCards / Equipe / Altar do Despertar):
-- ViewportFrames nao renderizam ParticleEmitters/Beams, mas renderizam a Meia Mascara Hollow 3D do Ichigo!
function AwakeningVfx.ApplyViewportPreview(model: Model, characterId: string?, awakened: boolean?)
	if not model or not awakened then
		return
	end
	if characterId == "Ichigo" then
		pcall(attachIchigoMaskPart, model, true)
	end
end

-- Pulso cinematografico quando a Passiva Secreta dispara em batalha (MantoDaRaposa / DespertarHollow / VontadeDeD)
function AwakeningVfx.PlayPassiveBurst(model: Model?, passiveId: string?)
	if not model or not model.Parent or typeof(passiveId) ~= "string" then
		return
	end
	local torso = getTorsoAnchor(model)
	if not torso then
		return
	end

	local cMain: Color3
	local cSec: Color3
	local texMain: string
	local burstMain: number
	local burstSparks: number
	local lightCol: Color3

	if passiveId == "MantoDaRaposa" then
		cMain = Color3.fromRGB(255, 86, 16)
		cSec = Color3.fromRGB(255, 224, 92)
		texMain = TEX.Flame
		burstMain = 36
		burstSparks = 24
		lightCol = Color3.fromRGB(255, 96, 20)
	elseif passiveId == "DespertarHollow" then
		cMain = Color3.fromRGB(235, 24, 52)
		cSec = Color3.fromRGB(255, 206, 76)
		texMain = TEX.Flame
		burstMain = 34
		burstSparks = 22
		lightCol = Color3.fromRGB(240, 28, 56)
	elseif passiveId == "VontadeDeD" then
		cMain = Color3.fromRGB(255, 255, 255)
		cSec = Color3.fromRGB(255, 222, 108)
		texMain = TEX.Puff
		burstMain = 30
		burstSparks = 20
		lightCol = Color3.fromRGB(255, 248, 220)
	else
		return
	end

	local s = computeScale(model)
	local att = Instance.new("Attachment")
	att.Name = "SecretPassiveBurst_" .. passiveId
	att.Position = Vector3.new(0, 0.25 * s, 0)
	att.Parent = torso

	local mainEm = Instance.new("ParticleEmitter")
	mainEm.Texture = texMain
	mainEm.Color = ColorSequence.new(cSec, cMain)
	mainEm.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.45 * s),
		NumberSequenceKeypoint.new(0.4, 1.35 * s),
		NumberSequenceKeypoint.new(1, 0),
	})
	mainEm.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.25),
		NumberSequenceKeypoint.new(0.65, 0.48),
		NumberSequenceKeypoint.new(1, 1),
	})
	mainEm.Lifetime = NumberRange.new(0.45, 0.78)
	mainEm.Rate = 0
	mainEm.Speed = NumberRange.new(4.5 * s, 9.5 * s)
	mainEm.SpreadAngle = Vector2.new(180, 180)
	mainEm.Acceleration = Vector3.new(0, 3.2 * s, 0)
	mainEm.Rotation = NumberRange.new(0, 360)
	mainEm.RotSpeed = NumberRange.new(-90, 90)
	mainEm.LightEmission = if passiveId == "VontadeDeD" then 0.55 else 0.92
	mainEm.Drag = 3.2
	mainEm.Parent = att

	local sparkEm = Instance.new("ParticleEmitter")
	sparkEm.Texture = TEX.Spark
	sparkEm.Color = ColorSequence.new(Color3.fromRGB(255, 255, 255), cSec)
	sparkEm.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.14 * s),
		NumberSequenceKeypoint.new(0.5, 0.24 * s),
		NumberSequenceKeypoint.new(1, 0),
	})
	sparkEm.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.1),
		NumberSequenceKeypoint.new(0.75, 0.3),
		NumberSequenceKeypoint.new(1, 1),
	})
	sparkEm.Lifetime = NumberRange.new(0.40, 0.72)
	sparkEm.Rate = 0
	sparkEm.Speed = NumberRange.new(6.0 * s, 12.0 * s)
	sparkEm.SpreadAngle = Vector2.new(180, 180)
	sparkEm.Acceleration = Vector3.new(0, 4.0 * s, 0)
	sparkEm.LightEmission = 1.0
	sparkEm.Drag = 2.8
	sparkEm.Parent = att

	local flash = Instance.new("PointLight")
	flash.Color = lightCol
	flash.Brightness = 3.4
	flash.Range = 14 * s
	flash.Shadows = false
	flash.Parent = att

	mainEm:Emit(burstMain)
	sparkEm:Emit(burstSparks)

	TweenService:Create(flash, TweenInfo.new(0.55, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		Brightness = 0,
		Range = 2 * s,
	}):Play()

	task.delay(0.95, function()
		if att.Parent then
			att:Destroy()
		end
	end)
end

return AwakeningVfx
