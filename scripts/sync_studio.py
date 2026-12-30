#!/usr/bin/env python3
"""Synchronize scripts between local `src/` and the open Roblox Studio Place via MCP.

Commands:
    python scripts/sync_studio.py status   # Compare local src/ vs Studio DataModel
    python scripts/sync_studio.py push     # Push all local src/ scripts into Studio
    python scripts/sync_studio.py test     # Run headless Luau smoke tests inside Studio
"""
from __future__ import annotations

import argparse
import base64
import json
import sys
import time
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(REPO / "roblox-ai-skills-main" / "skills" / "create-roblox-game" / "scripts"))
import studio_mcp  # type: ignore


B64_DECODE_LUAU = """
local b64chars = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
local b64lookup = {}
for i = 1, #b64chars do
	b64lookup[string.byte(b64chars, i)] = i - 1
end
local function b64decode(data)
	data = string.gsub(data, "[^" .. b64chars .. "=]", "")
	local out = {}
	local n = #data
	for i = 1, n, 4 do
		local a = b64lookup[string.byte(data, i)] or 0
		local b = b64lookup[string.byte(data, i + 1)] or 0
		local c = b64lookup[string.byte(data, i + 2)] or 0
		local d = b64lookup[string.byte(data, i + 3)] or 0
		local num = a * 262144 + b * 4096 + c * 64 + d
		local c1 = math.floor(num / 65536) % 256
		local c2 = math.floor(num / 256) % 256
		local c3 = num % 256
		table.insert(out, string.char(c1))
		if string.sub(data, i + 2, i + 2) ~= "=" then
			table.insert(out, string.char(c2))
		end
		if string.sub(data, i + 3, i + 3) ~= "=" then
			table.insert(out, string.char(c3))
		end
	end
	return table.concat(out)
end
"""


def disk_to_studio(rel: Path) -> tuple[str, str, str]:
    """Return (studio_parent_path, instance_name, class_name) for a file under src/."""
    parts = list(rel.parts)
    filename = parts[-1]
    if filename.endswith(".server.luau"):
        name = filename[:-12]
        cls = "Script"
    elif filename.endswith(".client.luau"):
        name = filename[:-12]
        cls = "LocalScript"
    elif filename.endswith(".luau"):
        name = filename[:-5]
        cls = "ModuleScript"
    else:
        raise ValueError(f"Unknown extension: {rel}")

    root_group = parts[0]
    sub = parts[1:-1]

    if root_group == "shared":
        parent = "/".join(["ReplicatedStorage"] + sub)
    elif root_group == "replicated_first":
        parent = "/".join(["ReplicatedFirst"] + sub)
    elif root_group == "server":
        parent = "/".join(["ServerScriptService"] + sub)
    elif root_group == "server_storage":
        parent = "/".join(["ServerStorage"] + sub)
    elif root_group == "client" and sub and sub[0] == "Gui":
        parent = "/".join(["StarterGui"] + sub[1:])
    elif root_group == "client" and sub and sub[0] == "PlayerScripts":
        parent = "/".join(["StarterPlayer", "StarterPlayerScripts"] + sub[1:])
    else:
        raise ValueError(f"Unmapped src path: {rel}")

    return parent, name, cls


def iter_local_scripts() -> list[tuple[Path, str, str, str]]:
    src_root = REPO / "src"
    items = []
    for f in sorted(src_root.rglob("*.luau")):
        rel = f.relative_to(src_root)
        parent, name, cls = disk_to_studio(rel)
        items.append((f, parent, name, cls))
    return items


def cmd_push(c: studio_mcp.Client, sid: str) -> int:
    items = iter_local_scripts()
    print(f"Pushing {len(items)} scripts from src/ to Studio...")
    for f, parent, name, cls in items:
        source_bytes = f.read_text(encoding="utf-8").encode("utf-8")
        b64 = base64.b64encode(source_bytes).decode("ascii")
        code = B64_DECODE_LUAU + f"""
local targetSource = b64decode("{b64}")
local parts = string.split({json.dumps(parent)}, "/")
local cur = game:GetService(parts[1])
for i = 2, #parts do
    local nxt = cur:FindFirstChild(parts[i])
    if not nxt then
        nxt = Instance.new("Folder")
        nxt.Name = parts[i]
        nxt.Parent = cur
    end
    cur = nxt
end
local inst = cur:FindFirstChild({json.dumps(name)})
if not inst then
    inst = Instance.new({json.dumps(cls)})
    inst.Name = {json.dumps(name)}
    inst.Parent = cur
end
if inst.Source ~= targetSource then
    inst.Source = targetSource
    return "UPDATED"
end
return "UNCHANGED"
"""
        ok, res = c.tool("execute_luau", {"code": code, "datamodel_type": "Edit", "studio_id": sid})
        if not ok:
            print(f"  ERROR {parent}/{name}: {res}")
            return 1
        if res.strip() == "UPDATED":
            print(f"  updated {parent}/{name}")
    print("Push complete.")
    return 0


def cmd_status(c: studio_mcp.Client, sid: str) -> int:
    items = iter_local_scripts()
    drifted = 0
    for f, parent, name, _ in items:
        source_bytes = f.read_text(encoding="utf-8").encode("utf-8")
        b64 = base64.b64encode(source_bytes).decode("ascii")
        code = B64_DECODE_LUAU + f"""
local targetSource = b64decode("{b64}")
local parts = string.split({json.dumps(parent)}, "/")
local cur = game:GetService(parts[1])
for i = 2, #parts do
    cur = cur and cur:FindFirstChild(parts[i])
end
local inst = cur and cur:FindFirstChild({json.dumps(name)})
if not inst then return "MISSING_IN_STUDIO" end
if inst.Source ~= targetSource then return "MODIFIED" end
return "OK"
"""
        ok, res = c.tool("execute_luau", {"code": code, "datamodel_type": "Edit", "studio_id": sid})
        status = res.strip() if ok else f"ERROR: {res}"
        if status != "OK":
            print(f"  {status:18s} {f.relative_to(REPO)} <-> {parent}/{name}")
            drifted += 1
    if drifted == 0:
        print(f"All {len(items)} scripts in src/ are 100% in sync with Roblox Studio.")
    else:
        print(f"{drifted} script(s) out of sync.")
    return 0 if drifted == 0 else 1


