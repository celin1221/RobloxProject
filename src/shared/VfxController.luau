--[[
	VfxController (so no cliente; GDD secao 11)
	Toca a animacao do golpe no atacante e o efeito do golpe, sincronizados pelos
	marcadores Charge, Release e Impact da animacao.

	Uso (BattleClient):
	  VfxController.PlayMove(moveId, atacante, alvo)   -- golpe com campos Anim e Vfx em Data/Moves
	  VfxController.Play(nomeDoEfeito, atacante, alvo)  -- so o efeito, sem animacao
	  VfxController.CritFlash()                          -- flash de critico
	  VfxController.Cleanup()                            -- fim da batalha

	Modelos dos efeitos: ReplicatedStorage/Vfx/<nome>. Cada efeito tem um roteiro em HANDLERS
	com as fases Charge, Release e Impact. Objetos sao reaproveitados (pool).
	Limites: ate 150 particulas por efeito (200 na tecnica assinatura), 2 PointLights sem sombra.
	Qualidade baixa: metade das particulas, sem tremor de camera.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local SoundService = game:GetService("SoundService")
local TweenService = game:GetService("TweenService")
local RunService = game:GetService("RunService")
local Lighting = game:GetService("Lighting")
local Debris = game:GetService("Debris")

local Moves = require(ReplicatedStorage:WaitForChild("Data"):WaitForChild("Moves"))
local CombatAnimator = require(ReplicatedStorage:WaitForChild("CombatAnimator"))
local SukunaVFX = require(ReplicatedStorage:WaitForChild("Sukuna"):WaitForChild("SukunaVFX"))
local BattleCameraDirector = require(ReplicatedStorage:WaitForChild("BattleCameraDirector"))
local VfxKit = ReplicatedStorage:WaitForChild("VfxKit")
local VfxAssets = require(VfxKit:WaitForChild("VfxAssets"))
local ImpactJuice = require(VfxKit:WaitForChild("ImpactJuice"))
local MeshVfx = require(VfxKit:WaitForChild("MeshVfx"))
local VFX = ReplicatedStorage:WaitForChild("Vfx")

local VfxController = {}

local PHASES = { "Charge", "Release", "Impact" }
local pool = {} -- [nome] = { modelos livres }
local active = {} -- modelos em uso
local tracks = setmetatable({}, { __mode = "k" }) -- cache de AnimationTrack por modelo
local activeTweens = {}
local cutInState = nil
local camPoseValue = Instance.new("CFrameValue")
local camFovValue = Instance.new("NumberValue")
camFovValue.Value = 50
local camTiltValue = Instance.new("NumberValue")
local fovPunchValue = Instance.new("NumberValue")
local activeTiltTweens = {}
local activeFovPunchTweens = {}
local shakeState = nil
local springShakeState = nil
local camDriverConn: RBXScriptConnection? = nil

local function getBattleBase(cam: Camera): (CFrame, number)
	local attrCF = cam:GetAttribute("BattleBaseCFrame")
	local attrFov = cam:GetAttribute("BattleBaseFov")
	local baseCF = if typeof(attrCF) == "CFrame" then attrCF else ((cutInState and cutInState.baseCF) or cam.CFrame)
	local baseFov = if typeof(attrFov) == "number" then attrFov else ((cutInState and cutInState.baseFov) or 50)
	return baseCF, baseFov
end

local function ensureCamDriver()
	if camDriverConn then
		return
	end
	camDriverConn = RunService.RenderStepped:Connect(function()
		if BattleCameraDirector.IsOverrideActive() then
			return
		end
		local cam = workspace.CurrentCamera
		if not cam or cam.CameraType ~= Enum.CameraType.Scriptable then
			shakeState = nil
			springShakeState = nil
			camTiltValue.Value = 0
			fovPunchValue.Value = 0
			if camDriverConn then
				camDriverConn:Disconnect()
				camDriverConn = nil
			end
			return
		end

		local baseCF, baseFov = getBattleBase(cam)
		local hasPose = cutInState ~= nil and cutInState.activePose == true
		local poseCF = if hasPose then camPoseValue.Value else baseCF
		local fovPunch = fovPunchValue.Value
		local hasFovPunch = math.abs(fovPunch) > 0.01
		local fov = (if hasPose then camFovValue.Value else baseFov) + fovPunch

		local tiltDeg = camTiltValue.Value
		local hasTilt = math.abs(tiltDeg) > 0.001
		local tiltCF = if hasTilt then CFrame.Angles(0, 0, math.rad(tiltDeg)) else CFrame.identity

		local jitterCF = CFrame.identity
		if shakeState then
			local elapsed = os.clock() - shakeState.t0
			if elapsed >= shakeState.dur then
				shakeState = nil
			else
				local k = shakeState.mag * (1 - elapsed / shakeState.dur)
				jitterCF = CFrame.new((math.random() - 0.5) * k, (math.random() - 0.5) * k, 0)
			end
		end
		if springShakeState then
			local elapsed = os.clock() - springShakeState.t0
			if elapsed >= springShakeState.dur then
				springShakeState = nil
			else
				local decay = math.exp(-springShakeState.damping * elapsed)
				local ox = math.sin(elapsed * springShakeState.freq + springShakeState.sx) * springShakeState.mag * decay
				local oy = math.cos(elapsed * springShakeState.freq * 1.18 + springShakeState.sy) * springShakeState.mag * 0.72 * decay
				local rz = math.sin(elapsed * springShakeState.freq * 0.85) * math.rad(springShakeState.rotDeg) * decay
				jitterCF = jitterCF * CFrame.new(ox, oy, 0) * CFrame.Angles(0, 0, rz)
			end
		end

		if not hasPose and not hasTilt and not hasFovPunch and not shakeState and not springShakeState then
			cam.CFrame = baseCF
			cam.FieldOfView = baseFov
			if camDriverConn then
				camDriverConn:Disconnect()
				camDriverConn = nil
			end
			return
		end

		cam.CFrame = poseCF * tiltCF * jitterCF
		cam.FieldOfView = math.clamp(fov, 32, 75)
	end)
end

local function lowQuality(): boolean
	local ok, level = pcall(function()
		return UserSettings():GetService("UserGameSettings").SavedQualityLevel.Value
	end)
	return ok and level ~= 0 and level <= 3
end

local function container(): Folder
	local f = workspace:FindFirstChild("BattleVfx")
	if not f then
		f = Instance.new("Folder")
		f.Name = "BattleVfx"
		f.Parent = workspace
	end
	return f
end

local function acquire(name: string): Model?
	local list = pool[name]
	local m = list and table.remove(list)
	if not m then
		local template = VFX:FindFirstChild(name)
		if not template then
			warn("Efeito nao encontrado em ReplicatedStorage/Vfx: " .. name)
			return nil
		end
		m = template:Clone()
		-- Normaliza brilho/emissao dos templates legados para manter nitidez anime em batalha sem estourar o Bloom
		for _, d in ipairs(m:GetDescendants()) do
			if d:IsA("ParticleEmitter") then
				d.Brightness = math.min(d.Brightness, 2.2)
				d.LightEmission = math.min(d.LightEmission, 0.72)
			elseif d:IsA("Beam") or d:IsA("Trail") then
				d.Brightness = math.min(d.Brightness, 2.2)
				d.LightEmission = math.min(d.LightEmission, 0.78)
			end
		end
	end
	m.Parent = container()
	active[m] = name
	return m
end

local function release(m: Model)
	local name = active[m]
	if not name then
		return
	end
	active[m] = nil
	for _, d in m:GetDescendants() do
		if d:IsA("BasePart") and d.Name ~= "Origin" and d.Name ~= "Hit" and d.Name ~= "Ground" then
			d.Transparency = 1
		elseif d:IsA("Decal") then
			d.Transparency = 1
		elseif d:IsA("PointLight") then
			d.Brightness = 0
		elseif d:IsA("Trail") or d:IsA("Beam") or d:IsA("ParticleEmitter") then
			d.Enabled = false
		elseif d:IsA("Sound") then
			d:Stop()
		end
	end
	m.Parent = nil
	pool[name] = pool[name] or {}
	table.insert(pool[name], m)
end

local function emit(part: Instance, emitterName: string, count: number)
	local e = part:FindFirstChild(emitterName, true)
	if e and e:IsA("ParticleEmitter") then
		e:Emit(if lowQuality() then math.max(1, math.floor(count / 2)) else count)
	end
end

local function tween(obj: Instance, time: number, props, style, dir)
	local t = TweenService:Create(obj, TweenInfo.new(time, style or Enum.EasingStyle.Quad, dir or Enum.EasingDirection.Out), props)
	t:Play()
	return t
end

-- Luz de impacto: sobe rapido e cai em 0,3 s (com teto contido para preservar a nitidez dos golpes)
local function pulseLight(light: PointLight?, peak: number, range: number?)
	if not light then
		return
	end
	local capped = math.min(peak or 2.0, 2.2)
	light.Range = range or 14
	light.Brightness = 0
	tween(light, 0.06, { Brightness = capped }).Completed:Once(function()
		tween(light, 0.3, { Brightness = 0 })
	end)
end

-- Tremor leve de camera, composto sem sobrescrever tweens de CutIn/retorno
local function shake(duration: number, magnitude: number)
	if lowQuality() then
		return
	end
	if BattleCameraDirector.IsOverrideActive() then
		return
	end
	if BattleCameraDirector.IsRaidMode() and not BattleCameraDirector.IsOverrideActive() then
		BattleCameraDirector.AddImpulse(math.clamp(magnitude * 0.85, 0.14, 0.95), nil)
		return
	end
	local cam = workspace.CurrentCamera
	if not cam or cam.CameraType ~= Enum.CameraType.Scriptable then
		return
	end
	shakeState = {
		t0 = os.clock(),
		dur = duration,
		mag = magnitude,
	}
	ensureCamDriver()
end

-- Tremor harmonico amortecido (mola 2a ordem: impacto anime sem ruido seco)
local function springShake(magnitude: number, duration: number?, freq: number?, damping: number?, rotDeg: number?)
	if lowQuality() then
		return
	end
	if BattleCameraDirector.IsOverrideActive() then
		return
	end
	if BattleCameraDirector.IsRaidMode() and not BattleCameraDirector.IsOverrideActive() then
		BattleCameraDirector.AddImpulse(math.clamp(magnitude * 0.90, 0.16, 1.05), nil)
		return
	end
	local cam = workspace.CurrentCamera
	if not cam or cam.CameraType ~= Enum.CameraType.Scriptable then
		return
	end
	springShakeState = {
		t0 = os.clock(),
		dur = duration or 0.34,
		mag = magnitude,
		freq = freq or 42,
		damping = damping or 10.5,
		rotDeg = rotDeg or (magnitude * 2.4),
		sx = math.random() * math.pi * 2,
		sy = math.random() * math.pi * 2,
	}
	ensureCamDriver()
end

-- Pulso rapido de FOV no impacto (ex.: -5 graus em 0.06s e volta em 0.24s)
local function fovPunch(deltaFov: number, inTime: number?, outTime: number?)
	if lowQuality() then
		return
	end
	if BattleCameraDirector.IsOverrideActive() then
		return
	end
	if BattleCameraDirector.IsRaidMode() and not BattleCameraDirector.IsOverrideActive() then
		BattleCameraDirector.AddImpulse(nil, deltaFov * 0.65)
		return
	end
	local cam = workspace.CurrentCamera
	if not cam or cam.CameraType ~= Enum.CameraType.Scriptable then
		return
	end
	for _, t in activeFovPunchTweens do
		t:Cancel()
	end
	table.clear(activeFovPunchTweens)
	ensureCamDriver()
	local t1 = tween(fovPunchValue, inTime or 0.055, { Value = deltaFov }, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
	table.insert(activeFovPunchTweens, t1)
	t1.Completed:Once(function()
		local t2 = tween(fovPunchValue, outTime or 0.24, { Value = 0 }, Enum.EasingStyle.Sine, Enum.EasingDirection.Out)
		table.insert(activeFovPunchTweens, t2)
	end)
end

local function rootOf(model: Model): BasePart?
	return model and (model:FindFirstChild("HumanoidRootPart") or model.PrimaryPart)
end

local function groundY(model: Model): number
	local root = rootOf(model)
	if not root then
		return 0
	end
	local hum = model:FindFirstChildOfClass("Humanoid")
	return root.Position.Y - root.Size.Y / 2 - (hum and hum.HipHeight or 2)
end

local function handPos(model: Model): Vector3
	if not model then
		return Vector3.zero
	end
	local solidArm = model:FindFirstChild("RightArm_Mesh")
	if solidArm and solidArm:IsA("BasePart") then
		return solidArm.CFrame:PointToWorldSpace(Vector3.new(0, -solidArm.Size.Y * 0.44, 0))
	end
	for _, d in ipairs(model:GetDescendants()) do
		if d.Name == "RightHand" and d:IsA("Bone") then
			return d.TransformedWorldCFrame.Position
		end
	end
	local hand = model:FindFirstChild("RightHand") or rootOf(model)
	return if hand then hand.Position else Vector3.zero
end

local function leftHandPos(model: Model): Vector3
	if not model then
		return Vector3.zero
	end
	local solidArm = model:FindFirstChild("LeftArm_Mesh")
	if solidArm and solidArm:IsA("BasePart") then
		return solidArm.CFrame:PointToWorldSpace(Vector3.new(0, -solidArm.Size.Y * 0.44, 0))
	end
	for _, d in ipairs(model:GetDescendants()) do
		if d.Name == "LeftHand" and d:IsA("Bone") then
			return d.TransformedWorldCFrame.Position
		end
	end
	local hand = model:FindFirstChild("LeftHand") or rootOf(model)
	return if hand then hand.Position else Vector3.zero
end

local function targetCenter(model: Model): Vector3
	local root = rootOf(model)
	return if root then root.Position + Vector3.new(0, 0.35, 0) else Vector3.zero
end

local function playSfx(parent: Instance, soundName: string)
	local s = parent and parent:FindFirstChild(soundName, true)
	if s and s:IsA("Sound") then
		s:Stop()
		s.TimePosition = 0
		s:Play()
	end
end

local function setDisc(part: BasePart, cf: CFrame, sizeXZ: number, decalTrans: number)
	part.CFrame = cf
	part.Size = Vector3.new(sizeXZ, 0.05, sizeXZ)
	part.Transparency = 1
	for _, d in part:GetChildren() do
		if d:IsA("Decal") then
			d.Transparency = decalTrans
		end
	end
end

local function tweenDisc(part: BasePart, duration: number, endSizeXZ: number, endTrans: number)
	tween(part, duration, { Size = Vector3.new(endSizeXZ, 0.05, endSizeXZ) })
	for _, d in part:GetChildren() do
		if d:IsA("Decal") then
			tween(d, duration, { Transparency = endTrans })
		end
	end
end

local function impactFrame(darkTime: number, brightTime: number)
	local cc = Instance.new("ColorCorrectionEffect")
	cc.Name = "TudoRoxoImpact"
	cc.Contrast = 0.65
	cc.Saturation = -0.85
	cc.Brightness = -0.22
	cc.Parent = Lighting
	Debris:AddItem(cc, darkTime + brightTime + 0.15)
	task.delay(darkTime, function()
		if not cc.Parent then
			return
		end
		cc.Brightness = 0.08
		cc.Contrast = 0.22
		cc.Saturation = 0.20
		tween(cc, brightTime, { Brightness = 0, Contrast = 0, Saturation = 0 }).Completed:Once(function()
			cc:Destroy()
		end)
	end)
end

-- Impact Frame 2D estilo anime (alto contraste com tom opcional + vinheta sutil de impacto)
local function animeImpactFrame(tint: Color3?, darkTime: number?, brightTime: number?, withFlashLines: boolean?)
	local dt = darkTime or 0.045
	local bt = brightTime or 0.20
	local cc = Instance.new("ColorCorrectionEffect")
	cc.Name = "AnimeImpactFrame"
	cc.Contrast = 0.72
	cc.Saturation = -0.82
	cc.Brightness = -0.20
	cc.TintColor = tint or Color3.fromRGB(255, 232, 244)
	cc.Parent = Lighting
	Debris:AddItem(cc, dt + bt + 0.15)

	if withFlashLines and not lowQuality() then
		local player = Players.LocalPlayer
		local pg = player and player:FindFirstChildOfClass("PlayerGui")
		if pg then
			local sg = Instance.new("ScreenGui")
			sg.Name = "AnimeImpactOverlay"
			sg.DisplayOrder = 16
			sg.IgnoreGuiInset = true
			sg.Parent = pg
			local flash = Instance.new("Frame")
			flash.Size = UDim2.fromScale(1, 1)
			flash.BackgroundColor3 = tint or Color3.fromRGB(255, 210, 235)
			flash.BackgroundTransparency = 0.72
			flash.BorderSizePixel = 0
			flash.Parent = sg
			tween(flash, dt + bt * 0.7, { BackgroundTransparency = 1 })
			Debris:AddItem(sg, dt + bt + 0.1)
		end
	end

	task.delay(dt, function()
		if not cc.Parent then
			return
		end
		cc.Brightness = 0.10
		cc.Contrast = 0.24
		cc.Saturation = 0.18
		tween(cc, bt, { Brightness = 0, Contrast = 0, Saturation = 0, TintColor = Color3.new(1, 1, 1) }).Completed:Once(function()
			cc:Destroy()
		end)
	end)
end

local function clearCutIn()
	for _, t in activeTweens do
		t:Cancel()
	end
	table.clear(activeTweens)
	for _, t in activeTiltTweens do
		t:Cancel()
	end
	table.clear(activeTiltTweens)
	for _, t in activeFovPunchTweens do
		t:Cancel()
	end
	table.clear(activeFovPunchTweens)
	camTiltValue.Value = 0
	fovPunchValue.Value = 0
	shakeState = nil
	springShakeState = nil
	if camDriverConn then
		camDriverConn:Disconnect()
		camDriverConn = nil
	end
	local cam = workspace.CurrentCamera
	if cutInState then
		if cutInState.banner and cutInState.banner.Parent then
			cutInState.banner:Destroy()
		end
		if not cutInState.customCamera and cam and cam.CameraType == Enum.CameraType.Scriptable then
			local baseCF, baseFov = getBattleBase(cam)
			cam.CFrame = baseCF
			cam.FieldOfView = baseFov
		end
		cutInState = nil
	elseif cam and cam.CameraType == Enum.CameraType.Scriptable then
		local attrCF = cam:GetAttribute("BattleBaseCFrame")
		if typeof(attrCF) == "CFrame" then
			cam.CFrame = attrCF
			cam.FieldOfView = cam:GetAttribute("BattleBaseFov") or 50
		end
	end
end

-- GDD Sec 5: Tecnica assinatura de Epico/Lendario tem aproximacao de camera e nome do golpe na tela
local PT_UPPER = {
	["\u{e1}"] = "\u{c1}", ["\u{e0}"] = "\u{c0}", ["\u{e2}"] = "\u{c2}", ["\u{e3}"] = "\u{c3}",
	["\u{e9}"] = "\u{c9}", ["\u{ea}"] = "\u{ca}", ["\u{ed}"] = "\u{cd}",
	["\u{f3}"] = "\u{d3}", ["\u{f4}"] = "\u{d4}", ["\u{f5}"] = "\u{d5}",
	["\u{fa}"] = "\u{da}", ["\u{e7}"] = "\u{c7}",
}
local function upperPt(s: string): string
	local out = string.upper(s)
	for lo, hi in pairs(PT_UPPER) do
		out = string.gsub(out, lo, hi)
	end
	return out
end

local function playCutIn(move, attacker: Model, timing)
	clearCutIn()
	local state = {}
	cutInState = state

	-- Faixa com o nome do golpe na tela
	local player = Players.LocalPlayer
	local pg = player and player:FindFirstChildOfClass("PlayerGui")
	if pg then
		local sg = Instance.new("ScreenGui")
		sg.Name = "SignatureMoveBanner"
		sg.DisplayOrder = 18
		sg.IgnoreGuiInset = true
		sg.Parent = pg
		state.banner = sg

		local pal = move.CutInColors or {}
		local towerHudActive = false
		local bGui = pg:FindFirstChild("BattleGui")
		local rHud = bGui and bGui:FindFirstChild("TowerRunHud", true)
		if rHud and rHud:IsA("GuiObject") and rHud.Visible then
			towerHudActive = true
		end
		local bannerY = if towerHudActive and (move.CutInBannerY or 0.23) < 0.5 then 0.82 else (move.CutInBannerY or 0.23)
		local bar = Instance.new("Frame")
		bar.Size = UDim2.fromScale(0.35, 0.082)
		bar.Position = UDim2.fromScale(0.5, bannerY)
		bar.AnchorPoint = Vector2.new(0.5, 0.5)
		bar.BackgroundColor3 = pal.Bg or Color3.fromRGB(36, 14, 72)
		bar.BackgroundTransparency = 0.04
		bar.Parent = sg
		local cr = Instance.new("UICorner")
		cr.CornerRadius = UDim.new(0.35, 0)
		cr.Parent = bar
		local st = Instance.new("UIStroke")
		st.Color = pal.Stroke or Color3.fromRGB(205, 110, 255)
		st.Thickness = 3
		st.Parent = bar
		local gr = Instance.new("UIGradient")
		gr.Color = ColorSequence.new(pal.Grad1 or Color3.fromRGB(95, 25, 175), pal.Grad2 or Color3.fromRGB(32, 10, 64))
		gr.Parent = bar

		local lbl = Instance.new("TextLabel")
		lbl.Size = UDim2.fromScale(0.92, 0.8)
		lbl.Position = UDim2.fromScale(0.04, 0.1)
		lbl.BackgroundTransparency = 1
		lbl.Font = Enum.Font.FredokaOne
		lbl.TextScaled = true
		lbl.Text = upperPt(move.Name) .. "!"
		lbl.TextColor3 = pal.Text or Color3.fromRGB(255, 224, 110)
		lbl.Parent = bar
		local ts = Instance.new("UIStroke")
		ts.Color = pal.TextStroke or Color3.fromRGB(26, 12, 50)
		ts.Thickness = 3
		ts.Parent = lbl

		local sc = Instance.new("UIScale")
		sc.Scale = 0.35
		sc.Parent = bar
		tween(sc, 0.22, { Scale = 1 }, Enum.EasingStyle.Back, Enum.EasingDirection.Out)

		local hold = math.max(1.0, (timing and timing.Impact or 1.45) - 0.05)
		task.delay(hold, function()
			if state.banner ~= sg or not sg.Parent then
				return
			end
			tween(sc, 0.22, { Scale = 0.7 }, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
			tween(bar, 0.22, { BackgroundTransparency = 1 })
			tween(st, 0.22, { Transparency = 1 })
			tween(lbl, 0.22, { TextTransparency = 1 })
			tween(ts, 0.22, { Transparency = 1 }).Completed:Once(function()
				if sg.Parent then
					sg:Destroy()
				end
			end)
		end)
	end

	-- Se o golpe possui direcao de camera cinematografica dedicada (ex.: Sukuna) ou esta em Raid (onde a camera fica
	-- atras dos aliados, salvo golpes especiais via BattleCameraDirector), exibe apenas a faixa sem sequestrar a camera.
	if move.CustomCinematicCamera or move.SpecialCamera or BattleCameraDirector.IsRaidMode() then
		state.customCamera = true
		return
	end

	-- Aproximacao temporaria de camera na batalha (sempre referenciada na camera base da arena)
	local cam = workspace.CurrentCamera
	local root = rootOf(attacker)
	if cam and root and cam.CameraType == Enum.CameraType.Scriptable and not lowQuality() then
		local baseCF, baseFov = getBattleBase(cam)
		state.baseCF = baseCF
		state.baseFov = baseFov
		state.activePose = true
		camPoseValue.Value = baseCF
		camFovValue.Value = baseFov
		ensureCamDriver()

		local focus = root.Position + Vector3.new(0, move.CutInFocusY or 1.3, 0)
		local closerPos = baseCF.Position:Lerp(focus, if move.CutInFov then 0.14 else 0.24) + baseCF.RightVector * 1.3 + Vector3.new(0, 0.4, 0)
		local zoomCF = CFrame.lookAt(closerPos, focus + (baseCF.LookVector * 3))

		local relT = (timing and timing.Release) or 0.95
		local impT = (timing and timing.Impact) or 1.45
		local inTime = math.min(0.42, math.max(0.22, relT * 0.55))
		local t1 = tween(camPoseValue, inTime, { Value = zoomCF }, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
		local tf1 = tween(camFovValue, inTime, { Value = move.CutInFov or 40 }, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
		table.insert(activeTweens, t1)
		table.insert(activeTweens, tf1)

		local backAt = math.max(inTime + 0.15, relT - 0.05)
		local backDur = math.max(0.26, impT - backAt + 0.08)
		task.delay(backAt, function()
			if cutInState ~= state or cam.CameraType ~= Enum.CameraType.Scriptable then
				return
			end
			local t2 = tween(camPoseValue, backDur, { Value = baseCF }, Enum.EasingStyle.Quad, Enum.EasingDirection.InOut)
			local tf2 = tween(camFovValue, backDur, { Value = baseFov }, Enum.EasingStyle.Quad, Enum.EasingDirection.InOut)
			table.insert(activeTweens, t2)
			table.insert(activeTweens, tf2)
			t2.Completed:Once(function()
				if cutInState == state then
					state.activePose = false
					camPoseValue.Value = baseCF
					camFovValue.Value = baseFov
				end
			end)
		end)
	end
end

-- o modelo ainda esta no mundo? (pode sumir no meio do efeito: troca, desmaio, fim da batalha)
local function alive(model: Model?): boolean
	return model ~= nil and model.Parent ~= nil and rootOf(model) ~= nil
end

local function flat(v: Vector3): Vector3
	return Vector3.new(v.X, 0, v.Z)
end

local function hitAllTargets(ctx: any, opts: { Heavy: boolean?, Crit: boolean?, Color: Color3? })
	local list = ctx.targets
	if list and #list > 0 then
		for _, tm in ipairs(list) do
			if alive(tm) and tm ~= ctx.attacker then
				ImpactJuice.PlayHitReaction(tm, ctx.attacker, opts)
			end
		end
	elseif alive(ctx.target) and ctx.target ~= ctx.attacker then
		ImpactJuice.PlayHitReaction(ctx.target, ctx.attacker, opts)
	end
end

--------------------------------------------------------------------
-- Roteiros dos efeitos
--------------------------------------------------------------------
local HANDLERS = {}

-- Arranhao (Neutro): flash na mao, 3 riscos de garra no alvo, poeira + SlashCrescent e SFX
HANDLERS.Arranhao = {
	Charge = function(ctx)
		ctx.fx.Origin.CFrame = CFrame.new(handPos(ctx.attacker))
		VfxAssets.PlayElementalSfx(ctx.fx.Origin, "Blade", "Charge", 0.9)
		emit(ctx.fx.Origin, "Flash", 12)
	end,
	Impact = function(ctx)
		local worldVfx = container()
		local cWarm = Color3.fromRGB(255, 224, 165)
		local tr = rootOf(ctx.target)
		local look = CFrame.lookAt(tr.Position, flat(rootOf(ctx.attacker).Position) + Vector3.new(0, tr.Position.Y, 0))
		ctx.fx.Hit.CFrame = look
		VfxAssets.PlayElementalSfx(ctx.fx.Hit, "Blade", "Impact", 1.05)
		hitAllTargets(ctx, { Color = cWarm })
		MeshVfx.SpawnAnimatedMesh(worldVfx, "SlashCrescent", look * CFrame.Angles(0, 0, math.rad(35)), {
			Color = cWarm, Color2 = Color3.new(1, 1, 1), ScaleStart = Vector3.new(1.8, 1.2, 1.8), ScaleEnd = Vector3.new(6.8, 1.8, 6.8), SpinRate = Vector3.new(0, 12, 0), Duration = 0.24,
		})
		MeshVfx.EmitFlipbook(worldVfx, tr.Position, "SlashArc4x4", {
			Color1 = Color3.new(1, 1, 1), Color2 = cWarm, Count = 6, SizeStart = 2.0, SizeEnd = 4.5, Life = 0.28, Brightness = 4.4,
		})
		MeshVfx.EmitFlipbook(worldVfx, tr.Position, "ImpactStar4x4", {
			Color1 = Color3.new(1, 1, 1), Color2 = Color3.fromRGB(255, 180, 95), Count = 6, SizeStart = 1.6, SizeEnd = 3.8, Life = 0.26, Brightness = 4.2,
		})
		emit(ctx.fx.Hit, "Dust", 18)
		emit(ctx.fx.Hit, "Shards", 26)
		pulseLight(ctx.fx.Hit:FindFirstChild("Light"), 3.6, 13)
		for i = 1, 3 do
			local claw = ctx.fx["Claw" .. i]
			local off = (i - 2) * 0.7
			claw.CFrame = look * CFrame.new(off, 0.3, -1.2) * CFrame.Angles(0, 0, math.rad(35))
			claw.Size = Vector3.new(0.18, 0.2, 0.08)
			claw.Transparency = 0
			tween(claw, 0.08, { Size = Vector3.new(0.18, 3.6, 0.08) })
			task.delay(0.12, function()
				tween(claw, 0.25, { Transparency = 1, Size = Vector3.new(0.05, 4, 0.05) })
			end)
		end
		shake(0.15, 0.25)
	end,
	Duration = 1.0,
}

-- Semente Toxica (Natureza): brilho na mao, semente voa em arco com rastro, esporos, explosao toxica e SFX
HANDLERS.SementeToxica = {
	Charge = function(ctx)
		local p = handPos(ctx.attacker)
		ctx.fx.Origin.CFrame = CFrame.new(p)
		VfxAssets.PlayElementalSfx(ctx.fx.Origin, "Heal", "Charge", 0.9)
		MeshVfx.EmitFlipbook(container(), p, "EnergyPulse4x4", {
			Color1 = Color3.fromRGB(165, 255, 118), Color2 = Color3.fromRGB(132, 68, 210), Count = 5, SizeStart = 1.1, SizeEnd = 2.6, Life = 0.32, Brightness = 4.0,
		})
		emit(ctx.fx.Origin, "Glow", 14)
	end,
	Release = function(ctx)
		local seed = ctx.fx.Seed
		local from = handPos(ctx.attacker)
		local to = rootOf(ctx.target).Position
		local flight = math.max(0.12, (ctx.timing.Impact or 0.6) - (ctx.timing.Release or 0.38))
		seed.CFrame = CFrame.new(from)
		seed.Transparency = 0
		seed.Trail.Enabled = true
		VfxAssets.PlayElementalSfx(seed, "Wind", "Release", 0.95)
		local t0 = os.clock()
		local conn
		conn = RunService.RenderStepped:Connect(function()
			local a = math.clamp((os.clock() - t0) / flight, 0, 1)
			local p = from:Lerp(to, a) + Vector3.new(0, math.sin(a * math.pi) * 2.5, 0)
			seed.CFrame = CFrame.new(p) * CFrame.Angles(a * 8, a * 5, 0)
			if a >= 1 then
				conn:Disconnect()
			end
		end)
	end,
	Impact = function(ctx)
		local worldVfx = container()
		local cTox = Color3.fromRGB(132, 238, 92)
		local cPurp = Color3.fromRGB(168, 72, 224)
		local seed = ctx.fx.Seed
		seed.Transparency = 1
		task.delay(0.25, function()
			seed.Trail.Enabled = false
		end)
		local pos = rootOf(ctx.target).Position
		ctx.fx.Hit.CFrame = CFrame.new(pos)
		VfxAssets.PlayElementalSfx(ctx.fx.Hit, "Dark", "Impact", 1.05)
		hitAllTargets(ctx, { Color = cTox })
		MeshVfx.SpawnAnimatedMesh(worldVfx, "ShockDome", CFrame.new(pos), {
			Color = cTox, Color2 = cPurp, ScaleStart = Vector3.new(1.4, 1.4, 1.4), ScaleEnd = Vector3.new(8.2, 6.8, 8.2), Duration = 0.38,
		})
		MeshVfx.EmitFlipbook(worldVfx, pos, "Explosion4x4", {
			Color1 = cTox, Color2 = cPurp, Count = 7, SizeStart = 2.2, SizeEnd = 5.4, SpeedMin = 3, SpeedMax = 12, Life = 0.44, Brightness = 4.2,
		})
		MeshVfx.EmitFlipbook(worldVfx, pos, "Smoke4x4", {
			Color1 = cPurp, Color2 = Color3.fromRGB(58, 98, 42), Count = 8, SizeStart = 2.0, SizeEnd = 5.0, Life = 0.56, Brightness = 1.8, LightEmission = 0.3,
		})
		emit(ctx.fx.Hit, "Core", 4)
		emit(ctx.fx.Hit, "Spores", 34)
		emit(ctx.fx.Hit, "Leaves", 26)
		pulseLight(ctx.fx.Hit:FindFirstChild("Light"), 3.6, 14)
		shake(0.15, 0.18)
	end,
	Duration = 1.4,
}

-- Casca de Carvalho (suporte): folhas girando para dentro, AuraShell protetora e SFX
HANDLERS.CascaDeCarvalho = {
	Charge = function(ctx)
		ctx.fx.Origin.CFrame = CFrame.new(rootOf(ctx.attacker).Position)
		VfxAssets.PlayElementalSfx(ctx.fx.Origin, "Buff", "Charge", 0.95)
		emit(ctx.fx.Origin, "Swirl", 26)
	end,
	Release = function(ctx)
		local worldVfx = container()
		local cLeaf = Color3.fromRGB(110, 232, 118)
		local cBark = Color3.fromRGB(218, 178, 102)
		local aRoot = rootOf(ctx.attacker)
		local base = Vector3.new(aRoot.Position.X, groundY(ctx.attacker) + 0.2, aRoot.Position.Z)
		ctx.fx.Origin.CFrame = CFrame.new(base)
		VfxAssets.PlayElementalSfx(ctx.fx.Origin, "Buff", "Release", 1.05)
		MeshVfx.SpawnAnimatedMesh(worldVfx, "AuraShell", CFrame.new(aRoot.Position + Vector3.new(0, 0.4, 0)), {
			Color = cLeaf, Color2 = cBark, ScaleStart = Vector3.new(2.2, 2.8, 2.2), ScaleEnd = Vector3.new(6.4, 7.6, 6.4), SpinRate = Vector3.new(0, 6, 0), Duration = 0.58, StartTrans = 0.22, EndTrans = 1,
		})
		MeshVfx.SpawnAnimatedMesh(worldVfx, "ImpactRing", CFrame.new(base + Vector3.new(0, 0.2, 0)), {
			Color = cLeaf, Color2 = cBark, ScaleStart = Vector3.new(1.6, 0.5, 1.6), ScaleEnd = Vector3.new(8.2, 1.2, 8.2), Duration = 0.46,
		})
		MeshVfx.EmitFlipbook(worldVfx, aRoot.Position, "EnergyPulse4x4", {
			Color1 = Color3.new(1, 1, 1), Color2 = cLeaf, Count = 6, SizeStart = 2.0, SizeEnd = 4.6, Life = 0.44, Brightness = 4.0,
		})
		emit(ctx.fx.Origin, "Rise", 42)
		for i, name in { "Ring", "Ring2" } do
			local ring = ctx.fx[name]
			ring.CFrame = CFrame.new(base) * CFrame.Angles(0, 0, math.rad(90))
			ring.Size = Vector3.new(0.15, 2.5, 2.5)
			ring.Transparency = 0.35
			local delayT = (i - 1) * 0.12
			task.delay(delayT, function()
				tween(ring, 0.6, { Size = Vector3.new(0.15, 5.5, 5.5), Transparency = 1, CFrame = CFrame.new(base + Vector3.new(0, 4.5, 0)) * CFrame.Angles(0, 0, math.rad(90)) }, Enum.EasingStyle.Sine)
			end)
		end
	end,
	Duration = 1.2,
}

-- Gaiola de Espinhos (tecnica assinatura): semente brilhando na mao, cravada no chao,
-- onda de brotos ate o alvo e espinhos subindo em espiral + cratera + impacto + SFX elemental
HANDLERS.GaiolaDeEspinhos = {
	Charge = function(ctx)
		local fx = ctx.fx
		local worldVfx = container()
		local cGreen = Color3.fromRGB(108, 242, 128)
		local seed = fx.SeedGlow
		seed.Size = Vector3.new(0.2, 0.2, 0.2)
		seed.Transparency = 0
		tween(seed, 0.45, { Size = Vector3.new(1.1, 1.1, 1.1) }, Enum.EasingStyle.Back)
		VfxAssets.PlayElementalSfx(fx.Origin, "Earth", "Charge", 1.1)
		ImpactJuice.PlayArenaDarken(1.35, Color3.fromRGB(24, 118, 48), 0.42)
		pulseLight(fx.Origin:FindFirstChild("HandLight"), 3.4, 12)
		MeshVfx.EmitFlipbook(worldVfx, handPos(ctx.attacker) + Vector3.new(0, 0.6, 0), "EnergyPulse4x4", {
			Color1 = Color3.new(1, 1, 1), Color2 = cGreen, Count = 6, SizeStart = 1.4, SizeEnd = 3.4, Life = 0.42, Brightness = 4.4,
		})
		local t0 = os.clock()
		ctx.follow = RunService.RenderStepped:Connect(function()
			if not alive(ctx.attacker) then
				ctx.follow:Disconnect()
				ctx.follow = nil
				return
			end
			local p = handPos(ctx.attacker) + Vector3.new(0, 0.6, 0)
			seed.CFrame = CFrame.new(p) * CFrame.Angles(0, (os.clock() - t0) * 6, 0)
			fx.Origin.CFrame = CFrame.new(p)
		end)
		emit(fx.Origin, "Gather", 18)
		task.delay(0.25, function()
			if not ctx.alive then return end
			emit(fx.Origin, "Gather", 16)
		end)
	end,
	Release = function(ctx)
		local fx = ctx.fx
		local worldVfx = container()
		if ctx.follow then
			ctx.follow:Disconnect()
			ctx.follow = nil
		end
		fx.SeedGlow.Transparency = 1
		local aRoot, tRoot = rootOf(ctx.attacker), rootOf(ctx.target)
		local gy = groundY(ctx.attacker)
		local from = Vector3.new(aRoot.Position.X, gy, aRoot.Position.Z)
		local to = Vector3.new(tRoot.Position.X, groundY(ctx.target), tRoot.Position.Z)
		local dir = (flat(to) - flat(from)).Unit
		from += dir * 1.5
		fx.Ground.CFrame = CFrame.new(from)
		VfxAssets.PlayElementalSfx(fx.Ground, "Earth", "Release", 1.15)
		MeshVfx.SpawnGroundImpact(worldVfx, from, { Radius = 4.4, RockCount = 6, Duration = 0.9, DustColor = Color3.fromRGB(132, 224, 128) })
		emit(fx.Ground, "Crack", 18)
		local ring = fx.GroundRing
		ring.CFrame = CFrame.new(from + Vector3.new(0, 0.1, 0)) * CFrame.Angles(0, 0, math.rad(90))
		ring.Size = Vector3.new(0.12, 1, 1)
		ring.Transparency = 0.1
		tween(ring, 0.35, { Size = Vector3.new(0.12, 6, 6), Transparency = 1 })
		local sprouts = {}
		for i = 1, 5 do
			table.insert(sprouts, fx.Thorns["Sprout" .. i])
		end
		local travel = math.max(0.15, (ctx.timing.Impact or 1.05) - (ctx.timing.Release or 0.72) - 0.05)
		for i, s in sprouts do
			local p = from:Lerp(to - dir * 2.5, i / (#sprouts + 0.5))
			local up = CFrame.new(p) * CFrame.Angles(0, math.random() * 6.28, math.rad(math.random(-15, 15)))
			task.delay(travel * (i - 1) / #sprouts, function()
				if not ctx.alive then
					return
				end
				for _, part in s:GetChildren() do
					part.Transparency = 0
				end
				s:PivotTo(up * CFrame.new(0, -2, 0))
				local v = Instance.new("CFrameValue")
				v.Value = up * CFrame.new(0, -2, 0)
				v.Changed:Connect(function(cf)
					s:PivotTo(cf)
				end)
				tween(v, 0.1, { Value = up })
				task.delay(0.22, function()
					tween(v, 0.25, { Value = up * CFrame.new(0, -2, 0) }, Enum.EasingStyle.Quad, Enum.EasingDirection.In).Completed:Once(function()
						for _, part in s:GetChildren() do
							part.Transparency = 1
						end
						v:Destroy()
					end)
				end)
			end)
		end
		shake(0.12, 0.18)
	end,
	Impact = function(ctx)
		local fx = ctx.fx
		local worldVfx = container()
		local cGreen = Color3.fromRGB(112, 245, 134)
		local tRoot = rootOf(ctx.target)
		local center = Vector3.new(tRoot.Position.X, groundY(ctx.target), tRoot.Position.Z)
		fx.Hit.CFrame = CFrame.new(center + Vector3.new(0, 2.5, 0))
		VfxAssets.PlayElementalSfx(fx.Hit, "Earth", "Impact", 1.25)
		ImpactJuice.PlayImpactFrame("Special", cGreen)
		hitAllTargets(ctx, { Heavy = true, Color = cGreen })

		MeshVfx.SpawnGroundImpact(worldVfx, center, { Radius = 8.4, RockCount = 12, Duration = 1.35, DustColor = cGreen })
		MeshVfx.SpawnAnimatedMesh(worldVfx, "ShockDome", CFrame.new(center + Vector3.new(0, 1.0, 0)), {
			Color = cGreen, Color2 = Color3.new(1, 1, 1), ScaleStart = Vector3.new(2.2, 2.0, 2.2), ScaleEnd = Vector3.new(13.0, 10.5, 13.0), Duration = 0.44,
		})
		MeshVfx.EmitFlipbook(worldVfx, center + Vector3.new(0, 2.2, 0), "PetalSwirl4x4", {
			Color1 = Color3.fromRGB(190, 255, 180), Color2 = cGreen, Count = 12, SizeStart = 2.4, SizeEnd = 6.0, SpeedMin = 4, SpeedMax = 14, Life = 0.52, Brightness = 4.4,
		})

		emit(fx.Hit, "Core", 4)
		emit(fx.Hit, "Leaves", 44)
		emit(fx.Hit, "Pollen", 40)
		pulseLight(fx.Hit:FindFirstChild("HitLight"), 4.0, 18)
		shake(0.18, 0.40)
		for i = 1, 8 do
			local thorn = fx.Thorns["Thorn" .. i]
			local ang = (i / 8) * math.pi * 2
			local radius = 2.6
			local pos = center + Vector3.new(math.cos(ang) * radius, 0, math.sin(ang) * radius)
			local facing = CFrame.lookAt(pos, Vector3.new(center.X, pos.Y, center.Z)) * CFrame.Angles(0, math.pi / 2, 0)
			local function at(lean, depth)
				return facing * CFrame.new(0, -depth, 0) * CFrame.Angles(0, 0, math.rad(-lean))
			end
			for _, part in thorn:GetChildren() do
				part.Transparency = 0
			end
			local v = Instance.new("CFrameValue")
			v.Value = at(10, 6)
			thorn:PivotTo(v.Value)
			v.Changed:Connect(function(cf)
				thorn:PivotTo(cf)
			end)
			local d = (i - 1) * 0.025
			task.delay(d, function()
				tween(v, 0.16, { Value = at(18, 0) }, Enum.EasingStyle.Back)
			end)
			task.delay(d + 0.22, function()
				tween(v, 0.18, { Value = at(38, 0) }, Enum.EasingStyle.Quad)
			end)
			task.delay(0.95, function()
				tween(v, 0.4, { Value = at(30, 6) }, Enum.EasingStyle.Quad, Enum.EasingDirection.In).Completed:Once(function()
					for _, part in thorn:GetChildren() do
						part.Transparency = 1
					end
					v:Destroy()
				end)
			end)
		end
	end,
	Duration = 2.2,
}

-- Atracao (Setero, Azul): esfera gravitacional azul na mao que puxa e implode no alvo com raios e cratera!
HANDLERS.Atracao = {
	Charge = function(ctx)
		local fx = ctx.fx
		local worldVfx = container()
		local cBlue = Color3.fromRGB(68, 178, 255)
		playSfx(fx.Origin, "ChargeSfx")
		VfxAssets.PlayElementalSfx(fx.Origin, "Ki", "Charge", 1.1)
		ImpactJuice.PlayArenaDarken(1.15, Color3.fromRGB(22, 92, 235), 0.42)
		local p = handPos(ctx.attacker)
		fx.Origin.CFrame = CFrame.new(p)
		fx.Orb.Size = Vector3.new(0.2, 0.2, 0.2)
		fx.Orb.Transparency = 0.05
		fx.OrbShell.Size = Vector3.new(0.35, 0.35, 0.35)
		fx.OrbShell.Transparency = 0.35
		tween(fx.Orb, 0.28, { Size = Vector3.new(1.2, 1.2, 1.2) }, Enum.EasingStyle.Back)
		tween(fx.OrbShell, 0.28, { Size = Vector3.new(1.9, 1.9, 1.9) }, Enum.EasingStyle.Back)
		setDisc(fx.VortexRing, CFrame.new(p), 2.2, 0.15)
		MeshVfx.SpawnAnimatedMesh(worldVfx, "AuraShell", CFrame.new(p), {
			Color = cBlue, Color2 = Color3.new(1, 1, 1), ScaleStart = Vector3.new(2.8, 2.8, 2.8), ScaleEnd = Vector3.new(0.9, 0.9, 0.9), SpinRate = Vector3.new(4, 12, 0), Duration = 0.34, StartTrans = 0.25, EndTrans = 0.9,
		})
		MeshVfx.SpawnLightning(worldVfx, p + Vector3.new(2.4, 1.4, 0), p, Color3.new(1, 1, 1), cBlue, { Count = 2, Thickness = 0.11, Duration = 0.24 })
		emit(fx.Origin, "Gather", 22)
		emit(fx.Origin, "Streaks", 16)
		tween(fx.Origin:FindFirstChild("HandLight"), 0.15, { Brightness = 4.0 })
		local spin = 0
		ctx.follow = RunService.RenderStepped:Connect(function(dt)
			if not ctx.alive or not alive(ctx.attacker) then
				return
			end
			spin += dt * 9
			local hp = handPos(ctx.attacker)
			fx.Origin.CFrame = CFrame.new(hp)
			fx.Orb.Position = hp
			fx.OrbShell.Position = hp
			fx.VortexRing.CFrame = CFrame.new(hp) * CFrame.Angles(0.35, spin, 0.15)
		end)
	end,
	Release = function(ctx)
		local fx = ctx.fx
		local worldVfx = container()
		local cBlue = Color3.fromRGB(68, 178, 255)
		if ctx.follow then
			ctx.follow:Disconnect()
			ctx.follow = nil
		end
		playSfx(fx.Hit, "ReleaseSfx")
		VfxAssets.PlayElementalSfx(fx.Hit, "Ki", "Release", 1.1)
		tween(fx.Origin:FindFirstChild("HandLight"), 0.15, { Brightness = 0 })
		local startPos = handPos(ctx.attacker)
		local endPos = targetCenter(ctx.target)
		local travel = math.max(0.18, (ctx.timing.Impact or 0.90) - (ctx.timing.Release or 0.55) - 0.02)
		fx.Orb.CFrame = CFrame.lookAt(startPos, endPos)
		fx.OrbShell.CFrame = fx.Orb.CFrame
		fx.Orb.OrbTrail.Enabled = true
		emit(fx.Orb, "OrbSparks", 18)
		MeshVfx.SpawnLightning(worldVfx, startPos, endPos, Color3.new(1, 1, 1), cBlue, { Count = 2, Thickness = 0.14, Duration = travel })
		local t0 = os.clock()
		ctx.follow = RunService.RenderStepped:Connect(function()
			local a = math.clamp((os.clock() - t0) / travel, 0, 1)
			local eased = a * a
			local pos = startPos:Lerp(endPos, eased)
			fx.Orb.Position = pos
			fx.OrbShell.Position = pos
			fx.VortexRing.CFrame = CFrame.new(pos) * CFrame.Angles(0.6, a * 10, 0.2)
			if a >= 1 and ctx.follow then
				ctx.follow:Disconnect()
				ctx.follow = nil
			end
		end)
	end,
	Impact = function(ctx)
		local fx = ctx.fx
		local worldVfx = container()
		local cBlue = Color3.fromRGB(76, 188, 255)
		if ctx.follow then
			ctx.follow:Disconnect()
			ctx.follow = nil
		end
		local hitPos = targetCenter(ctx.target)
		local tRoot = rootOf(ctx.target)
		local floorHit = Vector3.new(tRoot.Position.X, groundY(ctx.target) + 0.08, tRoot.Position.Z)
		fx.Orb.OrbTrail.Enabled = false
		tween(fx.Orb, 0.10, { Size = Vector3.new(2.2, 2.2, 2.2), Transparency = 1 })
		tween(fx.OrbShell, 0.10, { Size = Vector3.new(3.0, 3.0, 3.0), Transparency = 1 })
		tweenDisc(fx.VortexRing, 0.12, 4.0, 1)

		fx.Hit.CFrame = CFrame.new(hitPos)
		playSfx(fx.Hit, "ImpactSfx")
		VfxAssets.PlayElementalSfx(fx.Hit, "Shatter", "Impact", 1.2)
		ImpactJuice.PlayImpactFrame("Special", cBlue)
		hitAllTargets(ctx, { Heavy = true, Color = cBlue })

		MeshVfx.SpawnAnimatedMesh(worldVfx, "WindVortex", CFrame.new(hitPos), {
			Color = cBlue, Color2 = Color3.new(1, 1, 1), ScaleStart = Vector3.new(8.5, 6.5, 8.5), ScaleEnd = Vector3.new(1.8, 2.2, 1.8), SpinRate = Vector3.new(0, 16, 0), Duration = 0.22, StartTrans = 0.25, EndTrans = 0.9,
		})
		MeshVfx.SpawnAnimatedMesh(worldVfx, "ShockDome", CFrame.new(hitPos), {
			Color = cBlue, Color2 = Color3.new(1, 1, 1), ScaleStart = Vector3.new(1.8, 1.8, 1.8), ScaleEnd = Vector3.new(12.0, 9.6, 12.0), Duration = 0.40,
		})
		MeshVfx.EmitFlipbook(worldVfx, hitPos, "Explosion4x4", {
			Color1 = Color3.new(1, 1, 1), Color2 = cBlue, Count = 8, SizeStart = 2.6, SizeEnd = 6.8, SpeedMin = 4, SpeedMax = 14, Life = 0.42, Brightness = 4.8,
		})
		MeshVfx.SpawnGroundImpact(worldVfx, floorHit, { Radius = 7.6, RockCount = 10, Duration = 1.25, DustColor = cBlue })

		emit(fx.Hit, "PullDebris", 30)
		task.delay(0.06, function()
			if not ctx.alive then
				return
			end
			emit(fx.Hit, "Core", 5)
			emit(fx.Hit, "Puffs", 26)
		end)
		setDisc(fx.ShockRing, CFrame.new(hitPos) * CFrame.Angles(0.25, 0, -0.15), 1.4, 0.05)
		tweenDisc(fx.ShockRing, 0.34, 9.5, 1)
		pulseLight(fx.Hit:FindFirstChild("HitLight"), 4.0, 20)
		shake(0.18, 0.40)
	end,
	Duration = 1.5,
}

-- Tudo Roxo / Vazio Roxo (Setero - Gojo Satoru, Lendario assinatura):
-- Delegado ao motor AAA de 5 fases ReplicatedStorage/HollowPurple/HollowPurpleVFX
HANDLERS.TudoRoxo = {
	Charge = function(ctx)
		local fx = ctx.fx
		-- Esconde as pecas antigas do pool legado e usa 100% o novo sistema HollowPurpleVFX de 5 fases!
		for _, d in ipairs(fx:GetDescendants()) do
			if d:IsA("BasePart") then
				d.Transparency = 1
			elseif d:IsA("Beam") or d:IsA("Trail") or d:IsA("ParticleEmitter") then
				d.Enabled = false
			elseif d:IsA("Decal") then
				d.Transparency = 1
			end
		end
		playSfx(fx.Origin, "ChargeSfx")

		local hpFolder = ReplicatedStorage:FindFirstChild("HollowPurple")
		local hpModule = hpFolder and hpFolder:FindFirstChild("HollowPurpleVFX")
		if hpModule and hpModule:IsA("ModuleScript") then
			local ok, hpVfx = pcall(require, hpModule)
			if ok and hpVfx and typeof(hpVfx.PlayBattleUltimate) == "function" then
				ctx.hpHandle = hpVfx.PlayBattleUltimate(
					ctx.attacker,
					ctx.target,
					ctx.targets,
					(ctx.timing and ctx.timing.Impact) or 2.15
				)
			end
		end
	end,
	Release = function(ctx)
		local fx = ctx.fx
		playSfx(fx.Origin, "ReleaseSfx")
	end,
	Impact = function(ctx)
		local fx = ctx.fx
		local hitPos = targetCenter(ctx.target)
		fx.Hit.CFrame = CFrame.new(hitPos)
		CombatAnimator.Hitstop(ctx.attacker, 0.065)
		playSfx(fx.Hit, "ImpactSfx")
	end,
	Duration = 2.95,
}

-- Kamehameha (San, Luz especial): carga de Ki entre as duas maos no quadril -> disparo de canhao de plasma azul-celeste
HANDLERS.Kamehameha = {
	Charge = function(ctx)
		local fx = ctx.fx
		playSfx(fx.Origin, "ChargeSfx")
		VfxAssets.PlayElementalSfx(fx.Origin, "Ki", "Charge", 1.1)
		local t0 = os.clock()
		local chargeDur = math.max(0.45, (ctx.timing.Release or 1.08) - (ctx.timing.Charge or 0.32))
		local worldVfx = container()
		local cCyan = Color3.fromRGB(92, 224, 255)
		local cDeep = Color3.fromRGB(24, 118, 255)

		ImpactJuice.PlayArenaDarken(1.35, cDeep, 0.48)

		fx.ChargeCore.Size = Vector3.new(0.18, 0.18, 0.18)
		fx.ChargeShell.Size = Vector3.new(0.32, 0.32, 0.32)
		fx.ChargeCore.Transparency = 0.02
		fx.ChargeShell.Transparency = 0.28
		tween(fx.ChargeCore, chargeDur * 0.85, { Size = Vector3.new(1.15, 1.15, 1.15) }, Enum.EasingStyle.Back)
		tween(fx.ChargeShell, chargeDur * 0.85, { Size = Vector3.new(1.95, 1.95, 1.95) }, Enum.EasingStyle.Back)
		tween(fx.Origin:FindFirstChild("ChargeLight"), 0.45, { Brightness = 3.6 })

		local aRoot = rootOf(ctx.attacker)
		local gy = groundY(ctx.attacker)
		local footBase = Vector3.new(aRoot.Position.X, gy + 0.08, aRoot.Position.Z)
		fx.Ground.CFrame = CFrame.new(footBase)
		setDisc(fx.CasterRing, CFrame.new(footBase), 2.2, 0.12)
		tweenDisc(fx.CasterRing, chargeDur, 6.2, 0.55)

		-- Pedras da arena levitam + raios eletricos azuis estalando nas maos!
		MeshVfx.SpawnLevitatingRocks(worldVfx, footBase, 6.2, 7, chargeDur + 0.18)
		local initMid = (leftHandPos(ctx.attacker) + handPos(ctx.attacker)) * 0.5
		MeshVfx.EmitFlipbook(worldVfx, initMid, "EnergyPulse4x4", {
			Color1 = Color3.new(1, 1, 1), Color2 = cCyan, Count = 6, SizeStart = 1.4, SizeEnd = 3.2, Life = 0.38, Brightness = 4.6,
		})
		MeshVfx.SpawnLightning(worldVfx, leftHandPos(ctx.attacker), handPos(ctx.attacker), Color3.new(1, 1, 1), cCyan, { Count = 2, Thickness = 0.11, Duration = 0.24 })

		emit(fx.Origin, "GatherRays", 24)
		emit(fx.Origin, "StarFlare", 4)
		emit(fx.Ground, "AuraFlames", 14)
		task.delay(chargeDur * 0.48, function()
			if not ctx.alive or not alive(ctx.attacker) then return end
			local mid2 = (leftHandPos(ctx.attacker) + handPos(ctx.attacker)) * 0.5
			emit(fx.Origin, "GatherRays", 26)
			emit(fx.Origin, "StarFlare", 5)
			emit(fx.Ground, "AuraFlames", 14)
			MeshVfx.EmitFlipbook(worldVfx, mid2, "EnergyPulse4x4", {
				Color1 = Color3.new(1, 1, 1), Color2 = cCyan, Count = 7, SizeStart = 1.8, SizeEnd = 4.2, Life = 0.36, Brightness = 5.0,
			})
			MeshVfx.SpawnLightning(worldVfx, mid2 + Vector3.new(0, 1.8, 0), mid2 - Vector3.new(0, 1.2, 0), Color3.new(1, 1, 1), cCyan, { Count = 2, Thickness = 0.13, Duration = 0.22 })
			MeshVfx.SpawnAnimatedMesh(worldVfx, "AuraShell", CFrame.new(mid2), {
				Color = cCyan, Color2 = Color3.new(1, 1, 1), ScaleStart = Vector3.new(0.8, 0.8, 0.8), ScaleEnd = Vector3.new(3.4, 3.4, 3.4), SpinRate = Vector3.new(4, 9, 0), Duration = 0.32,
			})
		end)

		ctx.follow = RunService.RenderStepped:Connect(function()
			if not ctx.alive or not alive(ctx.attacker) then return end
			local p = (leftHandPos(ctx.attacker) + handPos(ctx.attacker)) * 0.5
			local pulse = 1 + math.sin((os.clock() - t0) * 26) * 0.08
			fx.Origin.CFrame = CFrame.new(p)
			fx.ChargeCore.Position = p
			fx.ChargeShell.Position = p
			fx.ChargeShell.Size = fx.ChargeCore.Size * (1.62 * pulse)
		end)
	end,
	Release = function(ctx)
		local fx = ctx.fx
		if ctx.follow then
			ctx.follow:Disconnect()
			ctx.follow = nil
		end
		playSfx(fx.Origin, "ReleaseSfx")
		VfxAssets.PlayElementalSfx(fx.Origin, "Ki", "Release", 1.15)
		local worldVfx = container()
		local cCyan = Color3.fromRGB(92, 224, 255)
		local cDeep = Color3.fromRGB(28, 128, 255)

		local aRoot = rootOf(ctx.attacker)
		local endPos = targetCenter(ctx.target)
		local function muzzlePos()
			if not alive(ctx.attacker) then return aRoot.Position end
			local handsMid = (leftHandPos(ctx.attacker) + handPos(ctx.attacker)) * 0.5
			local fwd = (endPos - handsMid)
			fwd = if fwd.Magnitude > 0.05 then fwd.Unit else aRoot.CFrame.LookVector
			return handsMid + fwd * 0.85
		end

		local startPos = muzzlePos()
		fx.ChargeCore.Size = Vector3.new(2.2, 2.2, 2.2)
		fx.ChargeShell.Size = Vector3.new(3.4, 3.4, 3.4)
		fx.ChargeCore.Transparency = 0.02
		fx.ChargeShell.Transparency = 0.22

		-- Substitui cilindros rigidos por MultiBeam multicamada (4 beams + espirais + BeamSpiral 3D)!
		fx.BeamSpine.Transparency = 1
		fx.BeamSheath.Transparency = 1
		fx.BeamTipOrb.Transparency = 0.04
		fx.BeamTipOrb.Size = Vector3.new(2.8, 2.8, 2.8)

		local multiBeam = MeshVfx.SpawnMultiBeam(worldVfx, startPos, startPos + (endPos - startPos).Unit * 1.5, cCyan, cDeep, { Width = 3.2, TextureSpeed = 6.2 })
		ctx.multiBeam = multiBeam
		ctx.onCleanup = function()
			if ctx.multiBeam then
				ctx.multiBeam.FadeOut(0.15)
				ctx.multiBeam = nil
			end
		end

		fx.BeamStartAnchor.PlasmaStreamCore.Enabled = true
		fx.BeamStartAnchor.PlasmaStreamOuter.Enabled = true
		emit(fx.Origin, "StarFlare", 6)

		local lookCF = CFrame.lookAt(startPos, endPos)
		local totalDist = math.max(4, (endPos - startPos).Magnitude)
		MeshVfx.SpawnAnimatedMesh(worldVfx, "ImpactRing", lookCF * CFrame.Angles(math.pi / 2, 0, 0), {
			Color = cCyan, Color2 = Color3.new(1, 1, 1), ScaleStart = Vector3.new(1.6, 0.7, 1.6), ScaleEnd = Vector3.new(8.6, 1.4, 8.6), Duration = 0.34,
		})
		MeshVfx.SpawnAnimatedMesh(worldVfx, "BeamSpiral", CFrame.lookAt((startPos + endPos) * 0.5, endPos), {
			Color = cCyan, Color2 = Color3.new(1, 1, 1), ScaleStart = Vector3.new(2.4, 2.4, totalDist * 0.55), ScaleEnd = Vector3.new(5.2, 5.2, totalDist * 1.05), SpinRate = Vector3.new(0, 0, 14), Duration = 0.55, StartTrans = 0.16, EndTrans = 1,
		})
		MeshVfx.SpawnLightning(worldVfx, startPos, endPos, Color3.new(1, 1, 1), cCyan, { Count = 3, Thickness = 0.18, Duration = 0.36 })

		setDisc(fx.MuzzleRing1, lookCF * CFrame.Angles(math.pi / 2, 0, 0), 1.8, 0.05)
		setDisc(fx.MuzzleRing2, lookCF * CFrame.Angles(math.pi / 2, 0.4, 0), 2.4, 0.12)
		tweenDisc(fx.MuzzleRing1, 0.36, 7.2, 1)
		tweenDisc(fx.MuzzleRing2, 0.48, 8.6, 1)

		local travel = math.max(0.18, (ctx.timing.Impact or 1.52) - (ctx.timing.Release or 1.08) - 0.02)
		local t0 = os.clock()
		shake(0.18, 0.22)

		local rings = { fx.WaveRing1, fx.WaveRing2, fx.WaveRing3 }
		for _, r in rings do
			setDisc(r, lookCF * CFrame.Angles(math.pi / 2, 0, 0), 3.4, 0.18)
		end

		ctx.follow = RunService.RenderStepped:Connect(function()
			if not ctx.alive then return end
			local elapsed = os.clock() - t0
			local reach = math.clamp(elapsed / (travel * 0.65), 0, 1)
			reach = 1 - (1 - reach) * (1 - reach)
			local sPos = muzzlePos()
			local tipPos = sPos:Lerp(endPos, reach)
			local pulse = 1 + math.sin(elapsed * 34) * 0.12

			fx.Origin.CFrame = CFrame.new(sPos)
			fx.ChargeCore.Position = sPos
			fx.ChargeShell.Position = sPos
			fx.ChargeCore.Size = Vector3.new(2.1, 2.1, 2.1) * pulse
			fx.ChargeShell.Size = Vector3.new(3.3, 3.3, 3.3) * pulse

			fx.BeamStartAnchor.CFrame = CFrame.lookAt(sPos, endPos)
			fx.BeamEndAnchor.CFrame = CFrame.lookAt(tipPos, tipPos + (endPos - sPos))
			if ctx.multiBeam then
				ctx.multiBeam.SetEndpoints(sPos, tipPos)
			end
			fx.BeamTipOrb.Position = tipPos
			fx.BeamTipOrb.Size = Vector3.new(2.9, 2.9, 2.9) * pulse

			for idx, r in ipairs(rings) do
				local u = ((elapsed * 2.4 + (idx - 1) / 3) % 1) * reach
				local rp = sPos:Lerp(tipPos, math.clamp(u, 0.04, 0.96))
				r.CFrame = CFrame.lookAt(rp, tipPos) * CFrame.Angles(math.pi / 2, elapsed * 8 + idx, 0)
				local sz = 2.8 + math.sin(u * math.pi) * 1.6
				r.Size = Vector3.new(sz, 0.05, sz)
			end
		end)
	end,
	Impact = function(ctx)
		local fx = ctx.fx
		local worldVfx = container()
		local cCyan = Color3.fromRGB(92, 224, 255)
		local cDeep = Color3.fromRGB(28, 128, 255)
		local hitPos = targetCenter(ctx.target)
		local tRoot = rootOf(ctx.target)
		local floorHit = Vector3.new(tRoot.Position.X, groundY(ctx.target) + 0.08, tRoot.Position.Z)

		fx.Hit.CFrame = CFrame.new(hitPos)
		playSfx(fx.Hit, "ImpactSfx")
		VfxAssets.PlayElementalSfx(fx.Hit, "Ki", "Impact", 1.25)
		ImpactJuice.PlayImpactFrame("Special", cCyan)
		hitAllTargets(ctx, { Heavy = true, Color = cCyan })

		MeshVfx.SpawnAnimatedMesh(worldVfx, "ShockDome", CFrame.new(hitPos), {
			Color = cCyan, Color2 = Color3.new(1, 1, 1), ScaleStart = Vector3.new(2.4, 2.4, 2.4), ScaleEnd = Vector3.new(14.5, 11.5, 14.5), Duration = 0.42,
		})
		MeshVfx.SpawnAnimatedMesh(worldVfx, "ImpactRing", CFrame.new(hitPos) * CFrame.Angles(0.35, 0, -0.25), {
			Color = Color3.new(1, 1, 1), Color2 = cCyan, ScaleStart = Vector3.new(2.0, 0.8, 2.0), ScaleEnd = Vector3.new(15.0, 1.8, 15.0), SpinRate = Vector3.new(0, 7, 0), Duration = 0.44,
		})
		MeshVfx.EmitFlipbook(worldVfx, hitPos, "Explosion4x4", {
			Color1 = Color3.new(1, 1, 1), Color2 = cCyan, Count = 9, SizeStart = 3.2, SizeEnd = 8.4, SpeedMin = 3, SpeedMax = 14, Life = 0.46, Brightness = 5.0,
		})
		MeshVfx.EmitFlipbook(worldVfx, hitPos, "ImpactStar4x4", {
			Color1 = Color3.new(1, 1, 1), Color2 = cDeep, Count = 9, SizeStart = 2.6, SizeEnd = 6.2, Life = 0.36, Brightness = 5.0,
		})
		MeshVfx.SpawnGroundImpact(worldVfx, floorHit, { Radius = 7.8, RockCount = 11, Duration = 1.25, DustColor = cCyan })
		MeshVfx.SpawnLightning(worldVfx, hitPos, hitPos + Vector3.new(0, 5.5, 0), Color3.new(1, 1, 1), cCyan, { Count = 3, Thickness = 0.16, Duration = 0.28 })

		emit(fx.Hit, "ImpactStar", 6)
		emit(fx.Hit, "KiSparks", 42)
		emit(fx.Hit, "VaporSmoke", 26)
		pulseLight(fx.Hit:FindFirstChild("HitLight"), 4.0, 24)
		shake(0.24, 0.48)

		fx.BlastCore.CFrame = CFrame.new(hitPos)
		fx.BlastDome.CFrame = CFrame.new(hitPos)
		fx.BlastCore.Size = Vector3.new(1.8, 1.8, 1.8)
		fx.BlastDome.Size = Vector3.new(2.6, 2.6, 2.6)
		fx.BlastCore.Transparency = 0.02
		fx.BlastDome.Transparency = 0.22
		tween(fx.BlastCore, 0.34, { Size = Vector3.new(7.4, 7.4, 7.4), Transparency = 1 })
		tween(fx.BlastDome, 0.40, { Size = Vector3.new(10.2, 10.2, 10.2), Transparency = 1 })

		setDisc(fx.ShockRing1, CFrame.new(hitPos) * CFrame.Angles(0.35, 0, -0.2), 2.2, 0.04)
		setDisc(fx.ShockRing2, CFrame.new(hitPos) * CFrame.Angles(-0.3, 0.5, 0.3), 1.8, 0.08)
		tweenDisc(fx.ShockRing1, 0.42, 13.5, 1)
		tweenDisc(fx.ShockRing2, 0.48, 11.2, 1)

		-- Dissipa o feixe suavemente logo apos cravar o impacto
		task.delay(0.24, function()
			if ctx.follow then
				ctx.follow:Disconnect()
				ctx.follow = nil
			end
			if ctx.multiBeam then
				ctx.multiBeam.FadeOut(0.22)
				ctx.multiBeam = nil
			end
			fx.BeamStartAnchor.PlasmaStreamCore.Enabled = false
			fx.BeamStartAnchor.PlasmaStreamOuter.Enabled = false
			tween(fx.Origin:FindFirstChild("ChargeLight"), 0.22, { Brightness = 0 })
			tween(fx.ChargeCore, 0.20, { Size = Vector3.new(0.2, 0.2, 0.2), Transparency = 1 })
			tween(fx.ChargeShell, 0.22, { Size = Vector3.new(0.4, 0.4, 0.4), Transparency = 1 })
			tween(fx.BeamTipOrb, 0.18, { Size = Vector3.new(0.4, 0.4, 0.4), Transparency = 1 })
			for _, r in { fx.WaveRing1, fx.WaveRing2, fx.WaveRing3 } do
				tweenDisc(r, 0.18, 5.2, 1)
			end
		end)
	end,
	Duration = 1.9,
}

-- Genki Dama (San, Luz assinatura suprema): reune energia celeste em esfera colossal acima da cabeca e arremessa no alvo
HANDLERS.GenkiDama = {
	Charge = function(ctx)
		local fx = ctx.fx
		local worldVfx = container()
		local cSky = Color3.fromRGB(98, 224, 255)
		local cDeep = Color3.fromRGB(22, 118, 255)
		playSfx(fx.Origin, "ChargeSfx")
		VfxAssets.PlayElementalSfx(fx.Origin, "Ki", "Charge", 1.25)

		local aRoot = rootOf(ctx.attacker)
		local gy = groundY(ctx.attacker)
		local chargeDur = math.max(0.65, (ctx.timing.Release or 1.38) - (ctx.timing.Charge or 0.35))
		local skyCenter = aRoot.Position + Vector3.new(0, 6.4, 0)
		local footBase = Vector3.new(aRoot.Position.X, gy + 0.1, aRoot.Position.Z)

		ImpactJuice.PlayArenaDarken(1.85, cDeep, 0.65)
		MeshVfx.SpawnLevitatingRocks(worldVfx, footBase, 8.8, 10, chargeDur + 0.25)
		MeshVfx.SpawnAnimatedMesh(worldVfx, "AuraShell", CFrame.new(skyCenter), {
			Color = cSky, Color2 = Color3.new(1, 1, 1), ScaleStart = Vector3.new(1.6, 1.6, 1.6), ScaleEnd = Vector3.new(7.8, 7.8, 7.8), SpinRate = Vector3.new(1.2, 5.5, 2.2), Duration = chargeDur + 0.12, StartTrans = 0.22, EndTrans = 0.85,
		})
		MeshVfx.EmitFlipbook(worldVfx, skyCenter, "EnergyPulse4x4", {
			Color1 = Color3.new(1, 1, 1), Color2 = cSky, Count = 8, SizeStart = 2.6, SizeEnd = 6.5, Life = 0.55, Brightness = 4.8,
		})
		-- Raios celestes convergindo da arena para a Esfera Espiritual
		for i = 1, 3 do
			local ang = (i - 1) * (math.pi * 2 / 3)
			local gPt = footBase + Vector3.new(math.cos(ang) * 7.5, 0.6, math.sin(ang) * 7.5)
			MeshVfx.SpawnLightning(worldVfx, gPt, skyCenter, Color3.new(1, 1, 1), cSky, { Count = 1, Thickness = 0.14, Duration = 0.32 })
		end

		fx.Origin.CFrame = CFrame.new(skyCenter)
		fx.Ground.CFrame = CFrame.new(footBase)
		setDisc(fx.CasterHalo, CFrame.new(aRoot.Position.X, gy + 0.08, aRoot.Position.Z), 2.5, 0.1)
		tweenDisc(fx.CasterHalo, chargeDur, 7.8, 0.45)

		fx.SpiritCore.CFrame = CFrame.new(skyCenter)
		fx.SpiritShell.CFrame = CFrame.new(skyCenter)
		fx.SpiritOuter.CFrame = CFrame.new(skyCenter)
		fx.SpiritCore.Size = Vector3.new(0.6, 0.6, 0.6)
		fx.SpiritShell.Size = Vector3.new(1.0, 1.0, 1.0)
		fx.SpiritOuter.Size = Vector3.new(1.2, 1.2, 1.2)
		fx.SpiritCore.Transparency = 0.02
		fx.SpiritShell.Transparency = 0.24
		fx.SpiritOuter.Transparency = 0.68

		tween(fx.SpiritCore, chargeDur * 0.92, { Size = Vector3.new(3.8, 3.8, 3.8) }, Enum.EasingStyle.Sine, Enum.EasingDirection.Out)
		tween(fx.SpiritShell, chargeDur * 0.92, { Size = Vector3.new(5.8, 5.8, 5.8) }, Enum.EasingStyle.Sine, Enum.EasingDirection.Out)
		tween(fx.SpiritOuter, chargeDur * 0.92, { Size = Vector3.new(6.8, 6.8, 6.8) }, Enum.EasingStyle.Sine, Enum.EasingDirection.Out)
		tween(fx.Origin:FindFirstChild("SpiritLight"), chargeDur * 0.85, { Brightness = 3.8 })

		setDisc(fx.OrbitRing1, CFrame.new(skyCenter) * CFrame.Angles(0.28, 0, 0.22), 2.4, 0.12)
		setDisc(fx.OrbitRing2, CFrame.new(skyCenter) * CFrame.Angles(-0.32, 0.6, -0.25), 2.0, 0.16)
		tweenDisc(fx.OrbitRing1, chargeDur * 0.92, 7.6, 0.12)
		tweenDisc(fx.OrbitRing2, chargeDur * 0.92, 6.6, 0.18)

		emit(fx.Origin, "CelestialStreams", 28)
		emit(fx.Origin, "SolarMotes", 16)
		emit(fx.Ground, "CasterRise", 14)
		emit(fx.SpiritCore, "CoreCorona", 3)
		task.delay(chargeDur * 0.48, function()
			if not ctx.alive or not alive(ctx.attacker) then return end
			local sc2 = rootOf(ctx.attacker).Position + Vector3.new(0, 6.4, 0)
			emit(fx.Origin, "CelestialStreams", 32)
			emit(fx.Origin, "SolarMotes", 18)
			emit(fx.Ground, "CasterRise", 14)
			emit(fx.SpiritCore, "CoreCorona", 4)
			MeshVfx.EmitFlipbook(worldVfx, sc2, "EnergyPulse4x4", {
				Color1 = Color3.new(1, 1, 1), Color2 = cSky, Count = 9, SizeStart = 3.6, SizeEnd = 7.8, Life = 0.45, Brightness = 5.0,
			})
			MeshVfx.SpawnLightning(worldVfx, footBase + Vector3.new(4, 0.5, -3), sc2, Color3.new(1, 1, 1), cSky, { Count = 2, Thickness = 0.15, Duration = 0.28 })
		end)

		local spin = 0
		ctx.follow = RunService.RenderStepped:Connect(function(dt)
			if not ctx.alive or not alive(ctx.attacker) then return end
			spin += dt * 4.5
			local r = rootOf(ctx.attacker)
			local sc = r.Position + Vector3.new(0, 6.4, 0)
			fx.Origin.CFrame = CFrame.new(sc)
			fx.SpiritCore.Position = sc
			fx.SpiritShell.Position = sc
			fx.SpiritOuter.Position = sc
			fx.OrbitRing1.CFrame = CFrame.new(sc) * CFrame.Angles(0.28, spin, 0.22)
			fx.OrbitRing2.CFrame = CFrame.new(sc) * CFrame.Angles(-0.32, -spin * 1.25, -0.25)
		end)
	end,
	Release = function(ctx)
		local fx = ctx.fx
		local worldVfx = container()
		local cSky = Color3.fromRGB(98, 224, 255)
		if ctx.follow then
			ctx.follow:Disconnect()
			ctx.follow = nil
		end
		playSfx(fx.Origin, "ReleaseSfx")
		VfxAssets.PlayElementalSfx(fx.Origin, "Ki", "Release", 1.25)
		tweenDisc(fx.CasterHalo, 0.25, 9.0, 1)

		local startPos = fx.SpiritCore.Position
		local tRoot = rootOf(ctx.target)
		local endPos = Vector3.new(tRoot.Position.X, groundY(ctx.target) + 2.2, tRoot.Position.Z)
		local travel = math.max(0.24, (ctx.timing.Impact or 1.88) - (ctx.timing.Release or 1.38) - 0.02)

		fx.SpiritCore.SpiritTrail.Enabled = true
		emit(fx.SpiritCore, "CoreCorona", 5)
		MeshVfx.SpawnAnimatedMesh(worldVfx, "WindVortex", CFrame.lookAt((startPos + endPos) * 0.5, endPos) * CFrame.Angles(math.pi / 2, 0, 0), {
			Color = cSky, Color2 = Color3.new(1, 1, 1), ScaleStart = Vector3.new(4.2, 6.0, 4.2), ScaleEnd = Vector3.new(10.5, 11.0, 10.5), SpinRate = Vector3.new(0, 12, 0), Duration = travel + 0.15, StartTrans = 0.28, EndTrans = 1,
		})
		MeshVfx.SpawnLightning(worldVfx, startPos, endPos, Color3.new(1, 1, 1), cSky, { Count = 3, Thickness = 0.20, Duration = travel })

		local t0 = os.clock()
		ctx.follow = RunService.RenderStepped:Connect(function()
			if not ctx.alive then return end
			local a = math.clamp((os.clock() - t0) / travel, 0, 1)
			local eased = a ^ 1.75
			local pos = startPos:Lerp(endPos, eased)
			fx.Origin.CFrame = CFrame.new(pos)
			fx.SpiritCore.CFrame = CFrame.lookAt(pos, endPos + Vector3.new(0, -0.5, 0))
			fx.SpiritShell.Position = pos
			fx.SpiritOuter.Position = pos
			fx.OrbitRing1.CFrame = CFrame.new(pos) * CFrame.Angles(0.35 + a * 4, a * 9, 0.25)
			fx.OrbitRing2.CFrame = CFrame.new(pos) * CFrame.Angles(-0.35, -a * 11, -0.25 + a * 3)
			if a >= 1 and ctx.follow then
				ctx.follow:Disconnect()
				ctx.follow = nil
			end
		end)
	end,
	Impact = function(ctx)
		local fx = ctx.fx
		local worldVfx = container()
		local cSky = Color3.fromRGB(110, 228, 255)
		if ctx.follow then
			ctx.follow:Disconnect()
			ctx.follow = nil
		end
		local tRoot = rootOf(ctx.target)
		local floorCenter = Vector3.new(tRoot.Position.X, groundY(ctx.target) + 0.08, tRoot.Position.Z)
		local hitPos = floorCenter + Vector3.new(0, 2.2, 0)

		fx.SpiritCore.SpiritTrail.Enabled = false
		tween(fx.Origin:FindFirstChild("SpiritLight"), 0.20, { Brightness = 0 })
		tween(fx.SpiritCore, 0.14, { Size = Vector3.new(8.2, 8.2, 8.2), Transparency = 1 })
		tween(fx.SpiritShell, 0.16, { Size = Vector3.new(11.0, 11.0, 11.0), Transparency = 1 })
		tween(fx.SpiritOuter, 0.16, { Size = Vector3.new(12.2, 12.2, 12.2), Transparency = 1 })
		tweenDisc(fx.OrbitRing1, 0.16, 13.5, 1)
		tweenDisc(fx.OrbitRing2, 0.16, 12.0, 1)

		fx.Hit.CFrame = CFrame.new(hitPos)
		playSfx(fx.Hit, "ImpactSfx")
		VfxAssets.PlayElementalSfx(fx.Hit, "Ki", "Impact", 1.35)
		VfxAssets.PlayElementalSfx(fx.Hit, "Shatter", "Impact", 0.85)
		ImpactJuice.PlayImpactFrame("Signature", cSky)
		hitAllTargets(ctx, { Heavy = true, Crit = true, Color = cSky })

		-- Supernova celeste 3D + cratera gigante na cor real da arena!
		MeshVfx.SpawnAnimatedMesh(worldVfx, "ShockDome", CFrame.new(floorCenter + Vector3.new(0, 0.8, 0)), {
			Color = cSky, Color2 = Color3.new(1, 1, 1), ScaleStart = Vector3.new(4.2, 3.6, 4.2), ScaleEnd = Vector3.new(22.0, 16.5, 22.0), Duration = 0.56,
		})
		MeshVfx.SpawnAnimatedMesh(worldVfx, "ImpactRing", CFrame.new(floorCenter + Vector3.new(0, 0.4, 0)), {
			Color = Color3.new(1, 1, 1), Color2 = cSky, ScaleStart = Vector3.new(3.5, 1.0, 3.5), ScaleEnd = Vector3.new(23.0, 2.6, 23.0), SpinRate = Vector3.new(0, 6, 0), Duration = 0.54,
		})
		MeshVfx.SpawnAnimatedMesh(worldVfx, "ImpactRing", CFrame.new(hitPos) * CFrame.Angles(0.32, 0, -0.24), {
			Color = cSky, Color2 = Color3.fromRGB(255, 240, 160), ScaleStart = Vector3.new(2.8, 0.9, 2.8), ScaleEnd = Vector3.new(18.5, 2.0, 18.5), SpinRate = Vector3.new(0, -8, 0), Duration = 0.58,
		})
		MeshVfx.EmitFlipbook(worldVfx, hitPos, "Explosion4x4", {
			Color1 = Color3.new(1, 1, 1), Color2 = cSky, Count = 12, SizeStart = 4.6, SizeEnd = 11.5, SpeedMin = 5, SpeedMax = 18, Life = 0.55, Brightness = 5.2,
		})
		MeshVfx.EmitFlipbook(worldVfx, hitPos, "ImpactStar4x4", {
			Color1 = Color3.new(1, 1, 1), Color2 = Color3.fromRGB(255, 236, 145), Count = 10, SizeStart = 3.5, SizeEnd = 8.4, Life = 0.42, Brightness = 5.2,
		})
		MeshVfx.SpawnGroundImpact(worldVfx, floorCenter, { Radius = 12.2, RockCount = 16, Duration = 1.5, DustColor = cSky })
		for i = 1, 4 do
			local ang = (i - 1) * (math.pi * 0.5) + 0.4
			MeshVfx.SpawnLightning(worldVfx, hitPos, floorCenter + Vector3.new(math.cos(ang) * 10, 4.5, math.sin(ang) * 10), Color3.new(1, 1, 1), cSky, { Count = 1, Thickness = 0.18, Duration = 0.34 })
		end

		emit(fx.Hit, "NovaStar", 8)
		emit(fx.Hit, "SpiritShards", 46)
		emit(fx.Hit, "CelestialMist", 30)
		pulseLight(fx.Hit:FindFirstChild("HitLight"), 4.0, 30)
		shake(0.28, 0.62)

		fx.SupernovaCore.CFrame = CFrame.new(floorCenter + Vector3.new(0, 1.2, 0))
		fx.SupernovaDome.CFrame = CFrame.new(floorCenter + Vector3.new(0, 1.2, 0))
		fx.SupernovaCore.Size = Vector3.new(3.2, 3.2, 3.2)
		fx.SupernovaDome.Size = Vector3.new(4.6, 4.6, 4.6)
		fx.SupernovaCore.Transparency = 0.02
		fx.SupernovaDome.Transparency = 0.20
		tween(fx.SupernovaCore, 0.45, { Size = Vector3.new(10.5, 9.5, 10.5), Transparency = 1 })
		tween(fx.SupernovaDome, 0.52, { Size = Vector3.new(14.5, 13.0, 14.5), Transparency = 1 })

		setDisc(fx.GroundShock1, CFrame.new(floorCenter), 3.0, 0.02)
		setDisc(fx.GroundShock2, CFrame.new(floorCenter + Vector3.new(0, 0.12, 0)) * CFrame.Angles(0, 0.8, 0), 2.2, 0.08)
		tweenDisc(fx.GroundShock1, 0.48, 18.0, 1)
		tweenDisc(fx.GroundShock2, 0.56, 14.5, 1)
	end,
	Duration = 2.2,
}

-- Combo Marcial (Lutador basico #2 compartilhado): Jab Esquerdo -> Cruzado Direito -> Chute Giratorio 360
-- 100% particulas fluidas + trilhas cineticas + impactos em 3 estagios (zero discos planos ou blocos rigidos)
HANDLERS.ComboMarcial = {
	Charge = function(ctx)
		local fx = ctx.fx
		playSfx(fx.Origin, "ChargeSfx")
		local aRoot = rootOf(ctx.attacker)
		fx.Origin.CFrame = CFrame.new(handPos(ctx.attacker))
		-- Pulso fluido de energia marcial nos punhos e na base
		local function quickBurst(pos: Vector3, tex: string, c1: Color3, c2: Color3, count: number, sMin: number, sMax: number, sz0: number, sz1: number, life: number, stretch: boolean?)
			local anchor = Instance.new("Part")
			anchor.Anchored = true
			anchor.CanCollide = false
			anchor.CanQuery = false
			anchor.CanTouch = false
			anchor.Transparency = 1
			anchor.Size = Vector3.new(0.2, 0.2, 0.2)
			anchor.CFrame = CFrame.new(pos)
			anchor.Parent = fx
			local pe = Instance.new("ParticleEmitter")
			pe.Texture = tex
			pe.Color = ColorSequence.new(c1, c2)
			pe.Size = NumberSequence.new({
				NumberSequenceKeypoint.new(0, sz0),
				NumberSequenceKeypoint.new(0.4, sz0 * 0.7 + sz1 * 0.3),
				NumberSequenceKeypoint.new(1, sz1),
			})
			pe.Transparency = NumberSequence.new({
				NumberSequenceKeypoint.new(0, 0.05),
				NumberSequenceKeypoint.new(0.65, 0.30),
				NumberSequenceKeypoint.new(1, 1),
			})
			pe.Speed = NumberRange.new(sMin, sMax)
			pe.Lifetime = NumberRange.new(life * 0.7, life)
			pe.SpreadAngle = Vector2.new(180, 180)
			pe.LightEmission = 0.95
			pe.Brightness = 2.4
			pe.Drag = 3.2
			if stretch then
				pe.Orientation = Enum.ParticleOrientation.VelocityParallel
				pe.Squash = NumberSequence.new(1.1)
			end
			pe.Rate = 0
			pe.Parent = anchor
			pe:Emit(if lowQuality() then math.max(2, math.floor(count / 2)) else count)
			Debris:AddItem(anchor, life + 0.5)
		end
		ctx._martialBurst = quickBurst
		quickBurst(handPos(ctx.attacker), "rbxassetid://83184852649242", Color3.fromRGB(255, 245, 200), Color3.fromRGB(255, 165, 62), 14, 3, 9, 0.45, 0.05, 0.30, true)
		quickBurst(leftHandPos(ctx.attacker), "rbxassetid://83184852649242", Color3.fromRGB(255, 245, 200), Color3.fromRGB(255, 165, 62), 14, 3, 9, 0.45, 0.05, 0.30, true)
		quickBurst(Vector3.new(aRoot.Position.X, groundY(ctx.attacker) + 0.3, aRoot.Position.Z), "rbxasset://textures/particles/smoke_main.dds", Color3.fromRGB(255, 224, 158), Color3.fromRGB(210, 175, 125), 14, 5, 12, 0.9, 2.2, 0.38, false)
	end,
	Release = function(ctx)
		local fx = ctx.fx
		local hitPos = targetCenter(ctx.target)
		local aPos = rootOf(ctx.attacker).Position
		local look = CFrame.lookAt(hitPos, Vector3.new(aPos.X, hitPos.Y, aPos.Z))
		fx.Hit.CFrame = look
		local burst = ctx._martialBurst

		local function launchStrikeRibbon(fromPos: Vector3, toPos: Vector3, dur: number, curveSide: number, c1: Color3, c2: Color3)
			local anchor = Instance.new("Part")
			anchor.Anchored = true
			anchor.CanCollide = false
			anchor.CanQuery = false
			anchor.CanTouch = false
			anchor.Transparency = 1
			anchor.Size = Vector3.new(0.2, 0.2, 0.2)
			anchor.CFrame = CFrame.new(fromPos)
			anchor.Parent = fx
			local a0 = Instance.new("Attachment")
			a0.Position = Vector3.new(0, 0.45, 0)
			a0.Parent = anchor
			local a1 = Instance.new("Attachment")
			a1.Position = Vector3.new(0, -0.45, 0)
			a1.Parent = anchor
			local tr = Instance.new("Trail")
			tr.Attachment0 = a0
			tr.Attachment1 = a1
			tr.Texture = "rbxassetid://115075243133786"
			tr.Color = ColorSequence.new(c2, c1)
			tr.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.05), NumberSequenceKeypoint.new(0.6, 0.4), NumberSequenceKeypoint.new(1, 1) })
			tr.Lifetime = 0.16
			tr.LightEmission = 0.95
			tr.FaceCamera = true
			tr.Parent = anchor
			local pe = Instance.new("ParticleEmitter")
			pe.Texture = "rbxassetid://83184852649242"
			pe.Color = ColorSequence.new(c2, c1)
			pe.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.48), NumberSequenceKeypoint.new(1, 0) })
			pe.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.05), NumberSequenceKeypoint.new(1, 1) })
			pe.Speed = NumberRange.new(1, 4)
			pe.Lifetime = NumberRange.new(0.16, 0.28)
			pe.Rate = if lowQuality() then 24 else 48
			pe.LightEmission = 1
			pe.Brightness = 2.6
			pe.Orientation = Enum.ParticleOrientation.VelocityParallel
			pe.Squash = NumberSequence.new(0.9)
			pe.Parent = anchor
			local right = look.RightVector
			local t0 = os.clock()
			local conn
			conn = RunService.RenderStepped:Connect(function()
				if not ctx.alive or not anchor.Parent then conn:Disconnect(); return end
				local a = math.clamp((os.clock() - t0) / dur, 0, 1)
				local p = fromPos:Lerp(toPos, a) + right * (math.sin(a * math.pi) * curveSide) + Vector3.new(0, math.sin(a * math.pi) * 0.55, 0)
				anchor.CFrame = CFrame.new(p)
				if a >= 1 then
					conn:Disconnect()
					pe.Enabled = false
					tr.Enabled = false
					Debris:AddItem(anchor, 0.45)
				end
			end)
		end

		-- Hit 1: Jab Esquerdo (t = 0.00s do Release)
		VfxAssets.PlayElementalSfx(fx.Hit, "Punch", "Release", 0.9, 1.25)
		launchStrikeRibbon(leftHandPos(ctx.attacker), hitPos + Vector3.new(0, 0.3, 0), 0.14, -1.6, Color3.fromRGB(255, 195, 78), Color3.fromRGB(255, 252, 224))
		task.delay(0.10, function()
			if not ctx.alive or not burst then return end
			VfxAssets.PlayElementalSfx(fx.Hit, "Punch", "Impact", 0.72, 1.28)
			ImpactJuice.PlayHitReaction(ctx.target, ctx.attacker, { Heavy = false, Color = Color3.fromRGB(255, 232, 170) })
			MeshVfx.EmitFlipbook(fx, hitPos + Vector3.new(0, 0.3, 0), "ImpactStar4x4", {
				Color1 = Color3.fromRGB(255, 240, 185), Color2 = Color3.fromRGB(255, 162, 52), Count = 6, SizeStart = 1.6, SizeEnd = 3.2, Life = 0.24, Brightness = 4.0,
			})
			emit(fx.Hit, "ImpactSparks", 12)
		end)

		-- Hit 2: Cruzado Direito (t = +0.20s)
		task.delay(0.20, function()
			if not ctx.alive or not alive(ctx.attacker) then return end
			VfxAssets.PlayElementalSfx(fx.Hit, "Punch", "Release", 0.95, 1.08)
			launchStrikeRibbon(handPos(ctx.attacker), hitPos + Vector3.new(0, 0.15, 0), 0.15, 1.9, Color3.fromRGB(255, 138, 46), Color3.fromRGB(255, 245, 200))
			task.delay(0.11, function()
				if not ctx.alive or not burst then return end
				VfxAssets.PlayElementalSfx(fx.Hit, "Punch", "Impact", 0.85, 1.08)
				ImpactJuice.PlayHitReaction(ctx.target, ctx.attacker, { Heavy = true, Color = Color3.fromRGB(255, 205, 125) })
				MeshVfx.EmitFlipbook(fx, hitPos + Vector3.new(0, 0.15, 0), "Explosion4x4", {
					Color1 = Color3.fromRGB(255, 210, 110), Color2 = Color3.fromRGB(255, 96, 36), Count = 6, SizeStart = 2.0, SizeEnd = 3.8, Life = 0.28, Brightness = 3.8,
				})
				MeshVfx.SpawnAnimatedMesh(fx, "ImpactRing", look, {
					Color = Color3.fromRGB(255, 160, 58), Color2 = Color3.fromRGB(255, 248, 210),
					ScaleStart = Vector3.new(1.0, 1.0, 1.0), ScaleEnd = Vector3.new(5.5, 5.5, 5.5), Duration = 0.24,
				})
				emit(fx.Hit, "ImpactSparks", 16)
			end)
		end)

		-- Preparo do Chute Giratorio 360 (t = +0.42s)
		task.delay(0.42, function()
			if not ctx.alive or not alive(ctx.attacker) then return end
			launchStrikeRibbon(rootOf(ctx.attacker).Position + Vector3.new(0, 0.5, 0), hitPos + Vector3.new(0, 0.5, 0), 0.16, -2.4, Color3.fromRGB(255, 104, 38), Color3.fromRGB(255, 248, 210))
			launchStrikeRibbon(rootOf(ctx.attacker).Position + Vector3.new(0, 0.3, 0), hitPos + Vector3.new(0, 0.4, 0), 0.16, 2.4, Color3.fromRGB(255, 204, 82), Color3.fromRGB(255, 255, 235))
		end)
	end,
	Impact = function(ctx)
		local fx = ctx.fx
		local hitPos = targetCenter(ctx.target)
		local aPos = rootOf(ctx.attacker).Position
		local hitLook = CFrame.lookAt(hitPos, Vector3.new(aPos.X, hitPos.Y, aPos.Z))
		fx.Hit.CFrame = hitLook
		CombatAnimator.Hitstop(ctx.attacker, 0.055)
		VfxAssets.PlayElementalSfx(fx.Hit, "Punch", "Impact", 1.15, 0.90)
		emit(fx.Hit, "ImpactSparks", 28)
		emit(fx.Hit, "DustPuff", 18)
		pulseLight(fx.Hit:FindFirstChild("HitLight"), 4.0, 16)
		springShake(0.40, 0.28, 46, 12, 1.2)
		fovPunch(-3.2, 0.05, 0.22)
		MeshVfx.EmitFlipbook(fx, hitPos, "ImpactStar4x4", {
			Color1 = Color3.fromRGB(255, 252, 224), Color2 = Color3.fromRGB(255, 128, 42), Count = 8, SizeStart = 2.4, SizeEnd = 5.4, Life = 0.34, Brightness = 4.6,
		})
		MeshVfx.EmitFlipbook(fx, hitPos, "Explosion4x4", {
			Color1 = Color3.fromRGB(255, 200, 92), Color2 = Color3.fromRGB(255, 86, 30), Count = 8, SizeStart = 2.2, SizeEnd = 4.8, Life = 0.36, Brightness = 3.8,
		})
		MeshVfx.SpawnAnimatedMesh(fx, "ShockDome", hitLook, {
			Color = Color3.fromRGB(255, 152, 54), Color2 = Color3.fromRGB(255, 248, 210),
			ScaleStart = Vector3.new(1.2, 1.2, 1.2), ScaleEnd = Vector3.new(7.8, 7.8, 7.8), Duration = 0.30,
		})
		MeshVfx.SpawnGroundImpact(fx, hitPos, { Radius = 5.5, RockCount = 6, Duration = 0.95 })
	end,
	Duration = 1.25,
}

