--[[
	MovementClient (StarterPlayerScripts)
	Mobilidade livre pelo mapa:
	  - Corrida natural (WalkSpeed = 24 por padrao, respeitando congelamentos de batalha/cutscene)
	  - Pulo Duplo livre no ar com animacao acrobatica procedural e particulas suaves de vento
	  - Dash animado (tecla Q / LeftShift ou botao na tela) com inclinacao de corrida anime,
	    rastro Trail fluido e particulas puras (zero cones/blocos rigidos)
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local Debris = game:GetService("Debris")

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")
local UI = require(ReplicatedStorage:WaitForChild("UI"))
local T = UI.Theme

local RUN_SPEED = 24
local DASH_SPEED = 68
local DASH_DURATION = 0.21
local DASH_COOLDOWN = 1.15
local DOUBLE_JUMP_POWER = 54
local DOUBLE_JUMP_MIN_AIR_DELAY = 0.16
local MAX_AIR_JUMPS = 1

--------------------------------------------------------------------
-- HUD do Botao de Dash (canto inferior direito, sem colidir com Bonus/TeamBar)
--------------------------------------------------------------------
local isTouchOnly = UserInputService.TouchEnabled and not UserInputService.MouseEnabled

local hudGui = Instance.new("ScreenGui")
hudGui.Name = "MovementHudGui"
hudGui.ResetOnSpawn = false
hudGui.IgnoreGuiInset = false
hudGui.DisplayOrder = 4
hudGui.Parent = playerGui

local canvas = UI.screen(hudGui)

local dashHolder = Instance.new("Frame")
dashHolder.Name = "DashHolder"
dashHolder.BackgroundTransparency = 1
dashHolder.Size = UDim2.fromOffset(72, 72)
dashHolder.Position = if isTouchOnly then UDim2.fromScale(0.84, 0.84) else UDim2.fromScale(0.985, 0.855)
dashHolder.AnchorPoint = Vector2.new(1, 1)
dashHolder.ZIndex = 5
dashHolder.Parent = canvas

local dashBtn, dashFace = UI.button(dashHolder, {
	Name = "DashButton",
	Icon = "run",
	Text = "DASH",
	Color = "blue",
	Layout = "stack",
	Role = "Small",
	Size = UDim2.fromScale(1, 1),
	Corner = 0.34,
	ZIndex = 6,
})

local keyHint = Instance.new("Frame")
keyHint.Name = "KeyHint"
keyHint.Size = UDim2.fromOffset(24, 18)
keyHint.Position = UDim2.fromScale(0.06, 0.04)
keyHint.BackgroundColor3 = T.Outline
keyHint.BackgroundTransparency = 0.15
keyHint.BorderSizePixel = 0
keyHint.ZIndex = 12
keyHint.Visible = not isTouchOnly
local khCorner = Instance.new("UICorner")
khCorner.CornerRadius = UDim.new(0.35, 0)
khCorner.Parent = keyHint
UI.text(keyHint, "Q", {
	Name = "Text",
	Size = UDim2.fromScale(1, 1),
	Role = "Small",
	Color = "gold",
	ZIndex = 13,
	StrokeMult = 0.4,
})
keyHint.Parent = dashBtn

local cdOverlay = Instance.new("Frame")
cdOverlay.Name = "Cooldown"
cdOverlay.Size = UDim2.fromScale(1, 1)
cdOverlay.BackgroundColor3 = Color3.fromRGB(10, 14, 34)
cdOverlay.BackgroundTransparency = 0.36
cdOverlay.BorderSizePixel = 0
cdOverlay.ZIndex = 14
cdOverlay.Visible = false
local cdCorner = Instance.new("UICorner")
cdCorner.CornerRadius = UDim.new(0.34, 0)
cdCorner.Parent = cdOverlay
local cdLabel = UI.text(cdOverlay, "", {
	Name = "Timer",
	Size = UDim2.fromScale(0.9, 0.56),
	Position = UDim2.fromScale(0.05, 0.22),
	Role = "Body",
	Color = "onDark",
	ZIndex = 15,
})
cdOverlay.Parent = dashFace

local function updateDashLayout()
	local w = canvas.AbsoluteSize.X
	if w < 40 then
		return
	end
	if isTouchOnly or w < 820 then
		dashHolder.Size = UDim2.fromOffset(64, 64)
		dashHolder.Position = UDim2.fromScale(0.84, 0.84)
		keyHint.Visible = false
	else
		dashHolder.Size = UDim2.fromOffset(72, 72)
		dashHolder.Position = UDim2.fromScale(0.985, 0.855)
		keyHint.Visible = true
	end
end
canvas:GetPropertyChangedSignal("AbsoluteSize"):Connect(updateDashLayout)
task.defer(updateDashLayout)

--------------------------------------------------------------------
-- Estado do personagem e animacoes procedurais (R15 & R6)
--------------------------------------------------------------------
local char: Model? = nil
local hum: Humanoid? = nil
local hrp: BasePart? = nil
local joints: { [string]: Motor6D } = {}

local airJumpsLeft = MAX_AIR_JUMPS
local leftGroundAt = 0
local lastAirJumpAt = 0
local dashReadyAt = 0
local dashingUntil = 0
local dashStartedAt = 0
local jumpSpinUntil = 0
local jumpSpinStart = 0
local activeDashVel: LinearVelocity? = nil
local activeDashAtt: Attachment? = nil

local function canMoveFreely(): boolean
	if not char or not hum or not hrp then
		return false
	end
	if hum.Health <= 0 or hum.Sit then
		return false
	end
	if UI.inBattle() then
		return false
	end
	if player:GetAttribute("InSummon") == true then
		return false
	end
	if playerGui:GetAttribute("InRaidBattle") == true then
		return false
	end
	-- Respeita congelamentos (ex: escolhendo inicial ou cutscene com WalkSpeed 0)
	if hum.WalkSpeed <= 1 then
		return false
	end
	return true
end

local function emitPureWindBurst(originPart: BasePart, count: number, speedRange: NumberRange, colorStart: Color3, colorEnd: Color3, offset: Vector3)
	local att = Instance.new("Attachment")
	att.Position = offset
	att.Parent = originPart

	local emitter = Instance.new("ParticleEmitter")
	emitter.Texture = "rbxasset://textures/particles/sparkles_main.dds"
	emitter.Color = ColorSequence.new(colorStart, colorEnd)
	emitter.LightEmission = 0.85
	emitter.LightInfluence = 0.1
	emitter.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.45),
		NumberSequenceKeypoint.new(0.45, 0.95),
		NumberSequenceKeypoint.new(1, 0),
	})
	emitter.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.15),
		NumberSequenceKeypoint.new(0.6, 0.45),
		NumberSequenceKeypoint.new(1, 1),
	})
	emitter.Lifetime = NumberRange.new(0.22, 0.42)
	emitter.Speed = speedRange
	emitter.SpreadAngle = Vector2.new(180, 35)
	emitter.Drag = 6
	emitter.Rate = 0
	emitter.Parent = att
	emitter:Emit(count)

	local mist = Instance.new("ParticleEmitter")
	mist.Texture = "rbxasset://textures/particles/smoke_main.dds"
	mist.Color = ColorSequence.new(Color3.fromRGB(225, 245, 255), colorEnd)
	mist.LightEmission = 0.4
	mist.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.6),
		NumberSequenceKeypoint.new(0.5, 1.65),
		NumberSequenceKeypoint.new(1, 2.2),
	})
	mist.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.45),
		NumberSequenceKeypoint.new(0.55, 0.72),
		NumberSequenceKeypoint.new(1, 1),
	})
	mist.Lifetime = NumberRange.new(0.24, 0.4)
	mist.Speed = NumberRange.new(6, 15)
	mist.SpreadAngle = Vector2.new(180, 20)
	mist.Drag = 7
	mist.Rate = 0
	mist.Parent = att
	mist:Emit(math.max(6, math.floor(count * 0.55)))

	Debris:AddItem(att, 0.65)
