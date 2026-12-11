# M2 — Raids and duels

Goal: on one server, a player can walk into a rival's base, grab a displayed
critter and settle it with a Bubble Volley duel. The raider wins the critter,
or the defender keeps it and earns a coin bounty. A Guard Bot defends for an
owner who is away from the keyboard. Shields and a raid cooldown limit losses.
No critter is ever duplicated or lost. Basic parts only.

Read `docs/GDD.md` sections "Core loop", "Raids and duels", "Under-16 access"
(Design rules that follow), "Monetization" (Not for sale) and "Technical
architecture" first. All numbers come from the GDD and live in definition
modules. Numbers the GDD does not give are first-pass tuning values, marked as
such.

## Prerequisites (Connor)

1. **Server size 8.** The place is still set to 60 players, but there are only
   8 plots. Set the place's maximum players to 8 (Studio's Game Settings or
   Creator Hub; ask Claude Code to look up the current menu path with the MCP
   `http_get` tool). Needed before PR 2.
2. ~~Answer the decisions below.~~ Done Dec 10, 2026: all six recommended
   answers accepted.

## Decisions

The GDD leaves these open or ambiguous. **Decided Dec 10, 2026: Connor
accepted every recommended answer below.** Build to the recommended answers.

1. **Shield vs raid cooldown.** The GDD gives both a 60-second free shield
   after any raid and "at most one raid on a base every 3 minutes". As written
   the 3-minute rule makes the 60-second shield redundant.
   *Recommended:* after a raid, the base gets a visible shield for 3 minutes
   (one rule, shown to everyone). Alternative: 60-second visible shield plus a
   hidden 3-minute cooldown per raider on that base.
2. **"Base level" for the Guard Bot** is not defined.
   *Recommended:* base level = number of unlocked pedestals (8 to 24). Easy
   to read, and it grows with the base the bot protects.
3. **Defender who is on the server and active.** The GDD says the grab "starts
   a duel with the owner", and both players "stand at an arena".
   *Recommended:* the defender gets a 5-second "Defend!" prompt (icon and
   motion, no text needed). Accepting teleports both players to the arena.
   If they do not accept in time, the Guard Bot duels for them. The bot is
   tuned to be a bit weaker than a good player, so defending in person is
   always the better choice.
4. **Arena location.** Up to 4 duels can run at once on an 8-player server.
   *Recommended:* the world builder makes 4 graybox arena slots away from the
   Wilds and the plots. Each duel takes a free slot; both players teleport in
   and back.
5. **Shielded players raiding others.** Not in the GDD. A new player has a
   15-minute first-session shield.
   *Recommended:* raiding ends your own shield early (except the first-session
   one, which stays so new players are not punished for trying raids).
   Alternative: shields never stop you raiding.
6. **Duel emotes.** The GDD wants 8 preset emotes, but their icons depend on
   the open icon-source question from M0 (the Tripo MCP has no text-to-image).
   *Recommended:* leave emotes out of M2. Add them once the icon source is
   decided, in M3 or later.

Tuning values the GDD does not give, set in PR 1 and easy to change: the
defender's coin bounty, the volley's starting speed and speed-up per return,
the return window, the grab distance, and the Guard Bot's reaction-time
distribution.

## Out of scope

Duel emotes (see decision 6), paid shields and every other Robux purchase,
rebirth, quests, Index rewards, leaderboards, Tripo models, trading, Reef
zone, analytics events. Do not stub them.

## Rules that apply to every PR

- **No duplication, ever.** A steal is one server step: remove the critter
  from the defender, add it to the raider, then save both profiles
  (`DataService.saveNow`). Nothing yields between the remove and the add. No
  other path may move a critter between players.
- **Nobody loses critters while offline.** A defender who leaves during a duel
  keeps the critter; the duel is cancelled. A raider who leaves during a duel
  loses it, and the defender gets the bounty.
- **Duels stay skill-only.** Launcher stats and any purchase have no effect on
  a duel. Both players get the same bubble speeds and windows.
- **Server authority.** The server runs the volley clock and judges every
  return, with the same capped lag allowance as capture. Clients send only
  "return now" and render what the server reports.
- **Content.** The duel is a friendly volley of a toy bubble. A point is a
  bubble popping into sparkles, never a hit on a player. No purchase prompt may
  follow a lost duel.
- **No text dependence.** The defend prompt, the duel countdown, the score and
  the result use icons, colour and motion. Text in Strings is a backup only.

## Pull requests, in order

One at a time. Paste the diff, wait for review, merge, then start the next.

### PR 1 — Shared contracts for raids and duels

