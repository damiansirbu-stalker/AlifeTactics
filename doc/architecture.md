# AlifeTactics Architecture

## Summary

AlifeTactics is a combat AI layer for STALKER Anomaly, for stalkers and mutants. It composes with the installed combat brain, vanilla or a third-party overhaul, and ships no vanilla script file.
It acts on X-Ray in three ways:
- Takeover: Maneuvers borrow one stalker from the engine's GOAP planner for one committed move, then hand him back.
- Veto and answer: Commitment, Conduct, Sound and Danger answer the engine's questions or deny its switches, and the engine keeps driving.
- Value write: the rank curves, Gear and the mutant parameters write per-NPC numbers the engine reads.

Two drivers run it: `at_core._run_monitor` every 200ms for stalkers near the player, and the mutant beat every 600ms inside `monster_on_update`. Every other system runs on an engine event.
Every action follows one decision model: a premise finds an opening, and his answer for that move, Intelligence x Personality drawn in the fight and held a window, says whether he takes it.
A takeover imposes and every other stalker write composes. A shared start budget bounds the stalker starts, and mutants pace by cooldowns and the after-hit hold.
It builds on xlibs, which owns every engine call that needs a guard, and on engine hooks merged into the demonized build.

![Context](img/context.png)

## Glossary

- GOAP: goal-oriented action planning, the X-Ray stalker brain. A planner picks a chain of actions whose preconditions reach its goal.
- Premise: a named check of objective state that finds an opening, a `_check_<move>` function for a mutant move, the `evaluate` operation of a maneuver.
- Trigger: the name a maneuver's premise returns for the opening it found, the `trigger=` field of `[CMB] begin`.
- Threat: the man a maneuver answers, one of the men who threaten him, set by its premise; at the takeover he becomes the stalker's enemy (`state.enemy_id`).
- Facts: what one decision reads once and its checks share, `state.facts` for a stalker and `rec.facts` for a mutant, cleared at each decision.
- Body rule: how a named maneuver moves him, read once at its pick and kept to its end (`state.body`). Aimed at by a gun, he faces that man, walks and fires;
  aimed at by nobody, he runs facing his path, weapon up. Aimed at is `_is_aimed_at`: a gun in the man's hands, not a knife, and he in its cone with a clear line.
- Answer: an individual's yes or no for one move, drawn on Intelligence x Personality at the move's first ask and held for its window, `[decision] ttl_ms`: 15 s for a stalker, 10 s for a mutant.
- Inertia: a maneuver with `has_inertia` renews its live yes while it runs, so its yes lapses one window after its last running moment (Kite, Outrange, Flee, the flanks, Assault). A step that ends on arrival or the cap with its trigger still holding renews in place, with no hand-back between steps. Distinct from Anomaly's danger inertion.
- Intelligence: `(base + per-rank x rank) / 100`, capped, the first factor of every answer.
- Personality: the faction's or species' chance for a move, the second factor.
- Panic: flee, drawn on 1 - Intelligence. A dull individual flees more.
- Wild: a bounded spread of a mutant's numbers, with no roll.
- Participant: a stalker the systems act on, `at_faction.is_participant`, every community but zombied.
- Vulnerable: an enemy who cannot answer fire now, `at_core.is_enemy_vulnerable`.
- Record: the per-individual state, `_npc_states[id]` in `at_core` for a stalker, `rec` in `at_mutants` for a mutant.
- Takeover: a maneuver's hold on one stalker through the GOAP graft. `_try_take_over` starts it and release ends it.
- `state.is_taken_over`: the takeover flag, the planner world property 188347, true while taken over.
- Gate radius: `gate_radius_m` around the player, read by `at_core.is_in_gate`. Maneuvers, Push, Pull and the mutant beat run inside it.
- Refusal: `_find_<action>_refusal`, the business gate, nil or the reason it refuses. `_can_<action>` is its engine-state part.
- Maneuver filter: the table reads before a maneuver walk, then the self check (`unfit` in the entry: no rifle and no pistol in his slots, or hurt for the moves toward the enemy), then his answer drawn last, so a maneuver filtered earlier draws nothing.
  The scope drops Counterflank in a fight with the player and every other maneuver past the gate radius.
- Liquidate: Commitment's deferral, a stalker who keeps firing past the hold cap while his enemy stays vulnerable.
- Start: one begin of an action that spends from the start budget.
- Impose and compose: the two start tiers. Impose is a takeover, compose is a write on a stalker the engine still drives (Push, Pull, Liquidate).
- Stamp: a graded script danger entry, `xr_danger.set_script_danger`, that the danger scheme reacts to.
- Effect channel: a per-NPC value more than one source feeds, combined in `at_effects_resolver`.

## Decision model

- Personality: the chances come from `[<action>]` in `at_faction_config.ltx` for stalkers and `[personality_<move>]` in `at_mutants_config.ltx` for mutants.
- Intelligence: the stalker pair keys to his rank (Combat General), the mutant pair to the map's danger tier (Mutants General, `xlevel.get_danger_tier`).
- The answers live in one xttltable per move, keyed by id, owned by `at_faction` for stalkers (`check_decision`, `get_decision`) and `at_mutants` for mutants (`_check_decision`).
  A held answer is read with the caller's time and crosses no bridge. The record teardown drops a stalker's answers, the record drop a mutant's, and a stalker back online draws again.
- A value is chosen in the fight. Keeping one for a whole stay online or for life is not good practice and is done only where nothing else can work, and each value kept names its reason here:
  the Wild numbers, the individual's body; the healing charge, drawn the first time he comes online and saved, so neither a later return online nor a load re-rolls it, until its own task moves it to first need.

A decision moment reads his answer, in one of two shapes:
- A selection filters, shuffles, then checks premises. The filter reads tables first, MCM toggle, cooldown keys, and for stalkers the scope and the rate limit, then draws or reads the answer last.
  The survivors shuffle (`xmath.shuffle_back`, Fisher-Yates), the walk checks the premises of up to `candidates` maneuvers or moves (`[at_maneuvers]`, `[select]`), and the first that fires wins.
  The walks are `at_maneuvers._select_maneuver` and `at_mutants._select_move`.
- An independent opening reads its answer after its free reads and before its engine checks: Push, Pull, the claw, the Liquidate deferral. A held no costs no engine read.

Lever shapes, by who owns the trigger:

```
shape              roll                                 members
per-opening        Intelligence x Personality, held     the maneuvers, Push, Pull, Liquidate, Conduct discipline, the mutant leaps, claw, backstrike, gravity throw, cloak
panic              (1 - Intelligence) x Personality     flee, for stalkers and mutants
wild               none, a bounded spread               the mutant ability numbers, the leap force, the steering gain
correctness        none                                 Commitment's switch denial, the danger scheme repairs, the targeting fixes
skill scaling      none, gated by is_participant        the accuracy, aim, vision and discipline curves
```

## Principles

- Everyone wants to live. Every decision tilts the fight in his favour: it lengthens his time to live, shortens his enemy's, or both.
- Compose, do not replace. A system attaches by a callback, a function patch, a DLTX overlay, a scheme patch or the takeover. A file override does not ship.
- Engine first. Where Lua cannot reach a C++ decision point, or reaches it only at a higher cost or fragile, the hook goes into the demonized build first and the mod consumes it second.
  A feature's policy stays in Lua, and the engine's defaults stay vanilla's.
  A hook is probed at load, and its feature goes inert with an INACTIVE line when the hook is absent. Hooks below lists each one.
- One decision model for stalkers and mutants.
- Mutants by capability across the roster. A mutant feature is a kind of capability, such as a leap, a telegraph or a revived dormant state, and it reaches every species whose engine class carries it.
  A species by capability table records which species carry it, and one species only proves it first.
- Emergent, not scripted. Each stalker decides from himself, his enemy and the ground, never from what his squad does, so no maneuver depends on another. Teamwork comes out of many independent decisions, as research on team AI finds it can, and as in a real fight: one man moves while another happens to be firing. The squad only tilts a chance, and the stalker's own answer still decides the move. Stalkers fight tactically as individuals, not as a scripted infantry unit.
- Policy here, mechanism in xlibs. An engine call that needs a guard, carries a hidden meaning or needs a probe goes through xcombat or xmonster (`stalker-code-standard.md`, Engine use).
  Where a guarded wrapper exists, the raw call is a defect.
- Performance first. Only correctness and base gameplay outrank it. The budget is `stalker-code-standard.md`, Performance.
- Event-driven. Work runs on a scheduled time event or a discrete engine event. A throttle placed after the dispatch of a per-frame carrier is per-frame work.
- Feed the engine. AT writes engine memory and state, and the engine runs its own combat on what was written.

## Boundaries

```
xray-monolith (C++): the planners, CEnemyManager, the sound and visual memory, the monster FSM, the hooks AT consumes
  -> xlibs: xcombat (stalkers), xmonster (mutants), xgraft (the takeover), xttltable (sliding-window counters), xslice (one item per frame)
    -> AT substrate: at_core (records, loop, budget), at_faction, at_effects_resolver
      -> AT systems, one module per MCM page group
anomaly scripts (xr_danger, state_mgr, xr_eat_medkit, xr_weapon_jam, rx_ff): patched in place by Danger, Healing, Jamming, Maneuvers
```

- A system reads the substrate through the `at_core` publics and writes the engine through xlibs.
- A system owns its own per-NPC state. The record store owns the shared combat facts.
- Observability modules read records through public getters and write no gameplay state.

## Container: the MCM tree

The container level is the MCM tree in `at_mcm.script`, 1:1 in grouping, order and names. Each MCM page is one Component section below.

![Container](img/container.png)

