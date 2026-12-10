--!strict
-- SpawnService tuning: how many wild critters, how often, and how they roam.
-- First-pass values. Spawn odds come from the tier weights in CritterDefs.

return table.freeze({
	FIRST_WAVE = 6, -- spawned at once when the server starts, so the first catch is quick
	MAX_ALIVE = 12, -- cap on wild critters in the Meadow
	SPAWN_INTERVAL = 4, -- seconds between spawns while under the cap
	LIFETIME_MIN = 60, -- seconds a wild critter stays before it wanders off
	LIFETIME_MAX = 120,

	EDGE_MARGIN = 6, -- studs kept clear of the Meadow's edge
	SPAWN_PAD_CLEARANCE = 4, -- studs kept clear of the spawn pad's edge
	PAUSE_MIN = 0.5, -- seconds a critter rests after reaching a target
	PAUSE_MAX = 2.5,
	WANDER_DISTANCE = 30, -- the furthest next target from where a critter stands
})
