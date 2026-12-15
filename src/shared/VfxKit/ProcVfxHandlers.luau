-- ReplicatedStorage/VfxKit/ProcVfxHandlers.luau
-- Arquetipos procedurais de VFX (GenSlash, GenMelee, GenGroundWave, GenProjectile,
-- GenVolley, GenSkyStrike, GenHex, GenBuff, GenShield, GenHazard, GenHeal, GenWind),
-- wrappers do Sukuna e estilos GENERIC_STYLES (71+ golpes), extraidos do VfxController
-- para manter cada script bem abaixo do limite de 200 KB do Roblox Studio.

local Debris = game:GetService("Debris")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")

local VfxKit = ReplicatedStorage:WaitForChild("VfxKit")
local VfxAssets = require(VfxKit:WaitForChild("VfxAssets"))
local ImpactJuice = require(VfxKit:WaitForChild("ImpactJuice"))
local MeshVfx = require(VfxKit:WaitForChild("MeshVfx"))

local ProcVfxHandlers = {}

function ProcVfxHandlers.Build(deps)
	local pulseLight = deps.pulseLight
	local lowQuality = deps.lowQuality
	local rootOf = deps.rootOf
	local groundY = deps.groundY
	local handPos = deps.handPos
	local leftHandPos = deps.leftHandPos
	local targetCenter = deps.targetCenter
	local alive = deps.alive
	local flat = deps.flat
	local springShake = deps.springShake
	local fovPunch = deps.fovPunch
	local CombatAnimator = deps.CombatAnimator
	local SukunaVFX = deps.SukunaVFX
	local Moves = deps.Moves

local TEX = {
	Spark = "rbxassetid://111340920948521",
	Star = "rbxassetid://77032248103074",
	Glint = "rbxassetid://105042923162509",
	Diamond = "rbxassetid://105200043049019",
	Flame = "rbxassetid://79477996185324",
	Bolt = "rbxassetid://78119176408303",
	Streak = "rbxassetid://122479098668481",
	Gather = "rbxassetid://115073640656853",
	Puff = "rbxassetid://82305102124278",
	Ring = "rbxassetid://136971071117749",
	Shock = "rbxassetid://83043634785289",
	Trail = "rbxassetid://115075243133786",
	Leaves = "rbxassetid://134973377891827",
	Fire = "rbxasset://textures/particles/fire_main.dds",
	Smoke = "rbxasset://textures/particles/smoke_main.dds",
	SoftGlow = "rbxassetid://83184852649242",
}

local SFX = {
	Charge = "rbxassetid://6456542119",
	Release = "rbxassetid://126546670067885",
	ReleaseHeavy = "rbxassetid://92846408037360",
	Impact = "rbxassetid://98753363372264",
	ImpactHeavy = "rbxassetid://99881515803650",
}

local function genPart(parent: Instance, size: Vector3, color: Color3, material: Enum.Material?, shape: Enum.PartType?, trans: number?): Part
	local p = Instance.new("Part")
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.Massless = true
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Size = size
	p.Color = color
	p.Material = material or Enum.Material.Neon
	p.Shape = shape or Enum.PartType.Block
	p.Transparency = trans or 0
	p.Parent = parent
	return p
end

local function genAnchor(parent: Instance, cf: CFrame): Part
	local p = genPart(parent, Vector3.new(0.2, 0.2, 0.2), Color3.new(1, 1, 1), Enum.Material.SmoothPlastic, Enum.PartType.Block, 1)
	p.CFrame = cf
	return p
end

local function genSound(parent: Instance, soundId: string, volume: number?, pitch: number?)
	local s = Instance.new("Sound")
	s.SoundId = soundId
	s.Volume = volume or 0.42
	s.PlaybackSpeed = pitch or 1
	local grp = SoundService:FindFirstChild("Efeitos")
	if grp and grp:IsA("SoundGroup") then
		s.SoundGroup = grp
	end
	s.Parent = parent
	s:Play()
	Debris:AddItem(s, 2.5)
end

local function genLight(parent: Instance, pos: Vector3, color: Color3, peak: number?, range: number?)
	local a = genAnchor(parent, CFrame.new(pos))
	local l = Instance.new("PointLight")
	l.Color = color
	l.Shadows = false
	l.Brightness = 0
	l.Range = range or 12
	l.Parent = a
	pulseLight(l, math.min(peak or 3.0, 3.6), range or 12)
	return a
end

local function genBurst(parent: Instance, pos: Vector3, tex: string, c1: Color3, c2: Color3?, count: number, sMin: number, sMax: number, sz0: number, sz1: number, life: number?, spread: number?, rotSpd: number?, accel: Vector3?, stretch: number?)
	local a = genAnchor(parent, CFrame.new(pos))
	local pe = Instance.new("ParticleEmitter")
	pe.Texture = tex
	pe.Color = ColorSequence.new(c1, c2 or c1)
	pe.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, sz0),
		NumberSequenceKeypoint.new(0.55, sz0 * 0.72 + sz1 * 0.28),
		NumberSequenceKeypoint.new(1, sz1),
	})
	pe.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.04),
		NumberSequenceKeypoint.new(0.68, 0.30),
		NumberSequenceKeypoint.new(1, 1),
	})
	pe.Speed = NumberRange.new(sMin, sMax)
	pe.Lifetime = NumberRange.new((life or 0.38) * 0.7, life or 0.38)
	pe.SpreadAngle = Vector2.new(spread or 180, spread or 180)
	pe.RotSpeed = NumberRange.new(-(rotSpd or 120), rotSpd or 120)
	pe.Rotation = NumberRange.new(0, 360)
	pe.LightEmission = if tex == TEX.Smoke then 0.35 else 0.92
	pe.Brightness = if tex == TEX.SoftGlow then 2.8 else 1.9
	pe.Drag = 3.2
	if stretch and stretch > 0 then
		pe.Orientation = Enum.ParticleOrientation.VelocityParallel
		pe.Squash = NumberSequence.new(stretch)
	end
	if accel then
		pe.Acceleration = accel
	end
	pe.Rate = 0
	pe.Parent = a
	pe:Emit(if lowQuality() then math.max(2, math.floor(count / 2)) else count)
	return a
end

-- Onda fluida 100% em particulas (substitui discos planos de decal por faiscas radiais + nevoa organica)
local function genFluidRing(parent: Instance, cf: CFrame, c1: Color3, c2: Color3?, radius: number, dur: number, useSmoke: boolean?)
	local pos = cf.Position
	local count = math.clamp(math.floor(radius * 3.4), 16, 36)
	local spd = math.clamp(radius * 2.4, 8, 28)
	genBurst(parent, pos, TEX.SoftGlow, c2 or Color3.new(1, 1, 1), c1, count, spd * 0.55, spd, 0.55, 0.05, dur, 180, 0, nil, 1.15)
	if useSmoke then
		genBurst(parent, pos, TEX.Smoke, c1, c2 or c1, math.max(10, math.floor(count * 0.5)), spd * 0.28, spd * 0.65, 1.1, math.clamp(radius * 0.42, 2.2, 4.8), dur * 1.25, 180, 90)
	else
		genBurst(parent, pos, TEX.Fire, c1, c2 or c1, math.max(12, math.floor(count * 0.55)), spd * 0.32, spd * 0.72, 0.95, math.clamp(radius * 0.36, 1.8, 4.0), dur * 1.1, 180, 120)
	end
end

-- Corte luminoso fluido em particulas e rastro (zero barras retangulares rigidas)
local function genSlashMark(parent: Instance, lookCF: CFrame, offset: Vector3, angleDeg: number, len: number, thick: number, c1: Color3, c2: Color3?)
	local centerCF = lookCF * CFrame.new(offset) * CFrame.Angles(0, 0, math.rad(angleDeg))
	local p0 = (centerCF * CFrame.new(0, -len * 0.5, 0)).Position
	local p1 = (centerCF * CFrame.new(0, len * 0.5, 0)).Position
	local a = genAnchor(parent, CFrame.new(p0))
	local a0 = Instance.new("Attachment")
	a0.Position = Vector3.new(0, thick * 1.6, 0)
	a0.Parent = a
	local a1 = Instance.new("Attachment")
	a1.Position = Vector3.new(0, -thick * 1.6, 0)
	a1.Parent = a
	local tr = Instance.new("Trail")
	tr.Attachment0 = a0
	tr.Attachment1 = a1
	tr.Texture = TEX.Trail
	tr.Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0, c2 or Color3.new(1, 1, 1)),
		ColorSequenceKeypoint.new(0.45, c1),
		ColorSequenceKeypoint.new(1, c1),
	})
	tr.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.02),
		NumberSequenceKeypoint.new(0.65, 0.32),
		NumberSequenceKeypoint.new(1, 1),
	})
	tr.Lifetime = 0.22
	tr.MinLength = 0.04
	tr.LightEmission = 1
	tr.FaceCamera = true
	tr.Parent = a

	local pe = Instance.new("ParticleEmitter")
	pe.Texture = TEX.SoftGlow
	pe.Color = ColorSequence.new(c2 or Color3.new(1, 1, 1), c1)
	pe.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, thick * 2.2), NumberSequenceKeypoint.new(1, 0) })
	pe.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.05), NumberSequenceKeypoint.new(1, 1) })
	pe.Speed = NumberRange.new(2, 7)
	pe.Lifetime = NumberRange.new(0.16, 0.28)
	pe.Rate = if lowQuality() then 35 else 75
	pe.LightEmission = 1
	pe.Brightness = 2.8
	pe.Orientation = Enum.ParticleOrientation.VelocityParallel
	pe.Squash = NumberSequence.new(1.1)
	pe.Parent = a

	local t0 = os.clock()
	local dur = 0.11
	local conn
	conn = RunService.RenderStepped:Connect(function()
		if not parent.Parent or not a.Parent then conn:Disconnect(); return end
		local alpha = math.clamp((os.clock() - t0) / dur, 0, 1)
		a.CFrame = CFrame.new(p0:Lerp(p1, alpha))
		if alpha >= 1 then
			conn:Disconnect()
			pe.Enabled = false
			tr.Enabled = false
		end
	end)
end

local function attachGenTrail(part: BasePart, c1: Color3, c2: Color3?, width: number, life: number?): Trail
	local a0 = Instance.new("Attachment")
	a0.Position = Vector3.new(0, width * 0.5, 0)
	a0.Parent = part
	local a1 = Instance.new("Attachment")
	a1.Position = Vector3.new(0, -width * 0.5, 0)
	a1.Parent = part
	local tr = Instance.new("Trail")
	tr.Attachment0 = a0
	tr.Attachment1 = a1
	tr.Texture = TEX.Trail
	tr.Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0, c2 or Color3.new(1, 1, 1)),
		ColorSequenceKeypoint.new(0.4, c1),
		ColorSequenceKeypoint.new(1, c1),
	})
	tr.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.05),
		NumberSequenceKeypoint.new(0.6, 0.38),
		NumberSequenceKeypoint.new(1, 1),
	})
	tr.Lifetime = life or 0.20
	tr.MinLength = 0.06
	tr.LightEmission = 0.95
	tr.FaceCamera = true
	tr.Parent = part
	return tr
end

