--[[
	PlayerDataService (GDD secao 10: DataStore com trava de sessao)

	Dados salvos (secao 10): colecao, time, mochila, gold, minerio, gemas, beneficios, torre,
	gemas vendidas no dia, missoes, login diario, garantia de invocacao.

	Registro no DataStore (chave "u_<UserId>"):
	  { Data = <perfil>, Lock = { Server = id, Time = os.time() } | nil, SavedAt = os.time(), Version = n }

	Protecao contra perda de dados:
	  - Trava de sessao: so o servidor dono da trava salva. Outro servidor espera a trava ser liberada;
	    trava sem renovacao ha LOCK_STALE segundos e considerada de um servidor morto e e assumida.
	    Depois de esperar LOCK_WAIT_TRIES vezes, a trava e tomada; o servidor antigo perde o direito
	    de salvar (confere a trava em todo salvamento) e expulsa o jogador sem sobrescrever.
	  - Se o carregamento falhar (DataStore fora do ar), o jogador e expulso com aviso:
	    nunca joga com perfil vazio, que apagaria o progresso ao salvar.
	  - Salvamento com UpdateAsync, novas tentativas com espera crescente, validacao dos numeros.
	  - Copia de seguranca (PlayerDataBackup) a cada saida; usada se o registro principal vier corrompido.
	  - Salvamento automatico a cada AUTOSAVE segundos, ao sair e no fechamento do servidor (BindToClose).

	Uso (servidor):
	  PlayerDataService.Get(player) -> perfil (tabela viva) ou nil se ainda nao carregou
	  PlayerDataService.WaitFor(player, timeout?) -> perfil ou nil
	  PlayerDataService.MarkChanged(player)  -- envia o perfil ao cliente
	  PlayerDataService.SaveNow(player)      -- salva ja (eventos importantes)
	  PlayerDataService.Loaded:Connect(function(player) end) -- use Get(player); o evento copia tabelas
]]

local Players = game:GetService("Players")
local DataStoreService = game:GetService("DataStoreService")
local HttpService = game:GetService("HttpService")
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Data = ReplicatedStorage:WaitForChild("Data")
local Characters = require(Data:WaitForChild("Characters"))
local Benefits = require(Data:WaitForChild("Benefits"))
local Genetics = require(Data:WaitForChild("Genetics"))
local Training = require(Data:WaitForChild("Training"))
local Awakening = require(Data:WaitForChild("Awakening"))
local Passives = require(Data:WaitForChild("Passives"))
local Summon = require(Data:WaitForChild("Summon"))
local Tower = require(Data:WaitForChild("Tower"))
local PvPRank = require(Data:WaitForChild("PvPRank"))
local Items = require(Data:WaitForChild("Items"))
local Base = require(Data:WaitForChild("Base"))

local PlayerDataService = {}
local rng = Random.new()

local STORE_NAME = "PlayerData_v1"
local BACKUP_NAME = "PlayerDataBackup_v1"
local VERSION = 1
local LEARNSET_VERSION = 2 -- v2: progressao completa Nv. 1->50 (especiais lendarios nos ultimos niveis)
local AUTOSAVE = 60 -- segundos
local LOCK_STALE = 600 -- trava sem renovacao ha 10 min = servidor morto
local LOCK_WAIT_TRIES = 5 -- tentativas esperando a trava antes de tomar
local LOCK_WAIT = 4 -- segundos entre tentativas
local IO_TRIES = 4 -- tentativas por chamada ao DataStore

local SERVER_ID = HttpService:GenerateGUID(false) -- JobId e vazio no Studio

local store = DataStoreService:GetDataStore(STORE_NAME)
local backup = DataStoreService:GetDataStore(BACKUP_NAME)

local profiles = {} -- [Player] = { Data, Key, Released, LostLock, Saving }
local loadedEvent = Instance.new("BindableEvent")
PlayerDataService.Loaded = loadedEvent.Event

local Remotes = ReplicatedStorage:WaitForChild("Remotes")
local ProfileUpdatedRE = Remotes:WaitForChild("ProfileUpdated")

