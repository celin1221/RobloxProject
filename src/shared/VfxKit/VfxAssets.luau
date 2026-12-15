--!strict
--[[
	ReplicatedStorage/VfxKit/VfxAssets.luau
	Catalogo central de Flipbooks 4x4, texturas de Beam em scroll, Meshes 3D esculpidos no Blender
	(ReplicatedStorage/VfxMeshes) e banco de SFX multicamadas por elemento/classe.

	Todos os slots possuem fallback 100% verificado no Place (zero falhas de permissao).
	Quando o dono do Universo subir os PNGs/FBXs de Blender/Vfx/, basta preencher CustomId
	(ou importar em ReplicatedStorage/VfxMeshes) para ativar automaticamente sem alterar codigo.
]]

local Debris = game:GetService("Debris")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local SoundService = game:GetService("SoundService")

local VfxAssets = {}

export type TextureSlot = {
	CustomId: string,
	Fallback: string,
	Grid: number, -- 4 = Grid4x4 quando CustomId estiver preenchido; 1 = textura simples
}

VfxAssets.Textures = {
	Explosion4x4 = {
		CustomId = "rbxassetid://117814752325150",
		Fallback = "rbxassetid://79477996185324", -- Flame verificado
		Grid = 4,
	},
	Smoke4x4 = {
		CustomId = "rbxassetid://122982669959373",
		Fallback = "rbxassetid://82305102124278", -- Puff verificado
		Grid = 4,
	},
	SlashArc4x4 = {
		CustomId = "rbxassetid://87823325959409",
		Fallback = "rbxassetid://122479098668481", -- Streak verificado
		Grid = 4,
	},
	ImpactStar4x4 = {
		CustomId = "rbxassetid://135525746366309",
		Fallback = "rbxassetid://77032248103074", -- Star verificado
		Grid = 4,
	},
	Electric4x4 = {
		CustomId = "rbxassetid://106867130830962",
		Fallback = "rbxassetid://78119176408303", -- Bolt verificado
		Grid = 4,
	},
	WaterSplash4x4 = {
		CustomId = "rbxassetid://120422946199783",
		Fallback = "rbxassetid://83043634785289", -- Shock verificado
		Grid = 4,
	},
	PetalSwirl4x4 = {
		CustomId = "rbxassetid://97836890757763",
		Fallback = "rbxassetid://134973377891827", -- Leaves verificado
		Grid = 4,
	},
	EnergyPulse4x4 = {
		CustomId = "rbxassetid://79068443710510",
		Fallback = "rbxassetid://136971071117749", -- Ring verificado
		Grid = 4,
	},
	BeamEnergy = {
		CustomId = "rbxassetid://74120649061313",
		Fallback = "rbxassetid://115075243133786", -- Trail verificado
		Grid = 1,
	},
	BeamWind = {
		CustomId = "rbxassetid://111242865335424",
		Fallback = "rbxassetid://122479098668481", -- Streak verificado
		Grid = 1,
	},
	SoftGlow = {
		CustomId = "",
		Fallback = "rbxassetid://83184852649242",
		Grid = 1,
	},
	Spark = {
		CustomId = "",
		Fallback = "rbxassetid://111340920948521",
		Grid = 1,
	},
	Glint = {
		CustomId = "",
		Fallback = "rbxassetid://105042923162509",
		Grid = 1,
	},
	Gather = {
		CustomId = "",
		Fallback = "rbxassetid://115073640656853",
		Grid = 1,
	},
	Diamond = {
		CustomId = "",
		Fallback = "rbxassetid://105200043049019",
		Grid = 1,
	},
} :: { [string]: TextureSlot }

function VfxAssets.ResolveTexture(key: string): (string, boolean)
	local slot = VfxAssets.Textures[key]
	if not slot then
		return "rbxassetid://83184852649242", false
	end
	if slot.CustomId ~= "" then
		return slot.CustomId, slot.Grid == 4
	end
	return slot.Fallback, false
end

-- Meshes 3D organicos esculpidos no Blender (importados em ReplicatedStorage/VfxMeshes)
VfxAssets.MeshNames = {
	SlashCrescent = "vfx_slash_crescent_v1",
	ShockDome = "vfx_shock_dome_v1",
	WindVortex = "vfx_wind_vortex_v1",
	ImpactRing = "vfx_impact_ring_v1",
	RockSpike = "vfx_rock_spike_v1",
	RockChunk = "vfx_rock_chunk_v1",
	BeamSpiral = "vfx_beam_spiral_v1",
	AuraShell = "vfx_aura_shell_v1",
}

