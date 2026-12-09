--!strict
--[[
	ReplicatedStorage/HollowPurple/CameraEffects.luau
	Sistema de Camera Shake baseado em Trauma^2 + Perlin Noise (math.noise),
	impulsos direcionais com mola amortecida, FOV Punch suave e atenuacao por distancia.
	Compativel com camera Scriptable (Batalha 1x1/2x2), Raid (via BattleCameraDirector)
	e camera padrao Custom — SEM acumular drift de CFrame e restaurando pose/FOV limpos!
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local Config = require(script.Parent:WaitForChild("Config"))

local BattleCameraDirector: any = nil
do
	local mod = ReplicatedStorage:FindFirstChild("BattleCameraDirector")
	if mod and mod:IsA("ModuleScript") then
		local ok, req = pcall(require, mod)
		if ok then
			BattleCameraDirector = req
		end
	end
end

local CameraEffects = {}

local trauma = 0.0
local traumaDecay = 1.45
local noiseClock = 0.0
local noiseFrequency = 26.0

local recoilOffset = Vector3.zero
local recoilVelocity = Vector3.zero

-- Offset aplicado no frame anterior em camera Scriptable (desfeito antes do proximo frame para nunca acumular!)
local lastAppliedOffset: CFrame = CFrame.identity

-- Controle seguro de sessoes para FieldOfView
local activeSessions: { [string]: number } = {} -- [sessionId] = deltaFOV
local sessionCount = 0
local savedBaseFOV: number? = nil
local fovDriverValue: NumberValue? = nil
local activeFovTween: Tween? = nil
local renderBound = false
local heartbeatFallbackConn: RBXScriptConnection? = nil
local lastRenderTick = 0.0
local BIND_NAME = "HollowPurple_CameraEffects"

local function isRaidMode(): boolean
	return BattleCameraDirector ~= nil and BattleCameraDirector.IsRaidMode() == true
end

local function isBattleOverrideActive(): boolean
	return BattleCameraDirector ~= nil and BattleCameraDirector.IsOverrideActive() == true
end

local function resolveBaseFov(cam: Camera): number
	if BattleCameraDirector and BattleCameraDirector.GetContext() ~= nil then
		local _, dirFov = BattleCameraDirector.GetBasePose()
		if typeof(dirFov) == "number" and dirFov >= 35 and dirFov <= 115 then
			return dirFov
		end
	end
	local attrFov = cam:GetAttribute("BattleBaseFov")
	if typeof(attrFov) == "number" and attrFov >= 35 and attrFov <= 115 then
		return attrFov
	end
	return cam.FieldOfView
end

local function distanceFactor(worldPos: Vector3?): number
	if not worldPos then
		return 1.0
	end
	local cam = workspace.CurrentCamera
	if not cam then
		return 0.0
	end
	local dist = (cam.CFrame.Position - worldPos).Magnitude
	if dist >= Config.MaxCameraEffectDistance then
		return 0.0
	end
	if dist <= 18.0 then
		return 1.0
	end
	local alpha = 1.0 - (dist - 18.0) / math.max(1.0, Config.MaxCameraEffectDistance - 18.0)
	return math.clamp(alpha * alpha, 0.0, 1.0)
end

local function ensureDriver(): NumberValue
	if fovDriverValue then
		return fovDriverValue
	end
	local nv = Instance.new("NumberValue")
	nv.Name = "HollowPurpleFOVDelta"
	nv.Value = 0
	nv.Parent = script
	fovDriverValue = nv
	return nv
end

local function clearAppliedOffset(cam: Camera?)
	if lastAppliedOffset ~= CFrame.identity then
		if cam and cam.CameraType == Enum.CameraType.Scriptable then
			cam.CFrame = cam.CFrame * lastAppliedOffset:Inverse()
		end
		lastAppliedOffset = CFrame.identity
	end
end

local function updateCameraStep(dt: number)
	local cam = workspace.CurrentCamera
	if not cam then
		lastAppliedOffset = CFrame.identity
		return
	end
	local step = math.min(dt, 0.05)

	-- Desfaz o offset do frame anterior antes de ler a pose base em camera Scriptable (impede drift cumulativo!)
	clearAppliedOffset(cam)

	local posJitter = Vector3.zero
	local rotJitter = CFrame.identity

	-- 1) Atualiza trauma + Perlin Noise 3D
	if trauma > 0.0005 then
		noiseClock += step * noiseFrequency
		local shake = trauma * trauma
		local nx = math.noise(noiseClock, 11.7, 3.1) * 2.0
		local ny = math.noise(7.3, noiseClock, 19.4) * 2.0
		local nz = math.noise(23.9, 5.2, noiseClock) * 2.0

		posJitter = Vector3.new(nx * 0.95, ny * 0.95, nz * 0.55) * shake
		rotJitter = CFrame.Angles(
			math.rad(ny * 3.2 * shake),
			math.rad(nx * 3.2 * shake),
			math.rad(nz * 4.4 * shake)
		)
		trauma = math.max(0.0, trauma - traumaDecay * step)
	else
		trauma = 0.0
	end

	-- 2) Mola amortecida de recuo direcional (coice do disparo)
	if recoilOffset.Magnitude > 0.001 or recoilVelocity.Magnitude > 0.001 then
		local stiffness = 140.0
		local damping = 16.0
		local accel = -recoilOffset * stiffness - recoilVelocity * damping
		recoilVelocity += accel * step
		recoilOffset += recoilVelocity * step
	else
		recoilOffset = Vector3.zero
		recoilVelocity = Vector3.zero
	end

	-- Aplica o offset combinado deste frame sem jamais acumular sobre o anterior
	local canMutateCam = (not isRaidMode()) and (not isBattleOverrideActive())
	if canMutateCam then
		local frameOffset = CFrame.new(posJitter + recoilOffset) * rotJitter
		if frameOffset ~= CFrame.identity then
			cam.CFrame = cam.CFrame * frameOffset
			if cam.CameraType == Enum.CameraType.Scriptable then
				lastAppliedOffset = frameOffset
			end
		end

		-- 3) Aplica delta de FOV sobre o BaseFOV salvo
		if savedBaseFOV ~= nil then
			local totalDelta = if fovDriverValue then fovDriverValue.Value else 0.0
			for _, sessionDelta in pairs(activeSessions) do
				totalDelta += sessionDelta
			end
			cam.FieldOfView = math.clamp(savedBaseFOV + totalDelta, 35.0, 115.0)
		end
	end

	-- Desconecta automaticamente quando completamente ocioso
	if
		trauma <= 0.0
		and recoilOffset.Magnitude <= 0.001
		and recoilVelocity.Magnitude <= 0.001
		and sessionCount == 0
		and (not fovDriverValue or math.abs(fovDriverValue.Value) < 0.01)
	then
		clearAppliedOffset(cam)
		if savedBaseFOV ~= nil then
			if canMutateCam then
				cam.FieldOfView = savedBaseFOV
			end
			savedBaseFOV = nil
		end
		if renderBound then
			renderBound = false
			pcall(function()
				RunService:UnbindFromRenderStep(BIND_NAME)
			end)
		end
		if heartbeatFallbackConn and heartbeatFallbackConn.Connected then
			heartbeatFallbackConn:Disconnect()
			heartbeatFallbackConn = nil
		end
	end
