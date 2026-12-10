--!strict
-- GameConfig: single source of truth for the POC.
-- Designers can tweak stations, prizes and toggles here without touching game logic.

local GameConfig = {}

GameConfig.GAME_NAME = "Treasure Trail"

-- Integration toggles (safe defaults so the place runs with zero setup)
GameConfig.USE_DATASTORE = true -- saves progress; needs "Enable Studio Access to API Services" to work in Studio
GameConfig.DATASTORE_NAME = "TreasureTrail_Progress_v1"
GameConfig.USE_ANALYTICS = true -- Creator Dashboard funnel + progression events
GameConfig.FINAL_BADGE_ID = 0 -- set to a real Badge ID (Creator Dashboard > Badges) to award a badge at the end

-- Player tuning (kids: a bit faster walking, gentle jumps)
GameConfig.WALK_SPEED = 20
GameConfig.JUMP_POWER = 50

-- Optional sound asset IDs. Leave "" to skip. Paste ids from the Creator Store, e.g. "rbxassetid://1234567".
GameConfig.SOUNDS = {
	Prize = "",
	Finale = "",
	Music = "",
}

export type Station = {
	id: string,
	order: number,
	name: string,
	theme: string,
	position: Vector3,
	color: Color3,
	prizeName: string,
	prizeEmoji: string,
	coins: number,
}

-- The trail: players walk from station to station in order.
-- Station 1 is where players spawn and is awarded on arrival as a "welcome" prize.
GameConfig.STATIONS = {
	{
		id = "start",
		order = 1,
		name = "Starter Village",
		theme = "village",
		position = Vector3.new(0, 0, 0),
		color = Color3.fromRGB(255, 170, 60),
		prizeName = "Explorer Map",
		prizeEmoji = "🗺️",
		coins = 5,
	},
	{
		id = "sunflower",
		order = 2,
		name = "Sunflower Field",
		theme = "flowers",
		position = Vector3.new(110, 0, -70),
		color = Color3.fromRGB(255, 220, 40),
		prizeName = "Golden Star",
		prizeEmoji = "⭐",
		coins = 10,
	},
	{
		id = "mushroom",
		order = 3,
		name = "Mushroom Grove",
		theme = "mushrooms",
		position = Vector3.new(210, 0, 20),
		color = Color3.fromRGB(255, 80, 110),
		prizeName = "Rainbow Gem",
		prizeEmoji = "💎",
		coins = 15,
	},
	{
		id = "lighthouse",
		order = 4,
		name = "Lighthouse Beach",
		theme = "beach",
		position = Vector3.new(205, 0, 160),
		color = Color3.fromRGB(60, 200, 255),
		prizeName = "Magic Shell",
		prizeEmoji = "🐚",
		coins = 20,
	},
	{
		id = "crystal",
		order = 5,
		name = "Crystal Peak",
		theme = "crystals",
		position = Vector3.new(40, 0, 185),
		color = Color3.fromRGB(190, 110, 255),
		prizeName = "Crystal Crown",
		prizeEmoji = "👑",
		coins = 50,
	},
} :: { Station }

-- Island geometry (studs). Ground surface is at Y = 0.
GameConfig.ISLAND_CENTER = Vector3.new(90, 0, 60)
GameConfig.ISLAND_RADIUS = 200 -- grass
GameConfig.BEACH_RADIUS = 225 -- sand rim

-- Remote names (shared between server and client)
GameConfig.REMOTES = {
	ProgressUpdated = "ProgressUpdated", -- server -> client: full progress snapshot
	PrizeAwarded = "PrizeAwarded", -- server -> client: celebration trigger
	RequestReset = "RequestReset", -- client -> server: play the trail again
	RequestProgress = "RequestProgress", -- client -> server: "send me my progress" (client is ready)
}

function GameConfig.getStation(id: string): Station?
	for _, station in GameConfig.STATIONS do
		if station.id == id then
			return station
		end
	end
	return nil
end

return GameConfig