--------------------------------------------------------------------
-- Perfil padrao (todos os campos da secao 10)
--------------------------------------------------------------------
local function defaultProfile()
	return {
		Version = VERSION,
		StarterChosen = false,
		Collection = {}, -- [uid] = { Uid, CharacterId, Level, Xp, Learned = {}, Active = {}, Variant, Stars, ObtainedAt }
		NextUid = 1,
		Team = {}, -- ate 6 uids, na ordem
		Bag = {}, -- [itemId] = quantidade
		Gold = 0,
		Ore = 0, -- minerio bruto
		TrainingOres = { HP = 0, Attack = 0, Defense = 0, Speed = 0 }, -- 4 minerios de atributo para treino
		Gems = 0,
		Benefits = {}, -- [beneficio] = "Pass" (Game Pass, conferido a cada entrada) ou "Gems" (comprado com gemas)
		Receipts = {}, -- [PurchaseId] = os.time(): compras em Robux ja entregues (ProcessReceipt nao entrega 2 vezes)
		Tower = { Unlocked = "Facil", BestInfiniteFloor = 0, LastHardRewardDay = 0 },
		Tower2x2 = { Unlocked = "Facil", BestInfiniteFloor = 0, LastHardRewardDay = 0 },
		InfiniteRuns = {}, -- ["1x1"] / ["2x2"] -> estado salvo completo da run rogue-like ativa
		UnlockedBanners = {}, -- [animeId] = true (desbloqueado pelo inicial ou vencendo o Ginasio respectivo)
		GymsCleared = {}, -- [gymId] = true (Insignias conquistadas nos Ginasios da Torre)
		Account = { Level = 1, Xp = 0, TotalXp = 0, Claimed = {} }, -- nivel da conta (cresce continuamente) e recompensas resgatadas
		StarterTrack = { Claimed = {} }, -- trilha guiada inicial (10 passos de tutorial)
		Tutorial = { Heals = 0, StarUps = 0, PassiveRolls = 0, InfiniteTowerSeen = false }, -- marcos das mecanicas no tutorial
		PvP = PvPRank.DefaultState(), -- patente, ELO, vitorias 1x1/2x2 e bonus diario anti-farm
		GemsSold = { Day = 0, Amount = 0 }, -- gemas vendidas no dia
		-- retorno (secao 13): Daily = { {Id, Progress, Done} }, Weekly[id] = {Progress, Done}
		Missions = { Day = 0, Daily = {}, AllDone = false, Week = 0, Weekly = {}, WeeklyDone = false },
		DailyLogin = { LastDay = 0, Streak = 0 },
		Session = { Day = 0, Seconds = 0, Claimed = {} }, -- tempo online no dia e baus abertos
		Tickets = { Comum = 0, Premium = 0 }, -- invocacoes gratis (login, missoes, codigos)
		Codes = {}, -- [codigo] = quando resgatou
		Cosmetics = {}, -- InfinitoTop = { Season, Rank }
		Season = { Id = "", Best = 0 }, -- temporada do Infinito 1x1 (mes UTC); Last = resultado da anterior
		Season2x2 = { Id = "", Best = 0 }, -- temporada do Infinito 2x2 (mes UTC)
		SummonPity = { Comum = 0, Premium = 0 }, -- garantia de invocacao
		Album = { Owned = {}, Claimed = {} }, -- [personagem] = { Variants = { Brilhante = true } }; premios ja pagos
		-- base (secao 8): Active[uid] = "Walk" | "Mine"; vagas compradas; nivel mineracao; producao pendente; ultimo calculo
		Base = {
			Active = {},
			MiningSlots = 2,
			MiningLevel = 1,
			Pending = { Gold = 0, Ore = 0, Ores = { HP = 0, Attack = 0, Defense = 0, Speed = 0 } },
			GoldCarry = 0,
			MiningProgress = 0,
			LastTick = 0,
			LastCollectXpAt = 0,
		},
		-- maquina de treinamento (secao 8): nivel (eficiencia) e trabalho ativo na cupula
		TrainingMachine = { Level = 1, Job = nil },
		-- inventario de materiais de Despertar (Essencias, Fragmentos e Nucleo; nao ocupa slots da mochila)
		Materials = {},
		-- Tokens usados na Maquina de Roletar Passiva e na Maquina de Transferencia Shiny
		PassiveTokens = 0,
		ShinyTokens = 0,
		-- Configuracao salva de Auto-Sell no Summon (somente Comum/Raro/Epico; protege Brilhantes e ineditos)
		AutoSell = Summon.DefaultAutoSell(),
		-- configuracoes do jogador (volumes de 0 a 100 + opcoes de GamePasses ativas)
		Settings = {
			MusicOn = true,
			MusicVolume = 50,
			SfxOn = true,
			SfxVolume = 80,
			MapFx = true,
			CharacterAuras = true,
			FastSummon3x = true,
			SkipSummonAnim = true,
			FastPassiveRoll = true,
			AutoHealOn = true,
			AutoAfkRejoin = true,
			BattleSpeed2x = false,
			Language = "auto",
		},
		-- Oferta unica de Boas-Vindas (24h desde o primeiro acesso) e passos de funil ja reportados ao AnalyticsService
		StarterPack = { FirstSeenAt = 0, Bought = false },
		Analytics = { Steps = {} },
		-- Refugio (secao 14): nivel da Forja, contadores, Bau ({ {Id, Qty} }), selvagens pendentes e ultimo surgimento
		Refuge = { Forja = 1, WildDefeated = 0, Captures = 0, Bau = {}, Pending = {}, LastSpawn = 0, NextId = 1 },
		-- Raid Global 4x1: janelas horarias UTC ja resgatadas e total de vitorias
		Raid = { ClaimedSlots = {}, Wins = 0 },
		CreatedAt = os.time(),
	}