-- Carga de Ki (San, suporte +1 Ataque): postura concentrada com explosao dourada-celeste de aura, pedras levitando e raios
HANDLERS.CargaDeKi = {
	Charge = function(ctx)
		local fx = ctx.fx
		local worldVfx = container()
		playSfx(fx.Origin, "ChargeSfx")
		VfxAssets.PlayElementalSfx(fx.Origin, "Buff", "Charge", 1.05)
		local aRoot = rootOf(ctx.attacker)
		local floorPos = Vector3.new(aRoot.Position.X, groundY(ctx.attacker) + 0.08, aRoot.Position.Z)
		fx.Origin.CFrame = CFrame.new(aRoot.Position)
		MeshVfx.SpawnLevitatingRocks(worldVfx, floorPos, 5.8, 7, 0.92)
		emit(fx.Origin, "GatherKi", 28)
		task.delay(0.32, function()
			if not ctx.alive or not alive(ctx.attacker) then return end
			fx.Origin.CFrame = CFrame.new(rootOf(ctx.attacker).Position)
			emit(fx.Origin, "GatherKi", 28)
		end)
	end,
	Release = function(ctx)
		local fx = ctx.fx
		local worldVfx = container()
		local cGold = Color3.fromRGB(255, 224, 92)
		playSfx(fx.Origin, "ReleaseSfx")
		VfxAssets.PlayElementalSfx(fx.Origin, "Ki", "Release", 1.15)
		local aRoot = rootOf(ctx.attacker)
		local gy = groundY(ctx.attacker)
		local floorPos = Vector3.new(aRoot.Position.X, gy + 0.08, aRoot.Position.Z)

		fx.Origin.CFrame = CFrame.new(aRoot.Position)
		MeshVfx.SpawnAnimatedMesh(worldVfx, "WindVortex", CFrame.new(floorPos + Vector3.new(0, 0.6, 0)), {
			Color = cGold, Color2 = Color3.new(1, 1, 1), ScaleStart = Vector3.new(2.2, 2.6, 2.2), ScaleEnd = Vector3.new(8.8, 10.5, 8.8), SpinRate = Vector3.new(0, 14, 0), Duration = 0.54, StartTrans = 0.22, EndTrans = 1,
		})
		MeshVfx.SpawnAnimatedMesh(worldVfx, "AuraShell", CFrame.new(aRoot.Position + Vector3.new(0, 0.4, 0)), {
			Color = cGold, Color2 = Color3.fromRGB(115, 224, 255), ScaleStart = Vector3.new(2.0, 2.8, 2.0), ScaleEnd = Vector3.new(7.4, 9.2, 7.4), SpinRate = Vector3.new(0, -8, 0), Duration = 0.48, StartTrans = 0.22, EndTrans = 1,
		})
		for i = 1, 3 do
			local ang = (i - 1) * (math.pi * 2 / 3) + 0.3
			local p0 = floorPos + Vector3.new(math.cos(ang) * 2.4, 0.4, math.sin(ang) * 2.4)
			local p1 = aRoot.Position + Vector3.new(math.cos(ang + 1.0) * 1.4, 4.2, math.sin(ang + 1.0) * 1.4)
			MeshVfx.SpawnLightning(worldVfx, p0, p1, Color3.new(1, 1, 1), cGold, { Count = 1, Thickness = 0.14, Duration = 0.30 })
		end
		MeshVfx.EmitFlipbook(worldVfx, aRoot.Position, "EnergyPulse4x4", {
			Color1 = Color3.new(1, 1, 1), Color2 = cGold, Count = 7, SizeStart = 2.2, SizeEnd = 5.4, Life = 0.42, Brightness = 4.6,
		})

		emit(fx.Origin, "KiFlames", 36)
		emit(fx.Origin, "KiSparks", 32)
		pulseLight(fx.Origin:FindFirstChild("AuraLight"), 4.0, 20)
		shake(0.16, 0.28)

		fx.AuraDome.CFrame = CFrame.new(aRoot.Position + Vector3.new(0, 0.4, 0))
		fx.AuraDome.Size = Vector3.new(2.2, 3.4, 2.2)
		fx.AuraDome.Transparency = 0.18
		tween(fx.AuraDome, 0.45, { Size = Vector3.new(6.4, 8.8, 6.4), Transparency = 1 })

		setDisc(fx.GroundShock1, CFrame.new(floorPos), 2.0, 0.05)
		setDisc(fx.GroundShock2, CFrame.new(floorPos + Vector3.new(0, 0.1, 0)) * CFrame.Angles(0, 0.6, 0), 1.6, 0.12)
		tweenDisc(fx.GroundShock1, 0.42, 9.8, 1)
		tweenDisc(fx.GroundShock2, 0.50, 7.6, 1)
	end,
	Impact = function(ctx)
		local fx = ctx.fx
		if alive(ctx.attacker) then
			fx.Origin.CFrame = CFrame.new(rootOf(ctx.attacker).Position)
			emit(fx.Origin, "KiFlames", 20)
		end
	end,
	Duration = 1.2,
}

