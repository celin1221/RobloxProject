--!strict
--[[
	AwakeningVfx (ReplicatedStorage/AwakeningVfx — Camada 4 / Shared Client Visuals)
	Visuais exclusivos das Passivas Secretas / Despertar para os 3 Epicos Iniciais:
	  1. Naruto (`MantoDaRaposa`): Manto da Kyuubi bem visivel com chakra vermelho-alaranjado
	     cobrindo o CORPO TODO (tronco, cabeca, bracos e pernas) + EXATAMENTE 4 CAUDAS
	     volumosas e flamejantes em 3 camadas de Beam (corpo carmesim denso + aura fogo + nucleo).
	  2. Ichigo (`DespertarHollow`): Meia Mascara Hollow 3D esculpida sob medida no Head_Mesh
	     (ReplicatedStorage/AwakeningAssets/IchigoHollowMask) + aura fluida de Reiatsu sombria/carmesim.
	  3. Luffy (`VontadeDeD`): Hagoromo de Fumaca branco-acinzentado bem visivel (3 camadas de
	     Beam com contraste real + nuvens fofas acopladas) ACABANDO EM FUMACA SOLTA nas duas pontas
	     + vapor branco-acinzentado emanando do corpo todo (ombros, bracos, tronco e pernas).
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

-- Fallback de proporcao exata medida na cabeca do Ichigo para a Meia Mascara Hollow v3 (glTF -> RotY = 180)
local DEFAULT_MASK_REL_FRAC = Vector3.new(-0.15424, -0.24343, -0.27627)
local DEFAULT_MASK_SIZE_FRAC = Vector3.new(0.53853, 0.45012, 0.32348)
local DEFAULT_MASK_ROT_Y_DEG = 180

-- Configuracao canonica das 4 CAUDAS da Kyuubi do Naruto (leque alto, espesso e dramatico igual a referencia)
local KYUUBI_TAILS = {
	{ Name = "Tail1", YawDeg = -66, PitchDeg = 28, Length = 7.60, Phase = 0.00, SwayAmp = 0.56, CurveOut = -1.40 },
	{ Name = "Tail2", YawDeg = -26, PitchDeg = 60, Length = 8.40, Phase = 1.55, SwayAmp = 0.46, CurveOut = -0.78 },
	{ Name = "Tail3", YawDeg = 26, PitchDeg = 60, Length = 8.40, Phase = 3.10, SwayAmp = 0.46, CurveOut = 0.78 },
	{ Name = "Tail4", YawDeg = 66, PitchDeg = 28, Length = 7.60, Phase = 4.65, SwayAmp = 0.56, CurveOut = 1.40 },
}

-- 7 pontos de controle do Hagoromo de Fumaca do Luffy (arco nitido branco-acinzentado sobre os ombros/nuca acabando em fumaca)
-- Em espaco local do UpperTorso (+Z = costas, -Z = frente, +Y = cima, -X = esquerda, +X = direita)
local HAGOROMO_POINTS = {
	{ Pos = Vector3.new(-2.45, -0.58, -0.52), AmpY = 0.22, AmpX = 0.14, AmpZ = 0.12, Phase = 0.00 },
	{ Pos = Vector3.new(-2.82, 0.58, 0.30), AmpY = 0.15, AmpX = 0.09, AmpZ = 0.09, Phase = 0.85 },
	{ Pos = Vector3.new(-1.90, 1.72, 0.88), AmpY = 0.11, AmpX = 0.06, AmpZ = 0.07, Phase = 1.70 },
	{ Pos = Vector3.new(0.00, 2.18, 1.24), AmpY = 0.09, AmpX = 0.00, AmpZ = 0.07, Phase = 2.55 },
	{ Pos = Vector3.new(1.90, 1.72, 0.88), AmpY = 0.11, AmpX = -0.06, AmpZ = 0.07, Phase = 3.40 },
	{ Pos = Vector3.new(2.82, 0.58, 0.30), AmpY = 0.15, AmpX = -0.09, AmpZ = 0.09, Phase = 4.25 },
	{ Pos = Vector3.new(2.45, -0.58, -0.52), AmpY = 0.22, AmpX = -0.14, AmpZ = 0.12, Phase = 5.10 },
}

-- Larguras esculpidas do Hagoromo (faixa de nuvem definida e legivel no arco alto, afinando ate virar fumaca nas pontas)
local HAGOROMO_WIDTHS = { 0.16, 0.74, 0.98, 1.10, 0.98, 0.74, 0.16 }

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
	CurveOut: number,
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

-- Coleta todas as partes visuais principais do corpo (tronco, cabeca, bracos, pernas) para envolver o corpo todo!
local function collectBodyParts(model: Model, includeHead: boolean): { { Part: BasePart, Tag: string, SizeMult: number, RateMult: number } }
	local out = {}
	local function addFirst(names: { string }, tag: string, sizeMult: number, rateMult: number)
		for _, n in ipairs(names) do
			local p = model:FindFirstChild(n)
			if p and p:IsA("BasePart") then
				table.insert(out, { Part = p, Tag = tag, SizeMult = sizeMult, RateMult = rateMult })
				return
			end
		end
	end

	addFirst({ "Torso_Mesh", "UpperTorso", "Torso" }, "Torso", 1.15, 1.35)
	if includeHead then
		addFirst({ "Head_Mesh", "Head" }, "Head", 0.78, 0.72)
	end
	addFirst({ "LeftArm_Mesh", "LeftLowerArm", "LeftUpperArm", "Left Arm" }, "LeftArm", 0.76, 0.85)
	addFirst({ "RightArm_Mesh", "RightLowerArm", "RightUpperArm", "Right Arm" }, "RightArm", 0.76, 0.85)
	addFirst({ "LeftLeg_Mesh", "LeftLowerLeg", "LeftUpperLeg", "Left Leg" }, "LeftLeg", 0.80, 0.85)
	addFirst({ "RightLeg_Mesh", "RightLowerLeg", "RightUpperLeg", "Right Leg" }, "RightLeg", 0.80, 0.85)
	return out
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

-- Cria e posiciona a Meia Mascara Hollow 3D no Head_Mesh do Ichigo (mundo 3D e ViewportFrames)
local function attachIchigoMaskPart(model: Model, anchoredForViewport: boolean): MeshPart?
	local tmpl = getHollowMaskTemplate()
	local headMesh = getHeadAnchor(model)
	if not tmpl or not headMesh then
		return nil
	end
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
	local rotYAttr = tmpl:GetAttribute("RotYDeg")
	local relFrac = if typeof(rf) == "Vector3" then rf else DEFAULT_MASK_REL_FRAC
	local sizeFrac = if typeof(sf) == "Vector3" then sf else DEFAULT_MASK_SIZE_FRAC
	local rotY = math.rad(if typeof(rotYAttr) == "number" then rotYAttr else DEFAULT_MASK_ROT_Y_DEG)

	local hs = headMesh.Size
	mask.Size = Vector3.new(hs.X * sizeFrac.X, hs.Y * sizeFrac.Y, hs.Z * sizeFrac.Z)
	mask.CFrame = headMesh.CFrame * CFrame.new(hs.X * relFrac.X, hs.Y * relFrac.Y, hs.Z * relFrac.Z) * CFrame.Angles(0, rotY, 0)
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
-- 1. NARUTO: MANTO DA KYUUBI NO CORPO TODO + 4 CAUDAS VOLUMOSAS
--------------------------------------------------------------------
local function buildNarutoKyuubi(rig: AwakenedRig)
	local torso = getTorsoAnchor(rig.Model)
	local lower = getLowerTorsoAnchor(rig.Model)
	if not torso or not lower then
		return
	end
	local s = rig.Scale
	local on = rig.FxEnabled and not rig.Hidden

	-- A. MANTO DE CHAKRA FERVENTE NO CORPO TODO (Torso, Cabeca, Bracos e Pernas!)
	-- Silhueta vermelha profunda atras (ZOffset negativo) + veu de chamas na frente (ZOffset positivo fora da malha!)
	local bodyParts = collectBodyParts(rig.Model, true)
	local denseCloakColor = ColorSequence.new({
		ColorSequenceKeypoint.new(0.0, Color3.fromRGB(238, 34, 8)),
		ColorSequenceKeypoint.new(0.38, Color3.fromRGB(204, 16, 4)),
		ColorSequenceKeypoint.new(0.76, Color3.fromRGB(142, 8, 2)),
		ColorSequenceKeypoint.new(1.0, Color3.fromRGB(88, 4, 2)),
	})
	local brightFlameColor = ColorSequence.new({
		ColorSequenceKeypoint.new(0.0, Color3.fromRGB(255, 168, 32)),
		ColorSequenceKeypoint.new(0.35, Color3.fromRGB(255, 58, 8)),
		ColorSequenceKeypoint.new(0.78, Color3.fromRGB(205, 16, 4)),
		ColorSequenceKeypoint.new(1.0, Color3.fromRGB(135, 6, 2)),
	})

	for _, bp in ipairs(bodyParts) do
		local isHead = bp.Tag == "Head"
		local isTorso = bp.Tag == "Torso"
		local isLimb = not isHead and not isTorso

		-- Camada 1 (Silhueta Exterior Densa): contorno borbulhante de chakra carmesim abracando CADA braco, perna, tronco e cabeca!
		-- Cabeca/tronco mais justos para destacar as 4 caudas; bracos e pernas bem marcados para envolver o corpo todo!
		local backScale = if isHead then 0.68 elseif isTorso then 0.86 else 1.22
		local dense = Instance.new("ParticleEmitter")
		dense.Name = "KyuubiBodyDense_" .. bp.Tag
		dense.Texture = TEX.Smoke
		dense.Color = denseCloakColor
		dense.Size = NumberSequence.new({
			NumberSequenceKeypoint.new(0.0, 0.56 * bp.SizeMult * backScale * s),
			NumberSequenceKeypoint.new(0.35, 1.24 * bp.SizeMult * backScale * s),
			NumberSequenceKeypoint.new(0.75, 0.92 * bp.SizeMult * backScale * s),
			NumberSequenceKeypoint.new(1.0, 0.0),
		})
		dense.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0.0, if isHead then 0.62 else 0.40),
			NumberSequenceKeypoint.new(0.24, if isHead then 0.28 elseif isLimb then 0.06 else 0.14),
			NumberSequenceKeypoint.new(0.72, if isHead then 0.48 else 0.26),
			NumberSequenceKeypoint.new(1.0, 1.0),
		})
		dense.Lifetime = NumberRange.new(0.42, 0.74)
		dense.Rate = math.floor((if isHead then 14 elseif isLimb then 26 else 18) * bp.RateMult)
		dense.Speed = NumberRange.new(0.65 * s, 1.65 * s)
		dense.SpreadAngle = Vector2.new(40, 40)
		dense.Acceleration = Vector3.new(0, 3.8 * s, 0)
		dense.Rotation = NumberRange.new(0, 360)
		dense.RotSpeed = NumberRange.new(-95, 95)
		dense.LightEmission = 0.12
		dense.LightInfluence = 0.05
		dense.Drag = 2.4
		dense.Shape = Enum.ParticleEmitterShape.Box
		dense.ShapeStyle = Enum.ParticleEmitterShapeStyle.Surface
		dense.ShapeInOut = Enum.ParticleEmitterShapeInOut.Outward
		dense.ZOffset = if isTorso then -0.88 * s elseif isHead then -0.85 * s else -0.52 * s
		dense.LockedToPart = true
		dense.Enabled = on
		dense.Parent = bp.Part
		track(rig, dense, true)

		-- Camada 2 (Veu de Chamas Sobre o Corpo): fogo vermelho-laranja lambendo visivelmente a frente dos bracos, tronco e pernas!
		local glow = Instance.new("ParticleEmitter")
		glow.Name = "KyuubiBodyFlame_" .. bp.Tag
		glow.Texture = TEX.Fire
		glow.Color = brightFlameColor
		glow.Size = NumberSequence.new({
			NumberSequenceKeypoint.new(0.0, 0.44 * bp.SizeMult * s),
			NumberSequenceKeypoint.new(0.36, (if isLimb then 1.18 else 0.95) * bp.SizeMult * s),
			NumberSequenceKeypoint.new(0.78, 0.62 * bp.SizeMult * s),
			NumberSequenceKeypoint.new(1.0, 0.0),
		})
		glow.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0.0, if isHead then 0.74 else 0.50),
			NumberSequenceKeypoint.new(0.26, if isHead then 0.42 else 0.20),
			NumberSequenceKeypoint.new(0.76, 0.50),
			NumberSequenceKeypoint.new(1.0, 1.0),
		})
		glow.Lifetime = NumberRange.new(0.38, 0.66)
		glow.Rate = math.floor((if isLimb then 20 else 13) * bp.RateMult)
		glow.Speed = NumberRange.new(0.95 * s, 2.35 * s)
		glow.SpreadAngle = Vector2.new(36, 36)
		glow.Acceleration = Vector3.new(0, 4.4 * s, 0)
		glow.Rotation = NumberRange.new(0, 360)
		glow.RotSpeed = NumberRange.new(-85, 85)
		glow.LightEmission = 0.28
		glow.LightInfluence = 0.04
		glow.Drag = 2.0
		glow.Shape = Enum.ParticleEmitterShape.Box
		glow.ShapeStyle = Enum.ParticleEmitterShapeStyle.Surface
		glow.ShapeInOut = Enum.ParticleEmitterShapeInOut.Outward
		glow.ZOffset = if isHead then -0.55 * s else 0.88 * s
		glow.LockedToPart = true
		glow.Enabled = on
		glow.Parent = bp.Part
		track(rig, glow, true)
	end

	-- Attachment central no torso para chamas livres subindo acima dos ombros/cabeca + brasas + luz
	local cloakAtt = Instance.new("Attachment")
	cloakAtt.Name = "KyuubiCloakAttachment"
	cloakAtt.Position = Vector3.new(0, 0.10 * s, 0)
	cloakAtt.Parent = torso
	track(rig, cloakAtt, false)

	local risingFlames = Instance.new("ParticleEmitter")
	risingFlames.Name = "KyuubiChakraWisps"
	risingFlames.Texture = TEX.Fire
	risingFlames.Color = brightFlameColor
	risingFlames.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0.0, 0.52 * s),
		NumberSequenceKeypoint.new(0.40, 1.38 * s),
		NumberSequenceKeypoint.new(1.0, 0.0),
	})
	risingFlames.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0.0, 0.62),
		NumberSequenceKeypoint.new(0.25, 0.22),
		NumberSequenceKeypoint.new(0.78, 0.56),
		NumberSequenceKeypoint.new(1.0, 1.0),
	})
	risingFlames.Lifetime = NumberRange.new(0.58, 1.05)
	risingFlames.Rate = 22
	risingFlames.Speed = NumberRange.new(1.8 * s, 3.8 * s)
	risingFlames.SpreadAngle = Vector2.new(34, 34)
	risingFlames.Acceleration = Vector3.new(0, 5.2 * s, 0)
	risingFlames.Rotation = NumberRange.new(0, 360)
	risingFlames.RotSpeed = NumberRange.new(-80, 80)
	risingFlames.LightEmission = 0.40
	risingFlames.LightInfluence = 0.05
	risingFlames.ZOffset = -0.35 * s
	risingFlames.Drag = 1.5
	risingFlames.Enabled = on
	risingFlames.Parent = cloakAtt
	track(rig, risingFlames, true)

	local embers = Instance.new("ParticleEmitter")
	embers.Name = "KyuubiEmbers"
	embers.Texture = TEX.Spark
	embers.Color = ColorSequence.new(Color3.fromRGB(255, 224, 96), Color3.fromRGB(255, 58, 10))
	embers.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0.0, 0.10 * s),
		NumberSequenceKeypoint.new(0.5, 0.21 * s),
		NumberSequenceKeypoint.new(1.0, 0.0),
	})
	embers.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0.0, 0.15),
		NumberSequenceKeypoint.new(0.75, 0.22),
		NumberSequenceKeypoint.new(1.0, 1.0),
	})
	embers.Lifetime = NumberRange.new(0.65, 1.25)
	embers.Rate = 14
	embers.Speed = NumberRange.new(2.4 * s, 4.8 * s)
	embers.SpreadAngle = Vector2.new(55, 55)
	embers.Acceleration = Vector3.new(0, 4.2 * s, 0)
	embers.LightEmission = 0.90
	embers.Enabled = on
	embers.Parent = cloakAtt
	track(rig, embers, true)

	-- B. EXATAMENTE 4 CAUDAS VOLUMOSAS E CONTINUAS DA KYUUBI (CurveSize0/1 POSITIVOS -> zero dobra/emenda!)
	local tails: { TailRig } = {}
	local rootOffsetY = if lower.Name == "LowerTorso" then 0.22 * s else -0.58 * s
	local rootOffsetZ = 0.56 * s

	local bodyTailColorA = ColorSequence.new({
		ColorSequenceKeypoint.new(0.0, Color3.fromRGB(205, 18, 4)),
		ColorSequenceKeypoint.new(0.50, Color3.fromRGB(165, 10, 4)),
		ColorSequenceKeypoint.new(1.0, Color3.fromRGB(115, 6, 2)),
	})
	local bodyTailColorB = ColorSequence.new({
		ColorSequenceKeypoint.new(0.0, Color3.fromRGB(242, 42, 8)),
		ColorSequenceKeypoint.new(0.48, Color3.fromRGB(212, 18, 4)),
		ColorSequenceKeypoint.new(1.0, Color3.fromRGB(148, 8, 4)),
	})
	local outerColor = ColorSequence.new({
		ColorSequenceKeypoint.new(0.0, Color3.fromRGB(255, 96, 14)),
		ColorSequenceKeypoint.new(0.45, Color3.fromRGB(242, 34, 8)),
		ColorSequenceKeypoint.new(1.0, Color3.fromRGB(192, 14, 4)),
	})

	local bodyTransSeg1 = NumberSequence.new({
		NumberSequenceKeypoint.new(0.0, 0.04),
		NumberSequenceKeypoint.new(0.5, 0.01),
		NumberSequenceKeypoint.new(1.0, 0.02),
	})
	local bodyTransSeg2 = NumberSequence.new({
		NumberSequenceKeypoint.new(0.0, 0.02),
		NumberSequenceKeypoint.new(0.74, 0.06),
		NumberSequenceKeypoint.new(1.0, 0.30),
	})
	local midTransSeg1 = NumberSequence.new({
		NumberSequenceKeypoint.new(0.0, 0.10),
		NumberSequenceKeypoint.new(0.5, 0.05),
		NumberSequenceKeypoint.new(1.0, 0.06),
	})
	local midTransSeg2 = NumberSequence.new({
		NumberSequenceKeypoint.new(0.0, 0.06),
		NumberSequenceKeypoint.new(0.72, 0.12),
		NumberSequenceKeypoint.new(1.0, 0.42),
	})
	local outerTransSeg1 = NumberSequence.new({
		NumberSequenceKeypoint.new(0.0, 0.16),
		NumberSequenceKeypoint.new(0.5, 0.08),
		NumberSequenceKeypoint.new(1.0, 0.10),
	})
	local outerTransSeg2 = NumberSequence.new({
		NumberSequenceKeypoint.new(0.0, 0.10),
		NumberSequenceKeypoint.new(0.72, 0.18),
		NumberSequenceKeypoint.new(1.0, 0.50),
	})

	for idx, cfg in ipairs(KYUUBI_TAILS) do
		local yaw = math.rad(cfg.YawDeg)
		local pitch = math.rad(cfg.PitchDeg)
		local dir = Vector3.new(
			math.sin(yaw) * math.cos(pitch),
			math.sin(pitch),
			math.cos(yaw) * math.cos(pitch)
		).Unit
		local right = Vector3.new(math.cos(yaw), 0, -math.sin(yaw)).Unit
		local up = right:Cross(dir).Unit
		local len = cfg.Length * s

		local spreadX = math.sin(yaw) * 0.28 * s
		local basePos = Vector3.new(spreadX, rootOffsetY, rootOffsetZ)
		local midPos0 = basePos + dir * (len * 0.50) + up * (0.55 * s) + right * (cfg.CurveOut * 0.52 * s)
		local tipPos0 = basePos + dir * len + up * (1.45 * s) + right * (cfg.CurveOut * 0.22 * s)

		-- Tangentes C1 continuas na base, meio e ponta -> curva em S organica SEM NENHUMA DOBRA!
		local baseAxis = (midPos0 - basePos).Unit
		local midAxis = (tipPos0 - basePos).Unit
		local tipAxis = (tipPos0 - midPos0 + Vector3.new(0, 0.75 * s, 0)).Unit

		local baseAtt = Instance.new("Attachment")
		baseAtt.Name = "Kyuubi" .. cfg.Name .. "_Base"
		baseAtt.Position = basePos
		baseAtt.Axis = baseAxis
		baseAtt.Parent = lower
		track(rig, baseAtt, false)

		local midAtt = Instance.new("Attachment")
		midAtt.Name = "Kyuubi" .. cfg.Name .. "_Mid"
		midAtt.Position = midPos0
		midAtt.Axis = midAxis
		midAtt.Parent = lower
		track(rig, midAtt, false)

		local tipAtt = Instance.new("Attachment")
		tipAtt.Name = "Kyuubi" .. cfg.Name .. "_Tip"
		tipAtt.Position = tipPos0
		tipAtt.Axis = tipAxis
		tipAtt.Parent = lower
		track(rig, tipAtt, false)

		-- 2 camadas TEX.Smoke com TextureLength/Speed defasados + 1 camada TEX.Fire -> corpo continuo SEM buracos e SEM barra!
		-- ATENCAO: No Roblox Beam, P2 = A1.Pos - A1.Axis * CurveSize1 -> CurveSize1 DEVE SER POSITIVO para continuidade C1!
		local function makeTailBeam(name: string, a0: Attachment, a1: Attachment, tex: string, speed: number, texLen: number, col: ColorSequence, trans: NumberSequence, w0: number, w1: number, c0: number, c1: number, lightEm: number, lightInf: number, zOff: number)
			local bm = Instance.new("Beam")
			bm.Name = name
			bm.Attachment0 = a0
			bm.Attachment1 = a1
			bm.Texture = tex
			bm.TextureMode = Enum.TextureMode.Wrap
			bm.TextureSpeed = speed
			bm.TextureLength = texLen * s
			bm.Color = col
			bm.Transparency = trans
			bm.Width0 = w0
			bm.Width1 = w1
			bm.CurveSize0 = c0
			bm.CurveSize1 = c1
			bm.Segments = 18
			bm.FaceCamera = true
			bm.LightEmission = lightEm
			bm.LightInfluence = lightInf
			bm.ZOffset = zOff
			bm.Enabled = on
			bm.Parent = lower
			track(rig, bm, true)
		end

		local segCurve = len * 0.16
		-- Segmento 1 (Base -> Mid): engrossa dramaticamente no corpo da cauda (CurveSize0 > 0, CurveSize1 > 0!)
		makeTailBeam("Kyuubi" .. cfg.Name .. "_BodyA1", baseAtt, midAtt, TEX.Smoke, 2.1, 2.0, bodyTailColorA, bodyTransSeg1, 1.15 * s, 2.45 * s, segCurve, segCurve, 0.08, 0.05, -0.08)
		makeTailBeam("Kyuubi" .. cfg.Name .. "_BodyB1", baseAtt, midAtt, TEX.Smoke, 3.2, 3.1, bodyTailColorB, midTransSeg1, 1.25 * s, 2.65 * s, segCurve, segCurve, 0.22, 0.05, 0.0)
		makeTailBeam("Kyuubi" .. cfg.Name .. "_Outer1", baseAtt, midAtt, TEX.Fire, 3.8, 2.3, outerColor, outerTransSeg1, 1.38 * s, 2.85 * s, segCurve, segCurve, 0.50, 0.02, 0.06)

		-- Segmento 2 (Mid -> Tip): afina em ponta flamejante dramatica (Width0 == Seg1.Width1, CurveSize0/1 > 0!)
		makeTailBeam("Kyuubi" .. cfg.Name .. "_BodyA2", midAtt, tipAtt, TEX.Smoke, 2.3, 2.0, bodyTailColorA, bodyTransSeg2, 2.45 * s, 0.16 * s, segCurve, segCurve * 0.75, 0.08, 0.05, -0.08)
		makeTailBeam("Kyuubi" .. cfg.Name .. "_BodyB2", midAtt, tipAtt, TEX.Smoke, 3.4, 3.1, bodyTailColorB, midTransSeg2, 2.65 * s, 0.22 * s, segCurve, segCurve * 0.75, 0.22, 0.05, 0.0)
		makeTailBeam("Kyuubi" .. cfg.Name .. "_Outer2", midAtt, tipAtt, TEX.Fire, 4.0, 2.3, outerColor, outerTransSeg2, 2.85 * s, 0.26 * s, segCurve, segCurve * 0.75, 0.50, 0.02, 0.06)

		-- Volume fervente suave ao longo da cauda (sem criar bola exagerada no meio)
		local midSmoke = Instance.new("ParticleEmitter")
		midSmoke.Name = "Kyuubi" .. cfg.Name .. "_MidSmoke"
		midSmoke.Texture = TEX.Smoke
		midSmoke.Color = bodyTailColorB
		midSmoke.Size = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.48 * s),
			NumberSequenceKeypoint.new(0.42, 0.88 * s),
			NumberSequenceKeypoint.new(1, 0.10 * s),
		})
		midSmoke.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.52),
			NumberSequenceKeypoint.new(0.30, 0.22),
			NumberSequenceKeypoint.new(1, 1),
		})
		midSmoke.Lifetime = NumberRange.new(0.38, 0.68)
		midSmoke.Rate = 8
		midSmoke.Speed = NumberRange.new(0.45 * s, 1.35 * s)
		midSmoke.SpreadAngle = Vector2.new(45, 45)
		midSmoke.Acceleration = Vector3.new(0, 2.6 * s, 0)
		midSmoke.Rotation = NumberRange.new(0, 360)
		midSmoke.RotSpeed = NumberRange.new(-75, 75)
		midSmoke.LightEmission = 0.16
		midSmoke.LightInfluence = 0.05
		midSmoke.LockedToPart = true
		midSmoke.Enabled = on
		midSmoke.Parent = midAtt
		track(rig, midSmoke, true)

		local midFlame = Instance.new("ParticleEmitter")
		midFlame.Name = "Kyuubi" .. cfg.Name .. "_MidFlame"
		midFlame.Texture = TEX.Fire
		midFlame.Color = outerColor
		midFlame.Size = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.42 * s),
			NumberSequenceKeypoint.new(0.4, 0.86 * s),
			NumberSequenceKeypoint.new(1, 0),
		})
		midFlame.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.52),
			NumberSequenceKeypoint.new(0.28, 0.24),
			NumberSequenceKeypoint.new(1, 1),
		})
		midFlame.Lifetime = NumberRange.new(0.34, 0.60)
		midFlame.Rate = 9
		midFlame.Speed = NumberRange.new(0.8 * s, 2.0 * s)
		midFlame.SpreadAngle = Vector2.new(44, 44)
		midFlame.Acceleration = Vector3.new(0, 3.6 * s, 0)
		midFlame.Rotation = NumberRange.new(0, 360)
		midFlame.LightEmission = 0.44
		midFlame.LightInfluence = 0.04
		midFlame.Enabled = on
		midFlame.Parent = midAtt
		track(rig, midFlame, true)

		local tipFlame = Instance.new("ParticleEmitter")
		tipFlame.Name = "Kyuubi" .. cfg.Name .. "_TipFlame"
		tipFlame.Texture = TEX.Fire
		tipFlame.Color = outerColor
		tipFlame.Size = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.30 * s),
			NumberSequenceKeypoint.new(0.45, 0.68 * s),
			NumberSequenceKeypoint.new(1, 0),
		})
		tipFlame.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.32),
			NumberSequenceKeypoint.new(0.65, 0.38),
			NumberSequenceKeypoint.new(1, 1),
		})
		tipFlame.Lifetime = NumberRange.new(0.34, 0.62)
		tipFlame.Rate = 10
		tipFlame.Speed = NumberRange.new(1.1 * s, 2.6 * s)
		tipFlame.SpreadAngle = Vector2.new(42, 42)
		tipFlame.Acceleration = Vector3.new(0, 3.2 * s, 0)
		tipFlame.LightEmission = 0.56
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
			CurveOut = cfg.CurveOut * s,
			BasePos = basePos,
		}
	end

	rig.Tails = tails
	makeLight(rig, cloakAtt, Color3.fromRGB(255, 68, 12), 1.85, 13.0 * s)
	-- Highlight marcante: veu vermelho-laranja translucido + borda brilhante no corpo inteiro (igual a imagem!)
	makeHighlight(rig, Color3.fromRGB(224, 24, 6), 0.52, Color3.fromRGB(255, 64, 10), 0.0)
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
		eyeAtt.Position = Vector3.new(0.06 * s, 0.10 * s, 0.20 * s)
		eyeAtt.Parent = mask
		track(rig, eyeAtt, false)

		local eyeWisp = Instance.new("ParticleEmitter")
		eyeWisp.Name = "HollowEyeWisp"
		eyeWisp.Texture = TEX.SoftGlow
		eyeWisp.Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0.0, Color3.fromRGB(255, 224, 72)),
			ColorSequenceKeypoint.new(0.55, Color3.fromRGB(220, 26, 44)),
			ColorSequenceKeypoint.new(1.0, Color3.fromRGB(96, 10, 24)),
		})
		eyeWisp.Size = NumberSequence.new({
			NumberSequenceKeypoint.new(0.0, 0.07 * s),
			NumberSequenceKeypoint.new(0.45, 0.16 * s),
			NumberSequenceKeypoint.new(1.0, 0.0),
		})
		eyeWisp.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0.0, 0.45),
			NumberSequenceKeypoint.new(0.45, 0.55),
			NumberSequenceKeypoint.new(1.0, 1.0),
		})
		eyeWisp.Lifetime = NumberRange.new(0.28, 0.48)
		eyeWisp.Rate = 4
		eyeWisp.Speed = NumberRange.new(0.4 * s, 1.0 * s)
		eyeWisp.SpreadAngle = Vector2.new(24, 24)
		eyeWisp.Acceleration = Vector3.new(0, 1.8 * s, 0.35 * s)
		eyeWisp.LightEmission = 0.72
		eyeWisp.Enabled = on
		eyeWisp.Parent = eyeAtt
		track(rig, eyeWisp, true)
	end

	-- B. Aura fluida de Reiatsu Hollow (100% particulas puras — nevoa abissal escura + chamas carmesim + faiscas)
	local att = Instance.new("Attachment")
	att.Name = "HollowReiatsuAttachment"
	att.Position = Vector3.new(0, 0.15 * s, 0)
	att.Parent = torso
	track(rig, att, false)

	local bodyTorso = (rig.Model:FindFirstChild("Torso_Mesh") or torso) :: BasePart

	local darkMist = Instance.new("ParticleEmitter")
	darkMist.Name = "HollowReiatsuDark"
	darkMist.Texture = TEX.Smoke
	darkMist.Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0.0, Color3.fromRGB(28, 6, 14)),
		ColorSequenceKeypoint.new(0.5, Color3.fromRGB(14, 4, 12)),
		ColorSequenceKeypoint.new(1.0, Color3.fromRGB(6, 2, 8)),
	})
	darkMist.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0.0, 0.85 * s),
		NumberSequenceKeypoint.new(0.45, 1.85 * s),
		NumberSequenceKeypoint.new(1.0, 0.55 * s),
	})
	darkMist.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0.0, 0.72),
		NumberSequenceKeypoint.new(0.26, 0.22),
		NumberSequenceKeypoint.new(0.76, 0.55),
		NumberSequenceKeypoint.new(1.0, 1.0),
	})
	darkMist.Lifetime = NumberRange.new(0.75, 1.25)
	darkMist.Rate = 20
	darkMist.Speed = NumberRange.new(1.2 * s, 2.6 * s)
	darkMist.SpreadAngle = Vector2.new(38, 38)
	darkMist.Acceleration = Vector3.new(0, 3.2 * s, 0)
	darkMist.Rotation = NumberRange.new(0, 360)
	darkMist.RotSpeed = NumberRange.new(-55, 55)
	darkMist.LightEmission = 0.0
	darkMist.LightInfluence = 0.15
	darkMist.Drag = 1.6
	darkMist.Shape = Enum.ParticleEmitterShape.Box
	darkMist.ShapeStyle = Enum.ParticleEmitterShapeStyle.Surface
	darkMist.ShapeInOut = Enum.ParticleEmitterShapeInOut.Outward
	darkMist.ZOffset = -0.88 * s
	darkMist.Enabled = on
	darkMist.Parent = bodyTorso
	track(rig, darkMist, true)

	local crimsonFlame = Instance.new("ParticleEmitter")
	crimsonFlame.Name = "HollowReiatsuCrimson"
	crimsonFlame.Texture = TEX.Fire
	crimsonFlame.Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0.0, Color3.fromRGB(242, 34, 52)),
		ColorSequenceKeypoint.new(0.42, Color3.fromRGB(190, 14, 34)),
		ColorSequenceKeypoint.new(1.0, Color3.fromRGB(82, 4, 18)),
	})
	crimsonFlame.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0.0, 0.55 * s),
		NumberSequenceKeypoint.new(0.40, 1.38 * s),
		NumberSequenceKeypoint.new(1.0, 0.0),
	})
	crimsonFlame.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0.0, 0.64),
		NumberSequenceKeypoint.new(0.25, 0.18),
		NumberSequenceKeypoint.new(0.76, 0.52),
		NumberSequenceKeypoint.new(1.0, 1.0),
	})
	crimsonFlame.Lifetime = NumberRange.new(0.55, 1.05)
	crimsonFlame.Rate = 22
	crimsonFlame.Speed = NumberRange.new(1.9 * s, 3.8 * s)
	crimsonFlame.SpreadAngle = Vector2.new(36, 36)
	crimsonFlame.Acceleration = Vector3.new(0, 4.6 * s, 0)
	crimsonFlame.Rotation = NumberRange.new(0, 360)
	crimsonFlame.RotSpeed = NumberRange.new(-80, 80)
	crimsonFlame.LightEmission = 0.46
	crimsonFlame.LightInfluence = 0.08
	crimsonFlame.Drag = 1.5
	crimsonFlame.Shape = Enum.ParticleEmitterShape.Box
	crimsonFlame.ShapeStyle = Enum.ParticleEmitterShapeStyle.Surface
	crimsonFlame.ShapeInOut = Enum.ParticleEmitterShapeInOut.Outward
	crimsonFlame.ZOffset = -0.68 * s
	crimsonFlame.Enabled = on
	crimsonFlame.Parent = bodyTorso
	track(rig, crimsonFlame, true)

	local sparks = Instance.new("ParticleEmitter")
	sparks.Name = "HollowReiatsuSparks"
	sparks.Texture = TEX.Spark
	sparks.Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0.0, Color3.fromRGB(255, 58, 76)),
		ColorSequenceKeypoint.new(0.55, Color3.fromRGB(255, 206, 86)),
		ColorSequenceKeypoint.new(1.0, Color3.fromRGB(205, 24, 46)),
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
	sparks.Rate = 10
	sparks.Speed = NumberRange.new(2.2 * s, 4.4 * s)
	sparks.SpreadAngle = Vector2.new(48, 48)
	sparks.Acceleration = Vector3.new(0, 3.6 * s, 0)
	sparks.LightEmission = 0.85
	sparks.Enabled = on
	sparks.Parent = att
	track(rig, sparks, true)

	makeLight(rig, att, Color3.fromRGB(215, 28, 52), 1.25, 10.0 * s)
	makeHighlight(rig, Color3.fromRGB(135, 10, 26), 0.90, Color3.fromRGB(224, 28, 52), 0.18)
