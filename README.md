<p align="center">
  <a href="https://forever.chronicleclassic.com/?utm_source=github&amp;utm_medium=referral&amp;utm_campaign=evergreen&amp;utm_content=readme_logo">
    <img src="assets/ChronicleLogoCenter.svg" alt="Chronicle" width="400" />
  </a>
</p>

# Chain Reaction Companion

> Automatic combat logging for World of Warcraft: Forever.

> **Chain Reaction Companion** began as the Chain Reaction fork of
> [Emyrk/ChronicleCompanionForever](https://github.com/Emyrk/ChronicleCompanionForever) (Chronicle Companion Forever).
> It keeps the automatic combat logging and adds the guild's loot module `/cr` ([below](#chain-reaction-loot-cr)),
> which works with the guild's tray app [CR Sidekick](https://github.com/Danpiel/cr-sidekick) (Chronicle Sidekick before 0.25.0).
> Download it from the [releases](https://github.com/Danpiel/ChronicleCompanionForever/releases/latest); it is
> not on CurseForge.

> **Names kept on purpose:** the addon's folder `ChronicleCompanionForever`, its SavedVariables
> `ChronicleCompanionForeverDB`, the GitHub repository Danpiel/ChronicleCompanionForever and the release zip names do
> not change, so an update keeps your awards and settings, and CR Sidekick and Forever Addons keep finding the addon.
> The slash command is `/cr`; `/crl` and `/crloot` still work as aliases.

Chain Reaction Companion starts and stops combat logging automatically so your logs are ready to upload to **[Chronicle Forever](https://forever.chronicleclassic.com/?utm_source=github&utm_medium=referral&utm_campaign=evergreen&utm_content=readme_intro)**. Out of the box there is nothing to set up; the fork's settings are in `/cr config`.

## Features

- Enables combat logging and Advanced Combat Logging when you enter an instance.
- Automatically stops combat logging when you leave the instance, if the addon switched it on: logging you started
  yourself (`/combatlog`) is left alone.
- Logs dungeons, raids, arenas, scenarios, and other non-battleground instances; each of the three kinds, or
  automatic logging as a whole, can be switched off in the Settings tab (`/cr config`).
- Does not record battlegrounds.
- Retries after loading screens when WoW Forever temporarily ignores a logging request, and keeps trying (every few
  seconds, on entering combat and on a boss pull) for as long as logging is off where it belongs on. If it is still
  off ten seconds after entering, a small window offers a **Start combat log** button; one chat line says when the
  addon started logging in an instance.
- Logging stopped by hand inside an instance (`/combatlog`, `/clog stop`, the window's button) stays off there until
  you leave the instance.
- The Chain Reaction window (`/cr`) has a **Start/Stop combat log** button in its title bar; `/clog start`,
  `/clog stop` and shift-click on the minimap icon do the same, `/clog` alone tells whether logging runs.
- Shows the guild's icon at the minimap, with a green dot while recording.

Combat logs are written to the game's normal `Logs/WoWCombatLog.txt` location.

## Recommended: CR Sidekick

For the most convenient experience, use **[CR Sidekick](https://github.com/Danpiel/cr-sidekick)** alongside this addon. The guild's desktop app runs on Windows and Linux: it uploads your WoW combat logs to Forever Logs (or Chronicle) and carries the loot, roster, bank and calendar between the game and [cr.danpiel.net](https://cr.danpiel.net).

Download it from the **[CR Sidekick releases page](https://github.com/Danpiel/cr-sidekick/releases/latest)**.

## Installation

1. Download the latest release of Chain Reaction Companion.
2. Extract the addon into your WoW Forever `Interface/AddOns` directory.
3. Ensure the folder is named `ChronicleCompanionForever`.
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
- Hide or show it in the Settings tab or with **`/clog minimap`** (`/chronicle minimap` also works). Its position and
  visibility are saved account-wide.

## Chain Reaction loot (`/cr`)

This fork adds a RollFor-like loot module for the guild Chain Reaction: rolls by the guild's rule
**SR > MS+1 > OS**, soft and hard reserves from [cr.danpiel.net](https://cr.danpiel.net), the raid's +1 counts, master
loot, and an award log that [CR Sidekick](https://github.com/Danpiel/cr-sidekick) uploads back to the raid's page. The reserves
arrive in `LootSync.lua`, which Sidekick rewrites; `/reload` loads them. See [docs/loot.md](docs/loot.md) (in Russian).

Since 1.3.0 the module also records for the site what only the game shows: roster changes read from the system chat
(joins, leaves, kicks, invites, promotions and demotions), the guild bank's tabs, money and transaction log when you
open the bank, and the guild calendar's events after login. They are kept in `ChronicleCompanionForeverDB.guild` and
Sidekick uploads them. `/cr guild` shows the site's upcoming events and, for officers who may create guild events,
adds a missing one to the in-game guild calendar with one click. Each part can be switched off in Sidekick, and only
the site's guild is recorded. See [docs/guild.md](docs/guild.md) (in Russian).

1.3.0 also makes the module the guild's tool in one window, flat and in the site's colours, with four tabs:

- **Loot** — the site raid card (**Raid ▸** cycles the raids, **Loot window** opens the roll window) and under it
  everything the raid got and who it went to: icon, item (quality colour, tooltip), → recipient, SR / MS / OS with
  the +N, time. The latest award is at the bottom, the mouse wheel scrolls, the header counts items and players.
  Awards from the game's log and those officers entered on the site (marked "(site)") are listed; shift-click on the
  mark undoes an award. The **Loot window** button and the undo marks are for the guild master and officers only.
- **Raid** — the site's raids as a list (as CR Sidekick wrote them: from 3 days back to 14 days ahead, soonest
  first) with **Close SR** / **Open SR** on each row; a click on a raid opens its details (title, start, SR per
  character, Open SR / Close SR / Finish the raid, "The loot is for this raid") and below them the sign-ups and
  **Invite sign-ups** (`/cr invite`): who is online gets an invite, a party that cannot take everyone becomes a raid
  first, "maybe" answers only when ticked. Needs the site and Sidekick that pass the sign-ups on (the raid's
  `signups` in `LootSync.lua`). Only the guild master and officers change raids. Every guild member at level 60
  also signs up there (`/cr signup`): the answer, the spec and soft reserves picked boss by boss go by addon message
  to an officer online, whose addon keeps them until their CR Sidekick takes them to the site; with no officer online
  the signup waits and goes when one comes. After a login or a reload, a coming raid the character has not answered
  opens its signup by itself, once, never in combat or an instance (off in Settings → Loot).
- **Guild** — how the data stands with the site (when Sidekick wrote it, what of the awards, roster, bank and
  calendar is uploaded or still waits for a `/reload`), the site's events for the calendar, the roster changes.
- **Settings** (`/cr config`, right-click on the icon, or Options → AddOns → Chain Reaction) — combat logging, the
  icon, invites (accept group invites from guild members; invite whoever whispers one of the keywords, `inv, инв, +` by
  default, or writes one in guild chat when that is on; guild members only if wanted), the loot window and the raid
  signup that opens by itself.

See [docs/raid.md](docs/raid.md) (in Russian).

### Loot window

The master looter gets a small loot window, separate from the main window. It opens by itself when the master looter
opens a boss's loot in a guild raid (loot method Master Looter, you hand out the loot, the site has a raid for this
instance within a day; the switches in Settings work as before) and with every roll (`/cr roll`). Each item worth
rolling (rare or better, or reserved) has a row: icon, link, under it the SR names, the HR note or "MS / OS", and
reservers who are not in the raid, and a **Roll** button. Under the items, while a roll runs or its result waits: who
rolled (best first), the result, and one button for what comes next (**Stop** while rolling, **Award** to the winner,
**Reroll** on a tie) next to **Cancel**. The window closes with the game's loot window unless a roll or its result
waits. `/cr loot` opens or closes it by hand, as does the **Loot window** button on the Loot tab. It remembers its
position.

**Officers only.** Only the guild master and officers (guild rank index 0 or 1, the site's `GUILD_OFFICER_RANK`) give
loot out in Chain Reaction, and the site takes awards only from them. So the loot window, rolls, awards and undoing
an award are theirs alone. A master looter of a lower rank, or one outside a guild, gets no window when they open a
boss's loot, only one line in the chat, once a session, saying that the guild master and officers give the loot out.
`/cr loot`, `/cr roll` and `/cr award` answer them with the same line. The Loot tab still shows them what the raid
got, without the **Loot window** button and the undo marks. The Settings switches work as before.

### Site raids and how changes travel

WoW reads addon files only at login and `/reload`. `LootSync.lua`, which CR Sidekick rewrites about once a minute,
therefore reaches the game only with a reload: a raid created on the site while you play shows after `/reload`, and
the **Reload** button on the Raid tab does it. The list's head says from when the site's data is and how many raids
have changes waiting.

Changes made in the Raid tab (SR open or closed, finished, title, start, SR per character) are stored in
`ChronicleCompanionForeverDB.loot.RaidEdits`, one record per raid (`Uid`, `Raid`, `Changed`, `By` and the changed
fields `Status`, `Title`, `Starts`, `SR`). The game writes them at `/reload` or logout; CR Sidekick sends them to the
site (`POST /api/loot/raids`, officers only) and reports it in `LootSync.lua` as `uploaded.raids`. Until then the
addon shows the raid with the changes laid over the site's data; it drops the record once Sidekick has taken it, or
after 7 days if it never does. Reopening SR after the raid's automatic close time does not stick: the site closes it
again, as on its own page. The upload needs CR Sidekick 0.26.0 or newer.

Only the guild master and officers (guild rank index 0 or 1) change raids, as on the site. Anyone else sees the
raids and their sign-ups, but the list has no **Close SR** / **Open SR** buttons, and the details' fields and buttons
cannot be changed. The details say who may change the raid, and a change that gets through anyway is refused with a
line in the chat. **Reload**, **Undo** for changes already waiting, "The loot is for this raid" and the invites work
for everyone.

1.5.0 redraws the window in soft rounded cards with line icons, the tab's name beside the title and each card's
hint in the tooltip of the small i in its header. The window and the combat log prompt stay where you drag them.
WoW Forever's `LoggingCombat()` does not say whether logging runs, so the addon keeps that state from its own
switches, `/combatlog` and `/clog`: the title bar's button no longer flips by itself or reports a refusal.

1.6.0 reads the roster changes from the game's guild event log (the one the guild window shows) instead of the chat:
ten seconds after login, every ten minutes and right after a roster message in the chat. Forever's names with
surnames now come through whole, kicks and promotions included, and the first read brings the log's last hundred
entries. A client without the log still reads the chat, surnames allowed.

The loot and guild windows, tooltips, `/cr` output and the chat announcements follow the client's language: Russian
on a Russian (`ruRU`) client, English on any other. The texts live in `Locale.lua`; the fields, kinds and ids that
Sidekick uploads are the same in any language.

## Upload Logs

View and upload your logs at **[forever.chronicleclassic.com](https://forever.chronicleclassic.com/?utm_source=github&utm_medium=referral&utm_campaign=log_upload&utm_content=readme_upload)**.

## Releasing

Every push and pull request runs the Lua tests (`tests/test_*.lua` under Lua 5.1). A version tag matching `v*`,
such as `v1.2.0`, also packages the addon with the BigWigs packager and publishes the zip as a GitHub release; raise
`## Version` in the TOC first. The fork has no CurseForge project, so its TOC carries no `X-Curse-Project-ID`: an
addon manager then cannot mistake it for the upstream addon and replace it with an upstream update.

## License

Chain Reaction Companion is available under the [MIT License](LICENSE).
