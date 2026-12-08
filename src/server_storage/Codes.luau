--[[
	Codigos (GDD secao 13): divulgados em atualizacoes; pagam gold, itens, tokens ou personagens (DevOnly).
	Fica no ServerStorage para o cliente nao ver codigos ainda nao divulgados.
	Chave em MAIUSCULAS.
	  - Expires = os.time() UTC opcional (depois disso o codigo nao vale mais).
	  - DevOnly = true: disponivel APENAS em Modo Desenvolvedor (Roblox Studio ou UserIds autorizados em Data/Benefits).
	    Para jogadores comuns em servidor publicado, codigos DevOnly respondem "Codigo invalido."
	Cada jogador resgata cada codigo publico 1 vez (perfil.Codes); codigos de Dev usam Repeatable = true.
]]
return {
	--------------------------------------------------------------------
	-- CODIGO PUBLICO DO BETA TEST (uso unico por conta, recompensa leve)
	--------------------------------------------------------------------
	BETATEST = {
		Gold = 350,
		Items = { Pocao = 2, SeloContrato = 2 },
		PassiveTokens = 1,
	},

	-- Reservados para o lancamento oficial (bloqueados durante o Beta Test)
	LANCAMENTO = { Gold = 500, Tickets = { Comum = 1 }, DevOnly = true },
	BEMVINDO = { Gold = 300, DevOnly = true },
	PORTAL3 = { Tickets = { Comum = 3 }, DevOnly = true },

	--------------------------------------------------------------------
	-- CODIGOS DE DESENVOLVEDOR (DevOnly = true, Repeatable = true)
	--------------------------------------------------------------------

	-- Tag: One Piece
	LUFFY = { Character = "Luffy", Level = 10, Repeatable = true, DevOnly = true },
	DEVLUFFY = { Character = "Luffy", Level = 10, Repeatable = true, DevOnly = true },

	NAMI = { Character = "Nami", Level = 10, Repeatable = true, DevOnly = true },
	DEVNAMI = { Character = "Nami", Level = 10, Repeatable = true, DevOnly = true },

	USOPP = { Character = "Usopp", Level = 10, Repeatable = true, DevOnly = true },
	DEVUSOPP = { Character = "Usopp", Level = 10, Repeatable = true, DevOnly = true },

	ZORO = { Character = "Zoro", Level = 10, Repeatable = true, DevOnly = true },
	DEVZORO = { Character = "Zoro", Level = 10, Repeatable = true, DevOnly = true },

	SANJI = { Character = "Sanji", Level = 10, Repeatable = true, DevOnly = true },
	DEVSANJI = { Character = "Sanji", Level = 10, Repeatable = true, DevOnly = true },

	BARBABRANCA = { Character = "BarbaBranca", Level = 10, Repeatable = true, DevOnly = true },
	DEVBARBABRANCA = { Character = "BarbaBranca", Level = 10, Repeatable = true, DevOnly = true },
	BARBABRANCA50 = { Character = "BarbaBranca", Level = 50, Repeatable = true, DevOnly = true },
	DEVBARBABRANCA50 = { Character = "BarbaBranca", Level = 50, Repeatable = true, DevOnly = true },

	ONEPIECE = {
		Characters = { "Nami", "Usopp", "Zoro", "Sanji", "Luffy", "BarbaBranca" },
		Level = 10,
		Repeatable = true,
		DevOnly = true,
	},
	DEVONEPIECE = {
		Characters = { "Nami", "Usopp", "Zoro", "Sanji", "Luffy", "BarbaBranca" },
		Level = 10,
		Repeatable = true,
		DevOnly = true,
	},

	-- Tag: Naruto
	SAKURA = { Character = "Sakura", Level = 10, Repeatable = true, DevOnly = true },
	DEVSAKURA = { Character = "Sakura", Level = 10, Repeatable = true, DevOnly = true },

	SHIKAMARU = { Character = "Shikamaru", Level = 10, Repeatable = true, DevOnly = true },
	DEVSHIKAMARU = { Character = "Shikamaru", Level = 10, Repeatable = true, DevOnly = true },

	KAKASHI = { Character = "Kakashi", Level = 10, Repeatable = true, DevOnly = true },
	DEVKAKASHI = { Character = "Kakashi", Level = 10, Repeatable = true, DevOnly = true },

	SASUKE = { Character = "Sasuke", Level = 10, Repeatable = true, DevOnly = true },
	DEVSASUKE = { Character = "Sasuke", Level = 10, Repeatable = true, DevOnly = true },

	NARUTO = { Character = "Naruto", Level = 10, Repeatable = true, DevOnly = true },
	DEVNARUTO = { Character = "Naruto", Level = 10, Repeatable = true, DevOnly = true },

	SARUTOBI = { Character = "Sarutobi", Level = 10, Repeatable = true, DevOnly = true },
	DEVSARUTOBI = { Character = "Sarutobi", Level = 10, Repeatable = true, DevOnly = true },
	SARUTOBI50 = { Character = "Sarutobi", Level = 50, Repeatable = true, DevOnly = true },
	DEVSARUTOBI50 = { Character = "Sarutobi", Level = 50, Repeatable = true, DevOnly = true },

	KONOHA = {
		Characters = { "Sakura", "Shikamaru", "Kakashi", "Sasuke", "Naruto", "Sarutobi" },
		Level = 10,
		Repeatable = true,
		DevOnly = true,
	},
	DEVKONOHA = {
		Characters = { "Sakura", "Shikamaru", "Kakashi", "Sasuke", "Naruto", "Sarutobi" },
		Level = 10,
		Repeatable = true,
		DevOnly = true,
	},

	-- Tag: Bleach
	CHAD = { Character = "Chad", Level = 10, Repeatable = true, DevOnly = true },
	DEVCHAD = { Character = "Chad", Level = 10, Repeatable = true, DevOnly = true },

	URYU = { Character = "Uryu", Level = 10, Repeatable = true, DevOnly = true },
	DEVURYU = { Character = "Uryu", Level = 10, Repeatable = true, DevOnly = true },

	RUKIA = { Character = "Rukia", Level = 10, Repeatable = true, DevOnly = true },
	DEVRUKIA = { Character = "Rukia", Level = 10, Repeatable = true, DevOnly = true },

	RENJI = { Character = "Renji", Level = 10, Repeatable = true, DevOnly = true },
	DEVRENJI = { Character = "Renji", Level = 10, Repeatable = true, DevOnly = true },

	ICHIGO = { Character = "Ichigo", Level = 10, Repeatable = true, DevOnly = true },
	DEVICHIGO = { Character = "Ichigo", Level = 10, Repeatable = true, DevOnly = true },

	BYAKUYA = { Character = "Byakuya", Level = 10, Repeatable = true, DevOnly = true },
	DEVBYAKUYA = { Character = "Byakuya", Level = 10, Repeatable = true, DevOnly = true },
	BYAKUYA50 = { Character = "Byakuya", Level = 50, Repeatable = true, DevOnly = true },
	DEVBYAKUYA50 = { Character = "Byakuya", Level = 50, Repeatable = true, DevOnly = true },

	BLEACH = {
		Characters = { "Chad", "Uryu", "Rukia", "Renji", "Ichigo", "Byakuya" },
		Level = 10,
		Repeatable = true,
		DevOnly = true,
	},
	DEVBLEACH = {
		Characters = { "Chad", "Uryu", "Rukia", "Renji", "Ichigo", "Byakuya" },
		Level = 10,
		Repeatable = true,
		DevOnly = true,
	},

	-- Tag: Dragon Ball
	PICCOLO = { Character = "Piccolo", Level = 10, Repeatable = true, DevOnly = true },
	DEVPICCOLO = { Character = "Piccolo", Level = 10, Repeatable = true, DevOnly = true },

	KURIRIN = { Character = "Kuririn", Level = 10, Repeatable = true, DevOnly = true },
	DEVKURIRIN = { Character = "Kuririn", Level = 10, Repeatable = true, DevOnly = true },

	VEGETA = { Character = "Vegeta", Level = 10, Repeatable = true, DevOnly = true },
	DEVVEGETA = { Character = "Vegeta", Level = 10, Repeatable = true, DevOnly = true },

	GOHAN = { Character = "Gohan", Level = 10, Repeatable = true, DevOnly = true },
	DEVGOHAN = { Character = "Gohan", Level = 10, Repeatable = true, DevOnly = true },

	FREEZA = { Character = "Freeza", Level = 10, Repeatable = true, DevOnly = true },
	DEVFREEZA = { Character = "Freeza", Level = 10, Repeatable = true, DevOnly = true },

	SAN = { Character = "San", Level = 10, Repeatable = true, DevOnly = true },
	GOKU = { Character = "San", Level = 10, Repeatable = true, DevOnly = true },
	DEVSAN = { Character = "San", Level = 10, Repeatable = true, DevOnly = true },
	SAN50 = { Character = "San", Level = 50, Repeatable = true, DevOnly = true },
	GOKU50 = { Character = "San", Level = 50, Repeatable = true, DevOnly = true },
	DEVSAN50 = { Character = "San", Level = 50, Repeatable = true, DevOnly = true },

	DRAGONBALL = {
		Characters = { "Piccolo", "Kuririn", "Vegeta", "Gohan", "Freeza", "San" },
		Level = 10,
		Repeatable = true,
		DevOnly = true,
	},
	DEVDRAGONBALL = {
		Characters = { "Piccolo", "Kuririn", "Vegeta", "Gohan", "Freeza", "San" },
		Level = 10,
		Repeatable = true,
		DevOnly = true,
	},
	DBZ = {
		Characters = { "Piccolo", "Kuririn", "Vegeta", "Gohan", "Freeza", "San" },
		Level = 10,
		Repeatable = true,
		DevOnly = true,
	},

	-- Tag: Jujutsu Kaisen
	NOBARA = { Character = "Nobara", Level = 10, Repeatable = true, DevOnly = true },
	DEVNOBARA = { Character = "Nobara", Level = 10, Repeatable = true, DevOnly = true },

	ITADORI = { Character = "Itadori", Level = 10, Repeatable = true, DevOnly = true },
	DEVITADORI = { Character = "Itadori", Level = 10, Repeatable = true, DevOnly = true },

	FUSHIGURO = { Character = "Fushiguro", Level = 10, Repeatable = true, DevOnly = true },
	DEVFUSHIGURO = { Character = "Fushiguro", Level = 10, Repeatable = true, DevOnly = true },

	TODO = { Character = "Todo", Level = 10, Repeatable = true, DevOnly = true },
	DEVTODO = { Character = "Todo", Level = 10, Repeatable = true, DevOnly = true },

	NANAMI = { Character = "Nanami", Level = 10, Repeatable = true, DevOnly = true },
	DEVNANAMI = { Character = "Nanami", Level = 10, Repeatable = true, DevOnly = true },

	SETERO = { Character = "Setero", Level = 10, Repeatable = true, DevOnly = true },
	GOJO = { Character = "Setero", Level = 10, Repeatable = true, DevOnly = true },
	DEVSETERO = { Character = "Setero", Level = 10, Repeatable = true, DevOnly = true },
	DEVGOJO = { Character = "Setero", Level = 10, Repeatable = true, DevOnly = true },
	SETERO50 = { Character = "Setero", Level = 50, Repeatable = true, DevOnly = true },
	GOJO50 = { Character = "Setero", Level = 50, Repeatable = true, DevOnly = true },
	DEVSETERO50 = { Character = "Setero", Level = 50, Repeatable = true, DevOnly = true },
	DEVGOJO50 = { Character = "Setero", Level = 50, Repeatable = true, DevOnly = true },

	JUJUTSU = {
		Characters = { "Nobara", "Itadori", "Fushiguro", "Todo", "Nanami", "Setero" },
		Level = 10,
		Repeatable = true,
		DevOnly = true,
	},
	DEVJUJUTSU = {
		Characters = { "Nobara", "Itadori", "Fushiguro", "Todo", "Nanami", "Setero" },
		Level = 10,
		Repeatable = true,
		DevOnly = true,
	},

	-- Secreto: Sukuna (Normal Nv. 10 e Nivel Maximo Nv. 50)
	SUKUNA = { Character = "Sukuna", Level = 10, Repeatable = true, DevOnly = true },
	DEVSUKUNA = { Character = "Sukuna", Level = 10, Repeatable = true, DevOnly = true },
	SUKUNA50 = { Character = "Sukuna", Level = 50, Repeatable = true, DevOnly = true },
	SUKUNAMAX = { Character = "Sukuna", Level = 50, Repeatable = true, DevOnly = true },
	DEVSUKUNA50 = { Character = "Sukuna", Level = 50, Repeatable = true, DevOnly = true },

	-- Tag: Recrutas (8 Comuns da Academia)
	KAEN = { Character = "Kaen", Level = 10, Repeatable = true, DevOnly = true },
	DEVKAEN = { Character = "Kaen", Level = 10, Repeatable = true, DevOnly = true },

	TORA = { Character = "Tora", Level = 10, Repeatable = true, DevOnly = true },
	DEVTORA = { Character = "Tora", Level = 10, Repeatable = true, DevOnly = true },

	RAIKO = { Character = "Raiko", Level = 10, Repeatable = true, DevOnly = true },
	DEVRAIKO = { Character = "Raiko", Level = 10, Repeatable = true, DevOnly = true },

	GORO = { Character = "Goro", Level = 10, Repeatable = true, DevOnly = true },
	DEVGORO = { Character = "Goro", Level = 10, Repeatable = true, DevOnly = true },

	HERA = { Character = "Yomogi", Level = 10, Repeatable = true, DevOnly = true },
	DEVHERA = { Character = "Yomogi", Level = 10, Repeatable = true, DevOnly = true },
	YOMOGI = { Character = "Yomogi", Level = 10, Repeatable = true, DevOnly = true },
	DEVYOMOGI = { Character = "Yomogi", Level = 10, Repeatable = true, DevOnly = true },

	LINA = { Character = "Lina", Level = 10, Repeatable = true, DevOnly = true },
	DEVLINA = { Character = "Lina", Level = 10, Repeatable = true, DevOnly = true },

	SORA = { Character = "Sora", Level = 10, Repeatable = true, DevOnly = true },
	DEVSORA = { Character = "Sora", Level = 10, Repeatable = true, DevOnly = true },

	BRAM = { Character = "Bram", Level = 10, Repeatable = true, DevOnly = true },
	DEVBRAM = { Character = "Bram", Level = 10, Repeatable = true, DevOnly = true },

	RECRUTAS = {
		Characters = { "Kaen", "Tora", "Raiko", "Goro", "Yomogi", "Lina", "Sora", "Bram" },
		Level = 10,
		Repeatable = true,
		DevOnly = true,
	},
	DEVRECRUTAS = {
		Characters = { "Kaen", "Tora", "Raiko", "Goro", "Yomogi", "Lina", "Sora", "Bram" },
		Level = 10,
		Repeatable = true,
		DevOnly = true,
	},

	-- Altar Secreto do Despertar (materiais + 10.000 Gold)
	DESPERTAR = {
		Gold = 10000,
		Materials = {
			EssenciaLamina = 10,
			EssenciaPunho = 10,
			EssenciaArcana = 10,
			EssenciaPrecisao = 10,
			FragmentoFolha = 6,
			FragmentoMares = 6,
			FragmentoAlmas = 6,
			NucleoDespertar = 4,
		},
		Repeatable = true,
		DevOnly = true,
	},
	DEVDESPERTAR = {
		Gold = 10000,
		Materials = {
			EssenciaLamina = 10,
			EssenciaPunho = 10,
			EssenciaArcana = 10,
			EssenciaPrecisao = 10,
			FragmentoFolha = 6,
			FragmentoMares = 6,
			FragmentoAlmas = 6,
			NucleoDespertar = 4,
		},
		Repeatable = true,
		DevOnly = true,
	},

	-- Todas as evolucoes/despertares ja no Nv. 50 e Despertos
	EVOLUCOES50 = {
		Characters = { "Luffy", "Naruto", "Ichigo" },
		AllAwakened = true,
		Level = 50,
		Awakened = true,
		Repeatable = true,
		DevOnly = true,
	},
	DESPERTOS50 = {
		Characters = { "Luffy", "Naruto", "Ichigo" },
		AllAwakened = true,
		Level = 50,
		Awakened = true,
		Repeatable = true,
		DevOnly = true,
	},
	DEVEVOLUCOES50 = {
		Characters = { "Luffy", "Naruto", "Ichigo" },
		AllAwakened = true,
		Level = 50,
		Awakened = true,
		Repeatable = true,
		DevOnly = true,
	},
	DEVDESPERTOS50 = {
		Characters = { "Luffy", "Naruto", "Ichigo" },
		AllAwakened = true,
		Level = 50,
		Awakened = true,
		Repeatable = true,
		DevOnly = true,
	},

	-- Modo sandbox de testes (Ouro infinito, Gemas infinitas e 99.999 vagas)
	INFINITO = {
		DevInfinite = true,
		Repeatable = true,
		DevOnly = true,
	},
	DEVINFINITO = {
		DevInfinite = true,
		Repeatable = true,
		DevOnly = true,
	},
	DEVNORMAL = {
		DevInfinite = false,
		Repeatable = true,
		DevOnly = true,
	},

	-- Tokens da Maquina de Passivas
	TOKENS = {
		PassiveTokens = 50,
		Repeatable = true,
		DevOnly = true,
	},
	DEVTOKENS = {
		PassiveTokens = 50,
		Repeatable = true,
		DevOnly = true,
	},
	PASSIVATOKEN = {
		PassiveTokens = 50,
		Repeatable = true,
		DevOnly = true,
	},

	-- Tokens da Maquina de Transferencia Shiny
	SHINYTOKEN = {
		ShinyTokens = 10,
		Repeatable = true,
		DevOnly = true,
	},
	DEVSHINYTOKEN = {
		ShinyTokens = 10,
		Repeatable = true,
		DevOnly = true,
	},

	-- Todos os personagens principais de uma vez no nivel maximo (Nv. 50)
	DEVALL = {
		Characters = {
			"Nami", "Usopp", "Zoro", "Sanji", "Luffy", "BarbaBranca",
			"Sakura", "Shikamaru", "Kakashi", "Sasuke", "Naruto", "Sarutobi",
			"Chad", "Uryu", "Rukia", "Renji", "Ichigo", "Byakuya",
			"Nobara", "Itadori", "Fushiguro", "Todo", "Nanami", "Setero",
			"Piccolo", "Kuririn", "Vegeta", "Gohan", "Freeza", "San",
			"Sukuna", "Kaen", "Tora", "Raiko", "Goro", "Yomogi", "Lina", "Sora", "Bram",
		},
		Level = 50,
		Repeatable = true,
		DevOnly = true,
	},
}
