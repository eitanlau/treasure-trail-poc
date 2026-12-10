-- ProgressService: per-player progress, prizes, coins, saving and analytics.
-- Integrations exercised by the POC:
--   * DataStoreService  - progress persists between sessions
--   * AnalyticsService  - onboarding funnel + progression + economy events (Creator Dashboard)
--   * BadgeService      - optional finale badge (set GameConfig.FINAL_BADGE_ID)
--   * leaderstats       - coins / prizes shown in the Roblox player list

local Players = game:GetService("Players")
local DataStoreService = game:GetService("DataStoreService")
local AnalyticsService = game:GetService("AnalyticsService")
local BadgeService = game:GetService("BadgeService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local GameConfig = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("GameConfig"))

local ProgressService = {}

type Session = {
	loaded: boolean,
	collected: { [string]: boolean },
	coins: number,
	completedRuns: number,
	lastResetAt: number,
}

local sessions: { [Player]: Session } = {}
local remotes: { [string]: RemoteEvent } = {}
local celebrate: (stationId: string) -> () = function() end

local store: DataStore? = nil
if GameConfig.USE_DATASTORE then
	local ok, result = pcall(function()
		return DataStoreService:GetDataStore(GameConfig.DATASTORE_NAME)
	end)
	if ok then
		store = result
	else
		warn("[TreasureTrail] DataStore unavailable, progress will not be saved:", result)
	end
end

---------------------------------------------------------------------
-- Helpers
---------------------------------------------------------------------

local function safeCall(label: string, fn: () -> ())
	local ok, err = pcall(fn)
	if not ok then
		warn(`[TreasureTrail] {label} failed: {err}`)
	end
end

local function nextStationId(session: Session): string?
	for _, station in GameConfig.STATIONS do
		if not session.collected[station.id] then
			return station.id
		end
	end
	return nil
end

local function countCollected(session: Session): number
	local n = 0
	for _, station in GameConfig.STATIONS do
		if session.collected[station.id] then
			n += 1
		end
	end
	return n
end

local function snapshot(session: Session)
	local collectedList = {}
	for _, station in GameConfig.STATIONS do
		if session.collected[station.id] then
			table.insert(collectedList, station.id)
		end
	end
	return {
		collected = collectedList,
		coins = session.coins,
		nextId = nextStationId(session),
		completedRuns = session.completedRuns,
	}
end

local function pushProgress(player: Player)
	local session = sessions[player]
	if not session or not session.loaded then
		return
	end
	local leaderstats = player:FindFirstChild("leaderstats")
	if leaderstats then
		(leaderstats:FindFirstChild("Coins") :: IntValue).Value = session.coins;
		(leaderstats:FindFirstChild("Prizes") :: IntValue).Value = countCollected(session)
	end
	remotes.ProgressUpdated:FireClient(player, snapshot(session))
end

local function dataKey(player: Player): string
	return "player_" .. player.UserId
end

local function save(player: Player)
	local session = sessions[player]
	if not store or not session or not session.loaded then
		return
	end
	local collectedList = snapshot(session).collected
	local data = {
		collected = collectedList,
		coins = session.coins,
		completedRuns = session.completedRuns,
		version = 1,
	}
	safeCall("Save", function()
		(store :: DataStore):UpdateAsync(dataKey(player), function()
			return data
		end)
	end)
end

local function load(player: Player)
	local session = sessions[player]
	if store then
		local ok, data = pcall(function()
			return (store :: DataStore):GetAsync(dataKey(player))
		end)
		if ok and type(data) == "table" then
			for _, id in (data.collected or {}) do
				if GameConfig.getStation(id) then
					session.collected[id] = true
				end
			end
			session.coins = tonumber(data.coins) or 0
			session.completedRuns = tonumber(data.completedRuns) or 0
		elseif not ok then
			warn("[TreasureTrail] Could not load progress (is Studio API access on?):", data)
		end
	end
	session.loaded = true
end

---------------------------------------------------------------------
-- Prize logic
---------------------------------------------------------------------

local function award(player: Player, stationId: string)
	local session = sessions[player]
	if not session or not session.loaded or session.collected[stationId] then
		return
	end
	local station = GameConfig.getStation(stationId)
	if not station then
		return
	end

	session.collected[stationId] = true
	session.coins += station.coins
	local isFinal = nextStationId(session) == nil
	if isFinal then
		session.completedRuns += 1
	end

	celebrate(stationId)
	remotes.PrizeAwarded:FireClient(player, {
		stationId = stationId,
		coinsGained = station.coins,
		isFinal = isFinal,
	})
	pushProgress(player)

	if GameConfig.USE_ANALYTICS then
		safeCall("Analytics", function()
			-- Onboarding funnel: step 1 = joined, step N+1 = reached station N (first run only counts once per player)
			AnalyticsService:LogOnboardingFunnelStepEvent(player, station.order + 1, "Reached " .. station.name)
			AnalyticsService:LogProgressionCompleteEvent(player, "TreasureTrail", station.order, station.name)
			AnalyticsService:LogEconomyEvent(
				player,
				Enum.AnalyticsEconomyFlowType.Source,
				"Coins",
				station.coins,
				session.coins,
				Enum.AnalyticsEconomyTransactionType.Gameplay.Name
			)
		end)
	end

	if isFinal and GameConfig.FINAL_BADGE_ID ~= 0 then
		task.spawn(safeCall, "Badge", function()
			BadgeService:AwardBadge(player.UserId, GameConfig.FINAL_BADGE_ID)
		end)
	end

	task.spawn(save, player)
end

local function characterFromHit(hit: BasePart): (Player?, Humanoid?)
	local model = hit:FindFirstAncestorOfClass("Model")
	if not model then
		return nil, nil
	end
	local player = Players:GetPlayerFromCharacter(model)
	local humanoid = model:FindFirstChildOfClass("Humanoid")
	return player, humanoid
end

---------------------------------------------------------------------
-- Player lifecycle
---------------------------------------------------------------------

local function onCharacterAdded(character: Model)
	local humanoid = character:WaitForChild("Humanoid") :: Humanoid
	humanoid.WalkSpeed = GameConfig.WALK_SPEED
	humanoid.UseJumpPower = true
	humanoid.JumpPower = GameConfig.JUMP_POWER
end

local function onPlayerAdded(player: Player)
	sessions[player] = {
		loaded = false,
		collected = {},
		coins = 0,
		completedRuns = 0,
		lastResetAt = 0,
	}

	local leaderstats = Instance.new("Folder")
	leaderstats.Name = "leaderstats"
	local coins = Instance.new("IntValue")
	coins.Name = "Coins"
	coins.Parent = leaderstats
	local prizes = Instance.new("IntValue")
	prizes.Name = "Prizes"
	prizes.Parent = leaderstats
	leaderstats.Parent = player

	player.CharacterAdded:Connect(onCharacterAdded)
	if player.Character then
		task.spawn(onCharacterAdded, player.Character)
	end

	if GameConfig.USE_ANALYTICS then
		safeCall("Analytics", function()
			AnalyticsService:LogOnboardingFunnelStepEvent(player, 1, "Joined Game")
		end)
	end

	load(player)
	if player.Parent then
		pushProgress(player)
	end
end

local function onPlayerRemoving(player: Player)
	save(player)
	sessions[player] = nil
end

---------------------------------------------------------------------
-- Public API
---------------------------------------------------------------------

function ProgressService.start(world, celebrateFn: (stationId: string) -> ())
	celebrate = celebrateFn

	-- Remotes
	local folder = Instance.new("Folder")
	folder.Name = "Remotes"
	for _, name in GameConfig.REMOTES do
		local remote = Instance.new("RemoteEvent")
		remote.Name = name
		remote.Parent = folder
		remotes[name] = remote
	end
	folder.Parent = ReplicatedStorage

	-- Client asks to play the trail again (only allowed once everything is collected)
	remotes.RequestReset.OnServerEvent:Connect(function(player)
		local session = sessions[player]
		if not session or not session.loaded then
			return
		end
		if os.clock() - session.lastResetAt < 2 or nextStationId(session) ~= nil then
			return
		end
		session.lastResetAt = os.clock()
		session.collected = {}
		pushProgress(player)
		task.spawn(save, player)
	end)

	-- Client finished loading its UI and wants the current state
	remotes.RequestProgress.OnServerEvent:Connect(function(player)
		pushProgress(player)
	end)

	-- Stations: touching a trigger zone awards its prize
	for stationId, trigger in world.triggers do
		trigger.Touched:Connect(function(hit)
			local player, humanoid = characterFromHit(hit)
			if player and humanoid and humanoid.Health > 0 then
				award(player, stationId)
			end
		end)
	end

	Players.PlayerAdded:Connect(onPlayerAdded)
	Players.PlayerRemoving:Connect(onPlayerRemoving)
	for _, player in Players:GetPlayers() do
		task.spawn(onPlayerAdded, player)
	end

	game:BindToClose(function()
		for player in sessions do
			save(player)
		end
	end)
end

return ProgressService
