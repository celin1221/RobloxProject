--!strict
--[[
	ReplicatedStorage/VfxKit/MeshVfx.luau
	Biblioteca modular de alto impacto para renderizacao de:
	  - Flipbooks 4x4 (Grid4x4 OneShot) com fallback 100% garantido
	  - Meshes 3D organicos esculpidos no Blender (ReplicatedStorage/VfxMeshes) com fallback em particulas/beams
	  - Canhoes de energia multicamada (MultiBeam: nucleo incandescente + bainha em scroll + espiral giratoria)
	  - Trincas espaciais estilo Gura-Gura (Air Cracks usando LightningModule radial)
	  - Raios 3D jagged (wrapper seguro de HollowPurple/LightningModule)
	  - Crateras, pedras levitando e destrocos do piso (wrapper seguro de HollowPurple/DebrisModule)
]]

local Debris = game:GetService("Debris")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local VfxAssets = require(ReplicatedStorage:WaitForChild("VfxKit"):WaitForChild("VfxAssets"))

-- Reaproveita os modulos AAA ja validados de HollowPurple (sem duplicar logica!)
local hpFolder = ReplicatedStorage:FindFirstChild("HollowPurple")
local LightningModule: any = if hpFolder and hpFolder:FindFirstChild("LightningModule")
	then require(hpFolder:FindFirstChild("LightningModule") :: ModuleScript)
	else nil
local DebrisModule: any = if hpFolder and hpFolder:FindFirstChild("DebrisModule")
	then require(hpFolder:FindFirstChild("DebrisModule") :: ModuleScript)
	else nil
local JanitorMod: any = if hpFolder and hpFolder:FindFirstChild("Janitor")
	then require(hpFolder:FindFirstChild("Janitor") :: ModuleScript)
	else nil

local MeshVfx = {}

local function lowQuality(): boolean
	local ok, lv = pcall(function()
		return UserSettings():GetService("UserGameSettings").SavedQualityLevel.Value
	end)
	return ok and lv ~= 0 and lv <= 3
end

local function makeAnchor(parent: Instance, cf: CFrame, name: string?): Part
	local p = Instance.new("Part")
	p.Name = name or "MeshVfxAnchor"
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.Massless = true
	p.Transparency = 1
	p.Size = Vector3.new(0.2, 0.2, 0.2)
	p.CFrame = cf
	p.Parent = parent
	return p
end

