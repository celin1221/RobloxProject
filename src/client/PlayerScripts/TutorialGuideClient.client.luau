--[[
	TutorialGuideClient (StarterPlayerScripts)
	Indicador visual claro na tela e no mundo 3D para a missao atual do tutorial (StarterTrack):
	  - Trilha luminosa (Beam animado) saindo do jogador ate o destino no mapa
	  - Marcador flutuante AlwaysOnTop sobre o objetivo com nome e distancia em metros
	  - Bussola discreta no topo-centro com seta rotativa apontando para o destino
	    (nunca sobrepoe batalha, janela aberta ou tela de invocacao; limpa tudo ao terminar o tutorial)
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")
local Remotes = ReplicatedStorage:WaitForChild("Remotes")
local Data = ReplicatedStorage:WaitForChild("Data")
local StarterTrack = require(Data:WaitForChild("StarterTrack"))
local UI = require(ReplicatedStorage:WaitForChild("UI"))
local T = UI.Theme

local profile = nil

--------------------------------------------------------------------
-- HUD de Bussola do Tutorial (topo-centro discreto, seta rotativa)
--------------------------------------------------------------------
local guideGui = Instance.new("ScreenGui")
guideGui.Name = "TutorialGuideGui"
guideGui.ResetOnSpawn = false
guideGui.IgnoreGuiInset = false
guideGui.DisplayOrder = 4
guideGui.Parent = playerGui

local canvas = UI.screen(guideGui)

local compass, compassFace = UI.panel(canvas, {
	Name = "Compass",
	Size = UDim2.fromScale(0.30, 0.062),
	Position = UDim2.fromScale(0.5, 0.118),
	AnchorPoint = Vector2.new(0.5, 0),
	Color = "panel",
	Corner = T.Corner.Pill,
	Shadow = false,
	Visible = false,
	MaxSize = Vector2.new(360, 40),
	MinSize = Vector2.new(220, 34),
	ZIndex = 6,
})
UI.stroke(compassFace, T.Palette.gold, 1.1)

local arrowWrap = Instance.new("Frame")
arrowWrap.Name = "ArrowWrap"
arrowWrap.Size = UDim2.fromScale(0.11, 0.78)
arrowWrap.Position = UDim2.fromScale(0.035, 0.5)
arrowWrap.AnchorPoint = Vector2.new(0, 0.5)
arrowWrap.BackgroundColor3 = Color3.fromRGB(255, 198, 42)
arrowWrap.BorderSizePixel = 0
arrowWrap.ZIndex = 7
local awc = Instance.new("UICorner")
awc.CornerRadius = UDim.new(0.5, 0)
awc.Parent = arrowWrap
local awAr = Instance.new("UIAspectRatioConstraint")
awAr.AspectRatio = 1
awAr.DominantAxis = Enum.DominantAxis.Height
awAr.Parent = arrowWrap
arrowWrap.Parent = compassFace

local arrowIcon = UI.icon(arrowWrap, "arrow", {
	Name = "Arrow",
	Size = UDim2.fromScale(0.74, 0.74),
	Position = UDim2.fromScale(0.5, 0.5),
	AnchorPoint = Vector2.new(0.5, 0.5),
	ZIndex = 8,
})

local compassLabel = UI.text(compassFace, "", {
	Name = "Label",
	Size = UDim2.fromScale(0.82, 0.82),
	Position = UDim2.fromScale(0.16, 0.09),
	Role = "Small",
	Color = "gold",
	AlignX = Enum.TextXAlignment.Left,
	StrokeMult = 0.55,
	ZIndex = 7,
})
compassLabel.TextWrapped = false

--------------------------------------------------------------------
-- Ancoras 3D: Beam luminoso + BillboardGui AlwaysOnTop sobre o alvo
--------------------------------------------------------------------
local targetPart = Instance.new("Part")
targetPart.Name = "_TutorialGuideTarget"
targetPart.Anchored = true
targetPart.CanCollide = false
targetPart.CanQuery = false
targetPart.CanTouch = false
targetPart.Transparency = 1
targetPart.Size = Vector3.new(1, 1, 1)
targetPart.Parent = workspace

local targetAtt = Instance.new("Attachment")
targetAtt.Name = "EndAtt"
targetAtt.Parent = targetPart

local beacon = Instance.new("BillboardGui")
beacon.Name = "TutorialBeacon"
beacon.Adornee = targetPart
beacon.AlwaysOnTop = true
beacon.Size = UDim2.fromOffset(230, 62)
beacon.StudsOffset = Vector3.new(0, 6.5, 0)
beacon.Enabled = false
beacon.Parent = playerGui

local bCard = Instance.new("Frame")
bCard.Name = "Card"
bCard.Size = UDim2.fromScale(1, 0.72)
bCard.BackgroundColor3 = Color3.fromRGB(22, 28, 66)
bCard.BackgroundTransparency = 0.08
bCard.BorderSizePixel = 0
bCard.Parent = beacon
local bcCorner = Instance.new("UICorner")
bcCorner.CornerRadius = UDim.new(0.32, 0)
bcCorner.Parent = bCard
local bcStroke = Instance.new("UIStroke")
bcStroke.Color = Color3.fromRGB(255, 214, 72)
bcStroke.Thickness = 2.6
bcStroke.Parent = bCard

local bTitle = Instance.new("TextLabel")
bTitle.Name = "Title"
bTitle.BackgroundTransparency = 1
bTitle.Size = UDim2.fromScale(0.92, 0.52)
bTitle.Position = UDim2.fromScale(0.04, 0.04)
bTitle.FontFace = T.Font
bTitle.TextScaled = true
bTitle.TextColor3 = Color3.fromRGB(255, 224, 92)
bTitle.TextStrokeColor3 = T.Outline
bTitle.TextStrokeTransparency = 0.15
bTitle.Text = ""
bTitle.Parent = bCard

local bDist = Instance.new("TextLabel")
bDist.Name = "Dist"
bDist.BackgroundTransparency = 1
bDist.Size = UDim2.fromScale(0.92, 0.42)
bDist.Position = UDim2.fromScale(0.04, 0.54)
bDist.FontFace = T.Font
bDist.TextScaled = true
bDist.TextColor3 = Color3.new(1, 1, 1)
bDist.TextStrokeColor3 = T.Outline
bDist.TextStrokeTransparency = 0.2
bDist.Text = ""
bDist.Parent = bCard

local playerAtt: Attachment? = nil
local guideBeam: Beam? = nil

local function ensureBeamOnRoot(hrp: BasePart)
	if playerAtt and playerAtt.Parent == hrp and guideBeam and guideBeam.Parent == hrp then
		return
	end
	if guideBeam then
		guideBeam:Destroy()
		guideBeam = nil
	end
	if playerAtt then
		playerAtt:Destroy()
		playerAtt = nil
	end
	local a0 = Instance.new("Attachment")
	a0.Name = "_TutorialGuideStart"
	a0.Position = Vector3.new(0, -1.2, 0)
	a0.Parent = hrp

	local bm = Instance.new("Beam")
	bm.Name = "_TutorialGuideBeam"
	bm.Attachment0 = a0
	bm.Attachment1 = targetAtt
	bm.FaceCamera = true
	bm.LightEmission = 1
	bm.LightInfluence = 0
	bm.Width0 = 0.85
	bm.Width1 = 1.45
	bm.CurveSize0 = 0
	bm.CurveSize1 = 0
	bm.Segments = 12
	bm.Texture = "rbxasset://textures/particles/sparkles_main.dds"
	bm.TextureMode = Enum.TextureMode.Wrap
	bm.TextureLength = 5
	bm.TextureSpeed = 2.4
	bm.Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0, Color3.fromRGB(80, 220, 255)),
		ColorSequenceKeypoint.new(0.5, Color3.fromRGB(255, 224, 92)),
		ColorSequenceKeypoint.new(1, Color3.fromRGB(255, 180, 40)),
	})
	bm.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.45),
		NumberSequenceKeypoint.new(0.15, 0.12),
		NumberSequenceKeypoint.new(0.85, 0.12),
		NumberSequenceKeypoint.new(1, 0.4),
	})
	bm.Enabled = false
	bm.Parent = hrp

	playerAtt = a0
	guideBeam = bm
