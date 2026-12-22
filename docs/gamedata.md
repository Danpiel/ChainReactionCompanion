# Данные игры для библиотек LibForever* (`/cr gamedata`)

Аддон записывает то, что игрок видит в WoW Forever и из чего собираются библиотеки данных LibForeverLoot,
LibForeverFactions и LibForeverProfessions: окна добычи и убийства, боссов, существ и где они стоят, NPC и их окна,
торговцев и цены, учителей, сдачу заданий и репутацию за неё, рецепты в окне профессии и предметы. CR Sidekick
отвозит записи на [cr.danpiel.net](https://cr.danpiel.net), сайт держит их как промежуточную базу и отдаёт сведёнными
в публичный экспорт, а сборка данных библиотек читает его рядом с EG Link. Контракт (форма данных, ворота, путь до
библиотек) — `docs/cr-gamedata.md` в репозитории CR Sidekick; этот файл описывает часть аддона.

Окна и настроек нет: запись идёт сама, строк в чат аддон не пишет. `/cr gamedata` говорит, идёт ли запись (а если
нет — почему), какая корзина сейчас и сколько в ней записей по наборам, и последнюю ошибку, если она была.

## Когда записывает

Все три условия сразу:

1. **Клиент WoW Forever.** `select(4, GetBuildInfo())` от 16000 до 16999 и версия вида `1.N.N` с номером сборки
   (`GameDataCore.Forever`). Любой другой клиент (Classic Era 11507, версия 2.x, retail) не пишет ничего, даже с
   «загружать устаревшие аддоны»: глобальная `ChainReactionCompanionGameData` не создаётся. Это первые из четырёх
   ворот контракта; остальные — у Sidekick, сайта и сборки.
2. **На этом компьютере есть подключённый CR Sidekick и его переключатель «Данные игры» включён:**
   `LootSync.lua` записан Sidekick'ом (`ChainReactionLootSync.version == 1`, `GuildCore.Site`) и
   `ChainReactionLootSync.features.gamedata ~= false` (`GuildCore.Feature`; без переключателя в нём — включено). В
   релизе `LootSync.lua` пустой, так что игра без Sidekick ничего не копит: отправить это было бы некому. Выключенный
   Sidekick пишет `features.gamedata = false`, и после `/reload` аддон перестаёт записывать.
3. **Игра загрузила SavedVariables** (`ADDON_LOADED`) и назвала язык клиента. Мир берётся из `GetRealmName()`, иначе
   из `GetNormalizedRealmName()` или `UnitFullName("player")`; клиент WoW Forever на некоторых сборках не называет
   никакого (пустое или «секретное» значение), и тогда корзина идёт под миром `Forever` (`GameDataCore.NO_REALM`):
   миров у Forever по сути нет, а сайт проверяет сборку клиента, не мир. До 1.17.0 такой клиент не записывал ничего.

## Где лежит

Вторая глобальная SavedVariables аддона, `ChainReactionCompanionGameData`, в том же файле
`WTF/Account/<аккаунт>/SavedVariables/ChainReactionCompanion.lua`:

```lua
ChainReactionCompanionGameData = {
	format = 1,
	buckets = {
		{ build = "1.60.1.71542", interface = 16001, locale = "ruRU", realm = "Thunderstrike", region = 3, axes = 1,
		  portal = "eu", project = 14, first = 1797400000, last = 1797460000,
		  loot = { sources = { ... }, kills = { ... } },
		  creatures = { creatures = { [299] = { ... } } },
		  encounters = { encounters = { ... } },
		  npcs = { npcs = { ... }, objects = { ... }, hidden = { ... } },
		  vendors = { vendors = { ... } }, trainers = { trainers = { ... } },
		  turn_ins = { quests = { ... } }, recipes = { recipes = { ... } }, items = { items = { ... } } },
	},
}
```

- **Корзина** — одна на сборку (`<версия>.<сборка>`), язык клиента и мир; новая сборка, язык или мир начинают новую,
  так что данные разных клиентов не смешиваются. В корзине ещё интерфейс, регион (`GetCurrentRegion`), портал
  (CVar `portal`, строчными) и `WOW_PROJECT_ID`. Корзин не больше шести: седьмая вытесняет ту, в которую писали
  давнее всех (`last`).
- **Наборы** лежат так же, как в файлах EG Link: набор — таблица коллекций (`loot.sources`, `loot.kills`,
  `npcs.npcs`, …), у наборов с одной коллекцией она называется как набор (`creatures.creatures`). Целые ключи — числа.
- **Не больше 20000 записей** на корзину по всем наборам вместе (запись — ключ коллекции: источник добычи, существо,
  NPC, торговец, рецепт, предмет…); сверх этого новые записи не добавляются, а счётчики уже записанных растут.
- **Счётчики перепроверки.** Повторное наблюдение не создаёт вторую запись, а поднимает её счётчик (`windows`,
  `seen`, `visits`, `deaths`, `pulls`). Значения, которые могут расходиться, считаются по каждому значению: цены по
  отношению (`prices[отношение][медь]`), уровни (`levels[уровень]`), реагенты рецепта (`reagentVariants[подпись]`),
  цвет рецепта на навыке (`difficulty[навык][цвет]`), `usable` и `learned` (`"true"`/`"false"`). У каждой записи
  `first` и `last` (unix-секунды).
- **Позиции** — `{ instance, uiMap, mapX, mapY, worldX, worldY, n }`: где стоял персонаж; `mapX`, `mapY` — 0–1 на
  карте `uiMap` (4 знака), `worldX` (на север), `worldY` (на запад) — ярды на `instance` (1 знак, `UnitPosition`), как у EG Link, каждая часть только если
  игра её дала. Позиции ближе 5 ярдов (0,005 карты, где ярдов нет) — одна, с числом `n`; не больше 20 на запись,
  следующая прибавляется к ближайшей. До 1.21.0 включительно `worldX` и `worldY` стояли наоборот: корзину без отметки
  `axes = 1` аддон один раз переворачивает, когда начинает в неё писать, а сайт — когда читает.
- **Ни имён игроков, ни GUID, ни гильдии.** Сдача задания говорит только уровень, расу и сторону персонажа.

## Что и откуда

Боевой лог на WoW Forever аддонам закрыт, поэтому всё — из юнитов, окон и событий игры (`GameDataGame.lua`,
`GameDataWindows.lua`; правила — `GameDataCore.lua`).

- **Существа** (`creatures[npcId]`). Юниты, которые видит игрок: цель, mouseover, фокус, неймплейты
  (`PLAYER_TARGET_CHANGED`, `UPDATE_MOUSEOVER_UNIT`, `PLAYER_FOCUS_CHANGED`, `NAME_PLATE_UNIT_ADDED`). Каждый спаун
  (GUID) раз за сессию: `seen`, имя, `levels`, `classifications` (`UnitClassification`), `reactions[сторона][реакция]`
  (`UnitReaction` к игроку). Питомцы, призванные и игроки не считаются (`UnitPlayerControlled`). `deaths`,
  `positions` (где игрок стоял, когда облутал труп, иначе — когда существо умерло), `rep[раса][фракция][изменение]`.
- **Смерти и трупы** (`loot.kills[ключ]`): смерть считается, когда существо, которое игрок раньше видел живым, стало
  мёртвым (`UnitIsDead`; `UNIT_HEALTH` только для отслеживаемых цели, фокуса и неймплейтов, и при их смене) и не
  захвачено другими (`UnitIsTapDenied`), раз на GUID. Через секунду `CanLootUnit(guid)`: нет добычи — `empty`, нет
  ответа — `unknown`; облутанный за эту секунду труп добычу имел. Ключ как у трупа: `npc:<id>`, `|quest`, если
  существо было связано с заданием персонажа (`C_QuestLog.UnitIsRelatedToActiveQuest`, пока оно было живым юнитом),
  `|group` в группе.
- **Добыча** (`loot.sources[ключ]`, `LOOT_READY`/`LOOT_OPENED`, раз на окно). Источники каждой ячейки — из
  `GetLootSourceInfo`: `npc:<id>` труп, `object:<id>` узел или сундук; `|spell:<id>`, если окно открылось в течение
  2 секунд после заклинания игрока с полосой каста (сбор трав, добыча руды, снятие шкур, открывание) или Обшаривания
  карманов (921) и это не вредоносное заклинание (`C_Spell.IsSpellHarmful`); к трупу заклинание прикладывается,
  только если оно было направлено не на самого игрока (`UNIT_SPELLCAST_SENT`). `fishing:<uiMap>` при рыбалке
  (`IsFishingLoot`), `item:<id>` — контейнер из сумок (`C_Item.GetItemIDByGUID`, иначе предмет, только что
  использованный через `C_Container.UseContainerItem`). Каждый источник считает окно (`windows`) и свои
  `items`/`currencies` (`drops`, `quantity` по его количеству в ячейке), `coins` — окна с деньгами, `copper` — деньги
  (по `PLAYER_MONEY`, только соло и при одном источнике в окне), `positions`. Труп, открытый ещё раз за сессию, не
  считается снова; снятие шкуры с него — другой источник. Секретный GUID не считает ничего.
- **Боссы** (`encounters[encounterId]`): `ENCOUNTER_START` — `pulls`, `difficulties`, имя, `map` (8-е значение
  `GetInstanceInfo`), позиция пулла; `boss1`–`boss5` при пулле и на `INSTANCE_ENCOUNTER_ENGAGE_UNIT` — `bosses` (ID
  существ, без повторов); `ENCOUNTER_END` с успехом — `kills` (повтор того же события в течение 30 секунд не
  считается).
- **NPC и объекты** (`npcs.npcs[npcId]`, `npcs.objects[objectId]`): окна у юнита `npc` (`GOSSIP_SHOW`,
  `QUEST_GREETING`, `QUEST_DETAIL`, `QUEST_PROGRESS`, `QUEST_COMPLETE`, `MERCHANT_SHOW`, `TRAINER_SHOW`,
  `TAXIMAP_OPENED`, `BANKFRAME_OPENED`). Окна у одного NPC с промежутками меньше минуты — один визит, он считается раз:
  `windows`, `levels`, позиция, `interactions[вид]` (Gossip, QuestGiver, Merchant, Trainer, TaxiNode, Banker),
  `offers`/`takes[questId]` (`title`, `level`, `seen`) из списков госсипа (`C_GossipInfo`), приветствия и окна
  задания. В подземелье, где игра прячет NPC (нет GUID), задания считаются по подземелью:
  `npcs.hidden[questId].offers/takes[instance]`.
- **Торговцы** (`vendors[npcId]`, раз за визит): `name`, `repairs` (`CanMerchantRepair`), `visits`, позиция,
  `entries["item:<id>"]` (`currency:<id>`, `#2`, `#3` для повторов) из `C_MerchantFrame.GetItemInfo`: `name`, `stack`,
  `limited` и `stockMax`, `costItems` (`GetMerchantItemCostItem`), `prices[отношение][медь]` (отношение —
  `UnitReaction("npc", "player")`, 4–8), `usable`, `seen`.
- **Учителя** (`trainers[npcId]`, раз за визит): `name`, `seen`, позиция, `services[spellId]` — ID заклинания из
  подсказки услуги (`C_TooltipInfo.GetTrainerService`; услуга без него пропускается), `name`, `rankText`, `icon`,
  `level` (0 — у известного персонажу заклинания — не заменяет уже известный), `skillName`/`skillRank`, `itemId`,
  `prices[отношение][медь]`, `seen`.
- **Сдача заданий** (`turn_ins.quests[questId]` — список разных наблюдений): `QUEST_TURNED_IN` даёт задание, опыт и
  деньги; репутация — разница фракций `C_Reputation` между окном задания (`QUEST_COMPLETE`) и первым
  `UPDATE_FACTION` в течение двух секунд после сдачи (`repFrom = "comparison"`; ничего не изменилось — `rep` нет).
  Совпадающее во всём наблюдение поднимает `seen`; не больше 20 на задание, лишним уходит наименее виденное.
- **Вид существа** (`creatures[npcId].displays[displayId]`, счётчик): ID внешности (`CreatureDisplayInfo`), по
  которому игра рисует портрет, — он нужен dLootTable для иконок боссов на картах. Аддон ставит юнит на невидимую
  модель в один пиксель и спрашивает `GetDisplayInfo`; если клиент ещё не скачал модель, — снова на `OnModelLoaded`.
  На каждое существо до трёх спаунов за сессию. Босс, GUID которого игра скрывает, записан по энкаунтеру:
  `encounters[encounterId].displays[displayId]`.
- **Репутация за убийство** (`creatures[npcId].rep`): изменение фракций на `UPDATE_FACTION` относится к убийству,
  если в пределах двух секунд от него была ровно одна смерть и ни одной сдачи задания.
- **Рецепты** (`recipes[recipeId]`): окно профессии (`TRADE_SKILL_SHOW`, `TRADE_SKILL_LIST_UPDATE`,
  `TRADE_SKILL_DATA_SOURCE_CHANGED`), не чаще раза в минуту на профессию; чужая, гильдейская и NPC-профессия не
  читаются. Из `GetAllRecipeIDs`, `GetRecipeInfo`, `GetRecipeSchematic`: `name`, `skillLine`
  (`GetTradeSkillLineForRecipe`, иначе профессии), `item`, `made = { min, max }`, `reagentVariants[подпись]`
  (основные реагенты `<itemId>x<count>,...` по ID предмета), `difficulty[навык][цвет]` (optimal, medium, easy,
  trivial), `learned`, `seen`.
- **Предметы** (`items[itemId]`): каждый предмет из окна добычи, у торговца (и цены в предметах), у учителя, в
  рецепте — `seen`; пока у записи нет имени, она берёт из `C_Item.GetItemInfo` `name`, `quality`, `itemLevel`,
  `minLevel`, `classId`, `subclassId`, `equipLoc`, `sellPrice` (если игра уже держит предмет в кэше).

## Цена

Работы по кадрам нет. `UNIT_HEALTH` отсекается проверкой таблицы отслеживаемых юнитов; рецепты читаются раз в
минуту; наборы GUID за сессию ограничены (4000, переполненный начинается заново). Каждый вызов игры — под `pcall`,
каждое значение проверяется `issecretvalue` до использования; ошибка внутри обработчика не ломает игру, а
запоминается для `/cr gamedata`.

## Чего аддон не видит

- Услуги учителя, скрытые его фильтром или свёрнутыми заголовками: аддон не трогает настройки окна.
- Фракции под свёрнутым заголовком, которых аддон ещё не видел развёрнутыми, и фракцию, которая появилась впервые
  (её начало неизвестно): их изменения не попадают в разницу.
- Смерти существ, которых игрок не видел живыми юнитами, и смерти в бою, где юнит пропал раньше, чем игра сказала о
  смерти.
- Деньги из окна, если `PLAYER_MONEY` пришёл позже трёх секунд.
- Позиции внутри подземелий, где игра не даёт координат: остаётся только `instance`.

## Файлы и тесты

`GameDataCore.lua` — правила без игры (`tests/test_gamedata_core.lua`): ворота, корзины, лимит, счётчики, позиции,
сдачи заданий, репутация. `GameDataGame.lua` — ворота, корзина, позиция, существа, смерти, добыча, боссы, репутация,
сдача заданий, `/cr gamedata`; `GameDataWindows.lua` — окна NPC, торговцы, учителя, рецепты
(`tests/test_gamedata_game.lua` — с подменённым клиентом; `tests/test_smoke.lua` гоняет весь аддон как клиент
WoW Forever).

## Снимки миникарты в подземельях

`/cr mapshots` (`MapShots.lua`) включает и выключает; по умолчанию выключено. Прочитать пиксели миникарты аддон не
может, поэтому в подземельях и рейдах вне боя игра делает обычные снимки экрана: первый сразу, следующий — когда
персонаж прошёл 0,4 радиуса миникарты (без радиуса — 20 ярдов). При вращающейся миникарте снимков нет.

Отдельная переменная `ChainReactionCompanionMapShots` хранит `on` и `shots`, не больше 3000 записей `{ at, walk, rect,
instance, name, zone, uiMap, radius, zoom, moved }`: время из имени файла (`WoWScrnShot_<at>.jpg`), проход (новый
после каждого экрана загрузки), место миникарты на экране в долях от левого верхнего угла, радиус обзора и сколько
ярдов пройдено с прошлого снимка. Своей позиции в подземельях игра не говорит (`UnitPosition` там пуст), поэтому
куски склеиваются по самому изображению.

**Снимок — это весь экран, с чатом и именами.** Снимки остаются в папке `Screenshots`, записи — в SavedVariables; CR
Sidekick не отправляет ни то, ни другое. Карту собирает на своём компьютере `tools/stitch_minimap.py` из dLootTable:
он вырезает из снимков только миникарту.
