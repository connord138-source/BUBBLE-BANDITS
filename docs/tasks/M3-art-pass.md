# M3 — Art pass

Goal: replace the graybox look in the Meadow with real art. 26 Tripo models
(12 critters, 4 launchers, 5 base pieces, 5 Meadow props), a UI kit, a phone
HUD and Meadow lighting. Gameplay does not change. On a phone, the busiest view
stays under 150,000 visible triangles, and Connor reviews screenshots from the
phone emulator.

Read `docs/GDD.md` sections "Asset list" (including 2D and Effects and audio),
"Under-16 access" (Design rules that follow), "Technical architecture" and
"Milestones" first. Also read the Tripo rules in `CLAUDE.md`. Face limits come
from the GDD unless a decision below changes them. Every other number is a
first-pass value, marked as such.

## Prerequisites (Connor)

1. **Server size 8.** Still open from M2: the place allows 60 players and
   should allow 8.
2. **Owner: personal account or Roblox group.** Still open from M0, and needed
   before the first upload (PR 2). An uploaded model can only be loaded by a
   game whose creator owns it (checked in the InsertService docs, Dec 11, 2026).
   If the game moves to a group later, models uploaded to a personal account
   stop loading and have to be uploaded again.
3. **Upload permission.** Uploads go through the Studio MCP
   (`open_cloud_invoke`) and need the Open Cloud scopes `asset:read` and
   `asset:write`, plus `assets/models/` approved as an upload folder in the MCP
   permissions. Claude checks first and names the exact toggles. Uploads create
   **permanent assets** on the owner's account: only the Creator Dashboard can
   archive them.
4. **Tripo credits.** Claude cannot read the balance. The estimate for all 26
   models is about 1,040 credits (see Credit plan). Confirm the account has
   enough before the first batch.

## Decisions

The GDD leaves these open or ambiguous. Recommended answers are marked. Build
to them only once Connor has answered.

1. **Tripo model version.** The M0 price table (Skill 0.1.9, estimates):
   HD v3.5 is 40 credits with a 2K texture; Smart Mesh P1 is 45. Both accept a
   face limit (HD v3.5 from 500; its default is 2,000,000, so the limit must
   always be passed). The face limit is a request, not a guarantee.
   *Recommended:* HD v3.5, standard geometry, 2K texture, no PBR, with an
   explicit face limit. Count the faces after generation, and only regenerate
   if the count is over the limit. Alternative: Smart Mesh P1, which makes
   cleaner low-poly meshes for 5 credits more per model.
2. **Which 5 Meadow props.** The GDD lists 8 for launch and 5 for M3.
   *Recommended:* tree A, tree B, rock, mushroom cluster, flower patch. These
   cover the Wilds edges and the spaces between plots. The second rock, the log
   and the pond edge come at launch (M6).
3. **Face limits for repeated pieces.** The GDD gives 3,000 to 5,000 for the
   base kit. A full base shows 24 pedestals: 24 × 3,000 = 72,000 triangles,
   plus 24 displayed critters × 3,000 = 72,000. That is 144,000 from one base,
   before the Wilds, other plots or players. That breaks the 150,000 budget.
   *Recommended (first pass):* pedestal 600, fence segment 300, collect pad
   1,000, plot sign 1,500, Vault 3,000. Critters stay at 3,000, as the GDD
   says. Launchers stay at 4,000. Every MeshPart uses
   `RenderFidelity = Automatic`, so distant meshes drop detail. PR 7 measures
   the real number. This changes the GDD's base-kit row: if accepted, a GDD
   pull request comes first, with nothing else in it.
4. **UI kit source.** The GDD says nine-slice images drawn by script and
   uploaded. Uploaded images are permanent, go through moderation, and are not
   in git.
   *Recommended:* build the kit in code: frames with UICorner, UIStroke,
   UIGradient and UIPadding, in one shared style module. That keeps it all in
   git with no uploads. Use images only for a look code cannot make, and ask
   before each upload. This changes the GDD's 2D table: if accepted, a GDD
   pull request comes first.
5. **Which launcher model a player holds.** There are 4 launcher models, but
   LauncherDefs has 4 separate stats (Range, Reload, Power, Luck), each with
   its own level. Nothing says which tier of wand to show.
   *Recommended:* the tier comes from the sum of all four stat levels, split
   into 4 equal bands. Thresholds go in LauncherDefs. It is for looks only and
   changes no stat.
