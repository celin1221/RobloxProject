--[[
	PassiveRerollService (Camada 3 - Server):
	- Gerencia Tokens de Passiva (data.PassiveTokens) e roleta de passivas na Maquina de Passivas.
	- Sem pity: sorteia entre as 4 raridades (Comum 55%, Raro 30%, Epico 12%, Lendario 3%)
	  evitando repetir exatamente a passiva atual do personagem.
	- Suporta trava manual (cadeado) por personagem (`m.PassiveLocked`) e troca livre de passiva
	  ativa em personagens Despertos (`m.ActivePassiveMode = "Secret" | "Rolled"`).
	- Compra de Tokens com Gemas (Passives.GemOffers) e conexao do ProximityPrompt
	  `PassiveRerollPrompt` em `Workspace.Map.PassiveRerollShrine`.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local Data = ReplicatedStorage:WaitForChild("Data")
local Characters = require(Data:WaitForChild("Characters"))
local Passives = require(Data:WaitForChild("Passives"))

local PlayerDataService = require(ServerScriptService:WaitForChild("Data"):WaitForChild("PlayerDataService"))
local BattleService = require(ServerScriptService:WaitForChild("Battle"):WaitForChild("BattleService"))

local Remotes = ReplicatedStorage:WaitForChild("Remotes")

local PassiveRerollService = {}

local rng = Random.new()
local busy = {}
local wiredPrompts = setmetatable({}, { __mode = "k" })

local function ensureRemotes()
	if not Remotes:FindFirstChild("PassiveRerollOpen") then
		local re = Instance.new("RemoteEvent")
		re.Name = "PassiveRerollOpen"
		re.Parent = Remotes
	end
	for _, fnName in ipairs({ "RollPassive", "SetPassiveLock", "SetActivePassiveMode", "BuyPassiveTokens" }) do
		if not Remotes:FindFirstChild(fnName) then
			local rf = Instance.new("RemoteFunction")
			rf.Name = fnName
			rf.Parent = Remotes
		end
	end
end

-- Adiciona Tokens de Passiva ao perfil respeitando o limite maximo
function PassiveRerollService.AddTokens(data, qty: number): number
	if typeof(data) ~= "table" then
		return 0
	end
	local add = math.max(0, math.floor(tonumber(qty) or 0))
	if add <= 0 then
		return 0
	end
	local have = math.max(0, math.floor(tonumber(data.PassiveTokens) or 0))
	local cap = if data.DevInfinite == true then 99999 else Passives.MaxTokens
	local room = math.max(0, cap - have)
	local given = math.min(add, room)
	if given > 0 then
		data.PassiveTokens = have + given
	end
	return given
end

local function announceLegendaryPassive(player: Player, charDef, passiveDef)
	local announceRemote = Remotes:FindFirstChild("Announce")
	if not announceRemote or not announceRemote:IsA("RemoteEvent") then
		return
	end
	local displayName = if player.DisplayName and #player.DisplayName > 0 then player.DisplayName else player.Name
	local text = string.format(
		"%s roletou a passiva Lend\u{e1}ria %s em %s!",
		displayName,
		passiveDef.Name,
		charDef.Name
	)
	announceRemote:FireAllClients(text, {
		PlayerName = displayName,
		UserName = player.Name,
		UserId = player.UserId,
		CharacterId = charDef.Id,
		CharacterName = charDef.Name,
		Rarity = "Lendario",
		RarityName = "Lend\u{e1}rio",
		PassiveId = passiveDef.Id,
		PassiveName = passiveDef.Name,
		SourceKey = "PassiveRoll",
	})
end

-- Roleta 1 passiva em um personagem gastando 1 Token de Passiva (substituicao direta; respeita cadeado)
function PassiveRerollService.Roll(player: Player, uid: any)
	if busy[player] then
		return false, "Aguarde um instante."
	end
	if typeof(uid) ~= "string" then
		return false, "Personagem inv\u{e1}lido."
	end
	local data = PlayerDataService.Get(player)
	if not data then
		return false, "Dados ainda carregando."
	end
	if BattleService.IsInBattle(player) then
		return false, "N\u{e3}o \u{e9} poss\u{ed}vel roletar passivas durante uma batalha."
	end
	if data.TrainingMachine and data.TrainingMachine.Job and data.TrainingMachine.Job.Uid == uid then
		return false, "Retire o personagem da C\u{e1}psula de Treino antes de roletar."
	end
	local lockReason = PlayerDataService.LockRunReason(data, uid)
	if lockReason then
		return false, lockReason
	end

	local member = data.Collection[uid]
	if not member then
		return false, "Personagem n\u{e3}o encontrado."
	end
	local lockReason = PlayerDataService.LockRunReason(data, uid)
	if lockReason then
		return false, lockReason
	end
	local def = Characters.Get(member.CharacterId)
	if not def then
		return false, "Personagem inv\u{e1}lido."
	end
	if member.PassiveLocked == true then
		return false, "Passiva travada! Destrave o cadeado antes de roletar."
	end

	local cost = Passives.TokenCost or 1
	local curTokens = math.max(0, math.floor(tonumber(data.PassiveTokens) or 0))
	if data.DevInfinite ~= true and curTokens < cost then
		return false, "Voc\u{ea} precisa de " .. cost .. " Token de Passiva para roletar."
	end

	busy[player] = true
	if data.DevInfinite ~= true then
		data.PassiveTokens = curTokens - cost
	end

	local prevId = member.PassiveId
	local rolled, rarity = Passives.Roll(rng, prevId)
	member.PassiveId = rolled.Id

	-- Se o personagem ja esta Desperto e estava sem modo explicito, mantem Secreta ativa por padrao
	-- (o jogador alterna livremente na ficha ou na propria Maquina de Passivas)
	if member.Awakened == true and member.ActivePassiveMode ~= "Rolled" then
		member.ActivePassiveMode = "Secret"
	end

	data.Tutorial = data.Tutorial or { Heals = 0, StarUps = 0, PassiveRolls = 0 }
	data.Tutorial.PassiveRolls = (tonumber(data.Tutorial.PassiveRolls) or 0) + 1

	PlayerDataService.MarkChanged(player)
	task.spawn(PlayerDataService.SaveNow, player)
	busy[player] = nil

	if rarity == "Lendario" then
		announceLegendaryPassive(player, def, rolled)
	end

	local activeId, activeSource = Characters.MemberPassiveId(member)
	return true, {
		Uid = uid,
		CharacterId = member.CharacterId,
		CharacterName = def.Name,
		PreviousPassiveId = prevId,
		PassiveId = rolled.Id,
		PassiveName = rolled.Name,
		PassiveShort = rolled.Short,
		PassiveDesc = rolled.Description,
		Rarity = rarity,
		RarityLabel = rolled.RarityLabel,
		RarityHex = rolled.Hex,
		ActivePassiveId = activeId,
		ActiveSource = activeSource,
		TokensLeft = data.PassiveTokens or 0,
		Message = string.format("%s recebeu %s (%s)!", def.Name, rolled.Name, rolled.RarityLabel),
	}
end

-- Trava ou destrava o cadeado de protecao da passiva do personagem
function PassiveRerollService.SetLock(player: Player, uid: any, locked: any)
	if typeof(uid) ~= "string" then
		return false, "Personagem inv\u{e1}lido."
	end
	local data = PlayerDataService.Get(player)
	if not data then
		return false, "Dados ainda carregando."
	end
	local member = data.Collection[uid]
	if not member then
		return false, "Personagem n\u{e3}o encontrado."
	end
	local lockReason = PlayerDataService.LockRunReason(data, uid)
	if lockReason then
		return false, lockReason
	end
	local wantLock = locked == true
	if wantLock and not member.PassiveId then
		return false, "Rolete uma passiva antes de travar."
	end
	member.PassiveLocked = if wantLock then true else nil
	PlayerDataService.MarkChanged(player)
	return true, {
		Uid = uid,
		Locked = wantLock,
		Message = if wantLock then "Passiva travada contra giros acidentais." else "Cadeado da passiva destravado.",
	}
end

-- Alterna passiva ativa em personagem Desperto ("Secret" <-> "Rolled")
function PassiveRerollService.SetActiveMode(player: Player, uid: any, mode: any)
	if typeof(uid) ~= "string" or (mode ~= "Secret" and mode ~= "Rolled") then
		return false, "Modo de passiva inv\u{e1}lido."
	end
	local data = PlayerDataService.Get(player)
	if not data then
		return false, "Dados ainda carregando."
	end
	if BattleService.IsInBattle(player) then
		return false, "N\u{e3}o \u{e9} poss\u{ed}vel trocar passiva durante uma batalha."
	end
	local member = data.Collection[uid]
	if not member then
		return false, "Personagem n\u{e3}o encontrado."
	end
	local lockReason = PlayerDataService.LockRunReason(data, uid)
	if lockReason then
		return false, lockReason
	end
	if member.Awakened ~= true or not Characters.HasAwakening(member.CharacterId) then
		return false, "Apenas personagens Despertos podem alternar entre Secreta e Roletada."
	end
	local lockReason = PlayerDataService.LockRunReason(data, uid)
	if lockReason then
		return false, lockReason
	end
	if mode == "Rolled" and (not member.PassiveId or not Passives.IsRollable(member.PassiveId)) then
		return false, "Este personagem ainda n\u{e3}o possui uma passiva roletada."
	end

	member.ActivePassiveMode = mode
	PlayerDataService.MarkChanged(player)
	local activeDef = Characters.MemberPassive(member)
	return true, {
		Uid = uid,
		Mode = mode,
		PassiveId = activeDef and activeDef.Id or nil,
		PassiveName = activeDef and activeDef.Name or "",
		Message = "Passiva ativa alterada para: " .. (activeDef and activeDef.Name or mode) .. ".",
	}
end

-- Compra Tokens de Passiva usando Gemas (Loja / atalho na Maquina)
function PassiveRerollService.BuyWithGems(player: Player, offerId: any)
	if busy[player] then
		return false, "Aguarde um instante."
	end
	local offer = typeof(offerId) == "string" and Passives.GemOffers[offerId]
	if not offer then
		return false, "Oferta inv\u{e1}lida."
	end
	local data = PlayerDataService.Get(player)
	if not data then
		return false, "Dados ainda carregando."
	end
	local haveTokens = math.max(0, math.floor(tonumber(data.PassiveTokens) or 0))
	local cap = if data.DevInfinite == true then 99999 else Passives.MaxTokens
	if haveTokens + offer.Tokens > cap then
		return false, "Limite de Tokens de Passiva atingido (" .. cap .. ")."
	end
	if data.DevInfinite ~= true and (data.Gems or 0) < offer.Gems then
		return false, "Gemas insuficientes (precisa de " .. offer.Gems .. " gemas)."
	end

	busy[player] = true
	if data.DevInfinite ~= true then
		data.Gems -= offer.Gems
	end
	data.PassiveTokens = haveTokens + offer.Tokens
	PlayerDataService.MarkChanged(player)
	task.spawn(PlayerDataService.SaveNow, player)
	busy[player] = nil

	return true, string.format("+%d Token%s de Passiva por %d gemas!", offer.Tokens, if offer.Tokens > 1 then "s" else "", offer.Gems)
end

local function wirePrompt(inst: Instance)
	if not inst:IsA("ProximityPrompt") or inst.Name ~= "PassiveRerollPrompt" then
		return
	end
	if wiredPrompts[inst] then
		return
	end
	wiredPrompts[inst] = true
	inst.Triggered:Connect(function(player: Player)
		if not player or not player.Parent then
			return
		end
		if BattleService.IsInBattle(player) then
			return
		end
		local re = Remotes:FindFirstChild("PassiveRerollOpen")
		if re and re:IsA("RemoteEvent") then
			re:FireClient(player)
		end
	end)
end

local function scanShrine()
	local map = workspace:FindFirstChild("Map")
	local shrine = map and map:FindFirstChild("PassiveRerollShrine")
	if shrine then
		for _, d in ipairs(shrine:GetDescendants()) do
			wirePrompt(d)
		end
	end
end

function PassiveRerollService.Init()
	ensureRemotes()
	Remotes.RollPassive.OnServerInvoke = function(player: Player, uid: any)
		local ok, a, b = pcall(PassiveRerollService.Roll, player, uid)
		if not ok then
			warn("[PassiveRerollService.Roll] " .. tostring(a))
			return false, "Erro no servidor."
		end
		return a, b
	end
	Remotes.SetPassiveLock.OnServerInvoke = function(player: Player, uid: any, locked: any)
		local ok, a, b = pcall(PassiveRerollService.SetLock, player, uid, locked)
		if not ok then
			warn("[PassiveRerollService.SetLock] " .. tostring(a))
			return false, "Erro no servidor."
		end
		return a, b
	end
	Remotes.SetActivePassiveMode.OnServerInvoke = function(player: Player, uid: any, mode: any)
		local ok, a, b = pcall(PassiveRerollService.SetActiveMode, player, uid, mode)
		if not ok then
			warn("[PassiveRerollService.SetActivePassiveMode] " .. tostring(a))
			return false, "Erro no servidor."
		end
		return a, b
	end
	Remotes.BuyPassiveTokens.OnServerInvoke = function(player: Player, offerId: any)
		local ok, a, b = pcall(PassiveRerollService.BuyWithGems, player, offerId)
		if not ok then
			warn("[PassiveRerollService.BuyWithGems] " .. tostring(a))
			return false, "Erro no servidor."
		end
		return a, b
	end

	scanShrine()
	local map = workspace:FindFirstChild("Map")
	if map then
		map.DescendantAdded:Connect(function(d)
			if d.Name == "PassiveRerollPrompt" then
				wirePrompt(d)
			end
		end)
	end
	Players.PlayerRemoving:Connect(function(player)
		busy[player] = nil
	end)
end

return PassiveRerollService
