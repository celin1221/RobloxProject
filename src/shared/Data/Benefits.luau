--[[
	Benefits (GDD secao 9 - Monetizacao)
	Game Pass so em Robux; gemas liberam o mesmo beneficio dentro do jogo (salvo no perfil).
	Perfil: Benefits[id] = "Pass" (Game Pass, conferido a cada entrada) ou "Gems" (comprado com gemas).
	Nenhum beneficio aumenta dano, HP, captura ou o teto diario de gemas.
	IDs do painel do Roblox: Data/ProductIds.
]]

local Benefits = {}

Benefits.List = {
	MochilaAmpliada = { Name = "Mochila Ampliada", Effect = "+20 espa\u{e7}os na mochila", Robux = 49, Gems = 250, Order = 1 },
	DepositoAmpliado = { Name = "Dep\u{f3}sito Ampliado", Effect = "+50 vagas de personagens", Robux = 99, Order = 2 },
	CuraAutomatica = { Name = "Cura Autom\u{e1}tica", Effect = "Time curado ap\u{f3}s cada batalha fora da torre", Robux = 99, Gems = 500, Order = 3 },
	InvocacaoRapida = { Name = "Invoca\u{e7}\u{e3}o R\u{e1}pida", Effect = "Invoca 3x, pula anima\u{e7}\u{e3}o e roleta passivas r\u{e1}pido", Robux = 149, Order = 4 },
	VIP = { Name = "VIP", Effect = "Tag no chat, base dourada, +10% de gold", Robux = 149, Order = 5 },
	GoldEmDobro = { Name = "Gold em Dobro", Effect = "2x gold dos personagens passeando", Robux = 249, Gems = 1600, Order = 6 },
	XpEmDobro = { Name = "XP em Dobro", Effect = "2x XP", Robux = 249, Order = 7 },
	MineradorExtra = { Name = "Minerador Extra", Effect = "+2 vagas de minera\u{e7}\u{e3}o (teto de gemas n\u{e3}o muda)", Robux = 449, Order = 8 },
	SorteEmDobro = { Name = "Sorte em Dobro", Effect = "Dobra \u{c9}pico e Lend\u{e1}rio no Portal Comum", Robux = 549, Order = 9 },
}

Benefits.GemPacks = {
	Gems500 = { Name = "500 Gemas", Gems = 500, Robux = 49, Order = 1 },
	Gems1500 = { Name = "1.500 Gemas", Gems = 1500, Robux = 129, Order = 2 },
	Gems5000 = { Name = "5.000 Gemas", Gems = 5000, Robux = 399, Order = 3 },
}

Benefits.TokenPacks = {
	PassiveTokens5 = { Name = "5 Tokens de Passiva", Tokens = 5, Robux = 49, Order = 1 },
	PassiveTokens15 = { Name = "15 Tokens de Passiva", Tokens = 15, Robux = 129, Order = 2 },
	PassiveTokens40 = { Name = "40 Tokens de Passiva", Tokens = 40, Robux = 299, Order = 3 },
}

-- Oferta unica de boas-vindas (24h a partir do primeiro acesso): alta conversao e 100% nao Pay-to-Win
Benefits.StarterPack = {
	Id = "StarterPack",
	Name = "Pacote de Boas-Vindas",
	Robux = 79,
	DurationSeconds = 86400,
	Reward = {
		Gold = 3000,
		Tickets = { Premium = 1 },
		PassiveTokens = 5,
		Items = { DoceRaro = 3, SeloSuperior = 2 },
	},
}

-- Segundos restantes da oferta de Boas-Vindas (0 se ja comprada ou expirada)
function Benefits.StarterPackRemaining(data, nowTs: number): number
	if typeof(data) ~= "table" then
		return 0
	end
	local sp = data.StarterPack
	if typeof(sp) ~= "table" or sp.Bought == true then
		return 0
	end
	local first = tonumber(sp.FirstSeenAt) or 0
	if first <= 0 then
		return Benefits.StarterPack.DurationSeconds
	end
	return math.max(0, (first + Benefits.StarterPack.DurationSeconds) - nowTs)
end

Benefits.BagBonus = 20
Benefits.CollectionBase = 100 -- vagas de personagens (GDD nao define; registrado em PROGRESSO.md)
Benefits.CollectionBonus = 50
Benefits.QuickSummonCount = 3

-- Modo sandbox de teste para desenvolvedor (ouro/gemas/vagas infinitas apenas para contas autorizadas ou flag DevInfinite)
Benefits.DevUserIds = {
	[5565234433] = true, -- jhoniz1312 (CreatorId)
}
-- Contas autorizadas para Modo Desenvolvedor (codigos DevOnly e ferramentas de teste mesmo fora do Studio)
Benefits.DevModeUserIds = {
	[5565234433] = true, -- jhoniz1312
	[12009032821] = true, -- celin1221
}
Benefits.DevInfiniteCurrency = 999999999
Benefits.DevInfiniteSlots = 99999

function Benefits.IsDeveloperUserId(userId: number?): boolean
	if typeof(userId) ~= "number" then
		return false
	end
	if game.CreatorId > 0 and userId == game.CreatorId then
		return true
	end
	return Benefits.DevUserIds[userId] == true or Benefits.DevModeUserIds[userId] == true
end

function Benefits.Sorted(): { string }
	local ids = {}
	for id in pairs(Benefits.List) do
		table.insert(ids, id)
	end
	table.sort(ids, function(a, b)
		return Benefits.List[a].Order < Benefits.List[b].Order
	end)
	return ids
end

function Benefits.SortedPacks(): { string }
	local ids = {}
	for id in pairs(Benefits.GemPacks) do
		table.insert(ids, id)
	end
	table.sort(ids, function(a, b)
		return Benefits.GemPacks[a].Order < Benefits.GemPacks[b].Order
	end)
	return ids
end

function Benefits.SortedTokenPacks(): { string }
	local ids = {}
	for id in pairs(Benefits.TokenPacks) do
		table.insert(ids, id)
	end
	table.sort(ids, function(a, b)
		return Benefits.TokenPacks[a].Order < Benefits.TokenPacks[b].Order
	end)
	return ids
end

function Benefits.Has(data, id: string): boolean
	return data ~= nil and data.Benefits ~= nil and data.Benefits[id] ~= nil and data.Benefits[id] ~= false
end

function Benefits.BagSlots(data, baseSlots: number): number
	return baseSlots + (if Benefits.Has(data, "MochilaAmpliada") then Benefits.BagBonus else 0)
end

function Benefits.CollectionMax(data): number
	if data ~= nil and data.DevInfinite == true then
		return Benefits.DevInfiniteSlots
	end
	return Benefits.CollectionBase + (if Benefits.Has(data, "DepositoAmpliado") then Benefits.CollectionBonus else 0)
end

function Benefits.CollectionCount(data): number
	local n = 0
	for _ in pairs(data.Collection or {}) do
		n += 1
	end
	return n
end

return Benefits
