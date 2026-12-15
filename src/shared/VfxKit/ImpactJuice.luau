--!strict
--[[
	ReplicatedStorage/VfxKit/ImpactJuice.luau
	Motor global de "Juice" de combate para 1x1, 2x2 e Raid 4x1:
	  - PlayHitReaction: Highlight branco/colorido (Hitflash), recuo elastico no alvo (Knockback/Stagger) e hitstop
	  - PlayMeleeDash: Corrida/Flash-step real ate a frente do alvo com Afterimages (vultos) e retorno exato ao altar
	  - PlayImpactFrame: Impact Frames estilo anime ("Crit" | "Special" | "Signature") com limpeza 100% segura
	  - PlayArenaDarken: Escurecimento dramatico momentaneo da arena durante Charge de Especiais/Assinaturas
	  - Cleanup: Restaura todas as CFrames originais, limpa Highlights, Afterimages e Lighting sem vazamentos
]]

local Debris = game:GetService("Debris")
local Lighting = game:GetService("Lighting")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local CombatAnimator = require(ReplicatedStorage:WaitForChild("CombatAnimator"))
local VfxAssets = require(ReplicatedStorage:WaitForChild("VfxKit"):WaitForChild("VfxAssets"))

local ImpactJuice = {}

local CC_NAME = "VfxKit_ImpactCC"
local BLOOM_NAME = "VfxKit_ImpactBloom"
local BLUR_NAME = "VfxKit_ImpactBlur"
local DARK_CC_NAME = "VfxKit_ArenaDarkenCC"

local impactToken = 0
local darkenToken = 0

-- Guarda a CFrame base original de cada lutador em campo para que Dash/Knockback NUNCA tirem o modelo do altar
local savedBaseCF: { [Model]: CFrame } = {}
local activeDashes: { [Model]: { Token: number, Conn: RBXScriptConnection? } } = {}
local activeRecoils: { [Model]: { Token: number, Conn: RBXScriptConnection? } } = {}
local afterimageModels: { [Model]: boolean } = {}
local nextMoveToken = 0

local function lowQuality(): boolean
	local ok, lv = pcall(function()
		return UserSettings():GetService("UserGameSettings").SavedQualityLevel.Value
	end)
	return ok and lv ~= 0 and lv <= 3
end

local function isAlive(m: Model?): boolean
	return m ~= nil and m.Parent ~= nil and m:FindFirstChild("HumanoidRootPart") ~= nil
end

local function getOrSaveBaseCF(model: Model): CFrame
	local existing = savedBaseCF[model]
	if existing then
		return existing
	end
	local cf = model:GetPivot()
	savedBaseCF[model] = cf
	model.AncestryChanged:Connect(function(_, parent)
		if not parent then
			savedBaseCF[model] = nil
			local d = activeDashes[model]
			if d and d.Conn then
				d.Conn:Disconnect()
			end
			activeDashes[model] = nil
			local r = activeRecoils[model]
			if r and r.Conn then
				r.Conn:Disconnect()
			end
			activeRecoils[model] = nil
		end
	end)
	return cf
end

-- Atualiza a CFrame base se o modelo estiver em repouso (sem dash/recoil rodando)
local function syncRestBaseCF(model: Model): CFrame
	if not activeDashes[model] and not activeRecoils[model] then
		savedBaseCF[model] = model:GetPivot()
	end
	return getOrSaveBaseCF(model)
end

local function modelHalfRadius(model: Model): number
	local ok, _, sz = pcall(function()
		return model:GetBoundingBox()
	end)
	if ok and sz then
		return math.clamp(math.max(sz.X, sz.Z) * 0.5, 1.4, 14.0)
	end
	return 1.8
end

local function getVfxFolder(): Folder
	local f = workspace:FindFirstChild("BattleVfx")
	if f and f:IsA("Folder") then
		return f
	end
	local nf = Instance.new("Folder")
	nf.Name = "BattleVfx"
	nf.Parent = workspace
	return nf
end

