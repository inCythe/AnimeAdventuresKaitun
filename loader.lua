-- Anime Adventures — Kaitun loader
-- Paste this into your executor (autoexec folder recommended).
-- Downloads the ONE hosted script (AnimeAdventuresKaitun.lua at repo root) from
-- GitHub and re-queues itself via queue_on_teleport so it survives
-- lobby -> match -> lobby teleports even without autoexec.
--
-- If the fetch fails (e.g. HTTP 503 from raw.githubusercontent.com), retry a
-- few times and then TeleportService:Teleport(game.PlaceId) so the queued
-- loader gets another chance.

local TeleportService = game:GetService("TeleportService")

local LOADER_URL = "https://raw.githubusercontent.com/inCythe/AnimeAdventuresKaitun/main/loader.lua"
local SCRIPT_URL = "https://raw.githubusercontent.com/inCythe/AnimeAdventuresKaitun/main/AnimeAdventuresKaitun.lua"

if not game:IsLoaded() then
	repeat
		task.wait()
	until game:IsLoaded()
end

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

local function RejoinServer()
	return pcall(function()
		TeleportService:Teleport(game.PlaceId)
	end)
end

local Fn, Err = FetchScript()
if type(Fn) == "function" then
	task.spawn(Fn)
	return
end

warn("[AA Kaitun] loader failed to fetch script:", tostring(Err))
if RejoinServer() then
	warn("[AA Kaitun] teleporting to " .. tostring(game.PlaceId) .. " to retry the loader")
else
	warn("[AA Kaitun] TeleportService teleport failed")
end