-- Enxame fluido 3D em helice/arco: ancoras invisiveis com Trail + particulas organicas (zero esferas/blocos solidos!)
local function genFluidSwarm(ctx, fromPos: Vector3, toPos: Vector3, travel: number, c1: Color3, c2: Color3?, opts: { [string]: any }?)
	local o = opts or {}
	local strands = o.strands or 2
	local radius = o.radius or 0.9
	local turns = o.turns or 1.4
	local arcUp = o.arcUp or 0.55
	local trailW = o.trailW or 0.65
	local flowTex = o.flowTex or TEX.Fire
	local moteTex = o.moteTex or TEX.SoftGlow
	local flowRate = if lowQuality() then math.floor((o.flowRate or 46) * 0.5) else (o.flowRate or 46)
	local moteRate = if lowQuality() then math.floor((o.moteRate or 54) * 0.5) else (o.moteRate or 54)
	local flowSz = o.flowSz or 1.25
	local moteSz = o.moteSz or 0.45

	local dir = toPos - fromPos
	local lookCF = if dir.Magnitude > 0.1 then CFrame.lookAt(fromPos, toPos) else CFrame.new(fromPos)
	local right = lookCF.RightVector
	local up = lookCF.UpVector

	for s = 1, strands do
		local phase = ((s - 1) / math.max(1, strands)) * math.pi * 2 + (o.phaseOffset or 0)
		local anchor = genAnchor(ctx.fx, CFrame.new(fromPos))
		local tr = attachGenTrail(anchor, c1, c2, trailW, o.trailLife or 0.22)

		local flow = Instance.new("ParticleEmitter")
		flow.Texture = flowTex
		flow.Color = ColorSequence.new(c2 or Color3.new(1, 1, 1), c1)
		flow.Size = NumberSequence.new({
			NumberSequenceKeypoint.new(0, flowSz * 0.55),
			NumberSequenceKeypoint.new(0.45, flowSz),
			NumberSequenceKeypoint.new(1, flowSz * 0.2),
		})
		flow.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.18),
			NumberSequenceKeypoint.new(0.65, 0.48),
			NumberSequenceKeypoint.new(1, 1),
		})
		flow.Speed = NumberRange.new(0.6, 2.6)
		flow.Lifetime = NumberRange.new(0.22, 0.38)
		flow.SpreadAngle = Vector2.new(180, 180)
		flow.RotSpeed = NumberRange.new(-110, 110)
		flow.Rotation = NumberRange.new(0, 360)
		flow.LightEmission = if flowTex == TEX.Smoke then 0.35 else 0.90
		flow.Brightness = 2.0
		flow.Drag = 2.6
		flow.Rate = flowRate
		flow.Parent = anchor

		local motes = Instance.new("ParticleEmitter")
		motes.Texture = moteTex
		motes.Color = ColorSequence.new(c2 or Color3.new(1, 1, 1), c1)
		motes.Size = NumberSequence.new({
			NumberSequenceKeypoint.new(0, moteSz),
			NumberSequenceKeypoint.new(0.5, moteSz * 0.65),
			NumberSequenceKeypoint.new(1, 0),
		})
		motes.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.04),
			NumberSequenceKeypoint.new(0.7, 0.28),
			NumberSequenceKeypoint.new(1, 1),
		})
		motes.Speed = NumberRange.new(1.5, 5.5)
		motes.Lifetime = NumberRange.new(0.18, 0.34)
		motes.SpreadAngle = Vector2.new(180, 180)
		motes.LightEmission = 1
		motes.Brightness = 2.8
		motes.Orientation = Enum.ParticleOrientation.VelocityParallel
		motes.Squash = NumberSequence.new(1.0)
		motes.Drag = 2.8
		motes.Rate = moteRate
		motes.Parent = anchor

		local t0 = os.clock()
		local conn
		conn = RunService.RenderStepped:Connect(function()
			if not ctx.alive or not anchor.Parent then conn:Disconnect(); return end
			local a = math.clamp((os.clock() - t0) / math.max(0.08, travel), 0, 1)
			local env = math.sin(a * math.pi)
			local ang = phase + a * math.pi * 2 * turns
			local radial = (right * math.cos(ang) + up * math.sin(ang)) * (radius * env)
			local pos = fromPos:Lerp(toPos, a) + radial + Vector3.new(0, env * arcUp, 0)
			anchor.CFrame = CFrame.new(pos)
			if a >= 1 then
				conn:Disconnect()
				flow.Enabled = false
				motes.Enabled = false
				tr.Enabled = false
			end
		end)
	end
end

-- Vortice orbital 3D fluido ao redor de um ponto/personagem (para Buff, Cura, Escudo, Vento, Hex, Impacto)
local function genFluidVortex(ctx, centerPos: Vector3, c1: Color3, c2: Color3?, opts: { [string]: any }?)
	local o = opts or {}
	local count = o.count or 2
	local radius = o.radius or 2.8
	local height = o.height or 4.6
	local dur = o.dur or 0.56
	local turns = o.turns or 2.0
	local flowTex = o.flowTex or TEX.Fire
	local trailW = o.trailW or 0.55

	for i = 1, count do
		local baseAng = ((i - 1) / math.max(1, count)) * math.pi * 2
		local startP = centerPos + Vector3.new(math.cos(baseAng) * radius, 0, math.sin(baseAng) * radius)
		local anchor = genAnchor(ctx.fx, CFrame.new(startP))
		local tr = attachGenTrail(anchor, c1, c2, trailW, 0.24)

		local pe = Instance.new("ParticleEmitter")
		pe.Texture = flowTex
		pe.Color = ColorSequence.new(c2 or Color3.new(1, 1, 1), c1)
		pe.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.65), NumberSequenceKeypoint.new(0.5, 1.15), NumberSequenceKeypoint.new(1, 0.1) })
		pe.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.22), NumberSequenceKeypoint.new(0.7, 0.55), NumberSequenceKeypoint.new(1, 1) })
		pe.Speed = NumberRange.new(1.0, 3.2)
		pe.Lifetime = NumberRange.new(0.24, 0.42)
		pe.SpreadAngle = Vector2.new(180, 180)
		pe.LightEmission = if flowTex == TEX.Smoke then 0.4 else 0.92
		pe.Brightness = 2.1
		pe.Rate = if lowQuality() then 18 else 36
		pe.Parent = anchor

		local sparks = Instance.new("ParticleEmitter")
		sparks.Texture = TEX.SoftGlow
		sparks.Color = ColorSequence.new(c2 or Color3.new(1, 1, 1), c1)
		sparks.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.42), NumberSequenceKeypoint.new(1, 0) })
		sparks.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.04), NumberSequenceKeypoint.new(1, 1) })
		sparks.Speed = NumberRange.new(1.2, 4.5)
		sparks.Lifetime = NumberRange.new(0.22, 0.40)
		sparks.SpreadAngle = Vector2.new(180, 180)
		sparks.LightEmission = 1
		sparks.Brightness = 2.9
		sparks.Rate = if lowQuality() then 22 else 44
		sparks.Parent = anchor

		local t0 = os.clock()
		local conn
		conn = RunService.RenderStepped:Connect(function()
			if not ctx.alive or not anchor.Parent then conn:Disconnect(); return end
			local a = math.clamp((os.clock() - t0) / dur, 0, 1)
			local ang = baseAng + a * math.pi * 2 * turns
			local r = radius * (1.0 - a * (o.taper or 0.22))
			local y = a * height
			anchor.CFrame = CFrame.new(centerPos + Vector3.new(math.cos(ang) * r, y, math.sin(ang) * r))
			if a >= 1 then
				conn:Disconnect()
				pe.Enabled = false
				sparks.Enabled = false
				tr.Enabled = false
			end
		end)
	end
end

local function genDrainOrbs(parent: Instance, fromPos: Vector3, attacker: Model, c1: Color3, c2: Color3?)
	for i = 1, 3 do
		task.delay((i - 1) * 0.06, function()
			if not parent.Parent or not alive(attacker) then
				return
			end
			local anchor = genAnchor(parent, CFrame.new(fromPos))
			local tr = attachGenTrail(anchor, c1, c2 or Color3.fromRGB(220, 255, 225), 0.48, 0.20)
			local pe = Instance.new("ParticleEmitter")
			pe.Texture = TEX.SoftGlow
			pe.Color = ColorSequence.new(c2 or Color3.fromRGB(225, 255, 235), c1)
			pe.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.55), NumberSequenceKeypoint.new(1, 0) })
			pe.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.04), NumberSequenceKeypoint.new(1, 1) })
			pe.Speed = NumberRange.new(0.8, 2.5)
			pe.Lifetime = NumberRange.new(0.18, 0.30)
			pe.Rate = if lowQuality() then 24 else 48
			pe.LightEmission = 1
			pe.Brightness = 3.0
			pe.Parent = anchor

			local arcSide = (i - 2) * 2.1
			local arcUp = 1.4 + (i % 2) * 1.1
			local t0 = os.clock()
			local dur = 0.34
			local conn
			conn = RunService.RenderStepped:Connect(function()
				if not parent.Parent or not alive(attacker) then
					conn:Disconnect()
					return
				end
				local a = math.clamp((os.clock() - t0) / dur, 0, 1)
				local toPos = targetCenter(attacker)
				local dir = flat(toPos - fromPos)
				local right = if dir.Magnitude > 0.1 then dir.Unit:Cross(Vector3.yAxis) else Vector3.xAxis
				local pos = fromPos:Lerp(toPos, a) + right * (math.sin(a * math.pi) * arcSide) + Vector3.new(0, math.sin(a * math.pi) * arcUp, 0)
				anchor.CFrame = CFrame.new(pos)
				if a >= 1 then
					conn:Disconnect()
					pe.Enabled = false
					tr.Enabled = false
					if i == 1 then
						genBurst(parent, toPos, TEX.SoftGlow, c1, Color3.fromRGB(235, 255, 235), 22, 4, 11, 0.55, 0.05, 0.36, 180, 0, nil, 0.8)
					end
				end
			end)
		end)
	end
end

local function genShieldShatter(parent: Instance, pos: Vector3)
	genBurst(parent, pos, TEX.Diamond, Color3.fromRGB(165, 248, 255), Color3.fromRGB(95, 212, 255), 24, 10, 26, 0.65, 0.06, 0.40, 180, 220, Vector3.new(0, -14, 0))
	genBurst(parent, pos, TEX.SoftGlow, Color3.fromRGB(235, 255, 255), Color3.fromRGB(115, 240, 255), 20, 8, 22, 0.55, 0.05, 0.34, 180, 0, nil, 1.2)
end

local function ctxTargets(ctx): { Model }
	local list = {}
	if typeof(ctx.targets) == "table" and #ctx.targets > 0 then
		for _, m in ipairs(ctx.targets) do
			if alive(m) then
				table.insert(list, m)
			end
		end
	end
	if #list == 0 and alive(ctx.target) then
		table.insert(list, ctx.target)
	end
	return list
end

local function ctxCenterOfTargets(ctx): (Vector3, number)
	local ts = ctxTargets(ctx)
	if #ts == 0 then
		return targetCenter(ctx.attacker), groundY(ctx.attacker)
	end
	local sum = Vector3.zero
	local gy = groundY(ts[1])
	for _, m in ipairs(ts) do
		sum += targetCenter(m)
	end
	return sum / #ts, gy
end

