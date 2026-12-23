# Anime Adventures — Kaitun

One-click automation for **[UPD 21] Anime Adventures** (lobby place `8304191830`).

Paste into your executor / autoexec:

```lua
getgenv().Kaitun = {
	TargetLevel = 50,
	CompassUnit = "Elyssia", -- display name or id; punctuation/case ignored
	Team = { "Bulby", "Windsong", "C.E.O.", "Hammergirl" },
	RollAtGems = 20000,
	SaveGems = 0,
	Challenges = true,
	ChallengesOnlyAfterCompass = false,
	AutoTrait = true,
	TraitKeep = { "unique" },
	Webhook = "https://discord.com/api/webhooks/...", -- optional; success events only
	WebhookPing = "123456789012345678", -- optional Discord user id
	WebhookPingAll = true,             -- true = ping every event; false = ping only on Unique
}

loadstring(game:HttpGet("https://raw.githubusercontent.com/inCythe/AnimeAdventuresKaitun/main/loader.lua"))()
```

The loader pulls the script from GitHub on every run and after every teleport. No local executor script copy is used.

## Config persistence

The config file is the **single source of truth**:

```
AAKaitun_<Username>.json
```

- The script reads its config only from that file (loaded into memory at start). `getgenv().Kaitun` is just an **input**: on start its user-facing keys are merged into the file config, so your autoexec edits still apply. `Notified` and `RedeemedCodes` are merged as a union of `true` values only — a stale/fresh getgenv table can never erase the webhook ledger.
- If there is no file yet, the script starts from `{}` defaults and writes the file when the executor has file access.
- On start every missing user-facing key is filled into the config with its default (`WebhookEvents`, `WebhookPingAll`, `RedeemedCodes`, …), and `Notified` gets an explicit slot for each event key (`level:<TargetLevel>`, `gems:<RollAtGems>`, `hunt:<unit>`, `unique:<unit>:unique`, `trait:<unit>:<trait>`) set to `false` until that event fires, then `true`.
- Any later `getgenv().Kaitun` change is detected (3s poll, JSON snapshot of the user-facing keys) and merged into the file; the script never mutates or trusts getgenv as a store.
- Teleports: the file persists, so getgenv wipes are harmless. The queued teleport script carries a config snapshot only as a last-resort fallback when the file is missing.
- Launching a second copy merges its getgenv user-facing keys into the file config (ledger preserved) and bumps a marker stamp; the running copy reloads the file.

## Full config (getgenv().Kaitun)

Every field is optional. Values below are the script defaults. Only the keys listed under **Keys actually read from `getgenv().Kaitun`** are applied from your config; everything else documents the script's internal defaults.

