<p align="center">
  <a href="https://forever.chronicleclassic.com/?utm_source=github&amp;utm_medium=referral&amp;utm_campaign=evergreen&amp;utm_content=readme_logo">
    <img src="assets/ChronicleLogoCenter.svg" alt="Chronicle" width="400" />
  </a>
</p>

# Chronicle Companion Forever

> Automatic combat logging for World of Warcraft: Forever.

> **This is the Chain Reaction fork** of [Emyrk/ChronicleCompanionForever](https://github.com/Emyrk/ChronicleCompanionForever).
> It keeps the automatic combat logging and adds the guild's loot module `/crl` ([below](#chain-reaction-loot-crl)),
> which works with the [Chain Reaction fork of Chronicle Sidekick](https://github.com/Danpiel/chronicle-sidekick).
> Download it from the [releases](https://github.com/Danpiel/ChronicleCompanionForever/releases/latest); it is
> not on CurseForge.

Chronicle Companion Forever starts and stops combat logging automatically so your logs are ready to upload to **[Chronicle Forever](https://forever.chronicleclassic.com/?utm_source=github&utm_medium=referral&utm_campaign=evergreen&utm_content=readme_intro)**. There are no prompts and no settings to manage.

## Features

- Enables combat logging and Advanced Combat Logging when you enter an instance.
- Automatically stops combat logging when you leave the instance.
- Logs dungeons, raids, arenas, scenarios, and other non-battleground instances.
- Does not record battlegrounds.
- Retries after loading screens when WoW Forever temporarily ignores a logging request.
- Shows a green minimap icon while recording and a red icon when not recording.

Combat logs are written to the game's normal `Logs/WoWCombatLog.txt` location.

## Recommended: Chronicle Sidekick

For the most convenient experience, use **[Chronicle Sidekick](https://github.com/Emyrk/chronicle-sidekick)** alongside this addon. The desktop app runs on Windows, macOS, and Linux and helps send your WoW combat logs to the correct Chronicle community.

Download it from the **[Chronicle Sidekick releases page](https://github.com/Emyrk/chronicle-sidekick/releases/latest)**.

## Installation

1. Download the latest release of Chronicle Companion Forever.
2. Extract the addon into your WoW Forever `Interface/AddOns` directory.
3. Ensure the folder is named `ChronicleCompanionForever`.
4. Enable **Chronicle Companion Forever** from the AddOns menu.

No configuration is required.

### Minimap icon

The minimap icon uses the green/red textures from [Chronicle Companion WoTLK](https://github.com/Emyrk/ChronicleCompanionWoTLK). It reflects the actual combat-logging state and updates automatically.

- **Ctrl-click** the icon to hide it without stopping recording.
- Use **`/clog minimap`** to show or hide it again (`/chronicle minimap` also works).
- Visibility is saved across reloads and logins (account-wide).

## Chain Reaction loot (`/crl`)

This fork adds a RollFor-like loot module for the guild Chain Reaction: rolls by the guild's rule
**SR > MS+1 > OS**, soft and hard reserves from [cr.danpiel.net](https://cr.danpiel.net), the raid's +1 counts, master
loot, and an award log that Chronicle Sidekick ([its fork with loot sync](https://github.com/Danpiel/chronicle-sidekick)) uploads back to the raid's page. The reserves
arrive in `LootSync.lua`, which Sidekick rewrites; `/reload` loads them. See [docs/loot.md](docs/loot.md) (in Russian).

Since 1.3.0 the module also records for the site what only the game shows: roster changes read from the system chat
(joins, leaves, kicks, invites, promotions and demotions), the guild bank's tabs, money and transaction log when you
open the bank, and the guild calendar's events after login. They are kept in `ChronicleCompanionForeverDB.guild` and
Sidekick uploads them. `/crl guild` shows the site's upcoming events and, for officers who may create guild events,
adds a missing one to the in-game guild calendar with one click. Each part can be switched off in Sidekick, and only
the site's guild is recorded. See [docs/guild.md](docs/guild.md) (in Russian).

The loot and guild windows, tooltips, `/crl` output and the chat announcements follow the client's language: Russian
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

Chronicle Companion Forever is available under the [MIT License](LICENSE).