```
Read CLAUDE.md, docs/GDD.md and this task file. Change the shared contracts
for M2, and nothing else:

1. ReplicatedStorage/Shared/RaidDefs — first-session shield (15 min), shield
   and cooldown after a raid (per decision 1), grab distance, defend prompt
   time (per decision 3), defender bounty, number of arena slots.
2. ReplicatedStorage/Shared/DuelDefs — points to win (2), time cap (60 s),
   tie goes to the defender, countdown, bubble starting flight time and
   speed-up per return, minimum flight time, return window, lag allowance cap,
   Guard Bot reaction-time distribution by base level (per decision 2).
3. ReplicatedStorage/Shared/Remotes — add the remotes M2 needs, each with a
   typed payload, a validate function and a per-player rate limit: grab a
   rival's critter, accept the defend prompt, return the bubble; and the
   server reports: defend prompt, duel started, volley update, point scored,
   duel ended, shield changed.
4. ReplicatedStorage/Shared/Strings — backup text for every new message.
5. ProfileSchema — confirm the M1 fields (firstJoin, shieldUntil,
   lastRaidedAt) cover M2. Change it only if something is missing, and say
   why.

--!strict everywhere. No services yet. Show me the diff.
```

### PR 2 — RaidService and shields

```
Create Services/RaidService. A raider taps a displayed critter on a rival's
pedestal (same tap input as capture, works with touch). The server checks:
the owner is on the server, the critter is displayed (not in the Vault), the
raider is inside the owner's plot and within the grab distance of the
pedestal, the raider is not the owner, the base is not shielded or on
cooldown, and neither player is already in a duel. Then it starts the defend
prompt (decision 3) and hands the duel to DuelService through one function
call. Add RaidService.transfer(defender, raider, uid): the single steal step
from the rules above, returning whether it moved. Apply shields: the
first-session shield from firstJoin, the post-raid shield and cooldown
(decision 1), and decision 5. Show a graybox shield dome over a shielded base
and the shield time on the HUD. Add tests for every grab check and for
transfer (a critter is never on both profiles or neither). Show me the diff.
```

### PR 3 — DuelService and the duel client

```
Create a pure Services/DuelRules (the volley state machine, so tests can run
it without players) and Services/DuelService on top of it. The world builder
adds the graybox arena slots (decision 4): a platform, a podium for each
player and a scoreboard frame, with named attachment points. A duel: teleport
both players in, count down, serve the bubble, fly it between them, speed it
up on each return, judge each return on the server clock, score a point when
a return is missed, first to 2 wins, 60-second cap, a tie goes to the
defender. On the result, call RaidService.transfer for a raider win, or pay
the bounty for a defender win, then teleport both players back. Handle a
player leaving, dying or resetting mid-duel per the rules above. Create
StarterPlayerScripts/DuelController: one tap to return, a timing indicator on
the bubble, the score and timer, built in code, phone first, centre of the
screen kept for the bubble. Show me the diff.
```

### PR 4 — Guard Bot

```
Create Services/GuardBot. It duels for a defender who is away from the
keyboard or does not accept the defend prompt (decision 3). Detect away from
the keyboard on the server (for example Player.Idled; check the current docs
with the MCP http_get tool first). The bot returns the bubble using the
reaction-time distribution in DuelDefs for the defender's base level
(decision 2). It decides only from what a player's client is told (the same
volley updates), never from server-only state, and it never knows a return
window before a player would. Show me the diff.
```

### PR 5 — Tests and playtest

```
Add tests under ServerScriptService/Tests:
1. 500 simulated duels through DuelRules: player vs player with random
   timing, and Guard Bot matches at the lowest and highest base levels.
   No errors, every duel ends with a valid result within the time cap, ties
   go to the defender. Report win rates per matchup.
2. Steal test: 100 raids through RaidService.transfer on two profiles, with
   both outcomes. Total critter count across both profiles is unchanged after
   every raid, every uid is unique, and no uid is on both profiles.
3. Grab validation: each failed check from PR 2 is rejected.
Run all tests (M1 and M2) and paste the results. Then run a two-player test in
Studio. Check first whether the Studio MCP can start a local server with 2
clients; if it cannot, ask Connor to start one (Test → Clients and Servers,
2 players) and drive it from the MCP. In it: player A raids player B and wins,
B raids A back and loses, a raid on a shielded base is refused, and one duel
runs against the Guard Bot. Stop, restart and confirm both profiles came back
with no critter duplicated or lost. Show screenshots and the console output.
```

## Exit gate

- [x] 500 simulated duels run with no errors
- [x] Steal test shows no duplication and no loss over 100 raids
- [x] A two-player raid and duel works in Studio, both outcomes
- [x] A Guard Bot duel works for an away owner
- [x] Shields and the raid cooldown block raids as decided
- [x] Every new remote is validated and rate-limited on the server
- [x] All M1 and M2 tests pass

