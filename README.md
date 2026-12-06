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
}

loadstring(game:HttpGet("https://raw.githubusercontent.com/inCythe/AnimeAdventuresKaitun/main/loader.lua"))()
```

The loader pulls the script from GitHub on every run and after every teleport. No local executor script copy is used.

## Config persistence

Only the `getgenv().Kaitun` table is written to disk — saved as:

```
AAKaitun_<Username>.json
```

- On start, the **live `getgenv().Kaitun` wins** and is force-written to the file, so a stale JSON can never override a freshly-set autoexec config.
- The saved `RedeemedCodes` ledger is merged back into the live config before that write, so social-gated codes stay redeemed across re-executes and getgenv wipes.
- Any later `getgenv().Kaitun` change is synced to the file (poll every 3s, plus in the lobby/match loops).
- Launching a second copy hands its config to the running one through the file + a marker stamp, then exits.

## Full config (getgenv().Kaitun)

Every field is optional. Values below are the script defaults.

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
	ChallengesOnlyAfterCompass = false, -- once the compass unit is owned, skip
	                                    -- story/act 6/Infinite; challenges still run
	DoInfinite = true,

	-- compass / summoning / hunting -----------------------------------------
	CompassUnit = "elyssia",   -- display name or id; punctuation/case ignored
	Summon = true,             -- one 10x summon while under 6 owned units
	SummonBanner = "EventClover",
	RollAtGems = 20000,        -- start hunting at this gem count
	HuntAtMinute = nil,        -- hunts on :00/:15/:30/:45; otherwise 01-50
	HuntAtMinute2 = nil,       -- setting any of these overrides the window
	HuntAtMinute3 = nil,
	HuntAtMinute4 = nil,
	SaveGems = 0,              -- never roll below this many gems
	MaxHuntRolls = 400,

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
		{ "2BILLIONAA", 50 }, { "NIGHTMAREARENA", 20 },
		{ "SORRY4SHUTDOWN", 20 },
	},
	Claims = true,             -- daily / missions / levels / quests / battlepass
	AcceptMissions = true,
	StatsOverlay = true,       -- the only UI: full black-screen stats panel in
	                           -- lobby AND matches (no separate lobby status card)
	FpsBoost = true,           -- FPS optimizer inside matches
	SkipCutscenes = true,

	-- trait reroll -----------------------------------------------------------
	AutoTrait = true,          -- rolls wait until the daily challenge is cleared
	TraitKeep = { "unique" },  -- Unique is always kept; add e.g. "celestial"
	TraitSources = { "token", "star_remnant", "star_remnant_limited" },
	TraitMinResources = 0,
	TraitRollDelay = 0.25,
	TraitChangeTimeout = 5,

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
	-- fixed in the script: queue timeout 300s, cooldown 20s,
	-- 0.1s vote-start spam while the vote popup is open, 5-min match idle exit
}
```

Keys actually read from `getgenv().Kaitun`: `TargetLevel`, `CompassUnit`, `Team`, `RollAtGems`, `HuntAtMinute`, `HuntAtMinute2`, `HuntAtMinute3`, `HuntAtMinute4`, `SaveGems`, `Challenges`, `ChallengesOnlyAfterCompass`, `FpsBoost`, `StatsOverlay`, `AutoSell`, `SkipCutscenes`, `Summon`, `LoseWave`, `AutoTrait`, `TraitKeep`, `TraitSources`, `TraitMinResources`. `Webhook` / `WebhookPing` are no longer used — webhook reporting has been removed. `ForceCodes` and `ShowStatus` have been removed — per-code level gates always apply, and there is no separate lobby status card. Everything else above is reference only — the script uses its own default.

## Phases