```lua
getgenv().Kaitun = {
	-- progression / planner -------------------------------------------------
	TargetLevel = 50,          -- story loop below this, act 6 clear then Infinite
	StoryAct = 1,
	SkipStory = true,          -- skip acts 1-5 and full-clear act 6 before Infinite
	SkipWorld = nil,           -- nil = first story world
	SkipAct = nil,             -- nil = last act (act 6)
	LoseWave = 6,              -- vote lose at this wave in loop modes (0 = off)
	NormalChallengeLevel = 15,
	DailyChallengeLevel = 25,
	Challenges = true,
	ChallengesOnlyAfterCompass = false, -- true = no challenges until the compass unit is owned
	ChallengeFailLimit = 3,    -- skip challenges until the next slot after N failed joins
	DoInfinite = true,

	-- compass / summoning / hunting -----------------------------------------
	CompassUnit = "elyssia",   -- display name or id; punctuation/case ignored
	CompassId = "celestial_compass_u21", -- compass item id in the profile inventory
	Summon = true,             -- one 10x summon while under 6 owned units
	SummonBanner = "EventClover",
	RollAtGems = 20000,        -- start hunting at this gem count
	SaveGems = 0,              -- never roll below this many gems
	MaxHuntRolls = 400,

	-- team / inventory -------------------------------------------------------
	Team = nil,                -- e.g. { "Bulby", "Windsong", "C.E.O." }
	EquipTeam = true,          -- equip the team on every lobby visit
	AutoSell = true,           -- sell spare units to avoid the inventory cap
	-- Never sold: locked, equipped, level > 1, Mythic / Secret, and one copy
	-- of every configured Team / Compass unit.

	-- lobby chores -----------------------------------------------------------
	JoinGroup = true,          -- join the group + favorite the place while the compass pends
	GroupId = 10611639,
	GroupName = "Gomu",
	FavoriteCode = "CELESTIALCOMPASSU21",
	RedeemCodes = true,
	RedeemedCodes = {},        -- auto-managed: social-gated codes are saved here
	Codes = {                  -- { code, minimum level }
		{ "SUMMERCOMEBACK", 20 }, { "CELESTIALCOMPASSU21" },
		{ "AACOMEBACK", 10 }, { "UPDATESOON5189" },
		{ "MILLIONFAVES", 20 }, { "NIGHTMAREARENA", 20 },
		{ "SORRY4SHUTDOWN", 20 }, { "MATCHMAKINGFIX1226", 20 },
		{ "HEAVENSSTADIUM", 20 },
	},
	Claims = true,             -- daily / missions / levels / quests /
	                           -- christmas calendar / battlepass
	AcceptMissions = true,
	StatsOverlay = true,       -- the only UI: full black-screen stats panel in
	                           -- lobby AND matches (no separate lobby status card)
	FpsBoost = true,           -- FPS optimizer inside matches
	SkipCutscenes = true,

	-- trait reroll -----------------------------------------------------------
	AutoTrait = true,          -- rolls once TargetLevel is reached, the compass unit (Elyssia) is owned, and the daily challenge is cleared
	TraitKeep = { "unique" },  -- Unique is always kept; add e.g. "celestial"
	TraitSources = { "token", "star_remnant", "star_remnant_limited" },
	TraitMinResources = 0,
	TraitRollDelay = 0.25,
	TraitChangeTimeout = 5,

	-- discord webhook notifications --------------------------------------------
	Webhook = nil,             -- shared Discord webhook URL; nil = off
	WebhookPing = nil,         -- Discord user id to ping (<@id>)
	WebhookPingAll = true,     -- true = ping every event; false = ping only on Unique
	WebhookEvents = {          -- set an event to false to skip it
		Unique = true,         -- newly rolled Unique trait
		DesiredTrait = true,   -- newly rolled trait from TraitKeep (non-Unique)
		FailedTrait = true,    -- trait roll session ended without a kept trait (red embed)
		TargetLevel = true,    -- account level reaches TargetLevel
		TargetGems = true,     -- gems reach RollAtGems
		HuntUnit = true,       -- CompassUnit obtained (hunt / summon)
	},

	-- match placement --------------------------------------------------------
	Percent = 5,               -- scan centre as % along the enemy path
	NodeSpacing = 2.5,
	RadiusGround = 40, RadiusHill = 40, RadiusFarm = 10,
	FarmTerrain = "ground",
	DefaultRange = 8, RangeSafety = 0.8,
	MaxPlaceRadius = 28, MaxFarmPlaceRadius = 45,
	MinCombatFirst = 2, PlaceUntilFull = true,
	ClaimSeconds = 3,
	ActionDelay = 0.5,

	-- votes / matchmaking ----------------------------------------------------
	VoteStart = true, VoteSkip = true,
	FriendsOnly = true,        -- story/infinite lobbies: claim only free lobbies, kick strangers, friends_only lock (challenges still use matchmaking)
	MatchmakingRetries = 4,
	-- fixed in the script: queue timeout 300s, cooldown 20s, 4 matchmaking retries,
	-- 0.1s vote-start spam while the vote popup is open, 5-min match idle exit
}
```

Keys actually read from `getgenv().Kaitun`: `TargetLevel`, `CompassUnit`, `Team`, `RollAtGems`, `SaveGems`, `Challenges`, `ChallengesOnlyAfterCompass`, `ChallengeFailLimit`, `FriendsOnly`, `FpsBoost`, `StatsOverlay`, `AutoSell`, `SkipCutscenes`, `Summon`, `LoseWave`, `AutoTrait`, `TraitKeep`, `TraitSources`, `TraitMinResources`, `Webhook`, `WebhookPing`, `WebhookPingAll`, `WebhookEvents`, plus the auto-managed `RedeemedCodes` and `Notified` ledgers. `CompassUnit` and `AutoTrait` are also re-read live from `getgenv().Kaitun`. `ForceCodes`, `ShowStatus`, and the `HuntAtMinute1-4` overrides have been removed — per-code level gates always apply, there is no separate lobby status card, and hunting always uses the fixed `01-40` window. Everything else above is reference only — the script uses its own default.

