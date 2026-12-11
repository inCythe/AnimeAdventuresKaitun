local TeleportService = game:GetService("TeleportService")

local LOADER_URL = "https://raw.githubusercontent.com/inCythe/AnimeAdventuresKaitun/main/loader.lua"
local SCRIPT_URL = "https://raw.githubusercontent.com/inCythe/AnimeAdventuresKaitun/main/AnimeAdventuresKaitun.lua"

if not game:IsLoaded() then
	repeat
		task.wait()
	until game:IsLoaded()
end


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
