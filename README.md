# LootTracker

**LootTracker** is a World of Warcraft addon for WoW Forever that helps track players who:

- Need on items not applicable to their class.
- Overly Need on items in dungeons.
- Repeat mismatched Need rolls or consecutive excessive Need rolls.

It provides chat alerts, a movable alert window, repeat-offender warnings, and a searchable audit database for reviewing and managing player records.

## Features

- Detects class-inappropriate Need rolls based on armor type and equipped item type.
- Identifies duplicate Need rolls on items already equipped.
- Warns when a player Needs an item they have already received earlier in the current run.
- Warns about consecutive Need streaks during a dungeon.
- Tracks repeat offenders and alerts you when a flagged player enters the group.
- Shows chat alerts and an optional in-game popup.
- Records offense history, dungeon names, dates, notes, and grievance counts.
- Keeps a per-player history of Need rolls from tracked dungeon and raid groups (up to 100 recent rolls per player).
- Shows Need-roll and offense entries together in each player's history.
- Separates the Offenders list and current/last dungeon rolls into tabs.
- Supports end-of-run offender review.
- Includes manual player and note management.
- Offers configurable daily cleanup and storage thresholds.
- Supports Auctionator and TradeSkillMaster item-value lookups.
- Can optionally track raids as well as dungeon groups.
- Stores player records by Forever character name without realm suffixes.
- Preserves item hyperlinks in player history and current-run rolls, including
  item tooltips and Ctrl-click chat insertion.

On upgrade, existing player records are migrated to realm-free names. Records
that resolve to the same character are combined, including their offense and
Need-roll histories.

## Changelog

### 1.2.1

- Use Forever first-and-surname names for player matching and saved records.
- Ignore transient “Unknown Entity” unit names while group members load.
- Migrate existing realm-suffixed records to realm-free names.

### 1.2.2

- Preserve cached canonical item links in Need-roll logs and update entries
  when item metadata loads.
- Add item tooltips and Ctrl-click chat-link insertion to history and run-roll
  views.

### 1.2.3

- Warn when a player Needs an item they have already received in the current run.
- Handle temporarily incomplete group rosters without reporting false leavers.
- Require a name or `all` target for `/lt clear` so an empty command cannot
  accidentally clear every saved player record.

## Installation

1. Download or clone this repository.
2. Place the `LootTracker` folder inside your WoW `_retail_/Interface/AddOns` directory.
3. Make sure the folder containing `LootTracker.toc` is named `LootTracker`.
4. Restart or reload the game.
5. Enable **LootTracker** in the AddOns menu.

## Usage

Open **Game Menu > Options > AddOns > LootTracker** to configure the addon.

The minimap button can be:

- **Left-clicked** to open or close the alert window.
- **Right-clicked** to open settings.
- **Dragged** to reposition it around the minimap.

## Slash Commands

| Command | Description |
|---|---|
| `/lt help` | Display all available commands. |
| `/lt config` | Open the LootTracker settings panel. |
| `/lt show` | Open or close the alert and offenders popup. |
| `/lt offenders` | Open the Offenders tab. |
| `/lt history` | Open current/last dungeon Need rolls. |
| `/lt review` | Open the end-of-run offender review window. |
| `/lt cleanup` | Run auto-cleanup immediately. |
| `/lt popup` | Toggle automatic alert popups. |
| `/lt chat` | Toggle chat alerts. |
| `/lt minimap` | Toggle the minimap icon. |
| `/lt value <amount>` | Set the item-value threshold, for example `/lt value 3g` or `/lt value 50s`. |
| `/lt clear all` | Clear every saved player record. |
| `/lt clear <Name>` | Clear one saved player record. |
| `/lt resetpos` | Reset the alert window position. |
| `/lt test` | Show a sample mismatch alert. |

Running `/lt clear` without a target only displays usage; it does not delete
records.

## Settings

Available settings include:

- Enable or disable Need-roll monitoring.
- Show or hide chat and popup alerts.
- Show or hide the minimap button.
- Track raids in addition to dungeons.
- Set consecutive-Need and repeat-offender thresholds.
- Set the item-value alert threshold.
- Configure popup auto-hide timing.
- Enable daily cleanup and choose the retention period.
- Set the estimated SavedVariables storage warning threshold.

## Optional Integrations

LootTracker can use item pricing data from:

- Auctionator
- TradeSkillMaster

If neither addon is installed, LootTracker still uses available vendor/item values.
