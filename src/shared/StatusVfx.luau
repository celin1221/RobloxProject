--!strict
--[[
	StatusVfx (Camada 4 - Shared Client): Efeitos visuais 3D continuos e pulsos de tick para todos os status especiais.
	Suporta:
	  - Burn      (Queimadura: linguas de chama fluidas + brasas douradas + fumaca quente sutil)
	  - Poison    (Veneno: nevoa toxica roxa + goticulas acido-esverdeadas subindo)
	  - Toxic     (Veneno Grave: nevoa abissal escura + espirais magenta + esporos acidos + Highlight sutil)
	  - Paralysis (Paralisia: faiscas e arcos eletricos amarelo-dourados e ciano estalando)
	  - Sleep     (Sono: nevoa sonifera lilas + poeira estelar calma flutuando sobre a cabeca)
	  - Freeze    (Congelamento: vapor gelado descendente + cristais/brilhos de geada + Highlight gelo translúcido)

	Regra permanente (AGENTS.md): 100% particulas fluidas puras, PointLight suave e Highlight translucido opcional.
	ZERO BillboardGui, ZERO SurfaceGui, ZERO decals planos e ZERO cones/cubos/cilindros/esferas rigidas!
]]

local Debris = game:GetService("Debris")

local StatusVfx = {}

local TEX = {
	Smoke = "rbxasset://textures/particles/smoke_main.dds",
	Fire = "rbxasset://textures/particles/fire_main.dds",
	Flame = "rbxassetid://79477996185324",
	Spark = "rbxassetid://111340920948521",
	Star = "rbxassetid://77032248103074",
	Glint = "rbxassetid://105042923162509",
	Streak = "rbxassetid://122479098668481",
	Puff = "rbxassetid://82305102124278",
	SoftGlow = "rbxassetid://83184852649242",
}

type StatusEntry = {
	Status: string,
	Instances: { Instance },
	Emitters: { ParticleEmitter },
	Scale: number,
}

local activeByModel: { [Model]: StatusEntry } = {}

local function lowQuality(): boolean
	local ok, lv = pcall(function()
		return UserSettings():GetService("UserGameSettings").SavedQualityLevel.Value
	end)
	return ok and lv ~= 0 and lv <= 3
end

local function scaleRate(r: number): number
	if r <= 0 then
		return 0
	end
	return if lowQuality() then math.max(2, math.floor(r * 0.5)) else r
end

local function scaleCount(n: number): number
	return if lowQuality() then math.max(3, math.floor(n * 0.5)) else n
end

local function getScale(model: Model): number
	local ok, _cf, sz = pcall(function()
		return model:GetBoundingBox()
	end)
	if ok and sz and sz.Y > 0.5 then
		return math.clamp(sz.Y / 6.0, 0.85, 2.35)
	end
	return 1.0
end

local function bodyHostOf(model: Model): BasePart?
	local torso = model:FindFirstChild("UpperTorso")
		or model:FindFirstChild("Torso")
		or model:FindFirstChild("HumanoidRootPart")
		or model.PrimaryPart
	return if torso and torso:IsA("BasePart") then torso else nil
end

local function headHostOf(model: Model): BasePart?
	local head = model:FindFirstChild("Head_Mesh") or model:FindFirstChild("Head")
	if head and head:IsA("BasePart") then
		return head
	end
	return bodyHostOf(model)
end

local function makeEmitter(parent: Instance, props: { [string]: any }): ParticleEmitter
	local e = Instance.new("ParticleEmitter")
	e.Name = props.Name or "StatusParticle"
	e.Texture = props.Texture
	e.Color = props.Color
	e.Transparency = props.Transparency
	e.Size = props.Size
	e.Lifetime = props.Lifetime
	e.Rate = scaleRate(props.Rate or 12)
	e.Speed = props.Speed or NumberRange.new(1, 3)
	e.SpreadAngle = props.SpreadAngle or Vector2.new(45, 45)
	e.EmissionDirection = props.EmissionDirection or Enum.NormalId.Top
	e.LightEmission = props.LightEmission or 0.5
	e.LightInfluence = props.LightInfluence or 0
	if props.Orientation then
		e.Orientation = props.Orientation
	end
	if props.Squash then
		e.Squash = props.Squash
	end
	if props.Drag then
		e.Drag = props.Drag
	end
	if props.Acceleration then
		e.Acceleration = props.Acceleration
	end
	if props.RotSpeed then
		e.RotSpeed = props.RotSpeed
	end
	if props.Rotation then
		e.Rotation = props.Rotation
	end
	if props.ZOffset then
		e.ZOffset = props.ZOffset
	end
	e.LockedToPart = props.LockedToPart == true
	e.Parent = parent
	return e