--------------------------------------------------------------------
-- 1. Emissor de Flipbook 4x4 (com fallback automatico se CustomId == "")
--------------------------------------------------------------------
function MeshVfx.EmitFlipbook(parent: Instance, pos: Vector3, texKey: string, opts: {
	Color1: Color3?,
	Color2: Color3?,
	Count: number?,
	SizeStart: number?,
	SizeEnd: number?,
	SpeedMin: number?,
	SpeedMax: number?,
	Life: number?,
	Brightness: number?,
	LightEmission: number?,
	Spread: number?,
	Stretch: number?,
	Drag: number?,
	ZOffset: number?,
}?)
	if not parent or not parent.Parent then
		return
	end
	local o = opts or {}
	local tex, isFlip = VfxAssets.ResolveTexture(texKey)
	local anchor = makeAnchor(parent, CFrame.new(pos), "Flip_" .. texKey)
	local pe = Instance.new("ParticleEmitter")
	pe.Texture = tex
	if isFlip then
		pe.FlipbookLayout = Enum.ParticleFlipbookLayout.Grid4x4
		pe.FlipbookMode = Enum.ParticleFlipbookMode.OneShot
		pe.FlipbookStartRandom = false
	end
	local c1 = o.Color1 or Color3.new(1, 1, 1)
	local c2 = o.Color2 or c1
	pe.Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0, Color3.new(1, 1, 1):Lerp(c1, 0.45)),
		ColorSequenceKeypoint.new(0.35, c1),
		ColorSequenceKeypoint.new(1, c2),
	})
	local s0 = o.SizeStart or 2.4
	local s1 = o.SizeEnd or (s0 * 1.45)
	pe.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, s0 * 0.55),
		NumberSequenceKeypoint.new(0.25, s0),
		NumberSequenceKeypoint.new(1, s1),
	})
	pe.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.02),
		NumberSequenceKeypoint.new(0.65, 0.25),
		NumberSequenceKeypoint.new(1, 1),
	})
	local life = o.Life or 0.42
	pe.Lifetime = NumberRange.new(life * 0.8, life * 1.15)
	pe.Speed = NumberRange.new(o.SpeedMin or 1, o.SpeedMax or 6)
	pe.SpreadAngle = Vector2.new(o.Spread or 180, o.Spread or 180)
	pe.Rotation = NumberRange.new(0, 360)
	pe.RotSpeed = NumberRange.new(-90, 90)
	-- Mantem brilho/emissao equilibrados para preservar toda a nitidez das texturas 4x4 sem estourar em branco
	pe.LightEmission = if o.LightEmission ~= nil then math.clamp(o.LightEmission, 0, 0.72) else 0.55
	pe.Brightness = math.clamp(o.Brightness or 1.85, 0.6, 2.25)
	pe.Drag = o.Drag or 3.5
	pe.ZOffset = o.ZOffset or 0.5
	if o.Stretch and o.Stretch > 0 then
		pe.Orientation = Enum.ParticleOrientation.VelocityParallel
		pe.Squash = NumberSequence.new(o.Stretch)
	end
	pe.Rate = 0
	pe.Parent = anchor

	local cnt = o.Count or (if isFlip then 4 else 14)
	if lowQuality() then
		cnt = math.max(1, math.floor(cnt * 0.5))
	end
	pe:Emit(cnt)
	Debris:AddItem(anchor, life + 0.6)
end

