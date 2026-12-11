--[[
	Summon (GDD secao 13 - Invocacao). So dados e o sorteio puro; quem sorteia de verdade e o servidor
	(ServerScriptService/Economy/SummonService).

	|           | Portal Comum                            |
	| Custo     | 300 gold (10 por 2.700)                 |
	| Chances   | Comum 74,5%, Raro 21,5%, Epico 3,5%, Lendario 0,5% |
	| Garantia  | Lendario na 1.000a seguida sem Lendario |
	Variante Brilhante: 1% em toda invocacao.
	Repetidos: 3 iguais viram +1 estrela (ate 5, +5% de atributos cada);
	sobras vendidas por gold (Comum 50, Raro 150, Epico 500, Lendario 3.000).
	Album: completar cada tipo e cada raridade paga gold e gemas uma vez.

	Valores que o GDD nao define (registrados em PROGRESSO.md): nivel do invocado = 5 (igual ao inicial);
	premio do Album = 1.000 gold + 10 gemas por tipo ou raridade completa.
]]

local Summon = {}

Summon.RarityOrder = { "Comum", "Raro", "Epico", "Lendario", "Secreto" }
Summon.RarityName = { Comum = "Comum", Raro = "Raro", Epico = "\u{c9}pico", Lendario = "Lend\u{e1}rio", Secreto = "Secreto" }
-- Cor do raio na animacao: cinza, azul, roxo, dourado, preto (Secreto)
Summon.RarityColor = {
	Comum = Color3.fromRGB(190, 195, 205),
	Raro = Color3.fromRGB(70, 150, 255),
	Epico = Color3.fromRGB(170, 80, 255),
	Lendario = Color3.fromRGB(255, 200, 50),
	Secreto = Color3.fromRGB(16, 16, 22),
}

-- Regra da raridade Secreto: 1 em 15.000 (~0,00667%) no Portal Comum e 2x (1 em 7.500 = ~0,01333%) no Portal Premium a partir do Nivel da Conta 15
Summon.SecretChance = 1 / 15000
Summon.PremiumSecretMultiplier = 2
Summon.SecretMinAccountLevel = 15

Summon.Portals = {
	Comum = {
		Name = "Portal Comum",
		Currency = "Gold",
		Cost = 300,
		Cost10 = 2700,
		Rates = { Comum = 0.745, Raro = 0.215, Epico = 0.035, Lendario = 0.005 },
		PityAt = 1000, -- Lendario garantido na 1.000a seguida sem Lendario (chance base 0,5%)
		PityKey = "Comum", -- campo em SummonPity no perfil
		SecretChanceMultiplier = 1,
	},
	-- Item aleatorio pago: bloqueado por PolicyService (ArePaidRandomItemsRestricted) onde for restrito
	Premium = {
		Name = "Portal Premium",
		Currency = "Gems",
		Cost = 25,
		Cost10 = 225,
		Rates = { Comum = 0, Raro = 0.78, Epico = 0.20, Lendario = 0.02 },
		PityAt = 75, -- Lendario garantido na 75a seguida sem Lendario (4x mais chance que o Comum)
		PityKey = "Premium",
		SecretChanceMultiplier = 2, -- 2x chance de Secreto no Portal Premium!
		PaidRandom = true,
		-- Banner da semana: 1 Lendario em destaque fica com metade da chance de Lendario.
		-- Rodizio na ordem da lista (troca segunda 00:00 UTC). Lista vazia = todos os Lendarios do elenco em ordem alfabetica.
		Banner = { Share = 0.5, Rotation = {} },
	},
}

Summon.CurrencyName = { Gold = "gold", Gems = "gemas" }

