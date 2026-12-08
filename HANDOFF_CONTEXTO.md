# HANDOFF DE CONTEXTO — `RobloxProjetoX`

> Use este arquivo ao abrir uma nova conversa ou migrar o projeto para outro Antigravity.
> Leia primeiro [`AGENTS.md`](./AGENTS.md), [`ARQUITETURA_PROJETO.md`](./ARQUITETURA_PROJETO.md), [`Blender/GDD.md`](./Blender/GDD.md) e [`Blender/PROGRESSO.md`](./Blender/PROGRESSO.md).

---

## 1. Ambiente e Ferramentas Conectadas
* **Repositório local:** `c:\Users\vieir\Documents\antigravity\RobloxProjetoX`
* **Roblox Studio:** `PlaceId: 100484375052438` | `UniverseId: 10777011549` | `CreatorId` do Place: `5565234433`
* **Open Cloud Creator UserId (conta logada no MCP):** `12009032821` *(usar `userId: "12009032821"` ao fazer upload via `open_cloud_invoke` e inserir via `insert_asset`)*.
* **Blender:** `D:\Blender\blender.exe` (versão **5.3.0**, usado em modo `--background --python ...`).
* **Sincronizador Disk-First (`src/` <-> Studio):**
  * `python scripts/sync_studio.py status` — valida se os 129 scripts em `src/` estão 100% em sync.
  * `python scripts/sync_studio.py push` — envia alterações de `src/` para o Studio.
  * `python scripts/sync_studio.py test` — roda validação do GDD (`Test 1..31`).

---

## 2. Regras Técnicas Críticas Descobertas (NÃO REDESCOBRIR!)
1. **Texturas em `MeshPart` via Script vs FBX:**
   * No Roblox Studio, definir `SurfaceAppearance.ColorMap` dinamicamente via `execute_luau` deixa a malha cinza (não carrega/bakes).
   * **Solução definitiva:** sempre exportar `.fbx` do Blender com **`path_mode='COPY', embed_textures=True`**, fazer upload via `open_cloud_invoke` (`assetType: "Model"`) e inserir com `insert_asset`. O importador do Roblox cria automaticamente o `MeshPart.TextureID` nativo — **remover qualquer `SurfaceAppearance` filho** nas 6 partes `*_Mesh` para a textura nativa aparecer 100%.
2. **Pipeline Automático Tripo -> Roblox (`scripts/auto_rig_tripo.py`):**
   * Recebe `.zip` direto do Tripo, `.glb`, ou `.fbx` (busca automaticamente pastas `.fbm` dentro de `.zip` em `d:\Downloads` e `Desktop`).
   * Corta a malha única em T-Pose com 5 planos matemáticos (`bmesh.ops.bisect_plane`) em `Head`, `Torso`, `LeftArm`, `RightArm`, `LeftLeg`, `RightLeg`.
   * Rotaciona os braços da T-Pose (`+90°` / `-90°` Y), fecha todas as aberturas das juntas com tampas sólidas (`Caps`) usando UV real da borda e adiciona faces internas (**Double-Sided**) para nunca ficar oco no Studio.
   * Uso:
     ```powershell
     D:\Blender\blender.exe --background --python scripts/auto_rig_tripo.py -- --input "caminho.zip" --char "NomeDoPersonagem"
     ```
     *(Usar `--shoulder-height 4.577` para personagens gigantes como `BarbaBranca`; padrão é `4.303`.)*
3. **Montagem no Rig Híbrido (R6 Visual sobre Esqueleto R15):**
   * Clonar `ServerStorage.Characters.Luffy` (ou `San`), manter as 15 partes R15 invisíveis (`Transparency = 1`), soldar `Head_Mesh`, `Torso_Mesh`, `LeftArm_Mesh`, `RightArm_Mesh`, `LeftLeg_Mesh`, `RightLeg_Mesh` via `WeldConstraint` em `Head`, `UpperTorso`, `LeftUpperArm`, `RightUpperArm`, `LeftUpperLeg`, `RightUpperLeg`.
   * `BaseClient.client.luau` anima `Idle` e `Walk` proceduralmente a 60 FPS para todos os rigs I-Pose do Tripo.
   * `VfxController.luau` calcula `handPos` e `leftHandPos` diretamente pela ponta inferior de `RightArm_Mesh` / `LeftArm_Mesh` (e por `Bone.TransformedWorldCFrame` em Skinned Meshes como `Setero`).
4. **R15 Skinned Mesh (caso use Mixamo, como no `Setero`):**
   * `LowerTorso` deve ser o osso raiz da Armature (sem osso `Root` acima dele).
   * Todos os 15 ossos devem ter `tail = head + (0, 0, +dz)` e `roll = 0` no Blender para importar com **Identity Rest Rotation (`1,0,0, 0,1,0, 0,0,1`)** no Roblox.
   * Exportar em escala `0.058` no Blender (o importador FBX do Roblox multiplica por `100x` -> `5.80` studs).

---

## 3. Estado Atual dos Personagens (18/11/2026)
Consulte a planilha completa em [`Blender/Planilha_Personagens.xlsx`](./Blender/Planilha_Personagens.xlsx).