local function getOrCreateImpactStack(): (ColorCorrectionEffect, BloomEffect, BlurEffect)
	local cc = Lighting:FindFirstChild(CC_NAME) :: ColorCorrectionEffect?
	if not cc or not cc:IsA("ColorCorrectionEffect") then
		local n = Instance.new("ColorCorrectionEffect")
		n.Name = CC_NAME
		n.Brightness = 0
		n.Contrast = 0
		n.Saturation = 0
		n.TintColor = Color3.new(1, 1, 1)
		n.Enabled = true
		n.Parent = Lighting
		cc = n
	end
	local bloom = Lighting:FindFirstChild(BLOOM_NAME) :: BloomEffect?
	if not bloom or not bloom:IsA("BloomEffect") then
		local n = Instance.new("BloomEffect")
		n.Name = BLOOM_NAME
		n.Intensity = 0
		n.Size = 22
		n.Threshold = 0.85
		n.Enabled = true
		n.Parent = Lighting
		bloom = n
	end
	local blur = Lighting:FindFirstChild(BLUR_NAME) :: BlurEffect?
	if not blur or not blur:IsA("BlurEffect") then
		local n = Instance.new("BlurEffect")
		n.Name = BLUR_NAME
		n.Size = 0
		n.Enabled = true
		n.Parent = Lighting
		blur = n
	end
	return cc :: ColorCorrectionEffect, bloom :: BloomEffect, blur :: BlurEffect
end

