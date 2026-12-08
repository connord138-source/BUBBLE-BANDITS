# M1 — Graybox core loop

Goal: one player can catch a critter, display it, earn coins, buy an upgrade,
leave, rejoin and find everything saved. Basic parts only. No art, no raids, no
shop.

Read `docs/GDD.md` sections "Core loop", "Systems" (Capture, Critters and
rarity, Base) and "Technical architecture" first. All numbers come from the GDD
and live in definition modules.

## Prerequisite (Connor)

DataStores need a published experience. Before PR 2:

1. In Studio, **File → Publish**. New games are private by default. Leave it private.
2. Ask Claude Code to look up, with the MCP `http_get` tool, how to enable Studio
   access to data stores for a published experience, then follow that.

Until this is done, DataService runs on its in-memory fallback.

## Out of scope

Raids, duels, Guard Bot, shields, rebirth, quests, Index rewards, passes,
products, Tripo models, trading, Reef zone. Do not stub them beyond what the
profile schema needs.

## Pull requests, in order

One at a time. Paste the diff, wait for review, merge, then start the next.

### PR 1 — Shared contracts

```
Read CLAUDE.md and docs/GDD.md. Create the shared contracts for M1, and nothing
else:

1. ReplicatedStorage/Shared/CritterDefs — the 7 tiers with spawn weight and base
   income from the GDD, the 3 mutations with chance and multiplier, and 12
   placeholder critters (4 Common, 3 Uncommon, 2 Rare, 1 Epic, 1 Legendary,
   1 Mythic) with id, display name, tier, move speed, hits needed and sweet-spot
   size. Placeholder model = a coloured part per tier.
2. ReplicatedStorage/Shared/LauncherDefs — Range, Reload, Bubble Power and Luck,
   each with levels, effect per level and coin cost per level.
3. ReplicatedStorage/Shared/BaseDefs — starting pedestals (8), pedestal cap (24),
   pedestal costs, Vault size, offline earnings cap (2 hours).
4. ReplicatedStorage/Shared/Remotes — every remote M1 needs, with a typed payload
   for each and a per-player rate limit.
5. ReplicatedStorage/Shared/ProfileSchema — the saved profile with a version
   number: coins, critters (unique id, critter id, mutation, location: pedestal
   index or vault), launcher levels, pedestal count, last-seen time. Include the
   fields M2 will need for shields so the schema does not change next milestone.
6. ReplicatedStorage/Shared/Strings — all player-facing text.

--!strict everywhere. No services yet. Show me the diff.
```

### PR 2 — DataService

```
Create ServerScriptService/Services/DataService: load a profile on join, save on
leave and on a timer, release on server shutdown. Session-lock profiles so two
servers cannot write the same player. Migrate by schema version. If DataStores
are unavailable in Studio, fall back to an in-memory store and print one clear
warning. Use the MCP http_get tool to check the current DataStoreService docs
before writing it. Add a test under ServerScriptService/Tests that round-trips a
profile through save and load. Show me the diff.
```

### PR 3 — World builder and plots

```
Create ServerScriptService/World/GrayboxBuilder: at server start, build the
graybox from code using basic parts — a central Wilds zone (Meadow), 8 base
plots in a ring around it, each with 8 pedestal markers, a Vault marker and a
collect pad, plus a spawn area. Name every attachment point so final models can
replace placeholders later without touching game logic. Create
Services/PlotService: assign a free plot on join, release it on leave, place the
player's saved critters on their pedestals. Run it in Play mode, take a
screenshot from above and one from a player's view, and show me both with the diff.
```

### PR 4 — Spawning and capture

```
Create Services/SpawnService: spawn critters in the Wilds on server timers using
the tier weights in CritterDefs, cap the number alive, move them by code, despawn
on a timer. Create Services/CaptureService: validate each shot on the server
(range, reload cooldown, timing window), apply Perfect / Good / Miss from the
GDD, roll a mutation on catch using the player's Luck level, add the critter to
the profile. Create the client CaptureController in StarterPlayerScripts: tap or
click a critter to start the shrinking ring, tap again to shoot. One input, and
it must work with touch. Build the ring UI in code. Show me the diff.
```

### PR 5 — Income, upgrades and a minimal HUD

```
Create Services/IncomeService: coins accrue per displayed critter per second,
with mutation multipliers; collected at the collect pad; offline earnings on
join, capped at 2 hours. Add server handlers for: move a critter between a
pedestal and the Vault, buy a launcher level, buy a pedestal. Create a minimal
HUD in code under StarterPlayerScripts: coin count, inventory list with
place / store buttons, and an upgrade panel. Plain UI, large touch targets, a
1280x720 reference layout that scales. Keep the centre of the screen clear.
Show me the diff.
```

### PR 6 — Tests and playtest

```
Add tests under ServerScriptService/Tests:
1. 10,000 simulated catches — tier and mutation distribution within 2 percentage
   points of CritterDefs for Common through Rare, and non-zero for the rest.
2. Income — a known set of displayed critters earns the expected coins over a
   simulated minute, and offline earnings stop at 2 hours.
3. Capture validation — shots out of range, during reload, or outside the timing
   window are rejected.
Run all tests and paste the results. Then play the loop yourself in Play mode
for 10 minutes of game time: catch at least 5 critters, display them, collect
coins, buy one launcher level and one pedestal, stop the playtest, start it
again and confirm the profile came back. Show screenshots from the player's
view and the console output. Record time to first catch.
```

## Exit gate

- [ ] A 10-minute solo loop plays in Play mode with no console errors
- [ ] Catch distribution test passes
- [ ] Profile survives leave and rejoin
- [ ] Time to first catch is under 60 seconds
- [ ] Every remote is validated and rate-limited on the server
- [ ] All M1 tests pass

## Verified / Not verified

(Claude Code fills this in after PR 6. Not expected to be verified in M1: real
phones, two real players on one server, live DataStore load.)
