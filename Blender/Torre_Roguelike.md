# Torre Infinita Rogue-like — Documento de Design e Decisões

> Substitui o modo **Infinito** atual (1x1 e 2x2, placares separados). Sem captura de personagens. Foco: **divertida, não muito difícil e boa para farmar** (XP, Doces e itens).

## 1. Estrutura da Run

```mermaid
flowchart LR
    A["Escolher time (até 6, travado)"] --> B["Andar normal: 1 inimigo (2x2: 2)"]
    B --> C{"Andar múltiplo de 3?"}
    C -- Sim --> D["Treinador: 2-3 inimigos (2x2: 4)"]
    C -- Não --> E{"Múltiplo de 5?"}
    D --> E
    E -- Sim --> F["Escolha da Run: 3 Relíquias + Loja de Fichas"]
    E -- Não --> B
    F --> G{"Múltiplo de 10?"}
    G -- Sim --> H["Chefe do Bioma: time de 4 com passiva + Baú de Marco"]
    G -- Não --> B
    H --> B
```

| Regra | Decisão |
| --- | --- |
| Formatos | 1x1 e 2x2 com o mesmo sistema, cada um com seu placar de andar máximo |
| Nível dos inimigos | **Fixo**: começa no **Nv. 25** (menor nível da Torre Difícil) e sobe `+1` nível a cada `2` andares até o teto `50`; `+2%` de atributos por andar a partir do `10` |
| Chefe | A cada **10** andares: time de **4** personagens com passiva, líder temático do bioma |
| Cura e Loja | HP, PP e status continuam entre andares (**sem cura automática entre lutas, inclusive após Chefes** e botão `MOCHILA` desativado na batalha da Infinita). Itens comprados na Loja de Fichas são **usados imediatamente no ato da compra** escolhendo o alvo na **tela de equipe de batalha** (3x2 com modelos 3D, HP e status reais) |
| Pausar Run | Botão **`PAUSAR RUN`** dentro da batalha (confirmação em 2 cliques) e **`PAUSAR`** nas telas de Evento e Escolha — sai sem perder a run, devolve o jogador à praça e salva HP, PP, status e relíquias para retomar depois |
| Drops da Torre | Notificação flutuante rápida, sucinta e discreta (`TowerDropToast`) exclusiva dos andares e Baú Misterioso da Torre Infinita — **sem exigir cliques** e sem bloquear o avanço automático entre andares |
| Time | Travado no início (só a ordem muda nas Escolhas). Enquanto a run estiver ativa, os membros da run ficam **100% trancados fora dela**: podem batalhar em Raid/PvP/Ginásio/Base, **mas NÃO ganham XP fora da run**, nem podem receber Doces, evoluir Estrelas, roletar/trocar Passiva, Despertar, transferir Shiny, treinar na Cápsula, trocar golpes ativos, vender ou fundir — com selo visual explícito **`EM RUN (TORRE)`** e botão **Encerrar Run** na Torre para liberá-los na hora recebendo 100% da Bolsa |
| Salvamento | Estado completo salvo no perfil (`DataStore`) a cada andar e na tela de Escolha: andar, formato, ordem do time, **HP atual, Status (Queimadura/Veneno/Paralisia/Sono/Congelamento + turnos), PP de cada golpe, Relíquias, Equipáveis por membro, contadores/buffs de Relíquia (ex.: Ki Saiyajin), Fichas da Torre, itens consumíveis da run, ofertas da Escolha pendente e Bolsa da Run**. Aparece **CONTINUAR RUN** ao voltar. Uma run ativa por formato + **Encerrar Run** |
| Biomas | A cada 10 andares: Folha > Mares > Almas > Maldições > Esfera, e repete |

### Regra de Múltiplos (Colisão de 3, 5 e 10)

Quando um andar cai em mais de um ciclo ao mesmo tempo, vale a precedência abaixo (sempre **1 única batalha por andar** + recompensa/escolha **ao vencer**):

