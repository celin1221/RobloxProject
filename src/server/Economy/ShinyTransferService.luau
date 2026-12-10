--[[
	ShinyTransferService (Maquina 3D de Transferencia Shiny - Portao Oeste)
	- Abre ShinyTransferGui ao interagir com Workspace.Map.ShinyTransferShrine.ShinyMachine.InteractPoint.ShinyTransferPrompt.
	- Transfere a variante "Brilhante" (Shiny, +10% atributos) de um individuo Shiny da mesma especie
	  (sacrificado) para outro individuo nao-Shiny da mesma especie (preservando 100% do Nivel, Genetica,
	  Treino, Estrelas, Passiva e Despertar do receptor).
	- Exige: 1 Token Shiny (data.ShinyTokens) + custo em Gold proporcional a raridade (Summon.ShinyTransferCost).
	- Protege Favoritos, personagens no Time ativo, Despertos e em Treino na Capsula contra sacrificio.
	Tudo validado no servidor.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local Data = ReplicatedStorage:WaitForChild("Data")
local Characters = require(Data:WaitForChild("Characters"))
local Summon = require(Data:WaitForChild("Summon"))

local DataFolder = ServerScriptService:WaitForChild("Data")
local PlayerDataService = require(DataFolder:WaitForChild("PlayerDataService"))
local AlbumService = require(DataFolder:WaitForChild("AlbumService"))
local BattleService = require(ServerScriptService:WaitForChild("Battle"):WaitForChild("BattleService"))
local Remotes = ReplicatedStorage:WaitForChild("Remotes")

local ShinyTransferService = {}
local busy: { [Player]: boolean } = {}
local wiredPrompts = setmetatable({}, { __mode = "k" })

local function ensureRemote(className: string, name: string)
	local existing = Remotes:FindFirstChild(name)
	if existing and existing:IsA(className) then
		return existing
	end
	if existing then
		existing:Destroy()
	end
	local inst = Instance.new(className)
	inst.Name = name
	inst.Parent = Remotes
	return inst
end

function ShinyTransferService.AddTokens(data, qty: number): number
	if typeof(data) ~= "table" then
		return 0
	end
	local add = math.max(0, math.floor(tonumber(qty) or 0))
	if add <= 0 then
		return 0
	end
	local have = math.max(0, math.floor(tonumber(data.ShinyTokens) or 0))
	local cap = if data.DevInfinite == true then 99999 else (Summon.ShinyTokenMax or 999)
	local given = math.min(add, math.max(0, cap - have))
	if given > 0 then
		data.ShinyTokens = have + given
	end
	return given
end

local function isProtectedDonor(data, uid: string): (boolean, string?)
	local m = data.Collection and data.Collection[uid]
	if not m then
		return true, "Personagem doador n\u{e3}o encontrado."
	end
	if m.Favorite == true then
		return true, "Personagem favorito n\u{e3}o pode ser sacrificado."
	end
	if m.Awakened == true then
		return true, "Personagem Desperto n\u{e3}o pode ser sacrificado."
	end
	if typeof(data.Team) == "table" and table.find(data.Team, uid) ~= nil then
		return true, "Remova o Shiny do Time antes de sacrific\u{e1}-lo."
	end
	local job = data.TrainingMachine and data.TrainingMachine.Job
	if typeof(job) == "table" and job.Uid == uid then
		return true, "O personagem doador est\u{e1} treinando na C\u{e1}psula."
	end
	local lockReason = PlayerDataService.LockRunReason(data, uid)
	if lockReason then
		return true, lockReason
	end
	return false, nil
end

local function detachFromBase(player: Player, data, uid: string)
	if data.Base and data.Base.Active and data.Base.Active[uid] then
		local ok, BaseService = pcall(function()
			return require(ServerScriptService:WaitForChild("Economy"):WaitForChild("BaseService"))
		end)
		if ok and BaseService and BaseService.SetState then
			pcall(BaseService.SetState, player, uid, "None")
		else
			data.Base.Active[uid] = nil
		end
	end
end

function ShinyTransferService.BuyWithGems(player: Player, offerId: any)
	local data = PlayerDataService.Get(player)
	if not data then
		return false, "Dados ainda carregando."
	end
	if BattleService.IsInBattle(player) then
		return false, "N\u{e3}o d\u{e1} para comprar durante uma batalha."
	end
	local offer = if typeof(offerId) == "string" then Summon.ShinyTokenOffers[offerId] else nil
	if not offer then
		return false, "Oferta de Token Shiny inv\u{e1}lida."
	end
	local have = math.max(0, math.floor(tonumber(data.ShinyTokens) or 0))
	local cap = if data.DevInfinite == true then 99999 else (Summon.ShinyTokenMax or 999)
	if have + offer.Tokens > cap then
		return false, "Limite m\u{e1}ximo de Tokens Shiny atingido (" .. cap .. ")."
	end
	if data.DevInfinite ~= true and (data.Gems or 0) < offer.Gems then
		return false, string.format("Gemas insuficientes (precisa de %d gemas).", offer.Gems)
	end
	if data.DevInfinite ~= true then
		data.Gems -= offer.Gems
	end
	local given = ShinyTransferService.AddTokens(data, offer.Tokens)
	PlayerDataService.MarkChanged(player)
	task.spawn(PlayerDataService.SaveNow, player)
	return true, {
		Added = given,
		Tokens = data.ShinyTokens or 0,
		Gems = data.Gems or 0,
		Message = string.format("+%d Token%s Shiny adquirido%s!", given, if given > 1 then "s" else "", if given > 1 then "s" else ""),
	}
end

function ShinyTransferService.Transfer(player: Player, targetUid: any, donorUid: any)
	local data = PlayerDataService.Get(player)
	if not data then
		return false, "Dados ainda carregando."
	end
	if BattleService.IsInBattle(player) then
		return false, "N\u{e3}o d\u{e1} para transferir Shiny durante uma batalha."
	end
	if typeof(targetUid) ~= "string" or typeof(donorUid) ~= "string" then
		return false, "Selecione o her\u{f3}i receptor e o doador Shiny."
	end
	if targetUid == donorUid then
		return false, "O receptor e o doador Shiny precisam ser indiv\u{ed}duos diferentes."
	end
	local target = data.Collection and data.Collection[targetUid]
	local donor = data.Collection and data.Collection[donorUid]
	if not target then
		return false, "Her\u{f3}i receptor n\u{e3}o encontrado."
	end
	if not donor then
		return false, "C\u{f3}pia Shiny doadora n\u{e3}o encontrada."
	end
	local def = Characters.Get(target.CharacterId)
	if not def then
		return false, "Personagem inv\u{e1}lido."
	end
	if donor.CharacterId ~= target.CharacterId then
		return false, "A transfer\u{ea}ncia Shiny exige dois indiv\u{ed}duos da mesma esp\u{e9}cie (" .. def.Name .. ")."
	end
	if target.Variant == "Brilhante" then
		return false, def.Name .. " escolhido j\u{e1} \u{e9} Brilhante (Shiny)."
	end
	if donor.Variant ~= "Brilhante" then
		return false, "O personagem sacrificado precisa ser Brilhante (Shiny)."
	end
	local job = data.TrainingMachine and data.TrainingMachine.Job
	if typeof(job) == "table" and job.Uid == targetUid then
		return false, "Retire o receptor da C\u{e1}psula de Treino antes de transferir."
	end
	local lockReason = PlayerDataService.LockRunReason(data, targetUid)
	if lockReason then
		return false, lockReason
	end
	local prot, reason = isProtectedDonor(data, donorUid)
	if prot then
		return false, reason or "O doador Shiny est\u{e1} protegido."
	end

	local curTokens = math.max(0, math.floor(tonumber(data.ShinyTokens) or 0))
	if data.DevInfinite ~= true and curTokens < 1 then
		return false, "Voc\u{ea} precisa de 1 Token Shiny para realizar a transfer\u{ea}ncia."
	end
	local goldCost = Summon.ShinyTransferCost(def.Rarity)
	if data.DevInfinite ~= true and (data.Gold or 0) < goldCost then
		return false, string.format("Gold insuficiente (precisa de %d gold).", goldCost)
	end

	if data.DevInfinite ~= true then
		data.ShinyTokens = curTokens - 1
		data.Gold -= goldCost
	end

	detachFromBase(player, data, donorUid)
	data.Collection[donorUid] = nil
	target.Variant = "Brilhante"
	pcall(AlbumService.Record, data, target.CharacterId, "Brilhante")

	PlayerDataService.MarkChanged(player)
	task.spawn(PlayerDataService.SaveNow, player)

	local msg = string.format(
		"Brilho transferido! %s agora \u{e9} Brilhante (+10%% atributos, -1 Token Shiny, -%d gold).",
		def.Name,
		goldCost
	)
	return true, msg, {
		TargetUid = targetUid,
		CharacterId = target.CharacterId,
		CharacterName = def.Name,
		Cost = goldCost,
		TokensLeft = data.ShinyTokens or 0,
	}
end

local function guarded(fn)
	return function(player: Player, ...)
		if busy[player] then
			return false, "Aguarde."
		end
		busy[player] = true
		local ok, a, b, c = pcall(fn, player, ...)
		busy[player] = nil
		if not ok then
			warn("[ShinyTransfer] " .. tostring(a))
			return false, "Erro no servidor."
		end
		return a, b, c
	end
end

local function wirePrompt(openRE: RemoteEvent, inst: Instance?)
	if not inst or not inst:IsA("ProximityPrompt") or inst.Name ~= "ShinyTransferPrompt" then
		return
	end
	if wiredPrompts[inst] then
		return
	end
	wiredPrompts[inst] = true
	inst.Triggered:Connect(function(player)
		if BattleService.IsInBattle(player) then
			return
		end
		openRE:FireClient(player)
	end)
end

function ShinyTransferService.Init()
	local openRE = ensureRemote("RemoteEvent", "ShinyTransferOpen") :: RemoteEvent
	local transferRF = ensureRemote("RemoteFunction", "ShinyTransfer") :: RemoteFunction
	local buyRF = ensureRemote("RemoteFunction", "BuyShinyTokens") :: RemoteFunction
	transferRF.OnServerInvoke = guarded(ShinyTransferService.Transfer)
	buyRF.OnServerInvoke = guarded(ShinyTransferService.BuyWithGems)

	Players.PlayerRemoving:Connect(function(player)
		busy[player] = nil
	end)

	task.spawn(function()
		local map = workspace:WaitForChild("Map", 15)
		if not map then
			return
		end
		local shrine = map:FindFirstChild("ShinyTransferShrine") or map:WaitForChild("ShinyTransferShrine", 10)
		if shrine then
			for _, d in ipairs(shrine:GetDescendants()) do
				wirePrompt(openRE, d)
			end
			shrine.DescendantAdded:Connect(function(d)
				wirePrompt(openRE, d)
			end)
		end
		map.DescendantAdded:Connect(function(d)
			wirePrompt(openRE, d)
		end)
	end)
end

return ShinyTransferService
