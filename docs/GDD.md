# Bubble Bandits — Game Design Document v0.1

Dec 8, 2026. Build spec for agents. The master copy with market research, name
checks and sources is the Claude doc "Roblox Hybrid Game — Design Document v0.1".
If the two disagree, ask Connor.

## Overview

Bubble Bandits is a catch, collect and raid simulator where every steal attempt
is settled by a 60-second bubble duel. Players bubble wild critters, display
them at their base for coin income, and raid rivals for theirs.

- **Why this mix:** steal-and-collect sims hold the largest audiences on Roblox,
  while short PvP duels earn the most per player.
- **Audience:** all ages, phone first. Under-16 players are a core audience.
- **Content target:** Minimal or Mild maturity label, so Roblox Kids accounts
  (ages 5 to 8) can play.
- **Server:** 8 players, 8 base plots in a ring around a shared Wilds zone.
- **Store title:** `Bubble Bandits [Catch & Steal Pets]`.
- **Differentiator:** the duel. Small bubble-capture games already exist.

## Core loop

Solo loop: Catch → Display → Earn → Upgrade → back to Catch (better gear unlocks
rarer zones). PvP branch: displayed critters can be raided → Raid a rival →
Bubble duel → winner keeps the critter, base shields for 60 seconds.

1. **Catch.** Enter the Wilds, tap a critter, land a timing shot to bubble it.
2. **Display.** Place it on a pedestal at your base. Displayed critters earn coins every second.
3. **Earn and upgrade.** Spend coins on launcher stats, more pedestals and new zones with rarer critters.
4. **Raid.** Walk into a rival's base and grab one displayed critter. This starts a duel.
5. **Duel.** A bubble volleys between the two players and speeds up on each return. First to 2 pops wins the critter.

Target session: 15 to 20 minutes. Target first catch: under 60 seconds from joining.

## Systems

All numbers are first-pass tuning values, to be adjusted from playtest data.

### Capture

- **Wilds:** a shared zone in the server centre. Critters spawn on server timers
  and roam. Every player sees the same critters, so a rare spawn becomes a race.
- **The shot:** tap a critter to start a shrinking timing ring, then tap again
  inside the sweet spot. One input, built for touch.
- **Results:** Perfect catches at once. Good removes 1 of the critter's bubble
  hits. Miss makes it flee for 3 seconds.
- **Difficulty:** rarer critters move faster, have a narrower sweet spot and need more hits.
- **Launcher stats (bought with coins):** Range, Reload, Bubble Power (hits per
  shot), Luck (mutation chance on catch).
- **Server authority:** the server validates range, cooldown and timing. The client only renders.

### Critters and rarity

| Tier | Spawn weight | Base income (coins/s) | Critters at launch |
| --- | --- | --- | --- |
| Common | 60% | 1 | 8 |
| Uncommon | 25% | 4 | 6 |
| Rare | 10% | 15 | 5 |
| Epic | 4% | 60 | 4 |
| Legendary | 0.9% | 300 | 3 |
| Mythic | 0.1% | 2,000 | 2 |
| Secret | Events only | 10,000 | 2 |

- **Mutations** roll on catch: Shiny (5%, x2 income), Golden (1%, x5), Rainbow
  (0.1%, x20). Colour and material swaps in engine, no extra models.
- **Zones:** Meadow (start) and Reef at launch. Ember Ridge and Cloudtop arrive
  as updates. Each zone costs coins to unlock and shifts the spawn table toward
  higher tiers.
- **Index:** a collection book with rewards for completing sets. The main long-term goal.

### Base

- 8 pedestals at the start, upgradeable to 24. Displayed critters earn coins.
- A Vault stores critters safely. Vaulted critters earn nothing and cannot be stolen.
- Offline earnings accrue for up to 2 hours.
- **Rebirth:** reset coins and launcher stats for a permanent income multiplier
  and one extra pedestal.

### Raids and duels

