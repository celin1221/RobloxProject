--[[
	Passives (Camada 1 - Data): catalogo de Passivas (roleta por Token de Passiva + Passivas Secretas do Despertar).
	- Personagens obtidos pelos jogadores nascem SEM passiva (PassiveId = nil).
	- Maquina de Passivas roleta entre 18 passivas em 4 raridades (sem pity):
	    Comum    55% (5 passivas)
	    Raro     30% (4 passivas)
	    Epico    12% (3 passivas)
	    Lendario  3% (6 passivas — mantendo travas de classe originais)
	- Passivas Secretas (3): exclusivas do Despertar (Nv. 35+); personagens Despertos podem
	  alternar na ficha entre a Passiva Secreta e a Passiva Roletada (1 ativa por vez).

	Regras declarativas em `Effect` sao executadas de forma pura por Core/DamageCalc e Core/BattleEngine.
]]

local Passives = {}

Passives.TokenCost = 1
Passives.MaxTokens = 9999

Passives.RarityOrder = { "Comum", "Raro", "Epico", "Lendario" }

Passives.RarityLabels = {
	Comum = "Comum",
	Raro = "Raro",
	Epico = "\u{c9}pico",
	Lendario = "Lend\u{e1}rio",
	Secreta = "Secreta",
}

Passives.RarityColors = {
	Comum = Color3.fromRGB(154, 174, 206),
	Raro = Color3.fromRGB(82, 182, 255),
	Epico = Color3.fromRGB(198, 120, 255),
	Lendario = Color3.fromRGB(255, 208, 72),
	Secreta = Color3.fromRGB(245, 110, 255),
}

Passives.RarityHex = {
	Comum = "#A8BEDF",
	Raro = "#5EC4FF",
	Epico = "#D48CFF",
	Lendario = "#FFD254",
	Secreta = "#F578FF",
}

-- Chances exatas da Maquina de Passivas (sem pity)
Passives.RollRates = {
	{ Rarity = "Comum", Weight = 0.55 },
	{ Rarity = "Raro", Weight = 0.30 },
	{ Rarity = "Epico", Weight = 0.12 },
	{ Rarity = "Lendario", Weight = 0.03 },
}

-- Ofertas de Token de Passiva por Gemas (Loja + atalho na Maquina)
Passives.GemOffers = {
	Token1 = { Id = "Token1", Name = "1 Token de Passiva", Tokens = 1, Gems = 15, Order = 1 },
	Token10 = { Id = "Token10", Name = "10 Tokens de Passiva", Tokens = 10, Gems = 135, Order = 2, Badge = "10% OFF" },
}

-- Multiplicador de velocidade da animacao de Auto-Roll (1.0 padrao; pronto para futuro Game Pass de giro rapido)
Passives.AutoRollSpeedMult = 1.0

-- Fontes gratuitas de Token de Passiva (usadas por TowerService, RaidService e Retention)
Passives.Drops = {
	TowerEasyChance = 0.35, -- 35% de +1 Token na Torre Facil (3 lutas)
	TowerMediumChance = 0.75, -- 75% de +1 Token na Torre Medio (5 lutas)
	TowerHardDaily = 2, -- 2 Tokens garantidos na 1a conclusao diaria da Torre Dificil (7 lutas)
	TowerHardRepeat = 1, -- 1 Token garantido nas conclusoes repetidas da Torre Dificil
	TowerHardRepeatChance = 1.0, -- 100% nas repeticoes da Dificil
	TowerInfiniteFloorChance = 0.25, -- 25% por andar normal (< 20)
	TowerInfiniteHighFloorMin = 20, -- a partir do andar 20 sobe para 40%
	TowerInfiniteHighFloorChance = 0.40,
	TowerInfiniteBossChance = 1.0, -- 100% garantido em todo Chefe (5 em 5)
	TowerInfiniteBossQty = function(floor: number): number
		local fl = math.max(1, math.floor(tonumber(floor) or 1))
		if fl >= 30 then
			return 3
		elseif fl >= 15 then
			return 2
		end
		return 1
	end,
	RaidByStars = {
		[3] = 1,
		[4] = 1,
		[5] = 2,
		[6] = 3,
	},
}

Passives.TierLabels = {
	Generic = "Comum",
	Unique = "Lend\u{e1}ria",
	Secret = "Secreta",
}

