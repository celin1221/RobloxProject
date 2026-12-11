--!strict
--[[
	SummonStageThemes: configuracao centralizada do Palco 3D de Banner de Invocacao (estilo Anime Vanguards).
	Define texturas VFX, paletas por anime (Todos, Naruto, OnePiece + presets prontos para futuros animes),
	diferenciacao visual entre Estrela Normal (Comum) e Estrela Premium, posicoes dos 3 pedestais e
	selecao automatica dos 3 destaques (1 Lendario no centro + 2 Epicos nas laterais, com fallback elegante).
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Characters = require(ReplicatedStorage:WaitForChild("Data"):WaitForChild("Characters"))
local SummonData = require(ReplicatedStorage:WaitForChild("Data"):WaitForChild("Summon"))

local Themes = {}

-- Coordenada isolada no espaco 3D (muito acima e fora do Mapa, Plots, Arenas e Refugios)
Themes.STAGE_ORIGIN = Vector3.new(0, 620, -600)

-- Texturas VFX exclusivas geradas via roblox-vfx (todas white-on-transparent para tintagem fiel)
Themes.Assets = {
	CelestialSeal = "rbxassetid://101536437178297",
	NarutoSeal = "rbxassetid://118713249222833",
	OnePieceCompass = "rbxassetid://70372901963639",
	SunburstRays = "rbxassetid://129754593309900",
	PillarGlow = "rbxassetid://83672903547497",
	LeafPetal = "rbxassetid://133426697336558",
	-- Texturas cel-anime ja enviadas no projeto
	GroundVortex = "rbxassetid://103301763929497",
	BeamRibbon = "rbxassetid://122049768303881",
	SparkShard = "rbxassetid://105200043049019",
	StarFlare = "rbxassetid://105042923162509",
	GlowFalloff = "rbxassetid://83184852649242",
	FlameGlow = "rbxassetid://138010377521833",
	ShockRing = "rbxassetid://127905458355753",
}

-- Cores de raridade para pilares de energia, aneis de chao e placas de nome
Themes.RarityColors = {
	Comum = {
		Main = Color3.fromRGB(165, 178, 198),
		Glow = Color3.fromRGB(205, 220, 240),
		Badge = Color3.fromRGB(85, 96, 114),
		Label = "COMUM",
	},
	Raro = {
		Main = Color3.fromRGB(58, 168, 255),
		Glow = Color3.fromRGB(130, 215, 255),
		Badge = Color3.fromRGB(36, 112, 204),
		Label = "RARO",
	},
	Epico = {
		Main = Color3.fromRGB(186, 86, 255),
		Glow = Color3.fromRGB(224, 155, 255),
		Badge = Color3.fromRGB(128, 46, 206),
		Label = "ÉPICO",
	},
	Lendario = {
		Main = Color3.fromRGB(255, 202, 48),
		Glow = Color3.fromRGB(255, 238, 150),
		Badge = Color3.fromRGB(218, 146, 18),
		Label = "LENDÁRIO",
	},
	Secreto = {
		Main = Color3.fromRGB(16, 16, 22),
		Glow = Color3.fromRGB(224, 32, 62),
		Badge = Color3.fromRGB(10, 10, 14),
		Label = "SECRETO",
	},
}

-- Layout dos 3 pedestais no palco (relativo ao STAGE_ORIGIN)
-- Camera fica em +Z olhando para -Z; personagens olham para +Z (em direcao a camera)
Themes.Slots = {
	{
		Key = "Left",
		Index = 1,
		Offset = Vector3.new(-6.5, 0.0, 1.4),
		YawDeg = 22, -- vira levemente para o centro/camera
		PedestalHeight = 1.0,
		PedestalRadius = 3.1,
		ScaleTargetHeight = 5.9,
		PoseName = "Left_GuardReady",
		IsHero = false,
		MaxAuraWidth = 4.6,
	},
	{
		Key = "Center",
		Index = 2,
		Offset = Vector3.new(0.0, 1.25, -0.4),
		YawDeg = 0, -- de frente imponente
		PedestalHeight = 2.25,
		PedestalRadius = 3.7,
		ScaleTargetHeight = 6.5,
		PoseName = "Center_HeroPower",
		IsHero = true,
		MaxAuraWidth = 5.6,
	},
	{
		Key = "Right",
		Index = 3,
		Offset = Vector3.new(6.5, 0.0, 1.4),
		YawDeg = -22, -- vira levemente para o centro/camera
		PedestalHeight = 1.0,
		PedestalRadius = 3.1,
		ScaleTargetHeight = 5.9,
		PoseName = "Right_RivalStance",
		IsHero = false,
		MaxAuraWidth = 4.6,
	},
}

-- Enquadramento da camera (relativo ao STAGE_ORIGIN)
Themes.Camera = {
	Position = Vector3.new(0, 6.7, 23.6),
	LookAt = Vector3.new(0, 4.9, -0.8),
	FieldOfView = 44,
	DriftX = 0.24,
	DriftY = 0.12,
	DriftFreq = 0.40,
}

export type StageTheme = {
	Id: string,
	Architecture: string,
	Title: string,
	Tagline: string,
	SealTexture: string,
	Primary: Color3,
	Secondary: Color3,
	Accent: Color3,
	FloorColor: Color3,
	FloorMaterial: Enum.Material,
	TrimColor: Color3,
	StoneColor: Color3,
	SkyTop: Color3,
	SkyMid: Color3,
	SkyHorizon: Color3,
	SunburstColor: Color3,
	AmbientParticle: {
		Texture: string,
		ColorA: Color3,
		ColorB: Color3,
		Rate: number,
		SizeMin: number,
		SizeMax: number,
		SpeedMin: number,
		SpeedMax: number,
		Accel: Vector3,
		LightEmission: number,
		LifetimeMin: number,
		LifetimeMax: number,
	},
	KeyLightColor: Color3,
	RimLightColor: Color3,
}

Themes.Presets = {
	Todos_Comum = {
		Id = "Todos_Comum",
		Architecture = "Shrine",
		Title = "SANTU\u{c1}RIO SAKURA DAS ESTRELAS",
		Tagline = "TODOS OS ANIMES \u{2022} INVOCA\u{c7}\u{c3}O COMUM",
		SealTexture = Themes.Assets.CelestialSeal,
		Primary = Color3.fromRGB(255, 206, 72),
		Secondary = Color3.fromRGB(255, 148, 198),
		Accent = Color3.fromRGB(255, 240, 178),
		FloorColor = Color3.fromRGB(34, 30, 58),
		FloorMaterial = Enum.Material.Cobblestone,
		TrimColor = Color3.fromRGB(246, 202, 86),
		StoneColor = Color3.fromRGB(52, 48, 82),
		SkyTop = Color3.fromRGB(11, 14, 42),
		SkyMid = Color3.fromRGB(26, 36, 92),
		SkyHorizon = Color3.fromRGB(78, 66, 136),
		SunburstColor = Color3.fromRGB(255, 218, 92),
		AmbientParticle = {
			Texture = Themes.Assets.LeafPetal,
			ColorA = Color3.fromRGB(255, 186, 218),
			ColorB = Color3.fromRGB(255, 224, 130),
			Rate = 24,
			SizeMin = 0.24,
			SizeMax = 0.56,
			SpeedMin = 1.1,
			SpeedMax = 2.6,
			Accel = Vector3.new(1.5, -0.55, 0.3),
			LightEmission = 0.72,
			LifetimeMin = 3.0,
			LifetimeMax = 5.2,
		},
		KeyLightColor = Color3.fromRGB(255, 238, 214),
		RimLightColor = Color3.fromRGB(255, 196, 92),
	},

	Todos_Premium = {
		Id = "Todos_Premium",
		Architecture = "Shrine",
		Title = "SANTU\u{c1}RIO CELESTIAL M\u{cd}TICO",
		Tagline = "TODOS OS ANIMES \u{2022} INVOCA\u{c7}\u{c3}O PREMIUM",
		SealTexture = Themes.Assets.CelestialSeal,
		Primary = Color3.fromRGB(194, 96, 255),
		Secondary = Color3.fromRGB(255, 208, 68),
		Accent = Color3.fromRGB(240, 192, 255),
		FloorColor = Color3.fromRGB(24, 16, 48),
		FloorMaterial = Enum.Material.Slate,
		TrimColor = Color3.fromRGB(255, 206, 74),
		StoneColor = Color3.fromRGB(44, 28, 76),
		SkyTop = Color3.fromRGB(14, 10, 44),
		SkyMid = Color3.fromRGB(58, 26, 118),
		SkyHorizon = Color3.fromRGB(142, 62, 188),
		SunburstColor = Color3.fromRGB(255, 214, 88),
		AmbientParticle = {
			Texture = Themes.Assets.StarFlare,
			ColorA = Color3.fromRGB(228, 162, 255),
			ColorB = Color3.fromRGB(255, 218, 95),
			Rate = 26,
			SizeMin = 0.24,
			SizeMax = 0.62,
			SpeedMin = 1.6,
			SpeedMax = 3.6,
			Accel = Vector3.new(0, 1.1, 0),
			LightEmission = 1.0,
			LifetimeMin = 2.2,
			LifetimeMax = 4.0,
		},
		KeyLightColor = Color3.fromRGB(255, 236, 255),
		RimLightColor = Color3.fromRGB(214, 128, 255),
	},

	Recrutas = {
		Id = "Recrutas",
		Architecture = "Academy",
		Title = "P\u{c1}TIO DOS RECRUTAS",
		Tagline = "BANNER INICIAL \u{2022} 100% COMUM \u{2022} 100 GOLD",
		SealTexture = Themes.Assets.CelestialSeal,
		Primary = Color3.fromRGB(52, 224, 174),
		Secondary = Color3.fromRGB(255, 208, 78),
		Accent = Color3.fromRGB(172, 255, 228),
		FloorColor = Color3.fromRGB(24, 38, 62),
		FloorMaterial = Enum.Material.Cobblestone,
		TrimColor = Color3.fromRGB(56, 222, 174),
		StoneColor = Color3.fromRGB(36, 54, 84),
		SkyTop = Color3.fromRGB(10, 22, 54),
		SkyMid = Color3.fromRGB(20, 62, 108),
		SkyHorizon = Color3.fromRGB(48, 152, 156),
		SunburstColor = Color3.fromRGB(118, 248, 206),
		AmbientParticle = {
			Texture = Themes.Assets.StarFlare,
			ColorA = Color3.fromRGB(108, 248, 202),
			ColorB = Color3.fromRGB(255, 224, 112),
			Rate = 22,
			SizeMin = 0.22,
			SizeMax = 0.54,
			SpeedMin = 1.4,
			SpeedMax = 3.0,
			Accel = Vector3.new(0, 0.9, 0),
			LightEmission = 1.0,
			LifetimeMin = 2.4,
			LifetimeMax = 4.2,
		},
		KeyLightColor = Color3.fromRGB(238, 255, 248),
		RimLightColor = Color3.fromRGB(72, 232, 184),
	},

	Naruto = {
		Id = "Naruto",
		Architecture = "Naruto",
		Title = "BANNER DA VILA DA FOLHA",
		Tagline = "VILA DA FOLHA \u{2022} SANTU\u{c1}RIO SHINOBI AO CREP\u{da}SCULO",
		SealTexture = Themes.Assets.NarutoSeal,
		Primary = Color3.fromRGB(255, 134, 34),
		Secondary = Color3.fromRGB(224, 52, 42),
		Accent = Color3.fromRGB(255, 216, 104),
		FloorColor = Color3.fromRGB(44, 34, 36),
		FloorMaterial = Enum.Material.Cobblestone,
		TrimColor = Color3.fromRGB(226, 62, 42),
		StoneColor = Color3.fromRGB(68, 54, 56),
		SkyTop = Color3.fromRGB(22, 14, 48),
		SkyMid = Color3.fromRGB(112, 38, 56),
		SkyHorizon = Color3.fromRGB(236, 118, 54),
		SunburstColor = Color3.fromRGB(255, 168, 52),
		AmbientParticle = {
			Texture = Themes.Assets.LeafPetal,
			ColorA = Color3.fromRGB(255, 152, 58),
			ColorB = Color3.fromRGB(255, 104, 128),
			Rate = 24,
			SizeMin = 0.28,
			SizeMax = 0.58,
			SpeedMin = 1.4,
			SpeedMax = 3.0,
			Accel = Vector3.new(2.2, -0.7, 0.4),
			LightEmission = 0.55,
			LifetimeMin = 3.2,
			LifetimeMax = 5.4,
		},
		KeyLightColor = Color3.fromRGB(255, 228, 198),
		RimLightColor = Color3.fromRGB(255, 138, 46),
	},

	OnePiece = {
		Id = "OnePiece",
		Architecture = "OnePiece",
		Title = "BANNER DOS MARES LIVRES",
		Tagline = "MARES LIVRES \u{2022} CONV\u{c9}S LUNAR DOS IMPERADORES",
		SealTexture = Themes.Assets.OnePieceCompass,
		Primary = Color3.fromRGB(56, 202, 255),
		Secondary = Color3.fromRGB(255, 204, 62),
		Accent = Color3.fromRGB(154, 240, 255),
		FloorColor = Color3.fromRGB(72, 46, 28),
		FloorMaterial = Enum.Material.WoodPlanks,
		TrimColor = Color3.fromRGB(246, 194, 64),
		StoneColor = Color3.fromRGB(52, 34, 22),
		SkyTop = Color3.fromRGB(10, 22, 62),
		SkyMid = Color3.fromRGB(22, 68, 136),
		SkyHorizon = Color3.fromRGB(64, 158, 214),
		SunburstColor = Color3.fromRGB(255, 220, 102),
		AmbientParticle = {
			Texture = Themes.Assets.StarFlare,
			ColorA = Color3.fromRGB(124, 232, 255),
			ColorB = Color3.fromRGB(255, 222, 108),
			Rate = 20,
			SizeMin = 0.22,
			SizeMax = 0.54,
			SpeedMin = 1.2,
			SpeedMax = 2.8,
			Accel = Vector3.new(1.4, 0.7, 0.3),
			LightEmission = 0.95,
			LifetimeMin = 2.5,
			LifetimeMax = 4.4,
		},
		KeyLightColor = Color3.fromRGB(234, 246, 255),
		RimLightColor = Color3.fromRGB(78, 210, 255),
	},

	Bleach = {
		Id = "Bleach",
		Architecture = "Bleach",
		Title = "BANNER DO REINO DAS ALMAS",
		Tagline = "REINO DAS ALMAS \u{2022} PAL\u{c1}CIO LUNAR ESPIRITUAL",
		SealTexture = Themes.Assets.CelestialSeal,
		Primary = Color3.fromRGB(62, 228, 255),
		Secondary = Color3.fromRGB(255, 162, 206),
		Accent = Color3.fromRGB(184, 248, 255),
		FloorColor = Color3.fromRGB(24, 28, 46),
		FloorMaterial = Enum.Material.Slate,
		TrimColor = Color3.fromRGB(64, 220, 248),
		StoneColor = Color3.fromRGB(40, 46, 70),
		SkyTop = Color3.fromRGB(8, 12, 32),
		SkyMid = Color3.fromRGB(18, 42, 86),
		SkyHorizon = Color3.fromRGB(48, 124, 176),
		SunburstColor = Color3.fromRGB(110, 236, 255),
		AmbientParticle = {
			Texture = Themes.Assets.LeafPetal,
			ColorA = Color3.fromRGB(255, 168, 210),
			ColorB = Color3.fromRGB(108, 238, 255),
			Rate = 26,
			SizeMin = 0.22,
			SizeMax = 0.52,
			SpeedMin = 1.6,
			SpeedMax = 3.4,
			Accel = Vector3.new(1.6, -0.35, 0.2),
			LightEmission = 0.9,
			LifetimeMin = 2.6,
			LifetimeMax = 4.6,
		},
		KeyLightColor = Color3.fromRGB(224, 244, 255),
		RimLightColor = Color3.fromRGB(74, 226, 255),
	},

	DragonBall = {
		Id = "DragonBall",
		Architecture = "DragonBall",
		Title = "BANNER DA ESFERA SUPREMA",
		Tagline = "ESFERA SUPREMA \u{2022} TEMPLO CELESTIAL DAS ESFERAS",
		SealTexture = Themes.Assets.CelestialSeal,
		Primary = Color3.fromRGB(255, 208, 44),
		Secondary = Color3.fromRGB(64, 212, 255),
		Accent = Color3.fromRGB(255, 245, 168),
		FloorColor = Color3.fromRGB(54, 52, 68),
		FloorMaterial = Enum.Material.Marble,
		TrimColor = Color3.fromRGB(255, 206, 54),
		StoneColor = Color3.fromRGB(86, 82, 98),
		SkyTop = Color3.fromRGB(12, 20, 56),
		SkyMid = Color3.fromRGB(30, 62, 118),
		SkyHorizon = Color3.fromRGB(188, 134, 58),
		SunburstColor = Color3.fromRGB(255, 224, 84),
		AmbientParticle = {
			Texture = Themes.Assets.SparkShard,
			ColorA = Color3.fromRGB(255, 224, 78),
			ColorB = Color3.fromRGB(108, 226, 255),
			Rate = 24,
			SizeMin = 0.22,
			SizeMax = 0.48,
			SpeedMin = 2.8,
			SpeedMax = 5.4,
			Accel = Vector3.new(0, 1.8, 0),
			LightEmission = 1.0,
			LifetimeMin = 1.8,
			LifetimeMax = 3.2,
		},
		KeyLightColor = Color3.fromRGB(255, 244, 214),
		RimLightColor = Color3.fromRGB(255, 212, 62),
	},

	JujutsuKaisen = {
		Id = "JujutsuKaisen",
		Architecture = "Jujutsu",
		Title = "BANNER DA ORDEM MALDITA",
		Tagline = "ORDEM MALDITA \u{2022} DOM\u{cd}NIO DO SANTU\u{c1}RIO CARMESIM",
		SealTexture = Themes.Assets.CelestialSeal,
		Primary = Color3.fromRGB(224, 48, 86),
		Secondary = Color3.fromRGB(178, 72, 255),
		Accent = Color3.fromRGB(255, 132, 164),
		FloorColor = Color3.fromRGB(18, 12, 24),
		FloorMaterial = Enum.Material.Slate,
		TrimColor = Color3.fromRGB(228, 44, 76),
		StoneColor = Color3.fromRGB(34, 22, 40),
		SkyTop = Color3.fromRGB(10, 6, 18),
		SkyMid = Color3.fromRGB(54, 14, 34),
		SkyHorizon = Color3.fromRGB(148, 24, 52),
		SunburstColor = Color3.fromRGB(238, 64, 96),
		AmbientParticle = {
			Texture = Themes.Assets.StarFlare,
			ColorA = Color3.fromRGB(255, 68, 108),
			ColorB = Color3.fromRGB(186, 84, 255),
			Rate = 24,
			SizeMin = 0.24,
			SizeMax = 0.56,
			SpeedMin = 1.5,
			SpeedMax = 3.4,
			Accel = Vector3.new(0, 1.25, 0),
			LightEmission = 1.0,
			LifetimeMin = 2.2,
			LifetimeMax = 3.8,
		},
		KeyLightColor = Color3.fromRGB(255, 224, 236),
		RimLightColor = Color3.fromRGB(242, 62, 104),
	},
}

function Themes.GetTheme(bannerId: string?, portalId: string?): StageTheme
	local bid = bannerId or "Todos"
	if bid == "Todos" then
		if portalId == "Premium" then
			return Themes.Presets.Todos_Premium
		end
		return Themes.Presets.Todos_Comum
	end
	local preset = Themes.Presets[bid]
	if preset then
		return preset
	end
	local bDef = SummonData.Banners and SummonData.Banners[bid]
	if bDef and bDef.Anime and Themes.Presets[bDef.Anime] then
		return Themes.Presets[bDef.Anime]
	end
	return if portalId == "Premium" then Themes.Presets.Todos_Premium else Themes.Presets.Todos_Comum
end

-- Ranking para escolha deterministica dos 3 personagens principais do banner
local RARITY_RANK: { [string]: number } = {
	Secreto = 5,
	Lendario = 4,
	Epico = 3,
	Raro = 2,
	Comum = 1,
}

-- Preferencia de desempate dentro da MESMA raridade (Epicos sempre vencem Raros automaticamente)
local PREFERRED_ORDER: { [string]: number } = {
	Sukuna = 120,
	San = 100,
	BarbaBranca = 95,
	Setero = 90,
	Byakuya = 88,
	Sarutobi = 85,
	Luffy = 80,
	Naruto = 78,
	Ichigo = 77,
	Nanami = 76,
	Freeza = 76,
	Zoro = 75,
	Sasuke = 72,
	Vegeta = 72,
	Renji = 71,
	Fushiguro = 71,
	Kakashi = 70,
	Todo = 70,
	Gohan = 70,
	Rukia = 69,
	Sanji = 68,
	Kaen = 66,
	Sora = 65,
	Lina = 64,
	Yomogi = 63,
	Raiko = 62,
	Tora = 61,
	Goro = 60,
	Bram = 59,
}

local function sortScore(id: string, def: any): number
	local customBonus = if def.PlaceholderColors == nil then 10000 else 0
	local prefBonus = (PREFERRED_ORDER[id] or 0) * 100
	return customBonus + prefBonus + (def.Power or def.BaseAttack or def.Attack or 0)
end

-- Retorna sempre 3 slots: { [1] = Left (Epico/Fallback), [2] = Center (Lendario), [3] = Right (Epico/Fallback) }
function Themes.ResolveFeatured(bannerId: string?, portalId: string?, weeklyLegendaryId: string?): { { Id: string, Def: any, SlotRole: string } }
	local bid = bannerId or "Todos"
	local bDef = SummonData.Banners and SummonData.Banners[bid]
	local animeFilter = bDef and bDef.Anime or nil

	local byRarity: { [string]: { { Id: string, Def: any } } } = {
		Lendario = {},
		Epico = {},
		Raro = {},
		Comum = {},
	}

	for id, def in pairs(Characters.List) do
		if not def.Prototype then
			if (not animeFilter) or def.Anime == animeFilter then
				local bucket = byRarity[def.Rarity]
				if bucket then
					table.insert(bucket, { Id = id, Def = def })
				end
			end
		end
	end

	for _, list in pairs(byRarity) do
		table.sort(list, function(a, b)
			local sa, sb = sortScore(a.Id, a.Def), sortScore(b.Id, b.Def)
			if sa ~= sb then
				return sa > sb
			end
			return a.Id < b.Id
		end)
	end

	-- 1. Centro: Lendario principal (em "Todos", prioriza o destaque semanal se estiver no pool; senao o topo dos Lendarios)
	local centerPick = nil
	if weeklyLegendaryId and weeklyLegendaryId ~= "" then
		for _, item in ipairs(byRarity.Lendario) do
			if item.Id == weeklyLegendaryId then
				centerPick = item
				break
			end
		end
	end
	if not centerPick then
		-- Para "Todos", prefere San se disponivel (lendario iconico com AuraVfx); para outros animes, primeiro Lendario
		if not animeFilter then
			for _, item in ipairs(byRarity.Lendario) do
				if item.Id == "San" then
					centerPick = item
					break
				end
			end
		end
		centerPick = centerPick or byRarity.Lendario[1] or byRarity.Epico[1] or byRarity.Raro[1] or byRarity.Comum[1]
	end

	local used: { [string]: boolean } = {}
	if centerPick then
		used[centerPick.Id] = true
	end

	-- 2. Laterais: 2 Epicos do banner (se o anime ainda tiver < 2 Epicos, completa com o maior Raro/Lendario restante)
	local sideCandidates: { { Id: string, Def: any } } = {}
	for _, rarity in ipairs({ "Epico", "Raro", "Lendario", "Comum" }) do
		for _, item in ipairs(byRarity[rarity]) do
			if not used[item.Id] then
				table.insert(sideCandidates, item)
			end
		end
	end

	local leftPick = sideCandidates[1]
	local rightPick = sideCandidates[2]

	-- Garante que mesmo em pools minusculos nao falte nenhum slot
	if not leftPick then
		leftPick = centerPick
	end
	if not rightPick then
		rightPick = leftPick or centerPick
	end

	local out = {}
	if leftPick then
		out[1] = { Id = leftPick.Id, Def = leftPick.Def, SlotRole = "FlankLeft" }
	end
	if centerPick then
		out[2] = { Id = centerPick.Id, Def = centerPick.Def, SlotRole = "HeroCenter" }
	end
	if rightPick then
		out[3] = { Id = rightPick.Id, Def = rightPick.Def, SlotRole = "FlankRight" }
	end
	return out
end

-- Poses heroicas de banner (graus; adaptadas automaticamente para I-Pose, A-Pose e Skinned Bones)
-- Regra confirmada no BaseClient:
--   UpperArm X+ = braco para frente/cima; LeftUpperArm Z- = abre para esquerda; RightUpperArm Z+ = abre para direita
--   Elbow X+ = dobra antebraco para frente/cima; Knee X- = dobra joelho para tras; UpperTorso X+ = peito erguido
Themes.Poses = {
	Center_HeroPower = {
		-- Postura Lendaria central: peito altivo, ombro direito levemente a frente com braco em poder/guarda, esquerdo firme junto ao corpo
		LowerTorso = { Y = 0.0, RX = -2, RY = -10, RZ = 0 },
		UpperTorso = { RX = 5, RY = 14, RZ = 0 },
		Head = { RX = -3, RY = -4, RZ = 2 },
		LeftUpperArm = { RX = -10, RY = 8, RZ = -9 },
		LeftLowerArm = { RX = 26, RY = 0, RZ = 0 },
		RightUpperArm = { RX = 38, RY = -14, RZ = 10 },
		RightLowerArm = { RX = 34, RY = 0, RZ = 0 },
		LeftUpperLeg = { RX = 9, RY = -6, RZ = -5 },
		LeftLowerLeg = { RX = -12, RY = 0, RZ = 0 },
		LeftFoot = { RX = 3, RY = 0, RZ = 0 },
		RightUpperLeg = { RX = -7, RY = 8, RZ = 5 },
		RightLowerLeg = { RX = -8, RY = 0, RZ = 0 },
		RightFoot = { RX = 12, RY = 0, RZ = 0 },
		BreathAmp = 0.9,
	},
	Left_GuardReady = {
		-- Flanco esquerdo: angulado para o centro, braco direito em guarda/punho confiante a frente, esquerdo recuado pronto
		LowerTorso = { Y = -0.04, RX = -3, RY = 14, RZ = 0 },
		UpperTorso = { RX = 3, RY = -12, RZ = -2 },
		Head = { RX = -2, RY = -8, RZ = 2 },
		LeftUpperArm = { RX = -16, RY = 6, RZ = -9 },
		LeftLowerArm = { RX = 28, RY = 0, RZ = 0 },
		RightUpperArm = { RX = 44, RY = -16, RZ = 8 },
		RightLowerArm = { RX = 38, RY = 0, RZ = 0 },
		LeftUpperLeg = { RX = -8, RY = -5, RZ = -6 },
		LeftLowerLeg = { RX = -10, RY = 0, RZ = 0 },
		LeftFoot = { RX = 14, RY = 0, RZ = 0 },
		RightUpperLeg = { RX = 12, RY = 5, RZ = 4 },
		RightLowerLeg = { RX = -15, RY = 0, RZ = 0 },
		RightFoot = { RX = 3, RY = 0, RZ = 0 },
		BreathAmp = 0.8,
	},
	Right_RivalStance = {
		-- Flanco direito: postura rival estilosa, braco esquerdo erguido em guarda/jutsu, direito relaxado junto a cintura/espada
		LowerTorso = { Y = -0.03, RX = -2, RY = -14, RZ = 0 },
		UpperTorso = { RX = 4, RY = 12, RZ = 2 },
		Head = { RX = -2, RY = 8, RZ = -2 },
		LeftUpperArm = { RX = 42, RY = 16, RZ = -8 },
		LeftLowerArm = { RX = 38, RY = 0, RZ = 0 },
		RightUpperArm = { RX = -14, RY = -6, RZ = 9 },
		RightLowerArm = { RX = 24, RY = 0, RZ = 0 },
		LeftUpperLeg = { RX = 12, RY = -5, RZ = -4 },
		LeftLowerLeg = { RX = -15, RY = 0, RZ = 0 },
		LeftFoot = { RX = 3, RY = 0, RZ = 0 },
		RightUpperLeg = { RX = -8, RY = 5, RZ = 6 },
		RightLowerLeg = { RX = -10, RY = 0, RZ = 0 },
		RightFoot = { RX = 14, RY = 0, RZ = 0 },
		BreathAmp = 0.8,
	},
}

return Themes
