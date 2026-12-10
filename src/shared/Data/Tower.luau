--[[
	Tower (GDD secao 6) - valores da torre. So dados; a logica fica em ServerScriptService/Tower.

	| Modo     | Batalhas | Por NPC | Nivel inimigos   | IA      | Recompensa                                   |
	| Facil    | 3        | 2       | 5 a 10           | Facil   | 150 gold                                     |
	| Medio    | 5        | 4       | 15 a 25          | Medio   | 500 gold, 1 item                             |
	| Dificil  | 7        | 6       | 30 a 45          | Dificil | 1.500 gold, 2 itens, 5 gemas (1 vez por dia) |
	| Infinito | sem fim  | 6       | 10 + 2 por andar | Dificil | 100 gold por andar, bonus a cada 5 andares   |

	Valores que o GDD nao define (escolhido o mais simples, registrado em PROGRESSO.md):
	  itens: Medio = 1 Superpocao; Dificil = 1 Hiperpocao + 1 Reviver
	  bonus do Infinito a cada 5 andares = 500 gold
	  personagem do chefe entregue no nivel do chefe
]]

local Tower = {}

Tower.Order = { "Facil", "Medio", "Dificil", "Infinito" }

Tower.Modes = {
	Facil = {
		Name = "F\u{e1}cil", Battles = 2, TeamSize = 2, MinLevel = 4, MaxLevel = 8, AI = "Facil",
		-- Facil: sem Lendario e sem Secreto!
		RarityWeights = { Comum = 65, Raro = 28, Epico = 7, Lendario = 0, Secreto = 0 },
		Reward = { Gold = 700, Items = { "DoceComum" } },
	},
	Medio = {
		Name = "M\u{e9}dio", Battles = 3, TeamSize = 3, MinLevel = 12, MaxLevel = 20, AI = "Medio",
		-- Medio: chance reduzida de Lendario (5%) e zero Secreto
		RarityWeights = { Comum = 35, Raro = 40, Epico = 20, Lendario = 5, Secreto = 0 },
		Reward = { Gold = 2200, Items = { "Superpocao", "DoceRaro" } },
	},
	Dificil = {
		Name = "Dif\u{ed}cil", Battles = 4, TeamSize = 4, MinLevel = 25, MaxLevel = 38, AI = "Dificil",
		-- Dificil: Secreto liberado apenas aqui (e Infinito 50+) com chance baixa (2%)
		RarityWeights = { Comum = 15, Raro = 35, Epico = 34, Lendario = 14, Secreto = 2 },
		Reward = { Gold = 6500, Items = { "Hiperpocao", "Reviver", "DoceEpico" }, DailyGems = 8 },
	},
	Infinito = {
		Name = "Infinito", Battles = nil, TeamSize = 6, AI = "Dificil",
		BaseLevel = 8, LevelPerFloor = 2,
		-- Nivel adaptativo (media do time - 3, +1 a cada 2 andares, teto 50) + escalonamento suave
		AdaptiveOffset = -3, AdaptiveStepFloors = 2,
		RarityWeights = { Comum = 16, Raro = 34, Epico = 34, Lendario = 14, Secreto = 2 },
		RarityBands = {
			{ MinFloor = 1,  Weights = { Comum = 80, Raro = 20, Epico = 0,  Lendario = 0,  Secreto = 0 } },
			{ MinFloor = 10, Weights = { Comum = 55, Raro = 35, Epico = 10, Lendario = 0,  Secreto = 0 } },
			{ MinFloor = 20, Weights = { Comum = 30, Raro = 40, Epico = 25, Lendario = 5,  Secreto = 0 } },
			{ MinFloor = 35, Weights = { Comum = 15, Raro = 35, Epico = 38, Lendario = 12, Secreto = 0 } },
			{ MinFloor = 50, Weights = { Comum = 10, Raro = 30, Epico = 40, Lendario = 18, Secreto = 2 } },
		},
		SecretMinFloor = 50,
		GoldPerFloor = 150, GoldStepPerFloor = 15,
		TokensPerFloor = 2, TokensTrainerBonus = 2, TokensBossBonus = 4,
		CandyFloorChance = 0.35,
		HealBetweenFloors = 0.10, -- +10% HP entre andares; cura total + reviver no chefe (a cada 10)
		TrainerEvery = 3, -- Treinador a cada 3 andares (2-3 inimigos em 1x1; 4 em 2x2)
		ChoiceEvery = 5, -- Escolha da Run a cada 5 andares
		BossEvery = 10, BossStatBonus = 0.20, -- Chefe do bioma a cada 10 andares, +20% atributos
		ScalingFromFloor = 10, ScalingPerFloor = 0.02, -- +2% por andar a partir do 10
	},
}