end

local function attachDashTrail(rootPart: BasePart, duration: number)
	local a0 = Instance.new("Attachment")
	a0.Position = Vector3.new(0, 1.35, 0)
	a0.Parent = rootPart
	local a1 = Instance.new("Attachment")
	a1.Position = Vector3.new(0, -1.15, 0)
	a1.Parent = rootPart

	local trail = Instance.new("Trail")
	trail.Attachment0 = a0
	trail.Attachment1 = a1
	trail.FaceCamera = true
	trail.Lifetime = 0.24
	trail.MinLength = 0.1
	trail.LightEmission = 0.9
	trail.Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0, Color3.fromRGB(220, 248, 255)),
		ColorSequenceKeypoint.new(0.5, Color3.fromRGB(80, 190, 255)),
		ColorSequenceKeypoint.new(1, Color3.fromRGB(40, 110, 255)),
	})
	trail.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.18),
		NumberSequenceKeypoint.new(0.65, 0.55),
		NumberSequenceKeypoint.new(1, 1),
	})
	trail.WidthScale = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 1),
		NumberSequenceKeypoint.new(1, 0.2),
	})
	trail.Parent = rootPart

	task.delay(duration, function()
		if trail and trail.Parent then
			trail.Enabled = false
		end
	end)
	Debris:AddItem(trail, duration + 0.35)
	Debris:AddItem(a0, duration + 0.35)
	Debris:AddItem(a1, duration + 0.35)