--------------------------------------------------------------------
-- 1. Impact Frames & Escurecimento Dramatico de Arena
--------------------------------------------------------------------
function ImpactJuice.PlayImpactFrame(tier: "Crit" | "Special" | "Signature", tintColor: Color3?)
	local low = lowQuality()
	impactToken += 1
	local myTok = impactToken
	local cc, bloom, blur = getOrCreateImpactStack()
	local tint = tintColor or Color3.fromRGB(255, 224, 120)

	if tier == "Crit" then
		cc.Brightness = 0.14
		cc.Contrast = 0.55
		cc.Saturation = if low then 0 else -0.25
		cc.TintColor = Color3.new(1, 1, 1):Lerp(tint, 0.35)
		bloom.Intensity = if low then 0.35 else 1.15
		blur.Size = if low then 0 else 2.5

		task.delay(0.045, function()
			if impactToken ~= myTok or not cc.Parent then
				return
			end
			TweenService:Create(cc, TweenInfo.new(0.20, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
				Brightness = 0,
				Contrast = 0,
				Saturation = 0,
				TintColor = Color3.new(1, 1, 1),
			}):Play()
			TweenService:Create(bloom, TweenInfo.new(0.22, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { Intensity = 0 }):Play()
			TweenService:Create(blur, TweenInfo.new(0.14, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { Size = 0 }):Play()
		end)
		return
	end

	if tier == "Special" then
		-- 1 frame manga P&B alto contraste (0.048s) -> flash colorido (0.06s) -> retorno suave
		cc.Saturation = if low then -0.4 else -1.0
		cc.Contrast = if low then 0.8 else 2.25
		cc.Brightness = 0.18
		cc.TintColor = Color3.new(1, 1, 1)
		bloom.Intensity = if low then 0.5 else 2.1
		blur.Size = if low then 0 else 5.0

		task.delay(0.048, function()
			if impactToken ~= myTok or not cc.Parent then
				return
			end
			cc.Saturation = 0.18
			cc.Contrast = 0.50
			cc.Brightness = 0.12
			cc.TintColor = Color3.new(1, 1, 1):Lerp(tint, 0.48)
			blur.Size = if low then 0 else 2.0

			task.delay(0.06, function()
				if impactToken ~= myTok or not cc.Parent then
					return
				end
				TweenService:Create(cc, TweenInfo.new(0.28, Enum.EasingStyle.Quart, Enum.EasingDirection.Out), {
					Brightness = 0,
					Contrast = 0,
					Saturation = 0,
					TintColor = Color3.new(1, 1, 1),
				}):Play()
				TweenService:Create(bloom, TweenInfo.new(0.32, Enum.EasingStyle.Quart, Enum.EasingDirection.Out), { Intensity = 0 }):Play()
				TweenService:Create(blur, TweenInfo.new(0.18, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { Size = 0 }):Play()
			end)
		end)
		return
	end

	-- "Signature": 2 beats (invertido 0.024s + P&B alto contraste 0.046s) -> flash colorido -> fade cinematografico
	cc.Saturation = if low then -0.5 else -1.0
	cc.Contrast = if low then 1.0 else -2.1
	cc.Brightness = 0.22
	cc.TintColor = Color3.new(1, 1, 1)
	bloom.Intensity = if low then 0.6 else 3.0
	blur.Size = if low then 0 else 7.5

	task.delay(0.024, function()
		if impactToken ~= myTok or not cc.Parent then
			return
		end
		cc.Contrast = if low then 1.1 else 2.65
		cc.Brightness = 0.24
	end)

	task.delay(0.070, function()
		if impactToken ~= myTok or not cc.Parent then
			return
		end
		cc.Saturation = 0.22
		cc.Contrast = 0.60
		cc.Brightness = 0.14
		cc.TintColor = Color3.new(1, 1, 1):Lerp(tint, 0.55)
		blur.Size = if low then 0 else 3.0

		task.delay(0.075, function()
			if impactToken ~= myTok or not cc.Parent then
				return
			end
			TweenService:Create(cc, TweenInfo.new(0.36, Enum.EasingStyle.Quart, Enum.EasingDirection.Out), {
				Brightness = 0,
				Contrast = 0,
				Saturation = 0,
				TintColor = Color3.new(1, 1, 1),
			}):Play()
			TweenService:Create(bloom, TweenInfo.new(0.42, Enum.EasingStyle.Quart, Enum.EasingDirection.Out), { Intensity = 0 }):Play()
			TweenService:Create(blur, TweenInfo.new(0.22, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { Size = 0 }):Play()
		end)
	end)
end

function ImpactJuice.PlayArenaDarken(duration: number, tintColor: Color3?, strength: number?)
	if lowQuality() then
		return
	end
	darkenToken += 1
	local myTok = darkenToken
	local cc = Lighting:FindFirstChild(DARK_CC_NAME) :: ColorCorrectionEffect?
	if not cc or not cc:IsA("ColorCorrectionEffect") then
		local n = Instance.new("ColorCorrectionEffect")
		n.Name = DARK_CC_NAME
		n.Brightness = 0
		n.Contrast = 0
		n.Saturation = 0
		n.TintColor = Color3.new(1, 1, 1)
		n.Enabled = true
		n.Parent = Lighting
		cc = n
	end
	local darkCC = cc :: ColorCorrectionEffect
	local s = math.clamp(strength or 0.55, 0.15, 0.90)
	local tint = Color3.new(1, 1, 1):Lerp(tintColor or Color3.fromRGB(160, 175, 255), s * 0.42)

	TweenService:Create(darkCC, TweenInfo.new(0.18, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		Brightness = -0.18 * s,
		Contrast = 0.22 * s,
		Saturation = -0.12 * s,
		TintColor = tint,
	}):Play()

	local hold = math.max(0.25, duration - 0.30)
	task.delay(hold, function()
		if darkenToken ~= myTok or not darkCC.Parent then
			return
		end
		TweenService:Create(darkCC, TweenInfo.new(0.32, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
			Brightness = 0,
			Contrast = 0,
			Saturation = 0,
			TintColor = Color3.new(1, 1, 1),
		}):Play()
	end)
end

--------------------------------------------------------------------
-- 2. Hitflash + Knockback/Stagger no Alvo
--------------------------------------------------------------------
function ImpactJuice.PlayHitReaction(target: Model?, attackerOrPos: (Model | Vector3)?, opts: {
	Crit: boolean?,
	Heavy: boolean?,
	Color: Color3?,
	Hitstop: number?,
}?)
	if not isAlive(target) then
		return
	end
	local tModel = target :: Model
	local o = opts or {}
	local isCrit = o.Crit == true
	local isHeavy = o.Heavy == true or isCrit
	local flashColor = o.Color or (if isCrit then Color3.fromRGB(255, 232, 130) else Color3.new(1, 1, 1))

	-- A) Hitflash via Highlight (brilho instantaneo de anime ao receber dano)
	local oldHl = tModel:FindFirstChild("_VfxHitFlash")
	if oldHl then
		oldHl:Destroy()
	end
	local hl = Instance.new("Highlight")
	hl.Name = "_VfxHitFlash"
	hl.DepthMode = Enum.HighlightDepthMode.Occluded
	hl.FillColor = flashColor
	hl.OutlineColor = Color3.new(1, 1, 1)
	hl.FillTransparency = if isCrit then 0.08 else 0.16
	hl.OutlineTransparency = 0.05
	hl.Adornee = tModel
	hl.Parent = tModel

	local flashDur = if isCrit then 0.16 else 0.11
	local tw = TweenService:Create(hl, TweenInfo.new(flashDur, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		FillTransparency = 1,
		OutlineTransparency = 1,
	})
	tw.Completed:Once(function()
		if hl.Parent then
			hl:Destroy()
		end
	end)
	tw:Play()

	-- B) Hitstop curto no alvo
	CombatAnimator.Hitstop(tModel, o.Hitstop or (if isCrit then 0.065 else 0.040))

	-- C) Micro-explosao de faiscas direcionais no centro do alvo
	local hrp = tModel:FindFirstChild("HumanoidRootPart") :: BasePart?
	if hrp and not lowQuality() then
		local anchor = Instance.new("Part")
		anchor.Name = "HitReactionSparks"
		anchor.Anchored = true
		anchor.CanCollide = false
		anchor.CanQuery = false
		anchor.CanTouch = false
		anchor.CastShadow = false
		anchor.Transparency = 1
		anchor.Size = Vector3.new(0.2, 0.2, 0.2)
		anchor.CFrame = CFrame.new(hrp.Position + Vector3.new(0, 0.4, 0))
		anchor.Parent = getVfxFolder()

		local tex = VfxAssets.ResolveTexture("ImpactStar4x4")
		local pe = Instance.new("ParticleEmitter")
		pe.Texture = tex
		pe.Color = ColorSequence.new(Color3.new(1, 1, 1), flashColor)
		pe.Size = NumberSequence.new({
			NumberSequenceKeypoint.new(0, if isCrit then 0.85 else 0.55),
			NumberSequenceKeypoint.new(1, 0.05),
		})
		pe.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.02),
			NumberSequenceKeypoint.new(1, 1),
		})
		pe.Lifetime = NumberRange.new(0.14, 0.28)
		pe.Speed = NumberRange.new(12, if isCrit then 32 else 22)
		pe.SpreadAngle = Vector2.new(180, 180)
		pe.Orientation = Enum.ParticleOrientation.VelocityParallel
		pe.Squash = NumberSequence.new(0.85)
		pe.LightEmission = 1
		pe.Brightness = if isCrit then 4.5 else 3.2
		pe.Drag = 4.5
		pe.Rate = 0
		pe.Parent = anchor
		pe:Emit(if isCrit then 18 else 10)
		Debris:AddItem(anchor, 0.45)
	end

	-- D) Knockback / Stagger elastico (sem deslocar permanentemente o lutador do altar!)
	-- Nao recua se o modelo estiver executando Dash proprio
	if activeDashes[tModel] then
		return
	end
	local baseCF = syncRestBaseCF(tModel)
	local pushDir: Vector3
	if typeof(attackerOrPos) == "Vector3" then
		local delta = baseCF.Position - attackerOrPos
		pushDir = Vector3.new(delta.X, 0, delta.Z)
	elseif typeof(attackerOrPos) == "Instance" and attackerOrPos:IsA("Model") then
		local aHrp = attackerOrPos:FindFirstChild("HumanoidRootPart") :: BasePart?
		if aHrp then
			local delta = baseCF.Position - aHrp.Position
			pushDir = Vector3.new(delta.X, 0, delta.Z)
		else
			pushDir = -baseCF.LookVector
		end
	else
		pushDir = -baseCF.LookVector
	end
	if pushDir.Magnitude < 0.05 then
		pushDir = -baseCF.LookVector
	else
		pushDir = pushDir.Unit
	end

	-- Escala o recuo proporcionalmente (bosses gigantes recuam menos em studs relativos)
	local radius = modelHalfRadius(tModel)
	local distScale = if radius > 4.0 then 0.55 else 1.0
	local pushDist = (if isCrit then 1.35 elseif isHeavy then 1.0 else 0.68) * distScale
	local tiltRad = math.rad((if isCrit then 11 else 7) * distScale)

	local prev = activeRecoils[tModel]
	if prev and prev.Conn then
		prev.Conn:Disconnect()
	end
	nextMoveToken += 1
	local tok = nextMoveToken
	local t0 = os.clock()
	local totalDur = if isCrit then 0.30 else 0.23
	local peakT = 0.065

	local entry = { Token = tok, Conn = nil :: RBXScriptConnection? }
	activeRecoils[tModel] = entry

	entry.Conn = RunService.RenderStepped:Connect(function()
		if activeRecoils[tModel] ~= entry or not isAlive(tModel) or activeDashes[tModel] then
			if entry.Conn then
				entry.Conn:Disconnect()
			end
			if activeRecoils[tModel] == entry then
				activeRecoils[tModel] = nil
				if isAlive(tModel) and not activeDashes[tModel] then
					tModel:PivotTo(baseCF)
				end
			end
			return
		end
		local el = os.clock() - t0
		if el >= totalDur then
			if entry.Conn then
				entry.Conn:Disconnect()
			end
			activeRecoils[tModel] = nil
			tModel:PivotTo(baseCF)
			return
		end
		local k: number
		if el < peakT then
			local u = el / peakT
			k = 1 - (1 - u) * (1 - u)
		else
			local u = (el - peakT) / math.max(0.05, totalDur - peakT)
			-- Retorno elastico suave sem overshoot exagerado
			k = (1 - u) * (1 - u) * math.cos(u * math.pi * 0.5)
		end
		local jitterX = (math.random() - 0.5) * 0.14 * k
		local offset = pushDir * (pushDist * k) + Vector3.new(jitterX, 0, 0)
		tModel:PivotTo((baseCF + offset) * CFrame.Angles(tiltRad * k, 0, 0))
	end)
