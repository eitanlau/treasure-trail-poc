# Roblox prototype (parked)

The first attempt at the POC on Roblox. It's unfinished and has not been run in Roblox Studio. It's kept for reference: see the main README for why the project moved to the web.

What's written:
- `src/shared/GameConfig.luau`: stations, prizes, toggles
- `src/server/WorldBuilder.luau`: builds the island at server start (terrain, lighting, stations, scenery)
- `src/server/ProgressService.luau`: prizes, coins, DataStore saving, AnalyticsService events, an optional badge
- `src/server/init.server.luau`: entry point

What's missing: the client UI/guide script, a Rojo `default.project.json`, a place file, and testing in Studio.