-- Soco Sismico (Barba Branca, Agua especial): bolha Gura-Gura no punho -> estilhaca o proprio ar como vidro!
HANDLERS.SocoSismico = {
	Charge = function(ctx)
		local fx = ctx.fx
		local worldVfx = container()
		local cIce = Color3.fromRGB(205, 245, 255)
		local cEdge = Color3.fromRGB(110, 214, 255)
		playSfx(fx.Origin, "ChargeSfx")
		VfxAssets.PlayElementalSfx(fx.Origin, "Shatter", "Charge", 1.1)
		local t0 = os.clock()
		local chargeDur = math.max(0.5, (ctx.timing.Release or 1.28) - (ctx.timing.Charge or 0.20))

		ImpactJuice.PlayArenaDarken(1.25, Color3.fromRGB(28, 92, 160), 0.36)
		local aRoot = rootOf(ctx.attacker)
		MeshVfx.SpawnLevitatingRocks(worldVfx, Vector3.new(aRoot.Position.X, groundY(ctx.attacker) + 0.08, aRoot.Position.Z), 5.6, 6, chargeDur)

		-- Bolha Gura-Gura nitida e translúcida concentrada no punho (sem bola opaca tampando o Barba Alva!)
		fx.QuakeCore.Size = Vector3.new(0.22, 0.22, 0.22)
		fx.QuakeBubble.Size = Vector3.new(0.45, 0.45, 0.45)
		fx.QuakeCore.Transparency = 0.24
		fx.QuakeBubble.Transparency = 0.48
		tween(fx.QuakeCore, chargeDur * 0.85, { Size = Vector3.new(0.90, 0.90, 0.90) }, Enum.EasingStyle.Back)
		tween(fx.QuakeBubble, chargeDur * 0.85, { Size = Vector3.new(1.85, 1.85, 1.85) }, Enum.EasingStyle.Back)
		tween(fx.Origin:FindFirstChild("QuakeLight"), 0.45, { Brightness = 1.8 })

		emit(fx.Origin, "TremorCompress", 18)
		task.delay(chargeDur * 0.5, function()
			if not ctx.alive or not alive(ctx.attacker) then return end
			emit(fx.Origin, "TremorCompress", 20)
			MeshVfx.EmitFlipbook(worldVfx, handPos(ctx.attacker), "EnergyPulse4x4", {
				Color1 = cIce, Color2 = cEdge, Count = 3, SizeStart = 1.2, SizeEnd = 2.6, Life = 0.32, Brightness = 1.65, LightEmission = 0.45,
			})
		end)

		ctx.follow = RunService.RenderStepped:Connect(function()
			if not ctx.alive or not alive(ctx.attacker) then return end
			local p = handPos(ctx.attacker)
			local vib = Vector3.new((math.random() - 0.5) * 0.14, (math.random() - 0.5) * 0.14, (math.random() - 0.5) * 0.14)
			local pulse = 1 + math.sin((os.clock() - t0) * 32) * 0.09
			fx.Origin.CFrame = CFrame.new(p)
			fx.QuakeCore.Position = p + vib * 0.5
			fx.QuakeBubble.Position = p + vib
			fx.QuakeBubble.Size = fx.QuakeCore.Size * (2.05 * pulse)
		end)
	end,
	Release = function(ctx)
		local fx = ctx.fx
		local worldVfx = container()
		local cIce = Color3.fromRGB(235, 250, 255)
		local cEdge = Color3.fromRGB(115, 222, 255)
		if ctx.follow then
			ctx.follow:Disconnect()
			ctx.follow = nil
		end
		playSfx(fx.Origin, "ReleaseSfx")
		VfxAssets.PlayElementalSfx(fx.Origin, "Shatter", "Release", 1.2)
		VfxAssets.PlayElementalSfx(fx.Origin, "Punch", "Release", 0.9)

		local aRoot = rootOf(ctx.attacker)
		local endPos = targetCenter(ctx.target)
		local punchPos = handPos(ctx.attacker)
		local dir = (endPos - punchPos)
		dir = if dir.Magnitude > 0.05 then dir.Unit else aRoot.CFrame.LookVector
		local crackPos = punchPos + dir * 1.15
		local crackLook = CFrame.lookAt(crackPos, endPos)

		-- Bolha explode no punho + TRINCA ESPACIAL 3D Gura-Gura rasgando o ar com nitidez de vidro estilhacado!
		tween(fx.QuakeCore, 0.14, { Size = Vector3.new(1.8, 1.8, 1.8), Transparency = 1 })
		tween(fx.QuakeBubble, 0.16, { Size = Vector3.new(3.2, 3.2, 3.2), Transparency = 1 })
		fx.Origin.CFrame = CFrame.new(crackPos)
		emit(fx.Origin, "CrackSparks", 24)
		pulseLight(fx.Origin:FindFirstChild("QuakeLight"), 2.0, 16)
		shake(0.20, 0.40)

		MeshVfx.SpawnAirCrack(worldVfx, crackPos, dir, 6.6, 0.72, cIce, cEdge)
		MeshVfx.SpawnAnimatedMesh(worldVfx, "ImpactRing", crackLook * CFrame.Angles(math.pi / 2, 0, 0), {
			Color = cEdge, Color2 = cIce, ScaleStart = Vector3.new(1.8, 0.5, 1.8), ScaleEnd = Vector3.new(10.5, 1.2, 10.5), StartTrans = 0.52, Duration = 0.34,
		})

		setDisc(fx.AirCrackMain, crackLook * CFrame.Angles(math.pi / 2, 0, 0.18), 1.8, 0)
		setDisc(fx.AirCrackCross, crackLook * CFrame.Angles(math.pi / 2, 0.55, -0.35), 1.5, 0.08)
		tween(fx.AirCrackMain, 0.08, { Size = Vector3.new(9.2, 0.05, 9.2) }, Enum.EasingStyle.Back)
		tween(fx.AirCrackCross, 0.10, { Size = Vector3.new(7.6, 0.05, 7.6) }, Enum.EasingStyle.Back)
		task.delay(0.45, function()
			tweenDisc(fx.AirCrackMain, 0.35, 10.4, 1)
			tweenDisc(fx.AirCrackCross, 0.35, 8.6, 1)
		end)

		local travel = math.max(0.14, (ctx.timing.Impact or 1.48) - (ctx.timing.Release or 1.28))
		for i, wName in ipairs({ "PressureWave1", "PressureWave2" }) do
			local wave = fx[wName]
			task.delay((i - 1) * 0.06, function()
				if not ctx.alive then return end
				setDisc(wave, crackLook * CFrame.Angles(math.pi / 2, 0, 0), 3.0, 0.08)
				tween(wave, travel, {
					CFrame = CFrame.lookAt(endPos, endPos + dir) * CFrame.Angles(math.pi / 2, 0, 0),
					Size = Vector3.new(8.5, 0.05, 8.5),
				})
				for _, d in wave:GetChildren() do
					if d:IsA("Decal") then tween(d, travel + 0.1, { Transparency = 1 }) end
				end
			end)
		end
	end,
	Impact = function(ctx)
		local fx = ctx.fx
		local worldVfx = container()
		local cIce = Color3.fromRGB(230, 250, 255)
		local cEdge = Color3.fromRGB(115, 222, 255)
		local hitPos = targetCenter(ctx.target)
		local tRoot = rootOf(ctx.target)
		local floorHit = Vector3.new(tRoot.Position.X, groundY(ctx.target) + 0.08, tRoot.Position.Z)
		local aPos = rootOf(ctx.attacker).Position
		local hitLook = CFrame.lookAt(hitPos, Vector3.new(aPos.X, hitPos.Y, aPos.Z))

		fx.Hit.CFrame = CFrame.new(hitPos)
		playSfx(fx.Hit, "ImpactSfx")
		VfxAssets.PlayElementalSfx(fx.Hit, "Shatter", "Impact", 1.3)
		ImpactJuice.PlayImpactFrame("Special", cIce)
		hitAllTargets(ctx, { Heavy = true, Color = cEdge })

		MeshVfx.SpawnAirCrack(worldVfx, hitPos, hitLook.LookVector, 8.2, 0.78, cIce, cEdge)
		MeshVfx.SpawnGroundImpact(worldVfx, floorHit, { Radius = 9.0, RockCount = 12, Duration = 1.35, DustColor = cIce })
		MeshVfx.EmitFlipbook(worldVfx, hitPos, "Explosion4x4", {
			Color1 = cEdge, Color2 = Color3.fromRGB(28, 104, 185), Count = 5, SizeStart = 2.4, SizeEnd = 6.2, SpeedMin = 4, SpeedMax = 14, Life = 0.40, Brightness = 1.75, LightEmission = 0.45,
		})

		emit(fx.Hit, "ShatterBurst", 4)
		emit(fx.Hit, "QuakeShards", 34)
		emit(fx.Hit, "SeaMist", 20)
		pulseLight(fx.Hit:FindFirstChild("HitLight"), 2.0, 18)
		shake(0.24, 0.50)

		setDisc(fx.ImpactCrack, hitLook * CFrame.Angles(math.pi / 2, 0, -0.22), 2.4, 0)
		tween(fx.ImpactCrack, 0.09, { Size = Vector3.new(10.2, 0.05, 10.2) }, Enum.EasingStyle.Back)
		task.delay(0.32, function()
			tweenDisc(fx.ImpactCrack, 0.30, 11.8, 1)
		end)

		fx.HitDome.CFrame = CFrame.new(hitPos)
		fx.HitDome.Size = Vector3.new(2.2, 2.2, 2.2)
		fx.HitDome.Transparency = 0.62
		tween(fx.HitDome, 0.34, { Size = Vector3.new(8.5, 8.5, 8.5), Transparency = 1 })

		setDisc(fx.HitShockRing, CFrame.new(hitPos) * CFrame.Angles(0.25, 0, 0.18), 2.6, 0.05)
		tweenDisc(fx.HitShockRing, 0.42, 14.0, 1)
	end,
	Duration = 1.9,
}