function VfxAssets.GetMeshTemplate(meshKey: string): BasePart?
	local folder = ReplicatedStorage:FindFirstChild("VfxMeshes")
	if not folder then
		return nil
	end
	local name = VfxAssets.MeshNames[meshKey] or meshKey
	local found = folder:FindFirstChild(name) or folder:FindFirstChild(meshKey)
	if found then
		if found:IsA("BasePart") then
			return found
		elseif found:IsA("Model") then
			local mp = found:FindFirstChildWhichIsA("MeshPart", true) or found:FindFirstChildWhichIsA("BasePart", true)
			if mp and mp:IsA("BasePart") then
				return mp
			end
		end
	end
	return nil
end

--------------------------------------------------------------------
-- Banco de SFX Multicamadas por Elemento/Classe (100% IDs verificados no Place)
--------------------------------------------------------------------
local BASE_SFX = {
	Charge = "rbxassetid://6456542119",
	ChargeKi = "rbxassetid://3406813517",
	Whoosh = "rbxassetid://126546670067885",
	WhooshHeavy = "rbxassetid://92846408037360",
	Hit = "rbxassetid://98753363372264",
	HitHeavy = "rbxassetid://99881515803650",
	Chime = "rbxassetid://9126073001",
}

export type SfxLayer = {
	Id: string,
	Vol: number,
	Pitch: number,
	Delay: number?,
	Low: number?,
	Mid: number?,
	High: number?,
	Distort: number?,
	Reverb: boolean?,
}