end

--------------------------------------------------------------------
-- 3. Dash Corpo a Corpo com Afterimages (Vultos) + Retorno ao Altar
--------------------------------------------------------------------
local function spawnAfterimage(source: Model, color: Color3, duration: number)
	if lowQuality() or not isAlive(source) then
		return
	end
	local ghost = Instance.new("Model")
	ghost.Name = "DashAfterimage"
	local parts: { BasePart } = {}

	for _, desc in ipairs(source:GetDescendants()) do
		if desc:IsA("BasePart") and desc.Transparency < 0.85 and desc.Name ~= "HumanoidRootPart" then
			local clone = Instance.new("Part")
			clone.Name = desc.Name
			clone.Shape = Enum.PartType.Block
			clone.Size = desc.Size * 0.96
			clone.CFrame = desc.CFrame
			clone.Anchored = true
			clone.CanCollide = false
			clone.CanQuery = false
			clone.CanTouch = false
			clone.CastShadow = false
			clone.Massless = true
			clone.Material = Enum.Material.Neon
			clone.Color = color
			clone.Transparency = 0.48
			clone.Parent = ghost
			table.insert(parts, clone)
			if #parts >= 14 then
				break
			end
		end
	end

	if #parts == 0 then
		ghost:Destroy()
		return
	end

	ghost.Parent = getVfxFolder()
	afterimageModels[ghost] = true

	for _, p in ipairs(parts) do
		TweenService:Create(p, TweenInfo.new(duration, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
			Transparency = 1,
		}):Play()
	end

	task.delay(duration + 0.04, function()
		afterimageModels[ghost] = nil
		if ghost.Parent then
			ghost:Destroy()
		end
	end)