Passives.TierColors = {
	Generic = Color3.fromRGB(110, 185, 255),
	Unique = Color3.fromRGB(255, 200, 70),
	Secret = Color3.fromRGB(245, 110, 255),
}

Passives.List = {
	--------------------------------------------------------------------
	-- COMUM (55% — 5 passivas)
	--------------------------------------------------------------------
	OlhoDeAguia = {
		Name = "Olho de \u{c1}guia",
		Tier = "Generic",
		Rarity = "Comum",
		Rollable = true,
		Short = "+10% Precis\u{e3}o \u{b7} Imune a queda de Precis\u{e3}o",
		Description = "A Precis\u{e3}o n\u{e3}o pode ser reduzida por inimigos e todos os golpes ganham +10% de precis\u{e3}o final.",
		Effect = {
			AccuracyBonus = 10,
			BlockStatDrop = { Accuracy = true },
		},
	},
	PassosVelozes = {
		Name = "Passos Velozes",
		Tier = "Generic",
		Rarity = "Comum",
		Rollable = true,
		Short = "+15% de Velocidade em batalha",
		Description = "Agilidade superior que concede +15% de Velocidade efetiva durante toda a batalha.",
		Effect = {
			SpeedMult = 1.15,
		},
	},
	Regeneracao = {
		Name = "Regenera\u{e7}\u{e3}o",
		Tier = "Generic",
		Rarity = "Comum",
		Rollable = true,
		Short = "Recupera 6% HP ao fim de cada turno",
		Description = "Restaura continuamente 6% do HP m\u{e1}ximo ao final de cada turno em campo.",
		Effect = {
			EndTurnHealFraction = 0.06,
		},
	},
	ContraEspinhos = {
		Name = "Contra-Espinhos",
		Tier = "Generic",
		Rarity = "Comum",
		Rollable = true,
		Short = "Devolve 10% HP em ataques corpo a corpo",
		Description = "Ao sofrer um golpe direto de Espadachim ou Lutador, fere o atacante em 10% do HP m\u{e1}ximo dele.",
		Effect = {
			ContactReflectFraction = 0.10,
			ContactTypes = { Espadachim = true, Lutador = true },
		},
	},
	MenteTatica = {
		Name = "Mente T\u{e1}tica",
		Tier = "Generic",
		Rarity = "Comum",
		Rollable = true,
		Short = "+20% de dano se agir ap\u{f3}s o alvo",
		Description = "Analisa o movimento advers\u{e1}rio: se atacar depois de o alvo j\u{e1} ter agido no turno, causa +20% de dano.",
		Effect = {
			MoveLastDamageMult = 1.20,
		},
	},

	--------------------------------------------------------------------
	-- RARO (30% — 4 passivas)
	--------------------------------------------------------------------
	Firmeza = {
		Name = "Firmeza",
		Tier = "Generic",
		Rarity = "Raro",
		Rollable = true,
		Short = "Sobrevive com 1 HP se estiver com HP cheio",
		Description = "Enquanto estiver com 100% de HP, resiste a qualquer golpe fatal ficando com 1 HP (1x por entrada em campo).",
		Effect = {
			Sturdy = true,
		},
	},
	ChamaInterior = {
		Name = "Chama Interior",
		Tier = "Generic",
		Rarity = "Raro",
		Rollable = true,
		Short = "+25% de dano abaixo de 35% HP",
		Description = "Quando o HP cai abaixo de 35%, libera sua for\u{e7}a interior causando +25% de dano em todos os ataques.",
		Effect = {
			LowHpThreshold = 0.35,
			LowHpDamageMult = 1.25,
		},
	},
	EscudoNatural = {
		Name = "Escudo Natural",
		Tier = "Generic",
		Rarity = "Raro",
		Rollable = true,
		Short = "-50% Hazards/Status \u{b7} -12% dano em \u{e1}rea",
		Description = "Reduz pela metade o dano de Hazards, Queimadura e Veneno, al\u{e9}m de sofrer 12% menos dano de golpes em \u{e1}rea.",
		Effect = {
			HazardAndDotMult = 0.50,
			SpreadDefenseMult = 0.88,
		},
	},
	EspiritoGuerreiro = {
		Name = "Esp\u{ed}rito Guerreiro",
		Tier = "Generic",
		Rarity = "Raro",
		Rollable = true,
		Short = "+30% Ataque sob status negativo",
		Description = "Aumenta o Ataque em +30% enquanto sofrer qualquer status negativo e ignora a penalidade de Ataque da Queimadura.",
		Effect = {
			StatusAttackMult = 1.30,
			IgnoreBurnAttackPenalty = true,
		},
	},

	--------------------------------------------------------------------
	-- EPICO (12% — 3 passivas)
	--------------------------------------------------------------------
	Intimidacao = {
		Name = "Intimida\u{e7}\u{e3}o",
		Tier = "Generic",
		Rarity = "Epico",
		Rollable = true,
		Short = "Ao entrar: -1 Ataque nos inimigos",
		Description = "Ao entrar em campo, intimida todos os advers\u{e1}rios reduzindo o Ataque deles em 1 est\u{e1}gio.",
		Effect = {
			OnEnterDebuff = { Stat = "Attack", Stages = -1 },
		},
	},
	SedeDeVitoria = {
		Name = "Sede de Vit\u{f3}ria",
		Tier = "Generic",
		Rarity = "Epico",
		Rollable = true,
		Short = "+1 Ataque ao nocautear um inimigo",
		Description = "Sempre que derrubar um advers\u{e1}rio com um golpe, ganha +1 est\u{e1}gio de Ataque.",
		Effect = {
			OnKoSelfBuff = { Stat = "Attack", Stages = 1 },
		},
	},
	GolpeCerteiro = {
		Name = "Golpe Certeiro",
		Tier = "Generic",
		Rarity = "Epico",
		Rollable = true,
		Short = "Cr\u{ed}tico dobrado (12,5%) e dano 1,75x",
		Description = "Dobra a chance base de acerto cr\u{ed}tico (+6,25%) e aumenta o multiplicador cr\u{ed}tico de 1,5x para 1,75x.",
		Effect = {
			CritChanceBonus = 0.0625,
			CritMult = 1.75,
		},
	},

	--------------------------------------------------------------------
	-- LENDARIO (3% — 6 passivas, mantendo travas de classe originais!)
	--------------------------------------------------------------------
	PetalasInfinitas = {
		Name = "P\u{e9}talas Infinitas",
		Tier = "Unique",
		Rarity = "Lendario",
		Rollable = true,
		Owner = "Byakuya",
		Short = "+15% dano Espadachim \u{b7} Ignora buffs de Defesa",
		Description = "A chuva de p\u{e9}talas concede +15% de dano em golpes de Espadachim e ignora aumentos positivos de Defesa do alvo.",
		Effect = {
			ClassDamageBonus = { Type = "Espadachim", Mult = 1.15 },
			IgnorePositiveDefStages = true,
		},
	},
	TremorDosMares = {
		Name = "Tremor dos Mares",
		Tier = "Unique",
		Rarity = "Lendario",
		Rollable = true,
		Owner = "BarbaBranca",
		Short = "\u{c1}rea 100% no 2x2 \u{b7} +15% dano acima de 50% HP",
		Description = "Golpes em \u{e1}rea no 2x2 causam 100% do dano (sem penalidade de 0,75x) e ataques causam +15% de dano acima de 50% de HP.",
		Effect = {
			NoSpreadPenalty = true,
			HighHpThreshold = 0.50,
			HighHpDamageMult = 1.15,
		},
	},
	MestreDosElementos = {
		Name = "Mestre dos Elementos",
		Tier = "Unique",
		Rarity = "Lendario",
		Rollable = true,
		Owner = "Sarutobi",
		Short = "+15% dano Mago \u{b7} Dobro de chance de efeito",
		Description = "Dom\u{ed}nio elemental total: golpes de Mago causam +15% de dano e t\u{ea}m a chance de efeitos secund\u{e1}rios dobrada.",
		Effect = {
			ClassDamageBonus = { Type = "Mago", Mult = 1.15 },
			SecondaryChanceMult = 2.0,
		},
	},
	InstintoZenkai = {
		Name = "Instinto Primordial",
		Tier = "Unique",
		Rarity = "Lendario",
		Rollable = true,
		Owner = "San",
		Short = "Abaixo de 50% HP: cura 20%, +1 ATQ e +1 VEL",
		Description = "Na primeira vez em cada batalha que cair abaixo de 50% de HP, supera seus limites curando 20% do HP e ganhando +1 Ataque e +1 Velocidade.",
		Effect = {
			ThresholdTrigger = {
				Below = 0.50,
				OncePerBattle = true,
				HealFraction = 0.20,
				Buffs = {
					{ Stat = "Attack", Stages = 1 },
					{ Stat = "Speed", Stages = 1 },
				},
			},
		},
	},
	InfinitoAbsoluto = {
		Name = "Barreira Infinita",
		Tier = "Unique",
		Rarity = "Lendario",
		Rollable = true,
		Owner = "Setero",
		Short = "-50% dano com HP cheio \u{b7} Imune a debuffs",
		Description = "A barreira espacial reduz em 50% o dano recebido enquanto estiver com 100% de HP e impede que inimigos reduzam seus atributos.",
		Effect = {
			FullHpDamageTakenMult = 0.50,
			BlockAllEnemyStatDrops = true,
		},
	},
	ReiDasMaldicoes = {
		Name = "Soberano Maldito",
		Tier = "Unique",
		Rarity = "Lendario",
		Rollable = true,
		Owner = "Sukuna",
		Short = "+18% dano Mago \u{b7} +10% Cr\u{ed}tico \u{b7} Ignora buffs de Defesa",
		Description = "Supremacia amaldi\u{e7}oada: golpes de Mago causam +18% de dano, t\u{ea}m +10% de chance cr\u{ed}tica e ignoram aumentos positivos de Defesa do alvo.",
		Effect = {
			ClassDamageBonus = { Type = "Mago", Mult = 1.18 },
			CritChanceBonus = 0.10,
			IgnorePositiveDefStages = true,
		},
	},

	--------------------------------------------------------------------
	-- SECRETA (Exclusiva do Despertar Nv. 35+ — fora da roleta)
	--------------------------------------------------------------------
	VontadeDeD = {
		Name = "Vontade do Rei",
		Tier = "Secret",
		Rarity = "Secreta",
		Rollable = false,
		Owner = "Luffy",
		Short = "Imune a Paralisia \u{b7} <40% HP: +1 ATQ/VEL e +20% Lutador",
		Description = "Corpo el\u{e1}stico imune a Paralisia. Ao cair abaixo de 40% de HP (1x por batalha), desperta ganhando +1 Ataque, +1 Velocidade e +20% de dano em golpes de Lutador.",
		Effect = {
			StatusImmune = { Paralysis = true },
			ThresholdTrigger = {
				Below = 0.40,
				OncePerBattle = true,
				Buffs = {
					{ Stat = "Attack", Stages = 1 },
					{ Stat = "Speed", Stages = 1 },
				},
			},
			LowHpClassBonus = { Below = 0.40, Type = "Lutador", Mult = 1.20 },
		},
	},
	MantoDaRaposa = {
		Name = "Manto da Raposa",
		Tier = "Secret",
		Rarity = "Secreta",
		Rollable = false,
		Owner = "Naruto",
		Short = "Cura 8%/turno \u{b7} Imune Sono/Gelo \u{b7} +25% dano <50% HP",
		Description = "Regenera 8% do HP m\u{e1}ximo ao fim de cada turno, \u{e9} imune a Sono e Congelamento, e causa +25% de dano quando estiver abaixo de 50% de HP.",
		Effect = {
			EndTurnHealFraction = 0.08,
			StatusImmune = { Sleep = true, Freeze = true },
			LowHpThreshold = 0.50,
			LowHpDamageMult = 1.25,
		},
	},
	DespertarHollow = {
		Name = "M\u{e1}scara Abissal",
		Tier = "Secret",
		Rarity = "Secreta",
		Rollable = false,
		Owner = "Ichigo",
		Short = "+20% VEL \u{b7} +10% Cr\u{ed}tico \u{b7} Nocaute: +1 ATQ e cura 15%",
		Description = "Velocidade +20% e chance de cr\u{ed}tico +10%. Sempre que nocautear um advers\u{e1}rio, ganha +1 est\u{e1}gio de Ataque e recupera 15% do HP m\u{e1}ximo.",
		Effect = {
			SpeedMult = 1.20,
			CritChanceBonus = 0.10,
			OnKoSelfBuff = { Stat = "Attack", Stages = 1 },
			OnKoHealFraction = 0.15,
		},
	},
}