--------------------------------------------------------------------
-- 2. Mesh 3D Organico Animado (Blender VfxMeshes + fallback limpo sem primitivas duras)
--------------------------------------------------------------------
function MeshVfx.SpawnAnimatedMesh(parent: Instance, meshKey: string, cf: CFrame, opts: {
	Color: Color3?,
	Color2: Color3?,
	ScaleStart: Vector3?,
	ScaleEnd: Vector3?,
	SpinRate: Vector3?, -- rad/s em X, Y, Z
	Duration: number?,
	StartTrans: number?,
	EndTrans: number?,
	Style: Enum.EasingStyle?,
	Material: Enum.Material?,
}?)
	if not parent or not parent.Parent then
		return nil
	end
	local o = opts or {}
	local dur = o.Duration or 0.34
	local col = o.Color or Color3.fromRGB(165, 224, 255)
	local col2 = o.Color2 or Color3.new(1, 1, 1)
	local s0 = o.ScaleStart or Vector3.new(1.2, 1.2, 1.2)
	local s1 = o.ScaleEnd or Vector3.new(6.5, 6.5, 6.5)

	local template = VfxAssets.GetMeshTemplate(meshKey)
	if template then
		local mesh = template:Clone()
		mesh.Name = "Mesh_" .. meshKey
		mesh.Anchored = true
		mesh.CanCollide = false
		mesh.CanQuery = false
		mesh.CanTouch = false
		mesh.CastShadow = false
		mesh.Massless = true
		mesh.Material = o.Material or (if meshKey == "RockSpike" or meshKey == "RockChunk" then Enum.Material.SmoothPlastic else Enum.Material.Neon)
		mesh.Color = col
		local minTrans = if (meshKey == "ShockDome" or meshKey == "AuraShell") and mesh.Material == Enum.Material.Neon then 0.38 else 0.08
		mesh.Transparency = math.max(o.StartTrans or minTrans, minTrans)
		mesh.Size = s0
		mesh.CFrame = cf
		mesh.Parent = parent

		TweenService:Create(mesh, TweenInfo.new(dur, o.Style or Enum.EasingStyle.Quart, Enum.EasingDirection.Out), {
			Size = s1,
			Transparency = o.EndTrans or 1,
		}):Play()

		if o.SpinRate then
			local sr = o.SpinRate
			local t0 = os.clock()
			local conn: RBXScriptConnection? = nil
			conn = RunService.RenderStepped:Connect(function()
				local el = os.clock() - t0
				if el >= dur or not mesh.Parent then
					if conn then
						conn:Disconnect()
					end
					return
				end
				mesh.CFrame = cf * CFrame.Angles(sr.X * el, sr.Y * el, sr.Z * el)
			end)
		end
		Debris:AddItem(mesh, dur + 0.08)
		return mesh
	end

	-- Fallback visual organico (ZERO cones/cubos/cilindros!): arco de trilha/particulas de alto brilho
	local radius = math.max(s1.X, s1.Z) * 0.5
	if meshKey == "SlashCrescent" then
		-- Arco curvo de 2 fitas Trail + particulas em meia-lua
		local holder = makeAnchor(parent, cf, "CrescentFallback")
		local a0 = Instance.new("Attachment")
		a0.Position = Vector3.new(0, 0, -radius * 0.35)
		a0.Parent = holder
		local a1 = Instance.new("Attachment")
		a1.Position = Vector3.new(0, 0, radius * 0.35)
		a1.Parent = holder
		local tr = Instance.new("Trail")
		tr.Attachment0 = a0
		tr.Attachment1 = a1
		tr.Texture = VfxAssets.ResolveTexture("BeamEnergy")
		tr.Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0, col2),
			ColorSequenceKeypoint.new(0.45, col),
			ColorSequenceKeypoint.new(1, col),
		})
		tr.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.02),
			NumberSequenceKeypoint.new(0.65, 0.30),
			NumberSequenceKeypoint.new(1, 1),
		})
		tr.WidthScale = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.25),
			NumberSequenceKeypoint.new(0.4, 1.0),
			NumberSequenceKeypoint.new(1, 0),
		})
		tr.Lifetime = math.min(0.22, dur * 0.75)
		tr.LightEmission = 1
		tr.Brightness = 3.8
		tr.FaceCamera = false
		tr.Parent = holder

		local sweepDur = math.min(0.18, dur * 0.65)
		local t0 = os.clock()
		local conn: RBXScriptConnection? = nil
		conn = RunService.RenderStepped:Connect(function()
			local u = math.clamp((os.clock() - t0) / math.max(0.05, sweepDur), 0, 1)
			if not holder.Parent then
				if conn then
					conn:Disconnect()
				end
				return
			end
			local ang = math.rad(-80 + u * 165)
			local arcPos = cf * CFrame.Angles(0, ang, 0) * CFrame.new(0, 0, -radius * 0.72)
			holder.CFrame = arcPos
			if u >= 1 then
				tr.Enabled = false
				if conn then
					conn:Disconnect()
				end
			end
		end)
		Debris:AddItem(holder, dur + 0.3)
		return holder
	end

	-- Para ShockDome / ImpactRing / WindVortex / AuraShell: anel fluido de particulas orientadas + brilho
	local texKey = if meshKey == "WindVortex"
		then "PetalSwirl4x4"
		elseif meshKey == "ShockDome" or meshKey == "ImpactRing" then "EnergyPulse4x4"
		else "Explosion4x4"
	MeshVfx.EmitFlipbook(parent, cf.Position, texKey, {
		Color1 = col,
		Color2 = col2,
		Count = if lowQuality() then 6 else 14,
		SizeStart = math.clamp(radius * 0.45, 1.2, 4.5),
		SizeEnd = math.clamp(radius * 0.95, 2.2, 8.5),
		SpeedMin = radius * 1.4,
		SpeedMax = radius * 3.0,
		Life = dur,
		Brightness = 4.0,
		Spread = if meshKey == "ImpactRing" then 180 else 140,
		Stretch = if meshKey == "ShockDome" then 0.5 else 0,
	})
	return nil
