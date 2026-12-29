--[[
	GlobalAnnounceService (Pre-Lancamento — Anuncio Global Cross-Server via MessagingService)
	- Publica e recebe entre servidores via topico "GlobalRarePull_v1":
	  * Pull de personagem Secreto (ex.: Sukuno 1/15.000)
	  * Pull de personagem Lendario Brilhante (Shiny)
	  * Marcos da Torre Infinita (Andares 25, 50, 75 e 100)
	- No servidor de origem dispara imediatamente para os clientes locais (CrossServer = false)
	  e publica no MessagingService para todos os demais servidores (CrossServer = true).
	- No Roblox Studio (ou se MessagingService estiver indisponivel) funciona localmente sem erro.
]]

local MessagingService = game:GetService("MessagingService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Data = ReplicatedStorage:WaitForChild("Data")
local Characters = require(Data:WaitForChild("Characters"))
local Summon = require(Data:WaitForChild("Summon"))
local Remotes = ReplicatedStorage:WaitForChild("Remotes")

local GlobalAnnounceService = {}

local TOPIC = "GlobalRarePull_v1"
local TOWER_MILESTONES: { [number]: boolean } = {
	[25] = true,
	[50] = true,
	[75] = true,
	[100] = true,
}

local SOURCE_INFO = {
	Summon = { Verb = "invocou", Place = "na Invoca\u{e7}\u{e3}o" },
	Refuge = { Verb = "capturou", Place = "no Ref\u{fa}gio" },
	Capture = { Verb = "capturou", Place = "em batalha" },
	Raid = { Verb = "capturou", Place = "na Raid Global" },
	Tower = { Verb = "recrutou", Place = "na Torre Infinita" },
	Reward = { Verb = "conseguiu", Place = "" },
}

local globalRemote: RemoteEvent? = nil
local subscribed = false

local function ensureRemote(): RemoteEvent
	if globalRemote and globalRemote.Parent then
		return globalRemote
	end
	local existing = Remotes:FindFirstChild("GlobalAnnouncement")
	if existing and existing:IsA("RemoteEvent") then
		globalRemote = existing
		return existing
	end
	local ev = Instance.new("RemoteEvent")
	ev.Name = "GlobalAnnouncement"
	ev.Parent = Remotes
	globalRemote = ev
	return ev
end

function GlobalAnnounceService.IsTowerMilestone(floor: number): boolean
	return TOWER_MILESTONES[math.floor(tonumber(floor) or 0)] == true
end

function GlobalAnnounceService.ShouldPublishRareDrop(characterId: string, variant: string?): boolean
	local def = Characters.Get(characterId)
	if not def or def.Prototype then
		return false
	end
	if def.Rarity == "Secreto" then
		return true
	end
	if def.Rarity == "Lendario" and variant == "Brilhante" then
		return true
	end
	return false
end

local function broadcastLocal(payload)
	local remote = ensureRemote()
	remote:FireAllClients(payload)
end

local function publishCrossServer(payload)
	if RunService:IsStudio() then
		return
	end
	task.spawn(function()
		local ok, err = pcall(function()
			MessagingService:PublishAsync(TOPIC, payload)
		end)
		if not ok then
			warn("[GlobalAnnounce] Falha ao publicar no MessagingService: " .. tostring(err))
		end
	end)
end

-- Publica drop rarissimo (Secreto ou Lendario Brilhante) local + cross-server
function GlobalAnnounceService.PublishRareDrop(player: Player, characterId: string, variant: string?, sourceKey: string?): boolean
	if not GlobalAnnounceService.ShouldPublishRareDrop(characterId, variant) then
		return false
	end
	local def = Characters.Get(characterId)
	if not def then
		return false
	end
	local isShiny = variant == "Brilhante"
	local src = SOURCE_INFO[sourceKey or "Reward"] or SOURCE_INFO.Reward
	local displayName = if player and player.DisplayName and #player.DisplayName > 0
		then player.DisplayName
		elseif player then player.Name
		else "Treinador"
	local rarityLabel = (Summon.RarityName and Summon.RarityName[def.Rarity]) or def.Rarity
	local shinySuffix = if isShiny then " Brilhante" else ""
	local placeSuffix = if #src.Place > 0 then (" " .. src.Place) else ""
	local text = string.format("%s %s %s%s (%s)%s!", displayName, src.Verb, def.Name, shinySuffix, rarityLabel, placeSuffix)

	local payload = {
		Kind = if def.Rarity == "Secreto" then "Secret" else "ShinyLegend",
		Text = text,
		PlayerName = displayName,
		UserName = if player then player.Name else displayName,
		UserId = if player then player.UserId else 0,
		CharacterId = characterId,
		CharacterName = def.Name,
		Rarity = def.Rarity,
		RarityName = rarityLabel,
		Variant = variant,
		Anime = def.Anime or "Generico",
		Type = def.Type,
		SourceKey = sourceKey or "Reward",
		Verb = src.Verb,
		Place = src.Place,
		Global = true,
		CrossServer = false,
		JobId = game.JobId,
		SentAt = os.time(),
	}
	broadcastLocal(payload)
	publishCrossServer(payload)
	return true
end

-- Publica marco da Torre Infinita (Andares 25, 50, 75, 100) local + cross-server
function GlobalAnnounceService.PublishTowerMilestone(player: Player, floor: number, format: string?): boolean
	local fl = math.floor(tonumber(floor) or 0)
	if not GlobalAnnounceService.IsTowerMilestone(fl) then
		return false
	end
	local fmt = if format == "2x2" then "2x2" else "1x1"
	local displayName = if player and player.DisplayName and #player.DisplayName > 0
		then player.DisplayName
		elseif player then player.Name
		else "Treinador"
	local text = string.format("%s alcan\u{e7}ou o Andar %d da Torre Infinita (%s)!", displayName, fl, fmt)
	local payload = {
		Kind = "TowerMilestone",
		Text = text,
		PlayerName = displayName,
		UserName = if player then player.Name else displayName,
		UserId = if player then player.UserId else 0,
		Floor = fl,
		Format = fmt,
		Global = true,
		CrossServer = false,
		JobId = game.JobId,
		SentAt = os.time(),
	}
	broadcastLocal(payload)
	publishCrossServer(payload)
	return true
end

function GlobalAnnounceService.Init()
	ensureRemote()
	if subscribed then
		return
	end
	subscribed = true
	if RunService:IsStudio() then
		return
	end
	task.spawn(function()
		local ok, err = pcall(function()
			MessagingService:SubscribeAsync(TOPIC, function(message)
				local data = message and message.Data
				if typeof(data) ~= "table" or typeof(data.Text) ~= "string" then
					return
				end
				-- Ignora eco no proprio servidor de origem (ja exibido localmente)
				if typeof(data.JobId) == "string" and #data.JobId > 0 and data.JobId == game.JobId then
					return
				end
				local incoming = table.clone(data)
				incoming.CrossServer = true
				incoming.Global = true
				broadcastLocal(incoming)
			end)
		end)
		if not ok then
			warn("[GlobalAnnounce] Falha ao assinar MessagingService: " .. tostring(err))
		end
	end)
end

return GlobalAnnounceService
