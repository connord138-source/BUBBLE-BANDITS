# M0 — Setup

Goal: Claude Code can edit Luau files that appear in Studio, drive Studio
through the MCP, and reach Tripo. Nothing is built yet.

Steps were checked against Roblox's and Tripo's docs on Dec 8, 2026. Script Sync
is a beta feature and Studio menus change, so if a menu is missing, update Studio
first, then check the linked page.

- Coding harness guide: https://create.roblox.com/docs/ai/coding-harness
- Studio MCP guide: https://create.roblox.com/docs/studio/mcp
- Tripo Studio MCP: https://github.com/Tripo-Developer/Tripo-Studio-MCP

## Part 1 — Connor, by hand

1. Clone the repo and open the folder in your editor with Claude Code signed in.
2. Open Roblox Studio. Click **New Experience** (Baseplate).
3. **File → Save to File**. Save as `BubbleBandits.rbxlx` in the repo root.
   `.gitignore` already excludes it.
4. **File → Beta Features**. Enable **Script Sync**, click **Save**, restart Studio.
5. In the Explorer, right-click **ServerScriptService → Script Sync → Sync to**
   and select the top-level repo folder (not the folder inside it).
   Repeat for **ReplicatedStorage** and **StarterPlayerScripts**.
6. Open **Assistant**. Click **⋯ → Manage MCP Servers**. Turn on
   **Enable Studio as MCP server**.
7. Under **Quick connect**, turn on **Claude Code**. If it is not listed,
   restart Studio. If it still is not listed, use the JSON or CLI method in the
   Studio MCP guide.
8. Restart Claude Code. In Manage MCP Servers, check for the green indicator.

## Part 2 — Claude Code prompts, in order

Run each prompt, check the result, then move on.

### 2.1 Script Sync

```
Create a test script at ServerScriptService/Test.server.luau that prints
"Hello from Script Sync!" to the output. Do not use the Roblox MCP for this.
```

Check: `Test` appears under ServerScriptService in Studio's Explorer.

### 2.2 MCP, read only

```
Check whether the Roblox Studio MCP is connected. Use list_roblox_studios and
tell me which place is open, then list what is in Workspace. Read only. Do not
make any changes.
```

Check: it names `BubbleBandits` and lists Camera, Terrain, Baseplate, SpawnLocation.

### 2.3 End to end

```
Use the Roblox MCP to verify Script Sync end to end. Edit Test.server.luau, add
one test script in ReplicatedStorage and one in StarterPlayerScripts, start a
playtest and confirm each one's output in the console. Run
game:GetService("InstanceFileSyncService"):GetStatus(instance) for each script
and report the sync status. Tell me which file suffixes Script Sync used for the
client script and the module script. Then stop the playtest and delete all
three test scripts.
```

Check: three outputs confirmed, suffixes reported, test scripts gone.
Record the suffixes in `CLAUDE.md` under Script Sync.

### 2.4 Tripo

```
Install Tripo Studio MCP for me. Install the Skill from
https://github.com/Tripo-Developer/Tripo-Studio-MCP and connect to
https://msapi.tripo3d.ai/mcp using OAuth. Open the browser for sign-in, then
verify the tools are available.
```

Sign in to Tripo in the browser when it opens. Then:

```
Use the Tripo Studio MCP connection I just authorized to list up to two of my
model assets and two of my recent model tasks. Then read the Skill's credit
rules and tell me the current credit cost of one textured text-to-3D model and
one text-to-image icon. Do not generate anything.
```

Check: the calls succeed (empty lists are fine) and you have the two prices.
Record them below.

### 2.5 Commit

```
Commit the current state with the message "M0: Script Sync connected, Studio
MCP and Tripo MCP verified". Confirm BubbleBandits.rbxlx is not staged.
```

## Part 3 — Publishing account (Connor)

These gate under-16 access later. None of them block M1.

- [x] Government ID verification (marked done in the design doc)
- [x] 2-Step Verification (marked done in the design doc)
- [ ] Decide: pay the refundable 1,000 Robux publishing fee at release, or start
      Roblox Plus or Premium now for the 2-consecutive-month route
- [ ] Decide: personal account or Roblox group as the owner

## Exit gate

- [x] A file saved in each of the three folders appears in Studio
- [x] Claude Code reads the open place through the MCP without changing it
- [x] Tripo tools respond; textured model price recorded
- [x] First commit pushed, no place file in git

## Verified / Not verified

(Claude Code fills this in.)

- Script Sync suffixes: client = `.local.luau` (LocalScript), module = `.luau`
  (ModuleScript). Server = `.server.luau`.
- Step 2.3 (verified): all three folders sync as `SyncedAsRoot`. The test scripts
  showed up as `SyncedAsDescendant` with the right classes. Playtest output came
  from the server script, the client script (printed once) and the shared module
  required from both. Deleting the files on disk removed the scripts in Studio.
- Step 2.4 (verified, Dec 8, 2026): Tripo MCP connected over OAuth.
  `tripo_list_model_assets` and `tripo_list_model_tasks` (page_size 2) both
  succeeded and returned empty lists. Nothing was generated.
- Tripo prices come from the Skill's credit rules (Skill release 0.1.9,
  `references/credit-rules.md`). They are reference estimates, not a live quote:
  the MCP cannot read the account's balance, plan tier or actual charge.
- Tripo price, textured model (text-to-3D, 2K texture, no other add-ons):
  - HD v3.5 (`v3.5-20261108`): 30 base + 10 texture = **40 credits**
  - HD v2.5 / v3.0 / v3.1: 15 base + 10 texture = **25 credits**
  - Smart Mesh P1 (Nexus v1): 35 base + 10 texture = **45 credits**
  - Smart Mesh P2 (Nexus v2): 100 base + 10 texture = **110 credits**, paid plans only
  - Add-ons: 4K texture +10, 8K texture +20, PBR +5, HD quads +5,
    HD detailed geometry +15.
- Tripo price, icon: **not available**. The Tripo Studio MCP has no
  text-to-image tool (its image tools only make multiviews, upscale or split an
  existing image), and the credit rules have no text-to-image row. A missing row
  does not mean free.
- Open question (GDD conflict): `docs/GDD.md` (2D assets table) plans 25 assets
  as "Tripo text-to-image": 11 pass and product icons, 6 currency and stat
  icons, 8 duel emotes. The MCP cannot make them. Pick a new source and update
  the GDD in its own pull request before the first icon task. The icon price
  was dropped from the M0 exit gate for this reason.
- Not verified: the account's plan tier and credit balance, so whether a given
  model version is available to this account and affordable.
- Step 2.5 (verified): the M0 commit merged to `main` as PR #1 (`0531b66`).
  `git ls-files` lists no `*.rbxl`/`*.rbxlx` file; the place file is ignored.