end

local function makeLight(parent: Instance, color: Color3, brightness: number, range: number): PointLight
	local l = Instance.new("PointLight")
	l.Name = "StatusVfxLight"
	l.Color = color
	l.Brightness = brightness
	l.Range = range
	l.Shadows = false
	l.Parent = parent
	return l
end

-- Cria um envelope invisivel 100% transparente soldado ao tronco para emitir particulas por todo o volume do personagem
local function createVolumeCarrier(model: Model, host: BasePart, scale: number, yOffset: number?): Part
	local p = Instance.new("Part")
	p.Name = "_StatusVfxVolume"
	p.Size = Vector3.new(2.8 * scale, 3.6 * scale, 2.2 * scale)
	p.Transparency = 1
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.Massless = true
	p.Anchored = false
	p.CFrame = host.CFrame * CFrame.new(0, yOffset or 0, 0)
	p.Parent = model

	local weld = Instance.new("WeldConstraint")
	weld.Part0 = host
	weld.Part1 = p
	weld.Parent = p
	return p
end

function StatusVfx.Clear(model: Model?)
	if not model then
		return
	end
	local entry = activeByModel[model]
	if entry then
		activeByModel[model] = nil
		for _, inst in ipairs(entry.Instances) do
			if inst and inst.Parent then
				inst:Destroy()
			end
		end
	end
	-- Limpeza defensiva de possiveis residuos no modelo
	for _, ch in ipairs(model:GetChildren()) do
		if ch.Name == "_StatusVfxVolume" or ch.Name == "_StatusVfxHighlight" then
			ch:Destroy()
		end
	end
	for _, desc in ipairs(model:GetDescendants()) do
		if desc.Name == "_StatusVfxAtt" or desc.Name == "StatusVfxLight" then
			desc:Destroy()
		end
	end
end

function StatusVfx.Get(model: Model?): string?
	local e = if model then activeByModel[model] else nil
	return if e then e.Status else nil
end

