--[[
	AlbumService (GDD secao 13 - Album)
	Registra todo personagem e variante ja obtidos (vender ou fundir nao apaga do album).
	Completar cada tipo e cada raridade paga gold e gemas uma vez (Data/Summon.AlbumReward).
	Grupos sem nenhum personagem no elenco nao contam.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Data = ReplicatedStorage:WaitForChild("Data")
local Characters = require(Data.Characters)
local Summon = require(Data.Summon)
local Gyms = require(Data:WaitForChild("Gyms"))
local Passives = require(Data:WaitForChild("Passives"))
local TypeChart = require(Data.TypeChart)

local AlbumService = {}

local function groups()
	local byType, byRarity = {}, {}
	for id, def in pairs(Characters.List) do
		if def.Prototype then
			continue -- prototipos de teste ficam fora do album
		end
		byType[def.Type] = byType[def.Type] or {}
		table.insert(byType[def.Type], id)
		byRarity[def.Rarity] = byRarity[def.Rarity] or {}
		table.insert(byRarity[def.Rarity], id)
	end
	return byType, byRarity
end
AlbumService.Groups = groups

-- Marca como obtido e paga premios novos. Retorna mensagens.
function AlbumService.Record(data, characterId: string, variant: string?)
	local album = data.Album
	local entry = album.Owned[characterId]
	if not entry then
		entry = { Variants = {} }
		album.Owned[characterId] = entry
	end
	if variant then
		entry.Variants[variant] = true
	end
	return AlbumService.CheckRewards(data)
end

function AlbumService.CheckRewards(data)
	local lines = {}
	local album = data.Album
	local byType, byRarity = groups()
	local function check(key, list, label)
		if album.Claimed[key] or #list == 0 then
			return
		end
		for _, id in ipairs(list) do
			if not album.Owned[id] then
				return
			end
		end
		album.Claimed[key] = true
		data.Gold += Summon.AlbumReward.Gold
		data.Gems += Summon.AlbumReward.Gems
		table.insert(lines, "\u{c1}lbum: " .. label .. " completo! +" .. Summon.AlbumReward.Gold .. " gold e +" .. Summon.AlbumReward.Gems .. " gemas.")
	end
	for typeId, list in pairs(byType) do
		check("Classe:" .. typeId, list, "classe " .. ((TypeChart.DisplayName and TypeChart.DisplayName[typeId]) or typeId))
	end
	for rarity, list in pairs(byRarity) do
		check("Raridade:" .. rarity, list, "raridade " .. (Summon.RarityName[rarity] or rarity))
	end
	return lines
end

-- Perfis antigos: registra no album o que ja esta na colecao
function AlbumService.Backfill(data)
	for _, m in pairs(data.Collection) do
		local entry = data.Album.Owned[m.CharacterId]
		if not entry then
			entry = { Variants = {} }
			data.Album.Owned[m.CharacterId] = entry
		end
		if m.Variant then
			entry.Variants[m.Variant] = true
		end
	end
	return AlbumService.CheckRewards(data)
end

local function grantAlbumPrize(data, prize, totals)
	if not prize then
		return
	end
	if prize.Gold and prize.Gold > 0 then
		data.Gold = (data.Gold or 0) + prize.Gold
		totals.Gold += prize.Gold
	end
	if prize.Gems and prize.Gems > 0 then
		data.Gems = (data.Gems or 0) + prize.Gems
		totals.Gems += prize.Gems
	end
	if prize.PassiveTokens and prize.PassiveTokens > 0 then
		local cap = if data.DevInfinite == true then 99999 else (Passives.MaxTokens or 9999)
		local have = math.max(0, math.floor(tonumber(data.PassiveTokens) or 0))
		local given = math.min(math.floor(prize.PassiveTokens), math.max(0, cap - have))
		if given > 0 then
			data.PassiveTokens = have + given
			totals.PassiveTokens += given
		end
	end
	if prize.ShinyTokens and prize.ShinyTokens > 0 then
		local cap = if data.DevInfinite == true then 99999 else (Summon.ShinyTokenMax or 999)
		local have = math.max(0, math.floor(tonumber(data.ShinyTokens) or 0))
		local given = math.min(math.floor(prize.ShinyTokens), math.max(0, cap - have))
		if given > 0 then
			data.ShinyTokens = have + given
			totals.ShinyTokens += given
		end
	end
end

local function formatTotals(totals): string
	local parts = {}
	if totals.Gold > 0 then
		table.insert(parts, "+" .. totals.Gold .. " gold")
	end
	if totals.Gems > 0 then
		table.insert(parts, "+" .. totals.Gems .. " gemas")
	end
	if totals.PassiveTokens > 0 then
		table.insert(parts, "+" .. totals.PassiveTokens .. " Token" .. (if totals.PassiveTokens > 1 then "s" else "") .. " de Passiva")
	end
	if totals.ShinyTokens > 0 then
		table.insert(parts, "+" .. totals.ShinyTokens .. " Token" .. (if totals.ShinyTokens > 1 then "s" else "") .. " Shiny")
	end
	return table.concat(parts, " \u{b7} ")
end

-- Conta recompensas pendentes de resgate no Album (personagens desbloqueados + insignias conquistadas)
function AlbumService.CountPending(data): (number, number, number)
	if typeof(data) ~= "table" then
		return 0, 0, 0
	end
	local album = data.Album or { Owned = {}, Claimed = {} }
	local owned = album.Owned or {}
	local claimed = album.Claimed or {}
	local gymsCleared = data.GymsCleared or {}
	local pChars, pBadges = 0, 0
	for id, def in pairs(Characters.List) do
		if not def.Prototype and owned[id] ~= nil and not claimed["Char:" .. id] then
			pChars += 1
		end
	end
	for _, gymId in ipairs(Gyms.Order) do
		if gymsCleared[gymId] == true and not claimed["Badge:" .. gymId] then
			pBadges += 1
		end
	end
	return pChars, pBadges, pChars + pBadges
end

-- Resgata recompensa de personagem desbloqueado ("Char", charId), insignia ("Badge", gymId),
-- ou em lote ("AllChars" | "AllBadges" | "All"). Retorna (ok, msg, totals).
function AlbumService.Claim(data, kind: string, targetId: string?): (boolean, string, any?)
	if typeof(data) ~= "table" then
		return false, "Dados ainda carregando."
	end
	data.Album = data.Album or { Owned = {}, Claimed = {} }
	data.Album.Owned = data.Album.Owned or {}
	data.Album.Claimed = data.Album.Claimed or {}
	local owned = data.Album.Owned
	local claimed = data.Album.Claimed
	local gymsCleared = data.GymsCleared or {}

	local totals = { Gold = 0, Gems = 0, PassiveTokens = 0, ShinyTokens = 0, Count = 0 }

	if kind == "Char" then
		if typeof(targetId) ~= "string" then
			return false, "Personagem inv\u{e1}lido."
		end
		local def = Characters.Get(targetId)
		if not def or def.Prototype then
			return false, "Personagem inv\u{e1}lido."
		end
		if owned[targetId] == nil then
			return false, "Desbloqueie " .. def.Name .. " antes de resgatar."
		end
		local key = "Char:" .. targetId
		if claimed[key] then
			return false, "Recompensa de " .. def.Name .. " j\u{e1} resgatada."
		end
		claimed[key] = true
		grantAlbumPrize(data, Summon.AlbumCharacterReward(def.Rarity), totals)
		totals.Count = 1
		return true, string.format("\u{c1}lbum (%s): %s!", def.Name, formatTotals(totals)), totals
	elseif kind == "Badge" then
		if typeof(targetId) ~= "string" then
			return false, "Ins\u{ed}gnia inv\u{e1}lida."
		end
		local gym = Gyms.Get(targetId)
		if not gym then
			return false, "Ins\u{ed}gnia inv\u{e1}lida."
		end
		if gymsCleared[gym.Id] ~= true then
			return false, "Conquiste a " .. gym.BadgeName .. " no Gin\u{e1}sio antes de resgatar."
		end
		local key = "Badge:" .. gym.Id
		if claimed[key] then
			return false, "Recompensa da " .. gym.BadgeName .. " j\u{e1} resgatada."
		end
		claimed[key] = true
		grantAlbumPrize(data, Summon.AlbumBadgeReward(gym.Tier), totals)
		totals.Count = 1
		return true, string.format("%s: %s!", gym.BadgeName, formatTotals(totals)), totals
	elseif kind == "AllChars" or kind == "AllBadges" or kind == "All" then
		if kind == "AllChars" or kind == "All" then
			for id, def in pairs(Characters.List) do
				local key = "Char:" .. id
				if not def.Prototype and owned[id] ~= nil and not claimed[key] then
					claimed[key] = true
					grantAlbumPrize(data, Summon.AlbumCharacterReward(def.Rarity), totals)
					totals.Count += 1
				end
			end
		end
		if kind == "AllBadges" or kind == "All" then
			for _, gymId in ipairs(Gyms.Order) do
				local gym = Gyms.List[gymId]
				local key = "Badge:" .. gymId
				if gym and gymsCleared[gymId] == true and not claimed[key] then
					claimed[key] = true
					grantAlbumPrize(data, Summon.AlbumBadgeReward(gym.Tier), totals)
					totals.Count += 1
				end
			end
		end
		if totals.Count == 0 then
			return false, "Nenhuma recompensa pendente para resgatar."
		end
		return true, string.format("Resgatadas %d recompensa%s: %s!", totals.Count, if totals.Count > 1 then "s" else "", formatTotals(totals)), totals
	end
	return false, "Pedido de resgate inv\u{e1}lido."
end

return AlbumService
