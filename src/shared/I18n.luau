--[[
	I18n (Localizacao EN / PT-BR para Treinadores de Anime / Anime Trainers)
	- Detecta automaticamente LocalizationService.RobloxLocaleId ("pt*" -> "pt", demais -> "en").
	- Suporta troca manual em tempo real nas Configuracoes ("auto" | "pt" | "en").
	- Traduz dicionarios exatos (LocaleEN_Data + LocaleEN_UI), case-insensitive (preservando ALL CAPS),
	  RichText (<font>/<b/<s>), multi-linha (\n), separadores compostos (" · ", " | ", " • "),
	  padroes dinamicos (PATTERNS) e fallback lexical com cache memoizado O(1).
]]

local LocalizationService = game:GetService("LocalizationService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Data = ReplicatedStorage:WaitForChild("Data")
local LocaleData = require(Data:WaitForChild("LocaleEN_Data"))
local LocaleUI = require(Data:WaitForChild("LocaleEN_UI"))

local I18n = {}

local changedEv = Instance.new("BindableEvent")
I18n.Changed = changedEv.Event

local EXACT: { [string]: string } = {}
local EXACT_LOWER: { [string]: string } = {}

-- Mapa minusculo seguro para acentos PT-BR (Lua string.lower so converte ASCII)
local UPPER_TO_LOWER = {
	["Á"] = "á", ["À"] = "à", ["Â"] = "â", ["Ã"] = "ã",
	["É"] = "é", ["Ê"] = "ê", ["Í"] = "í",
	["Ó"] = "ó", ["Ô"] = "ô", ["Õ"] = "õ",
	["Ú"] = "ú", ["Ç"] = "ç",
}
local LOWER_TO_UPPER = {}
for u, l in pairs(UPPER_TO_LOWER) do
	LOWER_TO_UPPER[l] = u
end

local function ptLower(s: string): string
	local out = string.lower(s)
	for u, l in pairs(UPPER_TO_LOWER) do
		if string.find(out, u, 1, true) then
			out = string.gsub(out, u, l)
		end
	end
	return out
end

local function isAllUpper(s: string): boolean
	if #s < 2 then
		return false
	end
	local hasLetter = false
	for _, cp in utf8.codes(s) do
		local ch = utf8.char(cp)
		if (cp >= 97 and cp <= 122) or LOWER_TO_UPPER[ch] ~= nil then
			return false
		end
		if (cp >= 65 and cp <= 90) or UPPER_TO_LOWER[ch] ~= nil then
			hasLetter = true
		end
	end
	return hasLetter
end

local function registerTable(tbl: { [string]: string })
	for k, v in pairs(tbl) do
		EXACT[k] = v
		local lk = ptLower(k)
		if EXACT_LOWER[lk] == nil then
			EXACT_LOWER[lk] = v
		end
	end
end

registerTable(LocaleData.EXACT)
registerTable(LocaleUI.EXACT)

local PATTERNS = LocaleUI.PATTERNS
local FALLBACKS = LocaleUI.WORD_FALLBACKS

local currentMode: string = "auto" -- "auto" | "pt" | "en"
local currentLang: string = "pt" -- "pt" | "en"
local cache: { [string]: string } = {}
local cacheSize = 0
local MAX_CACHE = 4000

function I18n.GetSystemLang(): string
	local ok, loc = pcall(function()
		return LocalizationService.RobloxLocaleId
	end)
	local id = if ok and typeof(loc) == "string" then string.lower(loc) else ""
	if string.sub(id, 1, 2) == "pt" then
		return "pt"
	end
	return "en"
end

local function resolveLang(mode: string): string
	if mode == "pt" then
		return "pt"
	elseif mode == "en" then
		return "en"
	end
	return I18n.GetSystemLang()
end

currentLang = resolveLang(currentMode)

function I18n.GetMode(): string
	return currentMode
end

function I18n.Lang(): string
	return currentLang
end

function I18n.IsEnglish(): boolean
	return currentLang == "en"
end

function I18n.SetMode(mode: string?)
	local clean = if mode == "pt" or mode == "en" then mode else "auto"
	local nextLang = resolveLang(clean)
	local changed = (clean ~= currentMode) or (nextLang ~= currentLang)
	currentMode = clean
	currentLang = nextLang
	if changed then
		table.clear(cache)
		cacheSize = 0
		changedEv:Fire(currentLang, currentMode)
	end
end

local translateCore

local function lookupExact(s: string): string?
	local hit = EXACT[s]
	if hit ~= nil then
		return hit
	end
	local lhit = EXACT_LOWER[ptLower(s)]
	if lhit ~= nil then
		if isAllUpper(s) then
			return string.upper(lhit)
		end
		return lhit
	end
	return nil
end

local function applyPatterns(s: string): string?
	for _, entry in ipairs(PATTERNS) do
		local pat, fn = entry[1], entry[2]
		local c1, c2, c3, c4, c5, c6 = string.match(s, pat)
		if c1 ~= nil then
			local ok, out = pcall(fn, translateCore, c1, c2, c3, c4, c5, c6)
			if ok and typeof(out) == "string" then
				return out
			end
		end
	end
	return nil
end

local function translateRichSegments(s: string): string
	local out = {}
	local pos = 1
	local len = #s
	while pos <= len do
		local tagStart, tagEnd = string.find(s, "<[^>]+>", pos)
		if not tagStart then
			local seg = string.sub(s, pos)
			if #seg > 0 then
				table.insert(out, translateCore(seg))
			end
			break
		end
		if tagStart > pos then
			local seg = string.sub(s, pos, tagStart - 1)
			table.insert(out, translateCore(seg))
		end
		table.insert(out, string.sub(s, tagStart, tagEnd))
		pos = tagEnd + 1
	end
	return table.concat(out)
end

local function applyWordFallbacks(s: string): string
	local out = s
	for _, pair in ipairs(FALLBACKS) do
		out = string.gsub(out, pair[1], pair[2])
	end
	return out
end

local SEPARATORS = { "  ·  ", " · ", "  |  ", " | ", " • " }

translateCore = function(raw: string): string
	if typeof(raw) ~= "string" or #raw == 0 then
		return raw
	end
	-- Ignora numeros/pontuacao pura
	if string.match(raw, "^[%d%s%.,:%%%+%-/xX%(%)%[%]!?|·]+$") then
		return raw
	end

	-- Preserva espacos nas pontas para segmentos RichText/concatenados
	local lead, body, trail = string.match(raw, "^(%s*)(.-)(%s*)$")
	if not body or #body == 0 then
		return raw
	end

	local direct = lookupExact(body)
	if direct ~= nil then
		return lead .. direct .. trail
	end

	local patHit = applyPatterns(body)
	if patHit ~= nil then
		return lead .. patHit .. trail
	end

	-- Multi-linha: traduz cada linha separadamente
	if string.find(body, "\n", 1, true) then
		local lines = string.split(body, "\n")
		for i, ln in ipairs(lines) do
			lines[i] = translateCore(ln)
		end
		return lead .. table.concat(lines, "\n") .. trail
	end

	-- RichText (<font>, <b>, <s>): traduz os trechos de texto preservando as tags intactas
	if string.find(body, "<", 1, true) and string.find(body, ">", 1, true) then
		return lead .. translateRichSegments(body) .. trail
	end

	-- Strings compostas separadas por " · ", " | " ou " • "
	for _, sep in ipairs(SEPARATORS) do
		if string.find(body, sep, 1, true) then
			local parts = string.split(body, sep)
			local changedAny = false
			for i, part in ipairs(parts) do
				local trPart = translateCore(part)
				if trPart ~= part then
					changedAny = true
				end
				parts[i] = trPart
			end
			if changedAny then
				return lead .. table.concat(parts, sep) .. trail
			end
		end
	end

	-- Frases compostas separadas por ". " (ex.: Moves.Describe de 2 sentencas, notificacoes longas)
	if string.find(body, ". ", 1, true) then
		local rawParts = string.split(body, ". ")
		if #rawParts > 1 then
			local rebuilt = {}
			local changedAny = false
			for i, part in ipairs(rawParts) do
				local piece = if i < #rawParts then (part .. ".") else part
				local trPiece = translateCore(piece)
				if trPiece ~= piece then
					changedAny = true
				end
				table.insert(rebuilt, trPiece)
			end
			if changedAny then
				return lead .. table.concat(rebuilt, " ") .. trail
			end
		end
	end

	-- Fallback lexical seguro
	local fb = applyWordFallbacks(body)
	return lead .. fb .. trail
end

-- API publica: traduz para o idioma ativo (ou retorna original em O(1) quando PT-BR)
function I18n.Translate(text: string): string
	if currentLang ~= "en" or typeof(text) ~= "string" or #text == 0 then
		return text
	end
	local cached = cache[text]
	if cached ~= nil then
		return cached
	end
	local res = translateCore(text)
	if cacheSize >= MAX_CACHE then
		table.clear(cache)
		cacheSize = 0
	end
	cache[text] = res
	cacheSize += 1
	return res
end

-- Traduz explicitamente para ingles independentemente do idioma atual (util para testes e auditoria)
function I18n.ToEnglish(text: string): string
	if typeof(text) ~= "string" or #text == 0 then
		return text
	end
	return translateCore(text)
end

return I18n
