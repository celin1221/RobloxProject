--[[
	StarterTrack (Data/StarterTrack - Trilha Tutorial de Objetivos Iniciais)
	So dados e avaliacao pura do progresso (sem estado mutavel e sem APIs de servidor).
	Guia o jogador novato por todas as mecanicas principais do jogo em 10 passos claros:
	  1. Base (ativar renda passiva)      -> pulsa botao BASE
	  2. 1a Invocacao (Estrela)           -> guia 3D para Estrela Comum
	  3. Montar Equipe (2+ no Time)       -> pulsa botao EQUIPE
	  4. 1a Batalha no Refugio            -> guia 3D para Caverna do Refugio
	  5. Centro de Cura                   -> guia 3D para Centro de Cura
	  6. Torre Facil                      -> guia 3D para Torre
	  7. Evoluir Estrela (3 copias)       -> guia 3D para Maquina de Estrelas (Portao Oeste) -> premia Token de Passiva
	  8. Roletar Passiva                  -> guia 3D para Maquina de Passivas (Portao Leste)
	  9. Evoluir Base (Mina ou Treino)    -> pulsa botao BASE
	 10. 1o Ginasio de Anime              -> guia 3D para Torre (libera novos Banners)
]]

local Tower = require(script.Parent:WaitForChild("Tower"))

local StarterTrack = {}

StarterTrack.Steps = {
	{
		Id = "BaseActive",
		Title = "Ative sua Base",
		Desc = "Coloque 1 her\u{f3}i na Base para ganhar Gold/s",
		HintAction = "Base",
		PulseMenu = "Base",
		WorldTarget = nil,
		Goal = 1,
		Reward = { Gold = 300 },
		RewardText = "+300 gold",
	},
	{
		Id = "Summon1",
		Title = "1\u{aa} Invoca\u{e7}\u{e3}o",
		Desc = "Invoque na Estrela da Pra\u{e7}a (Banner Recrutas)",
		HintAction = nil,
		PulseMenu = nil,
		WorldTarget = "PortalComum",
		TargetLabel = "ESTRELA DE INVOCA\u{c7}\u{c3}O",
		HintToast = "Siga a trilha luminosa at\u{e9} a Estrela de Invoca\u{e7}\u{e3}o na Pra\u{e7}a Central!",
		Goal = 2,
		Reward = { Items = { Pocao = 2, SeloContrato = 2 } },
		RewardText = "2x Po\u{e7}\u{e3}o + 2x Selo",
	},
	{
		Id = "Team2",
		Title = "Monte seu Time",
		Desc = "Coloque 2 her\u{f3}is no Time (menu Equipe)",
		HintAction = "Equipe",
		PulseMenu = "Equipe",
		WorldTarget = nil,
		Goal = 2,
		Reward = { Gold = 350, Items = { DoceComum = 1 } },
		RewardText = "+350 gold + Doce Comum",
	},
	{
		Id = "Refuge1",
		Title = "1\u{aa} Batalha no Ref\u{fa}gio",
		Desc = "Derrote ou capture 1 selvagem na caverna da Base",
		HintAction = nil,
		PulseMenu = nil,
		WorldTarget = "RefugeCave",
		TargetLabel = "CAVERNA DO REF\u{da}GIO",
		HintToast = "Siga a guia at\u{e9} a caverna luminosa no fundo da sua Base e enfrente um selvagem!",
		Goal = 1,
		Reward = { Gold = 450, Items = { DoceComum = 1 } },
		RewardText = "+450 gold + Doce Comum",
	},
	{
		Id = "HealCenter",
		Title = "Cure sua Equipe",
		Desc = "V\u{e1} ao Centro de Cura na Pra\u{e7}a (cura gr\u{e1}tis)",
		HintAction = nil,
		PulseMenu = nil,
		WorldTarget = "HealingCenter",
		TargetLabel = "CENTRO DE CURA",
		HintToast = "Siga a guia at\u{e9} o Centro de Cura na Pra\u{e7}a para restaurar HP e PP de gra\u{e7}a!",
		Goal = 1,
		Reward = { Gold = 400, Items = { Pocao = 2 } },
		RewardText = "+400 gold + 2x Po\u{e7}\u{e3}o",
	},
	{
		Id = "TowerEasy",
		Title = "Conclua a Torre F\u{e1}cil",
		Desc = "Ven\u{e7}a a Torre F\u{e1}cil na Pra\u{e7}a Central",
		HintAction = nil,
		PulseMenu = nil,
		WorldTarget = "Tower",
		TargetLabel = "TORRE DE BATALHA",
		HintToast = "Siga a guia at\u{e9} a Torre de Batalha e ven\u{e7}a o modo Torre F\u{e1}cil!",
		Goal = 1,
		Reward = { Gold = 700, Items = { DoceRaro = 1 } },
		RewardText = "+700 gold + Doce Raro",
	},
	{
		Id = "StarUp",
		Title = "Evolua 1 Estrela",
		Desc = "Junte 3 c\u{f3}pias iguais e evolua no Port\u{e3}o Oeste",
		HintAction = nil,
		PulseMenu = nil,
		WorldTarget = "StarEvolutionShrine",
		TargetLabel = "M\u{c1}QUINA DE ESTRELAS",
		HintToast = "Invoque 3 c\u{f3}pias iguais e v\u{e1} pela passagem Oeste at\u{e9} a M\u{e1}quina de Estrelas!",
		Goal = 1,
		Reward = { Gold = 600, PassiveTokens = 1 },
		RewardText = "+600 gold + 1 Token Passiva",
	},
	{
		Id = "RollPassive",
		Title = "Rolete uma Passiva",
		Desc = "Use seu Token na M\u{e1}quina do Port\u{e3}o Leste",
		HintAction = nil,
		PulseMenu = nil,
		WorldTarget = "PassiveRerollShrine",
		TargetLabel = "M\u{c1}QUINA DE PASSIVAS",
		HintToast = "Siga a guia pela passagem Leste at\u{e9} a M\u{e1}quina de Passivas e rolete 1 passiva!",
		Goal = 1,
		Reward = { Gold = 750, Items = { DoceRaro = 1 } },
		RewardText = "+750 gold + Doce Raro",
	},
	{
		Id = "BaseUpgrade",
		Title = "Evolua sua Estrutura",
		Desc = "Suba a Minera\u{e7}\u{e3}o ou M\u{e1}quina de Treino ao Nv. 2",
		HintAction = "Base",
		PulseMenu = "Base",
		WorldTarget = nil,
		Goal = 2,
		Reward = { Gold = 750, Items = { Superpocao = 1 } },
		RewardText = "+750 gold + Superpo\u{e7}\u{e3}o",
	},
	{
		Id = "Gym1",
		Title = "1\u{aa} Ins\u{ed}gnia de Gin\u{e1}sio",
		Desc = "Ven\u{e7}a o 1\u{ba} Gin\u{e1}sio na Torre e libere Banners",
		HintAction = nil,
		PulseMenu = nil,
		WorldTarget = "Tower",
		TargetLabel = "GIN\u{c1}SIOS NA TORRE",
		HintToast = "Na Torre da Pra\u{e7}a Central, abra a aba GIN\u{c1}SIOS e desafie o Gin\u{e1}sio da Folha!",
		Goal = 1,
		Reward = { Gold = 1200, Gems = 2, Items = { DoceEpico = 1 } },
		RewardText = "+1.200 gold + 2 gemas + Doce \u{c9}pico",
	},
}