end

local function positionOf(inst: Instance?): Vector3?
	if not inst then
		return nil
	end
	if inst:IsA("BasePart") then
		return inst.Position
	elseif inst:IsA("Model") then
		local ip = inst:FindFirstChild("InteractPoint", true)
		if ip and ip:IsA("BasePart") then
			return ip.Position
		end
		return inst:GetPivot().Position
	elseif inst:IsA("Folder") then
		local ip = inst:FindFirstChild("InteractPoint", true)
		if ip and ip:IsA("BasePart") then
			return ip.Position
		end
		for _, child in ipairs(inst:GetDescendants()) do
			if child:IsA("BasePart") then
				return child.Position
			end
		end
	end
	return nil
end

local function findOwnPlot(): Instance?
	local plots = workspace:FindFirstChild("Plots")
	if not plots then
		return nil
	end
	for _, plot in ipairs(plots:GetChildren()) do
		if plot:GetAttribute("OwnerUserId") == player.UserId then
			return plot
		end
	end
	return nil
end

local function findOwnRefuge(): Instance?
	local refugios = workspace:FindFirstChild("Refugios")
	if not refugios then
		return nil
	end
	local inId = player:GetAttribute("InRefuge")
	for _, r in ipairs(refugios:GetChildren()) do
		if (inId and r:GetAttribute("PlotId") == inId) or r:GetAttribute("OwnerUserId") == player.UserId then
			return r
		end
	end
	return nil