Passives.Order = {
	-- Comum (5)
	"OlhoDeAguia",
	"PassosVelozes",
	"Regeneracao",
	"ContraEspinhos",
	"MenteTatica",
	-- Raro (4)
	"Firmeza",
	"ChamaInterior",
	"EscudoNatural",
	"EspiritoGuerreiro",
	-- Epico (3)
	"Intimidacao",
	"SedeDeVitoria",
	"GolpeCerteiro",
	-- Lendario (6)
	"PetalasInfinitas",
	"TremorDosMares",
	"MestreDosElementos",
	"InstintoZenkai",
	"InfinitoAbsoluto",
	"ReiDasMaldicoes",
	-- Secreta (3)
	"VontadeDeD",
	"MantoDaRaposa",
	"DespertarHollow",
}

Passives.PoolByRarity = {
	Comum = {},
	Raro = {},
	Epico = {},
	Lendario = {},
}

for _, id in ipairs(Passives.Order) do
	local def = Passives.List[id]
	if def then
		def.Id = id
		def.Rarity = def.Rarity or (if def.Tier == "Secret" then "Secreta" elseif def.Tier == "Unique" then "Lendario" else "Comum")
		def.Color = Passives.RarityColors[def.Rarity] or Passives.TierColors[def.Tier] or Passives.TierColors.Generic
		def.Hex = Passives.RarityHex[def.Rarity] or "#A8BEDF"
		def.RarityLabel = Passives.RarityLabels[def.Rarity] or def.Rarity
		def.TierLabel = def.RarityLabel
		if def.Rollable and Passives.PoolByRarity[def.Rarity] then
			table.insert(Passives.PoolByRarity[def.Rarity], id)
		end
	end
