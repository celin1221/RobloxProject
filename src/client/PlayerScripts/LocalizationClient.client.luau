--[[
	LocalizationClient (Localizacao ao vivo EN / PT-BR em toda a UI e no Mapa 3D)
	- Sincroniza ReplicatedStorage/I18n com ClientSettings.Current.Language ("auto" | "pt" | "en").
	- Rastreia automaticamente todos os TextLabel, TextButton e TextBox (PlaceholderText) em PlayerGui
	  e todos os ProximityPrompt, TextLabel e TextButton em Workspace (placas 3D, placares, santuarios,
	  capsula de treino, monolito de raid e portais).
	- Guarda o texto original PT-BR em weak tables para que a troca de idioma (PT-BR <-> EN) ocorra
	  ao vivo no mesmo frame, de forma 100% reversivel e sem loops.
	- Respeita o atributo NoLocalize = true em qualquer instancia ou ancestral.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local player = Players.LocalPlayer
if not player then
	return
end
local pg = player:WaitForChild("PlayerGui", 15)
if not pg then
	return
end

local I18n = require(ReplicatedStorage:WaitForChild("I18n"))
local CS = require(ReplicatedStorage:WaitForChild("ClientSettings"))

CS.start()

local origText: { [Instance]: string } = setmetatable({}, { __mode = "k" }) :: any
local origPlaceholder: { [Instance]: string } = setmetatable({}, { __mode = "k" }) :: any
local origAction: { [Instance]: string } = setmetatable({}, { __mode = "k" }) :: any
local origObject: { [Instance]: string } = setmetatable({}, { __mode = "k" }) :: any
local writing: { [Instance]: boolean } = setmetatable({}, { __mode = "k" }) :: any
local tracked: { [Instance]: boolean } = setmetatable({}, { __mode = "k" }) :: any

local function isSkipped(inst: Instance): boolean
	local cur: Instance? = inst
	while cur and cur ~= pg and cur ~= workspace do
		if cur:GetAttribute("NoLocalize") == true or cur.Name == "LoadingScreenGui" then
			return true
		end
		cur = cur.Parent
	end
	return false
end

local function applyText(inst: TextLabel | TextButton)
	local src = origText[inst]
	if src == nil or not inst.Parent or isSkipped(inst) then
		return
	end
	local target = I18n.Translate(src)
	if inst.Text ~= target then
		writing[inst] = true
		inst.Text = target
		writing[inst] = nil
	end
end

local function applyPlaceholder(inst: TextBox)
	local src = origPlaceholder[inst]
	if src == nil or not inst.Parent or isSkipped(inst) then
		return
	end
	local target = I18n.Translate(src)
	if inst.PlaceholderText ~= target then
		writing[inst] = true
		inst.PlaceholderText = target
		writing[inst] = nil
	end
end

local function applyPrompt(prompt: ProximityPrompt)
	if not prompt.Parent or isSkipped(prompt) then
		return
	end
	local act = origAction[prompt]
	if act ~= nil then
		local tAct = I18n.Translate(act)
		if prompt.ActionText ~= tAct then
			writing[prompt] = true
			prompt.ActionText = tAct
			writing[prompt] = nil
		end
	end
	local obj = origObject[prompt]
	if obj ~= nil then
		local tObj = I18n.Translate(obj)
		if prompt.ObjectText ~= tObj then
			writing[prompt] = true
			prompt.ObjectText = tObj
			writing[prompt] = nil
		end
	end
end

local function trackInstance(inst: Instance)
	if tracked[inst] or isSkipped(inst) then
		return
	end
	if inst:IsA("TextLabel") or inst:IsA("TextButton") then
		tracked[inst] = true
		origText[inst] = inst.Text
		applyText(inst)
		inst:GetPropertyChangedSignal("Text"):Connect(function()
			if writing[inst] or isSkipped(inst) then
				return
			end
			local cur = inst.Text
			local prevOrig = origText[inst]
			if prevOrig ~= nil and I18n.Translate(prevOrig) == cur then
				return
			end
			origText[inst] = cur
			applyText(inst)
		end)
	elseif inst:IsA("TextBox") then
		tracked[inst] = true
		origPlaceholder[inst] = inst.PlaceholderText
		applyPlaceholder(inst)
		inst:GetPropertyChangedSignal("PlaceholderText"):Connect(function()
			if writing[inst] or isSkipped(inst) then
				return
			end
			local cur = inst.PlaceholderText
			local prevOrig = origPlaceholder[inst]
			if prevOrig ~= nil and I18n.Translate(prevOrig) == cur then
				return
			end
			origPlaceholder[inst] = cur
			applyPlaceholder(inst)
		end)
	elseif inst:IsA("ProximityPrompt") then
		tracked[inst] = true
		origAction[inst] = inst.ActionText
		origObject[inst] = inst.ObjectText
		applyPrompt(inst)
		inst:GetPropertyChangedSignal("ActionText"):Connect(function()
			if writing[inst] or isSkipped(inst) then
				return
			end
			local cur = inst.ActionText
			local prevOrig = origAction[inst]
			if prevOrig ~= nil and I18n.Translate(prevOrig) == cur then
				return
			end
			origAction[inst] = cur
			applyPrompt(inst)
		end)
		inst:GetPropertyChangedSignal("ObjectText"):Connect(function()
			if writing[inst] or isSkipped(inst) then
				return
			end
			local cur = inst.ObjectText
			local prevOrig = origObject[inst]
			if prevOrig ~= nil and I18n.Translate(prevOrig) == cur then
				return
			end
			origObject[inst] = cur
			applyPrompt(inst)
		end)
	end
end

local function refreshAllTracked()
	pg:SetAttribute("GameLang", I18n.Lang())
	pg:SetAttribute("GameLangMode", I18n.GetMode())
	for inst in pairs(origText) do
		if inst.Parent then
			applyText(inst :: any)
		end
	end
	for inst in pairs(origPlaceholder) do
		if inst.Parent then
			applyPlaceholder(inst :: any)
		end
	end
	for inst in pairs(origAction) do
		if inst.Parent then
			applyPrompt(inst :: any)
		end
	end
end

-- Sincroniza idioma com Configuracoes (salvas no perfil + atributo reativo PlayerGui.Language)
local initialMode = pg:GetAttribute("Language") or CS.Current.Language or "auto"
I18n.SetMode(initialMode)
pg:SetAttribute("GameLang", I18n.Lang())
pg:SetAttribute("GameLangMode", I18n.GetMode())

CS.Changed:Connect(function(cur)
	I18n.SetMode(cur and cur.Language or "auto")
end)
pg:GetAttributeChangedSignal("Language"):Connect(function()
	local attrLang = pg:GetAttribute("Language")
	if typeof(attrLang) == "string" then
		I18n.SetMode(attrLang)
	end
end)

I18n.Changed:Connect(refreshAllTracked)

-- Rastreia toda a PlayerGui (atual + futura)
for _, d in ipairs(pg:GetDescendants()) do
	if d:IsA("TextLabel") or d:IsA("TextButton") or d:IsA("TextBox") then
		trackInstance(d)
	end
end
pg.DescendantAdded:Connect(function(d)
	if d:IsA("TextLabel") or d:IsA("TextButton") or d:IsA("TextBox") then
		trackInstance(d)
	end
end)

-- Rastreia prompts 3D e placas SurfaceGui/BillboardGui em Workspace (atual + futura)
for _, d in ipairs(workspace:GetDescendants()) do
	if d:IsA("ProximityPrompt") or d:IsA("TextLabel") or d:IsA("TextButton") then
		trackInstance(d)
	end
end
workspace.DescendantAdded:Connect(function(d)
	if d:IsA("ProximityPrompt") or d:IsA("TextLabel") or d:IsA("TextButton") then
		trackInstance(d)
	end
end)