-- Abalo do Ceu e da Terra (Barba Branca, Agua assinatura suprema): agarra o ar com as duas maos, inclina o mundo e ergue maremoto!
HANDLERS.CeuETerra = {
	Charge = function(ctx)
		local fx = ctx.fx
		local worldVfx = container()
		local cIce = Color3.fromRGB(235, 250, 255)
		local cSea = Color3.fromRGB(82, 204, 255)
		playSfx(fx.Origin, "ChargeSfx")
		VfxAssets.PlayElementalSfx(fx.Origin, "Shatter", "Charge", 1.25)

		local aRoot = rootOf(ctx.attacker)
		local gy = groundY(ctx.attacker)
		local chargeDur = math.max(0.6, (ctx.timing.Release or 1.38) - (ctx.timing.Charge or 0.28))
		local footBase = Vector3.new(aRoot.Position.X, gy + 0.1, aRoot.Position.Z)

		ImpactJuice.PlayArenaDarken(1.78, Color3.fromRGB(24, 112, 185), 0.60)
		MeshVfx.SpawnLevitatingRocks(worldVfx, footBase, 9.6, 12, chargeDur + 0.28)
		MeshVfx.SpawnAirCrack(worldVfx, leftHandPos(ctx.attacker), aRoot.CFrame.LookVector, 4.6, chargeDur, cIce, cSea)
		MeshVfx.SpawnAirCrack(worldVfx, handPos(ctx.attacker), aRoot.CFrame.LookVector, 4.6, chargeDur, cIce, cSea)
		MeshVfx.SpawnLightning(worldVfx, leftHandPos(ctx.attacker), handPos(ctx.attacker), cIce, cSea, { Count = 2, Thickness = 0.15, Duration = 0.35 })

		fx.Ground.CFrame = CFrame.new(footBase)
		emit(fx.Ground, "SeaSpray", 18)
		task.delay(chargeDur * 0.5, function()
			if not ctx.alive or not alive(ctx.attacker) then return end
			emit(fx.Ground, "SeaSpray", 22)
			MeshVfx.SpawnLightning(worldVfx, leftHandPos(ctx.attacker), handPos(ctx.attacker), cIce, cSea, { Count = 3, Thickness = 0.18, Duration = 0.30 })
		end)

		for _, side in ipairs({ "Left", "Right" }) do
			local core = fx[side .. "Core"]
			local bub = fx[side .. "Bubble"]
			local crk = fx[side .. "SkyCrack"]
			core.Size = Vector3.new(0.24, 0.24, 0.24); core.Transparency = 0.26
			bub.Size = Vector3.new(0.48, 0.48, 0.48); bub.Transparency = 0.52
			tween(core, chargeDur * 0.75, { Size = Vector3.new(0.92, 0.92, 0.92) }, Enum.EasingStyle.Back)
			tween(bub, chargeDur * 0.75, { Size = Vector3.new(1.85, 1.85, 1.85) }, Enum.EasingStyle.Back)
			setDisc(crk, CFrame.new(aRoot.Position), 1.2, 0.05)
			tween(crk, chargeDur * 0.75, { Size = Vector3.new(6.8, 0.05, 6.8) }, Enum.EasingStyle.Back)
		end
		tween(fx.Origin:FindFirstChild("QuakeLight"), 0.5, { Brightness = 1.8 })

		local t0 = os.clock()
		ctx.follow = RunService.RenderStepped:Connect(function()
			if not ctx.alive or not alive(ctx.attacker) then return end
			local r = rootOf(ctx.attacker)
			local lp = leftHandPos(ctx.attacker)
			local rp = handPos(ctx.attacker)
			local pulse = 1 + math.sin((os.clock() - t0) * 28) * 0.08
			fx.Origin.CFrame = CFrame.new(r.Position + Vector3.new(0, 1.5, 0))
			fx.LeftCore.Position = lp
			fx.LeftBubble.Position = lp
			fx.LeftBubble.Size = fx.LeftCore.Size * (2.0 * pulse)
			fx.LeftSkyCrack.CFrame = CFrame.lookAt(lp, lp + r.CFrame.LookVector) * CFrame.Angles(math.pi / 2, 0, 0.25)

			fx.RightCore.Position = rp
			fx.RightBubble.Position = rp
			fx.RightBubble.Size = fx.RightCore.Size * (2.0 * pulse)
			fx.RightSkyCrack.CFrame = CFrame.lookAt(rp, rp + r.CFrame.LookVector) * CFrame.Angles(math.pi / 2, 0, -0.25)
		end)
	end,
	Release = function(ctx)
		local fx = ctx.fx
		local worldVfx = container()
		local cIce = Color3.fromRGB(235, 250, 255)
		local cSea = Color3.fromRGB(82, 204, 255)
		if ctx.follow then
			ctx.follow:Disconnect()
			ctx.follow = nil
		end
		playSfx(fx.Origin, "ReleaseSfx")
		VfxAssets.PlayElementalSfx(fx.Origin, "Shatter", "Release", 1.3)
		VfxAssets.PlayElementalSfx(fx.Origin, "Water", "Release", 1.1)

		for _, side in ipairs({ "Left", "Right" }) do
			tween(fx[side .. "Core"], 0.18, { Size = Vector3.new(2.8, 2.8, 2.8), Transparency = 1 })
			tween(fx[side .. "Bubble"], 0.20, { Size = Vector3.new(4.6, 4.6, 4.6), Transparency = 1 })
			tweenDisc(fx[side .. "SkyCrack"], 0.28, 8.8, 1)
		end
		tween(fx.Origin:FindFirstChild("QuakeLight"), 0.25, { Brightness = 0 })

		local aRoot, tRoot = rootOf(ctx.attacker), rootOf(ctx.target)
		local gy = groundY(ctx.attacker)
		local sFloor = Vector3.new(aRoot.Position.X, gy + 0.08, aRoot.Position.Z)
		local eFloor = Vector3.new(tRoot.Position.X, groundY(ctx.target) + 0.08, tRoot.Position.Z)
		local midFloor = (sFloor + eFloor) * 0.5
		local dist = math.max(4, (eFloor - sFloor).Magnitude)
		local dir = (eFloor - sFloor).Unit
		local right = dir:Cross(Vector3.yAxis)
		local travel = math.max(0.20, (ctx.timing.Impact or 1.72) - (ctx.timing.Release or 1.38))

		-- Duas trincas espaciais gigantes ultra nitidas rasgando o ceu nos flancos + estacas estilizadas em SmoothPlastic!
		MeshVfx.SpawnAirCrack(worldVfx, midFloor - right * 5.4 + Vector3.new(0, 4.4, 0), dir, 8.6, 0.85, cIce, cSea)
		MeshVfx.SpawnAirCrack(worldVfx, midFloor + right * 5.4 + Vector3.new(0, 4.4, 0), dir, 8.6, 0.85, cIce, cSea)
		for k = 1, 3 do
			local u = k / 3.5
			local sp = sFloor:Lerp(eFloor, u)
			task.delay((k - 1) * (travel * 0.28), function()
				if not ctx.alive then return end
				MeshVfx.SpawnAnimatedMesh(worldVfx, "RockSpike", CFrame.new(sp + Vector3.new(0, 1.4, 0)) * CFrame.Angles(0, k * 1.4, 0), {
					Color = Color3.fromRGB(68, 134, 198), Color2 = cIce, Material = Enum.Material.SmoothPlastic, ScaleStart = Vector3.new(1.8, 0.6, 1.8), ScaleEnd = Vector3.new(3.6, 6.2, 3.6), Duration = 0.48, StartTrans = 0.08, EndTrans = 1,
				})
				MeshVfx.EmitFlipbook(worldVfx, sp + Vector3.new(0, 1.6, 0), "WaterSplash4x4", {
					Color1 = cSea, Color2 = Color3.fromRGB(24, 96, 174), Count = 5, SizeStart = 2.2, SizeEnd = 5.2, SpeedMin = 5, SpeedMax = 14, Life = 0.42, Brightness = 1.65, LightEmission = 0.42,
				})
			end)
		end

		-- Fenda tectonica abrindo no chao ate o inimigo
		setDisc(fx.FaultFissure, CFrame.lookAt(midFloor, eFloor), 2.0, 0.02)
		fx.FaultFissure.Size = Vector3.new(3.5, 0.05, 2.0)
		tween(fx.FaultFissure, travel * 0.85, { Size = Vector3.new(7.5, 0.05, dist + 4) })
		task.delay(travel + 0.45, function()
			for _, d in fx.FaultFissure:GetChildren() do
				if d:IsA("Decal") then tween(d, 0.35, { Transparency = 1 }) end
			end
		end)

		-- Duas muralhas de maremoto correndo pelas laterais da fenda!
		for idx, wName in ipairs({ "TsunamiWaveL", "TsunamiWaveR" }) do
			local sgn = if idx == 1 then -1 else 1
			local wave = fx[wName]
			local wStart = sFloor + right * (sgn * 3.8) + Vector3.new(0, 2.4, 0)
			local wEnd = eFloor + right * (sgn * 1.6) + Vector3.new(0, 3.2, 0)
			setDisc(wave, CFrame.lookAt(wStart, wEnd) * CFrame.Angles(math.rad(65), 0, math.rad(sgn * -35)), 6.5, 0.08)
			tween(wave, travel, {
				CFrame = CFrame.lookAt(wEnd, wEnd + dir) * CFrame.Angles(math.rad(65), 0, math.rad(sgn * -20)),
				Size = Vector3.new(10.5, 0.05, 10.5),
			})
			task.delay(travel, function()
				tweenDisc(wave, 0.22, 12.0, 1)
			end)
		end
		shake(0.22, 0.38)
	end,
	Impact = function(ctx)
		local fx = ctx.fx
		local worldVfx = container()
		local cIce = Color3.fromRGB(235, 250, 255)
		local cSea = Color3.fromRGB(82, 204, 255)
		local tRoot = rootOf(ctx.target)
		local floorCenter = Vector3.new(tRoot.Position.X, groundY(ctx.target) + 0.09, tRoot.Position.Z)
		local hitPos = floorCenter + Vector3.new(0, 2.2, 0)

		fx.Hit.CFrame = CFrame.new(hitPos)
		playSfx(fx.Hit, "ImpactSfx")
		VfxAssets.PlayElementalSfx(fx.Hit, "Shatter", "Impact", 1.35)
		VfxAssets.PlayElementalSfx(fx.Hit, "Water", "Impact", 1.15)
		ImpactJuice.PlayImpactFrame("Signature", cIce)
		hitAllTargets(ctx, { Heavy = true, Crit = true, Color = cSea })

		-- Cataclisma nitido: gigantesca rachadura no ar de vidro estilhacado 100% visivel (sem domos brancos cegantes por cima!), estacas SmoothPlastic e maremoto!
		MeshVfx.SpawnAirCrack(worldVfx, hitPos + Vector3.new(0, 1.8, 0), Vector3.new(1, 0.12, 0), 10.6, 0.95, cIce, cSea)
		MeshVfx.SpawnAnimatedMesh(worldVfx, "ImpactRing", CFrame.new(floorCenter + Vector3.new(0, 0.5, 0)), {
			Color = cSea, Color2 = cIce, ScaleStart = Vector3.new(3.2, 0.8, 3.2), ScaleEnd = Vector3.new(22.0, 2.0, 22.0), SpinRate = Vector3.new(0, 6, 0), StartTrans = 0.52, Duration = 0.56,
		})
		for i = 1, 4 do
			local ang = (i - 1) * (math.pi * 0.5) + 0.35
			local sp = floorCenter + Vector3.new(math.cos(ang) * 5.2, 1.4, math.sin(ang) * 5.2)
			MeshVfx.SpawnAnimatedMesh(worldVfx, "RockSpike", CFrame.new(sp) * CFrame.Angles(0, ang, math.rad(14)), {
				Color = Color3.fromRGB(64, 130, 198), Color2 = cIce, Material = Enum.Material.SmoothPlastic, ScaleStart = Vector3.new(2.0, 0.8, 2.0), ScaleEnd = Vector3.new(4.4, 7.8, 4.4), Duration = 0.60, StartTrans = 0.08, EndTrans = 1,
			})
		end
		MeshVfx.SpawnGroundImpact(worldVfx, floorCenter, { Radius = 13.5, RockCount = 18, Duration = 1.6, DustColor = cSea })
		MeshVfx.EmitFlipbook(worldVfx, hitPos, "WaterSplash4x4", {
			Color1 = cSea, Color2 = Color3.fromRGB(22, 92, 172), Count = 8, SizeStart = 3.4, SizeEnd = 8.4, SpeedMin = 6, SpeedMax = 18, Life = 0.52, Brightness = 1.75, LightEmission = 0.42,
		})
		MeshVfx.EmitFlipbook(worldVfx, hitPos, "Explosion4x4", {
			Color1 = cSea, Color2 = Color3.fromRGB(20, 76, 152), Count = 6, SizeStart = 2.8, SizeEnd = 7.2, SpeedMin = 5, SpeedMax = 16, Life = 0.46, Brightness = 1.80, LightEmission = 0.45,
		})

		emit(fx.Hit, "CrackFlash", 4)
		emit(fx.Hit, "EruptShards", 40)
		emit(fx.Hit, "GeyserMist", 24)
		pulseLight(fx.Hit:FindFirstChild("HitLight"), 2.0, 22)
		shake(0.28, 0.62)

		setDisc(fx.CraterCrack1, CFrame.new(floorCenter), 3.0, 0)
		setDisc(fx.CraterCrack2, CFrame.new(floorCenter + Vector3.new(0, 0.05, 0)) * CFrame.Angles(0, 0.9, 0), 2.8, 0.05)
		tween(fx.CraterCrack1, 0.12, { Size = Vector3.new(14.5, 0.05, 14.5) }, Enum.EasingStyle.Back)
		tween(fx.CraterCrack2, 0.14, { Size = Vector3.new(13.0, 0.05, 13.0) }, Enum.EasingStyle.Back)
		task.delay(0.55, function()
			tweenDisc(fx.CraterCrack1, 0.40, 16.0, 1)
			tweenDisc(fx.CraterCrack2, 0.40, 14.5, 1)
		end)

		fx.QuakeGeyserShell.CFrame = CFrame.new(floorCenter + Vector3.new(0, 1.5, 0))
		fx.QuakeGeyserShell.Size = Vector3.new(3.8, 3.8, 3.8)
		fx.QuakeGeyserShell.Transparency = 0.68
		tween(fx.QuakeGeyserShell, 0.46, { Size = Vector3.new(13.5, 12.0, 13.5), Transparency = 1 })

		setDisc(fx.MegaShock1, CFrame.new(floorCenter + Vector3.new(0, 0.12, 0)), 3.2, 0.02)
		setDisc(fx.MegaShock2, CFrame.new(hitPos) * CFrame.Angles(0.22, 0.5, -0.18), 2.5, 0.08)
		tweenDisc(fx.MegaShock1, 0.48, 19.0, 1)
		tweenDisc(fx.MegaShock2, 0.54, 15.0, 1)
	end,
	Duration = 2.2,
}

-- Corte Murakumo (Barba Branca, Neutro): bisento revestido de terremoto dispara onda crescente cortante!
local function setBackBisentoHidden(model: Model?, hidden: boolean)
	local mf = model and model:FindFirstChild("Marineford3D")
	local backB = mf and mf:FindFirstChild("Murakumogiri_Acc")
	if not backB then
		return
	end
	for _, p in ipairs(backB:GetDescendants()) do
		if p:IsA("BasePart") and p.Name ~= "Bisento_Anchor" then
			p.LocalTransparencyModifier = if hidden then 1 else 0
		end
	end
end