| ID | Tag (`Anime`) | Raridade | Estágio | Observações |
| :--- | :--- | :--- | :--- | :--- |
| `BarbaBranca` | `OnePiece` | Lendário | **Concluído (100%)** | Modelo substituído pelo Tripo (`111259172785579`), Capa (`Coat_Acc` + `Coat_JollyRoger`) e Bisento (`Murakumogiri_Acc`, 49 peças) preservados em `Marineford3D`. 4 golpes exclusivos testados em Play Mode (PASS). |
| `San` | `DragonBall` | Lendário | **Concluído (100%)** | Modelo Goku R6-on-R15 sólido v2 (`111883369706058`). 4 golpes exclusivos + 2 Cut-Ins. |
| `Setero` | `JujutsuKaisen` | Lendário | **Concluído (100%)** | Skinned Mesh R15 de `gojoFinal.fbx` (`84606453436136`). `Atracao` e `TudoRoxo` (Cut-In). |
| `Yomogi` | `Generico` | Comum | **Concluído (100%)** | R15 completo + 4 golpes exclusivos + 10 animações. |
| `Luffy` | `OnePiece` | Épico | **Em Andamento** | Modelo Tripo implementado (`71578599746074`). Faltam golpes, animações e VFX exclusivos. |
| `Zoro` | `OnePiece` | Raro | **Em Andamento** | Modelo Tripo implementado (`109146576955083`). Faltam katanas, golpes, animações e VFX. |
| `Sanji` | `OnePiece` | Raro | **Em Andamento** | Modelo Tripo implementado (`117184318457931`). Faltam golpes (chutes), animações e VFX. |
| `Nami` | `OnePiece` | Comum | **Em Andamento** | Modelo Tripo implementado (`90585959059032`). Faltam Clima-Tact, golpes, animações e VFX. |
| `Usopp` | `OnePiece` | Comum | **Em Andamento** | Modelo Tripo implementado (`138631614692730`). Faltam estilingue, golpes, animações e VFX. |
| `Kaen` / `Raiko` | `Generico` | Comum | Protótipo Base | Modelos R15 no jogo; golpes simples sem Anim/Vfx/Signature. |
| `ProtoRaro` / `ProtoEpico` | `Generico` | Raro / Épico | Teste (`Prototype=true`) | Remover antes de publicar. |

---

## 4. Códigos de Dev (Aba `Prêmios -> Códigos` no Jogo)
Configurados em [`src/server_storage/Codes.luau`](./src/server_storage/Codes.luau) e [`src/server/Data/RetentionService.luau`](./src/server/Data/RetentionService.luau) com `Repeatable = true`:
* Individuais: `LUFFY`, `NAMI`, `USOPP`, `ZORO`, `SANJI`, `BARBABRANCA`, `SAN`/`GOKU`, `SETERO`/`GOJO`, `KAEN`, `RAIKO`, `YOMOGI` (também aceitam prefixo `DEV`, ex: `DEVLUFFY`).
* Em lote: `ONEPIECE` (todos os 6 de One Piece) e `DEVALL` (todos os 11 personagens jogáveis).

---

## 5. Atualizações Recentes (19–20/11/2026 · Place v248)
Consulte o detalhamento completo em [`Blender/PROGRESSO.md`](./Blender/PROGRESSO.md).

* **Genética (IVs), Treino (EVs) & Gráfico de Radar:** `src/shared/Data/Genetics.luau`, `src/shared/RadarChart.luau` e `CharacterDetailGui` (aberta via Barra do Time `STATUS`, `Equipe` ou `Mochila`). Inimigos PvE da Torre usam `Genética = 70` e `Treino = 100`; Refúgio segue a mesma distribuição do Gacha.
* **Máquina de Treino (Cúpula de Vidro) & 4 Minérios:** `src/shared/Data/Training.luau`, `TrainingService.luau`, `TrainingClient.client.luau` + 4 minérios (`HP`, `Defesa`, `Velocidade`, `Ataque`) com ícones próprios (`ore_hp` `98190850262557`, `ore_def` `81379071551950`, `ore_vel` `131534143692832`, `ore_atq` `94276779585364`).
* **Polimento da Base (`Plot01..Plot10`):** Pedreira escalonada para `0,58×`, Cápsula de Treino no canto frontal direito (`floor * (14.5, 0.3, -14.2)`), personagens em `BaseCharacters` totalmente intangíveis (`CollisionGroup = "BaseNPC"` + `EvaluateStateMachine = false`), ícones reduzidos em `BagGui > Itens` e `TrainingGui`.
* **Estrela do Gacha — Palco 3D ao Vivo, Painéis de Anime & Elenco Naruto Provisório:**
  * 6 personagens de `Naruto` cadastrados em `Characters.luau` sem modelo próprio ainda (fallback colorido via `CharacterLibrary.CloneSource` + `ProtoRaro`) e ataques padrão: `Sakura`, `Shikamaru` (Comum), `Kakashi`, `Sasuke` (Raro), `Naruto` (Épico), `Sarutobi` (Lendário).
  * Palco 3D ao vivo estilo Anime Vanguards (`src/shared/SummonBannerStage.luau` + `src/shared/Data/SummonStageThemes.luau` + `SummonClient.client.luau` + `ReplicatedStorage/SummonShowcaseModels` gerado por `CharacterPreviews.server.luau`), com cenários temáticos por anime (`Todos`, `Naruto`, `OnePiece`), 3 personagens em poses heroicas, selos giratórios (`PortalSeal` em `MapFxClient.client.luau`), som em `UI.Sounds` e cartas 3D em grade `5x2` (`RevealWindow`).
