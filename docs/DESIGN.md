# Infinite Walker — Design (v1)

A top-down courier game in an endless, procedurally generated city. You walk; you deliver packages; you learn one city.

Decisions below were locked in a design interview on 2026-11-28. Treat them as constraints; change them deliberately, not incidentally.

## Core loop

1. Open the **phone** → see **3 job offers** generated around the player's current position (pickup district, drop-off district, distance, pay).
2. Accept one → walk to the **pickup** (a shop/office ~1–2 chunks away) → press **E** in its drop zone.
3. Carry it to the **drop-off** (~2–8 chunks away) → press **E** → get paid.
4. Spend money on upgrades; take longer, better-paying jobs.

## Navigation

- **Full map screen**, toggled on demand. No compass arrow, no always-on minimap.
- Drawn **directly from `CityGenerator`** (`road_pos`, `road_width`, `district_at`), not from loaded chunks → **unlimited range**. Pan + zoom.
- Shows roads (avenues wider), blocks tinted by district, parks/plazas, player, active target(s). **No individual buildings.**
- The game clock keeps running while the map is open. While it's open the player can't move or interact. WASD pans the map instead.
- Controls: **M**/Tab toggles, Esc closes, drag or WASD pans, the wheel zooms around the cursor, Space recenters on the player.
- During the pickup leg, the drop-off is shown dimmed so the whole route can be planned.
- Districts are tuned to form neighbourhoods about 10+ blocks across, so they work as landmarks on the map.
- Later options: fog-of-war hard mode, address-only jobs.

## Movement

- **Walk only — no sprint.** One base walk speed.
- Speed changes come only from upgrades (shoes, bicycle).

## Pressure: soft deadline

- Time limit ≈ `straight_line_distance / BASE_walk_speed × 1.6` (multiplier covers grid detours ≈1.3× plus map-reading time). Tune after playtesting.
- The clock starts when the job is accepted and covers both legs: distance = player → pickup + pickup → drop-off.
- On time → full pay. Late → pay decays linearly to a **25% floor**, reached at 2× the time limit. Jobs never hard-fail.
- Base pay = `$10 + $0.01/px` of that distance, +25% if pickup and drop-off districts differ. All tunables are constants in `scripts/jobs/job.gd`.
- Deadlines always use the **base** walk speed so upgrades become on-time bonuses, not difficulty resets.

## Delivery targets

- A target is `(block index: Vector2i, lot index: int)`, which is deterministic per seed, so it can be saved as a few ints.
- **Only street-facing lots with a building** are eligible. Interior BSP lots can be unreachable (building gaps can be narrower than the player).
- Each eligible lot has a **drop zone**: the strip of sidewalk directly in front of its street-facing edge. Highlighted while a job targets it.
- Interaction is **E inside the drop zone** (not auto-trigger).

## Jobs

- Generated around the player on demand, so there is no fixed depot. The city should feel endless.
- Pay scales with distance and with crossing districts.
- **Phone (P):** three offers, one in each drop-off band: short 2000–3500 px, medium 3500–5500 px, long 5500–8000 px.
  - Pickups are 200–1500 px away and prefer commercial or downtown blocks (shops and offices), falling back to any district.
  - Offers refresh when the phone is opened more than one chunk from where they were made.
  - Deadline and pay are recalculated from the player's position at acceptance.
  - A full bag disables accepting.
- The phone, like the map, stops the player moving or interacting while it's open. The clock keeps running.

## Progression (phone upgrade shop)

| Track | Effect |
|---|---|
| Shoes | +10% walk speed per tier, 3 tiers: $60 / $150 / $300 |
| Bag | Carry 2, then 3 jobs at once (route planning): $120 / $300 |
| Bicycle | $600. 420 px/s on road asphalt, 90 px/s anywhere else (sidewalks, lots, parks). **B** to get on or off; you're on it straight after buying |

Walking is 160 px/s at base. Deadlines stay based on that, so a well-used bike is the big time saver.

## Persistence

- **One city seed per save.** New Game picks a seed once. No mid-game regenerate (the `R` key is removed).
- **Autosave** to `user://save.json` on pickup, delivery, purchase, quit: seed, money, upgrade tiers, active jobs (targets + time remaining), player position.
- Single save slot in v1. **New Game** is in the phone's City tab and needs a second press to confirm.
- Saves record `CityGenerator.VERSION`. If a game update changes city generation, an old save keeps its seed, money and upgrades, but its jobs are cancelled and the player respawns, because the old targets may no longer exist.

## World life

- v1: **decorative pedestrians only**: dots wandering sidewalks, no collision.
- Later: cars in lanes (derived from `road_pos`/`road_width`), knocking you off the bike, making zebra crossings matter.

## Build order

Each step should be playable before the next.

1. ✅ Remove sprint; mark street-facing lots + drop zones in the generator (tested).
2. ✅ Job data + one debug job: drop-zone highlight, E to interact, deadline + pay. A debug job (pickup 200–500 px, drop-off 800–1200 px) is auto-assigned whenever none is active; step 4 replaces this with the phone.
3. ✅ Map screen.
4. ✅ Phone with 3 offers. *Still open: playtest the 1.6 deadline multiplier (and prices).*
5. ✅ Save/load + New Game; `R` regenerate removed.
6. ✅ Upgrade shop: shoes → bag → bike.
7. ✅ Pedestrians: 0–5 per block depending on district, looping the sidewalk in random lanes and directions.

v1 feature-complete. Next candidates from this doc: cars (World life → Later), fog-of-war / address-only hard modes (Navigation → Later options).