end

local function ensureBound()
	local cam = workspace.CurrentCamera
	if savedBaseFOV == nil and cam then
		savedBaseFOV = resolveBaseFov(cam)
	end
	if not renderBound then
		renderBound = true
		RunService:BindToRenderStep(BIND_NAME, Enum.RenderPriority.Camera.Value + 8, function(dt: number)
			lastRenderTick = os.clock()
			updateCameraStep(dt)
		end)
	end
	if not heartbeatFallbackConn or not heartbeatFallbackConn.Connected then
		heartbeatFallbackConn = RunService.Heartbeat:Connect(function(dt: number)
			-- Se a janela estiver em segundo plano (RenderStepped pausado), decai trauma e FOV normalmente
			if (os.clock() - lastRenderTick) > 0.08 then
				updateCameraStep(dt)
			end
		end)
	end
end

function CameraEffects.DistanceAttenuation(epicenter: Vector3?): number
	return distanceFactor(epicenter)
end

function CameraEffects.AddTrauma(amount: number, epicenter: Vector3?, customFrequency: number?, customDecay: number?)
	local factor = distanceFactor(epicenter)
	if factor <= 0.01 then
		return
	end
	if isRaidMode() then
		BattleCameraDirector.AddImpulse(math.clamp(amount * factor * 0.9, 0.08, 1.35), nil)
		return
	end
	ensureBound()
	if customFrequency then
		noiseFrequency = customFrequency
	end
	if customDecay then
		traumaDecay = customDecay
	end
	trauma = math.clamp(trauma + amount * factor, 0.0, 1.25)
