-- Anime Adventures — Kaitun loader
-- Paste this into your executor (autoexec folder recommended).
-- Downloads the ONE hosted script (AnimeAdventuresKaitun.lua at repo root) from
-- GitHub and re-queues itself via queue_on_teleport so it survives
-- lobby -> match -> lobby teleports even without autoexec.
--
-- If the fetch fails (e.g. HTTP 503 from raw.githubusercontent.com), retry a
-- few times and then rejoin the SAME AA server via TeleportService so the
-- queued loader gets another chance. A saved counter caps the rejoins.

local Players = game:GetService("Players")
local TeleportService = game:GetService("TeleportService")

local LOADER_URL = "https://raw.githubusercontent.com/inCythe/AnimeAdventuresKaitun/main/loader.lua"
local SCRIPT_URL = "https://raw.githubusercontent.com/inCythe/AnimeAdventuresKaitun/main/AnimeAdventuresKaitun.lua"

if not game:IsLoaded() then
	repeat
		task.wait()
	until game:IsLoaded()
end

local LocalPlayer = Players.LocalPlayer
local Env = (type(getgenv) == "function" and getgenv()) or _G

-- The hosted script reads AAKaitun_<Username>.json when getgenv().Kaitun is
-- missing, so the loader no longer blocks waiting for the user config.

-- queue the loader itself for the next server (with the same retry, since a
-- 503 can still be in progress when the teleport finishes)
local QueueCode = ([[
local L = "%s"
local fn
for i = 1, 3 do
  local ok, src = pcall(game.HttpGet, game, L)
  if ok and type(src) == "string" then
    local f = loadstring(src)
    if type(f) == "function" then fn = f break end
  end
  task.wait(2 * i)
end
if fn then task.spawn(fn) end
]]):format(LOADER_URL)

pcall(function()
	if type(queue_on_teleport) == "function" then
		queue_on_teleport(QueueCode)
	end
end)

-- A transient 503 is common right after a teleport; retry before giving up.
local function FetchScript()
	local Last
	for Attempt = 1, 3 do
		local Ok, Source = pcall(function()
			return game:HttpGet(SCRIPT_URL)
		end)
		if Ok and type(Source) == "string" and #Source > 0 then
			local Fn, Err = loadstring(Source)
			if type(Fn) == "function" then
				return Fn
			end
			Last = Err
		else
			Last = Source
		end
		task.wait(2 * Attempt)
	end
	return nil, Last
end

-- rejoin counter: the file survives teleports even when getgenv is wiped
local GuardKey = ("AAKaitunRejoin_%s"):format(tostring(game.JobId))
local GuardFile = "AAKaitunRejoinCount.txt"

local function ReadCount()
	if type(isfile) == "function" and type(readfile) == "function"
		and pcall(function() return isfile(GuardFile) end) then
		local Ok, Value = pcall(function()
			return tonumber(readfile(GuardFile))
		end)
		if Ok and Value then
			return Value
		end
	end
	return tonumber(Env[GuardKey]) or 0
end

local function WriteCount(Count)
	Env[GuardKey] = Count
	if type(writefile) == "function" then
		pcall(function()
			writefile(GuardFile, tostring(Count))
		end)
	end
end

local function ClearCount()
	Env[GuardKey] = 0
	if type(delfile) == "function" then
		pcall(function()
			delfile(GuardFile)
		end)
	end
end

local function RejoinServer()
	local PlaceId, JobId = game.PlaceId, game.JobId
	local Ok = false
	if JobId and JobId ~= "" then
		Ok = pcall(function()
			TeleportService:TeleportToPlaceInstance(PlaceId, JobId, LocalPlayer)
		end)
	end
	if not Ok then
		-- empty JobId or a rejected instance teleport: falling back to the
		-- public AA lobby still gets the queued loader running again
		Ok = pcall(function()
			TeleportService:Teleport(PlaceId, LocalPlayer)
		end)
	end
	return Ok
end

local Fn, Err = FetchScript()
if type(Fn) == "function" then
	ClearCount()
	task.spawn(Fn)
	return
end

warn("[AA Kaitun] loader failed to fetch script:", tostring(Err))

local Tries = ReadCount()
if Tries >= 3 then
	warn("[AA Kaitun] fetch still failing after 3 rejoins - stopping")
	return
end
WriteCount(Tries + 1)
if RejoinServer() then
	warn(("[AA Kaitun] rejoining server %s (%d/3) to retry the loader"):format(
		tostring(game.JobId), Tries + 1))
else
	warn("[AA Kaitun] TeleportService rejoin failed")
end
