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
local Moves = require(Data.Moves)
local Tower = require(Data.Tower)
local TowerRelics = require(Data:WaitForChild("TowerRelics"))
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
local RewardPopupService = require(ServerScriptService.Battle:WaitForChild("RewardPopupService"))
local Config = require(ServerScriptService.Battle:WaitForChild("BattleConfig"))
local PlayerDataService = require(ServerScriptService:WaitForChild("Data"):WaitForChild("PlayerDataService"))
local AccountLevelService = require(ServerScriptService.Data:WaitForChild("AccountLevelService"))
local ProgressionService = require(ServerScriptService.Data:WaitForChild("ProgressionService"))
local RetentionService = require(ServerScriptService.Data:WaitForChild("RetentionService"))
local AnalyticsHelper = require(ServerScriptService.Data:WaitForChild("AnalyticsHelper"))
local GlobalAnnounceService = require(ServerScriptService:WaitForChild("World"):WaitForChild("GlobalAnnounceService"))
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
local actionBusy = {} -- [Player] = true (anti double-click na Escolha/Evento)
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

local function eventGold(gold: number, lines, player: Player?): number
	local mult = Retention.GoldMultiplier(Clock.Now())
	if mult > 1 then
		table.insert(lines, "Evento de fim de semana: " .. Retention.EventNames.Gold .. ".")
	end
	local friendMult = if player then RetentionService.FriendMultiplier(player) else 1
	if friendMult > 1 then
		table.insert(lines, string.format("B\u{f4}nus de Amigos: +%d%% de Gold!", math.floor((friendMult - 1) * 100 + 0.5)))
	end
	return math.floor(gold * mult * friendMult + 0.5)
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

