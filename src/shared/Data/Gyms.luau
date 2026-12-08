--[[
	Gyms (Data/Gyms - Ginasios de Anime dentro da Torre)
	So dados; a logica da corrida e recompensas fica em ServerScriptService/Tower/TowerService.

	Cada Ginasio representa uma colecao de anime com uma mini-trilha de 3 lutas (1x1 ou 2x2):
	  1. Desafio 1 (2 personagens)
	  2. Desafio 2 (4 personagens)
	  3. Lider do Ginasio (elenco completo de 6 personagens do anime)

	Ao vencer o Lider:
	  - Conquista permanentemente a Insignia do Ginasio (`data.GymsCleared[gymId] = true`).
	  - Desbloqueia o Banner daquele anime no Portal de Invocacao (`data.UnlockedBanners[anime] = true`).
	  - Se o jogador ja desbloqueou o banner pelo personagem inicial (Luffy / Naruto / Ichigo),
	    vencer o ginasio entrega a Insignia + recompensa de primeira vitoria (Gold e Gemas).
]]

local Gyms = {}

Gyms.Order = { "Naruto", "OnePiece", "Bleach", "JujutsuKaisen", "DragonBall" }

Gyms.List = {
	Naruto = {
		Id = "Naruto",
		Tier = 1,
		Anime = "Naruto",
		BannerId = "Naruto",
		Name = "Gin\u{e1}sio da Folha",
		AnimeName = "Vila da Folha",
		LeaderName = "Mestre Hiruzo",
		BadgeName = "Ins\u{ed}gnia da Folha",
		BadgeIcon = "insignia_naruto",
		Color = "orange",
		Accent = Color3.fromRGB(255, 138, 43),
		RecommendedLevel = 10,
		FirstReward = { Gold = 2500, Gems = 8, Items = { "DoceRaro" } },
		RepeatReward = { Gold = 1200 },
		Stages = {
			{
				Title = "Aprendiz Shinobi",
				AI = "Facil",
				Level = 7,
				Team = { "Sakura", "Shikamaru" },
			},
			{
				Title = "Capit\u{e3}o da Folha",
				AI = "Facil",
				Level = 9,
				Team = { "Sakura", "Shikamaru", "Kakashi" },
			},
			{
				Title = "Mestre da Folha",
				AI = "Medio",
				Level = 11,
				Team = { "Sakura", "Shikamaru", "Kakashi", "Sasuke", "Sarutobi" },
			},
		},
	},
	OnePiece = {
		Id = "OnePiece",
		Tier = 2,
		Anime = "OnePiece",
		BannerId = "OnePiece",
		Name = "Gin\u{e1}sio dos Mares",
		AnimeName = "Mares Livres",
		LeaderName = "Barba Alva",
		BadgeName = "Ins\u{ed}gnia dos Mares",
		BadgeIcon = "insignia_onepiece",
		Color = "blue",
		Accent = Color3.fromRGB(56, 178, 255),
		RecommendedLevel = 15,
		FirstReward = { Gold = 4500, Gems = 12, Items = { "DoceRaro" } },
		RepeatReward = { Gold = 2200 },
		Stages = {
			{
				Title = "Tripulante Novato",
				AI = "Facil",
				Level = 12,
				Team = { "Nami", "Usopp" },
			},
			{
				Title = "Imediato dos Mares",
				AI = "Medio",
				Level = 14,
				Team = { "Nami", "Usopp", "Zoro", "Sanji" },
			},
			{
				Title = "Imperador dos Mares",
				AI = "Medio",
				Level = 16,
				Team = { "Nami", "Usopp", "Zoro", "Sanji", "Luffy", "BarbaBranca" },
			},
		},
	},
	Bleach = {
		Id = "Bleach",
		Tier = 3,
		Anime = "Bleach",
		BannerId = "Bleach",
		Name = "Gin\u{e1}sio das Almas",
		AnimeName = "Reino das Almas",
		LeaderName = "Capit\u{e3}o Byakuren",
		BadgeName = "Ins\u{ed}gnia Ceifadora",
		BadgeIcon = "insignia_bleach",
		Color = "teal",
		Accent = Color3.fromRGB(48, 212, 232),
		RecommendedLevel = 20,
		FirstReward = { Gold = 7500, Gems = 15, Items = { "DoceEpico" } },
		RepeatReward = { Gold = 3500 },
		Stages = {
			{
				Title = "Oficial da Divis\u{e3}o",
				AI = "Facil",
				Level = 17,
				Team = { "Chad", "Uryu" },
			},
			{
				Title = "Tenente Espiritual",
				AI = "Medio",
				Level = 19,
				Team = { "Chad", "Uryu", "Rukia", "Renji" },
			},
			{
				Title = "L\u{ed}der das Almas",
				AI = "Dificil",
				Level = 21,
				Team = { "Chad", "Uryu", "Rukia", "Renji", "Ichigo", "Byakuya" },
			},
		},
	},
	JujutsuKaisen = {
		Id = "JujutsuKaisen",
		Tier = 4,
		Anime = "JujutsuKaisen",
		BannerId = "JujutsuKaisen",
		Name = "Gin\u{e1}sio das Maldi\u{e7}\u{f5}es",
		AnimeName = "Ordem Maldita",
		LeaderName = "Mestre Setero",
		BadgeName = "Ins\u{ed}gnia Amaldi\u{e7}oada",
		BadgeIcon = "insignia_jujutsu",
		Color = "purple",
		Accent = Color3.fromRGB(178, 72, 255),
		RecommendedLevel = 25,
		FirstReward = { Gold = 11000, Gems = 20, Items = { "DoceEpico" } },
		RepeatReward = { Gold = 5000 },
		Stages = {
			{
				Title = "Calouro Feiticeiro",
				AI = "Facil",
				Level = 22,
				Team = { "Nobara", "Itadori" },
			},
			{
				Title = "Feiticeiro Grau 1",
				AI = "Medio",
				Level = 24,
				Team = { "Nobara", "Itadori", "Fushiguro", "Todo" },
			},
			{
				Title = "L\u{ed}der do Infinito",
				AI = "Dificil",
				Level = 26,
				Team = { "Nobara", "Itadori", "Todo", "Fushiguro", "Nanami", "Setero" },
			},
		},
	},
	DragonBall = {
		Id = "DragonBall",
		Tier = 5,
		Anime = "DragonBall",
		BannerId = "DragonBall",
		Name = "Gin\u{e1}sio da Esfera",
		AnimeName = "Esfera Suprema",
		LeaderName = "Mestre San",
		BadgeName = "Ins\u{ed}gnia da Esfera",
		BadgeIcon = "insignia_dragonball",
		Color = "lendario",
		Accent = Color3.fromRGB(255, 204, 44),
		RecommendedLevel = 30,
		FirstReward = { Gold = 15000, Gems = 25, Items = { "DoceEpico" } },
		RepeatReward = { Gold = 6500 },
		Stages = {
			{
				Title = "Disc\u{ed}pulo da Tartaruga",
				AI = "Facil",
				Level = 26,
				Team = { "Piccolo", "Kuririn" },
			},
			{
				Title = "Guerreiro Estelar",
				AI = "Medio",
				Level = 28,
				Team = { "Piccolo", "Kuririn", "Vegeta", "Gohan" },
			},
			{
				Title = "L\u{ed}der Supremo",
				AI = "Dificil",
				Level = 30,
				Team = { "Piccolo", "Kuririn", "Gohan", "Vegeta", "Freeza", "San" },
			},
		},
	},
}

