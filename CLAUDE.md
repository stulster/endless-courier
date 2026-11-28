# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project

Infinite Walker: a top-down 2D Godot 4.7 (GDScript) courier game set in an endless, procedurally generated city. There are no art assets. Everything is drawn with `CanvasItem` draw calls.

## Commands

```sh
godot --path .                                   # run the game
godot -e --path .                                # open in editor
godot --headless --path . --import               # (re)build .godot/ cache — needed after adding/renaming class_name scripts, before headless runs
godot --headless --path . --quit-after 30        # smoke-test: boot main scene, surface script errors

# tests (no framework; SceneTree scripts on tests/harness.gd; non-zero exit on failure)
tests/run_all.sh                                                       # every tests/test_*.gd
godot --headless --path . -s res://tests/test_jobs.gd                  # one file
godot --headless --path . -s res://tests/test_jobs.gd -- test_pay_curve  # one (or several) tests by name
```

A test file `extends "res://tests/harness.gd"` and lists its test method names in `_tests()`. A test that isn't listed there won't run. Test files `preload` scripts under a different constant name (`const Gen = preload(...)`) instead of using their `class_name`, because constants can't shadow global class names. Type variables with that preload constant: an untyped `var j = ...` breaks `:=` inference further down.

Controls: WASD/arrows move, E pick up/deliver, P phone (1–3 select, A/D tabs), M/Tab map (drag or WASD pan, wheel zoom, Space recenter), Esc closes either, B bike on/off, mouse wheel zoom.

Running the game writes a real autosave to `user://save.json` (`~/.local/share/godot/app_userdata/Infinite Walker/`). Probe or end-to-end scripts that instantiate `scenes/main.tscn` should set `main.save_path` to a throwaway `user://` path *before* `add_child`, and erase it afterwards. Otherwise they load, and overwrite, the player's save.

## Design

**`docs/DESIGN.md` holds the locked-in design decisions, the tuning numbers and the build order (v1 is complete).** Read it before adding gameplay, follow it, and record new decisions there. Some constraints aren't obvious from the code: no sprinting, map drawn from the generator rather than from loaded chunks, deadlines based on *base* walk speed, and only street-facing lots can be delivery targets.

## Architecture

Three layers, all in `scripts/world/`:

1. **`CityGenerator`** (`RefCounted`, pure data, no nodes): the entire layout is a pure function of `world_seed` plus global integer indices. RNGs are seeded per item via `hash([world_seed, a, b, salt])`. Nothing may depend on generation order or on which chunks are loaded. Every change must keep that property, or chunk seams break and `test_determinism` fails.
   - Roads form a jittered global grid. Road line `i` on axis 0 (vertical roads, x) / axis 1 (horizontal roads, y) sits at `i * ROAD_SPACING ± ROAD_JITTER`. Every `AVENUE_EVERY`th line is a wider avenue. `road_range()` assumes `ROAD_JITTER < ROAD_SPACING`.
   - Block `(i, j)` is the rectangle between road lines i/i+1 and j/j+1. **A block is owned by the single chunk that contains its centre** (`Rect2.has_point`, half-open), so blocks can overhang chunk bounds. `test_block_ownership_unique` enforces this.
   - Districts come from two noise fields (`district_at`, with a downtown bias near the origin). `generate_block` may then override a block to PARK or PLAZA. Lots come from a recursive BSP split (`_split`; requires `max >= 2*min` in `_lot_params`).
      - **`CityGenerator.VERSION`:** bump it whenever a seed's output changes (roads, districts, lots, RNG draw order, noise tuning). Saves store it, and on a mismatch the loader discards saved jobs and the player's position (`SaveGame.layout_matches`).
   - Interior BSP lots can be unreachable, because building gaps can be narrower than the player. `Block.lot_sides` (parallel to `lots`) records each lot's street-facing `Side`. `street_lots()` lists the lots that can be delivery targets, and `drop_zone()` returns the sidewalk strip in front of one. A target is identified by `(block index, lot index)`. Anything derived after generation must not consume the block's RNG, or existing layouts change.