end

local function clearActiveDash()
	if activeDashVel then
		activeDashVel:Destroy()
		activeDashVel = nil
	end
	if activeDashAtt then
		activeDashAtt:Destroy()
		activeDashAtt = nil
	end
end

local function performDash()
	local now = os.clock()
	if now < dashReadyAt or now < dashingUntil then
		return
	end
	if not canMoveFreely() or not hrp or not hum then
		return
	end

	local dir = hum.MoveDirection
	dir = Vector3.new(dir.X, 0, dir.Z)
	if dir.Magnitude < 0.08 then
		local cam = workspace.CurrentCamera
		if cam then
			local look = cam.CFrame.LookVector
			dir = Vector3.new(look.X, 0, look.Z)
		end
	end
	if dir.Magnitude < 0.08 then
		local look = hrp.CFrame.LookVector
		dir = Vector3.new(look.X, 0, look.Z)
	end
	if dir.Magnitude < 0.01 then
		dir = Vector3.new(0, 0, -1)
	else
		dir = dir.Unit
	end

	dashStartedAt = now
	dashingUntil = now + DASH_DURATION
	dashReadyAt = now + DASH_COOLDOWN

	-- Alinha o personagem suavemente na direcao do dash
	hrp.CFrame = CFrame.lookAt(hrp.Position, hrp.Position + dir)

	clearActiveDash()
	local att = Instance.new("Attachment")
	att.Name = "DashAttachment"
	att.Parent = hrp
	local lv = Instance.new("LinearVelocity")
	lv.Name = "DashVelocity"
	lv.Attachment0 = att
	lv.RelativeTo = Enum.ActuatorRelativeTo.World
	lv.VelocityConstraintMode = Enum.VelocityConstraintMode.Vector
	lv.ForceLimitMode = Enum.ForceLimitMode.PerAxis
	lv.MaxAxesForce = Vector3.new(95000, 0, 95000)
	lv.VectorVelocity = dir * DASH_SPEED
	lv.Parent = hrp
	activeDashAtt = att
	activeDashVel = lv

	-- Particulas puras + rastro fluido
	emitPureWindBurst(hrp, 16, NumberRange.new(10, 24), Color3.fromRGB(235, 250, 255), Color3.fromRGB(75, 185, 255), Vector3.new(0, -0.3, 0))
	attachDashTrail(hrp, DASH_DURATION + 0.04)
	UI.play("open")

	-- Pequeno pulso de FOV para sensacao de velocidade (so em camera normal)
	local cam = workspace.CurrentCamera
	if cam and cam.CameraType == Enum.CameraType.Custom then
		local baseFov = math.clamp(cam.FieldOfView, 60, 75)
		TweenService:Create(cam, TweenInfo.new(0.08, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { FieldOfView = baseFov + 5 }):Play()
		task.delay(DASH_DURATION, function()
			if cam and cam.CameraType == Enum.CameraType.Custom and not UI.inBattle() then
				TweenService:Create(cam, TweenInfo.new(0.2, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { FieldOfView = baseFov }):Play()
			end
		end)
	end

	local token = dashStartedAt
	task.delay(DASH_DURATION, function()
		if dashStartedAt ~= token then
			return
		end
		clearActiveDash()
	end)
end

local function performDoubleJump()
	if not canMoveFreely() or not hum or not hrp then
		return
	end
	if airJumpsLeft <= 0 then
		return
	end
	local state = hum:GetState()
	local inAir = state == Enum.HumanoidStateType.Freefall or state == Enum.HumanoidStateType.Jumping
	if not inAir then
		return
	end
	local now = os.clock()
	if (now - leftGroundAt) < DOUBLE_JUMP_MIN_AIR_DELAY or (now - lastAirJumpAt) < DOUBLE_JUMP_MIN_AIR_DELAY then
		return
	end

	airJumpsLeft -= 1
	lastAirJumpAt = now
	jumpSpinStart = now
	jumpSpinUntil = now + 0.28

	local curVel = hrp.AssemblyLinearVelocity
	local boostY = math.max(hum.JumpPower > 1 and hum.JumpPower or DOUBLE_JUMP_POWER, DOUBLE_JUMP_POWER)
	hrp.AssemblyLinearVelocity = Vector3.new(curVel.X, boostY, curVel.Z)
	hum:ChangeState(Enum.HumanoidStateType.Jumping)

	emitPureWindBurst(hrp, 14, NumberRange.new(8, 18), Color3.fromRGB(255, 255, 255), Color3.fromRGB(130, 220, 255), Vector3.new(0, -2.5, 0))
	UI.play("click")
end

--------------------------------------------------------------------
-- Conexoes do personagem
--------------------------------------------------------------------
local charConns: { RBXScriptConnection } = {}

local function clearCharConns()
	for _, c in ipairs(charConns) do
		c:Disconnect()
	end
	table.clear(charConns)
end

local function cacheJoints(model: Model)
	table.clear(joints)
	for _, desc in ipairs(model:GetDescendants()) do
		if desc:IsA("Motor6D") then
			if desc.Name == "Root" or desc.Name == "RootJoint" or desc.Name == "Waist"
				or desc.Name == "LeftShoulder" or desc.Name == "RightShoulder"
				or desc.Name == "LeftHip" or desc.Name == "RightHip"
			then
				joints[desc.Name] = desc
			end
		end
	end
end

local function bindCharacter(model: Model)
	clearCharConns()
	clearActiveDash()
	char = model
	hum = model:WaitForChild("Humanoid", 10) :: Humanoid?
	hrp = model:WaitForChild("HumanoidRootPart", 10) :: BasePart?
	if not hum or not hrp then
		return
	end

	-- Corrida natural em vez de caminhada lenta
	if hum.WalkSpeed > 1 and hum.WalkSpeed < RUN_SPEED then
		hum.WalkSpeed = RUN_SPEED
	end
	airJumpsLeft = MAX_AIR_JUMPS
	cacheJoints(model)

	-- Garante que se algo redefinir para 16 (padrao do Roblox), volta para corrida natural 24
	-- sem interferir em WalkSpeed = 0 (batalha / cutscene)
	table.insert(charConns, hum:GetPropertyChangedSignal("WalkSpeed"):Connect(function()
		if hum and hum.WalkSpeed == 16 and not UI.inBattle() then
			hum.WalkSpeed = RUN_SPEED
		end
	end))

	table.insert(charConns, hum.StateChanged:Connect(function(_, newState)
		if newState == Enum.HumanoidStateType.Landed
			or newState == Enum.HumanoidStateType.Running
			or newState == Enum.HumanoidStateType.RunningNoPhysics
			or newState == Enum.HumanoidStateType.Climbing
			or newState == Enum.HumanoidStateType.Swimming
		then
			airJumpsLeft = MAX_AIR_JUMPS
		elseif newState == Enum.HumanoidStateType.Jumping or newState == Enum.HumanoidStateType.Freefall then
			if airJumpsLeft == MAX_AIR_JUMPS then
				leftGroundAt = os.clock()
			end
		end
	end))

	table.insert(charConns, hum.Died:Connect(function()
		clearActiveDash()
	end))
end

player.CharacterAdded:Connect(bindCharacter)
if player.Character then
	task.spawn(bindCharacter, player.Character)
end

--------------------------------------------------------------------
-- Inputs (Dash: Q / LeftShift / Botao na tela | Pulo Duplo: JumpRequest)
--------------------------------------------------------------------
dashBtn.Activated:Connect(performDash)

UserInputService.InputBegan:Connect(function(input, gp)
	if gp then
		return
	end
	if input.KeyCode == Enum.KeyCode.Q or input.KeyCode == Enum.KeyCode.LeftShift then
		if not UI.anyWindowOpen() then
			performDash()
		end
	end
end)

UserInputService.JumpRequest:Connect(function()
	if not UI.anyWindowOpen() then
		performDoubleJump()
	end
end)

--------------------------------------------------------------------
-- Loop visual: animacao procedural de Dash & Pulo Duplo + HUD Cooldown
--------------------------------------------------------------------
RunService.Stepped:Connect(function()
	local now = os.clock()
	if now < dashingUntil then
		local t = math.clamp((now - dashStartedAt) / DASH_DURATION, 0, 1)
		local env = math.sin(t * math.pi)
		local rootJoint = joints.Root or joints.RootJoint
		if rootJoint and rootJoint.Parent then
			local pitch = if rootJoint.Name == "RootJoint" then math.rad(28 * env) else math.rad(-26 * env)
			rootJoint.Transform = rootJoint.Transform * CFrame.Angles(pitch, 0, 0)
		end
		if joints.Waist and joints.Waist.Parent then
			joints.Waist.Transform = joints.Waist.Transform * CFrame.Angles(math.rad(-14 * env), 0, 0)
		end
		if joints.LeftShoulder and joints.LeftShoulder.Parent then
			joints.LeftShoulder.Transform = joints.LeftShoulder.Transform * CFrame.Angles(math.rad(-55 * env), 0, math.rad(-18 * env))
		end
		if joints.RightShoulder and joints.RightShoulder.Parent then
			joints.RightShoulder.Transform = joints.RightShoulder.Transform * CFrame.Angles(math.rad(-55 * env), 0, math.rad(18 * env))
		end
	elseif now < jumpSpinUntil then
		local t = math.clamp((now - jumpSpinStart) / 0.28, 0, 1)
		local rootJoint = joints.Root or joints.RootJoint
		if rootJoint and rootJoint.Parent then
			local spin = math.rad(-360 * t)
			if rootJoint.Name == "RootJoint" then
				spin = -spin
			end
			rootJoint.Transform = rootJoint.Transform * CFrame.Angles(spin, 0, 0)
		end
	end
end)

RunService.RenderStepped:Connect(function()
	local hide = UI.inBattle()
		or UI.anyWindowOpen()
		or player:GetAttribute("InSummon") == true
		or playerGui:GetAttribute("InRaidBattle") == true
		or (hum ~= nil and hum.WalkSpeed <= 1)
	dashHolder.Visible = not hide
	if hide then
		return
	end

	local left = dashReadyAt - os.clock()
	if left > 0.02 then
		cdOverlay.Visible = true
		cdLabel.Text = string.format("%.1fs", left)
	else
		cdOverlay.Visible = false
	end
end)