```
tab              page              module                  trigger
Combat           General           at_faction, at_core     the Intelligence pair; Hit reaction hold on the core loop
                 Maneuvers         at_maneuvers            the core loop
                 Commitment        at_commitment           the action-switch and cover re-pick vetoes, the body-state ask of a sudden attack
                 Conduct           at_conduct              the body-state and combat-distance asks, the take-cover event
                 Behaviors         at_behaviors            the core loop
Effectiveness    Accuracy          at_accuracy             the shot dispersion callback
                 Crossfire         at_crossfire            npc_on_before_hit
                 Reaction          at_reaction             npc_on_net_spawn, the shot callback
                 Discipline        at_reaction             npc_on_net_spawn
                 Range             none                    planned
Perception       Sound             at_sound                the hear callback, on_enemy_eval, a 500ms pass
                 Vision            at_reaction             npc_on_net_spawn
                 Danger            at_danger               the xr_danger patch
Mechanics        Healing           at_healing              the xr_eat_medkit patch, a 200ms pass
                 Jamming           at_jam                  the misfire functor
                 Ammo              at_ammo                 a 5s pass
                 Attachments       at_attachments          npc_on_item_take, a 3s pass
                 Gear              at_gear                 resolver providers, the item callbacks, a 60s pass
Effects          none              none                    planned
Mutants          General           at_mutants              monster_on_update, the 600ms beat
                 one per species   at_mutants              the same beat
Fixes                              the owning systems      locked toggles
Development                        at_debug, at_world_trace, at_world_trace_mutants, at_hud, at_test
```

The substrate has no MCM page: the record store, the faction gates, the effects resolver, the xcombat boundary and the GOAP graft.

## Runtime

```
at_core._run_monitor every 200ms: re-arm -> _update_hold -> per stalker record: dead or wounded -> clear, next
                                  -> actor_dist_sqr -> best_enemy refresh (600ms)
                                  -> at_maneuvers.try_maneuver (600ms) or at_maneuvers.run_maneuver (200ms) -> at_behaviors.update_npc
at_mutants._on_mob_update per binder tick (100ms near to 625ms far): contact lane -> adopt -> beat, once per 600ms per mutant
at_ammo._run_monitor every 5s: AP box decay
at_attachments._run_monitor every 3s: pending stalkers -> xslice, one per frame -> mount
at_gear._run_monitor every 60s: day or night flipped -> optic carriers -> xslice, one per frame -> apply_binds
at_healing._run_monitor every 200ms: limp pose and its drop checks
at_sound._run_pass every 500ms: accumulated step radius -> stamp hostiles inside it
at_world_trace (with at_world_trace_mutants), at_hud: registered only while their Development toggle is on
```

![Control loop](img/control-loop.png)

- `_run_monitor` registers from `actor_on_first_update` and re-arms after a save load, because time events do not survive a load. It re-arms first, so an error costs a pass, not the loop.
- It runs while Combat, Push, Pull, Hit reaction hold or Sneak attack is enabled (`at_core._apply_enabled`), Sneak attack only where the exe asks the body state, since it reads the best-enemy clock the loop keeps.
- `monster_on_update` is a scheduler-cadence callback, not a render frame. A cadence gate inside it is a legitimate carrier.

Lifecycle of a stalker record:
- Born at `npc_on_net_spawn`, each time he comes online. The binds of Reaction, Vision, Discipline and Gear apply at the same moment.
- Death or a wound clears the maneuver, the Push and Pull windows and the hit hold in the next pass.
- Deleted in one teardown on `npc_on_net_destroy` and `server_entity_on_unregister`.

A mutant record is adopted on its first update in reach and drops after `STALE_MS` idle, then is adopted again.

## Substrate

### Combat record store

Does: holds one record per tracked stalker, the reverse threat index and the start budget (`at_core.script`).
Changes: nothing in the world.
Stops: the record dies in the teardown above.

```
_npc_states[id] field           writer                    meaning
id, ran_at{}                    at_core (net_spawn)       identity, the per-check clocks
hit_at, hit_by                  at_core (hit)             the last landed hit: time and shooter id
reloading, reload_at            at_core (reload edges)    the reload window, from the engine reload events
actor_dist_sqr                  the loop                  squared distance to the player
best_enemy_id, best_enemy_at    the loop                  the engine's selection, refreshed every 600ms
best_enemy_since                the loop                  when that selection last changed
is_taken_over, maneuver, dest, enemy_id  at_maneuvers     the takeover flag, open maneuver, destination, committed enemy (written by `_set_enemy` alone)
body                            at_maneuvers (takeover)   the body rule's read for the open maneuver, nil for an entry with its own body
rate_starts                     at_maneuvers (start)      per-maneuver starts inside rate_limit_sec, an xttltable counter
cover_lvid, turned_at, reload_orders, reload_pending, pickoff_stance, flee_smart_id  at_maneuvers_logic  the maneuvers' own fields: the claimed cover, Counterflank's turn, the reload orders, Pickoff's stance, Flee's camp; release_cover and clear_state clear them
push_*, pull*                   at_behaviors              the open press and pull windows
```

- `_best_enemy_of` maps a target id to the stalkers holding it as best enemy. The loop writes both directions. A reader takes candidates from `get_threats` and checks its predicates live.
- The start budget `_starts` is a sliding-window counter (xttltable) in four buckets, tier (impose, compose) x target (player, NPC).
  `[at_core]` in `at_maneuvers_config.ltx` sets it. Only a start spends.
- The budget publics are `check_start`, `add_start`, `get_bucket` and `can_start`. The record publics are `get_combat_record`, `get_combat_records` and `get_threats`.
  The predicates are `has_recent_hit`, `is_enemy_back_turned`, `is_enemy_vulnerable`, `is_in_gate` and `check_chance`.
  `create_config_reader(path, section)` gives every system the readers of its LTX section over `xltx`, read_int and read_float with a default, and the handle for string keys.

`is_enemy_vulnerable` answers whether an enemy can return fire now:
- Any enemy: a back turned on the asker.
- The player: the weapon block terms (`xcombat.get_block_reason`: unarmed, reloading, empty magazine), sprinting, climbing.
- A stalker: the block terms, a playing animation (`xcombat.is_body_busy`).
- A mutant: not covered.

### Faction gates

Does: holds every stalker answer, Intelligence x his faction's chance drawn in the fight and held `[decision] ttl_ms`, and owns the rank cache every AlifeTactics rank read goes through (`at_faction.script`).
Changes: nothing in the world.
Stops: a zombied stalker takes part in nothing. `is_participant` is the universal filter.

```
is_participant(npc)                    community ~= zombied
check_decision(id, action, now_ms)     the held answer, else a draw of min((int_base + int_rank_pct * rank index) / 100, [caps] intelligence)
                                       x [<action>] for his faction, else default, else 1.0; flee on 1 - Intelligence; held one window
get_decision(id, action, now_ms)       the live answer or nil, never draws, for an early exit before engine reads
reset_decision_ttl(id, action, now_ms) a live answer kept one window from now, the inertia of a running maneuver
get_decision_ttl(id, action, now_ms)   the ms left, -1 when none, the decision_ttl_ms trace field
remove_decisions(id)                   drops one stalker's answers, from at_core's teardown and the unregister handler
get_rank(npc)                    { rank, tier, index } from the loaded rank table, index the tier's 0-based place in xcreature.RANK_TIERS
clear_rank(id)                   drops one record
build_rank_curve(tbl, base, pct) the one projection of a rank curve pair onto the 8 tiers, for Accuracy, Reaction, Vision and Discipline
```

The rank cache is an xttltable keyed by id with a 10-minute real-time lifetime, and `server_entity_on_unregister` drops a record.
A rank change shows within about 11 minutes, since rows leave only in the sweep a `set` runs. A stale rank is accepted. `at_test` clears the record after it writes a rank.

### Effects resolver

Does: combines each effect channel and owns its engine write. It is a registry of Strategy providers (`at_effects_resolver.script`).
Changes: `set_view_distance_factor` and the aura at `npc_on_net_spawn`, hit power on before-hit, dispersion on the shot callback.
Stops: a single-source value stays in its owning module.

![Effects fan-in](img/effects-resolver.png)

```
effect           combine   sources
DAMAGE_DEALT     max       at_gear: electro, quest-special
DAMAGE_RESIST    min       at_gear: gravi, ballistic plates, the chemical interim
SHOT_DISPERSION  min       at_accuracy: the rank curve; at_gear: thermal
VISION_RANGE     max       at_reaction: the rank curve; at_gear: binoculars by day, night vision by night
AURA             OR        at_gear: any artefact class
```

- `register(effect, fn)` adds a provider, `resolve(npc, effect)` combines, `apply_binds(npc)` re-applies the effects bound at `npc_on_net_spawn` after a source invalidates its cache, and on the Gear pass when day turns to night or back.
- A provider walks the NPC on its first call and caches in its module. The `net_spawn` applier is the first caller, so the walk stays out of the hit and shot callbacks.
- The aura particle has no stop path, because `stop_particles` trips the engine bone assert on a non-renderable bone. It dies with the game object.

### xcombat boundary

Does: issues the combat commands and reads that need a guard, a meaning or a probe, one primitive per call.
Changes: weapon state, aim, movement, cover search, the cover reservation, the takeover.
Stops: it is stateless. AT owns when, whom and which maneuver. The primitive surface is in the xlibs architecture.

### GOAP graft

Does: gives the takeover a control point in the stalker's GOAP planner. While `state.is_taken_over` is up, the planner reaches its goal only through AT's action.
Changes: an evaluator, an action and a block precondition on the motivation manager, once his logic is ready.
Stops: a companion is excluded while `combat_ignore_companions` is on.

![GOAP graft](img/goap-graft.png)

```
npc_on_net_spawn -> at_maneuvers._register_graft -> xgraft.register_takeover(npc, SPEC), deferred until the logic is ready
  SPEC.gate -> the evaluator reads state.is_taken_over; SPEC.on_begin -> _start_maneuver; SPEC.on_release -> _on_release
take over 188347 true    apply_takeover_block makes the blocked actions unselectable, initialize starts the maneuver
release   188347 false   vanilla resumes from where the stalker stands
```

When each side runs, X-Ray's clock against ours:

```
X-Ray, every 100-250 ms per creature: CGameObject::shedule_Update
  -> CScriptBinder::shedule_Update, before Think
       stalker: motivator_binder:update -> the state manager's update, under the takeover only its end action fires -> npc_on_update
       mutant:  generic_object_binder:update -> monster_on_update -> at_mutants: contact lane every update, beat every 600 ms
  -> Think
       stalker: CPlanner::update -> solve: the last plan's properties re-read, ours (state.is_taken_over) among them, and a changed one replans
                -> on a new plan head: finalize the old action, initialize the new -> execute the current action, ours empty
                -> movement update: the destination, pace and stance written to him take effect
       mutant:  memory, squad -> FSM: StateMan->update selects and executes a state
AlifeTactics, one time event every 200 ms: at_core._run_monitor over every stalker record
  not taken over: every 600 ms a maneuver may be picked -> state.is_taken_over up -> his next Think initializes our action -> _start_maneuver
  taken over:     every 200 ms execute re-applies the body, check_end may drop state.is_taken_over -> his next Think finalizes it -> _on_release
```