end

function Passives.Get(id: string?)
	if typeof(id) ~= "string" then
		return nil
	end
	return Passives.List[id]
end

function Passives.IsRollable(id: string?): boolean
	local p = Passives.Get(id)
	return p ~= nil and p.Rollable == true
end

function Passives.ListByTier(tier: string): { any }
	local out = {}
	for _, id in ipairs(Passives.Order) do
		local p = Passives.List[id]
		if p and p.Tier == tier then
			table.insert(out, p)
		end
	end
	return out
end

function Passives.ListByRarity(rarity: string): { any }
	local out = {}
	for _, id in ipairs(Passives.Order) do
		local p = Passives.List[id]
		if p and p.Rarity == rarity then
			table.insert(out, p)
		end
	end
	return out
end

function Passives.RollableList(): { any }
	local out = {}
	for _, id in ipairs(Passives.Order) do
		local p = Passives.List[id]
		if p and p.Rollable then
			table.insert(out, p)
		end
	end
	return out
end

function Passives.SortedGemOffers(): { any }
	local out = {}
	for _, offer in pairs(Passives.GemOffers) do
		table.insert(out, offer)
	end
	table.sort(out, function(a, b)
		return (a.Order or 99) < (b.Order or 99)
	end)
	return out
end

-- Sorteia 1 passiva pura na Maquina de Passivas (sem pity; evita repetir exatamente a passiva atual quando possivel)
function Passives.Roll(rng: Random?, excludeId: string?): (any, string)
	local r = if rng then rng:NextNumber() else math.random()
	local acc = 0
	local chosenRarity = "Comum"
	for _, entry in ipairs(Passives.RollRates) do
		acc += entry.Weight
		if r <= acc then
			chosenRarity = entry.Rarity
			break
		end
	end
	local pool = Passives.PoolByRarity[chosenRarity] or Passives.PoolByRarity.Comum
	local candidates = {}
	for _, id in ipairs(pool) do
		if id ~= excludeId then
			table.insert(candidates, id)
		end
	end
	if #candidates == 0 then
		candidates = pool
	end
	local idx = if rng then rng:NextInteger(1, #candidates) else math.random(1, #candidates)
	local pickedId = candidates[idx]
	return Passives.List[pickedId], chosenRarity
end

-- Resolve a passiva ativa de um personagem salvo do jogador (1 slot ativo; Desperto pode alternar Secreta <-> Roletada)
function Passives.ActiveForMember(member: any, charDef: any?): (string?, string?)
	if typeof(member) ~= "table" then
		return nil, nil
	end
	local rolledId = if typeof(member.PassiveId) == "string" and Passives.IsRollable(member.PassiveId) then member.PassiveId else nil
	local awakened = member.Awakened == true
	local secretId = if awakened and charDef and typeof(charDef.SecretPassive) == "string" and Passives.Get(charDef.SecretPassive)
		then charDef.SecretPassive
		else nil

	if secretId then
		if member.ActivePassiveMode == "Rolled" and rolledId then
			return rolledId, "Rolled"
		end
		return secretId, "Secret"
	end
	if rolledId then
		return rolledId, "Rolled"
	end
	return nil, nil
end

return Passives