end

--------------------------------------------------------------------
-- 3. Multi-Layer Energy Beam (Nucleo Branco + Bainha Scroll + Espiral)
--------------------------------------------------------------------
export type MultiBeamHandle = {
	SetEndpoints: (p0: Vector3, p1: Vector3) -> (),
	FadeOut: (dur: number?) -> (),
}

function MeshVfx.SpawnMultiBeam(parent: Instance, p0: Vector3, p1: Vector3, cCore: Color3, cOuter: Color3, opts: {
	Width: number?,
	TextureSpeed: number?,
	MuzzleRings: boolean?,
}?): MultiBeamHandle
	local o = opts or {}
	local w = o.Width or 2.4
	local texSpd = o.TextureSpeed or 4.5
	local beamTex = VfxAssets.ResolveTexture("BeamEnergy")

	local aStart = makeAnchor(parent, CFrame.new(p0), "MultiBeamStart")
	local aEnd = makeAnchor(parent, CFrame.new(p1), "MultiBeamEnd")
	local att0 = Instance.new("Attachment")
	att0.Parent = aStart
	local att1 = Instance.new("Attachment")
	att1.Parent = aEnd

	local function makeLayer(name: string, width: number, col1: Color3, col2: Color3, trans: number, speed: number, curve: number, zOff: number): Beam
		local b = Instance.new("Beam")
		b.Name = name
		b.Attachment0 = att0
		b.Attachment1 = att1
		b.Texture = beamTex
		b.TextureMode = Enum.TextureMode.Wrap
		b.TextureLength = 6.5
		b.TextureSpeed = speed
		b.Width0 = width * 0.85
		b.Width1 = width * 1.20
		b.Color = ColorSequence.new(col1, col2)
		b.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, trans),
			NumberSequenceKeypoint.new(0.85, trans + 0.12),
			NumberSequenceKeypoint.new(1, 1),
		})
		b.LightEmission = 1
		b.LightInfluence = 0
		b.Brightness = 4.2
		b.FaceCamera = true
		b.CurveSize0 = curve
		b.CurveSize1 = -curve
		b.Segments = 14
		b.ZOffset = zOff
		b.Parent = aStart
		return b
	end

	local coreBeam = makeLayer("Core", w * 0.48, Color3.new(1, 1, 1), cCore, 0.02, texSpd * 1.35, 0, 2)
	local outerBeam = makeLayer("Outer", w * 1.15, cCore, cOuter, 0.16, texSpd, 0, 1)
	local spiralBeamA = makeLayer("SpiralA", w * 0.55, cOuter, cCore, 0.25, texSpd * 1.75, w * 0.85, 0)
	local spiralBeamB = makeLayer("SpiralB", w * 0.55, cCore, cOuter, 0.28, -texSpd * 1.5, -w * 0.85, 0)

	local alive = true
	local spiralConn: RBXScriptConnection? = nil
	local t0 = os.clock()
	spiralConn = RunService.RenderStepped:Connect(function()
		if not alive or not aStart.Parent then
			if spiralConn then
				spiralConn:Disconnect()
			end
			return
		end
		local ang = (os.clock() - t0) * 16
		local s = math.sin(ang) * w * 0.72
		spiralBeamA.CurveSize0 = s
		spiralBeamA.CurveSize1 = -s
		spiralBeamB.CurveSize0 = -s
		spiralBeamB.CurveSize1 = s
	end)

	local function updateEnds(np0: Vector3, np1: Vector3)
		if not alive or not aStart.Parent or not aEnd.Parent then
			return
		end
		local dir = np1 - np0
		if dir.Magnitude > 0.05 then
			local look = CFrame.lookAt(np0, np1)
			aStart.CFrame = look
			aEnd.CFrame = CFrame.lookAt(np1, np1 + look.LookVector)
		else
			aStart.CFrame = CFrame.new(np0)
			aEnd.CFrame = CFrame.new(np1)
		end
	end
	updateEnds(p0, p1)

	local function fadeOut(dur: number?)
		if not alive then
			return
		end
		alive = false
		if spiralConn then
			spiralConn:Disconnect()
			spiralConn = nil
		end
		local fd = dur or 0.24
		for _, b in ipairs({ coreBeam, outerBeam, spiralBeamA, spiralBeamB }) do
			if b.Parent then
				TweenService:Create(b, TweenInfo.new(fd, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
					Width0 = 0,
					Width1 = 0,
				}):Play()
			end
		end
		Debris:AddItem(aStart, fd + 0.08)
		Debris:AddItem(aEnd, fd + 0.08)
	end

	return {
		SetEndpoints = updateEnds,
		FadeOut = fadeOut,
	}