end

-- Impulso direcional no espaco da camera (ex.: Vector3.new(0, 0.35, 1.8) empurra a camera para tras)
function CameraEffects.Impulse(localKick: Vector3, epicenter: Vector3?)
	local factor = distanceFactor(epicenter)
	if factor <= 0.01 then
		return
	end
	if isRaidMode() then
		BattleCameraDirector.AddImpulse(math.clamp(localKick.Magnitude * 0.25 * factor, 0.1, 1.1), nil)
		return
	end
	ensureBound()
	recoilVelocity += localKick * (18.0 * factor)
end

-- Anima suavemente o FieldOfView para targetFOV (atenuado pela distancia)
function CameraEffects.TweenFOV(
	targetFOV: number,
	duration: number,
	easingStyle: Enum.EasingStyle?,
	easingDirection: Enum.EasingDirection?,
	epicenter: Vector3?
)
	local factor = distanceFactor(epicenter)
	if factor <= 0.01 then
		return
	end
	if isRaidMode() then
		local _, dirFov = BattleCameraDirector.GetBasePose()
		local base = dirFov or Config.Camera.BaseFOV
		local delta = (targetFOV - base) * factor * 0.55
		BattleCameraDirector.AddImpulse(nil, math.clamp(delta, -10, 12))
		return
	end
	ensureBound()
	local base = savedBaseFOV or Config.Camera.BaseFOV
	local desiredDelta = (targetFOV - base) * factor
	local driver = ensureDriver()
	if activeFovTween then
		activeFovTween:Cancel()
	end
	local tw = TweenService:Create(
		driver,
		TweenInfo.new(
			math.max(0.03, duration),
			easingStyle or Enum.EasingStyle.Quint,
			easingDirection or Enum.EasingDirection.Out
		),
		{ Value = desiredDelta }
	)
	activeFovTween = tw
	tw:Play()
end

-- Registra uma sessao ativa (garante restauracao limpa do FOV mesmo com 2 jogadores simultaneos)
function CameraEffects.BeginSession(sessionId: string)
	if isRaidMode() then
		return
	end
	if activeSessions[sessionId] == nil then
		sessionCount += 1
		activeSessions[sessionId] = 0.0
	end
	ensureBound()
end

function CameraEffects.EndSession(sessionId: string, restoreDuration: number?)
	if activeSessions[sessionId] ~= nil then
		activeSessions[sessionId] = nil
		sessionCount = math.max(0, sessionCount - 1)
	end
	if sessionCount == 0 and fovDriverValue then
		if activeFovTween then
			activeFovTween:Cancel()
		end
		local dur = restoreDuration or 0.45
		local tw = TweenService:Create(
			fovDriverValue,
			TweenInfo.new(dur, Enum.EasingStyle.Sine, Enum.EasingDirection.Out),
			{ Value = 0.0 }
		)
		activeFovTween = tw
		tw:Play()
	end
end

-- Restaura imediatamente qualquer deslocamento/FOV pendente (seguro no fim da batalha)
function CameraEffects.Reset()
	local cam = workspace.CurrentCamera
	clearAppliedOffset(cam)
	trauma = 0.0
	recoilOffset = Vector3.zero
	recoilVelocity = Vector3.zero
	table.clear(activeSessions)
	sessionCount = 0
	if activeFovTween then
		activeFovTween:Cancel()
		activeFovTween = nil
	end
	if fovDriverValue then
		fovDriverValue.Value = 0.0
	end
	if savedBaseFOV ~= nil and cam and (not isRaidMode()) and (not isBattleOverrideActive()) then
		cam.FieldOfView = savedBaseFOV
	end
	savedBaseFOV = nil
	if renderBound then
		renderBound = false
		pcall(function()
			RunService:UnbindFromRenderStep(BIND_NAME)
		end)
	end
	if heartbeatFallbackConn and heartbeatFallbackConn.Connected then
		heartbeatFallbackConn:Disconnect()
		heartbeatFallbackConn = nil
	end
end

return CameraEffects