Tower.MaxLevel = 50
Tower.LeaderboardSize = 10

function Tower.Index(mode: string): number
	return table.find(Tower.Order, mode) or 0
end

-- Desbloqueio em sequencia: Unlocked guarda o modo mais alto liberado
function Tower.IsUnlocked(unlocked: string?, mode: string): boolean
	return Tower.Index(mode) >= 1 and Tower.Index(mode) <= math.max(1, Tower.Index(unlocked or "Facil"))
end

function Tower.NextMode(mode: string): string?
	return Tower.Order[Tower.Index(mode) + 1]
end

-- Infinito Rogue-like
function Tower.IsBossFloor(floor: number): boolean
	return floor >= 1 and (floor % Tower.Modes.Infinito.BossEvery == 0)
end

function Tower.IsChoiceFloor(floor: number): boolean
	return floor >= 1 and (floor % Tower.Modes.Infinito.ChoiceEvery == 0)
end

function Tower.IsTrainerFloor(floor: number): boolean
	-- Precedencia: multiplo de 10 (Chefe) sempre prevalece sobre Treinador (ex.: andar 30 e Chefe!)
	return floor >= 1 and (floor % Tower.Modes.Infinito.TrainerEvery == 0) and not Tower.IsBossFloor(floor)
end

function Tower.FloorKind(floor: number): "Boss" | "Trainer" | "Normal"
	if Tower.IsBossFloor(floor) then
		return "Boss"
	elseif Tower.IsTrainerFloor(floor) then
		return "Trainer"
	end
	return "Normal"
end

function Tower.EnemyCountForFloor(floor: number, format: string): number
	local kind = Tower.FloorKind(floor)
	if kind == "Boss" then
		return 6
	elseif kind == "Trainer" then
		if format == "2x2" then
			return 4
		end
		return if floor >= 15 then 3 else 2
	end
	return if format == "2x2" then 2 else 1
end

-- Nivel adaptativo baseado na media do time (ou FloorLevel legado se avgTeamLevel nao for passado)
function Tower.FloorLevel(floor: number, avgTeamLevel: number?): number
	local m = Tower.Modes.Infinito
	if typeof(avgTeamLevel) == "number" then
		local base = math.max(1, math.floor(avgTeamLevel + 0.5) + (m.AdaptiveOffset or -3))
		local lvl = base + ((math.max(1, floor) - 1) // (m.AdaptiveStepFloors or 2))
		return math.clamp(lvl, 1, Tower.MaxLevel)
	end
	return math.min(Tower.MaxLevel, m.BaseLevel + m.LevelPerFloor * floor)
end

function Tower.FloorRarityWeights(floor: number, isBoss: boolean?): { [string]: number }
	local bands = Tower.Modes.Infinito.RarityBands
	local idx = 1
	for i, b in ipairs(bands) do
		if floor >= b.MinFloor then
			idx = i
		end
	end
	if isBoss then
		idx = math.min(#bands, idx + 1)
	end
	return bands[idx].Weights
end

function Tower.FloorStatMultiplier(floor: number): number
	local m = Tower.Modes.Infinito
	local mult = 1
	if floor >= m.ScalingFromFloor then
		mult += m.ScalingPerFloor * (floor - m.ScalingFromFloor + 1)
	end
	if Tower.IsBossFloor(floor) then
		mult *= 1 + m.BossStatBonus
	end
	return mult
end

function Tower.FloorGold(floor: number): number
	local m = Tower.Modes.Infinito
	return (m.GoldPerFloor or 150) + (m.GoldStepPerFloor or 15) * math.max(1, floor)
end

function Tower.FloorTokens(floor: number): number
	local m = Tower.Modes.Infinito
	local kind = Tower.FloorKind(floor)
	local base = m.TokensPerFloor or 2
	if kind == "Boss" then
		return base + (m.TokensBossBonus or 4)
	elseif kind == "Trainer" then
		return base + (m.TokensTrainerBonus or 2)
	end
	return base
end

-- Retorna (true, format) se o personagem pertence a alguma run ativa do Infinito (1x1 ou 2x2)
function Tower.IsMemberLockedInRun(data, uid: string?): (boolean, string?)
	if typeof(data) ~= "table" or typeof(uid) ~= "string" then
		return false, nil
	end
	local runs = data.InfiniteRuns
	if typeof(runs) ~= "table" then
		return false, nil
	end
	for _, fmt in ipairs({ "1x1", "2x2" }) do
		local r = runs[fmt]
		if typeof(r) == "table" and typeof(r.TeamUids) == "table" then
			if table.find(r.TeamUids, uid) ~= nil then
				return true, fmt
			end
		end
	end
	return false, nil
end

return Tower