- `initialize` clears animations, sets path, direction and danger mental state, registers in combat, then calls `SPEC.on_begin`.
- `apply_takeover_block` blocks the vanilla combat, danger and cover planners and the monolith, zombied, camper and facer sub-schemes (`xgraft.get_blocked_planners`).
  It runs on each takeover, per NPC, because a world property added twice to one action throws (`condition_state_inline.h`, `CConditionState::add_condition`).
- 188347 sits off the vanilla property id range.

## Rules and invariants

- A maneuver or behavior that neither lengthens his time to live nor shortens his enemy's does not ship.
- A maneuver clears the trigger that started it. A trigger the maneuver cannot clear picks the same maneuver again, and the stalker loops on it. The `trigger_cleared=` field of the `[CMB] end` trace checks it.
  When the need still stands, the line names the threat (`still=`), whether it is the committed enemy (`same=`), and his spot's openness toward the committed enemy (`stand=`, `crouch=`).
- Gates are named, not inline: `_can_<action>(obj)` for engine state, `_find_<action>_refusal(...)` for the business gate, `_try_<action>` for one refusal check then the act.
  An answer is a named read, `at_faction.check_decision` and `_check_decision` in `at_mutants`, drawn after the table filters, so a filtered move draws nothing.
- Each `_npc_states` field has one writer.
- A stalker taken over proposes no switch, and neither Commitment, Conduct nor Behaviors reaches him. Maneuvers take precedence.
- Every hold has its release. A toggle-off releases what its system holds live.
- Debug is free when off. A trace gates on `at_debug.is_on()`, an integer compare, and the timers are null objects.
- A vanilla or xray fix appears on three surfaces: the readme under Fixes, the changelog as a Fixed vanilla bug line, the MCM Fixes tab.
- The MCM defaults in `at_mcm.script` are the only copy of the rank curves.
- `at_<system>.script` holds the logic and `at_<system>_config.ltx` the numbers. A `_config.script` exists where LTX cannot hold the shape, as the maneuver catalog references methods.

## Combat

The scope of Maneuvers, Push and Pull:
- Inside the gate radius.
- Against a human target, the player or a stalker, and never for a zombied stalker.
- A wounded man (`xcreature.is_wounded`) is neither an actor nor a target until he stands. The vanilla finisher handles him.
- Fights against mutants and fights past the gate radius stay vanilla.

### General

Does: holds the stalker Intelligence pair, `int_base` and `int_rank_pct`, capped at `[caps] intelligence` in `at_faction_config.ltx`.
Changes: the first factor of every answer `at_faction.check_decision` draws.
Stops: nothing else reads the pair.

The page also holds Hit reaction hold (`combat_hit_hold`), a fix for every tracked stalker, maneuvering or not. Its code sits in `at_maneuvers.script` on the core loop.
- `npc_on_hit_callback -> _on_hit` raises `xcombat.set_movement_hold` on a staggering, flinching or standing stalker. The engine mover keeps him in place with his path intact.
- `_update_hold` runs first in every pass and releases the hold once the hit reaction ends. The option sweep releases every hold when the toggle goes off.

### Maneuvers

Does: takes over one stalker through the GOAP graft for one committed, time-boxed move, then hands him back.
Each maneuver of the catalog is a Strategy: an object in `at_maneuvers_logic.script` with up to five operations, and an entry in `at_maneuvers_config.script` with its state as data.
`at_maneuvers.script` holds the context, and the catalog alone names the maneuvers. The two meet only through the catalog entry and the facts the context hands each operation, and each module clears the facts fields it writes.
The takeover machinery is the context. It runs the selected maneuver through these operations, whichever the catalog entry is.

```
operation          asked                               returns                        whose word
evaluate           in the selection                    the trigger's name, or nil   X-Ray: an evaluator's evaluate
find_destination   right after its evaluate held       a level vertex, or nil         ours; X-Ray says dest
execute            every update phase while open       the applied fire and its reason  X-Ray: an action's execute
check_end          every end check while open          a reason, or nil               ours; X-Ray has no such hook
format_end         the end line, when tracing          fields of the maneuver's result  ours, a trace only
```

- `evaluate` and `find_destination` take `(npc, enemy, state, tg, facts)`, and `execute` takes `(npc, enemy, state)`, its body read from the record, and `check_end` takes `(npc, enemy, state, tg)`.
- X-Ray's `evaluate` returns a boolean. Here it returns the trigger's name, which the trace and the stuck guard read.
- `evaluate` reads tables, the facts and cheap engine state, and sets the threat it answers. A search or a ray belongs to `find_destination`, which may claim a cover.
- The maneuvers share one `execute`, `at_maneuvers.execute_state`, which applies the body the body rule read, else the entry's fire, posture, movement and facing.
  Reload cover's own `execute` orders the reload first, then calls it. Pickoff's own `execute` takes his stance from the cover posture, then calls it with that stance.
- An action's `initialize` and `finalize` belong to the graft: the start and the release are the machinery's, the same for every maneuver.
Changes: destination, fire intent, posture, movement and facing, set once and re-applied on the update check.
Stops: one open maneuver per stalker, bounded by the impose budget, ended on arrival, the cap or a broken premise, cleared on a wound, death, going offline and release.
In an emission or a psi storm (`xlevel.is_surge()`) with Emission override on (`combat_emission_override`), no maneuver starts and the open one ends with reason `surge`.
Maneuvers is the only AT system that writes a destination (`xcombat.set_destination`). The hit hold keeps running, because `_update_hold()` runs before the begin and end checks.

```
select (try_maneuver -> _run_selection):
  _find_combat_refusal: the Combat toggle, not a companion
  fighting: a live best enemy or a recent hit; a wounded enemy counts as none; the enemy is the player or a stalker; inside the gate radius
  _find_takeover_refusal: the graft registered, outside smart cover, no stagger, overlay animation or flinch (`xcombat.is_body_busy`), budget left
  _select_maneuver -> _filter_maneuvers -> _find_refusal: scope -> toggle -> rate limit -> unfit -> his answer -> shuffle -> evaluate -> find_destination
  _is_stuck -> _try_take_over -> _add_stuck_start: spend a start, renew an inertia answer, apply_takeover_block, raise the takeover flag, stamp maneuver, destination, committed enemy
update (run_maneuver -> _update_maneuver): skip while reloading or in a hit reaction; try_tactical_reload, then execute, which re-applies the maneuver's state
       tactical reload: while he does not see his enemy, the reload order at X-Ray's line (`xcombat.get_reload_threshold` x his magazine), skipped by a stationary or STOW entry and by Reload cover's own near-empty order
end    (run_maneuver -> _try_stop_maneuver): renew an inertia answer, sample the closing speed, then check_end, arrival or the cap; a downed enemy is replaced by `_try_change_enemy`, and only nobody standing ends it
       an inertia step that ends on arrival or the cap -> _try_renew_maneuver: the filter and the walk for this maneuver, a new spot over 2 m away, one more start; renewed, the takeover stays up
```

```
maneuver      need                                            destination                          fire; move     ends on
counterflank  the player close, the committed target farther  holds, aims at the player            FIRE; STILL    X-Ray targets the player; once turned,
                                                                                                                  the player unseen or the old target seen
reload_cover  a fresh reload, or 7 rounds or fewer in a        good cover in reach, else any;       body rule      at the cover with a full
              magazine of 20 or more; a man aiming at him     never nearer the watcher than his                   magazine, or the cap
              or watching him                                 distance or the watcher's optimal
flee          hurt or unarmed, a threat in reach, the last    a smart 150 m or more away with no   STOW; RUN      arrival or the cap; a step
              man; on its 1 - Intelligence                    enemy squad, within 45 degrees of                   that ends with the start still
              check                                           away from every threat in reach,                    holding renews toward the
                                                              else 90; later steps keep it                        same smart
retreat       hurt or unarmed, his spot exposed to a threat   the best cover behind him, else a    body rule;     arrival or the cap
              in reach; or just hit in the open by a human    clear lane back                      unarmed runs
              enemy he sees                                                                        facing his path
kite          a threat too_close: inside his weapon minimum   a clear lane back past his minimum   FIRE; WALK     arrival or the cap
outrange      the enemy outranged him: inside the enemy's     concealed cover past the enemy's     FIRE; WALK     arrival or the cap
              effective, whose reach x 1.2 stays short of     effective, else a clear lane to it,
              his optimal                                     unless the enemy closes faster than
                                                              or as fast as his backward walk
pickoff       stalled, and he outranges the enemy             holds, crouched while Conduct's      single; STILL  the safe shot gone: unseen, under fire,
                                                              crouch-eye ray is clear                             aimed at (`_is_aimed_at`), or back in the enemy's reach
change_cover  hit within 2 s by a human enemy he does not     good cover in reach, else any;       body rule      arrival, the shooter seen, or the cap
              see, placed where his memory puts him           the cover search toward that spot
full_auto     a seen threat too_close, an automatic, more     holds                                all rounds;    the magazine empty, the threat unseen,
              rounds left than X-Ray's longest close burst                                         STILL          or the cap
fighting_flank a static fight, the enemy inside his range,    a point half his reach across the    body rule      arrival or the cap; the end line reads
              perceived him within hit_fight_ms, his spot     line on the enemy's unwatched side,                 whether the enemy's spot still hides
              covered toward him, on the navmesh              the cover search there                             him (enemy_covered_here)
stealth_flank the enemy has not perceived him for             the same point and cover search,     READY; CROUCH  arrival, the enemy perceives him, or the
              hit_fight_ms, he perceived the enemy within     at his crouched reach                WALK           cap; enemy_covered_here on the end line
              X-Ray's blind-fire window, the rest as above
assault       the enemy he tracks past his own effective      a point half his reach toward the    body rule      arrival or the cap; the end line reads
              range, no hit on him within 2 s                 enemy, the cover search there                       whether he stands in his range (in_range)
```