## Phases

- **Bootstrap (every lobby visit, in order):** join group / favorite + redeem the compass code when needed → spend the compass pick → one 10x summon **only while fewer than 6 units are owned** → equip the full team → auto sell spares → roll compass traits **only once `TargetLevel` is reached, the compass unit (Elyssia) is owned, and the daily challenge is cleared** (a failed daily-challenge join skips the daily for that 30-minute slot and rolls anyway). No daily-challenge pending → traits roll immediately (webhook included) without touching `PickChallenge`; `PickChallenge` skips the daily entry entirely unless the daily challenge is pending. The planner does not run story/challenges until these finish.
- **Private lobbies (`FriendsOnly = true`):** story/infinite lobby pickers only claim **free** lobby models (`Owner` nil, `Players` empty, not `Locked`/`Active`/`Teleporting`); they never call `request_join_lobby` on an occupied or someone else's lobby, and if a claim fails they leave that lobby immediately instead of sitting in it. After claiming, any stranger in the lobby is kicked (`kick_lobby_player`) and the lock is requested with `friends_only = true`. Set `FriendsOnly = false` to restore the old public-lobby behaviour. **Challenges always use the old public matchmaking flow** (`request_matchmaking` + `MatchmakingUI` `Map` confirmation, 20s cooldown between retries); challenges have no `request_lock_level` step.
- **Compass:** the configured `CompassUnit` always wins over the script default and over an older profile pick. The compass is considered done when the unit is owned or the profile holds that pick; the item alone is only "pending".
- **Planner:** hunt when the compass pick is set, the unit is missing, and gems cover the rest of this hour's pity (`RollAtGems`, minus what this hour's pity already cost) → **daily challenge first**, then normal challenge → story loop below `TargetLevel`. Challenges are queued only while their current uuid is still pending. At/above `TargetLevel`: world-skip to act 6, full-clear it, leave, then join Infinite. With `ChallengesOnlyAfterCompass`, challenges are held back until the compass unit is owned.
- **Time gates:** challenges reset at `:00` and `:30` only — a match that hits those minutes (or rolls into a new 30-min slot) leaves at the end so the lobby can requeue. A new hunt starts in minute `01-40`; a hunt already in progress may resume later in the hour if the remaining rolls still fit. Pity belongs to the hourly banner, so it is never carried over. All times come from `workspace:GetServerTimeNow()` with no grace window.
- **Match:** vote start, scan the lane once, place combat units then farms, upgrade by priority, auto-skip waves, vote lose at `LoseWave` in loop modes. Placement/upgrade fire **once per tick from live state** — no retry cooldowns. At the end: replay the loop, or leave when a challenge is due / target level reached / hunt due.
- **Costs:** both spawn and upgrade prices are multiplied by `workspace._DATA.GameModifiers.player_cost_scale` (the live High Cost challenge modifier), so affordability checks use the real price.
- **Traits:** only once the account reaches `TargetLevel`, owns the compass unit (Elyssia), **and the daily challenge is cleared** — if the daily-challenge join fails (all matchmaking retries), the daily is skipped for the current 30-minute slot (`State.DailySkippedSlot`) and traits roll anyway. Spend tokens → star remnants → limited remnants until Unique (or another kept trait) lands or resources run out. A session that rolls without a kept trait sends the red `FailedTrait` webhook (`NO UNIQUE` / `NO DESIRED TRAIT`); when more reroll tokens/remnants are earned later the script rolls again automatically. The Trait card shows the kept trait in green, otherwise the account's total trait reroll count in red. While the compass unit has any kept trait, the black-screen background turns vibrant and a banner names the trait: Unique gets the animated rainbow, every other kept trait gets its own bright color range. `TraitKeep` accepts the trait id or its in-game name.
- **Webhook notifications:** with `Webhook` set, the script posts a Discord embed (User spoiler-hidden, Level, Player Stats with plain stat names, event fields with fenced code blocks, footer `AA Kaitun · timestamp`) on success events — Unique trait rolled, a kept `TraitKeep` trait rolled, `TargetLevel` reached, gems reaching `RollAtGems`, or the hunt/compass unit obtained — plus a red `FailedTrait` failed embed (`NO UNIQUE` / `NO DESIRED TRAIT`) when a trait roll session ends without a kept trait. `WebhookPing` pings on every event (set `WebhookPingAll = false` to ping only on Unique); `WebhookEvents` disables individual events. Every send goes through one guard (`Webhook.ShouldSend`): it checks the in-memory ledger loaded from the file, re-reads the file, and only sends when `Notified[key]` is not `true`; it then marks it `true`, writes the file + teleport snapshot before the webhook is queued, and re-saves (`Webhook.Commit`) right after sending. Ledger entries live in `Notified` inside `AAKaitun_<Username>.json`. Test with `getgenv().AAKaitun.WebhookTest("unique" | "trait" | "fail" | "level" | "gems" | "hunt")`.
- **Christmas calendar:** while the `holiday2026` event runs, the daily day is claimed once an hour of play is banked and the account is level 10+ (`claim_christmas_calendar_reward`, no args; verified through the `login_calendar.holiday2026.days_claimed` ledger).
- **Codes:** each code's minimum level is always enforced. Social-gated codes are saved in the config's `RedeemedCodes` table; normal codes are checked against the game profile's `redeemed_codes`. The codes panel on the stats screen updates **instantly** when a code is redeemed (green `Done` / red `Pending`, sorted redeemed-first).
- **Team equip (left → right):** compass unit → combat units from `Team` (if owned) → best remaining combat units by DPS+range score → farm units in the reserved end slots. `equip_unit` takes only a UUID; the server fills slots left-to-right, so equipping in this order places them correctly.
- **Stuck protection:** if the lobby never finishes loading (session/collection/lobbies), or no match starts within `JoinTimeout` (5 min), the script teleports back to the place to start fresh. A match that never starts within `MatchIdleTimeout` (5 min) is also left.
- **Recovery:** rejoins are retried up to 6 times (the last 4 go to the lobby place). 8 ignored summons in a row pause the hunt for 1 minute. The 5-minute lobby rejoin waits while summons are landing. A hunt cut off by a teleport or disconnect resumes from the live pity count the next time the script runs in the same hour. A unit the server refuses 3 times is skipped for 15s, doubling up to 120s, and a refused node is avoided for 10s. The config is copied to `AAKaitunBackup_<Username>.json` on each good load and restored if the main file is unreadable. Webhooks are retried up to 5 times.
- **Challenge data:** `get_daily_challenge` / `get_normal_challenge` work only in the lobby — they return `nil` in a match. End-of-match challenge leaving therefore relies on the reset-minute / slot-boundary checks; no in-match challenge endpoint lookup is used.
- **Auto sell:** sells spare level-1 units; keeps locked, equipped, level > 1, Mythic/Secret, and one copy of each configured Team/Compass unit.