function Gyms.Get(id: string?)
	return if typeof(id) == "string" then Gyms.List[id] else nil
end

function Gyms.Index(id: string?): number
	if typeof(id) ~= "string" then
		return 0
	end
	return table.find(Gyms.Order, id) or 0
end

-- Retorna o Ginasio imediatamente anterior na progressao obrigatoria (nil para o 1o ginasio)
function Gyms.PreviousGym(id: string?)
	local idx = Gyms.Index(id)
	if idx <= 1 then
		return nil
	end
	return Gyms.List[Gyms.Order[idx - 1]]
end

-- Confere se o ginasio esta liberado (exige ter vencido o ginasio anterior em GymsCleared)
function Gyms.IsUnlocked(gymsCleared, id: string?): (boolean, any)
	local gym = Gyms.Get(id)
	if not gym then
		return false, nil
	end
	local prev = Gyms.PreviousGym(gym.Id)
	if not prev then
		return true, nil
	end
	if typeof(gymsCleared) == "table" and gymsCleared[prev.Id] == true then
		return true, nil
	end
	return false, prev
end

function Gyms.ByAnime(animeId: string?)
	if typeof(animeId) ~= "string" then
		return nil
	end
	for _, id in ipairs(Gyms.Order) do
		local g = Gyms.List[id]
		if g and g.Anime == animeId then
			return g
		end
	end
	return nil
end

-- Retorna o Ginasio necessario para desbloquear um banner (nil se o banner nao exige ginasio)
function Gyms.ForBanner(bannerId: string?)
	if typeof(bannerId) ~= "string" or bannerId == "Todos" then
		return nil
	end
	for _, id in ipairs(Gyms.Order) do
		local g = Gyms.List[id]
		if g and (g.BannerId == bannerId or g.Anime == bannerId) then
			return g
		end
	end
	return nil
end

return Gyms