- Decided: a lost duel really costs the defender the critter.
- Grabbing a displayed critter in a rival's base starts a duel with the owner.
  If the owner is away from keyboard, a Guard Bot duels for them.
- Only players on the server can be raided. Nobody loses critters while offline.
- **Bubble Volley duel:** both players stand at an arena. A bubble flies between
  them and speeds up on each return. Tap inside the timing window to return it.
  A miss pops it and gives the other player a point. First to 2 points,
  60-second cap, a tie goes to the defender.
- **Raider wins:** the critter moves to the raider. **Defender wins:** keeps the
  critter and earns a coin bounty.
- **Loss limits:** a 60-second free shield after any raid, at most one raid on a
  base every 3 minutes, and a 15-minute shield in a player's first session.
- **Guard Bot:** returns the bubble using a reaction-time distribution that
  scales with base level. It gets no information a player would not have.
- 8 preset duel emotes for taunts and bluffs. No text chat is needed.

### Progression and retention

- 3 daily quests and a 7-day login calendar.
- Index sets, rebirths and zone unlocks.
- One limited critter each week and a seasonal event zone.
- Leaderboards for coins, duels won and Index completion.

### Trading (after launch)

A two-step confirmation trade window for critters only, with no coins or Robux.
Ships once the economy is stable. Roblox has separate requirements for paid item
trading; check them before building this.

## Under-16 access

A new game is not visible to under-16 accounts on publish day. Roblox first
releases it to age-checked users 16 and older, then opens it to younger accounts
after an evaluation.

| Account | Ages | Maturity labels allowed | Chat |
| --- | --- | --- | --- |
| Roblox Kids | 5 to 8 | Minimal, Mild | Off by default |
| Roblox Select | 9 to 15 | Minimal, Mild, Moderate | Off until age-checked, then introduced gradually |
| Roblox | 16+ | All except Restricted | On by default where available |

Creator requirements: account in good standing with government ID verification,
2-Step Verification, either the refundable 1,000 Robux publishing fee or Roblox
Plus/Premium for 2 consecutive months, the full Content Ratings Questionnaire,
and an evaluation of 100 unique plays by highly engaged, age-checked 16+ users
within 60 days. Decided: earn the 100 plays, no expedited review.

Roblox excludes sensitive issues, social hangouts and free-form user creation
from Kids and Select by default. This design contains none of them.

### Design rules that follow

- **Content:** no blood, no realistic weapons, no injury. The launcher is a toy
  bubble wand. Critters are bubbled and carried, never hurt. The duel is a volley.
- **No chat dependence:** tutorials use icons and motion; expression uses preset emotes.
- **Paid random items:** anything random bought with Robux, or with currency
  bought with Robux, needs numerical odds for every outcome shown before
  purchase. Paid items that change odds must be explained before purchase and
  the displayed odds must update while they are active.
- **Our approach:** no Robux purchase has a random outcome at launch. Catching
  costs nothing, so base rolls are not paid random items. The Index still shows
  all odds. A paid Luck boost needs the live odds panel.
- **No pressure selling to children:** no paid buy-back of a stolen critter, no
  purchase pop-ups after a loss, no penalty for a missed login day beyond not
  gaining the reward.

## Monetization

Every Robux purchase has a fixed, stated outcome.

### Game passes (permanent)

| Pass | Effect | Price (Robux) |
| --- | --- | --- |
| 2x Coins | Doubles all coin income | 299 |
| 2x Luck | Doubles mutation chance. Needs the live odds panel | 399 |
| VIP | +20% coins, daily gift, name tag | 199 |
| Auto-Collect | Coins collect without visiting the pad | 149 |
| Fast Reload | Halves launcher reload | 149 |
| +8 Pedestals | Raises the pedestal cap | 149 |
| Bigger Vault | Doubles Vault slots | 99 |

### Repeat purchases (developer products)

