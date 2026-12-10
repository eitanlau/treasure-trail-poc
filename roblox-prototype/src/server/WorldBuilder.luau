-- WorldBuilder: generates the whole island at server start (terrain, lighting, stations, scenery).
-- Building the world from code keeps the place file tiny, diff-able in Git and easy to regenerate.
-- Later, artists can replace any of this with hand-built models without touching game logic.

local Workspace = game:GetService("Workspace")
local Lighting = game:GetService("Lighting")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local CollectionService = game:GetService("CollectionService")

local GameConfig = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("GameConfig"))

local WorldBuilder = {}

local rng = Random.new(20261210) -- fixed seed: same island every time
local worldFolder: Folder = nil
local confettiByStation: { [string]: { ParticleEmitter } } = {}

local SPAWN_POSITION = Vector3.new(-22, 0.5, 0)

---------------------------------------------------------------------
-- Small helpers
---------------------------------------------------------------------

local function part(props: { [string]: any }): BasePart
	local className = props.ClassName or "Part"
	local p = Instance.new(className) :: BasePart
	p.Anchored = true
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Material = Enum.Material.SmoothPlastic
	for key, value in props do
		if key ~= "Parent" and key ~= "ClassName" then
			(p :: any)[key] = value
		end
	end
	p.Parent = props.Parent or worldFolder
	return p
end

local function deco(props: { [string]: any }): BasePart
	-- Decorative part: no collisions, no raycast hits, cheap.
	props.CanCollide = if props.CanCollide == nil then false else props.CanCollide
	props.CanQuery = false
	props.CanTouch = false
	return part(props)
end

local function folder(name: string, parent: Instance): Folder
	local f = Instance.new("Folder")
	f.Name = name
	f.Parent = parent
	return f
end

-- CFrame for a vertical cylinder (Roblox cylinders run along the X axis by default)
local function upright(position: Vector3): CFrame
	return CFrame.new(position) * CFrame.Angles(0, 0, math.rad(90))
end

local function flatDistance(a: Vector3, b: Vector3): number
	return Vector2.new(a.X - b.X, a.Z - b.Z).Magnitude
end

local function distanceToSegment(p: Vector3, a: Vector3, b: Vector3): number
	local ap = Vector2.new(p.X - a.X, p.Z - a.Z)
	local ab = Vector2.new(b.X - a.X, b.Z - a.Z)
	local t = math.clamp(ap:Dot(ab) / ab:Dot(ab), 0, 1)
	return (ap - ab * t).Magnitude
end

local function pathSegments(): { { Vector3 } }
	local segments = {}
	segments[1] = { SPAWN_POSITION, GameConfig.STATIONS[1].position }
	for i = 1, #GameConfig.STATIONS - 1 do
		table.insert(segments, { GameConfig.STATIONS[i].position, GameConfig.STATIONS[i + 1].position })
	end
	return segments
end

---------------------------------------------------------------------
-- Lighting & atmosphere ("good graphics" without any external assets)
---------------------------------------------------------------------

local function setupLighting()
	for _, child in Lighting:GetChildren() do
		if
			child:IsA("Sky")
			or child:IsA("Atmosphere")
			or child:IsA("PostEffect")
		then
			child:Destroy()
		end
	end

	Lighting.ClockTime = 14.5
	Lighting.GeographicLatitude = 35
	Lighting.Brightness = 2.6
	Lighting.Ambient = Color3.fromRGB(95, 95, 115)
	Lighting.OutdoorAmbient = Color3.fromRGB(150, 150, 170)
	Lighting.GlobalShadows = true
	Lighting.ShadowSoftness = 0.25
	Lighting.EnvironmentDiffuseScale = 0.7
	Lighting.EnvironmentSpecularScale = 0.7
	Lighting.ExposureCompensation = 0.1

	local sky = Instance.new("Sky")
	sky.SunAngularSize = 14
	sky.Parent = Lighting

	local atmosphere = Instance.new("Atmosphere")
	atmosphere.Density = 0.28
	atmosphere.Offset = 0.2
	atmosphere.Color = Color3.fromRGB(200, 225, 255)
	atmosphere.Decay = Color3.fromRGB(110, 150, 210)
	atmosphere.Glare = 0.25
	atmosphere.Haze = 1.2
	atmosphere.Parent = Lighting

	local bloom = Instance.new("BloomEffect")
	bloom.Intensity = 0.6
	bloom.Size = 28
	bloom.Threshold = 1.4
	bloom.Parent = Lighting

	local color = Instance.new("ColorCorrectionEffect")
	color.Saturation = 0.22
	color.Contrast = 0.08
	color.Brightness = 0.02
	color.TintColor = Color3.fromRGB(255, 250, 240)
	color.Parent = Lighting

	local sunRays = Instance.new("SunRaysEffect")
	sunRays.Intensity = 0.07
	sunRays.Spread = 0.6
	sunRays.Parent = Lighting

	local clouds = Workspace.Terrain:FindFirstChildOfClass("Clouds") or Instance.new("Clouds")
	clouds.Cover = 0.55
	clouds.Density = 0.6
	clouds.Color = Color3.fromRGB(255, 255, 255)
	clouds.Parent = Workspace.Terrain