-- Paletas e variacoes individuais para os 75 golpes genericos e classicos
local GENERIC_STYLES: { [string]: any } = {
	-- ESPADACHIM (13 genericos + CorteFlamejante)
	PosturaDaLamina = { variant = "attack", c1 = Color3.fromRGB(255, 118, 92), c2 = Color3.fromRGB(255, 232, 180), pitch = 1.1 },
	EstocadaVeloz = { variant = "thrust", c1 = Color3.fromRGB(125, 225, 255), c2 = Color3.fromRGB(245, 252, 255), pitch = 1.28 },
	CorteGiratorio = { variant = "spin", c1 = Color3.fromRGB(165, 228, 255), c2 = Color3.fromRGB(255, 255, 255), pitch = 1.12 },
	CorteCerteiro = { variant = "thrust", c1 = Color3.fromRGB(255, 214, 96), c2 = Color3.fromRGB(255, 250, 225), pitch = 1.2 },
	LaminaAfiada = { variant = "attack", c1 = Color3.fromRGB(115, 230, 255), c2 = Color3.fromRGB(255, 240, 175), pitch = 1.22 },
	CorteDrenante = { variant = "dash", c1 = Color3.fromRGB(92, 245, 152), c2 = Color3.fromRGB(225, 255, 235), drain = true, pitch = 1.05 },
	QuebraLamina = { variant = "heavy", c1 = Color3.fromRGB(115, 238, 255), c2 = Color3.fromRGB(255, 245, 200), breaksProtect = true, heavy = true, pitch = 0.92 },
	FioVenenoso = { variant = "dash", c1 = Color3.fromRGB(184, 88, 255), c2 = Color3.fromRGB(145, 255, 130), tex = TEX.Puff, pitch = 1.08 },
	LaminaPesada = { variant = "heavy", c1 = Color3.fromRGB(255, 152, 72), c2 = Color3.fromRGB(255, 238, 196), heavy = true, pitch = 0.85 },
	DancaDasEspadas = { variant = "swords", c1 = Color3.fromRGB(255, 198, 72), c2 = Color3.fromRGB(255, 248, 215), pitch = 1.15 },
	LaminasNoChao = { variant = "spikes", c1 = Color3.fromRGB(215, 228, 248), c2 = Color3.fromRGB(130, 195, 255), pitch = 1.05 },
	TempestadeDeCortes = { variant = "spin", c1 = Color3.fromRGB(140, 218, 255), c2 = Color3.fromRGB(255, 235, 160), heavy = true, pitch = 1.04 },
	InvestidaCortante = { variant = "dash", c1 = Color3.fromRGB(255, 92, 82), c2 = Color3.fromRGB(255, 234, 168), recoil = true, heavy = true, pitch = 0.94 },
	CorteFlamejante = { variant = "heavy", c1 = Color3.fromRGB(255, 110, 32), c2 = Color3.fromRGB(255, 232, 128), tex = TEX.Flame, heavy = true, pitch = 0.96 },

	-- LUTADOR (14 genericos + Investida + PunhoDeMare)
	SocoDireto = { variant = "jab", c1 = Color3.fromRGB(255, 190, 96), c2 = Color3.fromRGB(255, 248, 222), pitch = 1.12 },
	PosturaDeCombate = { variant = "attack", c1 = Color3.fromRGB(255, 138, 62), c2 = Color3.fromRGB(255, 232, 165), pitch = 1.0 },
	SocoRelampago = { variant = "jab", c1 = Color3.fromRGB(255, 232, 78), c2 = Color3.fromRGB(245, 252, 255), tex = TEX.Bolt, pitch = 1.32 },
	QuebraGuarda = { variant = "heavy", c1 = Color3.fromRGB(255, 146, 56), c2 = Color3.fromRGB(255, 236, 178), pitch = 0.96 },
	Rasteira = { variant = "sweep", c1 = Color3.fromRGB(238, 196, 118), c2 = Color3.fromRGB(255, 242, 210), pitch = 1.15 },
	CorpoDeFerro = { variant = "defense", c1 = Color3.fromRGB(168, 206, 242), c2 = Color3.fromRGB(240, 248, 255), pitch = 0.88 },
	SocoDrenante = { variant = "jab", c1 = Color3.fromRGB(98, 242, 148), c2 = Color3.fromRGB(228, 255, 236), drain = true, pitch = 1.06 },
	PunhoDemolidor = { variant = "heavy", c1 = Color3.fromRGB(110, 236, 255), c2 = Color3.fromRGB(255, 236, 170), breaksProtect = true, heavy = true, pitch = 0.88 },
	OndaDeImpacto = { variant = "wave", c1 = Color3.fromRGB(255, 164, 62), c2 = Color3.fromRGB(255, 240, 185), heavy = true, pitch = 0.84 },
	GritoDeGuerra = { variant = "roar", c1 = Color3.fromRGB(255, 112, 62), c2 = Color3.fromRGB(255, 224, 115), pitch = 0.90 },
	PunhoArdente = { variant = "heavy", c1 = Color3.fromRGB(255, 96, 28), c2 = Color3.fromRGB(255, 226, 108), tex = TEX.Flame, heavy = true, pitch = 0.95 },
	GiroVarredor = { variant = "sweep", c1 = Color3.fromRGB(132, 238, 255), c2 = Color3.fromRGB(245, 255, 255), clearGust = true, pitch = 1.2 },
	FocoInterior = { variant = "heal", c1 = Color3.fromRGB(92, 245, 162), c2 = Color3.fromRGB(255, 244, 178), pitch = 1.1 },
	ImpactoTotal = { variant = "heavy", c1 = Color3.fromRGB(255, 76, 56), c2 = Color3.fromRGB(255, 228, 132), recoil = true, heavy = true, pitch = 0.82 },
	Investida = { variant = "rush", c1 = Color3.fromRGB(245, 210, 140), c2 = Color3.fromRGB(255, 252, 240), pitch = 1.1 },
	PunhoDeMare = { variant = "jab", c1 = Color3.fromRGB(58, 182, 255), c2 = Color3.fromRGB(215, 246, 255), pitch = 1.05 },

	-- MAGO (16 genericos + BrasaViva + Descarga + Estatica)
	EsferaArcana = { variant = "orb", c1 = Color3.fromRGB(168, 104, 255), c2 = Color3.fromRGB(238, 215, 255), pitch = 1.12 },
	ChamaMistica = { variant = "flames", c1 = Color3.fromRGB(255, 108, 42), c2 = Color3.fromRGB(255, 214, 108), pitch = 1.02 },
	SeloParalisante = { variant = "paralysis", c1 = Color3.fromRGB(255, 226, 56), c2 = Color3.fromRGB(255, 252, 200), pitch = 1.24 },
	PulsoVeloz = { variant = "orb", c1 = Color3.fromRGB(115, 216, 255), c2 = Color3.fromRGB(245, 252, 255), pitch = 1.35 },
	OndaArcana = { variant = "wave", c1 = Color3.fromRGB(178, 96, 255), c2 = Color3.fromRGB(130, 218, 255), pitch = 1.04 },
	RaioCongelante = { variant = "beam", c1 = Color3.fromRGB(108, 226, 255), c2 = Color3.fromRGB(240, 252, 255), tex = TEX.Diamond, pitch = 1.18 },
	FogoFatuo = { variant = "burn", c1 = Color3.fromRGB(120, 198, 255), c2 = Color3.fromRGB(255, 138, 56), pitch = 1.14 },
	MenteCalma = { variant = "defense", c1 = Color3.fromRGB(172, 138, 255), c2 = Color3.fromRGB(160, 242, 255), pitch = 1.16 },
	SifaoArcano = { variant = "orb", c1 = Color3.fromRGB(132, 248, 178), c2 = Color3.fromRGB(196, 132, 255), drain = true, pitch = 1.08 },
	NevoaDoSono = { variant = "sleep", c1 = Color3.fromRGB(186, 152, 255), c2 = Color3.fromRGB(238, 228, 255), pitch = 0.92 },
	BarreiraArcana = { variant = "wall", c1 = Color3.fromRGB(142, 192, 255), c2 = Color3.fromRGB(228, 246, 255), pitch = 1.06 },
	RunasToxicas = { variant = "toxic", c1 = Color3.fromRGB(172, 72, 248), c2 = Color3.fromRGB(145, 255, 128), pitch = 0.98 },
	CuraLuminosa = { variant = "heal", c1 = Color3.fromRGB(105, 252, 168), c2 = Color3.fromRGB(255, 248, 196), pitch = 1.18 },
	Purificacao = { variant = "cleanse", c1 = Color3.fromRGB(168, 245, 255), c2 = Color3.fromRGB(255, 255, 255), pitch = 1.24 },
	ExplosaoAstral = { variant = "stars", c1 = Color3.fromRGB(192, 118, 255), c2 = Color3.fromRGB(255, 226, 126), heavy = true, pitch = 0.92 },
	MeteoroArcano = { variant = "meteor", c1 = Color3.fromRGB(196, 92, 255), c2 = Color3.fromRGB(255, 168, 62), heavy = true, pitch = 0.80 },
	BrasaViva = { variant = "flames", c1 = Color3.fromRGB(255, 92, 28), c2 = Color3.fromRGB(255, 222, 98), pitch = 1.08 },
	Descarga = { variant = "lightning", c1 = Color3.fromRGB(255, 232, 68), c2 = Color3.fromRGB(145, 232, 255), heavy = true, pitch = 1.15 },
	Estatica = { variant = "paralysis", c1 = Color3.fromRGB(255, 236, 78), c2 = Color3.fromRGB(195, 242, 255), pitch = 1.28 },

	-- ATIRADOR (15 genericos)
	DisparoPreciso = { variant = "dart", c1 = Color3.fromRGB(115, 232, 255), c2 = Color3.fromRGB(255, 255, 255), pitch = 1.26 },
	TiroPerfurante = { variant = "beam", c1 = Color3.fromRGB(255, 196, 74), c2 = Color3.fromRGB(255, 250, 224), pitch = 1.12 },
	MiraFirme = { variant = "attack", c1 = Color3.fromRGB(255, 214, 78), c2 = Color3.fromRGB(255, 250, 215), pitch = 1.25 },
	TiroRapido = { variant = "dart", c1 = Color3.fromRGB(152, 242, 255), c2 = Color3.fromRGB(255, 255, 255), pitch = 1.38 },
	ChuvaDeProjeteis = { variant = "shots", c1 = Color3.fromRGB(130, 224, 255), c2 = Color3.fromRGB(255, 244, 190), pitch = 1.22 },
	DardoVenenoso = { variant = "dart", c1 = Color3.fromRGB(178, 84, 255), c2 = Color3.fromRGB(142, 255, 132), tex = TEX.Puff, pitch = 1.18 },
	FocoDePrecisao = { variant = "attack", c1 = Color3.fromRGB(98, 234, 255), c2 = Color3.fromRGB(255, 232, 128), pitch = 1.28 },
	DisparoDeRede = { variant = "web", c1 = Color3.fromRGB(224, 246, 255), c2 = Color3.fromRGB(132, 222, 255), pitch = 1.10 },
	TiroDeSupressao = { variant = "shots", c1 = Color3.fromRGB(255, 168, 72), c2 = Color3.fromRGB(255, 242, 198), pitch = 1.14 },
	DisparoRompeEscudo = { variant = "beam", c1 = Color3.fromRGB(108, 242, 255), c2 = Color3.fromRGB(255, 248, 200), breaksProtect = true, heavy = true, pitch = 0.98 },
	BombaDeFumaca = { variant = "smoke", c1 = Color3.fromRGB(112, 118, 152), c2 = Color3.fromRGB(190, 198, 228), pitch = 0.88 },
	MinaDeEstrepes = { variant = "spikes", c1 = Color3.fromRGB(255, 164, 72), c2 = Color3.fromRGB(225, 232, 245), pitch = 1.02 },
	DardoEletrico = { variant = "dart", c1 = Color3.fromRGB(255, 234, 72), c2 = Color3.fromRGB(165, 238, 255), tex = TEX.Bolt, pitch = 1.28 },
	RajadaTatica = { variant = "shots", c1 = Color3.fromRGB(255, 142, 72), c2 = Color3.fromRGB(255, 236, 142), heavy = true, pitch = 1.16 },
	DisparoDeElite = { variant = "beam", c1 = Color3.fromRGB(255, 86, 86), c2 = Color3.fromRGB(255, 236, 138), heavy = true, pitch = 0.90 },

	-- UNIVERSAL (10 genericos + Esforco)
	AtaqueRapido = { variant = "rush", c1 = Color3.fromRGB(215, 242, 255), c2 = Color3.fromRGB(255, 255, 255), pitch = 1.32 },
	Proteger = { variant = "dome", c1 = Color3.fromRGB(72, 232, 238), c2 = Color3.fromRGB(225, 255, 255), pitch = 1.18 },
	OlharIntimidador = { variant = "glare", c1 = Color3.fromRGB(255, 76, 88), c2 = Color3.fromRGB(255, 212, 148), pitch = 0.86 },
	GuardaAmpla = { variant = "wall", c1 = Color3.fromRGB(78, 236, 224), c2 = Color3.fromRGB(225, 255, 248), pitch = 1.08 },
	VenenoPuro = { variant = "poison", c1 = Color3.fromRGB(172, 68, 248), c2 = Color3.fromRGB(132, 255, 118), pitch = 0.96 },
	Agilidade = { variant = "speed", c1 = Color3.fromRGB(122, 242, 255), c2 = Color3.fromRGB(255, 255, 255), pitch = 1.32 },
	Desobstruir = { variant = "clear", c1 = Color3.fromRGB(156, 246, 255), c2 = Color3.fromRGB(255, 255, 255), pitch = 1.22 },
	VentoAFavor = { variant = "tailwind", c1 = Color3.fromRGB(115, 242, 225), c2 = Color3.fromRGB(255, 242, 168), pitch = 1.18 },
	MuralhaDeFerro = { variant = "defense", c1 = Color3.fromRGB(178, 208, 238), c2 = Color3.fromRGB(245, 250, 255), pitch = 0.86 },
	Recuperacao = { variant = "heal", c1 = Color3.fromRGB(98, 248, 164), c2 = Color3.fromRGB(240, 255, 228), pitch = 1.14 },
	Esforco = { variant = "rush", c1 = Color3.fromRGB(215, 218, 232), c2 = Color3.fromRGB(255, 255, 255), recoil = true, pitch = 1.0 },
}