end

function ImpactJuice.PlayMeleeDash(attacker: Model?, target: Model?, timing: { [string]: number }?, opts: {
	Color: Color3?,
	Standoff: number?,
	Afterimages: number?,
	ReturnDelay: number?,
}?): (() -> ())?
	if not isAlive(attacker) or not isAlive(target) or attacker == target then
		return nil
	end
	local aModel = attacker :: Model
	local tModel = target :: Model
	local o = opts or {}

	-- Cancela eventual recoil no atacante antes do dash
	local oldRec = activeRecoils[aModel]
	if oldRec and oldRec.Conn then
		oldRec.Conn:Disconnect()
		activeRecoils[aModel] = nil
	end

	local prevDash = activeDashes[aModel]
	if prevDash and prevDash.Conn then
		prevDash.Conn:Disconnect()
		if savedBaseCF[aModel] then
			aModel:PivotTo(savedBaseCF[aModel])
		end
		activeDashes[aModel] = nil
	end

	local baseCF = syncRestBaseCF(aModel)
	local tBaseCF = getOrSaveBaseCF(tModel)
	local toTarget = Vector3.new(tBaseCF.Position.X - baseCF.Position.X, 0, tBaseCF.Position.Z - baseCF.Position.Z)
	local dist = toTarget.Magnitude
	-- Se ja estiver colado no alvo (< 4.8 studs), nao precisa de dash
	if dist < 4.8 then
		return nil
	end
	local dir = toTarget.Unit
	local standoff = (o.Standoff or 2.8) + modelHalfRadius(aModel) * 0.65 + modelHalfRadius(tModel) * 0.85
	local travelDist = math.max(0, dist - standoff)
	if travelDist < 1.5 then
		return nil
	end

	local dashPos = Vector3.new(
		baseCF.Position.X + dir.X * travelDist,
		baseCF.Position.Y,
		baseCF.Position.Z + dir.Z * travelDist
	)
	local strikeCF = CFrame.lookAt(dashPos, Vector3.new(tBaseCF.Position.X, baseCF.Position.Y, tBaseCF.Position.Z))

	local tm = timing or {}
	local chargeT = math.max(0.06, tm.Charge or 0.12)
	local releaseT = math.max(chargeT + 0.08, tm.Release or 0.26)
	local impactT = math.max(releaseT + 0.06, tm.Impact or 0.42)
	local totalLen = math.max(impactT + 0.32, tm.Length or (impactT + 0.42))

	local dashStart = chargeT * 0.65
	local dashEnd = math.min(releaseT + 0.04, impactT - 0.03)
	if dashEnd <= dashStart + 0.05 then
		dashEnd = dashStart + 0.12
	end
	local returnStart = math.min(totalLen - 0.18, impactT + (o.ReturnDelay or 0.18))
	local returnEnd = math.max(returnStart + 0.14, totalLen - 0.02)

	local color = o.Color or Color3.fromRGB(165, 224, 255)
	local ghostCount = o.Afterimages or 3
	local spawnedGhosts = 0

	nextMoveToken += 1
	local tok = nextMoveToken
	local t0 = os.clock()

	local entry = { Token = tok, Conn = nil :: RBXScriptConnection? }
	activeDashes[aModel] = entry

	local function restore()
		if entry.Conn then
			entry.Conn:Disconnect()
			entry.Conn = nil
		end
		if activeDashes[aModel] == entry then
			activeDashes[aModel] = nil
			if isAlive(aModel) then
				aModel:PivotTo(baseCF)
			end
		end
	end

	entry.Conn = RunService.RenderStepped:Connect(function()
		if activeDashes[aModel] ~= entry or not isAlive(aModel) then
			restore()
			return
		end
		local el = os.clock() - t0
		if el >= returnEnd then
			restore()
			return
		end
		if el < dashStart then
			aModel:PivotTo(baseCF)
		elseif el < dashEnd then
			local u = math.clamp((el - dashStart) / math.max(0.04, dashEnd - dashStart), 0, 1)
			-- Curva ExpoOut ultra-agil (estilo Shunpo / Dash de anime)
			local a = 1 - math.pow(1 - u, 3)
			local pos = baseCF.Position:Lerp(strikeCF.Position, a) + Vector3.new(0, math.sin(u * math.pi) * 0.45, 0)
			aModel:PivotTo(CFrame.lookAt(pos, Vector3.new(tBaseCF.Position.X, pos.Y, tBaseCF.Position.Z)))
			local wantGhosts = math.floor(u * (ghostCount + 0.5))
			if wantGhosts > spawnedGhosts and spawnedGhosts < ghostCount then
				spawnedGhosts += 1
				spawnAfterimage(aModel, color, 0.24)
			end
		elseif el < returnStart then
			aModel:PivotTo(strikeCF)
		else
			local u = math.clamp((el - returnStart) / math.max(0.06, returnEnd - returnStart), 0, 1)
			local a = u * u * (3 - 2 * u)
			local pos = strikeCF.Position:Lerp(baseCF.Position, a) + Vector3.new(0, math.sin(u * math.pi) * 0.65, 0)
			local cf = strikeCF:Lerp(baseCF, a)
			aModel:PivotTo(CFrame.new(pos) * (cf - cf.Position))
			if spawnedGhosts == ghostCount and u > 0.25 then
				spawnedGhosts += 1
				spawnAfterimage(aModel, color, 0.20)
			end
		end
	end)

	return restore
end

function ImpactJuice.Cleanup()
	impactToken += 1
	darkenToken += 1

	for model, entry in pairs(activeDashes) do
		if entry.Conn then
			entry.Conn:Disconnect()
		end
		activeDashes[model] = nil
		if isAlive(model) and savedBaseCF[model] then
			model:PivotTo(savedBaseCF[model])
		end
	end
	for model, entry in pairs(activeRecoils) do
		if entry.Conn then
			entry.Conn:Disconnect()
		end
		activeRecoils[model] = nil
		if isAlive(model) and savedBaseCF[model] then
			model:PivotTo(savedBaseCF[model])
		end
	end
	for ghost in pairs(afterimageModels) do
		afterimageModels[ghost] = nil
		if ghost.Parent then
			ghost:Destroy()
		end
	end
	table.clear(savedBaseCF)

	for _, name in ipairs({ CC_NAME, BLOOM_NAME, BLUR_NAME, DARK_CC_NAME }) do
		local eff = Lighting:FindFirstChild(name)
		if eff then
			eff:Destroy()
		end
	end
end

return ImpactJuice