end

---------------------------------------------------------------------
-- Terrain: ocean, beach, grassy island, hills, mountains, paths
---------------------------------------------------------------------

local function buildTerrain()
	local terrain = Workspace.Terrain
	terrain:Clear()

	terrain.WaterColor = Color3.fromRGB(35, 175, 215)
	terrain.WaterTransparency = 0.55
	terrain.WaterReflectance = 0.6
	terrain.WaterWaveSize = 0.15
	terrain.WaterWaveSpeed = 8
	pcall(function()
		terrain.Decoration = true -- animated grass blades (not scriptable on every engine version)
	end)

	terrain:SetMaterialColor(Enum.Material.Grass, Color3.fromRGB(105, 190, 75))
	terrain:SetMaterialColor(Enum.Material.Sand, Color3.fromRGB(240, 220, 160))
	terrain:SetMaterialColor(Enum.Material.Cobblestone, Color3.fromRGB(205, 185, 150))
	terrain:SetMaterialColor(Enum.Material.Rock, Color3.fromRGB(130, 125, 140))

	local c = GameConfig.ISLAND_CENTER

	-- Sea floor and ocean
	terrain:FillBlock(CFrame.new(c.X, -30, c.Z), Vector3.new(1000, 20, 1000), Enum.Material.Sand)
	terrain:FillBlock(CFrame.new(c.X, -11, c.Z), Vector3.new(1000, 18, 1000), Enum.Material.Water)

	-- Beach rim, then grass on top (surface at Y = 0)
	terrain:FillCylinder(CFrame.new(c.X, -11, c.Z), 20, GameConfig.BEACH_RADIUS, Enum.Material.Sand)
	terrain:FillCylinder(CFrame.new(c.X, -10, c.Z), 20, GameConfig.ISLAND_RADIUS, Enum.Material.Grass)

	-- Rolling hills (centres sunk below ground so they read as gentle bumps)
	local hills = {
		{ Vector3.new(-70, 0, -40), 35 },
		{ Vector3.new(90, 0, 70), 30 },
		{ Vector3.new(-40, 0, 110), 32 },
		{ Vector3.new(130, 0, 20), 22 },
		{ Vector3.new(170, 0, -110), 26 },
	}
	for _, hill in hills do
		local pos, radius = hill[1], hill[2]
		terrain:FillBall(Vector3.new(pos.X, -radius * 0.65, pos.Z), radius, Enum.Material.Grass)
	end

	-- Snowy mountains behind Crystal Peak (the "finale" backdrop)
	terrain:FillBall(Vector3.new(10, -25, 270), 70, Enum.Material.Rock)
	terrain:FillBall(Vector3.new(10, 15, 270), 32, Enum.Material.Snow)
	terrain:FillBall(Vector3.new(-70, -25, 215), 55, Enum.Material.Rock)
	terrain:FillBall(Vector3.new(-70, 7, 215), 24, Enum.Material.Snow)

	-- Sandy patch around the beach station
	for _, station in GameConfig.STATIONS do
		if station.theme == "beach" then
			terrain:FillCylinder(CFrame.new(station.position + Vector3.new(0, -1.5, 0)), 3, 30, Enum.Material.Sand)
		end
	end

	-- Cobblestone trail connecting spawn -> every station (flush with the grass)
	for _, segment in pathSegments() do
		local a, b = segment[1], segment[2]
		local flatA = Vector3.new(a.X, -1, a.Z)
		local flatB = Vector3.new(b.X, -1, b.Z)
		local length = (flatB - flatA).Magnitude
		local mid = (flatA + flatB) / 2
		terrain:FillBlock(CFrame.lookAt(mid, flatB), Vector3.new(9, 2, length), Enum.Material.Cobblestone)
		terrain:FillCylinder(CFrame.new(flatB), 2, 15, Enum.Material.Cobblestone) -- round plaza at each stop
	end