local PROC_HANDLERS: { [string]: any } = {}

local function procSfx(ctx, phase: string, volMult: number?)
	local grp = VfxAssets.InferSfxGroup(ctx.vfxName or "", ctx.moveId, ctx.cfg)
	local p = (ctx.cfg and ctx.cfg.pitch) or 1.0
	VfxAssets.PlayElementalSfx(ctx.fx, grp, phase, volMult or 1.0, p)
end

-- 1. GenSlash: cortes, estocadas, giros 360 e golpes pesados de Espadachim (Dash + SlashCrescent + Flipbook 4x4)
PROC_HANDLERS.GenSlash = {
	Charge = function(ctx)
		local cfg = ctx.cfg
		local hp = handPos(ctx.attacker)
		procSfx(ctx, "Charge", 0.85)
		MeshVfx.EmitFlipbook(ctx.fx, hp, "ImpactStar4x4", {
			Color1 = cfg.c2 or Color3.new(1, 1, 1), Color2 = cfg.c1, Count = 5, SizeStart = 0.9, SizeEnd = 1.9, Life = 0.24, Brightness = 4.2,
		})
		genLight(ctx.fx, hp, cfg.c1, 2.8, 11)
	end,
	Release = function(ctx)
		local cfg = ctx.cfg
		local aRoot = rootOf(ctx.attacker)
		local startPos = aRoot.CFrame:PointToWorldSpace(Vector3.new(0, 0.6, -1.8))
		local endPos = ctxCenterOfTargets(ctx)
		local travel = math.max(0.10, (ctx.timing.Impact or 0.38) - (ctx.timing.Release or 0.24))
		procSfx(ctx, "Release", if cfg.heavy then 1.15 else 0.95)

		local lookCF = CFrame.lookAt(startPos, if (endPos - startPos).Magnitude > 0.1 then endPos else (startPos + aRoot.CFrame.LookVector))
		if cfg.variant == "spin" then
			MeshVfx.SpawnAnimatedMesh(ctx.fx, "SlashCrescent", CFrame.new(aRoot.Position + Vector3.new(0, 0.4, 0)), {
				Color = cfg.c1, Color2 = cfg.c2, ScaleStart = Vector3.new(2.5, 1.2, 2.5), ScaleEnd = Vector3.new(9.5, 2.2, 9.5),
				SpinRate = Vector3.new(0, 16, 0), Duration = 0.36,
			})
			genFluidSwarm(ctx, startPos, endPos, travel, cfg.c1, cfg.c2, {
				strands = 2, radius = 1.5, turns = 1.2, arcUp = 0.2, trailW = 0.72, flowTex = TEX.Fire, flowRate = 48, moteRate = 64,
			})
		else
			MeshVfx.SpawnAnimatedMesh(ctx.fx, "SlashCrescent", lookCF * CFrame.Angles(0, 0, math.rad(if cfg.variant == "thrust" then 0 else -34)), {
				Color = cfg.c1, Color2 = cfg.c2,
				ScaleStart = Vector3.new(2.0, 1.2, 2.0),
				ScaleEnd = Vector3.new(if cfg.heavy then 8.8 else 6.8, 2.0, if cfg.heavy then 8.8 else 6.8),
				SpinRate = Vector3.new(0, 11, 0), Duration = 0.26,
			})
			genFluidSwarm(ctx, startPos, endPos, travel, cfg.c1, cfg.c2, {
				strands = if cfg.heavy then 3 else 2,
				radius = if cfg.variant == "thrust" then 0.42 elseif cfg.heavy then 1.25 else 0.85,
				turns = if cfg.variant == "thrust" then 2.0 else 1.1,
				arcUp = if cfg.variant == "thrust" then 0.1 else 0.4,
				trailW = if cfg.heavy then 0.90 else 0.68,
				flowTex = if cfg.tex == TEX.Puff then TEX.Smoke else TEX.Fire,
				flowRate = if cfg.heavy then 62 else 46,
				moteRate = if cfg.heavy then 75 else 56,
				flowSz = if cfg.heavy then 1.55 else 1.15,
			})
		end
	end,
	Impact = function(ctx)
		local cfg = ctx.cfg
		local aPos = rootOf(ctx.attacker).Position
		CombatAnimator.Hitstop(ctx.attacker, if cfg.heavy then 0.058 else 0.040)
		procSfx(ctx, "Impact", if cfg.heavy then 1.2 else 1.0)
		springShake(if cfg.heavy then 0.40 else 0.24, 0.26, 46, 12, if cfg.heavy then 1.2 else 0.7)
		if cfg.heavy then
			fovPunch(-3.2, 0.045, 0.20)
			ImpactJuice.PlayImpactFrame("Crit", cfg.c1)
		end

		for _, tModel in ipairs(ctxTargets(ctx)) do
			local hitPos = targetCenter(tModel)
			local hitLook = CFrame.lookAt(hitPos, Vector3.new(aPos.X, hitPos.Y, aPos.Z))
			if cfg.variant == "spin" then
				genSlashMark(ctx.fx, hitLook, Vector3.new(0, 0.35, -0.7), 68, 6.4, 0.26, cfg.c1, cfg.c2)
				genSlashMark(ctx.fx, hitLook, Vector3.new(0, -0.25, -0.7), -68, 6.0, 0.24, cfg.c1, cfg.c2)
			else
				genSlashMark(ctx.fx, hitLook, Vector3.new(0, 0.12, -0.7), if cfg.variant == "thrust" then 0 else -38, if cfg.heavy then 7.6 else 6.2, if cfg.heavy then 0.32 else 0.26, cfg.c1, cfg.c2)
			end
			MeshVfx.EmitFlipbook(ctx.fx, hitPos, "SlashArc4x4", {
				Color1 = cfg.c2 or Color3.new(1, 1, 1), Color2 = cfg.c1, Count = if cfg.heavy then 8 else 5,
				SizeStart = if cfg.heavy then 3.0 else 2.2, SizeEnd = if cfg.heavy then 6.2 else 4.6, Life = 0.30, Brightness = 4.4,
			})
			MeshVfx.EmitFlipbook(ctx.fx, hitPos, "ImpactStar4x4", {
				Color1 = Color3.new(1, 1, 1), Color2 = cfg.c1, Count = if cfg.heavy then 8 else 5,
				SizeStart = 1.6, SizeEnd = if cfg.heavy then 4.6 else 3.4, Life = 0.28, Brightness = 4.4,
			})
			MeshVfx.SpawnAnimatedMesh(ctx.fx, "ImpactRing", hitLook, {
				Color = cfg.c1, Color2 = cfg.c2, ScaleStart = Vector3.new(1.2, 1.2, 1.2),
				ScaleEnd = Vector3.new(if cfg.heavy then 8.4 else 6.0, if cfg.heavy then 8.4 else 6.0, if cfg.heavy then 8.4 else 6.0), Duration = 0.28,
			})
			if cfg.heavy then
				MeshVfx.SpawnGroundImpact(ctx.fx, hitPos, { Radius = 6.0, RockCount = 7, Duration = 1.0 })
			end
			genLight(ctx.fx, hitPos, cfg.c1, if cfg.heavy then 3.8 else 3.0, 16)
			if cfg.drain then genDrainOrbs(ctx.fx, hitPos, ctx.attacker, cfg.c1, cfg.c2) end
			if cfg.breaksProtect then genShieldShatter(ctx.fx, hitPos) end
		end
		if cfg.recoil and alive(ctx.attacker) then
			MeshVfx.EmitFlipbook(ctx.fx, targetCenter(ctx.attacker), "Smoke4x4", {
				Color1 = cfg.c1, Color2 = Color3.fromRGB(255, 220, 200), Count = 6, SizeStart = 1.4, SizeEnd = 3.0, Life = 0.34, LightEmission = 0.35,
			})
		end
	end,
	Duration = 0.90,
}