| Product | Effect | Price (Robux) |
| --- | --- | --- |
| Base Shield, 15 min | No raids on your base | 29 |
| Base Shield, 1 hour | No raids on your base | 79 |
| Coin packs | Three sizes, scaled to the buyer's progression | 49 / 199 / 799 |
| Server Luck, 15 min | Luck boost for everyone on the server | 149 |

### Cosmetics

- Launcher skins, bubble trails, duel pop effects and base themes, sold directly at 79 to 399 Robux.
- A 6-week season pass at 399 Robux with a free track and a paid track.

### Not for sale

- Boxes, eggs or spins with random contents bought with Robux.
- Duel advantages. Duels stay skill-only.
- Buy-back of a stolen critter.

## Asset list

Launch needs about 60 Tripo models. The first art pass (M3) needs 26: 12
critters, 4 launchers, 5 base pieces and 5 Meadow props.

| Group | Items | Count | Face limit |
| --- | --- | --- | --- |
| Critters | 12 for the first art pass (4 Common, 3 Uncommon, 2 Rare, 1 Epic, 1 Legendary, 1 Mythic), 30 at launch | 30 | 3,000 |
| Launchers | Starter bubble wand and 3 upgrade tiers | 4 | 4,000 |
| Base kit | Pedestal, Vault, collect pad, plot sign, fence segment | 5 | Pedestal 600, fence segment 300, collect pad 1,000, plot sign 1,500, Vault 3,000 |
| Meadow props | 2 trees, 2 rocks, mushrooms, log, flower patch, pond edge | 8 | 3,000 |
| Reef props | 2 corals, shells, kelp, rock arch, sand mound | 6 | 3,000 |
| Duel arena | Platform, podium, scoreboard frame | 3 | 6,000 |
| Lobby | Shop stall, Index board, leaderboard frame, spawn fountain | 4 | 6,000 |

- **Shared style suffix for every prompt:** `chunky rounded toy-like shape, big
  friendly eyes, soft pastel colors, stylized hand-painted game asset, single
  object, no text`.
- **Triangle budget:** at most 150,000 visible triangles on a phone. Critters
  stay at 3,000 faces because 20 or more are on screen at once. Pieces repeated
  many times per plot (pedestals, fence segments) get much lower limits: a full
  base shows 24 pedestals and 24 critters. Every MeshPart uses
  `RenderFidelity = Automatic`.
- **Animation:** critters are static meshes moved by code (bob, hop, squash).
  No skeletal rigs at launch.
- **Batching:** generate 3 critters first, import them, check scale, orientation
  and style in game, then run the rest.

### 2D

| Asset | Count | Method |
| --- | --- | --- |
| Critter portraits | 30 | Rendered in engine from the models (ViewportFrame) |
| Pass and product icons | 11 | Tripo text-to-image, one shared prompt template |
| Currency and stat icons | 6 | Same template |
| Duel emotes | 8 | Same template |
| Rarity frames | 7 | Drawn by script, uploaded as images |
| UI kit | Panels, buttons, tabs, slots | Built in code (UICorner, UIStroke, UIGradient, UIPadding). Images only for a look code cannot make |
| Store art | 1 icon, 3 thumbnails | In-game screenshots plus title treatment |

### Effects and audio

- **Effects (in engine):** bubble particles, a rarity beam over rare spawns,
  mutation shimmer, shield dome, coin burst.
- **Sound:** bubble shot, pop, a catch jingle per tier, coin tick, duel
  countdown, win and lose stings, UI clicks, 2 music loops. Licensed audio from
  the Roblox Creator Store.

## Technical architecture

The server owns all state: currency, inventory, spawns and duel results. Clients
send intents and render what the server reports.

### Repo layout

```
CLAUDE.md                  project rules for every agent
docs/GDD.md                this document
docs/tasks/                one file per agent task, with what was verified
ServerScriptService/       server services and tests (Script Sync)
ReplicatedStorage/         shared definitions and remotes (Script Sync)
StarterPlayerScripts/      client controllers (Script Sync)
assets/models/             GLB exports from Tripo
assets/icons/              generated icons
assets/ui/                 script-drawn UI images
BubbleBandits.rbxlx        local place file, excluded from git
```