end

local function resolveTarget(targetId: string, defaultLabel: string): (Vector3?, string)
	local inRefuge = player:GetAttribute("InRefuge") ~= nil
	if inRefuge then
		local refuge = findOwnRefuge()
		if targetId == "RefugeCave" then
			-- Ja esta dentro do Refugio: aponta para o campo de selvagens
			if refuge then
				local wildFolder = refuge:FindFirstChild("Wild") or refuge:FindFirstChild("Selvagens")
				if wildFolder then
					for _, w in ipairs(wildFolder:GetChildren()) do
						local p = positionOf(w)
						if p then
							return p + Vector3.new(0, 2, 0), "ENFRENTE UM SELVAGEM"
						end
					end
				end
				local field = refuge:FindFirstChild("Field")
				local fp = positionOf(field)
				if fp then
					return fp + Vector3.new(0, 3, 0), "BATALHE NO REF\u{da}GIO"
				end
			end
		else
			-- Precisa voltar para a Praca antes de ir ao destino do mapa
			if refuge then
				local exitPt = refuge:FindFirstChild("ExitPoint")
				local ep = positionOf(exitPt)
				if ep then
					return ep + Vector3.new(0, 2, 0), "SAIR DO REF\u{da}GIO -> " .. defaultLabel
				end
			end
		end
	end

	local map = workspace:FindFirstChild("Map")
	if targetId == "PortalComum" then
		local portals = map and map:FindFirstChild("Portals")
		local p = positionOf(portals and (portals:FindFirstChild("PortalComum") or portals:FindFirstChild("Comum")))
		return p or Vector3.new(-35, 11, -35), defaultLabel
	elseif targetId == "HealingCenter" then
		local p = positionOf(map and map:FindFirstChild("HealingCenter"))
		return p or Vector3.new(-90, 11, 0), defaultLabel
	elseif targetId == "Tower" then
		local p = positionOf(map and map:FindFirstChild("Tower"))
		return p or Vector3.new(0, 11, 65), defaultLabel
	elseif targetId == "StarEvolutionShrine" then
		local shrine = map and map:FindFirstChild("StarEvolutionShrine")
		local p = positionOf(shrine and (shrine:FindFirstChild("StarMachine") or shrine))
		return p or Vector3.new(-220, 11, 0), defaultLabel
	elseif targetId == "PassiveRerollShrine" then
		local shrine = map and map:FindFirstChild("PassiveRerollShrine")
		local p = positionOf(shrine and (shrine:FindFirstChild("RerollMachine") or shrine))
		return p or Vector3.new(220, 11, 0), defaultLabel
	elseif targetId == "RefugeCave" then
		local plot = findOwnPlot()
		if plot then
			local pr = plot:FindFirstChild("RefugioPrompt", true)
			if pr and pr.Parent and pr.Parent:IsA("BasePart") then
				return pr.Parent.Position, defaultLabel
			end
			local cave = plot:FindFirstChild("Caverna", true) or plot:FindFirstChild("Cave", true)
			local cp = positionOf(cave) or positionOf(plot)
			if cp then
				return cp + Vector3.new(0, 2, 0), defaultLabel
			end
		end
		return Vector3.new(0, 11, -80), defaultLabel
	end
	return nil, defaultLabel
