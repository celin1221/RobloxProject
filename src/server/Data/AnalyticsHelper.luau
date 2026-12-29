--[[
	AnalyticsHelper (Pre-Lancamento — Telemetria oficial Roblox AnalyticsService)
	- Funil de Onboarding (passos 1..12: ProfileLoaded, StarterChosen, StarterTrack 1..10),
	  deduplicado por jogador em data.Analytics.Steps para nunca duplicar passo.
	- Economia (Gold, Gems, PassiveTokens, ShinyTokens — Sink e Source).
	- Eventos Customizados de marcos (GymWin, InfiniteFloor, SecretPull, ShinyPull, RaidWin, AfkRejoin).
	Tudo isolado em pcall para nunca interromper gameplay (inclusive no Studio offline).
]]

local AnalyticsService = game:GetService("AnalyticsService")

local AnalyticsHelper = {}

local TX_MAP = {
	Gameplay = Enum.AnalyticsEconomyTransactionType.Gameplay,
	Shop = Enum.AnalyticsEconomyTransactionType.Shop,
	IAP = Enum.AnalyticsEconomyTransactionType.IAP,
	ContextualPurchase = Enum.AnalyticsEconomyTransactionType.ContextualPurchase,
	TimedReward = Enum.AnalyticsEconomyTransactionType.TimedReward,
	Onboarding = Enum.AnalyticsEconomyTransactionType.Onboarding,
}

-- Registra passo unico do funil de onboarding (deduplicado em data.Analytics.Steps)
function AnalyticsHelper.LogOnboardingStep(player: Player?, data: any?, stepNumber: number, stepName: string): boolean
	if not player or typeof(stepNumber) ~= "number" or typeof(stepName) ~= "string" or #stepName == 0 then
		return false
	end
	local stepsMap = nil
	if typeof(data) == "table" then
		data.Analytics = data.Analytics or { Steps = {} }
		data.Analytics.Steps = data.Analytics.Steps or {}
		stepsMap = data.Analytics.Steps
		if stepsMap[stepName] then
			return false
		end
	end
	local ok = pcall(function()
		AnalyticsService:LogOnboardingFunnelStepEvent(player, math.floor(stepNumber), stepName)
	end)
	if stepsMap then
		stepsMap[stepName] = os.time()
	end
	return ok
end

-- Registra fluxo de economia (Sink = gasto, Source = ganho)
function AnalyticsHelper.LogEconomy(
	player: Player?,
	flowType: string,
	currencyType: string,
	amount: number,
	endingBalance: number,
	transactionType: string?,
	itemSku: string?
): boolean
	if not player or typeof(amount) ~= "number" or amount <= 0 then
		return false
	end
	local flow = if flowType == "Sink"
		then Enum.AnalyticsEconomyFlowType.Sink
		else Enum.AnalyticsEconomyFlowType.Source
	local tx = TX_MAP[transactionType or "Gameplay"] or Enum.AnalyticsEconomyTransactionType.Gameplay
	local amt = math.max(1, math.floor(amount + 0.5))
	local bal = math.max(0, math.floor((tonumber(endingBalance) or 0) + 0.5))
	local ok = pcall(function()
		AnalyticsService:LogEconomyEvent(player, flow, tostring(currencyType or "Gold"), amt, bal, tx.Name, itemSku)
	end)
	return ok
end

-- Registra evento customizado de marco (GymWin, InfiniteFloor, SecretPull, ShinyPull, RaidWin, AfkRejoin)
function AnalyticsHelper.LogCustom(player: Player?, eventName: string, value: number?): boolean
	if not player or typeof(eventName) ~= "string" or #eventName == 0 then
		return false
	end
	local ok = pcall(function()
		AnalyticsService:LogCustomEvent(player, eventName, tonumber(value) or 1)
	end)
	return ok
end

return AnalyticsHelper