Every maneuver ends when its condition ends, and `maneuver_max_ms` (8 s) is the one safety cap for all of them.

Every moving maneuver searches only what he can reach, since a destination cut short leaves the need standing (`_get_reach_m`):
- Reach is the pace's speed, times the time budget, times the share kept for the route.
- The pace is the body rule's where the maneuver takes it, else the entry's.
  Facing the enemy, its speed is the least of its backward and sideways keys, since the legs turn to match the path; facing the path, its forward key (`_get_pace_speed`, `xcombat.get_move_speed`).
- The time budget is `reach_ms`, else the cap. Reload cover's budget is the reload, `reload_cover_reach_ms`.
- The share is `reach_straight_frac` 0.9 for a lane checked straight by a ray, and `reach_path_frac` 0.7 for an X-Ray path to a cover, which may bend.
- Retreat's radii and lane are held inside the reach (`_compute_radius`), and the cover search's radius is the reach. Flee is outside the rule until its redesign.

The cover search, `_find_maneuver_cover`, is one meaning of cover for the maneuvers that move to cover, Reload cover, Change cover, the flanks and Assault:
- `xcombat.find_good_cover`, else `xcombat.find_any_cover`, toward the threat, inside his reach, or inside half of it around the point of a flank or an Assault; no cover, no start.
- Any direction, but never nearer the threat than the smaller of his distance and the threat weapon's optimal range (`give_ground`).
- `max_dist` is the threat's distance to the search centre plus the reach, since the finders otherwise cut covers past 30 m from the threat.

The three range maneuvers read one label, `xcombat.compute_range_state(my_kind, his_kind, dist)`. The labels leave a margin against one enemy, so Outrange and Pickoff never hand a stalker back and forth.
Maneuvers are choices: several may answer the same moment, the way a man in a real fight could solve it more than one way, and the shuffle, the roll and his faction's Personality pick (Kite and Full auto, back off or empty the magazine, are one such pair).
Kite reads only its first test, his own minimum, through `xcombat.get_range_band`.
- Kite and outrange share `_find_back_lane`. It takes only a lane xlibs can find inside his straight reach, aimed at the goal, then halfway to the line, the goal less `kite_clear_m`.
  Each refuses a lane end where its own trigger holds against any threat: kite too close, outrange too close or outranged.
  The lane comes from `xcombat.find_back_lane`: straight back, then 45 and 90 degrees to each side, each heading at the length that ends at the maneuver's distance,
  and only an end past its line, that distance less `kite_clear_m`, is taken.
- Outrange goes back past the enemy's effective distance by `kite_clear_m`, where its need ends, and no farther. It is refused while the enemy closes faster than the backward walk, and a missing speed sample passes. It first asks `xcombat.find_good_cover` for concealed cover at least that far
  from the enemy, within his path reach and inside his own effective range, reserves it, and falls back to the lane.
- Outrange reads the enemy's closing speed from `_update_closing_speed`: his step between two selections along the line from where he stood to the stalker, so a sideways step reads 0. Only the selection samples it.

One maneuver end to end, `reload_cover`:

```
xcombat.on_reload_start -> at_core._on_reload_start: state.reloading, state.reload_at
core loop -> try_maneuver -> _run_selection -> _find_takeover_refusal -> _select_maneuver, his reload_cover answer yes
  _filter_maneuvers keeps it -> reload_cover.evaluate: a fresh reload edge, else near_empty: 7 rounds or fewer in a magazine of 20 or more
  reload_cover.find_destination: near_empty needs spare ammo (xcombat.has_spare_ammo) -> _read_body: the closest threat aiming at him, the body face,
    else the body path_up and the closest threat that sees him (xcombat.is_in_sight) -> set as the threat -> _find_maneuver_cover
_try_take_over: an impose start -> state.body from the facts -> apply_takeover_block -> state.is_taken_over true -> the graft's initialize -> _start_maneuver
run_maneuver -> _update_maneuver: skipped while reloading; reload_cover.execute: near_empty orders xcombat.start_reload while the gate holds, then execute_state
run_maneuver -> _try_stop_maneuver: reload_cover.check_end at the cover, not reloading (xcombat.is_reloading), the magazine full; or the cap
  -> _on_release -> state.is_taken_over false, and vanilla resumes where he stands
```

- Counterflank applies to a stalker fighting someone else. Every maneuver applies per faction through his answer.
- Retreat clears "hurt and exposed" on arrival, and reload cover clears its trigger once he is at the cover with a full magazine.
- The reload order is `_try_reload_order`: `xcombat.start_reload` while he is not reloading, his rounds are at or under the line and he carries spare rounds, on every update.
  A single order starts no reload about one time in five, and the gate alone stops the repeats: a reloading stalker skips the update, and a full magazine is over the line.
- Retreat's exposure test is `xcombat.is_concealed` at the floor `xcombat.find_good_cover` picks by. Without concealed cover in reach, retreat takes a clear lane back (`xcombat.find_free_lane`).
- The committed enemy is the man the maneuver's need is about, so he faces that man and not whoever X-Ray picks between two updates. X-Ray still picks the fight's targets, and AlifeTactics drives only the body.
  `_set_enemy` is the one writer of `state.enemy_id`, the role of X-Ray's `CEnemyManager::set_enemy`, with one `[CMB] set_enemy` line per change. `_try_change_enemy`, the role of `CEnemyManager::try_change_enemy`, checks him on each update and end check:
  - start and each renewal: the threat the need found, the player for Counterflank, else X-Ray's target (`_get_enemy_id`);
  - while he stands the committed enemy never changes, so the aim does not switch between men mid-move;
  - once he is dead, offline, released or down wounded: the man the need finds now against X-Ray's standing target, else that target, and the maneuver runs on to its own end;
  - while X-Ray has not re-picked yet, its target still the fallen man, another dead or downed man, or none (cleared when the lock went offline), the update and end checks skip the pass for at most one select period (`state.wait_at`); X-Ray re-picks at its next enemy update, every 100 to 250 ms;
  - nobody standing after that wait: the maneuver ends `enemy_lost`, and the vanilla finisher takes a wounded man.
  Retreat's hit path skips a downed shooter.
  Counterflank's end alone reads the enemy X-Ray holds now (`_get_xray_enemy_id`).
- Fire intent goes through `xcombat.set_combat`. A reloading weapon degrades it to READY, because a fire goal mid-reload cancels the engine reload.
- Each catalog entry names its facing, and `execute_state` passes it, or the body rule's, to `xcombat.set_combat`, which only applies the facing it is given. Flee, weapon down, faces its path.
  Every other entry faces its committed target, firing or not, and the entries the body rule names take its body.
  An entry without a facing is dropped at load with one warn line, since `set_combat` refuses a call without one.

The body rule sets how a named maneuver moves him. Damian names its entries one by one, and every other entry keeps its own fixed body.
It is read once at the pick (`_read_body`) and kept to the end, a renewed step included.

```
takers   Reload cover, Retreat, Change cover, Fighting flank, Assault
case 1   a man aims at him, from any distance     faces that man, walks, fires          BODY_FACE, the aimer kept as state.face_id
case 2   nobody aims at him                       runs facing his path, weapon up       BODY_PATH
case 3   no enemy can reach him                   the Out-of-range run, long gun slung   ruled, no taker
aimed    _is_aimed_at: a gun, not a knife, facing him inside pickoff_targeted_deg, a clear line
facing   execute_state faces and fires at state.face_id while he stands, else at the committed enemy
```

- The man of case 1 can be another than the committed enemy the need is about: Change cover's need is an unseen shooter, and he faces the man who aims at him.
- An unarmed man on Retreat always takes case 2, since he has nothing to answer with.
- The maneuvers that carry him toward or around the enemy, the two flanks and Assault, refuse an unarmed or a hurt man in the filter (`unfit`).
- The flanks' side is the one the enemy does not face (`xcombat.get_facing`); head-on, inside the aimed-at cone, his squad place picks it (`xcombat.get_squad_ordinal`).
- Their reach is the body's pace, so Stealth flank's crouched walk reads the crouched keys; an entry may add fields to its end line (`format_end`).

Inertia keeps a maneuver going while its need keeps coming back, Kite, Outrange, Flee, Fighting flank, Stealth flank and Assault (`has_inertia`).
Fighting flank's need needs a static fight again, so its next step is a new start on the same held yes; Kite, Stealth flank and Assault renew in place while their trigger holds.

```
answer   every start and every end check restarts the held answer's window (at_faction.reset_decision_ttl); the yes lapses one window after the last running moment, 15 s
renewal  a step that ends on arrival or the cap with its trigger holding renews in place (_try_renew_maneuver)
         the filter and the walk for this maneuver alone, a new spot over 2 m away, one start from the budget and the rate limit
hold     the takeover stays up, with no hand-back between steps; the first step's body and the man it faces go on,
         and the committed enemy is the threat the renewal found (_set_enemy)
```

- The burst shape patches `state_mgr_weapon.get_queue_params` (`_compute_queue_params`): size and pause rolled per query inside the engine's per-weapon band, times the Discipline factors, except Pickoff's fixed band of single shots 1.5 to 2 s apart and Full auto's burst of every round left with no pause.
  A stalker outside a maneuver passes through unchanged.
- The stuck guard (`_is_stuck`) refuses a start that repeats the last one in place: the same trigger, within 2 m, `stuck_limit` times. Only a start counts (`_add_stuck_start`), so a maneuver the budget refuses counts nothing. It skips a maneuver whose entry says `is_stationary` (Counterflank, Pickoff, Full auto), since standing in place is what it does. The rate limit (`_is_rate_limited`) refuses a maneuver a stalker started too often, wherever he stands.

### Commitment

Does: holds a stalker on a winning fire action, and refuses xray's sudden attack outside a fight's opening. It is a veto on three engine hooks.
Changes: it answers deny on a proposed action switch or cover re-pick, and writes the combat planner's `UseSuddenness` false.
Stops: it only refuses, and xray picks the next action. A transition that does not leave a fire action passes.

