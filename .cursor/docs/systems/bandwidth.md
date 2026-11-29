# Bandwidth — technical summary

## Overview

Combat prep/combat resource bar. Starts **full** and shrinks as units are deployed. Unused remainder is **protected**. At combat start the spent region **refills** in the overlay color. Friendly deaths shrink that refill by **deploy cost**; remaining never goes below protected and never negative.

Crossing **50% / 25% / 10%** of max (once per battle) deals **3 / 5 / 7** HP. Leftover remaining at battle end still grants bonus **scrap**. No negative-bandwidth repair damage.

Max bandwidth is a **run-persistent fixed cap** (start 50). Inventory upgrades add +10 for 2 components.

## Components

| Component | Path | Role |
|-----------|------|------|
| `BandwidthManager` | `Manager/bandwidth_manager.gd` | Remaining, protected, combat fill, deploy spend, death drain, breakpoints, settlement |
| `BandwidthBar` | `UI/bandwidth_bar.gd`, `UI/BandwidthBar.tscn` | Protected fill + combat refill overlay + 10/25/50% ticks |
| `UNIT_GLOSSARY` | `Data/units_glossary.csv` | `bandwidth_deploy_cost` (drain); `bandwidth_loss_cost` unused for drain |
| `Unit_Card.get_total_bandwidth_cost()` | `Utilities/unit_card.gd` | Card totals × `num_units` (doubled if upgraded) |
| `PlayerHealthManager` | `Manager/player_health_manager.gd` | Breakpoint HP via `apply_damage` or factory `take_damage` |

## Flow

1. **Prep start** — `begin_prep()` sets remaining = `max_bandwidth` (full bar). Combat fill 0.
2. **Placement** — spend deploy cost (cannot exceed remaining). Right-click refunds deploy cost.
3. **Combat start** — freeze protected = unused; combat fill = spent; bar is full (blue + overlay).
4. **Friendly death** — subtract that unit's `bandwidth_cost` from combat fill only. Factory excluded from drain.
5. **Breakpoints** — if remaining/max drops below 50% then 25% then 10%, apply 3, 5, 7 HP (all crossed in one death all fire, once each per battle).
6. **Battle end** — leftover remaining → scrap surplus. No repair from bandwidth.
7. **Inventory** — Upgrade Bandwidth (+10 max, 2 components); other run upgrades on the same rail.

## Relic TODO

`BandwidthManager.bandwidth_from_enemy_total(enemy_total)` and `GameStateManager._sum_enemy_bandwidth_on_board()` keep the old enemy-total formula. **Do not call from prep.**

## UI

- Prep: remaining fill shrinks; spent region empty. Combat: overlay refills spent and shrinks from the max end as units die; protected stays on the left.
- Tick marks + HP labels at 10% (7), 25% (5), 50% (3) of the bar, visible in prep and battle.
- Inventory slots show deploy cost; item details still list Deploy Cost and Loss Cost.
- Run HUD / shop: **Scrap** is `run_gold`; **Components** unchanged.

## Distinction from shop deconstruct

Shop `ShopControl.process_deconstruct` converts inventory items to run **components** — unrelated to combat bandwidth.
