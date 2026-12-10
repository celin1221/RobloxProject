--[[
	StarEvolutionService (Maquina 3D de Evolucao de Estrelas - Portao Oeste)
	- Abre StarEvolutionGui ao interagir com Workspace.Map.StarEvolutionShrine.StarMachine.InteractPoint.StarEvolutionPrompt.
	- Evolui um personagem escolhido a dedo (+1 estrela, ate 5, +5% atributos por estrela)
	  sacrificando exatamente 2 copias iguais escolhidas a dedo (total 3 copias) + custo em Gold
	  proporcional a raridade e ao nivel de estrela (Summon.StarEvolutionCost).
	- Protege Favoritos, personagens no Time ativo, em Treino na Capsula e Despertos contra sacrificio.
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
local BattleService = require(ServerScriptService:WaitForChild("Battle"):WaitForChild("BattleService"))
local Remotes = ReplicatedStorage:WaitForChild("Remotes")

local StarEvolutionService = {}
local busy: { [Player]: boolean } = {}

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

local function isProtectedSacrifice(data, uid: string): (boolean, string?)
	local m = data.Collection and data.Collection[uid]
	if not m then
		return true, "Personagem n\u{e3}o encontrado."
	end
	if m.Favorite == true then
		return true, "Personagem favorito n\u{e3}o pode ser sacrificado."
	end
	if m.Awakened == true then
		return true, "Personagem Desperto n\u{e3}o pode ser sacrificado."
	end
	if typeof(data.Team) == "table" and table.find(data.Team, uid) ~= nil then
		return true, "Remova do Time antes de sacrificar esta c\u{f3}pia."
	end
	local job = data.TrainingMachine and data.TrainingMachine.Job
	if typeof(job) == "table" and job.Uid == uid then
		return true, "Personagem est\u{e1} treinando na C\u{e1}psula."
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

function StarEvolutionService.Evolve(player: Player, targetUid: any, sacrificeUids: any)
	local data = PlayerDataService.Get(player)
	if not data then
		return false, "Dados ainda carregando."
	end
	if BattleService.IsInBattle(player) then
		return false, "N\u{e3}o d\u{e1} para evoluir estrelas durante a batalha."
	end
	if typeof(targetUid) ~= "string" then
		return false, "Escolha o her\u{f3}i principal para evoluir."
	end
	local target = data.Collection and data.Collection[targetUid]
	if not target then
		return false, "Her\u{f3}i principal n\u{e3}o encontrado."
	end
	local lockReason = PlayerDataService.LockRunReason(data, targetUid)
	if lockReason then
		return false, lockReason
	end
	local def = Characters.Get(target.CharacterId)
	if not def then
		return false, "Personagem inv\u{e1}lido."
	end
	local curStars = math.floor(tonumber(target.Stars) or 0)
	if curStars >= Summon.Stars.Max then
		return false, def.Name .. " j\u{e1} est\u{e1} no m\u{e1}ximo de estrelas (" .. Summon.Stars.Max .. ")."
	end

	local needSac = Summon.Stars.SacrificesPerStar or 2
	if typeof(sacrificeUids) ~= "table" or #sacrificeUids ~= needSac then
		return false, string.format("Selecione exatamente %d c\u{f3}pias iguais de %s para sacrificar.", needSac, def.Name)
	end

	local seen: { [string]: boolean } = { [targetUid] = true }
	local validated: { string } = {}
	for _, sUid in ipairs(sacrificeUids) do
		if typeof(sUid) ~= "string" or seen[sUid] then
			return false, "As c\u{f3}pias sacrificadas devem ser distintas do her\u{f3}i principal."
		end
		seen[sUid] = true
		local sm = data.Collection[sUid]
		if not sm then
			return false, "Uma das c\u{f3}pias selecionadas n\u{e3}o existe mais."
		end
		if sm.CharacterId ~= target.CharacterId then
			return false, "Todas as c\u{f3}pias sacrificadas devem ser iguais a " .. def.Name .. "."
		end
		local prot, reason = isProtectedSacrifice(data, sUid)
		if prot then
			return false, reason or "Uma das c\u{f3}pias est\u{e1} protegida."
		end
		table.insert(validated, sUid)
	end

	local cost = Summon.StarEvolutionCost(def.Rarity, curStars)
	if data.DevInfinite ~= true and (data.Gold or 0) < cost then
		return false, string.format("Gold insuficiente (precisa de %d gold).", cost)
	end

	if data.DevInfinite ~= true then
		data.Gold -= cost
	end
	for _, sUid in ipairs(validated) do
		detachFromBase(player, data, sUid)
		data.Collection[sUid] = nil
	end
	target.Stars = curStars + 1

	data.Tutorial = data.Tutorial or { Heals = 0, StarUps = 0, PassiveRolls = 0 }
	data.Tutorial.StarUps = (data.Tutorial.StarUps or 0) + 1

	PlayerDataService.MarkChanged(player)
	task.spawn(PlayerDataService.SaveNow, player)
	local msg = string.format(
		"%s evoluiu para %d Estrela%s! (+%d%% atributos, -%d gold)",
		def.Name,
		target.Stars,
		if target.Stars > 1 then "s" else "",
		target.Stars * math.floor(Summon.Stars.BonusPerStar * 100 + 0.5),
		cost
	)
	return true, msg, { TargetUid = targetUid, NewStars = target.Stars, Cost = cost }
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
			warn("[StarEvolution] " .. tostring(a))
			return false, "Erro no servidor."
		end
		return a, b, c
	end
end

function StarEvolutionService.Init()
	local openRE = ensureRemote("RemoteEvent", "StarEvolutionOpen") :: RemoteEvent
	local evolveRF = ensureRemote("RemoteFunction", "StarEvolve") :: RemoteFunction
	evolveRF.OnServerInvoke = guarded(StarEvolutionService.Evolve)

	Players.PlayerRemoving:Connect(function(player)
		busy[player] = nil
	end)

	-- Liga ProximityPrompt da Maquina 3D de Evolucao de Estrelas (Portao Oeste)
	task.spawn(function()
		local map = workspace:WaitForChild("Map", 15)
		local shrine = map and map:WaitForChild("StarEvolutionShrine", 15)
		local prompt = shrine and shrine:FindFirstChild("StarEvolutionPrompt", true)
		if prompt and prompt:IsA("ProximityPrompt") then
			prompt.Triggered:Connect(function(player)
				if BattleService.IsInBattle(player) then
					return
				end
				openRE:FireClient(player)
			end)
		else
			warn("[StarEvolution] StarEvolutionPrompt nao encontrado em Workspace.Map.StarEvolutionShrine")
		end
	end)
end

return StarEvolutionService