end

--------------------------------------------------------------------
-- 4. Raios 3D Jagged & Trincas Espaciais (Gura-Gura Air Cracks)
--------------------------------------------------------------------
function MeshVfx.SpawnLightning(parent: Instance, p0: Vector3, p1: Vector3, cCore: Color3, cOuter: Color3, opts: {
	Count: number?,
	Thickness: number?,
	Duration: number?,
	BranchChance: number?,
	BranchScale: number?,
	Subdivisions: number?,
	Jitter: number?,
	OuterTransparency: number?,
}?)
	if not parent or not parent.Parent then
		return
	end
	local o = opts or {}
	local cnt = o.Count or 2
	if lowQuality() then
		cnt = 1
	end
	if LightningModule and LightningModule.DrawBolt then
		for i = 1, cnt do
			local spread = if i == 1 then Vector3.zero else Vector3.new((math.random() - 0.5) * 1.4, (math.random() - 0.5) * 1.4, (math.random() - 0.5) * 1.4)
			LightningModule.DrawBolt(parent, p0, p1 + spread, {
				InnerColor = cCore,
				OuterColor = cOuter,
				Thickness = o.Thickness or 0.16,
				Subdivisions = o.Subdivisions or (if lowQuality() then 2 else 3),
				Jitter = o.Jitter,
				BranchChance = o.BranchChance or 0.35,
				BranchScale = o.BranchScale,
				OuterTransparency = o.OuterTransparency,
				Duration = o.Duration or 0.20,
			})
		end
	else
		MeshVfx.EmitFlipbook(parent, (p0 + p1) * 0.5, "Electric4x4", {
			Color1 = cCore,
			Color2 = cOuter,
			Count = 12,
			SizeStart = 1.6,
			SizeEnd = 2.8,
			Life = o.Duration or 0.25,
		})
	end
end

