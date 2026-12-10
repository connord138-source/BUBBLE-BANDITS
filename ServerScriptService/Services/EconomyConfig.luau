--!strict
-- Tuning for IncomeService. First-pass values. Income rates, mutation
-- multipliers and the offline cap live in CritterDefs and BaseDefs.

return table.freeze({
	INCOME_TICK = 1, -- seconds between income ticks (and pad label updates)
	COLLECT_COOLDOWN = 1, -- seconds between pad collections for one player
	-- A player counts as standing on their pad while their HumanoidRootPart is
	-- over its footprint (plus this margin, studs) and no higher than this
	-- above its top surface (studs). Checked every income tick.
	PAD_STAND_MARGIN = 1,
	PAD_STAND_HEIGHT = 6,
	-- Seconds after the profile loads before the offline earnings message is sent,
	-- so the client's UI is listening.
	OFFLINE_NOTICE_DELAY = 3,
})
