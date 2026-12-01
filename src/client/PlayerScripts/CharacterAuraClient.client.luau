--!strict
--[[
	CharacterAuraClient (cliente) - anima e gerencia auras de personagens (tag "CharacterAura") estilo Anime Dice:
	  - Gira aneis de chao, fitas 3D helicoidais, orbes orbitais (Satoru Gojo) e halos traseiros (Barba Branca / Gojo)
	    via AuraWeld.C0, preservando escala (ex.: variante Gigante 1.5x) e offset Y.
	  - Pulso organico de brilho na AuraLight, nos aneis do chao e no contorno AnimeOutline3D.
	  - Harmoniza cores com variantes especiais (Ouro, Esmeralda, Rubi, Diamante, ArcoIris).
	  - Respeita a configuracao "Auras dos personagens" (ClientSettings.Current.CharacterAuras / PlayerGui:GetAttribute("CharacterAuras")).
	  - Culling por distancia (MAX_DIST) para manter FPS alto no mapa.
	Totalmente isolado em pcall: cosmeticos nunca podem interromper o gameplay.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local CollectionService = game:GetService("CollectionService")

local ClientSettings = require(ReplicatedStorage:WaitForChild("ClientSettings"))
ClientSettings.start()
local AwakeningVfx = require(ReplicatedStorage:WaitForChild("AwakeningVfx"))

local player = Players.LocalPlayer
local TAG = "CharacterAura"
local MAX_DIST = 190
local PULSE_HZ = 1.15 -- abaixo de 3 Hz (seguro contra fotossensibilidade)

local VARIANT_TINTS: { [string]: { Primary: Color3, Accent: Color3 } } = {
	Prata = { Primary = Color3.fromRGB(220, 232, 248), Accent = Color3.fromRGB(140, 210, 255) },
	Ouro = { Primary = Color3.fromRGB(255, 224, 72), Accent = Color3.fromRGB(255, 246, 175) },
	Esmeralda = { Primary = Color3.fromRGB(64, 242, 138), Accent = Color3.fromRGB(155, 255, 210) },
	Rubi = { Primary = Color3.fromRGB(255, 58, 92), Accent = Color3.fromRGB(255, 168, 96) },
	Diamante = { Primary = Color3.fromRGB(160, 238, 255), Accent = Color3.fromRGB(235, 250, 255) },
}

type Spinner = {
	part: BasePart,
	weld: Weld?,
	speed: number,
	axis: string, -- "Y" | "Z"
	basePos: Vector3,
	baseRot: CFrame,
	bobAmp: number,
	angle: number,
}

type RingGuiEntry = {
	gui: SurfaceGui,
	img: ImageLabel?,
	baseBr: number,
	isOuter: boolean,
}

type AuraEntry = {
	folder: Instance,
	model: Model?,
	root: BasePart?,
	spinners: { Spinner },
	light: PointLight?,
	baseLightBr: number,
	ringGuis: { RingGuiEntry },
	outline: Highlight?,
	baseOutlineT: number,
	fxToggle: { Instance },
	visibleParts: { BasePart },
	culled: boolean,
	seed: number,
	lastVariant: string?,
	descConn: RBXScriptConnection?,
	refreshQueued: boolean,
}

local entries: { [Instance]: AuraEntry } = {}

local function aurasEnabled(): boolean
	local pg = player and player:FindFirstChildOfClass("PlayerGui")
	local attr = pg and pg:GetAttribute("CharacterAuras")
	if attr ~= nil then
		return attr ~= false
	end
	return ClientSettings.Current.CharacterAuras ~= false
end

local function setFxEnabled(entry: AuraEntry, on: boolean)
	if entry.culled == (not on) then
		return
	end
	entry.culled = not on
	for _, d in ipairs(entry.fxToggle) do
		if d.Parent then
			if
				d:IsA("ParticleEmitter")
				or d:IsA("Beam")
				or d:IsA("Trail")
				or d:IsA("PointLight")
				or d:IsA("SurfaceGui")
				or d:IsA("BillboardGui")
			then
				(d :: any).Enabled = on
			end
		end
	end
	for _, p in ipairs(entry.visibleParts) do
		if p.Parent then
			p.LocalTransparencyModifier = if on then 0 else 1
		end
	end
	if entry.outline and entry.outline.Parent then
		entry.outline.Enabled = on
	end
end

local function applyVariantTint(entry: AuraEntry, variant: string?, t: number)
	if not variant or variant == "Brilhante" or variant == "Gigante" then
		return
	end
	local prim: Color3? = nil
	local acc: Color3? = nil
	if variant == "ArcoIris" then
		local h = (t * 0.22 + entry.seed * 0.01) % 1
		prim = Color3.fromHSV(h, 0.78, 1)
		acc = Color3.fromHSV((h + 0.18) % 1, 0.72, 1)
	else
		local v = VARIANT_TINTS[variant]
		if v then
			prim = v.Primary
			acc = v.Accent
		end
	end
	if not prim or not acc then
		return
	end
	if entry.light and entry.light.Parent then
		entry.light.Color = prim
	end
	if entry.outline and entry.outline.Parent then
		entry.outline.OutlineColor = prim
		entry.outline.FillColor = prim
	end
	for _, r in ipairs(entry.ringGuis) do
		if r.img and r.img.Parent then
			r.img.ImageColor3 = if r.isOuter then prim else acc
		end
	end
end

local function populateEntry(entry: AuraEntry)
	local folder = entry.folder
	if not folder.Parent or not folder:IsDescendantOf(workspace) then
		return
	end
	local model = entry.model or folder:FindFirstAncestorOfClass("Model")
	entry.model = model
	if not entry.root or not entry.root.Parent then
		entry.root = model and (model.PrimaryPart or model:FindFirstChild("HumanoidRootPart") :: BasePart?) or nil
	end

	local existingSpinners: { [BasePart]: Spinner } = {}
	for _, sp in ipairs(entry.spinners) do
		existingSpinners[sp.part] = sp
	end
	local existingFx: { [Instance]: boolean } = {}
	for _, inst in ipairs(entry.fxToggle) do
		existingFx[inst] = true
	end
	local existingVis: { [BasePart]: boolean } = {}
	for _, p in ipairs(entry.visibleParts) do
		existingVis[p] = true
	end
	local existingGuis: { [SurfaceGui]: boolean } = {}
	for _, rg in ipairs(entry.ringGuis) do
		existingGuis[rg.gui] = true
	end

	for _, d in ipairs(folder:GetDescendants()) do
		if d:IsA("BasePart") then
			if d.Transparency < 0.99 and not existingVis[d] then
				existingVis[d] = true
				table.insert(entry.visibleParts, d)
			end
			local spd = d:GetAttribute("SpinSpeed")
			if typeof(spd) == "number" and spd ~= 0 then
				local weld = d:FindFirstChild("AuraWeld")
				local w = if weld and weld:IsA("Weld") then weld else nil
				local prev = existingSpinners[d]
				if not prev then
					local basePos = if w then w.C0.Position else d.Position
					local baseRot = if w then (w.C0 - w.C0.Position) else (d.CFrame - d.CFrame.Position)
					local axisAttr = d:GetAttribute("SpinAxis")
					local bobAttr = d:GetAttribute("BobAmp")
					local bobAmp = if typeof(bobAttr) == "number"
						then bobAttr
						elseif d.Name == "RibbonCarrier" then 0.16
						elseif d.Name == "OrbitOrbsCarrier" then 0.14
						else 0
					local sp: Spinner = {
						part = d,
						weld = w,
						speed = spd,
						axis = if typeof(axisAttr) == "string" then axisAttr else "Y",
						basePos = basePos,
						baseRot = baseRot,
						bobAmp = bobAmp,
						angle = 0,
					}
					existingSpinners[d] = sp
					table.insert(entry.spinners, sp)
				elseif not prev.weld and w then
					prev.weld = w
					prev.basePos = w.C0.Position
					prev.baseRot = w.C0 - w.C0.Position
				end
			end
		elseif d:IsA("PointLight") then
			if not entry.light then
				entry.light = d
				entry.baseLightBr = d.Brightness
			end
			if not existingFx[d] then
				existingFx[d] = true
				table.insert(entry.fxToggle, d)
			end
		elseif d:IsA("ParticleEmitter") or d:IsA("Beam") or d:IsA("Trail") or d:IsA("BillboardGui") then
			if not existingFx[d] then
				existingFx[d] = true
				table.insert(entry.fxToggle, d)
			end
		elseif d:IsA("SurfaceGui") then
			if not existingGuis[d] then
				existingGuis[d] = true
				local img = d:FindFirstChildOfClass("ImageLabel")
				table.insert(entry.ringGuis, {
					gui = d,
					img = img,
					baseBr = d.Brightness,
					isOuter = d.Parent ~= nil and (d.Parent.Name:find("Outer") ~= nil or d.Parent.Name == "GroundGlow"),
				})
			end
			if not existingFx[d] then
				existingFx[d] = true
				table.insert(entry.fxToggle, d)
			end
		end
	end

	-- Tambem inclui eventuais emissores extras de aura no corpo do personagem (ex.: BarbaBranca.UpperTorso.YonkoPresence)
	if model then
		local yonko = model:FindFirstChild("YonkoPresence", true)
		if yonko and yonko:IsA("ParticleEmitter") and not yonko:IsDescendantOf(folder) and not existingFx[yonko] then
			existingFx[yonko] = true
			table.insert(entry.fxToggle, yonko)
		end
		if not entry.outline or not entry.outline.Parent then
			local outline = model:FindFirstChild("AnimeOutline3D")
			if outline and outline:IsA("Highlight") then
				entry.outline = outline
				entry.baseOutlineT = outline.OutlineTransparency
			end
		end
	end

	if entry.culled or not aurasEnabled() then
		entry.culled = false
		setFxEnabled(entry, false)
	end
end

local function register(folder: Instance)
	if entries[folder] or not folder:IsDescendantOf(workspace) then
		return
	end
	local model = folder:FindFirstAncestorOfClass("Model")
	local root = model and (model.PrimaryPart or model:FindFirstChild("HumanoidRootPart") :: BasePart?) or nil

	local entry: AuraEntry = {
		folder = folder,
		model = model,
		root = root,
		spinners = {},
		light = nil,
		baseLightBr = 1.6,
		ringGuis = {},
		outline = nil,
		baseOutlineT = 0.62,
		fxToggle = {},
		visibleParts = {},
		culled = false,
		seed = math.random() * 100,
		lastVariant = nil,
		descConn = nil,
		refreshQueued = false,
	}
	entries[folder] = entry
	populateEntry(entry)

	-- Re-escaneia automaticamente se descendentes (AuraWeld, OrbitOrbsCarrier, etc.) terminarem de replicar depois da pasta
	entry.descConn = folder.DescendantAdded:Connect(function()
		if entry.refreshQueued or entries[folder] ~= entry then
			return
		end
		entry.refreshQueued = true
		task.defer(function()
			entry.refreshQueued = false
			if entries[folder] == entry then
				pcall(populateEntry, entry)
			end
		end)
	end)

	-- Aplica o estado inicial ja no cadastro (se o jogador entrou com auras desligadas, desliga na hora)
	if not aurasEnabled() then
		setFxEnabled(entry, false)
	end
end

local pendingAncestry: { [Instance]: RBXScriptConnection } = {}

local function unregister(folder: Instance)
	local entry = entries[folder]
	if entry and entry.descConn then
		entry.descConn:Disconnect()
		entry.descConn = nil
	end
	entries[folder] = nil
	local c = pendingAncestry[folder]
	if c then
		c:Disconnect()
		pendingAncestry[folder] = nil
	end
end

local function trackTagged(folder: Instance)
	if entries[folder] then
		return
	end
	if folder:IsDescendantOf(workspace) then
		pcall(register, folder)
		return
	end
	if pendingAncestry[folder] then
		return
	end
	pendingAncestry[folder] = folder.AncestryChanged:Connect(function()
		if folder:IsDescendantOf(workspace) then
			local c = pendingAncestry[folder]
			if c then
				c:Disconnect()
				pendingAncestry[folder] = nil
			end
			pcall(register, folder)
		end
	end)
end

for _, inst in ipairs(CollectionService:GetTagged(TAG)) do
	trackTagged(inst)
end
CollectionService:GetInstanceAddedSignal(TAG):Connect(trackTagged)
CollectionService:GetInstanceRemovedSignal(TAG):Connect(unregister)

--------------------------------------------------------------------
-- Visuais Exclusivos de Despertar / Passiva Secreta (AwakeningVfx):
--   Naruto -> Manto da Kyuubi com 4 Caudas ondulantes
--   Ichigo -> Meia Mascara Hollow 3D soldada no Head_Mesh + Reiatsu
--   Luffy  -> Hagoromo de Fumaca flutuante em arco ao redor dos ombros
--   Demais -> Aura limpa em particulas puras
-- (Regra permanente: zero discos no chao, zero billboards/stickers, zero cones/cubos rigidos)
--------------------------------------------------------------------
local AWAKENED_MODEL_TAGS = { "PartyFollower", "BaseCharacter", "BattleCharacter" }
type AwakenedTrack = {
	Rig: AwakeningVfx.AwakenedRig?,
	CharId: string?,
	Conns: { RBXScriptConnection },
}
local awakenedTracked: { [Model]: AwakenedTrack } = {}

local function detachAwakenedRig(info: AwakenedTrack)
	if info.Rig then
		pcall(AwakeningVfx.Detach, info.Rig)
		info.Rig = nil
		info.CharId = nil
	end
end

local function clearAwakenedAura(model: Model)
	local info = awakenedTracked[model]
	if info then
		detachAwakenedRig(info)
		for _, c in ipairs(info.Conns) do
			c:Disconnect()
		end
		awakenedTracked[model] = nil
	end
end

local function buildAwakenedAura(model: Model)
	if not model.Parent or not model:IsDescendantOf(workspace) then
		return
	end
	local info = awakenedTracked[model]
	if model:GetAttribute("Awakened") ~= true then
		if info then
			detachAwakenedRig(info)
		end
		return
	end
	local cidAttr = model:GetAttribute("CharacterId")
	local cid = if typeof(cidAttr) == "string" then cidAttr else model.Name
	if info and info.Rig and info.CharId == cid then
		-- Verifica se o rig continua vivo no modelo
		local firstInst = info.Rig.Instances[1]
		if firstInst and firstInst.Parent then
			return
		end
	end
	if info then
		detachAwakenedRig(info)
	else
		info = { Rig = nil, CharId = nil, Conns = {} }
		awakenedTracked[model] = info
	end
	local rig = AwakeningVfx.Attach(model, aurasEnabled())
	if rig then
		info.Rig = rig
		info.CharId = cid
	end
end

local function watchAwakenedModel(inst: Instance)
	if not inst:IsA("Model") or awakenedTracked[inst] then
		return
	end
	local conns: { RBXScriptConnection } = {}
	awakenedTracked[inst] = { Rig = nil, CharId = nil, Conns = conns }
	table.insert(conns, inst:GetAttributeChangedSignal("Awakened"):Connect(function()
		pcall(buildAwakenedAura, inst)
	end))
	table.insert(conns, inst:GetAttributeChangedSignal("CharacterId"):Connect(function()
		pcall(buildAwakenedAura, inst)
	end))
	table.insert(conns, inst:GetAttributeChangedSignal("HiddenLocal"):Connect(function()
		local info = awakenedTracked[inst]
		if info and info.Rig then
			local hidden = inst:GetAttribute("HiddenLocal") == true
			pcall(AwakeningVfx.SetVisibility, info.Rig, aurasEnabled(), hidden)
		end
	end))
	table.insert(conns, inst.ChildAdded:Connect(function()
		local info = awakenedTracked[inst]
		if info and not info.Rig and inst:GetAttribute("Awakened") == true then
			pcall(buildAwakenedAura, inst)
		end
	end))
	table.insert(conns, inst.AncestryChanged:Connect(function()
		if inst:IsDescendantOf(workspace) then
			pcall(buildAwakenedAura, inst)
		else
			clearAwakenedAura(inst)
		end
	end))
	pcall(buildAwakenedAura, inst)
	task.defer(function()
		if awakenedTracked[inst] then
			pcall(buildAwakenedAura, inst)
		end
	end)
end

for _, tagName in ipairs(AWAKENED_MODEL_TAGS) do
	for _, m in ipairs(CollectionService:GetTagged(tagName)) do
		watchAwakenedModel(m)
	end
	CollectionService:GetInstanceAddedSignal(tagName):Connect(watchAwakenedModel)
end

ClientSettings.Changed:Connect(function()
	local on = aurasEnabled()
	for _, entry in pairs(entries) do
		pcall(setFxEnabled, entry, on)
	end
	for model, info in pairs(awakenedTracked) do
		if info.Rig then
			local hidden = model:GetAttribute("HiddenLocal") == true
			pcall(AwakeningVfx.SetVisibility, info.Rig, on, hidden)
		end
	end
end)

local elapsed = 0
RunService.RenderStepped:Connect(function(dt: number)
	elapsed += dt
	local cam = workspace.CurrentCamera
	if not cam then
		return
	end
	local camPos = cam.CFrame.Position
	local globalOn = aurasEnabled()

	for folder, entry in pairs(entries) do
		if not folder.Parent or not folder:IsDescendantOf(workspace) then
			unregister(folder)
			continue
		end

		pcall(function()
			if not globalOn then
				setFxEnabled(entry, false)
				return
			end

			local root = entry.root
			if not root or not root.Parent then
				if entry.model and entry.model.Parent then
					root = entry.model.PrimaryPart or (entry.model:FindFirstChild("HumanoidRootPart") :: BasePart?)
					entry.root = root
				end
			end
			if not root or not root.Parent then
				return
			end

			local hidden = entry.model ~= nil and entry.model:GetAttribute("HiddenLocal") == true
			local dist = (root.Position - camPos).Magnitude
			if hidden or dist > MAX_DIST then
				setFxEnabled(entry, false)
				return
			end
			setFxEnabled(entry, true)

			for _, sp in ipairs(entry.spinners) do
				sp.angle = (sp.angle + sp.speed * dt) % (math.pi * 2)
				local bob = if sp.bobAmp > 0 then math.sin(elapsed * 2.1 + entry.seed) * sp.bobAmp else 0
				local spinCF = if sp.axis == "Z" then CFrame.Angles(0, 0, sp.angle) else CFrame.Angles(0, sp.angle, 0)
				local w = sp.weld
				if w and w.Parent and not sp.part.Anchored then
					local pos = sp.basePos
					w.C0 = CFrame.new(pos.X, pos.Y + bob, pos.Z) * sp.baseRot * spinCF
				elseif sp.part.Parent then
					local p = sp.part.Position
					sp.part.CFrame = CFrame.new(p) * sp.baseRot * spinCF
				end
			end

			local pulse = 0.5 + 0.5 * math.sin(elapsed * math.pi * 2 * PULSE_HZ + entry.seed)
			local flicker = 0.5 + 0.5 * math.noise(elapsed * 2.2, entry.seed)
			local energy = 0.65 * pulse + 0.35 * flicker

			if entry.light and entry.light.Parent then
				entry.light.Brightness = entry.baseLightBr * (0.82 + 0.36 * energy)
			end
			for _, r in ipairs(entry.ringGuis) do
				if r.gui.Parent then
					r.gui.Brightness = r.baseBr * (0.86 + 0.28 * energy)
				end
			end
			if entry.outline and entry.outline.Parent then
				entry.outline.OutlineTransparency = math.clamp(entry.baseOutlineT + 0.10 * (1 - energy), 0, 0.96)
			end

			local variant = entry.model and entry.model:GetAttribute("Variant")
			if typeof(variant) == "string" then
				if variant == "ArcoIris" or variant ~= entry.lastVariant then
					entry.lastVariant = variant
					applyVariantTint(entry, variant, elapsed)
				end
			end
		end)
	end

	-- Atualiza visuais exclusivos de Despertar (4 Caudas da Kyuubi, Hagoromo de Fumaca, Mascara Hollow + Reiatsu)
	for model, info in pairs(awakenedTracked) do
		if not model.Parent or not model:IsDescendantOf(workspace) then
			clearAwakenedAura(model)
			continue
		end
		local rig = info.Rig
		if not rig then
			continue
		end
		pcall(function()
			local root = model.PrimaryPart or (model:FindFirstChild("HumanoidRootPart") :: BasePart?)
			local hidden = model:GetAttribute("HiddenLocal") == true
			local withinDist = true
			if root and root.Parent then
				withinDist = (root.Position - camPos).Magnitude <= MAX_DIST
			end
			AwakeningVfx.SetVisibility(rig, globalOn and withinDist, hidden)
			if globalOn and withinDist and not hidden then
				AwakeningVfx.Update(rig, elapsed)
			end
		end)
	end
end)