HANDLERS.CorteMurakumo = {
	Charge = function(ctx)
		local fx = ctx.fx
		setBackBisentoHidden(ctx.attacker, true)
		ctx.onCleanup = function()
			setBackBisentoHidden(ctx.attacker, false)
		end
		playSfx(fx.Origin, "ChargeSfx")
		VfxAssets.PlayElementalSfx(fx.Origin, "Blade", "Charge", 1.05)
		tween(fx.Origin:FindFirstChild("BladeLight"), 0.25, { Brightness = 4 })
		emit(fx.Origin, "BladeGather", 22)

		fx.BisentoShaft.Transparency = 0.05
		fx.BisentoBlade.Transparency = 0.02
		fx.BladeQuakeOrb.Transparency = 0.28
		fx.BladeQuakeOrb.Size = Vector3.new(0.6, 0.6, 0.6)
		tween(fx.BladeQuakeOrb, 0.35, { Size = Vector3.new(2.4, 2.4, 2.4) }, Enum.EasingStyle.Back)

		ctx.follow = RunService.RenderStepped:Connect(function()
			if not ctx.alive or not alive(ctx.attacker) then return end
			local lp = leftHandPos(ctx.attacker)
			local rp = handPos(ctx.attacker)
			local mid = (lp + rp) * 0.5
			local axis = (lp - rp)
			axis = if axis.Magnitude > 0.1 then axis.Unit else rootOf(ctx.attacker).CFrame.RightVector
			local bladePos = mid + axis * 3.2
			fx.Origin.CFrame = CFrame.new(bladePos)
			fx.BisentoShaft.CFrame = CFrame.lookAt(mid, bladePos) * CFrame.Angles(0, math.pi / 2, 0)
			fx.BisentoBlade.CFrame = CFrame.lookAt(bladePos, bladePos + axis)
			fx.BladeQuakeOrb.Position = bladePos
		end)
	end,
	Release = function(ctx)
		local fx = ctx.fx
		local worldVfx = container()
		local cIce = Color3.fromRGB(220, 248, 255)
		local cCyan = Color3.fromRGB(115, 222, 255)
		if ctx.follow then
			ctx.follow:Disconnect()
			ctx.follow = nil
		end
		playSfx(fx.Origin, "ReleaseSfx")
		VfxAssets.PlayElementalSfx(fx.Origin, "Blade", "Release", 1.15)
		tween(fx.BisentoShaft, 0.18, { Transparency = 1 })
		tween(fx.BisentoBlade, 0.18, { Transparency = 1 })
		tween(fx.BladeQuakeOrb, 0.18, { Size = Vector3.new(3.6, 3.6, 3.6), Transparency = 1 })
		tween(fx.Origin:FindFirstChild("BladeLight"), 0.2, { Brightness = 0 })

		local aRoot = rootOf(ctx.attacker)
		local startPos = aRoot.CFrame:PointToWorldSpace(Vector3.new(0, 0.6, -2.4))
		local endPos = targetCenter(ctx.target)
		local travel = math.max(0.16, (ctx.timing.Impact or 1.15) - (ctx.timing.Release or 0.85))
		local lookCF = CFrame.lookAt(startPos, endPos)

		MeshVfx.SpawnAnimatedMesh(worldVfx, "SlashCrescent", lookCF * CFrame.Angles(0, 0, math.rad(-14)), {
			Color = cCyan, Color2 = cIce, ScaleStart = Vector3.new(3.6, 1.8, 3.6), ScaleEnd = Vector3.new(11.5, 2.8, 11.5), SpinRate = Vector3.new(0, 14, 0), Duration = travel + 0.16,
		})

		setDisc(fx.SlashWave, lookCF * CFrame.Angles(0, 0, math.rad(-14)), 5.8, 0.02)
		setDisc(fx.SlashWake, lookCF * CFrame.Angles(0, 0, math.rad(14)), 4.8, 0.16)
		fx.SlashWave.SlashTrail.Enabled = true

		local t0 = os.clock()
		ctx.follow = RunService.RenderStepped:Connect(function()
			if not ctx.alive then return end
			local a = math.clamp((os.clock() - t0) / travel, 0, 1)
			local pos = startPos:Lerp(endPos, a)
			local cf = CFrame.lookAt(pos, pos + lookCF.LookVector)
			fx.SlashWave.CFrame = cf * CFrame.Angles(0, 0, math.rad(-14))
			fx.SlashWake.CFrame = cf * CFrame.new(0, 0, 1.1) * CFrame.Angles(0, 0, math.rad(14))
			local sz = 5.8 + a * 2.8
			fx.SlashWave.Size = Vector3.new(sz, 0.05, sz)
			fx.SlashWake.Size = Vector3.new(sz * 0.85, 0.05, sz * 0.85)
			if a >= 1 and ctx.follow then
				ctx.follow:Disconnect()
				ctx.follow = nil
			end
		end)
	end,
	Impact = function(ctx)
		local fx = ctx.fx
		local worldVfx = container()
		local cIce = Color3.fromRGB(225, 248, 255)
		local cCyan = Color3.fromRGB(115, 222, 255)
		if ctx.follow then
			ctx.follow:Disconnect()
			ctx.follow = nil
		end
		local hitPos = targetCenter(ctx.target)
		local aPos = rootOf(ctx.attacker).Position
		local hitLook = CFrame.lookAt(hitPos, Vector3.new(aPos.X, hitPos.Y, aPos.Z))
		fx.SlashWave.SlashTrail.Enabled = false
		tweenDisc(fx.SlashWave, 0.14, 10.2, 1)
		tweenDisc(fx.SlashWake, 0.14, 8.8, 1)

		fx.Hit.CFrame = CFrame.new(hitPos)
		playSfx(fx.Hit, "ImpactSfx")
		VfxAssets.PlayElementalSfx(fx.Hit, "Blade", "Impact", 1.15)
		VfxAssets.PlayElementalSfx(fx.Hit, "Shatter", "Impact", 0.85)
		ImpactJuice.PlayImpactFrame("Crit", cIce)
		hitAllTargets(ctx, { Heavy = true, Color = cCyan })

		MeshVfx.SpawnAirCrack(worldVfx, hitPos, hitLook.LookVector, 5.8, 0.48, cIce, cCyan)
		MeshVfx.SpawnAnimatedMesh(worldVfx, "SlashCrescent", hitLook * CFrame.Angles(0, 0, math.rad(64)), {
			Color = cCyan, Color2 = Color3.new(1, 1, 1), ScaleStart = Vector3.new(2.8, 1.8, 2.8), ScaleEnd = Vector3.new(10.5, 2.6, 10.5), SpinRate = Vector3.new(0, -14, 0), Duration = 0.30,
		})
		MeshVfx.EmitFlipbook(worldVfx, hitPos, "SlashArc4x4", {
			Color1 = Color3.new(1, 1, 1), Color2 = cCyan, Count = 8, SizeStart = 3.0, SizeEnd = 6.6, Life = 0.34, Brightness = 4.8,
		})

		emit(fx.Hit, "SlashStar", 6)
		emit(fx.Hit, "CutSparks", 32)
		pulseLight(fx.Hit:FindFirstChild("HitLight"), 4.0, 20)
		shake(0.18, 0.38)

		fx.SlashCut.CFrame = CFrame.new(hitPos) * CFrame.Angles(0, 0, math.rad(68))
		fx.SlashCut.Size = Vector3.new(0.24, 0.6, 0.24)
		fx.SlashCut.Transparency = 0
		tween(fx.SlashCut, 0.10, { Size = Vector3.new(0.28, 7.2, 0.28) })
		task.delay(0.12, function()
			tween(fx.SlashCut, 0.22, { Size = Vector3.new(0.06, 8.4, 0.06), Transparency = 1 })
		end)

		setDisc(fx.HitShock, CFrame.new(hitPos) * CFrame.Angles(0.2, 0, -0.25), 2.0, 0.05)
		tweenDisc(fx.HitShock, 0.34, 10.5, 1)
	end,
	Duration = 1.3,
}

-- Haki do Conquistador (Barba Branca, suporte +1 Ataque): pressao imperial prolongada com relampagos rubro-negros cortando toda a arena ate o horizonte!
local function findOpposingActors(attacker: Model, fwd: Vector3): { Model }
	local out = {}
	local aRoot = rootOf(attacker)
	local folder = attacker and attacker.Parent
	if not aRoot or not folder then
		return out
	end
	for _, ch in ipairs(folder:GetChildren()) do
		if ch:IsA("Model") and ch ~= attacker then
			local r = rootOf(ch)
			if r then
				local delta = r.Position - aRoot.Position
				if delta.Magnitude > 3 and delta:Dot(fwd) > 2 then
					table.insert(out, ch)
				end
			end
		end
	end
	return out
end

HANDLERS.HakiDoConquistador = {
	Charge = function(ctx)
		local fx = ctx.fx
		local worldVfx = container()
		local cBlack = Color3.fromRGB(8, 2, 4)
		local cCrim = Color3.fromRGB(255, 16, 42)
		playSfx(fx.Origin, "ChargeSfx")
		VfxAssets.PlayElementalSfx(fx.Origin, "Dark", "Charge", 1.25)
		local aRoot = rootOf(ctx.attacker)
		local floorPos = Vector3.new(aRoot.Position.X, groundY(ctx.attacker) + 0.08, aRoot.Position.Z)
		local centerPos = aRoot.Position + Vector3.new(0, 1.0, 0)
		ImpactJuice.PlayArenaDarken(2.05, Color3.fromRGB(150, 8, 26), 0.64)
		MeshVfx.SpawnLevitatingRocks(worldVfx, floorPos, 9.5, 12, 1.55, {
			Color = Color3.fromRGB(52, 44, 58),
			AccentColor = cCrim,
		})
		MeshVfx.SpawnAnimatedMesh(worldVfx, "AuraShell", CFrame.new(centerPos), {
			Color = cCrim, Color2 = cBlack, ScaleStart = Vector3.new(2.2, 2.6, 2.2), ScaleEnd = Vector3.new(6.8, 7.2, 6.8), SpinRate = Vector3.new(0, 6, 0), Duration = 0.68, StartTrans = 0.25, EndTrans = 0.92,
		})
		-- Primeiros riscos rubro-negros estalando ao redor do corpo durante o carregamento
		for i = 1, 5 do
			local ang = (i - 1) * (math.pi * 2 / 5) + 0.3
			local pEnd = centerPos + Vector3.new(math.cos(ang) * 11, 3.5 + (i % 3) * 2.4, math.sin(ang) * 11)
			MeshVfx.SpawnLightning(worldVfx, centerPos, pEnd, cBlack, cCrim, {
				Count = 1, Thickness = 0.28, Duration = 0.48, Subdivisions = 3, Jitter = 1.6, BranchChance = 0.55, OuterTransparency = 0.16,
			})
		end
		fx.Origin.CFrame = CFrame.new(aRoot.Position)
		emit(fx.Origin, "DarkFlames", 28)
		emit(fx.Origin, "HakiBolts", 14)
	end,
	Release = function(ctx)
		local fx = ctx.fx
		local worldVfx = container()
		local cBlack = Color3.fromRGB(6, 1, 3)
		local cCrim = Color3.fromRGB(255, 16, 40)
		playSfx(fx.Origin, "ReleaseSfx")
		VfxAssets.PlayElementalSfx(fx.Origin, "Dark", "Release", 1.35)
		VfxAssets.PlayElementalSfx(fx.Origin, "Shatter", "Impact", 1.10)
		local aRoot = rootOf(ctx.attacker)
		local gy = groundY(ctx.attacker)
		local floorPos = Vector3.new(aRoot.Position.X, gy + 0.08, aRoot.Position.Z)
		local centerPos = aRoot.Position + Vector3.new(0, 1.3, 0)
		local fwd = flat(aRoot.CFrame.LookVector)
		if fwd.Magnitude < 0.05 then
			fwd = Vector3.new(1, 0, 0)
		end
		local right = Vector3.new(-fwd.Z, 0, fwd.X)
		local foes = findOpposingActors(ctx.attacker, fwd)

		fx.Origin.CFrame = CFrame.new(aRoot.Position)
		emit(fx.Origin, "HakiBolts", 26)
		emit(fx.Origin, "DarkFlames", 40)
		emit(fx.Origin, "CrimsonSparks", 48)
		pulseLight(fx.Origin:FindFirstChild("HakiLight"), 5.5, 34)
		ImpactJuice.PlayImpactFrame("Signature", cCrim)
		shake(0.32, 0.58)

		local function launchHakiWave(distFar: number, boltThick: number, boltDur: number, jitterAmt: number)
			-- 1) Riscos colossais de Haki do Conquistador rasgando em frente, passando pelos adversarios ate o fim do cenario!
			local lanes = { -14, -5.5, 0, 5.5, 14 }
			for idx, lat in ipairs(lanes) do
				local hEnd = 2.0 + ((idx % 3) * 2.8)
				local pEnd = centerPos + fwd * (distFar + (idx % 2) * 14) + right * lat + Vector3.new(0, hEnd, 0)
				MeshVfx.SpawnLightning(worldVfx, centerPos, pEnd, cBlack, cCrim, {
					Count = 1, Thickness = boltThick, Duration = boltDur, Subdivisions = 4, Jitter = jitterAmt, BranchChance = 0.68, BranchScale = 0.34, OuterTransparency = 0.12,
				})
			end
			-- 2) Raios diretos pressionando cada adversario visivel + explosao de eletricidade rubra nele
			for _, foeM in ipairs(foes) do
				if alive(foeM) then
					local fPos = targetCenter(foeM)
					MeshVfx.SpawnLightning(worldVfx, centerPos, fPos + Vector3.new(0, 0.6, 0), cBlack, cCrim, {
						Count = 2, Thickness = boltThick * 1.12, Duration = boltDur, Subdivisions = 4, Jitter = 2.2, BranchChance = 0.72, BranchScale = 0.38, OuterTransparency = 0.10,
					})
					-- Prolonga o risco alem do oponente ate o fundo da arena!
					MeshVfx.SpawnLightning(worldVfx, fPos, fPos + fwd * 36 + Vector3.new(0, 3.2, 0), cBlack, cCrim, {
						Count = 1, Thickness = boltThick * 0.92, Duration = boltDur * 0.95, Subdivisions = 3, Jitter = 2.8, BranchChance = 0.55, OuterTransparency = 0.14,
					})
					MeshVfx.EmitFlipbook(worldVfx, fPos, "Electric4x4", {
						Color1 = cCrim, Color2 = cBlack, Count = 8, SizeStart = 2.4, SizeEnd = 6.2, SpeedMin = 4, SpeedMax = 14, Life = 0.48, Brightness = 5.0,
					})
				end
			end
			-- 3) Raios laterais e aereos rasgando o ceu da arena
			for i = 1, 4 do
				local ang = (i - 0.5) * (math.pi * 0.5) + 0.35
				local pSky = centerPos + (fwd * math.cos(ang) + right * math.sin(ang)) * 28 + Vector3.new(0, 9.5 + (i % 2) * 5.0, 0)
				MeshVfx.SpawnLightning(worldVfx, centerPos, pSky, cBlack, cCrim, {
					Count = 1, Thickness = boltThick * 0.85, Duration = boltDur * 0.9, Subdivisions = 3, Jitter = 2.4, BranchChance = 0.50, OuterTransparency = 0.15,
				})
			end
		end

		-- Onda 1: Detonacao inicial cortando toda a arena (52-66 studs)
		launchHakiWave(54, 0.44, 0.62, 3.2)

		MeshVfx.SpawnAnimatedMesh(worldVfx, "ShockDome", CFrame.new(floorPos + Vector3.new(0, 0.6, 0)), {
			Color = cCrim, Color2 = cBlack, ScaleStart = Vector3.new(3.0, 2.5, 3.0), ScaleEnd = Vector3.new(24.0, 16.5, 24.0), Duration = 0.68, StartTrans = 0.14, EndTrans = 1,
		})
		MeshVfx.SpawnAnimatedMesh(worldVfx, "ImpactRing", CFrame.new(floorPos + Vector3.new(0, 0.25, 0)), {
			Color = cCrim, Color2 = cBlack, ScaleStart = Vector3.new(2.8, 0.9, 2.8), ScaleEnd = Vector3.new(28.0, 2.2, 28.0), SpinRate = Vector3.new(0, 8, 0), Duration = 0.72,
		})
		MeshVfx.EmitFlipbook(worldVfx, centerPos, "Electric4x4", {
			Color1 = cCrim, Color2 = cBlack, Count = 14, SizeStart = 3.2, SizeEnd = 8.4, SpeedMin = 6, SpeedMax = 20, Life = 0.54, Brightness = 5.2,
		})

		-- Onda 2 (+0.28s): Pressao sustentada varrendo ate o horizonte (60-74 studs) + tremer oponentes
		task.delay(0.28, function()
			if not alive(ctx.attacker) then
				return
			end
			launchHakiWave(62, 0.48, 0.64, 3.6)
			MeshVfx.SpawnAnimatedMesh(worldVfx, "ImpactRing", CFrame.new(floorPos + Vector3.new(0, 0.4, 0)), {
				Color = cCrim, Color2 = cBlack, ScaleStart = Vector3.new(3.5, 0.8, 3.5), ScaleEnd = Vector3.new(34.0, 2.4, 34.0), SpinRate = Vector3.new(0, -7, 0), Duration = 0.65,
			})
			shake(0.22, 0.40)
			for _, foeM in ipairs(foes) do
				if alive(foeM) then
					ImpactJuice.PlayHitReaction(foeM, ctx.attacker, { Heavy = true, Color = cCrim })
				end
			end
		end)

		fx.ConquerorDome.CFrame = CFrame.new(aRoot.Position + Vector3.new(0, 0.5, 0))
		fx.ConquerorDome.Size = Vector3.new(2.8, 2.8, 2.8)
		fx.ConquerorDome.Transparency = 0.14
		tween(fx.ConquerorDome, 0.68, { Size = Vector3.new(18.0, 14.0, 18.0), Transparency = 1 })

		for i = 1, 4 do
			local bolt = fx["BoltArc" .. i]
			local ang = (i - 0.5) * (math.pi * 0.5)
			local bPos = floorPos + Vector3.new(math.cos(ang) * 3.4, 4.0, math.sin(ang) * 3.4)
			setDisc(bolt, CFrame.lookAt(bPos, aRoot.Position + Vector3.new(0, 4.0, 0)) * CFrame.Angles(math.pi / 2, 0, math.rad((i % 2 == 0 and 18 or -18))), 5.2, 0)
			tween(bolt, 0.22, { Size = Vector3.new(9.2, 0.05, 9.2) })
			task.delay(0.32, function()
				tweenDisc(bolt, 0.36, 11.0, 1)
			end)
		end

		setDisc(fx.HakiRing1, CFrame.new(floorPos), 2.8, 0.02)
		setDisc(fx.HakiRing2, CFrame.new(floorPos + Vector3.new(0, 0.14, 0)) * CFrame.Angles(0, 0.7, 0), 2.2, 0.08)
		tweenDisc(fx.HakiRing1, 0.68, 22.0, 1)
		tweenDisc(fx.HakiRing2, 0.80, 18.0, 1)
	end,
	Impact = function(ctx)
		local fx = ctx.fx
		local worldVfx = container()
		if alive(ctx.attacker) then
			local cBlack = Color3.fromRGB(6, 1, 3)
			local cCrim = Color3.fromRGB(255, 16, 40)
			local aRoot = rootOf(ctx.attacker)
			local centerPos = aRoot.Position + Vector3.new(0, 1.3, 0)
			local fwd = flat(aRoot.CFrame.LookVector)
			if fwd.Magnitude < 0.05 then
				fwd = Vector3.new(1, 0, 0)
			end
			local right = Vector3.new(-fwd.Z, 0, fwd.X)
			fx.Origin.CFrame = CFrame.new(aRoot.Position)
			emit(fx.Origin, "HakiBolts", 20)
			emit(fx.Origin, "CrimsonSparks", 34)
			VfxAssets.PlayElementalSfx(fx.Origin, "Dark", "Impact", 1.15)
			-- Onda 3 (Crescendo final): 4 riscos gigantescos varrendo ate 72 studs no fundo da arena!
			for idx, lat in ipairs({ -16, -4, 4, 16 }) do
				local pFar = centerPos + fwd * 70 + right * lat + Vector3.new(0, 2.5 + (idx % 2) * 4.0, 0)
				MeshVfx.SpawnLightning(worldVfx, centerPos, pFar, cBlack, cCrim, {
					Count = 1, Thickness = 0.46, Duration = 0.62, Subdivisions = 4, Jitter = 3.8, BranchChance = 0.62, BranchScale = 0.32, OuterTransparency = 0.12,
				})
			end
		end
	end,
	Duration = 2.25,
}

--------------------------------------------------------------------
-- Golpes Basicos Compartilhados: ESPADACHIM (identicos para todos os Espadachins)
--------------------------------------------------------------------