-- Perfis acusticos distintos (EQ + Distortion + Layering) para cada elemento/classe
local SFX_PROFILES: { [string]: { [string]: { SfxLayer } } } = {
	Blade = {
		Charge = { { Id = BASE_SFX.Charge, Vol = 0.34, Pitch = 1.48, High = 6, Low = -10 } },
		Release = {
			{ Id = BASE_SFX.Whoosh, Vol = 0.50, Pitch = 1.42, High = 8, Low = -12 },
			{ Id = BASE_SFX.Hit, Vol = 0.22, Pitch = 1.85, Delay = 0.03, High = 10, Low = -18 },
		},
		Impact = {
			{ Id = BASE_SFX.Hit, Vol = 0.54, Pitch = 1.32, High = 7, Low = -6 },
			{ Id = BASE_SFX.Whoosh, Vol = 0.28, Pitch = 1.75, Delay = 0.02, High = 9, Low = -14 },
		},
	},
	Punch = {
		Charge = { { Id = BASE_SFX.Charge, Vol = 0.34, Pitch = 0.92, Low = 4 } },
		Release = { { Id = BASE_SFX.Whoosh, Vol = 0.48, Pitch = 1.08, Low = 3 } },
		Impact = {
			{ Id = BASE_SFX.Hit, Vol = 0.58, Pitch = 0.95, Low = 6, Mid = 2 },
			{ Id = BASE_SFX.HitHeavy, Vol = 0.34, Pitch = 0.78, Delay = 0.015, Low = 10, High = -12 },
		},
	},
	Fire = {
		Charge = { { Id = BASE_SFX.ChargeKi, Vol = 0.42, Pitch = 0.96, Low = 4, Mid = 3 } },
		Release = {
			{ Id = BASE_SFX.WhooshHeavy, Vol = 0.54, Pitch = 1.12, Low = 5, Distort = 0.18 },
			{ Id = BASE_SFX.Whoosh, Vol = 0.32, Pitch = 1.45, Delay = 0.04, High = 5 },
		},
		Impact = {
			{ Id = BASE_SFX.HitHeavy, Vol = 0.62, Pitch = 0.92, Low = 8, Distort = 0.22, Reverb = true },
			{ Id = BASE_SFX.WhooshHeavy, Vol = 0.30, Pitch = 0.80, Delay = 0.04, Low = 6, High = -8 },
		},
	},
	Water = {
		Charge = { { Id = BASE_SFX.Charge, Vol = 0.38, Pitch = 1.24, Mid = 4, High = 4, Reverb = true } },
		Release = { { Id = BASE_SFX.WhooshHeavy, Vol = 0.50, Pitch = 1.28, Mid = 5, High = 4, Reverb = true } },
		Impact = {
			{ Id = BASE_SFX.HitHeavy, Vol = 0.52, Pitch = 1.22, Low = 4, Mid = 3, Reverb = true },
			{ Id = BASE_SFX.Whoosh, Vol = 0.34, Pitch = 1.50, Delay = 0.03, High = 7 },
		},
	},
	Lightning = {
		Charge = { { Id = BASE_SFX.ChargeKi, Vol = 0.40, Pitch = 1.52, High = 9, Low = -10, Distort = 0.32 } },
		Release = {
			{ Id = BASE_SFX.Hit, Vol = 0.42, Pitch = 1.78, High = 10, Low = -14, Distort = 0.42 },
			{ Id = BASE_SFX.Whoosh, Vol = 0.38, Pitch = 1.60, Delay = 0.03, High = 8, Distort = 0.28 },
		},
		Impact = {
			{ Id = BASE_SFX.HitHeavy, Vol = 0.58, Pitch = 1.42, High = 9, Distort = 0.38 },
			{ Id = BASE_SFX.Hit, Vol = 0.40, Pitch = 1.92, Delay = 0.04, High = 10, Low = -16, Distort = 0.45 },
		},
	},
	Wind = {
		Charge = { { Id = BASE_SFX.ChargeKi, Vol = 0.38, Pitch = 1.38, High = 6, Low = -10 } },
		Release = {
			{ Id = BASE_SFX.WhooshHeavy, Vol = 0.54, Pitch = 1.36, Mid = 4, High = 8, Low = -10 },
			{ Id = BASE_SFX.Whoosh, Vol = 0.36, Pitch = 1.68, Delay = 0.05, High = 9, Low = -14 },
		},
		Impact = {
			{ Id = BASE_SFX.Hit, Vol = 0.50, Pitch = 1.26, High = 6, Reverb = true },
			{ Id = BASE_SFX.WhooshHeavy, Vol = 0.36, Pitch = 1.48, Delay = 0.03, High = 8, Low = -10 },
		},
	},
	Earth = {
		Charge = { { Id = BASE_SFX.ChargeKi, Vol = 0.46, Pitch = 0.68, Low = 10, High = -10 } },
		Release = { { Id = BASE_SFX.WhooshHeavy, Vol = 0.58, Pitch = 0.68, Low = 10, Mid = 2, High = -10 } },
		Impact = {
			{ Id = BASE_SFX.HitHeavy, Vol = 0.70, Pitch = 0.68, Low = 10, Distort = 0.20, Reverb = true },
			{ Id = BASE_SFX.Hit, Vol = 0.42, Pitch = 0.58, Delay = 0.05, Low = 10, High = -14 },
		},
	},
	Ki = {
		Charge = { { Id = BASE_SFX.ChargeKi, Vol = 0.48, Pitch = 1.12, Mid = 3, High = 4, Reverb = true } },
		Release = {
			{ Id = BASE_SFX.WhooshHeavy, Vol = 0.60, Pitch = 1.06, Low = 6, High = 4, Reverb = true },
			{ Id = BASE_SFX.ChargeKi, Vol = 0.34, Pitch = 1.32, Delay = 0.02, High = 6 },
		},
		Impact = {
			{ Id = BASE_SFX.HitHeavy, Vol = 0.68, Pitch = 0.96, Low = 8, High = 4, Reverb = true },
			{ Id = BASE_SFX.Hit, Vol = 0.42, Pitch = 1.28, Delay = 0.03, High = 6 },
		},
	},
	Dark = {
		Charge = { { Id = BASE_SFX.ChargeKi, Vol = 0.46, Pitch = 0.74, Low = 8, High = -8, Reverb = true } },
		Release = { { Id = BASE_SFX.WhooshHeavy, Vol = 0.54, Pitch = 0.78, Low = 8, Distort = 0.25, Reverb = true } },
		Impact = {
			{ Id = BASE_SFX.HitHeavy, Vol = 0.64, Pitch = 0.72, Low = 10, Distort = 0.28, Reverb = true },
			{ Id = BASE_SFX.Charge, Vol = 0.28, Pitch = 0.60, Delay = 0.04, Low = 8 },
		},
	},
	Shatter = {
		Charge = { { Id = BASE_SFX.Charge, Vol = 0.50, Pitch = 0.76, Low = 9, Reverb = true } },
		Release = {
			{ Id = BASE_SFX.HitHeavy, Vol = 0.56, Pitch = 1.55, High = 10, Distort = 0.36 },
			{ Id = BASE_SFX.WhooshHeavy, Vol = 0.64, Pitch = 0.66, Delay = 0.02, Low = 10, Reverb = true },
		},
		Impact = {
			{ Id = BASE_SFX.HitHeavy, Vol = 0.76, Pitch = 0.64, Low = 10, Distort = 0.25, Reverb = true },
			{ Id = BASE_SFX.Hit, Vol = 0.52, Pitch = 1.65, Delay = 0.015, High = 10, Distort = 0.32 },
		},
	},
	Buff = {
		Charge = { { Id = BASE_SFX.ChargeKi, Vol = 0.38, Pitch = 1.22, High = 4, Reverb = true } },
		Release = {
			{ Id = BASE_SFX.Whoosh, Vol = 0.42, Pitch = 1.30, High = 5, Reverb = true },
			{ Id = BASE_SFX.Chime, Vol = 0.28, Pitch = 1.15, Delay = 0.03 },
		},
		Impact = { { Id = BASE_SFX.Chime, Vol = 0.40, Pitch = 1.25 } },
	},
	Heal = {
		Charge = { { Id = BASE_SFX.Charge, Vol = 0.32, Pitch = 1.35, High = 6, Low = -10 } },
		Release = { { Id = BASE_SFX.Chime, Vol = 0.44, Pitch = 1.10, Reverb = true } },
		Impact = { { Id = BASE_SFX.Chime, Vol = 0.48, Pitch = 1.32, Reverb = true } },
	},
}