end

--------------------------------------------------------------------
-- 3. LUFFY: HAGOROMO DE FUMACA BRANCO-ACINZENTADO ACABANDO EM FUMACA + VAPOR CORPORAL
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

	-- Orienta tangentes continuas para curva organica suave em torno dos ombros/nuca
	for i = 1, #nodes do
		local prevP = nodes[math.max(1, i - 1)].BasePos
		local nextP = nodes[math.min(#nodes, i + 1)].BasePos
		local tang = nextP - prevP
		if tang.Magnitude > 0.01 then
			nodes[i].Att.Axis = tang.Unit
		end
	end

	-- Paleta de fumaca BRANCO-ACINZENTADA de alto contraste (sombra cinza-prata + corpo branco-acinzentado -> arco nitido contra ceu azul!)
	local smokeShadowColor = ColorSequence.new({
		ColorSequenceKeypoint.new(0.0, Color3.fromRGB(96, 104, 118)),
		ColorSequenceKeypoint.new(0.5, Color3.fromRGB(126, 134, 148)),
		ColorSequenceKeypoint.new(1.0, Color3.fromRGB(92, 100, 114)),
	})
	local smokeBodyColor = ColorSequence.new({
		ColorSequenceKeypoint.new(0.0, Color3.fromRGB(172, 178, 190)),
		ColorSequenceKeypoint.new(0.5, Color3.fromRGB(204, 210, 220)),
		ColorSequenceKeypoint.new(1.0, Color3.fromRGB(156, 164, 176)),
	})
	local smokeSwirlColor = ColorSequence.new({
		ColorSequenceKeypoint.new(0.0, Color3.fromRGB(220, 225, 232)),
		ColorSequenceKeypoint.new(0.5, Color3.fromRGB(184, 190, 202)),
		ColorSequenceKeypoint.new(1.0, Color3.fromRGB(142, 150, 164)),
	})

	-- A. 6 segmentos encadeados em 3 camadas 100% TEX.Smoke (ZERO SoftGlow/estrelinhas, CurveSize0/1 POSITIVOS!)
	-- Nas duas extremidades (isStartTip / isEndTip), a faixa esmaece para 1.0 e dissolve direto em fumaca solta!
	for i = 1, #nodes - 1 do
		local n0 = nodes[i]
		local n1 = nodes[i + 1]
		local segLen = (n1.BasePos - n0.BasePos).Magnitude
		local curveMag = segLen * 0.28
		local w0 = HAGOROMO_WIDTHS[i] * s
		local w1 = HAGOROMO_WIDTHS[i + 1] * s
		local isStartTip = (i == 1)
		local isEndTip = (i == #nodes - 1)

		local shadowTrans = NumberSequence.new({
			NumberSequenceKeypoint.new(0.0, if isStartTip then 0.98 else 0.08),
			NumberSequenceKeypoint.new(0.45, if isStartTip or isEndTip then 0.22 else 0.05),
			NumberSequenceKeypoint.new(1.0, if isEndTip then 0.98 else 0.08),
		})
		local bodyTrans = NumberSequence.new({
			NumberSequenceKeypoint.new(0.0, if isStartTip then 0.98 else 0.04),
			NumberSequenceKeypoint.new(0.5, if isStartTip or isEndTip then 0.18 else 0.03),
			NumberSequenceKeypoint.new(1.0, if isEndTip then 0.98 else 0.04),
		})
		local swirlTrans = NumberSequence.new({
			NumberSequenceKeypoint.new(0.0, if isStartTip then 1.0 else 0.16),
			NumberSequenceKeypoint.new(0.5, if isStartTip or isEndTip then 0.30 else 0.12),
			NumberSequenceKeypoint.new(1.0, if isEndTip then 1.0 else 0.16),
		})

		-- Camada 1: Sombra/Volume cinza-fumo (TextureLength defasado para massa continua sem buracos!)
		local shadowBeam = Instance.new("Beam")
		shadowBeam.Name = "HagoromoShadow_" .. tostring(i)
		shadowBeam.Attachment0 = n0.Att
		shadowBeam.Attachment1 = n1.Att
		shadowBeam.Texture = TEX.Smoke
		shadowBeam.TextureMode = Enum.TextureMode.Wrap
		shadowBeam.TextureLength = 1.45 * s
		shadowBeam.TextureSpeed = 0.38
		shadowBeam.Color = smokeShadowColor
		shadowBeam.Transparency = shadowTrans
		shadowBeam.Width0 = w0 * 1.24
		shadowBeam.Width1 = w1 * 1.24
		shadowBeam.CurveSize0 = curveMag
		shadowBeam.CurveSize1 = curveMag
		shadowBeam.Segments = 14
		shadowBeam.FaceCamera = true
		shadowBeam.LightEmission = 0.0
		shadowBeam.LightInfluence = 0.22
		shadowBeam.ZOffset = -0.10
		shadowBeam.Enabled = on
		shadowBeam.Parent = torso
		track(rig, shadowBeam, true)

		-- Camada 2: Corpo continuo de nuvem branco-acinzentada (TEX.Smoke defasado -> zero estrelinha/corte!)
		local outerBeam = Instance.new("Beam")
		outerBeam.Name = "HagoromoCloud_" .. tostring(i)
		outerBeam.Attachment0 = n0.Att
		outerBeam.Attachment1 = n1.Att
		outerBeam.Texture = TEX.Smoke
		outerBeam.TextureMode = Enum.TextureMode.Wrap
		outerBeam.TextureLength = 1.02 * s
		outerBeam.TextureSpeed = 0.68
		outerBeam.Color = smokeBodyColor
		outerBeam.Transparency = bodyTrans
		outerBeam.Width0 = w0 * 1.04
		outerBeam.Width1 = w1 * 1.04
		outerBeam.CurveSize0 = curveMag
		outerBeam.CurveSize1 = curveMag
		outerBeam.Segments = 14
		outerBeam.FaceCamera = true
		outerBeam.LightEmission = 0.0
		outerBeam.LightInfluence = 0.26
		outerBeam.ZOffset = 0.0
		outerBeam.Enabled = on
		outerBeam.Parent = torso
		track(rig, outerBeam, true)

		-- Camada 3: Redemoinho claro de fumaca fluindo ao longo da faixa
		local innerBeam = Instance.new("Beam")
		innerBeam.Name = "HagoromoCore_" .. tostring(i)
		innerBeam.Attachment0 = n0.Att
		innerBeam.Attachment1 = n1.Att
		innerBeam.Texture = TEX.Smoke
		innerBeam.TextureMode = Enum.TextureMode.Wrap
		innerBeam.TextureLength = 0.78 * s
		innerBeam.TextureSpeed = 1.02
		innerBeam.Color = smokeSwirlColor
		innerBeam.Transparency = swirlTrans
		innerBeam.Width0 = w0 * 0.78
		innerBeam.Width1 = w1 * 0.78
		innerBeam.CurveSize0 = curveMag
		innerBeam.CurveSize1 = curveMag
		innerBeam.Segments = 14
		innerBeam.FaceCamera = true
		innerBeam.LightEmission = 0.0
		innerBeam.LightInfluence = 0.30
		innerBeam.ZOffset = 0.06
		innerBeam.Enabled = on
		innerBeam.Parent = torso
		track(rig, innerBeam, true)
	end

	-- B. Nuvens compactas coladas na faixa do Hagoromo (mantendo o desenho nitido do arco!) + PONTAS ACABANDO EM FUMACA SOLTA!
	local puffSmokeColor = ColorSequence.new({
		ColorSequenceKeypoint.new(0.0, Color3.fromRGB(208, 214, 222)),
		ColorSequenceKeypoint.new(0.5, Color3.fromRGB(154, 162, 176)),
		ColorSequenceKeypoint.new(1.0, Color3.fromRGB(108, 116, 130)),
	})
	for _, nodeIdx in ipairs({ 1, 2, 3, 4, 5, 6, 7 }) do
		local isTip = (nodeIdx == 1 or nodeIdx == 7)
		local puff = Instance.new("ParticleEmitter")
		puff.Name = "HagoromoPuff_" .. tostring(nodeIdx)
		puff.Texture = TEX.Smoke
		puff.Color = puffSmokeColor
		local baseSz = if isTip then 0.52 * s else 0.72 * s
		puff.Size = NumberSequence.new({
			NumberSequenceKeypoint.new(0.0, baseSz * 0.52),
			NumberSequenceKeypoint.new(0.38, baseSz),
			NumberSequenceKeypoint.new(0.80, baseSz * 1.12),
			NumberSequenceKeypoint.new(1.0, baseSz * 0.25),
		})
		puff.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0.0, 0.55),
			NumberSequenceKeypoint.new(0.24, 0.14),
			NumberSequenceKeypoint.new(0.72, 0.34),
			NumberSequenceKeypoint.new(1.0, 1.0),
		})
		puff.Lifetime = NumberRange.new(0.55, 0.92)
		puff.Rate = if isTip then 12 else 14
		puff.Speed = NumberRange.new(0.10 * s, 0.32 * s)
		puff.SpreadAngle = Vector2.new(180, 180)
		puff.Acceleration = Vector3.new(0, 0.35 * s, 0)
		puff.Rotation = NumberRange.new(0, 360)
		puff.RotSpeed = NumberRange.new(-42, 42)
		puff.LightEmission = 0.0
		puff.LightInfluence = 0.26
		puff.Drag = 3.2
		puff.LockedToPart = true
		puff.Enabled = on
		puff.Parent = nodes[nodeIdx].Att
		track(rig, puff, true)

		-- Nas duas pontas (Pt1 e Pt7): rastro direcionado de fumaca branco-acinzentada que se solta da faixa, ondula e sobe!
		if isTip then
			local tipDissolve = Instance.new("ParticleEmitter")
			tipDissolve.Name = "HagoromoTipSmoke_" .. tostring(nodeIdx)
			tipDissolve.Texture = TEX.Smoke
			tipDissolve.Color = ColorSequence.new({
				ColorSequenceKeypoint.new(0.0, Color3.fromRGB(204, 210, 220)),
				ColorSequenceKeypoint.new(0.45, Color3.fromRGB(144, 152, 166)),
				ColorSequenceKeypoint.new(1.0, Color3.fromRGB(98, 106, 120)),
			})
			tipDissolve.Size = NumberSequence.new({
				NumberSequenceKeypoint.new(0.0, 0.42 * s),
				NumberSequenceKeypoint.new(0.45, 1.05 * s),
				NumberSequenceKeypoint.new(1.0, 1.62 * s),
			})
			tipDissolve.Transparency = NumberSequence.new({
				NumberSequenceKeypoint.new(0.0, 0.52),
				NumberSequenceKeypoint.new(0.22, 0.14),
				NumberSequenceKeypoint.new(0.68, 0.46),
				NumberSequenceKeypoint.new(1.0, 1.0),
			})
			tipDissolve.Lifetime = NumberRange.new(0.95, 1.55)
			tipDissolve.Rate = 18
			tipDissolve.Speed = NumberRange.new(0.95 * s, 2.10 * s)
			tipDissolve.SpreadAngle = Vector2.new(22, 22)
			tipDissolve.Acceleration = Vector3.new(if nodeIdx == 1 then -1.35 * s else 1.35 * s, 2.6 * s, 0.25 * s)
			tipDissolve.Rotation = NumberRange.new(0, 360)
			tipDissolve.RotSpeed = NumberRange.new(-55, 55)
			tipDissolve.LightEmission = 0.0
			tipDissolve.LightInfluence = 0.28
			tipDissolve.Drag = 1.6
			tipDissolve.LockedToPart = false
			tipDissolve.Enabled = on
			tipDissolve.Parent = nodes[nodeIdx].Att
			track(rig, tipDissolve, true)
		end
	end

	-- C. VAPOR BRANCO-ACINZENTADO EMANANDO DO CORPO TODO (ombros, bracos, tronco e pernas — estilo Gear 2/5 sem virar bola!)
	local bodyParts = collectBodyParts(rig.Model, false)
	for _, bp in ipairs(bodyParts) do
		local bodySteam = Instance.new("ParticleEmitter")
		bodySteam.Name = "LuffyBodySteam_" .. bp.Tag
		bodySteam.Texture = TEX.Smoke
		bodySteam.Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0.0, Color3.fromRGB(206, 212, 222)),
			ColorSequenceKeypoint.new(0.5, Color3.fromRGB(152, 160, 174)),
			ColorSequenceKeypoint.new(1.0, Color3.fromRGB(108, 116, 130)),
		})
		bodySteam.Size = NumberSequence.new({
			NumberSequenceKeypoint.new(0.0, 0.30 * bp.SizeMult * s),
			NumberSequenceKeypoint.new(0.5, 0.74 * bp.SizeMult * s),
			NumberSequenceKeypoint.new(1.0, 1.12 * bp.SizeMult * s),
		})
		bodySteam.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0.0, 0.68),
			NumberSequenceKeypoint.new(0.24, 0.24),
			NumberSequenceKeypoint.new(0.72, 0.56),
			NumberSequenceKeypoint.new(1.0, 1.0),
		})
		bodySteam.Lifetime = NumberRange.new(0.80, 1.35)
		bodySteam.Rate = math.floor(11 * bp.RateMult)
		bodySteam.Speed = NumberRange.new(0.70 * s, 1.65 * s)
		bodySteam.SpreadAngle = Vector2.new(28, 28)
		bodySteam.Acceleration = Vector3.new(0, 3.2 * s, 0)
		bodySteam.Rotation = NumberRange.new(0, 360)
		bodySteam.RotSpeed = NumberRange.new(-42, 42)
		bodySteam.LightEmission = 0.0
		bodySteam.LightInfluence = 0.30
		bodySteam.Drag = 1.6
		bodySteam.Shape = Enum.ParticleEmitterShape.Box
		bodySteam.ShapeStyle = Enum.ParticleEmitterShapeStyle.Surface
		bodySteam.ShapeInOut = Enum.ParticleEmitterShapeInOut.Outward
		bodySteam.ZOffset = 0.52 * s
		bodySteam.LockedToPart = false
		bodySteam.Enabled = on
		bodySteam.Parent = bp.Part
		track(rig, bodySteam, true)
	end

	-- Vapor central subindo atras dos ombros (suave para nao apagar o arco do Hagoromo)
	local centerAtt = Instance.new("Attachment")
	centerAtt.Name = "HagoromoSteamCenter"
	centerAtt.Position = Vector3.new(0, 0.65 * s, 0.48 * s)
	centerAtt.Parent = torso
	track(rig, centerAtt, false)

	local steam = Instance.new("ParticleEmitter")
	steam.Name = "HagoromoRisingSteam"
	steam.Texture = TEX.Smoke
	steam.Color = puffSmokeColor
	steam.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0.0, 0.38 * s),
		NumberSequenceKeypoint.new(0.45, 0.88 * s),
		NumberSequenceKeypoint.new(1.0, 1.28 * s),
	})
	steam.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0.0, 0.72),
		NumberSequenceKeypoint.new(0.24, 0.32),
		NumberSequenceKeypoint.new(0.75, 0.62),
		NumberSequenceKeypoint.new(1.0, 1.0),
	})
	steam.Lifetime = NumberRange.new(0.85, 1.45)
	steam.Rate = 10
	steam.Speed = NumberRange.new(0.85 * s, 1.9 * s)
	steam.SpreadAngle = Vector2.new(30, 30)
	steam.Acceleration = Vector3.new(0, 2.8 * s, 0)
	steam.Rotation = NumberRange.new(0, 360)
	steam.RotSpeed = NumberRange.new(-35, 35)
	steam.LightEmission = 0.0
	steam.LightInfluence = 0.28
	steam.Drag = 1.5
	steam.Enabled = on
	steam.Parent = centerAtt
	track(rig, steam, true)

	rig.HagoNodes = nodes
	makeLight(rig, centerAtt, Color3.fromRGB(220, 226, 236), 0.72, 8.5 * s)
	makeHighlight(rig, Color3.fromRGB(210, 216, 226), 0.88, Color3.fromRGB(184, 192, 206), 0.22)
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
	wisps.LightEmission = 0.65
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
	sparks.LightEmission = 0.85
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
				local vMid = math.cos(t * 1.95 + tail.Phase * 1.2) * tail.SwayAmp * 0.36
				local wTip = math.sin(t * 2.65 + tail.Phase - 1.15) * tail.SwayAmp * 1.30
				local vTip = math.cos(t * 1.95 + tail.Phase - 0.85) * tail.SwayAmp * 0.72

				local midPos = tail.BasePos
					+ tail.Dir * (tail.Length * 0.50)
					+ tail.Up * (0.55 * rig.Scale + vMid)
					+ tail.Right * (tail.CurveOut * 0.52 + wMid)
				local tipPos = tail.BasePos
					+ tail.Dir * tail.Length
					+ tail.Up * (1.45 * rig.Scale + vTip)
					+ tail.Right * (tail.CurveOut * 0.22 + wTip)

				tail.MidAtt.Position = midPos
				tail.TipAtt.Position = tipPos
				-- Mantem tangente C1 continua durante a ondulacao
				local baseTang = midPos - tail.BasePos
				if baseTang.Magnitude > 0.05 then
					tail.BaseAtt.Axis = baseTang.Unit
				end
				local midTang = tipPos - tail.BasePos
				if midTang.Magnitude > 0.05 then
					tail.MidAtt.Axis = midTang.Unit
				end
				local tipTang = tipPos - midPos + Vector3.new(0, 0.75 * rig.Scale, 0)
				if tipTang.Magnitude > 0.05 then
					tail.TipAtt.Axis = tipTang.Unit
				end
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
		rig.Highlight.OutlineTransparency = math.clamp(rig.BaseOutlineT + 0.14 * (1 - energy), 0.0, 0.92)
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
		cMain = Color3.fromRGB(224, 34, 10)
		cSec = Color3.fromRGB(255, 148, 28)
		texMain = TEX.Flame
		burstMain = 42
		burstSparks = 24
		lightCol = Color3.fromRGB(255, 86, 16)
	elseif passiveId == "DespertarHollow" then
		cMain = Color3.fromRGB(205, 18, 38)
		cSec = Color3.fromRGB(255, 206, 76)
		texMain = TEX.Flame
		burstMain = 36
		burstSparks = 22
		lightCol = Color3.fromRGB(235, 24, 48)
	elseif passiveId == "VontadeDeD" then
		cMain = Color3.fromRGB(192, 200, 212)
		cSec = Color3.fromRGB(238, 242, 248)
		texMain = TEX.Smoke
		burstMain = 38
		burstSparks = 14
		lightCol = Color3.fromRGB(232, 238, 248)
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
		NumberSequenceKeypoint.new(0, 0.55 * s),
		NumberSequenceKeypoint.new(0.45, 1.55 * s),
		NumberSequenceKeypoint.new(1, 0),
	})
	mainEm.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.18),
		NumberSequenceKeypoint.new(0.65, 0.42),
		NumberSequenceKeypoint.new(1, 1),
	})
	mainEm.Lifetime = NumberRange.new(0.50, 0.85)
	mainEm.Rate = 0
	mainEm.Speed = NumberRange.new(4.5 * s, 9.5 * s)
	mainEm.SpreadAngle = Vector2.new(180, 180)
	mainEm.Acceleration = Vector3.new(0, 3.2 * s, 0)
	mainEm.Rotation = NumberRange.new(0, 360)
	mainEm.RotSpeed = NumberRange.new(-90, 90)
	mainEm.LightEmission = if passiveId == "VontadeDeD" then 0.08 else 0.52
	mainEm.Drag = 3.0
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
	sparkEm.LightEmission = if passiveId == "VontadeDeD" then 0.35 else 0.95
	sparkEm.Drag = 2.8
	sparkEm.Parent = att

	local flash = Instance.new("PointLight")
	flash.Color = lightCol
	flash.Brightness = 3.2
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
