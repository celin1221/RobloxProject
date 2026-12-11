--[[
	TowerRelics (Data/TowerRelics - Dados puros da Torre Infinita Rogue-like)
	Biomas, 33 Reliquias (Time, Equipavel, Classe, Anime, Saque), Loja de Fichas da Run
	e helpers puros de calculo/sorteio. Sem estado mutavel e sem dependencia de Studio/Server.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Data = ReplicatedStorage:WaitForChild("Data")
local Characters = require(Data:WaitForChild("Characters"))

local TowerRelics = {}

TowerRelics.MaxEquippedPerMember = 2
TowerRelics.FreeRerollsPerChoice = 1
TowerRelics.PaidRerollBaseTokens = 3
TowerRelics.PaidRerollStepTokens = 2

TowerRelics.RarityOrder = { "Comum", "Rara", "Epica", "Lendaria" }
TowerRelics.RarityName = {
	Comum = "Comum",
	Rara = "Rara",
	Epica = "Épica",
	Lendaria = "Lendária",
}
TowerRelics.RarityColor = {
	Comum = "comum",
	Rara = "raro",
	Epica = "epico",
	Lendaria = "lendario",
}
TowerRelics.RarityHex = {
	Comum = "#C4CEE0",
	Rara = "#58B8FF",
	Epica = "#D67AFF",
	Lendaria = "#FFD254",
}

TowerRelics.CategoryLabel = {
	Team = "Time",
	Equip = "Equipável",
	Class = "Classe",
	Anime = "Anime",
	Loot = "Saque",
}

-- Biomas por bloco de 10 andares (ciclico; Fragment usa IDs reais de Awakening.Materials!)
TowerRelics.Biomes = {
	{ Id = "Naruto", Name = "Vila da Folha", Anime = "Naruto", BossId = "Sarutobi", BossTitle = "Mestre Hiruzo", Color = "orange", Icon = "insignia_naruto", Fragment = "FragmentoFolha" },
	{ Id = "OnePiece", Name = "Mares Livres", Anime = "OnePiece", BossId = "BarbaBranca", BossTitle = "Barba Alva", Color = "blue", Icon = "insignia_onepiece", Fragment = "FragmentoMares" },
	{ Id = "Bleach", Name = "Reino das Almas", Anime = "Bleach", BossId = "Byakuya", BossTitle = "Capitão Byakuren", Color = "teal", Icon = "insignia_bleach", Fragment = "FragmentoAlmas" },
	{ Id = "JujutsuKaisen", Name = "Ordem Maldita", Anime = "JujutsuKaisen", BossId = "Setero", BossTitle = "Mestre Setero", Color = "purple", Icon = "insignia_jujutsu", Fragment = "NucleoDespertar" },
	{ Id = "DragonBall", Name = "Esfera Suprema", Anime = "DragonBall", BossId = "San", BossTitle = "Mestre San", Color = "lendario", Icon = "insignia_dragonball", Fragment = "NucleoDespertar" },
}

function TowerRelics.BiomeForFloor(floor: number)
	local idx = (((math.max(1, math.floor(floor)) - 1) // 10) % #TowerRelics.Biomes) + 1
	return TowerRelics.Biomes[idx]
end

-- Loja rapida na tela de Escolha (paga com Fichas da Torre ganhas na run; uso IMEDIATO no ato da compra!)
TowerRelics.ShopItems = {
	{ Id = "Pocao50Run", Kind = "HealPct", Fraction = 0.50, Target = "Single", Name = "Po\u{e7}\u{e3}o Vital (50% HP)", Desc = "Restaura 50% do HP M\u{e1}ximo de 1 aliado vivo na hora.", Cost = 6, Icon = "heal" },
	{ Id = "CuraStatusRun", Kind = "CureStatus", Target = "Single", Name = "Cura-Status", Desc = "Remove qualquer status negativo de 1 aliado na hora.", Cost = 3, Icon = "potion" },
	{ Id = "EterRun", Kind = "RestorePP", Amount = 10, Target = "Single", Name = "\u{c9}ter (+10 PP)", Desc = "Restaura +10 PP nos golpes de 1 aliado na hora.", Cost = 5, Icon = "potion" },
	{ Id = "ReviverRun", Kind = "Revive", Fraction = 0.50, Target = "Single", Name = "Reviver (50% HP)", Desc = "Revive 1 aliado desmaiado com 50% do HP na hora.", Cost = 8, Icon = "heart" },
	{ Id = "ElixirTimeRun", Kind = "HealTeamPct", Fraction = 0.30, Target = "Team", Name = "Elixir do Time (+30% HP)", Desc = "Restaura +30% do HP M\u{e1}ximo de TODOS os aliados vivos na hora.", Cost = 10, Icon = "heal" },
	{ Id = "ElixirSupremoRun", Kind = "FullRestore", Target = "Single", Name = "Elixir Supremo (100%)", Desc = "Restaura 100% HP, cura status e enche todo o PP de 1 aliado vivo.", Cost = 12, Icon = "sparkle" },
}

TowerRelics.ShopById = {}
for _, s in ipairs(TowerRelics.ShopItems) do
	TowerRelics.ShopById[s.Id] = s
end

-- Pool das 33 Reliquias
TowerRelics.List = {
	-- TIME (8)
	BandanaTreino = {
		Id = "BandanaTreino", Name = "Bandana de Treino", Category = "Team", Rarity = "Comum", Icon = "sword", MaxStacks = 3,
		Desc = "+6% de Ataque para todo o time na run (acumula até 3x).",
		Effect = { TeamAtk = 0.06 },
	},
	ColeteReforcado = {
		Id = "ColeteReforcado", Name = "Colete Reforçado", Category = "Team", Rarity = "Comum", Icon = "seal", MaxStacks = 3,
		Desc = "+6% de Defesa para todo o time na run (acumula até 3x).",
		Effect = { TeamDef = 0.06 },
	},
	SandaliasLeves = {
		Id = "SandaliasLeves", Name = "Sandálias Leves", Category = "Team", Rarity = "Comum", Icon = "run", MaxStacks = 3,
		Desc = "+6% de Velocidade para todo o time na run (acumula até 3x).",
		Effect = { TeamSpd = 0.06 },
	},
	Cantil = {
		Id = "Cantil", Name = "Cantil", Category = "Team", Rarity = "Comum", Icon = "heart", MaxStacks = 3,
		Desc = "+8% de HP Máximo para todo o time na run (acumula até 3x).",
		Effect = { TeamHp = 0.08 },
	},
	PergaminhoTatico = {
		Id = "PergaminhoTatico", Name = "Pergaminho Tático", Category = "Team", Rarity = "Rara", Icon = "scroll", MaxStacks = 2,
		Desc = "+5% de chance de acerto crítico para todo o time.",
		Effect = { TeamCrit = 0.05 },
	},
	AmuletoVital = {
		Id = "AmuletoVital", Name = "Amuleto Vital", Category = "Team", Rarity = "Rara", Icon = "heal", MaxStacks = 2,
		Desc = "+5% de cura extra do time ao vencer cada andar.",
		Effect = { FloorHealBonus = 0.05 },
	},
	BandeiraBando = {
		Id = "BandeiraBando", Name = "Bandeira do Bando", Category = "Team", Rarity = "Epica", Icon = "flag", MaxStacks = 2,
		Desc = "+12% de Ataque e +12% de Defesa para todo o time.",
		Effect = { TeamAtk = 0.12, TeamDef = 0.12 },
	},
	CoracaoRei = {
		Id = "CoracaoRei", Name = "Coração do Rei", Category = "Team", Rarity = "Lendaria", Icon = "star", MaxStacks = 1,
		Desc = "O primeiro ataque de cada andar causa acerto crítico garantido.",
		Effect = { FirstHitCritPerFloor = true },
	},

	-- EQUIPAVEIS (11) - max 2 por personagem
	LaminaAfiada = {
		Id = "LaminaAfiada", Name = "Lâmina Afiada", Category = "Equip", Rarity = "Comum", Icon = "sword", MaxStacks = 6, ShortBuff = "+15% CRIT",
		Desc = "Portador ganha +15% de chance de acerto crítico.",
		Effect = { HolderCrit = 0.15 },
	},
	GarraRapida = {
		Id = "GarraRapida", Name = "Garra Rápida", Category = "Equip", Rarity = "Comum", Icon = "run", MaxStacks = 6, ShortBuff = "20% PRIO",
		Desc = "Portador tem 20% de chance de agir primeiro no turno.",
		Effect = { HolderQuickClaw = 0.20 },
	},
	OculosMira = {
		Id = "OculosMira", Name = "Óculos de Mira", Category = "Equip", Rarity = "Comum", Icon = "star", MaxStacks = 6, ShortBuff = "+10% PRE",
		Desc = "Portador ganha +10% de precisão em todos os golpes.",
		Effect = { HolderAccuracy = 10 },
	},
	ConchaSino = {
		Id = "ConchaSino", Name = "Concha do Sino", Category = "Equip", Rarity = "Comum", Icon = "heal", MaxStacks = 6, ShortBuff = "ROUBO 1/8",
		Desc = "Portador cura 1/8 do dano causado nos ataques.",
		Effect = { HolderDrain = 0.125 },
	},
	Restos = {
		Id = "Restos", Name = "Restos", Category = "Equip", Rarity = "Rara", Icon = "heart", MaxStacks = 6, ShortBuff = "+6% HP/T",
		Desc = "Portador recupera 6% do HP máximo ao final de cada turno.",
		Effect = { HolderEndTurnHeal = 0.06 },
	},
	FaixaFoco = {
		Id = "FaixaFoco", Name = "Faixa do Foco", Category = "Equip", Rarity = "Rara", Icon = "seal", MaxStacks = 6, ShortBuff = "1 HP",
		Desc = "Sobrevive com 1 HP a um golpe fatal (1x por andar).",
		Effect = { HolderFocusSash = true },
	},
	ColeteEspinhoso = {
		Id = "ColeteEspinhoso", Name = "Colete Espinhoso", Category = "Equip", Rarity = "Rara", Icon = "ore_def", MaxStacks = 6, ShortBuff = "ESPINHOS",
		Desc = "Devolve 1/8 do dano direto recebido ao atacante.",
		Effect = { HolderThorns = 0.125 },
	},
	TalismaPurificador = {
		Id = "TalismaPurificador", Name = "Talismã Purificador", Category = "Equip", Rarity = "Rara", Icon = "potion", MaxStacks = 6, ShortBuff = "IMUNE",
		Desc = "Portador fica imune a todos os status negativos.",
		Effect = { HolderStatusImmune = true },
	},
	FaixaEscolha = {
		Id = "FaixaEscolha", Name = "Faixa da Escolha", Category = "Equip", Rarity = "Epica", Icon = "ore_atq", MaxStacks = 4, ShortBuff = "+40% ATQ",
		Desc = "+40% de Ataque, mas prende o portador ao 1º golpe usado na luta.",
		Effect = { HolderAtk = 0.40, ChoiceLock = true },
	},
	PedraVida = {
		Id = "PedraVida", Name = "Pedra da Vida", Category = "Equip", Rarity = "Epica", Icon = "sparkle", MaxStacks = 4, ShortBuff = "+30% DANO",
		Desc = "+30% de dano nos ataques, perdendo 10% do HP máximo por ataque.",
		Effect = { HolderDamage = 0.30, LifeOrbRecoil = 0.10 },
	},
	PenaFenix = {
		Id = "PenaFenix", Name = "Pena da Fênix", Category = "Equip", Rarity = "Lendaria", Icon = "gift", MaxStacks = 2, ShortBuff = "REVIVE 50%",
		Desc = "Ao desmaiar, revive automaticamente com 50% do HP (1x na run).",
		Effect = { PhoenixRevive = 0.50 },
	},

	-- SINERGIA DE CLASSE (4)
	Bushido = {
		Id = "Bushido", Name = "Bushidô", Category = "Class", Rarity = "Rara", Icon = "classe_espadachim", MaxStacks = 1,
		Desc = "Espadachins ganham +8% ATK (com 2+) ou +15% ATK (com 3+ no time).",
		Effect = { Class = "Espadachim", Bonus2 = { Atk = 0.08 }, Bonus3 = { Atk = 0.15 } },
	},
	PunhoDeFerro = {
		Id = "PunhoDeFerro", Name = "Punho de Ferro", Category = "Class", Rarity = "Rara", Icon = "classe_lutador", MaxStacks = 1,
		Desc = "Lutadores ganham +8% DEF e HP (com 2+) ou +15% DEF e HP (com 3+).",
		Effect = { Class = "Lutador", Bonus2 = { Def = 0.08, Hp = 0.08 }, Bonus3 = { Def = 0.15, Hp = 0.15 } },
	},
	Grimorio = {
		Id = "Grimorio", Name = "Grimório", Category = "Class", Rarity = "Rara", Icon = "classe_mago", MaxStacks = 1,
		Desc = "Magos causam +8% dano (com 2+) ou +15% dano e +1 PP por golpe (com 3+).",
		Effect = { Class = "Mago", Bonus2 = { Damage = 0.08 }, Bonus3 = { Damage = 0.15, ExtraPp = 1 } },
	},
	OlhoDeFalcao = {
		Id = "OlhoDeFalcao", Name = "Olho de Falcão", Category = "Class", Rarity = "Rara", Icon = "classe_atirador", MaxStacks = 1,
		Desc = "Atiradores ganham +8% VEL (com 2+) ou +15% VEL e +10% crítico (com 3+).",
		Effect = { Class = "Atirador", Bonus2 = { Spd = 0.08 }, Bonus3 = { Spd = 0.15, Crit = 0.10 } },
	},

	-- SINERGIA DE ANIME (5)
	VontadeDoFogo = {
		Id = "VontadeDoFogo", Name = "Vontade do Fogo", Category = "Anime", Rarity = "Epica", Icon = "insignia_naruto", MaxStacks = 1,
		Desc = "Com 3+ de Naruto no time: cura 5% do time ao derrotar um inimigo.",
		Effect = { Anime = "Naruto", MinCount = 3, OnKoHealTeam = 0.05 },
	},
	SonhoDosMares = {
		Id = "SonhoDosMares", Name = "Sonho dos Mares", Category = "Anime", Rarity = "Epica", Icon = "insignia_onepiece", MaxStacks = 1,
		Desc = "Com 3+ de One Piece: +10% ATK por aliado desmaiado (máx. 30%).",
		Effect = { Anime = "OnePiece", MinCount = 3, FallenAllyAtk = 0.10, Cap = 0.30 },
	},
	PressaoEspiritual = {
		Id = "PressaoEspiritual", Name = "Pressão Espiritual", Category = "Anime", Rarity = "Epica", Icon = "insignia_bleach", MaxStacks = 1,
		Desc = "Com 3+ de Bleach: +12% crítico e +12% de dano crítico.",
		Effect = { Anime = "Bleach", MinCount = 3, Crit = 0.12, CritMult = 0.12 },
	},
	EnergiaAmaldicoada = {
		Id = "EnergiaAmaldicoada", Name = "Energia Amaldiçoada", Category = "Anime", Rarity = "Epica", Icon = "insignia_jujutsu", MaxStacks = 1,
		Desc = "Com 3+ de Jujutsu Kaisen: +15% de dano com HP abaixo de 50%.",
		Effect = { Anime = "JujutsuKaisen", MinCount = 3, LowHpDamage = 0.15 },
	},
	KiSaiyajin = {
		Id = "KiSaiyajin", Name = "Ki Saiyajin", Category = "Anime", Rarity = "Epica", Icon = "insignia_dragonball", MaxStacks = 1,
		Desc = "Com 3+ de Dragon Ball: +2% de atributos por andar vencido sem desmaio (máx. 20%).",
		Effect = { Anime = "DragonBall", MinCount = 3, StreakStep = 0.02, Cap = 0.20 },
	},

	-- SAQUE / ECONOMIA (5)
	SacoDeDoces = {
		Id = "SacoDeDoces", Name = "Saco de Doces", Category = "Loot", Rarity = "Comum", Icon = "doce_comum", MaxStacks = 2,
		Desc = "+25% de Doces extras na Bolsa da Run.",
		Effect = { CandyMult = 0.25 },
	},
	Cofrinho = {
		Id = "Cofrinho", Name = "Cofrinho", Category = "Loot", Rarity = "Comum", Icon = "ticket", MaxStacks = 3,
		Desc = "+1 Ficha da Torre extra por andar vencido.",
		Effect = { BonusTokensPerFloor = 1 },
	},
	MoedaDaSorte = {
		Id = "MoedaDaSorte", Name = "Moeda da Sorte", Category = "Loot", Rarity = "Comum", Icon = "coin", MaxStacks = 2,
		Desc = "+20% de Gold ganho na Bolsa da Run.",
		Effect = { GoldMult = 0.20 },
	},
	ManualDoMestre = {
		Id = "ManualDoMestre", Name = "Manual do Mestre", Category = "Loot", Rarity = "Rara", Icon = "book", MaxStacks = 2,
		Desc = "+20% de XP para seus personagens dentro da run.",
		Effect = { XpMult = 0.20 },
	},
	LupaDoCacador = {
		Id = "LupaDoCacador", Name = "Lupa do Caçador", Category = "Loot", Rarity = "Rara", Icon = "sparkle", MaxStacks = 2,
		Desc = "+5 pontos porcentuais na chance de Token de Passiva na Escolha.",
		Effect = { PassiveTokenChanceBonus = 0.05 },
	},
}

TowerRelics.Order = {
	"BandanaTreino", "ColeteReforcado", "SandaliasLeves", "Cantil", "PergaminhoTatico", "AmuletoVital", "BandeiraBando", "CoracaoRei",
	"LaminaAfiada", "GarraRapida", "OculosMira", "ConchaSino", "Restos", "FaixaFoco", "ColeteEspinhoso", "TalismaPurificador", "FaixaEscolha", "PedraVida", "PenaFenix",
	"Bushido", "PunhoDeFerro", "Grimorio", "OlhoDeFalcao",
	"VontadeDoFogo", "SonhoDosMares", "PressaoEspiritual", "EnergiaAmaldicoada", "KiSaiyajin",
	"SacoDeDoces", "Cofrinho", "MoedaDaSorte", "ManualDoMestre", "LupaDoCacador",
}

function TowerRelics.Get(id: string?)
	return if typeof(id) == "string" then TowerRelics.List[id] else nil
end

function TowerRelics.RarityWeightsForFloor(floor: number): { [string]: number }
	if floor >= 50 then
		return { Comum = 25, Rara = 35, Epica = 28, Lendaria = 12 }
	elseif floor >= 35 then
		return { Comum = 35, Rara = 35, Epica = 22, Lendaria = 8 }
	elseif floor >= 20 then
		return { Comum = 50, Rara = 32, Epica = 14, Lendaria = 4 }
	elseif floor >= 10 then
		return { Comum = 60, Rara = 30, Epica = 9, Lendaria = 1 }
	end
	return { Comum = 70, Rara = 25, Epica = 5, Lendaria = 0 }
end

local function pickWeightedRarity(weights: { [string]: number }, rng: Random, minRarityIndex: number?): string
	local minIdx = minRarityIndex or 1
	local total = 0
	for i = minIdx, #TowerRelics.RarityOrder do
		local r = TowerRelics.RarityOrder[i]
		total += weights[r] or 0
	end
	if total <= 0 then
		return TowerRelics.RarityOrder[minIdx] or "Comum"
	end
	local roll = rng:NextNumber() * total
	local acc = 0
	for i = minIdx, #TowerRelics.RarityOrder do
		local r = TowerRelics.RarityOrder[i]
		acc += weights[r] or 0
		if roll <= acc then
			return r
		end
	end
	return TowerRelics.RarityOrder[minIdx] or "Comum"
end

function TowerRelics.CanAcquire(relicId: string, ownedRelics: { [string]: number }?, equippedByMember: { [string]: { string } }?): boolean
	local def = TowerRelics.Get(relicId)
	if not def then
		return false
	end
	local count = (ownedRelics and ownedRelics[relicId]) or 0
	if def.Category == "Equip" and equippedByMember then
		local eqCount = 0
		for _, list in pairs(equippedByMember) do
			for _, id in ipairs(list) do
				if id == relicId then
					eqCount += 1
				end
			end
		end
		count = math.max(count, eqCount)
	end
	return count < (def.MaxStacks or 1)
end

-- Sorteia 3 cartas unicas para a Escolha da Run (garantindo 1 Epica+ apos chefe)
function TowerRelics.RollOffers(floor: number, ownedRelics: { [string]: number }?, equippedByMember: { [string]: { string } }?, guaranteedEpicAfterBoss: boolean, rng: Random?): { string }
	local r = rng or Random.new()
	local weights = TowerRelics.RarityWeightsForFloor(floor)
	local poolByRarity: { [string]: { string } } = { Comum = {}, Rara = {}, Epica = {}, Lendaria = {} }
	local allAvail = {}
	for _, id in ipairs(TowerRelics.Order) do
		if TowerRelics.CanAcquire(id, ownedRelics, equippedByMember) then
			local def = TowerRelics.List[id]
			table.insert(poolByRarity[def.Rarity], id)
			table.insert(allAvail, id)
		end
	end

	local offers = {}
	local used = {}
	for slot = 1, 3 do
		local minIdx = if guaranteedEpicAfterBoss and slot == 1 then 3 else 1
		local chosen: string? = nil
		for _ = 1, 16 do
			local rar = pickWeightedRarity(weights, r, minIdx)
			local list = poolByRarity[rar]
			if list and #list > 0 then
				local cand = list[r:NextInteger(1, #list)]
				if not used[cand] then
					chosen = cand
					break
				end
			end
		end
		if not chosen then
			for _, id in ipairs(allAvail) do
				if not used[id] then
					chosen = id
					break
				end
			end
		end
		if chosen then
			used[chosen] = true
			table.insert(offers, chosen)
		end
	end
	return offers
end

-- Calcula multiplicadores/efeitos agregados das reliquias e sinergias para o time do jogador
function TowerRelics.ComputeTeamContext(teamMembers: { any }, ownedRelics: { [string]: number }?, equippedByUid: { [string]: { string } }?, streakFloors: number?)
	local owned = ownedRelics or {}
	local eqMap = equippedByUid or {}

	local classCounts: { [string]: number } = {}
	local animeCounts: { [string]: number } = {}
	for _, m in ipairs(teamMembers or {}) do
		local def = Characters.Get(m.CharacterId)
		if def then
			classCounts[def.Type] = (classCounts[def.Type] or 0) + 1
			local anime = Characters.AnimeOf(def.Id)
			animeCounts[anime] = (animeCounts[anime] or 0) + 1
		end
	end

	local ctx = {
		TeamAtk = 0,
		TeamDef = 0,
		TeamSpd = 0,
		TeamHp = 0,
		TeamCrit = 0,
		FloorHealBonus = 0,
		FirstHitCritPerFloor = (owned.CoracaoRei or 0) > 0,
		CandyMult = 0,
		GoldMult = 0,
		XpMult = 0,
		BonusTokensPerFloor = 0,
		PassiveTokenChanceBonus = 0,
		ClassCounts = classCounts,
		AnimeCounts = animeCounts,
		ClassBonuses = {}, -- [Class] = { Atk, Def, Hp, Spd, Damage, Crit, ExtraPp }
		AnimeBonuses = {}, -- [Anime] = { ... }
		SaiyanStreakBonus = 0,
		EquippedByUid = eqMap,
	}

	for relicId, stacks in pairs(owned) do
		if stacks > 0 then
			local def = TowerRelics.Get(relicId)
			local eff = def and def.Effect
			if def and eff then
				if def.Category == "Team" then
					ctx.TeamAtk += (eff.TeamAtk or 0) * stacks
					ctx.TeamDef += (eff.TeamDef or 0) * stacks
					ctx.TeamSpd += (eff.TeamSpd or 0) * stacks
					ctx.TeamHp += (eff.TeamHp or 0) * stacks
					ctx.TeamCrit += (eff.TeamCrit or 0) * stacks
					ctx.FloorHealBonus += (eff.FloorHealBonus or 0) * stacks
				elseif def.Category == "Loot" then
					ctx.CandyMult += (eff.CandyMult or 0) * stacks
					ctx.GoldMult += (eff.GoldMult or 0) * stacks
					ctx.XpMult += (eff.XpMult or 0) * stacks
					ctx.BonusTokensPerFloor += (eff.BonusTokensPerFloor or 0) * stacks
					ctx.PassiveTokenChanceBonus += (eff.PassiveTokenChanceBonus or 0) * stacks
				elseif def.Category == "Class" then
					local cnt = classCounts[eff.Class] or 0
					local b = if cnt >= 3 then eff.Bonus3 elseif cnt >= 2 then eff.Bonus2 else nil
					if b then
						ctx.ClassBonuses[eff.Class] = b
					end
				elseif def.Category == "Anime" then
					local cnt = animeCounts[eff.Anime] or 0
					if cnt >= (eff.MinCount or 3) then
						ctx.AnimeBonuses[eff.Anime] = eff
						if eff.Anime == "DragonBall" and (streakFloors or 0) > 0 then
							ctx.SaiyanStreakBonus = math.min(eff.Cap or 0.20, (streakFloors or 0) * (eff.StreakStep or 0.02))
						end
					end
				end
			end
		end
	end

	return ctx
end

-- Etapa 2: Andares de Evento (~1 a cada 7, nunca em Chefe nem em Escolha)
TowerRelics.EventMinFloor = 4
TowerRelics.EventMinGap = 5
TowerRelics.EventGuaranteedGap = 8
TowerRelics.MerchantCost = 8

TowerRelics.Events = {
	FonteSagrada = {
		Id = "FonteSagrada",
		Name = "Fonte Sagrada",
		Desc = "Uma fonte luminosa restaura +40% do HP dos aliados vivos e cura todos os status negativos.",
		Icon = "heal",
		Color = "green",
		AcceptText = "BEBER DA FONTE (+40% HP)",
	},
	MercadorAmbulante = {
		Id = "MercadorAmbulante",
		Name = "Mercador Ambulante",
		Desc = "Um viajante misterioso oferece 1 Relíquia Rara especial por 8 Fichas da Torre.",
		Icon = "shop",
		Color = "teal",
		AcceptText = "COMPRAR RELÍQUIA (8 FICHAS)",
	},
	AltarMisterioso = {
		Id = "AltarMisterioso",
		Name = "Altar Misterioso",
		Desc = "Troque 1 Relíquia sua por outra de raridade ACIMA, mas os inimigos ganham +10% atributos nos próximos 3 andares.",
		Icon = "sparkle",
		Color = "purple",
		AcceptText = "TROCAR E ACEITAR MALDIÇÃO",
	},
	BauMisterioso = {
		Id = "BauMisterioso",
		Name = "Baú Misterioso",
		Desc = "Um baú antigo trancado no andar! Pode conter Gold extra, Doces Raros, Fichas ou Token de Passiva.",
		Icon = "chest",
		Color = "gold",
		AcceptText = "ABRIR BAÚ MISTERIOSO",
	},
}
TowerRelics.EventOrder = { "FonteSagrada", "MercadorAmbulante", "AltarMisterioso", "BauMisterioso" }

-- Desafio Elite opcional (ativado na tela de Escolha para o proximo andar)
TowerRelics.EliteChallenge = {
	StatBonus = 0.25,
	GoldBonus = 0.50,
	BonusTokens = 3,
}

-- Pactos de Risco (opcionais na tela de Escolha; permanentes na run)
TowerRelics.Pacts = {
	PactoSangue = {
		Id = "PactoSangue",
		Name = "Pacto de Sangue",
		Icon = "sword",
		Desc = "Inimigos +20% atributos, mas Gold e Doces na Bolsa +50%.",
		EnemyStatBonus = 0.20,
		GoldMult = 0.50,
		CandyMult = 0.50,
	},
	PactoPressa = {
		Id = "PactoPressa",
		Name = "Pacto da Pressa",
		Icon = "run",
		Desc = "Seu time sofre -10% Velocidade, mas ganha +2 Fichas da Torre por andar.",
		PlayerSpdPenalty = 0.10,
		BonusTokensPerFloor = 2,
	},
	PactoCaos = {
		Id = "PactoCaos",
		Name = "Pacto do Caos",
		Icon = "star",
		Desc = "Treinadores e Chefes +15% atributos, mas +15% chance de Token de Passiva na Escolha.",
		BossTrainerBonus = 0.15,
		PassiveTokenChanceBonus = 0.15,
	},
}
TowerRelics.PactOrder = { "PactoSangue", "PactoPressa", "PactoCaos" }

function TowerRelics.NextRarity(rar: string): string?
	local idx = table.find(TowerRelics.RarityOrder, rar)
	if not idx or idx >= #TowerRelics.RarityOrder then
		return nil
	end
	return TowerRelics.RarityOrder[idx + 1]
end

function TowerRelics.HasFreeEquipSlot(teamUids: { string }?, equippedByMember: { [string]: { string } }?): boolean
	if typeof(teamUids) ~= "table" then
		return false
	end
	for _, uid in ipairs(teamUids) do
		local eq = equippedByMember and equippedByMember[uid]
		if (if eq then #eq else 0) < TowerRelics.MaxEquippedPerMember then
			return true
		end
	end
	return false
end

function TowerRelics.RollOneByRarity(rar: string, ownedRelics: { [string]: number }?, equippedByMember: { [string]: { string } }?, rng: Random?, allowEquip: boolean?): string?
	local r = rng or Random.new()
	local pool = {}
	for _, id in ipairs(TowerRelics.Order) do
		local def = TowerRelics.List[id]
		if def and def.Rarity == rar and def.Category ~= "Equip" and TowerRelics.CanAcquire(id, ownedRelics, equippedByMember) then
			table.insert(pool, id)
		end
	end
	if #pool == 0 and allowEquip == true then
		for _, id in ipairs(TowerRelics.Order) do
			local def = TowerRelics.List[id]
			if def and def.Rarity == rar and TowerRelics.CanAcquire(id, ownedRelics, equippedByMember) then
				table.insert(pool, id)
			end
		end
	end
	if #pool == 0 then
		return nil
	end
	return pool[r:NextInteger(1, #pool)]
end

return TowerRelics