-- 2. GenMelee: socos, chutes varredores e investidas marciais (Dash + ImpactRing + Flipbook 4x4 + Lightning/Debris)
PROC_HANDLERS.GenMelee = {
	Charge = function(ctx)
		local cfg = ctx.cfg
		local hp = handPos(ctx.attacker)
		procSfx(ctx, "Charge", 0.85)
		MeshVfx.EmitFlipbook(ctx.fx, hp, "EnergyPulse4x4", {
			Color1 = cfg.c2 or Color3.new(1, 1, 1), Color2 = cfg.c1, Count = 5, SizeStart = 0.8, SizeEnd = 2.0, Life = 0.26, Brightness = 4.0,
		})
		genLight(ctx.fx, hp, cfg.c1, 2.8, 11)
	end,
	Release = function(ctx)
		local cfg = ctx.cfg
		local aRoot = rootOf(ctx.attacker)
		procSfx(ctx, "Release", if cfg.heavy then 1.15 else 0.95)
		local startPos = handPos(ctx.attacker)
		local endPos = ctxCenterOfTargets(ctx)
		local travel = math.max(0.09, (ctx.timing.Impact or 0.34) - (ctx.timing.Release or 0.22))
		local sfxGrp = VfxAssets.InferSfxGroup("GenMelee", ctx.moveId, cfg)
		if sfxGrp == "Lightning" then
			MeshVfx.SpawnLightning(ctx.fx, startPos, endPos, Color3.fromRGB(245, 252, 255), cfg.c1, { Count = 2, Thickness = 0.14, Duration = 0.22 })
		end
		genFluidSwarm(ctx, if cfg.variant == "rush" then aRoot.Position else startPos, endPos, travel, cfg.c1, cfg.c2, {
			strands = if cfg.heavy then 3 else 2,
			radius = if cfg.heavy then 1.05 elseif cfg.variant == "sweep" then 1.25 else 0.58,
			turns = 1.5,
			arcUp = if cfg.variant == "sweep" then 0.15 else 0.24,
			trailW = if cfg.heavy then 0.88 else 0.62,
			flowTex = if cfg.variant == "sweep" then TEX.Smoke else TEX.Fire,
			flowRate = if cfg.heavy then 65 else 48,
			moteRate = if cfg.heavy then 75 else 56,
			flowSz = if cfg.heavy then 1.45 else 1.05,
		})
	end,
	Impact = function(ctx)
		local cfg = ctx.cfg
		local aPos = rootOf(ctx.attacker).Position
		CombatAnimator.Hitstop(ctx.attacker, if cfg.heavy then 0.058 else 0.038)
		procSfx(ctx, "Impact", if cfg.heavy then 1.2 else 1.0)
		springShake(if cfg.heavy then 0.42 else 0.24, 0.26, 46, 12, if cfg.heavy then 1.3 else 0.7)
		if cfg.heavy then
			fovPunch(-3.2, 0.045, 0.22)
			ImpactJuice.PlayImpactFrame("Crit", cfg.c1)
		end

		local sfxGrp = VfxAssets.InferSfxGroup("GenMelee", ctx.moveId, cfg)
		for _, tModel in ipairs(ctxTargets(ctx)) do
			local hitPos = targetCenter(tModel)
			local hitLook = CFrame.lookAt(hitPos, Vector3.new(aPos.X, hitPos.Y, aPos.Z))
			MeshVfx.EmitFlipbook(ctx.fx, hitPos, "ImpactStar4x4", {
				Color1 = Color3.new(1, 1, 1), Color2 = cfg.c1, Count = if cfg.heavy then 9 else 6,
				SizeStart = if cfg.heavy then 2.4 else 1.7, SizeEnd = if cfg.heavy then 5.2 else 3.8, Life = 0.30, Brightness = 4.6,
			})
			local secondFlip = if sfxGrp == "Water" then "WaterSplash4x4" elseif sfxGrp == "Lightning" then "Electric4x4" else "Explosion4x4"
			MeshVfx.EmitFlipbook(ctx.fx, hitPos, secondFlip, {
				Color1 = cfg.c1, Color2 = cfg.c2 or cfg.c1, Count = if cfg.heavy then 8 else 5,
				SizeStart = 2.0, SizeEnd = if cfg.heavy then 5.0 else 3.6, Life = 0.34, Brightness = 3.8,
			})
			MeshVfx.SpawnAnimatedMesh(ctx.fx, if cfg.heavy then "ShockDome" else "ImpactRing", hitLook, {
				Color = cfg.c1, Color2 = cfg.c2, ScaleStart = Vector3.new(1.2, 1.2, 1.2),
				ScaleEnd = Vector3.new(if cfg.heavy then 8.6 else 6.0, if cfg.heavy then 8.6 else 6.0, if cfg.heavy then 8.6 else 6.0), Duration = 0.30,
			})
			if sfxGrp == "Lightning" then
				MeshVfx.SpawnLightning(ctx.fx, hitPos + Vector3.new(0, 3.2, 0), hitPos - Vector3.new(0, 1.8, 0), Color3.new(1, 1, 1), cfg.c1, { Count = 3, Thickness = 0.14, Duration = 0.26 })
			elseif cfg.heavy then
				MeshVfx.SpawnGroundImpact(ctx.fx, hitPos, { Radius = 6.5, RockCount = 8, Duration = 1.05 })
			end
			genLight(ctx.fx, hitPos, cfg.c1, if cfg.heavy then 3.8 else 3.0, 16)
			if cfg.drain then genDrainOrbs(ctx.fx, hitPos, ctx.attacker, cfg.c1, cfg.c2) end
			if cfg.breaksProtect then genShieldShatter(ctx.fx, hitPos) end
		end
		if cfg.recoil and alive(ctx.attacker) then
			MeshVfx.EmitFlipbook(ctx.fx, targetCenter(ctx.attacker), "Smoke4x4", {
				Color1 = cfg.c1, Color2 = Color3.fromRGB(255, 220, 200), Count = 6, SizeStart = 1.4, SizeEnd = 3.0, Life = 0.34, LightEmission = 0.35,
			})
		end
	end,
	Duration = 0.88,
}

-- 3. GenGroundWave: soco no chao enviando ondas sismicas com rochas 3D reais e ShockDome
PROC_HANDLERS.GenGroundWave = {
	Charge = function(ctx)
		local cfg = ctx.cfg
		local aPos = rootOf(ctx.attacker).Position
		procSfx(ctx, "Charge", 0.95)
		MeshVfx.SpawnLevitatingRocks(ctx.fx, aPos, 4.2, 6, 0.55)
		MeshVfx.EmitFlipbook(ctx.fx, aPos + Vector3.new(0, 1.0, 0), "EnergyPulse4x4", {
			Color1 = cfg.c2 or Color3.new(1, 1, 1), Color2 = cfg.c1, Count = 5, SizeStart = 1.4, SizeEnd = 3.2, Life = 0.28, Brightness = 3.8,
		})
	end,
	Release = function(ctx)
		local cfg = ctx.cfg
		local aRoot = rootOf(ctx.attacker)
		local floorPos = Vector3.new(aRoot.Position.X, groundY(ctx.attacker) + 0.35, aRoot.Position.Z)
		local travel = math.max(0.14, (ctx.timing.Impact or 0.52) - (ctx.timing.Release or 0.34))
		procSfx(ctx, "Release", 1.1)
		MeshVfx.SpawnGroundImpact(ctx.fx, floorPos, { Radius = 5.5, RockCount = 6, Duration = 0.9 })
		for _, tModel in ipairs(ctxTargets(ctx)) do
			local tPos = Vector3.new(targetCenter(tModel).X, groundY(tModel) + 0.4, targetCenter(tModel).Z)
			genFluidSwarm(ctx, floorPos, tPos, travel, cfg.c1, cfg.c2, {
				strands = 2, radius = 1.15, turns = 1.2, arcUp = 0.35, flowTex = TEX.Smoke, trailW = 0.85, flowRate = 60, moteRate = 60, flowSz = 1.8,
			})
			-- Lancas de rocha emergindo em onda ate o alvo
			for s = 1, 3 do
				task.delay((s - 1) * (travel * 0.28), function()
					if not ctx.alive then return end
					local p = floorPos:Lerp(tPos, s / 3.4)
					MeshVfx.SpawnAnimatedMesh(ctx.fx, "RockSpike", CFrame.new(p) * CFrame.Angles(0, math.random() * 6, 0), {
						Color = cfg.c1, Color2 = cfg.c2, ScaleStart = Vector3.new(1.0, 0.2, 1.0), ScaleEnd = Vector3.new(2.4, 5.2, 2.4), Duration = 0.42,
					})
				end)
			end
		end
		springShake(0.28, 0.24, 38, 10, 0.8)
	end,
	Impact = function(ctx)
		local cfg = ctx.cfg
		procSfx(ctx, "Impact", 1.2)
		springShake(0.42, 0.30, 42, 10, 1.2)
		fovPunch(-3.0, 0.05, 0.22)
		for _, tModel in ipairs(ctxTargets(ctx)) do
			local hitPos = targetCenter(tModel)
			MeshVfx.SpawnGroundImpact(ctx.fx, hitPos, { Radius = 8.0, RockCount = 12, Duration = 1.25 })
			MeshVfx.SpawnAnimatedMesh(ctx.fx, "ShockDome", CFrame.new(hitPos.X, groundY(tModel) + 0.4, hitPos.Z), {
				Color = cfg.c1, Color2 = cfg.c2, ScaleStart = Vector3.new(1.8, 1.2, 1.8), ScaleEnd = Vector3.new(9.5, 5.5, 9.5), Duration = 0.36,
			})
			MeshVfx.EmitFlipbook(ctx.fx, hitPos, "Explosion4x4", {
				Color1 = cfg.c2 or Color3.new(1, 1, 1), Color2 = cfg.c1, Count = 8, SizeStart = 2.6, SizeEnd = 5.8, Life = 0.42, Brightness = 3.8,
			})
			genLight(ctx.fx, hitPos, cfg.c1, 3.6, 16)
		end
	end,
	Duration = 1.00,
}