end

---------------------------------------------------------------------
-- Invisible boundary so kids can't swim away forever
---------------------------------------------------------------------

local function buildBoundary()
	local boundary = folder("Boundary", worldFolder)
	local c = GameConfig.ISLAND_CENTER
	local radius = GameConfig.BEACH_RADIUS + 25
	local segments = 48
	local width = 2 * math.pi * radius / segments + 2
	for i = 1, segments do
		local angle = (i / segments) * math.pi * 2
		local pos = Vector3.new(c.X + math.cos(angle) * radius, 20, c.Z + math.sin(angle) * radius)
		part({
			Name = "Wall",
			Size = Vector3.new(width, 80, 2),
			CFrame = CFrame.lookAt(pos, Vector3.new(c.X, 20, c.Z)),
			Transparency = 1,
			CanQuery = false,
			CastShadow = false,
			Parent = boundary,
		})
	end
end

---------------------------------------------------------------------
-- Scenery pieces
---------------------------------------------------------------------

local LEAF_COLORS = {
	Color3.fromRGB(70, 170, 70),
	Color3.fromRGB(95, 190, 80),
	Color3.fromRGB(60, 150, 90),
	Color3.fromRGB(130, 200, 70),
}

local function buildTree(base: Vector3, parent: Instance)
	local scale = rng:NextNumber(0.8, 1.4)
	local trunkHeight = 7 * scale
	local tree = Instance.new("Model")
	tree.Name = "Tree"
	deco({
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(trunkHeight, 1.6 * scale, 1.6 * scale),
		CFrame = upright(base + Vector3.new(0, trunkHeight / 2 - 0.5, 0)),
		Color = Color3.fromRGB(120, 80, 50),
		Material = Enum.Material.Wood,
		CanCollide = true,
		Parent = tree,
	})
	local leafColor = LEAF_COLORS[rng:NextInteger(1, #LEAF_COLORS)]
	local blobs = rng:NextInteger(2, 3)
	for i = 1, blobs do
		local size = rng:NextNumber(5.5, 7.5) * scale
		local offset = Vector3.new(rng:NextNumber(-1.5, 1.5), (i - 1) * 2.2 * scale, rng:NextNumber(-1.5, 1.5))
		deco({
			Shape = Enum.PartType.Ball,
			Size = Vector3.new(size, size, size),
			Position = base + Vector3.new(0, trunkHeight + 1, 0) + offset,
			Color = leafColor,
			Material = Enum.Material.LeafyGrass,
			Parent = tree,
		})
	end
	tree.Parent = parent
end

local function buildPalm(base: Vector3, parent: Instance)
	local palm = Instance.new("Model")
	palm.Name = "Palm"
	local lean = CFrame.Angles(math.rad(rng:NextNumber(-12, 12)), 0, math.rad(rng:NextNumber(-12, 12)))
	local height = rng:NextNumber(10, 14)
	local trunkCF = CFrame.new(base) * lean
	deco({
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(height, 1.2, 1.2),
		CFrame = trunkCF * CFrame.new(0, height / 2, 0) * CFrame.Angles(0, 0, math.rad(90)),
		Color = Color3.fromRGB(150, 110, 70),
		Material = Enum.Material.Wood,
		CanCollide = true,
		Parent = palm,
	})
	local top = trunkCF * CFrame.new(0, height, 0)
	for i = 1, 6 do
		local leaf = top * CFrame.Angles(0, math.rad(i * 60), 0) * CFrame.Angles(math.rad(-25), 0, 0) * CFrame.new(0, 0, -3.5)
		deco({
			Size = Vector3.new(1.6, 0.3, 7),
			CFrame = leaf,
			Color = Color3.fromRGB(60, 170, 70),
			Material = Enum.Material.LeafyGrass,
			Parent = palm,
		})
	end
	for i = 1, 3 do
		deco({
			Shape = Enum.PartType.Ball,
			Size = Vector3.new(1, 1, 1),
			CFrame = top * CFrame.Angles(0, math.rad(i * 120), 0) * CFrame.new(0, -0.6, -0.8),
			Color = Color3.fromRGB(110, 75, 40),
			Parent = palm,
		})
	end
	palm.Parent = parent
end

local HOUSE_COLORS = {
	Color3.fromRGB(255, 205, 210),
	Color3.fromRGB(200, 230, 255),
	Color3.fromRGB(255, 240, 180),
	Color3.fromRGB(210, 245, 200),
}

local function buildHouse(cf: CFrame, color: Color3, parent: Instance)
	local house = Instance.new("Model")
	house.Name = "House"
	part({ Size = Vector3.new(12, 9, 12), CFrame = cf * CFrame.new(0, 4.5, 0), Color = color, Parent = house })
	-- Gable roof from two wedges
	part({
		ClassName = "WedgePart",
		Size = Vector3.new(13, 5, 6.5),
		CFrame = cf * CFrame.new(0, 11.5, -3.25),
		Color = Color3.fromRGB(220, 80, 70),
		Parent = house,
	})
	part({
		ClassName = "WedgePart",
		Size = Vector3.new(13, 5, 6.5),
		CFrame = cf * CFrame.new(0, 11.5, 3.25) * CFrame.Angles(0, math.rad(180), 0),
		Color = Color3.fromRGB(220, 80, 70),
		Parent = house,
	})
	-- Door + glowing windows (door faces -Z of the given CFrame)
	deco({ Size = Vector3.new(3, 5, 0.4), CFrame = cf * CFrame.new(0, 2.5, -6.1), Color = Color3.fromRGB(130, 85, 55), Parent = house })
	for _, x in { -3.8, 3.8 } do
		deco({
			Size = Vector3.new(2.2, 2.2, 0.3),
			CFrame = cf * CFrame.new(x, 5.5, -6.1),
			Color = Color3.fromRGB(255, 230, 150),
			Material = Enum.Material.Neon,
			Parent = house,
		})
	end
	house.Parent = parent
end

local function buildSunflower(base: Vector3, parent: Instance)
	local height = rng:NextNumber(4, 6.5)
	deco({
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(height, 0.4, 0.4),
		CFrame = upright(base + Vector3.new(0, height / 2, 0)),
		Color = Color3.fromRGB(70, 150, 60),
		Parent = parent,
	})
	local face = CFrame.new(base + Vector3.new(0, height, 0)) * CFrame.Angles(0, rng:NextNumber(0, math.pi * 2), 0)
	deco({ Shape = Enum.PartType.Cylinder, Size = Vector3.new(0.4, 3.4, 3.4), CFrame = face, Color = Color3.fromRGB(255, 205, 30), Parent = parent })
	deco({
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(0.6, 1.5, 1.5),
		CFrame = face * CFrame.new(0.15, 0, 0),
		Color = Color3.fromRGB(110, 70, 30),
		Parent = parent,
	})
end

local function buildMushroom(base: Vector3, parent: Instance, giant: boolean)
	local scale = if giant then rng:NextNumber(1.6, 2.6) else rng:NextNumber(0.5, 0.9)
	local stemHeight = 4 * scale
	local capColor = if rng:NextNumber() < 0.7 then Color3.fromRGB(235, 60, 80) else Color3.fromRGB(150, 90, 230)
	deco({
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(stemHeight, 1.4 * scale, 1.4 * scale),
		CFrame = upright(base + Vector3.new(0, stemHeight / 2, 0)),
		Color = Color3.fromRGB(250, 240, 225),
		CanCollide = giant,
		Parent = parent,
	})
	local capTop = base + Vector3.new(0, stemHeight, 0)
	deco({
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(1.2 * scale, 6 * scale, 6 * scale),
		CFrame = upright(capTop),
		Color = capColor,
		CanCollide = giant, -- kids can jump on the big ones
		Parent = parent,
	})
	local capDome = deco({
		Shape = Enum.PartType.Ball,
		Size = Vector3.one * 4.6 * scale,
		Position = capTop + Vector3.new(0, 0.5 * scale, 0),
		Color = capColor,
		Parent = parent,
	})
	for i = 1, 5 do
		local angle = i * (math.pi * 2 / 5)
		deco({
			Shape = Enum.PartType.Ball,
			Size = Vector3.one * 0.9 * scale,
			Position = capTop + Vector3.new(math.cos(angle) * 1.8 * scale, 1.9 * scale, math.sin(angle) * 1.8 * scale),
			Color = Color3.fromRGB(255, 255, 255),
			Parent = parent,
		})
	end
	if not giant then
		local glow = Instance.new("PointLight")
		glow.Color = capColor
		glow.Range = 8
		glow.Brightness = 1.5
		glow.Parent = capDome
	end
end

local function buildLighthouse(base: Vector3, parent: Instance)
	local model = Instance.new("Model")
	model.Name = "Lighthouse"
	local y = 0
	for i = 1, 5 do
		local diameter = 9 - i * 0.6
		part({
			Shape = Enum.PartType.Cylinder,
			Size = Vector3.new(6, diameter, diameter),
			CFrame = upright(base + Vector3.new(0, y + 3, 0)),
			Color = if i % 2 == 1 then Color3.fromRGB(235, 60, 60) else Color3.fromRGB(250, 250, 250),
			Parent = model,
		})
		y += 6
	end
	local lamp = deco({
		Shape = Enum.PartType.Ball,
		Size = Vector3.new(5, 5, 5),
		Position = base + Vector3.new(0, y + 2, 0),
		Color = Color3.fromRGB(255, 240, 160),
		Material = Enum.Material.Neon,
		Parent = model,
	})
	local light = Instance.new("PointLight")
	light.Range = 40
	light.Brightness = 3
	light.Color = Color3.fromRGB(255, 240, 180)
	light.Parent = lamp
	part({
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(1.5, 7, 7),
		CFrame = upright(base + Vector3.new(0, y + 5, 0)),
		Color = Color3.fromRGB(235, 60, 60),
		Parent = model,
	})
	model.Parent = parent
end

local function buildUmbrella(base: Vector3, color: Color3, parent: Instance)
	deco({
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(7, 0.3, 0.3),
		CFrame = upright(base + Vector3.new(0, 3.5, 0)),
		Color = Color3.fromRGB(240, 240, 240),
		Parent = parent,
	})
	deco({
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(0.4, 8, 8),
		CFrame = upright(base + Vector3.new(0, 7, 0)) * CFrame.Angles(math.rad(8), 0, 0),
		Color = color,
		Parent = parent,
	})
	deco({ Size = Vector3.new(3, 0.2, 6), CFrame = CFrame.new(base + Vector3.new(2.5, 0.2, 0)), Color = color, Parent = parent })
end

local function buildCrystal(base: Vector3, parent: Instance)
	local palette = {
		Color3.fromRGB(190, 110, 255),
		Color3.fromRGB(110, 200, 255),
		Color3.fromRGB(255, 130, 230),
	}
	local color = palette[rng:NextInteger(1, #palette)]
	local count = rng:NextInteger(2, 4)
	for _ = 1, count do
		local height = rng:NextNumber(4, 12)
		local width = rng:NextNumber(1.2, 2.6)
		local tilt = CFrame.Angles(math.rad(rng:NextNumber(-25, 25)), rng:NextNumber(0, math.pi), math.rad(rng:NextNumber(-25, 25)))
		local crystal = deco({
			Size = Vector3.new(width, height, width),
			CFrame = CFrame.new(base) * tilt * CFrame.new(0, height / 2 - 1, 0) * CFrame.Angles(0, math.rad(45), 0),
			Color = color,
			Material = if rng:NextNumber() < 0.5 then Enum.Material.Neon else Enum.Material.Glass,
			Transparency = 0.15,
			Reflectance = 0.2,
			Parent = parent,
		})
		if rng:NextNumber() < 0.3 then
			local light = Instance.new("PointLight")
			light.Color = color
			light.Range = 12
			light.Brightness = 1.5
			light.Parent = crystal
		end
	end
end

---------------------------------------------------------------------
-- Prize models (built from primitives, no external assets)
---------------------------------------------------------------------

local function buildPrizeModel(station: GameConfig.Station): Model
	local model = Instance.new("Model")
	model.Name = "Prize_" .. station.id
	local center = CFrame.new(0, 0, 0)
	local parts: { BasePart } = {}

	local function add(props: { [string]: any })
		props.Parent = model
		props.Anchored = true
		props.CanCollide = false
		props.CanQuery = false
		props.CanTouch = false
		props.CastShadow = false
		local p = part(props)
		table.insert(parts, p)
		return p
	end

	if station.theme == "village" then -- treasure map
		add({ Size = Vector3.new(3.2, 2.4, 0.25), CFrame = center, Color = Color3.fromRGB(235, 205, 150) })
		add({ Size = Vector3.new(0.6, 0.6, 0.3), CFrame = center * CFrame.new(0.6, -0.3, 0) * CFrame.Angles(0, 0, math.rad(45)), Color = Color3.fromRGB(230, 40, 40), Material = Enum.Material.Neon })
		add({ Shape = Enum.PartType.Cylinder, Size = Vector3.new(3.6, 0.5, 0.5), CFrame = center * CFrame.new(0, 1.3, 0), Color = Color3.fromRGB(200, 160, 100) })
	elseif station.theme == "flowers" then -- golden star (two rotated squares)
		add({ Size = Vector3.new(2.8, 2.8, 0.7), CFrame = center, Color = station.color, Material = Enum.Material.Neon })
		add({ Size = Vector3.new(2.8, 2.8, 0.7), CFrame = center * CFrame.Angles(0, 0, math.rad(45)), Color = station.color, Material = Enum.Material.Neon })
	elseif station.theme == "mushrooms" then -- gem (rotated cube = diamond)
		add({ Size = Vector3.new(2.4, 2.4, 2.4), CFrame = center * CFrame.Angles(math.rad(45), 0, math.rad(45)), Color = station.color, Material = Enum.Material.Glass, Transparency = 0.1, Reflectance = 0.3 })
		add({ Shape = Enum.PartType.Ball, Size = Vector3.one * 1.6, CFrame = center, Color = Color3.fromRGB(255, 200, 255), Material = Enum.Material.Neon })
	elseif station.theme == "beach" then -- shell
		add({ Shape = Enum.PartType.Ball, Size = Vector3.one * 3, CFrame = center, Color = Color3.fromRGB(255, 200, 210) })
		add({ Shape = Enum.PartType.Ball, Size = Vector3.one * 1.4, CFrame = center * CFrame.new(0, 0, -1.2), Color = Color3.fromRGB(255, 255, 255), Material = Enum.Material.Neon })
	else -- crown
		add({ Shape = Enum.PartType.Cylinder, Size = Vector3.new(1.4, 3.4, 3.4), CFrame = center * CFrame.Angles(0, 0, math.rad(90)), Color = Color3.fromRGB(255, 200, 40), Reflectance = 0.35 })
		for i = 1, 5 do
			local angle = i * (math.pi * 2 / 5)
			add({
				Shape = Enum.PartType.Ball,
				Size = Vector3.one * 0.7,
				CFrame = center * CFrame.new(math.cos(angle) * 1.6, 1.1, math.sin(angle) * 1.6),
				Color = if i % 2 == 0 then Color3.fromRGB(80, 200, 255) else Color3.fromRGB(255, 60, 120),
				Material = Enum.Material.Neon,
			})
		end
	end

	model.PrimaryPart = parts[1]

	local light = Instance.new("PointLight")
	light.Color = station.color
	light.Range = 16
	light.Brightness = 2
	light.Parent = parts[1]

	local sparkle = Instance.new("ParticleEmitter")
	sparkle.Name = "Sparkle"
	sparkle.Color = ColorSequence.new(station.color, Color3.new(1, 1, 1))
	sparkle.LightEmission = 1
	sparkle.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.5), NumberSequenceKeypoint.new(1, 0) })
	sparkle.Lifetime = NumberRange.new(1, 1.8)
	sparkle.Rate = 8
	sparkle.Speed = NumberRange.new(1.5, 3)
	sparkle.SpreadAngle = Vector2.new(180, 180)
	sparkle.Parent = parts[1]

	return model
end

---------------------------------------------------------------------
-- Stations
---------------------------------------------------------------------

local function makeConfetti(attachTo: BasePart, color: Color3): ParticleEmitter
	local emitter = Instance.new("ParticleEmitter")
	emitter.Name = "Confetti"
	emitter.Enabled = false
	emitter.Color = ColorSequence.new(color)
	emitter.LightEmission = 0.4
	emitter.Size = NumberSequence.new(0.45)
	emitter.Lifetime = NumberRange.new(2, 3)
	emitter.Speed = NumberRange.new(25, 40)
	emitter.SpreadAngle = Vector2.new(35, 35)
	emitter.Acceleration = Vector3.new(0, -30, 0)
	emitter.Drag = 1.5
	emitter.Rotation = NumberRange.new(0, 360)
	emitter.RotSpeed = NumberRange.new(-200, 200)
	emitter.EmissionDirection = Enum.NormalId.Top
	emitter.Parent = attachTo
	return emitter
end

local function buildStationPad(station: GameConfig.Station, parent: Instance)
	local p = station.position

	part({
		Name = "Pad",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(1.2, 24, 24),
		CFrame = upright(p + Vector3.new(0, 0.4, 0)),
		Color = Color3.fromRGB(245, 245, 250),
		Material = Enum.Material.Marble,
		Parent = parent,
	})
	deco({
		Name = "GlowRing",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(0.9, 26, 26),
		CFrame = upright(p + Vector3.new(0, 0.3, 0)),
		Color = station.color,
		Material = Enum.Material.Neon,
		Parent = parent,
	})

	-- Invisible trigger zone: touching it awards the prize (handled by ProgressService)
	local trigger = part({
		Name = "Trigger",
		Size = Vector3.new(20, 10, 20),
		CFrame = CFrame.new(p + Vector3.new(0, 5, 0)),
		Transparency = 1,
		CanCollide = false,
		CanQuery = false,
		CastShadow = false,
		Parent = parent,
	})
	trigger:SetAttribute("StationId", station.id)
	CollectionService:AddTag(trigger, "StationTrigger")

	-- Lantern posts around the pad
	for i = 0, 3 do
		local angle = math.rad(45 + i * 90)
		local base = p + Vector3.new(math.cos(angle) * 14, 0, math.sin(angle) * 14)
		deco({
			Shape = Enum.PartType.Cylinder,
			Size = Vector3.new(6, 0.5, 0.5),
			CFrame = upright(base + Vector3.new(0, 3, 0)),
			Color = Color3.fromRGB(60, 55, 70),
			Parent = parent,
		})
		local lamp = deco({
			Shape = Enum.PartType.Ball,
			Size = Vector3.one * 1.4,
			Position = base + Vector3.new(0, 6.4, 0),
			Color = station.color,
			Material = Enum.Material.Neon,
			Parent = parent,
		})
		local light = Instance.new("PointLight")
		light.Color = station.color
		light.Range = 12
		light.Brightness = 1.2
		light.Parent = lamp
	end

	-- Floating, spinning prize (spin is done on each client for smoothness)
	local prize = buildPrizeModel(station)
	prize:PivotTo(CFrame.new(p + Vector3.new(0, 6, 0)))
	prize:SetAttribute("StationId", station.id)
	CollectionService:AddTag(prize, "SpinningPrize")
	prize.Parent = parent

	-- Name sign
	local signAnchor = deco({
		Name = "SignAnchor",
		Size = Vector3.one * 0.2,
		Position = p + Vector3.new(0, 10.5, 0),
		Transparency = 1,
		Parent = parent,
	})
	local billboard = Instance.new("BillboardGui")
	billboard.Size = UDim2.fromOffset(240, 50)
	billboard.MaxDistance = 120
	billboard.LightInfluence = 0
	billboard.Parent = signAnchor
	local label = Instance.new("TextLabel")
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundTransparency = 1
	label.Text = station.prizeEmoji .. " " .. station.name
	label.Font = Enum.Font.FredokaOne
	label.TextScaled = true
	label.TextColor3 = Color3.new(1, 1, 1)
	label.TextStrokeTransparency = 0.2
	label.TextStrokeColor3 = Color3.fromRGB(40, 30, 60)
	label.Parent = billboard

	-- Confetti burst emitters (3 colours)
	local emitters = {}
	for _, c in { station.color, Color3.fromRGB(255, 255, 255), Color3.fromRGB(120, 230, 255) } do
		table.insert(emitters, makeConfetti(trigger, c))
	end
	confettiByStation[station.id] = emitters
	return trigger
end

local function scatterAround(center: Vector3, minR: number, maxR: number, count: number, avoidPath: boolean, fn: (Vector3) -> ())
	local placed, attempts = 0, 0
	local segments = pathSegments()
	while placed < count and attempts < count * 10 do
		attempts += 1
		local angle = rng:NextNumber(0, math.pi * 2)
		local r = rng:NextNumber(minR, maxR)
		local pos = center + Vector3.new(math.cos(angle) * r, 0, math.sin(angle) * r)
		local ok = true
		if avoidPath then
			for _, seg in segments do
				if distanceToSegment(pos, seg[1], seg[2]) < 8 then
					ok = false
					break
				end
			end
		end
		if ok then
			fn(pos)
			placed += 1
		end
	end
end

local function buildStationTheme(station: GameConfig.Station, parent: Instance)
	local p = station.position
	if station.theme == "village" then
		local spots = {
			{ Vector3.new(-32, 0, -30), 180 }, -- doors face the village plaza
			{ Vector3.new(-5, 0, -40), 180 },
			{ Vector3.new(8, 0, 34), 0 },
			{ Vector3.new(-40, 0, 26), 0 },
		}
		for i, spot in spots do
			local cf = CFrame.new(p + spot[1]) * CFrame.Angles(0, math.rad(spot[2]), 0)
			buildHouse(cf, HOUSE_COLORS[i], parent)
		end
	elseif station.theme == "flowers" then
		scatterAround(p, 16, 36, 45, true, function(pos)
			buildSunflower(pos, parent)
		end)
	elseif station.theme == "mushrooms" then
		scatterAround(p, 17, 34, 9, true, function(pos)
			buildMushroom(pos, parent, true)
		end)
		scatterAround(p, 14, 30, 16, true, function(pos)
			local holder = Instance.new("Model")
			holder.Name = "SmallMushroom"
			holder.Parent = parent
			buildMushroom(pos, holder, false)
		end)
	elseif station.theme == "beach" then
		buildLighthouse(p + Vector3.new(24, 0, 18), parent)
		local colors = { Color3.fromRGB(255, 90, 90), Color3.fromRGB(80, 180, 255), Color3.fromRGB(255, 210, 60) }
		for i, offset in { Vector3.new(-18, 0, 16), Vector3.new(4, 0, 26), Vector3.new(22, 0, -12) } do
			buildUmbrella(p + offset, colors[i], parent)
		end
	elseif station.theme == "crystals" then
		scatterAround(p, 15, 38, 16, true, function(pos)
			buildCrystal(pos, parent)
		end)
	end
end

---------------------------------------------------------------------
-- Trees & palms: raycast onto the terrain so they sit on hills properly
---------------------------------------------------------------------

local function scatterTrees()
	local trees = folder("Trees", worldFolder)
	local c = GameConfig.ISLAND_CENTER
	local segments = pathSegments()
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Include
	params.FilterDescendantsInstances = { Workspace.Terrain }

	local placed = 0
	for _ = 1, 600 do
		if placed >= 150 then
			break
		end
		local angle = rng:NextNumber(0, math.pi * 2)
		local r = math.sqrt(rng:NextNumber()) * (GameConfig.BEACH_RADIUS - 8)
		local pos = Vector3.new(c.X + math.cos(angle) * r, 0, c.Z + math.sin(angle) * r)

		local ok = flatDistance(pos, SPAWN_POSITION) > 16
		for _, station in GameConfig.STATIONS do
			if flatDistance(pos, station.position) < (if station.theme == "village" then 55 else 34) then
				ok = false
			end
		end
		for _, seg in segments do
			if distanceToSegment(pos, seg[1], seg[2]) < 11 then
				ok = false
			end
		end

		if ok then
			local hit = Workspace:Raycast(Vector3.new(pos.X, 200, pos.Z), Vector3.new(0, -400, 0), params)
			if hit then
				local ground = hit.Position - Vector3.new(0, 0.3, 0)
				if hit.Material == Enum.Material.Grass and ground.Y < 25 then
					buildTree(ground, trees)
					placed += 1
				elseif hit.Material == Enum.Material.Sand and rng:NextNumber() < 0.6 then
					buildPalm(ground, trees)
					placed += 1
				end
			end
		end
	end
end

---------------------------------------------------------------------
-- Public API
---------------------------------------------------------------------

export type World = {
	triggers: { [string]: BasePart },
	spawn: SpawnLocation,
}

function WorldBuilder.build(): World
	local existing = Workspace:FindFirstChild("GeneratedWorld")
	if existing then
		existing:Destroy()
	end
	worldFolder = folder("GeneratedWorld", Workspace)

	setupLighting()
	buildTerrain()
	buildBoundary()

	local spawn = Instance.new("SpawnLocation")
	spawn.Name = "Spawn"
	spawn.Anchored = true
	spawn.Neutral = true
	spawn.Duration = 0 -- no force field bubble
	spawn.Size = Vector3.new(10, 1, 10)
	spawn.CFrame = CFrame.lookAt(SPAWN_POSITION, Vector3.new(0, SPAWN_POSITION.Y, 0))
	spawn.Material = Enum.Material.Marble
	spawn.Color = Color3.fromRGB(255, 255, 255)
	spawn.TopSurface = Enum.SurfaceType.Smooth
	spawn.Parent = worldFolder

	local stationsFolder = folder("Stations", worldFolder)
	local triggers = {}
	for _, station in GameConfig.STATIONS do
		local stationFolder = folder(station.name, stationsFolder)
		triggers[station.id] = buildStationPad(station, stationFolder)
		buildStationTheme(station, stationFolder)
	end

	scatterTrees()

	return { triggers = triggers, spawn = spawn }
end

-- Fire a confetti burst at a station (seen by everyone nearby)
function WorldBuilder.celebrate(stationId: string)
	local emitters = confettiByStation[stationId]
	if not emitters then
		return
	end
	for _, emitter in emitters do
		emitter:Emit(30)
	end
end

return WorldBuilder