```
npc_on_combat_action_switch (xcombat.on_action_switch) -> _on_action_switch: flags.allow = false (at_commitment.script)
  kill_enemy, kill_if_not_visible -> take_cover                    : held while he sees the enemy, the lane is clear (can_kill_member), fire_make_sense
  kill_enemy, kill_if_not_visible -> get_ready_to_kill             : held while he sees the enemy, the lane is clear (can_kill_member)
  detour_enemy -> take_cover                                       : held while blind, released on sight
npc_on_best_cover_repick (xcombat.on_cover_repick) -> _on_cover_repick: denies the swap that clears InCover
npc_on_combat_set_body_state (xcombat.on_combat_body_state) -> _on_combat_body_state, the sudden_attack operator only
  the first ask of a sudden attack -> _find_sudden_attack_refusal -> late or far -> xcombat.stop_sudden_attack
```

- `kill_enemy` requires `InCover` (`stalker_combat_planner.cpp`, `CStalkerCombatPlanner::add_actions`), and a re-pick clears it before the exit is proposed.
  Holding the cover keeps the exit unselectable.
- `commitment_hold_s` caps one continuous refusal. An allowed switch resets it.
- At the cap, Liquidate defers while `at_core.is_enemy_vulnerable` holds (`_try_extend_hold`), never on a downed enemy, whom the vanilla finisher takes. It needs an at_core record and refuses a companion while `combat_ignore_companions` is on, one recruited after he came online too.
  The first deferral reads his liquidate answer before the vulnerability read and spends a compose start. A no or a dry bucket ends the hold.
- xray sets `UseSuddenness` at every start of the combat planner, a maneuver's hand-back included, keeps it while the enemy does not see him and no group member is in combat,
  and with it on `sudden_attack` is the only open action: a straight walk or run to the enemy's remembered position (`stalker_combat_planner.cpp`, `CStalkerCombatPlanner::initialize`).
  xray asks nobody before it, so the body-state ask every tick of that action makes is the event, and the write is the refusal.
- Sneak attack (`commitment_sudden_attack`) keeps a sudden attack only as an opening from close by behind the enemy's back. `late`: the record holds this same enemy, refreshed within `sudden_attack_opening_ms`,
  and selected longer ago than that. `far`: the remembered position is past `sudden_attack_max_m`, xray's own measure. `facing`: the enemy does not have his back turned (`at_core.is_enemy_back_turned`). A record that is stale or names another enemy reads as an opening.
- The verdict is kept per stalker in `_sudden_attack` and reused for asks closer than 1 s, so an allowed one runs on: every ask is answered crouch, and a hit landed since its start turns the verdict to `hit` and stops it. Any enemy counts, as for the two vetoes.
  `get_recent_sudden_attack` hands the debug HUD that verdict for 4 s, the `get_recent_hold` shape.

### Conduct

Does: cover posture, weapon spacing and the pace to cover on stalkers the engine drives. It is an Observer on two engine asks and one engine event.
Changes: the body-state answer, the combat-distance band, and the movement type of a crossing to cover.
Stops: the callbacks skip a stalker taken over.

```
npc_on_combat_set_body_state -> _on_combat_body_state (at_conduct.script)
  hold_position only; rifles and snipers, experienced and up, the discipline roll; stand at close range
  the decision held for decide_ms: crouch when the crouch-eye shot ray is clear (xcombat.has_shot_obstacle), else stand
npc_on_get_min/max_combat_dist (xcombat.on_get_min/max_combat_dist) -> the engine's band answered from xcombat.WEAPON_RANGES
  maximum: his weapon's effective for every armed stalker; minimum: its optimal for a disciplined one, dropped while his Push band is open
  neither ever under the engine's value; then the Push cap and the Pull band apply as overlays
npc_on_take_cover_destination (xcombat.on_take_cover_destination) -> _on_take_cover_destination, once per new cover point of take_cover
  a disciplined participant with an enemy selected, the crossing cover_run_min_m or longer, his vertex not concealed toward the enemy (xcombat.is_concealed, LENIENT)
  -> npc:set_movement_type(move.run); otherwise X-Ray's walk stands
```

- The engine refuses a cover past the maximum only when it is farther than he stands, so a 20 m maximum pulled every pick inward. The effective maximum ends that.
- The minimum refuses only covers closer than he stands, so the disciplined hold their distance and the rest may close in.
- The posture decision is held because the engine asks several times a second and the crouch line flips.
- Cover run (`conduct_cover_run`): `take_cover` sets walk when it starts and writes the movement type again only close to the cover (`stalker_combat_actions.cpp`, `CStalkerActionTakeCover::execute`),
  so a run set at the event holds for the crossing. The weapon stays up. The look-out step keeps X-Ray's pace.

### Behaviors

Does: Push presses a stalker whose target cannot answer. Pull pulls back a stalker in his own weak moment while his target stays strong.
Changes: Push raises the fire queue and tightens the cover maximum. Pull raises the cover minimum.
Stops: each write reverts within a pass when its cause clears. A stalker taken over does not press or pull.

```
at_core loop -> at_behaviors.update_npc per record
Push (_update_push_npc): a best enemy, in the gate radius, the press cooldown spent, no held no, a participant, a human target, his push answer
  cause: is_enemy_vulnerable (push_reload) or the target weak with hysteresis (push_finisher)
  check the compose bucket -> writes -> the first write spends the start
  FIRE: the queue raised inside his weapon's optimal, the cadence inside its effective; BAND: a closer cover maximum, never under his weapon minimum or X-Ray's 3 m cover floor,
  on an advantage (bleeding, back turned, himself healthy); capped at push_window_max_ms
Pull (_try_open_pull, _update_pull_npc): no held no, a human target, his pull answer, the target strong, reloading or hurt after a recent hit
  check the compose bucket -> spend the start -> at_conduct.set_pull_band, held a minimum window
  the raised minimum is the distance x pull_band_k between his weapon's optimal and effective, the maximum open to the effective
```

- Pull outranks Push. The Conduct handlers apply the pull overlay after the push cap.
- A write happens on a transition against the per-NPC mirrors, and clears on cause end, toggle-off, takeover, a wound, death, going offline and release.

## Effectiveness

Effectiveness is per-NPC skill on fire and perception the engine drives, whatever drives the stalker.
A rank curve is a base and percent-per-rank pair over the 8 ranks: value = base * (1 + pct% * rank index), floored at 0.01.
Reaction, Vision and Discipline share `at_reaction.script`. `set_aim_params` writes aim, lock and lead in one engine call.

### Accuracy

Does: gives NPC dispersion a per-rank curve. It is a SHOT_DISPERSION Strategy provider.
Changes: the flat curve through the resolver, the moving-fire curve on `npc_shot_dispersion` while walking or running.
Stops: a page toggle off passes the shot through.

The engine rank knob does not work on Anomaly. `CAI_Stalker::Rank` clamps to 0-100 (`ai_stalker.cpp`) while Anomaly ranks run to 26999.
Each NPC therefore gets the shared constant `m_fRankDisperison` (`ai_stalker_fire.cpp`).

### Crossfire

Does: scales damage between stalkers who are not enemies. It is an interceptor on the before-hit callback.
Changes: `shit.power` x `crossfire_factor` on `npc_on_before_hit`, without a throttle.
Stops: enemies (`xcreature.is_enemy`) take full damage, and the player as shooter is excluded. It keys on the relation, not the community.

### Reaction

Does: aim speed, tracking lock and target lead per rank, plus the two always-on targeting fixes.
Changes: a bind at `npc_on_net_spawn`, and a lead recompute on the shot callback.
Stops: aim stays under the max aim angle and above the global baseline. The player's difficulty holds.

```
npc_on_net_spawn -> apply (at_reaction.script):
  set_hit_redirect             the last attacker's selection cost drops, falling to 0 with distance (sticky targeting)
  set_visible_enemy_bias       the player pull, selection_actor_bias on the Danger page (player bias)
  set_aim_params               the aim and lock curves; -1 where the global is already stickier
npc_shot_dispersion -> _on_shot_lead, once per second per NPC: predict = clamp(range / bullet_speed * lead factor)
  bullet_speed = the section's bullet_speed x the loaded round's k_bullet_speed (sight_action.cpp, predict_object_position)
```

- The targeting binds are vanilla fixes on the Fixes tab, outside the page toggles.
- `fire_make_sense` still requires line of sight.

### Discipline

Does: burst size and cadence per rank. The defaults are a near-flat band.
Changes: `set_fire_queue_scale` at `npc_on_net_spawn`, and `get_queue_scales(npc)`, the owner of the rank tables, read by maneuver fire and the Push restore.
Stops: the interval has a floor, and the defaults keep each rank's rounds per minute at or above vanilla.

A state_mgr fire state reaches the object handler with explicit parameters. Maneuver fire multiplies the same factors through `get_queue_scales`, Pickoff's fixed band aside.

### Range

A placeholder page with no code. No engine NPC fire range cap exists: a weapon's fire_distance is its bullet range, past every effective range, and sight is the real limit (t315 grooming).

## Perception

Sound and Vision detect. Danger owns the reaction scheme they stamp into.

### Sound

Does: opens a stalker's sound memory to the player before contact, and stamps the danger scheme for player noise the memory drops.
It also turns a standing stalker toward a creature he hears, and stamps the target of a missed knife swing.
Changes: the `on_enemy_eval` answer, the `xr_danger.set_script_danger` stamps, a look target.
Stops: crouched movement is silent. A neutral hearer gets neither the answer nor a stamp from player noise.
The same holds for movement and handling noise at a hostile hearer that `xr_combat_ignore.is_enemy` excuses, in a peace zone or under a bribe.
A creature sound stays out of the danger scheme. A heard shot stays with the engine.

```
npc_on_hear_callback -> _on_hear (at_sound.script), a player source:
  _is_memorable_sound (power x type factor >= the install's keep floor), or a reload, empty or item-use within its radius, else nothing
  a hostile hearer (xcreature.is_actor_enemy, xr_combat_ignore.is_enemy) -> memorable: _set_store_window, _store_open_at[id] = now; in radius: a stamp at the sound position
on_enemy_eval -> _on_enemy_eval: a fresh window, the player as enemy -> flags.override, flags.result = true
  asked inside the store: CSoundMemoryManager::add -> CEnemyManager::useful -> xr_combat_ignore.is_enemy
actor_on_footstep, actor_on_land -> noise radius = base x stance (crouch 0) x surface x MCM multiplier x hearing scale
_run_pass (500ms) -> drop the expired windows -> with Movement noise on: cut by rain -> stamp each hostile in db.OnlineStalkers inside the radius
creature sound (a mutant, or a hostile stalker) -> _try_glance: standing, out of combat -> a same-state look refresh
actor_on_hud_animation_mark, a knife swing -> _find_swing_target, the nearest stalker in front -> a short event
  a connecting hit reaches npc_on_before_hit first and clears it; a miss stamps watch
```

