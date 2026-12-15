--[[
	RewardPopupService (ServerScriptService/Battle/RewardPopupService)
	Servico centralizado para exibir o HUD rapido global de ganhos/drops pos-batalha
	em todos os modos do jogo (Torre Infinita por andar, Torre Classica, Ginasios,
	Refugio/Selvagem, Raid Global e PvP). Fecha com 1 clique em qualquer lugar.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local HttpService = game:GetService("HttpService")

local Data = ReplicatedStorage:WaitForChild("Data")
local Items = require(Data:WaitForChild("Items"))
local Awakening = require(Data:WaitForChild("Awakening"))

local Remotes = ReplicatedStorage:WaitForChild("Remotes")

local function ensureEvent(name: string): RemoteEvent
	local existing = Remotes:FindFirstChild(name)
	if existing and existing:IsA("RemoteEvent") then
		return existing
	end
	local ev = Instance.new("RemoteEvent")
	ev.Name = name
	ev.Parent = Remotes
	return ev
end

local ShowRewardPopupRE = ensureEvent("ShowRewardPopup")
local RewardPopupAckRE = ensureEvent("RewardPopupAck")

local RewardPopupService = {}

local waiters: { [Player]: { Id: string, Thread: thread, Done: boolean } } = {}

local ITEM_ICONS = {
	DoceComum = "doce_comum",
	DoceRaro = "doce_raro",
	DoceEpico = "doce_epico",
	Pocao = "potion",
	Superpocao = "potion",
	Hiperpocao = "potion",
	Reviver = "heal",
	CuraStatus = "heal",
	Eter = "potion",
	SeloContrato = "seal_basic",
	SeloBasico = "seal_basic",
	SeloSuperior = "seal_superior",
}

local ITEM_TONES = {
	DoceComum = "comum",
	DoceRaro = "raro",
	DoceEpico = "epico",
	SeloSuperior = "raro",
	Reviver = "green",
	Hiperpocao = "teal",
}

function RewardPopupService.IconForItem(itemId: string?): string
	if typeof(itemId) ~= "string" then
		return "bag"
	end
	if ITEM_ICONS[itemId] then
		return ITEM_ICONS[itemId]
	end
	local it = Items.Get(itemId)
	if it then
		if it.Kind == "HealHP" then
			return "heal"
		elseif it.Kind == "Revive" then
			return "heart"
		elseif it.Kind == "Capture" then
			return "seal"
		elseif it.Kind == "XpCandy" then
			return "doce_comum"
		end
	end
	return "bag"
end

function RewardPopupService.ToneForItem(itemId: string?): string
	if typeof(itemId) == "string" and ITEM_TONES[itemId] then
		return ITEM_TONES[itemId]
	end
	return "panelAlt"
end

function RewardPopupService.IconForMaterial(matId: string?): string
	if typeof(matId) ~= "string" then
		return "sparkle"
	end
	local mat = Awakening.GetMaterial(matId)
	if mat and typeof(mat.Icon) == "string" and mat.Icon ~= "" then
		return mat.Icon
	end
	if matId == "NucleoDespertar" then
		return "gem"
	end
	return "sparkle"
end

function RewardPopupService.ToneForMaterial(matId: string?): string
	if typeof(matId) ~= "string" then
		return "teal"
	end
	local mat = Awakening.GetMaterial(matId)
	if mat then
		if mat.Rarity == "Lendario" then
			return "lendario"
		elseif mat.Rarity == "Epico" then
			return "epico"
		elseif mat.Rarity == "Raro" then
			return "raro"
		end
	end
	return "teal"
end

function RewardPopupService.Show(player: Player, payload)
	if not player or not player.Parent or typeof(payload) ~= "table" then
		return
	end
	if typeof(payload.Items) ~= "table" or #payload.Items == 0 then
		return
	end
	ShowRewardPopupRE:FireClient(player, payload)
end

-- Notificacao rapida, sucinta e discreta (nao bloqueia cliques nem pausa o avanco — usada nos andares da Torre Infinita)
function RewardPopupService.ShowToast(player: Player, payload)
	if not player or not player.Parent or typeof(payload) ~= "table" then
		return
	end
	if typeof(payload.Items) ~= "table" or #payload.Items == 0 then
		return
	end
	local copy = table.clone(payload)
	copy.Mode = "Toast"
	copy.WaitClick = false
	ShowRewardPopupRE:FireClient(player, copy)
end

function RewardPopupService.ShowAndWait(player: Player, payload, timeoutSec: number?): string
	if not player or not player.Parent or typeof(payload) ~= "table" then
		return "Continue"
	end
	if typeof(payload.Items) ~= "table" or #payload.Items == 0 then
		return "Continue"
	end
	local id = HttpService:GenerateGUID(false)
	local copy = table.clone(payload)
	copy.Id = id
	copy.WaitClick = true
	if not copy.Hint then
		copy.Hint = "Clique em qualquer lugar para avan\u{e7}ar"
	end

	local entry = { Id = id, Thread = coroutine.running(), Done = false, Result = "Continue" }
	waiters[player] = entry
	ShowRewardPopupRE:FireClient(player, copy)

	local maxWait = math.max(1, tonumber(timeoutSec) or 15)
	task.delay(maxWait, function()
		if waiters[player] == entry and not entry.Done then
			entry.Done = true
			entry.Result = "Continue"
			waiters[player] = nil
			task.spawn(entry.Thread)
		end
	end)
	coroutine.yield()
	return entry.Result or "Continue"
end

RewardPopupAckRE.OnServerEvent:Connect(function(player, popupId, action)
	local entry = waiters[player]
	if entry and not entry.Done and (popupId == nil or popupId == entry.Id) then
		entry.Done = true
		entry.Result = if action == "Pause" then "Pause" else "Continue"
		waiters[player] = nil
		task.spawn(entry.Thread)
	end
end)

Players.PlayerRemoving:Connect(function(player)
	local entry = waiters[player]
	if entry and not entry.Done then
		entry.Done = true
		entry.Result = "Disconnect"
		waiters[player] = nil
		task.spawn(entry.Thread)
	end
end)

return RewardPopupService