function StatusVfx.Set(model: Model?, status: string?)
	if not model or not model.Parent then
		return
	end
	local existing = activeByModel[model]
	if existing and existing.Status == status then
		return
	end
	StatusVfx.Clear(model)
	if not status or status == "" then
		return
	end

	local host = bodyHostOf(model)
	if not host then
		return
	end
	local s = getScale(model)
	local instances: { Instance } = {}
	local emitters: { ParticleEmitter } = {}

	local function track(inst: Instance)
		table.insert(instances, inst)
	end
	local function trackEm(em: ParticleEmitter)
		table.insert(emitters, em)
		return em
	end

	if status == "Burn" then
		local vol = createVolumeCarrier(model, host, s, 0.1 * s)
		track(vol)
		-- Linguas de chama fluidas subindo pelo corpo
		trackEm(makeEmitter(vol, {
			Name = "BurnFlames",
			Texture = TEX.Flame,
			Color = ColorSequence.new({
				ColorSequenceKeypoint.new(0, Color3.fromRGB(255, 250, 175)),
				ColorSequenceKeypoint.new(0.45, Color3.fromRGB(255, 138, 28)),
				ColorSequenceKeypoint.new(1, Color3.fromRGB(232, 44, 12)),
			}),
			Transparency = NumberSequence.new({
				NumberSequenceKeypoint.new(0, 0.72),
				NumberSequenceKeypoint.new(0.22, 0.12),
				NumberSequenceKeypoint.new(1, 1),
			}),
			Size = NumberSequence.new({
				NumberSequenceKeypoint.new(0, 0.95 * s),
				NumberSequenceKeypoint.new(0.45, 1.45 * s),
				NumberSequenceKeypoint.new(1, 0.32 * s),
			}),
			Lifetime = NumberRange.new(0.5, 0.9),
			Rate = 26,
			Speed = NumberRange.new(2.4 * s, 5.2 * s),
			SpreadAngle = Vector2.new(32, 32),
			Acceleration = Vector3.new(0, 3.6 * s, 0),
			LightEmission = 1,
			ZOffset = 0.8,
			RotSpeed = NumberRange.new(-65, 65),
			Rotation = NumberRange.new(0, 360),
		}))
		-- Brasas vivas subindo
		trackEm(makeEmitter(vol, {
			Name = "BurnEmbers",
			Texture = TEX.Spark,
			Orientation = Enum.ParticleOrientation.VelocityParallel,
			Color = ColorSequence.new(Color3.fromRGB(255, 240, 135), Color3.fromRGB(255, 96, 20)),
			Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0), NumberSequenceKeypoint.new(1, 1) }),
			Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.38 * s), NumberSequenceKeypoint.new(1, 0.08 * s) }),
			Squash = NumberSequence.new(0.7, 1.3),
			Lifetime = NumberRange.new(0.55, 1.05),
			Rate = 22,
			Speed = NumberRange.new(3.5 * s, 7.2 * s),
			SpreadAngle = Vector2.new(48, 48),
			Drag = 1.3,
			Acceleration = Vector3.new(0, 4.2 * s, 0),
			LightEmission = 1,
			ZOffset = 1.2,
		}))
		-- Fumaca quente leve
		trackEm(makeEmitter(vol, {
			Name = "BurnSmoke",
			Texture = TEX.Smoke,
			Color = ColorSequence.new(Color3.fromRGB(115, 62, 40), Color3.fromRGB(40, 26, 22)),
			Transparency = NumberSequence.new({
				NumberSequenceKeypoint.new(0, 0.84),
				NumberSequenceKeypoint.new(0.35, 0.64),
				NumberSequenceKeypoint.new(1, 1),
			}),
			Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.95 * s), NumberSequenceKeypoint.new(1, 2.0 * s) }),
			Lifetime = NumberRange.new(0.75, 1.25),
			Rate = 8,
			Speed = NumberRange.new(1.6 * s, 3.2 * s),
			SpreadAngle = Vector2.new(30, 30),
			LightEmission = 0,
			ZOffset = -0.5,
			RotSpeed = NumberRange.new(-35, 35),
		}))
		makeLight(vol, Color3.fromRGB(255, 128, 36), 1.65, 11 * s)

	elseif status == "Poison" then
		local vol = createVolumeCarrier(model, host, s, 0.05 * s)
		track(vol)
		-- Nevoa toxica roxo-violeta luminosa (bem visivel em arenas claras e escuras)
		trackEm(makeEmitter(vol, {
			Name = "PoisonMist",
			Texture = TEX.Smoke,
			Color = ColorSequence.new(Color3.fromRGB(196, 98, 255), Color3.fromRGB(118, 36, 198)),
			Transparency = NumberSequence.new({
				NumberSequenceKeypoint.new(0, 0.78),
				NumberSequenceKeypoint.new(0.32, 0.34),
				NumberSequenceKeypoint.new(1, 1),
			}),
			Size = NumberSequence.new({
				NumberSequenceKeypoint.new(0, 1.15 * s),
				NumberSequenceKeypoint.new(0.55, 1.85 * s),
				NumberSequenceKeypoint.new(1, 0.65 * s),
			}),
			Lifetime = NumberRange.new(0.9, 1.5),
			Rate = 20,
			Speed = NumberRange.new(1.1 * s, 2.8 * s),
			SpreadAngle = Vector2.new(55, 55),
			Acceleration = Vector3.new(0, 1.4 * s, 0),
			LightEmission = 0.55,
			ZOffset = 0.5,
			RotSpeed = NumberRange.new(-40, 40),
			Rotation = NumberRange.new(0, 360),
		}))
		-- Bolhas / goticulas toxicas verde-acido e roxo subindo
		trackEm(makeEmitter(vol, {
			Name = "PoisonDrops",
			Texture = TEX.SoftGlow,
			Color = ColorSequence.new(Color3.fromRGB(135, 255, 112), Color3.fromRGB(210, 96, 255)),
			Transparency = NumberSequence.new({
				NumberSequenceKeypoint.new(0, 0.08),
				NumberSequenceKeypoint.new(0.7, 0.22),
				NumberSequenceKeypoint.new(1, 1),
			}),
			Size = NumberSequence.new({
				NumberSequenceKeypoint.new(0, 0.45 * s),
				NumberSequenceKeypoint.new(0.65, 0.68 * s),
				NumberSequenceKeypoint.new(1, 0.12 * s),
			}),
			Lifetime = NumberRange.new(0.7, 1.25),
			Rate = 24,
			Speed = NumberRange.new(1.8 * s, 3.8 * s),
			SpreadAngle = Vector2.new(48, 48),
			Acceleration = Vector3.new(0, 1.8 * s, 0),
			LightEmission = 0.95,
			ZOffset = 1.2,
		}))
		makeLight(vol, Color3.fromRGB(178, 78, 255), 1.45, 10 * s)

	elseif status == "Toxic" then
		local vol = createVolumeCarrier(model, host, s, 0.1 * s)
		track(vol)
		-- Nevoa abissal escura de Veneno Grave (bem mais intensa e visivel que Veneno comum!)
		trackEm(makeEmitter(vol, {
			Name = "ToxicDarkMist",
			Texture = TEX.Smoke,
			Color = ColorSequence.new(Color3.fromRGB(96, 18, 158), Color3.fromRGB(26, 4, 46)),
			Transparency = NumberSequence.new({
				NumberSequenceKeypoint.new(0, 0.72),
				NumberSequenceKeypoint.new(0.32, 0.34),
				NumberSequenceKeypoint.new(1, 1),
			}),
			Size = NumberSequence.new({
				NumberSequenceKeypoint.new(0, 1.3 * s),
				NumberSequenceKeypoint.new(0.6, 2.2 * s),
				NumberSequenceKeypoint.new(1, 0.85 * s),
			}),
			Lifetime = NumberRange.new(0.9, 1.45),
			Rate = 20,
			Speed = NumberRange.new(1.4 * s, 3.4 * s),
			SpreadAngle = Vector2.new(60, 60),
			Acceleration = Vector3.new(0, 2.0 * s, 0),
			LightEmission = 0.18,
			ZOffset = -0.4,
			RotSpeed = NumberRange.new(-50, 50),
			Rotation = NumberRange.new(0, 360),
		}))
		-- Espirais corrosivas magenta-violeta
		trackEm(makeEmitter(vol, {
			Name = "ToxicFlames",
			Texture = TEX.Flame,
			Color = ColorSequence.new({
				ColorSequenceKeypoint.new(0, Color3.fromRGB(242, 126, 255)),
				ColorSequenceKeypoint.new(0.5, Color3.fromRGB(168, 32, 245)),
				ColorSequenceKeypoint.new(1, Color3.fromRGB(74, 10, 122)),
			}),
			Transparency = NumberSequence.new({
				NumberSequenceKeypoint.new(0, 0.74),
				NumberSequenceKeypoint.new(0.25, 0.12),
				NumberSequenceKeypoint.new(1, 1),
			}),
			Size = NumberSequence.new({
				NumberSequenceKeypoint.new(0, 1.0 * s),
				NumberSequenceKeypoint.new(0.55, 1.55 * s),
				NumberSequenceKeypoint.new(1, 0.30 * s),
			}),
			Lifetime = NumberRange.new(0.55, 0.95),
			Rate = 26,
			Speed = NumberRange.new(2.2 * s, 4.8 * s),
			SpreadAngle = Vector2.new(45, 45),
			Acceleration = Vector3.new(0, 2.8 * s, 0),
			LightEmission = 0.95,
			ZOffset = 1.0,
			RotSpeed = NumberRange.new(-75, 75),
		}))
		-- Esporos acidos lime/magenta
		trackEm(makeEmitter(vol, {
			Name = "ToxicSpores",
			Texture = TEX.Spark,
			Color = ColorSequence.new(Color3.fromRGB(152, 255, 92), Color3.fromRGB(228, 86, 255)),
			Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0), NumberSequenceKeypoint.new(1, 1) }),
			Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.45 * s), NumberSequenceKeypoint.new(1, 0.08 * s) }),
			Lifetime = NumberRange.new(0.55, 1.0),
			Rate = 22,
			Speed = NumberRange.new(2.4 * s, 5.2 * s),
			SpreadAngle = Vector2.new(180, 180),
			Drag = 2.0,
			LightEmission = 1,
			ZOffset = 1.6,
		}))
		local hl = Instance.new("Highlight")
		hl.Name = "_StatusVfxHighlight"
		hl.FillColor = Color3.fromRGB(122, 24, 198)
		hl.FillTransparency = 0.74
		hl.OutlineColor = Color3.fromRGB(226, 92, 255)
		hl.OutlineTransparency = 0.24
		hl.Parent = model
		track(hl)
		makeLight(vol, Color3.fromRGB(192, 52, 255), 1.85, 13 * s)

	elseif status == "Paralysis" then
		local vol = createVolumeCarrier(model, host, s, 0)
		track(vol)
		-- Arcos eletricos amarelos e ciano estalando vividamente em torno do corpo
		trackEm(makeEmitter(vol, {
			Name = "ParalysisArcs",
			Texture = TEX.Streak,
			Orientation = Enum.ParticleOrientation.VelocityParallel,
			Color = ColorSequence.new(Color3.fromRGB(255, 248, 120), Color3.fromRGB(92, 232, 255)),
			Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0), NumberSequenceKeypoint.new(0.65, 0.12), NumberSequenceKeypoint.new(1, 1) }),
			Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.72 * s), NumberSequenceKeypoint.new(0.45, 0.92 * s), NumberSequenceKeypoint.new(1, 0.14 * s) }),
			Squash = NumberSequence.new(1.5, 2.5),
			Lifetime = NumberRange.new(0.24, 0.44),
			Rate = 34,
			Speed = NumberRange.new(5.5 * s, 12.5 * s),
			SpreadAngle = Vector2.new(180, 180),
			Drag = 4.2,
			LightEmission = 1,
			ZOffset = 1.2,
		}))
		-- Faiscas eletricas douradas em estrela
		trackEm(makeEmitter(vol, {
			Name = "ParalysisSparks",
			Texture = TEX.Spark,
			Color = ColorSequence.new(Color3.fromRGB(255, 252, 175), Color3.fromRGB(255, 214, 38)),
			Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0), NumberSequenceKeypoint.new(1, 1) }),
			Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.62 * s), NumberSequenceKeypoint.new(1, 0.12 * s) }),
			Lifetime = NumberRange.new(0.26, 0.50),
			Rate = 28,
			Speed = NumberRange.new(2.8 * s, 7.2 * s),
			SpreadAngle = Vector2.new(180, 180),
			Drag = 3.0,
			LightEmission = 1,
			ZOffset = 1.5,
		}))
		local hl = Instance.new("Highlight")
		hl.Name = "_StatusVfxHighlight"
		hl.FillColor = Color3.fromRGB(255, 224, 64)
		hl.FillTransparency = 0.88
		hl.OutlineColor = Color3.fromRGB(255, 240, 96)
		hl.OutlineTransparency = 0.28
		hl.Parent = model
		track(hl)
		makeLight(vol, Color3.fromRGB(255, 226, 68), 1.65, 11 * s)

	elseif status == "Sleep" then
		local headHost = headHostOf(model) or host
		local att = Instance.new("Attachment")
		att.Name = "_StatusVfxAtt"
		att.Position = Vector3.new(0, 1.0 * s, 0)
		att.Parent = headHost
		track(att)
		-- Nevoa sonifera lilas-azulada flutuando calmamente sobre a cabeca
		trackEm(makeEmitter(att, {
			Name = "SleepMist",
			Texture = TEX.Smoke,
			Color = ColorSequence.new(Color3.fromRGB(192, 182, 255), Color3.fromRGB(115, 128, 238)),
			Transparency = NumberSequence.new({
				NumberSequenceKeypoint.new(0, 0.80),
				NumberSequenceKeypoint.new(0.35, 0.36),
				NumberSequenceKeypoint.new(1, 1),
			}),
			Size = NumberSequence.new({
				NumberSequenceKeypoint.new(0, 0.95 * s),
				NumberSequenceKeypoint.new(0.6, 1.7 * s),
				NumberSequenceKeypoint.new(1, 0.65 * s),
			}),
			Lifetime = NumberRange.new(1.15, 1.85),
			Rate = 16,
			Speed = NumberRange.new(0.9 * s, 2.0 * s),
			SpreadAngle = Vector2.new(50, 50),
			Acceleration = Vector3.new(0, 0.9 * s, 0),
			LightEmission = 0.6,
			ZOffset = 0.6,
			RotSpeed = NumberRange.new(-25, 25),
			Rotation = NumberRange.new(0, 360),
		}))
		-- Poeira estelar suave subindo em espiral lenta
		trackEm(makeEmitter(att, {
			Name = "SleepStars",
			Texture = TEX.Star,
			Color = ColorSequence.new(Color3.fromRGB(244, 238, 255), Color3.fromRGB(152, 178, 255)),
			Transparency = NumberSequence.new({
				NumberSequenceKeypoint.new(0, 0.75),
				NumberSequenceKeypoint.new(0.22, 0.05),
				NumberSequenceKeypoint.new(1, 1),
			}),
			Size = NumberSequence.new({
				NumberSequenceKeypoint.new(0, 0.48 * s),
				NumberSequenceKeypoint.new(0.55, 0.78 * s),
				NumberSequenceKeypoint.new(1, 0.16 * s),
			}),
			Lifetime = NumberRange.new(1.1, 1.8),
			Rate = 18,
			Speed = NumberRange.new(1.3 * s, 2.6 * s),
			SpreadAngle = Vector2.new(42, 42),
			Acceleration = Vector3.new(0, 1.1 * s, 0),
			LightEmission = 1,
			ZOffset = 1.4,
			RotSpeed = NumberRange.new(-45, 45),
		}))
		makeLight(att, Color3.fromRGB(165, 158, 255), 1.35, 10 * s)

	elseif status == "Freeze" then
		local vol = createVolumeCarrier(model, host, s, 0.05 * s)
		track(vol)
		-- Vapor gelado branco-ciano caindo suavemente ao redor do corpo (ar frio desce!)
		trackEm(makeEmitter(vol, {
			Name = "FreezeMist",
			Texture = TEX.Smoke,
			Color = ColorSequence.new(Color3.fromRGB(232, 250, 255), Color3.fromRGB(108, 218, 255)),
			Transparency = NumberSequence.new({
				NumberSequenceKeypoint.new(0, 0.76),
				NumberSequenceKeypoint.new(0.32, 0.34),
				NumberSequenceKeypoint.new(1, 1),
			}),
			Size = NumberSequence.new({
				NumberSequenceKeypoint.new(0, 1.2 * s),
				NumberSequenceKeypoint.new(0.6, 2.0 * s),
				NumberSequenceKeypoint.new(1, 0.8 * s),
			}),
			Lifetime = NumberRange.new(0.9, 1.5),
			Rate = 22,
			Speed = NumberRange.new(0.7 * s, 1.8 * s),
			SpreadAngle = Vector2.new(95, 95),
			Acceleration = Vector3.new(0, -2.6 * s, 0),
			LightEmission = 0.58,
			ZOffset = 0.6,
			RotSpeed = NumberRange.new(-28, 28),
			Rotation = NumberRange.new(0, 360),
		}))
		-- Cristais / cintilacoes de geada em volta do personagem (sem blocos duros!)
		trackEm(makeEmitter(vol, {
			Name = "FreezeGlints",
			Texture = TEX.Glint,
			Color = ColorSequence.new(Color3.fromRGB(255, 255, 255), Color3.fromRGB(122, 234, 255)),
			Transparency = NumberSequence.new({
				NumberSequenceKeypoint.new(0, 0.75),
				NumberSequenceKeypoint.new(0.25, 0),
				NumberSequenceKeypoint.new(1, 1),
			}),
			Size = NumberSequence.new({
				NumberSequenceKeypoint.new(0, 0.55 * s),
				NumberSequenceKeypoint.new(0.5, 0.88 * s),
				NumberSequenceKeypoint.new(1, 0.14 * s),
			}),
			Lifetime = NumberRange.new(0.6, 1.15),
			Rate = 26,
			Speed = NumberRange.new(0.6 * s, 2.0 * s),
			SpreadAngle = Vector2.new(180, 180),
			LightEmission = 1,
			ZOffset = 1.4,
			RotSpeed = NumberRange.new(-55, 55),
		}))
		-- Cobertura cristalina translucida no contorno/corpo
		local hl = Instance.new("Highlight")
		hl.Name = "_StatusVfxHighlight"
		hl.FillColor = Color3.fromRGB(132, 228, 255)
		hl.FillTransparency = 0.52
		hl.OutlineColor = Color3.fromRGB(235, 252, 255)
		hl.OutlineTransparency = 0.10
		hl.Parent = model
		track(hl)
		makeLight(vol, Color3.fromRGB(124, 224, 255), 1.55, 11 * s)
	else
		return
	end

	activeByModel[model] = {
		Status = status,
		Instances = instances,
		Emitters = emitters,
		Scale = s,
	}
