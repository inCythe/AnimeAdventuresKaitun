# Anime Adventures — Kaitun

One-click automation for **[UPD 21] Anime Adventures** (lobby place `8304191830`).

Paste into your executor / autoexec:

```lua
getgenv().Kaitun = {
	TargetLevel = 50,
	CompassUnit = "Shadow Sorcerer (Incident)", -- display name or id
	Team = { "Bulby", "Windsong", "C.E.O.", "Hammergirl" },
	RollAtGems = 20000,
	SaveGems = 0,
	Challenges = true,
	ChallengesOnlyAfterCompass = true,
	AutoTrait = true,
	TraitKeep = { "unique" },
	Webhook = "https://discord.com/api/webhooks/...", -- optional trait result pings
	WebhookPing = "123456789012345678", -- optional Discord user id to mention
}

loadstring(game:HttpGet("https://raw.githubusercontent.com/inCythe/AnimeAdventuresKaitun/main/loader.lua"))()
```

The loader pulls the script from GitHub on every run and after every teleport. No local executor script copy is used.

## Standalone auto-placer

`auto_placev2.lua` is a separate, standalone auto-place script. Paste it into your executor **while in a match** — it does not need the Kaitun script and writes no config/state files. It reads the placement tunables from `getgenv().Kaitun` and stops with `getgenv().AutoPlaceV2Stop = true`.

```lua
loadstring(game:HttpGet("https://raw.githubusercontent.com/inCythe/AnimeAdventuresKaitun/main/auto_placev2.lua"))()
```

It handles lane scanning, node selection, placing combat units then farms, spawn-cap discovery, and upgrades. The main Kaitun script keeps its own placement code; the two are independent.

## Config persistence

Only the `getgenv().Kaitun` table is ever written to disk — nothing else (no state/ledger files). It is saved as:

```
AAKaitun_<Username>.json
```

- On start, the **live `getgenv().Kaitun` wins**. If it is missing (e.g. getgenv was wiped on teleport), the script reads the JSON file and restores it into `getgenv().Kaitun`.
- Any later change to `getgenv().Kaitun` is written back to that file (checked every 15s in both lobby and match loops).
- The teleport stub also reads that file first, so a config value like `Shadow Sorcerer (Incident)` never falls back to the built-in script default.

## Full config (getgenv().Kaitun)

Every field is optional. Values below are the script defaults.

```lua
getgenv().Kaitun = {
	-- progression / planner -------------------------------------------------
	TargetLevel = 50,          -- story loop below this, act 6 clear then Infinite
	StoryAct = 1,              -- act of the first story world used for the loop
	SkipStory = true,          -- skip acts 1-5 and full-clear act 6 before Infinite
	SkipWorld = nil,           -- world to skip; nil = first story world
	SkipAct = nil,             -- act to clear; nil = last act (act 6)
	LoseWave = 6,              -- vote lose at this wave (0 = disabled)
	NormalChallengeLevel = 15, -- level gate for the normal challenge
	DailyChallengeLevel = 25,  -- level gate for the daily challenge
	Challenges = true,         -- join challenges when available
	ChallengesOnlyAfterCompass = false, -- once the compass unit is owned, skip
	                                    -- story/infinite; challenges still run
	DoInfinite = true,         -- allow Infinite after TargetLevel

	-- compass / summoning / hunting -----------------------------------------
	CompassUnit = "Elyssia",   -- display name or id; punctuation/case ignored
	CompassId = "celestial_compass_u21",
	Summon = true,             -- one 10x summon while under 6 owned units
	SummonBanner = "EventClover",
	RollAtGems = 20000,        -- start hunting at this gem count
	HuntAtMinute = nil,        -- default hunt window is minute 01-50
	HuntAtMinute2 = nil,       -- setting any of these overrides the window
	HuntAtMinute3 = nil,       -- with those exact minutes
	HuntAtMinute4 = nil,
	SaveGems = 0,              -- never roll below this many gems
	MaxHuntRolls = 400,        -- safety limit per hunting session

	-- team / inventory -------------------------------------------------------
	Team = nil,                -- e.g. { "Bulby", "Windsong", "C.E.O." }
	AutoSell = true,           -- sell spare units to avoid the inventory cap
	-- Never sold: locked, equipped, level > 1, Mythic / Secret, and one copy
	-- of every configured Team / Compass unit.

	-- lobby chores -----------------------------------------------------------
	RedeemCodes = true,
	Codes = {                  -- { code, minimum level }
		{ "2MILLIONFAVES", 20 }, { "SUMMERCOMEBACK", 20 },
		{ "CELESTIALCOMPASSU21" }, { "AACOMEBACK", 10 },
		{ "DUNGEONS" }, { "UPDATESOON5189" },
		{ "APRILFOOLS", 20 }, { "MILLIONFAVES", 20 },
		{ "2BILLIONAA", 50 },
	},
	Claims = true,             -- daily / missions / levels / quests / battlepass
	AcceptMissions = true,     -- accept untaken board missions
	StatsOverlay = true,       -- small lobby card + match black-screen panel
	FpsBoost = true,           -- FPS optimizer inside matches
	SkipCutscenes = true,      -- stub summon/reward/hatch cinematics

	-- trait reroll -----------------------------------------------------------
	AutoTrait = true,          -- start once the compass unit is owned
	TraitKeep = { "unique" },  -- Unique is always kept; add e.g. "reaper"
	TraitSources = { "token", "star_remnant", "star_remnant_limited" },
	TraitMinResources = 0,
	TraitRollDelay = 0.25,
	TraitChangeTimeout = 5,
	Webhook = nil,             -- Discord webhook for trait results
	WebhookPing = nil,         -- Discord user id added as <@id> mention

	-- match placement --------------------------------------------------------
	Percent = 5,               -- scan centre as % along the enemy path
	NodeSpacing = 2.5,
	RadiusGround = 40, RadiusHill = 40, RadiusFarm = 10,
	FarmTerrain = "ground",
	DefaultRange = 8, RangeSafety = 0.8,
	MaxPlaceRadius = 28, MaxFarmPlaceRadius = 45,
	MinCombatFirst = 2, FarmQuota = 3, PlaceUntilFull = true,
	ClaimSeconds = 3, RejectCooldown = 10, BlockedCooldown = 20,
	RescanAfterFails = 3,
	UpgradesPerTick = 3, ActionDelay = 0.5,

	-- votes / matchmaking ----------------------------------------------------
	VoteStart = true, VoteSkip = true,
	-- fixed in the script: queue timeout 300s, cooldown 20s,
	-- 0.1s vote-start spam while the vote popup is open, 5-min match idle exit
}
```

