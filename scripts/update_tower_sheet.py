#!/usr/bin/env python3
"""
Gera a planilha separada da Torre Infinita Rogue-like:
  - Blender/Planilha_Torre.xlsx
  - Planilha_Torre.xlsx

Le diretamente src/shared/Data/Tower.luau e src/shared/Data/TowerRelics.luau
para manter todas as 4 abas 100% sincronizadas com o codigo.
"""
from pathlib import Path
import re
import shutil

import openpyxl
from openpyxl.styles import Alignment, Font, PatternFill

ROOT = Path(__file__).resolve().parent.parent
TOWER_LUA = (ROOT / "src/shared/Data/Tower.luau").read_text(encoding="utf-8")
RELICS_LUA = (ROOT / "src/shared/Data/TowerRelics.luau").read_text(encoding="utf-8")

OUT_PATHS = [
    ROOT / "Planilha_Torre.xlsx",
    ROOT / "Blender/Planilha_Torre.xlsx",
]

HDR_FILL = PatternFill("solid", fgColor="1B2552")
HDR_FONT = Font(name="Calibri", size=11, bold=True, color="FFD254")
SUB_FILL = PatternFill("solid", fgColor="26336B")
ZEBRA_FILL = PatternFill("solid", fgColor="F4F6FC")
RARITY_FILL = {
    "Comum": PatternFill("solid", fgColor="E8EDF5"),
    "Rara": PatternFill("solid", fgColor="D9EEFF"),
    "Epica": PatternFill("solid", fgColor="F0DCFF"),
    "Lendaria": PatternFill("solid", fgColor="FFF1C2"),
}


def decode_luau_str(s: str) -> str:
    def repl(m: re.Match) -> str:
        return chr(int(m.group(1), 16))
    return re.sub(r"\\u\{([0-9a-fA-F]+)\}", repl, s)


def parse_relics():
    relics = []
    # Match cada entrada em TowerRelics.List
    pattern = re.compile(
        r"(\w+)\s*=\s*\{\s*Id\s*=\s*\"([^\"]+)\",\s*Name\s*=\s*\"([^\"]+)\",\s*Category\s*=\s*\"([^\"]+)\",\s*Rarity\s*=\s*\"([^\"]+)\",\s*Icon\s*=\s*\"([^\"]+)\",\s*MaxStacks\s*=\s*(\d+),(?:[^\n]*ShortBuff\s*=\s*\"([^\"]+)\",)?\s*\n\s*Desc\s*=\s*\"([^\"]+)\"",
        re.MULTILINE,
    )
    for m in pattern.finditer(RELICS_LUA):
        relics.append({
            "Id": m.group(2),
            "Name": decode_luau_str(m.group(3)),
            "Category": m.group(4),
            "Rarity": m.group(5),
            "Icon": m.group(6),
            "MaxStacks": int(m.group(7)),
            "Desc": decode_luau_str(m.group(9)),
        })
    return relics


def parse_shop():
    items = []
    pattern = re.compile(
        r"\{\s*Id\s*=\s*\"([^\"]+)\",\s*Kind\s*=\s*\"([^\"]+)\"[^}]*?Target\s*=\s*\"([^\"]+)\",\s*Name\s*=\s*\"([^\"]+)\",\s*Desc\s*=\s*\"([^\"]+)\",\s*Cost\s*=\s*(\d+),\s*Icon\s*=\s*\"([^\"]+)\"\s*\}"
    )
    for m in pattern.finditer(RELICS_LUA):
        items.append({
            "Id": m.group(1),
            "Kind": m.group(2),
            "Target": "Time" if m.group(3) == "Team" else "1 Aliado",
            "Name": decode_luau_str(m.group(4)),
            "Desc": decode_luau_str(m.group(5)),
            "Cost": int(m.group(6)),
        })
    return items


def style_sheet(ws, col_widths):
    ws.views.sheetView[0].showGridLines = True
    for col_idx, w in enumerate(col_widths, start=1):
        col_letter = openpyxl.utils.get_column_letter(col_idx)
        ws.column_dimensions[col_letter].width = w
    for cell in ws[1]:
        cell.fill = HDR_FILL
        cell.font = HDR_FONT
        cell.alignment = Alignment(horizontal="center", vertical="center", wrap_text=True)
    ws.row_dimensions[1].height = 24
    ws.freeze_panes = "A2"


