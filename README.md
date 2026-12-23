# Chain Reaction Companion

> Automatic combat logging for World of Warcraft: Forever.

> **Chain Reaction Companion** is the Chain Reaction guild's addon for WoW Forever: automatic combat logging and the
> guild's loot module `/cr` ([below](#chain-reaction-loot-cr)), which works with the guild's tray app
> [CR Sidekick](https://github.com/Danpiel/cr-sidekick). Download it from the
> [releases](https://github.com/Danpiel/ChainReactionCompanion/releases/latest); it is not on CurseForge.

> **The rename (since 1.9.0):** the addon's folder and `.toc` are now `ChainReactionCompanion`, and the repository is
> Danpiel/ChainReactionCompanion (GitHub redirects the old name, Danpiel/ChronicleCompanionForever). The saved data
> was the global `ChronicleCompanionForeverDB` until 1.20.0, which moves it to `ChainReactionCompanionDB` at the first
> login, with all awards and settings; while CR Sidekick is older than 0.39.0 it is saved under the old name too. Each release
> carries `ChainReactionCompanion.zip` and, for the move, `ChronicleCompanionForever.zip`: the same addon in a folder
> under the old name, for CR Sidekick 0.27.0 and older, which install only that folder. CR Sidekick 0.28.0 and newer
> installs the new folder, copies each account's SavedVariables file `ChronicleCompanionForever.lua` to
> `ChainReactionCompanion.lua` and moves the old folder to its backups. When both folders are installed anyway, the
> addon switches the old one off for the next login and says in the chat to delete it (`addon.OldFolder` in
> `ChainReactionCompanion.lua`).
> The slash command is `/cr`; `/crl` and `/crloot` still work as aliases.

Chain Reaction Companion starts and stops combat logging automatically, so your logs are ready for
[CR Sidekick](#recommended-cr-sidekick) to upload to Forever Logs. Out of the box there is nothing to set up; the
settings are in `/cr config`.

## Features

- Enables combat logging and Advanced Combat Logging when you enter an instance.
- Automatically stops combat logging when you leave the instance, if the addon switched it on: logging you started
  yourself (`/combatlog`) is left alone.
- Logs raids by default; dungeons and other non-battleground instances (arenas, scenarios) once switched on in the
  Settings tab (`/cr config`), where raids or automatic logging as a whole can be switched off too.
- Does not record battlegrounds.
- Retries after loading screens when WoW Forever temporarily ignores a logging request, and keeps trying (every few
  seconds, on entering combat and on a boss pull) for as long as logging is off where it belongs on. If it is still
  off ten seconds after entering, a small window offers a **Start combat log** button; one chat line says when the
  addon started logging in an instance. WoW Forever does not tell whether logging runs, so there the addon sends the
  request again every five seconds and on every pull for the whole visit.
- Logging stopped by hand inside an instance (`/combatlog`, `/clog stop`, the window's button) stays off there until
  you leave the instance.
- The Chain Reaction window (`/cr`) has a combat log switch in its title bar (a record icon, a red stop while the
  combat log is being written; the tooltip says which); `/clog start`, `/clog stop` and shift-click on the minimap
  icon do the same, `/clog` alone tells whether logging runs.
- The `/cr` window (in a Russian client the addon is «CR Компаньон») is sized by its bottom right corner: dragging
  it scales the whole window, a double-click brings it back to its own size, and both size and place are kept.
- Shows the guild's icon at the minimap, with a green dot while recording.
- Craft orders in the game for every guild member (the **Craft** tab, `/cr craft [query]`): find a recipe in the
  guild's crafts catalog, order it from a guild crafter with a note, and take, finish or decline the orders made to
  you, as on cr.danpiel.net/crafts; it goes through the addon of an officer with CR Sidekick online. See
  [docs/crafts.md](docs/crafts.md) (in Russian).
- Records what you see in WoW Forever for the LibForever* data libraries: loot, kills, bosses, creatures, NPCs,
  vendors and their prices, trainers, quest turn-ins and their reputation, recipes and items. CR Sidekick sends it to
  cr.danpiel.net ([below](#game-data-for-the-libforever-libraries)).

Combat logs are written to the game's normal `Logs/WoWCombatLog.txt` location.

## Recommended: CR Sidekick

For the most convenient experience, use **[CR Sidekick](https://github.com/Danpiel/cr-sidekick)** alongside this addon. The guild's desktop app runs on Windows and Linux: it uploads your WoW combat logs to Forever Logs and carries the loot, roster, bank and calendar between the game and [cr.danpiel.net](https://cr.danpiel.net).

Download it from the **[CR Sidekick releases page](https://github.com/Danpiel/cr-sidekick/releases/latest)**.

## Installation

1. Download the latest release of Chain Reaction Companion.
2. Extract the addon into your WoW Forever `Interface/AddOns` directory.
3. Ensure the folder is named `ChainReactionCompanion` (`ChainReactionCompanion.zip` of the release holds it so).
   When updating by hand from before 1.9.0, do not delete the old `ChronicleCompanionForever` folder first: unpack
   the new one beside it and log in. In that first session both load, and the old folder's SavedVariables file brings
   your old data, which the new addon takes over, and the game saves it into
   `ChainReactionCompanion.lua` at logout or `/reload`. About 8 seconds after login the addon switches the old
   folder off and says in the chat to delete it and `/reload`; delete it then. CR Sidekick 0.28.0 and newer does
   the move itself: nothing to do.
4. Enable **Chain Reaction Companion** from the AddOns menu.

No configuration is required.

### Minimap icon

The icon is Chain Reaction's (`Media/Guild.tga`, made from the site's `icon-512.png`); a green dot
(`Media/GuildRec.tga`) shows that combat logging actually runs. It is a [LibDataBroker](https://github.com/tekkub/libdatabroker-1-1)
launcher shown by LibDBIcon (both in `Libs/`), so it stays where you drag it on the minimap's rim, and minimap button
collectors (EllesmereUI's minimap button box and the like) can take it into their box as `LibDBIcon10_Chain Reaction`:
the addon never moves it back.

- **Click**: the Chain Reaction window (`/cr`); **right-click**: its Settings tab; **shift-click**: start or stop
  combat logging.
- The tooltip says whether logging runs, in which instances it switches on by itself, and how the data stands with
  the site.
- Hide or show it in the Settings tab or with **`/clog minimap`**. Its position and
  visibility are saved account-wide.

## Chain Reaction loot (`/cr`)

This fork adds a RollFor-like loot module for the guild Chain Reaction: rolls by the guild's rule
**SR > MS+1 > OS**, soft and hard reserves from [cr.danpiel.net](https://cr.danpiel.net), the raid's +1 counts (an MS
win adds +1 only for an epic or better: below epic the MS roll ignores the +1 and the win adds none), master
loot, and an award log that [CR Sidekick](https://github.com/Danpiel/cr-sidekick) uploads back to the raid's page. The reserves
arrive in `LootSync.lua`, which Sidekick rewrites; `/reload` loads them. See [docs/loot.md](docs/loot.md) (in Russian).

Since 1.3.0 the module also records for the site what only the game shows: roster changes (since 1.6.0 from the
guild's event log, on a client without it from the system chat: joins, leaves, kicks, invites, promotions and demotions), the guild bank's tabs, money and transaction log when you
open the bank, and the guild calendar's events after login. They are kept in `ChainReactionCompanionDB.guild` and
Sidekick uploads them. `/cr guild` shows the site's upcoming events and, for officers who may create guild events,
adds a missing one to the in-game guild calendar with one click. Each part can be switched off in Sidekick, and only
the site's guild is recorded. See [docs/guild.md](docs/guild.md) (in Russian).

1.3.0 also makes the module the guild's tool in one window, flat and in the site's colours, with tabs. Since
1.9.0 the tabs go by guild rank: the guild master and officers have all five, everyone else **Raid** (the signup),
**Craft** and **Settings**, and the window opens on Raid for them. CR Sidekick is needed by officers; for members it is optional
(log uploads, the site's data at hand). The window is wide: the tabs stand in a column on the left, the tab beside
them (a list on the left and the picked entry's cards on the right, or two columns of cards), and a strip at the
bottom says how the tab stands.

- **Loot** (officers) — on the left the raid the loot is for (by itself, by the instance and the time, or one of the
  site's raids, the latest first) and **Loot window**, which opens the loot window; on the right everything the raid
  got and who it went to: icon, item (quality colour, tooltip), recipient, SR / MS / OS with the +N, time. The latest
  award is at the bottom, the mouse wheel scrolls, the header counts items and players. Awards from the game's log and
  those officers entered on the site (marked with a sync icon) are listed; shift-click on the arrow of a row undoes an award.
- **Raid** — for officers, the site's raids listed on the left (as CR Sidekick wrote them: from 3 days back to 14 days
  ahead, soonest first) and the one picked on the right; with none picked, the first one still to come. A switch over
  the raid gives it three faces: **My signup**, **Manage** and **Randoms · N**. Manage holds the raid's card (title,
  start, SR per character), the gathering card, Open SR / Close SR / Finish the raid, and the sign-ups by role
  (tanks, healers, damage; in a role "maybe" last) with a count of each. **Invite the
  sign-ups** (`/cr invite`): who is online gets an invite, a party that cannot take everyone becomes a raid first,
  "maybe" answers only when ticked. **Randoms** (`/cr guest Name [item]`) enters the soft reserves of a random from
  outside the guild by hand: the name typed or taken from the target, the items ticked in the raid's loot
  list (until the raid is done, SR closed too, within its SR); they count in the rolls at once and reach the site at
  the next `/reload`, where the random is the raid's guest. The raid the loot is for is picked on the Loot tab. **Gather in guild chat** (`/cr gather [minutes|stop]`) calls the guild to
  the raid in guild chat and, for the minutes set (15 by default, 1–120), invites whoever answers there with an
  invite keyword, alone or leading the line ("+ heal"), whatever the guild-chat setting says; it counts down on the
  button, closes by itself and does not outlive a `/reload`. Needs the site and Sidekick that pass the sign-ups on (the raid's
  `signups` in `LootSync.lua`). Only the guild master and officers manage raids. Every guild member at level 60
  signs up there (`/cr signup`, the only face of the tab for members): the answer, the spec (the class's only one,
  or the last one picked, comes chosen) and soft reserves picked boss by boss (the picks listed on top) go by addon
  message to an officer online, whose addon keeps them until their CR Sidekick takes them to the site; with no
  officer online the signup waits and goes when one comes. Its state reads in plain words: not sent, sending,
  accepted (by whom), not accepted, on the site. The raids come from an officer's addon too: officers' addons swap the
  site's data between themselves when one has newer, and a member's addon may hand on an officer's data (marked so in
  the view) when no officer is online; opening the window asks for fresh data (every 30 s at most). After a login or a reload, a coming raid the character has not answered
  opens its signup by itself, once, never in combat or an instance (off in Settings → Raid).
- **Craft** (`/cr craft [query]`, everyone) — the guild's craft orders: search the crafts catalog by name as you type,
  in Russian or English, or shift-click an item while the field is active; each recipe shows the item it makes (icon,
  name in its quality's colour, slot, item level, the game's tooltip on hover); pick a recipe, a crafter (not yourself) and a note,
  and **Order**. **My orders** and **Orders to me** show each order's state in plain words (not sent, with an officer,
  awaits an answer, taken, done, declined, cancelled) with **Cancel**, **Take**, **Done** and **Decline** as the
  site's status allows. The crafters' skill shows in the recipe's colour, as in the game's profession window
  (orange, yellow, green: still gives skill points; grey: none), and a recipe's tooltip adds the skill it is learnt
  at, the reagents with vendor prices, and the trainer or the pattern and where it comes from: from
  LibForeverProfessions, embedded. In the game an order is always for the character you are on. Orders and answers go by addon
  message to an officer with CR Sidekick online, whose addon keeps them until Sidekick takes them to the site; with
  none online they wait. The chat says once a session how many orders await your answer, and when one of your
  orders was taken, done or declined. See [docs/crafts.md](docs/crafts.md) (in Russian).
- **Guild** (officers) — on the left how the data stands with the site (when Sidekick wrote it, what of the awards,
  roster, bank and calendar is uploaded or still waits for a `/reload`); on the right the site's events for the
  calendar and the roster changes.
- **Settings** (`/cr config`, right-click on the icon, or Options → AddOns → Chain Reaction) — everyone's cards, in two columns:
  combat logging with the minimap icon; invites (accept group invites from guild members; invite whoever whispers one
  of the keywords, `inv, инв, +` by default, or writes one in guild chat when that is on; guild members only if
  wanted; keyword invites are on by default for the guild master and officers only); the raid (the signup that opens
  by itself, everyone's roll window). The officers' **Loot** card: the loot window opening with a boss's loot, hiding
  the game's loot window while the loot is given out here, the roll length. The same settings are a page of the
  settings window Danpiel's addons share (`/daddons`, `SharedSettings.lua`).

The window's bottom strip shows a **Waits for /reload: N** pill, only while something does: raid edits, members'
signups, craft orders and answers, awards and guild data for the site. Its tooltip lists them; a click reloads. It
counts only what this computer's Sidekick takes, so a member without Sidekick never sees it; with nothing waiting, the
strip says everything is on the site. `/cr help` gives members
five commands (`/cr`, `/cr signup`, `/cr craft`, `/cr rolls`, `/cr config`) and officers the loot and raid ones
besides; `/cr awards` (once
`/cr log`, which still works) prints the raid's awards.

See [docs/raid.md](docs/raid.md) (in Russian).

### Loot window

The master looter gets a small loot window, separate from the main window. It opens by itself when the master looter
opens a boss's loot in a guild raid (loot method Master Looter, you hand out the loot, the site has a raid for this
instance within a day; Settings → Loot switches this off) and with every roll (`/cr roll`). Each item worth
rolling (rare or better, or reserved) has a card: icon, link, under it the SR names, the HR note or "MS / OS", and
reservers who are not in the raid, and three buttons:

- **Roll**: the guild's rolls (SR > MS+1 > OS).
- **Random**: the whole group by chance, nobody rolling. The addon numbers the group in the raid chat (the master loot
  candidates for the item while it lies in the loot window, else everyone online) and rolls the game's own `/roll 1-N`
  for you: the server's number picks who gets it, in the chat for all to see. The result waits for **Award**, as OS
  (no +1). Without `RandomRoll` the addon asks you to type `/roll N`.
- **No roll**: a list of the group (reservers first, as SR, then everyone else); a pick gives the item at once, and for
  anyone but a reserver a window asks what it was for (below).

While a roll or a random runs or its result waits, it opens under its item's card (under all the cards once the item
left the loot): the seconds left as a bar, who rolled (best first), the result, and one big button for what comes next (**Stop** while rolling, **Award** to the winner,
**Reroll** on a tie) next to **Cancel**; when nobody rolled, a **Give to…** list of the group (the item's reservers
first, as SR, then everyone else) gives the item, with the same question. The window closes with the game's loot window unless a roll
or its result waits. `/cr loot` opens or closes it by hand, as does the **Loot window** button on the Loot tab. It remembers its
position.

While the window is open with the loot, the game's own loot window goes see-through for the master looter and lets
the mouse pass (Settings → Loot, on by default). It is not hidden, because hiding it closes the loot, and handing an
item out (`GiveMasterLoot`) needs the loot open. The **eye** in the window's title brings the game's window back and
makes it see-through again; the **More in the loot: N · game window** button (money, items not worth a roll) does the
same. The game's window is itself again when the loot closes, when this window goes or with the setting off; another
addon's loot window is left alone.

An item given outside the rolls — from the game's own loot window, with **No roll** or with **Give to…** — brings up a
small window that asks the master looter what it was for: **MS**, **OS** or **Disenchant** (`LootAsk.lua`). The answer
logs the award and tells the raid; the close button leaves it out of the log. A reserver's item (SR) and one given to
the winner of its rolls are logged without asking. A disenchant adds no +1 and goes to the site like any award.
`/cr award Name sr|ms|os|de [item]` does the same by hand.

An item's tooltip shows under the mouse on its icon as well as on its name.

### Everyone's roll window

Every addon in the raid or party shows the drop in a roll window of its own (`RollGame.lua`, `RollUI.lua`;
`/cr rolls` shows or hides it, Settings → Raid switches it off). It opens by itself only for news that concern the
player: a drop with their reserve, rolls they have buttons in, an item they won or got; other news only refreshes it
when it is open. The master looter's addon (the guild master's or an officer's)
tells the group over addon messages what the boss dropped, when the rolls for an item open and how they ended, and who
got it; only messages from an officer in your group count. While rolls run, a card on top shows the seconds as a bar, the +1
and who rolled, with big buttons: **MS** and **OS** when anyone rolls, **SR** for a reserver in an SR roll, **Reroll**
for one of those tied, and **Pass**. A roll button runs the game's own `/roll` (1–100 for MS and SR, 1–99 for OS), so
the number is the server's and the master looter's addon reads it from the chat as before, and whispers the choice
to the master looter, whose loot window then lists who passed. Under the card, **Next in the loot** lists the items
with how each goes (HR, SR with the reservers and your own SR in gold, MS / OS) and how it went. The window goes by itself a while after the last rolls
ended, unless it was opened by hand.

**Officers only.** Only the guild master and officers (guild rank index 0 or 1, the site's `GUILD_OFFICER_RANK`) give
loot out in Chain Reaction, and the site takes awards only from them. So the loot window, rolls, awards and undoing
an award are theirs alone, as are the Loot and Guild tabs. A master looter of a lower rank, or one outside a guild,
gets no window when they open a boss's loot, only one line in the chat, once a session, saying that the guild master
and officers give the loot out. `/cr loot`, `/cr roll` and `/cr award` answer them with the same line. Members see
the drops and the results in the roll window.

### Site raids and how changes travel

WoW reads addon files only at login and `/reload`. `LootSync.lua`, which CR Sidekick rewrites about once a minute,
therefore reaches the game only with a reload: a raid created on the site while you play shows after `/reload`. The
Raid tab's bottom strip says from when the site's data is; the pill there counts the changes waiting and reloads.

Changes made in the Raid tab (SR open or closed, finished, title, start, SR per character) are stored in
`ChainReactionCompanionDB.loot.RaidEdits`, one record per raid (`Uid`, `Raid`, `Changed`, `By` and the changed
fields `Status`, `Title`, `Starts`, `SR`). The game writes them at `/reload` or logout; CR Sidekick sends them to the
site (`POST /api/loot/raids`, officers only) and reports it in `LootSync.lua` as `uploaded.raids`. Until then the
addon shows the raid with the changes laid over the site's data; it drops the record once Sidekick has taken it, or
after 7 days if it never does. Reopening SR after the raid's automatic close time does not stick: the site closes it
again, as on its own page. The upload needs CR Sidekick 0.26.0 or newer.

Only the guild master and officers (guild rank index 0 or 1) change raids, as on the site; anyone else has no
management face, and a change that gets through anyway is refused with a line in the chat. The details list what
was changed here and is not on the site yet, with **Undo**.

**Boss kills.** The guild master's or an officer's addon records each boss killed in a guild raid (`ENCOUNTER_END`
in a raid instance the site has a raid for now, found as the loot window finds it) in
`ChainReactionCompanionDB.loot.Kills`, one record per site raid and boss (`Uid` = `k:<raid>:<encounter>`, `Raid`,
`Instance`, `Zone`, `Encounter`, `Name`, `At`, `By`). It then asks the server for the saved instances
(`RequestRaidInfo`), whose answer adds the lockout: the boss's place among its bosses (`Index` of `Count`) and when it
resets (`Resets`, set once so the record does not change by a second and go to the site again). CR Sidekick uploads
the records, so the site knows which bosses of this week's lockout are dead and a later raid of the same week does
not offer their loot for soft reserves. Records go after 14 days; nothing shows in the game (`KillCore.lua`,
`KillGame.lua`; see [docs/loot.md](docs/loot.md)).

1.5.0 redraws the window in soft rounded cards with line icons, the tab's name beside the title and each card's
hint in the tooltip of the small i in its header. The window and the combat log prompt stay where you drag them.
WoW Forever's `LoggingCombat()` does not say whether logging runs, so the addon keeps that state from its own
switches, `/combatlog` and `/clog`: the title bar's switch no longer flips by itself or reports a refusal.

1.6.0 reads the roster changes from the game's guild event log (the one the guild window shows) instead of the chat:
ten seconds after login, every ten minutes and right after a roster message in the chat. Forever's names with
surnames now come through whole, kicks and promotions included, and the first read brings the log's last hundred
entries. A client without the log still reads the chat, surnames allowed.

The loot and guild windows, tooltips, `/cr` output and the chat announcements follow the client's language: Russian
on a Russian (`ruRU`) client, English on any other. The texts live in `Locale.lua`; the fields, kinds and ids that
Sidekick uploads are the same in any language.

## Game data for the LibForever* libraries

The addon records what players see in WoW Forever that the LibForever* libraries (LibForeverLoot,
LibForeverFactions, LibForeverProfessions) are built from: loot windows and the corpses they came from, deaths seen
on target, focus and nameplates, boss encounters, creatures and where they stand, the NPCs and objects you open a
window at, vendors' lists and prices per standing, trainers' services, quest turn-ins with the reputation they paid,
the profession window's recipes and the items met in all of these. The same observation again raises a counter
instead of making a second record. It keeps them in a second SavedVariables global, `ChainReactionCompanionGameData`,
one bucket per build and client language; CR Sidekick sends the buckets to cr.danpiel.net, whose merged
export feeds the libraries' data build. Nothing names a player: no names, GUIDs or guild.

It records only on a WoW Forever client (interface 16000–16999, version 1.N.N) and while CR Sidekick's **Game data**
switch is on (`features.gamedata` in `LootSync.lua`). `/cr gamedata` tells whether it records, the bucket and its
counts. See [docs/gamedata.md](docs/gamedata.md) (in Russian); the contract is CR Sidekick's `docs/cr-gamedata.md`.

`/cr mapshots` (off by default) takes screenshots while you walk through a dungeon, for maps of the dungeons the game
has none of: dLootTable's `tools/stitch_minimap.py` cuts the minimap out of them and joins the pieces. They are whole
screenshots, chat and names included; they stay in the game's folder, and nothing sends them anywhere.

## Releasing

Every push and pull request runs the Lua tests (`tests/test_*.lua` under Lua 5.1). A version tag matching `v*`,
such as `v1.2.0`, also packages the addon with the BigWigs packager and publishes the zip as a GitHub release; raise
`## Version` in the TOC first. Since 1.9.0 the release carries two zips (see the rename above): `ChainReactionCompanion.zip`
and `ChronicleCompanionForever.zip`, the same addon in a folder under the old name (`.github/workflows/release.yml`).
The addon has no CurseForge project, so its TOC carries no `X-Curse-Project-ID`: an addon manager then cannot
mistake it for another addon and replace it with that addon's update.

## License

Chain Reaction Companion is available under the [MIT License](LICENSE).