* **Auras dos Personagens & Arenas Santuário Malevolente:**
  * `src/client/PlayerScripts/CharacterAuraClient.client.luau` anima auras com tag `CharacterAura` (anéis, fitas, orbes, halos, tintagem por variante e culling por distância), controlado pela configuração `CharacterAuras` em `SettingsClient`, `SettingsService`, `PlayerDataService`, `ClientSettings` e `Data/Audio`.
  * `src/server_storage/_ConstrutorArenasSukuna.luau` (v5) sincronizado com as 10 arenas em grade 2×5.
* **Batalhas 2x2, Classes de Combate, Ginásios de Anime, Elenco Bleach, Gold/s Ao Vivo, Trilha Inicial e Ranking PvP (20–22/11/2026):**
  * Combate `2x2` estilo Pokémon (`BattleEngine`, `DamageCalc`, `AIController`, `ArenaManager`, `BattleService`, `BattleClient`), 4 Classes de Combate (`Espadachim`, `Lutador`, `Mago`, `Atirador`), 3 Ginásios de Anime (`Gyms.luau`) desbloqueando banners e insígnias, elenco Bleach provisório (`Chad`, `Uryu`, `Rukia`, `Renji`, `Ichigo`, `Byakuya`), `Gold/s` ao vivo na Base, `StarterTrack` (7 passos) e Ranking PvP ELO (`PvPRank.luau`).
* **Nível da Conta (`AccountLevel`), Bônus Minimalista e Reformulação Completa da UI (`Midnight-Blue Anime`, 21–23/11/2026):**
  * `src/shared/Data/AccountLevel.luau`, `src/server/Data/AccountLevelService.luau` e `src/client/Gui/LevelRewardsGui/LevelRewardsClient.client.luau` (recompensas de nível 1..50+ na árvore sagrada com baús de ouro perto da Torre).
  * Barra minimalista `AccountLevelBar` (`[ Nv. X ] [=== XP / Meta XP ===]`) posicionada diretamente embaixo da `TeamBar` em `TeamBarClient.client.luau`.
  * Selo circular minimalista do Bônus de Fim de Semana no canto inferior direito do `HudClient.client.luau` (`2x de Moedas` / `2x de XP` no hover/toque).
  * Tema `Midnight-Blue Anime` em `UITheme.luau` (`Blender/UI/tema.json`), textura diagonal `UI.sheen` a 38°, afundamento físico 3D nos botões, contornos `Bevel`, centralização matemática dos preços em `INVOCAR 1` / `INVOCAR 10` e **100% ícones personalizados (`UI.Icons`)** com zero emojis/símbolos Unicode nas 16 GUIs.
* **Passivas, Despertar, Vazio Roxo (`HollowPurple`) e Nova Raridade `Secreto` + `Sukuna` (25/11/2026 · Place v345):**
  * **21 Passivas** (`Passives.luau`), Crafting de Despertar Nv. 35+ (`Awakening.luau`, `SecretAwakeningAltar`, `AwakeningGui`) e sistema modular AAA `HollowPurple` (`Setero` / tecla `R` + `TudoRoxo`).
  * **Nova Raridade `Secreto`** (cor preta `#101016`, `StatMultiplier = 1.50`, `0,001%` global em qualquer banner a partir do Nv. 15 da conta, anúncio global `SECRETO NO SERVIDOR`).
  * **`Sukuna` (`JujutsuKaisen`, `Mago`, `Secreto`, BST `162`):** modelo Tripo R6-on-R15 (`Asset ID 124539709567438`), aura 100% partículas puras obsidiana-carmesim, passiva `ReiDasMaldicoes`, 4 golpes exclusivos (`Fortificacao`, `Desmantelar`, `Clivar`, `SantuarioMalevolente`) e códigos Dev **`SUKUNA`/`DEVSUKUNA`** (Nv. 10) e **`SUKUNA50`/`SUKUNAMAX`/`DEVSUKUNA50`** (Nv. 50). **106 scripts** sincronizados (`PASS`).
* **Banner Jujutsu Kaisen (6 Personagens + Substituição do Gojo) & Passagem Secreta nos Montes (25/11/2026 · Place v349):**
  * 5 novos personagens Tripo R6-on-R15 (`Nobara` & `Itadori` Comum; `Fushiguro` & `Todo` Raro; `Nanami` Épico) + **substituição completa do modelo de `Gojo`** (`Setero`, Lendário, Asset `84694141738157`) com nova aura Limitless 100% partículas puras e correção de `VfxController.HANDLERS.Atracao.Impact`.
  * Novo Banner `JujutsuKaisen` (`banner_jujutsu` `140680943806077`) + 4º Ginásio (`Ginásio Jujutsu de Tóquio`, `insignia_jujutsu` `82094936324685`) + códigos Dev (`NOBARA`, `ITADORI`, `FUSHIGURO`, `TODO`, `NANAMI`, `GOJO`/`GOJO50`, `JUJUTSU`/`DEVJUJUTSU`).
  * `SecretAwakeningAltar` removido da invasão da `Plot01` e relocado para uma **passagem secreta esculpida nos montes Noroeste** (`X=-172, Z=-148..-196`, atrás do Pavilhão, `78,8` studs da base mais próxima, `PlotOverlaps=0`).
