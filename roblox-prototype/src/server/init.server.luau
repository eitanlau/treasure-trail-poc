-- Main server entry point.
-- 1) Build the world  2) Start progress/prize service  3) Let characters spawn.
-- Players.CharacterAutoLoads starts as false in the place file so nobody spawns before the island exists.

local Players = game:GetService("Players")

local WorldBuilder = require(script:WaitForChild("WorldBuilder"))
local ProgressService = require(script:WaitForChild("ProgressService"))

local started = os.clock()
local world = WorldBuilder.build()
print(string.format("[TreasureTrail] World built in %.2fs", os.clock() - started))

ProgressService.start(world, WorldBuilder.celebrate)

Players.CharacterAutoLoads = true
for _, player in Players:GetPlayers() do
	if not player.Character then
		task.spawn(function()
			player:LoadCharacter()
		end)
	end
end