-- Trincas de ar (Gura-Gura / Barba Branca): vidro espacial estilhacado ultra nitido (linhas brancas + borda azul-escuro contrastada + teia poligonal, ZERO bola de brilho por cima!)
function MeshVfx.SpawnAirCrack(parent: Instance, center: Vector3, lookDir: Vector3, radius: number?, duration: number?, cCore: Color3?, cEdge: Color3?)
	if not parent or not parent.Parent then
		return
	end
	local rad = radius or 6.5
	local dur = duration or 0.65
	local core = cCore or Color3.fromRGB(242, 250, 255)
	-- Borda azul-marinho/safira escura garante alto contraste para todas as rachaduras ficarem 100% visiveis mesmo sob Bloom!
	local darkEdge = if cEdge
		then Color3.new(cEdge.R * 0.24, cEdge.G * 0.34, cEdge.B * 0.56)
		else Color3.fromRGB(14, 42, 96)

	local fwd = if lookDir.Magnitude > 0.05 then lookDir.Unit else Vector3.zAxis
	local ref = if math.abs(fwd.Y) < 0.92 then Vector3.yAxis else Vector3.xAxis
	local right = fwd:Cross(ref).Unit
	local up = right:Cross(fwd).Unit

	-- 1) Raios principais de fratura radial (vidro rachado) + pontos para a teia poligonal concentrica
	local rays = if lowQuality() then 6 else 10
	local ringInner: { Vector3 } = {}
	local ringOuter: { Vector3 } = {}
	for i = 1, rays do
		local baseAng = ((i - 1) / rays) * math.pi * 2 + (math.random() - 0.5) * 0.24
		local rLen = rad * (0.76 + math.random() * 0.34)
		local dir2D = right * math.cos(baseAng) + up * math.sin(baseAng)
		local zOff = fwd * ((math.random() - 0.5) * 0.35)
		local p1 = center + dir2D * rLen + zOff
		ringInner[i] = center + dir2D * (rLen * 0.38) + zOff * 0.5
		ringOuter[i] = center + dir2D * (rLen * 0.72) + zOff * 0.8
		if LightningModule and LightningModule.DrawBolt then
			LightningModule.DrawBolt(parent, center, p1, {
				InnerColor = core,
				OuterColor = darkEdge,
				Thickness = 0.16,
				Subdivisions = 3,
				Jitter = rad * 0.09,
				BranchChance = 0.52,
				BranchScale = 0.36,
				Duration = dur,
				OuterTransparency = 0.14,
			})
		end
	end

	-- 2) Fraturas transversais (teia poligonal de vidro estilhacado conectando os raios!)
	if LightningModule and LightningModule.DrawBolt and not lowQuality() then
		for i = 1, rays do
			local nxt = (i % rays) + 1
			if i % 2 == 1 then
				LightningModule.DrawBolt(parent, ringInner[i], ringInner[nxt], {
					InnerColor = core,
					OuterColor = darkEdge,
					Thickness = 0.10,
					Subdivisions = 2,
					Jitter = rad * 0.04,
					BranchChance = 0,
					Duration = dur * 0.92,
					OuterTransparency = 0.18,
				})
			end
			if (i + 1) % 2 == 1 then
				LightningModule.DrawBolt(parent, ringOuter[i], ringOuter[nxt], {
					InnerColor = core,
					OuterColor = darkEdge,
					Thickness = 0.11,
					Subdivisions = 2,
					Jitter = rad * 0.05,
					BranchChance = 0,
					Duration = dur * 0.88,
					OuterTransparency = 0.20,
				})
			end
		end
	end

	-- 3) Apenas um brilho refratario sutil no foco central + anel fino (SEM ShockDome opaco tampando as rachaduras!)
	MeshVfx.EmitFlipbook(parent, center, "ImpactStar4x4", {
		Color1 = core,
		Color2 = cEdge or Color3.fromRGB(90, 195, 255),
		Count = 2,
		SizeStart = rad * 0.14,
		SizeEnd = rad * 0.28,
		SpeedMin = 1,
		SpeedMax = 4,
		Life = dur * 0.45,
		Brightness = 1.5,
		LightEmission = 0.45,
	})
	MeshVfx.SpawnAnimatedMesh(parent, "ImpactRing", CFrame.lookAt(center, center + fwd) * CFrame.Angles(math.pi / 2, 0, 0), {
		Color = cEdge or Color3.fromRGB(85, 192, 255),
		Color2 = core,
		ScaleStart = Vector3.new(1.2, 0.35, 1.2),
		ScaleEnd = Vector3.new(rad * 1.45, 0.6, rad * 1.45),
		Duration = dur * 0.65,
		StartTrans = 0.62,
		EndTrans = 1,
	})
end