- On the multi-thread exes the store asks `is_enemy` before keeping a sound, and the answer is no without a recent memory of the player. The window answer fills that gap.
  The chain is in `doc/library/xray/internals/npc-hearing.md`.
- The window yields to a subscriber that already set the flags, to the hearer's combat-ignore overrides, and to bribe peace.
- The hear callback runs before the store (`CSoundMemoryManager::feel_sound_new`). An empty window table makes the idle cost one check.
- A walk is below the keep floor always, and a run past a short range. The stamp channel covers those steps in script, without writing the engine's sound memory.
- Stealth is a vision system. Sound does not touch vision, seen memory or the sight test.
- Neutral gunfire alert (`danger_neutral_gunfire`) governs the stamp vanilla puts on a stalker within 30 m of the player's bullet impact (`xr_danger.npc_on_hear_callback`).
  The engine drops a neutral's heard shot in the store (`CSoundMemoryManager::add`). `_has_admitted_stamp` in `at_danger.script` admits the stamp for a neutral or friend while the toggle is on.
- The knife stamp uses `threat_na`, because `threat_danger`'s `bloodsucker_search` animation owns the look. A stalker on the camper job does not reach the action (`xr_camper.script`).

### Vision

Does: acquisition speed and view range per rank.
Changes: `set_vision_speed` at `npc_on_net_spawn`, the step of the detection accumulator (`visual_memory_manager.cpp`, `CVisualMemoryManager::update`), and a VISION_RANGE provider.
Stops: the formula has no transparency term, so speed does not see through cover. Speed starts at vanilla for a novice and rises with rank.

### Danger

Does: layers fixes and two improvements onto the installed xr_danger, so the reaction matches what a stalker perceives. It is a function patch over 7 entry points.
Changes: the winning xr_danger's entry points at `on_game_start`, and AT's evaluators and action on each stalker.
Stops: it ships no xr_danger.script and does not contest the MO2 slot. The winner's hear and death feeders keep running.

![Danger patch](img/danger-patch.png)

```
on_game_start -> _install_patches (at_danger.script): setup_generic_scheme, add_to_binder, configure_actions, reset_generic_scheme,
  get_danger_time, set_script_danger, has_danger
add_to_binder -> at_evaluator_danger + at_action_danger on the motivation manager
plan solve -> eval_danger -> eval_danger_raw, then npc_on_eval_danger on a would-be-true verdict (a veto clears the inertion latch)
  a live admitted script_danger stamp -> true
  else the best danger -> the inertion and ignore tables of the winner's xr_danger.ltx -> danger_flag
at_evaluator_check_danger: an admitted stamp, or a live stamp beside the best danger, to the script;
  else attacked, corpse, grenade to the script; sound dangers stay with the engine planner
at_action_danger:execute -> an admitted stamp, else beside the best danger a live stamp, else grenade, corpse or attacked;
  requires property_enemy == false
```

Stamp grades, weakest first:
- faint: a standing stalker turns weapon-ready toward the position. A walking one ignores it.
- solid: he walks over (raid).
- watch: the knife grade, `threat_na` looking at the source. It ranks with solid.
- rush: he runs. Companions only.

- A foreign stamp has no grade and no player source: vanilla's hear stamp of a mutant attack or an enemy impact within 30 m,
  its hit stamp and quest stamps (`xr_danger.script:97-132`, `xr_effects.script:5608`). It is never admitted alone, and shapes
  the reaction only beside the best danger, as vanilla reads a stamp (`xr_danger.script:271,299,695,772`).
  Admitted alone, it held `has_danger` true on a calm stalker until 7 s after the last such sound, and his scheme reacted, the camper with `threat_na` (`xr_camper.script:275-303`).
  GAMMA's AI Rework skips the stamp while `has_danger` holds, so there it came back every 7 s.
- An unexpired stronger stamp survives a weaker one, and a non-foreign one survives any foreign one, since a foreign stamp drives no reaction alone.
- The stamp, grenade, corpse and attacked reactions share the stage counter and the walk target, so a new reaction takes them over from stage 1 (`_claim_reaction`).
- The grades above faint aim with a look direction (`_get_look_target`), not a position.
  The state manager counts a position as reached while the sight carries an animpoint direction (`state_mgr_direction.script`).
- The active reaction runs one stage-2 give-up band, then a standing watch until the config inertion decays.
- `_is_squad_engaged` skips it while a squadmate holds a live enemy.
- X-Ray raises a corpse danger only from sight (`CDangerManager::add`, `danger_manager.cpp`). A squadmate learns of a death when he sees the body.
- The install adds the monolith sub-scheme's four actions to `state_mgr.combat_action_ids`, and patches four rx_ff members: the friendly-fire freeze (`finalize`), the over-hold (`evaluate`), the blocked-shot lane test (`check_in_los`) and its aim at a boneless enemy (`check_all_in_los`).
- Distant hits (`danger_hit_bypass`) answers a hit danger past the ignore distance, after the relation, alive and combat-ignore checks.
- Emission override (`danger_emission_override`): in an emission or a psi storm no stamp counts (`_has_live_stamp`) and Distant hits is off,
  so no stamp walks a sheltered stalker out.
- Attempted murder (`danger_knife_miss`) is the Sound knife stamp, without a relation check. A neutral or friend takes the Neutral gunfire admission.

The DLTX `mod_xr_danger_at.ltx` deletes the dead perceive keys of the `EDangerPerceiveType` name collision (`danger_object.h`). Detection distances come from the winning xr_danger.ltx, and a danger the player caused takes the player rows where the winning xr_danger reads them (GAMMA AI Rework).

## Mechanics

### Healing

Does: active first aid: a heal-rate multiplier, a pause while fighting, a per-rank medkit charge, a limp and heal gesture. It is a Decorator over three xr_eat_medkit members.
Changes: `heal_hp`, `heal_bleed` and `consume_medkit` at `on_game_start`, the charge the first time he comes online (his rank's chance with Healing on, vanilla's 50% with it off), the limp pose on a 200ms monitor.
Stops: bleed staunching stays vanilla. The animations play only near the player.

```
on_game_start -> _register_heal_patch (at_healing.script): heal_hp, heal_bleed, consume_medkit
  _update_heal_hp: change_health x the multiplier; ResetTimeEvent while engaged (a live enemy, the weapon out or the enemy at contact range)
zzz_at_healing_patch: unregisters vanilla xr_eat_medkit.on_register (the save-load charge re-roll); at_healing rolls once in its place, Healing on or off
mod_xr_eat_medkit_at.ltx: the medkit and bandage lists vanilla [plugin] omits
_run_monitor (200ms): the limp pose, dropped when its gait stops matching
```

A queued script animation suspends the engine's animation selection (`CStalkerAnimationManager::update`, `stalker_animation_manager_update.cpp`).
The end of a heal chain clears `db.storage[id].healing_active`, the lock a rewritten medkit scheme sets in `consume_medkit` and clears only in its own `heal_hp` and `heal_bleed`, which ours replace.

### Jamming

Does: drops the misfire roll the modded exes inject for NPCs. It is a Decorator over the misfire functor.
Changes: `xr_weapon_jam.GetConditionMisfireProbability` returns `base_value`, the wear misfire `Weapon.cpp` computes, while enabled.
Stops: off, it forwards to the original. The player's weapon is untouched.

### Ammo

Does: a veteran-and-up stalker fires AP from the loose ammo he carries, with one box decay per fight.
Changes: `wpn:set_ammo_type`, and an inventory box delete.
Stops: inert while `g_ai_unlimited_ammo` is 0, because the engine then spends real rounds.

```
_run_monitor (5s) -> update_npc (at_ammo.script): rank >= the min_ap_tier floor of the loaded rank table, a live weapon, an AP class it takes
  in combat: hold m_ammoType on the AP index while AP is carried
  at peace (no best enemy for peace_debounce_ms): roll the decay, release one AP box, type 0 when empty
```

The inventory is the budget. A deleted box is permanent, because `try_advance_ammo` (`object_actions.cpp`) refills surviving boxes only. Decay rolls once per fight, when the stalker is at peace.

### Attachments

Does: a stalker mounts a loose scope, silencer or grenade launcher that fits his pistol or rifle, at the next quiet moment.
Changes: the gun's addon flag, or for a scope on an Anomaly base gun, a swap to its scoped variant with a new id.
Stops: it waits out a fight, a busy body and smart cover. It skips a gun the player or a quest claims, and story, named and story-squad stalkers.
A gift the player hands a companion stays as given (`axr_companions.script`).

```
npc_on_item_take -> an attachment marks the stalker pending (also with the toggle off)
_run_monitor (3s) -> snapshot the pending set -> xslice, one stalker per frame (at_attachments.script)
_run_slice_item -> _try_mount: _find_mount_refusal (toggle, participant, xcreature.is_unscriptable_se, no best enemy, _can_mount)
  combat, busy, smart cover -> stays pending; other blocks -> dropped
  the first loose attachment_slot_2 or _3 item that fits, pistol first -> xinventory.try_add_attachment; one mount per stalker per pass
```

- The mount runs outside the take callback. The engine attach checks no item state, and the item's destroy reaches the client a frame later.
  A mount in the callback could put vanilla's item on a second gun.
- One mount per pass keeps a second swap off a gun still spawning (`CLevel::ProcessGameEvents`, the spawn antifreeze, `Level.cpp`).
- The batch walks a snapshot array. The cleanup handlers clear only a stalker already pending, since a nil store to a missing key inserts it (`lj_meta.c`).

The engine owns the fight effects, and AT leaves them as they are. A scope tightens a still, aiming stalker's cone (`ai_stalker_fire.cpp`) and keeps the base gun's range (`Weapon.cpp`).
A silencer shortens the range other NPCs hear him at (`doc/library/anomaly/internals/sound-source-and-emitter.md`). A grenade launcher is visual.