-- Paineis selecionaveis na estrela de invocacao (Anime filter + arte de painel)
Summon.BannerOrder = { "Todos", "Recrutas", "OnePiece", "Naruto", "Bleach", "JujutsuKaisen", "DragonBall" }
Summon.Banners = {
	Todos = {
		Id = "Todos",
		Anime = nil, -- personagens invocaveis dos animes ja desbloqueados pelo jogador
		Name = "Todos os Desbloqueados",
		Short = "TODOS",
		Subtitle = "Animes Desbloqueados",
		ImageId = 80124787437807,
		Accent = Color3.fromRGB(168, 85, 247),
		Icon = "star",
	},
	Recrutas = {
		Id = "Recrutas",
		Anime = "Generico",
		Name = "Recrutas da Academia",
		Short = "RECRUTAS",
		Subtitle = "Kaen \u{b7} Tora \u{b7} Raiko \u{b7} Goro \u{b7} Hera \u{b7} Lina \u{b7} Sora \u{b7} Bram",
		ImageId = 101527404037740,
		Accent = Color3.fromRGB(52, 218, 168),
		Icon = "team",
		CommonOnly = true,
		PortalOnly = "Comum",
		CostOverride = { Cost = 100, Cost10 = 900 },
		NoSecret = true,
		NoPity = true,
		NoTickets = true,
	},
	OnePiece = {
		Id = "OnePiece",
		Anime = "OnePiece",
		Name = "Mares Livres",
		Short = "MARES",
		Subtitle = "Nari · Yusop · Zoren · Sanzu · Luffen · Barba Alva",
		ImageId = 88088550646321,
		Accent = Color3.fromRGB(56, 178, 255),
		Icon = "insignia_onepiece",
	},
	Naruto = {
		Id = "Naruto",
		Anime = "Naruto",
		Name = "Vila da Folha",
		Short = "FOLHA",
		Subtitle = "Sakira · Shikaro · Kashi · Sazuro · Narito · Hiruzo",
		ImageId = 90282977605958,
		Accent = Color3.fromRGB(255, 138, 40),
		Icon = "insignia_naruto",
	},
	Bleach = {
		Id = "Bleach",
		Anime = "Bleach",
		Name = "Reino das Almas",
		Short = "ALMAS",
		Subtitle = "Brado · Uryen · Yukia · Renzo · Ichiro · Byakuren",
		ImageId = 77274797232236,
		Accent = Color3.fromRGB(48, 212, 232),
		Icon = "insignia_bleach",
	},
	JujutsuKaisen = {
		Id = "JujutsuKaisen",
		Anime = "JujutsuKaisen",
		Name = "Ordem Maldita",
		Short = "MALDITOS",
		Subtitle = "Nobari · Itaro · Fushiro · Todor · Kentar · Setero",
		ImageId = 140680943806077,
		Accent = Color3.fromRGB(178, 72, 255),
		Icon = "insignia_jujutsu",
	},
	DragonBall = {
		Id = "DragonBall",
		Anime = "DragonBall",
		Name = "Esfera Suprema",
		Short = "SUPREMA",
		Subtitle = "Pikor · Kurin · Vegor · Gohran · Frizor · San",
		ImageId = 127052899928956,
		Accent = Color3.fromRGB(255, 204, 44),
		Icon = "insignia_dragonball",
	},
}

function Summon.GetBanner(bannerId: string?)
	if typeof(bannerId) == "string" and Summon.Banners[bannerId] then
		return Summon.Banners[bannerId]
	end
	return Summon.Banners.Todos
end

function Summon.BannerAllowedOnPortal(bannerId: string?, portalId: string?): boolean
	local cfg = Summon.GetBanner(bannerId)
	if cfg and cfg.PortalOnly and portalId and cfg.PortalOnly ~= portalId then
		return false
	end
	return true
end

function Summon.CostsFor(portalId: string, bannerId: string?): (number, number)
	local portal = assert(Summon.Portals[portalId], "Portal desconhecido")
	local cfg = Summon.GetBanner(bannerId)
	if cfg and cfg.CostOverride then
		return cfg.CostOverride.Cost or portal.Cost, cfg.CostOverride.Cost10 or portal.Cost10
	end
	return portal.Cost, portal.Cost10
end

-- Semana para o banner: muda toda segunda 00:00 UTC (o dia 0 do Unix foi uma quinta)
function Summon.Week(t: number): number
	return (t - 4 * 86400) // 604800
end