local function pickTowerCharacter(byRar: { [string]: { string } }, weights: { [string]: number }?, usedSet: { [string]: boolean }, allowSecret: boolean, preferAnime: string?): string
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
	local animeFresh = {}
	local fresh = {}
	for _, id in ipairs(list) do
		if not usedSet[id] then
			table.insert(fresh, id)
			if preferAnime and Characters.AnimeOf(id) == preferAnime then
				table.insert(animeFresh, id)
			end
		end
	end
	local pool = if #animeFresh > 0 then animeFresh elseif #fresh > 0 then fresh else list
	local picked = pool[rng:NextInteger(1, math.max(1, #pool))] or "Kaen"
	usedSet[picked] = true
	return picked
end

local function npcTeam(size: number, levelFn, extra, modeId: string?, floor: number?, opts)
	local byRar = rosterByRarity()
	local modeCfg = modeId and Tower.Modes[modeId] or nil
	local weights = (opts and opts.Weights) or (modeCfg and modeCfg.RarityWeights) or nil
	local allowSecret = if opts and opts.AllowSecret ~= nil
		then opts.AllowSecret
		elseif modeId == "Dificil" then true
		elseif modeId == "Infinito" then (floor or 0) >= ((modeCfg and modeCfg.SecretMinFloor) or 50)
		else false
	local preferAnime = opts and opts.PreferAnime or nil
	local usedSet = {}
	local team = {}
	local towerGen, towerTrain = Genetics.TowerEnemyPreset(modeId)
	local towerMults = Genetics.MultipliersFor(towerGen, towerTrain)
	for i = 1, size do
		local id = if (opts and opts.BossId and i == 1 and not usedSet[opts.BossId])
			then opts.BossId
			else pickTowerCharacter(byRar, weights, usedSet, allowSecret, preferAnime)
		usedSet[id] = true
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

local function enemyTeamFor(run, savedRun)
	if run.Kind == "Gym" then
		local gym = Gyms.Get(run.GymId)
		return gymStageTeam(gym.Stages[run.Index + 1], gym.Tier)
	end
	local mode = Tower.Modes[run.Mode]
	if run.Mode == "Infinito" then
		local floor = (savedRun and savedRun.Floor) or run.Floor
		local kind = Tower.FloorKind(floor)
		local isBoss = kind == "Boss"
		local biome = TowerRelics.BiomeForFloor(floor)
		local avgLv = savedRun and savedRun.AvgStartLevel or nil
		local level = Tower.FloorLevel(floor, avgLv)
		local size = Tower.EnemyCountForFloor(floor, run.Format)
		local weights = Tower.FloorRarityWeights(floor, isBoss)
		local allowSecret = (weights.Secreto or 0) > 0
		local bossId = nil
		if isBoss and (weights.Lendario or 0) > 0 then
			bossId = biome.BossId
		end
		local isElite = savedRun and savedRun.NextElite == true
		local statMult = Tower.FloorStatMultiplier(floor)
		if isElite then
			statMult *= (1 + (TowerRelics.EliteChallenge.StatBonus or 0.25))
		end
		if savedRun and (savedRun.CurseFloors or 0) > 0 then
			statMult *= 1.10
		end
		local pacts = (savedRun and savedRun.Pacts) or {}
		if pacts.PactoSangue then
			statMult *= (1 + (TowerRelics.Pacts.PactoSangue.EnemyStatBonus or 0.20))
		end
		if pacts.PactoCaos and (isBoss or kind == "Trainer") then
			statMult *= (1 + (TowerRelics.Pacts.PactoCaos.BossTrainerBonus or 0.15))
		end
		return npcTeam(size, function()
			return level
		end, { StatMultiplier = statMult, NoPassive = not (isBoss or isElite) }, "Infinito", floor, {
			Weights = weights,
			AllowSecret = allowSecret,
			PreferAnime = biome.Anime,
			BossId = bossId,
		})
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
local buildChoicePayload

local function ensureRemote(className: string, name: string)
	local existing = Remotes:FindFirstChild(name)
	if existing then
		return existing
	end
	local inst = Instance.new(className)
	inst.Name = name
	inst.Parent = Remotes
	return inst
end

local function infiniteSlot(data, fmt: string)
	data.InfiniteRuns = data.InfiniteRuns or {}
	return data.InfiniteRuns[fmt]
end

local function buildMemberRelicMods(equippedList: { string }?, classBonus, animeBonus)
	local mods = {
		AtkMult = 1,
		DamageMult = 1,
		CritBonus = 0,
		CritMultBonus = 0,
		AccuracyBonus = 0,
		QuickClawChance = 0,
		DrainFraction = 0,
		EndTurnHeal = 0,
		FocusSash = false,
		ThornsFraction = 0,
		StatusImmune = false,
		ChoiceLock = false,
		LifeOrbRecoil = 0,
		PhoenixRevive = nil,
		LowHpDamage = 0,
	}
	for _, rId in ipairs(equippedList or {}) do
		local rDef = TowerRelics.Get(rId)
		local eff = rDef and rDef.Effect
		if eff then
			if eff.HolderAtk then mods.AtkMult *= (1 + eff.HolderAtk) end
			if eff.HolderDamage then mods.DamageMult *= (1 + eff.HolderDamage) end
			if eff.HolderCrit then mods.CritBonus += eff.HolderCrit end
			if eff.HolderAccuracy then mods.AccuracyBonus += eff.HolderAccuracy end
			if eff.HolderQuickClaw then mods.QuickClawChance = math.max(mods.QuickClawChance, eff.HolderQuickClaw) end
			if eff.HolderDrain then mods.DrainFraction += eff.HolderDrain end
			if eff.HolderEndTurnHeal then mods.EndTurnHeal += eff.HolderEndTurnHeal end
			if eff.HolderFocusSash then mods.FocusSash = true end
			if eff.HolderThorns then mods.ThornsFraction += eff.HolderThorns end
			if eff.HolderStatusImmune then mods.StatusImmune = true end
			if eff.ChoiceLock then mods.ChoiceLock = true end
			if eff.LifeOrbRecoil then mods.LifeOrbRecoil += eff.LifeOrbRecoil end
			if eff.PhoenixRevive then mods.PhoenixRevive = eff.PhoenixRevive end
		end
	end
	if classBonus then
		if classBonus.Damage then mods.DamageMult *= (1 + classBonus.Damage) end
		if classBonus.Crit then mods.CritBonus += classBonus.Crit end
	end
	if animeBonus then
		if animeBonus.Crit then mods.CritBonus += animeBonus.Crit end
		if animeBonus.CritMult then mods.CritMultBonus += animeBonus.CritMult end
		if animeBonus.LowHpDamage then mods.LowHpDamage += animeBonus.LowHpDamage end
	end
	return mods
end

local function computeInfiniteContext(data, savedRun)
	local rawMembers = {}
	local eqMap = {}
	for _, uid in ipairs(savedRun.TeamUids or {}) do
		local m = data.Collection[uid]
		if m then
			table.insert(rawMembers, m)
			local st = savedRun.Members and savedRun.Members[uid]
			eqMap[uid] = (st and st.Equipped) or {}
		end
	end
	local ctx = TowerRelics.ComputeTeamContext(rawMembers, savedRun.Relics, eqMap, savedRun.StreakFloors or 0)
	local pacts = savedRun.Pacts or {}
	if pacts.PactoSangue then
		ctx.GoldMult += TowerRelics.Pacts.PactoSangue.GoldMult or 0.50
		ctx.CandyMult += TowerRelics.Pacts.PactoSangue.CandyMult or 0.50
	end
	if pacts.PactoPressa then
		ctx.BonusTokensPerFloor += TowerRelics.Pacts.PactoPressa.BonusTokensPerFloor or 2
		ctx.PlayerSpdPenalty = TowerRelics.Pacts.PactoPressa.PlayerSpdPenalty or 0.10
	end
	if pacts.PactoCaos then
		ctx.PassiveTokenChanceBonus += TowerRelics.Pacts.PactoCaos.PassiveTokenChanceBonus or 0.15
	end
	return ctx, rawMembers
end

local function buildInfinitePlayerTeam(data, savedRun)
	local ctx, rawMembers = computeInfiniteContext(data, savedRun)
	local team = {}
	for _, m in ipairs(rawMembers) do
		local def = Characters.Get(m.CharacterId)
		local st = savedRun.Members[m.Uid] or {}
		local baseStatMult = Progression.MemberMultiplier(m)
		local perStat = Genetics.MultipliersFor(m.Genetics, m.Training)

		local cBonus = def and ctx.ClassBonuses[def.Type]
		local saiyan = ctx.SaiyanStreakBonus or 0
		local atkMult = 1 + ctx.TeamAtk + ((cBonus and cBonus.Atk) or 0) + saiyan
		local defMult = 1 + ctx.TeamDef + ((cBonus and cBonus.Def) or 0) + saiyan
		local spdMult = 1 + ctx.TeamSpd + ((cBonus and cBonus.Spd) or 0) + saiyan
		local hpMult = 1 + ctx.TeamHp + ((cBonus and cBonus.Hp) or 0) + saiyan

		local anime = def and Characters.AnimeOf(def.Id)
		local aBonus = anime and ctx.AnimeBonuses[anime]
		local rMods = buildMemberRelicMods(st.Equipped, cBonus, aBonus)
		rMods.CritBonus += ctx.TeamCrit

		perStat.Attack = (perStat.Attack or 1) * atkMult * rMods.AtkMult
		perStat.Defense = (perStat.Defense or 1) * defMult
		perStat.Speed = (perStat.Speed or 1) * spdMult * (1 - (ctx.PlayerSpdPenalty or 0))
		perStat.HP = (perStat.HP or 1) * hpMult

		local activePid = Characters.MemberPassiveId(m)
		table.insert(team, {
			Uid = m.Uid,
			CharacterId = m.CharacterId,
			Level = m.Level,
			Moves = table.clone(m.Active),
			ExtraPp = (cBonus and cBonus.ExtraPp) or 0,
			StatMultiplier = baseStatMult,
			StatMultipliers = perStat,
			Genetics = m.Genetics,
			Training = m.Training,
			Hp = st.Hp,
			Status = st.Status,
			StatusTurns = st.StatusTurns,
			Pp = st.Pp,
			PhoenixUsed = st.PhoenixUsed == true,
			Awakened = m.Awakened == true,
			PassiveId = activePid,
			NoPassive = activePid == nil,
			RelicMods = rMods,
		})
	end
	local runRelics = {
		FirstHitCritPerFloor = ctx.FirstHitCritPerFloor,
		OnKoHealTeam = ctx.AnimeBonuses.Naruto and ctx.AnimeBonuses.Naruto.OnKoHealTeam or 0,
		FallenAllyAtk = ctx.AnimeBonuses.OnePiece and ctx.AnimeBonuses.OnePiece.FallenAllyAtk or 0,
		FallenAllyAtkCap = ctx.AnimeBonuses.OnePiece and ctx.AnimeBonuses.OnePiece.Cap or 0.30,
	}
	return team, runRelics, ctx
end

local function cleanRunItems(bag): { [string]: number }
	local out = {}
	for k, v in pairs(bag or {}) do
		if typeof(v) == "number" and v > 0 then
			out[k] = math.floor(v)
		end
	end
	return out
end

local function memberRunMaxHp(data, savedRun, uid: string, ctxOpt): number
	local m = data.Collection and data.Collection[uid]
	if not m then
		return 1
	end
	local def = Characters.Get(m.CharacterId)
	local ctx = ctxOpt or select(1, computeInfiniteContext(data, savedRun))
	local baseStats = Characters.StatsAt(m.CharacterId, m.Level or 1)
	local baseMult = Progression.MemberMultiplier(m)
	local perStat = Genetics.MultipliersFor(m.Genetics, m.Training)
	local cBonus = def and ctx.ClassBonuses[def.Type]
	local saiyan = ctx.SaiyanStreakBonus or 0
	local hpMult = 1 + (ctx.TeamHp or 0) + ((cBonus and cBonus.Hp) or 0) + saiyan
	return math.max(1, math.floor(baseStats.HP * baseMult * (perStat.HP or 1) * hpMult + 0.5))
end

local function grantRunRelic(data, savedRun, relicId: string): (boolean, string?)
	local def = TowerRelics.Get(relicId)
	if not def then
		return false, nil
	end
	local holderName: string? = nil
	if def.Category == "Equip" then
		local targetUid: string? = nil
		for _, uid in ipairs(savedRun.TeamUids or {}) do
			local st = savedRun.Members and savedRun.Members[uid]
			if st then
				st.Equipped = st.Equipped or {}
				if #st.Equipped < TowerRelics.MaxEquippedPerMember then
					targetUid = uid
					break
				end
			end
		end
		if not targetUid then
			return false, nil
		end
		table.insert(savedRun.Members[targetUid].Equipped, relicId)
		local m = data.Collection and data.Collection[targetUid]
		local cDef = m and Characters.Get(m.CharacterId)
		holderName = if cDef then cDef.Name else targetUid
	end
	savedRun.Relics[relicId] = (savedRun.Relics[relicId] or 0) + 1
	return true, holderName
end

local function buildRunHudPayload(data, savedRun)
	local floor = savedRun.Floor or 1
	local biome = TowerRelics.BiomeForFloor(floor)
	local ctx = computeInfiniteContext(data, savedRun)
	local holdersByRelic: { [string]: { string } } = {}
	local equippedByUid: { [string]: { any } } = {}
	local membersSummary = {}
	for _, uid in ipairs(savedRun.TeamUids or {}) do
		local m = data.Collection[uid]
		local st = savedRun.Members and savedRun.Members[uid]
		if m and st then
			local def = Characters.Get(m.CharacterId)
			local memName = def and def.Name or m.CharacterId
			local eqDefs = {}
			for _, eqId in ipairs(st.Equipped or {}) do
				local rd = TowerRelics.Get(eqId)
				if rd then
					table.insert(eqDefs, {
						Id = rd.Id,
						Name = rd.Name,
						Desc = rd.Desc,
						ShortBuff = rd.ShortBuff or rd.Name,
						Icon = rd.Icon,
						Rarity = rd.Rarity,
					})
					holdersByRelic[eqId] = holdersByRelic[eqId] or {}
					table.insert(holdersByRelic[eqId], memName)
				end
			end
			equippedByUid[uid] = eqDefs
			local cBon = def and ctx.ClassBonuses[def.Type]
			local extraPp = (cBon and cBon.ExtraPp) or 0
			local hasLowPp = false
			if st.Pp then
				for mvId, curPp in pairs(st.Pp) do
					local mv = Moves.Get(mvId)
					local mvMax = if mv then (mv.PP + (if mv.OncePerBattle then 0 else extraPp)) else 0
					if mv and not mv.OncePerBattle and curPp < mvMax then
						hasLowPp = true
						break
					end
				end
			end
			table.insert(membersSummary, {
				Uid = uid,
				CharacterId = m.CharacterId,
				Awakened = m.Awakened == true,
				Type = def and def.Type or nil,
				Name = memName,
				Level = m.Level,
				Hp = st.Hp,
				MaxHp = memberRunMaxHp(data, savedRun, uid, ctx),
				Status = st.Status,
				HasLowPp = hasLowPp,
				Equipped = eqDefs,
			})
		end
	end
	local relicsSummary = {}
	for _, rId in ipairs(TowerRelics.Order) do
		local cnt = (savedRun.Relics and savedRun.Relics[rId]) or 0
		if cnt > 0 then
			local def = TowerRelics.Get(rId)
			if def then
				table.insert(relicsSummary, {
					Id = rId,
					Name = def.Name,
					Desc = def.Desc,
					Category = def.Category,
					Rarity = def.Rarity,
					Icon = def.Icon,
					Count = cnt,
					Holders = holdersByRelic[rId],
				})
			end
		end
	end
	local activeSynergies = {}
	for cls, _ in pairs(ctx.ClassBonuses) do
		table.insert(activeSynergies, cls .. " (" .. (ctx.ClassCounts[cls] or 0) .. ")")
	end
	for ani, _ in pairs(ctx.AnimeBonuses) do
		table.insert(activeSynergies, ani .. " (" .. (ctx.AnimeCounts[ani] or 0) .. ")")
	end
	local activePacts = {}
	for _, pId in ipairs(TowerRelics.PactOrder) do
		if savedRun.Pacts and savedRun.Pacts[pId] then
			local pDef = TowerRelics.Pacts[pId]
			if pDef then
				table.insert(activePacts, { Id = pDef.Id, Name = pDef.Name, Desc = pDef.Desc, Icon = pDef.Icon })
			end
		end
	end
	local modifiers = {}
	local function addPctMod(label: string, val: number?)
		if val and math.abs(val) >= 0.005 then
			local pct = math.floor(val * 100 + (if val >= 0 then 0.5 else -0.5))
			local sign = if pct > 0 then "+" else ""
			table.insert(modifiers, string.format("%s %s%d%%", label, sign, pct))
		end
	end
	addPctMod("ATQ", ctx.TeamAtk)
	addPctMod("DEF", ctx.TeamDef)
	addPctMod("VEL", ctx.TeamSpd)
	addPctMod("HP", ctx.TeamHp)
	addPctMod("CRIT", ctx.TeamCrit)
	addPctMod("CURA/ANDAR", ctx.FloorHealBonus)
	if ctx.FirstHitCritPerFloor then
		table.insert(modifiers, "1\u{ba} Golpe Cr\u{ed}tico")
	end
	if (ctx.SaiyanStreakBonus or 0) > 0 then
		addPctMod("KI SAIYAJIN", ctx.SaiyanStreakBonus)
	end
	addPctMod("GOLD", ctx.GoldMult)
	addPctMod("DOCES", ctx.CandyMult)
	addPctMod("XP", ctx.XpMult)
	if (ctx.BonusTokensPerFloor or 0) > 0 then
		table.insert(modifiers, string.format("+%d Ficha/andar", ctx.BonusTokensPerFloor))
	end
	addPctMod("PASSIVA", ctx.PassiveTokenChanceBonus)
	for _, syn in ipairs(activeSynergies) do
		table.insert(modifiers, syn)
	end
	return {
		Format = savedRun.Format,
		Floor = floor,
		FloorKind = Tower.FloorKind(floor),
		IsElite = savedRun.NextElite == true,
		CurseFloors = savedRun.CurseFloors or 0,
		BiomeName = biome.Name,
		BiomeIcon = biome.Icon,
		Tokens = savedRun.Tokens or 0,
		Relics = relicsSummary,
		Pacts = {},
		RunItems = {},
		Modifiers = modifiers,
		Members = membersSummary,
		EquippedByUid = equippedByUid,
		Synergies = activeSynergies,
		StreakFloors = savedRun.StreakFloors or 0,
		BagLoot = savedRun.BagLoot,
	}
end

buildChoicePayload = function(data, savedRun)
	local pc = savedRun.PendingChoice
	local hud = buildRunHudPayload(data, savedRun)
	local offers = {}
	for _, rId in ipairs((pc and pc.Offers) or {}) do
		local def = TowerRelics.Get(rId)
		if def then
			table.insert(offers, {
				Id = def.Id,
				Name = def.Name,
				Desc = def.Desc,
				Category = def.Category,
				CategoryLabel = TowerRelics.CategoryLabel[def.Category] or def.Category,
				Rarity = def.Rarity,
				RarityName = TowerRelics.RarityName[def.Rarity] or def.Rarity,
				Icon = def.Icon,
				CurrentStacks = (savedRun.Relics and savedRun.Relics[rId]) or 0,
				MaxStacks = def.MaxStacks or 1,
			})
		end
	end
	local rerollCost = if (pc and (pc.FreeRerolls or 0) > 0)
		then 0
		else (TowerRelics.PaidRerollBaseTokens + ((pc and pc.PaidRerolls) or 0) * TowerRelics.PaidRerollStepTokens)
	return {
		Mode = "Choice",
		Format = savedRun.Format,
		ClearedFloor = pc and pc.ClearedFloor or (savedRun.Floor - 1),
		NextFloor = savedRun.Floor,
		AfterBoss = pc and pc.AfterBoss == true,
		Picked = pc and pc.Picked == true,
		PickedRelicId = pc and pc.PickedRelicId,
		FreeRerolls = pc and pc.FreeRerolls or 0,
		RerollCost = rerollCost,
		Offers = offers,
		Shop = TowerRelics.ShopItems,
		NextElite = savedRun.NextElite == true,
		Pacts = TowerRelics.PactOrder,
		ActivePacts = table.clone(savedRun.Pacts or {}),
		Run = hud,
	}
end

local function buildEventPayload(data, savedRun)
	local pe = savedRun.PendingEvent
	local eDef = pe and TowerRelics.Events[pe.EventId]
	local offerDef = pe and pe.OfferRelicId and TowerRelics.Get(pe.OfferRelicId)
	local upgradeables = {}
	if pe and pe.EventId == "AltarMisterioso" then
		for rId, cnt in pairs(savedRun.Relics or {}) do
			local rd = cnt > 0 and TowerRelics.Get(rId)
			if rd and rd.Category ~= "Equip" and TowerRelics.NextRarity(rd.Rarity) ~= nil then
				table.insert(upgradeables, { Id = rd.Id, Name = rd.Name, Rarity = rd.Rarity, NextRarity = TowerRelics.NextRarity(rd.Rarity) })
			end
		end
	end
	return {
		Mode = "Event",
		Format = savedRun.Format,
		Floor = savedRun.Floor,
		Event = eDef,
		OfferRelic = if offerDef then { Id = offerDef.Id, Name = offerDef.Name, Desc = offerDef.Desc, Rarity = offerDef.Rarity, Icon = offerDef.Icon } else nil,
		Upgradeables = upgradeables,
		Tokens = savedRun.Tokens or 0,
		Run = buildRunHudPayload(data, savedRun),
	}
end

local function maybeRollPendingEvent(savedRun)
	local floor = savedRun.Floor or 1
	if floor < TowerRelics.EventMinFloor or Tower.IsChoiceFloor(floor) or Tower.IsBossFloor(floor) then
		return
	end
	local gap = floor - (savedRun.LastEventFloor or 0)
	if gap < TowerRelics.EventMinGap then
		return
	end
	if gap < TowerRelics.EventGuaranteedGap and rng:NextNumber() >= 0.45 then
		return
	end

	local eqMap = {}
	for uid, st in pairs(savedRun.Members or {}) do
		eqMap[uid] = st.Equipped or {}
	end
	local allowEq = TowerRelics.HasFreeEquipSlot(savedRun.TeamUids, eqMap)
	local rareOffer = TowerRelics.RollOneByRarity("Rara", savedRun.Relics, eqMap, rng, allowEq)
	local hasUpgradeable = false
	for rId, cnt in pairs(savedRun.Relics or {}) do
		local rd = cnt > 0 and TowerRelics.Get(rId)
		if rd and rd.Category ~= "Equip" and TowerRelics.NextRarity(rd.Rarity) ~= nil then
			hasUpgradeable = true
			break
		end
	end

	local candidates = { "FonteSagrada", "BauMisterioso" }
	if rareOffer then
		table.insert(candidates, "MercadorAmbulante")
	end
	if hasUpgradeable then
		table.insert(candidates, "AltarMisterioso")
	end
	local pickedId = candidates[rng:NextInteger(1, #candidates)]
	savedRun.LastEventFloor = floor
	savedRun.PendingEvent = {
		EventId = pickedId,
		Floor = floor,
		OfferRelicId = if pickedId == "MercadorAmbulante" then rareOffer else nil,
	}
end

local function deliverInfiniteBagLoot(player: Player, data, savedRun, reason: string)
	local loot = savedRun and savedRun.BagLoot
	if not loot then
		return {}, {}
	end
	local summary = {}
	local summaryItems = {}
	if (loot.Gold or 0) > 0 then
		data.Gold += loot.Gold
		table.insert(summary, "+" .. loot.Gold .. " Gold")
		table.insert(summaryItems, { Icon = "coin", Label = "+" .. loot.Gold .. " Gold", Tone = "gold" })
	end
	for itemId, qty in pairs(loot.Items or {}) do
		if qty > 0 then
			local added = 0
			for _ = 1, qty do
				if addItem(data, itemId, 1) then
					added += 1
				end
			end
			local it = Items.Get(itemId)
			local itName = (it and it.Name) or itemId
			if added > 0 then
				local suffix = if added < qty then string.format(" (%d n\u{e3}o coube)", qty - added) else ""
				local txt = "+" .. added .. "x " .. itName .. suffix
				table.insert(summary, txt)
				table.insert(summaryItems, { Icon = RewardPopupService.IconForItem(itemId), Label = txt, Tone = RewardPopupService.ToneForItem(itemId) })
			elseif qty > 0 then
				local txt = "Mochila cheia: " .. qty .. "x " .. itName
				table.insert(summary, txt)
				table.insert(summaryItems, { Icon = RewardPopupService.IconForItem(itemId), Label = txt, Tone = "red" })
			end
		end
	end
	for matId, qty in pairs(loot.Materials or {}) do
		if qty > 0 then
			local added = AwakeningService.AddMaterial(data, matId, qty)
			if added > 0 then
				local mat = Awakening.GetMaterial(matId)
				local txt = "+" .. added .. "x " .. (mat and mat.Name or matId)
				table.insert(summary, txt)
				table.insert(summaryItems, { Icon = RewardPopupService.IconForMaterial(matId), Label = txt, Tone = RewardPopupService.ToneForMaterial(matId) })
			end
		end
	end
	if (loot.PassiveTokens or 0) > 0 then
		local added = PassiveRerollService.AddTokens(data, loot.PassiveTokens)
		if added > 0 then
			local txt = "+" .. added .. " Token(s) de Passiva"
			table.insert(summary, txt)
			table.insert(summaryItems, { Icon = "sparkle", Label = txt, Tone = "epico" })
		end
	end
	if (loot.ShinyTokens or 0) > 0 then
		local added = ShinyTransferService.AddTokens(data, loot.ShinyTokens)
		if added > 0 then
			local txt = "+" .. added .. " Token(s) Shiny"
			table.insert(summary, txt)
			table.insert(summaryItems, { Icon = "sparkle", Label = txt, Tone = "lendario" })
		end
	end
	data.InfiniteRuns = data.InfiniteRuns or {}
	data.InfiniteRuns[savedRun.Format] = nil
	player:SetAttribute("LiveGold", data.Gold or 0)
	PlayerDataService.MarkChanged(player)
	task.spawn(PlayerDataService.SaveNow, player)
	return summary, summaryItems
end

local function createInfiniteRun(data, fmt: string)
	local teamUids = {}
	local members = {}
	local lvlSum = 0
	for _, uid in ipairs(data.Team or {}) do
		local m = data.Collection[uid]
		if m then
			table.insert(teamUids, uid)
			lvlSum += (m.Level or 1)
			members[uid] = {
				Hp = nil, -- nil = HP cheio
				Status = nil,
				StatusTurns = 0,
				Pp = nil,
				Equipped = {},
				PhoenixUsed = false,
			}
		end
	end
	local avg = if #teamUids > 0 then math.max(1, math.floor(lvlSum / #teamUids + 0.5)) else 5
	local savedRun = {
		Format = fmt,
		Floor = 1,
		AvgStartLevel = avg,
		TeamUids = teamUids,
		Members = members,
		Relics = {},
		Tokens = 0,
		RunItems = {},
		StreakFloors = 0,
		BagLoot = {
			Gold = 0,
			Items = {},
			Materials = {},
			PassiveTokens = 0,
			ShinyTokens = 0,
			FloorsCleared = 0,
		},
		Pacts = {},
		NextElite = false,
		CurseFloors = 0,
		LastEventFloor = 0,
		PendingEvent = nil,
		PendingChoice = nil,
	}
	data.InfiniteRuns = data.InfiniteRuns or {}
	data.InfiniteRuns[fmt] = savedRun
	return savedRun
end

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
	local popItems = {}
	local gold = eventGold(mode.Reward.Gold, lines, player)
	data.Gold += gold
	table.insert(lines, "Torre " .. run.Format .. " " .. mode.Name .. " conclu\u{ed}da! +" .. gold .. " gold.")
	table.insert(popItems, { Icon = "coin", Label = "+" .. gold .. " Gold", Tone = "gold" })
	for _, itemId in ipairs(mode.Reward.Items) do
		local it = Items.Get(itemId)
		if addItem(data, itemId, 1) then
			table.insert(lines, "Recebeu " .. it.Name .. ".")
			table.insert(popItems, { Icon = RewardPopupService.IconForItem(itemId), Label = "+1 " .. it.Name, Tone = RewardPopupService.ToneForItem(itemId) })
		else
			table.insert(lines, "Mochila cheia: " .. it.Name .. " ficou de fora.")
		end
	end
	local firstHardToday = false
	if mode.Reward.DailyGems then
		if tSlot.LastHardRewardDay ~= today() then
			tSlot.LastHardRewardDay = today()
			firstHardToday = true
			data.Gems += mode.Reward.DailyGems
			table.insert(lines, "+" .. mode.Reward.DailyGems .. " gemas (limite di\u{e1}rio " .. run.Format .. ").")
			table.insert(popItems, { Icon = "gem", Label = "+" .. mode.Reward.DailyGems .. " Gemas", Tone = "epico", Tag = "DI\u{c1}RIO" })
		else
			table.insert(lines, "As gemas do Dif\u{ed}cil (" .. run.Format .. ") j\u{e1} foram recebidas hoje.")
		end
	end
	-- Drops de Materiais de Despertar (Essencias de Classe + Nucleo do Despertar no Dificil)
	local dropCfg = Awakening.Drops.Tower[run.Mode]
	if dropCfg then
		if dropCfg.EssenceChance and rng:NextNumber() < dropCfg.EssenceChance then
			local essId = randomEssenceId(nil)
			local qty = dropCfg.EssenceQty or 1
			grantMaterial(data, essId, qty, lines)
			local mat = Awakening.GetMaterial(essId)
			table.insert(popItems, { Icon = RewardPopupService.IconForMaterial(essId), Label = "+" .. qty .. " " .. (mat and mat.Name or essId), Tone = "teal" })
		end
		if dropCfg.ExtraEssenceChance and rng:NextNumber() < dropCfg.ExtraEssenceChance then
			local essId = randomEssenceId(nil)
			grantMaterial(data, essId, 1, lines)
			local mat = Awakening.GetMaterial(essId)
			table.insert(popItems, { Icon = RewardPopupService.IconForMaterial(essId), Label = "+1 " .. (mat and mat.Name or essId), Tone = "teal" })
		end
		if dropCfg.DailyGuaranteedCore and firstHardToday then
			grantMaterial(data, "NucleoDespertar", 1, lines)
			local mat = Awakening.GetMaterial("NucleoDespertar")
			table.insert(popItems, { Icon = RewardPopupService.IconForMaterial("NucleoDespertar"), Label = "+1 " .. (mat and mat.Name or "N\u{fa}cleo do Despertar"), Tone = RewardPopupService.ToneForMaterial("NucleoDespertar"), Tag = "DI\u{c1}RIO" })
		elseif dropCfg.CoreChance and dropCfg.CoreChance > 0 and rng:NextNumber() < dropCfg.CoreChance then
			grantMaterial(data, "NucleoDespertar", 1, lines)
			local mat = Awakening.GetMaterial("NucleoDespertar")
			table.insert(popItems, { Icon = RewardPopupService.IconForMaterial("NucleoDespertar"), Label = "+1 " .. (mat and mat.Name or "N\u{fa}cleo do Despertar"), Tone = RewardPopupService.ToneForMaterial("NucleoDespertar") })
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
			table.insert(popItems, { Icon = "star", Label = "+" .. added .. " Token Passiva", Tone = "epico" })
		end
	end
	local sub = "Torre " .. mode.Name .. " (" .. run.Format .. ")"
	local nextMode = Tower.NextMode(run.Mode)
	if nextMode and Tower.Index(nextMode) > Tower.Index(tSlot.Unlocked) then
		tSlot.Unlocked = nextMode
		table.insert(lines, "Modo " .. Tower.Modes[nextMode].Name .. " (" .. run.Format .. ") desbloqueado!")
		sub = "Modo " .. Tower.Modes[nextMode].Name .. " (" .. run.Format .. ") desbloqueado!"
	end
	local modeXp = AccountLevel.XpSources.TowerModeComplete[run.Mode] or 0
	if modeXp > 0 then
		AccountLevelService.AddXp(player, modeXp, "Torre " .. mode.Name, true)
		table.insert(popItems, { Icon = "sparkle", Label = "+" .. modeXp .. " XP Conta", Tone = "blue" })
	end
	run.CompletionPopup = {
		Title = "TORRE " .. string.upper(mode.Name) .. " CONCLU\u{cd}DA!",
		Subtitle = sub,
		Accent = "gold",
		Items = popItems,
	}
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

	local popItems = {}
	local badgeIcon = "insignia_" .. string.lower(gym.Anime or "")
	if firstBadge then
		table.insert(lines, gym.Name .. " vencido! Voc\u{ea} conquistou a " .. gym.BadgeName .. "!")
		table.insert(popItems, { Icon = badgeIcon, Label = gym.BadgeName, Tone = "lendario", Tag = "INS\u{cd}GNIA" })
		if unlockedNewBanner then
			table.insert(lines, "Banner de " .. gym.AnimeName .. " desbloqueado no Portal de Invoca\u{e7}\u{e3}o!")
		end
		local gold = eventGold(gym.FirstReward.Gold or 0, lines, player)
		if gold > 0 then
			data.Gold += gold
			table.insert(popItems, { Icon = "coin", Label = "+" .. gold .. " Gold", Tone = "gold" })
		end
		local gems = gym.FirstReward.Gems or 0
		if gems > 0 then
			data.Gems += gems
			table.insert(popItems, { Icon = "gem", Label = "+" .. gems .. " Gemas", Tone = "epico" })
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
					table.insert(popItems, { Icon = RewardPopupService.IconForItem(itemId), Label = "+1 " .. itemDef.Name, Tone = RewardPopupService.ToneForItem(itemId) })
				else
					table.insert(lines, "Mochila cheia: " .. itemDef.Name .. " ficou de fora.")
				end
			end
		end
		table.insert(lines, "Recompensa do Gin\u{e1}sio: " .. table.concat(rewardParts, ", ") .. "!")
	else
		local gold = eventGold(gym.RepeatReward.Gold or 0, lines, player)
		if gold > 0 then
			data.Gold += gold
			table.insert(popItems, { Icon = "coin", Label = "+" .. gold .. " Gold", Tone = "gold" })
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
		local fQty = gymDrop.FirstFragmentQty or 2
		local eQty = gymDrop.FirstEssenceQty or 2
		grantMaterial(data, fragId, fQty, lines)
		grantMaterial(data, essId, eQty, lines)
		local fMat, eMat = Awakening.GetMaterial(fragId), Awakening.GetMaterial(essId)
		table.insert(popItems, { Icon = RewardPopupService.IconForMaterial(fragId), Label = "+" .. fQty .. " " .. (fMat and fMat.Name or fragId), Tone = "epico" })
		table.insert(popItems, { Icon = RewardPopupService.IconForMaterial(essId), Label = "+" .. eQty .. " " .. (eMat and eMat.Name or essId), Tone = "teal" })
	else
		local fQty = gymDrop.RepeatFragmentQty or 1
		grantMaterial(data, fragId, fQty, lines)
		local fMat = Awakening.GetMaterial(fragId)
		table.insert(popItems, { Icon = RewardPopupService.IconForMaterial(fragId), Label = "+" .. fQty .. " " .. (fMat and fMat.Name or fragId), Tone = "epico" })
		if rng:NextNumber() < (gymDrop.RepeatEssenceChance or 0.60) then
			grantMaterial(data, essId, 1, lines)
			local eMat = Awakening.GetMaterial(essId)
			table.insert(popItems, { Icon = RewardPopupService.IconForMaterial(essId), Label = "+1 " .. (eMat and eMat.Name or essId), Tone = "teal" })
		end
	end
	AccountLevelService.AddXp(player, AccountLevel.XpSources.GymWin, gym.Name, true)
	AnalyticsHelper.LogCustom(player, "GymWin", 1)
	table.insert(popItems, { Icon = "sparkle", Label = "+" .. AccountLevel.XpSources.GymWin .. " XP Conta", Tone = "blue" })
	run.CompletionPopup = {
		Title = string.upper(gym.Name) .. " VENCIDO!",
		Subtitle = if unlockedNewBanner then ("Banner de " .. gym.AnimeName .. " desbloqueado no Portal!") else ("Formato " .. run.Format),
		Accent = "gold",
		Items = popItems,
	}
end

local function extractActiveUids(battle): { string }?
	if not battle or not battle.Sides or not battle.Sides.Player then
		return nil
	end
	local pSide = battle.Sides.Player
	local activeSlots = pSide.ActiveSlots or (if pSide.Active then { pSide.Active } else {})
	local uids = {}
	local seen = {}
	for _, teamIdx in ipairs(activeSlots) do
		local b = pSide.Team and pSide.Team[teamIdx]
		if b and b.Hp > 0 and typeof(b.Uid) == "string" and not seen[b.Uid] then
			seen[b.Uid] = true
			table.insert(uids, b.Uid)
		end
	end
	return if #uids > 0 then uids else nil
end

local function activeUidsToStartSlots(team, activeUids: { string }?): { number }?
	if typeof(team) ~= "table" or typeof(activeUids) ~= "table" or #activeUids == 0 then
		return nil
	end
	local slots = {}
	local used = {}
	for _, uid in ipairs(activeUids) do
		for i, entry in ipairs(team) do
			if not used[i] and entry.Uid == uid and (entry.Hp == nil or entry.Hp > 0) then
				used[i] = true
				table.insert(slots, i)
				break
			end
		end
	end
	return if #slots > 0 then slots else nil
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
			run.ActiveUids = extractActiveUids(battle)
			local nextStage = gym.Stages[run.Index + 1]
			table.insert(lines, "Luta " .. run.Index .. " de " .. total .. " vencida! Pr\u{f3}ximo: " .. nextStage.Title .. ".")
		end
		PlayerDataService.MarkChanged(player)
		return lines
	end

	-- Torre (1x1 ou 2x2)
	local mode = Tower.Modes[run.Mode]
	if run.Mode == "Infinito" then
		local savedRun = infiniteSlot(data, run.Format)
		if not savedRun then
			run.Over = true
			return lines
		end
		local floor = savedRun.Floor or run.Floor
		if result ~= "Win" then
			run.Over = true
			local summary, summaryItems = deliverInfiniteBagLoot(player, data, savedRun, result)
			run.SummaryPayload = {
				Mode = "Summary",
				Format = run.Format,
				Reason = result,
				Floor = floor,
				FloorsCleared = (savedRun.BagLoot and savedRun.BagLoot.FloorsCleared) or (floor - 1),
				BagLoot = savedRun.BagLoot,
				SummaryLines = summary,
				SummaryItems = summaryItems,
			}
			table.insert(lines, "Run (" .. run.Format .. ") encerrada no andar " .. floor .. ". Toda a Bolsa da Run foi entregue!")
			return lines
		end

		local ctx = computeInfiniteContext(data, savedRun)
		local tSlot = towerSlot(data, run.Format)
		local kind = Tower.FloorKind(floor)
		local isBoss = kind == "Boss"
		local biome = TowerRelics.BiomeForFloor(floor)
		local loot = savedRun.BagLoot

		local floorPopItems = {}
		-- XP na hora para quem participou (permitido mesmo com personagem trancado na run!)
		local friendMultInf = RetentionService.FriendMultiplier(player)
		local xpMult = (1 + (ctx.XpMult or 0)) * Retention.XpMultiplier(Clock.Now()) * friendMultInf
		local enemyLvSum = 0
		for _, foe in ipairs(battle.Sides.Enemy.Team) do
			enemyLvSum += (foe.Level or 1)
		end
		local xpPerMember = math.max(12, math.floor((enemyLvSum * 6 + floor * 4) * xpMult + 0.5))
		local xpRecipients = 0
		for _, b in ipairs(battle.Sides.Player.Team) do
			if b.Uid and b.Participated then
				xpRecipients += 1
				local xpLines = ProgressionService.AddXp(player, b.Uid, xpPerMember, { AllowLockedInRun = true })
				for _, xl in ipairs(xpLines) do
					table.insert(lines, xl)
				end
			end
		end

		-- Persiste estado vivo do time da run (HP, Status, PP, PhoenixUsed); itens da loja sao usados na compra
		local anyFainted = false
		for _, b in ipairs(battle.Sides.Player.Team) do
			if b.Uid and savedRun.Members[b.Uid] then
				local st = savedRun.Members[b.Uid]
				local ppMap = {}
				for _, mv in ipairs(b.Moves or {}) do
					ppMap[mv.Id] = mv.Pp
				end
				st.Pp = ppMap
				st.Status = b.Status
				st.StatusTurns = b.StatusTurns or 0
				st.PhoenixUsed = b.PhoenixUsed == true
				if b.Hp <= 0 then
					st.Hp = 0
					anyFainted = true
				elseif b.Hp >= b.MaxHp then
					st.Hp = nil
				else
					st.Hp = b.Hp
				end
			end
		end
		savedRun.ActiveUids = extractActiveUids(battle)
		savedRun.RunItems = {}
		savedRun.StreakFloors = if anyFainted then 0 else ((savedRun.StreakFloors or 0) + 1)

		-- Sem cura automatica entre andares (nem apos Chefe): HP, PP e status persistem toda a run;
		-- cura apenas via Loja de Fichas, Fonte Sagrada ou Reliquia Amuleto Vital.
		local healFrac = (Tower.Modes.Infinito.HealBetweenFloors or 0) + (ctx.FloorHealBonus or 0)
		if healFrac > 0 then
			for _, b in ipairs(battle.Sides.Player.Team) do
				if b.Uid and savedRun.Members[b.Uid] and b.Hp > 0 and b.Hp < b.MaxHp then
					local st = savedRun.Members[b.Uid]
					local nh = math.min(b.MaxHp, b.Hp + math.max(1, math.floor(b.MaxHp * healFrac + 0.5)))
					st.Hp = if nh >= b.MaxHp then nil else nh
				end
			end
		end

		-- Recordes
		loot.FloorsCleared = (loot.FloorsCleared or 0) + 1
		local isNewRecord = false
		if floor > (tSlot.BestInfiniteFloor or 0) then
			tSlot.BestInfiniteFloor = floor
			isNewRecord = true
			table.insert(lines, "Novo recorde (" .. run.Format .. "): andar " .. floor .. ".")
		end
		submitSeason(player, floor, run.Format)
		AnalyticsHelper.LogCustom(player, "InfiniteFloor", floor)
		if GlobalAnnounceService.IsTowerMilestone(floor) then
			GlobalAnnounceService.PublishTowerMilestone(player, floor, run.Format)
		end

		-- Farm para Bolsa da Run + Fichas da Torre
		local wasElite = savedRun.NextElite == true
		savedRun.NextElite = false
		if (savedRun.CurseFloors or 0) > 0 then
			savedRun.CurseFloors -= 1
		end
		local eliteGoldMult = if wasElite then (1 + (TowerRelics.EliteChallenge.GoldBonus or 0.50)) else 1
		local gold = eventGold(math.floor(Tower.FloorGold(floor) * (1 + (ctx.GoldMult or 0)) * eliteGoldMult + 0.5), lines, player)
		loot.Gold = (loot.Gold or 0) + gold
		local tokGain = Tower.FloorTokens(floor) + (ctx.BonusTokensPerFloor or 0) + (if wasElite then (TowerRelics.EliteChallenge.BonusTokens or 3) else 0)
		savedRun.Tokens = (savedRun.Tokens or 0) + tokGain
		table.insert(lines, string.format("Andar %d vencido! +%d Gold na Bolsa · +%d Fichas da Torre.", floor, gold, tokGain))
		table.insert(floorPopItems, { Icon = "tower_token", Label = "+" .. tokGain .. " Fichas (" .. savedRun.Tokens .. ")", ShortLabel = "+" .. tokGain, Tone = "purple", Tag = "TORRE" })
		table.insert(floorPopItems, { Icon = "coin", Label = "+" .. gold .. " Gold", ShortLabel = "+" .. gold, Tone = "gold", Tag = "BOLSA" })
		if xpRecipients > 0 then
			table.insert(floorPopItems, { Icon = "sparkle", Label = "+" .. xpPerMember .. " XP (Time)", ShortLabel = "+" .. xpPerMember .. " XP", Tone = "teal" })
		end
		if wasElite then
			local eqMapE = {}
			for uid, st in pairs(savedRun.Members or {}) do
				eqMapE[uid] = st.Equipped or {}
			end
			local allowEqE = TowerRelics.HasFreeEquipSlot(savedRun.TeamUids, eqMapE)
			local epicId = TowerRelics.RollOneByRarity("Epica", savedRun.Relics, eqMapE, rng, allowEqE)
			if epicId then
				local granted, holderName = grantRunRelic(data, savedRun, epicId)
				if granted then
					local ed = TowerRelics.Get(epicId)
					local eqTxt = if holderName then (" (equipado em " .. holderName .. ")") else ""
					table.insert(lines, "Desafio Elite vencido! Rel\u{ed}quia \u{c9}pica ganha: " .. (ed and ed.Name or epicId) .. eqTxt .. "!")
					table.insert(floorPopItems, { Icon = (ed and ed.Icon) or "star", Label = (ed and ed.Name or epicId), ShortLabel = (ed and ed.Name or epicId), Tone = "epico", Tag = "ELITE" })
				end
			end
		end

		local candyMult = 1 + (ctx.CandyMult or 0)
		local SHORT_CANDY = { DoceComum = "Doce", DoceRaro = "Doce R.", DoceEpico = "Doce \u{c9}." }
		local function addBagLootItem(itemId: string, qty: number)
			local finalQty = math.max(1, math.floor(qty * candyMult + 0.5))
			loot.Items[itemId] = (loot.Items[itemId] or 0) + finalQty
			local it = Items.Get(itemId)
			table.insert(lines, string.format("Bolsa da Run: +%dx %s!", finalQty, it and it.Name or itemId))
			table.insert(floorPopItems, {
				Icon = RewardPopupService.IconForItem(itemId),
				Label = "+" .. finalQty .. " " .. (it and it.Name or itemId),
				ShortLabel = "+" .. finalQty .. " " .. (SHORT_CANDY[itemId] or (it and it.Name or itemId)),
				Tone = RewardPopupService.ToneForItem(itemId),
				Tag = "BOLSA",
			})
		end

		if rng:NextNumber() < (Tower.Modes.Infinito.CandyFloorChance or 0.35) then
			addBagLootItem("DoceComum", 1)
		end
		if kind == "Trainer" then
			addBagLootItem("DoceComum", 1)
		end
		if Tower.IsChoiceFloor(floor) then
			addBagLootItem("DoceRaro", 1)
			local tokChance = (if floor >= 20 then 0.40 else 0.25) + (ctx.PassiveTokenChanceBonus or 0)
			if rng:NextNumber() < tokChance then
				loot.PassiveTokens = (loot.PassiveTokens or 0) + 1
				table.insert(lines, "Bolsa da Run: +1 Token de Passiva!")
				table.insert(floorPopItems, { Icon = "star", Label = "+1 Token Passiva", ShortLabel = "+1 Passiva", Tone = "epico", Tag = "BOLSA" })
			end
		end
		if isBoss then
			addBagLootItem("DoceRaro", 2)
			addBagLootItem("DoceEpico", 1)
			local pTokBoss = if floor >= 30 then 2 else 1
			loot.PassiveTokens = (loot.PassiveTokens or 0) + pTokBoss
			table.insert(lines, "Ba\u{fa} de Marco: +" .. pTokBoss .. " Token(s) de Passiva!")
			table.insert(floorPopItems, { Icon = "star", Label = "+" .. pTokBoss .. " Token Passiva", ShortLabel = "+" .. pTokBoss .. " Passiva", Tone = "epico", Tag = "CHEFE" })
			if biome.Fragment then
				local fragMat = Awakening.GetMaterial(biome.Fragment)
				if fragMat then
					loot.Materials[biome.Fragment] = (loot.Materials[biome.Fragment] or 0) + 1
					table.insert(floorPopItems, {
						Icon = RewardPopupService.IconForMaterial(biome.Fragment),
						Label = "+1 " .. fragMat.Name,
						ShortLabel = "+1 " .. fragMat.Name,
						Tone = RewardPopupService.ToneForMaterial(biome.Fragment),
						Tag = "BOLSA",
					})
				end
			end
			local essId = randomEssenceId()
			loot.Materials[essId] = (loot.Materials[essId] or 0) + 1
			local eMat = Awakening.GetMaterial(essId)
			table.insert(floorPopItems, {
				Icon = RewardPopupService.IconForMaterial(essId),
				Label = "+1 " .. (eMat and eMat.Name or essId),
				ShortLabel = "+1 " .. (eMat and eMat.Name or essId),
				Tone = RewardPopupService.ToneForMaterial(essId),
				Tag = "BOLSA",
			})
			if floor >= 20 and (floor % 30 == 0 or rng:NextNumber() < 0.10) then
				loot.ShinyTokens = (loot.ShinyTokens or 0) + 1
				table.insert(lines, "Ba\u{fa} de Marco: +1 Token Shiny!")
				table.insert(floorPopItems, { Icon = "sparkle", Label = "+1 Token Shiny", ShortLabel = "+1 Shiny", Tone = "lendario", Tag = "CHEFE" })
			end
		end
		if isNewRecord then
			table.insert(floorPopItems, { Icon = "trophy", Label = "Novo Recorde: Andar " .. floor, ShortLabel = "Recorde #" .. floor, Tone = "gold", Tag = "RECORDE" })
		end

		local infXp = AccountLevel.XpSources.TowerInfiniteBase + floor * AccountLevel.XpSources.TowerInfinitePerFloor + (if isBoss then AccountLevel.XpSources.TowerInfiniteBossBonus else 0)
		AccountLevelService.AddXp(player, infXp, "Infinito Andar " .. floor, true)
		table.insert(floorPopItems, { Icon = "star", Label = "+" .. infXp .. " XP Conta", ShortLabel = "+" .. infXp .. " Conta", Tone = "blue" })

		run.FloorPopup = {
			ToastBadge = if isBoss then ("CHEFE " .. floor) else ("ANDAR " .. floor),
			Title = if isBoss then ("CHEFE " .. floor) else ("ANDAR " .. floor),
			Accent = if isBoss then "lendario" else "purple",
			Duration = if isBoss then 3.5 else 2.5,
			Items = floorPopItems,
		}

		savedRun.Floor = floor + 1
		run.Floor = savedRun.Floor
		if Tower.IsChoiceFloor(floor) then
			local eqMap = {}
			for uid, st in pairs(savedRun.Members) do
				eqMap[uid] = st.Equipped or {}
			end
			savedRun.PendingChoice = {
				Offers = TowerRelics.RollOffers(floor, savedRun.Relics, eqMap, isBoss, rng),
				FreeRerolls = TowerRelics.FreeRerollsPerChoice,
				PaidRerolls = 0,
				Picked = false,
				AfterBoss = isBoss,
				ClearedFloor = floor,
			}
		else
			maybeRollPendingEvent(savedRun)
		end
		PlayerDataService.MarkChanged(player)
		task.spawn(PlayerDataService.SaveNow, player)
		return lines
	end

	if result ~= "Win" then
		run.Over = true
		table.insert(lines, "A corrida (" .. run.Format .. ") terminou na batalha " .. run.Index .. " de " .. mode.Battles .. ".")
		return lines
	end

	run.Index += 1
	if run.Index >= mode.Battles then
		completeMode(player, run, lines)
		run.Over = true
	else
		run.ActiveUids = extractActiveUids(battle)
		table.insert(lines, "Batalha " .. run.Index .. " de " .. mode.Battles .. " vencida.")
	end
	PlayerDataService.MarkChanged(player)
	return lines
end

startNext = function(player: Player, run)
	if runs[player] ~= run or not player.Parent then
		return
	end
	local data = PlayerDataService.Get(player)
	if not data then
		endRun(player, run, true)
		return
	end

	local team, runRelics, bagOverride, noWriteBack, noItems, towerHud, savedRun
	if run.Kind == "Tower" and run.Mode == "Infinito" then
		savedRun = infiniteSlot(data, run.Format)
		if not savedRun then
			endRun(player, run, true)
			return
		end
		if savedRun.PendingChoice then
			Remotes.TowerRunChoice:FireClient(player, buildChoicePayload(data, savedRun))
			return
		end
		if savedRun.PendingEvent then
			Remotes.TowerRunChoice:FireClient(player, buildEventPayload(data, savedRun))
			return
		end
		team, runRelics = buildInfinitePlayerTeam(data, savedRun)
		bagOverride = {}
		noItems = true
		noWriteBack = true
		towerHud = buildRunHudPayload(data, savedRun)
		if #team == 0 or aliveCountInTeam(team) == 0 then
			local summary, summaryItems = deliverInfiniteBagLoot(player, data, savedRun, "Lose")
			Remotes.TowerRunChoice:FireClient(player, {
				Mode = "Summary",
				Format = run.Format,
				Reason = "Lose",
				Floor = savedRun.Floor,
				FloorsCleared = (savedRun.BagLoot and savedRun.BagLoot.FloorsCleared) or 0,
				BagLoot = savedRun.BagLoot,
				SummaryLines = summary,
				SummaryItems = summaryItems,
			})
			endRun(player, run, true)
			return
		end
	else
		team = ProgressionService.TeamFor(player)
		if not team then
			endRun(player, run, true)
			return
		end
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
			local fl = savedRun.Floor
			local biome = TowerRelics.BiomeForFloor(fl)
			local kind = Tower.FloorKind(fl)
			local tag = if kind == "Boss" then " - CHEFE!" elseif kind == "Trainer" then " - TREINADOR" else ""
			intro = { string.format("Torre Infinito (%s) · Andar %d%s · %s (Nv. %d)", run.Format, fl, tag, biome.Name, Tower.FloorLevel(fl, savedRun.AvgStartLevel)) }
		else
			intro = { "Torre " .. mode.Name .. " (" .. run.Format .. ") - batalha " .. (run.Index + 1) .. " de " .. mode.Battles }
		end
	end

	local preferredActiveUids = if savedRun then savedRun.ActiveUids else run.ActiveUids
	local startActiveSlots = activeUidsToStartSlots(team, preferredActiveUids)

	local ok = BattleService.StartBattle(player, {
		PlayerTeam = team,
		PlayerStartActiveSlots = startActiveSlots,
		EnemyTeam = enemyTeamFor(run, savedRun),
		EnemyAI = enemyAI,
		Format = run.Format,
		Mode = "Tower",
		Bag = bagOverride,
		NoItems = noItems == true,
		NoWriteBack = noWriteBack,
		RunRelics = runRelics,
		TowerRunHud = towerHud,
		Intro = intro,
		KeepPlayer = true,
		WillReturnToPlaza = function(result)
			return result ~= "Win" or run.Over == true
		end,
		OnEnd = function(battle, result)
			return onBattleEnd(player, run, battle, result)
		end,
		EndWait = function(result)
			if run.Kind == "Tower" and run.Mode == "Infinito" and result == "Win" and not run.Over then
				return 0.45 -- abre Escolha/Evento rapidamente sem espera longa
			end
			return nil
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
				local sr = infiniteSlot(data, run.Format)
				if not sr or sr.PendingChoice or sr.PendingEvent then
					return nil -- abre Escolha/Evento sem cortina por cima
				end
				local nextFl = sr.Floor or (run.Floor + 1)
				local nextBiome = TowerRelics.BiomeForFloor(nextFl)
				local nextKind = Tower.FloorKind(nextFl)
				local nextTag = if nextKind == "Boss" then " · CHEFE" elseif nextKind == "Trainer" then " · TREINADOR" else ""
				return {
					Badge = string.format("TORRE INFINITA · %s", run.Format),
					Title = string.format("Andar %d%s", nextFl, nextTag),
					Subtitle = string.format("%s · Nv. %d", nextBiome.Name, Tower.FloorLevel(nextFl, sr.AvgStartLevel)),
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
			if run.Kind == "Tower" and run.Mode == "Infinito" then
				local sr = infiniteSlot(data, run.Format)
				if result == "Win" and not run.Over and sr then
					if run.FloorPopup then
						local fp = run.FloorPopup
						run.FloorPopup = nil
						if sr.PendingChoice or sr.PendingEvent then
							fp.TopToast = true
						end
						RewardPopupService.ShowToast(player, fp)
					end
					if sr.PendingChoice then
						Remotes.TowerRunChoice:FireClient(player, buildChoicePayload(data, sr))
						return
					end
					if sr.PendingEvent then
						Remotes.TowerRunChoice:FireClient(player, buildEventPayload(data, sr))
						return
					end
					task.wait(0.22 * (Config.TimeScale or 1))
					if runs[player] ~= run or not player.Parent then
						return
					end
					startNext(player, run)
				else
					local sp = run.SummaryPayload
					endRun(player, run, true)
					if sp then
						Remotes.TowerRunChoice:FireClient(player, sp)
					end
				end
				return
			end
			if result == "Win" and not run.Over then
				task.wait(0.28 * (Config.TimeScale or 1))
				startNext(player, run)
			else
				local cp = run.CompletionPopup
				run.CompletionPopup = nil
				endRun(player, run, result ~= "Cancelled")
				if cp then
					RewardPopupService.Show(player, cp)
				end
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
	if modeId == "Infinito" then
		local existing = infiniteSlot(data, fmt)
		if existing then
			-- Continua a run salva (ou reabre a Escolha pendente)
			local run = { Kind = "Tower", Format = fmt, Mode = "Infinito", Index = 0, Floor = existing.Floor or 1, GoldEarned = (existing.BagLoot and existing.BagLoot.Gold) or 0 }
			runs[player] = run
			menuOpen[player] = nil
			task.spawn(startNext, player, run)
			return true
		end
		-- Nova run: nenhum membro do time atual pode estar preso na maquina de treino
		local job = data.TrainingMachine and data.TrainingMachine.Job
		if typeof(job) == "table" and table.find(data.Team or {}, job.Uid) ~= nil then
			return false, "Retire seu personagem da C\u{e1}psula de Treino antes de iniciar uma run."
		end
		local team, reason = ProgressionService.TeamFor(player)
		if not team then
			return false, reason
		end
		if fmt == "2x2" and aliveCountInTeam(team) < 2 then
			return false, "Precisa de pelo menos 2 personagens vivos no time para a Torre 2x2."
		end
		createInfiniteRun(data, fmt)
		PlayerDataService.MarkChanged(player)
		task.spawn(PlayerDataService.SaveNow, player)
		local run = { Kind = "Tower", Format = fmt, Mode = "Infinito", Index = 0, Floor = 1, GoldEarned = 0 }
		runs[player] = run
		menuOpen[player] = nil
		task.spawn(startNext, player, run)
		return true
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

-- Encerra run salva do Infinito (pela Torre ou pela Escolha), entregando 100% da Bolsa da Run
function TowerService.AbandonInfiniteRun(player: Player, format: string?): (boolean, any)
	local data = PlayerDataService.Get(player)
	if not data then
		return false, "Dados ainda carregando."
	end
	local fmt = normFormat(format)
	local savedRun = infiniteSlot(data, fmt)
	if not savedRun then
		return false, "Nenhuma run ativa para encerrar."
	end
	local floor = savedRun.Floor or 1
	local cleared = (savedRun.BagLoot and savedRun.BagLoot.FloorsCleared) or math.max(0, floor - 1)
	local bagCopy = table.clone(savedRun.BagLoot or {})
	local summary, summaryItems = deliverInfiniteBagLoot(player, data, savedRun, "Abandon")
	local active = runs[player]
	if active and active.Kind == "Tower" and active.Mode == "Infinito" and active.Format == fmt then
		active.Over = true
		endRun(player, active, true)
	end
	local payload = {
		Mode = "Summary",
		Format = fmt,
		Reason = "Abandon",
		Floor = floor,
		FloorsCleared = cleared,
		BagLoot = bagCopy,
		SummaryLines = summary,
		SummaryItems = summaryItems,
	}
	return true, payload
end

-- Acoes dentro da tela de Escolha / Evento da Run
local function runActionInner(player: Player, req): (boolean, any)
	if typeof(req) ~= "table" then
		return false, "Pedido inv\u{e1}lido."
	end
	local data = PlayerDataService.Get(player)
	if not data then
		return false, "Dados ainda carregando."
	end
	local fmt = normFormat(req.Format)
	local savedRun = infiniteSlot(data, fmt)
	if not savedRun then
		return false, "Run n\u{e3}o encontrada."
	end
	local act = req.Action
	if act == "Abandon" then
		return TowerService.AbandonInfiniteRun(player, fmt)
	end
	if act == "Pause" or act == "PauseBattle" then
		local cancelledBattle = false
		if act == "PauseBattle" then
			cancelledBattle = BattleService.CancelForPause(player)
		end
		local active = runs[player]
		if active and active.Kind == "Tower" and active.Mode == "Infinito" and active.Format == fmt then
			endRun(player, active, not cancelledBattle)
		else
			if not cancelledBattle then
				BattleService.ReturnToPlaza(player)
				BattleService.RequireLeaveTrigger(player)
			end
			PlayerDataService.MarkChanged(player)
			task.spawn(PlayerDataService.SaveNow, player)
		end
		return true, { Paused = true }
	end
	if act == "ResolveEvent" then
		local pe = savedRun.PendingEvent
		if not pe then
			return false, "Nenhum evento pendente."
		end
		local accept = req.Accept == true
		local resultMsg = "Seguiu em frente sem alterar o time."
		if accept then
			if pe.EventId == "FonteSagrada" then
				local ctxF = computeInfiniteContext(data, savedRun)
				for _, uid in ipairs(savedRun.TeamUids or {}) do
					local st = savedRun.Members[uid]
					local m = data.Collection[uid]
					if st and m and (st.Hp == nil or st.Hp > 0) then
						local maxHp = memberRunMaxHp(data, savedRun, uid, ctxF)
						local cur = if st.Hp == nil then maxHp else st.Hp
						local nh = math.min(maxHp, cur + math.max(1, math.floor(maxHp * 0.40 + 0.5)))
						st.Hp = if nh >= maxHp then nil else nh
						st.Status = nil
						st.StatusTurns = 0
					end
				end
				resultMsg = "Fonte Sagrada restaurou +40% HP e curou status!"
			elseif pe.EventId == "MercadorAmbulante" then
				local cost = TowerRelics.MerchantCost or 8
				if (savedRun.Tokens or 0) < cost then
					return false, "Fichas insuficientes (" .. cost .. " necess\u{e1}rias)."
				end
				if not pe.OfferRelicId then
					return false, "Oferta indispon\u{ed}vel."
				end
				local granted, holderName = grantRunRelic(data, savedRun, pe.OfferRelicId)
				if not granted then
					return false, "Sem espa\u{e7}o livre para equipar esta Rel\u{ed}quia."
				end
				savedRun.Tokens -= cost
				local rd = TowerRelics.Get(pe.OfferRelicId)
				local eqTxt = if holderName then (" (em " .. holderName .. ")") else ""
				resultMsg = "Comprou " .. (rd and rd.Name or pe.OfferRelicId) .. eqTxt .. "!"
			elseif pe.EventId == "AltarMisterioso" then
				local sacId = req.SacrificeRelicId
				local sacDef = typeof(sacId) == "string" and TowerRelics.Get(sacId)
				local nextRar = sacDef and TowerRelics.NextRarity(sacDef.Rarity)
				if not sacDef or sacDef.Category == "Equip" or (savedRun.Relics[sacId] or 0) <= 0 or not nextRar then
					return false, "Escolha uma Rel\u{ed}quia v\u{e1}lida para trocar."
				end
				local eqMapA = {}
				for uid, st in pairs(savedRun.Members or {}) do
					eqMapA[uid] = st.Equipped or {}
				end
				local allowEqA = TowerRelics.HasFreeEquipSlot(savedRun.TeamUids, eqMapA)
				local upId = TowerRelics.RollOneByRarity(nextRar, savedRun.Relics, eqMapA, rng, allowEqA)
				if not upId then
					return false, "Nenhuma Rel\u{ed}quia superior dispon\u{ed}vel."
				end
				local granted, holderName = grantRunRelic(data, savedRun, upId)
				if not granted then
					return false, "Sem espa\u{e7}o livre para a Rel\u{ed}quia superior."
				end
				savedRun.Relics[sacId] -= 1
				if savedRun.Relics[sacId] <= 0 then
					savedRun.Relics[sacId] = nil
				end
				savedRun.CurseFloors = (savedRun.CurseFloors or 0) + 3
				local upDef = TowerRelics.Get(upId)
				local eqTxt = if holderName then (" (em " .. holderName .. ")") else ""
				resultMsg = "Trocou por " .. (upDef and upDef.Name or upId) .. eqTxt .. " (Maldi\u{e7}\u{e3}o +10% por 3 andares)!"
			elseif pe.EventId == "BauMisterioso" then
				local loot = savedRun.BagLoot
				local roll = rng:NextInteger(1, 3)
				local chestItems = {}
				if roll == 1 then
					local g = 450 + (savedRun.Floor or 1) * 20
					loot.Gold = (loot.Gold or 0) + g
					resultMsg = "Ba\u{fa} Misterioso: +" .. g .. " Gold na Bolsa!"
					table.insert(chestItems, { Icon = "coin", Label = "+" .. g .. " Gold", ShortLabel = "+" .. g .. " Gold", Tone = "gold", Tag = "BOLSA" })
				elseif roll == 2 then
					loot.Items.DoceRaro = (loot.Items.DoceRaro or 0) + 2
					resultMsg = "Ba\u{fa} Misterioso: +2 Doces Raros na Bolsa!"
					table.insert(chestItems, { Icon = "doce_raro", Label = "+2 Doces Raros", ShortLabel = "+2 Doces R.", Tone = "raro", Tag = "BOLSA" })
				else
					savedRun.Tokens = (savedRun.Tokens or 0) + 5
					resultMsg = "Ba\u{fa} Misterioso: +5 Fichas da Torre!"
					table.insert(chestItems, { Icon = "tower_token", Label = "+5 Fichas (" .. savedRun.Tokens .. ")", ShortLabel = "+5 Fichas", Tone = "purple", Tag = "TORRE" })
				end
				savedRun._ChestPopup = {
					ToastBadge = "BA\u{da}",
					Title = "BA\u{da} MISTERIOSO",
					Accent = "gold",
					Duration = 2.6,
					Items = chestItems,
				}
			end
		end
		local chestPopup = savedRun._ChestPopup
		savedRun._ChestPopup = nil
		savedRun.PendingEvent = nil
		PlayerDataService.MarkChanged(player)
		task.spawn(PlayerDataService.SaveNow, player)
		local run = runs[player]
		if not run or run.Kind ~= "Tower" or run.Mode ~= "Infinito" or run.Format ~= fmt then
			run = { Kind = "Tower", Format = fmt, Mode = "Infinito", Index = 0, Floor = savedRun.Floor, GoldEarned = (savedRun.BagLoot and savedRun.BagLoot.Gold) or 0 }
			runs[player] = run
		end
		task.spawn(function()
			if chestPopup then
				RewardPopupService.ShowToast(player, chestPopup)
			end
			startNext(player, run)
		end)
		return true, { Continued = true, Message = if chestPopup then nil else resultMsg }
	end
	local pc = savedRun.PendingChoice
	if not pc then
		return false, "Nenhuma escolha pendente."
	end

	if act == "PickRelic" then
		if pc.Picked then
			return false, "Voc\u{ea} j\u{e1} escolheu uma Rel\u{ed}quia neste andar."
		end
		local rId = req.RelicId
		if typeof(rId) ~= "string" or table.find(pc.Offers or {}, rId) == nil then
			return false, "Rel\u{ed}quia n\u{e3}o est\u{e1} nas op\u{e7}\u{f5}es."
		end
		local def = TowerRelics.Get(rId)
		if not def then
			return false, "Rel\u{ed}quia inv\u{e1}lida."
		end
		if def.Category == "Equip" then
			local targetUid = req.TargetUid
			local st = typeof(targetUid) == "string" and savedRun.Members[targetUid]
			if not st then
				return false, "Escolha o personagem que vai equipar este item."
			end
			st.Equipped = st.Equipped or {}
			if #st.Equipped >= TowerRelics.MaxEquippedPerMember then
				return false, "Este personagem j\u{e1} est\u{e1} com " .. TowerRelics.MaxEquippedPerMember .. " itens equipados."
			end
			table.insert(st.Equipped, rId)
		end
		savedRun.Relics[rId] = (savedRun.Relics[rId] or 0) + 1
		pc.Picked = true
		pc.PickedRelicId = rId
		PlayerDataService.MarkChanged(player)
		task.spawn(PlayerDataService.SaveNow, player)
		return true, buildChoicePayload(data, savedRun)

	elseif act == "Reroll" then
		if pc.Picked then
			return false, "Voc\u{ea} j\u{e1} escolheu sua Rel\u{ed}quia."
		end
		if (pc.FreeRerolls or 0) > 0 then
			pc.FreeRerolls -= 1
		else
			local cost = TowerRelics.PaidRerollBaseTokens + (pc.PaidRerolls or 0) * TowerRelics.PaidRerollStepTokens
			if (savedRun.Tokens or 0) < cost then
				return false, "Fichas da Torre insuficientes (" .. cost .. " necess\u{e1}rias)."
			end
			savedRun.Tokens -= cost
			pc.PaidRerolls = (pc.PaidRerolls or 0) + 1
		end
		local eqMap = {}
		for uid, st in pairs(savedRun.Members) do
			eqMap[uid] = st.Equipped or {}
		end
		pc.Offers = TowerRelics.RollOffers(pc.ClearedFloor or savedRun.Floor, savedRun.Relics, eqMap, pc.AfterBoss == true, rng)
		PlayerDataService.MarkChanged(player)
		return true, buildChoicePayload(data, savedRun)

	elseif act == "BuyShop" then
		local shopDef = typeof(req.ShopId) == "string" and TowerRelics.ShopById[req.ShopId]
		if not shopDef then
			return false, "Item da loja inv\u{e1}lido."
		end
		if (savedRun.Tokens or 0) < shopDef.Cost then
			return false, "Fichas insuficientes (" .. shopDef.Cost .. " necess\u{e1}rias)."
		end
		local ctxU = computeInfiniteContext(data, savedRun)
		local shopMsg = shopDef.Name .. " usado!"

		if shopDef.Kind == "HealTeamPct" then
			local frac = shopDef.Fraction or 0.30
			local healedCount = 0
			for _, uid in ipairs(savedRun.TeamUids or {}) do
				local st = savedRun.Members and savedRun.Members[uid]
				local m = data.Collection and data.Collection[uid]
				if st and m then
					local maxHp = memberRunMaxHp(data, savedRun, uid, ctxU)
					local cur = if st.Hp == nil then maxHp else st.Hp
					if cur > 0 and cur < maxHp then
						local nh = math.min(maxHp, cur + math.max(1, math.floor(maxHp * frac + 0.5)))
						st.Hp = if nh >= maxHp then nil else nh
						healedCount += 1
					end
				end
			end
			if healedCount == 0 then
				return false, "Nenhum aliado vivo precisava de cura."
			end
			shopMsg = string.format("Elixir do Time: +%d%% HP em %d aliado(s)!", math.floor(frac * 100 + 0.5), healedCount)
		else
			local targetUid = req.TargetUid
			local st = typeof(targetUid) == "string" and savedRun.Members and savedRun.Members[targetUid]
			local m = typeof(targetUid) == "string" and data.Collection and data.Collection[targetUid]
			if not st or not m then
				return false, "Escolha qual aliado vai receber " .. shopDef.Name .. "."
			end
			local cDef = Characters.Get(m.CharacterId)
			local memName = (cDef and cDef.Name) or m.CharacterId
			local maxHp = memberRunMaxHp(data, savedRun, targetUid, ctxU)
			local cBon = cDef and ctxU.ClassBonuses[cDef.Type]
			local extraPp = (cBon and cBon.ExtraPp) or 0

			if shopDef.Kind == "HealPct" then
				local cur = if st.Hp == nil then maxHp else st.Hp
				if cur <= 0 then
					return false, memName .. " est\u{e1} desmaiado (use Reviver)."
				end
				if cur >= maxHp then
					return false, memName .. " j\u{e1} est\u{e1} com HP cheio."
				end
				local addHp = math.max(1, math.floor(maxHp * (shopDef.Fraction or 0.50) + 0.5))
				local nh = math.min(maxHp, cur + addHp)
				st.Hp = if nh >= maxHp then nil else nh
				shopMsg = string.format("%s recuperou +%d HP!", memName, nh - cur)
			elseif shopDef.Kind == "CureStatus" then
				if not st.Status then
					return false, memName .. " n\u{e3}o tem status negativo."
				end
				st.Status = nil
				st.StatusTurns = 0
				shopMsg = memName .. " foi curado do status negativo!"
			elseif shopDef.Kind == "Revive" then
				if st.Hp == nil or st.Hp > 0 then
					return false, memName .. " n\u{e3}o est\u{e1} desmaiado."
				end
				local nh = math.max(1, math.floor(maxHp * (shopDef.Fraction or 0.50) + 0.5))
				st.Hp = if nh >= maxHp then nil else nh
				st.Status = nil
				st.StatusTurns = 0
				shopMsg = string.format("%s reviveu com %d/%d HP!", memName, nh, maxHp)
			elseif shopDef.Kind == "RestorePP" then
				if not st.Pp then
					return false, memName .. " j\u{e1} est\u{e1} com PP cheio."
				end
				local restored = false
				for mvId, curPp in pairs(st.Pp) do
					local mv = Moves.Get(mvId)
					local mvMax = if mv then (mv.PP + (if mv.OncePerBattle then 0 else extraPp)) else 0
					if mv and not mv.OncePerBattle and curPp < mvMax then
						st.Pp[mvId] = math.min(mvMax, curPp + (shopDef.Amount or 10))
						restored = true
					end
				end
				if not restored then
					return false, "Nenhum golpe de " .. memName .. " precisava de PP."
				end
				shopMsg = memName .. " recuperou +" .. tostring(shopDef.Amount or 10) .. " PP!"
			elseif shopDef.Kind == "FullRestore" then
				local cur = if st.Hp == nil then maxHp else st.Hp
				if cur <= 0 then
					return false, memName .. " est\u{e1} desmaiado (use Reviver)."
				end
				local needsPp = false
				if st.Pp then
					for mvId, curPp in pairs(st.Pp) do
						local mv = Moves.Get(mvId)
						local mvMax = if mv then (mv.PP + (if mv.OncePerBattle then 0 else extraPp)) else 0
						if mv and not mv.OncePerBattle and curPp < mvMax then
							needsPp = true
							break
						end
					end
				end
				if cur >= maxHp and not st.Status and not needsPp then
					return false, memName .. " j\u{e1} est\u{e1} 100% restaurado."
				end
				st.Hp = nil
				st.Status = nil
				st.StatusTurns = 0
				st.Pp = nil
				shopMsg = memName .. " foi restaurado 100% (HP, Status e PP)!"
			else
				return false, "Tipo de item da loja desconhecido."
			end
		end

		savedRun.Tokens -= shopDef.Cost
		PlayerDataService.MarkChanged(player)
		local payload = buildChoicePayload(data, savedRun)
		payload.ShopMessage = shopMsg
		return true, payload

	elseif act == "UseRunItem" then
		return false, "Os itens da Loja de Fichas agora s\u{e3}o usados automaticamente na compra."

	elseif act == "SwapOrder" then
		local idxA = tonumber(req.IndexA)
		local idxB = tonumber(req.IndexB)
		local list = savedRun.TeamUids or {}
		if not idxA or not idxB or idxA < 1 or idxB < 1 or idxA > #list or idxB > #list or idxA == idxB then
			return false, "Posi\u{e7}\u{e3}o inv\u{e1}lida."
		end
		list[idxA], list[idxB] = list[idxB], list[idxA]
		savedRun.ActiveUids = nil -- reordenacao manual no menu assume o comando do titular inicial
		PlayerDataService.MarkChanged(player)
		return true, buildChoicePayload(data, savedRun)

	elseif act == "ToggleElite" or act == "AcceptPact" then
		savedRun.NextElite = false
		savedRun.Pacts = {}
		return false, "Desafio Elite e Pactos foram temporariamente desativados."

	elseif act == "Continue" then
		if not pc.Picked then
			return false, "Escolha 1 Rel\u{ed}quia antes de continuar!"
		end
		savedRun.PendingChoice = nil
		PlayerDataService.MarkChanged(player)
		task.spawn(PlayerDataService.SaveNow, player)
		local run = runs[player]
		if not run or run.Kind ~= "Tower" or run.Mode ~= "Infinito" or run.Format ~= fmt then
			run = { Kind = "Tower", Format = fmt, Mode = "Infinito", Index = 0, Floor = savedRun.Floor, GoldEarned = (savedRun.BagLoot and savedRun.BagLoot.Gold) or 0 }
			runs[player] = run
		end
		task.spawn(startNext, player, run)
		return true, { Continued = true }
	end

	return false, "A\u{e7}\u{e3}o desconhecida."
end

function TowerService.RunAction(player: Player, req): (boolean, any)
	if actionBusy[player] then
		return false, "Aguarde um instante."
	end
	actionBusy[player] = true
	local ok, a, b = pcall(runActionInner, player, req)
	actionBusy[player] = nil
	if not ok then
		warn("[TowerService.RunAction] " .. tostring(a))
		return false, "Erro ao processar a\u{e7}\u{e3}o."
	end
	return a, b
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

	local r1 = infiniteSlot(data, "1x1")
	local r2 = infiniteSlot(data, "2x2")
	return {
		Format = fmt,
		Unlocked = curT.Unlocked,
		BestFloor = curT.BestInfiniteFloor,
		Season = season,
		SeasonBest = if curS.Id == season then curS.Best else 0,
		SeasonEnd = Retention.SeasonEnd(Clock.Now()),
		HardGemsToday = curT.LastHardRewardDay == today(),
		InfiniteTutorialSeen = data.Tutorial ~= nil and data.Tutorial.InfiniteTowerSeen == true,
		ActiveRun1x1 = if r1 then { Floor = r1.Floor, Tokens = r1.Tokens, PendingChoice = r1.PendingChoice ~= nil, Gold = r1.BagLoot and r1.BagLoot.Gold or 0 } else nil,
		ActiveRun2x2 = if r2 then { Floor = r2.Floor, Tokens = r2.Tokens, PendingChoice = r2.PendingChoice ~= nil, Gold = r2.BagLoot and r2.BagLoot.Gold or 0 } else nil,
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
	ensureRemote("RemoteEvent", "TowerRunChoice")
	local runActionRF = ensureRemote("RemoteFunction", "TowerRunAction") :: RemoteFunction
	local tutSeenRF = ensureRemote("RemoteFunction", "TowerTutorialSeen") :: RemoteFunction

	runActionRF.OnServerInvoke = function(player, req)
		return TowerService.RunAction(player, req)
	end
	tutSeenRF.OnServerInvoke = function(player)
		local data = PlayerDataService.Get(player)
		if data then
			data.Tutorial = data.Tutorial or {}
			data.Tutorial.InfiniteTowerSeen = true
			PlayerDataService.MarkChanged(player)
		end
		return true
	end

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
		actionBusy[player] = nil
	end)
end

-- So para testes (ponte do Studio)
TowerService._runs = runs

return TowerService