--------------------------------------------------------------------
-- 5. Destrocos e Crateras com Cor/Material Reais do Piso da Arena
--------------------------------------------------------------------
-- Cria uma rocha estilizada cel/anime (Mesh Blender facetada 'vfx_rock_chunk_v1' / 'vfx_rock_spike_v1', SmoothPlastic limpo — zero blocos!)
local function createStylizedRock(name: string, size: Vector3, baseCol: Color3, accentCol: Color3?, useSpike: boolean?): BasePart
	local tmpl = if useSpike then VfxAssets.GetMeshTemplate("RockSpike") else VfxAssets.GetMeshTemplate("RockChunk")
	if not tmpl then
		tmpl = VfxAssets.GetMeshTemplate("RockSpike")
	end
	local rock: BasePart
	if tmpl then
		rock = tmpl:Clone()
		rock.Name = name
	else
		local w = Instance.new("WedgePart")
		w.Name = name
		rock = w
	end
	rock.Anchored = true
	rock.CanCollide = false
	rock.CanQuery = false
	rock.CanTouch = false
	rock.CastShadow = false
	rock.Massless = true
	rock.Material = Enum.Material.SmoothPlastic
	local animeStone = baseCol:Lerp(Color3.fromRGB(44, 48, 68), 0.42)
	if accentCol then
		animeStone = animeStone:Lerp(accentCol, 0.22)
	end
	local shade = 0.84 + math.random() * 0.30
	rock.Color = Color3.new(
		math.clamp(animeStone.R * shade, 0, 1),
		math.clamp(animeStone.G * shade, 0, 1),
		math.clamp(animeStone.B * shade, 0, 1)
	)
	rock.Transparency = 0
	rock.Size = size
	return rock
end

function MeshVfx.SpawnGroundImpact(parent: Instance, center: Vector3, opts: {
	Radius: number?,
	RockCount: number?,
	Duration: number?,
	DustColor: Color3?,
	AccentColor: Color3?,
}?)
	if not parent or not parent.Parent then
		return
	end
	local o = opts or {}
	local rad = o.Radius or 7.5
	local rocks = o.RockCount or (if lowQuality() then 6 else 14)
	local dur = o.Duration or 1.4

	if DebrisModule and DebrisModule.SampleGround then
		local sample = DebrisModule.SampleGround(center, 24)
		local floorY = sample.Position.Y
		local baseCol = sample.Color

		-- Rochas facetadas estilizadas saltando em parabola real + lascas cristalinas de cratera
		for i = 1, rocks do
			local ang = ((i - 1) / rocks) * math.pi * 2 + (math.random() - 0.5) * 0.35
			local ringR = rad * (0.35 + math.random() * 0.55)
			local isSpike = (i % 4 == 0)
			local sz = if isSpike
				then Vector3.new(0.55 + math.random() * 0.65, 1.15 + math.random() * 1.15, 0.55 + math.random() * 0.65)
				else Vector3.new(0.70 + math.random() * 1.15, 0.50 + math.random() * 0.85, 0.65 + math.random() * 1.05)
			local chunk = createStylizedRock("StylizedRockChunk", sz, baseCol, o.AccentColor, isSpike)
			local startPos = Vector3.new(center.X + math.cos(ang) * ringR * 0.45, floorY + 0.2, center.Z + math.sin(ang) * ringR * 0.45)
			local landPos = Vector3.new(center.X + math.cos(ang) * ringR, floorY + sz.Y * 0.28, center.Z + math.sin(ang) * ringR)
			local startRot = CFrame.Angles(math.random() * 6, math.random() * 6, math.random() * 6)
			chunk.CFrame = CFrame.new(startPos) * startRot
			chunk.Parent = parent

			local arcH = 1.6 + math.random() * (rad * 0.55)
			local flyDur = 0.28 + math.random() * 0.20
			local t0 = os.clock()
			local conn: RBXScriptConnection? = nil
			conn = RunService.RenderStepped:Connect(function()
				if not chunk.Parent then
					if conn then
						conn:Disconnect()
					end
					return
				end
				local u = math.clamp((os.clock() - t0) / flyDur, 0, 1)
				local p = startPos:Lerp(landPos, u) + Vector3.new(0, 4 * arcH * u * (1 - u), 0)
				chunk.CFrame = CFrame.new(p) * startRot * CFrame.Angles(u * 4.2, u * 3.1, 0)
				if u >= 1 then
					if conn then
						conn:Disconnect()
					end
					task.delay(math.max(0.25, dur - flyDur - 0.35), function()
						if chunk.Parent then
							TweenService:Create(chunk, TweenInfo.new(0.35, Enum.EasingStyle.Quad, Enum.EasingDirection.In), {
								Transparency = 1,
								Position = landPos - Vector3.new(0, sz.Y * 0.6, 0),
							}):Play()
						end
					end)
				end
			end)
			Debris:AddItem(chunk, dur + 0.15)
		end

		-- Poeira estilizada de impacto
		MeshVfx.EmitFlipbook(parent, Vector3.new(center.X, floorY + 0.6, center.Z), "Smoke4x4", {
			Color1 = o.DustColor or baseCol:Lerp(Color3.new(1, 1, 1), 0.25),
			Color2 = baseCol,
			Count = if lowQuality() then 6 else 14,
			SizeStart = 1.4,
			SizeEnd = rad * 0.55,
			SpeedMin = 4,
			SpeedMax = 14,
			Life = 0.55,
			Brightness = 1.6,
			LightEmission = 0.25,
		})
	end