* **Sistema Completo de Expansão de Domínio, `Fuga`, Camada Audiovisual AAA do `Sukuna` & Correção de Z-Sorting nas Arenas (25/11/2026):**
  * **Regras Autoritativas do Sukuna (`BattleEngine`, `Moves`, `Characters`, `ProgressionService`, `BattleClient`):** Moveset padrão Nv. 50 ordenado em `1. Desmantelar`, `2. Clivar`, `3. Fortificacao`, `4. SantuarioMalevolente` (`PP = 1`, `OncePerBattle = true`, imune a recarga por `RestorePP`). Ao ativar o *Santuário Malevolente*, o Domínio permanece ativo por **2 rodadas completas**, aplica **15% do MaxHP** em cortes/sangramento na invocação e a cada rodada, e troca exclusivamente o moveset do Sukuna para **`Fuga`** (`DomainExclusive = true`, Poder `98`, `AllEnemies`, `BreaksProtect = true`), restaurando o cenário e os 4 golpes padrão (`0/1 PP` no Santuário) ao final da 2ª rodada (`Test 17` PASS).
  * **Suíte Modular AAA (`src/shared/Sukuna/{Config,Janitor,CinematicCamera,SoundManager,AnimatorModule,MalevolentShrineEnv,SukunaVFX}.luau`):** 7 módulos `--!strict` com zero cones/esferas/cilindros de Neon, abafamento low-pass (`EqualizerSoundEffect`), slots de voz e legendas cinematográficas (*"Ryōiki Tenkai..."*, *"Fukuma Mizushi"*, *"Fuga"*), Santuário Malevolente 3D monumental emergindo atrás do Sukuna e Flecha de Fogo Termobárica volumétrica. Códigos Nv. 50 extras adicionados em `Codes.luau` (`BYAKUYA50`, `SAN50`/`GOKU50`, `BARBABRANCA50`).
  * **Correção Definitiva do Corte Horizontal de VFX nas Arenas (`Workspace.Arenas.Arena01..Arena10`, `_ConstrutorArenasSukuna.luau`, `ArenaManager.luau`):** `AbyssVignetteDecal` movido de `InfiniteAbyssVignette` (`Transparency = 1`) para `InfiniteMirrorWater` opaco (`Transparency = 0`, `ZIndex = 2`) e `WaterSurfaceReflection` tornado opaco no G-buffer, eliminando 100% o recorte de partículas/auras na linha do horizonte.
* **Rework Completo Nível AAA — Ataque `Fuga` (Chama Divina / Flecha de Fogo do Sukuna, 26/11/2026):**
  * Novo módulo dedicado `src/shared/Sukuna/FugaVFX.luau` integrado a `SukunaVFX`, `CinematicCamera`, `AnimatorModule`, `SoundManager`, `Config` (`Config.Assets.Fuga` + `Config.FugaTimeline` `0.00s..8.80s`), `Moves`, `BattleService` (`Impact = 4.05`, `PostImpactHold = 3.10`) e `VfxController`.
  * Empilhamento térmico real de 4 camadas (`ZOffset = 2 / 1 / -1` + `VelocityParallel`), `PointLight` com flicker `math.noise(t * 14, seed, 0)`, postura de arqueiro `~75°` com micro-tremor muscular procedural, arco/corda/flecha de `Beam`s vivos + vórtice de sucção de `20 studs`, voo com 4 `Trail`s + anéis sônicos + rastro queimado via raycast, duplo Impact Frame e pilar termobárico colossal de `~165 studs` seguido de chuva de cinzas (`0` instâncias vazadas). **114 scripts** sincronizados (`PASS`).
* **Banner Dragon Ball (5 Novos Personagens + San Lendário + 5º Ginásio Guerreiros Z, 26/11/2026 · Place v363):**
  * 5 novos personagens Tripo R6-on-R15 (`Piccolo` & `Kuririn` Comum; `Vegeta` & `Gohan` Raro; `Freeza` Épico **v3**, Asset `111673771796864`, com **ombreiras horizontais da armadura + cauda completa unificadas ao `Torso`** e braços/pernas 100% livres) completando o elenco Dragon Ball com `San` (Lendário).
  * Novo Banner `DragonBall` (`banner_dragonball` `86187786633555`) + 5º Ginásio (`Ginásio dos Guerreiros Z`, Tier 5, Nv. 28–32, `insignia_dragonball` `118201028417794`) + códigos Dev (`PICCOLO`, `KURIRIN`, `VEGETA`, `GOHAN`, `FREEZA`, `SAN`/`SAN50`, `DRAGONBALL`/`DEVDRAGONBALL`/`DBZ`). **34 personagens ativos** nas planilhas (`Test 18` PASS).
* **Evento Global de Raid Cooperativa 4×1 (26/11/2026 · Place v368):**
  * Relógio global UTC (`Raids.luau`, `RaidEngine.luau`, `RaidService.luau`, `RaidClient.client.luau`), 3 arenas dedicadas opacas (`RaidArena01..03`), `RaidMonolith`, Escudo de Fase, 2 vidas com revive em 2 turnos, Selos no Login Diário e captura Pós-Raid (`Sukuna 6★` = `1%` com `SeloSuperior`, `Test 19` PASS).