Keys actually read from `getgenv().Kaitun`: `TargetLevel`, `CompassUnit`, `Team`, `RollAtGems`, `HuntAtMinute`, `HuntAtMinute2`, `HuntAtMinute3`, `HuntAtMinute4`, `SaveGems`, `Challenges`, `ChallengesOnlyAfterCompass`, `FpsBoost`, `StatsOverlay`, `AutoSell`, `SkipCutscenes`, `Summon`, `LoseWave`, `AutoTrait`, `TraitKeep`, `TraitSources`, `TraitMinResources`, `Webhook`, `WebhookPing`. Everything else above is reference only — the script uses its own default.

## Phases

- **Bootstrap (every lobby visit, in order):** join group / favorite + redeem the compass code when needed → spend the compass pick → one 10x summon **only while fewer than 6 units are owned** → equip the full team → auto sell spares → roll compass traits. The planner does not run any story/challenge until these finish, so a slow GUI or code redemption can no longer cause the first summon to be deferred to a later visit.
- **Compass:** the configured `CompassUnit` always wins over the script default and over an older profile pick. If the profile pick differs, the pick remote is re-fired and verified against the profile. The compass is considered done when the unit is owned or the profile holds that pick; the item alone is only "pending".
- **Planner:** hunt only inside the minute `01-50` (`:51-:00` is blocked) when gems reach `RollAtGems` and the compass unit is missing — while hunting it joins nothing else → **daily challenge first**, then normal challenge → story loop below `TargetLevel`. Challenges are only queued while their current uuid is still pending, checked against both the saved ledger and the game profile's `last_completed_*_challenge_uuid`. At/above `TargetLevel`: use the world skip to jump to act 6, full-clear it, leave to lobby, then join Infinite. With `ChallengesOnlyAfterCompass`, once the compass unit is owned it stops story/act 6/Infinite and only takes challenges/dailies.
- **Matchmaking:** challenge queues leave after 5 minutes with no match, wait 20 seconds, then requeue the same pending challenge. Vote-start is spammed every 0.1s while the real vote popup is visible (guarded by `VotingFinished`).
- **Match:** vote start, scan the lane once, place combat units then farms, upgrade by priority, auto-skip waves, vote lose at `LoseWave` in loop modes. A match that never actually starts (stuck loading) is left after 5 minutes and re-queued from the lobby. At the end: replay the loop, or leave to lobby when a challenge is due / target level reached / hunt due.
- **Traits:** once the compass unit is owned, spend tokens → star remnants → limited remnants until Unique (or another kept trait) lands or resources run out. The stats card shows a green `Yes` for Unique, otherwise the account's total trait reroll count in red. With `Webhook` set, a Discord message reports the unit and whether Unique landed (including the "rolled out, no Unique" case).
- **Auto sell:** sells spare level-1 units; keeps locked, equipped, level > 1, Mythic/Secret, and one copy of each configured Team/Compass unit.

## Stats screen

Card order: **Compass** (picked unit name, auto-scaled to fit) → **Unique** → Gems → Reroll Tokens → Star Remnants → Limited Remnants.

## Discord webhook format

Set `Webhook` to a Discord webhook URL. `WebhookPing` is optional — a Discord user id (the numeric ID, not a username). The mention is added **only when the result is `GOT UNIQUE`**; `NO UNIQUE` messages never ping.

The payload is a Discord **embed** styled like the in-game stats panel:

- **Title:** `**GOT UNIQUE**` (bold, main highlight) on Unique, `NO UNIQUE` otherwise
- **Author:** `Anime Adventures`
- **Color:** green on Unique, red on no-Unique
- **Thumbnail:** Roblox Celestial Compass icon (converted from its `rbxassetid` to a Roblox asset-thumbnail URL). On Unique, an extra image shows the Roblox Unique icon.
- **User:** `RobloxName` — the `<@DiscordUserId> ` mention is sent in the message content only, and only on Unique.
- **Level:** `Lv <level> · <xp> XP`
- **Player Stats:** 💎 gems, 🪙 gold, 🔮 trait reroll tokens, ⭐ star remnants, ✨ limited remnants
- **Trait Result:** unit name and rolls spent
- **Footer:** `AA Kaitun · <date/time>`

It fires once per unit/result — both when Unique (or another kept trait) lands and when all reroll sources were exhausted without Unique.

## Runtime helpers

```lua
getgenv().AAKaitunStop = true  -- stop cleanly at any time
getgenv().AAKaitun             -- State / Lobby / Match / Account (debug)
getgenv().Kaitun               -- live config; edits are saved to AAKaitun_<Username>.json
```