### Gear

Does: gives an artefact one effect channel by its anomaly class, scaled by its tier. Its providers are Strategies on the resolver.
Changes: five resolver providers, plus the passive regen bind.
Stops: one artefact has a capped strength, and the strongest source wins.

```
on_game_start: register DAMAGE_DEALT, DAMAGE_RESIST, SHOT_DISPERSION, VISION_RANGE, AURA providers (at_gear.script)
first resolve per NPC: one inventory walk, the strongest strength per effect, cached
npc_on_item_take, npc_on_item_drop -> re-resolve a cached record
npc_on_net_spawn -> xcombat.set_health_restore_boost for the chemical strength
_run_monitor (60s): day or night flipped -> re-apply the optic carriers' binds, one per frame (xslice)
```

Detection is by section name, from the class lists in `at_gear_config.ltx`. Optics read day or night at the provider, and the 60 s pass re-applies them to the carriers when the hour crosses from one to the other.

## Effects

A placeholder page with no code. Its subject is player-facing combat feedback such as concussion.

## Mutants

The mutant module runs the decision model without a takeover. The engine FSM stays the only mover. AT varies values at adoption and commands moves the engine validates.

### General

Does: adopts each online mutant, sets its leap numbers, and runs the decision model once per 600ms beat.
Changes: per-object ability parameters at adoption, as multipliers over the install's LTX values. In a fight, single invokes and proposal windows.
Stops: a move fires only inside its species envelope (`[moves]`). A companion mutant is left alone while `combat_ignore_companions` is on.
On toggle-off and on the mutant's death it releases what it owns live: a gravi force, a cloak, a steering gain, an armed backstrike.

```
monster_on_update -> at_mutants._on_mob_update
  each update -> contact lane: leap outcome, steering restore, claw
  adopt: species, map tier, [moves], leap force, lead gain, Closing reach, jump auto-aim basis, gravi band, jump_delay, Wild offsets
  beat (600ms, _update_mutant): upkeep -> distance and motion sample -> held window (flee, gravity) skips -> is_in_gate
    _filter_moves (the species envelope, toggle, cooldowns, then the held answer per move, flee on 1 - Intelligence)
      -> shuffle -> up to candidates: leaps / gravity / cloak / backstrike / flee, the first fire wins
monster_on_combat_action -> proposes the run-away substate while a flee window holds
before-hit callbacks: on the player the after-hit hold (actor_on_before_hit), on a mutant the hit the cloak reads (monster_on_before_hit), on a stalker a strike trace (npc_on_before_hit)
```

The General page holds `mut_int_base`, `mut_int_rank_pct` and `mut_wild`.
- Intelligence: (base + per-rank x map tier) / 100, capped at `[intelligence] cap`.
- Personality: `[personality_<move>]` per species, the second factor of each answer, held `[decision] ttl_ms` (10 s, the `any_move` cooldown, so each attack takes a fresh draw). A species favours one or two leaps and dislikes others, and every row is above 0.
  The tables follow the lethality ladder in the Personality header of `at_mutants_config.ltx`. Burer, controller, bloodsucker and poltergeist sit off the ladder.
- Wild: 0 identical, 100 the widest spread. It varies a standalone ability number by up to `[wild] ability_pct`, the jump force `CControlJump` fits its glide to, and the live steering gain.
  It leaves alone the values a capture-start gate, a path builder or a prepare trace reads: the jump distances, `jump_build_line_distance`, `Run_Attack_Dist`.

Pacing:
- `[cooldown]` holds one row in ms per key, kept per mutant in `rec.ready_at` (`_check_cooldown`, `_add_cooldown`). A key without a row does not cool down.
- A move waits on its own key and the shared `any_move` row. `_find_blocking_cooldown` names the blocking key, and `_add_fired` stamps both. The claw stamps on each roll.
- The gravity relay stamps the same key on an engine-fired throw.
- The after-hit hold: when our offensive move lands on the player within a short window of its fire, no mutant starts an offensive move on him for `[caps] after_hit_ms`.
  `_on_actor_before_hit` sets it and `_check_start` reads it. The offensive moves are the leaps, claw, backstrike and gravity.
  The creature's natural attacks, flee, cloak and moves against NPCs neither start nor wait on it. Any hit inside the window counts as the move landing.
- The jump rest: after any jump, ours too, the engine holds the creature's next jump for its `jump_delay` from the glide start.
  `CControlJump::on_event` sets the rest, and `CControlJump::can_jump` checks it (`control_jump.cpp`).
  `[jump_delay]` writes the chimera and lurker values at adoption, and other species keep the install's value.
  Our leaps and claw obey the same rest on both engine lines. The release line never checks it for a script jump and PR #799 does,
  so the non-aggressive `can_jump` mirror in `xmonster` refuses `rest` from the last landing the contact lane saw (`rec.landed_at`), which ends after the engine's rest.
  A creature jump shorter than one update can pass unseen. The PR line then refuses our next leap inside the rest, and the release line launches it.

### Species pages

A species page lists the moves the mod drives for that species, in up to three sections in this order:
- NEW MOVES, attacks vanilla does not fire for the species: the seven leaps, claw, backstrike, flee.
- MANAGED MOVES, the creature's attacks this mod times: the gravity throw, the cloak.
- INFLUENCED MOVES, abilities whose numbers Wild spreads at adoption: gravity numbers, telekinesis, psi tube, stamina, aura, detection.

The pages are chimera, bloodsucker, burer, controller, poltergeist, dog, boar, snork, pseudodog, gigant, cat, flesh, fracture, karlik, tushkano.
`[pages]` folds a subclass into its base page: lurker under chimera, psysucker under bloodsucker, psy_dog under pseudodog.

The moves:
- The leap family: seven handlers, each with its own premise, Personality row and cooldown row, sharing the launch path and one sight gate.
  - A leap is the species' jump through `xmonster.try_monster_jump`. Its damage is the jump's hit test (`CControlJump::hit_test`).
  - High, Hunting and Catching keep the species crouch (the `LAUNCH` table). The others set `ePrepareSkip`.
  - The chimera class, shared by the lurker (`SM_CHIMS`), loads no prepare motion (`CChimera::reinit` -> `load_jump_data`, `chimera.cpp`), so its loader sets `ePrepareSkip`.
    A wind-up request clears that mark (`CControlManagerCustom::script_try_jump`), and `CControlJump::start_jump` then glides without stopping the path and movement.
    `NO_CROUCH` launches the class instantly. Its rear-up lives in its attack state, not the jump.
  - The force is rolled once at adoption: `jump_factor` or `[leap] basis`, times a Wild band.
  - Inside `[leap] min_m` only High leap and the Closing leap toward a perch fire. The claw owns that range.
  - High leap: the enemy is perched (`_is_enemy_perched`), above the mutant inside its jump reach, standing higher or off the navmesh (`[premises]`).
  - Punishing leap: the enemy aims at the mutant (`xcombat.is_enemy_watching`, `[threat] aim_cone_deg`) or is vulnerable.
  - Hunting and Feral leap: the enemy moved since the last beat (`[motion] move_min_m`). They steer in flight through the `set_monster_jump_flags` auto-aim, restored on touchdown.
  - Catching and Cutoff leap: the same premise. They aim at the enemy velocity x the engine flight time (`xmonster.compute_jump_time`) x an Intelligence gain, capped at `[lead] max_m`.
    Off the navmesh or refused, the leap takes the unled point. They do not steer.
  - Closing leap, the bloodsucker and psysucker gap-closer: a perched enemy in reach, or the player aiming from mid range (`[closing_leap]`).
    The jump config does not load (`CAI_Bloodsucker::Load`). The claws strike after it lands.
  - Sight gate: the enemy sensed within `[leap] sense_ms` by the mutant's enemy memory (`xmonster.get_enemy_unseen_ms`).
    The engine's jump check reads the instant see bit (`CControlManagerCustom::check_attack_jump`).
  - Feasibility: `xmonster.try_monster_jump` mirrors `can_jump`, which `script_try_jump` bypasses: restrictor, distance band where `jump_max_distance` exists, angle, height, force above 0, the rest.
  - A leap refuses while a jump holds the body.
- Claw, chimera and lurker: the species jump at point blank without a crouch, within `[claw]` range and cone, on the contact lane, on its held claw answer behind the 10 s contact stamp.
  The engine keeps a script jump flag for the monster's life, so `_set_jump_flags` carries `ground_skip` on each write for every claw species: the species carries the landing, the claw is decided in the fight.
- Backstrike, chimera, lurker, burer, controller: the engine's melee jump, armed for `[backstrike] window_ms` once the enemy is close.
  Armed, the engine strikes on its own cadence while the enemy is off its front (`control_melee_jump.cpp`, `CControlMeleeJump`).
  Each armed motion has an `attack_params` row: the chimera-class DLTX rows, the burer's `stand_attack_0`, the controller's `stand_attack_0` and `stand_attack_1`.
- Gravity, burer: `burer_set_force_gravi_attack` when the enemy is not watching it (`[threat] facing_cone_deg`) or is vulnerable, so the shield is not wanted.
  The forced flag bypasses the engine gate (`burer_state_attack_gravi_inline.h`). The flag clears after `release_ms`.
  The handler checks the range band (`Gravi_MinDist`, `Gravi_MaxDist`), line of sight and facing.
- Cloak, bloodsucker: aimed at or hit recently, outside point blank and visible, it forces `no_visibility` for a short window.
- Flee, on its held answer drawn on 1 - Intelligence: low health, its enemy far enough away, and the mutant not facing that enemy. The proposal subscriber proposes `eStateAttack_RunAway` for the window.
  The bloodsucker and psysucker carry no flee, because their state manager applies a proposal above the attack substates (`bloodsucker_state_manager.cpp`).
- The charge, the engine run-attack, stays the engine's. The completion relay traces it.

Rules:
- There is no mutant disengage move, because the engine exposes no reachability read.
- Monster health is a fraction clamped to 1.0 on each condition update. Toughness lives in resistance.

## Fixes

Each fix is a locked entry on the Fixes tab.

- Danger scheme guards: a mutant corpse's death time reads 0 and cannot break a held danger's inertion.
  Guards also stop the torn-down and nil-return evaluator crashes and the evaluation after death.