Script Sync, a Studio beta feature, mirrors the three service folders into
Studio. The Studio MCP covers what Script Sync cannot reach, such as StarterGui.
One agent holds the Studio MCP session for scene work, playtests and screenshots.

### Modules

| Module | Side | Responsibility |
| --- | --- | --- |
| DataService | Server | Session-locked profile load and save, schema versions |
| CritterDefs | Shared | Tiers, income, mutation odds, model ids |
| Remotes | Shared | Remote event definitions and rate limits |
| SpawnService | Server | Wilds spawn tables, timers, critter movement |
| CaptureService | Server | Validates shots, rolls mutations, awards critters |
| PlotService | Server | Plot assignment, pedestals, Vault |
| IncomeService | Server | Coin accrual, offline earnings, multipliers |
| RaidService | Server | Grab validation, shields, raid cooldowns, duel start |
| DuelService | Server | Volley state machine, timing windows, scoring |
| GuardBot | Server | AI defender for absent owners |
| ShopService | Server | Passes, products, receipt processing, policy checks |
| QuestService | Server | Daily quests, login calendar, Index rewards |
| Client controllers | Client | Capture, Base, Duel, HUD, Shop UI, Index UI |

### Tests

- 10,000 simulated catches: tier and mutation distribution within tolerance of CritterDefs.
- 500 simulated duels, including Guard Bot matches, with no errors.
- Two-client steal test: inventory totals are unchanged after 100 raids.
- Economy simulation of the first 60 minutes: time to each upgrade and zone.

### Analytics

Track the first-session funnel (first catch, first display, first upgrade, first
raid, first duel), day-1 return, and coin sources and sinks. Benchmark: median
day-1 retention is 10.3% even for large Roblox games (GameAnalytics 2026).

## Milestones

| Milestone | Scope | Exit gate |
| --- | --- | --- |
| M0 Setup | Repo, CLAUDE.md, Script Sync, Studio MCP and Tripo MCP connected to Claude Code | Claude Code reads the open place without changing it |
| M1 Graybox loop | Catch, display, income, upgrades and saving, built with basic parts | A 10-minute solo loop plays in Play mode. Catch distribution test passes |
| M2 Raids and duels | RaidService, DuelService, Guard Bot, shields | 500 simulated duels with no errors. Steal test shows no duplication |
| M3 Art pass | 26 models, UI kit, phone HUD, Meadow lighting | Triangle budget met. Phone emulator screenshots reviewed |
| M4 Meta and shop | Quests, Index, rebirth, passes, products, odds panel, analytics | Test purchases grant once. Funnel events arrive |
| M5 16+ release | Content questionnaire, publish to 16+, tune the first session | 100 qualifying plays reached and under-16 eligibility shown in Manage Audience |
| M6 All-ages launch | Remaining 18 critters, Reef zone, season 1, then trading | Weekly update cadence running |

### Parallel agent lanes

Lanes open after M1 fixes the shared contracts (CritterDefs, Remotes, the
profile schema). Each lane works in its own branch and lands small pull
requests. Changes to a shared contract go through one pull request at a time.

| Lane | Owns | Starts |
| --- | --- | --- |
| A Economy and data | DataService, IncomeService, QuestService, economy simulation | M1 |
| B Capture | SpawnService, CaptureService, capture controller | M1 |
| C Duel | RaidService, DuelService, Guard Bot, duel tests | M2 |
| D Interface | HUD, Shop UI, Index UI, phone layout | M2 |
| E Assets | Tripo generation, import, scale and orientation records | M3 |
| Studio operator | The single Studio MCP session: scene, merges, playtests, screenshots | M0 |

## Still open

- 2x Luck at launch (requires the live odds panel) or deferred.
- Owner: personal account or a Roblox group.
- Trademark check for "Bubble Bandits" outside Roblox.