* **Filas PvP Competitiva & Casual (1x1/2x2), Matchmaking Global Híbrido, Revisão de BSTs Estilo Pokémon & Quadro 3D de Ranking (26/11/2026 · Place v374):**
  * **Revisão Completa dos BSTs (34 personagens) + Crescimento Proporcional (`Characters.luau`, `Progression.luau`, `BattleEngine.luau`):** arquétipos de alto contraste preservados até o Nv. 50 (`levelFactor = 0.55 + 0.045 * level`), com Comuns/Raros especialistas batendo Lendários em seu atributo extremo (`Kuririn` VEL `38` > `Setero` `37`; `Chad` DEF `35` > `Setero` `25`; `Vegeta` ATQ `40` >= `Byakuya` `39`; `BarbaBranca` maior HP `80`). Escala de **`+5%` por coleção** no PvE/Casual (`Naruto 1.00× -> DragonBall 1.20×`) e **normalização `1.00×`** na Ranqueada (com `Secreto` normalizado para `170` = Lendário). Planilhas Excel regeneradas (`34` ativos + `2` protótipos).
  * **Filas Competitiva & Casual (`PvPRank.luau`, `PvPService.luau`, `PvPClient.client.luau`, `HudClient.client.luau`, `TowerClient.client.luau`, `VipTagClient.client.luau`):** pareamento local instantâneo + global entre servidores (`MemoryStoreService` + `TeleportService:ReserveServer`), regras VGC (Nv. 50, Estrelas/Variantes/`+10%` Despertar apenas visuais, Genética/Treino/Passiva Secreta ativos, Species Clause, máx. `1 Secreto` e `2 Lendários`), ELO e placares globais independentes (`PvPRank1x1_v1` / `PvPRank2x2_v1`), `leaderstats` nativo (`ELO` primeiro -> PlayerList ordena automaticamente por ELO + `Patente`), Temporada Mensal com Gemas enxutas (`15..110`) e tags `[Lenda PvP]` / `[Top 100 PvP]`, Quadro 3D `Workspace.Map.PvPBoardMonument` em `(-38, 8.32, 33)`, botão discreto `PVP` no HUD e Hub Arena PvP completo (`Test 20` PASS).
* **Câmara de Invocação 3D no Céu Noturno + Modo Sandbox `DevInfinite` (`src/shared/SummonChamber.luau` + `SummonClient.client.luau` + `Benefits.luau` + `PlayerDataService.luau`, 30/11/2026):**
  * Santuário flutuante em `(0, 1480, -1480)` com céu estrelado enorme escuro de propósito, luar prateado nítido sobre a plataforma/pilares desde `0.00s`, mar de nuvens embaixo, círculo mágico em plataforma de pedra opaca (`Transparency = 0`) e 8 pilares quebrados articulados, com pré-carregamento 3D em `t = 0.00s` (`0.00s` pop-in na revelação).
  * 5 progressões completas em `RenderStepped` (`dt`): **Carga** (`0.00..0.88s`), **Comum** (`1.18s`), **Raro** (`1.78s`, colunas de luz azul + coroa traseira/lateral de cristais azuis 3D), **Épico** (`2.45s`, passa pelo azul -> plataforma treme -> energia vermelha -> estrela racha e explode em fogo), **Lendário** (`3.35s`, silêncio -> céu dourado -> selo gigante nas nuvens -> pilares viram ouro -> chuva dourada) e **Secreto** (`4.85s`, começa como Lendário -> dourado engolido -> música corta -> céu racha -> preto com veios vermelho-sangue -> pilares desabam -> Olho Vermelho colossal se abre no céu antes da revelação 3D).
  * Modo de teste `DevInfinite` ativo para `jhoniz1312` (`UserId = 5565234433`) e códigos `INFINITO` / `DEVNORMAL` (`999.999.999` Ouro/Gemas + `99.999` slots). **119 scripts** sincronizados (`Test 24` PASS).
* **Visuais Exclusivos das Passivas Secretas / Despertar (`src/shared/AwakeningVfx.luau` + `ReplicatedStorage/AwakeningAssets/IchigoHollowMask`, 30/11–02/12/2026 · Place v413):**
  * **Naruto (`MantoDaRaposa`):** Manto da Kyuubi cobrindo o **corpo todo** (tronco, cabeça, braços e pernas) + **4 caudas espessas e sem emendas** (`CurveSize0/1` positivos, 3 camadas `TEX.Smoke`/`TEX.Fire` em vermelho-carmesim saturado animadas a 60 FPS).
  * **Ichigo (`DespertarHollow`):** **Meia Máscara Hollow 3D `v3`** esculpida sob medida sobre `Ichigo.Head_Mesh` (`scripts/build_ichigo_hollow_mask_v3.py`, `Blender/Ichigo/acessorios/Ichigo_HollowMask_v3.glb`, Asset `85794418892636`, `MeshId 110790005770062`, `TextureID 111618322550632`, `RotYDeg = 180`, soldada ao `Head_Mesh` e exibida também nos retratos 3D do `TeamCards`) + aura fluida de Reiatsu sombria/carmesim reforçada.
  * **Luffy (`VontadeDeD`):** **Hagoromo de Fumaça branco-acinzentado** (100% `TEX.Smoke` puro, alto contraste sob céu claro) em arco esculpido de 7 nós ao redor da nuca/ombros acabando em **rastros de fumaça solta** nas duas pontas + vapor branco-acinzentado emanando do corpo todo.
  * Integrado em `CharacterAuraClient` (`PartyFollower`, `BaseCharacter`, `BattleCharacter`), `BattleClient` (`PlayPassiveBurst` ao ativar passiva secreta), `TeamCards` e `RaidService` (Bosses `4★+`). Códigos Dev repetíveis **`EVOLUCOES50`** / **`DESPERTOS50`** (entregam todas as evoluções já no Nv. 50 e Despertos via `RetentionService`). **120 scripts** sincronizados (`Test 25` PASS).