- **Bootstrap (every lobby visit, in order):** join group / favorite + redeem the compass code when needed → spend the compass pick → one 10x summon **only while fewer than 6 units are owned** → equip the full team → auto sell spares → roll compass traits **only after the daily challenge is cleared**. The planner does not run story/challenges until these finish.
- **Compass:** the configured `CompassUnit` always wins over the script default and over an older profile pick. The compass is considered done when the unit is owned or the profile holds that pick; the item alone is only "pending".
- **Planner:** hunt on the 15-minute marks (`:00`/`:15`/`:30`/`:45`) or inside minute `01-50` when gems reach `RollAtGems` and the compass unit is missing → **daily challenge first**, then normal challenge → story loop below `TargetLevel`. Challenges are queued only while their current uuid is still pending. At/above `TargetLevel`: world-skip to act 6, full-clear it, leave, then join Infinite. With `ChallengesOnlyAfterCompass`, once the compass unit is owned it stops story/act 6/Infinite and only takes challenges/dailies.
- **Time gates:** challenges reset at `:00` and `:30` only — a match that hits those minutes (or rolls into a new 30-min slot) leaves at the end so the lobby can requeue. Hunting uses a separate gate at `:00`/`:15`/`:30`/`:45` plus the `01-50` default window; `HuntAtMinute1-4` override the minute list. All times come from `workspace:GetServerTimeNow()` with no grace window.
- **Match:** vote start, scan the lane once, place combat units then farms, upgrade by priority, auto-skip waves, vote lose at `LoseWave` in loop modes. Placement/upgrade fire **once per tick from live state** — no retry cooldowns. At the end: replay the loop, or leave when a challenge is due / target level reached / hunt due.
- **Costs:** both spawn and upgrade prices are multiplied by `workspace._DATA.GameModifiers.player_cost_scale` (the live High Cost challenge modifier), so affordability checks use the real price.
- **Traits:** once the compass unit is owned **and no daily challenge is pending**, spend tokens → star remnants → limited remnants until Unique (or another kept trait) lands or resources run out. The stats card shows a green `Yes` for Unique, otherwise the account's total trait reroll count in red. The black-screen background turns green while the compass unit has Unique.
- **Codes:** each code's minimum level is always enforced. Social-gated codes are saved in the config's `RedeemedCodes` table; normal codes are checked against the game profile's `redeemed_codes`. The codes panel on the stats screen updates **instantly** when a code is redeemed (green `Done` / red `Pending`, sorted redeemed-first).
- **Team equip (left → right):** compass unit → combat units from `Team` (if owned) → best remaining combat units by DPS+range score → farm units in the reserved end slots. `equip_unit` takes only a UUID; the server fills slots left-to-right, so equipping in this order places them correctly.
- **Stuck protection:** if the lobby never finishes loading (session/collection/lobbies), or no match starts within `JoinTimeout` (5 min), the script teleports back to the place to start fresh. A match that never starts within `MatchIdleTimeout` (5 min) is also left.
- **Challenge data:** `get_daily_challenge` / `get_normal_challenge` work only in the lobby — they return `nil` in a match. End-of-match challenge leaving therefore relies on the reset-minute / slot-boundary checks; no in-match challenge endpoint lookup is used.
- **Auto sell:** sells spare level-1 units; keeps locked, equipped, level > 1, Mythic/Secret, and one copy of each configured Team/Compass unit.

## Stats screen

The **only UI** — a full black-screen dashboard in **both lobby and matches**, with a toggle button at the **top-center** of the screen. There is no separate lobby status card.

Card order: **Compass** (picked unit name, auto-scaled) → **Unique** → Gems → Reroll Tokens → Star Remnants → Limited Remnants. Progress bars (level / gems-to-hunt) have their text inside the bar. Redeemed codes are listed below with green `Done` / red `Pending` chips, redeemed ones sorted first, and update instantly on redemption.

The panel fits any screen: it auto-scales, uses a compact 2-column Account grid, 3-column codes grid, and reserves a top margin so the toggle never covers the header. Its background turns green while the compass unit has the Unique trait.

## Runtime helpers

```lua
getgenv().AAKaitunStop = true  -- stop cleanly at any time
getgenv().AAKaitun             -- State / Lobby / Match / Account (debug)
getgenv().Kaitun               -- live config; edits are saved to AAKaitun_<Username>.json
```