end

-- Dispara um pulso/burst fluido quando o status causa dano ou impede o movimento
function StatusVfx.PlayTick(model: Model?, status: string?)
	if not model or not model.Parent then
		return
	end
	local entry = activeByModel[model]
	if entry and (not status or entry.Status == status) then
		for idx, em in ipairs(entry.Emitters) do
			if em and em.Parent then
				em:Emit(scaleCount(if idx == 1 then 16 else 12))
			end
		end
		return
	end
	-- Fallback curto se ainda nao houver aura anexada
	local host = bodyHostOf(model)
	if not host then
		return
	end
	local s = getScale(model)
	local att = Instance.new("Attachment")
	att.Name = "_StatusTickBurst"
	att.Parent = host
	local col = if status == "Burn"
		then Color3.fromRGB(255, 125, 38)
		elseif status == "Toxic" then Color3.fromRGB(186, 48, 255)
		elseif status == "Poison" then Color3.fromRGB(168, 85, 247)
		elseif status == "Paralysis" then Color3.fromRGB(255, 230, 56)
		elseif status == "Freeze" then Color3.fromRGB(122, 228, 255)
		else Color3.fromRGB(168, 162, 255)
	local burst = makeEmitter(att, {
		Name = "TickBurst",
		Texture = if status == "Paralysis" then TEX.Streak else TEX.Spark,
		Color = ColorSequence.new(Color3.new(1, 1, 1), col),
		Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0), NumberSequenceKeypoint.new(1, 1) }),
		Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.5 * s), NumberSequenceKeypoint.new(1, 0.08 * s) }),
		Lifetime = NumberRange.new(0.3, 0.55),
		Rate = 0,
		Speed = NumberRange.new(5 * s, 11 * s),
		SpreadAngle = Vector2.new(180, 180),
		Drag = 3.0,
		LightEmission = 1,
	})
	burst:Emit(scaleCount(18))
	Debris:AddItem(att, 0.85)
end

function StatusVfx.Cleanup()
	for model in pairs(activeByModel) do
		StatusVfx.Clear(model)
	end
	table.clear(activeByModel)
end

return StatusVfx