-- 4. GenProjectile: cometas arcanos, flechas de luz e feixes multicamada com scroll (MultiBeam + Flipbook 4x4)
PROC_HANDLERS.GenProjectile = {
	Charge = function(ctx)
		local cfg = ctx.cfg
		local hp = handPos(ctx.attacker)
		procSfx(ctx, "Charge", 0.9)
		MeshVfx.SpawnAnimatedMesh(ctx.fx, "AuraShell", CFrame.new(hp), {
			Color = cfg.c1, Color2 = cfg.c2, ScaleStart = Vector3.new(0.4, 0.4, 0.4), ScaleEnd = Vector3.new(2.2, 2.2, 2.2),
			SpinRate = Vector3.new(4, 9, 3), Duration = 0.26, StartTrans = 0.12, EndTrans = 0.85,
		})
		MeshVfx.EmitFlipbook(ctx.fx, hp, "EnergyPulse4x4", {
			Color1 = cfg.c2 or Color3.new(1, 1, 1), Color2 = cfg.c1, Count = 5, SizeStart = 1.1, SizeEnd = 2.4, Life = 0.26, Brightness = 4.2,
		})
		genLight(ctx.fx, hp, cfg.c1, 2.8, 11)
	end,
	Release = function(ctx)
		local cfg = ctx.cfg
		local fromPos = handPos(ctx.attacker)
		local toPos = ctxCenterOfTargets(ctx)
		local travel = math.max(0.11, (ctx.timing.Impact or 0.44) - (ctx.timing.Release or 0.28))
		procSfx(ctx, "Release", if cfg.heavy then 1.15 else 0.95)

		if cfg.variant == "beam" then
			local beam = MeshVfx.SpawnMultiBeam(ctx.fx, fromPos, toPos, cfg.c2 or Color3.new(1, 1, 1), cfg.c1, {
				Width = if cfg.heavy then 2.2 else 1.5, TextureSpeed = 5.5,
			})
			MeshVfx.SpawnAnimatedMesh(ctx.fx, "ImpactRing", CFrame.lookAt(fromPos, toPos), {
				Color = cfg.c1, Color2 = cfg.c2, ScaleStart = Vector3.new(0.8, 0.8, 0.8), ScaleEnd = Vector3.new(4.2, 4.2, 4.2), Duration = 0.24,
			})
			task.delay(travel + 0.16, function()
				beam.FadeOut(0.20)
			end)
		else
			genFluidSwarm(ctx, fromPos, toPos, travel, cfg.c1, cfg.c2, {
				strands = if cfg.variant == "dart" then 2 else 3,
				radius = if cfg.variant == "dart" then 0.34 else 0.84,
				turns = 2.2,
				arcUp = if cfg.variant == "dart" then 0.22 else 0.62,
				trailW = if cfg.variant == "dart" then 0.54 else 0.78,
				flowTex = if cfg.tex == TEX.Puff then TEX.Smoke else TEX.Fire,
				flowRate = 62, moteRate = 80, flowSz = if cfg.variant == "dart" then 0.95 else 1.45, moteSz = 0.50, trailLife = 0.26,
			})
		end
	end,
	Impact = function(ctx)
		local cfg = ctx.cfg
		procSfx(ctx, "Impact", if cfg.heavy then 1.2 else 1.0)
		springShake(if cfg.heavy then 0.38 else 0.24, 0.24, 46, 12, if cfg.heavy then 1.1 else 0.6)
		if cfg.heavy then
			fovPunch(-3.0, 0.045, 0.20)
			ImpactJuice.PlayImpactFrame("Crit", cfg.c1)
		end

		local sfxGrp = VfxAssets.InferSfxGroup("GenProjectile", ctx.moveId, cfg)
		local flipKey = if sfxGrp == "Water" then "WaterSplash4x4" elseif sfxGrp == "Lightning" then "Electric4x4" else "Explosion4x4"
		for _, tModel in ipairs(ctxTargets(ctx)) do
			local hitPos = targetCenter(tModel)
			MeshVfx.EmitFlipbook(ctx.fx, hitPos, flipKey, {
				Color1 = cfg.c2 or Color3.new(1, 1, 1), Color2 = cfg.c1, Count = if cfg.heavy then 9 else 6,
				SizeStart = if cfg.heavy then 2.6 else 1.9, SizeEnd = if cfg.heavy then 5.8 else 4.2, Life = 0.36, Brightness = 4.4,
			})
			MeshVfx.EmitFlipbook(ctx.fx, hitPos, "ImpactStar4x4", {
				Color1 = Color3.new(1, 1, 1), Color2 = cfg.c1, Count = 6, SizeStart = 1.6, SizeEnd = 4.0, Life = 0.28, Brightness = 4.6,
			})
			MeshVfx.SpawnAnimatedMesh(ctx.fx, "ShockDome", CFrame.new(hitPos), {
				Color = cfg.c1, Color2 = cfg.c2, ScaleStart = Vector3.new(1.2, 1.2, 1.2),
				ScaleEnd = Vector3.new(if cfg.heavy then 8.4 else 6.2, if cfg.heavy then 8.4 else 6.2, if cfg.heavy then 8.4 else 6.2), Duration = 0.30,
			})
			if sfxGrp == "Lightning" then
				MeshVfx.SpawnLightning(ctx.fx, hitPos + Vector3.new(0, 3.0, 0), hitPos - Vector3.new(0, 1.5, 0), Color3.new(1, 1, 1), cfg.c1, { Count = 2, Thickness = 0.14, Duration = 0.24 })
			end
			genLight(ctx.fx, hitPos, cfg.c1, if cfg.heavy then 3.8 else 3.0, 16)
			if cfg.drain then genDrainOrbs(ctx.fx, hitPos, ctx.attacker, cfg.c1, cfg.c2) end
			if cfg.breaksProtect then genShieldShatter(ctx.fx, hitPos) end
		end
	end,
	Duration = 0.90,
}