## Stats screen

The **only UI** — a full black-screen dashboard in **both lobby and matches**, with a toggle button at the **top-center** of the screen. There is no separate lobby status card.

The left panel shows the hunt (gems missing, countdown or rolling), pity with the banner timer, and the compass; the right panel shows traits, challenges and the daily reward. On tall, narrow screens the panels stack instead. Card order: **Compass** (picked unit name, auto-scaled) → **Trait** → Gems → Reroll Tokens → Star Remnants → Limited Remnants. Progress bars (level / gems-to-hunt) have their text inside the bar. Redeemed codes are listed below with green `Done` / red `Pending` chips, redeemed ones sorted first, and update instantly on redemption.

The panel checks its values 10 times a second and redraws as soon as one changes (codes, gems, level, tokens, remnants, compass, trait, wave, activity). The panel fits any screen: it auto-scales, uses a compact 2-column Account grid, 3-column codes grid, and reserves a top margin so the toggle never covers the header. Its background turns vibrant while the compass unit has Unique or any trait in `TraitKeep`.

## Runtime helpers

```lua
getgenv().AAKaitunStop = true  -- stop cleanly at any time
getgenv().AAKaitun             -- State / Lobby / Match / Account (debug)
getgenv().Kaitun               -- live config; edits are saved to AAKaitun_<Username>.json
```