-- Corte Rapido (Espadachim basico #1): brilho metalico na lamina -> onda crescente diagonal -> rasgo cel + faiscas
HANDLERS.CorteBasico = {
	Charge = function(ctx)
		local fx = ctx.fx
		playSfx(fx.Origin, "ChargeSfx")
		local hp = handPos(ctx.attacker)
		fx.Origin.CFrame = CFrame.new(hp)
		emit(fx.Origin, "DrawGlint", 5)
		emit(fx.Origin, "SteelGather", 12)
		pulseLight(fx.Origin:FindFirstChild("DrawLight"), 2.4, 9)
	end,
	Release = function(ctx)
		local fx = ctx.fx
		playSfx(fx.Origin, "ReleaseSfx")
		local aRoot = rootOf(ctx.attacker)
		local startPos = aRoot.CFrame:PointToWorldSpace(Vector3.new(0.4, 0.7, -2.0))
		local endPos = targetCenter(ctx.target)
		local lookCF = CFrame.lookAt(startPos, endPos)
		local travel = math.max(0.09, (ctx.timing.Impact or 0.38) - (ctx.timing.Release or 0.28))

		setDisc(fx.SlashArc, lookCF * CFrame.Angles(0, 0, math.rad(-28)), 4.6, 0.02)
		fx.SlashArc.SlashTrail.Enabled = true

		-- Dois riscos de vento cel acompanhando o corte
		for i = 1, 2 do
			local ws = fx["WindStreak" .. i]
			local offX = if i == 1 then -0.8 else 0.8
			local offY = if i == 1 then 0.5 else -0.4
			ws.CFrame = lookCF * CFrame.new(offX, offY, -0.4)
			ws.Size = Vector3.new(0.10, 0.10, 0.8)
			ws.Transparency = 0.12
			tween(ws, travel + 0.06, {
				CFrame = CFrame.lookAt(endPos, endPos + lookCF.LookVector) * CFrame.new(offX * 0.4, offY * 0.4, 0.6),
				Size = Vector3.new(0.05, 0.05, 4.4),
				Transparency = 1,
			})
		end

		local t0 = os.clock()
		ctx.follow = RunService.RenderStepped:Connect(function()
			if not ctx.alive then return end
			local a = math.clamp((os.clock() - t0) / travel, 0, 1)
			local eased = 1 - (1 - a) * (1 - a)
			local pos = startPos:Lerp(endPos, eased)
			local cf = CFrame.lookAt(pos, pos + lookCF.LookVector)
			fx.SlashArc.CFrame = cf * CFrame.Angles(0, 0, math.rad(-28))
			local sz = 4.6 + eased * 2.4
			fx.SlashArc.Size = Vector3.new(sz, 0.05, sz)
			if a >= 1 and ctx.follow then
				ctx.follow:Disconnect()
				ctx.follow = nil
			end
		end)
	end,
	Impact = function(ctx)
		local fx = ctx.fx
		if ctx.follow then
			ctx.follow:Disconnect()
			ctx.follow = nil
		end
		local hitPos = targetCenter(ctx.target)
		local aPos = rootOf(ctx.attacker).Position
		local hitLook = CFrame.lookAt(hitPos, Vector3.new(aPos.X, hitPos.Y, aPos.Z))

		fx.SlashArc.SlashTrail.Enabled = false
		tweenDisc(fx.SlashArc, 0.12, 8.2, 1)

		fx.Hit.CFrame = hitLook
		VfxAssets.PlayElementalSfx(fx.Hit, "Blade", "Impact", 1.0, 1.12)
		CombatAnimator.Hitstop(ctx.attacker, 0.048)
		emit(fx.Hit, "SlashStar", 4)
		emit(fx.Hit, "SteelSparks", 24)
		emit(fx.Hit, "HitDust", 12)
		pulseLight(fx.Hit:FindFirstChild("HitLight"), 3.8, 15)
		springShake(0.30, 0.24, 46, 13, 0.9)
		MeshVfx.SpawnAnimatedMesh(fx, "SlashCrescent", hitLook * CFrame.Angles(0, 0, math.rad(-32)), {
			Color = Color3.fromRGB(150, 224, 255), Color2 = Color3.new(1, 1, 1),
			ScaleStart = Vector3.new(2.2, 1.4, 2.2), ScaleEnd = Vector3.new(7.4, 2.0, 7.4),
			SpinRate = Vector3.new(0, 10, 0), Duration = 0.26,
		})
		MeshVfx.EmitFlipbook(fx, hitPos, "SlashArc4x4", {
			Color1 = Color3.fromRGB(215, 244, 255), Color2 = Color3.fromRGB(108, 198, 255), Count = 6, SizeStart = 2.6, SizeEnd = 5.0, Life = 0.28, Brightness = 4.4,
		})
		MeshVfx.EmitFlipbook(fx, hitPos, "ImpactStar4x4", {
			Color1 = Color3.new(1, 1, 1), Color2 = Color3.fromRGB(145, 220, 255), Count = 6, SizeStart = 1.6, SizeEnd = 3.8, Life = 0.26, Brightness = 4.2,
		})

		-- Rasgo neon diagonal limpo atravessando o inimigo
		fx.SlashMark.CFrame = hitLook * CFrame.new(0, 0.1, -0.7) * CFrame.Angles(0, 0, math.rad(42))
		fx.SlashMark.Size = Vector3.new(0.22, 0.5, 0.12)
		fx.SlashMark.Transparency = 0
		tween(fx.SlashMark, 0.07, { Size = Vector3.new(0.24, 6.2, 0.12) }, Enum.EasingStyle.Exponential)
		task.delay(0.09, function()
			tween(fx.SlashMark, 0.18, { Size = Vector3.new(0.04, 7.2, 0.05), Transparency = 1 })
		end)

		setDisc(fx.HitShock, hitLook * CFrame.Angles(math.pi / 2, 0, math.rad(22)), 1.4, 0.06)
		tweenDisc(fx.HitShock, 0.28, 7.6, 1)
	end,
	Duration = 0.95,
}

-- Corte Cruzado (Espadachim basico #2): dois cortes diagonais rapidos formando um X luminoso com impacto cruzado!
HANDLERS.CorteCruzado = {
	Charge = function(ctx)
		local fx = ctx.fx
		playSfx(fx.Origin, "ChargeSfx")
		local hp = handPos(ctx.attacker)
		fx.Origin.CFrame = CFrame.new(hp)
		emit(fx.Origin, "BladeCharge", 18)
		emit(fx.Origin, "DrawGlint", 5)
		pulseLight(fx.Origin:FindFirstChild("ChargeLight"), 3.0, 11)
	end,
	Release = function(ctx)
		local fx = ctx.fx
		local aRoot = rootOf(ctx.attacker)
		local startPos = aRoot.CFrame:PointToWorldSpace(Vector3.new(0, 0.65, -2.0))
		local endPos = targetCenter(ctx.target)
		local lookCF = CFrame.lookAt(startPos, endPos)
		local totalSpan = math.max(0.24, (ctx.timing.Impact or 0.62) - (ctx.timing.Release or 0.34))
		local flight = math.max(0.11, totalSpan * 0.56)

		local function launchWave(part: BasePart, rollDeg: number, delayT: number)
			task.delay(delayT, function()
				if not ctx.alive then return end
				playSfx(fx.Origin, "ReleaseSfx")
				setDisc(part, lookCF * CFrame.Angles(0, 0, math.rad(rollDeg)), 4.8, 0.02)
				local tr = part:FindFirstChild("SlashTrail")
				if tr and tr:IsA("Trail") then
					tr.Enabled = true
				end
				local t0 = os.clock()
				local conn
				conn = RunService.RenderStepped:Connect(function()
					if not ctx.alive then
						conn:Disconnect()
						return
					end
					local a = math.clamp((os.clock() - t0) / flight, 0, 1)
					local eased = 1 - (1 - a) * (1 - a)
					local pos = startPos:Lerp(endPos, eased)
					part.CFrame = CFrame.lookAt(pos, pos + lookCF.LookVector) * CFrame.Angles(0, 0, math.rad(rollDeg))
					local sz = 4.8 + eased * 2.8
					part.Size = Vector3.new(sz, 0.05, sz)
					if a >= 1 then
						conn:Disconnect()
						if tr and tr:IsA("Trail") then
							tr.Enabled = false
						end
						tweenDisc(part, 0.12, 8.8, 1)
					end
				end)
			end)
		end

		launchWave(fx.SlashArcA, -38, 0)
		launchWave(fx.SlashArcB, 38, totalSpan * 0.42)
	end,
	Impact = function(ctx)
		local fx = ctx.fx
		local hitPos = targetCenter(ctx.target)
		local aPos = rootOf(ctx.attacker).Position
		local hitLook = CFrame.lookAt(hitPos, Vector3.new(aPos.X, hitPos.Y, aPos.Z))

		fx.Hit.CFrame = hitLook
		VfxAssets.PlayElementalSfx(fx.Hit, "Blade", "Impact", 1.15, 0.98)
		CombatAnimator.Hitstop(ctx.attacker, 0.058)
		ImpactJuice.PlayImpactFrame("Crit", Color3.fromRGB(185, 238, 255))
		fovPunch(-3.6, 0.05, 0.22)
		springShake(0.44, 0.30, 44, 11, 1.4)
		MeshVfx.SpawnAnimatedMesh(fx, "SlashCrescent", hitLook * CFrame.Angles(0, 0, math.rad(42)), {
			Color = Color3.fromRGB(130, 218, 255), Color2 = Color3.new(1, 1, 1),
			ScaleStart = Vector3.new(2.4, 1.5, 2.4), ScaleEnd = Vector3.new(8.6, 2.2, 8.6),
			SpinRate = Vector3.new(0, 12, 0), Duration = 0.28,
		})
		MeshVfx.SpawnAnimatedMesh(fx, "SlashCrescent", hitLook * CFrame.Angles(0, 0, math.rad(-42)), {
			Color = Color3.fromRGB(210, 245, 255), Color2 = Color3.fromRGB(115, 210, 255),
			ScaleStart = Vector3.new(2.4, 1.5, 2.4), ScaleEnd = Vector3.new(8.6, 2.2, 8.6),
			SpinRate = Vector3.new(0, -12, 0), Duration = 0.30,
		})
		MeshVfx.EmitFlipbook(fx, hitPos, "SlashArc4x4", {
			Color1 = Color3.new(1, 1, 1), Color2 = Color3.fromRGB(115, 212, 255), Count = 8, SizeStart = 3.0, SizeEnd = 6.0, Life = 0.32, Brightness = 4.6,
		})
		MeshVfx.EmitFlipbook(fx, hitPos, "ImpactStar4x4", {
			Color1 = Color3.new(1, 1, 1), Color2 = Color3.fromRGB(165, 232, 255), Count = 8, SizeStart = 2.2, SizeEnd = 4.8, Life = 0.30, Brightness = 4.5,
		})

		emit(fx.Hit, "CrossStar", 6)
		emit(fx.Hit, "CrossSparks", 32)
		emit(fx.Hit, "VaporDust", 16)
		pulseLight(fx.Hit:FindFirstChild("HitLight"), 3.9, 17)

		-- X luminoso cravado no alvo!
		for i, cutInfo in ipairs({ { fx.CutA, 42 }, { fx.CutB, -42 } }) do
			local cutPart: BasePart = cutInfo[1]
			local ang: number = cutInfo[2]
			cutPart.CFrame = hitLook * CFrame.new(0, 0.15, -0.75) * CFrame.Angles(0, 0, math.rad(ang))
			cutPart.Size = Vector3.new(0.26, 0.6, 0.14)
			cutPart.Transparency = 0
			tween(cutPart, 0.075, { Size = Vector3.new(0.28, 7.2, 0.14) }, Enum.EasingStyle.Exponential)
			task.delay(0.11 + (i - 1) * 0.02, function()
				tween(cutPart, 0.22, { Size = Vector3.new(0.04, 8.4, 0.05), Transparency = 1 })
			end)
		end

		setDisc(fx.HitShock1, hitLook * CFrame.Angles(math.pi / 2, 0, 0.25), 1.8, 0.04)
		setDisc(fx.HitShock2, hitLook * CFrame.Angles(math.pi / 2, 0.4, -0.35), 1.4, 0.08)
		tweenDisc(fx.HitShock1, 0.32, 9.8, 1)
		tweenDisc(fx.HitShock2, 0.38, 8.0, 1)
	end,
	Duration = 1.15,
}

--------------------------------------------------------------------
-- Tecnicas Assinatura do Byakuya Kuchiki (Bleach)
--------------------------------------------------------------------

-- Senbonzakura (Shikai): lamina se desfaz em mil petalas luminosas que correm em fita espiral e retalham o alvo!
HANDLERS.Senbonzakura = {
	Charge = function(ctx)
		local fx = ctx.fx
		local worldVfx = container()
		local cPink = Color3.fromRGB(255, 134, 198)
		local cSoft = Color3.fromRGB(255, 224, 240)
		playSfx(fx.Origin, "ChargeSfx")
		VfxAssets.PlayElementalSfx(fx.Origin, "Blade", "Charge", 1.1)
		VfxAssets.PlayElementalSfx(fx.Origin, "Wind", "Charge", 0.85)
		ImpactJuice.PlayArenaDarken(1.18, Color3.fromRGB(185, 42, 118), 0.38)

		local hp = handPos(ctx.attacker) + Vector3.new(0, 1.0, 0)
		fx.Origin.CFrame = CFrame.new(hp)
		setDisc(fx.DisperseRing, CFrame.new(hp) * CFrame.Angles(0.2, 0, 0.15), 0.9, 0.05)
		tweenDisc(fx.DisperseRing, 0.45, 5.2, 1)
		emit(fx.Origin, "PetalBurstOrigin", 28)
		emit(fx.Origin, "BladeGlints", 14)
		pulseLight(fx.Origin:FindFirstChild("OriginLight"), 3.4, 14)

		MeshVfx.EmitFlipbook(worldVfx, hp, "PetalSwirl4x4", {
			Color1 = cSoft, Color2 = cPink, Count = 10, SizeStart = 1.6, SizeEnd = 4.2, SpeedMin = 3, SpeedMax = 10, Life = 0.45, Brightness = 4.4,
		})
		MeshVfx.SpawnAnimatedMesh(worldVfx, "AuraShell", CFrame.new(hp), {
			Color = cPink, Color2 = cSoft, ScaleStart = Vector3.new(0.9, 0.9, 0.9), ScaleEnd = Vector3.new(4.0, 4.0, 4.0), SpinRate = Vector3.new(2, 8, 0), Duration = 0.42, StartTrans = 0.24, EndTrans = 1,
		})

		ctx.follow = RunService.RenderStepped:Connect(function()
			if not ctx.alive or not alive(ctx.attacker) then return end
			fx.Origin.CFrame = CFrame.new(handPos(ctx.attacker) + Vector3.new(0, 0.6, 0))
		end)
		task.delay(0.22, function()
			if not ctx.alive or not alive(ctx.attacker) then return end
			emit(fx.Origin, "PetalBurstOrigin", 22)
			MeshVfx.EmitFlipbook(worldVfx, handPos(ctx.attacker) + Vector3.new(0, 0.6, 0), "PetalSwirl4x4", {
				Color1 = cSoft, Color2 = cPink, Count = 8, SizeStart = 1.8, SizeEnd = 4.5, Life = 0.38, Brightness = 4.4,
			})
		end)
	end,
	Release = function(ctx)
		local fx = ctx.fx
		local worldVfx = container()
		local cPink = Color3.fromRGB(255, 134, 198)
		local cSoft = Color3.fromRGB(255, 226, 242)
		if ctx.follow then
			ctx.follow:Disconnect()
			ctx.follow = nil
		end
		playSfx(fx.Origin, "ReleaseSfx")
		VfxAssets.PlayElementalSfx(fx.Origin, "Wind", "Release", 1.15)

		local startPos = handPos(ctx.attacker) + Vector3.new(0, 0.4, 0)
		local endPos = targetCenter(ctx.target)
		local lookCF = CFrame.lookAt(startPos, endPos)
		local right = lookCF.RightVector
		local travel = math.max(0.20, (ctx.timing.Impact or 1.08) - (ctx.timing.Release or 0.68))

		fx.StreamStart.CFrame = lookCF
		fx.StreamHead.CFrame = lookCF
		fx.StreamStart.SakuraRibbonCore.Enabled = true
		fx.StreamStart.SakuraRibbonOuter.Enabled = true
		fx.StreamHead.StreamPetals.Enabled = true
		fx.StreamHead.StreamGlints.Enabled = true

		local mb = MeshVfx.SpawnMultiBeam(worldVfx, startPos, startPos + lookCF.LookVector * 1.5, cSoft, cPink, { Width = 2.1, TextureSpeed = 6.5 })
		ctx.multiBeam = mb
		ctx.onCleanup = function()
			if ctx.multiBeam then
				ctx.multiBeam.FadeOut(0.15)
				ctx.multiBeam = nil
			end
		end

		local t0 = os.clock()
		ctx.follow = RunService.RenderStepped:Connect(function()
			if not ctx.alive then return end
			local a = math.clamp((os.clock() - t0) / travel, 0, 1)
			local eased = 1 - (1 - a) * (1 - a)
			local arcX = math.sin(a * math.pi) * 2.6
			local arcY = math.sin(a * math.pi) * 1.4
			local pos = startPos:Lerp(endPos, eased) + right * arcX + Vector3.new(0, arcY, 0)
			fx.StreamHead.CFrame = CFrame.lookAt(pos, endPos + Vector3.new(0, 0.2, 0))
			if ctx.multiBeam then
				ctx.multiBeam.SetEndpoints(startPos, pos)
			end
			if a >= 1 and ctx.follow then
				ctx.follow:Disconnect()
				ctx.follow = nil
			end
		end)
	end,
	Impact = function(ctx)
		local fx = ctx.fx
		local worldVfx = container()
		local cPink = Color3.fromRGB(255, 134, 198)
		local cSoft = Color3.fromRGB(255, 228, 244)
		if ctx.follow then
			ctx.follow:Disconnect()
			ctx.follow = nil
		end
		local hitPos = targetCenter(ctx.target)
		local aPos = rootOf(ctx.attacker).Position
		local hitLook = CFrame.lookAt(hitPos, Vector3.new(aPos.X, hitPos.Y, aPos.Z))

		fx.StreamHead.StreamPetals.Enabled = false
		fx.StreamHead.StreamGlints.Enabled = false
		if ctx.multiBeam then
			ctx.multiBeam.FadeOut(0.20)
			ctx.multiBeam = nil
		end
		task.delay(0.18, function()
			if fx.StreamStart and fx.StreamStart.Parent then
				fx.StreamStart.SakuraRibbonCore.Enabled = false
				fx.StreamStart.SakuraRibbonOuter.Enabled = false
			end
		end)

		fx.Hit.CFrame = hitLook
		playSfx(fx.Hit, "ImpactSfx")
		VfxAssets.PlayElementalSfx(fx.Hit, "Blade", "Impact", 1.2)
		CombatAnimator.Hitstop(ctx.attacker, 0.05)
		ImpactJuice.PlayImpactFrame("Special", cPink)
		hitAllTargets(ctx, { Heavy = true, Color = cPink })
		fovPunch(-4.5, 0.055, 0.24)
		springShake(0.46, 0.32, 42, 10.5, 1.5)

		-- Redemoinho de petalas + 3 cortes SlashCrescent 3D em cascata rapida!
		MeshVfx.SpawnAnimatedMesh(worldVfx, "WindVortex", CFrame.new(hitPos), {
			Color = cPink, Color2 = cSoft, ScaleStart = Vector3.new(2.2, 2.0, 2.2), ScaleEnd = Vector3.new(10.5, 8.8, 10.5), SpinRate = Vector3.new(0, 12, 0), Duration = 0.52, StartTrans = 0.22, EndTrans = 1,
		})
		for i, deg in ipairs({ 36, -42, 14 }) do
			task.delay((i - 1) * 0.055, function()
				if not ctx.alive then return end
				MeshVfx.SpawnAnimatedMesh(worldVfx, "SlashCrescent", hitLook * CFrame.Angles(0, 0, math.rad(deg)), {
					Color = cPink, Color2 = Color3.new(1, 1, 1), ScaleStart = Vector3.new(2.4, 1.6, 2.4), ScaleEnd = Vector3.new(9.4, 2.4, 9.4), SpinRate = Vector3.new(0, if i % 2 == 0 then -14 else 14, 0), Duration = 0.28,
				})
				MeshVfx.EmitFlipbook(worldVfx, hitPos, "SlashArc4x4", {
					Color1 = Color3.new(1, 1, 1), Color2 = cPink, Count = 6, SizeStart = 2.8, SizeEnd = 6.2, Life = 0.30, Brightness = 4.8,
				})
			end)
		end
		MeshVfx.EmitFlipbook(worldVfx, hitPos, "PetalSwirl4x4", {
			Color1 = cSoft, Color2 = cPink, Count = 14, SizeStart = 2.6, SizeEnd = 6.8, SpeedMin = 5, SpeedMax = 16, Life = 0.52, Brightness = 4.6,
		})
		MeshVfx.EmitFlipbook(worldVfx, hitPos, "ImpactStar4x4", {
			Color1 = Color3.new(1, 1, 1), Color2 = cPink, Count = 8, SizeStart = 2.2, SizeEnd = 5.2, Life = 0.32, Brightness = 4.8,
		})

		emit(fx.Hit, "HitStar", 6)
		emit(fx.Hit, "HitPetals", 52)
		emit(fx.Hit, "HitSparks", 28)
		pulseLight(fx.Hit:FindFirstChild("HitLight"), 4.0, 18)

		local cutAngles = { 34, -46, 12, -22 }
		local cutOffsets = {
			Vector3.new(-0.4, 0.5, -0.7),
			Vector3.new(0.45, 0.1, -0.75),
			Vector3.new(-0.2, -0.35, -0.7),
			Vector3.new(0.25, 0.65, -0.75),
		}
		for i = 1, 4 do
			local cut = fx["SakuraCut" .. i]
			task.delay((i - 1) * 0.045, function()
				if not ctx.alive then return end
				cut.CFrame = hitLook * CFrame.new(cutOffsets[i]) * CFrame.Angles(0, 0, math.rad(cutAngles[i]))
				cut.Size = Vector3.new(0.18, 0.5, 0.10)
				cut.Transparency = 0
				tween(cut, 0.07, { Size = Vector3.new(0.22, 6.4, 0.10) }, Enum.EasingStyle.Exponential)
				task.delay(0.10, function()
					tween(cut, 0.22, { Size = Vector3.new(0.04, 7.6, 0.04), Transparency = 1 })
				end)
			end)
		end

		setDisc(fx.SakuraRing1, CFrame.new(hitPos) * CFrame.Angles(0.28, 0, -0.22), 1.8, 0.04)
		setDisc(fx.SakuraRing2, CFrame.new(hitPos) * CFrame.Angles(-0.32, 0.6, 0.28), 1.5, 0.08)
		tweenDisc(fx.SakuraRing1, 0.42, 10.6, 1)
		tweenDisc(fx.SakuraRing2, 0.48, 8.8, 1)
	end,
	Duration = 1.65,
}

-- Senbonzakura Kageyoshi (Bankai — Tecnica Assinatura Suprema do Byakuya):
-- Katana afunda no chao -> 6 laminas espectrais colossais se erguem nas laterais -> estilhacam em ciclone colossal de petalas!
HANDLERS.SenbonzakuraKageyoshi = {
	Charge = function(ctx)
		local fx = ctx.fx
		local worldVfx = container()
		local cPink = Color3.fromRGB(255, 118, 192)
		local cSoft = Color3.fromRGB(255, 224, 240)
		playSfx(fx.Origin, "ChargeSfx")
		VfxAssets.PlayElementalSfx(fx.Origin, "Blade", "Charge", 1.25)
		ImpactJuice.PlayArenaDarken(1.85, Color3.fromRGB(168, 28, 104), 0.56)

		local aRoot = rootOf(ctx.attacker)
		local tRoot = rootOf(ctx.target)
		local gy = groundY(ctx.attacker)
		local sFloor = Vector3.new(aRoot.Position.X, gy + 0.06, aRoot.Position.Z)
		local eFloor = Vector3.new(tRoot.Position.X, groundY(ctx.target) + 0.06, tRoot.Position.Z)
		local dir = flat(eFloor - sFloor)
		dir = if dir.Magnitude > 0.1 then dir.Unit else aRoot.CFrame.LookVector
		local right = dir:Cross(Vector3.yAxis)
		if right.Magnitude < 0.05 then
			right = Vector3.xAxis
		else
			right = right.Unit
		end

		local dropPos = sFloor + dir * 2.1
		fx.Origin.CFrame = CFrame.new(dropPos + Vector3.new(0, 0.4, 0))
		setDisc(fx.FloorRipple, CFrame.new(dropPos), 0.8, 0.02)
		task.delay(0.26, function()
			if not ctx.alive then return end
			tweenDisc(fx.FloorRipple, 0.55, 7.6, 1)
			emit(fx.Origin, "DropPetals", 18)
			pulseLight(fx.Origin:FindFirstChild("OriginLight"), 3.6, 16)
			springShake(0.22, 0.28, 36, 10, 0.5)
			MeshVfx.SpawnAnimatedMesh(worldVfx, "ImpactRing", CFrame.new(dropPos + Vector3.new(0, 0.15, 0)), {
				Color = cPink, Color2 = cSoft, ScaleStart = Vector3.new(1.2, 0.5, 1.2), ScaleEnd = Vector3.new(9.2, 1.2, 9.2), Duration = 0.52,
			})
		end)

		ctx.bladeTopPositions = {}
		local arenaSpan = math.clamp((eFloor - sFloor).Magnitude, 8, 22)
		for i = 1, 6 do
			local side = if i <= 3 then -1 else 1
			local rank = ((i - 1) % 3) + 1
			local forwardDist = (rank / 3.4) * arenaSpan * 0.72 + 1.2
			local lateralDist = 4.0 + (rank - 1) * 0.55
			local basePos = sFloor + dir * forwardDist + right * (side * lateralDist)
			local bladeH = 10.5 + (rank % 2) * 1.6
			local blade = fx["GiantBlade" .. i]
			local rim = fx["GiantBladeRim" .. i]
			local bCF = CFrame.lookAt(basePos + Vector3.new(0, bladeH * 0.5, 0), basePos + Vector3.new(0, bladeH * 0.5, 0) + dir)
			local startCF = bCF * CFrame.new(0, -bladeH - 1.5, 0)
			ctx.bladeTopPositions[i] = basePos + Vector3.new(0, bladeH * 0.55, 0)

			task.delay(0.32 + (rank - 1) * 0.08 + (if side > 0 then 0.03 else 0), function()
				if not ctx.alive then return end
				blade.CFrame = startCF
				blade.Size = Vector3.new(0.28, bladeH, 1.45)
				blade.Transparency = 0.06
				rim.CFrame = startCF
				rim.Size = Vector3.new(0.42, bladeH * 1.02, 1.65)
				rim.Transparency = 0.34
				tween(blade, 0.32, { CFrame = bCF }, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
				tween(rim, 0.32, { CFrame = bCF }, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
				MeshVfx.SpawnGroundImpact(worldVfx, basePos, { Radius = 2.8, RockCount = 3, Duration = 0.75, DustColor = cSoft })
				MeshVfx.EmitFlipbook(worldVfx, basePos + Vector3.new(0, 2.2, 0), "PetalSwirl4x4", {
					Color1 = cSoft, Color2 = cPink, Count = 5, SizeStart = 1.6, SizeEnd = 3.8, Life = 0.42, Brightness = 4.2,
				})
			end)
		end
	end,
	Release = function(ctx)
		local fx = ctx.fx
		local worldVfx = container()
		local cPink = Color3.fromRGB(255, 118, 192)
		local cSoft = Color3.fromRGB(255, 228, 244)
		playSfx(fx.Origin, "ReleaseSfx")
		VfxAssets.PlayElementalSfx(fx.Origin, "Wind", "Release", 1.3)
		VfxAssets.PlayElementalSfx(fx.Origin, "Shatter", "Release", 0.75)

		local positions = ctx.bladeTopPositions or {}
		for i = 1, 6 do
			local blade = fx["GiantBlade" .. i]
			local rim = fx["GiantBladeRim" .. i]
			tween(blade, 0.16, { Size = blade.Size + Vector3.new(0.5, 1.5, 0.8), Transparency = 1 })
			tween(rim, 0.18, { Size = rim.Size + Vector3.new(0.8, 1.8, 1.0), Transparency = 1 })
			if positions[i] then
				fx.ShatterAnchor.CFrame = CFrame.new(positions[i])
				emit(fx.ShatterAnchor, "BladeShatterPetals", 10)
				emit(fx.ShatterAnchor, "BladeShatterGlints", 4)
				MeshVfx.EmitFlipbook(worldVfx, positions[i], "PetalSwirl4x4", {
					Color1 = Color3.new(1, 1, 1), Color2 = cPink, Count = 6, SizeStart = 2.4, SizeEnd = 5.4, SpeedMin = 4, SpeedMax = 14, Life = 0.48, Brightness = 4.8,
				})
			end
		end

		local aRoot = rootOf(ctx.attacker)
		local startPos = aRoot.CFrame:PointToWorldSpace(Vector3.new(0, 1.4, -2.5))
		local endPos = targetCenter(ctx.target)
		local lookCF = CFrame.lookAt(startPos, endPos)
		local travel = math.max(0.24, (ctx.timing.Impact or 1.66) - (ctx.timing.Release or 1.16))
		local totalDist = math.max(4, (endPos - startPos).Magnitude)

		fx.TorrentStart.CFrame = lookCF
		fx.StormHead.CFrame = lookCF
		fx.TorrentStart.TorrentBeam1.Enabled = true
		fx.TorrentStart.TorrentBeam2.Enabled = true
		fx.StormHead.StormPetals.Enabled = true
		fx.StormHead.StormGlints.Enabled = true

		local mb = MeshVfx.SpawnMultiBeam(worldVfx, startPos, startPos + lookCF.LookVector * 2, cSoft, cPink, { Width = 3.4, TextureSpeed = 7.2 })
		ctx.multiBeam = mb
		ctx.onCleanup = function()
			if ctx.multiBeam then
				ctx.multiBeam.FadeOut(0.16)
				ctx.multiBeam = nil
			end
		end
		MeshVfx.SpawnAnimatedMesh(worldVfx, "BeamSpiral", CFrame.lookAt((startPos + endPos) * 0.5, endPos), {
			Color = cPink, Color2 = cSoft, ScaleStart = Vector3.new(3.0, 3.0, totalDist * 0.5), ScaleEnd = Vector3.new(6.8, 6.8, totalDist * 1.05), SpinRate = Vector3.new(0, 0, 16), Duration = travel + 0.25, StartTrans = 0.18, EndTrans = 1,
		})

		local rings = { fx.PetalSwirlRing1, fx.PetalSwirlRing2, fx.PetalSwirlRing3 }
		for _, r in ipairs(rings) do
			setDisc(r, lookCF * CFrame.Angles(math.pi / 2, 0, 0), 4.6, 0.10)
		end

		springShake(0.32, 0.36, 38, 9, 1.1)

		local t0 = os.clock()
		ctx.follow = RunService.RenderStepped:Connect(function()
			if not ctx.alive then return end
			local elapsed = os.clock() - t0
			local a = math.clamp(elapsed / travel, 0, 1)
			local eased = a * a * (3 - 2 * a)
			local pos = startPos:Lerp(endPos, eased)
			fx.StormHead.CFrame = CFrame.lookAt(pos, endPos + lookCF.LookVector)
			if ctx.multiBeam then
				ctx.multiBeam.SetEndpoints(startPos, pos)
			end
			for idx, r in ipairs(rings) do
				local u = ((elapsed * 2.6 + (idx - 1) / 3) % 1) * math.max(0.15, eased)
				local rp = startPos:Lerp(pos, math.clamp(u, 0.05, 0.98))
				r.CFrame = CFrame.lookAt(rp, endPos + lookCF.LookVector) * CFrame.Angles(math.pi / 2, elapsed * 9 + idx * 1.4, 0)
				local sz = 4.2 + math.sin(u * math.pi) * 3.4
				r.Size = Vector3.new(sz, 0.05, sz)
			end
			if a >= 1 and ctx.follow then
				ctx.follow:Disconnect()
				ctx.follow = nil
			end
		end)
	end,
	Impact = function(ctx)
		local fx = ctx.fx
		local worldVfx = container()
		local cPink = Color3.fromRGB(255, 118, 192)
		local cSoft = Color3.fromRGB(255, 228, 244)
		if ctx.follow then
			ctx.follow:Disconnect()
			ctx.follow = nil
		end
		local tRoot = rootOf(ctx.target)
		local floorCenter = Vector3.new(tRoot.Position.X, groundY(ctx.target) + 0.09, tRoot.Position.Z)
		local hitPos = floorCenter + Vector3.new(0, 2.2, 0)
		local aPos = rootOf(ctx.attacker).Position
		local hitLook = CFrame.lookAt(hitPos, Vector3.new(aPos.X, hitPos.Y, aPos.Z))

		fx.StormHead.StormPetals.Enabled = false
		fx.StormHead.StormGlints.Enabled = false
		if ctx.multiBeam then
			ctx.multiBeam.FadeOut(0.24)
			ctx.multiBeam = nil
		end
		task.delay(0.20, function()
			if fx.TorrentStart and fx.TorrentStart.Parent then
				fx.TorrentStart.TorrentBeam1.Enabled = false
				fx.TorrentStart.TorrentBeam2.Enabled = false
			end
		end)

		fx.Hit.CFrame = hitLook
		playSfx(fx.Hit, "ImpactSfx")
		VfxAssets.PlayElementalSfx(fx.Hit, "Blade", "Impact", 1.35)
		VfxAssets.PlayElementalSfx(fx.Hit, "Wind", "Impact", 1.15)
		CombatAnimator.Hitstop(ctx.attacker, 0.065)
		ImpactJuice.PlayImpactFrame("Signature", cPink)
		hitAllTargets(ctx, { Heavy = true, Crit = true, Color = cPink })
		fovPunch(-6.2, 0.06, 0.32)
		springShake(0.68, 0.44, 46, 9.5, 2.4)

		-- Ciclone Bankai 3D + 4 SlashCrescents + chuva massiva de PetalSwirl4x4!
		MeshVfx.SpawnAnimatedMesh(worldVfx, "WindVortex", CFrame.new(floorCenter + Vector3.new(0, 1.0, 0)), {
			Color = cPink, Color2 = cSoft, ScaleStart = Vector3.new(4.2, 3.6, 4.2), ScaleEnd = Vector3.new(19.0, 16.5, 19.0), SpinRate = Vector3.new(0, 15, 0), Duration = 0.68, StartTrans = 0.16, EndTrans = 1,
		})
		MeshVfx.SpawnAnimatedMesh(worldVfx, "ShockDome", CFrame.new(floorCenter + Vector3.new(0, 0.6, 0)), {
			Color = cSoft, Color2 = cPink, ScaleStart = Vector3.new(3.0, 2.5, 3.0), ScaleEnd = Vector3.new(18.5, 13.5, 18.5), Duration = 0.52,
		})
		for i, deg in ipairs({ 42, -44, 16, -24 }) do
			task.delay((i - 1) * 0.05, function()
				if not ctx.alive then return end
				MeshVfx.SpawnAnimatedMesh(worldVfx, "SlashCrescent", hitLook * CFrame.Angles(0, 0, math.rad(deg)), {
					Color = cPink, Color2 = Color3.new(1, 1, 1), ScaleStart = Vector3.new(3.2, 2.0, 3.2), ScaleEnd = Vector3.new(13.0, 3.0, 13.0), SpinRate = Vector3.new(0, if i % 2 == 0 then -16 else 16, 0), Duration = 0.32,
				})
				MeshVfx.EmitFlipbook(worldVfx, hitPos, "SlashArc4x4", {
					Color1 = Color3.new(1, 1, 1), Color2 = cPink, Count = 7, SizeStart = 3.6, SizeEnd = 7.8, Life = 0.34, Brightness = 5.0,
				})
			end)
		end
		MeshVfx.EmitFlipbook(worldVfx, hitPos, "PetalSwirl4x4", {
			Color1 = cSoft, Color2 = cPink, Count = 18, SizeStart = 3.5, SizeEnd = 9.2, SpeedMin = 6, SpeedMax = 20, Life = 0.64, Brightness = 4.8,
		})
		MeshVfx.EmitFlipbook(worldVfx, hitPos, "ImpactStar4x4", {
			Color1 = Color3.new(1, 1, 1), Color2 = cPink, Count = 10, SizeStart = 3.0, SizeEnd = 7.4, Life = 0.38, Brightness = 5.0,
		})

		emit(fx.Hit, "BankaiStar", 8)
		emit(fx.Hit, "BankaiPetals", 68)
		emit(fx.Hit, "BankaiGlints", 24)
		emit(fx.Hit, "SakuraMist", 26)
		pulseLight(fx.Hit:FindFirstChild("HitLight"), 4.0, 26)

		for idx, r in ipairs({ fx.PetalSwirlRing1, fx.PetalSwirlRing2, fx.PetalSwirlRing3 }) do
			local startY = floorCenter.Y + 0.6 + (idx - 1) * 1.4
			local endY = startY + 5.8
			local tilt = if idx % 2 == 0 then 0.24 else -0.22
			setDisc(r, CFrame.new(floorCenter.X, startY, floorCenter.Z) * CFrame.Angles(tilt, idx * 1.1, -tilt * 0.7), 3.2 + idx * 0.9, 0.08)
			tween(r, 0.52 + idx * 0.06, {
				CFrame = CFrame.new(floorCenter.X, endY, floorCenter.Z) * CFrame.Angles(tilt, idx * 1.1 + 3.6, -tilt * 0.7),
				Size = Vector3.new(10.5 + idx * 1.8, 0.05, 10.5 + idx * 1.8),
			})
			for _, d in r:GetChildren() do
				if d:IsA("Decal") then tween(d, 0.52 + idx * 0.06, { Transparency = 1 }) end
			end
		end

		local bankaiAngles = { 44, -44, 16, -24, 68, -62 }
		for i = 1, 6 do
			local cut = fx["BankaiCut" .. i]
			task.delay((i - 1) * 0.04, function()
				if not ctx.alive then return end
				local ox = ((i % 2 == 0) and 0.65 or -0.65)
				local oy = ((i % 3) - 1) * 0.65
				cut.CFrame = hitLook * CFrame.new(ox, oy, -0.8) * CFrame.Angles(0, 0, math.rad(bankaiAngles[i]))
				cut.Size = Vector3.new(0.24, 0.6, 0.12)
				cut.Transparency = 0
				tween(cut, 0.075, { Size = Vector3.new(0.26, 8.4, 0.12) }, Enum.EasingStyle.Exponential)
				task.delay(0.11, function()
					tween(cut, 0.24, { Size = Vector3.new(0.05, 9.6, 0.05), Transparency = 1 })
				end)
			end)
		end

		setDisc(fx.MegaShock1, CFrame.new(floorCenter + Vector3.new(0, 0.10, 0)), 3.0, 0.02)
		setDisc(fx.MegaShock2, CFrame.new(hitPos) * CFrame.Angles(0.25, 0.6, -0.20), 2.4, 0.08)
		tweenDisc(fx.MegaShock1, 0.50, 18.5, 1)
		tweenDisc(fx.MegaShock2, 0.56, 15.0, 1)

		task.delay(0.40, function()
			if not ctx.alive then return end
			emit(fx.Hit, "ResiduePetals", 24)
		end)
	end,
	Duration = 2.35,
}

--------------------------------------------------------------------
-- Tecnicas Elementais do Sarutobi Hiruzen (Naruto — 4 Elementos)
-- 100% particulas fluidas, trilhas 3D em helice e orbiters de furacao.
-- ZERO cones, ZERO cubos, ZERO circulos/decals engessados!
--------------------------------------------------------------------

local function setSwarmEnabled(fx: Model, count: number, on: boolean)
	for i = 1, count do
		local sw = fx:FindFirstChild("Swarm" .. i)
		if sw then
			for _, d in ipairs(sw:GetChildren()) do
				if d:IsA("ParticleEmitter") or d:IsA("Trail") then
					d.Enabled = on
				end
			end
		end
	end
end

local function setOrbitersEnabled(fx: Model, count: number, on: boolean)
	for i = 1, count do
		local orb = fx:FindFirstChild("Orbiter" .. i)
		if orb then
			for _, d in ipairs(orb:GetChildren()) do
				if d:IsA("ParticleEmitter") or d:IsA("Trail") then
					d.Enabled = on
				end
			end
		end
	end
end

-- Faz N cabecas fluidas viajarem em helice 3D organica do atacante ate o alvo
local function runHelixSwarm(ctx, count: number, startPos: Vector3, endPos: Vector3, travel: number, cfg)
	local fx = ctx.fx
	local lookCF = CFrame.lookAt(startPos, endPos)
	local right = lookCF.RightVector
	local up = lookCF.UpVector
	local radius = cfg.radius or 1.4
	local twist = cfg.twist or 10
	local swayAmp = cfg.sway or 1.2
	local liftAmp = cfg.lift or 0.9

	for i = 1, count do
		local sw = fx["Swarm" .. i]
		sw.CFrame = CFrame.new(startPos)
	end
	setSwarmEnabled(fx, count, true)

	local t0 = os.clock()
	ctx.follow = RunService.RenderStepped:Connect(function()
		if not ctx.alive then return end
		local elapsed = os.clock() - t0
		local a = math.clamp(elapsed / travel, 0, 1)
		local eased = if cfg.smooth then (a * a * (3 - 2 * a)) else (1 - (1 - a) * (1 - a))
		local basePos = startPos:Lerp(endPos, eased)
			+ right * (math.sin(a * math.pi * 2.2) * swayAmp * (1 - a * 0.3))
			+ Vector3.new(0, math.sin(a * math.pi * 1.6) * liftAmp, 0)
		local rNow = radius * math.sin(math.clamp(a, 0.05, 0.98) * math.pi)
		for i = 1, count do
			local sw = fx["Swarm" .. i]
			local ang = elapsed * twist + (i - 1) * (math.pi * 2 / count)
			local radial = if i == 1 then (rNow * 0.35) else rNow
			local pos = basePos + right * (math.cos(ang) * radial) + up * (math.sin(ang) * radial)
			sw.CFrame = CFrame.new(pos)
		end
		if a >= 1 and ctx.follow then
			ctx.follow:Disconnect()
			ctx.follow = nil
		end
	end)
end

-- Faz N orbiters girarem em espiral ascendente real 3D ao redor de um ponto (furacao de particulas sem circulos duros!)
local function runVortexOrbiters(ctx, count: number, centerPos: Vector3, dur: number, cfg)
	local fx = ctx.fx
	local baseR = cfg.startR or 2.6
	local endR = cfg.endR or 4.8
	local spinSpd = cfg.spin or 13
	local riseH = cfg.riseH or 5.5
	local startYOff = cfg.startY or -0.6

	for i = 1, count do
		local orb = fx["Orbiter" .. i]
		local ang = (i - 1) * (math.pi * 2 / count)
		orb.CFrame = CFrame.new(centerPos + Vector3.new(math.cos(ang) * baseR, startYOff, math.sin(ang) * baseR))
	end
	setOrbitersEnabled(fx, count, true)

	local t0 = os.clock()
	local conn
	conn = RunService.RenderStepped:Connect(function()
		if not ctx.alive then
			conn:Disconnect()
			setOrbitersEnabled(fx, count, false)
			return
		end
		local elapsed = os.clock() - t0
		local a = math.clamp(elapsed / dur, 0, 1)
		local r = baseR + (endR - baseR) * a
		for i = 1, count do
			local orb = fx["Orbiter" .. i]
			local ang = elapsed * spinSpd + (i - 1) * (math.pi * 2 / count)
			local hOff = startYOff + a * riseH + ((i - 1) * (cfg.staggerY or 0.9))
			orb.CFrame = CFrame.new(centerPos + Vector3.new(math.cos(ang) * r, hOff, math.sin(ang) * r))
		end
		if a >= 1 then
			conn:Disconnect()
			setOrbitersEnabled(fx, count, false)
		end
	end)
	return conn
end

--------------------------------------------------------------------
-- Dragoes Elementais 3D Serpenteantes do Sarutobi (Doton / Katon / Suiton)
-- Cabeca 3D esculpida e pintada (ReplicatedStorage/Vfx/DragonHeads) + corpo
-- serpenteante 100% fluido de 9 nos (Beams em 2 camadas + ParticleEmitters).
--------------------------------------------------------------------
local DRAGON_STYLES = {
	Doton = {
		bodyTex = "rbxassetid://82305102124278", -- poeira/terra densa
		coreTex = "rbxassetid://115075243133786", -- nucleo de chakra ambar
		particleTex = "rbxassetid://82305102124278",
		sparkTex = "rbxassetid://111340920948521",
		outerColor = ColorSequence.new({
			ColorSequenceKeypoint.new(0.0, Color3.fromRGB(168, 120, 68)),
			ColorSequenceKeypoint.new(0.45, Color3.fromRGB(118, 80, 46)),
			ColorSequenceKeypoint.new(1.0, Color3.fromRGB(64, 42, 26)),
		}),
		coreColor = ColorSequence.new({
			ColorSequenceKeypoint.new(0.0, Color3.fromRGB(255, 224, 112)),
			ColorSequenceKeypoint.new(0.5, Color3.fromRGB(240, 168, 52)),
			ColorSequenceKeypoint.new(1.0, Color3.fromRGB(112, 74, 38)),
		}),
		particleColor = ColorSequence.new(Color3.fromRGB(178, 134, 86), Color3.fromRGB(82, 56, 36)),
		sparkColor = ColorSequence.new(Color3.fromRGB(255, 232, 132), Color3.fromRGB(235, 148, 36)),
		lightColor = Color3.fromRGB(255, 188, 62),
		hlFill = Color3.fromRGB(255, 168, 42),
		hlFillTrans = 0.88,
		hlOut = Color3.fromRGB(255, 206, 92),
		hlOutTrans = 0.34,
		outerEmit = 0.38,
		headScale = 1.06,
		outerWidth = 4.2,
		coreWidth = 2.0,
		tailLen = 0.56,
		sway = 2.5,
		waveFreq = 2.2,
		lift = 1.6,
		liftFreq = 1.6,
		texSpeed = 3.2,
		emergeOffset = Vector3.new(0, 1.35, 0),
	},
	Katon = {
		bodyTex = "rbxassetid://79477996185324", -- chamas vivas
		coreTex = "rbxassetid://122479098668481", -- feixe solar interno
		particleTex = "rbxassetid://79477996185324",
		sparkTex = "rbxassetid://111340920948521",
		outerColor = ColorSequence.new({
			ColorSequenceKeypoint.new(0.0, Color3.fromRGB(255, 166, 36)),
			ColorSequenceKeypoint.new(0.45, Color3.fromRGB(255, 72, 12)),
			ColorSequenceKeypoint.new(1.0, Color3.fromRGB(148, 18, 8)),
		}),
		coreColor = ColorSequence.new({
			ColorSequenceKeypoint.new(0.0, Color3.fromRGB(255, 252, 208)),
			ColorSequenceKeypoint.new(0.5, Color3.fromRGB(255, 212, 74)),
			ColorSequenceKeypoint.new(1.0, Color3.fromRGB(255, 86, 14)),
		}),
		particleColor = ColorSequence.new(Color3.fromRGB(255, 214, 78), Color3.fromRGB(220, 42, 10)),
		sparkColor = ColorSequence.new(Color3.fromRGB(255, 250, 185), Color3.fromRGB(255, 118, 18)),
		lightColor = Color3.fromRGB(255, 138, 28),
		hlFill = Color3.fromRGB(255, 118, 16),
		hlFillTrans = 0.72,
		hlOut = Color3.fromRGB(255, 232, 110),
		hlOutTrans = 0.18,
		outerEmit = 0.92,
		headScale = 1.12,
		outerWidth = 4.6,
		coreWidth = 2.4,
		tailLen = 0.62,
		sway = 3.1,
		waveFreq = 2.4,
		lift = 2.25,
		liftFreq = 1.5,
		texSpeed = 4.6,
		emergeOffset = Vector3.new(0, 0.3, 0),
	},
	Suiton = {
		bodyTex = "rbxassetid://115075243133786", -- correnteza fluida
		coreTex = "rbxassetid://122479098668481", -- espuma/caustica branca
		particleTex = "rbxassetid://82305102124278",
		sparkTex = "rbxassetid://122479098668481",
		outerColor = ColorSequence.new({
			ColorSequenceKeypoint.new(0.0, Color3.fromRGB(86, 224, 255)),
			ColorSequenceKeypoint.new(0.45, Color3.fromRGB(20, 142, 255)),
			ColorSequenceKeypoint.new(1.0, Color3.fromRGB(10, 62, 184)),
		}),
		coreColor = ColorSequence.new({
			ColorSequenceKeypoint.new(0.0, Color3.fromRGB(238, 253, 255)),
			ColorSequenceKeypoint.new(0.5, Color3.fromRGB(128, 234, 255)),
			ColorSequenceKeypoint.new(1.0, Color3.fromRGB(28, 152, 255)),
		}),
		particleColor = ColorSequence.new(Color3.fromRGB(215, 248, 255), Color3.fromRGB(26, 146, 255)),
		sparkColor = ColorSequence.new(Color3.fromRGB(242, 254, 255), Color3.fromRGB(72, 212, 255)),
		lightColor = Color3.fromRGB(68, 218, 255),
		hlFill = Color3.fromRGB(36, 186, 255),
		hlFillTrans = 0.74,
		hlOut = Color3.fromRGB(215, 250, 255),
		hlOutTrans = 0.18,
		outerEmit = 0.80,
		headScale = 1.16,
		outerWidth = 4.8,
		coreWidth = 2.5,
		tailLen = 0.68,
		sway = 3.5,
		waveFreq = 2.5,
		lift = 3.3,
		liftFreq = 1.35,
		texSpeed = 4.2,
		emergeOffset = Vector3.new(0, 1.85, 0),
	},
}

local DRAGON_SPINE_COUNT = 9
local DRAGON_TAPER = { 0.88, 1.04, 1.00, 0.90, 0.76, 0.60, 0.42, 0.24, 0.08 }

local function createElementalDragon(elemKey: string, startPos: Vector3, endPos: Vector3, parentInst: Instance?)
	local cfg = DRAGON_STYLES[elemKey] or DRAGON_STYLES.Katon
	local headsFolder = VFX:FindFirstChild("DragonHeads")
	local tpl = headsFolder and headsFolder:FindFirstChild(elemKey)

	local root = Instance.new("Folder")
	root.Name = "ElementalDragon_" .. elemKey
	root.Parent = parentInst or container()

	local head: BasePart? = nil
	local baseHeadSize = Vector3.new(3.03, 4.20, 3.41)
	if tpl and tpl:IsA("BasePart") then
		local h = tpl:Clone()
		h.Name = "DragonHead"
		h.Anchored = true
		h.CanCollide = false
		h.CanTouch = false
		h.CanQuery = false
		h.CastShadow = false
		h.Transparency = 0
		h.Parent = root
		head = h
		baseHeadSize = h.Size * cfg.headScale
		h.Size = baseHeadSize * 0.25
	end

	local headLight: PointLight? = nil
	local hl: Highlight? = nil
	local emitters: { ParticleEmitter } = {}
	local beams: { { beam: Beam, baseT0: number, baseT1: number } } = {}

	local low = lowQuality()
	if head then
		local pl = Instance.new("PointLight")
		pl.Name = "DragonLight"
		pl.Color = cfg.lightColor
		pl.Brightness = 3.2
		pl.Range = 18
		pl.Shadows = false
		pl.Parent = head
		headLight = pl

		local hLight = Instance.new("Highlight")
		hLight.Name = "DragonRim"
		hLight.Adornee = head
		hLight.DepthMode = Enum.HighlightDepthMode.Occluded
		hLight.FillColor = cfg.hlFill
		hLight.FillTransparency = cfg.hlFillTrans
		hLight.OutlineColor = cfg.hlOut
		hLight.OutlineTransparency = cfg.hlOutTrans
		hLight.Parent = root
		hl = hLight

		local neckAtt = Instance.new("Attachment")
		neckAtt.Name = "NeckEmit"
		neckAtt.Position = Vector3.new(0, 0, 1.1)
		neckAtt.Parent = head

		local peMain = Instance.new("ParticleEmitter")
		peMain.Name = "HeadAura"
		peMain.Texture = cfg.particleTex
		peMain.Color = cfg.particleColor
		peMain.LightEmission = cfg.outerEmit
		peMain.LightInfluence = 0.2
		peMain.Size = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 1.5),
			NumberSequenceKeypoint.new(0.45, 2.6),
			NumberSequenceKeypoint.new(1, 0.3),
		})
		peMain.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.2),
			NumberSequenceKeypoint.new(0.65, 0.55),
			NumberSequenceKeypoint.new(1, 1),
		})
		peMain.Lifetime = NumberRange.new(0.24, 0.44)
		peMain.Speed = NumberRange.new(4, 10)
		peMain.SpreadAngle = Vector2.new(38, 38)
		peMain.RotSpeed = NumberRange.new(-160, 160)
		peMain.Rate = if low then 22 else 46
		peMain.Parent = neckAtt
		table.insert(emitters, peMain)

		local peSpark = Instance.new("ParticleEmitter")
		peSpark.Name = "HeadSparks"
		peSpark.Texture = cfg.sparkTex
		peSpark.Color = cfg.sparkColor
		peSpark.LightEmission = 1
		peSpark.Size = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.45),
			NumberSequenceKeypoint.new(0.5, 0.85),
			NumberSequenceKeypoint.new(1, 0),
		})
		peSpark.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0), NumberSequenceKeypoint.new(1, 1) })
		peSpark.Lifetime = NumberRange.new(0.20, 0.42)
		peSpark.Speed = NumberRange.new(6, 14)
		peSpark.SpreadAngle = Vector2.new(55, 55)
		peSpark.Rate = if low then 16 else 36
		peSpark.Parent = neckAtt
		table.insert(emitters, peSpark)
	end

	-- 1 unica Part invisivel na origem carregando 9 Attachments de espinha (zero partes rigidas no corpo!)
	local spineCarrier = Instance.new("Part")
	spineCarrier.Name = "DragonSpine"
	spineCarrier.Anchored = true
	spineCarrier.CanCollide = false
	spineCarrier.CanTouch = false
	spineCarrier.CanQuery = false
	spineCarrier.CastShadow = false
	spineCarrier.Transparency = 1
	spineCarrier.Size = Vector3.new(0.2, 0.2, 0.2)
	spineCarrier.CFrame = CFrame.identity
	spineCarrier.Parent = root

	local spineAtts: { Attachment } = {}
	for i = 1, DRAGON_SPINE_COUNT do
		local att = Instance.new("Attachment")
		att.Name = "Spine" .. i
		att.WorldPosition = startPos
		att.Parent = spineCarrier
		spineAtts[i] = att

		if i == 2 or i == 4 or i == 6 or i == 8 then
			local bPe = Instance.new("ParticleEmitter")
			bPe.Name = "BodyFlow" .. i
			bPe.Texture = cfg.particleTex
			bPe.Color = cfg.particleColor
			bPe.LightEmission = cfg.outerEmit
			bPe.LightInfluence = 0.2
			local sFac = DRAGON_TAPER[i] or 0.6
			bPe.Size = NumberSequence.new({
				NumberSequenceKeypoint.new(0, 1.7 * sFac),
				NumberSequenceKeypoint.new(0.5, 2.7 * sFac),
				NumberSequenceKeypoint.new(1, 0.25),
			})
			bPe.Transparency = NumberSequence.new({
				NumberSequenceKeypoint.new(0, 0.22),
				NumberSequenceKeypoint.new(0.65, 0.6),
				NumberSequenceKeypoint.new(1, 1),
			})
			bPe.Lifetime = NumberRange.new(0.22, 0.40)
			bPe.Speed = NumberRange.new(2, 6)
			bPe.SpreadAngle = Vector2.new(180, 180)
			bPe.RotSpeed = NumberRange.new(-140, 140)
			bPe.Rate = if low then 10 else 24
			bPe.Parent = att
			table.insert(emitters, bPe)
		end
	end

	-- 2 camadas de Beams fluidos conectando os 9 nos (corpo externo volumoso + nucleo luminoso)
	for i = 1, DRAGON_SPINE_COUNT - 1 do
		local t0 = DRAGON_TAPER[i]
		local t1 = DRAGON_TAPER[i + 1]
		local alphaTail0 = math.clamp((i - 1) / (DRAGON_SPINE_COUNT - 1), 0, 1)
		local alphaTail1 = math.clamp(i / (DRAGON_SPINE_COUNT - 1), 0, 1)

		local outerB = Instance.new("Beam")
		outerB.Name = "OuterBody_" .. i
		outerB.Attachment0 = spineAtts[i]
		outerB.Attachment1 = spineAtts[i + 1]
		outerB.FaceCamera = true
		outerB.Texture = cfg.bodyTex
		outerB.TextureMode = Enum.TextureMode.Stretch
		outerB.TextureLength = 2.4
		outerB.TextureSpeed = cfg.texSpeed
		outerB.Color = cfg.outerColor
		outerB.LightEmission = cfg.outerEmit
		outerB.LightInfluence = 0.25
		outerB.Width0 = cfg.outerWidth * t0
		outerB.Width1 = cfg.outerWidth * t1
		local ot0 = 0.08 + alphaTail0 * 0.42
		local ot1 = 0.08 + alphaTail1 * 0.65
		outerB.Transparency = NumberSequence.new(ot0, ot1)
		outerB.Parent = spineCarrier
		table.insert(beams, { beam = outerB, baseT0 = ot0, baseT1 = ot1 })

		local coreB = Instance.new("Beam")
		coreB.Name = "CoreBody_" .. i
		coreB.Attachment0 = spineAtts[i]
		coreB.Attachment1 = spineAtts[i + 1]
		coreB.FaceCamera = true
		coreB.Texture = cfg.coreTex
		coreB.TextureMode = Enum.TextureMode.Stretch
		coreB.TextureLength = 2.0
		coreB.TextureSpeed = cfg.texSpeed * 1.35
		coreB.Color = cfg.coreColor
		coreB.LightEmission = 1
		coreB.LightInfluence = 0
		coreB.Width0 = cfg.coreWidth * t0
		coreB.Width1 = cfg.coreWidth * t1
		local ct0 = 0.04 + alphaTail0 * 0.35
		local ct1 = 0.04 + alphaTail1 * 0.62
		coreB.Transparency = NumberSequence.new(ct0, ct1)
		coreB.Parent = spineCarrier
		table.insert(beams, { beam = coreB, baseT0 = ct0, baseT1 = ct1 })
	end

	local dirVec = endPos - startPos
	local lookCF = if dirVec.Magnitude > 0.1 then CFrame.lookAt(startPos, endPos, Vector3.yAxis) else CFrame.new(startPos)
	local right = lookCF.RightVector
	local fwd = lookCF.LookVector

	local function samplePath(u: number): Vector3
		local s = math.clamp(u, 0, 1)
		local env = math.sin(s * math.pi)
		local horiz = math.sin(s * math.pi * cfg.waveFreq) * cfg.sway * env
		local vert = math.sin(s * math.pi * cfg.liftFreq) * cfg.lift * math.pow(env, 0.72)
		return startPos:Lerp(endPos, s) + right * horiz + Vector3.new(0, vert, 0)
	end

	local dragon = {
		root = root,
		head = head,
		cfg = cfg,
		destroyed = false,
		conn = nil :: RBXScriptConnection?,
	}

	function dragon:setEndpoints(newStart: Vector3, newEnd: Vector3)
		startPos = newStart
		endPos = newEnd
		local dv = endPos - startPos
		if dv.Magnitude > 0.1 then
			lookCF = CFrame.lookAt(startPos, endPos, Vector3.yAxis)
			right = lookCF.RightVector
			fwd = lookCF.LookVector
		end
	end

	function dragon:setChargePose(chargeAlpha: number)
		if self.destroyed or not root.Parent then
			return
		end
		local a = math.clamp(chargeAlpha, 0, 1)
		local eased = 1 - (1 - a) * (1 - a) * (1 - a)
		local risePos = startPos + Vector3.new(0, cfg.emergeOffset.Y * eased + math.sin(a * math.pi * 2) * 0.25, 0) - fwd * (1.2 * (1 - eased))
		local lookAtPos = endPos + Vector3.new(0, 0.6, 0)
		local scaleNow = 0.24 + 0.64 * eased
		if head then
			head.Size = baseHeadSize * scaleNow
			head.CFrame = CFrame.lookAt(risePos, lookAtPos, Vector3.yAxis) * CFrame.Angles(math.rad(10 * (1 - eased)), 0, math.rad(math.sin(a * math.pi * 3) * 6))
		end
		-- Enrola a cauda suavemente atras da cabeca durante a invocacao
		local neckBack = risePos - fwd * (1.4 * scaleNow)
		for i = 1, DRAGON_SPINE_COUNT do
			local frac = (i - 1) / (DRAGON_SPINE_COUNT - 1)
			local ang = frac * math.pi * 1.45 + a * 3.5
			local rad = (0.6 + frac * 1.8) * eased
			local p = neckBack - fwd * (frac * 3.8 * eased) + right * (math.cos(ang) * rad) + Vector3.new(0, -frac * 1.1 * eased + math.sin(ang) * rad * 0.5, 0)
			spineAtts[i].WorldPosition = p
		end
	end

	function dragon:setFlightProgress(uHead: number)
		if self.destroyed or not root.Parent then
			return
		end
		local s = math.clamp(uHead, 0, 1)
		local headPos = samplePath(s)
		local nextPos = if s < 0.97 then samplePath(s + 0.03) else (endPos + fwd * 1.5)
		local prevPos = samplePath(math.max(0, s - 0.03))
		local tangent = nextPos - prevPos
		local sideVel = tangent:Dot(right)
		local bankRad = math.clamp(-sideVel * 0.22, -0.52, 0.52)

		-- Cresce com impacto dramatico no arranque (0.88 -> 1.12 -> 1.05)
		local scaleMult = if s < 0.18 then (0.88 + (s / 0.18) * 0.22) else (1.10 - 0.06 * ((s - 0.18) / 0.82))
		local headCF = if (nextPos - headPos).Magnitude > 0.01
			then CFrame.lookAt(headPos, nextPos, Vector3.yAxis) * CFrame.Angles(0, 0, bankRad)
			else CFrame.lookAt(headPos, endPos + fwd, Vector3.yAxis)

		if head then
			head.Size = baseHeadSize * scaleMult
			head.CFrame = headCF
		end

		-- Posiciona os 9 nos da espinha exatamente ao longo da curva serpenteante atras da nuca!
		local neckWorld = headCF:PointToWorldSpace(Vector3.new(0, -0.1, 1.35 * scaleMult))
		spineAtts[1].WorldPosition = neckWorld
		for i = 2, DRAGON_SPINE_COUNT do
			local frac = (i - 1) / (DRAGON_SPINE_COUNT - 1)
			local uNode = s - frac * cfg.tailLen
			if uNode >= 0 then
				spineAtts[i].WorldPosition = samplePath(uNode)
			else
				-- Parte da cauda que ainda esta saindo da origem acompanha suavemente o ponto inicial
				local backDist = (-uNode) * math.max(8, (endPos - startPos).Magnitude) * 0.32
				spineAtts[i].WorldPosition = startPos - fwd * math.min(backDist, 3.2)
			end
		end
	end

	function dragon:playImpactDissolve()
		if self.destroyed then
			return
		end
		if self.conn then
			self.conn:Disconnect()
			self.conn = nil
		end
		for _, pe in ipairs(emitters) do
			pe.Enabled = false
		end
		if head and head.Parent then
			-- Mordida final explosiva (+24% escala) e dissipacao fluida em 0,26s
			local biteCF = head.CFrame * CFrame.new(0, 0, -0.85)
			tween(head, 0.07, { Size = baseHeadSize * 1.28, CFrame = biteCF }, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
			if headLight then
				tween(headLight, 0.24, { Brightness = 0 })
			end
			if hl then
				tween(hl, 0.22, { FillTransparency = 1, OutlineTransparency = 1 })
			end
			task.delay(0.06, function()
				if self.destroyed or not head or not head.Parent then
					return
				end
				tween(head, 0.22, { Transparency = 1, Size = baseHeadSize * 1.48 })
			end)
		end
		-- Desvanece suavemente o corpo serpenteante de Beams
		local fadeT0 = os.clock()
		local fadeDur = 0.24
		local fadeConn: RBXScriptConnection? = nil
		fadeConn = RunService.RenderStepped:Connect(function()
			if self.destroyed or not root.Parent then
				if fadeConn then fadeConn:Disconnect() end
				return
			end
			local a = math.clamp((os.clock() - fadeT0) / fadeDur, 0, 1)
			for _, entry in ipairs(beams) do
				entry.beam.Transparency = NumberSequence.new(
					entry.baseT0 + (1 - entry.baseT0) * a,
					entry.baseT1 + (1 - entry.baseT1) * a
				)
			end
			if a >= 1 then
				if fadeConn then fadeConn:Disconnect() end
				for _, entry in ipairs(beams) do
					entry.beam.Enabled = false
				end
			end
		end)
	end

	function dragon:destroy()
		if self.destroyed then
			return
		end
		self.destroyed = true
		if self.conn then
			self.conn:Disconnect()
			self.conn = nil
		end
		if root.Parent then
			root:Destroy()
		end
	end

	return dragon
end

local function attachDragonCleanup(ctx, dragon)
	local prevCleanup = ctx.onCleanup
	ctx.dragon = dragon
	ctx.onCleanup = function()
		dragon:destroy()
		if prevCleanup then
			prevCleanup()
		end
	end
end

local function startDragonCharge(ctx, elemKey: string, startPos: Vector3, aimPos: Vector3, chargeDur: number)
	if ctx.dragon then
		ctx.dragon:destroy()
		ctx.dragon = nil
	end
	local dragon = createElementalDragon(elemKey, startPos, aimPos)
	attachDragonCleanup(ctx, dragon)
	dragon:setChargePose(0)
	local t0 = os.clock()
	local dur = math.max(0.18, chargeDur)
	dragon.conn = RunService.RenderStepped:Connect(function()
		if not ctx.alive or dragon.destroyed then
			if dragon.conn then dragon.conn:Disconnect(); dragon.conn = nil end
			return
		end
		local a = math.clamp((os.clock() - t0) / dur, 0, 1)
		dragon:setChargePose(a)
	end)
end

local function launchElementalDragon(ctx, elemKey: string, startPos: Vector3, endPos: Vector3, travel: number)
	local dragon = ctx.dragon
	if not dragon or dragon.destroyed then
		dragon = createElementalDragon(elemKey, startPos, endPos)
		attachDragonCleanup(ctx, dragon)
	else
		if dragon.conn then
			dragon.conn:Disconnect()
			dragon.conn = nil
		end
		dragon:setEndpoints(startPos, endPos)
	end
	dragon:setFlightProgress(0.02)
	local t0 = os.clock()
	local dur = math.max(0.22, travel)
	dragon.conn = RunService.RenderStepped:Connect(function()
		if not ctx.alive or dragon.destroyed then
			if dragon.conn then dragon.conn:Disconnect(); dragon.conn = nil end
			return
		end
		local a = math.clamp((os.clock() - t0) / dur, 0, 1)
		-- Aceleracao organica de bote de dragao (arranque firme, serpenteio fluido, mergulho veloz no impacto)
		local eased = 0.22 * a + 0.78 * (a * a * (3 - 2 * a))
		dragon:setFlightProgress(eased)
		if a >= 1 and dragon.conn then
			dragon.conn:Disconnect()
			dragon.conn = nil
		end
	end)
end

-- Helper de inspecao/teste (Edit Mode): congela qualquer um dos 3 dragoes em pleno voo e retorna (root, cleanup)
function VfxController.BuildDragonPreview(elemKey: string, startPos: Vector3, endPos: Vector3, progress: number?, parentInst: Instance?)
	local dragon = createElementalDragon(elemKey, startPos, endPos, parentInst)
	dragon:setFlightProgress(progress or 0.62)
	return dragon.root, function()
		dragon:destroy()
	end
end

-- 1. TERRA (Doton: Dragao de Pedra): dragao de rocha com veios ambar irrompe do chao -> serpenteia com corpo fluido -> erupcao sismica + RockSpikes + cratera!
HANDLERS.DotonMuralhaTerrestre = {
	Charge = function(ctx)
		local fx = ctx.fx
		local worldVfx = container()
		playSfx(fx.Origin, "ChargeSfx")
		VfxAssets.PlayElementalSfx(fx.Origin, "Earth", "Charge", 1.15)
		local handsMid = (leftHandPos(ctx.attacker) + handPos(ctx.attacker)) * 0.5
		fx.Origin.CFrame = CFrame.new(handsMid)
		emit(fx.Origin, "ChargeDust", 18)
		emit(fx.Origin, "ChargeSparks", 28)
		pulseLight(fx.Origin:FindFirstChild("OriginLight"), 3.2, 15)

		local aRoot, tRoot = rootOf(ctx.attacker), rootOf(ctx.target)
		if aRoot and tRoot then
			local sFloor = Vector3.new(aRoot.Position.X, groundY(ctx.attacker) + 0.8, aRoot.Position.Z)
			local eFloor = Vector3.new(tRoot.Position.X, groundY(ctx.target) + 1.4, tRoot.Position.Z)
			local dir = flat(eFloor - sFloor)
			dir = if dir.Magnitude > 0.1 then dir.Unit else aRoot.CFrame.LookVector
			local chargeDur = math.max(0.24, (ctx.timing.Release or 0.68) - (ctx.timing.Charge or 0.22))
			MeshVfx.SpawnLevitatingRocks(worldVfx, Vector3.new(aRoot.Position.X, groundY(ctx.attacker) + 0.08, aRoot.Position.Z), 6.2, 7, chargeDur + 0.12)
			startDragonCharge(ctx, "Doton", sFloor + dir * 1.8, eFloor, chargeDur)
		end
	end,
	Release = function(ctx)
		local fx = ctx.fx
		local worldVfx = container()
		playSfx(fx.Origin, "ReleaseSfx")
		VfxAssets.PlayElementalSfx(fx.Origin, "Earth", "Release", 1.15)
		local aRoot, tRoot = rootOf(ctx.attacker), rootOf(ctx.target)
		local sFloor = Vector3.new(aRoot.Position.X, groundY(ctx.attacker) + 1.1, aRoot.Position.Z)
		local eFloor = Vector3.new(tRoot.Position.X, groundY(ctx.target) + 1.4, tRoot.Position.Z)
		local dir = flat(eFloor - sFloor)
		dir = if dir.Magnitude > 0.1 then dir.Unit else aRoot.CFrame.LookVector
		local slamPos = sFloor + dir * 1.6

		fx.Origin.CFrame = CFrame.new(slamPos)
		emit(fx.Origin, "SlamPlume", 30)
		emit(fx.Origin, "ChargeSparks", 26)
		MeshVfx.SpawnGroundImpact(worldVfx, Vector3.new(slamPos.X, groundY(ctx.attacker) + 0.08, slamPos.Z), { Radius = 4.5, RockCount = 6, Duration = 0.85, DustColor = Color3.fromRGB(230, 178, 92) })
		springShake(0.28, 0.28, 38, 11, 0.7)

		local travel = math.max(0.24, (ctx.timing.Impact or 1.12) - (ctx.timing.Release or 0.68))
		launchElementalDragon(ctx, "Doton", slamPos, eFloor, travel)
		runHelixSwarm(ctx, 3, slamPos, eFloor, travel, { radius = 1.6, twist = 11, sway = 2.0, lift = 1.1, smooth = false })
	end,
	Impact = function(ctx)
		local fx = ctx.fx
		local worldVfx = container()
		local cAmber = Color3.fromRGB(255, 192, 82)
		local cEarth = Color3.fromRGB(196, 132, 64)
		if ctx.follow then ctx.follow:Disconnect(); ctx.follow = nil end
		if ctx.dragon then ctx.dragon:playImpactDissolve() end
		setSwarmEnabled(fx, 3, false)

		local tRoot = rootOf(ctx.target)
		local floorCenter = Vector3.new(tRoot.Position.X, groundY(ctx.target) + 0.35, tRoot.Position.Z)
		fx.Hit.CFrame = CFrame.new(floorCenter)
		playSfx(fx.Hit, "ImpactSfx")
		VfxAssets.PlayElementalSfx(fx.Hit, "Earth", "Impact", 1.3)
		CombatAnimator.Hitstop(ctx.attacker, 0.055)
		ImpactJuice.PlayImpactFrame("Special", cAmber)
		hitAllTargets(ctx, { Heavy = true, Color = cAmber })
		fovPunch(-4.2, 0.055, 0.24)
		springShake(0.58, 0.40, 42, 10, 1.7)
		pulseLight(fx.Hit:FindFirstChild("HitLight"), 4.0, 22)

		-- 3 RockSpikes + cratera real + ShockDome + explosao ambar!
		for i = 1, 3 do
			local ang = (i - 1) * (math.pi * 2 / 3) + 0.4
			local sp = floorCenter + Vector3.new(math.cos(ang) * 3.8, 0.9, math.sin(ang) * 3.8)
			MeshVfx.SpawnAnimatedMesh(worldVfx, "RockSpike", CFrame.new(sp) * CFrame.Angles(0, ang, math.rad(16)), {
				Color = cEarth, Color2 = cAmber, ScaleStart = Vector3.new(1.8, 0.7, 1.8), ScaleEnd = Vector3.new(3.8, 7.0, 3.8), Duration = 0.56, StartTrans = 0.10, EndTrans = 1,
			})
		end
		MeshVfx.SpawnGroundImpact(worldVfx, floorCenter, { Radius = 9.4, RockCount = 14, Duration = 1.4, DustColor = cAmber })
		MeshVfx.SpawnAnimatedMesh(worldVfx, "ShockDome", CFrame.new(floorCenter + Vector3.new(0, 0.5, 0)), {
			Color = cAmber, Color2 = cEarth, ScaleStart = Vector3.new(2.2, 1.8, 2.2), ScaleEnd = Vector3.new(14.0, 10.5, 14.0), Duration = 0.44,
		})
		MeshVfx.EmitFlipbook(worldVfx, floorCenter + Vector3.new(0, 1.8, 0), "Explosion4x4", {
			Color1 = cAmber, Color2 = cEarth, Count = 9, SizeStart = 2.8, SizeEnd = 7.2, SpeedMin = 4, SpeedMax = 15, Life = 0.46, Brightness = 4.6,
		})

		emit(fx.Hit, "EruptionPlume", 38)
		emit(fx.Hit, "DebrisArcs", 48)
		task.delay(0.10, function()
			if not ctx.alive then return end
			emit(fx.Hit, "EruptionPlume", 24)
			emit(fx.Hit, "DebrisArcs", 32)
		end)
		task.delay(0.30, function()
			if not ctx.alive then return end
			emit(fx.Hit, "GoldenResidue", 24)
		end)
		runVortexOrbiters(ctx, 2, floorCenter + Vector3.new(0, 0.5, 0), 0.58, { startR = 2.0, endR = 4.6, spin = 12, riseH = 4.8, startY = 0, staggerY = 0.8 })
	end,
	Duration = 1.75,
}

-- 2. FOGO (Katon: Dragao Flamejante): dragao de fogo 3D surge da boca -> serpenteia em chamas vivas -> turbilhao termobarico!
HANDLERS.KatonDragaoDeFogo = {
	Charge = function(ctx)
		local fx = ctx.fx
		local worldVfx = container()
		playSfx(fx.Origin, "ChargeSfx")
		VfxAssets.PlayElementalSfx(fx.Origin, "Fire", "Charge", 1.15)
		ImpactJuice.PlayArenaDarken(1.32, Color3.fromRGB(220, 58, 16), 0.44)
		local aRoot = rootOf(ctx.attacker)
		local mouthPos = aRoot.CFrame:PointToWorldSpace(Vector3.new(0, 1.45, -1.25))
		fx.Origin.CFrame = CFrame.new(mouthPos)
		emit(fx.Origin, "BreathFire", 20)
		emit(fx.Origin, "BreathSparks", 32)
		pulseLight(fx.Origin:FindFirstChild("OriginLight"), 3.6, 16)
		MeshVfx.EmitFlipbook(worldVfx, mouthPos, "Explosion4x4", {
			Color1 = Color3.fromRGB(255, 240, 160), Color2 = Color3.fromRGB(255, 92, 18), Count = 5, SizeStart = 1.4, SizeEnd = 3.4, Life = 0.34, Brightness = 4.8,
		})

		local endPos = targetCenter(ctx.target)
		local chargeDur = math.max(0.24, (ctx.timing.Release or 0.72) - (ctx.timing.Charge or 0.24))
		startDragonCharge(ctx, "Katon", aRoot.CFrame:PointToWorldSpace(Vector3.new(0, 1.7, -2.0)), endPos, chargeDur)

		ctx.follow = RunService.RenderStepped:Connect(function()
			if not ctx.alive or not alive(ctx.attacker) then return end
			local r = rootOf(ctx.attacker)
			fx.Origin.CFrame = CFrame.new(r.CFrame:PointToWorldSpace(Vector3.new(0, 1.45, -1.25)))
		end)
	end,
	Release = function(ctx)
		local fx = ctx.fx
		if ctx.follow then ctx.follow:Disconnect(); ctx.follow = nil end
		playSfx(fx.Origin, "ReleaseSfx")
		VfxAssets.PlayElementalSfx(fx.Origin, "Fire", "Release", 1.2)
		local aRoot = rootOf(ctx.attacker)
		local startPos = aRoot.CFrame:PointToWorldSpace(Vector3.new(0, 1.65, -1.8))
		local endPos = targetCenter(ctx.target)
		local travel = math.max(0.24, (ctx.timing.Impact or 1.18) - (ctx.timing.Release or 0.72))

		springShake(0.28, 0.30, 42, 11, 0.8)
		launchElementalDragon(ctx, "Katon", startPos, endPos, travel)
		runHelixSwarm(ctx, 3, startPos, endPos, travel, { radius = 1.8, twist = 13, sway = 2.4, lift = 1.6, smooth = false })
	end,
	Impact = function(ctx)
		local fx = ctx.fx
		local worldVfx = container()
		local cFire = Color3.fromRGB(255, 134, 28)
		local cCore = Color3.fromRGB(255, 245, 178)
		if ctx.follow then ctx.follow:Disconnect(); ctx.follow = nil end
		if ctx.dragon then ctx.dragon:playImpactDissolve() end
		setSwarmEnabled(fx, 3, false)

		local hitPos = targetCenter(ctx.target)
		local tRoot = rootOf(ctx.target)
		local floorHit = Vector3.new(tRoot.Position.X, groundY(ctx.target) + 0.08, tRoot.Position.Z)
		fx.Hit.CFrame = CFrame.new(hitPos)
		playSfx(fx.Hit, "ImpactSfx")
		VfxAssets.PlayElementalSfx(fx.Hit, "Fire", "Impact", 1.3)
		CombatAnimator.Hitstop(ctx.attacker, 0.06)
		ImpactJuice.PlayImpactFrame("Special", cFire)
		hitAllTargets(ctx, { Heavy = true, Color = cFire })
		fovPunch(-5.0, 0.055, 0.26)
		springShake(0.62, 0.42, 44, 10, 1.9)
		pulseLight(fx.Hit:FindFirstChild("HitLight"), 4.0, 26)

		-- Explosao flamejante 3D + furacao de fogo + fumaca cel-shaded + cratera!
		MeshVfx.SpawnAnimatedMesh(worldVfx, "ShockDome", CFrame.new(floorHit + Vector3.new(0, 0.6, 0)), {
			Color = cFire, Color2 = cCore, ScaleStart = Vector3.new(2.4, 2.2, 2.4), ScaleEnd = Vector3.new(15.5, 12.5, 15.5), Duration = 0.46,
		})
		MeshVfx.SpawnAnimatedMesh(worldVfx, "WindVortex", CFrame.new(floorHit + Vector3.new(0, 0.8, 0)), {
			Color = cFire, Color2 = cCore, ScaleStart = Vector3.new(2.6, 2.8, 2.6), ScaleEnd = Vector3.new(11.5, 12.0, 11.5), SpinRate = Vector3.new(0, 15, 0), Duration = 0.56, StartTrans = 0.20, EndTrans = 1,
		})
		MeshVfx.EmitFlipbook(worldVfx, hitPos, "Explosion4x4", {
			Color1 = cCore, Color2 = Color3.fromRGB(235, 52, 14), Count = 11, SizeStart = 3.2, SizeEnd = 8.6, SpeedMin = 4, SpeedMax = 16, Life = 0.50, Brightness = 5.0,
		})
		MeshVfx.EmitFlipbook(worldVfx, hitPos + Vector3.new(0, 1.6, 0), "Smoke4x4", {
			Color1 = Color3.fromRGB(165, 72, 34), Color2 = Color3.fromRGB(48, 30, 26), Count = 10, SizeStart = 2.6, SizeEnd = 7.4, SpeedMin = 3, SpeedMax = 10, Life = 0.68, Brightness = 1.6, LightEmission = 0.25,
		})
		MeshVfx.SpawnGroundImpact(worldVfx, floorHit, { Radius = 8.4, RockCount = 10, Duration = 1.3, DustColor = cFire })

		emit(fx.Hit, "FlameBloom", 44)
		emit(fx.Hit, "FireStreaks", 52)
		emit(fx.Hit, "HeatSmoke", 26)
		task.delay(0.10, function()
			if not ctx.alive then return end
			emit(fx.Hit, "FlameBloom", 30)
			emit(fx.Hit, "FireStreaks", 34)
		end)
		task.delay(0.32, function()
			if not ctx.alive then return end
			emit(fx.Hit, "ResidueEmbers", 30)
		end)
		runVortexOrbiters(ctx, 2, hitPos, 0.65, { startR = 1.9, endR = 4.5, spin = 14, riseH = 5.6, startY = -0.8, staggerY = 1.0 })
	end,
	Duration = 1.85,
}

-- 3. AGUA (Suiton: Dragao das Mares): dragao de agua 3D ergue-se em espiral -> mergulha como onda gigante -> turbilhao de mare e espuma!
HANDLERS.SuitonDragaoDeAgua = {
	Charge = function(ctx)
		local fx = ctx.fx
		local worldVfx = container()
		local cSea = Color3.fromRGB(58, 204, 255)
		playSfx(fx.Origin, "ChargeSfx")
		VfxAssets.PlayElementalSfx(fx.Origin, "Water", "Charge", 1.15)
		ImpactJuice.PlayArenaDarken(1.34, Color3.fromRGB(18, 114, 220), 0.42)
		local aRoot = rootOf(ctx.attacker)
		fx.Origin.CFrame = CFrame.new(aRoot.Position + Vector3.new(0, 0.6, 0))
		emit(fx.Origin, "WaterMistCharge", 24)
		emit(fx.Origin, "DropletCharge", 32)
		pulseLight(fx.Origin:FindFirstChild("OriginLight"), 3.2, 16)
		MeshVfx.EmitFlipbook(worldVfx, aRoot.Position + Vector3.new(0, 1.0, 0), "WaterSplash4x4", {
			Color1 = Color3.fromRGB(220, 250, 255), Color2 = cSea, Count = 7, SizeStart = 2.0, SizeEnd = 4.8, Life = 0.44, Brightness = 4.2,
		})
		ctx.chargeOrb = runVortexOrbiters(ctx, 2, aRoot.Position, 0.44, { startR = 3.2, endR = 1.8, spin = 10, riseH = 1.8, startY = -0.6, staggerY = 0.6 })
		local endPos = targetCenter(ctx.target)
		local chargeDur = math.max(0.24, (ctx.timing.Release or 0.74) - (ctx.timing.Charge or 0.24))
		startDragonCharge(ctx, "Suiton", aRoot.CFrame:PointToWorldSpace(Vector3.new(0, 1.4, -1.6)), endPos, chargeDur)
	end,
	Release = function(ctx)
		local fx = ctx.fx
		if ctx.chargeOrb then ctx.chargeOrb:Disconnect(); ctx.chargeOrb = nil end
		setOrbitersEnabled(fx, 2, false)
		playSfx(fx.Origin, "ReleaseSfx")
		VfxAssets.PlayElementalSfx(fx.Origin, "Water", "Release", 1.2)

		local aRoot = rootOf(ctx.attacker)
		local startPos = aRoot.CFrame:PointToWorldSpace(Vector3.new(0, 1.6, -1.8))
		local endPos = targetCenter(ctx.target)
		local travel = math.max(0.26, (ctx.timing.Impact or 1.22) - (ctx.timing.Release or 0.74))

		springShake(0.24, 0.30, 36, 10, 0.8)
		launchElementalDragon(ctx, "Suiton", startPos, endPos, travel)
		runHelixSwarm(ctx, 3, startPos, endPos, travel, { radius = 2.0, twist = 11, sway = 2.8, lift = 2.6, smooth = true })
	end,
	Impact = function(ctx)
		local fx = ctx.fx
		local worldVfx = container()
		local cSea = Color3.fromRGB(64, 212, 255)
		local cFoam = Color3.fromRGB(232, 252, 255)
		if ctx.follow then ctx.follow:Disconnect(); ctx.follow = nil end
		if ctx.dragon then ctx.dragon:playImpactDissolve() end
		setSwarmEnabled(fx, 3, false)

		local targets = if typeof(ctx.targets) == "table" and #ctx.targets > 0 then ctx.targets else { ctx.target }
		local primaryPos = targetCenter(ctx.target)
		local tRoot = rootOf(ctx.target)
		local floorCenter = Vector3.new(tRoot.Position.X, groundY(ctx.target) + 0.08, tRoot.Position.Z)

		fx.Hit.CFrame = CFrame.new(primaryPos)
		playSfx(fx.Hit, "ImpactSfx")
		VfxAssets.PlayElementalSfx(fx.Hit, "Water", "Impact", 1.3)
		CombatAnimator.Hitstop(ctx.attacker, 0.055)
		ImpactJuice.PlayImpactFrame("Special", cSea)
		hitAllTargets(ctx, { Heavy = true, Color = cSea })
		fovPunch(-4.8, 0.055, 0.26)
		springShake(0.58, 0.40, 40, 9.5, 1.7)
		pulseLight(fx.Hit:FindFirstChild("HitLight"), 4.0, 26)

		MeshVfx.SpawnAnimatedMesh(worldVfx, "ShockDome", CFrame.new(floorCenter + Vector3.new(0, 0.6, 0)), {
			Color = cSea, Color2 = cFoam, ScaleStart = Vector3.new(2.8, 2.2, 2.8), ScaleEnd = Vector3.new(17.0, 12.5, 17.0), Duration = 0.50,
		})
		MeshVfx.SpawnAnimatedMesh(worldVfx, "WindVortex", CFrame.new(floorCenter + Vector3.new(0, 0.8, 0)), {
			Color = cSea, Color2 = cFoam, ScaleStart = Vector3.new(3.0, 2.6, 3.0), ScaleEnd = Vector3.new(13.5, 12.0, 13.5), SpinRate = Vector3.new(0, 14, 0), Duration = 0.58, StartTrans = 0.20, EndTrans = 1,
		})
		MeshVfx.SpawnAnimatedMesh(worldVfx, "ImpactRing", CFrame.new(floorCenter + Vector3.new(0, 0.2, 0)), {
			Color = cFoam, Color2 = cSea, ScaleStart = Vector3.new(2.4, 0.8, 2.4), ScaleEnd = Vector3.new(18.0, 1.8, 18.0), Duration = 0.48,
		})

		for idx, tgt in ipairs(targets) do
			if not alive(tgt) then continue end
			local tp = targetCenter(tgt)
			local mult = if idx == 1 then 1 else 0.70
			fx.Hit.CFrame = CFrame.new(tp)
			emit(fx.Hit, "SplashBurst", math.floor(44 * mult))
			emit(fx.Hit, "SeaMist", math.floor(30 * mult))
			emit(fx.Hit, "WaterStreaks", math.floor(46 * mult))
			MeshVfx.EmitFlipbook(worldVfx, tp, "WaterSplash4x4", {
				Color1 = cFoam, Color2 = cSea, Count = math.floor(11 * mult), SizeStart = 3.2, SizeEnd = 8.4, SpeedMin = 5, SpeedMax = 18, Life = 0.50, Brightness = 4.6,
			})
		end
		task.delay(0.12, function()
			if not ctx.alive then return end
			fx.Hit.CFrame = CFrame.new(primaryPos)
			emit(fx.Hit, "SplashBurst", 28)
			emit(fx.Hit, "WaterStreaks", 32)
		end)
		runVortexOrbiters(ctx, 2, primaryPos, 0.68, { startR = 2.2, endR = 5.4, spin = 13, riseH = 5.2, startY = -0.9, staggerY = 1.0 })
	end,
	Duration = 1.90,
}

-- 4. VENTO (Futon: Tempestade Celeste — Assinatura): vendaval 3D sobe ao redor -> MultiBeam + BeamSpiral -> furacao colossal de laminas!
HANDLERS.FutonTempestadeCeleste = {
	Charge = function(ctx)
		local fx = ctx.fx
		local worldVfx = container()
		local cWind = Color3.fromRGB(92, 246, 178)
		playSfx(fx.Origin, "ChargeSfx")
		VfxAssets.PlayElementalSfx(fx.Origin, "Wind", "Charge", 1.25)
		ImpactJuice.PlayArenaDarken(1.78, Color3.fromRGB(18, 138, 98), 0.54)
		local aRoot = rootOf(ctx.attacker)
		local footBase = Vector3.new(aRoot.Position.X, groundY(ctx.attacker) + 0.08, aRoot.Position.Z)
		fx.Origin.CFrame = CFrame.new(aRoot.Position + Vector3.new(0, 0.6, 0))
		MeshVfx.SpawnLevitatingRocks(worldVfx, footBase, 8.6, 10, 0.78)
		MeshVfx.SpawnAnimatedMesh(worldVfx, "WindVortex", CFrame.new(footBase + Vector3.new(0, 0.6, 0)), {
			Color = cWind, Color2 = Color3.new(1, 1, 1), ScaleStart = Vector3.new(6.8, 3.2, 6.8), ScaleEnd = Vector3.new(2.8, 9.5, 2.8), SpinRate = Vector3.new(0, 16, 0), Duration = 0.62, StartTrans = 0.25, EndTrans = 0.9,
		})
		emit(fx.Origin, "WindChargeStreaks", 36)
		emit(fx.Origin, "KonohaLeaves", 24)
		pulseLight(fx.Origin:FindFirstChild("OriginLight"), 3.6, 18)
		ctx.chargeOrb = runVortexOrbiters(ctx, 3, aRoot.Position, 0.60, { startR = 3.8, endR = 1.6, spin = 14, riseH = 3.2, startY = -0.8, staggerY = 0.8 })
	end,
	Release = function(ctx)
		local fx = ctx.fx
		local worldVfx = container()
		local cWind = Color3.fromRGB(92, 246, 178)
		local cPale = Color3.fromRGB(224, 255, 240)
		if ctx.chargeOrb then ctx.chargeOrb:Disconnect(); ctx.chargeOrb = nil end
		setOrbitersEnabled(fx, 3, false)
		playSfx(fx.Origin, "ReleaseSfx")
		VfxAssets.PlayElementalSfx(fx.Origin, "Wind", "Release", 1.3)

		local aRoot = rootOf(ctx.attacker)
		local startPos = aRoot.CFrame:PointToWorldSpace(Vector3.new(0, 1.35, -2.0))
		local endPos = targetCenter(ctx.target)
		local travel = math.max(0.28, (ctx.timing.Impact or 1.48) - (ctx.timing.Release or 0.92))
		local totalDist = math.max(4, (endPos - startPos).Magnitude)

		local mb = MeshVfx.SpawnMultiBeam(worldVfx, startPos, endPos, cPale, cWind, { Width = 3.0, TextureSpeed = 7.5 })
		ctx.multiBeam = mb
		ctx.onCleanup = function()
			if ctx.multiBeam then
				ctx.multiBeam.FadeOut(0.18)
				ctx.multiBeam = nil
			end
		end
		MeshVfx.SpawnAnimatedMesh(worldVfx, "BeamSpiral", CFrame.lookAt((startPos + endPos) * 0.5, endPos), {
			Color = cWind, Color2 = cPale, ScaleStart = Vector3.new(2.8, 2.8, totalDist * 0.5), ScaleEnd = Vector3.new(6.8, 6.8, totalDist * 1.05), SpinRate = Vector3.new(0, 0, 18), Duration = travel + 0.25, StartTrans = 0.18, EndTrans = 1,
		})

		springShake(0.34, 0.38, 42, 9.5, 1.2)
		runHelixSwarm(ctx, 3, startPos, endPos, travel, { radius = 2.2, twist = 16, sway = 2.0, lift = 1.3, smooth = true })
	end,
	Impact = function(ctx)
		local fx = ctx.fx
		local worldVfx = container()
		local cWind = Color3.fromRGB(92, 246, 178)
		local cPale = Color3.fromRGB(228, 255, 242)
		if ctx.follow then ctx.follow:Disconnect(); ctx.follow = nil end
		setSwarmEnabled(fx, 3, false)
		if ctx.multiBeam then
			ctx.multiBeam.FadeOut(0.24)
			ctx.multiBeam = nil
		end

		local targets = if typeof(ctx.targets) == "table" and #ctx.targets > 0 then ctx.targets else { ctx.target }
		local primaryPos = targetCenter(ctx.target)
		local tRoot = rootOf(ctx.target)
		local floorCenter = Vector3.new(tRoot.Position.X, groundY(ctx.target) + 0.08, tRoot.Position.Z)
		local aPos = rootOf(ctx.attacker).Position
		local hitLook = CFrame.lookAt(primaryPos, Vector3.new(aPos.X, primaryPos.Y, aPos.Z))

		fx.Hit.CFrame = CFrame.new(primaryPos)
		playSfx(fx.Hit, "ImpactSfx")
		VfxAssets.PlayElementalSfx(fx.Hit, "Wind", "Impact", 1.35)
		VfxAssets.PlayElementalSfx(fx.Hit, "Blade", "Impact", 1.0)
		CombatAnimator.Hitstop(ctx.attacker, 0.065)
		ImpactJuice.PlayImpactFrame("Signature", cWind)
		hitAllTargets(ctx, { Heavy = true, Crit = true, Color = cWind })
		fovPunch(-6.0, 0.06, 0.32)
		springShake(0.68, 0.46, 46, 9.5, 2.3)
		pulseLight(fx.Hit:FindFirstChild("HitLight"), 4.0, 28)

		-- Furacao colossal 3D + 3 laminas de vento SlashCrescent + ShockDome + destrocos!
		MeshVfx.SpawnAnimatedMesh(worldVfx, "WindVortex", CFrame.new(floorCenter + Vector3.new(0, 1.0, 0)), {
			Color = cWind, Color2 = cPale, ScaleStart = Vector3.new(4.2, 3.8, 4.2), ScaleEnd = Vector3.new(20.5, 18.5, 20.5), SpinRate = Vector3.new(0, 18, 0), Duration = 0.72, StartTrans = 0.16, EndTrans = 1,
		})
		MeshVfx.SpawnAnimatedMesh(worldVfx, "ShockDome", CFrame.new(floorCenter + Vector3.new(0, 0.6, 0)), {
			Color = cPale, Color2 = cWind, ScaleStart = Vector3.new(3.2, 2.5, 3.2), ScaleEnd = Vector3.new(19.0, 13.5, 19.0), Duration = 0.52,
		})
		for i, deg in ipairs({ 32, -38, 12 }) do
			task.delay((i - 1) * 0.055, function()
				if not ctx.alive then return end
				MeshVfx.SpawnAnimatedMesh(worldVfx, "SlashCrescent", hitLook * CFrame.Angles(0, 0, math.rad(deg)), {
					Color = cWind, Color2 = Color3.new(1, 1, 1), ScaleStart = Vector3.new(3.2, 2.0, 3.2), ScaleEnd = Vector3.new(13.5, 3.0, 13.5), SpinRate = Vector3.new(0, if i % 2 == 0 then -16 else 16, 0), Duration = 0.32,
				})
				MeshVfx.EmitFlipbook(worldVfx, primaryPos, "SlashArc4x4", {
					Color1 = Color3.new(1, 1, 1), Color2 = cWind, Count = 6, SizeStart = 3.4, SizeEnd = 7.8, Life = 0.34, Brightness = 4.8,
				})
			end)
		end
		MeshVfx.SpawnGroundImpact(worldVfx, floorCenter, { Radius = 11.5, RockCount = 14, Duration = 1.45, DustColor = cPale })
		MeshVfx.EmitFlipbook(worldVfx, primaryPos, "PetalSwirl4x4", {
			Color1 = cPale, Color2 = cWind, Count = 16, SizeStart = 3.4, SizeEnd = 9.0, SpeedMin = 6, SpeedMax = 20, Life = 0.62, Brightness = 4.6,
		})

		for idx, tgt in ipairs(targets) do
			if not alive(tgt) then continue end
			local tp = targetCenter(tgt)
			local mult = if idx == 1 then 1 else 0.70
			fx.Hit.CFrame = CFrame.new(tp)
			emit(fx.Hit, "TempestMist", math.floor(36 * mult))
			emit(fx.Hit, "TempestStreaks", math.floor(56 * mult))
			emit(fx.Hit, "TempestLeaves", math.floor(36 * mult))
		end
		task.delay(0.14, function()
			if not ctx.alive then return end
			fx.Hit.CFrame = CFrame.new(primaryPos + Vector3.new(0, 1.2, 0))
			emit(fx.Hit, "TempestMist", 24)
			emit(fx.Hit, "TempestStreaks", 42)
		end)
		task.delay(0.36, function()
			if not ctx.alive then return end
			fx.Hit.CFrame = CFrame.new(primaryPos + Vector3.new(0, 1.8, 0))
			emit(fx.Hit, "ResidueWind", 28)
			emit(fx.Hit, "TempestLeaves", 18)
		end)

		runVortexOrbiters(ctx, 3, primaryPos, 0.78, { startR = 2.0, endR = 6.2, spin = 17, riseH = 7.4, startY = -1.0, staggerY = 1.1 })
	end,
	Duration = 2.30,
}

--------------------------------------------------------------------
-- Sistema Procedural de VFX para Golpes Genericos e Classicos
-- (Leve, sem cilindros finais, 100% versionado em codigo, suporte 1x1 e 2x2)
--------------------------------------------------------------------
local procActive = {} -- [Model] = ctx

local ProcVfxMod = require(VfxKit:WaitForChild("ProcVfxHandlers"))
local procPack = ProcVfxMod.Build({
	pulseLight = pulseLight,
	lowQuality = lowQuality,
	rootOf = rootOf,
	groundY = groundY,
	handPos = handPos,
	leftHandPos = leftHandPos,
	targetCenter = targetCenter,
	alive = alive,
	flat = flat,
	springShake = springShake,
	fovPunch = fovPunch,
	CombatAnimator = CombatAnimator,
	SukunaVFX = SukunaVFX,
	Moves = Moves,
})
local GENERIC_STYLES = procPack.GENERIC_STYLES
local PROC_HANDLERS = procPack.PROC_HANDLERS
local fallbackGenericStyle = procPack.fallbackGenericStyle

--------------------------------------------------------------------
-- API
--------------------------------------------------------------------
local function runEffect(name: string, attacker: Model, target: Model, timing, track: AnimationTrack?, exactTiming: boolean?, moveId: string?, targetModels: { Model }?)
	local isProc = false
	local handler = HANDLERS[name]
	if not handler then
		handler = PROC_HANDLERS[name]
		isProc = handler ~= nil
	end
	if not handler or not attacker or not rootOf(attacker) then
		return false
	end
	target = if target and rootOf(target) then target else attacker

	local fx: Model?
	if isProc then
		local m = Instance.new("Model")
		m.Name = "ProcVfx_" .. name
		m.Parent = container()
		fx = m
	else
		fx = acquire(name)
	end
	if not fx then
		return false
	end

	local ctx = {
		fx = fx,
		vfxName = name,
		moveId = moveId,
		attacker = attacker,
		target = target,
		targets = targetModels,
		timing = timing or {},
		cfg = if isProc then ((moveId and GENERIC_STYLES[moveId]) or fallbackGenericStyle(moveId)) else nil,
		alive = true,
	}
	if isProc then
		procActive[fx] = ctx
	end

	local fired = {}
	local function fire(phase)
		if fired[phase] or not ctx.alive then
			return
		end
		fired[phase] = true
		local fn = handler[phase]
		-- atacante ou alvo saiu do mundo: pula a fase (o efeito e liberado no fim normalmente)
		if fn and alive(ctx.attacker) and alive(ctx.target) then
			local ok, err = pcall(fn, ctx)
			if not ok then
				warn("[Vfx] " .. name .. "." .. phase .. ": " .. tostring(err))
			end
		end
	end
	local conns = {}
	if track then
		for _, phase in PHASES do
			table.insert(conns, track:GetMarkerReachedSignal(phase):Connect(function()
				fire(phase)
			end))
		end
	end
	-- reserva: se o marcador nao chegar (animacao nao carregou), dispara pelo tempo do golpe
	for _, phase in PHASES do
		local t = ctx.timing[phase]
		if t then
			task.delay(t + (if track and not exactTiming then 0.1 else 0), function()
				fire(phase)
			end)
		elseif not track then
			fire(phase)
		end
	end
	local myCutIn = cutInState
	task.delay((ctx.timing.Impact or 0) + (handler.Duration or 1.2), function()
		ctx.alive = false
		if ctx.follow then
			ctx.follow:Disconnect()
		end
		if ctx.onCleanup then
			pcall(ctx.onCleanup)
		end
		for _, c in conns do
			c:Disconnect()
		end
		if myCutIn and cutInState == myCutIn then
			clearCutIn()
		end
		if isProc then
			procActive[fx] = nil
			if fx.Parent then
				fx:Destroy()
			end
		else
			release(fx)
		end
	end)
	return true
end

function VfxController.HasVfx(name: string?): boolean
	if not name then
		return false
	end
	if PROC_HANDLERS[name] ~= nil then
		return true
	end
	return HANDLERS[name] ~= nil and VFX:FindFirstChild(name) ~= nil
end

function VfxController.Play(name: string, attacker: Model, target: Model?)
	return runEffect(name, attacker, target, nil, nil)
end

local function loadTrack(model: Model, animName: string): AnimationTrack?
	local cache = tracks[model]
	if cache and cache[animName] then
		return cache[animName]
	end
	local folder = model:FindFirstChild("Animations")
	local anim = folder and folder:FindFirstChild(animName)
	local hum = model:FindFirstChildOfClass("Humanoid")
	local animator = hum and hum:FindFirstChildOfClass("Animator")
	if not (anim and animator) then
		return nil
	end
	local ok, track = pcall(function()
		return animator:LoadAnimation(anim)
	end)
	if not ok then
		return nil
	end
	track.Priority = Enum.AnimationPriority.Action2
	track.Looped = false
	tracks[model] = cache or {}
	tracks[model][animName] = track
	return track
end

-- Carrega antes as animacoes de golpe de um modelo (evita atraso no primeiro uso)
function VfxController.Preload(model: Model, moveIds: { string }?)
	if not model then
		return
	end
	for _, id in moveIds or {} do
		local move = Moves.Get(id)
		if move and move.Anim and not CombatAnimator.Has(move.Anim) then
			loadTrack(model, move.Anim)
		end
	end
end

-- Mapa de golpes corpo a corpo que executam Dash + Afterimages ate a frente do alvo
local MELEE_DASH_VFX: { [string]: { Standoff: number?, Afterimages: number?, ReturnDelay: number?, Color: Color3? } } = {
	GenMelee = { Standoff = 2.4, Afterimages = 3, ReturnDelay = 0.18 },
	GenSlash = { Standoff = 3.0, Afterimages = 3, ReturnDelay = 0.20 },
	CorteBasico = { Standoff = 3.0, Afterimages = 2, ReturnDelay = 0.18, Color = Color3.fromRGB(165, 224, 255) },
	CorteCruzado = { Standoff = 3.1, Afterimages = 3, ReturnDelay = 0.22, Color = Color3.fromRGB(150, 228, 255) },
	ComboMarcial = { Standoff = 2.5, Afterimages = 3, ReturnDelay = 0.22, Color = Color3.fromRGB(255, 186, 86) },
	CorteMurakumo = { Standoff = 3.4, Afterimages = 3, ReturnDelay = 0.24, Color = Color3.fromRGB(145, 228, 255) },
	Arranhao = { Standoff = 2.4, Afterimages = 2, ReturnDelay = 0.16, Color = Color3.fromRGB(255, 200, 130) },
	-- Nota: SocoSismico NAO usa MeleeDash (e golpe de choque no ar do proprio altar; dash tirava o Barba Alva da camera!)
}

-- Toca animacao + efeito de um golpe. Retorna false se o golpe nao tem Anim/Vfx.
-- speedMult opcional (< 1 deixa a animacao e timings mais lentos, usado na Raid para melhor foco visual).
function VfxController.PlayMove(moveId: string, attacker: Model, target: Model?, targetModels: { Model }?, speedMult: number?)
	local move = Moves.Get(moveId)
	if not move or not move.Vfx or not attacker then
		return false
	end
	local spd = if speedMult and speedMult > 0 then math.clamp(speedMult, 0.35, 2.5) else 1
	local effTiming = move.Timing
	if spd ~= 1 and typeof(move.Timing) == "table" then
		effTiming = {}
		for k, v in pairs(move.Timing) do
			effTiming[k] = if typeof(v) == "number" then (v / spd) else v
		end
	end
	local track: AnimationTrack? = nil
	local usedProcedural = false
	if move.Anim and CombatAnimator.Has(move.Anim) then
		usedProcedural = CombatAnimator.Play(attacker, move.Anim, effTiming, target, spd)
	end
	if not usedProcedural then
		track = move.Anim and loadTrack(attacker, move.Anim)
		if track then
			track:Play(0.05)
			track:AdjustSpeed((move.AnimSpeed or 1) * spd)
		elseif move.Anim then
			-- Fallback procedural caso o modelo nao possua a AnimationTrack especifica (ex.: ComboMarcial)
			usedProcedural = CombatAnimator.Play(attacker, "PunchHeavy", effTiming, target, spd)
		end
	end
	local dashCfg = MELEE_DASH_VFX[move.Vfx]
	if dashCfg and target and target ~= attacker then
		local style = GENERIC_STYLES[moveId]
		local dashCol = (style and style.c1) or dashCfg.Color or Color3.fromRGB(165, 224, 255)
		ImpactJuice.PlayMeleeDash(attacker, target, effTiming, {
			Color = dashCol,
			Standoff = dashCfg.Standoff,
			Afterimages = dashCfg.Afterimages,
			ReturnDelay = dashCfg.ReturnDelay,
		})
	end
	if move.CutIn then
		playCutIn(move, attacker, effTiming)
	end
	if move.SpecialCamera then
		BattleCameraDirector.PlaySpecialMove(moveId, attacker, target, targetModels, effTiming)
	end
	return runEffect(move.Vfx, attacker, target, effTiming, track, move.AnimSpeed ~= nil or usedProcedural or spd ~= 1, moveId, targetModels)
end

-- Hitflash + Knockback/Stagger elastico no alvo ao receber dano
function VfxController.PlayHitReaction(target: Model?, attackerOrPos: (Model | Vector3)?, isCrit: boolean?, isHeavy: boolean?, color: Color3?)
	ImpactJuice.PlayHitReaction(target, attackerOrPos, {
		Crit = isCrit == true,
		Heavy = isHeavy == true,
		Color = color,
	})
end

-- Flash de Impact Frame + FOV punch em golpe critico
function VfxController.CritFlash()
	ImpactJuice.PlayImpactFrame("Crit", Color3.fromRGB(255, 220, 96))
	fovPunch(-3.0, 0.04, 0.18)
	springShake(0.32, 0.22, 46, 12, 1.0)
end

function VfxController.PlayDomainSlash(targets: { Model })
	SukunaVFX.OnDomainSlashEvent(targets)
end

function VfxController.CloseDomain()
	SukunaVFX.OnDomainEnd()
end

-- Limpa tudo no fim da batalha
function VfxController.Cleanup()
	ImpactJuice.Cleanup()
	SukunaVFX.Cleanup()
	pcall(function()
		local hpFolder = ReplicatedStorage:FindFirstChild("HollowPurple")
		local hpMod = hpFolder and hpFolder:FindFirstChild("HollowPurpleVFX")
		if hpMod and hpMod:IsA("ModuleScript") then
			require(hpMod).CleanupAll()
		end
	end)
	BattleCameraDirector.EndOverride()
	CombatAnimator.Cleanup()
	clearCutIn()
	for m, ctx in procActive do
		procActive[m] = nil
		ctx.alive = false
		if ctx.follow then
			ctx.follow:Disconnect()
		end
		if m.Parent then
			m:Destroy()
		end
	end
	for m in active do
		active[m] = nil
		m:Destroy()
	end
	for name, list in pool do
		for _, m in list do
			m:Destroy()
		end
		pool[name] = nil
	end
	local f = workspace:FindFirstChild("BattleVfx")
	if f then
		f:Destroy()
	end
	table.clear(tracks)
end

return VfxController
