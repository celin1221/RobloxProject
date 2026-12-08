--[[
	TutorialGuideClient (StarterPlayerScripts)
	Trilha pontilhada/setas luminosas 3D guiando o jogador ate o objetivo atual do tutorial (StarterTrack):
	  - Sem card/bussola no topo da tela e sem feixe continuo (apenas o pontilhado de setas luminosas)
	  - Ativavel / desativavel clicando no card da missao (PlayerGui attribute "TutorialGuideHidden")
	  - Marcador flutuante no destino com nome e distancia em metros
	  - Oculta automaticamente em batalha, tela de invocacao ou ao concluir o tutorial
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
-- Ancora 3D no destino + Marcador flutuante no alvo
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

--------------------------------------------------------------------
-- Trilha 3D limpa: apenas o pontilhado de setas luminosas (sem feixe solido)
--------------------------------------------------------------------
local playerAtt: Attachment? = nil
local guideBeam: Beam? = nil

local function clearBeam()
	if guideBeam then
		guideBeam:Destroy()
		guideBeam = nil
	end
	if playerAtt then
		playerAtt:Destroy()
		playerAtt = nil
	end
end

local function ensureBeamOnRoot(hrp: BasePart)
	if playerAtt and playerAtt.Parent == hrp and guideBeam and guideBeam.Parent == hrp then
		return
	end
	clearBeam()

	local a0 = Instance.new("Attachment")
	a0.Name = "_TutorialGuideStart"
	a0.Position = Vector3.new(0, -0.45, 0)
	a0.Parent = hrp

	local arrows = Instance.new("Beam")
	arrows.Name = "_TutorialGuideBeam"
	-- Em Roblox Beam, o topo da imagem (ponta da seta em arrow.png) fica em Attachment0 e a base em Attachment1.
	-- Colocar Attachment0 no destino e Attachment1 no player com TextureSpeed negativo faz a seta apontar E fluir do player -> objetivo!
	arrows.Attachment0 = targetAtt
	arrows.Attachment1 = a0
	arrows.FaceCamera = true
	arrows.LightEmission = 1
	arrows.LightInfluence = 0
	arrows.Brightness = 2.2
	arrows.Width0 = 2.25
	arrows.Width1 = 2.0
	arrows.Segments = 16
	arrows.Texture = "rbxassetid://" .. tostring(UI.Icons.arrow)
	arrows.TextureMode = Enum.TextureMode.Wrap
	arrows.TextureLength = 5.4
	arrows.TextureSpeed = -2.5
	arrows.Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0, Color3.fromRGB(255, 190, 38)),
		ColorSequenceKeypoint.new(0.5, Color3.fromRGB(255, 224, 82)),
		ColorSequenceKeypoint.new(1, Color3.fromRGB(255, 250, 215)),
	})
	arrows.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.65),
		NumberSequenceKeypoint.new(0.06, 0.04),
		NumberSequenceKeypoint.new(0.94, 0.04),
		NumberSequenceKeypoint.new(1, 0.65),
	})
	arrows.Enabled = false
	arrows.Parent = hrp

	playerAtt = a0
	guideBeam = arrows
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
		local towerRoot = workspace:FindFirstChild("Tower") or (map and map:FindFirstChild("Tower"))
		local entrance = towerRoot and towerRoot:FindFirstChild("EntrancePoint", true)
		local p = positionOf(entrance or towerRoot)
		return p or Vector3.new(0, 11, 65), defaultLabel
	elseif targetId == "StarEvolutionShrine" then
		local shrine = map and map:FindFirstChild("StarEvolutionShrine")
		local p = positionOf(shrine and (shrine:FindFirstChild("StarMachine") or shrine))
		return p or Vector3.new(-220, 11, -9.8), defaultLabel
	elseif targetId == "PassiveRerollShrine" then
		local shrine = map and map:FindFirstChild("PassiveRerollShrine")
		local p = positionOf(shrine and (shrine:FindFirstChild("PassiveMachine") or shrine:FindFirstChild("RerollMachine") or shrine))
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
	if guideBeam and guideBeam.Parent then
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
	if playerGui:GetAttribute("TutorialGuideHidden") == true then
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
	targetPart.CFrame = CFrame.new(dest + Vector3.new(0, 2.0, 0))
	beacon.StudsOffset = Vector3.new(0, 5.5 + bob, 0)

	local distStuds = (dest - hrp.Position).Magnitude
	local distMeters = math.max(1, math.floor(distStuds / 3.5 + 0.5))

	ensureBeamOnRoot(hrp)
	if guideBeam then
		guideBeam.Enabled = distStuds > 7
	end

	bTitle.Text = label
	bDist.Text = string.format("%dm", distMeters)
	beacon.Enabled = true
end)
