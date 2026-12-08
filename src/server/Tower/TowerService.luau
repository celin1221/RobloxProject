--[[
	TowerService (Torre 1x1, Torre 2x2, Ginasios de Anime e Modo Treino)
	- Menu da torre ao entrar no gatilho (3 abas: Torre 1x1/2x2, Ginasios e Treino).
	- Torre 1x1 e Torre 2x2: desbloqueio independente (Facil > Medio > Dificil > Infinito)
	  e placares de temporada separados para Infinito 1x1 e Infinito 2x2.
	- Ginasios de Anime (Data/Gyms): mini-trilha de 3 lutas (2 desafios + Lider com 6 personagens do anime),
	  jogavel em 1x1 ou 2x2. Ao vencer o Lider: conquista a Insignia do Ginasio, desbloqueia o Banner
	  daquele anime no Portal de Invocacao (se ainda trancado) e paga recompensa de primeira vitoria.
	- Modo Treino (1x1 e 2x2): escolhe IA (Facil/Medio/Dificil) e Nivel 50 igualado (simulador PvP) ou Nivel Real.
	  Usa copia limpa do time (HP/PP cheios, sem itens, sem alterar perfil salvo e sem XP/gold).
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local Data = ReplicatedStorage:WaitForChild("Data")
local Characters = require(Data.Characters)
local Tower = require(Data.Tower)
local Gyms = require(Data:WaitForChild("Gyms"))
local Items = require(Data.Items)
local Progression = require(Data.Progression)
local AccountLevel = require(Data:WaitForChild("AccountLevel"))
local Benefits = require(Data.Benefits)
local Genetics = require(Data:WaitForChild("Genetics"))
local Awakening = require(Data:WaitForChild("Awakening"))
local Passives = require(Data:WaitForChild("Passives"))
local Summon = require(Data:WaitForChild("Summon"))

local BattleService = require(ServerScriptService:WaitForChild("Battle"):WaitForChild("BattleService"))
local Config = require(ServerScriptService.Battle:WaitForChild("BattleConfig"))
local PlayerDataService = require(ServerScriptService:WaitForChild("Data"):WaitForChild("PlayerDataService"))
local AccountLevelService = require(ServerScriptService.Data:WaitForChild("AccountLevelService"))
local ProgressionService = require(ServerScriptService.Data:WaitForChild("ProgressionService"))
local RetentionService = require(ServerScriptService.Data:WaitForChild("RetentionService"))
local AwakeningService = require(ServerScriptService:WaitForChild("Economy"):WaitForChild("AwakeningService"))
local PassiveRerollService = require(ServerScriptService.Economy:WaitForChild("PassiveRerollService"))
local ShinyTransferService = require(ServerScriptService.Economy:WaitForChild("ShinyTransferService"))
local Clock = require(ServerScriptService.Data:WaitForChild("Clock"))
local Retention = require(Data:WaitForChild("Retention"))

local Remotes = ReplicatedStorage:WaitForChild("Remotes")

local TowerService = {}

local BAG_SLOTS = 30
local STACK = 99
local GLOBAL_CACHE_TIME = 60

local runs = {} -- [Player] = corrida (Tower | Gym)
local menuOpen = {} -- [Player] = true
local rng = Random.new()

local globalCaches = {
	["1x1"] = { Time = -math.huge, List = {}, Season = "" },
	["2x2"] = { Time = -math.huge, List = {}, Season = "" },
}
local nameCache = {}

local function today(): number
	return os.time() // 86400 -- dia UTC
end

local function normFormat(fmt): string
	return if fmt == "2x2" then "2x2" else "1x1"
end

local function towerSlot(data, format: string)
	if format == "2x2" then
		data.Tower2x2 = data.Tower2x2 or { Unlocked = "Facil", BestInfiniteFloor = 0, LastHardRewardDay = 0 }
		return data.Tower2x2
	end
	data.Tower = data.Tower or { Unlocked = "Facil", BestInfiniteFloor = 0, LastHardRewardDay = 0 }
	return data.Tower
end

local function seasonSlot(data, format: string)
	if format == "2x2" then
		data.Season2x2 = data.Season2x2 or { Id = "", Best = 0 }
		return data.Season2x2
	end
	data.Season = data.Season or { Id = "", Best = 0 }
	return data.Season
end

local function aliveCountInTeam(team): number
	local n = 0
	for _, entry in ipairs(team or {}) do
		if entry.Hp == nil or entry.Hp > 0 then
			n += 1
		end
	end
	return n
end

--------------------------------------------------------------------
-- Placar (separado para 1x1 e 2x2)
--------------------------------------------------------------------
local function nameOf(userId: number): string
	if nameCache[userId] then
		return nameCache[userId]
	end
	local p = Players:GetPlayerByUserId(userId)
	local name = p and p.Name
	if not name then
		local ok, n = pcall(Players.GetNameFromUserIdAsync, Players, userId)
		name = ok and n or ("Jogador " .. userId)
	end
	nameCache[userId] = name
	return name
end

local function serverBoard(format: string)
	local list = {}
	local season = RetentionService.CurrentSeason()
	for _, p in ipairs(Players:GetPlayers()) do
		local data = PlayerDataService.Get(p)
		if data then
			local s = seasonSlot(data, format)
			if s.Id == season and (s.Best or 0) > 0 then
				table.insert(list, { Name = p.Name, Floor = s.Best })
			end
		end
	end
	table.sort(list, function(a, b)
		return a.Floor > b.Floor
	end)
	while #list > Tower.LeaderboardSize do
		table.remove(list)
	end
	return list
end

local function getGlobalBoard(format: string)
	local cache = globalCaches[format] or globalCaches["1x1"]
	local season = RetentionService.CurrentSeason()
	if cache.Season == season and os.clock() - cache.Time < GLOBAL_CACHE_TIME then
		return cache.List
	end
	if cache.Season ~= season then
		cache.List = {}
	end
	cache.Season = season
	cache.Time = os.clock()
	local globalBoard = RetentionService.SeasonStore(season, format)
	local ok, pages = pcall(globalBoard.GetSortedAsync, globalBoard, false, Tower.LeaderboardSize)
	if ok then
		local list = {}
		for _, entry in ipairs(pages:GetCurrentPage()) do
			local userId = tonumber(entry.key)
			if userId then
				table.insert(list, { Name = nameOf(userId), Floor = entry.value })
			end
		end
		cache.List = list
	else
		warn("[Tower] Placar global indispon\u{ed}vel (" .. format .. "): " .. tostring(pages))
	end
	return cache.List
end

local function submitSeason(player: Player, floor: number, format: string): boolean
	local record = RetentionService.OnInfiniteFloor(player, floor, format)
	if record then
		local cache = globalCaches[format]
		if cache then
			cache.Time = -math.huge
		end
	end
	return record
end

local function eventGold(gold: number, lines): number
	local mult = Retention.GoldMultiplier(Clock.Now())
	if mult > 1 then
		table.insert(lines, "Evento de fim de semana: " .. Retention.EventNames.Gold .. ".")
	end
	return gold * mult
end

--------------------------------------------------------------------
-- Mochila e recompensas
--------------------------------------------------------------------
local function addItem(data, itemId: string, n: number): boolean
	if not Items.Get(itemId) then
		return false
	end
	local have = data.Bag[itemId] or 0
	if have == 0 then
		local slots = 0
		for _, count in pairs(data.Bag) do
			if count > 0 then
				slots += 1
			end
		end
		if slots >= BAG_SLOTS then
			return false
		end
	end
	if have >= STACK then
		return false
	end
	data.Bag[itemId] = math.min(STACK, have + n)
	return true
end

--------------------------------------------------------------------
-- Times de NPC
--------------------------------------------------------------------
local function rosterByRarity(): { [string]: { string } }
	local byRar = {}
	for id, def in pairs(Characters.List) do
		if not def.Prototype then
			local r = def.Rarity or "Comum"
			byRar[r] = byRar[r] or {}
			table.insert(byRar[r], id)
		end
	end
	for _, list in pairs(byRar) do
		table.sort(list)
	end
	return byRar
end

local RARITY_ORDER_TOWER = { "Comum", "Raro", "Epico", "Lendario", "Secreto" }

local function pickTowerCharacter(byRar: { [string]: { string } }, weights: { [string]: number }?, usedSet: { [string]: boolean }, allowSecret: boolean): string
	local effWeights = {}
	local totalW = 0
	for _, r in ipairs(RARITY_ORDER_TOWER) do
		local w = if weights then (weights[r] or 0) else 20
		if r == "Secreto" and not allowSecret then
			w = 0
		end
		if w > 0 and byRar[r] and #byRar[r] > 0 then
			effWeights[r] = w
			totalW += w
		end
	end
	local chosenRar = "Comum"
	if totalW > 0 then
		local roll = rng:NextNumber() * totalW
		local acc = 0
		for _, r in ipairs(RARITY_ORDER_TOWER) do
			local w = effWeights[r] or 0
			if w > 0 then
				acc += w
				if roll <= acc then
					chosenRar = r
					break
				end
			end
		end
	end
	local list = byRar[chosenRar] or byRar.Comum or {}
	-- Tenta evitar repetido no mesmo time inimigo
	local fresh = {}
	for _, id in ipairs(list) do
		if not usedSet[id] then
			table.insert(fresh, id)
		end
	end
	local pool = if #fresh > 0 then fresh else list
	local picked = pool[rng:NextInteger(1, math.max(1, #pool))] or "Kaen"
	usedSet[picked] = true
	return picked
end

local function npcTeam(size: number, levelFn, extra, modeId: string?, floor: number?)
	local byRar = rosterByRarity()
	local modeCfg = modeId and Tower.Modes[modeId] or nil
	local weights = modeCfg and modeCfg.RarityWeights or nil
	local allowSecret = if modeId == "Dificil"
		then true
		elseif modeId == "Infinito" then (floor or 0) >= ((modeCfg and modeCfg.SecretMinFloor) or 15)
		else false
	local usedSet = {}
	local team = {}
	local towerGen, towerTrain = Genetics.TowerEnemyPreset(modeId)
	local towerMults = Genetics.MultipliersFor(towerGen, towerTrain)
	for i = 1, size do
		local id = pickTowerCharacter(byRar, weights, usedSet, allowSecret)
		local entry = {
			CharacterId = id,
			Level = levelFn(i),
			Genetics = table.clone(towerGen),
			Training = table.clone(towerTrain),
			StatMultipliers = table.clone(towerMults),
		}
		for k, v in pairs(extra or {}) do
			entry[k] = v
		end
		team[i] = entry
	end
	return team
end

local function gymStageTeam(stage, gymTier: number?)
	local team = {}
	local gymGen, gymTrain = Genetics.GymEnemyPreset(gymTier)
	local gymMults = Genetics.MultipliersFor(gymGen, gymTrain)
	for i, charId in ipairs(stage.Team) do
		team[i] = {
			CharacterId = charId,
			Level = stage.Level,
			Genetics = table.clone(gymGen),
			Training = table.clone(gymTrain),
			StatMultipliers = table.clone(gymMults),
		}
	end
	return team
end

local function enemyTeamFor(run)
	if run.Kind == "Gym" then
		local gym = Gyms.Get(run.GymId)
		return gymStageTeam(gym.Stages[run.Index + 1], gym.Tier)
	end
	local mode = Tower.Modes[run.Mode]
	if run.Mode == "Infinito" then
		local floor = run.Floor
		local level = Tower.FloorLevel(floor)
		local isBoss = Tower.IsBossFloor(floor)
		return npcTeam(mode.TeamSize, function()
			return level
		end, { StatMultiplier = Tower.FloorStatMultiplier(floor), NoPassive = not isBoss }, "Infinito", floor)
	end
	local isFinalBoss = (run.Index + 1) >= (mode.Battles or 1)
	return npcTeam(mode.TeamSize, function()
		return rng:NextInteger(mode.MinLevel, mode.MaxLevel)
	end, { NoPassive = not isFinalBoss }, run.Mode)
end

local CLASS_LIST = { "Espadachim", "Lutador", "Mago", "Atirador" }

local function grantMaterial(data, matId: string?, qty: number, lines): boolean
	if not matId or qty <= 0 then
		return false
	end
	local mat = Awakening.GetMaterial(matId)
	if not mat then
		return false
	end
	local given = AwakeningService.AddMaterial(data, matId, qty)
	if given > 0 then
		table.insert(lines, "Material obtido: +" .. given .. "x " .. mat.Name .. "!")
		return true
	end
	return false
end

local function randomEssenceId(preferredType: string?): string
	if preferredType and Awakening.ClassEssence[preferredType] then
		return Awakening.ClassEssence[preferredType]
	end
	local cls = CLASS_LIST[rng:NextInteger(1, #CLASS_LIST)]
	return Awakening.ClassEssence[cls]
end

-- Copia limpa do time para o Modo Treino (HP/PP cheios, sem status, sem alterar perfil salvo)
local function practiceTeamFor(player: Player, levelMode: string): ({ any }?, string?, number?)
	local data = PlayerDataService.Get(player)
	if not data or not data.StarterChosen or #data.Team == 0 then
		return nil, "Escolha seu personagem inicial primeiro."
	end
	local team = {}
	local levelSum = 0
	for _, uid in ipairs(data.Team) do
		local m = data.Collection[uid]
		if m then
			local lvl = if levelMode == "Equal50" then (Config.PvPLevel or 50) else m.Level
			levelSum += lvl
			local activePid = Characters.MemberPassiveId(m)
			table.insert(team, {
				CharacterId = m.CharacterId,
				Level = lvl,
				Moves = table.clone(m.Active),
				StatMultiplier = Progression.MemberMultiplier(m),
				StatMultipliers = Genetics.MultipliersFor(m.Genetics, m.Training),
				Genetics = m.Genetics,
				Training = m.Training,
				Awakened = m.Awakened == true,
				PassiveId = activePid,
				NoPassive = activePid == nil,
			})
		end
	end
	if #team == 0 then
		return nil, "Seu time est\u{e1} vazio."
	end
	return team, nil, math.clamp(math.floor(levelSum / #team + 0.5), 1, 50)
end

--------------------------------------------------------------------
-- Corrida (Torre 1x1 / 2x2 e Ginasios de Anime)
--------------------------------------------------------------------
local startNext

local function endRun(player: Player, run, returnPlayer: boolean)
	if runs[player] ~= run then
		return
	end
	runs[player] = nil
	if returnPlayer and player.Parent then
		BattleService.ReturnToPlaza(player)
		BattleService.RequireLeaveTrigger(player)
	end
	if player.Parent then
		PlayerDataService.MarkChanged(player)
		task.spawn(PlayerDataService.SaveNow, player)
	end
end

-- Recompensa ao concluir Facil, Medio ou Dificil (1x1 ou 2x2)
local function completeMode(player: Player, run, lines)
	local data = PlayerDataService.Get(player)
	local tSlot = towerSlot(data, run.Format)
	local mode = Tower.Modes[run.Mode]
	local gold = eventGold(mode.Reward.Gold, lines)
	data.Gold += gold
	table.insert(lines, "Torre " .. run.Format .. " " .. mode.Name .. " conclu\u{ed}da! +" .. gold .. " gold.")
	for _, itemId in ipairs(mode.Reward.Items) do
		if addItem(data, itemId, 1) then
			table.insert(lines, "Recebeu " .. Items.Get(itemId).Name .. ".")
		else
			table.insert(lines, "Mochila cheia: " .. Items.Get(itemId).Name .. " ficou de fora.")
		end
	end
	local firstHardToday = false
	if mode.Reward.DailyGems then
		if tSlot.LastHardRewardDay ~= today() then
			tSlot.LastHardRewardDay = today()
			firstHardToday = true
			data.Gems += mode.Reward.DailyGems
			table.insert(lines, "+" .. mode.Reward.DailyGems .. " gemas (limite di\u{e1}rio " .. run.Format .. ").")
		else
			table.insert(lines, "As gemas do Dif\u{ed}cil (" .. run.Format .. ") j\u{e1} foram recebidas hoje.")
		end
	end
	-- Drops de Materiais de Despertar (Essencias de Classe + Nucleo do Despertar no Dificil)
	local dropCfg = Awakening.Drops.Tower[run.Mode]
	if dropCfg then
		if dropCfg.EssenceChance and rng:NextNumber() < dropCfg.EssenceChance then
			grantMaterial(data, randomEssenceId(nil), dropCfg.EssenceQty or 1, lines)
		end
		if dropCfg.ExtraEssenceChance and rng:NextNumber() < dropCfg.ExtraEssenceChance then
			grantMaterial(data, randomEssenceId(nil), 1, lines)
		end
		if dropCfg.DailyGuaranteedCore and firstHardToday then
			grantMaterial(data, "NucleoDespertar", 1, lines)
		elseif dropCfg.CoreChance and dropCfg.CoreChance > 0 and rng:NextNumber() < dropCfg.CoreChance then
			grantMaterial(data, "NucleoDespertar", 1, lines)
		end
	end
	-- Drops de Token de Passiva na Torre (Facil 35%, Medio 75%, Dificil 2 na 1a do dia / 1 garantido nas repeticoes)
	local giveTok = 0
	if run.Mode == "Facil" then
		if rng:NextNumber() < (Passives.Drops.TowerEasyChance or 0.35) then
			giveTok = 1
		end
	elseif run.Mode == "Medio" then
		if rng:NextNumber() < (Passives.Drops.TowerMediumChance or 0.75) then
			giveTok = 1
		end
	elseif run.Mode == "Dificil" then
		if firstHardToday and (Passives.Drops.TowerHardDaily or 0) > 0 then
			giveTok = Passives.Drops.TowerHardDaily
		else
			giveTok = Passives.Drops.TowerHardRepeat or 1
		end
	end
	if giveTok > 0 then
		local added = PassiveRerollService.AddTokens(data, giveTok)
		if added > 0 then
			table.insert(lines, "Token de Passiva obtido: +" .. added .. "!")
		end
	end
	local nextMode = Tower.NextMode(run.Mode)
	if nextMode and Tower.Index(nextMode) > Tower.Index(tSlot.Unlocked) then
		tSlot.Unlocked = nextMode
		table.insert(lines, "Modo " .. Tower.Modes[nextMode].Name .. " (" .. run.Format .. ") desbloqueado!")
	end
	local modeXp = AccountLevel.XpSources.TowerModeComplete[run.Mode] or 0
	if modeXp > 0 then
		AccountLevelService.AddXp(player, modeXp, "Torre " .. mode.Name, true)
	end
end

-- Recompensa ao vencer o Lider de um Ginasio (luta 3/3)
local function completeGym(player: Player, run, lines)
	local data = PlayerDataService.Get(player)
	local gym = Gyms.Get(run.GymId)
	data.GymsCleared = data.GymsCleared or {}
	data.UnlockedBanners = data.UnlockedBanners or {}

	local firstBadge = not data.GymsCleared[gym.Id]
	local unlockedNewBanner = not data.UnlockedBanners[gym.Anime]

	data.GymsCleared[gym.Id] = true
	data.UnlockedBanners[gym.Anime] = true

	if firstBadge then
		table.insert(lines, gym.Name .. " vencido! Voc\u{ea} conquistou a " .. gym.BadgeName .. "!")
		if unlockedNewBanner then
			table.insert(lines, "Banner de " .. gym.AnimeName .. " desbloqueado no Portal de Invoca\u{e7}\u{e3}o!")
		end
		local gold = eventGold(gym.FirstReward.Gold or 0, lines)
		if gold > 0 then
			data.Gold += gold
		end
		local gems = gym.FirstReward.Gems or 0
		if gems > 0 then
			data.Gems += gems
		end
		local rewardParts = {}
		if gold > 0 then
			table.insert(rewardParts, "+" .. gold .. " gold")
		end
		if gems > 0 then
			table.insert(rewardParts, "+" .. gems .. " gemas")
		end
		for _, itemId in ipairs(gym.FirstReward.Items or {}) do
			local itemDef = Items.Get(itemId)
			if itemDef then
				if addItem(data, itemId, 1) then
					table.insert(rewardParts, "+1 " .. itemDef.Name)
				else
					table.insert(lines, "Mochila cheia: " .. itemDef.Name .. " ficou de fora.")
				end
			end
		end
		table.insert(lines, "Recompensa do Gin\u{e1}sio: " .. table.concat(rewardParts, ", ") .. "!")
	else
		local gold = eventGold(gym.RepeatReward.Gold or 0, lines)
		if gold > 0 then
			data.Gold += gold
		end
		table.insert(lines, gym.Name .. " vencido novamente! +" .. gold .. " gold.")
	end
	-- Materiais de Despertar do Ginasio: Fragmento do Anime garantido + Essencia da classe do Lider
	local gymDrop = Awakening.Drops.Gym
	local fragId = Awakening.AnimeFragment[gym.Anime]
	local leaderId = gym.Stages[#gym.Stages] and gym.Stages[#gym.Stages].Team and gym.Stages[#gym.Stages].Team[1]
	local leaderDef = leaderId and Characters.Get(leaderId)
	local essId = randomEssenceId(leaderDef and leaderDef.Type or nil)
	if firstBadge then
		grantMaterial(data, fragId, gymDrop.FirstFragmentQty or 2, lines)
		grantMaterial(data, essId, gymDrop.FirstEssenceQty or 2, lines)
	else
		grantMaterial(data, fragId, gymDrop.RepeatFragmentQty or 1, lines)
		if rng:NextNumber() < (gymDrop.RepeatEssenceChance or 0.60) then
			grantMaterial(data, essId, 1, lines)
		end
	end
	AccountLevelService.AddXp(player, AccountLevel.XpSources.GymWin, gym.Name, true)
end

local function onBattleEnd(player: Player, run, battle, result: string)
	local lines = {}
	if runs[player] ~= run then
		return lines
	end
	local data = PlayerDataService.Get(player)
	if not data then
		return lines
	end

	-- Ginasio de Anime (3 lutas)
	if run.Kind == "Gym" then
		local gym = Gyms.Get(run.GymId)
		local total = #gym.Stages
		if result ~= "Win" then
			run.Over = true
			table.insert(lines, "Desafio do " .. gym.Name .. " encerrado na luta " .. (run.Index + 1) .. " de " .. total .. ".")
			return lines
		end
		run.Index += 1
		if run.Index >= total then
			completeGym(player, run, lines)
			run.Over = true
		else
			local nextStage = gym.Stages[run.Index + 1]
			table.insert(lines, "Luta " .. run.Index .. " de " .. total .. " vencida! Pr\u{f3}ximo: " .. nextStage.Title .. ".")
		end
		PlayerDataService.MarkChanged(player)
		return lines
	end

	-- Torre (1x1 ou 2x2)
	local mode = Tower.Modes[run.Mode]
	if result ~= "Win" then
		run.Over = true
		if run.Mode == "Infinito" then
			table.insert(lines, "A corrida (" .. run.Format .. ") terminou no andar " .. run.Floor .. ". Gold ganho: " .. run.GoldEarned .. ".")
		else
			table.insert(lines, "A corrida (" .. run.Format .. ") terminou na batalha " .. run.Index .. " de " .. mode.Battles .. ".")
		end
		return lines
	end

	if run.Mode == "Infinito" then
		local floor = run.Floor
		local tSlot = towerSlot(data, run.Format)
		local gold = eventGold(Tower.FloorGold(floor), lines)
		data.Gold += gold
		run.GoldEarned += gold
		table.insert(lines, "Andar " .. floor .. " (" .. run.Format .. ") vencido! +" .. gold .. " gold.")
		if floor > (tSlot.BestInfiniteFloor or 0) then
			tSlot.BestInfiniteFloor = floor
			table.insert(lines, "Novo recorde (" .. run.Format .. "): andar " .. floor .. ".")
		end
		if submitSeason(player, floor, run.Format) then
			table.insert(lines, "Recorde da temporada (" .. run.Format .. "): andar " .. floor .. ".")
		end
		-- Materiais de Despertar no Infinito (Essencia por andar/chefe + Nucleo do Despertar em Chefes)
		local infDrop = Awakening.Drops.Infinito
		local leadEnemy = battle.Sides.Enemy.Team[1]
		local leadDef = leadEnemy and Characters.Get(leadEnemy.Id)
		local leadEss = randomEssenceId(leadDef and leadDef.Type or nil)
		if Tower.IsBossFloor(floor) then
			grantMaterial(data, leadEss, infDrop.BossEssenceQty or 1, lines)
			local bossNum = math.max(1, floor // Tower.Modes.Infinito.BossEvery)
			local coreChance = if floor % 15 == 0 then 1.0 else math.min(infDrop.BossCoreMax or 0.90, (infDrop.BossCoreBase or 0.35) + (bossNum - 1) * (infDrop.BossCoreStep or 0.25))
			if rng:NextNumber() < coreChance then
				grantMaterial(data, "NucleoDespertar", 1, lines)
			end
			-- Token de Passiva em Chefes do Infinito (100% garantido: 1 nos andares 5/10, 2 nos 15/20/25, 3 nos 30+)
			local bossQty = if typeof(Passives.Drops.TowerInfiniteBossQty) == "function"
				then Passives.Drops.TowerInfiniteBossQty(floor)
				else 1
			if bossQty > 0 then
				local added = PassiveRerollService.AddTokens(data, bossQty)
				if added > 0 then
					table.insert(lines, "Token de Passiva obtido: +" .. added .. "!")
				end
			end
			-- Token Shiny raro em Chefes do Infinito a partir do andar 15 (10%, garantido a cada 30 andares)
			local sCfg = Summon.ShinyTokenDrops
			if sCfg and floor >= (sCfg.InfiniteBossMinFloor or 15) then
				local sGuar = (floor % (sCfg.InfiniteGuaranteedEvery or 30) == 0)
				if sGuar or rng:NextNumber() < (sCfg.InfiniteBossChance or 0.10) then
					local addedShiny = ShinyTransferService.AddTokens(data, 1)
					if addedShiny > 0 then
						table.insert(lines, "Token Shiny obtido: +" .. addedShiny .. "!")
					end
				end
			end
		else
			if rng:NextNumber() < (infDrop.FloorEssenceChance or 0.25) then
				grantMaterial(data, leadEss, 1, lines)
			end
			-- Token de Passiva em andares normais do Infinito (25% abaixo do andar 20; 40% no andar 20+)
			local floorTokChance = if floor >= (Passives.Drops.TowerInfiniteHighFloorMin or 20)
				then (Passives.Drops.TowerInfiniteHighFloorChance or 0.40)
				else (Passives.Drops.TowerInfiniteFloorChance or 0.25)
			if rng:NextNumber() < floorTokChance then
				local added = PassiveRerollService.AddTokens(data, 1)
				if added > 0 then
					table.insert(lines, "Token de Passiva obtido: +" .. added .. "!")
				end
			end
		end
		if Tower.IsBossFloor(floor) then
			local chance = Tower.BossDropChance(floor)
			if rng:NextNumber() < chance then
				local boss = battle.Sides.Enemy.Team[1]
				local bossDef = boss and Characters.Get(boss.Id)
				local bossAnime = bossDef and bossDef.Anime
				local bannerOpen = (not bossAnime) or bossAnime == "Generico" or (data.UnlockedBanners and data.UnlockedBanners[bossAnime] == true)
				if not bannerOpen then
					local reqGym = Gyms.ByAnime(bossAnime)
					data.Gold += 300
					table.insert(lines, string.format("Chefe %s deixou +300 gold b\u{f4}nus! (Ven\u{e7}a o %s para recrutar.)", boss.Name, reqGym and reqGym.Name or "Gin\u{e1}sio"))
				elseif Benefits.CollectionCount(data) >= Benefits.CollectionMax(data) then
					table.insert(lines, "O chefe " .. boss.Name .. " queria se juntar, mas o dep\u{f3}sito de personagens est\u{e1} cheio (" .. Benefits.CollectionMax(data) .. ").")
				else
					local toTeam = #data.Team < 6
					ProgressionService.AddCharacter(player, boss.Id, boss.Level, toTeam, nil, nil, { Source = "Tower" })
					table.insert(lines, "O chefe " .. boss.Name .. " se juntou a voc\u{ea}!")
				end
			end
		end
		-- recupera 30% do HP entre andares (time salvo)
		local infXp = AccountLevel.XpSources.TowerInfiniteBase + floor * AccountLevel.XpSources.TowerInfinitePerFloor + (if Tower.IsBossFloor(floor) then AccountLevel.XpSources.TowerInfiniteBossBonus else 0)
		AccountLevelService.AddXp(player, infXp, "Infinito Andar " .. floor, true)
		for _, uid in ipairs(data.Team) do
			local m = data.Collection[uid]
			if m and m.Hp ~= nil then
				local _, max = Progression.CurrentHp(m)
				local hp = math.min(max, m.Hp + math.floor(max * Tower.Modes.Infinito.HealBetweenFloors + 0.5))
				m.Hp = if hp >= max then nil else hp
			end
		end
		run.Floor += 1
	else
		run.Index += 1
		if run.Index >= mode.Battles then
			completeMode(player, run, lines)
			run.Over = true
		else
			table.insert(lines, "Batalha " .. run.Index .. " de " .. mode.Battles .. " vencida.")
		end
	end
	PlayerDataService.MarkChanged(player)
	return lines
end

startNext = function(player: Player, run)
	if runs[player] ~= run or not player.Parent then
		return
	end
	local team = ProgressionService.TeamFor(player)
	if not team then
		endRun(player, run, true)
		return
	end

	local intro, enemyAI
	if run.Kind == "Gym" then
		local gym = Gyms.Get(run.GymId)
		local stageIdx = run.Index + 1
		local stage = gym.Stages[stageIdx]
		enemyAI = stage.AI
		intro = {
			string.format("%s (%s) \u{b7} Luta %d/%d: %s (Nv. %d)", gym.Name, run.Format, stageIdx, #gym.Stages, stage.Title, stage.Level),
		}
	else
		local mode = Tower.Modes[run.Mode]
		enemyAI = mode.AI
		if run.Mode == "Infinito" then
			intro = { "Torre Infinito (" .. run.Format .. ") - andar " .. run.Floor .. (if Tower.IsBossFloor(run.Floor) then " - CHEFE!" else "") .. " (n\u{ed}vel " .. Tower.FloorLevel(run.Floor) .. ")" }
		else
			intro = { "Torre " .. mode.Name .. " (" .. run.Format .. ") - batalha " .. (run.Index + 1) .. " de " .. mode.Battles }
		end
	end

	local ok = BattleService.StartBattle(player, {
		PlayerTeam = team,
		EnemyTeam = enemyTeamFor(run),
		EnemyAI = enemyAI,
		Format = run.Format,
		Mode = "Tower",
		Intro = intro,
		KeepPlayer = true,
		OnEnd = function(battle, result)
			return onBattleEnd(player, run, battle, result)
		end,
		NextTransition = function(result)
			if result ~= "Win" or run.Over then
				return nil
			end
			if run.Kind == "Gym" then
				local gym = Gyms.Get(run.GymId)
				local nextIdx = run.Index + 1
				local nextStage = gym and gym.Stages[nextIdx]
				if not gym or not nextStage then
					return nil
				end
				return {
					Badge = string.format("%s · LUTA %d/%d", string.upper(gym.Name), nextIdx, #gym.Stages),
					Title = nextStage.Title,
					Subtitle = string.format("Pr\u{f3}ximo oponente · Nv. %d", nextStage.Level),
				}
			end
			local mode = Tower.Modes[run.Mode]
			if run.Mode == "Infinito" then
				local nextFl = run.Floor
				return {
					Badge = if Tower.IsBossFloor(nextFl) then "TORRE INFINITO · CHEFE!" else "TORRE INFINITO",
					Title = "Andar " .. tostring(nextFl),
					Subtitle = string.format("Modo %s · Nv. %d", run.Format, Tower.FloorLevel(nextFl)),
				}
			end
			local nextNum = run.Index + 1
			return {
				Badge = string.format("TORRE %s · %s", string.upper(mode.Name), run.Format),
				Title = string.format("Batalha %d de %d", nextNum, mode.Battles),
				Subtitle = "Preparando pr\u{f3}xima equipe advers\u{e1}ria...",
			}
		end,
		OnClosed = function(result)
			if runs[player] ~= run then
				return
			end
			if result == "Win" and not run.Over then
				task.wait(0.28 * (Config.TimeScale or 1))
				startNext(player, run)
			else
				endRun(player, run, result ~= "Cancelled")
			end
		end,
	})
	if not ok then
		endRun(player, run, true)
	end
end

--------------------------------------------------------------------
-- Entradas publicas: Torre 1x1/2x2, Ginasio e Modo Treino
--------------------------------------------------------------------
function TowerService.StartRun(player: Player, modeId, format): (boolean, string?)
	local data = PlayerDataService.Get(player)
	if not data then
		return false, "Dados ainda carregando."
	end
	local fmt = normFormat(format)
	if typeof(modeId) ~= "string" or not Tower.Modes[modeId] then
		return false, "Modo inv\u{e1}lido."
	end
	local tSlot = towerSlot(data, fmt)
	if not Tower.IsUnlocked(tSlot.Unlocked, modeId) then
		return false, "Conclua o modo anterior (" .. fmt .. ") para desbloquear."
	end
	if runs[player] or BattleService.IsInBattle(player) then
		return false, "Voc\u{ea} j\u{e1} est\u{e1} em batalha."
	end
	local team, reason = ProgressionService.TeamFor(player)
	if not team then
		return false, reason
	end
	if fmt == "2x2" and aliveCountInTeam(team) < 2 then
		return false, "Precisa de pelo menos 2 personagens vivos no time para a Torre 2x2."
	end
	local run = { Kind = "Tower", Format = fmt, Mode = modeId, Index = 0, Floor = 1, GoldEarned = 0 }
	runs[player] = run
	menuOpen[player] = nil
	task.spawn(startNext, player, run)
	return true
end

function TowerService.StartGym(player: Player, gymId, format): (boolean, string?)
	local data = PlayerDataService.Get(player)
	if not data then
		return false, "Dados ainda carregando."
	end
	local gym = Gyms.Get(gymId)
	if not gym then
		return false, "Gin\u{e1}sio inv\u{e1}lido."
	end
	local gymUnlocked, prevGym = Gyms.IsUnlocked(data.GymsCleared, gym.Id)
	if not gymUnlocked then
		local reqName = if prevGym then prevGym.Name else "Gin\u{e1}sio anterior"
		return false, "Gin\u{e1}sio trancado! Ven\u{e7}a o " .. reqName .. " primeiro."
	end
	local fmt = normFormat(format)
	if runs[player] or BattleService.IsInBattle(player) then
		return false, "Voc\u{ea} j\u{e1} est\u{e1} em batalha."
	end
	local team, reason = ProgressionService.TeamFor(player)
	if not team then
		return false, reason
	end
	if fmt == "2x2" and aliveCountInTeam(team) < 2 then
		return false, "Precisa de pelo menos 2 personagens vivos no time para o Gin\u{e1}sio 2x2."
	end
	local run = { Kind = "Gym", GymId = gym.Id, Format = fmt, Index = 0 }
	runs[player] = run
	menuOpen[player] = nil
	task.spawn(startNext, player, run)
	return true
end

function TowerService.StartPractice(player: Player, opts): (boolean, string?)
	opts = if typeof(opts) == "table" then opts else {}
	local data = PlayerDataService.Get(player)
	if not data then
		return false, "Dados ainda carregando."
	end
	if runs[player] or BattleService.IsInBattle(player) then
		return false, "Voc\u{ea} j\u{e1} est\u{e1} em batalha."
	end
	local fmt = normFormat(opts.Format)
	local ai = if opts.AI == "Facil" or opts.AI == "Medio" or opts.AI == "Dificil" then opts.AI else "Medio"
	local levelMode = if opts.LevelMode == "Real" then "Real" else "Equal50"

	local playerTeam, err, avgLvl = practiceTeamFor(player, levelMode)
	if not playerTeam then
		return false, err
	end
	if fmt == "2x2" and #playerTeam < 2 then
		return false, "Precisa de pelo menos 2 personagens no time para treinar em 2x2."
	end
	local enemySize = math.clamp(math.max(if fmt == "2x2" then 2 else 1, #playerTeam), 1, 6)
	local enemyLevel = if levelMode == "Equal50" then (Config.PvPLevel or 50) else (avgLvl or 10)
	local practicePreset = if levelMode == "Equal50" then "Infinito" else ai
	local enemyTeam = npcTeam(enemySize, function()
		return enemyLevel
	end, nil, practicePreset)

	menuOpen[player] = nil
	local aiLabel = if ai == "Facil" then "F\u{e1}cil" elseif ai == "Dificil" then "Dif\u{ed}cil" else "M\u{e9}dio"
	local lvlLabel = if levelMode == "Equal50" then "N\u{ed}vel 50 (Simulador PvP)" else "N\u{ed}vel real"
	local ok = BattleService.StartBattle(player, {
		PlayerTeam = playerTeam,
		EnemyTeam = enemyTeam,
		EnemyAI = ai,
		Format = fmt,
		Mode = "Practice",
		Bag = {},
		CanFlee = true,
		NoWriteBack = true,
		Intro = {
			string.format("Modo Treino %s \u{b7} IA %s \u{b7} %s. Sem gasto de HP/PP.", fmt, aiLabel, lvlLabel),
		},
	})
	if not ok then
		return false, "Nenhuma arena livre agora. Tente novamente."
	end
	return true
end

-- Dados da tela da torre (1x1, 2x2, Ginasios e Insignias)
function TowerService.MenuInfo(player: Player, format: string?)
	local data = PlayerDataService.Get(player)
	if not data then
		return nil
	end
	local fmt = normFormat(format)
	local season = RetentionService.CurrentSeason()
	local t1 = towerSlot(data, "1x1")
	local t2 = towerSlot(data, "2x2")
	local s1 = seasonSlot(data, "1x1")
	local s2 = seasonSlot(data, "2x2")
	local curT = if fmt == "2x2" then t2 else t1
	local curS = if fmt == "2x2" then s2 else s1

	return {
		Format = fmt,
		Unlocked = curT.Unlocked,
		BestFloor = curT.BestInfiniteFloor,
		Season = season,
		SeasonBest = if curS.Id == season then curS.Best else 0,
		SeasonEnd = Retention.SeasonEnd(Clock.Now()),
		HardGemsToday = curT.LastHardRewardDay == today(),
		Tower1x1 = {
			Unlocked = t1.Unlocked,
			BestFloor = t1.BestInfiniteFloor,
			SeasonBest = if s1.Id == season then s1.Best else 0,
			HardGemsToday = t1.LastHardRewardDay == today(),
		},
		Tower2x2 = {
			Unlocked = t2.Unlocked,
			BestFloor = t2.BestInfiniteFloor,
			SeasonBest = if s2.Id == season then s2.Best else 0,
			HardGemsToday = t2.LastHardRewardDay == today(),
		},
		GymsCleared = table.clone(data.GymsCleared or {}),
		UnlockedBanners = table.clone(data.UnlockedBanners or {}),
	}
end

function TowerService.OnTrigger(player: Player)
	if runs[player] or menuOpen[player] then
		return
	end
	local info = TowerService.MenuInfo(player, "1x1")
	if not info then
		return
	end
	menuOpen[player] = true
	BattleService.RequireLeaveTrigger(player)
	Remotes.TowerOpen:FireClient(player, info)
end

function TowerService.IsRunning(player: Player): boolean
	return runs[player] ~= nil
end

function TowerService.Init()
	Remotes.TowerStart.OnServerInvoke = function(player, req, legacyFormat)
		if not menuOpen[player] then
			return false, "V\u{e1} at\u{e9} a porta da torre."
		end
		if typeof(req) == "string" then
			return TowerService.StartRun(player, req, legacyFormat)
		end
		if typeof(req) ~= "table" then
			return false, "Pedido inv\u{e1}lido."
		end
		if req.Kind == "Gym" then
			return TowerService.StartGym(player, req.GymId, req.Format)
		elseif req.Kind == "Practice" then
			return TowerService.StartPractice(player, req)
		else
			return TowerService.StartRun(player, req.Mode, req.Format)
		end
	end
	Remotes.TowerBoard.OnServerInvoke = function(player, format)
		if format == "PvP" or format == "PvP2x2" or format == "PvP1x1" then
			local PvPService = require(ServerScriptService:WaitForChild("Battle"):WaitForChild("PvPService"))
			local pvpFmt = if format == "PvP1x1" then "1x1" else "2x2"
			return PvPService.GetLeaderboard(player, pvpFmt)
		end
		local fmt = normFormat(format)
		return { Format = fmt, Server = serverBoard(fmt), Global = getGlobalBoard(fmt), Info = TowerService.MenuInfo(player, fmt) }
	end
	Remotes.TowerClose.OnServerEvent:Connect(function(player)
		menuOpen[player] = nil
	end)
	Players.PlayerRemoving:Connect(function(player)
		runs[player] = nil
		menuOpen[player] = nil
	end)
end

-- So para testes (ponte do Studio)
TowerService._runs = runs

return TowerService