end

function MeshVfx.SpawnLevitatingRocks(parent: Instance, center: Vector3, radius: number, count: number, duration: number, opts: {
	Color: Color3?,
	AccentColor: Color3?,
}?)
	if lowQuality() or not parent or not parent.Parent or not DebrisModule or not DebrisModule.SampleGround then
		return
	end
	local o = opts or {}
	local sample = DebrisModule.SampleGround(center, 24)
	local floorY = sample.Position.Y
	local baseCol = o.Color or sample.Color

	for i = 1, count do
		local ang = ((i - 1) / count) * math.pi * 2 + (math.random() - 0.5) * 0.4
		local r = radius * (0.55 + math.random() * 0.55)
		local sz = 0.48 + math.random() * 0.68
		local isSpike = (i % 4 == 0)
		local dim = if isSpike
			then Vector3.new(sz * 0.65, sz * 1.45, sz * 0.65)
			else Vector3.new(sz * 1.15, sz * 0.78, sz * 0.95)
		local rock = createStylizedRock("StylizedLevitateRock", dim, baseCol, o.AccentColor, isSpike)
		local basePos = Vector3.new(center.X + math.cos(ang) * r, floorY + 0.25, center.Z + math.sin(ang) * r)
		local peakH = 1.8 + math.random() * 3.6
		local spinSpd = 1.8 + math.random() * 3.2
		local initRot = CFrame.Angles(math.random() * 6, math.random() * 6, math.random() * 6)
		rock.CFrame = CFrame.new(basePos) * initRot
		rock.Parent = parent

		local t0 = os.clock()
		local conn: RBXScriptConnection? = nil
		conn = RunService.RenderStepped:Connect(function()
			if not rock.Parent then
				if conn then
					conn:Disconnect()
				end
				return
			end
			local el = os.clock() - t0
			local u = math.clamp(el / math.max(0.2, duration), 0, 1)
			local lift = math.sin(u * math.pi * 0.75) * peakH
			local curAng = ang + el * 0.85
			local curPos = Vector3.new(center.X + math.cos(curAng) * r, floorY + 0.25 + lift, center.Z + math.sin(curAng) * r)
			rock.CFrame = CFrame.new(curPos) * initRot * CFrame.Angles(el * spinSpd, el * spinSpd * 0.7, 0)
			if u > 0.78 then
				rock.Transparency = (u - 0.78) / 0.22
			end
			if u >= 1 then
				if conn then
					conn:Disconnect()
				end
				rock:Destroy()
			end
		end)
		Debris:AddItem(rock, duration + 0.1)
	end
end

-- Helper para liberar qualquer Janitor se usado em sequencias especiais
function MeshVfx.NewJanitor(): any
	return if JanitorMod then JanitorMod.new() else nil
end

return MeshVfx