def build():
    wb = openpyxl.Workbook()
    relics = parse_relics()
    shop = parse_shop()

    # Aba 1: Resumo & Regras
    ws1 = wb.active
    ws1.title = "Resumo & Regras"
    ws1.append(["Bloco", "Regra", "Valor / Comportamento"])
    rules = [
        ("Modos Clássicos", "Fácil / Médio / Difícil", "Fácil: 2 lutas x 2 inimigos (700g + Doce Comum) | Médio: 3 lutas x 3 (2.200g + Superpoção + Doce Raro) | Difícil: 4 lutas x 4 (6.500g + Hiperpoção + Reviver + Doce Épico + 8 Gemas/dia)."),
        ("Identidade", "Substituição do Infinito", "Substitui o Infinito em 1x1 e 2x2 (placares independentes). Sem captura e sem drop de personagem."),
        ("Nível Fixo", "Nível inicial e escala", "Fixo: começa no Nv. 25 (menor nível da Torre Difícil) e sobe +1 nível a cada 2 andares (teto Nv. 50). +2% atributos/andar a partir do 10."),
        ("Tipos de Andar", "Normal / Treinador / Chefe", "Normal: 1 inimigo (2 no 2x2). Treinador (a cada 3): 2-3 (4 no 2x2). Chefe do Bioma (a cada 10): 4 com Passiva (+20% atributos)."),
        ("Múltiplos 3, 5 e 10", "Andar 15 (3 e 5)", "Luta de Treinador prevalece; acumula drops e abre Escolha da Run ao vencer."),
        ("Múltiplos 3, 5 e 10", "Andar 10, 20, 40, 50 (5 e 10)", "Chefe do Bioma (4 inimigos com Passiva); Baú de Marco e Escolha da Run com 1 Relíquia Épica garantida (sem cura automática)."),
        ("Múltiplos 3, 5 e 10", "Andar 30, 60, 90 (3, 5 e 10)", "Chefe do Bioma prevalece sobre Treinador; inclui Token Shiny 100% garantido + 2 Tokens de Passiva (sem cura automática)."),
        ("Cura e Loja", "Entre andares / Uso imediato", "Sem cura automática entre lutas (inclusive após Chefes) e botão MOCHILA desativado em batalha na Infinita. Itens comprados na Loja de Fichas (Poção Vital 50%, Cura-Status, Éter PP, Reviver 50%, Elixir do Time +30% e Elixir Supremo 100%) são aplicados imediatamente na compra via tela de equipe de batalha."),
        ("Pausar Run", "Sair sem perder progresso", "Botão PAUSAR RUN disponível dentro da batalha (2 cliques), nos Eventos e na Escolha — devolve à praça e salva HP, PP, status e relíquias para continuar depois."),
        ("Drops por Andar", "Notificação rápida e discreta", "Na Torre Infinita, os drops de cada andar e do Baú Misterioso aparecem como uma notificação flutuante sucinta (sem precisar clicar) enquanto a transição avança sozinha."),
        ("Tranca do Time", "Fora da Torre Infinita", "Membros em run ativa podem lutar fora, mas NÃO ganham XP nem recebem Doces, Estrelas, Passiva, Despertar, Shiny, Treino, venda ou fusão."),
        ("Salvamento", "DataStore por andar", "Salva andar, ordem, HP, Status, PP, Relíquias, Equipáveis, Fichas, Itens da Run, Escolha pendente e Bolsa da Run."),
        ("Bolsa da Run", "Entrega de recompensas", "100% entregue ao perder ou clicar Encerrar Run. XP dos personagens entra na hora por vitória."),
    ]
    for i, r in enumerate(rules, start=2):
        ws1.append(list(r))
        for cell in ws1[i]:
            cell.alignment = Alignment(vertical="center", wrap_text=True)
            if i % 2 == 0:
                cell.fill = ZEBRA_FILL
    style_sheet(ws1, [24, 30, 88])

    # Aba 2: Curva, Biomas & Farm
    ws2 = wb.create_sheet("Curva & Farm")
    ws2.append(["Bloco", "Faixa / Fonte", "Detalhes / Recompensas"])
    curva_rows = [
        ("Raridade Inimigos", "Andares 1–9", "Comum 80% | Raro 20% | Épico 0% | Lendário 0% | Secreto 0%"),
        ("Raridade Inimigos", "Andares 10–19", "Comum 55% | Raro 35% | Épico 10% | Lendário 0% | Secreto 0%"),
        ("Raridade Inimigos", "Andares 20–34", "Comum 30% | Raro 40% | Épico 25% | Lendário 5% | Secreto 0%"),
        ("Raridade Inimigos", "Andares 35–49", "Comum 15% | Raro 35% | Épico 38% | Lendário 12% | Secreto 0%"),
        ("Raridade Inimigos", "Andares 50+", "Comum 10% | Raro 30% | Épico 40% | Lendário 18% | Secreto 2% (Chefes sobem +1 faixa)"),
        ("Raridade Relíquias", "Andar 5 -> 50+", "Andar 5: 70/25/5/0 | Andar 20: 50/32/14/4 | Andar 50+: 25/35/28/12 (Comum/Rara/Épica/Lendária)"),
        ("Biomas (cada 10)", "Ciclo 1..50", "1-10 Vila da Folha | 11-20 Mares Livres | 21-30 Reino das Almas | 31-40 Ordem Maldita | 41-50 Esfera Suprema"),
        ("Farm", "Cada Andar", "150 + 15*andar Gold | 2 Fichas (+2 Treinador, +4 Chefe) | 35% Doce Comum | XP real na hora"),
        ("Farm", "Treinador (cada 3)", "+1 Doce Comum garantido"),
        ("Farm", "Escolha (cada 5)", "+1 Doce Raro garantido | Token de Passiva (25%, ou 40% no andar 20+)"),
        ("Farm", "Baú de Marco (cada 10)", "+2 Doces Raros + 1 Doce Épico + 1 Token Passiva (2 no 30+) + Fragmento do Bioma + Essência | Token Shiny (10% no 20+, 100% cada 30)"),
    ]
    for i, r in enumerate(curva_rows, start=2):
        ws2.append(list(r))
        for cell in ws2[i]:
            cell.alignment = Alignment(vertical="center", wrap_text=True)
            if i % 2 == 0:
                cell.fill = ZEBRA_FILL
    style_sheet(ws2, [22, 26, 92])

    # Aba 3: Reliquias (33)
    ws3 = wb.create_sheet(f"Reliquias ({len(relics)})")
    ws3.append(["ID", "Nome", "Categoria", "Raridade", "Máx. Acúmulos", "Ícone", "Efeito"])
    cat_pt = {"Team": "Time", "Equip": "Equipável", "Class": "Classe", "Anime": "Anime", "Loot": "Saque"}
    for i, r in enumerate(relics, start=2):
        ws3.append([r["Id"], r["Name"], cat_pt.get(r["Category"], r["Category"]), r["Rarity"], r["MaxStacks"], r["Icon"], r["Desc"]])
        fill = RARITY_FILL.get(r["Rarity"])
        for cell in ws3[i]:
            cell.alignment = Alignment(vertical="center", wrap_text=True)
            if fill:
                cell.fill = fill
    style_sheet(ws3, [20, 22, 14, 12, 14, 18, 66])

    # Aba 4: Loja de Fichas (Uso Imediato)
    ws4 = wb.create_sheet("Loja de Fichas")
    ws4.append(["ID Loja", "Alvo", "Nome", "Custo (Fichas)", "Descrição (Uso Imediato na Compra)"])
    for i, s in enumerate(shop, start=2):
        ws4.append([s["Id"], s["Target"], s["Name"], s["Cost"], s["Desc"]])
    ws4.append(["Reroll_Gratis", "Escolha", "1º Reroll por Escolha", 0, "1 reroll grátis em cada tela de Escolha (a cada 5 andares)."])
    ws4.append(["Reroll_Pago", "Escolha", "Rerolls Extras", "3 + 2*(n-1)", "Custa 3 Fichas no 1º extra, +2 a cada novo reroll na mesma escolha."])
    style_sheet(ws4, [18, 14, 28, 16, 64])

    # Aba 5: Eventos da Run
    ws5 = wb.create_sheet("Eventos da Run")
    ws5.append(["Tipo", "Nome", "Condição / Custo", "Efeito"])
    etapa2_rows = [
        ("Evento (~1 a cada 7)", "Fonte Sagrada", "Andar 4+, fora de Chefe/Escolha", "Cura +40% HP de todos os aliados vivos e remove todos os status negativos."),
        ("Evento (~1 a cada 7)", "Mercador Ambulante", "8 Fichas da Torre", "Vende 1 Relíquia Rara especial fora da Escolha."),
        ("Evento (~1 a cada 7)", "Altar Misterioso", "Sacrifica 1 Relíquia + Maldição 3 andares", "Troca 1 Relíquia sua por outra de raridade acima; inimigos +10% atributos por 3 andares."),
        ("Evento (~1 a cada 7)", "Baú Misterioso", "Grátis (notificação rápida)", "Entrega Gold extra, +2 Doces Raros ou +5 Fichas da Torre em notificação discreta e avança automaticamente."),
        ("Em revisão futura", "Desafio Elite / Pactos de Risco", "Desativados temporariamente", "Removidos da barra lateral da Escolha; serão repensados futuramente em outro formato."),
    ]
    for i, er in enumerate(etapa2_rows, start=2):
        ws5.append(list(er))
        for cell in ws5[i]:
            cell.alignment = Alignment(vertical="center", wrap_text=True)
            if i % 2 == 0:
                cell.fill = ZEBRA_FILL
    style_sheet(ws5, [20, 22, 32, 72])

    OUT_PATHS[0].parent.mkdir(parents=True, exist_ok=True)
    wb.save(OUT_PATHS[0])
    shutil.copyfile(OUT_PATHS[0], OUT_PATHS[1])
    print(f"Planilha da Torre gerada: {len(relics)} reliquias, {len(shop)} itens de loja.")


if __name__ == "__main__":
    build()