StarterTrack.ById = {}
for idx, step in ipairs(StarterTrack.Steps) do
	step.Index = idx
	StarterTrack.ById[step.Id] = step
end

local function countMap(tbl): number
	local n = 0
	if typeof(tbl) == "table" then
		for _ in pairs(tbl) do
			n += 1
		end
	end
	return n
end

local function countTrue(tbl): number
	local n = 0
	if typeof(tbl) == "table" then
		for _, v in pairs(tbl) do
			if v == true then
				n += 1
			end
		end
	end
	return n
end

local function hasAnyStarred(collection): boolean
	if typeof(collection) ~= "table" then
		return false
	end
	for _, m in pairs(collection) do
		if typeof(m) == "table" and (tonumber(m.Stars) or 0) >= 1 then
			return true
		end
	end
	return false
end

local function hasAnyPassive(collection): boolean
	if typeof(collection) ~= "table" then
		return false
	end
	for _, m in pairs(collection) do
		if typeof(m) == "table" and typeof(m.PassiveId) == "string" and m.PassiveId ~= "" then
			return true
		end
	end
	return false
end

-- Retorna (have, need, done) para um passo a partir do perfil
function StarterTrack.Progress(data, stepId: string): (number, number, boolean)
	local step = StarterTrack.ById[stepId]
	if not step or typeof(data) ~= "table" then
		return 0, 1, false
	end
	local tut = if typeof(data.Tutorial) == "table" then data.Tutorial else nil
	local have = 0
	if stepId == "BaseActive" then
		have = countMap(data.Base and data.Base.Active)
	elseif stepId == "Summon1" then
		have = countMap(data.Collection)
	elseif stepId == "Team2" then
		have = if typeof(data.Team) == "table" then #data.Team else 0
	elseif stepId == "Refuge1" then
		local r = data.Refuge
		have = (if r then (r.WildDefeated or 0) + (r.Captures or 0) else 0)
	elseif stepId == "HealCenter" then
		have = if tut then (tonumber(tut.Heals) or 0) else 0
	elseif stepId == "TowerEasy" then
		local r1 = Tower.Index(data.Tower and data.Tower.Unlocked or "Facil")
		local r2 = Tower.Index(data.Tower2x2 and data.Tower2x2.Unlocked or "Facil")
		have = if math.max(r1, r2) > Tower.Index("Facil") then 1 else 0
	elseif stepId == "StarUp" then
		local cnt = if tut then (tonumber(tut.StarUps) or 0) else 0
		have = if cnt > 0 or hasAnyStarred(data.Collection) then 1 else 0
	elseif stepId == "RollPassive" then
		local cnt = if tut then (tonumber(tut.PassiveRolls) or 0) else 0
		have = if cnt > 0 or hasAnyPassive(data.Collection) then 1 else 0
	elseif stepId == "BaseUpgrade" then
		local mLv = (data.Base and data.Base.MiningLevel) or 1
		local tLv = (data.TrainingMachine and data.TrainingMachine.Level) or 1
		have = math.max(mLv, tLv)
	elseif stepId == "Gym1" then
		have = countTrue(data.GymsCleared)
	end
	local clamped = math.min(have, step.Goal)
	return clamped, step.Goal, have >= step.Goal
end

-- Retorna o primeiro passo ainda nao resgatado: (step, have, need, done), ou nil se concluiu tudo
function StarterTrack.CurrentStep(data)
	if typeof(data) ~= "table" then
		return nil, 0, 0, false
	end
	local claimed = (data.StarterTrack and data.StarterTrack.Claimed) or {}
	for _, step in ipairs(StarterTrack.Steps) do
		if not claimed[step.Id] then
			local have, need, done = StarterTrack.Progress(data, step.Id)
			return step, have, need, done
		end
	end
	return nil, 0, 0, true
end

function StarterTrack.CountClaimed(data): number
	if typeof(data) ~= "table" or typeof(data.StarterTrack) ~= "table" then
		return 0
	end
	return countTrue(data.StarterTrack.Claimed)
end

return StarterTrack
