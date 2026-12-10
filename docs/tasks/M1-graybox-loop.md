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

- [x] A 10-minute solo loop plays in Play mode with no console errors
- [x] Catch distribution test passes
- [x] Profile survives leave and rejoin
- [x] Time to first catch is under 60 seconds
- [x] Every remote is validated and rate-limited on the server
- [x] All M1 tests pass

## Verified / Not verified

Filled in after PR 6 (Dec 9, 2026). Everything below ran in Studio Play mode
on the published place, with Studio data store access on.

### Verified

- **Tests:** 50 of 50 pass (`RunTests` during Play). New in PR 6:
  - 10,000 simulated catches (seed 20261209), using the server's own rolls:
    Common 59.62% (60), Uncommon 25.07% (25), Rare 10.56% (10), Epic 3.93%,
    Legendary 0.71%, Mythic 0.11%, Secret 0%. Mutations at Luck level 0:
    Shiny 5.06% (5), Golden 1.10% (1), Rainbow 0.10% (0.1).
  - Income: a known set of displayed critters earned 5,040 coins over a
    simulated minute of uneven ticks (84 coins/s expected). Offline earnings
    stop at exactly 2 hours.
  - Capture validation: out-of-range shots at every Range level, shots
    during reload at every Reload level, and shots outside the timing window
    for every critter are rejected. A high ping cannot pull a late shot into
    the window. Malformed aim and shoot payloads are dropped.
- **10-minute loop:** 613 s of game time, no script errors. The console had
  only a Roblox avatar asset warning (`rbxassetid://203785492`, not in this
  repo) and the MCP's own camera-reset messages. In that session:
  - 8 catches with real mouse clicks on the critter and the shoot tap
    (2 Good, 6 Perfect, 1 Miss that made the critter flee and blocked
    re-aiming). One was a Golden Pebble Pup and one a Rare Puddle Otter.
  - Critters went to the first free pedestal; once all 10 were full, the
    last catch went to the Vault.
  - Coins collected at the pad (15,124 in one visit; the coin count rose by
    exactly that).
  - Bought Luck level 1 (200) and pedestal 10 (500) through the HUD.
  - Stopped and restarted Play: all 11 critters, their pedestals and the
    Vault, 10 pedestals, launcher levels and coins came back. Coins left on
    the pad were saved, and the offline message showed on rejoin.
- **Time to first catch: 26.4 s** of game time from server start (Good shot
  on a Dandelamb). See the caveats below.
- **Every remote is validated and rate-limited:** all 6 ToServer remotes
  (AimAtCritter, Shoot, MoveCritter, BuyLauncherLevel, BuyPedestal,
  RequestSync) are connected only through `RemoteGuard.connect`, which applies
  the rate limit and payload check from `Remotes.Definitions`. Spamming a
  remote from the client was cut off with one "Slow down a little" notice.

### Not verified, and caveats

- **The playtest profile was not fresh.** It already had 3 critters, about
  43,000 coins, Range 1 and Reload 3 from earlier test sessions. Time to first
  catch with a brand-new profile (Range 0, Reload 0) was not measured.
- **The playtest was driven by Claude, not a person.** The character walked
  with `Humanoid:MoveTo`, and a scripted camera kept the target critter at a
  fixed screen point. Clicks were real mouse input through the UI. The
  first-catch time is for a player who heads straight for the nearest critter.
- Real phones and Studio's device emulator were not tested. At phone scale the
  HUD row subtitles would render at about 10 px, which is probably too small
  (M3 phone HUD pass).
- Touch and gamepad input were not tested.
- Two real players on one server were not tested (plots, two players racing
  for one critter).
- Live DataStore load was not tested.
- The Studio script editor's strict type check was not run.
- Server size is still 60 players in the place settings. It should be 8 to
  match the 8 plots. Only Connor can change it, in Studio or on Creator Hub.

### Found during the playtest

- Fixed after M1 (pad follow-up PR): standing still on the collect pad did not
  keep collecting, because `Touched` fires only on a new contact. The income
  tick now also collects for an owner whose character is over their pad.
  Verified in Play: standing still for 8 s, the coin count rose about 34 a
  second while the pad stayed at 0; stepping off, the coin count stopped and
  the pad filled.