| Andares | Combinação | Luta do Andar | O que acontece ao vencer |
| --- | --- | --- | --- |
| **5, 25, 35, 55...** | Múltiplo só de **5** | Andar normal (1 inimigo / 2 no 2x2) | Doce Raro/chance de Token + notificação rápida de drops no topo + abre **Escolha da Run** |
| **15, 45, 75...** | Múltiplo de **3 e 5** | **Treinador** (2–3 inimigos / 4 no 2x2) — prevalece sobre normal | Recompensa de Treinador (Doce Comum) + Doce Raro/Token da Escolha + abre **Escolha da Run** |
| **10, 20, 40, 50...** | Múltiplo de **5 e 10** | **Chefe do Bioma** (time de **4** com passiva) — todo múltiplo de 10 é também de 5 | **Baú de Marco** + **Escolha da Run** (com **1 Épica garantida**) + troca para o próximo Bioma (HP/PP/Status persistem sem cura automática) |
| **30, 60, 90...** | Múltiplo de **3, 5 e 10** | **Chefe do Bioma** (4 inimigos) prevalece sobre Treinador (nunca há 2 lutas no mesmo andar) | **Baú de Marco** (inclui **Token Shiny 100% garantido** + 2 Tokens de Passiva) + **Escolha da Run** (1 Épica garantida) + próximo Bioma |

## 2. Raridade dos Inimigos por Andar

| Andares | Comum | Raro | Épico | Lendário | Secreto |
| --- | --- | --- | --- | --- | --- |
| 1–9 | 80% | 20% | 0 | 0 | 0 |
| 10–19 | 55% | 35% | 10% | 0 | 0 |
| 20–34 | 30% | 40% | 25% | 5% | 0 |
| 35–49 | 15% | 35% | 38% | 12% | 0 |
| 50+ | 10% | 30% | 40% | 18% | 2% |

Os chefes sempre sobem 1 faixa de raridade.

## 3. Escolha da Run (a cada 5 andares)

- **3 cartas de Relíquia**: escolhe 1 de graça. **1 reroll grátis**; os rerolls extras custam Fichas.
- **Loja de Uso Imediato** paga com **Fichas da Torre** (ícone `tower_token`, ganhas em todo andar e zeradas no fim da run — aplicadas na hora da compra, sem ir para a mochila em batalha):
  - **Poção Vital (50% HP)** (`6` Fichas, 1 aliado vivo)
  - **Cura-Status** (`3` Fichas, 1 aliado)
  - **Éter (+10 PP)** (`5` Fichas, 1 aliado)
  - **Reviver (50% HP)** (`8` Fichas, 1 aliado desmaiado)
  - **Elixir do Time (+30% HP)** (`10` Fichas, todos os aliados vivos)
  - **Elixir Supremo (100% HP + Status + PP)** (`12` Fichas, 1 aliado vivo)
- A Escolha que vem logo depois de um chefe garante pelo menos **1 Épica**.
- Raridade das Relíquias: andar 5 = 70/25/5/0, subindo até 25/35/28/12 no andar 50+ (Comum/Rara/Épica/Lendária).

## 4. Pool Inicial de Relíquias (33)

