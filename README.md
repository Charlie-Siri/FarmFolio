# Farm Folio

**What's worth farming right now?** A catalog for each gathering profession your character has (Herbalism, Mining,
Skinning): everything it can gather, the skill it needs, what it sells for on the Auction House at the last scan, how
many are listed, and where to farm it.

Open it with **`/folio`**, the **Farm Folio** button under the Auction House (in the row it shares with Auction Tides, WaylaidWise and VendorPrinter) or the professions window, or the addon
compartment. A tab only shows up for a gathering profession the character has.

## The catalog

| Column | What it shows |
| --- | --- |
| **Item** | Green: one of the 3 best-paying things you can gather now. Gray: needs more skill than you have. "bonus": a side find of other nodes (gems and stones from veins, Swiftthistle, Stranglevine, Death Lotus, herb seeds...). |
| **Skill** | The skill the node needs (green: you have it). "?" means not confirmed yet (Marefoil). Skinning: the skill for the lowest-level creatures that give it. |
| **Price** | The cheapest unit price on the AH at the last scan. "not listed": nobody was selling it then. |
| **Listed** | Units on the AH: low supply sells faster, high supply means competition. |
| **Where to farm** | The zone with the most nodes (number of spawn points), or for Skinning which creatures to skin. |

Click a column header to sort (price by default). **Only what I can gather** hides what needs more skill; **Bonus
finds** shows or hides side finds. Hover a row for the full picture: price and when it was seen, the skill you have,
which nodes give it, and the top zones. Shift-click links the item.

## Where the prices come from

Farm Folio doesn't search the AH item by item (other addons do, and searches running at the same time get mixed up):

- **Full AH scans**: open the AH and press **Full scan** in the catalog (once per 15 minutes, a server limit shared by
  all addons). A full scan run by any other addon is read too. Every catalog item gets its price and
  supply, and "not listed" when it isn't on sale.
- **AH searches** (yours or an addon's) update the catalog items they find.
- **Auction Tides** (if installed): its newer prices are used too.

Prices are kept per realm and faction.

## Where the catalog comes from

`Data/Catalog.lua` is built by `tools/build_catalog.py`:

- **Herbalism and Mining** from [QuestieDB](https://github.com/Questie/Questie) (GPL-3.0, Questie team): every trade
  good or gem that drops from a herb node or mining vein (chests left out), with each node's spawn points counted per
  zone. WoW Forever's new materials are included (Death Lotus, Stranglevine, Rosecap, Frilled Lichen, Demonsage,
  Heavy Thorium Ore, Pyrite, Bauxite, Pitchblende, Fel Crystal, Torbernite, herb seeds...).
- **Node skills**: the classic values, plus the Forever nodes whose skill a tooltip confirms (Demonsage and Heavy
  Thorium Vein: 300). Marefoil is "?" until someone confirms it.
- **Skinning**: a hand-made list by creature level (skill = level x 5 from level 20), with Fel Leather's creatures
  from QuestieDB.
- **Zone names**: the game's AreaTable (Classic Era, via [wago.tools](https://wago.tools)), used when the client
  doesn't name an area.

Rebuild after QuestieDB updates: `python3 -I tools/build_catalog.py` (reads the installed QuestieDB).

## Commands

| Command | What it does |
| --- | --- |
| `/folio` | Open or close the catalog |
| `/folio herbalism` / `mining` / `skinning` | Open on a profession |
| `/folio full` | Full AH scan (AH open, once per 15 min) |
| `/folio prof` | The gathering professions this character has |
| `/folio log [n]`, `log level <debug\|info\|warn\|error>`, `log echo`, `log clear` | The action log (also in `WTF/Account/<ACCOUNT>/SavedVariables/FarmFolio.lua`) |

## Status

v0.1.0, 2026-12-02. Tested in the addon sandbox (use case `FarmFolio/catalog`: a full scan by another addon, tabs for
Herbalism and Mining only, the best three herbs highlighted, tooltips, filters). **Not tested in game yet.** Check:

1. Do the tabs match your character's gathering professions, with the right skill?
2. After a full scan (the Full scan button, or another addon's), do prices fill in?
3. Does the Farm Folio button show under the professions window and the AH?

## Prior art

[GatherMate2](https://www.curseforge.com/wow/addons/gathermate2) maps the nodes you've gathered;
[GatherSkillTooltip](https://www.curseforge.com/wow/addons/gatherskilltooltip) shows node skill on tooltips;
[gathering-guide-forever](https://github.com/cjber/gathering-guide-forever) is a web guide for Forever's gathering.
Farm Folio puts the market next to the catalog: what pays, what you can gather, and where.

## Languages

English, Spanish (Spain and Latin America) and Brazilian Portuguese, picked from the game's own language. Terms follow Blizzard's official translations. Slash commands stay the same in every language, and log lines are in English.

To add or fix one, edit the files in `Locales/`: each line is the English text and its translation, and anything missing shows in English.

## License

GPL-3.0 (see [LICENSE.md](LICENSE.md)), because the catalog is built from QuestieDB, which is GPL-3.0. You can still use, change and share it freely, as long as versions you share stay GPL-3.0.