6. **Icons and duel emotes.** There is still no icon source: the Tripo MCP has
   no text-to-image tool (found in M0).
   *Recommended:* no icons and no emotes in M3. The HUD uses code-drawn shapes,
   plus critter portraits rendered in a ViewportFrame from the new models (the
   GDD's portrait method). Pass, product, currency and emote icons wait for M4,
   after a GDD pull request picks a source.
7. **Lighting technology.** `Lighting.Technology` cannot be read or written by
   any script (RobloxScriptSecurity, checked Dec 11, 2026). It lives only in
   the place file, which is not in git.
   *Recommended:* keep whatever the place uses now (Claude reads it from the
   Properties panel through computer use). Build everything else about
   lighting in code: Lighting properties, Atmosphere, ColorCorrection, Bloom,
   and the default Sky. Record the technology value in this file. If it has
   to change, Connor changes it in Studio, and the task authorizes one
   `save_place` for that change only.

## Credit plan

Estimates from the M0 price table (HD v3.5, 2K texture, 40 credits each).
Retries cost the same again. Claude states the cost and waits for a yes in chat
before every batch.

| Batch | PR | Models | Credits (estimate) |
| --- | --- | --- | --- |
| 1. First 3 critters (Common, Rare, Mythic) | PR 2 | 3 | 120 |
| 2. Remaining 9 critters | PR 4 | 9 | 360 |
| 3. Launchers | PR 5 | 4 | 160 |
| 4. Base kit and Meadow props | PR 6 | 10 | 400 |
| **Total** | | **26** | **1,040** |

## Out of scope

Reef props, the duel arena, lobby models, the remaining 18 critters, icons and
emotes (decision 6), store art, the effects list (bubble particles, rarity
beam, mutation shimmer, coin burst) beyond keeping the M2 shield dome working,
sound and music, skeletal rigs, the shop, the Index, and the Guard Bot tuning
pull request (a separate M2 follow-up that can land at any time). Do not stub
them.

## Rules that apply to every PR

- **Content.** Every prompt ends with the GDD's shared style suffix:
  `chunky rounded toy-like shape, big friendly eyes, soft pastel colors,
  stylized hand-painted game asset, single object, no text`. No weapon shapes:
  launchers are toy bubble wands. Nothing scary. Check every model in game
  before it is used.
- **Prompts are recorded.** The exact prompt, model version, face limit,
  Tripo task id and idempotency key for each model go in this file.
- **Files.** GLBs go in `assets/models/<id>.glb`, named by critter or asset
  id. Each model gets a row in this file: asset id, face count, size in studs,
  the scale and rotation fix applied, and its moderation state.
- **No upload without consent.** Each upload batch is announced in chat with
  the file list and the owner account, and waits for a yes. Never upload the
  same file twice to get past a pending moderation state.
- **Gameplay unchanged.** Hitboxes, grab distance, catch timing and pedestal
  positions stay as they are. Models are visuals placed on the existing
  graybox anchors. If a model fails to load, its graybox placeholder is used,
  and the game still plays.
- **Motion by code.** Critters are static meshes. Bob, hop and squash are done
  by code on the client. No rigs.
- **Mutations by code.** Shiny, Golden and Rainbow are colour and material
  changes on the same mesh. No extra models.
- **Phone first.** Every HUD change is checked in the Device Simulator at
  phone size before the PR is shown.
- **Regression.** All existing tests pass before each PR is shown.

## Pull requests, in order

One at a time. Paste the diff, wait for review, merge, then start the next. A
GDD pull request from decision 3 or 4 goes before PR 1.

### PR 1 — Shared contract: AssetDefs

```
Read CLAUDE.md, docs/GDD.md and this task file. Add the shared definition
ReplicatedStorage/Shared/AssetDefs, and nothing else:
- One entry per M3 model: id, group (critter, launcher, base, prop), face
  limit (from the GDD and decision 3), and fields filled in later: asset id,
  scale factor, rotation fix and measured face count. Empty asset id means
  "use the placeholder".
- The triangle budget (150,000) and the RenderFidelity rule.
Launcher tier bands (decision 5) are not part of this PR; they go in
LauncherDefs in PR 5.
Add a test that every critter in CritterDefs has an AssetDefs entry and that
every face limit is a positive number. --!strict. Show me the diff.
```

### PR 2 — First 3 critters: generate, import, check

```
State the credit cost of batch 1 and wait for my yes. Generate 3 critters
with Tripo (decision 1 settings, face limit 3,000): puffkit (Common),
lantern_newt (Rare) and sunbeam_drake (Mythic). Each prompt is a short
description of the critter plus the shared style suffix. Show me the
prompts before you submit them. Save the GLBs to assets/models/ and check each
file's triangle count against the limit before uploading.
Then follow the rbx-import-asset skill: check the upload scopes and folder,
tell me the owner account and wait for my yes, upload, wait for moderation,
insert in Edit, and check geometry, textures, scale, rotation and anchoring.
Put the three next to a graybox pedestal at the size a critter should be.
Send me screenshots. Fill in their AssetDefs rows and the model table in
this file. Do not batch the rest until I have approved the style.
```

### PR 3 — Model loader and critter visuals

```
Check the current InsertService and MeshPart docs with the MCP http_get tool
first. Add a server module that loads each model in AssetDefs once at startup
(InsertService:LoadAsset in a pcall), applies its recorded scale and rotation
fix, anchors it, sets RenderFidelity to Automatic and turns off collision and
touch. It keeps the results as templates in ServerStorage. Replace
CritterPlaceholder.create's look with the template when one exists, and keep
the graybox part as the fallback. The model's pivot sits where the
placeholder's did, so hitboxes and pedestal positions do not move. Mutations
change colour and material on the mesh (check how SurfaceAppearance and
TextureID take a tint first). Add client-side bob, hop and squash for
critters in the Wilds and on pedestals. Tests: the loader falls back cleanly
when an asset id is empty or a load fails. Run all tests. Show me the diff
and a Play-mode screenshot of the 3 critters in the Wilds and on a pedestal.
```

### PR 4 — Remaining 9 critters

```
State the credit cost of batch 2 and wait for my yes. Generate, check, upload
and import the other 9 critters exactly as in PR 2, using the same settings
and the approved style. Show me the prompts first. Fill in AssetDefs and the
model table. Send one screenshot of all 12 critters side by side. Run all
tests. Show me the diff.
```

### PR 5 — Launchers

```
State the credit cost of batch 3 and wait for my yes. Generate the starter
bubble wand and 3 upgrade tiers (face limit 4,000). They are toy wands, with
no gun or weapon shape. Import them as in PR 2. Add the tier bands
(decision 5) to LauncherDefs. Show the wand for the player's tier in the
character's hand. It is for looks only and
plays no part in shot validation. It updates when a launcher stat is bought.
Run all tests. Show me the diff and a screenshot of all 4 tiers.
```

### PR 6 — Base kit and Meadow props

```
State the credit cost of batch 4 and wait for my yes. Generate the pedestal,
Vault, collect pad, plot sign and fence segment (decision 3 face limits), and
the 5 Meadow props from decision 2 (face limit 3,000). Import them as in
PR 2. The world builder places the base kit on the existing graybox anchors
of all 8 plots and scatters the props in the Wilds and between plots. Props
are kept off paths, plots, arenas and spawn points, and are placed by a fixed
seed so every server looks the same. Run all tests, including
GrayboxBuilder. Show me the diff and screenshots of one full plot and the
Wilds.
```

### PR 7 — UI kit, phone HUD and Meadow lighting

```
Load the rbx-device-simulator-lua skill first. Add a shared UI style module
(decision 4): colours per rarity tier, panel, button, tab and slot builders,
and touch-sized buttons (at least 44 points on a phone). Restyle the HUD,
capture, raid and duel UI with it, without changing what they do. Keep the
centre of the screen clear during a duel, keep the HUD clear of the thumbstick
and jump button, and do not rely on text: every message has an icon, colour or
motion. Build Meadow lighting in code (decision 7): time of day, ambient,
Atmosphere, ColorCorrection and Bloom. Read the current Lighting.Technology
and record it in this file. Then measure the triangle budget:
1. A test that computes the worst-case visible triangle count from AssetDefs
   face counts and the world layout (a full 24-pedestal base in view, plus
   the Wilds critters on screen and the nearest plots). It must be at most
   150,000.
2. The render stats in Studio at the same camera views, with screenshots.
Then take phone emulator screenshots (one phone in portrait and one in
landscape): the Wilds with a catch, a full base, a raid prompt and a duel.
Run all tests (M1 to M3). Show me the diff, the numbers and the screenshots.
```

## Exit gate

- [ ] 26 models generated, imported and recorded (asset id, face count, scale,
      rotation, moderation state)
- [ ] Every model loads in Play, and the placeholder fallback works when a load
      fails
- [ ] Triangle budget met: the worst-case calculation and the Studio render
      stats both stay at or under 150,000
- [ ] Phone emulator screenshots reviewed by Connor
- [ ] Gameplay unchanged: all M1, M2 and M3 tests pass
- [ ] Tripo credits spent match the approved batches

## Verified / Not verified

(Claude Code fills this in.)
