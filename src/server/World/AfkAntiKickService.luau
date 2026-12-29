--[[
	AfkAntiKickService (Pre-Lancamento — Sistema Anti-AFK Oficial via TeleportService)
	- Permite farm AFK dentro do jogo com Base e Maquina de Treinamento a 100% sem desconexao de 20 min.
	- Cliente dispara RequestAfkReconnect aos 18 min de inatividade (se Settings.AutoAfkRejoin ~= false).
	- Servidor valida cooldown (>= 60s), bloqueia durante Batalha/Raid/Torre, credita Base online,
	  carimba Maquina de Treino, salva imediatamente (SaveNow) e chama TeleportService:Teleport para o
	  mesmo PlaceId com { AfkRejoin = true }. No Studio responde de forma segura sem erro.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerScriptService = game:GetService("ServerScriptService")
local TeleportService = game:GetService("TeleportService")

local DataSvc = ServerScriptService:WaitForChild("Data")
local PlayerDataService = require(DataSvc:WaitForChild("PlayerDataService"))
local AnalyticsHelper = require(DataSvc:WaitForChild("AnalyticsHelper"))
local EconomySvc = ServerScriptService:WaitForChild("Economy")
local BaseService = require(EconomySvc:WaitForChild("BaseService"))
local TrainingService = require(EconomySvc:WaitForChild("TrainingService"))
local BattleService = require(ServerScriptService:WaitForChild("Battle"):WaitForChild("BattleService"))
local RaidService = require(ServerScriptService:WaitForChild("World"):WaitForChild("RaidService"))

local Remotes = ReplicatedStorage:WaitForChild("Remotes")

local AfkAntiKickService = {}

local COOLDOWN = 60
local lastReconnect: { [Player]: number } = {}

local function getTowerService()
	local folder = ServerScriptService:FindFirstChild("Tower")
	local mod = folder and folder:FindFirstChild("TowerService")
	if mod and mod:IsA("ModuleScript") then
		local ok, svc = pcall(require, mod)
		if ok then
			return svc
		end
	end
	return nil
end

local function ensureRemote(): RemoteEvent
	local existing = Remotes:FindFirstChild("RequestAfkReconnect")
	if existing and existing:IsA("RemoteEvent") then
		return existing
	end
	local ev = Instance.new("RemoteEvent")
	ev.Name = "RequestAfkReconnect"
	ev.Parent = Remotes
	return ev
end

function AfkAntiKickService.CanReconnect(player: Player): (boolean, string?)
	if not player or not player.Parent then
		return false, "Jogador indispon\u{ed}vel."
	end
	local data = PlayerDataService.Get(player)
	if not data then
		return false, "Perfil ainda carregando."
	end
	if data.Settings and data.Settings.AutoAfkRejoin == false then
		return false, "Anti-AFK desativado nas Configura\u{e7}\u{f5}es."
	end
	if BattleService.IsInBattle(player) then
		return false, "Em batalha."
	end
	if RaidService.IsInRaid(player) then
		return false, "Em Raid Global."
	end
	local towerSvc = getTowerService()
	if towerSvc and typeof(towerSvc.IsRunning) == "function" and towerSvc.IsRunning(player) then
		return false, "Na Torre."
	end
	local t = os.clock()
	if lastReconnect[player] and (t - lastReconnect[player]) < COOLDOWN then
		return false, "Aguarde o intervalo do Anti-AFK."
	end
	return true, nil
end

function AfkAntiKickService.RequestReconnect(player: Player): (boolean, string)
	local okCan, reason = AfkAntiKickService.CanReconnect(player)
	if not okCan then
		return false, reason or "Indispon\u{ed}vel."
	end
	lastReconnect[player] = os.clock()
	local data = PlayerDataService.Get(player)
	if data then
		BaseService.Accrue(data, false, true, player)
		TrainingService.StampOnline(data)
		PlayerDataService.MarkChanged(player)
		PlayerDataService.SaveNow(player)
	end
	AnalyticsHelper.LogCustom(player, "AfkRejoin", 1)

	if RunService:IsStudio() then
		Remotes.Notify:FireClient(player, "Anti-AFK validado (no servidor publicado reconecta automaticamente aos 18 min).")
		return true, "StudioSim"
	end

	local okTp, err = pcall(function()
		TeleportService:Teleport(game.PlaceId, player, { AfkRejoin = true })
	end)
	if not okTp then
		warn("[AfkAntiKick] Teleport falhou para " .. player.Name .. ": " .. tostring(err))
		lastReconnect[player] = os.clock() - (COOLDOWN - 20)
		Remotes.Notify:FireClient(player, "Reconex\u{e3}o Anti-AFK temporariamente indispon\u{ed}vel; tentando novamente em breve.")
		return false, tostring(err)
	end
	return true, "Teleporting"
end

function AfkAntiKickService.Init()
	local remote = ensureRemote()
	remote.OnServerEvent:Connect(function(player)
		AfkAntiKickService.RequestReconnect(player)
	end)
	Players.PlayerRemoving:Connect(function(player)
		lastReconnect[player] = nil
	end)
end

return AfkAntiKickService