2. **`CityChunk`** (`Node2D` at the origin, draws in world coordinates): builds collision (one `StaticBody2D` with rectangles for buildings and circles for tree trunks/fountains) and has two draw children:
   - ground (`z_index -10`): asphalt and road markings, **strictly clipped to the chunk rect** (`_paint`), so adjacent chunks never overdraw each other.
   - top (`z_index 0`): the owned blocks, drawn whole. Shadows are drawn before buildings within a block, and shadow/overhang length must stay below sidewalk + street width so it never reaches a neighbouring block.
   - Each chunk also gets a `Pedestrians` child (`z_index 1`): decorative walkers looping their block's sidewalk, with no collision, freed with the chunk.
3. **`CityWorld`** streams chunks within `load_radius` (Chebyshev) of the target, unloads beyond `load_radius + 1` (hysteresis), and builds at most `chunks_per_frame` per frame, nearest first. `regenerate()` builds everything synchronously and moves the target to `spawn_point()` (a road intersection, so never inside a building).

**Jobs** (`scripts/jobs/`) sit on top of the generator and never touch chunks:
- `Job` is data plus the deadline and pay rules. Its saved identity is ints only: `(block index, lot index)` for each end, plus limit, pay, elapsed and stage. Zone and building rects are *derived*.
- `JobFactory.find_target` samples a point, snaps it with `CityGenerator.block_index_at`, and picks one of `street_lots()`. `resolve()` rebuilds the derived fields with `generate_block()`, which works for any block, loaded or not.
- `JobManager` (node) owns `offers`, `jobs`, `progress` and the clock (it never pauses). `accept()` reprices with `JobFactory.price()` from the player's position, and the bag capacity is enforced. E calls `try_interact()` when the player is within `INTERACT_MARGIN` of the current zone. It holds no UI. **Every state change that should be autosaved emits `changed`** (accept, pickup, delivery, purchase), and `main.gd` saves on that signal. It clears jobs on `CityWorld.regenerated`, because targets are only valid for their seed.
- `job_markers.gd` draws the current targets at `z_index 5`, between blocks and the player.

**Progress and saving** (`scripts/progress.gd`, `scripts/save_game.gd`): `Progress` holds money, upgrade tiers and shop prices. `SaveGame` is a single-slot JSON file storing the seed, progress, `Job.to_dict()` entries and the player's position. It validates on load and drops jobs that fail `JobFactory.is_valid_target`. Remember that JSON numbers come back as floats.

**Phone** (`scripts/ui/phone.gd`, a `PanelContainer` on CanvasLayer 15, built in code): Jobs, Shop and City tabs. It calls `JobManager.accept()` and `buy()`, and emits `new_game_requested`. Number keys press the tab's `_choices` buttons in order.

**Map** (`scripts/ui/city_map.gd`, a `Control` on CanvasLayer 10; the HUD sits on 20 so the job timer stays visible): it is drawn only from `road_pos()` and `block_district()`, with per-generator caches, and never from chunks or `generate_block()`. That's what gives it unlimited range. `block_district()` and `generate_block()` share `_roll_district()`, which must consume exactly one RNG draw, and `test_block_district_matches_generate_block` checks that they agree. The map redraws only when the view changes. `ZOOM_RANGE.x` caps the number of blocks drawn per frame (about 5 ms at the minimum). The map and the phone both emit `toggled`. `main.gd` keeps them mutually exclusive and, while either is open, switches off `Player.controls_enabled` and `JobManager.interact_enabled`. Player speed comes from `Progress`: shoes scale walking, and on the bike `CityGenerator.is_on_road()` chooses between road and off-road speed.

`scenes/main.tscn` wires everything through NodePath exports. **Start-up is driven by `main.gd`:** `World.auto_start` is false in the scene, so there's no city until `main._ready` reads the save and calls `load_game()` or `new_game()`. Each of those runs `world.regenerate(seed, position)` and then `jobs.restore()`. Nothing may use `world.generator` in `_ready`, because before that point it's null. `main.gd` also owns which UI is open, the HUD and the toasts.