-- Lendario em destaque do portal na semana (nil se o portal nao tem banner ou o elenco nao tem Lendario)
function Summon.BannerOf(portalId: string, t: number, legendaries: { string }): string?
	local portal = Summon.Portals[portalId]
	if not portal or not portal.Banner then
		return nil
	end
	local list = if #portal.Banner.Rotation > 0 then portal.Banner.Rotation else legendaries
	if #list == 0 then
		return nil
	end
	return list[Summon.Week(t) % #list + 1]
end

-- Chance de Secreto ajustada por portal (2x no Portal Premium)
function Summon.SecretChanceFor(portalId: string?): number
	local portal = portalId and Summon.Portals[portalId]
	local mult = (portal and portal.SecretChanceMultiplier) or 1
	return Summon.SecretChance * mult
end

-- Chances do portal para o jogador. Sorte em Dobro (Portal Comum): Epico e Lendario em dobro, o extra sai do Comum.
-- Secreto: 1 em 15.000 no Portal Comum e 2x (1 em 7.500) no Portal Premium quando o jogador esta no Nivel da Conta >= 15 (bloqueado em banners CommonOnly/NoSecret).
function Summon.RatesFor(portalId: string, benefits, accountLevel: number?, bannerId: string?): { [string]: number }
	local portal = Summon.Portals[portalId]
	local cfg = if bannerId then Summon.GetBanner(bannerId) else nil
	if cfg and cfg.CommonOnly then
		return { Comum = 1, Raro = 0, Epico = 0, Lendario = 0, Secreto = 0 }
	end
	local rates = table.clone(portal.Rates)
	if portalId == "Comum" and benefits and benefits.SorteEmDobro then
		local extra = rates.Epico + rates.Lendario
		rates.Epico *= 2
		rates.Lendario *= 2
		rates.Comum -= extra
	end
	if accountLevel ~= nil then
		rates.Secreto = if (not (cfg and cfg.NoSecret)) and accountLevel >= Summon.SecretMinAccountLevel
			then Summon.SecretChanceFor(portalId)
			else 0
	end
	return rates
end

Summon.ShinyChance = 0.01
Summon.SummonLevel = 5
Summon.Stars = { Max = 5, CopiesPerStar = 3, SacrificesPerStar = 2, BonusPerStar = 0.05 }
Summon.StarEvolutionBaseGold = {
	Comum = 250,
	Raro = 600,
	Epico = 1500,
	Lendario = 4000,
	Secreto = 10000,
}
Summon.StarEvolutionMult = { 1, 2, 3.5, 6, 10 } -- multiplicador por estrela alvo (1★..5★)

function Summon.StarEvolutionCost(rarity: string?, currentStars: number?): number
	local nextStar = math.clamp(math.floor(tonumber(currentStars) or 0) + 1, 1, Summon.Stars.Max)
	local base = Summon.StarEvolutionBaseGold[rarity or "Comum"] or Summon.StarEvolutionBaseGold.Comum
	local mult = Summon.StarEvolutionMult[nextStar] or 1
	return math.floor(base * mult + 0.5)
end
Summon.SellPrice = { Comum = 50, Raro = 150, Epico = 600, Lendario = 4000, Secreto = 12000 }
Summon.AlbumReward = { Gold = 1000, Gems = 10 }

-- Recompensas resgataveis no Album por cada novo personagem desbloqueado (por raridade)
Summon.AlbumCharacterRewards = {
	Comum = { Gold = 250, Gems = 2 },
	Raro = { Gold = 500, Gems = 4 },
	Epico = { Gold = 1000, Gems = 8 },
	Lendario = { Gold = 2500, Gems = 15, PassiveTokens = 1 },
	Secreto = { Gold = 10000, Gems = 50, ShinyTokens = 1 },
}

function Summon.AlbumCharacterReward(rarity: string?)
	return Summon.AlbumCharacterRewards[rarity or "Comum"] or Summon.AlbumCharacterRewards.Comum
end

-- Recompensas resgataveis na aba Insignias do Album por cada Insignia conquistada (escala por Tier; suporta novos Ginasios)
Summon.AlbumBadgeTierGems = { [1] = 5, [2] = 8, [3] = 10, [4] = 12, [5] = 15 }

function Summon.AlbumBadgeReward(tier: number?)
	local t = math.max(1, math.floor(tonumber(tier) or 1))
	local gems = Summon.AlbumBadgeTierGems[t] or (5 + t * 2)
	return {
		Gold = t * 1000,
		Gems = gems,
		PassiveTokens = 1,
	}
end

-- Auto-Sell configuravel no HUD de invocacao (somente Comum/Raro/Epico; SEMPRE protege Brilhantes)
Summon.AutoSellRarities = { "Comum", "Raro", "Epico" }
Summon.AutoSellAllowed = { Comum = true, Raro = true, Epico = true }

function Summon.DefaultAutoSell()
	return { Comum = false, Raro = false, Epico = false, KeepNew = true }
end

function Summon.SanitizeAutoSell(tbl)
	local out = Summon.DefaultAutoSell()
	if typeof(tbl) ~= "table" then
		return out
	end
	for _, rar in ipairs(Summon.AutoSellRarities) do
		out[rar] = tbl[rar] == true
	end
	if tbl.KeepNew ~= nil then
		out.KeepNew = tbl.KeepNew == true
	end
	return out
end

function Summon.ShouldAutoSell(config, rarity: string?, isShiny: boolean?, isNew: boolean?): boolean
	if typeof(config) ~= "table" or typeof(rarity) ~= "string" then
		return false
	end
	if isShiny == true then
		return false -- Brilhantes NUNCA sao vendidos automaticamente
	end
	if isNew == true and config.KeepNew ~= false then
		return false -- Protecao de ineditos (ligada por padrao)
	end
	return Summon.AutoSellAllowed[rarity] == true and config[rarity] == true
end

-- Maquina de Transferencia Shiny (Portao Oeste) & Token Shiny
Summon.ShinyTokenMax = 999
Summon.ShinyTokenGemCost = 50
Summon.ShinyTokenOffers = {
	Shiny1 = { Id = "Shiny1", Name = "1 Token Shiny", Tokens = 1, Gems = 50, Order = 1 },
	Shiny5 = { Id = "Shiny5", Name = "5 Tokens Shiny", Tokens = 5, Gems = 225, Order = 2, Badge = "10% OFF" },
}
Summon.ShinyTransferGold = {
	Comum = 2000,
	Raro = 5000,
	Epico = 12000,
	Lendario = 25000,
	Secreto = 50000,
}
Summon.ShinyTokenDrops = {
	RaidByStars = { [5] = 0.10, [6] = 0.20 },
	InfiniteBossMinFloor = 15,
	InfiniteBossChance = 0.10,
	InfiniteGuaranteedEvery = 30,
}

function Summon.ShinyTransferCost(rarity: string?): number
	return Summon.ShinyTransferGold[rarity or "Comum"] or Summon.ShinyTransferGold.Comum
end

function Summon.SortedShinyTokenOffers()
	local out = {}
	for _, offer in pairs(Summon.ShinyTokenOffers) do
		table.insert(out, offer)
	end
	table.sort(out, function(a, b)
		return (a.Order or 99) < (b.Order or 99)
	end)
	return out
end

-- Sorteio puro. pity = invocacoes seguidas sem Lendario antes desta.
-- Retorna raridade, se foi pela garantia, novo valor de pity e se saiu Brilhante.
function Summon.Roll(portalId: string, rng: Random, pity: number, rates: { [string]: number }?, accountLevel: number?, bannerId: string?)
	local portal = assert(Summon.Portals[portalId], "Portal desconhecido")
	local cfg = if bannerId then Summon.GetBanner(bannerId) else nil
	if cfg and cfg.CommonOnly then
		local shiny = rng:NextNumber() < Summon.ShinyChance
		return "Comum", false, pity, shiny
	end
	rates = rates or portal.Rates
	local rarity
	local forced = false
	local secretChance = if cfg and cfg.NoSecret
		then 0
		elseif rates.Secreto ~= nil then rates.Secreto
		elseif accountLevel ~= nil and accountLevel >= Summon.SecretMinAccountLevel then Summon.SecretChanceFor(portalId)
		else 0
	if secretChance > 0 and rng:NextNumber() < secretChance then
		rarity = "Secreto"
	elseif not (cfg and cfg.NoPity) and pity + 1 >= portal.PityAt then
		rarity = "Lendario"
		forced = true
	else
		local r = rng:NextNumber()
		local acc = 0
		for _, id in ipairs(Summon.RarityOrder) do
			if id == "Secreto" then
				continue
			end
			acc += rates[id] or 0
			if r < acc then
				rarity = id
				break
			end
		end
		rarity = rarity or "Lendario" -- arredondamento no fim da soma
	end
	local newPity = if cfg and cfg.NoPity
		then pity
		elseif rarity == "Lendario" then 0
		elseif rarity == "Secreto" then math.min(pity, math.max(0, portal.PityAt - 1))
		else pity + 1
	local shiny = rng:NextNumber() < Summon.ShinyChance
	return rarity, forced, newPity, shiny
end

function Summon.StarMultiplier(stars: number?): number
	return 1 + Summon.Stars.BonusPerStar * (stars or 0)
end

return Summon
