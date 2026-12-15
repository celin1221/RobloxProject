--!strict
--[[
	BattleCameraDirector (Camada 4 - Shared Client): Diretor central de camera para Batalhas (1x1, 2x2) e Raids (4x1).

	Finalidade:
	  1. Evitar conflito de RenderStepped entre a camera base da Raid/Batalha, Cut-Ins e golpes especiais cinematograficos.
	  2. Fornecer uma interface simples e reutilizavel para golpes especiais de personagens Secretos (ex.: Expansao de
	     Dominio do Sukuna, Fuga e futuros Secretos) assumirem a camera temporariamente — inclusive durante a Raid —
	     e devolverem o controle com transicao suave para a camera por tras dos personagens.
	  3. Repassar tremores (trauma) e pulsos de FOV de efeitos comuns diretamente para o loop da camera da Raid
	     sem sobrescrever o enquadramento por tras dos aliados.

	Como adicionar um golpe especial com camera cinematografica para um futuro personagem Secreto:
	  Opcao A (Zero codigo de camera — usando Preset pronto em Data/Moves.luau):
	      SpecialCamera = {
	          Mode = "Preset",
	          Preset = "DomainExpansion", -- ou "DramaticFrontReveal" | "SkyUltimate" | "ImpactOrbit"
	          AllowInRaid = true,
	          CloseFov = 46,
	          WideFov = 64,
	          DutchDeg = -2.5,
	      }
	  Opcao B (Direcao de camera totalmente customizada):
	      Em Data/Moves.luau:
	          SpecialCamera = { Mode = "Custom", Handler = "MeuGolpeSecreto", AllowInRaid = true, Duration = 3.2 }
	      No modulo visual do personagem:
	          BattleCameraDirector.Register("MeuGolpeSecreto", function(ctx) ... end)
	  Opcao C (Modulo custom legado que controla a propria camera, ex.: Sukuna/CinematicCamera):
	      Em Data/Moves.luau:
	          CustomCinematicCamera = true,
	          SpecialCamera = { Mode = "Custom", AllowInRaid = true, Duration = 2.85 }
	      No modulo de camera: consultar BattleCameraDirector.AllowsCinematicInCurrentMode(moveId)
	      e envolver a sequencia em BeginOverride / EndOverride.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Data = ReplicatedStorage:WaitForChild("Data")
local Moves = require(Data:WaitForChild("Moves"))

export type SpecialCameraContext = {
	MoveId: string,
	Move: any,
	Spec: { [string]: any },
	Attacker: Model,
	Target: Model,
	Targets: { Model },
	Timing: { [string]: number },
	BaseCF: CFrame,
	BaseFov: number,
	IsRaid: boolean,
	Duration: number,
	Token: number,
	SetPose: (cf: CFrame, fov: number?, dutchDeg: number?) -> (),
	AddTrauma: (amount: number) -> (),
	FovPunch: (delta: number) -> (),
	Finish: () -> (),
}

export type CustomHandler = (ctx: SpecialCameraContext) -> ()

local BattleCameraDirector = {}

local currentContext: string? = nil -- "Raid" | "Battle" | nil
local baseCF: CFrame? = nil
local baseFov = 54

local nextToken = 1
local activeOverride: {
	Token: number,
	Tag: string,
	ExpiresAt: number,
	OnEnd: (() -> ())?,
}? = nil

local activePresetConn: RBXScriptConnection? = nil
local activePresetToken: number? = nil

local releaseListeners: { (lastCF: CFrame, lastFov: number) -> () } = {}
local customHandlers: { [string]: CustomHandler } = {}

-- Impulsos leves acumulados para a camera da Raid consumir sem disputar RenderStepped
local pendingKick = 0.0
local pendingFovPunch = 0.0

local function lowQuality(): boolean
	local ok, lv = pcall(function()
		return UserSettings():GetService("UserGameSettings").SavedQualityLevel.Value
	end)
	return ok and lv ~= 0 and lv <= 3
end

local function modelBounds(m: Model?): (Vector3?, Vector3?, number?)
	if not m or not m.Parent then
		return nil, nil, nil
	end
	local ok, cf, size = pcall(function()
		return m:GetBoundingBox()
	end)
	if ok and cf and size then
		return cf.Position, size, cf.Position.Y - size.Y * 0.5
	end
	local hrp = m:FindFirstChild("HumanoidRootPart") or m.PrimaryPart
	if hrp and hrp:IsA("BasePart") then
		return hrp.Position, Vector3.new(4, 6, 4), hrp.Position.Y - 3
	end
	return nil, nil, nil
end

local function flatUnit(v: Vector3, fallback: Vector3): Vector3
	local f = Vector3.new(v.X, 0, v.Z)
	if f.Magnitude > 0.05 then
		return f.Unit
	end
	local fb = Vector3.new(fallback.X, 0, fallback.Z)
	return if fb.Magnitude > 0.05 then fb.Unit else Vector3.new(1, 0, 0)
end

local function smoothstep(a: number): number
	local t = math.clamp(a, 0, 1)
	return t * t * (3 - 2 * t)
end

local function easeOutCubic(a: number): number
	local t = 1 - math.clamp(a, 0, 1)
	return 1 - t * t * t
end

local function notifyRelease(lastCF: CFrame, lastFov: number)
	for _, cb in ipairs(releaseListeners) do
		pcall(cb, lastCF, lastFov)
	end
end

local function stopPresetLoop()
	if activePresetConn then
		activePresetConn:Disconnect()
		activePresetConn = nil
	end
	activePresetToken = nil
end

--------------------------------------------------------------------
-- Contexto & Pose Base
--------------------------------------------------------------------
function BattleCameraDirector.SetContext(ctxName: string?)
	currentContext = ctxName
	if ctxName == nil then
		BattleCameraDirector.Cleanup()
	end
	local cam = workspace.CurrentCamera
	if cam then
		cam:SetAttribute("RaidCameraMode", ctxName == "Raid")
	end
end

function BattleCameraDirector.GetContext(): string?
	return currentContext
end

function BattleCameraDirector.IsRaidMode(): boolean
	return currentContext == "Raid"
end

function BattleCameraDirector.SetBasePose(cf: CFrame, fov: number)
	baseCF = cf
	baseFov = fov
	local cam = workspace.CurrentCamera
	if cam then
		cam:SetAttribute("BattleBaseCFrame", cf)
		cam:SetAttribute("BattleBaseFov", fov)
	end
end

function BattleCameraDirector.GetBasePose(): (CFrame?, number)
	local cam = workspace.CurrentCamera
	if baseCF then
		return baseCF, baseFov
	end
	if cam then
		local attrCF = cam:GetAttribute("BattleBaseCFrame")
		local attrFov = cam:GetAttribute("BattleBaseFov")
		if typeof(attrCF) == "CFrame" then
			return attrCF, (if typeof(attrFov) == "number" then attrFov else cam.FieldOfView)
		end
		return cam.CFrame, cam.FieldOfView
	end
	return nil, 54
end

function BattleCameraDirector.OnRelease(cb: (lastCF: CFrame, lastFov: number) -> ()): () -> ()
	table.insert(releaseListeners, cb)
	return function()
		local idx = table.find(releaseListeners, cb)
		if idx then
			table.remove(releaseListeners, idx)
		end
	end
end

--------------------------------------------------------------------
-- Controle de Override (Lease exclusivo de camera especial)
--------------------------------------------------------------------
function BattleCameraDirector.IsOverrideActive(): boolean
	local ov = activeOverride
	if not ov then
		return false
	end
	if os.clock() >= ov.ExpiresAt then
		BattleCameraDirector.EndOverride(ov.Token)
		return false
	end
	return true
end

function BattleCameraDirector.BeginOverride(tag: string, duration: number?, onEnd: (() -> ())?): number
	-- Se havia preset/override anterior, encerra sem snaps intermediarios
	if activeOverride then
		local prev = activeOverride
		activeOverride = nil
		stopPresetLoop()
		if prev.OnEnd then
			pcall(prev.OnEnd)
		end
	end
	local tok = nextToken
	nextToken += 1
	local dur = math.clamp(duration or 3.5, 0.2, 20.0)
	activeOverride = {
		Token = tok,
		Tag = tag,
		ExpiresAt = os.clock() + dur,
		OnEnd = onEnd,
	}
	return tok
end

function BattleCameraDirector.EndOverride(token: number?)
	local ov = activeOverride
	if not ov then
		return
	end
	if token ~= nil and ov.Token ~= token then
		return
	end
	activeOverride = nil
	if activePresetToken == ov.Token then
		stopPresetLoop()
	end
	if ov.OnEnd then
		pcall(ov.OnEnd)
	end
	local cam = workspace.CurrentCamera
	local lastCF = if cam then cam.CFrame else (baseCF or CFrame.identity)
	local lastFov = if cam then cam.FieldOfView else baseFov
	if currentContext == "Battle" and baseCF and cam and cam.CameraType == Enum.CameraType.Scriptable then
		cam.CFrame = baseCF
		cam.FieldOfView = baseFov
	end
	notifyRelease(lastCF, lastFov)
end

--------------------------------------------------------------------
-- Impulsos cooperativos para a camera da Raid (zero briga de RenderStepped)
--------------------------------------------------------------------
function BattleCameraDirector.AddImpulse(kickAmount: number?, fovDelta: number?)
	if lowQuality() then
		return
	end
	if kickAmount and kickAmount > 0 then
		pendingKick = math.max(pendingKick, math.min(kickAmount, 1.4))
	end
	if fovDelta and math.abs(fovDelta) > 0.01 then
		if math.abs(fovDelta) >= math.abs(pendingFovPunch) then
			pendingFovPunch = math.clamp(fovDelta, -10, 12)
		end
	end
end

function BattleCameraDirector.ConsumeImpulses(): (number, number)
	local k = pendingKick
	local f = pendingFovPunch
	pendingKick = 0.0
	pendingFovPunch = 0.0
	return k, f
end

--------------------------------------------------------------------
-- Consultas declarativas sobre golpes especiais (Moves.luau)
--------------------------------------------------------------------
function BattleCameraDirector.GetSpecialCameraSpec(moveId: string?): { [string]: any }?
	if not moveId then
		return nil
	end
	local mv = Moves.Get(moveId)
	if mv and typeof(mv.SpecialCamera) == "table" then
		return mv.SpecialCamera
	end
	return nil
end

function BattleCameraDirector.IsRaidSpecialMove(moveId: string?): boolean
	local spec = BattleCameraDirector.GetSpecialCameraSpec(moveId)
	return spec ~= nil and spec.AllowInRaid ~= false
end

-- Retorna true se este golpe tem permissao para assumir a camera no modo atual (Battle 1x1/2x2 ou Raid 4x1).
function BattleCameraDirector.AllowsCinematicInCurrentMode(moveId: string?): boolean
	if not BattleCameraDirector.IsRaidMode() then
		-- Em batalhas padrao 1x1 / 2x2, preserva integralmente toda cinematografia existente (ex.: Sukuna completo)
		return true
	end
	return BattleCameraDirector.IsRaidSpecialMove(moveId)
end

function BattleCameraDirector.GetCinematicDuration(moveId: string?): number?
	if not moveId then
		return nil
	end
	local mv = Moves.Get(moveId)
	if not mv then
		return nil
	end
	local spec = mv.SpecialCamera
	if typeof(spec) == "table" and typeof(spec.Duration) == "number" and spec.Duration > 0 then
		return spec.Duration
	end
	local t = mv.Timing
	if typeof(t) == "table" and typeof(t.Length) == "number" and t.Length > 0 then
		return t.Length
	end
	if typeof(t) == "table" and typeof(t.Impact) == "number" then
		return t.Impact + (if typeof(mv.PostImpactHold) == "number" then mv.PostImpactHold else 0.75)
	end
	return nil
end

--------------------------------------------------------------------
-- Registro de Handlers Customizados & Presets Cinematograficos Reutilizaveis
--------------------------------------------------------------------
function BattleCameraDirector.Register(handlerKey: string, fn: CustomHandler)
	customHandlers[handlerKey] = fn
end

local PRESETS: { [string]: (t: number, ctx: any) -> (CFrame, number, number) } = {}

-- Preset 1: "DomainExpansion" — Close-up no rosto/gesto -> Crane Shot epico revelando o dominio e o alvo -> retorno suave
PRESETS.DomainExpansion = function(t: number, ctx: any)
	local aPos: Vector3 = ctx.aCenter
	local aSize: Vector3 = ctx.aSize
	local aBot: number = ctx.aBot
	local tPos: Vector3 = ctx.tCenter
	local fwd: Vector3 = ctx.fwd
	local right: Vector3 = ctx.right
	local scale: number = math.max(1.0, aSize.Y / 5.8)

	local relT: number = ctx.relT
	local impT: number = ctx.impT
	local lenT: number = ctx.lenT
	local closeFov: number = ctx.spec.CloseFov or 46
	local wideFov: number = ctx.spec.WideFov or 64
	local dutch: number = ctx.spec.DutchDeg or -2.2

	local headPos = Vector3.new(aPos.X, aBot + aSize.Y * 0.80, aPos.Z)
	local closePos = headPos + fwd * (4.4 * scale) + right * (1.8 * scale) + Vector3.new(0, 0.25 * scale, 0)
	local closeCF = CFrame.lookAt(closePos, headPos - Vector3.new(0, 0.15 * scale, 0))

	local midPos = aPos:Lerp(tPos, 0.45) + Vector3.new(0, 2.2 * scale, 0)
	local craneStart = aPos + fwd * (9.5 * scale) + right * (6.0 * scale) + Vector3.new(0, 2.8 * scale, 0)
	local craneHigh = aPos + fwd * (18.5 * scale) + right * (12.5 * scale) + Vector3.new(0, 10.5 * scale, 0)
	local craneStartCF = CFrame.lookAt(craneStart, aPos + Vector3.new(0, 1.5 * scale, 0))
	local craneHighCF = CFrame.lookAt(craneHigh, midPos)

	if t < relT then
		local a = easeOutCubic(t / math.max(0.12, relT * 0.55))
		return ctx.baseCF:Lerp(closeCF, a), ctx.baseFov + (closeFov - ctx.baseFov) * a, dutch * a
	elseif t < impT then
		local a = easeOutCubic((t - relT) / math.max(0.15, impT - relT))
		return craneStartCF:Lerp(craneHighCF, a), closeFov + (wideFov - closeFov) * a, dutch * (1 - a * 0.5)
	elseif t < lenT - 0.45 then
		return craneHighCF, wideFov, dutch * 0.5
	else
		local a = smoothstep((t - (lenT - 0.45)) / 0.45)
		return craneHighCF:Lerp(ctx.baseCF, a), wideFov + (ctx.baseFov - wideFov) * a, dutch * 0.5 * (1 - a)
	end
end

-- Preset 2: "DramaticFrontReveal" — Frontal 3/4 heroico no atacante -> chicote acompanhando o golpe ate o impacto
PRESETS.DramaticFrontReveal = function(t: number, ctx: any)
	local aPos: Vector3 = ctx.aCenter
	local aSize: Vector3 = ctx.aSize
	local tPos: Vector3 = ctx.tCenter
	local tSize: Vector3 = ctx.tSize
	local fwd: Vector3 = ctx.fwd
	local right: Vector3 = ctx.right
	local scale: number = math.max(1.0, aSize.Y / 5.8)
	local tScale: number = math.max(1.0, tSize.Y / 6.0)

	local relT: number = ctx.relT
	local impT: number = ctx.impT
	local lenT: number = ctx.lenT
	local closeFov: number = ctx.spec.CloseFov or 44
	local wideFov: number = ctx.spec.WideFov or 58

	local heroPos = aPos + fwd * (6.2 * scale) + right * (4.2 * scale) + Vector3.new(0, 0.8 * scale, 0)
	local heroCF = CFrame.lookAt(heroPos, aPos + Vector3.new(0, 0.4 * scale, 0))

	local impPos = tPos - fwd * (11.0 * tScale) + right * (8.5 * tScale) + Vector3.new(0, 2.8 * tScale, 0)
	local impCF = CFrame.lookAt(impPos, tPos)

	if t < relT then
		local a = easeOutCubic(t / math.max(0.15, relT))
		return ctx.baseCF:Lerp(heroCF, a), ctx.baseFov + (closeFov - ctx.baseFov) * a, -2.5 * a
	elseif t < impT then
		local a = easeOutCubic((t - relT) / math.max(0.12, impT - relT))
		return heroCF:Lerp(impCF, a), closeFov + (wideFov - closeFov) * a, -2.5 - 2.0 * a
	elseif t < impT + 0.38 then
		return impCF, wideFov, -4.5
	else
		local a = smoothstep((t - (impT + 0.38)) / math.max(0.20, lenT - (impT + 0.38)))
		return impCF:Lerp(ctx.baseCF, a), wideFov + (ctx.baseFov - wideFov) * a, -4.5 * (1 - a)
	end
end

-- Preset 3: "SkyUltimate" — Contra-plongee dramatico para ataques aereos/colossais (meteoros, esferas celestes, pilares)
PRESETS.SkyUltimate = function(t: number, ctx: any)
	local aPos: Vector3 = ctx.aCenter
	local aSize: Vector3 = ctx.aSize
	local tPos: Vector3 = ctx.tCenter
	local tSize: Vector3 = ctx.tSize
	local fwd: Vector3 = ctx.fwd
	local right: Vector3 = ctx.right
	local scale: number = math.max(1.0, aSize.Y / 5.8)

	local relT: number = ctx.relT
	local impT: number = ctx.impT
	local lenT: number = ctx.lenT
	local wideFov: number = ctx.spec.WideFov or 68

	local lowPos = aPos + fwd * (7.5 * scale) + right * (5.2 * scale) - Vector3.new(0, aSize.Y * 0.25, 0)
	local lowCF = CFrame.lookAt(lowPos, aPos + Vector3.new(0, aSize.Y * 0.95, 0))

	local skyCamPos = tPos - fwd * (20.0 + tSize.Y * 0.8) + right * (13.0 + tSize.Y * 0.4) + Vector3.new(0, 2.5, 0)
	local skyCF = CFrame.lookAt(skyCamPos, tPos + Vector3.new(0, tSize.Y * 0.65, 0))

	if t < relT then
		local a = easeOutCubic(t / math.max(0.18, relT))
		return ctx.baseCF:Lerp(lowCF, a), ctx.baseFov + (50 - ctx.baseFov) * a, 0
	elseif t < impT + 0.55 then
		local a = easeOutCubic((t - relT) / math.max(0.18, (impT - relT) + 0.20))
		return lowCF:Lerp(skyCF, a), 50 + (wideFov - 50) * a, -2.0 * a
	else
		local a = smoothstep((t - (impT + 0.55)) / math.max(0.25, lenT - (impT + 0.55)))
		return skyCF:Lerp(ctx.baseCF, a), wideFov + (ctx.baseFov - wideFov) * a, -2.0 * (1 - a)
	end
end

-- Preset 4: "ImpactOrbit" — Orbita tensa de baixa altura no carregamento -> recuo dinamico mostrando impacto completo
PRESETS.ImpactOrbit = function(t: number, ctx: any)
	local aPos: Vector3 = ctx.aCenter
	local aSize: Vector3 = ctx.aSize
	local tPos: Vector3 = ctx.tCenter
	local fwd: Vector3 = ctx.fwd
	local right: Vector3 = ctx.right
	local scale: number = math.max(1.0, aSize.Y / 5.8)

	local relT: number = ctx.relT
	local impT: number = ctx.impT
	local lenT: number = ctx.lenT
	local closeFov: number = ctx.spec.CloseFov or 44
	local wideFov: number = ctx.spec.WideFov or 60

	local progress = math.clamp(t / math.max(0.2, relT), 0, 1)
	local ang = -0.55 + progress * 1.10
	local rad = 8.2 * scale
	local orbPos = aPos + (fwd * math.cos(ang) + right * math.sin(ang)) * rad + Vector3.new(0, 0.5 * scale, 0)
	local orbCF = CFrame.lookAt(orbPos, aPos + Vector3.new(0, 0.35 * scale, 0))

	local widePos = aPos:Lerp(tPos, 0.35) - fwd * (16.0 * scale) + right * (12.5 * scale) + Vector3.new(0, 5.2 * scale, 0)
	local wideCF = CFrame.lookAt(widePos, aPos:Lerp(tPos, 0.65))

	if t < relT then
		local a = easeOutCubic(t / math.max(0.15, relT * 0.45))
		return ctx.baseCF:Lerp(orbCF, a), ctx.baseFov + (closeFov - ctx.baseFov) * a, 0
	elseif t < impT + 0.45 then
		local a = easeOutCubic((t - relT) / math.max(0.15, impT - relT))
		return orbCF:Lerp(wideCF, a), closeFov + (wideFov - closeFov) * a, -3.0 * a
	else
		local a = smoothstep((t - (impT + 0.45)) / math.max(0.22, lenT - (impT + 0.45)))
		return wideCF:Lerp(ctx.baseCF, a), wideFov + (ctx.baseFov - wideFov) * a, -3.0 * (1 - a)
	end
end

function BattleCameraDirector.HasPreset(name: string): boolean
	return PRESETS[name] ~= nil
end

function BattleCameraDirector.PlaySpecialMove(
	moveId: string,
	attacker: Model,
	target: Model?,
	targetModels: { Model }?,
	timing: { [string]: number }?
): boolean
	if not BattleCameraDirector.AllowsCinematicInCurrentMode(moveId) then
		return false
	end
	local mv = Moves.Get(moveId)
	if not mv or typeof(mv.SpecialCamera) ~= "table" then
		return false
	end
	local spec = mv.SpecialCamera
	local mode = spec.Mode or (if spec.Preset then "Preset" else "Custom")

	-- Se for Custom sem Handler registrado (ex.: Sukuna/CinematicCamera proprio), o proprio VFX module chama BeginOverride
	if mode == "Custom" and (not spec.Handler or not customHandlers[spec.Handler]) then
		return false
	end

	local cam = workspace.CurrentCamera
	if not cam or cam.CameraType ~= Enum.CameraType.Scriptable then
		return false
	end

	local aCenter, aSize, aBot = modelBounds(attacker)
	if not aCenter or not aSize or not aBot then
		return false
	end
	local resolvedTarget = target or attacker
	local tCenter, tSize, _tBot = modelBounds(resolvedTarget)
	if not tCenter or not tSize then
		tCenter = aCenter + Vector3.new(12, 0, 0)
		tSize = aSize
	end

	local curBaseCF, curBaseFov = BattleCameraDirector.GetBasePose()
	local startCF = curBaseCF or cam.CFrame
	local effTiming: { [string]: number } = timing or (mv.Timing :: any) or {}
	local duration = BattleCameraDirector.GetCinematicDuration(moveId) or 2.6

	local token = BattleCameraDirector.BeginOverride("Special:" .. moveId, duration + 0.35)

	if mode == "Custom" and spec.Handler and customHandlers[spec.Handler] then
		local trauma = 0.0
		local fovDelta = 0.0
		local ctx: SpecialCameraContext = {
			MoveId = moveId,
			Move = mv,
			Spec = spec,
			Attacker = attacker,
			Target = resolvedTarget,
			Targets = targetModels or { resolvedTarget },
			Timing = effTiming,
			BaseCF = startCF,
			BaseFov = curBaseFov,
			IsRaid = BattleCameraDirector.IsRaidMode(),
			Duration = duration,
			Token = token,
			SetPose = function(cf: CFrame, fov: number?, dutchDeg: number?)
				if activeOverride == nil or activeOverride.Token ~= token then
					return
				end
				local c = workspace.CurrentCamera
				if not c or c.CameraType ~= Enum.CameraType.Scriptable then
					return
				end
				local dCF = if dutchDeg and math.abs(dutchDeg) > 0.01 then CFrame.Angles(0, 0, math.rad(dutchDeg)) else CFrame.identity
				c.CFrame = cf * dCF
				c.FieldOfView = math.clamp((fov or curBaseFov) + fovDelta, 28, 92)
			end,
			AddTrauma = function(amount: number)
				trauma = math.clamp(trauma + amount, 0, 1.2)
			end,
			FovPunch = function(delta: number)
				fovDelta = math.clamp(delta, -12, 16)
			end,
			Finish = function()
				BattleCameraDirector.EndOverride(token)
			end,
		}
		task.spawn(function()
			local ok, err = pcall(customHandlers[spec.Handler], ctx)
			if not ok then
				warn("[BattleCameraDirector] Handler " .. tostring(spec.Handler) .. ": " .. tostring(err))
				BattleCameraDirector.EndOverride(token)
			end
		end)
		return true
	end

	-- Preset declarativo pronto!
	local presetFn = PRESETS[spec.Preset or "DomainExpansion"] or PRESETS.DomainExpansion
	local aRoot = attacker:FindFirstChild("HumanoidRootPart")
	local fallbackFwd = if aRoot and aRoot:IsA("BasePart") then aRoot.CFrame.LookVector else Vector3.new(1, 0, 0)
	local fwd = flatUnit(tCenter - aCenter, fallbackFwd)
	local right = Vector3.new(-fwd.Z, 0, fwd.X)

	local relT = effTiming.Release or (duration * 0.42)
	local impT = effTiming.Impact or (duration * 0.68)
	local presetCtx = {
		aCenter = aCenter,
		aSize = aSize,
		aBot = aBot,
		tCenter = tCenter,
		tSize = tSize,
		fwd = fwd,
		right = right,
		relT = relT,
		impT = impT,
		lenT = duration,
		baseCF = startCF,
		baseFov = curBaseFov,
		spec = spec,
	}

	stopPresetLoop()
	activePresetToken = token
	local elapsed = 0.0
	local noiseSeed = math.random() * 100
	local impactFired = false
	local trauma = 0.0

	activePresetConn = RunService.RenderStepped:Connect(function(dt: number)
		local c = workspace.CurrentCamera
		if not c or c.CameraType ~= Enum.CameraType.Scriptable or not activeOverride or activeOverride.Token ~= token then
			BattleCameraDirector.EndOverride(token)
			return
		end
		local stepDt = math.clamp(dt, 0.001, 0.12)
		elapsed += stepDt
		if elapsed >= duration then
			BattleCameraDirector.EndOverride(token)
			return
		end
		if not impactFired and elapsed >= impT then
			impactFired = true
			trauma = 0.72
		end
		trauma = math.max(0, trauma - stepDt * 1.8)

		local liveBase, liveFov = BattleCameraDirector.GetBasePose()
		presetCtx.baseCF = liveBase or startCF
		presetCtx.baseFov = liveFov

		local poseCF, fov, dutchDeg = presetFn(elapsed, presetCtx)
		local dutchCF = if math.abs(dutchDeg) > 0.01 then CFrame.Angles(0, 0, math.rad(dutchDeg)) else CFrame.identity
		local shakeCF = CFrame.identity
		if trauma > 0.01 and not lowQuality() then
			local amt = trauma * trauma
			local nx = math.noise(elapsed * 28, noiseSeed, 0.2) * 1.3 * amt
			local ny = math.noise(elapsed * 28, noiseSeed + 17.5, 0.6) * 1.1 * amt
			shakeCF = CFrame.new(nx, ny, 0)
		end

		c.CFrame = poseCF * dutchCF * shakeCF
		c.FieldOfView = math.clamp(fov, 30, 88)
	end)

	return true
end

function BattleCameraDirector.Cleanup()
	stopPresetLoop()
	if activeOverride then
		local ov = activeOverride
		activeOverride = nil
		if ov.OnEnd then
			pcall(ov.OnEnd)
		end
	end
	pendingKick = 0.0
	pendingFovPunch = 0.0
	baseCF = nil
	local cam = workspace.CurrentCamera
	if cam then
		cam:SetAttribute("RaidCameraMode", false)
	end
end

return BattleCameraDirector