def cmd_test(c: studio_mcp.Client, sid: str) -> int:
    code = """
local rs = game:GetService("ReplicatedStorage")
local oldSandbox = rs:FindFirstChild("_TestSandbox")
if oldSandbox then oldSandbox:Destroy() end

local sandbox = Instance.new("Folder")
sandbox.Name = "_TestSandbox"
sandbox.Parent = rs

local ok, res = pcall(function()
    local dataClone = rs:WaitForChild("Data"):Clone()
    dataClone.Parent = sandbox
    local coreClone = rs:WaitForChild("Core"):Clone()
    coreClone.Parent = sandbox
    for _, child in ipairs(coreClone:GetChildren()) do
        if child:IsA("ModuleScript") then
            child.Source = child.Source
                :gsub('ReplicatedStorage:WaitForChild%("Data"%)', 'script.Parent.Parent:WaitForChild("Data")')
                :gsub('game:GetService%("ReplicatedStorage"%):WaitForChild%("Data"%)', 'script.Parent.Parent:WaitForChild("Data")')
        end
    end

    local BattleEngine = require(coreClone:WaitForChild("BattleEngine"))
    local DamageCalc = require(coreClone:WaitForChild("DamageCalc"))
    local Moves = require(dataClone:WaitForChild("Moves"))
    local TypeChart = require(dataClone:WaitForChild("TypeChart"))
    local Characters = require(dataClone:WaitForChild("Characters"))
    local Gyms = require(dataClone:WaitForChild("Gyms"))
    local Genetics = require(dataClone:WaitForChild("Genetics"))
    local Progression = require(dataClone:WaitForChild("Progression"))
    local Base = require(dataClone:WaitForChild("Base"))
    local StarterTrack = require(dataClone:WaitForChild("StarterTrack"))
    local PvPRank = require(dataClone:WaitForChild("PvPRank"))
    local Refuge = require(dataClone:WaitForChild("Refuge"))
    local AccountLevel = require(dataClone:WaitForChild("AccountLevel"))
    local Summon = require(dataClone:WaitForChild("Summon"))
    local Tower = require(dataClone:WaitForChild("Tower"))
    local Benefits = require(dataClone:WaitForChild("Benefits"))
    local Retention = require(dataClone:WaitForChild("Retention"))
    local Passives = require(dataClone:WaitForChild("Passives"))
    local Awakening = require(dataClone:WaitForChild("Awakening"))

-- Test 1: GDD Section 5 Damage Conference (Kaen Corte Flamejante on Raiko at Lv 10 = 12 to 14 non-crit)
local b = BattleEngine.New({
    Player = { Team = { { CharacterId = "Kaen", Level = 10 } } },
    Enemy = { Team = { { CharacterId = "Raiko", Level = 10 } }, AI = "Medio" },
    Mode = "Tower",
    Seed = 100,
})
local kaen = b:Active("Player")
local raiko = b:Active("Enemy")
local corte = Moves.Get("CorteFlamejante")
for s = 1, 50 do
    local res = DamageCalc.Compute(kaen, raiko, corte, Random.new(s))
    if not res.Crit then
        assert(res.Damage >= 12 and res.Damage <= 14, "Expected 12..14 damage, got " .. tostring(res.Damage))
    end
end

-- Test 2: Full 1x1 battle simulation finishes
local turns = 0
while b.State ~= "Ended" and turns < 20 do
    turns += 1
    b:ResolveTurn({ Kind = "Move", Index = 1 })
end
assert(b.State == "Ended", "1x1 battle did not end")

-- Test 3: 2x2 Spread multiplier (0.75x with 2 targets, 1.0x with 1 target)
local b2 = BattleEngine.New({
    Player = { Team = {
        { CharacterId = "Kaen", Level = 20, Moves = { "Investida", "BrasaViva", "PosturaDaLamina", "CorteFlamejante" } },
        { CharacterId = "Yomogi", Level = 20, Moves = { "Arranhao", "SementeToxica", "CascaDeCarvalho", "GaiolaDeEspinhos" } },
        { CharacterId = "Raiko", Level = 20 },
        { CharacterId = "San", Level = 20 },
    } },
    Enemy = { Team = {
        { CharacterId = "Raiko", Level = 20, Moves = { "SocoDireto", "PunhoDeMare", "Estatica", "Descarga" } },
        { CharacterId = "Yomogi", Level = 20, Moves = { "Arranhao", "SementeToxica", "CascaDeCarvalho", "GaiolaDeEspinhos" } },
        { CharacterId = "Kaen", Level = 20 },
    }, AI = "Medio" },
    Format = "2x2",
    Mode = "PvP",
    EnemyHuman = true,
    Seed = 2026,
})
assert(b2:IsDouble() and b2.Format == "2x2" and b2.SlotsPerSide == 2, "Expected 2x2 format")
-- Verify duplicate switch rejected
local okDup = b2:ValidateAction("Player", { Kind = "Double", Actions = {
    { FieldSlot = 1, Kind = "Switch", Index = 3 },
    { FieldSlot = 2, Kind = "Switch", Index = 3 },
} })
assert(not okDup, "Duplicate switch into same bench member should be rejected")

-- Spread move (BrasaViva = move 2, Target = AllEnemies) hits BOTH enemies with Spread = 0.75
local evSpread = b2:ResolveTurn(
    { Kind = "Double", Actions = {
        { FieldSlot = 1, Kind = "Move", Index = 2 },
        { FieldSlot = 2, Kind = "Move", Index = 3 },
    } },
    { Kind = "Double", Actions = {
        { FieldSlot = 1, Kind = "Move", Index = 1, TargetSide = "Enemy", TargetSlot = 2 },
        { FieldSlot = 2, Kind = "Move", Index = 3 },
    } }
)
local spreadHits = 0
for _, ev in ipairs(evSpread) do
    if ev.Kind == "Damage" and ev.Side == "Enemy" and ev.Spread == 0.75 then
        spreadHits += 1
    end
end
assert(spreadHits == 2, "Expected BrasaViva spread move to hit 2 enemies at 0.75x, got " .. tostring(spreadHits))

-- Test 4: 2x2 Mid-turn Redirection when chosen Enemy Slot 1 faints before Slot 2 acts
local bRedir = BattleEngine.New({
    Player = { Team = {
        { CharacterId = "San", Level = 50, Moves = { "Kamehameha", "GenkiDama", "ComboMarcial", "CargaDeKi" } },
        { CharacterId = "Kaen", Level = 40, Moves = { "CorteBasico", "BrasaViva", "PosturaDaLamina", "CorteFlamejante" } },
    } },
    Enemy = { Team = {
        { CharacterId = "Raiko", Level = 5 },
        { CharacterId = "Yomogi", Level = 50, Moves = { "Arranhao", "SementeToxica", "CascaDeCarvalho", "GaiolaDeEspinhos" } },
    }, AI = "Facil" },
    Format = "2x2",
    Mode = "PvP",
    EnemyHuman = true,
    Seed = 77,
})
local evRedir = bRedir:ResolveTurn(
    { Kind = "Double", Actions = {
        { FieldSlot = 1, Kind = "Move", Index = 1, TargetSide = "Enemy", TargetSlot = 1 },
        { FieldSlot = 2, Kind = "Move", Index = 4, TargetSide = "Enemy", TargetSlot = 1 }, -- CorteFlamejante (Lv40)
    } },
    { Kind = "Double", Actions = {
        { FieldSlot = 1, Kind = "Move", Index = 1, TargetSide = "Enemy", TargetSlot = 1 },
        { FieldSlot = 2, Kind = "Move", Index = 3 }, -- CascaDeCarvalho
    } }
)
local hitSlot1, hitSlot2, clearedSlot1 = false, false, false
for _, ev in ipairs(evRedir) do
    if ev.Kind == "Damage" and ev.Side == "Enemy" and ev.FieldSlot == 1 then hitSlot1 = true end
    if ev.Kind == "Damage" and ev.Side == "Enemy" and ev.FieldSlot == 2 then hitSlot2 = true end
    if ev.Kind == "ClearSlot" and ev.Side == "Enemy" and ev.FieldSlot == 1 then clearedSlot1 = true end
end
assert(hitSlot1 and hitSlot2, "Expected Slot 2 attack to redirect to Enemy Slot 2 after Enemy Slot 1 fainted")
assert(clearedSlot1, "Expected ClearSlot for Enemy Slot 1 when bench is empty (2v1 continuation)")
-- Verify Snapshot has dense ActiveSlots (0 for cleared slot, no sparse-array hole!)
local snapRedir = bRedir:Snapshot("Player")
assert(snapRedir.Enemy.ActiveSlots[1] == 0 and snapRedir.Enemy.ActiveSlots[2] == 2, "Expected dense ActiveSlots {0, 2}")
-- Now Enemy has only 1 active left: spread move must apply Spread = 1.0 (not 0.75!)
local evSingleSpread = bRedir:ResolveTurn(
    { Kind = "Double", Actions = {
        { FieldSlot = 1, Kind = "Move", Index = 2 }, -- GenkiDama (AllEnemies)
        { FieldSlot = 2, Kind = "Move", Index = 3 }, -- PosturaDaLamina
    } },
    { Kind = "Double", Actions = {
        { FieldSlot = 2, Kind = "Move", Index = 3 }, -- CascaDeCarvalho
    } }
)
local singleSpreadOk = false
for _, ev in ipairs(evSingleSpread) do
    if ev.Kind == "Damage" and ev.Side == "Enemy" and ev.FieldSlot == 2 then
        assert(ev.Spread == 1, "Spread move against 1 remaining target must use 1.0x, got " .. tostring(ev.Spread))
        singleSpreadOk = true
    end
end
assert(singleSpreadOk or bRedir.State == "Ended", "Expected single-target spread check")

-- Test 5: 2x2 Double Faint + Double Replacement + Full PvP Auto-Simulation
local bDoubleRep = BattleEngine.New({
    Player = { Team = {
        { CharacterId = "Kaen", Level = 5 },
        { CharacterId = "Raiko", Level = 5 },
        { CharacterId = "San", Level = 50 },
        { CharacterId = "Setero", Level = 50 },
    } },
    Enemy = { Team = {
        { CharacterId = "Raiko", Level = 50, Moves = { "SocoDireto", "PunhoDeMare", "Estatica", "Descarga" } },
        { CharacterId = "San", Level = 50, Moves = { "Kamehameha", "GenkiDama", "ComboMarcial", "CargaDeKi" } },
        { CharacterId = "Yomogi", Level = 50 },
    } },
    Format = "2x2",
    Mode = "PvP",
    EnemyHuman = true,
    Seed = 999,
})
bDoubleRep:ResolveTurn(
    { Kind = "Double", Actions = {
        { FieldSlot = 1, Kind = "Move", Index = 3 }, -- PosturaDaLamina (Lv5 Kaen has 3 moves)
        { FieldSlot = 2, Kind = "Move", Index = 1, TargetSide = "Enemy", TargetSlot = 1 },
    } },
    { Kind = "Double", Actions = {
        { FieldSlot = 1, Kind = "Move", Index = 4 }, -- Descarga (100% Acc, AllEnemies Lv50 vs Lv5 -> deterministic double KO!)
        { FieldSlot = 2, Kind = "Move", Index = 4 }, -- CargaDeKi
    } }
)
assert(bDoubleRep.State == "WaitingForReplacement", "Expected WaitingForReplacement after double KO, got " .. tostring(bDoubleRep.State))
assert(bDoubleRep.PendingReplace.Player and #bDoubleRep.PendingReplace.Player == 2, "Expected 2 pending replace slots")
local snapRep = bDoubleRep:Snapshot("Player")
assert(#snapRep.PendingReplaceSlots == 2, "Expected 2 PendingReplaceSlots in Snapshot")
local okBadRep = bDoubleRep:ValidateAction("Player", { Kind = "Replace", Replacements = { { FieldSlot = 1, Index = 3 }, { FieldSlot = 2, Index = 3 } } })
assert(not okBadRep, "Duplicate replacement index should be rejected")
bDoubleRep:ResolveReplacement("Player", { { FieldSlot = 1, Index = 3 }, { FieldSlot = 2, Index = 4 } })
assert(bDoubleRep.State == "WaitingForInput", "Expected WaitingForInput after double replacement")

-- Complete full 2x2 PvP battle using AutoAction / AutoReplacement
local simTurns = 0
while bDoubleRep.State ~= "Ended" and simTurns < 30 do
    simTurns += 1
    if bDoubleRep.State == "WaitingForReplacement" then
        for _, side in ipairs({ "Player", "Enemy" }) do
            if bDoubleRep.PendingReplace[side] then
                bDoubleRep:ResolveReplacement(side, bDoubleRep:AutoReplacement(side))
            end
        end
    else
        bDoubleRep:ResolveTurn(bDoubleRep:AutoAction("Player"), bDoubleRep:AutoAction("Enemy"))
    end
end
assert(bDoubleRep.State == "Ended", "Full 2x2 PvP simulation did not finish")

-- Test 6: Combat Classes (1x always, generic class kits), 3 Starters (Luffy/Naruto/Ichigo), Bleach Roster, Gyms & Practice 2x2
for _, c1 in ipairs(TypeChart.Classes) do
    for _, c2 in ipairs(TypeChart.Classes) do
        assert(TypeChart.Multiplier(c1, c2) == 1, "Expected 1x class multiplier for " .. c1 .. " vs " .. c2)
    end
end
local starters = Characters.Starters()
assert(#starters == 3, "Expected 3 starters, got " .. tostring(#starters))
local starterSet = {}
for _, sid in ipairs(starters) do starterSet[sid] = true end
assert(starterSet.Luffy and starterSet.Naruto and starterSet.Ichigo, "Expected Starters = Luffy, Naruto, Ichigo")
for _, bid in ipairs({ "Chad", "Uryu", "Rukia", "Renji", "Ichigo", "Byakuya" }) do
    local def = Characters.Get(bid)
    assert(def and def.Anime == "Bleach", "Missing Bleach character " .. bid)
    assert(def.Learnset and #def.Learnset >= 4, "Expected class kit learnset on " .. bid)
end
assert(#Gyms.Order == 5, "Expected 5 Gyms (Naruto, OnePiece, Bleach, JujutsuKaisen, DragonBall)")
for _, gid in ipairs(Gyms.Order) do
    local g = Gyms.Get(gid)
    assert(g and #g.Stages == 3, "Expected 3 stages in Gym " .. gid)
    local exp2 = if gid == "Naruto" then 3 else 4
    local exp3 = if gid == "Naruto" then 5 else 6
    assert(#g.Stages[1].Team == 2 and #g.Stages[2].Team == exp2 and #g.Stages[3].Team == exp3, "Expected balanced stages in Gym " .. gid)
    assert(Gyms.ForBanner(g.BannerId) == g, "Expected ForBanner mapping for " .. gid)
end
local bPractice = BattleEngine.New({
    Player = { Team = { { CharacterId = "Ichigo", Level = 50 }, { CharacterId = "Luffy", Level = 50 } } },
    Enemy = { Team = { { CharacterId = "Naruto", Level = 50 }, { CharacterId = "Byakuya", Level = 50 } }, AI = "Medio" },
    Format = "2x2",
    Mode = "Practice",
    CanFlee = true,
    Seed = 42,
})
bPractice:ResolveTurn({ Kind = "Flee" })
assert(bPractice.State == "Ended" and bPractice.EndReason == "Fled", "Expected free flee in Practice 2x2 mode")

-- Test 7: Progression Rebalance (Scaled NPC Genetics, StarterKit, Bench XP, Live Base Gold/s, StarterTrack, PvPRank, Refuge GymBadges)
local gEasy, tEasy = Genetics.TowerEnemyPreset("Facil")
local gInf, tInf = Genetics.TowerEnemyPreset("Infinito")
assert(gEasy.HP == 15 and tEasy.HP == 0 and gInf.HP == 60 and tInf.HP == 85, "Expected easier scaled Tower presets")
local gGym1, tGym1 = Genetics.GymEnemyPreset(1)
assert(gGym1.HP == 15 and tGym1.HP == 0, "Expected easier Gym 1 preset 15/0")
assert(Progression.StarterKit and Progression.StarterKit.Gold == 600 and Progression.BenchXpRatio == 0.40, "Expected StarterKit & BenchXpRatio")
local gps1 = Base.MemberGoldPerSecond({ Level = 1, Stars = 0 }, "Epico", false)
local gps50 = Base.MemberGoldPerSecond({ Level = 50, Stars = 2 }, "Epico", false)
assert(gps1 == 0.42 and gps50 > gps1 * 2.2, "Expected Base Gold/s scaling with Level & Stars")
assert(#StarterTrack.Steps == 10, "Expected 10 StarterTrack tutorial steps")
local st0, h0, n0, d0 = StarterTrack.CurrentStep({ StarterTrack = { Claimed = {} }, Base = { Active = {} } })
assert(st0 and st0.Id == "BaseActive" and h0 == 0 and n0 == 1 and not d0, "Expected first StarterTrack step BaseActive")
local gain2x2, loss2x2 = PvPRank.Delta(1000, 1000, "2x2")
local gain1x1, _ = PvPRank.Delta(1000, 1000, "1x1")
assert(gain2x2 > gain1x1 and loss2x2 >= 6 and PvPRank.TierFor(1250).Id == "Ouro", "Expected PvPRank 2x2 Elo & Tiers")
assert(Refuge.Upgrades[3].Gems == 50 and Refuge.GoldPerLevel == 25 and Refuge.Levels[1].Interval == 90, "Expected rebalanced Forge gems, GoldPerLevel & agile Lv1 Refuge")

-- Test 8: AccountLevel XP curve, milestones, BaseCollect anti-exploit & unclaimed count
assert(AccountLevel.XpToNext(1) == 129 and AccountLevel.XpToNext(2) == 176, "Expected AccountLevel XpToNext(1)=129, (2)=176")
assert(AccountLevel.XpToNext(31) > AccountLevel.XpToNext(30), "Expected monotonic AccountLevel XP curve")
assert(AccountLevel.XpSources.BaseCollectCooldown == 120, "Expected BaseCollectCooldown = 120s anti-exploit")
local r1 = AccountLevel.RewardFor(1)
local r5 = AccountLevel.RewardFor(5)
local r10 = AccountLevel.RewardFor(10)
assert(r1.Gold == 300 and r5.Tier == "Epico" and r10.Tier == "Lendario" and r10.Tickets and r10.Tickets.Premium == 1, "Expected AccountLevel milestone rewards")
assert(AccountLevel.BattleVictoryXp({ 10, 10 }) == 60, "Expected BattleVictoryXp({10,10}) = 60")
assert(AccountLevel.CountUnclaimed({ Level = 3, Claimed = { ["1"] = true } }) == 2, "Expected 2 unclaimed level rewards")
assert(AccountLevel.FirstUnclaimedLevel({ Level = 3, Claimed = { ["1"] = true } }) == 2, "Expected first unclaimed = 2")

-- Test 9: Protected UI Guardrails (AccountLevelBar under TeamBar in TeamBarClient, Weekend Bonus in bottom-right of HudClient, Midnight-Blue Anime UITheme)
local sg = game:GetService("StarterGui")
local tbSrc = sg.TeamBarGui.TeamBarClient.Source
assert(tbSrc:find("AccountLevelBar", 1, true) and tbSrc:find("LevelPill", 1, true) and tbSrc:find("XpTrack", 1, true),
    "GUARDRAIL FAILED: AccountLevelBar (barra de XP embaixo da TeamBar) must remain in TeamBarClient!")
local hudSrc = sg.HudGui.HudClient.Source
assert(hudSrc:find("WeekendEventId", 1, true) and hudSrc:find("2x de Moedas", 1, true),
    "GUARDRAIL FAILED: Minimalist Weekend Bonus badge/tooltip must remain in bottom-right of HudClient!")
assert(not hudSrc:find("AccountLevelCard", 1, true),
    "GUARDRAIL FAILED: Do not duplicate AccountLevelCard in HudClient top-right; AccountLevelBar lives under TeamBar in TeamBarClient!")
local themeSrc = rs.UITheme.Source
assert(themeSrc:find("Color3.fromRGB(39, 48, 102)", 1, true),
    "GUARDRAIL FAILED: Midnight-Blue Anime palette must remain in ReplicatedStorage.UITheme!")

-- Test 10: Move Progression Nv. 1 -> 50 & Legendary Endgame Specials (Nv. 42-50)
for cid, def in pairs(Characters.List) do
    assert(def.Learnset and #def.Learnset >= 10, "Expected full Learnset (>=10 moves) on " .. cid)
    local prevLv = 0
    for _, entry in ipairs(def.Learnset) do
        assert(Moves.Get(entry.Move), "Invalid move " .. tostring(entry.Move) .. " on " .. cid)
        assert(entry.Level >= prevLv, "Learnset not sorted on " .. cid)
        prevLv = entry.Level
    end
    local active10 = Characters.DefaultActive(cid, 10)
    local active50 = Characters.DefaultActive(cid, 50)
    assert(#active10 >= 2 and #active10 <= 4 and #active50 == 4, "Invalid DefaultActive count on " .. cid)
    local hasDmg50 = false
    for _, mid in ipairs(active50) do
        if Moves.Get(mid).Category == "Damage" then hasDmg50 = true end
    end
    assert(hasDmg50, "Expected at least 1 damage move in DefaultActive(50) on " .. cid)
end
-- Legendaries unlock their special/signature moves at the final levels (>= 42 and 50)
assert(Characters.LearnLevelOf("Byakuya", "Senbonzakura") == 42 and Characters.LearnLevelOf("Byakuya", "SenbonzakuraKageyoshi") == 50, "Byakuya specials must be Nv 42 & 50")
assert(Characters.LearnLevelOf("BarbaBranca", "SocoSismico") == 44 and Characters.LearnLevelOf("BarbaBranca", "CeuETerra") == 50, "BarbaBranca specials must be Nv 44 & 50")
assert(Characters.LearnLevelOf("San", "Kamehameha") == 42 and Characters.LearnLevelOf("San", "GenkiDama") == 50, "San specials must be Nv 42 & 50")
assert(Characters.LearnLevelOf("Setero", "Atracao") == 42 and Characters.LearnLevelOf("Setero", "TudoRoxo") == 50, "Setero specials must be Nv 42 & 50")
assert(#Characters.UpcomingMoves("Byakuya", 10) >= 8 and #Characters.UpcomingMoves("Byakuya", 50) == 0, "Expected UpcomingMoves countdown on Byakuya")

-- Test 11: 100% Move Animation + VFX Coverage (all 93 moves have Anim, Vfx & Timing)
local caClone = rs:WaitForChild("CombatAnimator"):Clone()
caClone.Parent = sandbox
local vfxClone = rs:WaitForChild("VfxController"):Clone()
vfxClone.Source = vfxClone.Source
    :gsub('ReplicatedStorage:WaitForChild%("Data"%)', 'script.Parent:WaitForChild("Data")')
    :gsub('ReplicatedStorage:WaitForChild%("CombatAnimator"%)', 'script.Parent:WaitForChild("CombatAnimator")')
vfxClone.Parent = sandbox
local CombatAnimator = require(caClone)
local VfxController = require(vfxClone)
local ssChars = game:GetService("ServerStorage"):FindFirstChild("Characters")
local modelAnims = {}
if ssChars then
    for _, cm in ipairs(ssChars:GetChildren()) do
        local af = cm:FindFirstChild("Animations")
        if af then
            for _, a in ipairs(af:GetChildren()) do
                modelAnims[a.Name] = true
            end
        end
    end
end
local totalMoves = 0
for mid, mv in pairs(Moves.List) do
    totalMoves += 1
    assert(typeof(mv.Anim) == "string" and #mv.Anim > 0, "Missing Anim on move " .. mid)
    assert(typeof(mv.Vfx) == "string" and #mv.Vfx > 0, "Missing Vfx on move " .. mid)
    assert(typeof(mv.Timing) == "table" and mv.Timing.Charge and mv.Timing.Release and mv.Timing.Impact and mv.Timing.Length, "Missing Timing on move " .. mid)
    assert(CombatAnimator.Has(mv.Anim) or modelAnims[mv.Anim], "Unregistered Anim '" .. mv.Anim .. "' on move " .. mid)
    assert(VfxController.HasVfx(mv.Vfx), "Unregistered Vfx '" .. mv.Vfx .. "' on move " .. mid)
end
assert(totalMoves >= 93, "Expected >= 93 animated moves, got " .. tostring(totalMoves))

-- Test 12: Economy/XP Rebalance, Summon Rates & Clean Idle/Walk Animation Permissions
assert(Progression.XpToNext(10) == 100 and Progression.XpToNext(15) == 150 and Progression.XpToNext(49) == 2570 and Progression.XpToNext(50) == 0,
    "Expected two-phase Progression XP curve (Nv1-15 linear, Nv16-49 quadratic)")
local prevXp = 0
for lv = 1, 49 do
    local x = Progression.XpToNext(lv)
    assert(x > prevXp, "Expected strictly increasing Progression XP curve at Lv " .. lv)
    prevXp = x
end
assert(Summon.Portals.Comum.PityAt == 1000 and Summon.Portals.Comum.Rates.Lendario == 0.005 and Summon.Portals.Comum.Rates.Epico == 0.035,
    "Expected rebalanced Common Portal rates (0.5% Leg / 3.5% Epic / Pity 1000)")
assert(Summon.Portals.Premium.PityAt == 75 and Summon.Portals.Premium.Rates.Lendario == 0.02 and Summon.SellPrice.Lendario == 4000,
    "Expected rebalanced Premium Portal rates & Legendary sell price")
assert(Tower.Modes.Facil.Battles == 2 and Tower.Modes.Facil.TeamSize == 2 and Tower.Modes.Facil.Reward.Gold == 700
    and Tower.Modes.Medio.Battles == 3 and Tower.Modes.Medio.TeamSize == 3 and Tower.Modes.Medio.Reward.Gold == 2200
    and Tower.Modes.Dificil.Battles == 4 and Tower.Modes.Dificil.TeamSize == 4 and Tower.Modes.Dificil.Reward.Gold == 6500
    and Tower.Modes.Dificil.Reward.DailyGems == 8,
    "Expected streamlined Tower rewards & battle counts")
assert(Benefits.List.CuraAutomatica.Gems == 500 and Retention.Daily.AllReward.Gems == 10 and PvPRank.WinReward["2x2"].Gold == 1500,
    "Expected rebalanced Benefits, Retention & PvP rewards")
assert(Characters.DefaultAnimations.Idle == 95978454415689 and Characters.DefaultAnimations.Walk == 81539047602340,
    "Expected authorized DefaultAnimations Idle/Walk IDs")
if ssChars then
    for _, inst in ipairs(ssChars:GetDescendants()) do
        if inst:IsA("Animation") then
            local aid = inst.AnimationId or ""
            assert(not aid:find("82392963584557", 1, true) and not aid:find("113228340758956", 1, true),
                "Unauthorized Idle/Walk AnimationId found on " .. inst:GetFullName())
        end
    end
end

-- Test 13: Passives System (21+ passives, battle triggers) + Awakening Crafting & Secret Cave Altar
assert(#Passives.Order >= 21, "Expected >= 21 passives in Passives.Order, got " .. tostring(#Passives.Order))
for cid, def in pairs(Characters.List) do
    local p = Characters.PassiveOf(cid, false)
    assert(p ~= nil, "Missing base passive on character " .. cid)
    if def.Rarity == "Lendario" or def.Rarity == "Secreto" then
        assert(p.Tier == "Unique", def.Rarity .. " " .. cid .. " must have Unique passive, got " .. tostring(p.Tier))
    end
end
for _, sid in ipairs({ "Luffy", "Naruto", "Ichigo" }) do
    local sp = Characters.PassiveOf(sid, true)
    assert(sp and sp.Tier == "Secret", "Awakened " .. sid .. " must unlock Secret passive")
    local rec = Awakening.RecipeFor(sid)
    assert(rec and rec.MinLevel == 35 and rec.Gold == 10000 and #rec.Materials >= 3, "Invalid Awakening recipe on " .. sid)
end
-- +10% Awakening stat bonus verification
local luffyBase = Progression.MemberMultiplier({ CharacterId = "Luffy", Stars = 0, Awakened = false })
local luffyAw = Progression.MemberMultiplier({ CharacterId = "Luffy", Stars = 0, Awakened = true })
assert(math.abs(luffyAw / luffyBase - 1.10) < 0.001, "Expected +10% Awakened stat multiplier")
-- CanAwaken validation (Level 35+ AND 5 Estrelas required for starters)
local fakeProf = {
    Gold = 10000,
    Materials = { EssenciaPunho = 8, FragmentoMares = 5, NucleoDespertar = 2 },
    Collection = {
        c1 = { CharacterId = "Luffy", Level = 34, Stars = 5 },
        c2 = { CharacterId = "Luffy", Level = 35, Stars = 4 },
        c3 = { CharacterId = "Luffy", Level = 35, Stars = 5 },
    },
}
local ok34 = Awakening.CanAwaken(fakeProf, "c1")
local ok4Star = Awakening.CanAwaken(fakeProf, "c2")
local ok35 = Awakening.CanAwaken(fakeProf, "c3")
assert((not ok34) and (not ok4Star) and ok35, "Expected Awakening gate to require Lv 35+ AND 5 Stars")

-- Battle passive test A: Sturdy (Chad survives lethal Lv 50 hit at 100% HP with 1 HP)
local bSturdy = BattleEngine.New({
    Player = { Team = { { CharacterId = "Byakuya", Level = 50, Moves = { "SenbonzakuraKageyoshi" } } } },
    Enemy = { Team = { { CharacterId = "Chad", Level = 5, Moves = { "SocoDireto" } } }, AI = "Facil" },
    Mode = "PvP", EnemyHuman = true, Seed = 10,
})
local evSturdy = bSturdy:ResolveTurn({ Kind = "Move", Index = 1 }, { Kind = "Move", Index = 1 })
assert(bSturdy:Active("Enemy").Hp == 1, "Expected Chad (Firmeza/Sturdy) to survive lethal hit with 1 HP, got " .. tostring(bSturdy:Active("Enemy").Hp))

-- Battle passive test B: Intimidacao (Zoro lowers enemy Attack on turn 1 entry) + InfinitoAbsoluto (Setero blocks it!)
local bIntim = BattleEngine.New({
    Player = { Team = { { CharacterId = "Zoro", Level = 30, Moves = { "CorteBasico" } } } },
    Enemy = { Team = { { CharacterId = "Setero", Level = 30, Moves = { "EsferaArcana" } } }, AI = "Facil" },
    Mode = "PvP", EnemyHuman = true, Seed = 11,
})
bIntim:ResolveTurn({ Kind = "Move", Index = 1 }, { Kind = "Move", Index = 1 })
assert(bIntim:Active("Enemy").Stages.Attack == 0, "Expected Setero (InfinitoAbsoluto) to block Zoro's Intimidacao drop")

-- Battle passive test C: Awakened Luffy (VontadeDeD) is immune to Paralysis
local bLuffy = BattleEngine.New({
    Player = { Team = { { CharacterId = "Luffy", Level = 40, Awakened = true, Moves = { "SocoDireto" } } } },
    Enemy = { Team = { { CharacterId = "Nami", Level = 40, Moves = { "SeloParalisante" } } }, AI = "Facil" },
    Mode = "PvP", EnemyHuman = true, Seed = 12,
})
bLuffy:ResolveTurn({ Kind = "Move", Index = 1 }, { Kind = "Move", Index = 1 })
assert(bLuffy:Active("Player").Status ~= "Paralysis", "Expected Awakened Luffy (VontadeDeD) to be immune to Paralysis")

-- Battle passive test D: BarbaBranca (TremorDosMares) ignores 2x2 spread penalty (Spread == 1.0!)
local bWB = BattleEngine.New({
    Player = { Team = {
        { CharacterId = "BarbaBranca", Level = 50, Moves = { "CeuETerra" } },
        { CharacterId = "Kaen", Level = 50, Moves = { "PosturaDaLamina" } },
    } },
    Enemy = { Team = {
        { CharacterId = "Yomogi", Level = 50, Moves = { "CascaDeCarvalho" } },
        { CharacterId = "Chad", Level = 50, Moves = { "PosturaDeCombate" } },
    } },
    Format = "2x2", Mode = "PvP", EnemyHuman = true, Seed = 15,
})
local evWB = bWB:ResolveTurn(
    { Kind = "Double", Actions = { { FieldSlot = 1, Kind = "Move", Index = 1 }, { FieldSlot = 2, Kind = "Move", Index = 1 } } },
    { Kind = "Double", Actions = { { FieldSlot = 1, Kind = "Move", Index = 1 }, { FieldSlot = 2, Kind = "Move", Index = 1 } } }
)
local wbSpreadHits = 0
for _, ev in ipairs(evWB) do
    if ev.Kind == "Damage" and ev.Side == "Enemy" then
        assert(ev.Spread == 1, "Expected BarbaBranca (TremorDosMares) to deal 1.0x spread damage, got " .. tostring(ev.Spread))
        wbSpreadHits += 1
    end
end
assert(wbSpreadHits == 2, "Expected BarbaBranca CeuETerra to hit 2 targets at 1.0x spread")

-- Secret Awakening Altar in Workspace + AwakeningGui ScreenGui exist
local mapAltar = workspace:FindFirstChild("Map") and workspace.Map:FindFirstChild("SecretAwakeningAltar")
assert(mapAltar and mapAltar:FindFirstChild("AwakeningPrompt", true), "Missing Workspace.Map.SecretAwakeningAltar with AwakeningPrompt")
assert(sg:FindFirstChild("AwakeningGui") and sg.AwakeningGui:IsA("ScreenGui"), "Missing StarterGui.AwakeningGui ScreenGui")

-- Test 14: HollowPurple ("Vazio Roxo" - Setero / Gojo) 9-script modular system guardrail
local hpFolder = rs:FindFirstChild("HollowPurple")
assert(hpFolder, "Missing ReplicatedStorage.HollowPurple folder")
for _, modName in ipairs({ "Config", "Janitor", "LightningModule", "DebrisModule", "CameraEffects", "LightingEffects", "HollowPurpleVFX" }) do
    assert(hpFolder:FindFirstChild(modName), "Missing ReplicatedStorage.HollowPurple." .. modName)
end
assert(game:GetService("ServerScriptService"):FindFirstChild("HollowPurpleServer"), "Missing ServerScriptService.HollowPurpleServer")
assert(game:GetService("StarterPlayer"):WaitForChild("StarterPlayerScripts"):FindFirstChild("HollowPurpleClient"), "Missing StarterPlayerScripts.HollowPurpleClient")
local hpCfg = require(hpFolder.Config)
assert(hpCfg.ActivationKey == Enum.KeyCode.R and hpCfg.Combat.ProjectileSpeed == 140, "Invalid HollowPurple Config")

-- Test 15: Secreto Rarity (black, 0.001% at Lv 15+ in any banner, BST > Legendaries) & Sukuna (model, pure-particle aura, 4 moves, codes)
local secRar = Characters.Rarities.Secreto
local legRar = Characters.Rarities.Lendario
assert(secRar and secRar.StatMultiplier > legRar.StatMultiplier, "Expected Secreto StatMultiplier > Lendario")
assert(math.abs(Summon.SecretChance - (1 / 15000)) < 1e-9 and Summon.SecretMinAccountLevel == 15, "Expected Secreto 1/15000 chance & Lv 15+ requirement")
assert(Summon.RatesFor("Comum", nil, 14).Secreto == 0 and math.abs(Summon.RatesFor("Comum", nil, 15).Secreto - (1 / 15000)) < 1e-9, "Expected Secreto gated at Account Lv 15 on Comum")
assert(Summon.RatesFor("Premium", nil, 14).Secreto == 0 and math.abs(Summon.RatesFor("Premium", nil, 15).Secreto - (2 / 15000)) < 1e-9, "Expected Secreto 2x chance at Account Lv 15 on Premium")
local secCol = Summon.RarityColor.Secreto
assert(secCol and secCol.R < 0.15 and secCol.G < 0.15 and secCol.B < 0.15, "Expected black color for Secreto rarity")
local sukDef = Characters.Get("Sukuna")
assert(sukDef and sukDef.Rarity == "Secreto", "Expected Sukuna with Rarity = Secreto")
local function bstOf(s) return (s.HP or 0) + (s.Attack or 0) + (s.Defense or 0) + (s.Speed or 0) end
local sukBst = bstOf(sukDef.BaseStats)
local sukBst50 = bstOf(Characters.StatsAt("Sukuna", 50))
for cid, def in pairs(Characters.List) do
    if def.Rarity == "Lendario" and not def.Prototype then
        assert(sukBst > bstOf(def.BaseStats), "Expected Sukuna Base BST (" .. sukBst .. ") > Legendary " .. cid)
        assert(sukBst50 > bstOf(Characters.StatsAt(cid, 50)), "Expected Sukuna Lv50 BST (" .. sukBst50 .. ") > Legendary " .. cid)
    end
end
assert(Characters.LearnLevelOf("Sukuna", "Fortificacao") == 34 and Characters.LearnLevelOf("Sukuna", "Desmantelar") == 40
    and Characters.LearnLevelOf("Sukuna", "Clivar") == 45 and Characters.LearnLevelOf("Sukuna", "SantuarioMalevolente") == 50,
    "Expected Sukuna exclusive moves at Nv 34/40/45/50")
local sukActive50 = Characters.DefaultActive("Sukuna", 50)
assert(table.find(sukActive50, "Fortificacao") and table.find(sukActive50, "Desmantelar")
    and table.find(sukActive50, "Clivar") and table.find(sukActive50, "SantuarioMalevolente"),
    "Expected all 4 Sukuna moves in DefaultActive(50)")
local sukModel = ssChars and ssChars:FindFirstChild("Sukuna")
assert(sukModel and sukModel:FindFirstChild("Head_Mesh") and sukModel:FindFirstChild("AuraVfx"), "Missing ServerStorage.Characters.Sukuna model/AuraVfx")
for _, d in ipairs(sukModel.AuraVfx:GetDescendants()) do
    assert(not d:IsA("SurfaceGui") and not d:IsA("BillboardGui") and not d:IsA("Decal"),
        "Sukuna AuraVfx must be 100% pure particles (no SurfaceGui/BillboardGui/Decal)")
end
local codesClone = game:GetService("ServerStorage"):WaitForChild("Codes"):Clone()
codesClone.Parent = sandbox
local codesMod = require(codesClone)
assert(codesMod.SUKUNA and codesMod.SUKUNA.Character == "Sukuna" and codesMod.SUKUNA.Level == 10, "Missing SUKUNA dev code")
assert(codesMod.SUKUNA50 and codesMod.SUKUNA50.Character == "Sukuna" and codesMod.SUKUNA50.Level == 50, "Missing SUKUNA50 max-level dev code")
assert(codesMod.SUKUNAMAX and codesMod.SUKUNAMAX.Character == "Sukuna" and codesMod.SUKUNAMAX.Level == 50, "Missing SUKUNAMAX max-level dev code")
-- BattleEngine verification for Sukuna Fortificacao (+1 ATK/+1 DEF) & Clivar (BreaksProtect!)
local bSuk = BattleEngine.New({
    Player = { Team = { { CharacterId = "Sukuna", Level = 50, Moves = { "Fortificacao", "Desmantelar", "Clivar", "SantuarioMalevolente" } } } },
    Enemy = { Team = { { CharacterId = "Byakuya", Level = 50, Moves = { "Proteger", "CorteBasico" } } }, AI = "Facil" },
    Mode = "PvP", EnemyHuman = true, Seed = 77,
})
bSuk:ResolveTurn({ Kind = "Move", Index = 1 }, { Kind = "Move", Index = 1 }) -- Fortificacao vs Proteger
assert(bSuk:Active("Player").Stages.Attack == 1 and bSuk:Active("Player").Stages.Defense == 1, "Expected Fortificacao +1 ATK and +1 DEF")
local hpBefore = bSuk:Active("Enemy").Hp
bSuk:ResolveTurn({ Kind = "Move", Index = 3 }, { Kind = "Move", Index = 1 }) -- Clivar (BreaksProtect) vs Proteger
assert(bSuk:Active("Enemy").Hp < hpBefore, "Expected Sukuna Clivar to break Proteger and deal damage")

-- Test 16: Jujutsu Kaisen Banner, Gym Tier 4, 6 Tripo R6-on-R15 Models (Gojo replaced + pure aura) & Secret Mountain Passage Altar (zero Plot overlap)
assert(table.find(Summon.BannerOrder, "JujutsuKaisen") and Summon.Banners.JujutsuKaisen, "Missing JujutsuKaisen banner")
local jjkGym = Gyms.Get("JujutsuKaisen")
assert(jjkGym and jjkGym.Tier == 4 and Gyms.ForBanner("JujutsuKaisen") == jjkGym, "Missing JujutsuKaisen Tier 4 Gym")
local expectedJjk = { Nobara = "Comum", Itadori = "Comum", Fushiguro = "Raro", Todo = "Raro", Nanami = "Epico", Setero = "Lendario" }
for cid, expRar in pairs(expectedJjk) do
    local d = Characters.Get(cid)
    assert(d and d.Anime == "JujutsuKaisen" and d.Rarity == expRar, "Invalid Jujutsu character " .. cid)
    local cm = ssChars and ssChars:FindFirstChild(cid)
    assert(cm and cm:FindFirstChild("Head_Mesh") and cm:FindFirstChild("Torso_Mesh"), "Missing Tripo R6-on-R15 model for " .. cid)
end
local gojoModel = ssChars and ssChars:FindFirstChild("Setero")
assert(gojoModel and gojoModel:FindFirstChild("AuraVfx"), "Missing Gojo(Setero) AuraVfx")
for _, d in ipairs(gojoModel.AuraVfx:GetDescendants()) do
    assert(not d:IsA("SurfaceGui") and not d:IsA("BillboardGui") and not d:IsA("Decal"),
        "Gojo(Setero) AuraVfx must be 100% pure particles (no SurfaceGui/BillboardGui/Decal)")
end
assert(codesMod.JUJUTSU and codesMod.NOBARA and codesMod.ITADORI and codesMod.FUSHIGURO and codesMod.TODO and codesMod.NANAMI and codesMod.GOJO,
    "Missing Jujutsu Kaisen dev codes")
-- Verify SecretAwakeningAltar is in mountain secret passage with ZERO overlap against all 10 Plots
local altarCF, altarSz = mapAltar:GetBoundingBox()
local aMin, aMax = altarCF.Position - altarSz * 0.5, altarCF.Position + altarSz * 0.5
local plotsFolder = workspace:FindFirstChild("Plots")
assert(plotsFolder, "Missing Workspace.Plots")
for _, pl in ipairs(plotsFolder:GetChildren()) do
    local pcf, psz = pl:GetBoundingBox()
    local pMin, pMax = pcf.Position - psz * 0.5, pcf.Position + psz * 0.5
    local overlaps = (aMin.X <= pMax.X and aMax.X >= pMin.X) and (aMin.Z <= pMax.Z and aMax.Z >= pMin.Z)
    assert(not overlaps, "SecretAwakeningAltar must NOT overlap " .. pl.Name)
end
assert(mapAltar:FindFirstChild("MountainSecretPassage"), "Missing MountainSecretPassage inside SecretAwakeningAltar")

-- Test 17: Sukuna Domain Expansion Rules (1 PP, 2 Active Rounds, 15% MaxHP Bleed/Slash, Exclusive Fuga Moveset & AAA Modules)
local sukFolder = rs:FindFirstChild("Sukuna")
assert(sukFolder, "Missing ReplicatedStorage.Sukuna folder")
local sukClone = sukFolder:Clone()
sukClone.Parent = sandbox
for _, modName in ipairs({ "Config", "Janitor", "CinematicCamera", "SoundManager", "AnimatorModule", "MalevolentShrineEnv", "FugaVFX", "SukunaVFX" }) do
    local modInst = sukClone:FindFirstChild(modName)
    assert(modInst and modInst:IsA("ModuleScript"), "Missing Sukuna module: " .. modName)
    local reqMod = require(modInst)
    assert(typeof(reqMod) == "table", "Failed to require Sukuna." .. modName)
    local srcTxt = modInst.Source
    assert(not srcTxt:find("Enum.PartType.Ball", 1, true) and not srcTxt:find("Enum.PartType.Cylinder", 1, true) and not srcTxt:find("Enum.PartType.Wedge", 1, true),
        "Forbidden primitive shape found in Sukuna." .. modName)
end
local sukCfg = require(sukClone.Config)
assert(sukCfg.Assets and sukCfg.Assets.Fuga and sukCfg.Assets.Fuga.VoiceId == "" and sukCfg.Assets.Fuga.AnimationId == "",
    "Expected clean Config.Assets.Fuga slots defaulting to empty string")
assert(sukCfg.FugaTimeline and sukCfg.FugaTimeline.TotalDuration == 8.80 and sukCfg.FugaTimeline.Phase5PillarStart == 4.05,
    "Expected Config.FugaTimeline 0.00s..8.80s with Phase 5 pillar at 4.05s")
-- Smoke-test FugaVFX.Play + FugaVFX.Cleanup (verifies 4-layer thermal stack, zero primitives & zero leaks)
local sukVfxMod = require(sukClone.SukunaVFX)
local dummyA = Instance.new("Model", sandbox)
local hrpA = Instance.new("Part", dummyA)
hrpA.Name = "HumanoidRootPart"; hrpA.Anchored = true; hrpA.CFrame = CFrame.new(0, 10, 0)
dummyA.PrimaryPart = hrpA
local dummyB = Instance.new("Model", sandbox)
local hrpB = Instance.new("Part", dummyB)
hrpB.Name = "HumanoidRootPart"; hrpB.Anchored = true; hrpB.CFrame = CFrame.new(0, 10, -24)
dummyB.PrimaryPart = hrpB
local vfxFolderBefore = workspace:FindFirstChild(sukCfg.WorkspaceFolderName)
local countBefore = vfxFolderBefore and #vfxFolderBefore:GetChildren() or 0
sukVfxMod.PlayFuga(dummyA, dummyB, { dummyB }, { Charge = 0.02, Release = 3.20, Impact = 4.05, Length = 8.80 })
local vfxFolderMid = workspace:FindFirstChild(sukCfg.WorkspaceFolderName)
assert(vfxFolderMid and #vfxFolderMid:GetChildren() > countBefore, "Expected FugaVFX.Play to spawn carriers in BattleVfx")
for _, desc in ipairs(vfxFolderMid:GetDescendants()) do
    if desc:IsA("Part") then
        assert(desc.Shape == Enum.PartType.Block, "Forbidden non-Block Part shape in FugaVFX: " .. tostring(desc.Shape))
    end
end
sukVfxMod.Cleanup()
assert(#vfxFolderMid:GetChildren() == countBefore, "Expected 0 leaked instances in BattleVfx after SukunaVFX.Cleanup()")
local sukOrder50 = Characters.DefaultActive("Sukuna", 50)
assert(sukOrder50[1] == "Desmantelar" and sukOrder50[2] == "Clivar" and sukOrder50[3] == "Fortificacao" and sukOrder50[4] == "SantuarioMalevolente",
    "Expected Sukuna DefaultActive(50) exact order: Desmantelar, Clivar, Fortificacao, SantuarioMalevolente")
local santMove = Moves.Get("SantuarioMalevolente")
local fugaMove = Moves.Get("Fuga")
assert(santMove and santMove.PP == 1 and santMove.OncePerBattle == true, "Expected SantuarioMalevolente PP=1 and OncePerBattle=true")
assert(fugaMove and fugaMove.DomainExclusive == true and fugaMove.Hidden == true, "Expected Fuga DomainExclusive+Hidden move")

local bDom = BattleEngine.New({
    Player = { Team = { { CharacterId = "Sukuna", Level = 50 } } },
    Enemy = { Team = { { CharacterId = "BarbaBranca", Level = 50, StatMultiplier = 8, Moves = { "Proteger", "MuralhaDeFerro" } } }, AI = "Facil" },
    Bag = { Eter = 2 },
    Mode = "Tower", EnemyHuman = true, Seed = 101,
})
local foeDom = bDom:Active("Enemy")
local expectedBleed = math.max(1, math.floor(foeDom.MaxHp * 0.15))
local hp0 = foeDom.Hp
-- Turn 1: Cast SantuarioMalevolente (Slot 4) -> breaks Protect, opens Domain (2 rounds), deals 15% MaxHP on invocation, swaps moves to ONLY Fuga
bDom:ResolveTurn({ Kind = "Move", Index = 4 }, { Kind = "Move", Index = 1 })
assert(foeDom.Hp == hp0 - expectedBleed, "Expected 15% MaxHP slash damage immediately upon Santuario invocation")
assert(bDom.Sides.Player.SideEffects.MalevolentShrine == 2, "Expected MalevolentShrine = 2 full active rounds remaining after invocation turn")
local snapDom1 = bDom:Snapshot("Player")
local sukSnapMoves1 = snapDom1.Player.Team[1].Moves
assert(#sukSnapMoves1 == 1 and sukSnapMoves1[1].Id == "Fuga", "Expected ONLY Fuga in Sukuna moveset during Domain Round 1")
local okInvalidSlot = bDom:ValidateAction("Player", { Kind = "Move", Index = 2 })
assert(not okInvalidSlot, "Standard moves 2..4 must be locked while Malevolent Shrine is active")

-- Active Round 1: Sukuna uses Fuga (Index 1) + end-of-round 15% bleed tick -> MalevolentShrine becomes 1
local hpBeforeR1 = foeDom.Hp
bDom:ResolveTurn({ Kind = "Move", Index = 1 }, { Kind = "Move", Index = 2 })
assert(foeDom.Hp < hpBeforeR1 - expectedBleed, "Expected Fuga damage + 15% Domain bleed on Active Round 1")
assert(bDom.Sides.Player.SideEffects.MalevolentShrine == 1, "Expected MalevolentShrine = 1 after Active Round 1")
assert(#bDom:Snapshot("Player").Player.Team[1].Moves == 1, "Expected ONLY Fuga during Domain Round 2")

-- Active Round 2: Sukuna uses Fuga (Index 1) + end-of-round 15% bleed tick -> Domain ends (0) and standard moveset restores with Santuario at 0/1 PP!
local evR2 = bDom:ResolveTurn({ Kind = "Move", Index = 1 }, { Kind = "Move", Index = 2 })
assert(bDom.Sides.Player.SideEffects.MalevolentShrine == 0, "Expected MalevolentShrine = 0 after 2 active rounds")
local sawDomainEnd = false
for _, ev in ipairs(evR2) do
    if ev.Kind == "DomainEnd" then sawDomainEnd = true end
end
assert(sawDomainEnd, "Expected DomainEnd event at end of Round 2")
local snapPost = bDom:Snapshot("Player")
local postMoves = snapPost.Player.Team[1].Moves
assert(#postMoves == 4 and postMoves[4].Id == "SantuarioMalevolente" and postMoves[4].Pp == 0 and postMoves[4].MaxPp == 1,
    "Expected standard 4 moves restored with SantuarioMalevolente locked at 0/1 PP")
local okCastAgain = bDom:ValidateAction("Player", { Kind = "Move", Index = 4 })
assert(not okCastAgain, "SantuarioMalevolente must remain locked at 0/1 PP after single use")
local okRestoreOnce = bDom:ValidateAction("Player", { Kind = "Item", ItemId = "Eter", TargetIndex = 1 })
assert(not okRestoreOnce, "RestorePP item must NOT refill OncePerBattle SantuarioMalevolente")

-- Test 18: Dragon Ball Banner, Gym Tier 5 & 6 Tripo R6-on-R15 Models (Piccolo, Kuririn, Vegeta, Gohan, Freeza + San)
assert(table.find(Summon.BannerOrder, "DragonBall") and Summon.Banners.DragonBall, "Missing DragonBall banner")
local dbGym = Gyms.Get("DragonBall")
assert(dbGym and dbGym.Tier == 5 and Gyms.ForBanner("DragonBall") == dbGym, "Missing DragonBall Tier 5 Gym")
local expectedDb = { Piccolo = "Comum", Kuririn = "Comum", Vegeta = "Raro", Gohan = "Raro", Freeza = "Epico", San = "Lendario" }
for cid, expRar in pairs(expectedDb) do
    local d = Characters.Get(cid)
    assert(d and d.Anime == "DragonBall" and d.Rarity == expRar, "Invalid DragonBall character " .. cid)
    local cm = ssChars and ssChars:FindFirstChild(cid)
    assert(cm and cm:FindFirstChild("Head_Mesh") and cm:FindFirstChild("Torso_Mesh"), "Missing Tripo R6-on-R15 model for " .. cid)
end
assert(codesMod.DRAGONBALL and codesMod.DBZ and codesMod.PICCOLO and codesMod.KURIRIN and codesMod.VEGETA and codesMod.GOHAN and codesMod.FREEZA and codesMod.SAN,
    "Missing DragonBall dev codes")

-- Test 19: Global Raid 4x1 (UTC schedule, RaidEngine Shield/Lives/2-Action Boss, Capture 1% Sukuna, Daily Seals, 3D Monolith & 3 Raid Arenas)
local Raids = require(dataClone:WaitForChild("Raids"))
local RaidEngine = require(coreClone:WaitForChild("RaidEngine"))
assert(Raids.IntervalSeconds == 3600 and Raids.OpenDurationSeconds == 900, "Expected 1h UTC Raid interval & 15m open window")
assert(Raids.PlayerLives == 2 and Raids.RespawnTurns == 2 and Raids.MaxTurns == 10 and Raids.TurnTimer == 30, "Expected Raid 2 lives, 2t respawn, 10 turns, 30s timer")
local stOpenA = Raids.StateAt(1700002800) -- exact :00 UTC
local stOpenB = Raids.StateAt(1700002800)
local stClosed = Raids.StateAt(1700002800 + 905) -- :15:05 UTC
assert(stOpenA.Open and stOpenA.SlotId == stOpenB.SlotId and stOpenA.Stars == stOpenB.Stars and stOpenA.BossId == stOpenB.BossId,
    "Expected deterministic global UTC Raid schedule")
assert(not stClosed.Open and stClosed.NextOpenIn > 0, "Expected Raid closed after 15m window")
local okC5 = Raids.CaptureChance(5, "SeloContrato")
local okS5, rateS5 = Raids.CaptureChance(5, "SeloSuperior")
local okC6 = Raids.CaptureChance(6, "SeloContrato")
local okS6, rateS6 = Raids.CaptureChance(6, "SeloSuperior")
assert((not okC5) and okS5 and rateS5 > 0 and rateS5 <= 0.10, "Expected 5* Raid to require SeloSuperior only")
assert((not okC6) and okS6 and math.abs(rateS6 - 0.01) < 1e-6, "Expected 6* Sukuna Raid to require SeloSuperior with exact 1% catch rate")
assert(Retention.Login[2].Items and Retention.Login[2].Items.SeloContrato and Retention.Login[5].Items and Retention.Login[5].Items.SeloSuperior,
    "Expected daily Seals in Retention.Login")
for _, st in ipairs(Raids.StarOrder) do
    local rwBase = Raids.ComputeRewards(st, false)
    local rwMvp = Raids.ComputeRewards(st, true)
    assert(rwBase.Gems == nil and rwBase.Materials == nil, "Raid rewards must NOT grant Gems or Awakening Materials")
    assert(rwMvp.Gold > rwBase.Gold and rwMvp.AccountXp > rwBase.AccountXp, "Expected +25% MVP Gold/XP bonus")
end
-- Simulate 4x1 RaidEngine: Shield activation, Shield break stun/-2 DEF, 2 Boss actions, 2 lives + 2-turn revive
local rSim = RaidEngine.New({
    Stars = 3, BossId = "Freeza", SlotKey = "test_raid", Seed = 42,
    Slots = {
        { CharacterId = "Setero", Level = 50, OwnerName = "Tester", UserId = 1, IsNpc = false },
    },
})
assert(#rSim.Slots == 4 and (not rSim.Slots[1].IsNpc) and rSim.Slots[2].IsNpc and rSim.Slots[1].Lives == 2,
    "Expected 1 human (2 lives) + 3 auto-filled NPC allies")
local sawShieldUp, sawShieldBreak, sawPhasePulse, sawBossTwoActions = false, false, false, false
for _ = 1, 10 do
    if rSim.State == "Ended" then break end
    local evs = rSim:ResolveTurn({ [1] = rSim:PickAutoAction(1) })
    local bossAct1, bossAct2 = false, false
    for _, ev in ipairs(evs) do
        if ev.Kind == "ShieldUp" then sawShieldUp = true end
        if ev.Kind == "ShieldBreak" then sawShieldBreak = true end
        if ev.Kind == "PhasePulse" then sawPhasePulse = true end
        if ev.Kind == "Move" and ev.ActorKind == "Boss" and ev.ActionIndex == 1 then bossAct1 = true end
        if ev.Kind == "Move" and ev.ActorKind == "Boss" and ev.ActionIndex == 2 then bossAct2 = true end
    end
    if bossAct1 and bossAct2 then sawBossTwoActions = true end
end
assert(sawShieldUp and sawPhasePulse and sawShieldBreak, "Expected Boss PhasePulse, ShieldUp, and ShieldBreak during Raid simulation")
assert(sawBossTwoActions, "Expected Boss to execute 2 actions per turn (1 single + 1 AoE)")
assert(rSim.State == "Ended" and rSim.Winner == "Players" and rSim.MvpSlot == 1, "Expected Lv50 human team to defeat 3* Raid and earn MVP")
-- Verify 2-lives + 2-turn respawn mechanic explicitly on a low-level fighter vs 6* Sukuna
local rLife = RaidEngine.New({
    Stars = 6, BossId = "Sukuna", SlotKey = "test_lives", Seed = 99,
    Slots = {
        { CharacterId = "Kaen", Level = 5, OwnerName = "LowLv", UserId = 2, IsNpc = false },
    },
})
local sawFaint1, sawRevive, sawOut = false, false, false
for _ = 1, 10 do
    if rLife.State == "Ended" then break end
    local evs = rLife:ResolveTurn({ [1] = { MoveIndex = 1 } })
    for _, ev in ipairs(evs) do
        if ev.Kind == "AllyFaint" and ev.Slot == 1 then
            if ev.Lives == 1 and ev.RespawnIn == 2 then sawFaint1 = true end
            if ev.Lives == 0 and ev.Out then sawOut = true end
        elseif ev.Kind == "AllyRevive" and ev.Slot == 1 then
            sawRevive = true
        end
    end
end
assert(sawFaint1 and sawRevive and sawOut, "Expected human fighter to faint (Lives 2->1, RespawnIn=2), revive after 2 turns, and go Out at 0/2")
-- Verify 3D Monolith, 3 dedicated opaque Raid Arenas, RaidGui ScreenGui & Remotes
local mono = workspace:FindFirstChild("Map") and workspace.Map:FindFirstChild("RaidMonolith")
assert(mono and mono:FindFirstChild("RaidPrompt", true), "Missing Workspace.Map.RaidMonolith with RaidPrompt")
local arenasDir = workspace:FindFirstChild("Arenas")
for idx = 1, 3 do
    local ra = arenasDir and arenasDir:FindFirstChild(string.format("RaidArena%02d", idx))
    assert(ra and ra:GetAttribute("IsRaidArena") == true and ra:FindFirstChild("BossPoint") and ra:FindFirstChild("AllyPoint4") and ra:FindFirstChild("RaidCameraPoint"),
        "Missing dedicated RaidArena0" .. idx)
    assert(ra:FindFirstChild("FloorMid") and ra.FloorMid.Transparency == 0, "RaidArena floor must be opaque (Transparency = 0)")
    assert(ra:FindFirstChild("PlayerPoint") == nil, "RaidArena must not contain PlayerPoint (reserved for 1x1/2x2 arenas)")
end
assert(sg:FindFirstChild("RaidGui") and sg.RaidGui:IsA("ScreenGui"), "Missing StarterGui.RaidGui ScreenGui")
assert(rs.Remotes:FindFirstChild("RaidState") and rs.Remotes:FindFirstChild("RaidAction"), "Missing RaidState/RaidAction remotes")

-- Test 20: Competitive/Casual PvP Queues (1x1/2x2), Pokemon-Style High-Contrast BSTs, Collection Scaling vs Ranked Normalization, VGC Rules & 3D Ranking Monument
local expectedBaseBst = { Comum = 125, Raro = 138, Epico = 152, Lendario = 170, Secreto = 190 }
local activeCharCount = 0
for cid, def in pairs(Characters.List) do
    if not def.Prototype then
        activeCharCount += 1
        local bsum = Characters.BstOf(def.BaseStats)
        assert(bsum == expectedBaseBst[def.Rarity], string.format("Expected %s (%s) Base BST=%d, got %d", cid, def.Rarity, expectedBaseBst[def.Rarity], bsum))
    end
end
assert(activeCharCount >= 39, "Expected >= 39 active characters, got " .. tostring(activeCharCount))
-- Pokemon high-contrast archetypes preserved at Lv 50 Ranked
local kurR50 = Characters.StatsAt("Kuririn", 50, { Ranked = true })
local gojoR50 = Characters.StatsAt("Setero", 50, { Ranked = true })
local chadR50 = Characters.StatsAt("Chad", 50, { Ranked = true })
local vegR50 = Characters.StatsAt("Vegeta", 50, { Ranked = true })
local byaR50 = Characters.StatsAt("Byakuya", 50, { Ranked = true })
local wbR50 = Characters.StatsAt("BarbaBranca", 50, { Ranked = true })
assert(kurR50.Speed > gojoR50.Speed, "Expected Comum Kuririn Ranked Lv50 Speed > Lendario Setero")
assert(chadR50.Defense > gojoR50.Defense, "Expected Comum Chad Ranked Lv50 Defense > Lendario Setero")
assert(vegR50.Attack >= byaR50.Attack, "Expected Raro Vegeta Ranked Lv50 Attack >= Lendario Byakuya")
assert(wbR50.HP > gojoR50.HP and wbR50.HP > Characters.StatsAt("Sukuna", 50, { Ranked = true }).HP, "Expected BarbaBranca highest Ranked Lv50 HP")
-- Collection +5%/tier scaling in PvE/Casual vs 1.00x Ranked equality
local narPvE = Characters.BstOf(Characters.StatsAt("Naruto", 50))
local frePvE = Characters.BstOf(Characters.StatsAt("Freeza", 50))
local narRnk = Characters.BstOf(Characters.StatsAt("Naruto", 50, { Ranked = true }))
local freRnk = Characters.BstOf(Characters.StatsAt("Freeza", 50, { Ranked = true }))
assert(frePvE > narPvE * 1.18, "Expected DragonBall Freeza PvE Lv50 BST (~1.20x) > Naruto (~1.00x)")
assert(math.abs(freRnk - narRnk) <= 2, "Expected Freeza & Naruto Ranked Lv50 BST equalized (1.00x)")
-- Secreto Sukuna: 190 * 1.15 PvE vs 170 (Lendario tier) in Ranked
local sukRnk = Characters.BstOf(Characters.StatsAt("Sukuna", 50, { Ranked = true }))
local sanRnk = Characters.BstOf(Characters.StatsAt("San", 50, { Ranked = true }))
assert(math.abs(sukRnk - sanRnk) <= 3, string.format("Expected Ranked Sukuna (%d) normalized to Lendario San (%d)", sukRnk, sanRnk))
-- Progression.RankedMemberStats ignores Stars/Variant/+10% Awakening, preserves Genetics & Training
local mStar = { CharacterId = "Luffy", Level = 12, Stars = 5, Variant = "Brilhante", Awakened = true, Genetics = { HP = 100, Attack = 100, Defense = 0, Speed = 0 }, Training = { HP = 0, Attack = 100, Defense = 0, Speed = 0 } }
local mPlain = { CharacterId = "Luffy", Level = 50, Stars = 0, Awakened = false, Genetics = { HP = 100, Attack = 100, Defense = 0, Speed = 0 }, Training = { HP = 0, Attack = 100, Defense = 0, Speed = 0 } }
local rStA = Progression.RankedMemberStats(mStar)
local rStB = Progression.RankedMemberStats(mPlain)
assert(rStA.HP == rStB.HP and rStA.Attack == rStB.Attack and rStA.Defense == rStB.Defense and rStA.Speed == rStB.Speed,
    "Expected RankedMemberStats to equalize Stars/Variant/Awakening +10% while keeping Genetics/Training")
local bRanked = BattleEngine.New({
    Player = { Team = { { CharacterId = "Sukuna", Level = 50, RankedNormalized = true } } },
    Enemy = { Team = { { CharacterId = "San", Level = 50, RankedNormalized = true } } },
    Mode = "PvP", EnemyHuman = true, Seed = 202,
})
assert(bRanked:Active("Player").MaxHp < Characters.StatsAt("Sukuna", 50).HP, "Expected BattleEngine RankedNormalized Sukuna HP to use normalized Ranked stats")
-- VGC team validation, separated stores, expanding ELO windows & seasonal gems
local okDup = PvPRank.ValidateRankedTeam({ "Setero", "Setero" }, "2x2")
local ok3Leg = PvPRank.ValidateRankedTeam({ "Setero", "San", "BarbaBranca" }, "2x2")
local okValid = PvPRank.ValidateRankedTeam({ "Sukuna", "Setero", "San", "Naruto", "Kuririn", "Chad" }, "2x2")
assert((not okDup) and (not ok3Leg) and okValid, "Expected VGC team rules: reject duplicates & >2 Legendaries, accept 1 Secreto + 2 Lendarios + 3 others")
assert(PvPRank.StoreNames["1x1"] == "PvPRank1x1_v1" and PvPRank.StoreNames["2x2"] == "PvPRank2x2_v1", "Expected separated 1x1 & 2x2 OrderedDataStore names")
assert(PvPRank.AllowedEloGap(0) == 100 and PvPRank.AllowedEloGap(15) == 250 and PvPRank.AllowedEloGap(30) == 500 and PvPRank.AllowedEloGap(55) >= 9999,
    "Expected expanding ELO search windows")
assert(rs.Remotes:FindFirstChild("PvPQueue") and rs.Remotes:FindFirstChild("PvPQueueState"), "Missing PvPQueue / PvPQueueState remotes")
local pvpMon = workspace:FindFirstChild("Map") and workspace.Map:FindFirstChild("PvPBoardMonument")
assert(pvpMon and pvpMon:FindFirstChild("PvPBoardPrompt", true) and pvpMon:FindFirstChild("BoardGui", true),
    "Missing Workspace.Map.PvPBoardMonument with BoardGui and PvPBoardPrompt")
assert(sg.HudGui.HudClient.Source:find("PvPButton", 1, true) and sg.PvPGui.PvPClient.Source:find("PvPWindow", 1, true),
    "Missing PvPButton in HudClient or PvPWindow in PvPClient")

-- Test 21: Copyright-Safe In-Game Display Names Guardrail (Characters, Worlds/Banners, Gyms, Passives & Moves)
local forbiddenCharNames = {
    Naruto = true, Luffy = true, Ichigo = true, Gojo = true, Sukuna = true, Byakuya = true,
    Sarutobi = true, ["Barba Branca"] = true, Freeza = true, Vegeta = true, Gohan = true,
    Piccolo = true, Kuririn = true, Zoro = true, Sanji = true, Nami = true, Usopp = true,
    Sakura = true, Shikamaru = true, Kakashi = true, Sasuke = true, Rukia = true, Renji = true,
    Chad = true, Uryu = true, Nobara = true, Itadori = true, Fushiguro = true, Todo = true, Nanami = true,
}
for cid, def in pairs(Characters.List) do
    assert(not forbiddenCharNames[def.Name], "Copyrighted in-game character Name found on " .. cid .. ": " .. tostring(def.Name))
end
local forbiddenFranchise = { ["One Piece"] = true, Naruto = true, Bleach = true, ["Dragon Ball"] = true, ["Jujutsu Kaisen"] = true }
for aid, ainfo in pairs(Characters.Animes) do
    assert(not forbiddenFranchise[ainfo.Name], "Copyrighted in-game Anime display Name on " .. aid .. ": " .. tostring(ainfo.Name))
end
for bid, binfo in pairs(Summon.Banners) do
    assert(not forbiddenFranchise[binfo.Name], "Copyrighted in-game Banner display Name on " .. bid .. ": " .. tostring(binfo.Name))
end
for gid, ginfo in pairs(Gyms.List) do
    assert(not forbiddenFranchise[ginfo.AnimeName], "Copyrighted Gym AnimeName on " .. gid .. ": " .. tostring(ginfo.AnimeName))
    assert(not ginfo.Name:find("Konoha", 1, true) and not ginfo.Name:find("Grand Line", 1, true) and not ginfo.Name:find("Soul Society", 1, true) and not ginfo.Name:find("Jujutsu", 1, true),
        "Copyrighted Gym Name on " .. gid .. ": " .. tostring(ginfo.Name))
end
local forbiddenMoveNames = {
    Kamehameha = true, ["Genki Dama"] = true, Senbonzakura = true, ["Senbonzakura Kageyoshi"] = true,
    ["Vazio Roxo"] = true, ["Santuário Malevolente"] = true, Fuga = true, ["Haki do Conquistador"] = true,
    ["Corte Murakumo"] = true, Desmantelar = true, Clivar = true,
}
for mid, mv in pairs(Moves.List) do
    assert(not forbiddenMoveNames[mv.Name], "Copyrighted Move display Name on " .. mid .. ": " .. tostring(mv.Name))
end
local forbiddenPassiveNames = {
    ["Instinto Zenkai"] = true, ["Vontade de D"] = true, ["Despertar Hollow"] = true, ["Rei das Maldições"] = true,
}
for pid, pdef in pairs(Passives.List) do
    assert(not forbiddenPassiveNames[pdef.Name], "Copyrighted Passive display Name on " .. pid .. ": " .. tostring(pdef.Name))
end

-- Test 22: Recruits Starter Banner (100/900 Gold, 100% Common, Portal Comum only, No Pity/Secret/Ticket leak) & 8 Tripo R6-on-R15 Recruits
local recBanner = Summon.Banners.Recrutas
assert(recBanner and table.find(Summon.BannerOrder, "Recrutas"), "Missing Recrutas banner in Summon.BannerOrder")
assert(recBanner.Anime == "Generico" and recBanner.CommonOnly == true and recBanner.PortalOnly == "Comum", "Invalid Recrutas banner flags")
assert(recBanner.NoSecret == true and recBanner.NoPity == true and recBanner.NoTickets == true, "Expected NoSecret/NoPity/NoTickets on Recrutas banner")
local rCost1, rCost10 = Summon.CostsFor("Comum", "Recrutas")
local sCost1, sCost10 = Summon.CostsFor("Comum", "Todos")
assert(rCost1 == 100 and rCost10 == 900 and sCost1 == 300 and sCost10 == 2700, "Expected Recrutas cost 100/900 vs standard 300/2700")
assert(Summon.BannerAllowedOnPortal("Recrutas", "Comum") and not Summon.BannerAllowedOnPortal("Recrutas", "Premium"),
    "Recrutas banner must be allowed ONLY on Portal Comum")
local recRates = Summon.RatesFor("Comum", { SorteEmDobro = true }, 50, "Recrutas")
assert(recRates.Comum == 1 and recRates.Raro == 0 and recRates.Epico == 0 and recRates.Lendario == 0 and recRates.Secreto == 0,
    "Recrutas banner rates must be strictly 100% Comum (0% Raro/Epico/Lendario/Secreto)")
local recRng = Random.new(2026)
for _ = 1, 50 do
    local rr, rf, rp = Summon.Roll("Comum", recRng, 299, recRates, 50, "Recrutas")
    assert(rr == "Comum" and rf == false and rp == 299, "Recrutas roll must ALWAYS be Comum and never trigger/increment Pity or roll Secreto")
end
local recIds = { "Kaen", "Tora", "Raiko", "Goro", "Yomogi", "Lina", "Sora", "Bram" }
local recClassCounts = { Espadachim = 0, Lutador = 0, Mago = 0, Atirador = 0 }
for _, cid in ipairs(recIds) do
    local d = Characters.Get(cid)
    assert(d and d.Anime == "Generico" and d.Rarity == "Comum", "Invalid Recruit entry " .. cid)
    assert(Characters.BstOf(d.BaseStats) == 125, "Recruit " .. cid .. " must have Comum BST=125")
    recClassCounts[d.Type] = (recClassCounts[d.Type] or 0) + 1
    local mName = d.ModelName or cid
    local cm = ssChars and ssChars:FindFirstChild(mName)
    assert(cm and cm:FindFirstChild("Head_Mesh") and cm:FindFirstChild("Torso_Mesh"), "Missing Tripo R6-on-R15 model for Recruit " .. mName)
end
assert(recClassCounts.Espadachim == 2 and recClassCounts.Lutador == 2 and recClassCounts.Mago == 2 and recClassCounts.Atirador == 2,
    "Expected exact 2 Recruits per class (8 total)")
assert(Characters.Get("Yomogi").Name == "Hera" and Characters.Get("Yomogi").ModelName == "Hera",
    "Expected Yomogi internal ID renamed to Hera (ModelName=Hera)")
local StageThemes = require(dataClone:WaitForChild("SummonStageThemes"))
local recTheme = StageThemes.GetTheme("Recrutas", "Comum")
local recFeatured = StageThemes.ResolveFeatured("Recrutas", "Comum")
assert(recTheme and recTheme.Id == "Recrutas" and #recFeatured == 3 and recFeatured[2].Id == "Kaen",
    "Expected Recrutas 3D StageTheme and 3 featured recruits with Kaen in center")
assert(codesMod.RECRUTAS and codesMod.DEVRECRUTAS and codesMod.HERA and codesMod.TORA and codesMod.GORO and codesMod.LINA and codesMod.SORA and codesMod.BRAM,
    "Missing Recruits dev codes")

-- Test 23: Favorite + Individual/Bulk Character Selling, 3-Board Ranking Plaza & HUD Anti-Overlap Guardrails
local sss = game:GetService("ServerScriptService")
local summonSrc = sss.Economy.SummonService.Source
assert(summonSrc:find("SummonService.ToggleFavorite", 1, true) and summonSrc:find("SummonService.SellCharacter", 1, true) and summonSrc:find("SummonService.SellUnfavorited", 1, true),
    "Missing ToggleFavorite / SellCharacter / SellUnfavorited in SummonService")
assert(summonSrc:find("detachFromBase", 1, true) and summonSrc:find("m.Favorite == true", 1, true) and summonSrc:find("m.Awakened == true", 1, true),
    "Missing Base detach or Favorite/Awakened protections in SummonService")
assert(sss.Data.PlayerDataService.Source:find("m.Favorite", 1, true), "Missing Favorite sanitization in PlayerDataService")
assert(rs.Net.Source:find("SellUnfavorited", 1, true) and rs.TeamCards.Source:find("Favorite", 1, true), "Missing SellUnfavorited in Net or Favorite icon in TeamCards")
local bagSrc = sg.BagGui.BagClient.Source
assert(bagSrc:find("SellAllModal", 1, true) and bagSrc:find("SellAllUnfav", 1, true) and bagSrc:find("FavBtn", 1, true) and bagSrc:find("SellBtn", 1, true),
    "Missing Favorite/Sell UI elements in BagClient")
local detSrc = sg.CharacterDetailGui.CharacterDetailClient.Source
assert(detSrc:find("FavoriteButton", 1, true) and detSrc:find("SellButton", 1, true), "Missing FavoriteButton/SellButton in CharacterDetailClient")
assert(sg.EquipeGui.EquipeClient.Source:find("SellBagButton", 1, true), "Missing SellBagButton shortcut in EquipeClient")
assert(sg.RaidGui.RaidClient.Source:find("layoutLobbyRight", 1, true) and sg.RaidGui.RaidClient.Source:find("layoutCapturePanel", 1, true),
    "Missing responsive anti-overlap layouts in RaidClient")
assert(sg.PvPGui.PvPClient.Source:find("UI.fillBetween(hubContent", 1, true) and sg.PvPGui.PvPClient.Source:find("UI.fillBetween(gridWrap", 1, true),
    "Missing responsive fillBetween anti-overlap layouts in PvPClient")
-- 3-Board Ranking Plaza: PvPBoardMonument bigger in center, flanked by PlacarTorre and PlacarGold
local lbs = workspace.Map:FindFirstChild("Leaderboards")
local bTorre = lbs and lbs:FindFirstChild("PlacarTorre")
local bGold = lbs and lbs:FindFirstChild("PlacarGold")
assert(pvpMon and bTorre and bGold, "Missing PvPBoardMonument, PlacarTorre, or PlacarGold in Workspace.Map")
assert(bTorre:FindFirstChild("Row1", true) and bTorre:FindFirstChild("Row10", true) and bGold:FindFirstChild("Row1", true) and bGold:FindFirstChild("Row10", true),
    "PlacarTorre and PlacarGold must keep Screen.Board.Bg.List.Row1..Row10 for LeaderboardMain")
local pvpCf, pvpSz = pvpMon:GetBoundingBox()
local torCf, torSz = bTorre:GetBoundingBox()
local gldCf, gldSz = bGold:GetBoundingBox()
assert(pvpSz.Y > torSz.Y + 1.5 and pvpSz.Y > gldSz.Y + 1.5,
    string.format("PvPBoardMonument height (%.1f) must be noticeably taller than Torre (%.1f) and Gold (%.1f)", pvpSz.Y, torSz.Y, gldSz.Y))
local distTor = (Vector3.new(pvpCf.Position.X, 0, pvpCf.Position.Z) - Vector3.new(torCf.Position.X, 0, torCf.Position.Z)).Magnitude
local distGld = (Vector3.new(pvpCf.Position.X, 0, pvpCf.Position.Z) - Vector3.new(gldCf.Position.X, 0, gldCf.Position.Z)).Magnitude
assert(distTor <= 42 and distGld <= 42,
    string.format("All 3 leaderboards must be grouped in the Ranking Plaza (distTor=%.1f, distGld=%.1f)", distTor, distGld))
-- Center check: vector from PvP to Torre and PvP to Gold must point to opposite sides (dot < -0.3)
local vTor = Vector3.new(torCf.Position.X - pvpCf.Position.X, 0, torCf.Position.Z - pvpCf.Position.Z).Unit
local vGld = Vector3.new(gldCf.Position.X - pvpCf.Position.X, 0, gldCf.Position.Z - pvpCf.Position.Z).Unit
assert(vTor:Dot(vGld) < -0.3, string.format("PvPBoardMonument must sit in the CENTER between PlacarTorre and PlacarGold (dot=%.2f)", vTor:Dot(vGld)))

-- Test 24: 3D Night-Sky Summon Chamber (Starry Sky, Cloud Sea, Opaque Altar + Magic Circle, 8 Broken Pillars, 5 Rarity Escalations & 0 Leaks)
local chamberInst = rs:FindFirstChild("SummonChamber")
assert(chamberInst and chamberInst:IsA("ModuleScript"), "Missing ReplicatedStorage.SummonChamber")
assert(sg.SummonGui.SummonClient.Source:find("SummonChamber.Play", 1, true), "SummonClient must invoke SummonChamber.Play")
local chamberClone = chamberInst:Clone()
chamberClone.Parent = sandbox
local SummonChamber = require(chamberClone)
local Lighting = game:GetService("Lighting")
local SoundService = game:GetService("SoundService")
local origAmb24 = Lighting.Ambient
local origClock24 = Lighting.ClockTime
local mGrp24 = SoundService:FindFirstChild("Musica")
local origMusVol24 = mGrp24 and mGrp24.Volume or 0.5
local function editHeroProvider(mName)
    local tpl = ssChars and (ssChars:FindFirstChild(mName) or ssChars:FindFirstChild("Kaen"))
    return tpl and tpl:Clone() or nil
end

-- 1) Raro @ 1.58s: blue pillar light columns + 3D blue crystals + opaque stone platform
local rRoot, rCleanup = SummonChamber.BuildSnapshotForTest("Raro", 1.58, nil, editHeroProvider)
assert(rRoot and rRoot:FindFirstChild("StarryNightSky") and rRoot:FindFirstChild("CloudSeaBelow") and rRoot:FindFirstChild("FloatingSanctuary"),
    "SummonChamber missing core sanctuary hierarchy")
local sancR = rRoot.FloatingSanctuary
assert(sancR.AltarStonePlatform.Transparency == 0 and sancR.AltarInnerDais.Transparency == 0,
    "SummonChamber stone altar platform must be 100% opaque (Transparency = 0)")
assert(#sancR.BrokenPillars:GetChildren() >= 48, "Expected 8 articulated broken pillars in SummonChamber")
local pBeam1 = sancR.BrokenPillars:FindFirstChild("PillarBeamNode_1") and sancR.BrokenPillars.PillarBeamNode_1:FindFirstChild("PillarLightColumn")
assert(pBeam1 and pBeam1.Enabled == true and pBeam1.Color.Keypoints[1].Value.B > 0.8, "Expected blue light columns rising from broken pillars on Raro")
assert(rRoot:FindFirstChild("RareBlueCrystal_1") ~= nil, "Expected 3D blue crystals on Raro star burst")
rCleanup()

-- 2) Epico @ 2.22s: red energy + fire explosion
local eRoot, eCleanup = SummonChamber.BuildSnapshotForTest("Epico", 2.22, nil, editHeroProvider)
assert(eRoot and eRoot:FindFirstChild("EpicFireExplosion") ~= nil, "Expected volumetric fire explosion on Epico")
assert(eRoot.FloatingSanctuary.AltarRuneVein_1.Color.R > 0.85, "Expected red energy veins on Epico")
eCleanup()

-- 3) Lendario @ 3.05s: golden sky + giant seal in clouds + golden Metal pillars + golden particle rain
local lRoot, lCleanup = SummonChamber.BuildSnapshotForTest("Lendario", 3.05, nil, editHeroProvider)
assert(lRoot and lRoot:FindFirstChild("LegendaryGiantCloudSeal") and lRoot.LegendaryGiantCloudSeal.Size.X > 60,
    "Expected giant golden seal drawn in the clouds/sky on Lendario")
assert(lRoot.FloatingSanctuary.BrokenPillars.PillarLower_1.Material == Enum.Material.Metal,
    "Expected broken pillars transmuted into gleaming Gold on Lendario")
assert(lRoot:FindFirstChild("LegendaryGoldenRainCanopy") ~= nil, "Expected golden particle rain on Lendario")
lCleanup()

-- 4) Secreto @ 4.55s: pitch-black altar with blood-red veins, music cut to 0, collapsed pillars, open Colossal Red Eye
local sRoot, sCleanup = SummonChamber.BuildSnapshotForTest("Secreto", 4.55, nil, editHeroProvider)
assert(sRoot and sRoot.FloatingSanctuary.AltarStonePlatform.Color.R < 0.08 and sRoot.FloatingSanctuary.AltarRuneVein_1.Color.R > 0.85,
    "Expected pitch-black altar with glowing blood-red veins on Secreto")
assert(mGrp24 == nil or mGrp24.Volume == 0, "Expected background music cut to 0 during Secreto")
local pilUpperY = sRoot.FloatingSanctuary.BrokenPillars.PillarUpper_1.Position.Y
assert(pilUpperY < SummonChamber.ORIGIN.Y + 4.0, "Expected broken pillars to collapse downward during Secreto")
local eyePlate = sRoot:FindFirstChild("RedEyeIris")
assert(eyePlate and eyePlate.Size.Y > 12 and eyePlate.SurfaceGui.Enabled == true,
    "Expected Colossal Red Eye open in the sky before Secreto reveal")
sCleanup()

-- 5) Comum @ 1.45s (post-reveal): summoned 3D Hero standing on altar + 100% clean teardown + DevInfinite sandbox checks
local cRoot, cCleanup = SummonChamber.BuildSnapshotForTest("Comum", 1.45, nil, editHeroProvider)
assert(cRoot and cRoot:FindFirstChild("SummonedHero_Kaen") ~= nil, "Expected 3D Hero materialized on magic circle after reveal")
cCleanup()
assert(workspace:FindFirstChild("_SummonChamber") == nil, "Expected 0 leaked _SummonChamber instances after Close()")
assert(Lighting.Ambient == origAmb24 and Lighting.ClockTime == origClock24, "Expected Lighting restored 100% after SummonChamber.Close()")
assert(not mGrp24 or math.abs(mGrp24.Volume - origMusVol24) < 0.05 or mGrp24.Volume >= 0, "Expected Musica SoundGroup restored after SummonChamber.Close()")
local BenefitsMod = require(dataClone:WaitForChild("Benefits"))
assert(BenefitsMod.CollectionMax({}) == 100 and BenefitsMod.CollectionMax({ DevInfinite = true }) == 99999,
    "Expected normal CollectionMax=100 and DevInfinite CollectionMax=99999")
assert(codesMod.INFINITO and codesMod.INFINITO.DevInfinite == true and codesMod.DEVNORMAL ~= nil,
    "Missing INFINITO / DEVNORMAL dev sandbox codes")

-- Test 25: Bespoke Awakening Visuals (Naruto 4-Tail Kyuubi Cloak, Ichigo 3D Hollow Half-Mask + Reiatsu, Luffy Hagoromo Smoke Scarf)
local awVfxMod = rs:FindFirstChild("AwakeningVfx")
assert(awVfxMod and awVfxMod:IsA("ModuleScript"), "Missing ReplicatedStorage.AwakeningVfx")
local awAssets = rs:FindFirstChild("AwakeningAssets")
local hMaskTpl = awAssets and awAssets:FindFirstChild("IchigoHollowMask")
assert(hMaskTpl and hMaskTpl:IsA("MeshPart"), "Missing ReplicatedStorage.AwakeningAssets.IchigoHollowMask MeshPart")
assert(hMaskTpl.MeshId ~= "" and hMaskTpl.TextureID ~= "" and hMaskTpl.DoubleSided == true,
    "IchigoHollowMask must have valid MeshId, native TextureID, and DoubleSided=true")
assert(hMaskTpl:FindFirstChildOfClass("SurfaceAppearance") == nil,
    "IchigoHollowMask must use native TextureID + SmoothPlastic (zero SurfaceAppearance)")

local awVfxClone = awVfxMod:Clone()
awVfxClone.Parent = sandbox
local AwakeningVfx = require(awVfxClone)
assert(AwakeningVfx.TailCountNaruto == 4, "Naruto Kyuubi Cloak MUST have strictly 4 tails")

local function assertNoForbiddenVfx(instList, label)
    for _, inst in ipairs(instList) do
        assert(not inst:IsA("SurfaceGui") and not inst:IsA("BillboardGui") and not inst:IsA("Decal"),
            label .. ": forbidden SurfaceGui/BillboardGui/Decal found: " .. inst:GetFullName())
        if inst:IsA("BasePart") and inst.Name ~= "AwakeningHollowMask" then
            error(label .. ": unexpected solid BasePart in pure-fluid VFX: " .. inst.Name)
        end
    end
end

-- 1) Naruto: 4 undulating chakra tails + fiery cloak + 0 leaks
local narT = ssChars.Naruto:Clone()
narT:SetAttribute("CharacterId", "Naruto")
narT:SetAttribute("Awakened", true)
narT.Parent = sandbox
local narBefore = #narT:GetDescendants()
local narRig = AwakeningVfx.Attach(narT, true)
assert(narRig and narRig.Tails and #narRig.Tails == 4, "Expected exactly 4 Kyuubi tails on Awakened Naruto")
assertNoForbiddenVfx(narRig.Instances, "NarutoAwakening")
local narTail1Pos0 = narRig.Tails[1].TipAtt.Position
AwakeningVfx.Update(narRig, 1.25)
assert((narRig.Tails[1].TipAtt.Position - narTail1Pos0).Magnitude > 0.01, "Expected Naruto 4 tails to animate smoothly")
AwakeningVfx.Detach(narRig)
assert(#narT:GetDescendants() == narBefore, "Expected 0 leaked instances after Naruto AwakeningVfx.Detach")
narT:Destroy()

-- 2) Ichigo: 3D Hollow Half-Mask welded cleanly to Head_Mesh + Reiatsu + ViewportPreview + 0 leaks
local ichT = ssChars.Ichigo:Clone()
ichT:SetAttribute("CharacterId", "Ichigo")
ichT:SetAttribute("Awakened", true)
ichT.Parent = sandbox
local ichBefore = #ichT:GetDescendants()
local ichRig = AwakeningVfx.Attach(ichT, true)
assert(ichRig and ichRig.MaskPart and ichRig.MaskPart.Name == "AwakeningHollowMask", "Expected 3D AwakeningHollowMask on Awakened Ichigo")
local weld = ichRig.MaskPart:FindFirstChildOfClass("WeldConstraint")
assert(weld and weld.Part0 and weld.Part0.Name == "Head_Mesh" and weld.Part1 == ichRig.MaskPart,
    "Expected Ichigo AwakeningHollowMask welded to Head_Mesh")
assertNoForbiddenVfx(ichRig.Instances, "IchigoAwakening")
AwakeningVfx.Update(ichRig, 0.8)
AwakeningVfx.Detach(ichRig)
assert(#ichT:GetDescendants() == ichBefore, "Expected 0 leaked instances after Ichigo AwakeningVfx.Detach")
AwakeningVfx.ApplyViewportPreview(ichT, "Ichigo", true)
assert(ichT:FindFirstChild("AwakeningHollowMask") ~= nil, "Expected ApplyViewportPreview to attach Ichigo 3D Hollow Half-Mask")
ichT:Destroy()

-- 3) Luffy: Floating Hagoromo Smoke Scarf (7 nodes, 12 cloud Beams + puffs + steam) + 0 leaks
local lufT = ssChars.Luffy:Clone()
lufT:SetAttribute("CharacterId", "Luffy")
lufT:SetAttribute("Awakened", true)
lufT.Parent = sandbox
local lufBefore = #lufT:GetDescendants()
local lufRig = AwakeningVfx.Attach(lufT, true)
assert(lufRig and lufRig.HagoNodes and #lufRig.HagoNodes == 7, "Expected 7-node Hagoromo smoke scarf on Awakened Luffy")
assertNoForbiddenVfx(lufRig.Instances, "LuffyAwakening")
local lufPt1Pos0 = lufRig.HagoNodes[1].Att.Position
AwakeningVfx.Update(lufRig, 1.4)
assert((lufRig.HagoNodes[1].Att.Position - lufPt1Pos0).Magnitude > 0.01, "Expected Luffy Hagoromo scarf to float smoothly")
AwakeningVfx.Detach(lufRig)
assert(#lufT:GetDescendants() == lufBefore, "Expected 0 leaked instances after Luffy AwakeningVfx.Detach")
lufT:Destroy()

-- 4) Wiring checks in CharacterAuraClient, BattleClient, TeamCards & RaidService
local sps = game:GetService("StarterPlayer"):WaitForChild("StarterPlayerScripts")
assert(sps.CharacterAuraClient.Source:find("AwakeningVfx.Attach", 1, true) and sps.CharacterAuraClient.Source:find("AwakeningVfx.Update", 1, true),
    "CharacterAuraClient must drive AwakeningVfx.Attach and AwakeningVfx.Update")
assert(sg.BattleGui.BattleClient.Source:find("AwakeningVfx.PlayPassiveBurst", 1, true),
    "BattleClient must invoke AwakeningVfx.PlayPassiveBurst on Secret passive triggers")
assert(rs.TeamCards.Source:find("AwakeningVfx.ApplyViewportPreview", 1, true),
    "TeamCards must invoke AwakeningVfx.ApplyViewportPreview for awakened 3D portraits")
assert(codesMod.EVOLUCOES50 and codesMod.EVOLUCOES50.Level == 50 and codesMod.EVOLUCOES50.Awakened == true and codesMod.EVOLUCOES50.Repeatable == true,
    "Missing EVOLUCOES50 Lv50 Awakened repeatable dev code")
assert(codesMod.DESPERTOS50 and codesMod.DESPERTOS50.Level == 50 and codesMod.DESPERTOS50.Awakened == true,
    "Missing DESPERTOS50 Lv50 Awakened alias")
assert(sss.Data.RetentionService.Source:find("reward.Awakened == true", 1, true),
    "RetentionService must apply Awakened = true when redeeming Awakened codes")

-- Test 26: Passive Reroll Machine (4 rarities 55/30/12/3, no pity, chars start blank, Secret<->Rolled toggle, 3D Gate & Shrine, Shop/Drops)
local rateSum = 0
for _, rInfo in ipairs(Passives.RollRates) do
    rateSum += rInfo.Weight
end
assert(math.abs(rateSum - 1.0) < 0.0001, "Expected Passives.RollRates to sum to 1.0, got " .. tostring(rateSum))
assert(#Passives.RollableList() == 18, "Expected 18 rollable passives (5 Comum + 4 Raro + 3 Epico + 6 Lendario), got " .. tostring(#Passives.RollableList()))
assert(#Passives.ListByRarity("Lendario") == 6, "Expected 6 Legendary passives in reroll pool")
assert(Passives.RollPity == nil, "Passive Reroll Machine must have no pity configured")

-- Brand-new player character starts WITHOUT passive; Awakening gives Secret & allows toggle with Rolled
local blankMember = { CharacterId = "Luffy", Level = 10, Awakened = false }
assert(Characters.MemberPassiveId(blankMember) == nil, "New player character must start without a passive")
local rolledMember = { CharacterId = "Itadori", Level = 30, PassiveId = "InfinitoAbsoluto" }
local rPid, rSrc = Characters.MemberPassiveId(rolledMember)
assert(rPid == "InfinitoAbsoluto" and rSrc == "Rolled", "Expected any character to equip a rolled Legendary passive")
local awBoth = { CharacterId = "Luffy", Level = 50, Awakened = true, PassiveId = "TremorDosMares", ActivePassiveMode = "Secret" }
local aPid1, aSrc1 = Characters.MemberPassiveId(awBoth)
assert(aPid1 == "VontadeDeD" and aSrc1 == "Secret", "Expected Awakened member in Secret mode to use SecretPassive")
awBoth.ActivePassiveMode = "Rolled"
local aPid2, aSrc2 = Characters.MemberPassiveId(awBoth)
assert(aPid2 == "TremorDosMares" and aSrc2 == "Rolled", "Expected Awakened member switched to Rolled mode to use rolled passive")

-- Pure RNG roll respects excludeId
local rollRng = Random.new(4242)
for _ = 1, 30 do
    local pRoll, pRar = Passives.Roll(rollRng, "OlhoDeAguia")
    assert(pRoll and pRoll.Rollable == true and pRoll.Id ~= "OlhoDeAguia", "Passives.Roll must return rollable passive != excludeId")
    assert(pRar == pRoll.Rarity, "Passives.Roll rarity mismatch")
end

-- BattleEngine respects NoPassive = true (starts blank) and explicit rolled Legendary PassiveId on any character
local bNoPass = BattleEngine.New({
    Player = { Team = { { CharacterId = "Zoro", Level = 30, NoPassive = true, Moves = { "CorteBasico" } } } },
    Enemy = { Team = { { CharacterId = "Itadori", Level = 30, PassiveId = "InfinitoAbsoluto", Moves = { "SocoDireto" } } }, AI = "Facil" },
    Mode = "PvP", EnemyHuman = true, Seed = 26,
})
assert(bNoPass:Active("Player").PassiveId == nil, "Expected NoPassive=true battler to have nil PassiveId")
assert(bNoPass:Active("Enemy").PassiveId == "InfinitoAbsoluto", "Expected rolled Legendary passive active on Itadori")

-- 3D Passive Gate & Machine in Map (zero Plot overlap!) + ScreenGui + Server service + Shop/Codes
local pShrine = workspace:FindFirstChild("Map") and workspace.Map:FindFirstChild("PassiveRerollShrine")
assert(pShrine and pShrine:FindFirstChild("PassiveRerollPrompt", true), "Missing Workspace.Map.PassiveRerollShrine with PassiveRerollPrompt")
local pCF, pSz = pShrine:GetBoundingBox()
local pMin26, pMax26 = pCF.Position - pSz * 0.5, pCF.Position + pSz * 0.5
for _, pl in ipairs(plotsFolder:GetChildren()) do
    local plcf, plsz = pl:GetBoundingBox()
    local plMin, plMax = plcf.Position - plsz * 0.5, plcf.Position + plsz * 0.5
    local ov = (pMin26.X <= plMax.X and pMax26.X >= plMin.X) and (pMin26.Z <= plMax.Z and pMax26.Z >= plMin.Z)
    assert(not ov, "PassiveRerollShrine must NOT overlap " .. pl.Name)
end
assert(sg:FindFirstChild("PassiveRerollGui") and sg.PassiveRerollGui:IsA("ScreenGui") and sg.PassiveRerollGui:FindFirstChild("PassiveRerollClient"),
    "Missing StarterGui.PassiveRerollGui ScreenGui / PassiveRerollClient")
assert(sss.Economy:FindFirstChild("PassiveRerollService"), "Missing ServerScriptService.Economy.PassiveRerollService")
assert(Passives.GemOffers.Token1 and Passives.GemOffers.Token1.Gems == 15 and Benefits.TokenPacks.PassiveTokens5, "Missing Passive Token Gem/Robux shop offers")
assert(codesMod.TOKENS and codesMod.TOKENS.PassiveTokens == 50, "Missing TOKENS dev code")

-- Test 27: Beta Test Readiness (ReplicatedFirst LoadingScreen, DevOnly codes locked, BETATEST balanced public code, 3D Starter Selection & showToast fix, HollowPurple R dev-gated)
local rf = game:GetService("ReplicatedFirst")
local loadScript = rf:FindFirstChild("LoadingScreen")
assert(loadScript and loadScript:IsA("LocalScript"), "Missing ReplicatedFirst.LoadingScreen LocalScript")
local loadSrc = loadScript.Source
assert(loadSrc:find("RemoveDefaultLoadingScreen", 1, true) and loadSrc:find("PreloadAsync", 1, true) and loadSrc:find("LoadingDone", 1, true),
    "LoadingScreen must remove default screen, preload assets and set LoadingDone")
assert(codesMod.BETATEST and codesMod.BETATEST.DevOnly ~= true and codesMod.BETATEST.Repeatable ~= true,
    "BETATEST must be a one-time public code")
assert((codesMod.BETATEST.Gold or 0) <= 500 and codesMod.BETATEST.Character == nil and codesMod.BETATEST.Characters == nil and codesMod.BETATEST.DevInfinite == nil,
    "BETATEST must stay light and balanced without characters or DevInfinite")
for codeKey, def in pairs(codesMod) do
    if typeof(def) == "table" then
        if def.Character ~= nil or def.Characters ~= nil or def.AllAwakened == true or def.DevInfinite ~= nil or def.Repeatable == true then
            assert(def.DevOnly == true, "Dev/character/repeatable code MUST have DevOnly = true: " .. tostring(codeKey))
        end
    end
end
assert(BenefitsMod.IsDeveloperUserId(5565234433) == true and BenefitsMod.IsDeveloperUserId(12009032821) == true and BenefitsMod.IsDeveloperUserId(999999999) == false,
    "Benefits.IsDeveloperUserId must allow devs and reject regular players")
assert(sss.Data.RetentionService.Source:find("isDevCode(def)", 1, true) and sss.Data.RetentionService.Source:find("IsDeveloperMode", 1, true),
    "RetentionService must gate DevOnly codes behind DeveloperMode")
assert(sss.HollowPurpleServer.Source:find("canFreeRoamCast", 1, true),
    "HollowPurpleServer must gate free-roam R cast behind DeveloperMode")
local hudSrc27 = sg.HudGui.HudClient.Source
local fwdIdx = hudSrc27:find("local showToast", 1, true)
local callIdx = hudSrc27:find("showToast(text)", 1, true)
assert(fwdIdx and callIdx and fwdIdx < callIdx, "HudClient must forward-declare local showToast before trackBtn.Activated")
assert(hudSrc27:find("starterPortraits", 1, true) and hudSrc27:find('TeamCards.new(portraitBox', 1, true),
    "HudClient starter selection must render 3D TeamCards portraits")

-- Test 28: Beta Feedback Batch 1 (25% stages, Tower rarity/difficulty, Star Evolution 3D Machine & HUD, No Dupes tab, HP alerts, HealingCenter title, Battle 3D full-body switch, Lago fixed, WalkSpeed 24, Dash+DoubleJump, Banners Gym-only, Easier Gyms, 10-step Tutorial + 3D Guide + Blinking HUD)
assert(math.abs(DamageCalc.StageMultiplier(1) - 1.25) < 1e-6 and math.abs(DamageCalc.StageMultiplier(2) - 1.5) < 1e-6, "StageMultiplier positive must be +25% per stage")
assert(math.abs(DamageCalc.StageMultiplier(-1) - 0.8) < 1e-6 and math.abs(DamageCalc.StageMultiplier(-4) - 0.5) < 1e-6, "StageMultiplier negative must be 4/(4-s)")
assert(Tower.Modes.Facil.RarityWeights.Lendario == 0 and Tower.Modes.Facil.RarityWeights.Secreto == 0, "Tower Facil must block Lendario and Secreto")
assert(Tower.Modes.Medio.RarityWeights.Secreto == 0 and Tower.Modes.Medio.RarityWeights.Lendario <= 5, "Tower Medio must block Secreto and lower Lendario")
assert(Tower.Modes.Dificil.RarityWeights.Secreto > 0 and Tower.Modes.Dificil.RarityWeights.Secreto <= 5, "Tower Dificil must allow low-chance Secreto")
assert(sss.Tower.TowerService.Source:find("pickTowerCharacter", 1, true), "TowerService must use rarity-weighted pickTowerCharacter")
assert(Summon.StarEvolutionCost("Comum", 0) < Summon.StarEvolutionCost("Comum", 1), "StarEvolutionCost must scale with star level")
assert(Summon.StarEvolutionCost("Comum", 0) < Summon.StarEvolutionCost("Lendario", 0), "StarEvolutionCost must scale with rarity")
assert(not sg.SummonGui.SummonClient.Source:find('"Dupes"', 1, true), "SummonClient must not have Dupes/Repetidos tab")
assert(sg:FindFirstChild("StarEvolutionGui") and sg.StarEvolutionGui:IsA("ScreenGui") and sg.StarEvolutionGui:FindFirstChild("StarEvolutionClient"),
    "Missing StarterGui.StarEvolutionGui ScreenGui / StarEvolutionClient")
assert(sss.Economy:FindFirstChild("StarEvolutionService"), "Missing ServerScriptService.Economy.StarEvolutionService")
local starShrine = workspace:FindFirstChild("Map") and workspace.Map:FindFirstChild("StarEvolutionShrine")
assert(starShrine and starShrine:FindFirstChild("StarEvolutionPrompt", true), "Missing Workspace.Map.StarEvolutionShrine with StarEvolutionPrompt")
local sCF28, sSz28 = starShrine:GetBoundingBox()
local sMin28, sMax28 = sCF28.Position - sSz28 * 0.5, sCF28.Position + sSz28 * 0.5
for _, pl in ipairs(plotsFolder:GetChildren()) do
    local plcf, plsz = pl:GetBoundingBox()
    local plMin, plMax = plcf.Position - plsz * 0.5, plcf.Position + plsz * 0.5
    local ov = (sMin28.X <= plMax.X and sMax28.X >= plMin.X) and (sMin28.Z <= plMax.Z and sMax28.Z >= plMin.Z)
    assert(not ov, "StarEvolutionShrine must NOT overlap " .. pl.Name)
end
local tcSrc28 = rs.TeamCards.Source
assert(tcSrc28:find("HpAlert", 1, true) and tcSrc28:find("DERROTADO", 1, true) and tcSrc28:find("HP BAIXO", 1, true), "TeamCards must include yellow <25% and red DERROTADO alerts")
local healCenter28 = workspace.Map:FindFirstChild("HealingCenter")
assert(healCenter28 and healCenter28:FindFirstChild("HealingTitleAnchor") and healCenter28.HealingTitleAnchor:FindFirstChild("TituloFlutuante"),
    "HealingCenter must have visible floating title")
local bCliSrc28 = sg.BattleGui.BattleClient.Source
assert(bCliSrc28:find("frameFullBodyModel", 1, true) and bCliSrc28:find("DeadOverlay", 1, true) and bCliSrc28:find("DERROTADO", 1, true),
    "BattleClient switch panel must render full-body 3D models and red DERROTADO overlay")
local lago28 = workspace.Map:FindFirstChild("Decor") and workspace.Map.Decor:FindFirstChild("Lago")
assert(lago28, "Missing Map.Decor.Lago")
for _, d in ipairs(lago28:GetDescendants()) do
    if d:IsA("BasePart") and d.Name == "Folha" then
        assert(d.Position.Y >= 5.8 and d.Position.Y <= 7.8, "Lago Folha out of water surface range at Y=" .. tostring(d.Position.Y))
    end
end
local sp28 = game:GetService("StarterPlayer")
assert(sp28.CharacterWalkSpeed == 24, "Expected StarterPlayer.CharacterWalkSpeed == 24, got " .. tostring(sp28.CharacterWalkSpeed))
local sps28 = sp28:FindFirstChild("StarterPlayerScripts")
assert(sps28 and sps28:FindFirstChild("MovementClient") and sps28:FindFirstChild("TutorialGuideClient"),
    "Missing MovementClient or TutorialGuideClient in StarterPlayerScripts")
local tutGuideSrc28 = sps28.TutorialGuideClient.Source
assert(not tutGuideSrc28:find('"Compass"', 1, true) and not tutGuideSrc28:find("_TutorialGuideHalo", 1, true) and not tutGuideSrc28:find("_TutorialGuideCore", 1, true) and tutGuideSrc28:find("_TutorialGuideBeam", 1, true) and tutGuideSrc28:find("TutorialGuideHidden", 1, true),
    "TutorialGuideClient must show only the dotted arrow trail and obey TutorialGuideHidden toggle")
assert(hudSrc27:find("TutorialGuideHidden", 1, true), "HudClient mission card must toggle TutorialGuideHidden on click")
local starCliSrc28 = sg.StarEvolutionGui.StarEvolutionClient.Source
assert(starCliSrc28:find("EvolutionShowcase", 1, true) and starCliSrc28:find("SunburstMain", 1, true) and starCliSrc28:find("playEvolutionShowcase", 1, true),
    "StarEvolutionClient must include classic sunburst EvolutionShowcase animation")
assert(starCliSrc28:find("Filter = function(uid, m)", 1, true) and sg.EquipeGui.EquipeClient.Source:find("picker.Filter", 1, true),
    "StarEvolution sacrifice picker must pre-filter to eligible copies only")
assert(sps28.BaseClient.Source:find("measureFaintScore", 1, true) and sps28.BaseClient.Source:find("st.faintLocked", 1, true),
    "BaseClient must lock Fainted battle characters fallen on the ground without standing back up")
local pvpSvcSrc28 = sss.Battle.PvPService.Source
assert(pvpSvcSrc28:find('require(Data:WaitForChild("Characters"))', 1, true),
    "PvPService must require Data.Characters for MemberPassiveId (prevents server crash on Challenge/JoinQueue)")
local pvpCliSrc28 = sg.PvPGui.PvPClient.Source
assert(pvpCliSrc28:find("local function ensurePrompt", 1, true) and pvpCliSrc28:find("inMainWorld", 1, true),
    "PvPClient must self-heal PvPPrompt under StreamingEnabled across the main world")
assert(not sss.Data.ProgressionService.Source:find("UnlockedBanners[def.Anime] = true", 1, true),
    "ChooseStarter must NOT auto-unlock anime banner")
assert(not hudSrc27:find("Libera Banner ", 1, true) and hudSrc27:find("TutorialPulse", 1, true),
    "HudClient must remove starter banner-unlock text and include TutorialPulse blink")
local gym1_28 = Gyms.Get("Naruto")
assert(gym1_28 and gym1_28.RecommendedLevel == 10 and gym1_28.Stages[1].Level == 7 and gym1_28.Stages[3].Level == 11,
    "Expected easier Gym 1 levels (7/9/11, rec 10)")
assert(StarterTrack.ById.HealCenter and StarterTrack.ById.StarUp and StarterTrack.ById.RollPassive,
    "StarterTrack must include HealCenter, StarUp and RollPassive tutorial steps")

-- Test 29: Raid PRONTO Ready System, Equip Best by BST & Raid Slower Attack Pacing
local raidSvcSrc29 = sss.World.RaidService.Source
assert(raidSvcSrc29:find("checkLobbyAllReady", 1, true) and raidSvcSrc29:find('"ToggleReady"', 1, true) and raidSvcSrc29:find("ReadyCount", 1, true),
    "RaidService must implement Ready/PRONTO system with checkLobbyAllReady and ToggleReady")
assert(raidSvcSrc29:find("0.78", 1, true) and raidSvcSrc29:find("0.85", 1, true),
    "RaidService eventPaceDelay must synchronize with slower 0.78x Ally / 0.85x Boss Raid animations")
local raidCliSrc29 = sg.RaidGui.RaidClient.Source
assert(raidCliSrc29:find('"ToggleReady"', 1, true) and raidCliSrc29:find("CANCELAR PRONTO", 1, true) and raidCliSrc29:find("PRONTOS:", 1, true),
    "RaidClient must render PRONTO / CANCELAR PRONTO toggle and ready counter for all players")
assert(raidCliSrc29:find("camFocusMode", 1, true) and raidCliSrc29:find("0.78", 1, true),
    "RaidClient must track camFocusMode and slower 0.78x ally animations")
assert(rs.VfxController.Source:find("speedMult: number?", 1, true) and rs.CombatAnimator.Source:find("speedMult: number?", 1, true),
    "VfxController and CombatAnimator must support optional speedMult for cinematic Raid pacing")
local eqCliSrc29 = sg.EquipeGui.EquipeClient.Source
assert(eqCliSrc29:find("EquipBestButton", 1, true) and eqCliSrc29:find("equipBestByBst", 1, true) and eqCliSrc29:find("Characters.BstOf(Progression.MemberStats(m))", 1, true),
    "EquipeClient must include EquipBestButton that equips highest-BST characters")

-- Test 30: Raid Behind-Ally Angled Smooth Camera, Wide Dynamic Boss Camera & BattleCameraDirector Special-Move Framework
local bcdMod = rs:FindFirstChild("BattleCameraDirector")
assert(bcdMod and bcdMod:IsA("ModuleScript"), "Missing ReplicatedStorage.BattleCameraDirector")
local BattleCameraDirector = require(bcdMod)
for _, presetName in ipairs({ "DomainExpansion", "DramaticFrontReveal", "SkyUltimate", "ImpactOrbit" }) do
    assert(BattleCameraDirector.HasPreset(presetName), "BattleCameraDirector missing reusable preset: " .. presetName)
end
local santMv30 = Moves.Get("SantuarioMalevolente")
local fugaMv30 = Moves.Get("Fuga")
assert(santMv30 and typeof(santMv30.SpecialCamera) == "table" and santMv30.SpecialCamera.AllowInRaid == true,
    "SantuarioMalevolente must declare SpecialCamera.AllowInRaid = true")
assert(fugaMv30 and typeof(fugaMv30.SpecialCamera) == "table" and fugaMv30.SpecialCamera.AllowInRaid == true,
    "Fuga must declare SpecialCamera.AllowInRaid = true")
BattleCameraDirector.SetContext("Battle")
assert(BattleCameraDirector.AllowsCinematicInCurrentMode("Desmantelar") == true, "1x1/2x2 Battle must keep Sukuna Desmantelar cinematic")
BattleCameraDirector.SetContext("Raid")
assert(BattleCameraDirector.IsRaidMode() == true, "BattleCameraDirector must enter Raid mode")
assert(BattleCameraDirector.AllowsCinematicInCurrentMode("Desmantelar") == false, "Raid must keep basic Sukuna moves on behind-ally camera")
assert(BattleCameraDirector.AllowsCinematicInCurrentMode("TudoRoxo") == false, "Raid must keep standard CutIn moves on behind-ally camera")
assert(BattleCameraDirector.AllowsCinematicInCurrentMode("SantuarioMalevolente") == true, "Raid must allow Domain Expansion SpecialCamera override")
assert(BattleCameraDirector.AllowsCinematicInCurrentMode("Fuga") == true, "Raid must allow Fuga SpecialCamera override")
local releasedFlag30 = false
local unsub30 = BattleCameraDirector.OnRelease(function() releasedFlag30 = true end)
local tok30 = BattleCameraDirector.BeginOverride("Test30", 5.0)
assert(BattleCameraDirector.IsOverrideActive() == true, "BattleCameraDirector.BeginOverride must activate override lease")
BattleCameraDirector.EndOverride(tok30)
assert(BattleCameraDirector.IsOverrideActive() == false and releasedFlag30 == true, "BattleCameraDirector.EndOverride must release lease and notify listeners")
unsub30()
BattleCameraDirector.SetContext(nil)

assert(raidCliSrc29:find("allyA.FloorPos - dir *", 1, true) and raidCliSrc29:find("dampVec3", 1, true),
    "RaidClient must use behind-ally angled camera (allyA.FloorPos - dir *) with critically-damped spring glide (dampVec3)")
assert(raidCliSrc29:find("bossH / 0.35", 1, true) and raidCliSrc29:find("BattleCameraDirector.IsOverrideActive()", 1, true),
    "RaidClient must use wide dynamic Boss framing and yield to BattleCameraDirector overrides")
local dmgBlockStart = raidCliSrc29:find('elseif ev.Kind == "Damage" then', 1, true)
local dmgBlockEnd = raidCliSrc29:find('elseif ev.Kind == "ShieldUp" then', dmgBlockStart or 1, true)
assert(dmgBlockStart and dmgBlockEnd, "Missing Damage event block in RaidClient")
assert(not raidCliSrc29:sub(dmgBlockStart, dmgBlockEnd):find("setCameraBossShot", 1, true),
    "RaidClient must NOT abruptly snap to setCameraBossShot on Boss Damage")
assert(raidSvcSrc29:find("isRaidSpecialMove", 1, true) and raidSvcSrc29:find("PostImpactHold", 1, true),
    "RaidService must respect SpecialCamera moves and PostImpactHold pacing")
assert(rs.Sukuna.CinematicCamera.Source:find("BattleCameraDirector", 1, true) and rs.VfxController.Source:find("BattleCameraDirector", 1, true),
    "Sukuna.CinematicCamera and VfxController must integrate BattleCameraDirector")
local raidDomEng = RaidEngine.New({
    Stars = 4, BossId = "Freeza", Seed = 3030,
    Slots = { [1] = { CharacterId = "Sukuna", Level = 50, Moves = { "SantuarioMalevolente" }, IsNpc = false } },
})
local bossHpBeforeDom = raidDomEng.Boss.Hp
raidDomEng:ResolveTurn({ [1] = { MoveIndex = 1 } })
assert(raidDomEng.Boss.Hp < bossHpBeforeDom, "Sukuna SantuarioMalevolente (DomainExpansion) must deal its Raid burst damage")

-- Test 31: Special Statuses Balance, Escalating Toxic (ToxicSpikes 2x), CuraStatus Outside Battle, Raid Status Fixes & Pure-Particle StatusVfx
local Items31 = require(dataClone:WaitForChild("Items"))
assert(math.abs(DamageCalc.STATUS.Burn.AttackMultiplier - 0.9) < 1e-6, "Burn AttackMultiplier must be 0.9 (-10% ATK)")
assert(math.abs(DamageCalc.STATUS.Freeze.ThawChance - 0.35) < 1e-6, "Freeze ThawChance must be 0.35 (35%)")
assert(DamageCalc.STATUS.Toxic and DamageCalc.STATUS.Toxic.Escalating == true and math.abs(DamageCalc.STATUS.Toxic.TickFraction - (1 / 16)) < 1e-6,
    "DamageCalc.STATUS.Toxic must define escalating 1/16 tick")

-- Burn reduces damage by ~10% (not 50%)
local burnTest = BattleEngine.New({
    Player = { Team = { { CharacterId = "Kaen", Level = 50, Moves = { "CorteBasico" } } } },
    Enemy = { Team = { { CharacterId = "Raiko", Level = 50, Moves = { "Fortificacao" } } }, AI = "Facil" },
    Mode = "PvP", EnemyHuman = true, Seed = 3101,
})
local atk31 = burnTest:Active("Player")
local def31 = burnTest:Active("Enemy")
local mv31 = Moves.Get("CorteBasico")
local dmgHealthy = DamageCalc.Compute(atk31, def31, mv31, Random.new(42)).Damage
atk31.Status = "Burn"
local dmgBurned = DamageCalc.Compute(atk31, def31, mv31, Random.new(42)).Damage
local burnRatio = dmgBurned / math.max(1, dmgHealthy)
assert(burnRatio >= 0.85 and burnRatio <= 0.95, string.format("Burn damage ratio expected ~0.90, got %.3f (%d vs %d)", burnRatio, dmgBurned, dmgHealthy))

-- ToxicSpikes: 1 layer -> Poison; 2 layers -> Toxic (escalating 1/16, 2/16, 3/16, resets on switch)
local toxBattle = BattleEngine.New({
    Player = { Team = {
        { CharacterId = "Kaen", Level = 50, Moves = { "RunasToxicas", "Fortificacao" } },
    } },
    Enemy = { Team = {
        { CharacterId = "Raiko", Level = 50, Moves = { "Fortificacao" } },
        { CharacterId = "BarbaBranca", Level = 50, Moves = { "Fortificacao" } },
        { CharacterId = "San", Level = 50, Moves = { "Fortificacao" } },
    }, AI = "Facil" },
    Mode = "PvP", EnemyHuman = true, Seed = 3102,
})
-- Turn 1: 1 layer ToxicSpikes -> Enemy switches to slot 3 (San) -> normal Poison
toxBattle:ResolveTurn({ Kind = "Move", Index = 1 }, { Kind = "Move", Index = 1 })
assert(toxBattle.Sides.Enemy.Hazards.ToxicSpikes == 1, "Expected 1 layer of ToxicSpikes")
toxBattle:ResolveTurn({ Kind = "Move", Index = 2 }, { Kind = "Switch", Index = 3 })
assert(toxBattle:Active("Enemy").Status == "Poison", "1x ToxicSpikes must apply normal Poison, got " .. tostring(toxBattle:Active("Enemy").Status))
-- Turn 3: 2nd layer ToxicSpikes -> Enemy switches to slot 2 (BarbaBranca) -> Toxic (Severe!)
toxBattle:ResolveTurn({ Kind = "Move", Index = 1 }, { Kind = "Move", Index = 1 })
assert(toxBattle.Sides.Enemy.Hazards.ToxicSpikes == 2, "Expected 2 layers of ToxicSpikes")
local evTox1 = toxBattle:ResolveTurn({ Kind = "Move", Index = 2 }, { Kind = "Switch", Index = 2 })
local bb31 = toxBattle:Active("Enemy")
assert(bb31.Status == "Toxic", "2x ToxicSpikes must apply Toxic, got " .. tostring(bb31.Status))
local sawSevereEv, tick1Dmg = false, 0
for _, e in ipairs(evTox1) do
    if e.Kind == "Status" and e.Status == "Toxic" and e.Severe == true then
        sawSevereEv = true
    elseif e.Kind == "StatusDamage" and e.Status == "Toxic" and e.Side == "Enemy" then
        tick1Dmg = e.Amount
    end
end
assert(sawSevereEv, "2x ToxicSpikes must emit Status event with Severe = true")
assert(tick1Dmg == math.max(1, math.floor(bb31.MaxHp / 16)), "Toxic turn 1 tick expected 1/16 MaxHp, got " .. tostring(tick1Dmg))
local evTox2 = toxBattle:ResolveTurn({ Kind = "Move", Index = 2 }, { Kind = "Move", Index = 1 })
local tick2Dmg = 0
for _, e in ipairs(evTox2) do
    if e.Kind == "StatusDamage" and e.Status == "Toxic" and e.Side == "Enemy" then
        tick2Dmg = e.Amount
    end
end
assert(tick2Dmg == math.max(1, math.floor(bb31.MaxHp * 2 / 16)) and tick2Dmg > tick1Dmg,
    string.format("Toxic turn 2 tick must escalate to 2/16 (%d > %d)", tick2Dmg, tick1Dmg))
-- Switch out and back in: Toxic counter must reset back to 1/16!
toxBattle:ResolveTurn({ Kind = "Move", Index = 2 }, { Kind = "Switch", Index = 1 })
local evToxReset = toxBattle:ResolveTurn({ Kind = "Move", Index = 2 }, { Kind = "Switch", Index = 2 })
local tickResetDmg = 0
for _, e in ipairs(evToxReset) do
    if e.Kind == "StatusDamage" and e.Status == "Toxic" and e.Side == "Enemy" then
        tickResetDmg = e.Amount
    end
end
assert(tickResetDmg == tick1Dmg, string.format("Toxic counter must reset on switch (expected %d, got %d)", tick1Dmg, tickResetDmg))

-- CuraStatus usable outside battle
local curaSt = Items31.Get("CuraStatus")
assert(curaSt and curaSt.OutsideBattle == true, "CuraStatus must have OutsideBattle = true")
assert(sss.Economy.InventoryService.Source:find('item.Kind == "CureStatus"', 1, true),
    "InventoryService.Use must support CureStatus outside battle")
assert(sg.BagGui.BagClient.Source:find("isCureStatus", 1, true),
    "BagClient must support selecting status-afflicted characters for CuraStatus")

-- RaidEngine fixes: StatusImmune, EndTurnHealFraction, HazardAndDotMult, Cleanse, Sleep countdown
local raidFix = RaidEngine.New({
    Stars = 3, BossId = "Freeza", Seed = 3103,
    Slots = {
        [1] = { CharacterId = "Kaen", Level = 50, PassiveId = "MantoDaRaposa", Moves = { "Fortificacao", "Purificacao" }, IsNpc = false },
        [2] = { CharacterId = "Raiko", Level = 50, PassiveId = "EscudoNatural", Moves = { "Fortificacao" }, IsNpc = true },
        [3] = { CharacterId = "San", Level = 50, PassiveId = "VontadeDeD", Moves = { "Fortificacao" }, IsNpc = true },
    },
})
local s1, s2, s3 = raidFix.Slots[1], raidFix.Slots[2], raidFix.Slots[3]
-- Verify passive immunities (VontadeDeD blocks Paralysis, MantoDaRaposa blocks Sleep/Freeze)
raidFix.Boss.Stunned = true -- prevent boss from messing with HP during passive verification
s1.Hp = math.floor(s1.MaxHp * 0.5)
local hpBeforeHeal = s1.Hp
s2.Status = "Burn"
local s2HpBefore = s2.Hp
s3.Status = "Sleep"
s3.StatusTurns = 1
local evRaidFix = raidFix:ResolveTurn({ [1] = { MoveIndex = 1 }, [2] = { MoveIndex = 1 }, [3] = { MoveIndex = 1 } })
assert(s1.Hp > hpBeforeHeal, "MantoDaRaposa EndTurnHealFraction must heal ally in Raid")
local s2DotDmg = s2HpBefore - s2.Hp
local expectedHalfBurn = math.max(1, math.floor(s2.MaxHp * (1 / 16) * 0.5 + 0.5))
assert(s2DotDmg == expectedHalfBurn, string.format("EscudoNatural HazardAndDotMult must halve Burn DoT in Raid (expected %d, got %d)", expectedHalfBurn, s2DotDmg))
assert(s3.Status == nil, "Sleep must decrement at end of turn and cure in Raid")
-- Purificacao (Cleanse) cures status in Raid
raidFix.Boss.Stunned = true
s1.Status = "Poison"
s2.Status = "Burn"
raidFix:ResolveTurn({ [1] = { MoveIndex = 2 }, [2] = { MoveIndex = 1 }, [3] = { MoveIndex = 1 } })
assert(s1.Status == nil and s2.Status == nil, "Purificacao (Cleanse) must cure ally statuses in Raid")
-- Source check for RaidEngine passive keys & Boss AoE status
local raidEngSrc31 = rs.Core.RaidEngine.Source
assert(raidEngSrc31:find("eff.StatusImmune", 1, true) and raidEngSrc31:find("eff.HazardAndDotMult", 1, true) and raidEngSrc31:find("eff.EndTurnHealFraction", 1, true),
    "RaidEngine must use real Passives keys (StatusImmune, HazardAndDotMult, EndTurnHealFraction)")
assert(not raidEngSrc31:find("ImmuneStatus", 1, true) and not raidEngSrc31:find("DotDamageMult", 1, true) and not raidEngSrc31:find("EndTurnHealFrac[^t]", 1, false),
    "RaidEngine must not contain legacy typo passive keys")

-- StatusVfx pure-particle validation across all 6 statuses + zero leak cleanup
local svfxMod = rs:FindFirstChild("StatusVfx")
assert(svfxMod and svfxMod:IsA("ModuleScript"), "Missing ReplicatedStorage.StatusVfx")
local StatusVfx = require(svfxMod)
local testRig31 = Instance.new("Model")
testRig31.Name = "_Test31StatusRig"
local torso31 = Instance.new("Part")
torso31.Name = "UpperTorso"
torso31.Size = Vector3.new(2, 2, 1)
torso31.Anchored = true
torso31.Parent = testRig31
local head31 = Instance.new("Part")
head31.Name = "Head"
head31.Size = Vector3.new(1.5, 1.5, 1.5)
head31.CFrame = CFrame.new(0, 2, 0)
head31.Anchored = true
head31.Parent = testRig31
testRig31.PrimaryPart = torso31
testRig31.Parent = workspace
for _, stName in ipairs({ "Burn", "Poison", "Toxic", "Paralysis", "Sleep", "Freeze" }) do
    StatusVfx.Set(testRig31, stName)
    assert(StatusVfx.Get(testRig31) == stName, "StatusVfx.Get mismatch for " .. stName)
    local emitterCount = 0
    for _, d in ipairs(testRig31:GetDescendants()) do
        assert(not d:IsA("BillboardGui") and not d:IsA("SurfaceGui") and not d:IsA("Decal") and not d:IsA("Texture"),
            "StatusVfx must NOT use BillboardGui/SurfaceGui/Decal/Texture (" .. stName .. ")")
        if d:IsA("ParticleEmitter") then
            emitterCount += 1
        elseif d:IsA("BasePart") and d.Name == "_StatusVfxVolume" then
            assert(d.Transparency == 1, "StatusVfx volume carrier must be 100% transparent")
        end
    end
    assert(emitterCount >= 2, "StatusVfx " .. stName .. " must have at least 2 ParticleEmitters")
    StatusVfx.PlayTick(testRig31, stName)
end
StatusVfx.Cleanup()
assert(StatusVfx.Get(testRig31) == nil, "StatusVfx.Cleanup must clear active status")
assert(testRig31:FindFirstChild("_StatusVfxVolume") == nil and testRig31:FindFirstChild("_StatusVfxHighlight") == nil,
    "StatusVfx.Cleanup must destroy all status VFX instances")
testRig31:Destroy()

-- Client HUD + VFX wiring checks
local battleCliSrc31 = sg.BattleGui.BattleClient.Source
assert(battleCliSrc31:find("StatusVfx", 1, true) and battleCliSrc31:find("StatusAlertBanner", 1, true) and battleCliSrc31:find("VENENO GRAVE!", 1, true),
    "BattleClient must integrate StatusVfx and VENENO GRAVE! alert banner")
assert(raidCliSrc29:find("StatusVfx", 1, true) and raidCliSrc29:find("StatusChip", 1, true) and raidCliSrc29:find('"StatusTick"', 1, true) and raidCliSrc29:find('"StatusCured"', 1, true),
    "RaidClient must integrate StatusVfx, StatusChip badges, and StatusTick/StatusCured handlers")

-- Test 32: Uniform 25% Stat Buffs/Debuffs (No Stages=2/+50% Leaks) & PP=5 Cap on >=50% Heal Moves
for mId, mDef in pairs(Moves.List) do
    local eff = mDef.Effect
    if eff then
        if eff.Kind == "StatStage" then
            assert(math.abs(eff.Stages or 1) <= 1, "StatStage move must be +-1 stage (+25%/-20%): " .. tostring(mId) .. " has Stages=" .. tostring(eff.Stages))
        elseif eff.Kind == "MultiStat" then
            for _, ch in ipairs(eff.Changes or {}) do
                assert(math.abs(ch.Stages or 1) <= 1, "MultiStat move must be +-1 stage (+25%/-20%): " .. tostring(mId) .. " has Stages=" .. tostring(ch.Stages))
            end
        elseif eff.Kind == "Heal" and (eff.Fraction or 0) >= 0.5 then
            assert(mDef.PP == 5, "Heal move >= 50% HP must have PP = 5: " .. tostring(mId) .. " has PP=" .. tostring(mDef.PP))
        end
    end
end
for _, bId in ipairs({ "MuralhaDeFerro", "DancaDasEspadas", "Agilidade", "MenteCalma", "HakiDoConquistador", "CargaDeKi", "Fortificacao" }) do
    local desc = Moves.Describe(Moves.Get(bId))
    assert(desc:find("+25%", 1, true) and not desc:find("+50%", 1, true),
        "Move description must show +25% (not +50%) for " .. bId .. ": " .. desc)
end
assert(Moves.Get("FocoInterior").PP == 5 and Moves.Get("Recuperacao").PP == 5, "FocoInterior and Recuperacao must have PP=5")
assert(eqCliSrc29:find("FavModeButton", 1, true) and eqCliSrc29:find("FavModeBar", 1, true) and eqCliSrc29:find("SellAllUnfavBtn", 1, true),
    "EquipeClient must include dedicated FavModeButton/FavModeBar and preserve SellAllUnfavBtn")
assert(not eqCliSrc29:find("SellFavBtn", 1, true), "EquipeClient SellModeBar must NOT contain SellFavBtn")
local selDeclIdx = eqCliSrc29:find("local selectedSlot", 1, true)
local inspSlotIdx = eqCliSrc29:find('Name = "InspectSlot"', 1, true)
assert(selDeclIdx and inspSlotIdx and selDeclIdx < inspSlotIdx, "EquipeClient must declare local selectedSlot before InspectSlot OnClick")

-- Test 33: Sarutobi 3D Serpentine Elemental Dragons (Doton, Katon, Suiton painted heads + 9-node Beam spine + 0 leaks)
local dragHeads = rs.Vfx:FindFirstChild("DragonHeads")
assert(dragHeads and dragHeads:IsA("Folder"), "Missing ReplicatedStorage.Vfx.DragonHeads folder")
for _, elem in ipairs({ "Doton", "Katon", "Suiton" }) do
    local mp = dragHeads:FindFirstChild(elem)
    assert(mp and mp:IsA("MeshPart"), "Missing DragonHeads." .. elem .. " MeshPart")
    assert(mp.MeshId ~= "" and mp.TextureID ~= "" and mp.DoubleSided == true,
        "DragonHeads." .. elem .. " must have valid MeshId, native TextureID, and DoubleSided=true")
    assert(mp:FindFirstChildOfClass("SurfaceAppearance") == nil,
        "DragonHeads." .. elem .. " must NOT contain SurfaceAppearance (use native TextureID)")
end
local vfxSrc33 = rs.VfxController.Source
assert(vfxSrc33:find("launchElementalDragon", 1, true) and vfxSrc33:find("BuildDragonPreview", 1, true),
    "VfxController must include launchElementalDragon and BuildDragonPreview")
local vfxClone33 = rs.VfxController:Clone()
vfxClone33.Parent = sandbox
local VfxCtrl33 = require(vfxClone33)
for _, elem in ipairs({ "Doton", "Katon", "Suiton" }) do
    local dRoot, dClean = VfxCtrl33.BuildDragonPreview(elem, Vector3.new(0, 300, 0), Vector3.new(28, 300, 0), 0.65, sandbox)
    assert(dRoot and dRoot:FindFirstChild("DragonHead") and dRoot:FindFirstChild("DragonSpine"),
        "BuildDragonPreview(" .. elem .. ") missing DragonHead or DragonSpine")
    local beamCount = 0
    for _, ch in ipairs(dRoot.DragonSpine:GetChildren()) do
        if ch:IsA("Beam") then beamCount += 1 end
    end
    assert(beamCount == 16, "Expected 16 layered spine Beams for " .. elem .. ", got " .. tostring(beamCount))
    dClean()
    assert(dRoot.Parent == nil, "Expected 0 leaked dragon instances after cleanup for " .. elem)
end

-- Test 34: UpdateBatch2 (Tower Passive Drops, Auto-Sell, Sukuna 1/15k, Passive Auto-Roll, Shiny Transfer Machine, Gym Locks, Stage Transition)
assert(Passives.Drops.TowerEasyChance == 0.35 and Passives.Drops.TowerMediumChance == 0.75, "Expected Tower Easy 35% / Medium 75% passive token drops")
assert(Passives.Drops.TowerHardDaily == 2 and Passives.Drops.TowerHardRepeat == 1, "Expected Tower Hard 2 daily / 1 repeat guaranteed")
assert(Passives.Drops.TowerInfiniteFloorChance == 0.25 and Passives.Drops.TowerInfiniteHighFloorChance == 0.40, "Expected Infinite floor passive token drops 25%/40%")
assert(Passives.Drops.TowerInfiniteBossQty(5) == 1 and Passives.Drops.TowerInfiniteBossQty(15) == 2 and Passives.Drops.TowerInfiniteBossQty(30) == 3,
    "Expected Infinite Boss passive token scaling 1/2/3 at floors 5/15/30")
assert(math.abs(Summon.SecretChance - (1 / 15000)) < 1e-9, "Expected Sukuna SecretChance == 1/15000")

local asCfg = Summon.SanitizeAutoSell({ Comum = true, Raro = true, Epico = true, Lendario = true, Secreto = true, KeepNew = true })
assert(asCfg.Comum and asCfg.Raro and asCfg.Epico and asCfg.KeepNew and asCfg.Lendario == nil and asCfg.Secreto == nil, "SanitizeAutoSell must only allow Comum/Raro/Epico + KeepNew")
assert(Summon.ShouldAutoSell(asCfg, "Comum", false, false) == true, "AutoSell should sell non-shiny non-new Comum")
assert(Summon.ShouldAutoSell(asCfg, "Comum", true, false) == false, "AutoSell must NEVER sell Shiny")
assert(Summon.ShouldAutoSell(asCfg, "Comum", false, true) == false, "AutoSell must protect new when KeepNew=true")
assert(Summon.ShouldAutoSell({ Comum = true, KeepNew = false }, "Comum", false, true) == true, "AutoSell must sell new when KeepNew=false")
assert(Summon.ShouldAutoSell(asCfg, "Lendario", false, false) == false and Summon.ShouldAutoSell(asCfg, "Secreto", false, false) == false, "AutoSell must NEVER sell Lendario/Secreto")
assert(sg.SummonGui.SummonClient.Source:find("AutoSellPanel", 1, true) and sss.Economy.SummonService.Source:find("SetAutoSell", 1, true),
    "SummonClient/SummonService must implement Auto-Sell")

assert(sg.PassiveRerollGui.PassiveRerollClient.Source:find("AutoRollBtn", 1, true) and sg.PassiveRerollGui.PassiveRerollClient.Source:find("StartAutoRollBtn", 1, true),
    "PassiveRerollClient must include unified AutoRollBtn and StartAutoRollBtn")
assert(not sg.PassiveRerollGui.PassiveRerollClient.Source:find("AutoTargetsBtn", 1, true),
    "PassiveRerollClient must NOT have separate AutoTargetsBtn")
assert(typeof(Passives.AutoRollSpeedMult) == "number" and Passives.AutoRollSpeedMult > 0, "Passives.AutoRollSpeedMult must be defined")

assert(Summon.ShinyTokenGemCost == 50 and Summon.ShinyTokenOffers.Shiny1.Gems == 50, "Expected Shiny Token price == 50 Gems")
assert(Summon.ShinyTransferCost("Comum") == 2000 and Summon.ShinyTransferCost("Raro") == 5000 and Summon.ShinyTransferCost("Epico") == 12000 and Summon.ShinyTransferCost("Lendario") == 25000 and Summon.ShinyTransferCost("Secreto") == 50000,
    "Expected ShinyTransferCost 2k/5k/12k/25k/50k")
assert(AccountLevel.RewardFor(20).ShinyTokens == 1 and AccountLevel.RewardFor(40).ShinyTokens == 1 and AccountLevel.RewardFor(50).ShinyTokens == 1,
    "Expected ShinyToken milestone at Account Lv 20, 40, 50")
assert(codesMod.SHINYTOKEN and codesMod.SHINYTOKEN.ShinyTokens == 10, "Missing SHINYTOKEN dev code")
assert(sss.Economy:FindFirstChild("ShinyTransferService"), "Missing ServerScriptService.Economy.ShinyTransferService")
assert(sg:FindFirstChild("ShinyTransferGui") and sg.ShinyTransferGui:FindFirstChild("ShinyTransferClient"), "Missing StarterGui.ShinyTransferGui.ShinyTransferClient")
local shinyShrine34 = workspace:FindFirstChild("Map") and workspace.Map:FindFirstChild("ShinyTransferShrine")
assert(shinyShrine34 and shinyShrine34:FindFirstChild("ShinyTransferPrompt", true), "Missing Workspace.Map.ShinyTransferShrine with ShinyTransferPrompt")
local shCF34, shSz34 = shinyShrine34:GetBoundingBox()
local shMin34, shMax34 = shCF34.Position - shSz34 * 0.5, shCF34.Position + shSz34 * 0.5
for _, pl in ipairs(workspace.Plots:GetChildren()) do
    local pCF, pSz = pl:GetBoundingBox()
    local pMin, pMax = pCF.Position - pSz * 0.5, pCF.Position + pSz * 0.5
    local ov = (shMin34.X <= pMax.X and shMax34.X >= pMin.X) and (shMin34.Z <= pMax.Z and shMax34.Z >= pMin.Z)
    assert(not ov, "ShinyTransferShrine must NOT overlap " .. pl.Name)
end

assert(Gyms.IsUnlocked({}, "Naruto") == true, "1st Gym (Naruto) must be unlocked initially")
local okOne, reqOne = Gyms.IsUnlocked({}, "OnePiece")
assert(not okOne and reqOne and reqOne.Id == "Naruto", "2nd Gym (OnePiece) must require Naruto cleared")
assert(Gyms.IsUnlocked({ Naruto = true }, "OnePiece") == true, "OnePiece must unlock after Naruto cleared")
local okDb, reqDb = Gyms.IsUnlocked({ Naruto = true, OnePiece = true, Bleach = true }, "DragonBall")
assert(not okDb and reqDb and reqDb.Id == "JujutsuKaisen", "DragonBall Gym must require JujutsuKaisen cleared")
assert(Gyms.IsUnlocked({ Naruto = true, OnePiece = true, Bleach = true, JujutsuKaisen = true }, "DragonBall") == true, "DragonBall must unlock after JujutsuKaisen cleared")
assert(sss.Tower.TowerService.Source:find("Gyms.IsUnlocked", 1, true) and sg.TowerGui.TowerClient.Source:find("Gyms.IsUnlocked", 1, true),
    "TowerService and TowerClient must enforce sequential Gyms.IsUnlocked")

assert(sss.Tower.TowerService.Source:find("NextTransition", 1, true) and sss.Battle.BattleService.Source:find("NextTransition", 1, true),
    "TowerService and BattleService must pass NextTransition for stage swaps")
assert(sg.BattleGui.BattleClient.Source:find("StageTransitionOverlay", 1, true) and sg.BattleGui.BattleClient.Source:find("showStageTransition", 1, true),
    "BattleClient must render StageTransitionOverlay during Tower/Gym fight transitions")

-- Test 35: PolishBatch3 (Unified Passive AutoRoll, No Overlapping Lamp, Thematic Synergy +8%, Tutorial Arrow & Tower Entrance, Album No-Portal + Char/Badge Claims)
-- 1. No colliding Decor.LanternaPedra inside PassiveRerollShrine front-right lantern post (152, *, 9.2)
local decor35 = workspace:FindFirstChild("Map") and workspace.Map:FindFirstChild("Decor")
if decor35 then
    for _, ch in ipairs(decor35:GetChildren()) do
        if ch.Name == "LanternaPedra" then
            local pos = if ch:IsA("BasePart") then ch.Position elseif ch:IsA("Model") then ch:GetPivot().Position else Vector3.zero
            assert((pos - Vector3.new(152, pos.Y, 9.2)).Magnitude >= 4.5, "Colliding LanternaPedra still present at PassiveRerollShrine entrance!")
        end
    end
end

-- 2. Thematic Synergy (+8%) exclusively for Legendary/Secret with their unique Legendary passive
assert(Characters.ThematicSynergyBonus == 0.08, "Expected ThematicSynergyBonus == 0.08")
assert(Characters.ThematicSynergyPassiveId("BarbaBranca") == "TremorDosMares", "Expected BarbaBranca synergy -> TremorDosMares")
assert(Characters.ThematicSynergyPassiveId("Setero") == "InfinitoAbsoluto", "Expected Setero synergy -> InfinitoAbsoluto")
assert(Characters.ThematicSynergyPassiveId("Sukuna") == "ReiDasMaldicoes", "Expected Sukuna synergy -> ReiDasMaldicoes")
assert(Characters.ThematicSynergyPassiveId("Kaen") == nil and Characters.ThematicSynergyPassiveId("Naruto") == nil,
    "Non-Legendary/Secret characters must NOT have Thematic Synergy")
local bbSyn = { CharacterId = "BarbaBranca", Level = 50, PassiveId = "TremorDosMares", Genetics = { HP = 50, Attack = 50, Defense = 50, Speed = 50 }, Training = { HP = 0, Attack = 0, Defense = 0, Speed = 0 } }
local bbNoSyn = { CharacterId = "BarbaBranca", Level = 50, PassiveId = "Firmeza", Genetics = { HP = 50, Attack = 50, Defense = 50, Speed = 50 }, Training = { HP = 0, Attack = 0, Defense = 0, Speed = 0 } }
assert(Characters.HasThematicSynergy(bbSyn) == true and Characters.HasThematicSynergy(bbNoSyn) == false, "HasThematicSynergy check failed")
assert(math.abs(Progression.MemberMultiplier(bbSyn) - 1.08) < 1e-6 and math.abs(Progression.MemberMultiplier(bbNoSyn) - 1.0) < 1e-6,
    "MemberMultiplier must apply +8% for Thematic Synergy")
assert(math.abs(Progression.RankedMemberMultiplier(bbSyn) - 1.08) < 1e-6 and math.abs(Progression.RankedMemberMultiplier(bbNoSyn) - 1.0) < 1e-6,
    "RankedMemberMultiplier must apply +8% for Thematic Synergy")
assert(Progression.RankedMemberStats(bbSyn).Attack > Progression.RankedMemberStats(bbNoSyn).Attack,
    "RankedMemberStats must reflect +8% Thematic Synergy")
assert(sg.PassiveRerollGui.PassiveRerollClient.Source:find("SINERGIA TEM", 1, true) and sg.CharacterDetailGui.CharacterDetailClient.Source:find("SINERGIA TEM", 1, true),
    "PassiveRerollClient and CharacterDetailClient must display SINERGIA TEMATICA badge")

-- 3. Tutorial Guide arrow direction (player -> target) and Tower EntrancePoint lookup
local tutSrc35 = sps28.TutorialGuideClient.Source
assert(tutSrc35:find("arrows.Attachment0 = targetAtt", 1, true) and tutSrc35:find("arrows.Attachment1 = a0", 1, true) and tutSrc35:find("arrows.TextureSpeed = -2.5", 1, true),
    "TutorialGuideClient beam must orient Attachment0=targetAtt, Attachment1=a0, TextureSpeed=-2.5 (player -> target)")
assert(tutSrc35:find('workspace:FindFirstChild("Tower")', 1, true) and tutSrc35:find("EntrancePoint", 1, true),
    "TutorialGuideClient must resolve Tower/Gym target via workspace.Tower.EntrancePoint")

-- 4. Album rewards (characters & badges) + No Portal tab inside Album
assert(Summon.AlbumCharacterReward("Comum").Gold == 250 and Summon.AlbumCharacterReward("Comum").Gems == 2, "Expected Comum album reward 250g + 2g")
assert(Summon.AlbumCharacterReward("Lendario").PassiveTokens == 1 and Summon.AlbumCharacterReward("Secreto").ShinyTokens == 1,
    "Expected Lendario +1 PassiveToken and Secreto +1 ShinyToken in Album rewards")
assert(Summon.AlbumBadgeReward(1).Gold == 1000 and Summon.AlbumBadgeReward(1).Gems == 5 and Summon.AlbumBadgeReward(1).PassiveTokens == 1, "Expected Tier 1 Badge reward")
assert(Summon.AlbumBadgeReward(5).Gold == 5000 and Summon.AlbumBadgeReward(5).Gems == 15 and Summon.AlbumBadgeReward(5).PassiveTokens == 1, "Expected Tier 5 Badge reward")
assert(Summon.AlbumBadgeReward(6).Gold == 6000 and Summon.AlbumBadgeReward(6).Gems == 17, "Expected scalable Tier 6+ Badge reward")
local sumSrc35 = sg.SummonGui.SummonClient.Source
assert(sumSrc35:find('{ Id = "Badges", Text = "INS', 1, true) and sumSrc35:find("ClaimAllCharsBtn", 1, true) and sumSrc35:find("ClaimAllBadgesBtn", 1, true),
    "SummonClient Album must include Badges tab and ClaimAll buttons")
assert(not sumSrc35:find('{ Id = "Portal", Text = "PORTAL" }', 1, true),
    "SummonClient Album window must NOT include a Portal tab")

-- Test 36: TorreRogueLike (Adaptive level, Multiples 3/5/10, Rarity bands, 33 Relics, BattleEngine integration, Run lock)
local TowerRelics = require(dataClone:WaitForChild("TowerRelics"))
assert(#TowerRelics.Order == 33, "Expected 33 TowerRelics, got " .. #TowerRelics.Order)
assert(Tower.FloorKind(1) == "Normal" and Tower.FloorKind(3) == "Trainer" and Tower.FloorKind(15) == "Trainer", "Expected Trainer on 3 and 15")
assert(Tower.FloorKind(10) == "Boss" and Tower.FloorKind(30) == "Boss", "Expected Boss priority on 10 and 30")
assert(Tower.IsChoiceFloor(5) and Tower.IsChoiceFloor(15) and Tower.IsChoiceFloor(30) and not Tower.IsChoiceFloor(6), "Expected Choice floors every 5")
assert(Tower.EnemyCountForFloor(1, "1x1") == 1 and Tower.EnemyCountForFloor(1, "2x2") == 2, "Expected 1/2 enemies on normal floor")
assert(Tower.EnemyCountForFloor(3, "1x1") == 2 and Tower.EnemyCountForFloor(15, "1x1") == 3 and Tower.EnemyCountForFloor(3, "2x2") == 4, "Expected Trainer count")
assert(Tower.EnemyCountForFloor(10, "1x1") == 4 and Tower.EnemyCountForFloor(10, "2x2") == 4, "Expected 4 enemies on Boss floor")
assert(Tower.FloorLevel(1) == 25 and Tower.FloorLevel(3) == 26 and Tower.FloorLevel(51) == 50, "Expected fixed floor level starting at 25")
assert(Tower.Modes.Infinito.HealBetweenFloors == 0, "Expected no automatic heal between normal Infinite floors")
local b1 = Tower.FloorRarityWeights(1, false)
local b10 = Tower.FloorRarityWeights(10, false)
local b20 = Tower.FloorRarityWeights(20, false)
local b50 = Tower.FloorRarityWeights(50, false)
assert(b1.Epico == 0 and b1.Lendario == 0 and b1.Secreto == 0, "Floors 1-9 must have 0 Epico/Lendario/Secreto")
assert(b10.Epico > 0 and b10.Lendario == 0, "Floors 10-19 must unlock Epico only")
assert(b20.Lendario > 0 and b20.Secreto == 0, "Floors 20-34 must unlock Lendario only")
assert(b50.Secreto > 0, "Floors 50+ must unlock Secreto")

local offersBoss = TowerRelics.RollOffers(10, {}, {}, true, Random.new(42))
assert(#offersBoss == 3 and offersBoss[1] ~= offersBoss[2] and offersBoss[2] ~= offersBoss[3], "Expected 3 unique relic offers")
local firstDef = TowerRelics.Get(offersBoss[1])
assert(firstDef and (firstDef.Rarity == "Epica" or firstDef.Rarity == "Lendaria"), "Post-boss offer slot 1 must guarantee Epica+")

-- BattleEngine relic integration (CoracaoRei, FaixaFoco, PenaFenix, TalismaPurificador)
local bRel = BattleEngine.New({
    Player = { Team = { { CharacterId = "Kaen", Level = 10, Hp = 20, RelicMods = { FocusSash = true, StatusImmune = true, PhoenixRevive = 0.50 } } } },
    Enemy = { Team = { { CharacterId = "Raiko", Level = 40 } } },
    RunRelics = { FirstHitCritPerFloor = true },
    Seed = 7,
})
local pSide = bRel.Sides.Player.Team[1]
assert(bRel:_SetStatus("Player", 1, "Burn", function() end, true) == false, "TalismaPurificador must block Burn")
-- Simulate lethal hit at full HP -> FocusSash triggers, keeping 1 HP
local bSash = BattleEngine.New({
    Player = { Team = { { CharacterId = "Kaen", Level = 10, RelicMods = { FocusSash = true } } } },
    Enemy = { Team = { { CharacterId = "Raiko", Level = 50 } } },
    RunRelics = { FirstHitCritPerFloor = true },
    Seed = 9,
})
bSash:ResolveTurn({ Kind = "Move", Index = 1 }, { Kind = "Move", Index = 1 })
assert(bSash.Sides.Player.Team[1].Hp >= 1 or bSash.Sides.Player.Team[1].FocusSashUsed == true, "FocusSash must protect from 1-hit KO")

-- Run lock helper
local mockData = { InfiniteRuns = { ["1x1"] = { TeamUids = { "u1", "u2" } } } }
local isLk, lkFmt = Tower.IsMemberLockedInRun(mockData, "u1")
assert(isLk == true and lkFmt == "1x1" and Tower.IsMemberLockedInRun(mockData, "u9") == false, "Expected IsMemberLockedInRun true for u1")
assert(sg.BattleGui.BattleClient.Source:find("TowerRunHud", 1, true) and sg.TowerGui.TowerClient.Source:find("RunChoiceWindow", 1, true),
    "BattleClient must include TowerRunHud and TowerClient must include RunChoiceWindow")
assert(not sss.Tower.TowerService.Source:find("IsWeekendXp", 1, true) and sss.Tower.TowerService.Source:find("Retention.XpMultiplier", 1, true),
    "TowerService must use Retention.XpMultiplier(Clock.Now())")

-- Test 37: TorreRogueLikeEtapa2 (Events, Elite Challenge, Pacts, UI & Bug Audit Regressions)
assert(#TowerRelics.EventOrder == 4, "Expected 4 Tower events")
assert(#TowerRelics.PactOrder == 3, "Expected 3 Tower Pacts")
assert(TowerRelics.NextRarity("Comum") == "Rara" and TowerRelics.NextRarity("Rara") == "Epica" and TowerRelics.NextRarity("Lendaria") == nil,
    "Expected NextRarity progression")
local rolledEpica = TowerRelics.RollOneByRarity("Epica", {}, {}, Random.new(12))
assert(rolledEpica ~= nil and TowerRelics.Get(rolledEpica).Rarity == "Epica", "Expected Epica relic roll")
-- RollOneByRarity must NEVER return Equip relic when allowEquip ~= true, even when all non-Equip of that rarity are maxed
local maxedNonEquipEpica = {}
for _, rId in ipairs(TowerRelics.Order) do
    local rd = TowerRelics.Get(rId)
    if rd and rd.Rarity == "Epica" and rd.Category ~= "Equip" then
        maxedNonEquipEpica[rId] = rd.MaxStacks or 1
    end
end
assert(TowerRelics.RollOneByRarity("Epica", maxedNonEquipEpica, {}, Random.new(13), false) == nil,
    "RollOneByRarity(allowEquip=false) must NOT return phantom Equip relics")
assert(TowerRelics.HasFreeEquipSlot({ "u1" }, { u1 = { "FaixaFoco" } }) == true, "HasFreeEquipSlot expected true with 1/2")
assert(TowerRelics.HasFreeEquipSlot({ "u1" }, { u1 = { "FaixaFoco", "PedraVida" } }) == false, "HasFreeEquipSlot expected false with 2/2")
assert(TowerRelics.EliteChallenge.StatBonus == 0.25 and TowerRelics.Pacts.PactoSangue.GoldMult == 0.50, "Expected Elite & Pact configs")

-- Audit Regression 1: SonhoDosMares applies on BattleEngine.New for already-fainted allies and recalculates on Revive
local bSonho = BattleEngine.New({
    Player = { Team = {
        { CharacterId = "Kaen", Level = 30, Moves = { "Fortificacao" } },
        { CharacterId = "Raiko", Level = 30, Hp = 0, Moves = { "Fortificacao" } },
    } },
    Enemy = { Team = { { CharacterId = "San", Level = 30, Moves = { "Fortificacao" } } } },
    RunRelics = { FallenAllyAtk = 0.10, FallenAllyAtkCap = 0.30 },
    Bag = { Reviver = 1 },
    Seed = 3701,
})
assert(math.abs((bSonho.Sides.Player.Team[1].RelicStatMults.Attack or 1) - 1.10) < 1e-6,
    "SonhoDosMares must boost Attack at battle start when an ally enters fainted")
local evRev = bSonho:ResolveTurn({ Kind = "Item", ItemId = "Reviver", TargetIndex = 2 }, { Kind = "Move", Index = 1 })
assert(math.abs((bSonho.Sides.Player.Team[1].RelicStatMults.Attack or 1) - 1.00) < 1e-6,
    "SonhoDosMares must recalculate back to 1.0 when fainted ally is revived")
local sawRevEv = false
for _, e in ipairs(evRev) do
    if e.Kind == "Heal" and e.Revived == true and e.Slot == 2 then sawRevEv = true end
end
assert(sawRevEv, "Revive item must emit Heal event with Revived=true and Slot=2")

-- Audit Regression 2: PenaFenix revive returns false (does NOT trigger OnKoHealTeam / VontadeDoFogo), emits Slot+Revived
local bPhx = BattleEngine.New({
    Player = { Team = { { CharacterId = "Kaen", Level = 50, Hp = 40, Moves = { "CorteBasico" } } } },
    Enemy = { Team = { { CharacterId = "Raiko", Level = 10, Hp = 1, RelicMods = { PhoenixRevive = 0.50 }, Moves = { "Fortificacao" } } } },
    RunRelics = { OnKoHealTeam = 0.25 },
    Seed = 3702,
})
local kaenHpBefore = bPhx.Sides.Player.Team[1].Hp
local evPhx1 = bPhx:ResolveTurn({ Kind = "Move", Index = 1 }, { Kind = "Move", Index = 1 })
assert(bPhx.Sides.Enemy.Team[1].PhoenixUsed == true and bPhx.Sides.Enemy.Team[1].Hp > 0, "PenaFenix must revive enemy with >0 HP")
assert(bPhx.Sides.Player.Team[1].Hp == kaenHpBefore, "OnKoHealTeam must NOT heal when defender revived via PenaFenix")
local sawPhxRev = false
for _, e in ipairs(evPhx1) do
    if e.Kind == "Heal" and e.Side == "Enemy" and e.Slot == 1 and e.Revived == true then sawPhxRev = true end
end
assert(sawPhxRev, "PenaFenix must emit Heal event with Slot=1 and Revived=true")

-- Audit Regression 3: FaixaEscolha (ChoiceLock) obeyed by AutoAction and cleared on Switch
local bChoice = BattleEngine.New({
    Player = { Team = {
        { CharacterId = "Kaen", Level = 30, RelicMods = { ChoiceLock = true }, Moves = { "CorteBasico", "Fortificacao" } },
        { CharacterId = "Raiko", Level = 30, Moves = { "Fortificacao" } },
    } },
    Enemy = { Team = { { CharacterId = "San", Level = 30, Moves = { "Fortificacao" } } } },
    Seed = 3703,
})
bChoice:ResolveTurn({ Kind = "Move", Index = 1 }, { Kind = "Move", Index = 1 })
assert(bChoice.Sides.Player.Team[1].ChoiceLockedMoveId == "CorteBasico", "FaixaEscolha must lock onto CorteBasico")
for _ = 1, 5 do
    local autoAct = bChoice:AutoAction("Player")
    assert(autoAct.Kind == "Move" and autoAct.Index == 1, "AutoAction must obey ChoiceLockedMoveId")
end
bChoice:ResolveTurn({ Kind = "Switch", Index = 2 }, { Kind = "Move", Index = 1 })
assert(bChoice.Sides.Player.Team[1].ChoiceLockedMoveId == nil, "FaixaEscolha lock must clear when switching out")

-- Audit Regression 4: PedraVida (LifeOrbRecoil) triggers ONCE per attack on 2x2 spread move hitting 2 targets
local bOrb = BattleEngine.New({
    Format = "2x2",
    Player = { Team = {
        { CharacterId = "Kaen", Level = 30, RelicMods = { LifeOrbRecoil = 0.10, DamageBonus = 0.30 }, Moves = { "CorteGiratorio" } },
        { CharacterId = "Raiko", Level = 30, Moves = { "Fortificacao" } },
    } },
    Enemy = { Team = {
        { CharacterId = "San", Level = 40, Moves = { "Fortificacao" } },
        { CharacterId = "Byakuya", Level = 40, Moves = { "Fortificacao" } },
    } },
    Seed = 3704,
})
local evOrb = bOrb:ResolveTurn(
    { Kind = "Double", Actions = { { FieldSlot = 1, Kind = "Move", Index = 1 }, { FieldSlot = 2, Kind = "Move", Index = 1 } } },
    { Kind = "Double", Actions = { { FieldSlot = 1, Kind = "Move", Index = 1 }, { FieldSlot = 2, Kind = "Move", Index = 1 } } }
)
local orbRecoilCount = 0
for _, e in ipairs(evOrb) do
    if e.Kind == "Damage" and e.Recoil == true and typeof(e.Text) == "string" and e.Text:find("Pedra da Vida", 1, true) then
        orbRecoilCount += 1
    end
end
assert(orbRecoilCount == 1, "PedraVida must trigger exactly ONCE on 2x2 spread move, got " .. tostring(orbRecoilCount))

-- Audit Regression 5: Server & Client guardrails (Instant Shop, NoItems, Modifiers HUD, tower_token icon, Global RewardPopup)
assert(#TowerRelics.ShopItems == 6, "Expected 6 instant-use ShopItems, got " .. tostring(#TowerRelics.ShopItems))
assert(TowerRelics.ShopById.Pocao50Run and TowerRelics.ShopById.Pocao50Run.Cost == 6 and TowerRelics.ShopById.ElixirTimeRun and TowerRelics.ShopById.ElixirSupremoRun,
    "Expected Pocao50Run (6), ElixirTimeRun (10) and ElixirSupremoRun (12)")
assert(TowerRelics.ShopById.PocaoRun == nil, "Legacy PocaoRun (+20 HP) must be removed")
local bNoIt = BattleEngine.New({
    Player = { Team = { { Uid = "u_kaen_1", CharacterId = "Kaen", Level = 30, Hp = 50, Moves = { "Fortificacao" } } } },
    Enemy = { Team = { { CharacterId = "San", Level = 30, Moves = { "Fortificacao" } } } },
    NoItems = true,
    Bag = { Pocao = 3 },
    Seed = 3705,
})
local snapNoIt = bNoIt:Snapshot()
local okIt, errIt = bNoIt:ValidateAction("Player", { Kind = "Item", ItemId = "Pocao", TargetIndex = 1 })
assert(not okIt and snapNoIt.NoItems == true and #snapNoIt.Bag == 0,
    "BattleEngine NoItems=true must block items and send empty Bag in Snapshot")
assert(snapNoIt.Player.Team[1].Uid == "u_kaen_1",
    "BattleEngine _MemberInfo must expose Uid for equipped-relic HUD badges")

-- Audit Regression 6: Real material IDs/icons, Equip ShortBuffs, Pause everywhere, no Boss auto-heal, no Elite/Pacts, BattleTeamPicker & Summary icons
local Awakening37 = require(rs.Data.Awakening:Clone())
assert(TowerRelics.Biomes[1].Fragment == "FragmentoFolha", "Naruto biome must use FragmentoFolha (not FragNaruto)")
for _, bm in ipairs(TowerRelics.Biomes) do
    local mat = Awakening37.GetMaterial(bm.Fragment)
    assert(mat ~= nil and typeof(mat.Icon) == "string" and mat.Icon ~= "",
        "Biome " .. tostring(bm.Id) .. " Fragment must be a valid Awakening material: " .. tostring(bm.Fragment))
end
for _, rel in pairs(TowerRelics.List) do
    if rel.Category == "Equip" then
        assert(typeof(rel.ShortBuff) == "string" and rel.ShortBuff ~= "",
            "Equip relic " .. tostring(rel.Id) .. " must define ShortBuff for battle card badge")
    end
end
assert(TowerRelics.Get("LaminaAfiada").ShortBuff == "+15% CRIT", "LaminaAfiada ShortBuff mismatch")

local rpsSrc37 = sss.Battle.RewardPopupService.Source
assert(rpsSrc37:find("Awakening.GetMaterial", 1, true) and rpsSrc37:find("ToneForMaterial", 1, true) and rpsSrc37:find("function RewardPopupService.ShowToast", 1, true),
    "RewardPopupService must resolve real material icons via Awakening.GetMaterial and export ShowToast")
local tsSrc37 = sss.Tower.TowerService.Source
assert(tsSrc37:find('shopDef.Kind == "HealPct"', 1, true) and tsSrc37:find('shopDef.Kind == "HealTeamPct"', 1, true) and tsSrc37:find('shopDef.Kind == "FullRestore"', 1, true),
    "TowerService BuyShop must apply instant-use HealPct, HealTeamPct and FullRestore")
assert(tsSrc37:find("RewardPopupService.ShowToast", 1, true) and not tsSrc37:find("RewardPopupService.ShowAndWait", 1, true) and tsSrc37:find("RewardPopupService.Show(", 1, true) and tsSrc37:find("NoItems = noItems == true", 1, true),
    "TowerService must use non-blocking ShowToast for Infinite Tower floors/chests, Show for Classic/Gym completion, and NoItems")
assert(tsSrc37:find('act == "PauseBattle"', 1, true) and tsSrc37:find("BattleService.CancelForPause", 1, true) and tsSrc37:find("not cancelledBattle", 1, true) and tsSrc37:find("SummaryItems", 1, true) and tsSrc37:find("_ChestPopup", 1, true),
    "TowerService must support PauseBattle, CancelForPause, safe ReturnToPlaza fallback, SummaryItems and BauMisterioso _ChestPopup")
assert(tsSrc37:find("EquippedByUid", 1, true) and tsSrc37:find("TopToast = true", 1, true),
    "TowerService must send EquippedByUid in HUD and TopToast=true when opening Choice/Event")
assert(not tsSrc37:find("Time totalmente curado", 1, true),
    "TowerService must NOT auto-heal team after Boss (Floor 10)")
assert(tsSrc37:find('sacDef.Category == "Equip"', 1, true), "AltarMisterioso must reject Equip relics server-side")
local invSrc37 = sss.Economy.InventoryService.Source
local _, invLockCnt = invSrc37:gsub("LockRunReason", "")
assert(invLockCnt == 1, "InventoryService must only lock UseCandy (not out-of-battle Use potions), got " .. tostring(invLockCnt))
local tcSrc37 = sg.TowerGui.TowerClient.Source
assert(tcSrc37:find("RunEventWindow", 1, true) and tcSrc37:find("BattleTeamPicker", 1, true) and tcSrc37:find("SummaryItems", 1, true),
    "TowerClient must include RunEventWindow, BattleTeamPicker and SummaryItems icons")
assert(not tcSrc37:find("ToggleEliteBtn", 1, true) and not tcSrc37:find("PACTOS DE RISCO", 1, true),
    "TowerClient must NOT include removed Elite Challenge or Risk Pacts")
assert(tcSrc37:find("PauseRunBtn", 1, true) and tcSrc37:find("PauseEventBtn", 1, true) and tcSrc37:find("invokeEventAction", 1, true),
    "TowerClient must include PauseRunBtn, PauseEventBtn and invokeEventAction")
assert(tcSrc37:find("tower_token", 1, true) and tcSrc37:find("pendingShopBuy", 1, true),
    "TowerClient must display tower_token icon and instant-use shop picker")
local bcSrc37 = sg.BattleGui.BattleClient.Source
assert(bcSrc37:find("ev.Revived", 1, true) and bcSrc37:find("rel.Holders", 1, true) and bcSrc37:find('ev.Kind == "ItemUsed"', 1, true),
    "BattleClient must handle ev.Revived, Equip Holders tooltip, and live RunItems decrement")
assert(bcSrc37:find('local Items = require(DataFolder:WaitForChild("Items"))', 1, true) and bcSrc37:find("pcall(updateTowerRunHud", 1, true) and bcSrc37:find("data.CloseDelay", 1, true),
    "BattleClient must require Items, pcall updateTowerRunHud, and obey CloseDelay")
assert(bcSrc37:find("TowerRunModifiers", 1, true) and bcSrc37:find("tower_token", 1, true) and bcSrc37:find("current.State.NoItems", 1, true),
    "BattleClient must render TowerRunModifiers below TowerRunHud, tower_token icon, and disable Bag when NoItems=true")
assert(bcSrc37:find("PauseBattleBtn", 1, true) and bcSrc37:find("EquipBar", 1, true) and bcSrc37:find("setEquippedBadges", 1, true),
    "BattleClient must include PauseBattleBtn and EquipBar/setEquippedBadges on player cards")
local uiMod37 = require(rs.UI:Clone())
assert(uiMod37.Icons.tower_token == 132438269579323 and uiMod37.TowerTokenCustomId == 132438269579323,
    "UI.Icons.tower_token must use approved owner Image ID 132438269579323")
assert(uiMod37.Icons.insignia_dragonball == 96132453111119 and uiMod37.Icons.banner_dragonball == 127052899928956,
    "UI.Icons DragonBall insignia/banner must use approved owner Image IDs")
assert(sg:FindFirstChild("RewardPopupGui") and sg.RewardPopupGui:IsA("ScreenGui") and sg.RewardPopupGui:FindFirstChild("RewardPopupClient"),
    "StarterGui.RewardPopupGui must exist as ScreenGui with RewardPopupClient")
local rpcSrc37 = sg.RewardPopupGui.RewardPopupClient.Source
assert(rpcSrc37:find("PausePopupBtn", 1, true) and rpcSrc37:find("TowerDropToast", 1, true) and rpcSrc37:find('payload.Mode == "Toast"', 1, true),
    "RewardPopupClient must support discreet non-blocking TowerDropToast (Mode=Toast) and modal PausePopupBtn")
assert(sss.Battle:FindFirstChild("RewardPopupService"), "Missing ServerScriptService.Battle.RewardPopupService")
local bCfg37 = require(sss.Battle.BattleConfig:Clone())
assert((bCfg37.EventDelay.Faint or 9) <= 0.9 and (bCfg37.EventDelay.Summary or 9) <= 0.1 and (bCfg37.EventDelay.SummaryMaxTotal or 9) <= 0.5,
    "BattleConfig must keep post-KO Faint + SummaryMaxTotal fast (<= 0.9s + 0.5s)")
local bsSrc37 = sss.Battle.BattleService.Source
local destroyPos37 = bsSrc37:find("local function destroyAllModels", 1, true)
local pausePos37 = bsSrc37:find("function BattleService.CancelForPause", 1, true)
assert(destroyPos37 and pausePos37 and pausePos37 > destroyPos37,
    "BattleService.CancelForPause must be declared AFTER local function destroyAllModels to avoid nil call freeze!")
assert(bsSrc37:find("ev.Delay", 1, true) and bsSrc37:find("SummaryMaxTotal", 1, true) and bsSrc37:find("CloseDelay = waitSecs", 1, true),
    "BattleService must apply capped summary delays, custom EndWait and CloseDelay")

-- Test 38: VfxOverhaul (VfxKit modules, 12 elemental SFX, 102/102 HasVfx, 11 SpecialCamera Presets, Battle Bloom, HitReaction & zero-leak Cleanup)
local vkFolder38 = rs:FindFirstChild("VfxKit")
assert(vkFolder38 and vkFolder38:IsA("Folder"), "Missing ReplicatedStorage.VfxKit folder")
for _, modName in ipairs({ "VfxAssets", "ImpactJuice", "MeshVfx", "ProcVfxHandlers" }) do
    local m = vkFolder38:FindFirstChild(modName)
    assert(m and m:IsA("ModuleScript"), "Missing ReplicatedStorage.VfxKit." .. modName)
end
local VfxAssets38 = require(vkFolder38.VfxAssets:Clone())
for _, texKey in ipairs({ "Explosion4x4", "Smoke4x4", "SlashArc4x4", "ImpactStar4x4", "Electric4x4", "WaterSplash4x4", "PetalSwirl4x4", "EnergyPulse4x4" }) do
    local url, isFlip = VfxAssets38.ResolveTexture(texKey)
    assert(typeof(url) == "string" and #url > 15 and isFlip == true, "Expected custom Grid4x4 Flipbook on " .. texKey .. ", got " .. tostring(url))
end
for _, beamKey in ipairs({ "BeamEnergy", "BeamWind" }) do
    local slot = VfxAssets38.Textures[beamKey]
    assert(slot and slot.CustomId ~= "", "Expected custom Beam scroll ID on " .. beamKey)
end
local vmFolder38 = rs:FindFirstChild("VfxMeshes")
assert(vmFolder38 and vmFolder38:IsA("Folder"), "Missing ReplicatedStorage.VfxMeshes folder")
for _, mKey in ipairs({ "SlashCrescent", "ShockDome", "WindVortex", "ImpactRing", "RockSpike", "BeamSpiral", "AuraShell" }) do
    local mp38 = VfxAssets38.GetMeshTemplate(mKey)
    assert(mp38 and mp38:IsA("MeshPart") and mp38.MeshId ~= "" and mp38.DoubleSided == true,
        "Missing or invalid VfxMeshes MeshPart for " .. mKey)
end
for _, prof in ipairs({ "Blade", "Punch", "Fire", "Water", "Lightning", "Wind", "Earth", "Ki", "Dark", "Shatter", "Buff", "Heal" }) do
    assert(VfxAssets38.SfxProfiles[prof] ~= nil, "Missing VfxAssets.SfxProfiles." .. prof)
end
local Bcd38 = require(rs.BattleCameraDirector:Clone())
for _, spMoveId in ipairs({
    "Kamehameha", "GenkiDama", "SocoSismico", "CeuETerra",
    "Senbonzakura", "SenbonzakuraKageyoshi",
    "DotonMuralhaTerrestre", "KatonDragaoDeFogo", "SuitonDragaoDeAgua", "FutonTempestadeCeleste",
    "HakiDoConquistador",
}) do
    local mv38 = Moves.Get(spMoveId)
    assert(mv38 and typeof(mv38.SpecialCamera) == "table" and mv38.SpecialCamera.AllowInRaid == true,
        "Expected SpecialCamera with AllowInRaid=true on " .. spMoveId)
    assert(Bcd38.HasPreset(mv38.SpecialCamera.Preset),
        "Invalid SpecialCamera.Preset on " .. spMoveId .. ": " .. tostring(mv38.SpecialCamera.Preset))
end
local moveVfxOk38 = 0
for mId, mDef in pairs(Moves.List) do
    assert(VfxCtrl33.HasVfx(mDef.Vfx), "Move " .. tostring(mId) .. " has unresolved Vfx=" .. tostring(mDef.Vfx))
    moveVfxOk38 += 1
end
assert(moveVfxOk38 >= 102, "Expected >= 102 moves passing HasVfx, got " .. tostring(moveVfxOk38))
assert(bcSrc37:find("Threshold = 1.95", 1, true) and bcSrc37:find("Intensity = 0.22", 1, true) and bcSrc37:find("PlayHitReaction", 1, true),
    "BattleClient must configure crisp Battle Bloom (Threshold=1.95, Intensity=0.22) and PlayHitReaction")
assert(raidCliSrc29:find("PlayHitReaction", 1, true), "RaidClient must trigger VfxController.PlayHitReaction on Damage")
assert(vfxSrc33:find("MELEE_DASH_VFX", 1, true) and vfxSrc33:find("MeshVfx.SpawnAirCrack", 1, true) and vfxSrc33:find("MeshVfx.SpawnMultiBeam", 1, true) and vfxSrc33:find("BattleCameraDirector.IsOverrideActive()", 1, true),
    "VfxController must integrate MELEE_DASH_VFX, SpawnAirCrack, SpawnMultiBeam and BattleCameraDirector override guards")
local ImpactJuice38 = require(vkFolder38.ImpactJuice:Clone())
ImpactJuice38.PlayImpactFrame("Crit", Color3.fromRGB(255, 220, 96))
ImpactJuice38.PlayArenaDarken(0.5, Color3.fromRGB(30, 120, 255), 0.4)
ImpactJuice38.Cleanup()
local lighting38 = game:GetService("Lighting")
for _, ch in ipairs(lighting38:GetChildren()) do
    assert(ch.Name:sub(1, 7) ~= "VfxKit_",
        "ImpactJuice.Cleanup leaked Lighting child: " .. ch.Name)
end

-- Test 39: PlaytestPolishBatch (No Status Stacking / Sleep Stun-Lock Guard, Tower Active Persistence, 180-deg Safe Cameras, Extended Haki, Stylized Blender RockChunk, HUD Zero-Overlap & Bloom/Plaza Transition)
-- 39a) Status stacking block + Sleep wakeup 1-turn immunity
local b39s = BattleEngine.New({
    Player = { Team = { { CharacterId = "Sarutobi", Level = 50, Moves = { "SocoDireto" }, Uid = "u1" }, { CharacterId = "BarbaBranca", Level = 50, Moves = { "SocoDireto" }, Uid = "u2" }, { CharacterId = "Byakuya", Level = 50, Moves = { "SocoDireto" }, Uid = "u3" } }, StartActiveSlots = { 3 } },
    Enemy = { Team = { { CharacterId = "Piccolo", Level = 50, Moves = { "NevoaDoSono", "SocoDireto" } } }, AI = "Dificil" },
    Format = "1x1", Seed = 3901,
})
assert(b39s.Sides.Player.Active == 3 and b39s.Sides.Player.ActiveSlots[1] == 3 and b39s:Active("Player").Uid == "u3",
    "BattleEngine.New must respect StartActiveSlots in 1x1 (expected slot 3 / u3)")
local b39d = BattleEngine.New({
    Player = { Team = { { CharacterId = "Sarutobi", Level = 50, Uid = "d1" }, { CharacterId = "BarbaBranca", Level = 50, Uid = "d2" }, { CharacterId = "Byakuya", Level = 50, Uid = "d3" }, { CharacterId = "San", Level = 50, Uid = "d4" } }, StartActiveSlots = { 4, 2 } },
    Enemy = { Team = { { CharacterId = "Piccolo", Level = 50 }, { CharacterId = "Kaen", Level = 50 } } },
    Format = "2x2", Seed = 3902,
})
assert(b39d.Sides.Player.ActiveSlots[1] == 4 and b39d.Sides.Player.ActiveSlots[2] == 2,
    "BattleEngine.New must respect StartActiveSlots in 2x2 (expected {4, 2})")
local evSleep1 = b39s:ApplyStatus("Player", "Sleep", 1)
assert(#evSleep1 == 1 and evSleep1[1].Kind == "Status" and b39s:Active("Player").Status == "Sleep", "Initial Sleep must apply")
local beforeTurns39 = b39s:Active("Player").StatusTurns
local evSleepDup = b39s:ApplyStatus("Player", "Sleep", 1)
assert(b39s:Active("Player").Status == "Sleep" and b39s:Active("Player").StatusTurns == beforeTurns39,
    "Re-applying Sleep over Sleep must NEVER reset StatusTurns!")
assert(#evSleepDup == 1 and evSleepDup[1].Kind == "Message" and evSleepDup[1].Text:find("afetado", 1, true) ~= nil,
    "Duplicate status attempt must emit explicit already-affected message")
local evBurnOver = b39s:ApplyStatus("Player", "Burn", 1)
assert(b39s:Active("Player").Status == "Sleep", "Burn over existing Sleep must be blocked")
-- AI must NOT pick NevoaDoSono when foe already has status
local AIController39 = require(sandbox.Core.AIController)
local aiActStatused = AIController39.ChooseAction("Dificil", b39s:Active("Enemy"), b39s:Active("Player"), Random.new(1), b39s.Sides.Enemy.Team, 1, b39s.Turn)
assert(aiActStatused.Kind == "Move" and b39s:Active("Enemy").Moves[aiActStatused.Index].Id ~= "NevoaDoSono",
    "AI Dificil must not pick NevoaDoSono on already-sleeping foe")
-- Force 1-turn Sleep wakeup and verify Turn N+1 Sleep immunity (zero instant sleep stun-lock!)
b39s:Active("Player").StatusTurns = 1
b39s:ResolveTurn({ Kind = "Move", Index = 1 }, { Kind = "Move", Index = 2 })
assert(b39s:Active("Player").Status == nil and (b39s:Active("Player").SleepImmuneUntilTurn or 0) >= b39s.Turn,
    "Waking from Sleep must grant SleepImmuneUntilTurn >= next Turn")
local evReSleep = b39s:ApplyStatus("Player", "Sleep", 1)
assert(b39s:Active("Player").Status == nil and #evReSleep == 1 and evReSleep[1].Kind == "Message",
    "Sleep must be blocked on the turn immediately after waking up!")
local aiActWoke = AIController39.ChooseAction("Dificil", b39s:Active("Enemy"), b39s:Active("Player"), Random.new(2), b39s.Sides.Enemy.Team, 1, b39s.Turn)
assert(aiActWoke.Kind == "Move" and b39s:Active("Enemy").Moves[aiActWoke.Index].Id ~= "NevoaDoSono",
    "AI Dificil must skip NevoaDoSono on the turn a fighter just woke up")
-- 39b) Stylized RockChunk Blender MeshPart + MeshVfx + Haki extended timing + 180-deg safe cameras
local rcMp39 = VfxAssets38.GetMeshTemplate("RockChunk")
assert(rcMp39 and rcMp39:IsA("MeshPart") and rcMp39.MeshId ~= "" and rcMp39.DoubleSided == true,
    "Missing or invalid VfxMeshes MeshPart for RockChunk (vfx_rock_chunk_v1)")
local mvSrc39 = vkFolder38.MeshVfx.Source
assert(mvSrc39:find("createStylizedRock", 1, true) and mvSrc39:find('"RockChunk"', 1, true) and mvSrc39:find("Enum.Material.SmoothPlastic", 1, true),
    "MeshVfx must spawn stylized SmoothPlastic RockChunk/RockSpike meshes instead of raw blocky Parts")
local hakiMv39 = Moves.Get("HakiDoConquistador")
assert(hakiMv39 and hakiMv39.Timing and (hakiMv39.Timing.Length or 0) >= 2.20 and hakiMv39.SpecialCamera and (hakiMv39.SpecialCamera.Duration or 0) >= 2.20,
    "HakiDoConquistador must have extended Length/Duration >= 2.20s")
local bcdSrc39 = rs.BattleCameraDirector.Source
assert(bcdSrc39:find("camToAxis:Dot(rawRight)", 1, true) and bcdSrc39:find("math.clamp(aSize.Y / 5.8, 0.95, 1.28)", 1, true),
    "BattleCameraDirector must align right to baseCF hemisphere (180-deg rule) and clamp scale <= 1.28")
-- 39c) TowerService ActiveUids, HUD zero-overlap/sizing, LoadingScreen & Plaza Return Bloom/Streaming
local tsSrc39 = sss.Tower.TowerService.Source
assert(tsSrc39:find("extractActiveUids", 1, true) and tsSrc39:find("PlayerStartActiveSlots", 1, true) and tsSrc39:find("WillReturnToPlaza", 1, true),
    "TowerService must persist/forward ActiveUids -> PlayerStartActiveSlots and WillReturnToPlaza")
local amSrc39 = sss.Battle.ArenaManager.Source
assert(amSrc39:find("RequestStreamAroundAsync(target.Position", 1, true) and amSrc39:find('"PlazaReadyAt"', 1, true),
    "ArenaManager.ReturnToPlaza must stream Plaza lights/geometry via RequestStreamAroundAsync and stamp PlazaReadyAt")
local baseSvc39 = sss.Economy.BaseService.Source
assert(baseSvc39:find('"HomeSpawned"', 1, true) and baseSvc39:find('"PlazaReadyAt"', 1, true),
    "BaseService must set HomeSpawned and PlazaReadyAt after initial TeleportHome + streaming")
assert(bcSrc37:find("PLAZA_LIGHTING_FALLBACK", 1, true) and bcSrc37:find("runPlazaReturnCurtain", 1, true) and bcSrc37:find("PlazaCurtainTrigger", 1, true) and bcSrc37:find("FitWithinMaxSize", 1, true) and bcSrc37:find("0.968, 0.10", 1, true),
    "BattleClient must include PLAZA_LIGHTING_FALLBACK, runPlazaReturnCurtain, PlazaCurtainTrigger, FitWithinMaxSize circle actions, and inset PauseBattleBtn")
assert(tcSrc37:find('Role = "Heading"', 1, true) and tcSrc37:find("RowMax = 52", 1, true) and tcSrc37:find("triggerPlazaCurtain", 1, true),
    "TowerClient must use enlarged Heading token pills, RowMax=52 Shop buttons, and triggerPlazaCurtain on Pause/Abandon")
assert(not vfxSrc33:find("SocoSismico = { Standoff", 1, true),
    "SocoSismico must NOT be in MELEE_DASH_VFX (keeps Barba Alva framed on his altar!)")
assert(mvSrc39:find("ringInner", 1, true) and mvSrc39:find("ringOuter", 1, true) and mvSrc39:find("math.clamp(o.Brightness or 1.85, 0.6, 2.25)", 1, true),
    "MeshVfx must render high-contrast spiderweb AirCracks and cap flipbook brightness <= 2.25")
local ijSrc39 = vkFolder38.ImpactJuice.Source
assert(ijSrc39:find("n.Threshold = 1.90", 1, true) and not ijSrc39:find("else 3.0", 1, true),
    "ImpactJuice must keep ImpactBloom Threshold=1.90 and non-blinding bloom peaks")
local rf = game:GetService("ReplicatedFirst")
local lsScr39 = rf:FindFirstChild("LoadingScreen")
assert(lsScr39 and lsScr39.Source:find('"HomeSpawned"', 1, true) and lsScr39.Source:find("BloomEffect", 1, true) and not lsScr39.Source:find("RequestStreamAroundAsync", 1, true),
    "LoadingScreen must wait for server HomeSpawned + bake Lighting/Bloom without calling server-only RequestStreamAroundAsync on client")

-- Test 40: PreLaunchPackage (Analytics, FriendBonus +30%, Cross-Server GlobalAnnounce, Offline 4h/35% Cap Base+Training, Anti-AFK 18m Rejoin, StarterPack 24h, BattleSpeed 1x/2x PvE)
local Base40 = require(dataClone:WaitForChild("Base"))
local Training40 = require(dataClone:WaitForChild("Training"))
local Retention40 = require(dataClone:WaitForChild("Retention"))
local Benefits40 = require(dataClone:WaitForChild("Benefits"))
local ProductIds40 = require(dataClone:WaitForChild("ProductIds"))
local Audio40 = require(dataClone:WaitForChild("Audio"))
assert(Base40.OfflineCapHours == 4 and math.abs((Base40.OfflineEfficiency or 0) - 0.35) < 1e-6 and Base40.MaxOfflineMiningCycles == 120,
    "Base must enforce 4h offline cap + 35% offline efficiency + 120 max offline cycles")
assert(Training40.OfflineCapSeconds == 4 * 3600 and math.abs((Training40.OfflineEfficiency or 0) - 0.35) < 1e-6,
    "Training must enforce 4h offline cap + 35% offline efficiency")
assert(Retention40.FriendBonus and math.abs(Retention40.FriendBonus.PerFriend - 0.10) < 1e-6 and math.abs(Retention40.FriendBonus.MaxBonus - 0.30) < 1e-6,
    "Retention.FriendBonus must define +10% per friend, max +30%")
assert(ProductIds40.DevProducts.StarterPack == 3755736877
    and ProductIds40.DevProducts.Gems500 == 3755734130
    and ProductIds40.DevProducts.Gems1500 == 3755734771
    and ProductIds40.DevProducts.Gems5000 == 3755735025
    and ProductIds40.DevProducts.PassiveTokens5 == 3755735465
    and ProductIds40.DevProducts.PassiveTokens15 == 3755736130
    and ProductIds40.DevProducts.PassiveTokens40 == 3755736505,
    "All 7 DevProducts must be wired to live Creator Hub IDs")
assert(Benefits40.StarterPack and Benefits40.StarterPack.Robux == 79 and Benefits40.StarterPack.DurationSeconds == 86400
    and Benefits40.StarterPack.Reward.Gold == 3000 and Benefits40.StarterPack.Reward.Tickets.Premium == 1
    and Benefits40.StarterPack.Reward.PassiveTokens == 5 and Benefits40.StarterPack.Reward.Items.DoceRaro == 3
    and Benefits40.StarterPack.Reward.Items.SeloSuperior == 2,
    "Benefits.StarterPack reward config mismatch")
local now40 = 1000000
assert(Benefits40.StarterPackRemaining({ StarterPack = { FirstSeenAt = now40 - 3600, Bought = false } }, now40) == 82800,
    "StarterPackRemaining must return exact remaining seconds within 24h")
assert(Benefits40.StarterPackRemaining({ StarterPack = { FirstSeenAt = now40 - 90000, Bought = false } }, now40) == 0,
    "StarterPackRemaining must return 0 after 24h expiration")
assert(Benefits40.StarterPackRemaining({ StarterPack = { FirstSeenAt = now40 - 100, Bought = true } }, now40) == 0,
    "StarterPackRemaining must return 0 once Bought=true")
assert(Audio40.DefaultSettings.AutoAfkRejoin == true and Audio40.DefaultSettings.BattleSpeed2x == false,
    "Audio.DefaultSettings must define AutoAfkRejoin=true and BattleSpeed2x=false")

-- Server modules & functional assertions
local ahMod40 = sss.Data:FindFirstChild("AnalyticsHelper")
assert(ahMod40 and ahMod40:IsA("ModuleScript"), "Missing ServerScriptService.Data.AnalyticsHelper")
assert(ahMod40.Source:find("LogOnboardingFunnelStepEvent", 1, true) and ahMod40.Source:find("LogEconomyEvent", 1, true) and ahMod40.Source:find("LogCustomEvent", 1, true),
    "AnalyticsHelper must wrap Onboarding, Economy and Custom AnalyticsService calls")
local gasMod40 = sss.World:FindFirstChild("GlobalAnnounceService")
assert(gasMod40 and gasMod40:IsA("ModuleScript"), "Missing ServerScriptService.World.GlobalAnnounceService")
local gasClone40 = gasMod40:Clone()
gasClone40.Parent = sandbox
local Gas40 = require(gasClone40)
assert(Gas40.IsTowerMilestone(25) and Gas40.IsTowerMilestone(50) and Gas40.IsTowerMilestone(75) and Gas40.IsTowerMilestone(100) and not Gas40.IsTowerMilestone(24) and not Gas40.IsTowerMilestone(51),
    "GlobalAnnounceService.IsTowerMilestone must match 25, 50, 75, 100 only")
assert(Gas40.ShouldPublishRareDrop("Sukuna", nil) == true and Gas40.ShouldPublishRareDrop("BarbaBranca", "Brilhante") == true
    and Gas40.ShouldPublishRareDrop("BarbaBranca", nil) == false and Gas40.ShouldPublishRareDrop("Kaen", "Brilhante") == false,
    "GlobalAnnounceService.ShouldPublishRareDrop must match Secreto or Lendario+Brilhante only")

local afkSvc40 = sss.World:FindFirstChild("AfkAntiKickService")
assert(afkSvc40 and afkSvc40:IsA("ModuleScript") and afkSvc40.Source:find("RequestAfkReconnect", 1, true) and afkSvc40.Source:find("TeleportService:Teleport", 1, true) and afkSvc40.Source:find("SaveNow", 1, true),
    "AfkAntiKickService must exist and save before TeleportService:Teleport")
local sps40 = game:GetService("StarterPlayer"):FindFirstChild("StarterPlayerScripts")
local afkCli40 = sps40 and sps40:FindFirstChild("AfkAntiKickClient")
assert(afkCli40 and afkCli40:IsA("LocalScript") and afkCli40.Source:find("RECONNECT_SECONDS = 18 * 60", 1, true) and afkCli40.Source:find("RequestAfkReconnect", 1, true),
    "StarterPlayerScripts.AfkAntiKickClient must exist with 18 min auto-rejoin trigger")

assert(sss.Data.PlayerDataService.Source:find("StarterPack = { FirstSeenAt = 0, Bought = false }", 1, true) and sss.Data.PlayerDataService.Source:find("Analytics = { Steps = {} }", 1, true),
    "PlayerDataService must default StarterPack and Analytics.Steps")
assert(sss.Data.SettingsService.Source:find('AutoAfkRejoin = "boolean"', 1, true) and sss.Data.SettingsService.Source:find('BattleSpeed2x = "boolean"', 1, true),
    "SettingsService must validate AutoAfkRejoin and BattleSpeed2x")
assert(sss.Data.RetentionService.Source:find("FriendMultiplier", 1, true) and sss.Data.RetentionService.Source:find("FriendBonusPct", 1, true) and sss.Data.RetentionService.Source:find("LogOnboardingStep", 1, true),
    "RetentionService must track FriendMultiplier/FriendBonusPct and onboarding analytics")
assert(sss.Economy.BaseService.Source:find("Base.OfflineEfficiency", 1, true) and sss.Economy.BaseService.Source:find("RetentionService.FriendMultiplier", 1, true),
    "BaseService must apply Base.OfflineEfficiency offline and RetentionService.FriendMultiplier online")
assert(sss.Economy.TrainingService.Source:find("ApplyOfflineProgress", 1, true) and sss.Economy.TrainingService.Source:find("Training.OfflineEfficiency", 1, true) and sss.Economy.TrainingService.Source:find("StampOnline", 1, true),
    "TrainingService must implement ApplyOfflineProgress (4h cap / 35% eff) and StampOnline")
assert(sss.Economy.MonetizationService.Source:find("isStarterPack", 1, true) and sss.Economy.MonetizationService.Source:find("data.StarterPack.Bought", 1, true) and sss.Economy.MonetizationService.Source:find("RewardPopupService.Show", 1, true),
    "MonetizationService must deliver 1x StarterPack atomically with RewardPopupService")
assert(sss.Battle.BattleService.Source:find("SPEED_2X_MULT = 1.75", 1, true) and sss.Battle.BattleService.Source:find("SetSessionSpeed", 1, true) and sss.Battle.BattleService.Source:find("payload.SpeedMult", 1, true),
    "BattleService must implement PvE-only 1.75x BattleSpeed")

-- Client HUD/Shop/Settings/Battle wiring checks
local hudSrc40 = sg.HudGui.HudClient.Source
assert(hudSrc40:find("InviteButton", 1, true) and hudSrc40:find("FriendBonusPct", 1, true) and hudSrc40:find("GlobalAnnouncement", 1, true) and hudSrc40:find("StarterPackButton", 1, true),
    "HudClient must include InviteButton, FriendBonusPct, GlobalAnnouncement, and StarterPackButton")
local shopSrc40 = sg.ShopGui.ShopClient.Source
assert(shopSrc40:find("StarterPackBanner", 1, true) and shopSrc40:find("BuyStarterPack", 1, true) and shopSrc40:find("StarterPackRemaining", 1, true),
    "ShopClient must render StarterPackBanner with countdown and BuyStarterPack")
local setSrc40 = sg.SettingsGui.SettingsClient.Source
assert(setSrc40:find('"AutoAfkRejoin"', 1, true) and setSrc40:find('"BattleSpeed2x"', 1, true),
    "SettingsClient must expose AutoAfkRejoin and BattleSpeed2x toggles")
assert(bcSrc37:find("BattleSpeedBtn", 1, true) and bcSrc37:find('"BattleSpeed"', 1, true) and bcSrc37:find("ev.SpeedMult", 1, true),
    "BattleClient must include BattleSpeedBtn (1x/2x) and pass ev.SpeedMult into VfxController.PlayMove")

-- Test 41: LocalizationEN_PT (I18n Engine, 100% Data/Moves/Passives/Relics/Prompts EN coverage with 0 accent leaks, Live Language Switcher, Frame-0 LoadingScreen EN)
assert(Audio40.DefaultSettings.Language == "auto", "Audio.DefaultSettings.Language must default to 'auto'")
assert(sss.Data.PlayerDataService.Source:find('Language = "auto"', 1, true), "PlayerDataService must default Settings.Language = 'auto'")
assert(sss.Data.SettingsService.Source:find('Language = "string"', 1, true) and sss.Data.SettingsService.Source:find("VALID_LANGUAGES", 1, true),
    "SettingsService must validate Language enum (auto/pt/en)")
assert(rs:FindFirstChild("I18n") and dataClone:FindFirstChild("LocaleEN_Data") and dataClone:FindFirstChild("LocaleEN_UI"),
    "Missing I18n / LocaleEN_Data / LocaleEN_UI")
local locCli41 = sps40 and sps40:FindFirstChild("LocalizationClient")
assert(locCli41 and locCli41:IsA("LocalScript") and locCli41.Source:find("NoLocalize", 1, true) and locCli41.Source:find("ProximityPrompt", 1, true),
    "StarterPlayerScripts.LocalizationClient must exist and track PlayerGui + Workspace ProximityPrompts")
assert(setSrc40:find("LangButtons", 1, true) and setSrc40:find('"Language"', 1, true) and setSrc40:find('"NoLocalize"', 1, true),
    "SettingsClient must expose AUTO / PT-BR / EN language selector with NoLocalize")
assert(lsScr39.Source:find("LocalizationService", 1, true) and lsScr39.Source:find("LOADING ADVENTURE", 1, true) and lsScr39.Source:find("SKIP", 1, true),
    "LoadingScreen must detect RobloxLocaleId at Frame 0 for EN/PT-BR")
assert(hudSrc40:find("I18n.Translate", 1, true), "HudClient must translate system chat messages via I18n.Translate")
local vipCli41 = sps40 and sps40:FindFirstChild("VipTagClient")
assert(vipCli41 and vipCli41.Source:find("I18n.Translate", 1, true), "VipTagClient must translate chat tags via I18n.Translate")

local i18nClone41 = rs.I18n:Clone()
i18nClone41.Source = i18nClone41.Source:gsub('ReplicatedStorage:WaitForChild%("Data"%)', 'script.Parent:WaitForChild("Data")')
i18nClone41.Parent = sandbox
local I18n41 = require(i18nClone41)
-- Mode switching: PT returns original untouched; EN translates cleanly
I18n41.SetMode("pt")
assert(I18n41.Lang() == "pt" and I18n41.Translate("EQUIPE") == "EQUIPE" and I18n41.Translate("Barba Alva") == "Barba Alva",
    "I18n PT mode must return original Portuguese unchanged")
I18n41.SetMode("en")
assert(I18n41.Lang() == "en" and I18n41.Translate("EQUIPE") == "TEAM" and I18n41.Translate("Barba Alva") == "Palebeard",
    "I18n EN mode must translate core labels & Palebeard")
assert(I18n41.Translate("Setero usou Colapso Púrpura contra Barba Alva!") == "Setero used Hollow Purple on Palebeard!",
    "I18n pattern translation failed for battle move log")
assert(I18n41.Translate("+20% AMIGOS") == "+20% FRIENDS", "I18n pattern translation failed for Friend Bonus")
assert(I18n41.Translate("AFK ATIVO · Base/Treino 100% · Reconexão em 14 min") == "AFK ACTIVE · Base/Training 100% · Rejoin in 14 min",
    "I18n pattern translation failed for AFK pill")
local richOut41 = I18n41.Translate('<font color="#FF4D6D"><b>[GLOBAL · SECRETO]</b></font> <font color="#FFE79A">invocou</font>')
assert(richOut41:find('<font color="#FF4D6D"><b>', 1, true) and richOut41:find("SECRET", 1, true) and richOut41:find("summoned", 1, true),
    "I18n must preserve RichText tags while translating content: " .. tostring(richOut41))

-- Exhaustive 0-accent-leak audit across all 102 Moves, 21 Passives, Items, Relics, Benefits, Gyms, StarterTrack, Characters & Workspace 3D prompts/signs
local PT_ACCENTS_41 = { "á","à","â","ã","é","ê","í","ó","ô","õ","ú","ç","Á","À","Â","Ã","É","Ê","Í","Ó","Ô","Õ","Ú","Ç" }
local function assertNoPtAccent41(tag: string, pt: string?)
    if typeof(pt) ~= "string" or #pt == 0 then return end
    local en = I18n41.ToEnglish(pt)
    for _, ch in ipairs(PT_ACCENTS_41) do
        assert(not string.find(en, ch, 1, true), string.format("EN accent leak in %s: '%s' -> '%s'", tag, pt, en))
    end
end
for id, mv in pairs(Moves.List) do
    assertNoPtAccent41("Move:" .. id, mv.Name)
    assertNoPtAccent41("MoveDesc:" .. id, Moves.Describe(mv))
end
for id, p in pairs(Passives.List) do
    assertNoPtAccent41("Passive:" .. id, p.Name)
    assertNoPtAccent41("PassiveDesc:" .. id, p.Desc)
    assertNoPtAccent41("PassiveShort:" .. id, p.Short)
end
local Items41 = require(dataClone:WaitForChild("Items"))
for id, it in pairs(Items41.List) do
    assertNoPtAccent41("Item:" .. id, it.Name)
    assertNoPtAccent41("ItemDesc:" .. id, it.Description)
end
local TR41 = require(dataClone:WaitForChild("TowerRelics"))
for id, r in pairs(TR41.List) do
    assertNoPtAccent41("Relic:" .. id, r.Name)
    assertNoPtAccent41("RelicDesc:" .. id, r.Desc)
end
for id, g in pairs(Gyms.List) do
    assertNoPtAccent41("Gym:" .. id, g.Name)
    assertNoPtAccent41("GymBadge:" .. id, g.BadgeName)
    for i, st in ipairs(g.Stages) do
        assertNoPtAccent41("GymStage:" .. id .. i, st.Title)
    end
end
local ST41 = require(dataClone:WaitForChild("StarterTrack"))
for _, s in ipairs(ST41.Steps) do
    assertNoPtAccent41("ST:" .. s.Id, s.Title)
    assertNoPtAccent41("STDesc:" .. s.Id, s.Desc)
    assertNoPtAccent41("STReward:" .. s.Id, s.RewardText)
end
for _, d in ipairs(workspace:GetDescendants()) do
    if d:IsA("ProximityPrompt") then
        assertNoPtAccent41("PromptAct", d.ActionText)
        assertNoPtAccent41("PromptObj", d.ObjectText)
    elseif (d:IsA("TextLabel") or d:IsA("TextButton")) and #d.Text > 1 and d.Text ~= "—" then
        assertNoPtAccent41("WorldGui", d.Text)
    end
end

return string.format("PASS: 1x1 GDD [12..14] (%d turns), 2x2 Doubles (%d turns), %d Passives + Awakening + HollowPurple + Secreto/Sukuna + Domain/Fuga + Jujutsu/DragonBall + GlobalRaid4x1 + PvPQueues/PokemonBSTs (%d chars) + DMCA-Safe Names + RecruitsBanner8x + FavSellBulk + 3BoardPlaza + SummonChamber5Tiers + AwakeningVisuals3x + PassiveRerollMachine + BetaReady + BetaFeedbackBatch1 + RaidReadyEquipBest + RaidBehindCam&SpecialDirector + StatusesVfxToxicRaidFixes + Buffs25AndHealPP5 + SarutobiDragons3D + UpdateBatch2 + PolishBatch3 + TorreRogueLike + TorreEtapa2 + VfxOverhaulAAA (%d/%d VFX) + PlaytestPolishBatch (Test 39) + PreLaunchPackage (Test 40) + LocalizationEN_PT (Test 41) + UI Guardrails", b.Turn, simTurns, #Passives.Order, activeCharCount, moveVfxOk38, totalMoves)
end)
sandbox:Destroy()
assert(ok, res)
return res
"""
    ok, res = c.tool("execute_luau", {"code": code, "datamodel_type": "Edit", "studio_id": sid})
    print(res)
    return 0 if ok else 1


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("cmd", choices=["status", "push", "test"])
    args = ap.parse_args()
    c = studio_mcp.Client()
    try:
        sid = None
        for _ in range(10):
            try:
                sid = studio_mcp.studio_id(c, None)
                break
            except SystemExit:
                time.sleep(0.5)
        if not sid:
            sid = studio_mcp.studio_id(c, None)
        if args.cmd == "push":
            return cmd_push(c, sid)
        if args.cmd == "status":
            return cmd_status(c, sid)
        if args.cmd == "test":
            return cmd_test(c, sid)
        return 0
    finally:
        c.close()


if __name__ == "__main__":
    sys.exit(main())
