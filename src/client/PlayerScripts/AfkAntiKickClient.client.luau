--[[
	AfkAntiKickClient (Pre-Lancamento — Indicador AFK + Reconexao Automatica 18 min)
	- Monitora Players.LocalPlayer.Idled e UserInputService para detectar inatividade.
	- Apos 2 min parado fora de batalha/raid, exibe pilula discreta Midnight-Blue informando
	  que Base e Maquina de Treino seguem a 100% e a contagem regressiva para reconexao.
	- Aos 18 min parado (antes do limite de 20 min do Roblox), se AutoAfkRejoin estiver ativo,
	  pede reconexao segura ao servidor via Remotes.RequestAfkReconnect.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TeleportService = game:GetService("TeleportService")
local UserInputService = game:GetService("UserInputService")

local player = Players.LocalPlayer
local Remotes = ReplicatedStorage:WaitForChild("Remotes")
local UI = require(ReplicatedStorage:WaitForChild("UI"))
local CS = require(ReplicatedStorage:WaitForChild("ClientSettings"))
local T = UI.Theme

local SHOW_PILL_SECONDS = 120 -- 2 minutos parado -> mostra pilula discreta
local RECONNECT_SECONDS = 18 * 60 -- 18 minutos -> reconexao automatica segura

local pg = player:WaitForChild("PlayerGui")
local afkGui = pg:FindFirstChild("AfkStatusGui")
if not afkGui then
	afkGui = Instance.new("ScreenGui")
	afkGui.Name = "AfkStatusGui"
	afkGui.ResetOnSpawn = false
	afkGui.IgnoreGuiInset = false
	afkGui.DisplayOrder = 8
	afkGui.Parent = pg
end
local canvas = UI.screen(afkGui)

local pill, pillFace = UI.panel(canvas, {
	Name = "AfkPill",
	Color = "slot",
	Transparency = 0.08,
	Corner = T.Corner.Pill,
	Shadow = false,
	StrokeColor = T.GoldTrim,
	StrokeMult = 0.72,
	Size = UDim2.fromOffset(348, 34),
	Position = UDim2.new(0, 14, 1, -14),
	AnchorPoint = Vector2.new(0, 1),
	Visible = false,
	ZIndex = 12,
})
pill.Active = false
pillFace.Active = false

UI.icon(pillFace, "clock", {
	Name = "Icon",
	Size = UDim2.fromOffset(20, 20),
	Position = UDim2.new(0, 10, 0.5, 0),
	AnchorPoint = Vector2.new(0, 0.5),
	ZIndex = 13,
})

local pillText = UI.text(pillFace, "", {
	Name = "Text",
	Size = UDim2.new(1, -42, 0.84, 0),
	Position = UDim2.new(0, 34, 0.5, 0),
	AnchorPoint = Vector2.new(0, 0.5),
	Role = "Small",
	Color = "goldSoft",
	AlignX = Enum.TextXAlignment.Left,
	StrokeMult = 0.45,
	ZIndex = 13,
})
pillText.TextWrapped = false

local function layoutPill()
	local sz = canvas.AbsoluteSize
	if sz.X < 40 then
		return
	end
	local compact = (sz.X <= 820 or sz.Y <= 460)
	if compact then
		pill.Size = UDim2.fromOffset(math.min(316, sz.X - 24), 30)
		pill.AnchorPoint = Vector2.new(0.5, 0)
		pill.Position = UDim2.new(0.5, 0, 0, 54)
	else
		pill.Size = UDim2.fromOffset(356, 34)
		pill.AnchorPoint = Vector2.new(0, 1)
		pill.Position = UDim2.new(0, 14, 1, -14)
	end
end
canvas:GetPropertyChangedSignal("AbsoluteSize"):Connect(layoutPill)
task.defer(layoutPill)

local lastActivityAt = os.clock()
local robloxIdledSecs = 0
local reconnectRequestedAt = 0

local function markActive()
	lastActivityAt = os.clock()
	robloxIdledSecs = 0
	if pill.Visible then
		pill.Visible = false
	end
end

UserInputService.InputBegan:Connect(function()
	markActive()
end)

UserInputService.InputChanged:Connect(function(input)
	if input.UserInputType == Enum.UserInputType.MouseMovement
		or input.UserInputType == Enum.UserInputType.Touch
		or input.UserInputType == Enum.UserInputType.Gamepad1
	then
		markActive()
	end
end)

player.Idled:Connect(function(seconds)
	robloxIdledSecs = math.max(robloxIdledSecs, tonumber(seconds) or 0)
end)

local function isBlockedByActivity(): boolean
	if UI.inBattle() then
		return true
	end
	if player:GetAttribute("InRaid") == true or player:GetAttribute("InSummon") == true then
		return true
	end
	return false
end

local function triggerReconnect()
	local now = os.clock()
	if (now - reconnectRequestedAt) < 65 then
		return
	end
	reconnectRequestedAt = now
	local remote = Remotes:FindFirstChild("RequestAfkReconnect")
	if remote and remote:IsA("RemoteEvent") then
		pillText.Text = "AFK ATIVO \u{b7} Salvando e reconectando..."
		remote:FireServer()
	end
end

-- Toast de boas-vindas ao voltar de uma reconexao Anti-AFK automatica
task.spawn(function()
	local ok, tpData = pcall(TeleportService.GetLocalPlayerTeleportData, TeleportService)
	if ok and typeof(tpData) == "table" and tpData.AfkRejoin == true then
		task.wait(3.5)
		UI.open("Toast", "Reconex\u{e3}o Anti-AFK conclu\u{ed}da! Base e Treino continuam a 100%.")
	end
end)

-- Loop leve (1 Hz): atualiza pilula apos 2 min parado e dispara reconexao segura aos 18 min
task.spawn(function()
	while true do
		task.wait(1)
		if isBlockedByActivity() then
			pill.Visible = false
			continue
		end
		local idle = math.max(os.clock() - lastActivityAt, robloxIdledSecs)
		if idle >= SHOW_PILL_SECONDS then
			local autoOn = CS.Current.AutoAfkRejoin ~= false
			if autoOn then
				local remMin = math.max(0, math.ceil((RECONNECT_SECONDS - idle) / 60))
				if remMin > 0 then
					pillText.Text = string.format("AFK ATIVO \u{b7} Base/Treino 100%% \u{b7} Reconex\u{e3}o em %d min", remMin)
				else
					pillText.Text = "AFK ATIVO \u{b7} Salvando e reconectando..."
				end
				pill.Visible = true
				if idle >= RECONNECT_SECONDS then
					triggerReconnect()
				end
			else
				pillText.Text = "AFK ATIVO \u{b7} Base/Treino 100% (Auto-Reconex\u{e3}o OFF)"
				pill.Visible = true
			end
		elseif pill.Visible then
			pill.Visible = false
		end
	end
end)