end

-- Preenche campos que faltam (perfis antigos ganham campos novos sem perder nada)
local function reconcile(data, template)
	for k, v in pairs(template) do
		if data[k] == nil then
			data[k] = if typeof(v) == "table" then table.clone(v) else v
		elseif typeof(v) == "table" and typeof(data[k]) == "table" and next(v) ~= nil then
			reconcile(data[k], v)
		end
	end
	return data
end

local function syncMemberLearnset(m, strictReset: boolean)
	local def = Characters.Get(m.CharacterId)
	if not def then
		return
	end
	local level = math.clamp(math.floor(tonumber(m.Level) or 1), 1, Characters.MaxLevel)
	local expected = Characters.LearnedAt(m.CharacterId, level)
	if strictReset or typeof(m.Learned) ~= "table" or #m.Learned == 0 then
		m.Learned = expected
	else
		for _, mid in ipairs(expected) do
			if not table.find(m.Learned, mid) then
				table.insert(m.Learned, mid)
			end
		end
	end
	-- Mantem golpes ativos validos dentro de m.Learned; preenche ate 4 usando DefaultActive se faltarem
	local kept = {}
	if typeof(m.Active) == "table" then
		for _, mid in ipairs(m.Active) do
			if typeof(mid) == "string" and table.find(m.Learned, mid) and not table.find(kept, mid) and #kept < 4 then
				table.insert(kept, mid)
			end
		end
	end
	local targetCount = math.min(4, #m.Learned)
	if #kept < targetCount then
		for _, mid in ipairs(Characters.DefaultActive(m.CharacterId, level)) do
			if #kept >= targetCount then
				break
			end
			if table.find(m.Learned, mid) and not table.find(kept, mid) then
				table.insert(kept, mid)
			end
		end
	end
	if #kept == 0 and #m.Learned > 0 then
		table.insert(kept, m.Learned[1])
	end
	m.Active = kept
	-- Remove registros antigos de PP de golpes que nao estao mais ativos
	if typeof(m.Pp) == "table" then
		local cleanPp = nil
		for mid, val in pairs(m.Pp) do
			if table.find(kept, mid) then
				cleanPp = cleanPp or {}
				cleanPp[mid] = val
			end
		end
		m.Pp = cleanPp
	end
end

local function migrate(data)
	-- Substitui o prototipo ProtoLendario (Satoru) pelo personagem oficial Setero
	if typeof(data.Collection) == "table" then
		for _, m in pairs(data.Collection) do
			if m.CharacterId == "ProtoLendario" then
				m.CharacterId = "Setero"
				if m.Name == "Satoru" or not m.Name then
					m.Name = "Setero"
				end
				syncMemberLearnset(m, true)
			end
		end
	end
	if typeof(data.Album) == "table" and typeof(data.Album.Owned) == "table" and data.Album.Owned.ProtoLendario then
		data.Album.Owned.Setero = data.Album.Owned.Setero or data.Album.Owned.ProtoLendario
		data.Album.Owned.ProtoLendario = nil
	end
	-- Migracao v2: progressao completa de ataques por nivel (Nv. 1 -> 50; especiais lendarios nos ultimos niveis)
	if (tonumber(data.LearnsetVersion) or 0) < LEARNSET_VERSION then
		if typeof(data.Collection) == "table" then
			for _, m in pairs(data.Collection) do
				syncMemberLearnset(m, true)
			end
		end
		data.LearnsetVersion = LEARNSET_VERSION
	elseif typeof(data.Collection) == "table" then
		for _, m in pairs(data.Collection) do
			syncMemberLearnset(m, false)
		end
	end
	data.Version = VERSION
	return data
end

-- Numeros validos e nao negativos; evita salvar NaN ou infinito
local function cleanNumber(v, max)
	if typeof(v) ~= "number" or v ~= v or v == math.huge or v == -math.huge then
		return 0
	end
	return math.clamp(math.floor(v), 0, max or 1e12)
end

local function enforceDevInfinite(player: Player?, data)
	if typeof(data) ~= "table" then
		return
	end
	if data.DevInfinite == nil and player ~= nil then
		if Benefits.DevUserIds[player.UserId] == true or (RunService:IsStudio() and player.Name == "jhoniz1312") then
			data.DevInfinite = true
		end
	end
	if data.DevInfinite == true then
		data.Gold = Benefits.DevInfiniteCurrency
		data.Gems = Benefits.DevInfiniteCurrency
		data.PassiveTokens = math.max(tonumber(data.PassiveTokens) or 0, Passives.MaxTokens)
		data.ShinyTokens = math.max(tonumber(data.ShinyTokens) or 0, Summon.ShinyTokenMax)
		data.Ore = math.max(tonumber(data.Ore) or 0, Base.OreMax)

		-- Todos os itens da Mochila no maximo (Pocoes, Reviver, Eter, Selos, Doces de XP, etc.)
		if typeof(data.Bag) ~= "table" then
			data.Bag = {}
		end
		for itemId in pairs(Items.List) do
			data.Bag[itemId] = Items.StackLimit
		end

		-- Todos os materiais do Altar do Despertar no maximo
		if typeof(data.Materials) ~= "table" then
			data.Materials = {}
		end
		for _, matId in ipairs(Awakening.MaterialOrder) do
			data.Materials[matId] = Awakening.MaxMaterialStack
		end

		-- Todos os minerios de atributo da Maquina de Treinamento no maximo
		if typeof(data.TrainingOres) ~= "table" then
			data.TrainingOres = {}
		end
		for _, stat in ipairs(Training.OreOrder) do
			data.TrainingOres[stat] = Training.MaxOrePerType
		end

		-- Tickets de Invocacao infinitos (Comum e Premium)
		if typeof(data.Tickets) ~= "table" then
			data.Tickets = { Comum = 999, Premium = 999 }
		else
			data.Tickets.Comum = math.max(tonumber(data.Tickets.Comum) or 0, 999)
			data.Tickets.Premium = math.max(tonumber(data.Tickets.Premium) or 0, 999)
		end
	end
end

local function sanitize(data)
	data.Gold = cleanNumber(data.Gold)
	data.Gems = cleanNumber(data.Gems)
	if data.DevInfinite == true then
		data.Gold = Benefits.DevInfiniteCurrency
		data.Gems = Benefits.DevInfiniteCurrency
	elseif data.DevInfinite ~= false then
		data.DevInfinite = nil
	end
	data.Ore = cleanNumber(data.Ore)
	data.TrainingOres = Training.SanitizeOres(data.TrainingOres, Training.MaxOrePerType)
	data.Materials = Awakening.SanitizeMaterials(data.Materials)
	data.PassiveTokens = cleanNumber(data.PassiveTokens, if data.DevInfinite == true then 99999 else Passives.MaxTokens)
	data.ShinyTokens = cleanNumber(data.ShinyTokens, if data.DevInfinite == true then 99999 else Summon.ShinyTokenMax)
	if data.DevInfinite == true then
		data.PassiveTokens = math.max(data.PassiveTokens, Passives.MaxTokens)
		data.ShinyTokens = math.max(data.ShinyTokens, Summon.ShinyTokenMax)
	end
	data.AutoSell = Summon.SanitizeAutoSell(data.AutoSell)
	if typeof(data.Raid) ~= "table" then
		data.Raid = { ClaimedSlots = {}, Wins = 0 }
	else
		if typeof(data.Raid.ClaimedSlots) ~= "table" then
			data.Raid.ClaimedSlots = {}
		end
		data.Raid.Wins = cleanNumber(data.Raid.Wins)
	end
	if typeof(data.Base) == "table" then
		data.Base.MiningSlots = math.clamp(math.max(2, cleanNumber(data.Base.MiningSlots, 6)), 2, 6)
		data.Base.MiningLevel = math.clamp(math.max(1, cleanNumber(data.Base.MiningLevel, 10)), 1, 10)
		data.Base.MiningProgress = if typeof(data.Base.MiningProgress) == "number" and data.Base.MiningProgress == data.Base.MiningProgress then math.max(0, data.Base.MiningProgress) else 0
		data.Base.GoldCarry = if typeof(data.Base.GoldCarry) == "number" and data.Base.GoldCarry == data.Base.GoldCarry then math.clamp(data.Base.GoldCarry, 0, 1000) else 0
		if typeof(data.Base.Pending) ~= "table" then
			data.Base.Pending = { Gold = 0, Ore = 0, Ores = Training.ZeroOres() }
		else
			data.Base.Pending.Gold = math.max(0, tonumber(data.Base.Pending.Gold) or 0)
			data.Base.Pending.Ore = math.max(0, tonumber(data.Base.Pending.Ore) or 0)
			data.Base.Pending.Ores = Training.SanitizeOres(data.Base.Pending.Ores, Training.MaxOrePerType)
		end
	end
	if typeof(data.TrainingMachine) ~= "table" then
		data.TrainingMachine = { Level = 1, Job = nil }
	else
		data.TrainingMachine.Level = math.clamp(math.max(1, cleanNumber(data.TrainingMachine.Level, Training.MaxLevel)), 1, Training.MaxLevel)
		local job = data.TrainingMachine.Job
		if typeof(job) ~= "table" or typeof(job.Uid) ~= "string" or not data.Collection[job.Uid] then
			data.TrainingMachine.Job = nil
		else
			job.Targets = Training.SanitizeOres(job.Targets, Training.Max)
			job.Cost = Training.SanitizeOres(job.Cost, Training.MaxOrePerType)
			job.StartedAt = cleanNumber(job.StartedAt, 1e10)
			job.EndsAt = cleanNumber(job.EndsAt, 1e10)
			job.Duration = math.max(1, cleanNumber(job.Duration, 86400))
		end
	end
	for id, n in pairs(data.Bag) do
		data.Bag[id] = cleanNumber(n, 99)
		if data.Bag[id] == 0 then
			data.Bag[id] = nil
		end
	end
	for _, m in pairs(data.Collection) do
		m.Level = math.clamp(cleanNumber(m.Level), 1, 50)
		m.Xp = cleanNumber(m.Xp)
		m.Awakened = if m.Awakened == true then true else nil
		m.Favorite = if m.Favorite == true then true else nil
		m.PassiveId = if typeof(m.PassiveId) == "string" and Passives.IsRollable(m.PassiveId) then m.PassiveId else nil
		m.PassiveLocked = if m.PassiveLocked == true and m.PassiveId ~= nil then true else nil
		m.ActivePassiveMode = if m.Awakened == true and (m.ActivePassiveMode == "Rolled" or m.ActivePassiveMode == "Secret") then m.ActivePassiveMode else nil
		syncMemberLearnset(m, false)
		local def = Characters.Get(m.CharacterId)
		if typeof(m.Genetics) ~= "table" then
			m.Genetics = Genetics.Roll(def and def.Rarity or "Comum", rng)
		else
			if not Genetics.HasAllKeys(m.Genetics) then
				local rolled = Genetics.Roll(def and def.Rarity or "Comum", rng)
				for _, stat in ipairs(Genetics.Stats) do
					if typeof(m.Genetics[stat]) ~= "number" then
						m.Genetics[stat] = rolled[stat]
					end
				end
			end
			m.Genetics = Genetics.SanitizeTable(m.Genetics)
		end
		if typeof(m.Training) ~= "table" then
			m.Training = Genetics.ZeroTable()
		else
			m.Training = Genetics.SanitizeTable(m.Training)
		end
	end
	local r = data.Refuge
	if typeof(r) == "table" then
		r.Forja = math.clamp(cleanNumber(r.Forja), 1, 10)
		r.WildDefeated = cleanNumber(r.WildDefeated)
		r.Captures = cleanNumber(r.Captures)
		r.LastSpawn = cleanNumber(r.LastSpawn, 1e10)
		r.NextId = math.max(1, cleanNumber(r.NextId))
		if typeof(r.Pending) == "table" then
			for _, e in ipairs(r.Pending) do
				if typeof(e) == "table" and not Genetics.HasAllKeys(e.Genetics) then
					local eDef = Characters.Get(e.CharacterId)
					e.Genetics = Genetics.Roll(eDef and eDef.Rarity or e.Rarity or "Comum", rng)
				end
			end
		end
	end
	if typeof(data.Tower2x2) ~= "table" then
		data.Tower2x2 = { Unlocked = "Facil", BestInfiniteFloor = 0, LastHardRewardDay = 0 }
	else
		data.Tower2x2.BestInfiniteFloor = cleanNumber(data.Tower2x2.BestInfiniteFloor, 1e6)
		data.Tower2x2.LastHardRewardDay = cleanNumber(data.Tower2x2.LastHardRewardDay, 1e6)
	end
	if typeof(data.Season2x2) ~= "table" then
		data.Season2x2 = { Id = "", Best = 0 }
	else
		data.Season2x2.Best = cleanNumber(data.Season2x2.Best, 1e6)
	end
	if typeof(data.UnlockedBanners) ~= "table" then
		data.UnlockedBanners = {}
	end
	if typeof(data.GymsCleared) ~= "table" then
		data.GymsCleared = {}
	end
	if typeof(data.Account) ~= "table" then
		data.Account = { Level = 1, Xp = 0, TotalXp = 0, Claimed = {} }
	else
		data.Account.Level = math.max(1, cleanNumber(if typeof(data.Account.Level) == "number" then data.Account.Level else 1, 1e6))
		data.Account.Xp = cleanNumber(data.Account.Xp)
		data.Account.TotalXp = cleanNumber(data.Account.TotalXp)
		if typeof(data.Account.Claimed) ~= "table" then
			data.Account.Claimed = {}
		end
	end
	if typeof(data.StarterTrack) ~= "table" then
		data.StarterTrack = { Claimed = {} }
	elseif typeof(data.StarterTrack.Claimed) ~= "table" then
		data.StarterTrack.Claimed = {}
	end
	if typeof(data.Tutorial) ~= "table" then
		data.Tutorial = { Heals = 0, StarUps = 0, PassiveRolls = 0 }
	else
		data.Tutorial.Heals = cleanNumber(data.Tutorial.Heals, 1e6)
		data.Tutorial.StarUps = cleanNumber(data.Tutorial.StarUps, 1e6)
		data.Tutorial.PassiveRolls = cleanNumber(data.Tutorial.PassiveRolls, 1e6)
	end
	if typeof(data.PvP) ~= "table" then
		data.PvP = PvPRank.DefaultState()
	else
		local p = data.PvP
		local legacyRating = math.clamp(cleanNumber(if typeof(p.Rating) == "number" then p.Rating else PvPRank.StartRating, PvPRank.MaxRating), PvPRank.MinRating, PvPRank.MaxRating)
		local legacyBest = math.max(legacyRating, math.clamp(cleanNumber(if typeof(p.BestRating) == "number" then p.BestRating else legacyRating, PvPRank.MaxRating), PvPRank.MinRating, PvPRank.MaxRating))
		local function sanitizeMode(slot, fallbackRating: number, fallbackBest: number, fallbackWins: number, fallbackLosses: number)
			if typeof(slot) ~= "table" then
				return {
					Rating = fallbackRating,
					BestRating = fallbackBest,
					Wins = fallbackWins,
					Losses = fallbackLosses,
				}
			end
			local r = math.clamp(cleanNumber(if typeof(slot.Rating) == "number" then slot.Rating else fallbackRating, PvPRank.MaxRating), PvPRank.MinRating, PvPRank.MaxRating)
			local b = math.max(r, math.clamp(cleanNumber(if typeof(slot.BestRating) == "number" then slot.BestRating else r, PvPRank.MaxRating), PvPRank.MinRating, PvPRank.MaxRating))
			return {
				Rating = r,
				BestRating = b,
				Wins = cleanNumber(slot.Wins, 1e6),
				Losses = cleanNumber(slot.Losses, 1e6),
			}
		end
		local legacyWins = cleanNumber(p.Wins, 1e6)
		local legacyLosses = cleanNumber(p.Losses, 1e6)
		local legacyWins2x2 = cleanNumber(p.Wins2x2, 1e6)
		local legacyLosses2x2 = cleanNumber(p.Losses2x2, 1e6)
		p.Mode2x2 = sanitizeMode(p.Mode2x2, legacyRating, legacyBest, legacyWins2x2, legacyLosses2x2)
		p.Mode1x1 = sanitizeMode(p.Mode1x1, legacyRating, legacyBest, math.max(0, legacyWins - legacyWins2x2), math.max(0, legacyLosses - legacyLosses2x2))
		p.Rating = PvPRank.BestRatingOf(p)
		p.BestRating = math.max(legacyBest, p.Rating, p.Mode1x1.BestRating, p.Mode2x2.BestRating)
		p.Wins = p.Mode1x1.Wins + p.Mode2x2.Wins
		p.Losses = p.Mode1x1.Losses + p.Mode2x2.Losses
		p.Wins2x2 = p.Mode2x2.Wins
		p.Losses2x2 = p.Mode2x2.Losses
		p.SeasonId = if typeof(p.SeasonId) == "string" then p.SeasonId else ""
		p.DailyDay = cleanNumber(p.DailyDay, 1e6)
		p.DailyRewards = cleanNumber(p.DailyRewards, PvPRank.DailyRewardCap)
		if typeof(p.OpponentsToday) ~= "table" then
			p.OpponentsToday = {}
		end
	end
	return data
end

local function isValidProfile(data)
	return typeof(data) == "table" and typeof(data.Collection) == "table" and typeof(data.Team) == "table"
end

--------------------------------------------------------------------
-- DataStore com novas tentativas
--------------------------------------------------------------------
local function withRetry(fn)
	local lastErr
	for attempt = 1, IO_TRIES do
		local ok, a, b = pcall(fn)
		if ok then
			return true, a, b
		end
		lastErr = a
		warn("[PlayerData] Tentativa " .. attempt .. " falhou: " .. tostring(a))
		task.wait(2 ^ (attempt - 1)) -- 1, 2, 4, 8 s
	end
	return false, lastErr
end

local function keyFor(player: Player): string
	return "u_" .. player.UserId
end

-- Carrega e trava. Retorna o perfil ou nil + motivo.
local function loadProfile(player: Player)
	local key = keyFor(player)
	for tryLock = 1, LOCK_WAIT_TRIES + 1 do
		local force = tryLock > LOCK_WAIT_TRIES
		local lockedByOther = false
		local ok, record = withRetry(function()
			return store:UpdateAsync(key, function(old)
				old = if typeof(old) == "table" then old else {}
				local lock = old.Lock
				if lock and lock.Server ~= SERVER_ID and not force and os.time() - (lock.Time or 0) < LOCK_STALE then
					lockedByOther = true
					return nil -- cancela: outro servidor ainda tem a trava
				end
				old.Lock = { Server = SERVER_ID, Time = os.time() }
				return old
			end)
		end)
		if not ok then
			return nil, "DataStore indispon\u{ed}vel"
		end
		if not player.Parent then
			return nil, "saiu"
		end
		if record then
			local data = record.Data
			if data ~= nil and not isValidProfile(data) then
				warn("[PlayerData] Registro corrompido de " .. player.Name .. "; usando a copia de seguranca")
				local okB, saved = withRetry(function()
					return backup:GetAsync(key)
				end)
				data = if okB and typeof(saved) == "table" and isValidProfile(saved.Data) then saved.Data else nil
				if data == nil then
					return nil, "dados corrompidos"
				end
			end
			data = migrate(reconcile(data or defaultProfile(), defaultProfile()))
			return data
		end
		if lockedByOther then
			warn("[PlayerData] Perfil de " .. player.Name .. " travado por outro servidor; esperando (" .. tryLock .. ")")
			task.wait(LOCK_WAIT)
		end
	end
	return nil, "trava"
end

-- Salva. release = libera a trava (saida). Retorna true se salvou.
local function saveProfile(player: Player, release: boolean)
	local p = profiles[player]
	if not p or p.LostLock or p.Released then
		return false
	end
	while p.Saving do
		task.wait(0.1)
	end
	if p.Released then
		return false
	end
	p.Saving = true
	local data = sanitize(p.Data)
	local lost = false
	local ok, err = withRetry(function()
		return store:UpdateAsync(p.Key, function(old)
			old = if typeof(old) == "table" then old else {}
			if old.Lock and old.Lock.Server ~= SERVER_ID then
				lost = true
				return nil -- outro servidor tomou a trava: nao sobrescreve
			end
			old.Data = data
			old.Version = VERSION
			old.SavedAt = os.time()
			old.Lock = if release then nil else { Server = SERVER_ID, Time = os.time() }
			return old
		end)
	end)
	p.Saving = false
	if lost then
		p.LostLock = true
		warn("[PlayerData] " .. player.Name .. " abriu outra sessao; este servidor parou de salvar")
		if player.Parent then
			player:Kick("Sua conta foi aberta em outro servidor.")
		end
		return false
	end
	if not ok then
		warn("[PlayerData] Falha ao salvar " .. player.Name .. ": " .. tostring(err))
		return false
	end
	if release then
		p.Released = true
		-- copia de seguranca do ultimo estado bom
		pcall(function()
			backup:SetAsync(p.Key, { Data = data, SavedAt = os.time() })
		end)
	end
	return true
end

--------------------------------------------------------------------
-- API
--------------------------------------------------------------------
function PlayerDataService.Get(player: Player)
	local p = profiles[player]
	return p and not p.Released and p.Data or nil
end

function PlayerDataService.WaitFor(player: Player, timeout: number?)
	local t0 = os.clock()
	while player.Parent and os.clock() - t0 < (timeout or 30) do
		local data = PlayerDataService.Get(player)
		if data then
			return data
		end
		task.wait(0.1)
	end
	return nil
end

-- Copia do perfil para o cliente (sem nada interno)
function PlayerDataService.PublicView(player: Player)
	local data = PlayerDataService.Get(player)
	if not data then
		return nil
	end
	return data
end

local changedListeners = {} -- { function(player) }

function PlayerDataService.OnChanged(fn: (Player) -> ())
	table.insert(changedListeners, fn)
end

function PlayerDataService.MarkChanged(player: Player)
	local raw = PlayerDataService.Get(player)
	if raw then
		enforceDevInfinite(player, raw)
	end
	local view = PlayerDataService.PublicView(player)
	if view then
		ProfileUpdatedRE:FireClient(player, view)
		for _, fn in ipairs(changedListeners) do
			task.spawn(fn, player)
		end
	end
end

function PlayerDataService.SaveNow(player: Player): boolean
	return saveProfile(player, false)
end

function PlayerDataService.NewUid(player: Player): string
	local data = assert(PlayerDataService.Get(player), "Perfil nao carregado")
	local uid = "c" .. data.NextUid
	data.NextUid += 1
	return uid
end

local function onPlayerAdded(player: Player)
	local data, reason = loadProfile(player)
	if not player.Parent then
		-- saiu durante o carregamento: libera a trava que acabamos de pegar
		if data then
			profiles[player] = { Data = data, Key = keyFor(player) }
			saveProfile(player, true)
			profiles[player] = nil
		end
		return
	end
	if not data then
		warn("[PlayerData] Nao carregou " .. player.Name .. ": " .. tostring(reason))
		player:Kick("N\u{e3}o foi poss\u{ed}vel carregar seus dados (" .. tostring(reason) .. "). Seu progresso est\u{e1} seguro; entre de novo em instantes.")
		return
	end
	profiles[player] = { Data = data, Key = keyFor(player) }
	enforceDevInfinite(player, data)
	loadedEvent:Fire(player, data)
	PlayerDataService.MarkChanged(player)
end

local function onPlayerRemoving(player: Player)
	if profiles[player] then
		saveProfile(player, true)
		profiles[player] = nil
	end
end

function PlayerDataService.Init()
	Players.PlayerAdded:Connect(onPlayerAdded)
	for _, p in ipairs(Players:GetPlayers()) do
		task.spawn(onPlayerAdded, p)
	end
	Players.PlayerRemoving:Connect(onPlayerRemoving)

	-- Salvamento automatico (escalonado para nao estourar o limite do DataStore)
	task.spawn(function()
		while true do
			task.wait(AUTOSAVE)
			for player in pairs(profiles) do
				if player.Parent then
					task.spawn(saveProfile, player, false)
					task.wait(0.5)
				end
			end
		end
	end)

	-- Fechamento do servidor: salva e libera todos
	game:BindToClose(function()
		local pending = 0
		for player in pairs(profiles) do
			pending += 1
			task.spawn(function()
				saveProfile(player, true)
				pending -= 1
			end)
		end
		local t0 = os.clock()
		while pending > 0 and os.clock() - t0 < 25 do
			task.wait(0.1)
		end
	end)
end

function PlayerDataService.LockRunReason(data, uid: string?): string?
	local locked, fmt = Tower.IsMemberLockedInRun(data, uid)
	if not locked then
		return nil
	end
	return string.format("Personagem trancado em run do Infinito (%s). Encerre a run na Torre para alterar.", tostring(fmt))
end

return PlayerDataService