* **Sistema de Roleta de Passivas — Máquina 3D + Portão Leste (`PassiveRerollService`, `PassiveRerollGui`, `Workspace.Map.PassiveRerollShrine`, 03/12/2026 · Place v416):**
  * Personagens novos dos jogadores nascem **sem passiva** (`PassiveId = nil`, `NoPassive = true`); Líderes de Ginásio, Chefes da Torre e Raid Bosses mantêm passivas temáticas.
  * **Máquina de Passivas 3D** em extensão aberta após o **Portão das Passivas** a Leste da Loja (`X = 143..242, Z = -22..+22`, `0` sobreposição com `Plot01..Plot10`), usando **`1 Token de Passiva`** por giro em **4 raridades sem pity** (**Comum `55%` · Raro `30%` · Épico `12%` · Lendário `3%`** — todas as 6 Lendárias disponíveis mantendo travas de classe originais), substituição direta + botão de cadeado (`PassiveLocked`).
  * Despertos mantêm **1 slot ativo** alternável livremente (`Secreta ↔ Roletada`) na ficha (`CharacterDetailGui`) e na Máquina.
  * Economia do Token: drops na Torre Difícil, Chefes do Infinito, Raids Globais 4×1, Login Diário e Missões Diárias + Loja por Gemas (`15`/`135`) e pacotes Robux (`ProductIds.DevProducts.PassiveTokens5/15/40`) + códigos Dev **`TOKENS`** / **`DEVTOKENS`** / **`PASSIVATOKEN`** (`+50`). **122 scripts** sincronizados (`Test 26` PASS) e documentado na **Seção 16** do `Blender/GDD.md`.
* **Preparação para Beta Test (`ReplicatedFirst/LoadingScreen`, Códigos `DevOnly` + `BETATEST`, Início 3D e Loja Beta, 07/12/2026 · Place v419):**
  * Tela de carregamento em `src/replicated_first/LoadingScreen.client.luau` (pré-carrega ícones, sons, músicas e texturas 3D dos 39 personagens com `ContentProvider:PreloadAsync`, botão `PULAR` após `2.5s` e timeout de `10s`).
  * Todos os códigos Dev/personagens/sandbox marcados `DevOnly = true` (restritos no servidor a `RunService:IsStudio()` e aos 2 devs em `Benefits.DevModeUserIds`); criado código público único **`BETATEST`** (`+350 Gold`, `+2x Poção`, `+2x Selo de Contrato`, `+1 Token de Passiva`).
  * Cast livre da tecla `R` (`HollowPurple`) restrito ao Modo Desenvolvedor; corrigido bug `showToast` no `StarterTrack` (`HudClient`), adicionados retratos 3D na tela `ESCOLHA SEU PARCEIRO`, `RewardsClient` não atropela o 1º minuto de novatos e botões Robux `0` na Loja exibem `EM BREVE`. **123 scripts** sincronizados (`Test 27` PASS).
