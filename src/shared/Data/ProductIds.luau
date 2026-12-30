--[[
	ProductIds: UNICO lugar com os IDs do painel do Roblox (Creator Hub > Monetizacao).
	0 = ainda nao criado (o botao de Robux fica indisponivel; as gemas continuam funcionando).
	Depois de criar cada passe ou produto, cole o ID aqui. Nada mais precisa mudar.

	Game Passes (Passes)                      Preco
	  MochilaAmpliada   "Mochila Ampliada"     49 Robux  (ID: 2113779874)
	  DepositoAmpliado  "Deposito Ampliado"    99 Robux  (ID: 2114411866)
	  CuraAutomatica    "Cura Automatica"      99 Robux  (ID: 2115037753)
	  InvocacaoRapida   "Invocacao Rapida"    149 Robux  (ID: 2113403697)
	  VIP               "VIP"                 149 Robux  (ID: 2113797769)
	  GoldEmDobro       "Gold em Dobro"       249 Robux  (ID: 2114791780)
	  XpEmDobro         "XP em Dobro"         249 Robux  (ID: 2113223766)
	  MineradorExtra    "Minerador Extra"     449 Robux  (ID: 2114755604)
	  SorteEmDobro      "Sorte em Dobro"      549 Robux  (ID: 2114923676)

	Developer Products (Produtos de desenvolvedor)
	  Gems500           "500 Gemas"            49 Robux  (ID: 3755734130)
	  Gems1500          "1.500 Gemas"         129 Robux  (ID: 3755734771)
	  Gems5000          "5.000 Gemas"         399 Robux  (ID: 3755735025)
	  PassiveTokens5    "5 Tokens Passiva"     49 Robux  (ID: 3755735465)
	  PassiveTokens15   "15 Tokens Passiva"   129 Robux  (ID: 3755736130)
	  PassiveTokens40   "40 Tokens Passiva"   299 Robux  (ID: 3755736505)
	  StarterPack       "Pacote Boas-Vindas"   79 Robux  (ID: 3755736877, oferta unica 24h)
]]

return {
	GamePasses = {
		MochilaAmpliada = 2113779874,
		GoldEmDobro = 2114791780,
		CuraAutomatica = 2115037753,
		XpEmDobro = 2113223766,
		VIP = 2113797769,
		MineradorExtra = 2114755604,
		InvocacaoRapida = 2113403697,
		SorteEmDobro = 2114923676,
		DepositoAmpliado = 2114411866,
	},
	DevProducts = {
		Gems500 = 3755734130,
		Gems1500 = 3755734771,
		Gems5000 = 3755735025,
		PassiveTokens5 = 3755735465,
		PassiveTokens15 = 3755736130,
		PassiveTokens40 = 3755736505,
		StarterPack = 3755736877,
	},
}