-- 5. GenVolley: chuvas de projeteis, rajadas, ondas arcanas e leques elementais com Flipbooks 4x4
PROC_HANDLERS.GenVolley = {
	Charge = function(ctx)
		local cfg = ctx.cfg
		local hp = handPos(ctx.attacker)
		procSfx(ctx, "Charge", 0.9)
		MeshVfx.EmitFlipbook(ctx.fx, hp, "EnergyPulse4x4", {
			Color1 = cfg.c2 or Color3.new(1, 1, 1), Color2 = cfg.c1, Count = 4, SizeStart = 0.9, SizeEnd = 2.0, Life = 0.24, Brightness = 4.0,
		})
		MeshVfx.EmitFlipbook(ctx.fx, leftHandPos(ctx.attacker), "EnergyPulse4x4", {
			Color1 = cfg.c2 or Color3.new(1, 1, 1), Color2 = cfg.c1, Count = 4, SizeStart = 0.9, SizeEnd = 2.0, Life = 0.24, Brightness = 4.0,
		})
		genLight(ctx.fx, hp, cfg.c1, 2.8, 11)
	end,
	Release = function(ctx)
		local cfg = ctx.cfg
		local ts = ctxTargets(ctx)
		local aRoot = rootOf(ctx.attacker)
		local travel = math.max(0.15, (ctx.timing.Impact or 0.54) - (ctx.timing.Release or 0.30))
		procSfx(ctx, "Release", if cfg.heavy then 1.15 else 0.95)

		local shotsCount = if cfg.variant == "wave" then 3 else 5
		for i = 1, shotsCount do
			task.delay((i - 1) * 0.045, function()
				if not ctx.alive or not alive(ctx.attacker) then return end
				local tModel = ts[((i - 1) % math.max(1, #ts)) + 1]
				if not tModel or not alive(tModel) then return end
				local fromPos = if i % 2 == 0 then leftHandPos(ctx.attacker) else handPos(ctx.attacker)
				local toPos = targetCenter(tModel) + Vector3.new((math.random() - 0.5) * 1.4, (math.random() - 0.5) * 1.0, 0)
				local segDur = math.max(0.12, travel - (i - 1) * 0.025)
				genFluidSwarm(ctx, fromPos, toPos, segDur, cfg.c1, cfg.c2, {
					strands = 1, radius = 0.75 + (i % 2) * 0.55, turns = 0.95, phaseOffset = i * 1.25,
					arcUp = 0.5 + (i % 3) * 0.45, trailW = if cfg.variant == "wave" then 0.92 else 0.62,
					flowTex = TEX.Fire, flowRate = 52, moteRate = 64,
					flowSz = if cfg.variant == "flames" or cfg.variant == "wave" then 1.5 else 1.05, moteSz = 0.46,
				})
			end)
		end
		if cfg.variant == "flames" then
			MeshVfx.EmitFlipbook(ctx.fx, aRoot.CFrame:PointToWorldSpace(Vector3.new(0, 0.6, -1.8)), "Explosion4x4", {
				Color1 = cfg.c1, Color2 = cfg.c2, Count = 6, SizeStart = 1.6, SizeEnd = 3.2, Life = 0.32, Brightness = 4.0,
			})
		end
	end,
	Impact = function(ctx)
		local cfg = ctx.cfg
		procSfx(ctx, "Impact", if cfg.heavy then 1.15 else 1.0)
		springShake(if cfg.heavy then 0.38 else 0.24, 0.26, 44, 11, 1.0)
		local sfxGrp = VfxAssets.InferSfxGroup("GenVolley", ctx.moveId, cfg)
		local flipKey = if sfxGrp == "Water" then "WaterSplash4x4" else "Explosion4x4"
		for _, tModel in ipairs(ctxTargets(ctx)) do
			local hitPos = targetCenter(tModel)
			MeshVfx.EmitFlipbook(ctx.fx, hitPos, flipKey, {
				Color1 = cfg.c2 or Color3.new(1, 1, 1), Color2 = cfg.c1, Count = if cfg.heavy then 9 else 6,
				SizeStart = 2.2, SizeEnd = 5.2, Life = 0.38, Brightness = 4.2,
			})
			MeshVfx.EmitFlipbook(ctx.fx, hitPos, "ImpactStar4x4", {
				Color1 = Color3.new(1, 1, 1), Color2 = cfg.c1, Count = 6, SizeStart = 1.6, SizeEnd = 3.8, Life = 0.30, Brightness = 4.4,
			})
			MeshVfx.SpawnAnimatedMesh(ctx.fx, "ShockDome", CFrame.new(hitPos), {
				Color = cfg.c1, Color2 = cfg.c2, ScaleStart = Vector3.new(1.2, 1.2, 1.2), ScaleEnd = Vector3.new(7.4, 7.4, 7.4), Duration = 0.32,
			})
			genLight(ctx.fx, hitPos, cfg.c1, 3.4, 16)
		end
	end,
	Duration = 0.95,
}

-- 6. GenSkyStrike: raios celestes 3D reais (Descarga) e meteoros arcanos com cratera + Impact Frame!
PROC_HANDLERS.GenSkyStrike = {
	Charge = function(ctx)
		local cfg = ctx.cfg
		local hp = handPos(ctx.attacker)
		procSfx(ctx, "Charge", 1.0)
		ImpactJuice.PlayArenaDarken(0.85, cfg.c1, 0.42)
		MeshVfx.EmitFlipbook(ctx.fx, hp + Vector3.new(0, 1.2, 0), "EnergyPulse4x4", {
			Color1 = cfg.c2 or Color3.new(1, 1, 1), Color2 = cfg.c1, Count = 6, SizeStart = 1.4, SizeEnd = 3.4, Life = 0.32, Brightness = 4.4,
		})
		for _, tModel in ipairs(ctxTargets(ctx)) do
			local skyPos = targetCenter(tModel) + Vector3.new(0, 15.0, 0)
			MeshVfx.SpawnAnimatedMesh(ctx.fx, "WindVortex", CFrame.new(skyPos), {
				Color = cfg.c1, Color2 = cfg.c2, ScaleStart = Vector3.new(1.5, 1.2, 1.5), ScaleEnd = Vector3.new(6.8, 3.2, 6.8),
				SpinRate = Vector3.new(0, 10, 0), Duration = 0.42,
			})
		end
	end,
	Release = function(ctx)
		local cfg = ctx.cfg
		local travel = math.max(0.15, (ctx.timing.Impact or 0.56) - (ctx.timing.Release or 0.32))
		procSfx(ctx, "Release", 1.15)
		for _, tModel in ipairs(ctxTargets(ctx)) do
			local hitPos = targetCenter(tModel)
			local skyPos = hitPos + Vector3.new(if cfg.variant == "meteor" then 5.2 else 0.8, 18.0, 0)
			if cfg.variant == "meteor" then
				genFluidSwarm(ctx, skyPos, hitPos, travel, cfg.c1, cfg.c2, {
					strands = 3, radius = 1.25, turns = 1.8, arcUp = 0, trailW = 1.45, flowTex = TEX.Fire,
					flowRate = 85, moteRate = 90, flowSz = 2.4, moteSz = 0.65, trailLife = 0.30,
				})
			else
				-- Raios 3D reais caindo do ceu com ramificacoes!
				MeshVfx.SpawnLightning(ctx.fx, skyPos, hitPos, Color3.fromRGB(250, 254, 255), cfg.c1, {
					Count = 4, Thickness = 0.24, Duration = 0.34, BranchChance = 0.55,
				})
			end
		end
	end,
	Impact = function(ctx)
		local cfg = ctx.cfg
		procSfx(ctx, "Impact", 1.25)
		ImpactJuice.PlayImpactFrame("Special", cfg.c1)
		springShake(0.48, 0.34, 46, 10, 1.6)
		fovPunch(-4.0, 0.05, 0.24)
		for _, tModel in ipairs(ctxTargets(ctx)) do
			local hitPos = targetCenter(tModel)
			local gy = groundY(tModel) + 0.25
			if cfg.variant ~= "meteor" then
				MeshVfx.SpawnLightning(ctx.fx, hitPos + Vector3.new(0, 18, 0), hitPos, Color3.new(1, 1, 1), cfg.c1, {
					Count = 3, Thickness = 0.28, Duration = 0.28, BranchChance = 0.60,
				})
				MeshVfx.EmitFlipbook(ctx.fx, hitPos, "Electric4x4", {
					Color1 = Color3.new(1, 1, 1), Color2 = cfg.c1, Count = 10, SizeStart = 2.8, SizeEnd = 6.2, Life = 0.36, Brightness = 4.8,
				})
			else
				MeshVfx.EmitFlipbook(ctx.fx, hitPos, "Explosion4x4", {
					Color1 = cfg.c2 or Color3.new(1, 1, 1), Color2 = cfg.c1, Count = 12, SizeStart = 3.2, SizeEnd = 7.4, Life = 0.44, Brightness = 4.6,
				})
			end
			MeshVfx.SpawnAnimatedMesh(ctx.fx, "ShockDome", CFrame.new(hitPos.X, gy + 0.3, hitPos.Z), {
				Color = cfg.c1, Color2 = cfg.c2, ScaleStart = Vector3.new(2.0, 1.4, 2.0), ScaleEnd = Vector3.new(11.5, 6.8, 11.5), Duration = 0.38,
			})
			MeshVfx.SpawnGroundImpact(ctx.fx, hitPos, { Radius = 8.5, RockCount = 12, Duration = 1.25 })
			genLight(ctx.fx, hitPos, cfg.c1, 4.0, 20)
		end
	end,
	Duration = 1.05,
}

-- 7. GenHex: maldicoes, selos de status, nevoas, fumaca e paralisia eletrica com Flipbooks + Raios 3D
PROC_HANDLERS.GenHex = {
	Charge = function(ctx)
		local cfg = ctx.cfg
		local hp = handPos(ctx.attacker)
		procSfx(ctx, "Charge", 0.85)
		MeshVfx.EmitFlipbook(ctx.fx, hp, "EnergyPulse4x4", {
			Color1 = cfg.c2 or Color3.new(1, 1, 1), Color2 = cfg.c1, Count = 5, SizeStart = 0.9, SizeEnd = 2.2, Life = 0.28, Brightness = 3.8,
		})
	end,
	Release = function(ctx)
		local cfg = ctx.cfg
		procSfx(ctx, "Release", 0.95)
		local fromPos = handPos(ctx.attacker)
		local toPos = ctxCenterOfTargets(ctx)
		local travel = math.max(0.14, (ctx.timing.Impact or 0.48) - (ctx.timing.Release or 0.28))
		local sfxGrp = VfxAssets.InferSfxGroup("GenHex", ctx.moveId, cfg)
		if sfxGrp == "Lightning" then
			MeshVfx.SpawnLightning(ctx.fx, fromPos, toPos, Color3.new(1, 1, 1), cfg.c1, { Count = 3, Thickness = 0.14, Duration = 0.26 })
			return
		end
		if cfg.variant == "glare" then
			MeshVfx.EmitFlipbook(ctx.fx, rootOf(ctx.attacker).Position + Vector3.new(0, 1.5, 0), "ImpactStar4x4", {
				Color1 = cfg.c2 or Color3.new(1, 1, 1), Color2 = cfg.c1, Count = 6, SizeStart = 1.6, SizeEnd = 4.2, Life = 0.30, Brightness = 4.4,
			})
			return
		end
		local isCloud = cfg.variant == "smoke" or cfg.variant == "sleep" or cfg.variant == "poison"
		genFluidSwarm(ctx, fromPos, toPos, travel, cfg.c1, cfg.c2, {
			strands = 2, radius = 0.85, turns = 1.6, arcUp = 1.2, trailW = 0.62,
			flowTex = if isCloud then TEX.Smoke else TEX.Fire, flowRate = 52, moteRate = 58, flowSz = 1.45,
		})
	end,
	Impact = function(ctx)
		local cfg = ctx.cfg
		procSfx(ctx, "Impact", 0.95)
		local sfxGrp = VfxAssets.InferSfxGroup("GenHex", ctx.moveId, cfg)
		local isCloud = cfg.variant == "smoke" or cfg.variant == "sleep" or cfg.variant == "poison"
		for _, tModel in ipairs(ctxTargets(ctx)) do
			local hitPos = targetCenter(tModel)
			local gy = groundY(tModel) + 0.25
			MeshVfx.SpawnAnimatedMesh(ctx.fx, "WindVortex", CFrame.new(hitPos.X, gy + 1.8, hitPos.Z), {
				Color = cfg.c1, Color2 = cfg.c2, ScaleStart = Vector3.new(1.4, 1.8, 1.4), ScaleEnd = Vector3.new(5.4, 5.2, 5.4),
				SpinRate = Vector3.new(0, 9, 0), Duration = 0.48,
			})
			MeshVfx.EmitFlipbook(ctx.fx, hitPos, if sfxGrp == "Lightning" then "Electric4x4" elseif isCloud then "Smoke4x4" else "EnergyPulse4x4", {
				Color1 = cfg.c1, Color2 = cfg.c2 or cfg.c1, Count = if cfg.variant == "smoke" then 10 else 7,
				SizeStart = 2.0, SizeEnd = 4.8, Life = 0.48, Brightness = if isCloud then 2.2 else 4.0, LightEmission = if isCloud then 0.35 else 0.92,
			})
			if sfxGrp == "Lightning" then
				MeshVfx.SpawnLightning(ctx.fx, hitPos + Vector3.new(0, 3.2, 0), hitPos - Vector3.new(0, 1.2, 0), Color3.new(1, 1, 1), cfg.c1, { Count = 3, Thickness = 0.14, Duration = 0.30 })
			end
			genLight(ctx.fx, hitPos, cfg.c1, 2.8, 13)
		end
	end,
	Duration = 0.92,
}

-- 8. GenBuff: posturas, gritos de guerra e danca das espadas (WindVortex + pedras levitando + EnergyPulse4x4)
PROC_HANDLERS.GenBuff = {
	Charge = function(ctx)
		local cfg = ctx.cfg
		local aPos = rootOf(ctx.attacker).Position
		procSfx(ctx, "Charge", 0.9)
		MeshVfx.SpawnLevitatingRocks(ctx.fx, aPos, 4.0, 5, 0.65)
		MeshVfx.EmitFlipbook(ctx.fx, aPos, "EnergyPulse4x4", {
			Color1 = cfg.c2 or Color3.new(1, 1, 1), Color2 = cfg.c1, Count = 5, SizeStart = 1.4, SizeEnd = 3.6, Life = 0.32, Brightness = 4.0,
		})
	end,
	Release = function(ctx)
		local cfg = ctx.cfg
		procSfx(ctx, "Release", 1.0)
		local targets = if cfg.variant == "roar" then ctxTargets(ctx) else { ctx.attacker }
		for _, m in ipairs(targets) do
			if not alive(m) then continue end
			local pos = targetCenter(m)
			local gy = groundY(m) + 0.25
			MeshVfx.SpawnAnimatedMesh(ctx.fx, "WindVortex", CFrame.new(pos.X, gy + 2.4, pos.Z), {
				Color = cfg.c1, Color2 = cfg.c2, ScaleStart = Vector3.new(1.8, 1.6, 1.8), ScaleEnd = Vector3.new(6.2, 6.4, 6.2),
				SpinRate = Vector3.new(0, 12, 0), Duration = 0.52,
			})
			MeshVfx.EmitFlipbook(ctx.fx, pos, "EnergyPulse4x4", {
				Color1 = cfg.c2 or Color3.new(1, 1, 1), Color2 = cfg.c1, Count = 7, SizeStart = 2.0, SizeEnd = 5.2, Life = 0.44, Brightness = 4.2,
			})
			genBurst(ctx.fx, Vector3.new(pos.X, gy + 0.6, pos.Z), TEX.SoftGlow, cfg.c2 or Color3.new(1, 1, 1), cfg.c1, 22, 5, 14, 0.55, 0.04, 0.48, 55, 0, Vector3.new(0, 14, 0), 1.2)
			genLight(ctx.fx, pos, cfg.c1, 3.2, 14)
		end
	end,
	Impact = function() end,
	Duration = 0.90,
}

-- 9. GenShield: Proteger, Guarda Ampla e Barreira Arcana (AuraShell transluzente + ondas de energia)
PROC_HANDLERS.GenShield = {
	Charge = function(ctx)
		local cfg = ctx.cfg
		procSfx(ctx, "Charge", 0.9)
		MeshVfx.EmitFlipbook(ctx.fx, targetCenter(ctx.attacker), "EnergyPulse4x4", {
			Color1 = cfg.c2 or Color3.new(1, 1, 1), Color2 = cfg.c1, Count = 4, SizeStart = 1.2, SizeEnd = 3.0, Life = 0.28, Brightness = 3.8,
		})
	end,
	Release = function(ctx)
		local cfg = ctx.cfg
		local aRoot = rootOf(ctx.attacker)
		procSfx(ctx, "Release", 1.0)
		if cfg.variant == "dome" then
			MeshVfx.SpawnAnimatedMesh(ctx.fx, "AuraShell", CFrame.new(aRoot.Position + Vector3.new(0, 0.4, 0)), {
				Color = cfg.c1, Color2 = cfg.c2, ScaleStart = Vector3.new(2.2, 2.2, 2.2), ScaleEnd = Vector3.new(7.4, 7.4, 7.4),
				SpinRate = Vector3.new(0, 4, 0), Duration = 0.55, StartTrans = 0.35, EndTrans = 1,
			})
			MeshVfx.EmitFlipbook(ctx.fx, aRoot.Position, "EnergyPulse4x4", {
				Color1 = cfg.c2 or Color3.new(1, 1, 1), Color2 = cfg.c1, Count = 6, SizeStart = 2.4, SizeEnd = 5.6, Life = 0.46, Brightness = 4.0,
			})
			genLight(ctx.fx, aRoot.Position, cfg.c1, 3.2, 14)
		else
			local wallCenter = aRoot.CFrame:PointToWorldSpace(Vector3.new(0, 0.8, -3.4))
			local right = aRoot.CFrame.RightVector
			for row = -1, 1 do
				local fromP = wallCenter - right * 5.8 + Vector3.new(0, row * 1.4, 0)
				local toP = wallCenter + right * 5.8 + Vector3.new(0, row * 1.4, 0)
				local b = MeshVfx.SpawnMultiBeam(ctx.fx, fromP, toP, cfg.c2 or Color3.new(1, 1, 1), cfg.c1, { Width = 0.9, TextureSpeed = 3.8 })
				task.delay(0.38, function() b.FadeOut(0.22) end)
			end
			MeshVfx.EmitFlipbook(ctx.fx, wallCenter, "EnergyPulse4x4", {
				Color1 = cfg.c2 or Color3.new(1, 1, 1), Color2 = cfg.c1, Count = 6, SizeStart = 2.8, SizeEnd = 6.2, Life = 0.46, Brightness = 4.0,
			})
			genLight(ctx.fx, wallCenter, cfg.c1, 3.2, 15)
		end
	end,
	Impact = function() end,
	Duration = 0.90,
}

-- 10. GenHazard: laminas, runas toxicas e rede no campo inimigo (RockSpike + Smoke4x4 + EnergyPulse4x4)
PROC_HANDLERS.GenHazard = {
	Charge = function(ctx)
		local cfg = ctx.cfg
		procSfx(ctx, "Charge", 0.85)
		MeshVfx.EmitFlipbook(ctx.fx, handPos(ctx.attacker), "EnergyPulse4x4", {
			Color1 = cfg.c2 or Color3.new(1, 1, 1), Color2 = cfg.c1, Count = 4, SizeStart = 0.9, SizeEnd = 2.0, Life = 0.24, Brightness = 3.8,
		})
	end,
	Release = function(ctx)
		local cfg = ctx.cfg
		local fromPos = handPos(ctx.attacker)
		local center, gy = ctxCenterOfTargets(ctx)
		local landCenter = Vector3.new(center.X, gy + 0.3, center.Z)
		local travel = math.max(0.15, (ctx.timing.Impact or 0.48) - (ctx.timing.Release or 0.28))
		procSfx(ctx, "Release", 0.95)
		for i = 1, 3 do
			local off = Vector3.new((i - 2) * 2.4, 0, ((i % 2) - 0.5) * 1.4)
			genFluidSwarm(ctx, fromPos, landCenter + off, travel, cfg.c1, cfg.c2, {
				strands = 1, radius = 0.45, turns = 0.8, arcUp = 2.8, trailW = 0.46,
				flowTex = if cfg.variant == "toxic" then TEX.Smoke else TEX.Fire, flowRate = 36, moteRate = 52,
			})
		end
	end,
	Impact = function(ctx)
		local cfg = ctx.cfg
		local center, gy = ctxCenterOfTargets(ctx)
		local floorCenter = Vector3.new(center.X, gy + 0.25, center.Z)
		procSfx(ctx, "Impact", 1.0)
		if cfg.variant == "toxic" then
			MeshVfx.EmitFlipbook(ctx.fx, floorCenter + Vector3.new(0, 0.6, 0), "Smoke4x4", {
				Color1 = cfg.c1, Color2 = cfg.c2, Count = 10, SizeStart = 2.0, SizeEnd = 5.4, Life = 0.56, Brightness = 2.4, LightEmission = 0.45,
			})
		else
			for i = 1, 4 do
				local ang = (i / 4) * math.pi * 2
				local p = floorCenter + Vector3.new(math.cos(ang) * 2.6, 0, math.sin(ang) * 2.6)
				MeshVfx.SpawnAnimatedMesh(ctx.fx, "RockSpike", CFrame.new(p) * CFrame.Angles(0, ang, 0), {
					Color = cfg.c1, Color2 = cfg.c2, ScaleStart = Vector3.new(0.8, 0.2, 0.8), ScaleEnd = Vector3.new(1.6, 3.6, 1.6), Duration = 0.48,
				})
			end
			MeshVfx.EmitFlipbook(ctx.fx, floorCenter + Vector3.new(0, 0.4, 0), "ImpactStar4x4", {
				Color1 = cfg.c2 or Color3.new(1, 1, 1), Color2 = cfg.c1, Count = 6, SizeStart = 1.8, SizeEnd = 4.4, Life = 0.40, Brightness = 4.2,
			})
		end
		genLight(ctx.fx, floorCenter + Vector3.new(0, 1.0, 0), cfg.c1, 3.0, 14)
	end,
	Duration = 0.92,
}

-- 11. GenHeal: cura radiante com WindVortex luminoso + PetalSwirl4x4 + EnergyPulse4x4 + Chime SFX
PROC_HANDLERS.GenHeal = {
	Charge = function(ctx)
		local cfg = ctx.cfg
		procSfx(ctx, "Charge", 0.9)
		MeshVfx.EmitFlipbook(ctx.fx, targetCenter(ctx.attacker), "EnergyPulse4x4", {
			Color1 = cfg.c2 or Color3.new(1, 1, 1), Color2 = cfg.c1, Count = 5, SizeStart = 1.2, SizeEnd = 3.0, Life = 0.30, Brightness = 4.0,
		})
	end,
	Release = function(ctx)
		local cfg = ctx.cfg
		procSfx(ctx, "Release", 1.05)
		for _, m in ipairs(ctxTargets(ctx)) do
			if not alive(m) then continue end
			local pos = targetCenter(m)
			local gy = groundY(m) + 0.20
			MeshVfx.SpawnAnimatedMesh(ctx.fx, "WindVortex", CFrame.new(pos.X, gy + 2.4, pos.Z), {
				Color = cfg.c1, Color2 = cfg.c2, ScaleStart = Vector3.new(1.6, 1.4, 1.6), ScaleEnd = Vector3.new(5.6, 6.2, 5.6),
				SpinRate = Vector3.new(0, 8, 0), Duration = 0.56,
			})
			MeshVfx.EmitFlipbook(ctx.fx, pos, "PetalSwirl4x4", {
				Color1 = cfg.c2 or Color3.new(1, 1, 1), Color2 = cfg.c1, Count = 10, SizeStart = 0.9, SizeEnd = 1.6, SpeedMin = 4, SpeedMax = 12, Life = 0.55, Brightness = 4.0,
			})
			genLight(ctx.fx, pos, cfg.c1, 3.0, 14)
		end
	end,
	Impact = function() end,
	Duration = 0.92,
}

-- 12. GenWind: Vento a Favor e Desobstruir (WindVortex 3D + PetalSwirl4x4 + Smoke4x4 + Wind SFX)
PROC_HANDLERS.GenWind = {
	Charge = function(ctx)
		local cfg = ctx.cfg
		procSfx(ctx, "Charge", 0.9)
		MeshVfx.EmitFlipbook(ctx.fx, rootOf(ctx.attacker).Position, "EnergyPulse4x4", {
			Color1 = cfg.c2 or Color3.new(1, 1, 1), Color2 = cfg.c1, Count = 5, SizeStart = 1.5, SizeEnd = 3.6, Life = 0.28, Brightness = 3.8,
		})
	end,
	Release = function(ctx)
		local cfg = ctx.cfg
		local aRoot = rootOf(ctx.attacker)
		procSfx(ctx, "Release", 1.1)
		local gy = groundY(ctx.attacker) + 0.4
		MeshVfx.SpawnAnimatedMesh(ctx.fx, "WindVortex", CFrame.new(aRoot.Position.X, gy + 2.8, aRoot.Position.Z), {
			Color = cfg.c1, Color2 = cfg.c2, ScaleStart = Vector3.new(2.2, 2.0, 2.2), ScaleEnd = Vector3.new(9.2, 7.6, 9.2),
			SpinRate = Vector3.new(0, 14, 0), Duration = 0.52,
		})
		MeshVfx.EmitFlipbook(ctx.fx, aRoot.Position + Vector3.new(0, 1.0, 0), "PetalSwirl4x4", {
			Color1 = cfg.c2 or Color3.new(1, 1, 1), Color2 = cfg.c1, Count = 12, SizeStart = 1.1, SizeEnd = 2.0, SpeedMin = 8, SpeedMax = 22, Life = 0.46, Brightness = 3.8,
		})
		MeshVfx.EmitFlipbook(ctx.fx, aRoot.Position + Vector3.new(0, 0.8, 0), "Smoke4x4", {
			Color1 = cfg.c2 or Color3.new(1, 1, 1), Color2 = cfg.c1, Count = 8, SizeStart = 1.8, SizeEnd = 4.6, SpeedMin = 6, SpeedMax = 16, Life = 0.46, Brightness = 2.4, LightEmission = 0.4,
		})
		genLight(ctx.fx, aRoot.Position, cfg.c1, 3.0, 15)
	end,
	Impact = function() end,
	Duration = 0.90,
}

--------------------------------------------------------------------
-- Tecnicas Exclusivas AAA do SUKUNA (Jujutsu Kaisen — Secreto)
-- Delegadas integralmente ao pacote modular ReplicatedStorage/Sukuna/*
-- (ZERO cones, ZERO esferas, ZERO cilindros de Neon!)
--------------------------------------------------------------------
PROC_HANDLERS.SukunaFortificacao = {
	Charge = function(ctx)
		SukunaVFX.PlayFortificacao(ctx.attacker, ctx.timing)
	end,
	Release = function() end,
	Impact = function() end,
	Duration = 1.10,
}

PROC_HANDLERS.SukunaDesmantelar = {
	Charge = function(ctx)
		SukunaVFX.PlayDesmantelar(ctx.attacker, ctx.target, ctx.timing)
	end,
	Release = function() end,
	Impact = function() end,
	Duration = 1.15,
}

PROC_HANDLERS.SukunaClivar = {
	Charge = function(ctx)
		SukunaVFX.PlayClivar(ctx.attacker, ctx.target, ctx.timing)
	end,
	Release = function() end,
	Impact = function() end,
	Duration = 1.25,
}

PROC_HANDLERS.SukunaSantuario = {
	Charge = function(ctx)
		SukunaVFX.PlaySantuario(ctx.attacker, ctx.target, ctxTargets(ctx), ctx.timing)
	end,
	Release = function() end,
	Impact = function() end,
	Duration = 1.45,
}

PROC_HANDLERS.SukunaFuga = {
	Charge = function(ctx)
		SukunaVFX.PlayFuga(ctx.attacker, ctx.target, ctxTargets(ctx), ctx.timing)
	end,
	Release = function() end,
	Impact = function() end,
	Duration = 4.85,
}

local function fallbackGenericStyle(moveId: string?)
	local mv = moveId and Moves.Get(moveId)
	local col = Color3.fromRGB(165, 224, 255)
	if mv then
		if mv.Type == "Espadachim" then col = Color3.fromRGB(165, 224, 255)
		elseif mv.Type == "Lutador" then col = Color3.fromRGB(255, 170, 78)
		elseif mv.Type == "Mago" then col = Color3.fromRGB(178, 112, 255)
		elseif mv.Type == "Atirador" then col = Color3.fromRGB(115, 232, 255)
		end
	end
	return { variant = "jab", c1 = col, c2 = Color3.new(1, 1, 1), pitch = 1.05 }
end

	return {
		GENERIC_STYLES = GENERIC_STYLES,
		PROC_HANDLERS = PROC_HANDLERS,
		fallbackGenericStyle = fallbackGenericStyle,
	}
end

return ProcVfxHandlers