## Verified / Not verified

Checked Dec 11, 2026, on branch `m2-5-tests-playtest`.

### Verified

- **All M1 and M2 tests pass: 115 of 115**, run in Play from the server
  (`RunTests`).
- **500 simulated duels through DuelRules, no errors.** Every duel ended with a
  valid result inside the time cap plus the allowed lag, and every time-cap
  tie went to the defender.

  | Matchup | Duels | Raider wins | Defender wins | Notes |
  | --- | --- | --- | --- | --- |
  | Player vs player, random timing | 200 | 48.5% | 51.5% | 2 time-cap ties, both to the defender; average 14.4 s |
  | Random player vs Guard Bot, 8 pedestals | 150 | 60.0% | 40.0% | bot returned 65.9% of volleys |
  | Random player vs Guard Bot, 24 pedestals | 150 | 29.3% | 70.7% | bot returned 84.0% of volleys |
  | Good player vs Guard Bot, 8 pedestals | 200 (separate case) | 100% | 0% | |
  | Good player vs Guard Bot, 24 pedestals | 200 (separate case) | 98.5% | 1.5% | |

- **Steal test: 100 raids** between two profiles through
  `RaidService.moveRecord` (51 stolen, 49 kept). After every raid the total
  stayed at 20 critters, every uid was unique, no uid was on both profiles, and
  every pedestal was valid.
- **Grab validation:** all 512 combinations of the PR 2 grab checks were run,
  and every combination with a failed check was rejected.
- **Two-player test in Studio** (Server & Clients, 2 players; Player1 = A,
  Player2 = B; both profiles seeded with 3 critters). The Studio MCP cannot
  start a multi-client test, so Claude started it through computer use.
  1. A raided B (Moss Mouse) and B accepted: both teleported to arena 1, and A
     won 2-0. Moss Mouse moved to A's pedestal 4, and B's shield dome went up.
  2. A raided B again during B's shield: refused with the "base shielded"
     notice, and B got no prompt.
  3. B raided A (Pebble Pup) and A accepted: A won 0-2 as defender. The critter
     stayed, the 60-coin bounty was paid (A's coins 22,920 to 22,980), and B
     got the "shield ended by raid" notice.
  4. Guard Bot for an away owner: after B's 3-minute shield ran out, A raided B
     (Clover Fox). B had been idle for more than 120 s, so no prompt was sent:
     B got "Guard Bot is defending" and the bot figure appeared in the arena.
     A won 2-0 and Clover Fox moved to A's pedestal 5. No bot figure was left
     afterwards.
  5. A second Guard Bot duel happened by chance: B raided A (Bumblebub) and
     A's Defend prompt showed on screen but expired (5 s) before the click
     landed. The bot defended for A and lost 2-0, and Bumblebub moved to B's
     pedestal 1. A then showed a 3-minute shield.
  6. Stopped the test. The saved data matched the live state: A had seed1-1,
     seed1-3, seed2-1 and seed2-2; B had seed2-3 and seed1-2. That is 6
     critters, all unique (6 at the start). Restarted the 2-player test: both
     profiles loaded the same critters on the same pedestals, and A's shield
     was still active.
- **Console:** server and both clients showed only the known Roblox avatar
  asset warning (`rbxassetid://203785492`). No script errors.
- **Every new remote is validated and rate-limited:** all 9 ToServer remotes
  (including GrabCritter, AcceptDefend and ReturnBubble) are connected only
  through `RemoteGuard.connect`.

### Not verified, and caveats

- **The playtest was driven by Claude.** Grabs were sent as the GrabCritter
  remote after moving the character next to the pedestal (the server's
  distance check still ran). Volley returns were sent by a client script timed
  from VolleyUpdate, not by tapping the bubble. B's first accept was a GUI click
  on the Defend button through the MCP; the one real mouse click on A's prompt
  came too late.
- The Guard Bot never won a live duel (both players tapped perfectly), so a
  bot win paying the bounty was seen only in unit tests.
- The 15-minute first-session shield was not tested live (both test profiles
  were 2 hours old).
- **Guard Bot tuning is off:** a good player beats it 98.5 to 100% of the time,
  so it is much weaker than decision 3's "a bit weaker than a good player".
  Fixing it is a DuelDefs (shared contract) change for its own PR.
- Coin totals were not checked beyond the bounty.
- Real phones, touch input, 8 real players on one server and live DataStore
  load were not tested.
- Server size is still 60 players in the place settings and should be 8. Only
  Connor can change it.