end

local function hideGuide()
	beacon.Enabled = false
	compass.Visible = false
	if guideBeam then
		guideBeam.Enabled = false
	end
end

local function onProfile(p)
	profile = p
end
Remotes:WaitForChild("ProfileUpdated").OnClientEvent:Connect(onProfile)
task.spawn(function()
	local ok, p = pcall(function()
		return Remotes:WaitForChild("GetProfile"):InvokeServer()
	end)
	if ok and p then
		profile = p
	end
end)

RunService.RenderStepped:Connect(function()
	if not profile or not profile.StarterChosen then
		hideGuide()
		return
	end
	if UI.inBattle() or player:GetAttribute("InSummon") == true or playerGui:GetAttribute("InRaidBattle") == true then
		hideGuide()
		return
	end
	local step, _, _, done = StarterTrack.CurrentStep(profile)
	if not step or done or not step.WorldTarget then
		hideGuide()
		return
	end

	local char = player.Character
	local hrp = char and char:FindFirstChild("HumanoidRootPart")
	if not hrp or not hrp:IsA("BasePart") then
		hideGuide()
		return
	end

	local dest, label = resolveTarget(step.WorldTarget, step.TargetLabel or step.Title)
	if not dest then
		hideGuide()
		return
	end

	local bob = math.sin(os.clock() * 3.5) * 0.65
	targetPart.CFrame = CFrame.new(dest + Vector3.new(0, 1.5, 0))
	beacon.StudsOffset = Vector3.new(0, 5.5 + bob, 0)

	local distStuds = (dest - hrp.Position).Magnitude
	local distMeters = math.max(1, math.floor(distStuds / 3.5 + 0.5))

	ensureBeamOnRoot(hrp)
	if guideBeam then
		guideBeam.Enabled = distStuds > 9
	end

	bTitle.Text = label
	bDist.Text = string.format("%dm", distMeters)
	beacon.Enabled = true

	-- Bussola no topo-centro com seta apontando para o destino relativo a camera
	if UI.anyWindowOpen() then
		compass.Visible = false
	else
		compass.Visible = true
		compassLabel.Text = string.format("V\u{c1} AT\u{c9}: %s (%dm)", label, distMeters)
		local cam = workspace.CurrentCamera
		if cam then
			local look = cam.CFrame.LookVector
			local right = cam.CFrame.RightVector
			local toTarget = dest - hrp.Position
			local flatLook = Vector3.new(look.X, 0, look.Z)
			local flatRight = Vector3.new(right.X, 0, right.Z)
			local flatTo = Vector3.new(toTarget.X, 0, toTarget.Z)
			if flatLook.Magnitude > 0.01 and flatTo.Magnitude > 0.1 then
				local fwdDot = flatLook.Unit:Dot(flatTo.Unit)
				local rightDot = flatRight.Unit:Dot(flatTo.Unit)
				-- O icone UI.Icons.arrow aponta para a direita (0 deg); ajustamos -90 deg para frente = cima
				local angleDeg = math.deg(math.atan2(rightDot, fwdDot)) - 90
				arrowIcon.Rotation = angleDeg
			end
		end
	end
end)
