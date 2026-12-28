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
  settings (`/cr config`), where raids can be switched off too.
- Does not record battlegrounds.
- Retries after loading screens when WoW Forever temporarily ignores a logging request, and keeps trying (every few
  seconds, on entering combat and on a boss pull) for as long as logging is off where it belongs on. If it is still
  off ten seconds after entering, a small window offers a **Start combat log** button; one chat line says when the
  addon started logging in an instance. WoW Forever does not tell whether logging runs, so there the addon sends the
  request again every five seconds and on every pull for the whole visit.
- Logging stopped by hand inside an instance (`/combatlog`, `/clog stop`, the window's button) stays off there until
  you leave the instance.
- `/clog start`, `/clog stop`, shift-click on the minimap icon and the record button in the loot panel's title bar
  start and stop the log by hand; `/clog` alone tells whether logging runs.
- The `/cr` window (in a Russian client the addon is «CR Компаньон») is sized by its bottom right corner: dragging
  it scales the whole window, a double-click brings it back to its own size, and both size and place are kept.
- Shows the guild's icon at the minimap, with a green dot while recording.
- Craft orders in the game for every guild member (the hammer in the window's title bar, `/cr craft [query]`): find a recipe in the
  guild's crafts catalog, order it from a guild crafter with a note, and take, finish or decline the orders made to
  you, as on cr.danpiel.net/crafts; it goes through the addon of an officer with CR Sidekick online. See
  [docs/crafts.md](docs/crafts.md) (in Russian).
- Tells guild members without CR Sidekick that a newer version of the addon is out, with the address to copy
  ([below](#news-of-a-new-version)).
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

- **Click**: the Chain Reaction window (`/cr`); **right-click**: the settings; **shift-click**: start or stop
  combat logging.
- The tooltip says whether logging runs, in which instances it switches on by itself, and how the data stands with
  the site.
- Hide or show it in the settings or with **`/clog minimap`**. Its position and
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
Sidekick uploads them. An officer who may create guild events adds the site's raid to the in-game guild calendar with
one click (**To the calendar** on the raid's sign-ups). Each part can be switched off in Sidekick, and only
the site's guild is recorded. See [docs/guild.md](docs/guild.md) (in Russian).

### The window (2.0)

`/cr` opens one window about one raid: the raid is picked in the drop-down list at the top left (its day, how many
signed up, your own answer), and the window stands on that raid's art. Under it are four tabs. The window has two
faces, and a switch at the top for those who have both:

- **My sign-up**, everyone's: **Answer**, **Spec**, **Reserves**, **Outcome**. The first time through a raid the tabs
  are steps taken in order, with **Back** and **Next** at the bottom; once the raid is answered every tab is free.
  "Can't come" ends the walk at once, and a class with one spec skips the second step.
  - *Answer*: coming, maybe, can't come, and who else goes.
  - *Spec*: the class's specs as cards with their role, and what the raid is still short of (no tank, no healer).
  - *Reserves*: the bosses' faces in a row and the picked boss's items under them, with who else reserved each; items
    the class cannot wear can be dimmed. With one reserve a character, a click on another item swaps it. A reserve is
    given back 30 seconds after the last change at the earliest, as on the site; the strip counts it down.
  - *Outcome*: your reserves and who else wants them, the raid's line-up by role, and the next raid without an answer.
- **I run it**, the guild master's and officers': **Sign-ups**, **Gathering**, **Loot**, **Results**.
  - *Sign-ups*: the line-up by role and what is reserved by whom; **Close reserves** or **Open reserves**, **Random** (the
    soft reserves of someone from outside the guild, `/cr guest Name [item]`), **Title and time** (with the reserves
    per player) and **To the calendar**.
  - *Gathering*: three lists, online and not in the group (each with **Invite**), in the group, offline; one button
    invites everyone online (`/cr invite`; a party that cannot take them all becomes a raid first). **Call in guild
    chat** (`/cr gather [minutes|stop]`) calls the guild and, for 15 minutes unless told otherwise, invites whoever
    answers there with an invite keyword, alone or leading the line ("+ heal").
  - *Loot* is a narrow panel at the edge of the screen in the window's place ([below](#the-loot-panel)).
  - *Results*: everything given out, the latest on top, with who, what for, the +N and the time; the arrow of a row
    takes an award back after a second click. **Finish the raid** is here from an hour before the start.

The orders to crafters and the settings are windows of their own, behind the hammer and the gear at the top right.

The guild master and officers need CR Sidekick to change raids; members do not. A member's answer, spec and reserves
go by addon message to an officer online, whose addon keeps them until their Sidekick takes them to the site; with no
officer online they wait and go when one comes. An officer's other characters on the computer with their Sidekick need
nobody online: they see the raids and the crafts catalog, and their answers and orders go with that Sidekick. The bottom strip says where the answer is in plain words. The raids,
the line-up and the others' reserves come from an officer's addon too: officers' addons swap the site's data when one
has newer, and a member's addon may hand on an officer's raids when no officer is online. Opening the window asks for
fresh data (every 30 seconds at most). After a login or a reload, a coming raid the character has not answered opens
its first step by itself, once, never in combat or an instance (off in the settings).

What this computer's addon keeps for the site (changes of the raids, members' sign-ups, craft orders, awards, guild
data) waits for a `/reload`. The bottom strip of the officers' face counts it and has the **Send** button, which
reloads; with nothing waiting it says that everything is on the site.

- **Craft orders** (`/cr craft [query]`, everyone), in three columns: the search of the guild's crafts catalog by name
  as you type, in Russian or English, or by a shift-clicked item; the recipe picked, with its reagents, the crafters
  and their skill, a note and **Order**; the orders to you with **Take**, **Done** and **Decline**, over your own. In
  the game an order is always for the character you are on. Orders and answers go through an officer with CR Sidekick
  online; with none online they wait. The chat says once a session how many orders await your answer, and when one of
  yours was taken, done or declined. See [docs/crafts.md](docs/crafts.md) (in Russian).
- **Settings** (`/cr config`, right-click on the minimap icon): the sign-up and the roll window that open by
  themselves, group invites (accept them from guild members; invite whoever whispers one of the keywords, `inv, инв, +`
  by default, or writes one in guild chat when that is on; keyword invites are on by default for officers only), the
  combat log and the minimap icon, and for officers the loot: the panel opening with a boss's loot, hiding the game's
  loot window, the roll length. The same settings are a page of the settings window Danpiel's addons share
  (`/daddons`, `SharedSettings.lua`).

`/cr help` lists the commands: everyone's, and for officers the loot and raid ones besides; `/cr awards` (once
`/cr log`, which still works) prints the raid's awards.

The site's roster, bank and calendar data has no window of its own: the minimap icon's tooltip tells how it stands.

See [docs/raid.md](docs/raid.md) (in Russian).

### The loot panel

The officers' **Loot** tab is a narrow panel at the edge of the screen, so the game stays in sight. It opens by itself
when the master looter opens a boss's loot in a guild raid (loot method Master Looter, you hand out the loot, the site
has a raid for this instance within a day; the settings switch this off) and with every roll (`/cr roll`). `/cr loot`
opens or closes it by hand. The raid the loot is for is picked by the instance and the time, or in the list on top.
Each item worth rolling (rare or better, or reserved) has a card with who reserved it, who of them is not here, and
two buttons:

- **Roll**: the guild's rolls (SR > MS+1 > OS). They show on the card as they come, with the seconds left, who passed
  and, at the end, the winner and the one button that gives the item; a tie is rolled again.
- **Give…**: what for (main spec, off spec, disenchant) and to whom, the item's reservers first; a reserver's item is
  logged as the reserve. **Someone at random** draws from the whole group with nobody rolling: the addon numbers the group in
  the raid chat (the master loot candidates while the item lies in the loot window, else everyone online) and rolls the
  game's own `/roll 1-N` for you, so the server's number picks who gets it, for all to see. It counts as OS (no +1).
  Without `RandomRoll` the addon asks you to type `/roll N`.

An item given from the game's own loot window waits on top of the panel for its reason: main spec, off spec or
disenchant; a reserver's item and one given to the winner of its rolls are logged without asking. A disenchant adds no
+1 and goes to the site like any award. `/cr award Name sr|ms|os|de [item]` does the same by hand. Under the cards is
what the raid got so far. The panel closes with the game's loot window unless a roll, its result or a question waits,
or it was opened by hand.

While the panel is open with the loot, the game's own loot window goes see-through for the master looter and lets the
mouse pass (a setting, on by default). It is not hidden, because hiding it closes the loot, and handing an item out
(`GiveMasterLoot`) needs the loot open. A line under the cards says how much more lies in it (money, items not worth a
roll) and brings it back. The game's window is itself again when the loot closes, when the panel goes or with the
setting off; another addon's loot window is left alone.

An item's tooltip shows under the mouse on its icon as well as on its name.

### Everyone's roll window

Every addon in the raid or party shows the drop in a roll window of its own (`RollGame.lua`, `RollUI.lua`;
`/cr rolls` shows or hides it, the settings switch it off). It opens by itself only for news that concern the
player: a drop with their reserve, rolls they have buttons in, an item they won or got; other news only refreshes it
when it is open. The master looter's addon (the guild master's or an officer's)
tells the group over addon messages what the boss dropped, when the rolls for an item open and how they ended, and who
got it; only messages from an officer in your group count. While rolls run, a card on top shows the seconds as a bar,
who rolled what with the +1, and big buttons: **Main spec** and **Off spec** when anyone rolls, one button for a
reserver in a reserve's rolls or for one of those tied, and **Pass**, which can be taken back. A roll button runs the
game's own `/roll` (1–100, for the off spec 1–99), so the number is the server's and the master looter's addon reads it
from the chat as before, and whispers the choice to the master looter, whose panel then lists who passed. After your
roll the card says whether you are ahead and of whom. Under the card is what else the boss dropped: how each item goes,
your own reserve in gold, and how it went. The window goes by itself a while after the last rolls ended, unless it was
opened by hand or the mouse is on it.

**Officers only.** Only the guild master and officers (guild rank index 0 or 1, the site's `GUILD_OFFICER_RANK`) give
loot out in Chain Reaction, and the site takes awards only from them. So the loot panel, rolls, awards and undoing
an award are theirs alone, as is the window's **I run it** face. A master looter of a lower rank, or one outside a guild,
gets no window when they open a boss's loot, only one line in the chat, once a session, saying that the guild master
and officers give the loot out. `/cr loot`, `/cr roll` and `/cr award` answer them with the same line. Members see
the drops and the results in the roll window.

### News of a new version

CR Sidekick keeps the addon up to date by itself. For everyone else the addons in the guild tell each other their
version in the guild channel (`UpdateCheck.lua`): one that hears of a newer version says so once in the chat and keeps
an **Update** button in the window's title bar until it is installed. The button opens the address to copy,
cr.danpiel.net/downloads: the game lets no addon open a link or download anything.

### Site raids and how changes travel

WoW reads addon files only at login and `/reload`. `LootSync.lua`, which CR Sidekick rewrites about once a minute,
therefore reaches the game only with a reload: a raid created on the site while you play shows after `/reload`. The
minimap icon's tooltip says from when the site's data is; the window's bottom strip counts the changes waiting, and its
**Send** button reloads.

Changes made to a raid in the window (reserves open or closed, finished, title, start, SR per character) are stored in
`ChainReactionCompanionDB.loot.RaidEdits`, one record per raid (`Uid`, `Raid`, `Changed`, `By` and the changed
fields `Status`, `Title`, `Starts`, `SR`). The game writes them at `/reload` or logout; CR Sidekick sends them to the
site (`POST /api/loot/raids`, officers only) and reports it in `LootSync.lua` as `uploaded.raids`. Until then the
addon shows the raid with the changes laid over the site's data; it drops the record once Sidekick has taken it, or
after 7 days if it never does. Reopening SR after the raid's automatic close time does not stick: the site closes it
again, as on its own page. The upload needs CR Sidekick 0.26.0 or newer.

Only the guild master and officers (guild rank index 0 or 1) change raids, as on the site; anyone else has no such
face, and a change that gets through anyway is refused with a line in the chat. A change the site does not have yet
can still be dropped in **Title and time** (**Back to the site's**).

**Boss kills.** The guild master's or an officer's addon records each boss killed in a guild raid (`ENCOUNTER_END`
in a raid instance the site has a raid for now, found as the loot panel finds it) in
`ChainReactionCompanionDB.loot.Kills`, one record per site raid and boss (`Uid` = `k:<raid>:<encounter>`, `Raid`,
`Instance`, `Zone`, `Encounter`, `Name`, `At`, `By`). It then asks the server for the saved instances
(`RequestRaidInfo`), whose answer adds the lockout: the boss's place among its bosses (`Index` of `Count`), when it
resets (`Resets`, set once so the record does not change by a second and go to the site again) and its number
(`Lockout`, told by the character that saw the kill). CR Sidekick uploads the records, so the site knows which raids of
a week go on in one lockout and which of its bosses are dead: the next raid in it does not offer their loot for soft
reserves. Records go after 14 days; nothing shows in the game (`KillCore.lua`,
`KillGame.lua`; see [docs/loot.md](docs/loot.md)).

WoW Forever's `LoggingCombat()` does not say whether logging runs, so the addon keeps that state from its own
switches, `/combatlog` and `/clog`.

1.6.0 reads the roster changes from the game's guild event log (the one the guild window shows) instead of the chat:
ten seconds after login, every ten minutes and right after a roster message in the chat. Forever's names with
surnames now come through whole, kicks and promotions included, and the first read brings the log's last hundred
entries. A client without the log still reads the chat, surnames allowed.

The windows, tooltips, `/cr` output and the chat announcements follow the client's language: Russian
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