| Tipo | Relíquia | Raridade | Efeito |
| --- | --- | --- | --- |
| Time | Bandana de Treino | Comum | +6% ATK no time (acumula até 3x) |
| Time | Colete Reforçado | Comum | +6% DEF no time (até 3x) |
| Time | Sandálias Leves | Comum | +6% VEL no time (até 3x) |
| Time | Cantil | Comum | +8% HP máx. no time (até 3x) |
| Time | Pergaminho Tático | Rara | +5% de crítico no time |
| Time | Amuleto Vital | Rara | +5% extra de cura do time ao vencer um andar |
| Time | Bandeira do Bando | Épica | +12% ATK e +12% DEF no time |
| Time | Coração do Rei | Lendária | O 1º golpe de cada andar é sempre crítico |
| Equipável | Lâmina Afiada | Comum | +15% de crítico |
| Equipável | Garra Rápida | Comum | 20% de chance de agir primeiro |
| Equipável | Óculos de Mira | Comum | +10% de precisão |
| Equipável | Concha do Sino | Comum | Cura 1/8 do dano causado |
| Equipável | Restos | Rara | Cura 6% do HP por turno |
| Equipável | Faixa do Foco | Rara | Sobrevive com 1 HP (1x por andar) |
| Equipável | Colete Espinhoso | Rara | Devolve 1/8 do dano recebido |
| Equipável | Talismã Purificador | Rara | Imune a status |
| Equipável | Faixa da Escolha | Épica | +40% ATK, mas fica preso ao 1º golpe usado |
| Equipável | Pedra da Vida | Épica | +30% de dano; perde 10% do HP a cada ataque |
| Equipável | Pena da Fênix | Lendária | Revive 1x por run com 50% do HP |
| Classe | Bushidô | Rara | Espadachins: +8% ATK (2+) / +15% (3+) |
| Classe | Punho de Ferro | Rara | Lutadores: +8% DEF e HP (2+) / +15% (3+) |
| Classe | Grimório | Rara | Magos: +8% de dano (2+) / +15% e +1 PP (3+) |
| Classe | Olho de Falcão | Rara | Atiradores: +8% VEL (2+) / +15% VEL e +10% de crítico (3+) |
| Anime | Vontade do Fogo | Épica | Naruto 3+: cura 5% do time ao derrotar um inimigo |
| Anime | Sonho dos Mares | Épica | One Piece 3+: +10% ATK por aliado desmaiado (máx. 30%) |
| Anime | Pressão Espiritual | Épica | Bleach 3+: +12% de crítico e +12% de dano crítico |
| Anime | Energia Amaldiçoada | Épica | Jujutsu 3+: +15% de dano com HP abaixo de 50% |
| Anime | Ki Saiyajin | Épica | Dragon Ball 3+: +2% de atributos a cada andar sem desmaio (máx. 20%) |
| Saque | Saco de Doces | Comum | +25% de Doces na Bolsa |
| Saque | Cofrinho | Comum | +1 Ficha por andar |
| Saque | Moeda da Sorte | Comum | +20% de Gold na Bolsa |
| Saque | Manual do Mestre | Rara | +20% de XP dos personagens |
| Saque | Lupa do Caçador | Rara | +5 pontos de chance de Token de Passiva |

Cada personagem pode segurar no máximo **2 Equipáveis**.

## 5. Farm (Bolsa da Run, 100% entregue ao perder ou sair)

| Fonte | Recompensa |
| --- | --- |
| Cada andar | 150 Gold + 15 por andar; 35% de chance de Doce Comum; XP real dos personagens na hora |
| Treinador (a cada 3) | +1 Doce Comum garantido |
| Escolha (a cada 5) | +1 Doce Raro; Token de Passiva (25%, ou 40% no andar 20+) |
| Baú de Marco (chefe, a cada 10) | 2 Doces Raros + 1 Doce Épico + 1 Token de Passiva (2 no andar 30+) + Fragmentos do Anime do bioma + Essências; Token Shiny (10% no 20+, garantido a cada 30) |

- **Sem limite diário** e **sem drop de personagem** dos chefes.

## 6. Entrega em 2 Etapas

| Etapa | Conteúdo |
| --- | --- |
| **1 — Núcleo** | Run salva, andares Normal/Treinador/Chefe, biomas, nível adaptativo, faixas de raridade, Escolha (3 cartas + reroll + loja de Fichas), 33 Relíquias, Bolsa da Run, HUD minimalista de Relíquias/Itens na batalha com tooltip no hover, tutorial inicial e selos `EM RUN (TORRE)` |
| **2 — Variedade (IMPLEMENTADA)** | Andares de Evento (`Fonte Sagrada`, `Mercador Ambulante`, `Altar Misterioso`, `Baú Misterioso` com HUD de drops; ~1 a cada 7 andares, nunca em Chefe/Escolha), buffs de Relíquias Equipáveis exibidos no card do lutador em batalha, seletor de alvo no padrão Equipe de Batalha e tela `FIM DA RUN` com ícones reais. *(Desafio Elite e Pactos de Risco removidos temporariamente para redesign futuro.)* |