local function spawnLayerSound(parent: Instance, layer: SfxLayer, volMult: number, pitchMult: number)
	local s = Instance.new("Sound")
	s.SoundId = layer.Id
	s.Volume = math.clamp(layer.Vol * volMult, 0.05, 1.2)
	s.PlaybackSpeed = math.clamp(layer.Pitch * pitchMult * (0.97 + math.random() * 0.06), 0.35, 2.5)
	s.RollOffMaxDistance = 220
	s.RollOffMinDistance = 16
	local grp = SoundService:FindFirstChild("Efeitos")
	if grp and grp:IsA("SoundGroup") then
		s.SoundGroup = grp
	end
	if layer.Low or layer.Mid or layer.High then
		local eq = Instance.new("EqualizerSoundEffect")
		eq.LowGain = layer.Low or 0
		eq.MidGain = layer.Mid or 0
		eq.HighGain = layer.High or 0
		eq.Parent = s
	end
	if layer.Distort and layer.Distort > 0 then
		local dist = Instance.new("DistortionSoundEffect")
		dist.Level = math.clamp(layer.Distort, 0, 0.75)
		dist.Parent = s
	end
	if layer.Reverb then
		local rev = Instance.new("ReverbSoundEffect")
		rev.WetLevel = -6
		rev.DecayTime = 1.1
		rev.Parent = s
	end
	s.Parent = parent
	s:Play()
	Debris:AddItem(s, 3.2)
end

function VfxAssets.PlayElementalSfx(parent: Instance?, group: string, phase: string, volMult: number?, pitchMult: number?)
	if not parent or not parent.Parent then
		return
	end
	local prof = SFX_PROFILES[group] or SFX_PROFILES.Punch
	local layers = prof[phase] or prof.Impact
	if not layers then
		return
	end
	local vm = volMult or 1.0
	local pm = pitchMult or 1.0
	for _, layer in ipairs(layers) do
		local d = layer.Delay or 0
		if d > 0.001 then
			task.delay(d, function()
				if parent.Parent then
					spawnLayerSound(parent, layer, vm, pm)
				end
			end)
		else
			spawnLayerSound(parent, layer, vm, pm)
		end
	end
end

-- Deduz o grupo acustico mais adequado a partir da cor/estilo do golpe procedural
function VfxAssets.InferSfxGroup(vfxName: string, moveId: string?, cfg: any): string
	if cfg and typeof(cfg.sfx) == "string" then
		return cfg.sfx
	end
	local id = string.lower(tostring(moveId or ""))
	if id:find("relamp") or id:find("raio") or id:find("descarga") or id:find("estatica") or id:find("trovao") then
		return "Lightning"
	elseif id:find("chama") or id:find("fogo") or id:find("brasa") or id:find("flam") or id:find("queim") then
		return "Fire"
	elseif id:find("agua") or id:find("mare") or id:find("jato") or id:find("gelo") or id:find("nevasca") then
		return "Water"
	elseif id:find("vento") or id:find("vendaval") or id:find("furacao") or id:find("tempestade") or id:find("brisa") then
		return "Wind"
	elseif id:find("terrem") or id:find("pedra") or id:find("rocha") or id:find("sism") or id:find("terra") or id:find("impacto") then
		return "Earth"
	elseif id:find("sombra") or id:find("treva") or id:find("mald") or id:find("venen") or id:find("toxic") or id:find("medo") then
		return "Dark"
	elseif id:find("cura") or id:find("recup") or id:find("regener") then
		return "Heal"
	end
	if vfxName == "GenSlash" or vfxName == "CorteBasico" or vfxName == "CorteCruzado" or vfxName == "CorteMurakumo" then
		return "Blade"
	elseif vfxName == "GenMelee" or vfxName == "ComboMarcial" or vfxName == "Arranhao" then
		return "Punch"
	elseif vfxName == "GenGroundWave" or vfxName == "GenHazard" then
		return "Earth"
	elseif vfxName == "GenWind" then
		return "Wind"
	elseif vfxName == "GenSkyStrike" then
		return "Lightning"
	elseif vfxName == "GenProjectile" or vfxName == "GenVolley" then
		return "Ki"
	elseif vfxName == "GenHex" then
		return "Dark"
	elseif vfxName == "GenHeal" then
		return "Heal"
	elseif vfxName == "GenBuff" or vfxName == "GenShield" then
		return "Buff"
	end
	return "Punch"
end

VfxAssets.SfxProfiles = SFX_PROFILES

return VfxAssets