* **Lote 1 de Correções dos Feedbacks do Beta Test + Hotfix PvP (08/12/2026 · Place v431):**
  * **Hotfix PvP (`PvPService.luau`, `PvPClient.client.luau`):** Adicionado `require(Data:WaitForChild("Characters"))` faltante que causava `"Erro no servidor."` ao desafiar amigos ou entrar nas 4 filas PvP; `PvPClient` agora recria/autorecupera o `PvPPrompt` (`F`) automaticamente sob `StreamingEnabled` a cada `0,45s` para todos os jogadores no mapa principal (`inMainWorld`), validado ao vivo em Play Mode (`CLIENT_PVP_E2E_OK`, 0 erros).
  * **Torres & Ginásios & Combate:** Buffs/Debuffs ajustados para **`±25%`/estágio** (`DamageCalc`); Torre Fácil bloqueia `Lendário`/`Secreto`, Média reduz `Lendário` (`5%`) e bloqueia `Secreto`, `Secreto` exclusivo da Difícil (`2%`) e Infinito `15+`; Torres e Ginásios facilitados (Ginásio 1 Nv. `7/9/11`, `2/3/5` inimigos); inicial não libera mais banner de anime (apenas `Recrutas` aberto até vencer Ginásios); **animação de derrota (`Faint`) travada no chão** via `CharacterLibrary` + `BaseClient` (`st.faintLocked`, nunca mais levanta ao terminar).
  * **Máquina 3D de Evolução de Estrelas (Portão Oeste) & Remoção de `REPETIDOS`:** Removida aba `Dupes` de `SummonClient` (venda exclusiva da `Equipe`); esculpida passagem Oeste em `ParedeO` até `Workspace.Map.StarEvolutionShrine` (`-220, 8.35, 0`, `0` overlap com Plots, frente livre de pedras/árvores e terreno `Slate` sem grama nos dois santuários); `StarEvolutionService` + `StarEvolutionGui` com escolha a dedo via `Equipe 3D` (`UI.pickCharacter` com filtro automático `picker.Filter` exibindo só cópias elegíveis do herói), botão `AUTOPREENCHER` (só sacrifícios), custo em Gold proporcional à estrela/raridade e **animação clássica de evolução (`EvolutionShowcase`)** com herói 3D + duplo `summon_sunburst` sincronizada com a música `summon_legendary`.
  * **UX, Mapa & Mobilidade:** `TeamCards` com barra de HP destacada, fundo opaco amarelo (`<25%` `HP BAIXO`) e vermelho (`DERROTADO`); título flutuante `"CENTRO DE CURA"` em `HealingCenter`; aba de troca em batalha (`BattleClient`) com **modelos 3D de corpo inteiro** + overlay vermelho `DERROTADO`; plantas/carpas do `Lago` recolocadas na água; corrida natural (`WalkSpeed = 24`) + **`MovementClient`** (Dash animado `Q`/`LeftShift`/botão + Pulo Duplo livre).
  * **Tutorial Completo (10 passos) + Trilha 3D Pontilhada ON/OFF + Botão Piscando:** `StarterTrack` expandido para 10 etapas (incluindo `HealCenter`, `StarUp` premiando Token e `RollPassive`), `TutorialGuideClient` (sem card superior e sem feixe contínuo — apenas pontilhado de setas luminosas + marcador no destino, ativável/desativável clicando no card da missão em `HudClient`) e `TutorialPulse` piscando nos botões `BASE`/`EQUIPE`. **127 scripts** sincronizados (`Test 1..28` PASS + Live Play Mode E2E `0` erros).
* **Raid `PRONTO`, Equipar Melhores (BST) e Câmera/Ritmo da Raid (08/12/2026 · Place v433):**
  * **Sistema `PRONTO` (`RaidService.luau`, `RaidClient.client.luau`):** Todos os jogadores humanos no lobby alternam `PRONTO` / `CANCELAR PRONTO` (`ToggleReady`), com contador `PRONTOS: X/Y` e destaque verde nos cards; a Raid inicia assim que todos estiverem prontos ou ao fim do timer.
  * **`MELHORES` na aba `Equipe` (`EquipeClient.client.luau`):** Botão `EquipBestButton` na barra de filtros (layout anti-overlap Desktop/Mobile) equipa automaticamente até 6 personagens livres de maior BST (`Characters.BstOf(Progression.MemberStats(m))`, desempate por BST base, Nível, Estrelas e Genética).
* **Câmera da Raid por Trás dos Aliados + Enquadramento Aberto do Boss + `BattleCameraDirector` Reutilizável (08/12/2026 · Place v438):**
  * **Novo `src/shared/BattleCameraDirector.luau` (`ReplicatedStorage/BattleCameraDirector`):** Diretor central de câmera com lease exclusivo (`BeginOverride`/`EndOverride`/`OnRelease`), 4 presets cinematográficos prontos (`DomainExpansion`, `DramaticFrontReveal`, `SkyUltimate`, `ImpactOrbit`) e `Register(key, fn)` para que futuros personagens Secretos adicionem golpes especiais na Raid via campo `SpecialCamera` em `Moves.luau` (já configurado em `SantuarioMalevolente` e `Fuga`), mantendo 100% das câmeras de `1x1`/`2x2` intactas.
  * **Câmera da Raid por Trás + Deslize Suave (`RaidClient.client.luau`):** Câmera mantida atrás dos aliados em ângulo lateral consistente (`+right`, `FOV 58`), atacante centralizado + Boss e avanço de golpes sempre em quadro, deslize por mola criticamente amortecida (`dampVec3`) ao trocar de atacante, sem corte abrupto para o Boss em `Damage`, e `setCameraBossShot` aberto/mais distante (`FOV 60`, distância dinâmica `33..40+` studs pela altura real do Boss via `GetBoundingBox`, validado em `Sukuna 2,05×` e `BarbaBranca 1,95×`).
  * **Pacing & Domínio na Raid (`RaidService.luau`, `RaidEngine.luau`):** `RaidService` respeita duração/`PostImpactHold` de golpes com `SpecialCamera` em `1.0×` (normais seguem `0.78×` aliados / `0.85×` Boss) e `RaidEngine` reconhece `DomainExpansion`/`MalevolentShrine`. **128 scripts** sincronizados (`Test 1..30` PASS + 5 capturas 3D em `RaidArena01`).