- Danger scheme reads: the `bd_types` enum collision, the meters-against-squared grenade gate, the condlist parsed on each evaluation.
- Danger scheme state: the friendly-fire freeze, the any-direction blocked-shot hold, the stale transition animation, the cover reservation wiped on finalize, the stale position on a repeat attack.
- Friendly-fire aim: `rx_ff.check_all_in_los` aims its lane test at the enemy's `bip01_spine`, which chimeras and burers lack, and `utils_obj.safe_bone_pos` falls back to the root bone.
  `_rx_ff_check_all_in_los()` aims at `center()` when the enemy has no such bone.
- Hit shooter identity: vanilla stamps a hit with an undefined `who_id`. `_resolve_hit_source()` fills it from the same-frame `at_core` hit record when the reaction runs.
- Corpse investigation: the despawn crash, the wrong investigator, the cleared-vertex target, the crash before a stage, the danger left on a reused id.
- Target selection: sticky targeting and player bias, through the Reaction binds.
- Accuracy: the per-rank curve over the flat clamp.
- Combat: cover posture by the crouch shot ray, fire over low cover read at eye height, and the monolith sub-scheme's four actions in `state_mgr.combat_action_ids`.
- Movement: the hit hold, and no maneuver start on an animating body.
- Healing: the medkit and bandage lists, the bandage gesture waiting for stillness, the limp dropped in a fight, the gesture held back while an enemy is known, the save-load charge re-roll.
  The gesture and the limp are script animations. While one is queued, X-Ray skips the leg animation (`CStalkerAnimationManager::update_impl`, `stalker_animation_manager_update.cpp`).
- Mutants: the chimera and lurker jump rest, the `[jump_delay]` row written at adoption over vanilla's 0.

## Development

Development is dev tooling, off in play. It measures outputs, because an intent field reads as frozen while an animation plays.

- `at_debug`: one logger, the `is_on()` gate, the formatters, the log-level refresh. Code tracing goes to `alifetactics.log`.
  `format_body` is the body block every trace site shares: the state asked of the state manager, then the pace applied and requested, the stance, the mental state,
  the weapon in X-Ray's words (`get_strap_name`: none, item, strapped, unstrapped, strapping, unstrapping) and the queued script animations.
  A maneuver's `[CMB] begin`, `pause` and `end` lines carry it.
- `at_world_trace`, registered only while its toggle is on, writes `alifetactics_world.log`: body slides and over-speed, combat that reads wrong, the minute report of hit and burst tables,
  and the hit-reply line for a stalker the player hits. It owns the toggle, the timers and the report, and starts and stops `at_world_trace_mutants` with them.
  Three lines let a reader redraw a fight at any distance from the player: `[WORLD] scene` every 2s per stalker with an enemy (position, enemy, distance, sight both ways, concealment, action, driver, the body block, his speed since his last line),
  `[WORLD] shot` per landed hit with its shooter, and `[WORLD] kill` per death with its killer.
- `at_world_trace_mutants` writes the mutant lines to the same log: mutant damage on the player, contact, overshoot and orbit, stuck mutants, and one JUMP line per jump near the player, ours or the engine's.
- `at_hud`: the debug HUD, two lines per NPC on a shared grid, coloured by the driving system. Mutant rows colour by MCM group and read `at_mutants.get_mutant_record` and `get_driver`.
- `at_test`: console commands through `run_string`. Its mutant efficiency run writes `harness_at.log` and its manifest run writes `manifest_at.log`, both at INFO and flushed on every line.

## Hooks

Without a hook the consuming feature does not act, and the engine keeps its own behavior. A probed hook also logs an INACTIVE line at load.

```
hook                                       consumer                       without it
npc_on_combat_action_switch (PR #595)      Commitment                     probed, inert
npc_on_best_cover_repick (PR #607)         Commitment cover pin           probed, the switch veto alone holds
NPC reload events (PR #611)                Reload Cover, Pull             probed, Reload Cover's fresh-reload trigger and Pull's reload cause are inert
npc_on_get_min/max_combat_dist (PR #563)   Weapon spacing, Push, Pull     probed, the engine bands apply
set_aim_params (PR #594)                   Reaction, Target Lead          probed, vanilla aim and the global lead
set_fire_queue_scale (PR #603)             Discipline, Push               probed, vanilla bursts
set_hit_redirect (PR #636)                 the sticky targeting fix       vanilla selection
set_visible_enemy_bias (PR #637)           the player bias fix            vanilla selection
set_movement_hold (PR #645)                Hit reaction hold              vanilla movement
set_vision_speed                           Vision                         vanilla detection
set_health_restore_boost                   Gear chemical regen            the chemical strength joins DAMAGE_RESIST
npc_on_combat_set_body_state               Conduct posture                probed, vanilla posture
npc_on_take_cover_destination              Conduct cover run              probed, X-Ray's walk to cover
npc_on_combat_set_body_state               Commitment sudden attack       probed, xray's sudden attack runs
the misfire functor (xr_weapon_jam)        Jamming                        probed, inert
the monster hook set (xmonster)            Mutants                        probed, inert
the run-away relay (xmonster)              Mutant flee                    probed, flee does not start
```

## Extension points

- A maneuver: an object in `at_maneuvers_logic.script` with `evaluate`, `find_destination` and, when it needs them, `execute` and `check_end`, an entry in `at_maneuvers_config.script`,
  an `[<action>]` row in `at_faction_config.ltx` keyed by its name, and an MCM toggle. It must clear the need that started it, keep one writer per record field, and spend an impose start.
- A mutant move: a handler in `at_mutants.script` behind `_filter_moves`, a `[personality_<move>]` row, a `[cooldown]` row and a species envelope in `[moves]`.
  It fires through `xmonster`, stamps its own key and `any_move`, and counts as offensive for the after-hit hold when it attacks the player.
- An effect provider: `at_effects_resolver.register(effect, fn)` on an existing channel. It walks the NPC once and caches, and stays out of the hit and shot callbacks.
- A vanilla patch: a function patch at `on_game_start` over the winning script, with the file itself left in place. Its fix gets a locked Fixes toggle, a readme line and a changelog line.
- An engine hook: a demonized PR first, an xlibs wrapper with a probe second, then the consuming feature, inert with an INACTIVE line when the probe fails.

## Cross-cutting

- Compatibility floor: `_at_init.script` asserts xlibs 1.10.2 or later and the modded exes, demonized 20250908 or later or AOEngine, at boot. `_at_manifest.script` holds the identity.
- Composition: Danger, Healing, Jamming and Maneuvers patch whichever vanilla script wins the slot, and the combat brain the takeover borrows from may be vanilla or an overhaul.
- grok_bo: `at_compat.script` is a Decorator over grok_bo's `npc_on_before_hit`. grok_bo applies player-to-NPC damage itself and drops DAMAGE_RESIST.
  The wrapper heals back the resisted fraction of the health grok_bo removed. It installs at `actor_on_first_update` and is inert without grok_bo.
- Persistence: AT saves only the healing charge, two se vars per stalker (`at_healing`). Every other record, roll and pending set rebuilds after a load, and the monitor re-arms.
- Companions: `combat_ignore_companions` keeps the takeover, the graft and the mutant driver off companions.
- Engine baselines: AT runs on top of engine combat timers that are console settings, and reads only `ai_aim_min_speed` (`at_reaction.script:85`), so a modpack that changes the rest moves the engine side of AT's timing.
  Defaults (xray `c61f18ba6`, the same on both lines): `ai_hold_position_inertia_base` 1000 plus `_random` 2000 ms, `ai_crouch_look_out_delta` 5000, `ai_wait_in_smart_cover_time` 30000, `ai_cover_detour_time` and `ai_cover_unknown_time` 120000 (a cover marked dangerous),
  `ai_enemy_inertia_time_from_actor` 6000, `_to_somebody` 3000, `ai_search_inertia_time` 15000, `ai_aim_inertia_time` 500, `ai_aim_queue_inertia_time` 300, and `ai_reload_threshold` 0.5, the magazine share above which an NPC may detour (`ai_stalker_fire.cpp:683-692`).

## File and config layout

```
AlifeTactics/gamedata/
  scripts/                       one at_<system>.script per module in the Container table, plus:
    _at_manifest.script          identity (name, version, xlibs)
    _at_init.script              the dependency gate and the compatibility floor
    at_maneuvers_config.script   the catalog
    at_maneuvers_logic.script    the maneuver objects the catalog lists
    zzz_at_healing_patch.script  the on_register re-roll suppressor
    at_compat.script             the grok_bo wrapper
  configs/
    ai_tweaks/                   DLTX overlays (mod_xr_danger_at.ltx, mod_xr_eat_medkit_at.ltx)
    creatures/                   strike damage rows (mod_m_chimera_at.ltx, mod_m_lurker_at.ltx)
    alifetactics/                per-system tunables (at_<system>_config.ltx)
    ui/ui_at_stats.xml           the debug HUD layout
    text/eng, text/rus           the MCM strings
  textures/                      the MCM banner
```

Each config file and its sections, under `configs/alifetactics/`:

```
at_faction_config.ltx       [caps] the Intelligence cap; [decision] how long a stalker keeps an answer
                            [counterflank] [reload_cover] [flee] [retreat] [kite] [outrange] [pickoff] [push] [pull] [liquidate]: one chance per faction for each action
                            [conduct] the Conduct discipline chance per faction
at_maneuvers_config.ltx     [at_maneuvers] the maneuver timers, guards and catalog values
                            [at_core] the start budget
at_mutants_config.ltx       [pages] [moves] the species pages and the move envelope per species
                            [select] [cooldown] [caps] the candidate walk, the cooldowns and the after-hit hold
                            [intelligence] [decision] the mutant Intelligence cap and how long a mutant keeps an answer
                            [premises] [threat] [motion] [survival] the reads the move premises share
                            [leap] [lead] [adapt] [closing_leap] [claw] [cloak] [backstrike] [gravity_attack] the per-move values
                            [jump_delay] the jump rest written at adoption
                            [wild] the Wild spreads
                            [personality_<move>] one chance per species for each move
at_<system>_config.ltx      one section named after its module: at_ammo, at_behaviors, at_commitment, at_conduct, at_gear, at_reaction, at_sound
```