* **Revisão Completa dos Status Especiais, `Toxic` Escalável, `CuraStatus` Fora de Batalha, Fixes na Raid e `StatusVfx` 3D (08/12/2026 · Place v441):**
  * **Balanceamento (`DamageCalc.luau`, `BattleEngine.luau`, `Moves.luau`):** Queimadura reduz apenas **`10%` do Ataque (`0.9×`)**, Congelamento tem **`35%` de chance de descongelar**, e **2 camadas de `RunasToxicas`** aplicam **`Toxic` (Veneno Grave)** escalável (`1/16 → 2/16 → ... → 15/16` HP/turno, zerando ao trocar) com banner destacado `VENENO GRAVE!` + badge `TOX` + `-X (TOX xN)`.
  * **`CuraStatus` Fora de Batalha (`Items.luau`, `InventoryService.luau`, `BagClient.client.luau`):** liberado na mochila com seletor completo de coleção/time exibindo o status ativo.
  * **Correções de Status & Passivas na Raid (`RaidEngine.luau`, `RaidService.luau`, `RaidClient.client.luau`):** corrigidas as 3 chaves de passiva (`StatusImmune`, `HazardAndDotMult`, `EndTurnHealFraction`), implementado `Cleanse` (`Purificacao`), status nos golpes AoE do Boss, decremento de Sono no fim do turno, chips `QUE`/`VEN`/`TOX`/`PAR`/`SON`/`CON` no Boss e nos 4 aliados e tratamento completo de `Status`/`StatusTick`/`StatusCured`/`StatusBlock`.
  * **Novo `src/shared/StatusVfx.luau` (`ReplicatedStorage/StatusVfx`):** 6 efeitos 3D contínuos em partículas puras + pulsos `PlayTick` (`Burn`, `Poison`, `Toxic`, `Paralysis`, `Sleep`, `Freeze`) integrados em `BattleClient` e `RaidClient`, validados visualmente via `screen_capture`. **129 scripts** sincronizados (`Test 1..31` PASS, Place v441).
* **Padronização de Buffs (+25%) e Curas >= 50% com PP = 5 (08/12/2026 · Place v443):**
  * **Todos os Buffs/Debuffs = ±1 Estágio (`+25%` / `-20%`) (`Moves.luau`, `update_characters_sheet.py`):** `MuralhaDeFerro`, `DancaDasEspadas` e `Agilidade` ajustados de `Stages = 2` (`+50%`) para `Stages = 1` (`+25%`); `stagePctLabel` em `Moves.luau`, descrições de `HakiDoConquistador`/`CargaDeKi`/`Fortificacao` e `stage_pct_str` no gerador da planilha corrigidos para `+25%`/`-20%`.
  * **Curas >= 50% HP com `PP = 5` (`Moves.luau`):** `FocoInterior` e `Recuperacao` (ambos curam `50%` do HP) reduzidos de `PP = 10` para **`PP = 5`**. Planilhas Excel regeneradas (`Blender/Planilha_Personagens.xlsx` e `Planilha_Personagens.xlsx`), **129 scripts** sincronizados (`Test 1..32` PASS, Place v443).
* **Modo Dedicado `FAVORITAR` na Equipe & Limpeza da Barra de Venda (08/12/2026 · Place v444):**
  * **`EquipeClient.client.luau`:** Adicionado botão **`FAVORITAR`** (`FavModeButton`, ícone `heart`) com barra contextual `FavModeBar` (`VOLTAR`, contador, `CONCLUIR`) permitindo favoritar/desfavoritar qualquer personagem diretamente em 1 toque na grade; layout de filtros/ações organizado em 2 linhas limpas (`0` overlaps Desktop/Mobile); removido `SellFavBtn` de `SellModeBar`, mantendo apenas seleção de venda e **`NÃO-FAV (N)`**. Validado via `Test 1..32` + Play Mode E2E com capturas visuais (`0` erros, Place v444).
* **Dragões Elementais 3D do Sarutobi (`Doton`/`Katon`/`Suiton`) + Fix `InspectSlot` (08/12/2026 · Place v448):**
  * **`EquipeClient.client.luau`:** Corrigido escopo lexical de `local selectedSlot` acima do `OnClick` do botão estrela (`InspectSlot`) para abrir a ficha `CharacterDetail` corretamente.
  * **VFX Híbrido 3D dos Dragões (`scripts/build_sarutobi_dragons.py`, `ReplicatedStorage/Vfx/DragonHeads/{Doton,Katon,Suiton}`, `VfxController.luau`):** Malha `dragonhiruzen.fbx` (1.992 tris) limpa da textura Tripo e pintada proceduralmente em Cycles para os 3 elementos (`Doton 114789216128452`, `Katon 106778894185437`, `Suiton 117846621268468`), com corpo serpenteante 100% fluido de 9 nós (`16 Beams` em 2 camadas + `ParticleEmitter`s + `Highlight` + `PointLight`) animado a 60 FPS nas 3 fases (`Charge`, `Release`, `Impact`), além de `upperPt` corrigindo acentos em banners Cut-In. **129 scripts** sincronizados (`Test 1..33` PASS + Play Mode `0` erros, Place v448).

---

## 6. Próximos Passos Sugeridos
1. Criar golpes exclusivos (`Moves.luau`), animações e VFX/Cut-In (`VfxController.luau`) para o elenco de **One Piece** em andamento (`Luffy`, `Zoro`, `Sanji`, `Nami`, `Usopp`).
2. Criar os modelos 3D definitivos e golpes exclusivos para os **6 personagens de Naruto** (`Sakura`, `Shikamaru`, `Kakashi`, `Sasuke`, `Naruto`, `Sarutobi`) — atualmente usando `CloneSource` provisório.
3. Antes de publicar: remover `ProtoRaro`, `ProtoEpico` e `ReplicatedStorage/_UITestKit`, e desativar/restringir os códigos de Dev em `Codes.luau`.
