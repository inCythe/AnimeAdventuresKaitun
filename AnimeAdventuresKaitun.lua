if not game:IsLoaded() then
	game.Loaded:Wait()
end

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local CollectionService = game:GetService("CollectionService")
local HttpService = game:GetService("HttpService")
local Lighting = game:GetService("Lighting")
local GroupService = game:GetService("GroupService")
local AvatarEditorService = game:GetService("AvatarEditorService")
local GuiService = game:GetService("GuiService")
local VirtualInputManager = game:GetService("VirtualInputManager")

local GetHui = type(gethui) == "function" and gethui or nil

local Player = Players.LocalPlayer
local PlayerGui = Player:WaitForChild("PlayerGui")
local Env = (getgenv and getgenv()) or _G

local ConfigFileName = "AAKaitun_" .. tostring(Player.Name) .. ".json"
local Webhook = {}
local User = {}

if PlayerGui:FindFirstChild("AAKaitunRunning") then
	pcall(function()
		local G = type(getgenv) == "function" and getgenv() or nil
		if type(G) == "table" and type(G.Kaitun) == "table"
			and type(writefile) == "function" then
			local Disk = {}
			if type(isfile) == "function" and type(readfile) == "function" then
				local OkOld, Old = pcall(function()
					if isfile(ConfigFileName) then
						return HttpService:JSONDecode(readfile(ConfigFileName))
					end
					return nil
				end)
				if OkOld and type(Old) == "table" then
					Disk = Old
				elseif not OkOld then
					return
				end
			end
			local Keys = {
				"TargetLevel", "CompassUnit", "Team", "RollAtGems", "SaveGems",
				"Challenges", "ChallengesOnlyAfterCompass", "ChallengeFailLimit", "FriendsOnly",
				"FpsBoost", "StatsOverlay", "AutoSell", "SkipCutscenes", "Summon",
				"LoseWave", "AutoTrait", "TraitKeep", "TraitSources", "TraitMinResources",
				"Webhook", "WebhookPing", "WebhookPingAll", "WebhookEvents",
			}
			for _, Key in ipairs(Keys) do
				if G.Kaitun[Key] ~= nil then
					Disk[Key] = G.Kaitun[Key]
				end
			end
			if type(Disk.Notified) ~= "table" then
				Disk.Notified = {}
			end
			if type(G.Kaitun.Notified) == "table" then
				for Key, Flag in pairs(G.Kaitun.Notified) do
					if Flag == true then
						Disk.Notified[tostring(Key)] = true
					end
				end
			end
			if type(Disk.RedeemedCodes) ~= "table" then
				Disk.RedeemedCodes = {}
			end
			if type(G.Kaitun.RedeemedCodes) == "table" then
				for Code, Flag in pairs(G.Kaitun.RedeemedCodes) do
					if Flag then
						Disk.RedeemedCodes[tostring(Code):upper()] = true
					end
				end
			end
			local Ok, Json = pcall(function()
				return HttpService:JSONEncode(Disk)
			end)
			if Ok then
				writefile(ConfigFileName, Json)
				PlayerGui.AAKaitunRunning:SetAttribute("ConfigStamp", tick())
				print("[AA Kaitun] duplicate instance - config merged into " .. ConfigFileName)
			end
		end
	end)
	return
end
do
	local Marker = Instance.new("ScreenGui")
	Marker.Name = "AAKaitunRunning"
	Marker.ResetOnSpawn = false
	Marker.Enabled = false
	Marker:SetAttribute("ConfigStamp", 0)
	Marker.Parent = PlayerGui
	Env.AAKaitunStop = nil
end

local State = {
	Clear = {},
	TraitRoll = {},
	BlackScreen = true,
	Current = nil,
	ChallengeFails = 0,
	ChallengesSkippedSlot = nil,
	DailySkippedSlot = nil,
	BootRev = 0,
	ConfigOnDisk = false,
	Rejoining = false,
	Stopped = false,
	BackupFile = "AAKaitunBackup_" .. tostring(Player.Name) .. ".json",
}

local function Log(Format, ...)
	print(("[AA Kaitun] " .. Format):format(...))
end

local function LogT(Tag, Format, ...)
	print(("[AA Kaitun][%s] " .. Format):format(Tag, ...))
end

local Loader = require(ReplicatedStorage:WaitForChild("src"):WaitForChild("Loader"))

local function SafeLoad(Kind, Name)
	local Ok, Result = pcall(Loader[Kind], nil, Name)
	return Ok and Result or nil
end

local BootDeadline = os.clock() + 90
repeat
	local Flag = workspace:FindFirstChild("SERVER_READY")
	if Flag and Flag.Value == true then
		break
	end
	task.wait(0.5)
until os.clock() >= BootDeadline
task.wait(0.5)

local EndpointsClient
local LoadDeadline = os.clock() + 30
repeat
	EndpointsClient = SafeLoad("load_client_service", "EndpointsClient")
	if EndpointsClient then
		break
	end
	task.wait(0.5)
until os.clock() >= LoadDeadline
if not EndpointsClient then
	warn("[AA Kaitun] EndpointsClient never loaded - wrong game or stuck bootstrap")
	State.Stopped = true
	PlayerGui.AAKaitunRunning:Destroy()
	return
end

local InvokeServer = EndpointsClient.invoke_server
local LobbyServiceClient = SafeLoad("load_client_service", "LobbyServiceClient")
local LevelServiceCore = SafeLoad("load_core_service", "LevelServiceCore")
local UnitServiceCore = SafeLoad("load_core_service", "UnitServiceCore")

local Units = SafeLoad("load_data", "Units") or {}
local Attacks = SafeLoad("load_data", "Attacks") or {}
local Worlds = SafeLoad("load_data", "Worlds") or {}
local Levels = SafeLoad("load_data", "Levels") or {}
local WorldLevelOrder = SafeLoad("load_data", "WorldLevelOrder") or {}
local Banners = SafeLoad("load_data", "Banners") or {}
local GameplaySettings = SafeLoad("load_data", "GameplaySettings") or {}
local PlayerLevelRewards = SafeLoad("load_data", "PlayerLevelRewards") or {}
local Traits = SafeLoad("load_data", "Traits") or {}

local Config = {
	TargetLevel = 50,
	StoryAct = 1,
	SkipStory = true,
	SkipWorld = nil,
	SkipAct = nil,
	LoseWave = 6,
	NormalChallengeLevel = 15,
	DailyChallengeLevel = 25,
	DoChallenges = true,
	DoInfinite = true,

	Summon10Once = true,
	SummonBanner = "EventClover",
	HuntFrom = 20000,
	KeepGems = 0,
	MaxHuntRolls = 400,
	CompassUnit = "elyssia",
	CompassId = "celestial_compass_u21",

	Team = nil,
	EquipTeam = true,

	JoinGroup = true,
	GroupId = 10611639,
	GroupName = "Gomu",
	FavoriteCode = "CELESTIALCOMPASSU21",
	RedeemCodes = true,
	Codes = {
		{ "SUMMERCOMEBACK", 20 },
		{ "CELESTIALCOMPASSU21" },
		{ "AACOMEBACK", 10 },
		{ "UPDATESOON5189" },
		{ "MILLIONFAVES", 20 },
		{ "NIGHTMAREARENA", 20 },
		{ "SORRY4SHUTDOWN", 20 },
		{ "MATCHMAKINGFIX1226", 20 },
		{ "HEAVENSSTADIUM", 20 },
	},
	Claims = true,
	AcceptMissions = true,

	Percent = 5,
	NodeSpacing = 2.5,
	RadiusGround = 40,
	RadiusHill = 40,
	RadiusFarm = 10,
	FarmTerrain = "ground",
	DefaultRange = 8,
	RangeSafety = 0.8,
	MaxPlaceRadius = 28,
	MaxFarmPlaceRadius = 45,
	MinCombatFirst = 2,
	PlaceUntilFull = true,
	ClaimSeconds = 3,
	ActionDelay = 0.5,

	VoteStart = true,
	VoteSkip = true,

	SkipCutscenes = true,
	StatsOverlay = true,
	AutoSell = true,
	FpsBoost = true,
	ChallengesOnlyAfterCompass = false,
	FriendsOnly = true,
	MatchmakingRetries = 4,
	MatchmakingCooldown = 20,
	ChallengeFailLimit = 3,
	QueueTimeout = 300,
	MatchIdleTimeout = 300,
	JoinTimeout = 300,
	LobbyPlaceId = 8304191830,

	AutoTrait = true,
	TraitKeep = { "unique" },
	TraitSources = { "token", "star_remnant", "star_remnant_limited" },
	TraitMinResources = 0,
	TraitRollDelay = 0.25,
	TraitChangeTimeout = 5,

	Webhook = nil,
	WebhookPing = nil,
	WebhookPingAll = true,
	WebhookEvents = {
		Unique = true,
		DesiredTrait = true,
		FailedTrait = true,
		TargetLevel = true,
		TargetGems = true,
		HuntUnit = true,
	},
}

local function AutoTraitValue(Value)
	if type(Value) == "boolean" then
		return Value
	end
	if type(Value) == "number" then
		return Value ~= 0
	end
	if type(Value) == "string" then
		local S = Value:lower()
		return S == "true" or S == "1" or S == "yes"
	end
	return false
end

local function AutoTraitEnabled()
	return Config.AutoTrait == true
end

local ConfigFile = ConfigFileName
local LastConfigJson = nil

local function ReadConfigFile(Name)
	local File = Name or ConfigFile
	if type(isfile) ~= "function" or type(readfile) ~= "function" then
		return nil
	end
	local OkExists, Exists = pcall(function() return isfile(File) end)
	if not OkExists or not Exists then
		return nil
	end
	local Ok, Data = pcall(function()
		return HttpService:JSONDecode(readfile(File))
	end)
	if Ok and type(Data) == "table" then
		return Data
	end
	return nil
end

local function LiveGenv()
	if type(getgenv) == "function" then
		local Ok, G = pcall(getgenv)
		if Ok and type(G) == "table" then
			return G
		end
	end
	return Env
end

function EnsureUserTables(Cfg)
	if type(Cfg) ~= "table" then
		return
	end
	if type(Cfg.Notified) ~= "table" then
		Cfg.Notified = {}
	end
	if type(Cfg.RedeemedCodes) ~= "table" then
		Cfg.RedeemedCodes = {}
	end
end

function GenvConfigKeys()
	return {
		"TargetLevel", "CompassUnit", "Team", "RollAtGems", "SaveGems",
		"Challenges", "ChallengesOnlyAfterCompass", "ChallengeFailLimit", "FriendsOnly",
		"FpsBoost", "StatsOverlay", "AutoSell", "SkipCutscenes", "Summon",
		"LoseWave", "AutoTrait", "TraitKeep", "TraitSources", "TraitMinResources",
		"Webhook", "WebhookPing", "WebhookPingAll", "WebhookEvents",
	}
end

function MergeGenvConfig(Disk, Genv)
	if type(Disk) ~= "table" or type(Genv) ~= "table" then
		return false
	end
	local Changed = false
	local function SameValue(A, B)
		if type(A) ~= type(B) then
			return false
		end
		if type(A) ~= "table" then
			return A == B
		end
		for K, V in pairs(A) do
			if B[K] ~= V then
				return false
			end
		end
		for K, V in pairs(B) do
			if A[K] ~= V then
				return false
			end
		end
		return true
	end
	for _, Key in ipairs(GenvConfigKeys()) do
		local Value = Genv[Key]
		if Value ~= nil and not SameValue(Disk[Key], Value) then
			if type(Value) == "table" then
				local Copy = {}
				for K, V in pairs(Value) do
					Copy[K] = V
				end
				Disk[Key] = Copy
			else
				Disk[Key] = Value
			end
			Changed = true
		end
	end
	EnsureUserTables(Disk)
	if type(Genv.Notified) == "table" then
		for Key, Flag in pairs(Genv.Notified) do
			if Flag == true and Disk.Notified[tostring(Key)] ~= true then
				Disk.Notified[tostring(Key)] = true
				Changed = true
			end
		end
	end
	if type(Genv.RedeemedCodes) == "table" then
		for Code, Flag in pairs(Genv.RedeemedCodes) do
			if Flag and Disk.RedeemedCodes[tostring(Code):upper()] ~= true then
				Disk.RedeemedCodes[tostring(Code):upper()] = true
				Changed = true
			end
		end
	end
	return Changed
end

function GenvConfigJson(Genv)
	if type(Genv) ~= "table" then
		return ""
	end
	local Pick = {}
	for _, Key in ipairs(GenvConfigKeys()) do
		Pick[Key] = Genv[Key]
	end
	local Ok, Json = pcall(function()
		return HttpService:JSONEncode(Pick)
	end)
	return Ok and type(Json) == "string" and Json or ""
end

local function ConfigFileJson()
	if type(isfile) ~= "function" or type(readfile) ~= "function" then
		return nil
	end
	local OkExists, Exists = pcall(function()
		return isfile(ConfigFile)
	end)
	if not OkExists or not Exists then
		return nil
	end
	local Ok, Data = pcall(function()
		return readfile(ConfigFile)
	end)
	return Ok and type(Data) == "string" and Data or nil
end

local function WriteConfigFile(Force)
	if type(writefile) ~= "function" then
		return false
	end
	if type(User) ~= "table" then
		return false
	end
	local Ok, Json = pcall(function()
		return HttpService:JSONEncode(User)
	end)
	if not Ok then
		LogT("Config", "encode failed: %s", tostring(Json))
		return false
	end
	if not Force and Json == ConfigFileJson() then
		State.ConfigOnDisk = true
		LastConfigJson = Json
		return true
	end
	local Written = pcall(function()
		writefile(ConfigFile, Json)
	end)
	State.ConfigOnDisk = Written
	if Written then
		LastConfigJson = Json
		LogT("Config", "saved %s", ConfigFile)
		return true
	end
	LogT("Config", "could not write %s - check executor file access", ConfigFile)
	return false
end

local CodeRewarded = {}

local ForceUICodeRefresh = nil

local function MarkCodeRewarded(Code)
	CodeRewarded[Code] = true
	if type(User) ~= "table" then
		return
	end
	if type(User.RedeemedCodes) ~= "table" then
		User.RedeemedCodes = {}
	end
	User.RedeemedCodes[Code] = true
	pcall(WriteConfigFile, true)
	if type(RefreshTeleportConfig) == "function" then
		pcall(RefreshTeleportConfig)
	end
end

Webhook.Notified = {}
Webhook.AppliedGenv = nil

function Webhook.WasNotified(Key)
	return type(User) == "table" and type(User.Notified) == "table" and User.Notified[Key] == true
end

function Webhook.MarkNotified(Key)
	return Webhook.Persist(Key)
end

function Webhook.Persist(Key)
	if type(User) ~= "table" then
		User = {}
	end
	EnsureUserTables(User)
	User.Notified[Key] = true
	Webhook.Notified = User.Notified
	local Written = false
	if type(writefile) == "function" then
		local OkCall, Result = pcall(WriteConfigFile, true)
		Written = OkCall and Result == true
	end
	if type(RefreshTeleportConfig) == "function" then
		pcall(RefreshTeleportConfig)
	end
	return Written
end

function Webhook.Commit(Key)
	return Webhook.Persist(Key)
end

function Webhook.ShouldSend(Key)
	if not Webhook.Url() then
		return false
	end
	if type(User) ~= "table" then
		User = {}
	end
	EnsureUserTables(User)
	Webhook.Notified = User.Notified
	if User.Notified[Key] == true then
		return false
	end
	local Disk = ReadConfigFile()
	if type(Disk) == "table" and type(Disk.Notified) == "table" and Disk.Notified[Key] == true then
		User.Notified[Key] = true
		Webhook.Notified = User.Notified
		return false
	end
	Webhook.Persist(Key)
	LogT("Webhook", "notified %s", tostring(Key))
	return true
end

do
	local Disk = ReadConfigFile()
	local Source = ConfigFileJson()
	if type(Disk) == "table" then
		if type(writefile) == "function" and Source then
			pcall(writefile, State.BackupFile, Source)
		end
	elseif Source then
		Disk = ReadConfigFile(State.BackupFile)
		LogT("Config", "%s is unreadable - %s", ConfigFile,
			Disk and "restored the last good backup" or "no backup found, using defaults")
	end
	local HadFile = type(Disk) == "table"
	if not HadFile then
		Disk = {}
	end
	EnsureUserTables(Disk)
	local G = LiveGenv()
	local Genv = type(G.Kaitun) == "table" and G.Kaitun or nil
	local Merged = false
	if Genv then
		Merged = MergeGenvConfig(Disk, Genv)
		Webhook.AppliedGenv = GenvConfigJson(Genv)
	end
	User = Disk
	Webhook.Notified = User.Notified
	if Merged then
		LogT("Config", "getgenv config merged into %s (CompassUnit=%s)",
			ConfigFile, tostring(User.CompassUnit))
	elseif HadFile then
		LogT("Config", "loaded %s (CompassUnit=%s)", ConfigFile, tostring(User.CompassUnit))
	else
		LogT("Config", "no saved config - starting with defaults")
	end
end

local function ApplyUserConfig(User)
	local function Num(Value)
		return tonumber(Value)
	end
	if Num(User.TargetLevel) then Config.TargetLevel = math.floor(Num(User.TargetLevel)) end
	if Num(User.RollAtGems) then Config.HuntFrom = Num(User.RollAtGems) end
	if Num(User.SaveGems) then Config.KeepGems = Num(User.SaveGems) end
	if User.CompassUnit ~= nil then Config.CompassUnit = tostring(User.CompassUnit):lower() end
	if type(User.Team) == "table" then Config.Team = User.Team end
	if User.Challenges ~= nil then Config.DoChallenges = User.Challenges and true or false end
	if User.ChallengesOnlyAfterCompass ~= nil then
		Config.ChallengesOnlyAfterCompass = User.ChallengesOnlyAfterCompass and true or false
	end
	if Num(User.ChallengeFailLimit) then
		Config.ChallengeFailLimit = math.max(1, math.floor(Num(User.ChallengeFailLimit)))
	end
	if User.FriendsOnly ~= nil then Config.FriendsOnly = User.FriendsOnly and true or false end
	if User.FpsBoost ~= nil then Config.FpsBoost = User.FpsBoost and true or false end
	if User.StatsOverlay ~= nil then
		Config.StatsOverlay = User.StatsOverlay and true or false
	end
	if User.AutoSell ~= nil then
		Config.AutoSell = User.AutoSell and true or false
	end
	if User.SkipCutscenes ~= nil then Config.SkipCutscenes = User.SkipCutscenes and true or false end
	if User.Summon ~= nil then Config.Summon10Once = User.Summon and true or false end
	if Num(User.LoseWave) then Config.LoseWave = math.floor(Num(User.LoseWave)) end
	if User.AutoTrait ~= nil then Config.AutoTrait = AutoTraitValue(User.AutoTrait) end
	if type(User.TraitKeep) == "table" then Config.TraitKeep = User.TraitKeep end
	if type(User.TraitSources) == "table" then Config.TraitSources = User.TraitSources end
	if Num(User.TraitMinResources) then Config.TraitMinResources = math.floor(Num(User.TraitMinResources)) end
	if User.Webhook ~= nil then Config.Webhook = tostring(User.Webhook) end
	if User.WebhookPing ~= nil then Config.WebhookPing = tostring(User.WebhookPing) end
	if User.WebhookPingAll ~= nil then Config.WebhookPingAll = User.WebhookPingAll and true or false end
	if type(User.WebhookEvents) == "table" then Config.WebhookEvents = User.WebhookEvents end
	if type(User.RedeemedCodes) == "table" then
		for Code, Flag in pairs(User.RedeemedCodes) do
			if Flag then
				CodeRewarded[tostring(Code):upper()] = true
			end
		end
	end
end

if type(User) == "table" then
	ApplyUserConfig(User)
end

local RunningMarker = PlayerGui:FindFirstChild("AAKaitunRunning")
local LastConfigStamp = RunningMarker and tonumber(RunningMarker:GetAttribute("ConfigStamp")) or 0

local function SyncConfigFile()
	local G = LiveGenv()
	local Genv = type(G.Kaitun) == "table" and G.Kaitun or nil
	if Genv then
		local Json = GenvConfigJson(Genv)
		if Json ~= Webhook.AppliedGenv then
			local Changed = MergeGenvConfig(User, Genv)
			Webhook.AppliedGenv = Json
			if Changed then
				ApplyUserConfig(User)
				pcall(WriteConfigFile, true)
				if type(RefreshTeleportConfig) == "function" then
					pcall(RefreshTeleportConfig)
				end
				LogT("Config", "getgenv change merged into %s", ConfigFile)
			end
		end
	else
		Webhook.AppliedGenv = nil
	end
	local Marker = PlayerGui:FindFirstChild("AAKaitunRunning")
	local Stamp = Marker and tonumber(Marker:GetAttribute("ConfigStamp")) or 0
	if Stamp ~= LastConfigStamp then
		LastConfigStamp = Stamp
		local Loaded = ReadConfigFile()
		if type(Loaded) == "table" then
			EnsureUserTables(Loaded)
			if type(User.Notified) == "table" then
				for Key, Flag in pairs(User.Notified) do
					if Flag == true then
						Loaded.Notified[Key] = true
					end
				end
			end
			User = Loaded
			Webhook.Notified = User.Notified
			ApplyUserConfig(User)
			LogT("Config", "reloaded %s after handoff", ConfigFile)
		end
	end
end
SyncConfigFile()

task.spawn(function()
	while true do
		if LiveGenv().AAKaitunStop or State.Stopped then
			return
		end
		pcall(SyncConfigFile)
		task.wait(3)
	end
end)

local SCRIPT_URL = Env.AAKaitunUrl
	or "https://raw.githubusercontent.com/inCythe/AnimeAdventuresKaitun/main/AnimeAdventuresKaitun.lua"
local BootTemplate = [[
local g = getgenv()
local key = "AAKaitunBoot_" .. tostring(game.JobId)
local rev = __REV__
if (g[key] or 0) >= rev then return end
g[key] = rev
task.delay(10, function() g[key] = nil end)
task.wait(1)
if g[key] ~= rev then return end
-- Config lives in AAKaitun_<Username>.json (source of truth); getgenv().Kaitun
-- is merged into it on start if present. Embedded copy is a last-resort
-- fallback for executors without a file API.
if type(getgenv().Kaitun) ~= "table" then
  local file = __CFG_FILE__
  if type(isfile) == "function" and type(readfile) == "function" and isfile(file) then
    local ok, data = pcall(function() return game:GetService("HttpService"):JSONDecode(readfile(file)) end)
    if ok and type(data) == "table" then getgenv().Kaitun = data end
  end
  if type(getgenv().Kaitun) ~= "table" then
    getgenv().Kaitun = game:GetService("HttpService"):JSONDecode(__CFG__)
  end
end
local ok, src = pcall(game.HttpGet, game, __URL__)
local fn = ok and type(src) == "string" and loadstring(src) or nil
if fn then task.spawn(fn) else warn("[AA Kaitun] reload failed - HTTP fetch failed") end
]]

function RefreshTeleportConfig()
	if type(queue_on_teleport) ~= "function" then
		return
	end
	if State.BootRev > 0 and State.ConfigOnDisk then
		return
	end
	State.BootRev += 1
	local Cfg = type(User) == "table" and User or {}
	local OkJson, Json = pcall(function()
		return HttpService:JSONEncode(Cfg)
	end)
	if not OkJson or type(Json) ~= "string" then
		Json = "{}"
	end
	local Code = BootTemplate
	Code = Code:gsub("__REV__", tostring(State.BootRev))
	Code = Code:gsub("__CFG_FILE__", function() return string.format("%q", ConfigFile) end)
	Code = Code:gsub("__URL__", function() return string.format("%q", SCRIPT_URL) end)
	Code = Code:gsub("__CFG__", function() return string.format("%q", Json) end)
	pcall(queue_on_teleport, Code)
end
pcall(RefreshTeleportConfig)


local function SaveState() end
local function LoadState() end

local Util = {}

function Util.Stopping()
	return State.Stopped or Env.AAKaitunStop == true
end

function Util.Call(Timeout, Fn, ...)
	local Args = table.pack(...)
	local Done, Ok, Result = false, nil, nil
	task.spawn(function()
		Ok, Result = pcall(Fn, table.unpack(Args, 1, Args.n))
		Done = true
	end)
	local Deadline = os.clock() + Timeout
	while not Done and os.clock() < Deadline do
		task.wait(0.05)
	end
	if not Done then
		return false, "timeout"
	end
	return Ok, Result
end

local C2S
function Util.Endpoint(Name)
	if not C2S or not C2S.Parent then
		local Root = ReplicatedStorage:FindFirstChild("endpoints")
		C2S = Root and Root:FindFirstChild("client_to_server")
	end
	local Ep = C2S and C2S:FindFirstChild(Name)
	return Ep
end

function Util.Fire(Name, ...)
	local Ep = Util.Endpoint(Name)
	if not Ep or not Ep:IsA("RemoteFunction") then
		return nil
	end
	local Ok, Result = Util.Call(10, Ep.InvokeServer, Ep, ...)
	return Ok and Result or nil
end

function Util.Invoke(Name, ...)
	local Ok, Result = Util.Call(15, InvokeServer, Name, ...)
	if not Ok then
		Log("%s failed: %s", Name, tostring(Result))
		return nil, false
	end
	return Result, true
end

function Util.Changed(Read, Before, Timeout)
	local Deadline = os.clock() + (Timeout or 3)
	repeat
		task.wait(0.15)
		local Value = Read()
		if Value ~= Before then
			return Value
		end
	until os.clock() >= Deadline
	return nil
end

function Util.Count(Table)
	local N = 0
	if type(Table) == "table" then
		for _ in pairs(Table) do
			N += 1
		end
	end
	return N
end

function Util.Set(List)
	local Out = {}
	for _, Value in ipairs(List or {}) do
		Out[tostring(Value)] = true
	end
	return Out
end

function Util.LookAt(Position, Target)
	local Flat = Vector3.new(Target.X, Position.Y, Target.Z)
	if (Flat - Position).Magnitude < 0.05 then
		return CFrame.new(Position)
	end
	return CFrame.lookAt(Position, Flat)
end

local function RejoinThisPlace()
	if State.Rejoining then
		return
	end
	State.Rejoining = true
	task.spawn(function()
		for Attempt = 1, 6 do
			if Env.AAKaitunStop then
				break
			end
			local Place = Attempt <= 2 and game.PlaceId or Config.LobbyPlaceId
			LogT("Lobby", "rejoining place %d to clear a stuck state (try %d)", Place, Attempt)
			pcall(function()
				game:GetService("TeleportService"):Teleport(Place)
			end)
			task.wait(25)
		end
		State.Rejoining = false
	end)
end

local Account = {}

function Account.Profile()
	local Session = EndpointsClient.session
	return Session and Session.profile_data or {}
end

function Account.Collection()
	return Account.Profile().collection or {}
end

function Account.Gems()
	local Stats = Player:FindFirstChild("_stats")
	local Value = Stats and Stats:FindFirstChild("gem_amount")
	if Value then
		return math.floor(tonumber(Value.Value) or 0)
	end
	return math.floor(tonumber(Account.Profile().gem_amount) or 0)
end

function Account.Money()
	local Stats = Player:FindFirstChild("_stats")
	local Value = Stats and Stats:FindFirstChild("resource")
	return Value and tonumber(Value.Value) or 0
end

function Account.Xp()
	local Stats = Player:FindFirstChild("_stats")
	local Value = Stats and Stats:FindFirstChild("player_xp")
	if Value and Value:IsA("ValueBase") then
		return tonumber(Value.Value)
	end
	return tonumber(Account.Profile().player_xp)
end

function Account.Level()
	local Xp = Account.Xp()
	if not Xp or not LevelServiceCore then
		return 1
	end
	for _, Arg in ipairs({ 1, Player }) do
		local Ok, Level = pcall(LevelServiceCore.calculate_level, Arg, Xp)
		if Ok and tonumber(Level) then
			return math.floor(tonumber(Level))
		end
	end
	return 1
end

local UnitIdLookup
local function NormalizeUnit(Value)
	return (tostring(Value):lower():gsub("[^%w]", ""))
end
function Account.UnitId(Id)
	if Id == nil then
		return nil
	end
	local Raw = tostring(Id)
	if Units[Raw] then
		return Raw
	end
	if not UnitIdLookup then
		UnitIdLookup = {}
		for Key, Def in pairs(Units) do
			UnitIdLookup[NormalizeUnit(Key)] = Key
			local Name = type(Def) == "table" and Def.name
			if type(Name) == "string" then
				UnitIdLookup[NormalizeUnit(Name)] = Key
			end
		end
	end
	return UnitIdLookup[NormalizeUnit(Raw)] or Raw
end

function Account.UnitName(Id)
	local Def = Units[Id]
	local Name = type(Def) == "table" and Def.name
	return type(Name) == "string" and Name or tostring(Id)
end

function Account.CompassUnit()
	local Raw = Config.CompassUnit
	return Raw and Account.UnitId(Raw) or nil
end

function Account.HasUnit(Id)
	if not Id then
		return false
	end
	local Wanted = Account.UnitId(Id)
	for _, Unit in pairs(Account.Collection().owned_units or {}) do
		if type(Unit) == "table" and (Unit.unit_id == Wanted or Unit.unit_id == Id) then
			return true
		end
	end
	local Stats = Account.Profile()._hatched_unit_stats
	if type(Stats) == "table" then
		for UnitId in pairs(Stats) do
			if UnitId == Wanted or UnitId == Id then
				return true
			end
		end
	end
	return false
end

function Account.WaitCollection(Timeout)
	local Deadline = os.clock() + (Timeout or 30)
	while os.clock() < Deadline do
		local Coll = Account.Collection()
		if type(Coll.owned_units) == "table" and next(Coll.owned_units) ~= nil then
			return true
		end
		task.wait(0.25)
	end
	return false
end

function Account.WaitSession(Timeout)
	local Deadline = os.clock() + (Timeout or 90)
	while os.clock() < Deadline do
		local Session = EndpointsClient.session
		if Session and Session.profile_data then
			return true
		end
		task.wait(0.5)
	end
	return false
end

function NormalizeUserConfig(Target)
	if type(Target) ~= "table" then
		return
	end
	local function Fill(Key, Value)
		if Target[Key] ~= nil or Value == nil then
			return
		end
		if type(Value) == "table" then
			local Copy = {}
			for K, V in pairs(Value) do
				Copy[K] = V
			end
			Target[Key] = Copy
		else
			Target[Key] = Value
		end
	end
	Fill("TargetLevel", Config.TargetLevel)
	Fill("CompassUnit", Config.CompassUnit)
	Fill("RollAtGems", Config.HuntFrom)
	Fill("SaveGems", Config.KeepGems)
	Fill("Challenges", Config.DoChallenges)
	Fill("ChallengesOnlyAfterCompass", Config.ChallengesOnlyAfterCompass)
	Fill("ChallengeFailLimit", Config.ChallengeFailLimit)
	Fill("FriendsOnly", Config.FriendsOnly)
	Fill("FpsBoost", Config.FpsBoost)
	Fill("StatsOverlay", Config.StatsOverlay)
	Fill("AutoSell", Config.AutoSell)
	Fill("SkipCutscenes", Config.SkipCutscenes)
	Fill("Summon", Config.Summon10Once)
	Fill("LoseWave", Config.LoseWave)
	Fill("AutoTrait", Config.AutoTrait)
	Fill("TraitKeep", Config.TraitKeep)
	Fill("TraitSources", Config.TraitSources)
	Fill("TraitMinResources", Config.TraitMinResources)
	Fill("WebhookPingAll", Config.WebhookPingAll)
	Fill("WebhookEvents", Config.WebhookEvents)
	if type(Target.RedeemedCodes) ~= "table" then
		Target.RedeemedCodes = {}
	end
	if type(Target.Notified) ~= "table" then
		Target.Notified = {}
	end
	local UnitId = Account.CompassUnit() or Config.CompassUnit
	local Keys = {
		"level:" .. tostring(math.floor(Config.TargetLevel)),
		"gems:" .. tostring(math.floor(Config.HuntFrom or 0)),
		"hunt:" .. tostring(UnitId),
		"unique:" .. tostring(UnitId) .. ":unique",
	}
	for _, Name in ipairs(Config.TraitKeep or {}) do
		local TraitId = (tostring(Name or ""):lower():gsub("^%s+", ""):gsub("%s+$", ""))
		if TraitId ~= "" and TraitId ~= "unique" then
			Keys[#Keys + 1] = "trait:" .. tostring(UnitId) .. ":" .. TraitId
		end
	end
	for _, Key in ipairs(Keys) do
		if Target.Notified[Key] ~= true then
			Target.Notified[Key] = false
		end
	end
end

if type(User) == "table" then
	NormalizeUserConfig(User)
	if type(User.Notified) == "table" then
		Webhook.Notified = User.Notified
	end
	WriteConfigFile(true)
end


local UI = {}


function UI.Overlay()
	local TweenService = game:GetService("TweenService")
	local Camera = workspace.CurrentCamera

	local Holder = PlayerGui
	for _, Name in ipairs({ "AAKaitunStats", "AAKaitunToggle" }) do
		local Old = Holder:FindFirstChild(Name)
		if Old then
			Old:Destroy()
		end
	end

	local Gui = Instance.new("ScreenGui")
	Gui.Name = "AAKaitunStats"
	Gui.ResetOnSpawn = false
	Gui.IgnoreGuiInset = true
	Gui.DisplayOrder = 9999
	Gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	Gui.Parent = Holder

	local Theme = {
		Back = Color3.fromRGB(6, 8, 15),
		Back2 = Color3.fromRGB(18, 14, 38),
		Panel = Color3.fromRGB(12, 15, 27),
		Card = Color3.fromRGB(20, 24, 42),
		Stroke = Color3.fromRGB(52, 60, 100),
		Text = Color3.fromRGB(245, 247, 255),
		Muted = Color3.fromRGB(150, 160, 192),
		Accent = Color3.fromRGB(110, 150, 255),
		Accent2 = Color3.fromRGB(190, 120, 255),
		Good = Color3.fromRGB(110, 230, 150),
		Warn = Color3.fromRGB(255, 184, 90),
		Bad = Color3.fromRGB(255, 96, 96),
	}

	local Icons = {
		Rerolls = "rbxassetid://99186363801156",
		Remnants = "rbxassetid://137988080790367",
		Compass = "rbxassetid://137369120766463",
		Gems = "rbxassetid://71405874061254",
		Logo = "rbxassetid://73535842368256",
	}

	local ActivityNames = {
		story = "Story loop",
		act6 = "Act 6 clear",
		infinite = "Infinite",
		challenge = "Challenge",
	}

	local function New(Class, Props, Parent)
		local Item = Instance.new(Class)
		for Key, Value in pairs(Props) do
			Item[Key] = Value
		end
		Item.Parent = Parent
		return Item
	end

	local function Round(Item, Radius)
		return New("UICorner", { CornerRadius = UDim.new(0, Radius) }, Item)
	end

	local function Label(Parent, Props)
		Props.BackgroundTransparency = 1
		Props.Font = Props.Font or Enum.Font.Gotham
		Props.TextColor3 = Props.TextColor3 or Theme.Text
		return New("TextLabel", Props, Parent)
	end

	local function GradientStroke(Parent, Thickness)
		local Stroke = New("UIStroke", {
			Color = Color3.new(1, 1, 1),
			Thickness = Thickness,
			Transparency = 0.3,
			ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
		}, Parent)
		local Gradient = New("UIGradient", {
			Color = ColorSequence.new({
				ColorSequenceKeypoint.new(0, Theme.Accent),
				ColorSequenceKeypoint.new(0.5, Theme.Accent2),
				ColorSequenceKeypoint.new(1, Theme.Accent),
			}),
		}, Stroke)
		TweenService:Create(Gradient, TweenInfo.new(8, Enum.EasingStyle.Linear, Enum.EasingDirection.In, -1), {
			Rotation = 360,
		}):Play()
	end

	local Back = New("Frame", {
		Name = "Black",
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = Theme.Back,
		BorderSizePixel = 0,
		Active = false,
	}, Gui)
	New("UIGradient", {
		Rotation = 65,
		Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0, Theme.Back),
			ColorSequenceKeypoint.new(0.55, Theme.Back2),
			ColorSequenceKeypoint.new(1, Theme.Back),
		}),
	}, Back)

	local Vivid = New("Frame", {
		Name = "Vivid",
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = Color3.new(1, 1, 1),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
	}, Back)
	local VividGradient = New("UIGradient", { Rotation = 45 }, Vivid)

	local Glow = New("Frame", {
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, -260),
		Size = UDim2.fromOffset(820, 820),
		BackgroundColor3 = Theme.Accent,
		BackgroundTransparency = 0.88,
		BorderSizePixel = 0,
	}, Back)
	Round(Glow, 410)
	New("UIGradient", {
		Rotation = 90,
		Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.1),
			NumberSequenceKeypoint.new(1, 1),
		}),
	}, Glow)

	local Content = New("CanvasGroup", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(640, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundTransparency = 1,
		GroupTransparency = 1,
	}, Back)
	New("UIListLayout", {
		Padding = UDim.new(0, 10),
		SortOrder = Enum.SortOrder.LayoutOrder,
		HorizontalAlignment = Enum.HorizontalAlignment.Center,
	}, Content)
	New("UIPadding", {
		PaddingLeft = UDim.new(0, 12),
		PaddingRight = UDim.new(0, 12),
		PaddingTop = UDim.new(0, 10),
		PaddingBottom = UDim.new(0, 10),
	}, Content)

	local StatsGrid, CodesGrid, PillMax, Middle, ColumnsLayout
	local Sides = {}

	local TOP_MARGIN = 44
	local BOTTOM_MARGIN = 6
	local SIDE_MARGIN = 6
	Content.Position = UDim2.new(0.5, 0, 0.5, (TOP_MARGIN - BOTTOM_MARGIN) / 2)

	local Scale = New("UIScale", { Scale = 1 }, Content)
	local function Rescale()
		local View = Camera and Camera.ViewportSize or Vector2.new(1280, 720)
		local Aspect = View.X / math.max(View.Y, 1)
		local Width, CodeCols, SideWidth
		if Aspect < 0.8 then
			Width, CodeCols, SideWidth = 420, 1, nil
		elseif Aspect < 1.1 then
			Width, CodeCols, SideWidth = 640, 3, nil
		elseif Aspect < 1.6 then
			Width, CodeCols, SideWidth = 960, 2, 200
		else
			Width, CodeCols, SideWidth = 1180, 3, 230
		end
		if ColumnsLayout then
			ColumnsLayout.FillDirection = SideWidth and Enum.FillDirection.Horizontal
				or Enum.FillDirection.Vertical
			Middle.Size = SideWidth and UDim2.new(1, -(SideWidth + 10) * 2, 0, 0) or UDim2.fromScale(1, 0)
			for _, Side in ipairs(Sides) do
				Side.Size = SideWidth and UDim2.fromOffset(SideWidth, 0) or UDim2.fromScale(1, 0)
			end
		end
		if Content.Size.X.Offset ~= Width then
			Content.Size = UDim2.fromOffset(Width, 0)
		end
		if PillMax then
			PillMax.MaxSize = Vector2.new(Width - 80, 34)
		end
		local function SetGrid(Grid, Columns, CellHeight, GapX, GapY)
			if not Grid then
				return
			end
			local Fill = Columns == 1 and Enum.FillDirection.Vertical or Enum.FillDirection.Horizontal
			local Fraction = 1 / Columns
			local Inset = Columns == 1 and 0 or -4
			if Grid.FillDirection ~= Fill then
				Grid.FillDirection = Fill
			end
			local Size = UDim2.new(Fraction, Inset, 0, CellHeight)
			if Grid.CellSize ~= Size then
				Grid.CellSize = Size
			end
			local Padding = Columns == 1
				and UDim2.fromOffset(0, GapY)
				or UDim2.fromOffset(GapX, GapY)
			if Grid.CellPadding ~= Padding then
				Grid.CellPadding = Padding
			end
		end
		SetGrid(StatsGrid, 2, 52, 8, 8)
		SetGrid(CodesGrid, CodeCols, 30, 6, 6)
		local Current = math.max(Scale.Scale, 0.01)
		local NaturalX = math.max(Content.AbsoluteSize.X / Current, 1)
		local NaturalY = math.max(Content.AbsoluteSize.Y / Current, 1)
		local AvailableX = math.max(View.X - SIDE_MARGIN * 2, 1)
		local AvailableY = math.max(View.Y - TOP_MARGIN - BOTTOM_MARGIN, 1)
		local Target = math.clamp(math.min(AvailableX / NaturalX, AvailableY / NaturalY), 0.1, 2)
		if math.abs(Target - Current) > 0.005 then
			Scale.Scale = Target
		end
	end
	Rescale()
	if Camera then
		Camera:GetPropertyChangedSignal("ViewportSize"):Connect(Rescale)
	end
	Content:GetPropertyChangedSignal("AbsoluteSize"):Connect(Rescale)

	local Header = New("Frame", {
		LayoutOrder = 1,
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundTransparency = 1,
	}, Content)
	New("UIListLayout", {
		Padding = UDim.new(0, 4),
		SortOrder = Enum.SortOrder.LayoutOrder,
		HorizontalAlignment = Enum.HorizontalAlignment.Center,
	}, Header)
	New("ImageLabel", {
		LayoutOrder = 1,
		Size = UDim2.fromOffset(88, 88),
		BackgroundTransparency = 1,
		Image = Icons.Logo,
		ScaleType = Enum.ScaleType.Fit,
	}, Header)
	local Sub = Label(Header, {
		LayoutOrder = 2,
		Size = UDim2.new(1, 0, 0, 22),
		Font = Enum.Font.GothamBold,
		TextSize = 16,
		TextColor3 = Theme.Text,
		Text = "",
	})
	local TraitBanner = Label(Header, {
		LayoutOrder = 3,
		Size = UDim2.new(1, 0, 0, 40),
		Font = Enum.Font.GothamBlack,
		TextScaled = true,
		Text = "",
		Visible = false,
	})
	New("UITextSizeConstraint", { MaxTextSize = 34, MinTextSize = 12 }, TraitBanner)

	local PillRow = New("Frame", {
		LayoutOrder = 2,
		Size = UDim2.new(1, 0, 0, 34),
		BackgroundTransparency = 1,
	}, Content)
	local Pill = New("Frame", {
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromScale(0.5, 0),
		Size = UDim2.fromOffset(0, 34),
		AutomaticSize = Enum.AutomaticSize.X,
		BackgroundColor3 = Theme.Panel,
		BorderSizePixel = 0,
	}, PillRow)
	Round(Pill, 17)
	New("UIStroke", { Color = Theme.Stroke, Thickness = 1, Transparency = 0.3 }, Pill)
	New("UIPadding", {
		PaddingLeft = UDim.new(0, 16),
		PaddingRight = UDim.new(0, 18),
	}, Pill)
	New("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		Padding = UDim.new(0, 10),
		SortOrder = Enum.SortOrder.LayoutOrder,
		VerticalAlignment = Enum.VerticalAlignment.Center,
	}, Pill)
	PillMax = New("UISizeConstraint", { MaxSize = Vector2.new(560, 34) }, Pill)
	local Dot = New("Frame", {
		LayoutOrder = 1,
		Size = UDim2.fromOffset(10, 10),
		BackgroundColor3 = Theme.Good,
		BorderSizePixel = 0,
	}, Pill)
	Round(Dot, 5)
	TweenService:Create(Dot, TweenInfo.new(1, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true), {
		BackgroundTransparency = 0.75,
	}):Play()
	local PillText = Label(Pill, {
		LayoutOrder = 2,
		Size = UDim2.fromOffset(0, 34),
		AutomaticSize = Enum.AutomaticSize.X,
		Font = Enum.Font.GothamMedium,
		TextSize = 13,
		TextXAlignment = Enum.TextXAlignment.Left,
		Text = "",
	})

	local Columns = New("Frame", {
		LayoutOrder = 3,
		Size = UDim2.fromScale(1, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundTransparency = 1,
	}, Content)
	Middle = New("Frame", {
		LayoutOrder = 2,
		Size = UDim2.fromScale(1, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundTransparency = 1,
	}, Columns)
	New("UIListLayout", {
		Padding = UDim.new(0, 10),
		SortOrder = Enum.SortOrder.LayoutOrder,
	}, Middle)

	local function Section(Order, Title, Parent)
		local Frame = New("Frame", {
			LayoutOrder = Order,
			Size = UDim2.new(1, 0, 0, 0),
			AutomaticSize = Enum.AutomaticSize.Y,
			BackgroundColor3 = Theme.Panel,
			BackgroundTransparency = 0.1,
			BorderSizePixel = 0,
		}, Parent or Middle)
		Round(Frame, 16)
		GradientStroke(Frame, 1.5)
		New("UIPadding", {
			PaddingTop = UDim.new(0, 10),
			PaddingBottom = UDim.new(0, 10),
			PaddingLeft = UDim.new(0, 12),
			PaddingRight = UDim.new(0, 12),
		}, Frame)
		New("UIListLayout", {
			Padding = UDim.new(0, 8),
			SortOrder = Enum.SortOrder.LayoutOrder,
		}, Frame)

		local Head = New("Frame", {
			LayoutOrder = 1,
			Size = UDim2.new(1, 0, 0, 16),
			BackgroundTransparency = 1,
		}, Frame)
		Label(Head, {
			Size = UDim2.new(0.6, 0, 1, 0),
			Font = Enum.Font.GothamBold,
			TextSize = 12,
			TextColor3 = Theme.Muted,
			TextXAlignment = Enum.TextXAlignment.Left,
			Text = string.upper(Title),
		})
		local Right = Label(Head, {
			AnchorPoint = Vector2.new(1, 0),
			Position = UDim2.fromScale(1, 0),
			Size = UDim2.new(0.4, 0, 1, 0),
			Font = Enum.Font.GothamBold,
			TextSize = 12,
			TextColor3 = Theme.Muted,
			TextXAlignment = Enum.TextXAlignment.Right,
			Text = "",
		})

		local Body = New("Frame", {
			LayoutOrder = 2,
			Size = UDim2.new(1, 0, 0, 0),
			AutomaticSize = Enum.AutomaticSize.Y,
			BackgroundTransparency = 1,
		}, Frame)
		return Body, Right, Frame
	end

	local StatsBody = Section(3, "Account")
	StatsGrid = New("UIGridLayout", {
		CellSize = UDim2.new(0.5, -4, 0, 52),
		CellPadding = UDim2.fromOffset(8, 8),
		SortOrder = Enum.SortOrder.LayoutOrder,
		FillDirection = Enum.FillDirection.Horizontal,
		HorizontalAlignment = Enum.HorizontalAlignment.Left,
	}, StatsBody)

	local function RainbowGradient(Target)
		local Stops = {
			{ 0, 0.592755, 1, 0.2 }, { 0.1, 0.400755, 1, 0.2 },
			{ 0.2, 0.208755, 1, 0.2 }, { 0.3, 0.2, 1, 0.383245 },
			{ 0.4, 0.2, 1, 0.575245 }, { 0.5, 0.2, 1, 0.767245 },
			{ 0.6, 0.2, 1, 0.959245 }, { 0.7, 0.2, 0.848755, 1 },
			{ 0.8, 0.2, 0.656755, 1 }, { 0.9, 0.2, 0.464755, 1 },
			{ 1, 0.2, 0.272755, 1 },
		}
		local Points = {}
		for _, S in ipairs(Stops) do
			Points[#Points + 1] = ColorSequenceKeypoint.new(S[1], Color3.new(S[2], S[3], S[4]))
		end
		local Gradient = New("UIGradient", {
			Color = ColorSequence.new(Points),
			Rotation = 45,
		}, Target)
		TweenService:Create(Gradient, TweenInfo.new(4, Enum.EasingStyle.Linear, Enum.EasingDirection.In, -1), {
			Rotation = 405,
		}):Play()
		return Gradient
	end

	local LIVE_RAINBOW = {
		{ 0, 0.2, 1, 0.964657 }, { 0.1, 0.2, 0.843343, 1 },
		{ 0.2, 0.2, 0.651343, 1 }, { 0.3, 0.2, 0.459343, 1 },
		{ 0.4, 0.2, 0.267343, 1 }, { 0.5, 0.324657, 0.2, 1 },
		{ 0.6, 0.516657, 0.2, 1 }, { 0.7, 0.708657, 0.2, 1 },
		{ 0.8, 0.900657, 0.2, 1 }, { 0.9, 1, 0.2, 0.907343 },
		{ 1, 1, 0.2, 0.715343 },
	}
	local function AddTokenBorder(Instance)
		local Points = {}
		for _, S in ipairs(LIVE_RAINBOW) do
			Points[#Points + 1] = ColorSequenceKeypoint.new(S[1], Color3.new(S[2], S[3], S[4]))
		end
		local Gradient = New("UIGradient", {
			Name = "Border", Color = ColorSequence.new(Points), Rotation = 45,
		}, Instance)
		TweenService:Create(Gradient, TweenInfo.new(6, Enum.EasingStyle.Linear, Enum.EasingDirection.In, -1), {
			Rotation = 405,
		}):Play()
		return Gradient
	end

	local function BuildTokenBg(Parent)
		local Bg = New("Frame", {
			AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5),
			Size = UDim2.fromScale(1, 1), BackgroundColor3 = Color3.fromRGB(95, 95, 95),
			BackgroundTransparency = 0.3, ZIndex = 2,
		}, Parent)
		New("UIAspectRatioConstraint", { AspectRatio = 1 }, Bg)
		New("UICorner", { CornerRadius = UDim.new(0, 0.065) }, Bg)
		New("UIStroke", { Color = Color3.new(1, 1, 1), Thickness = 0.03, ZIndex = 2 }, Bg)
		AddTokenBorder(Bg)

		local BorderFrame = New("Frame", {
			AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5),
			Size = UDim2.fromScale(0.925, 0.925), BackgroundColor3 = Color3.new(1, 1, 1),
			BackgroundTransparency = 0, ZIndex = 4,
		}, Bg)
		New("UICorner", { CornerRadius = UDim.new(0, 0.065) }, BorderFrame)
		New("UIAspectRatioConstraint", { AspectRatio = 1 }, BorderFrame)
		AddTokenBorder(BorderFrame)

		local Inner = New("Frame", {
			AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5),
			Size = UDim2.fromScale(0.925, 0.925), BackgroundColor3 = Color3.fromRGB(10, 10, 10),
			BackgroundTransparency = 0, ZIndex = 4,
		}, BorderFrame)
		New("UIAspectRatioConstraint", { AspectRatio = 1 }, Inner)
		New("UICorner", { CornerRadius = UDim.new(0, 0.065) }, Inner)

		local Shadow = New("ImageLabel", {
			AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5),
			Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1,
			Image = "rbxassetid://130155782712929", ZIndex = 5,
		}, Inner)
		New("UICorner", { CornerRadius = UDim.new(0, 0.065) }, Shadow)
		AddTokenBorder(Shadow)

		local Line = New("ImageLabel", {
			AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5),
			Size = UDim2.fromScale(0.9, 0.9), BackgroundTransparency = 1,
			Image = "", ImageColor3 = Color3.new(1, 1, 1), ZIndex = 4,
		}, Inner)
		New("UIStroke", { Color = Color3.new(1, 1, 1), Thickness = 0.035, Transparency = 0.8, ZIndex = 4 }, Line)
		New("UICorner", { CornerRadius = UDim.new(0, 0.065) }, Line)

		local Pattern = New("ImageLabel", {
			AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5),
			Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1,
			Image = "rbxassetid://86044272558886",
			ImageColor3 = Color3.fromRGB(168, 168, 168), ZIndex = 3,
		}, Inner)
		New("UICorner", { CornerRadius = UDim.new(0, 0.065) }, Pattern)
		AddTokenBorder(Pattern)
		return Bg
	end

	local function AddCard(Order, Caption, IconId, Rainbow)
		local Card = New("Frame", {
			LayoutOrder = Order,
			BackgroundColor3 = Theme.Card,
			BorderSizePixel = 0,
		}, StatsBody)
		Round(Card, 12)
		New("UIStroke", { Color = Theme.Stroke, Thickness = 1, Transparency = 0.5 }, Card)
		New("UIPadding", {
			PaddingLeft = UDim.new(0, 7),
			PaddingRight = UDim.new(0, 9),
		}, Card)
		New("UIListLayout", {
			FillDirection = Enum.FillDirection.Horizontal,
			Padding = UDim.new(0, 8),
			SortOrder = Enum.SortOrder.LayoutOrder,
			VerticalAlignment = Enum.VerticalAlignment.Center,
		}, Card)

		local IconBox = New("Frame", {
			LayoutOrder = 1,
			Size = UDim2.fromOffset(36, 36),
			BackgroundColor3 = Color3.fromRGB(10, 12, 22),
			BorderSizePixel = 0,
		}, Card)
		Round(IconBox, 4)
		BuildTokenBg(IconBox)
		local Image = New("ImageLabel", {
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.5),
			Size = UDim2.fromScale(0.8, 0.8),
			BackgroundTransparency = 1,
			Image = IconId,
			ScaleType = Enum.ScaleType.Fit,
			ZIndex = 20,
		}, IconBox)
		if Rainbow then
			RainbowGradient(Image)
		end

		local TextColumn = New("Frame", {
			LayoutOrder = 2,
			Size = UDim2.new(1, -44, 1, 0),
			BackgroundTransparency = 1,
		}, Card)
		New("UIListLayout", {
			Padding = UDim.new(0, 1),
			SortOrder = Enum.SortOrder.LayoutOrder,
			VerticalAlignment = Enum.VerticalAlignment.Center,
		}, TextColumn)
		Label(TextColumn, {
			LayoutOrder = 1,
			Size = UDim2.new(1, 0, 0, 14),
			Font = Enum.Font.GothamMedium,
			TextSize = 11,
			TextColor3 = Theme.Muted,
			TextXAlignment = Enum.TextXAlignment.Left,
			Text = Caption,
		})
		local Value = Label(TextColumn, {
			LayoutOrder = 2,
			Size = UDim2.new(1, 0, 0, 20),
			Font = Enum.Font.GothamBold,
			TextScaled = true,
			TextXAlignment = Enum.TextXAlignment.Left,
			Text = "-",
		})
		New("UITextSizeConstraint", { MaxTextSize = 16, MinTextSize = 8 }, Value)
		return Value
	end

	local ValueCompass = AddCard(1, "Compass", Icons.Compass)
	local ValueTrait = AddCard(2, "Trait", "rbxassetid://106165041836099", true)
	local ValueGems = AddCard(3, "Gems", Icons.Gems)
	local ValueTokens = AddCard(4, "Reroll Tokens", Icons.Rerolls)
	local ValueRemnants = AddCard(5, "Star Remnants", Icons.Remnants)
	local ValueLimited = AddCard(6, "Limited Remnants", Icons.Remnants)

	local StatusRows = {}
	for SideIndex, Side in ipairs({
		{ Title = "Hunt", Order = 1, Rows = { { "Hunt", "Status" }, { "Pity", "Pity" }, { "Compass", "Compass" } } },
		{ Title = "Up next", Order = 3, Rows = {
			{ "Traits", "Traits" }, { "Challenges", "Challenges" }, { "Daily", "Daily reward" },
		} },
	}) do
		local Body, _, Frame = Section(Side.Order, Side.Title, Columns)
		Sides[SideIndex] = Frame
		New("UIListLayout", {
			Padding = UDim.new(0, 8),
			SortOrder = Enum.SortOrder.LayoutOrder,
		}, Body)
		for Index, Entry in ipairs(Side.Rows) do
			local Row = New("Frame", {
				LayoutOrder = Index,
				Size = UDim2.new(1, 0, 0, 54),
				BackgroundTransparency = 1,
			}, Body)
			Label(Row, {
				Size = UDim2.new(1, 0, 0, 16),
				Font = Enum.Font.GothamMedium,
				TextSize = 11,
				TextColor3 = Theme.Muted,
				TextXAlignment = Enum.TextXAlignment.Left,
				Text = Entry[2],
			})
			local Value = Label(Row, {
				Position = UDim2.fromOffset(0, 17),
				Size = UDim2.new(1, 0, 0, 36),
				Font = Enum.Font.GothamBold,
				TextScaled = true,
				TextWrapped = true,
				TextXAlignment = Enum.TextXAlignment.Left,
				TextYAlignment = Enum.TextYAlignment.Top,
				Text = "-",
			})
			New("UITextSizeConstraint", { MaxTextSize = 15, MinTextSize = 9 }, Value)
			StatusRows[Entry[1]] = Value
		end
	end
	ColumnsLayout = New("UIListLayout", {
		Padding = UDim.new(0, 10),
		SortOrder = Enum.SortOrder.LayoutOrder,
	}, Columns)
	Rescale()
	local StatusTones = {
		Good = Theme.Good, Bad = Theme.Bad, Wait = Theme.Warn, Active = Theme.Accent, Idle = Theme.Text,
	}

	local BarsBody = Section(5, "Progress")
	New("UIListLayout", {
		Padding = UDim.new(0, 8),
		SortOrder = Enum.SortOrder.LayoutOrder,
	}, BarsBody)

	local function AddBar(Order, Caption)
		local Row = New("Frame", {
			LayoutOrder = Order,
			Size = UDim2.new(1, 0, 0, 38),
			BackgroundTransparency = 1,
		}, BarsBody)
		Label(Row, {
			Size = UDim2.new(1, 0, 0, 14),
			Font = Enum.Font.GothamMedium,
			TextSize = 11,
			TextColor3 = Theme.Muted,
			TextXAlignment = Enum.TextXAlignment.Left,
			Text = Caption,
		})
		local Track = New("Frame", {
			Position = UDim2.fromOffset(2, 19),
			Size = UDim2.new(1, -4, 0, 18),
			BackgroundColor3 = Color3.fromRGB(0, 0, 38),
			BorderSizePixel = 0,
		}, Row)
		Round(Track, 9)
		New("UIStroke", {
			Color = Theme.Stroke,
			Thickness = 1,
			ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
		}, Track)
		local Fill = New("Frame", {
			Size = UDim2.fromScale(0, 1),
			BackgroundColor3 = Color3.new(1, 1, 1),
			BorderSizePixel = 0,
		}, Track)
		Round(Fill, 9)
		New("UIGradient", {
			Color = ColorSequence.new({
				ColorSequenceKeypoint.new(0, Color3.fromRGB(0, 169, 255)),
				ColorSequenceKeypoint.new(1, Color3.fromRGB(0, 73, 255)),
			}),
			Rotation = 90,
		}, Fill)
		local Percent = Label(Track, {
			Size = UDim2.fromScale(1, 1),
			Font = Enum.Font.GothamBlack,
			TextSize = 13,
			TextColor3 = Color3.fromRGB(248, 248, 255),
			TextXAlignment = Enum.TextXAlignment.Center,
			Text = "",
			ZIndex = 3,
		})
		New("UIStroke", {
			Color = Color3.new(0, 0, 0),
			Thickness = 1.5,
			ApplyStrokeMode = Enum.ApplyStrokeMode.Contextual,
		}, Percent)
		local Shown = 0
		return function(Fraction, Text)
			Percent.Text = Text
			local Target = math.clamp(Fraction, 0, 1)
			if Target ~= Shown then
				Shown = Target
				TweenService:Create(Fill, TweenInfo.new(0.2, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
					Size = UDim2.fromScale(Target, 1),
				}):Play()
			end
		end
	end

	local SetLevelBar = AddBar(1, "Level progress")
	local SetGemBar = AddBar(2, "Gems to hunt")

	local CodeChips = {}
	local CodeCountLabel = nil
	local function RedeemedCodeSet()
		local Set = {}
		local Raw = Account.Profile().redeemed_codes
		if type(Raw) == "table" then
			for Code, Value in pairs(Raw) do
				if type(Value) == "string" then
					Set[tostring(Value):upper()] = true
				elseif Value then
					Set[tostring(Code):upper()] = true
				end
			end
		end
		return Set
	end
	do
		local Entries = {}
		for _, Entry in ipairs(Config.Codes) do
			local Code = tostring(type(Entry) == "table" and (Entry[1] or Entry.Code) or Entry):upper()
			if Code ~= tostring(Config.FavoriteCode):upper() then
				Entries[#Entries + 1] = Code
			end
		end
		if #Entries > 0 then
			local Body, Right = Section(6, "Redeemed codes")
			CodeCountLabel = Right
			CodesGrid = New("UIGridLayout", {
				CellSize = UDim2.new(1 / 3, -4, 0, 30),
				CellPadding = UDim2.fromOffset(6, 6),
				SortOrder = Enum.SortOrder.LayoutOrder,
				FillDirection = Enum.FillDirection.Horizontal,
				HorizontalAlignment = Enum.HorizontalAlignment.Left,
			}, Body)
			for Index, Code in ipairs(Entries) do
				local Chip = New("Frame", {
					LayoutOrder = Index,
					BackgroundColor3 = Theme.Card,
					BorderSizePixel = 0,
				}, Body)
				Round(Chip, 10)
				New("UIStroke", { Color = Theme.Stroke, Thickness = 1, Transparency = 0.5 }, Chip)
				New("UIPadding", {
					PaddingLeft = UDim.new(0, 8),
					PaddingRight = UDim.new(0, 8),
				}, Chip)
				New("UIListLayout", {
					FillDirection = Enum.FillDirection.Horizontal,
					Padding = UDim.new(0, 6),
					SortOrder = Enum.SortOrder.LayoutOrder,
					VerticalAlignment = Enum.VerticalAlignment.Center,
				}, Chip)
				local ChipDot = New("Frame", {
					LayoutOrder = 1,
					Size = UDim2.fromOffset(8, 8),
					BackgroundColor3 = Theme.Bad,
					BorderSizePixel = 0,
				}, Chip)
				Round(ChipDot, 4)
				local CodeText = Label(Chip, {
					LayoutOrder = 2,
					Size = UDim2.new(1, -70, 1, 0),
					Font = Enum.Font.GothamMedium,
					TextScaled = true,
					TextXAlignment = Enum.TextXAlignment.Left,
					Text = Code,
				})
				New("UITextSizeConstraint", { MaxTextSize = 11, MinTextSize = 8 }, CodeText)
				local ChipStatus = Label(Chip, {
					LayoutOrder = 3,
					Size = UDim2.new(0, 50, 1, 0),
					Font = Enum.Font.GothamBold,
					TextSize = 10,
					TextXAlignment = Enum.TextXAlignment.Right,
					Text = "Pending",
				})
				CodeChips[#CodeChips + 1] = {
					Code = Code, Instance = Chip, Dot = ChipDot, Status = ChipStatus, Done = false,
				}
			end
		end
	end

	local Hint = Label(Content, {
		LayoutOrder = 7,
		Size = UDim2.new(1, 0, 0, 14),
		TextSize = 11,
		TextColor3 = Theme.Muted,
		Text = "Use the button at the top to toggle the black screen",
	})

	local StartedAt = tick()
	local TraitLook = ""
	local VividSpin = nil
	local Outlines = {}
	for Index, Item in ipairs({ Sub, TraitBanner, Hint }) do
		Outlines[Index] = New("UIStroke", {
			Color = Color3.fromRGB(10, 8, 24),
			Thickness = 2,
			ApplyStrokeMode = Enum.ApplyStrokeMode.Contextual,
			Enabled = false,
		}, Item)
	end

	local function VividColors(TraitId)
		local Points = {}
		if TraitId == "unique" then
			for _, S in ipairs(LIVE_RAINBOW) do
				Points[#Points + 1] = ColorSequenceKeypoint.new(S[1], Color3.new(S[2], S[3], S[4]))
			end
		else
			local Seed = 0
			for Index = 1, #TraitId do
				Seed = (Seed * 31 + TraitId:byte(Index)) % 360
			end
			for Step = 0, 4 do
				local Hue = (Seed / 360 + Step * 0.07) % 1
				Points[#Points + 1] = ColorSequenceKeypoint.new(Step / 4, Color3.fromHSV(Hue, 0.85, 1))
			end
		end
		return ColorSequence.new(Points)
	end

	local function SetTraitLook(Hit, UnitName)
		local Look = Hit and (Hit.id .. ":" .. UnitName) or ""
		if Look == TraitLook then
			return
		end
		TraitLook = Look
		if VividSpin then
			VividSpin:Cancel()
			VividSpin = nil
		end
		if Hit then
			VividGradient.Color = VividColors(Hit.id)
			VividGradient.Rotation = 45
			VividSpin = TweenService:Create(
				VividGradient,
				TweenInfo.new(6, Enum.EasingStyle.Linear, Enum.EasingDirection.In, -1),
				{ Rotation = 405 }
			)
			VividSpin:Play()
			TraitBanner.Text = ("%s got %s"):format(UnitName, tostring(Hit.label or Hit.id))
		end
		TraitBanner.Visible = Hit ~= nil
		Glow.BackgroundColor3 = Hit and Color3.new(1, 1, 1) or Theme.Accent
		Hint.TextColor3 = Hit and Theme.Text or Theme.Muted
		for _, Outline in ipairs(Outlines) do
			Outline.Enabled = Hit ~= nil
		end
		TweenService:Create(Vivid, TweenInfo.new(0.5, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
			BackgroundTransparency = Hit and 0 or 1,
		}):Play()
	end

	local function Fmt(Value)
		local Str = tostring(math.floor(tonumber(Value) or 0))
		local Out = Str:reverse():gsub("(%d%d%d)", "%1,"):reverse()
		return (Out:gsub("^,", ""))
	end

	local function Pretty(Id)
		local Def = Units[Id]
		local Name = type(Def) == "table" and Def.name or Id
		local Text = tostring(Name or ""):gsub("_", " ")
		return (Text:gsub("(%a)([%w']*)", function(First, Rest)
			return First:upper() .. Rest:lower()
		end))
	end

	local function Refresh()
		local Prof = Account.Profile()
		local Items = type(Prof.inventory) == "table" and Prof.inventory.normal_items or nil
		if type(Items) ~= "table" then
			Items = {}
		end
		local Level = Account.Level()
		local Gems = Account.Gems()
		local Up = math.floor(tick() - StartedAt)

		local OkServer, ServerNow = pcall(function()
			return workspace:GetServerTimeNow()
		end)
		local Now = (OkServer and tonumber(ServerNow)) and ServerNow or os.time()
		local ChallengeRemain = 1800 - (Now % 1800)
		Sub.Text = ("%s   ·   %02d:%02d:%02d   ·   Challenges %02d:%02d"):format(
			Player.Name, math.floor(Up / 3600), math.floor(Up / 60) % 60, Up % 60,
			math.floor(ChallengeRemain / 60), math.floor(ChallengeRemain % 60))
		local Running = Config.Enabled ~= false
		local Parts = { Running and "RUNNING" or "PAUSED", Loader.IsLobby and "Lobby" or "Match" }
		local WaveValue = workspace:FindFirstChild("_wave_num")
		if not Loader.IsLobby and WaveValue and WaveValue:IsA("ValueBase") then
			Parts[#Parts + 1] = "Wave " .. tostring(WaveValue.Value)
		end
		local Current = State.Current
		if State.HuntActive then
			Parts[#Parts + 1] = "Hunting"
		elseif Current and Current.Kind then
			Parts[#Parts + 1] = ActivityNames[Current.Kind] or tostring(Current.Kind)
		end
		PillText.Text = table.concat(Parts, "   ·   ")
		Dot.BackgroundColor3 = Running and Theme.Good or Theme.Warn

		local CompassUnit = Account.CompassUnit()
		local CompassOwned = CompassUnit and Account.HasUnit(CompassUnit) or false
		local SavedPick = Account.Profile()._celestial_compass_pick
		local CompassPicked = CompassUnit ~= nil and type(SavedPick) == "string"
			and SavedPick ~= "" and SavedPick:lower() == tostring(CompassUnit):lower()
		local CompassChosen = CompassOwned or CompassPicked
		local CompassColor = CompassOwned and Theme.Good or Theme.Bad
		local CompassCount = tonumber(Items[Config.CompassId])
		if CompassChosen then
			ValueCompass.Text = Pretty(Account.UnitName(CompassUnit))
			ValueCompass.TextColor3 = CompassColor
		elseif CompassCount and CompassCount > 0 then
			ValueCompass.Text = ("x%d ready"):format(CompassCount)
			ValueCompass.TextColor3 = CompassColor
		else
			ValueCompass.Text = "Not used"
			ValueCompass.TextColor3 = CompassColor
		end
		ValueGems.Text = Fmt(Gems)
		ValueTokens.Text = Fmt(Prof.trait_reroll_tokens)
		ValueRemnants.Text = Fmt(Items.star_remnant)
		ValueLimited.Text = Fmt(Items.star_remnant_limited)
		local TraitHit = nil
		if CompassUnit and UI.KeptTrait then
			local Ok, Result = pcall(UI.KeptTrait, CompassUnit)
			TraitHit = Ok and Result or nil
		end
		if TraitHit then
			ValueTrait.Text = tostring(TraitHit.label or TraitHit.id)
			ValueTrait.TextColor3 = Theme.Good
		else
			local Rerolls = tonumber(Prof.total_trait_rerolls) or 0
			ValueTrait.Text = Fmt(Rerolls) .. (Rerolls == 1 and " reroll" or " rerolls")
			ValueTrait.TextColor3 = Rerolls > 0 and Theme.Bad or Theme.Muted
		end
		SetTraitLook(TraitHit, CompassUnit and Pretty(Account.UnitName(CompassUnit)) or "")

		local StatusOk, Status = pcall(function()
			return UI.Status()
		end)
		for Key, Value in pairs(StatusRows) do
			local Entry = StatusOk and Status[Key] or { "Loading", "Idle" }
			Value.Text = Entry[1]
			Value.TextColor3 = StatusTones[Entry[2]]
		end

		local Endgame = math.max(Config.TargetLevel, 1)
		SetLevelBar(Level / Endgame, ("Level %d [%d/%d]"):format(Level, Level, Endgame))
		local HuntOk, HuntGoal = pcall(function()
			return UI.HuntGoal()
		end)
		local Hunt = math.max(HuntOk and tonumber(HuntGoal) or Config.HuntFrom, 1)
		SetGemBar(Gems / Hunt, ("Gems [%s/%s]"):format(Fmt(Gems), Fmt(Hunt)))
	end

	local BlackOn = State.BlackScreen ~= false

	local ToggleGui = Instance.new("ScreenGui")
	ToggleGui.Name = "AAKaitunToggle"
	ToggleGui.ResetOnSpawn = false
	ToggleGui.IgnoreGuiInset = true
	ToggleGui.DisplayOrder = 9999
	ToggleGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	ToggleGui.Parent = Holder

	local function RefreshCodes()
		local Set = RedeemedCodeSet()
		local Done = 0
		for _, Chip in ipairs(CodeChips) do
			Chip.Done = Set[Chip.Code] == true or CodeRewarded[Chip.Code] == true
			if Chip.Done then
				Done += 1
			end
		end
		local DoneIndex, PendingIndex = 0, 0
		for _, Chip in ipairs(CodeChips) do
			if Chip.Done then
				DoneIndex += 1
				Chip.Instance.LayoutOrder = DoneIndex
			else
				PendingIndex += 1
				Chip.Instance.LayoutOrder = Done + PendingIndex
			end
			Chip.Dot.BackgroundColor3 = Chip.Done and Theme.Good or Theme.Bad
			Chip.Status.Text = Chip.Done and "Done" or "Pending"
			Chip.Status.TextColor3 = Chip.Done and Theme.Good or Theme.Bad
		end
		if CodeCountLabel then
			CodeCountLabel.Text = ("%d / %d"):format(Done, #CodeChips)
			CodeCountLabel.TextColor3 = (Done == #CodeChips) and Theme.Good or Theme.Muted
		end
	end
	RefreshCodes()
	ForceUICodeRefresh = RefreshCodes

	local Toggle = New("TextButton", {
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 8),
		Size = UDim2.fromOffset(180, 34),
		BackgroundColor3 = Theme.Panel,
		BorderSizePixel = 0,
		AutoButtonColor = true,
		Font = Enum.Font.GothamMedium,
		TextSize = 14,
		TextColor3 = Theme.Text,
		Text = "",
	}, ToggleGui)
	Round(Toggle, 17)
	New("UIStroke", { Color = Theme.Stroke, Thickness = 1.5, Transparency = 0.1 }, Toggle)

	local function Snapshot()
		local Prof = Account.Profile()
		local Items = type(Prof.inventory) == "table" and Prof.inventory.normal_items or nil
		Items = type(Items) == "table" and Items or {}
		local Wave = workspace:FindFirstChild("_wave_num")
		local CompassUnit = Account.CompassUnit()
		local Parts = {
			Account.Gems(), tostring(Account.Xp()), tostring(Prof.trait_reroll_tokens),
			tostring(Prof.total_trait_rerolls), tostring(Prof._celestial_compass_pick),
			tostring(Items.star_remnant), tostring(Items.star_remnant_limited),
			tostring(Items[Config.CompassId]), tostring(CompassUnit),
			tostring(Config.Enabled), tostring(Config.TargetLevel), tostring(Config.HuntFrom),
			tostring(State.Current and State.Current.Kind),
			tostring(Wave and Wave:IsA("ValueBase") and Wave.Value),
		}
		local Pity = type(Prof.pity_data) == "table" and Prof.pity_data[Config.SummonBanner]
		if type(Pity) == "table" then
			Parts[#Parts + 1] = tostring(Pity.banner_id) .. ":" .. tostring(Pity.opens_since_featured)
		end
		for _, Key in ipairs({ "HuntActive", "DailyPending", "NormalDoneSlot", "ChallengesSkippedSlot" }) do
			Parts[#Parts + 1] = tostring(State[Key])
		end
		local Redeemed = 0
		for _ in pairs(type(Prof.redeemed_codes) == "table" and Prof.redeemed_codes or {}) do
			Redeemed += 1
		end
		for _ in pairs(CodeRewarded) do
			Redeemed += 1
		end
		Parts[#Parts + 1] = Redeemed
		local Owned = Account.Collection().owned_units
		for Uuid, Unit in pairs(type(Owned) == "table" and Owned or {}) do
			if type(Unit) == "table" and Unit.unit_id == CompassUnit then
				Parts[#Parts + 1] = tostring(Uuid)
				for Key, Trait in pairs(type(Unit.traits) == "table" and Unit.traits or {}) do
					Parts[#Parts + 1] = tostring(Key) .. "=" .. (type(Trait) == "table"
						and tostring(Trait.trait or Trait.id) .. tostring(Trait.tier) or tostring(Trait))
				end
			end
		end
		return table.concat(Parts, "|")
	end

	local NextRedraw = 0
	local function ApplyBlack(Value)
		NextRedraw = 0
		BlackOn = Value
		Back.Visible = Value
		pcall(function()
			game:GetService("RunService"):Set3dRenderingEnabled(not Value)
		end)
		Toggle.Text = Value and "Black screen: ON" or "Black screen: OFF"
		Toggle.TextColor3 = Value and Theme.Good or Theme.Muted
		State.BlackScreen = Value
		SaveState()
	end

	Toggle.Activated:Connect(function()
		ApplyBlack(not BlackOn)
	end)
	ApplyBlack(BlackOn)

	TweenService:Create(Content, TweenInfo.new(0.6, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		GroupTransparency = 0,
	}):Play()

	task.spawn(function()
		local LastSnapshot = nil
		while Gui.Parent and not Util.Stopping() do
			local Due = os.clock() >= NextRedraw
			if BlackOn then
				local Ok, Current = pcall(Snapshot)
				if Due or (Ok and Current ~= LastSnapshot) then
					LastSnapshot = Ok and Current or nil
					pcall(Refresh)
					pcall(RefreshCodes)
				end
			end
			if Due then
				NextRedraw = os.clock() + 1
				pcall(Rescale)
			end
			task.wait(0.1)
		end
		if Gui.Parent then
			ApplyBlack(false)
			Gui:Destroy()
			ToggleGui:Destroy()
		end
	end)
	pcall(Refresh)
	pcall(RefreshCodes)
	LogT("UI", "stats overlay on (black screen %s)", BlackOn and "on" or "off")
end


local Fps = {}

function Fps.Apply()
if _G.Cam == nil then
	_G.Cam = false
end
if _G.Transparent == nil then
	_G.Transparent = true
end
if _G.Gui == nil then
	_G.Gui = true
end
if _G.Render3D == nil then
	_G.Render3D = true
end
if _G.FPSCap == nil then
	_G.FPSCap = 15
end

local a = {}
local b = {}
local c = {}
local d = {}

local e = game:GetService("Players")
local f = e.LocalPlayer
local g = game:GetService("RunService")
local h = workspace

local l = {
	Decal = true,
	Texture = true,
	Clothing = true,
	SurfaceAppearance = true,
	PostEffect = true,
	Light = true,
	Sound = true,
	BloomEffect = true,
	BlurEffect = true,
	ColorCorrectionEffect = true,
	DepthOfFieldEffect = true,
	SunRaysEffect = true,
	Atmosphere = true,
	Sky = true,
	Clouds = true,
}

local m = {
	ParticleEmitter = true,
	Trail = true,
	Smoke = true,
	Fire = true,
	Sparkles = true,
	Beam = true,
	Highlight = true,
}

a.a1 = function(n)
	if not n or not n.Parent then
		return
	end
	if f.Character and n:IsDescendantOf(f.Character) then
		return
	end

	local o = n.ClassName

	if l[o] or n:IsA("PostEffect") or n:IsA("Light") then
		pcall(n.Destroy, n)
	elseif m[o] then
		pcall(function()
			n.Enabled = false
		end)
	elseif n:IsA("BasePart") then
		pcall(function()
			n.Material = Enum.Material.Plastic
			n.Reflectance = 0
			n.Color = Color3.fromRGB(163, 162, 165)
			n.CastShadow = false

			if n:IsA("MeshPart") then
				n.TextureID = ""
				n.RenderFidelity = Enum.RenderFidelity.Performance
			end

			if _G.Transparent then
				n.Transparency = 1
			end
		end)
	elseif n:IsA("SpecialMesh") then
		pcall(function()
			n.TextureId = ""
		end)
	end
end

a.a2 = function()
	local n = { h, game:GetService("Lighting"), game:GetService("MaterialService") }
	local o = 0
	for p, q in ipairs(n) do
		for r, s in ipairs(q:GetDescendants()) do
			a.a1(s)
			o += 1
			if o % 250 == 0 then
				task.wait()
			end
		end
	end
end

a.a3 = function()
	h.DescendantAdded:Connect(function(n)
		if n and n.Parent then
			task.defer(a.a1, n)
		end
	end)
end

b.b1 = function()
	local n = game:GetService("Lighting")
	local o = settings()

	pcall(function()
		game:GetService("SoundService").AmbientReverb = Enum.ReverbType.NoReverb
	end)

	pcall(function()
		o.Rendering.QualityLevel = 1
		o.Rendering.MeshPartDetailLevel = Enum.MeshPartDetailLevel.Level04
	end)

	pcall(function()
		n.GlobalShadows = false
		n.FogEnd = 9e9
		n.FogStart = 0
		n.Brightness = 0
		n.EnvironmentDiffuseScale = 0
		n.EnvironmentSpecularScale = 0
		n.ExposureCompensation = 0
		n.Technology = Enum.Technology.Compatibility
	end)

	pcall(function()
		local p = h:FindFirstChildOfClass("Terrain")
		if p then
			p.WaterWaveSize = 0
			p.WaterWaveSpeed = 0
			p.WaterReflectance = 0
			p.WaterTransparency = 1
		end
	end)

	if setfpscap and type(_G.FPSCap) == "number" and _G.FPSCap > 0 then
		pcall(setfpscap, _G.FPSCap)
	end
end

b.b2 = function()
	if not _G.Render3D then
		pcall(function()
			g:Set3dRenderingEnabled(false)
		end)
	end
end

c.c1 = function()
	if not _G.Cam then
		return
	end
	local n = h.CurrentCamera
	n.FieldOfView = 1
	g.RenderStepped:Connect(function()
		local o = f.Character
		local p = o and o:FindFirstChild("HumanoidRootPart")
		if p then
			n.CameraType = Enum.CameraType.Scriptable
			n.CFrame = CFrame.new(p.Position, p.Position + Vector3.new(0, 1000, 0))
		end
	end)
end

d.d1 = function(n)
	if n:IsA("GuiObject") then
		n.BackgroundTransparency = 1
		n.BorderSizePixel = 0
		if n:IsA("ImageLabel") or n:IsA("ImageButton") then
			n.ImageTransparency = 1
		end
	elseif n:IsA("UIStroke") or n:IsA("UIGradient") or n:IsA("UICorner") then
		pcall(n.Destroy, n)
	end
end

d.d2 = function()
	if _G.Gui then
		return
	end

	pcall(function()
		game:GetService("StarterGui"):SetCoreGuiEnabled(Enum.CoreGuiType.All, false)
	end)

	local n = f:FindFirstChildOfClass("PlayerGui") or f:WaitForChild("PlayerGui", 5)
	if n then
		for o, p in ipairs(n:GetDescendants()) do
			d.d1(p)
		end
		n.DescendantAdded:Connect(d.d1)
	end
end

b.b1()
b.b2()
a.a2()
a.a3()
c.c1()
d.d2()
end
local Cinematic = {
	HookedFn = setmetatable({}, { __mode = "k" }),
	HookedName = {},
	Count = 0,
}

local CINEMATIC_NAMES = {
	open_star_new = true,
	show_unit_and_item_rewards = true,
	on_show_hatch_effect = true,
	on_show_item_hatch_effect = true,
	on_units_hatched_through_banner = true,
}
local CINEMATIC_ATTEMPTS = 10
local CINEMATIC_RETRY = 1

local Sentinel = {}
local function CinematicStub(...)
	if Sentinel then
		for _, Arg in ipairs({ ... }) do
			if type(Arg) == "function" then
				pcall(Arg)
			end
		end
	end
end
Cinematic.HookedFn[CinematicStub] = true

local function CinematicIsStub(Fn)
	local Ok, First, Second = pcall(debug.getupvalue, Fn, 1)
	return Ok and (First == Sentinel or Second == Sentinel)
end

local IsLClosure = type(islclosure) == "function" and islclosure or function() return true end

local function CinematicTryHook(Fn, Name, Owner)
	if type(Fn) ~= "function" or Cinematic.HookedFn[Fn] or CinematicIsStub(Fn) then
		return
	end
	if not pcall(hookfunction, Fn, CinematicStub) then
		return
	end
	Cinematic.HookedFn[Fn] = true
	Cinematic.HookedName[Name] = true
	Cinematic.Count += 1
	if Owner then
		local Now = rawget(Owner, Name)
		if type(Now) == "function" then
			Cinematic.HookedFn[Now] = true
		end
	end
end

local function CinematicScanOnce()
	if not Config.SkipCutscenes then
		return
	end
	local Ok, Gc = pcall(getgc, true)
	if not (Ok and type(Gc) == "table") then
		return
	end
	for _, Value in pairs(Gc) do
		if type(Value) == "function" and not Cinematic.HookedFn[Value]
			and IsLClosure(Value) then
			local Name
			if type(debug.getinfo) == "function" then
				local Info = debug.getinfo(Value)
				Name = Info and Info.name
			else
				Name = debug.info(Value, "n")
			end
			if Name and CINEMATIC_NAMES[Name] then
				CinematicTryHook(Value, Name)
			end
		elseif type(Value) == "table" then
			for Name in pairs(CINEMATIC_NAMES) do
				local Fn = rawget(Value, Name)
				if type(Fn) == "function" and not Cinematic.HookedFn[Fn]
					and IsLClosure(Fn) then
					CinematicTryHook(Fn, Name, Value)
				end
			end
		end
	end
end

local function CinematicAllHooked()
	for Name in pairs(CINEMATIC_NAMES) do
		if not Cinematic.HookedName[Name] then
			return false
		end
	end
	return true
end

task.spawn(function()
	if not Config.SkipCutscenes or type(getgc) ~= "function" or type(hookfunction) ~= "function" then
		return
	end
	for Attempt = 1, CINEMATIC_ATTEMPTS do
		CinematicScanOnce()
		if CinematicAllHooked() then
			break
		end
		task.wait(CINEMATIC_RETRY)
	end
	local Missing = {}
	for Name in pairs(CINEMATIC_NAMES) do
		if not Cinematic.HookedName[Name] then
			Missing[#Missing + 1] = Name
		end
	end
	LogT("Cinematic", "hooked %d function(s)%s", Cinematic.Count,
		#Missing > 0 and (" | still missing: " .. table.concat(Missing, ", ")) or "")
end)

function Account.AntiAfk()
	local VirtualUser = game:GetService("VirtualUser")
	Player.Idled:Connect(function()
		pcall(function()
			VirtualUser:CaptureController()
			VirtualUser:ClickButton2(Vector2.new())
		end)
	end)
end

local GameSettings = {
	Lobby = {
		{ "hide_other_pets", true },
		{ "quick_summon", true },
	},
	Match = {
		{ "disable_effects", true },
		{ "show_overheads", false },
		{ "disable_auto_open_overhead", true },
		{ "show_all_unit_health", false },
	},
}

local function SettingValue(Name)
	local Folder = Player:FindFirstChild("_settings")
	local Value = Folder and Folder:FindFirstChild(Name)
	if Value and Value:IsA("ValueBase") then
		return Value.Value
	end
	return nil
end

function GameSettings.Ensure(Which)
	local List = GameSettings[Which]
	if type(List) ~= "table" then
		return
	end
	local Ep = Util.Endpoint("toggle_setting")
	if not Ep or not Ep:IsA("RemoteFunction") then
		return
	end
	for _, Entry in ipairs(List) do
		local Name, Want = Entry[1], Entry[2]
		if SettingValue(Name) ~= Want then
			local Ok, Result = Util.Call(5, Ep.InvokeServer, Ep, Name, Want)
			if Ok and Result ~= false then
				LogT("Settings", "%s = %s", Name, tostring(Want))
			else
				LogT("Settings", "%s = %s failed: %s", Name, tostring(Want), tostring(Result))
			end
			task.wait(0.15)
		end
	end
end

local function UiRoots()
	local Roots = { game:GetService("CoreGui") }
	if GetHui then
		pcall(function()
			local Hui = GetHui()
			if Hui then
				Roots[#Roots + 1] = Hui
			end
		end)
	end
	return Roots
end

local function Unselect()
	pcall(function()
		if GuiService.SelectedObject then
			GuiService.SelectedObject = nil
		end
	end)
end

local function ButtonAlive(Button)
	if not Button then
		return false
	end
	local Ok, Alive = pcall(function()
		return Button.Parent ~= nil and Button:IsDescendantOf(game) and Button.Visible
	end)
	return Ok and Alive
end

local function PressButton(Button)
	pcall(function()
		Button.Selectable = true
		if GuiService.SelectedObject ~= Button then
			GuiService.SelectedObject = Button
			task.wait(0.08)
		end
		if GuiService.SelectedObject == Button and ButtonAlive(Button) then
			VirtualInputManager:SendKeyEvent(true, Enum.KeyCode.Return, false, game)
			task.wait(0.04)
			VirtualInputManager:SendKeyEvent(false, Enum.KeyCode.Return, false, game)
		end
	end)
end

local function SpamButton(Button, Verify, Timeout)
	local Deadline = os.clock() + Timeout
	while os.clock() < Deadline do
		if Verify() or not ButtonAlive(Button) then
			break
		end
		PressButton(Button)
		task.wait(0.1)
	end
	Unselect()
	return Verify()
end

local function IsInGroup()
	local Ok, Value = pcall(function()
		return Player:IsInGroup(Config.GroupId)
	end)
	return Ok and Value == true
end

local function FindJoinButton()
	for _, Root in ipairs(UiRoots()) do
		local Ok, Button = pcall(function()
			local Actions = Root.RobloxGui.FocusNavigationCoreScriptsWrapper.Main
				.DialogContentWrapper.Folder.Dialog.DialogInner
				.DialogBody.DialogActions.ActionsContainer
			for _, Child in ipairs(Actions:GetChildren()) do
				if Child:IsA("GuiButton") and Child.Name:sub(1, 2) == "1-" then
					return Child
				end
			end
			return nil
		end)
		if Ok and Button then
			return Button
		end
	end
	return nil
end

local function JoinGroup()
	if IsInGroup() then
		return true
	end
	LogT("Group", "opening join dialog for %s", Config.GroupName)
	task.spawn(function()
		pcall(function()
			GroupService:PromptJoinAsync(Config.GroupId)
		end)
	end)
	local Deadline = os.clock() + 15
	while os.clock() < Deadline do
		if IsInGroup() then
			Unselect()
			return true
		end
		local Button = FindJoinButton()
		if Button then
			SpamButton(Button, IsInGroup, 2)
		else
			task.wait(0.1)
		end
	end
	Unselect()
	return IsInGroup()
end

local function IsFavorited()
	local Ok, Value = pcall(function()
		return AvatarEditorService:GetFavorite(game.PlaceId, Enum.AvatarItemType.Asset)
	end)
	return Ok and Value == true
end

local function FindFavoriteButton()
	for _, Root in ipairs(UiRoots()) do
		local Ok, Button = pcall(function()
			return Root.AvatarEditorPromptsApp.ThemeProvider.PromptFrame.Prompt.AlertContents.Footer.Buttons["2"]
		end)
		if Ok and Button then
			return Button
		end
	end
	return nil
end

local function CompassUnitOwned()
	local Pick = Account.CompassUnit()
	return Pick ~= nil and Account.HasUnit(Pick) == true
end

local function CompassPickSet()
	local Pick = Account.CompassUnit()
	if not Pick then
		return false
	end
	local Saved = Account.Profile()._celestial_compass_pick
	if type(Saved) ~= "string" or Saved == "" then
		return false
	end
	return Saved:lower() == tostring(Pick):lower()
end

local function HasCompassInInventory()
	local P = Account.Profile()
	local Items = type(P.inventory) == "table"
		and type(P.inventory.normal_items) == "table"
		and P.inventory.normal_items or {}
	return (tonumber(Items[Config.CompassId]) or 0) > 0
end

local function SetCodesUiOpen(Open)
	local Gui = PlayerGui:FindFirstChild("Codes")
	if Gui then
		pcall(function()
			Gui.Enabled = Open
		end)
	end
end

local function CloseCodesUi()
	SetCodesUiOpen(false)
end

local function EnsureCompass()
	if CompassUnitOwned() or CompassPickSet() or HasCompassInInventory() then
		return true
	end

	if not IsInGroup() then
		LogT("Group", "not in group - prompting join")
		task.spawn(function()
			pcall(function()
				GroupService:PromptJoinAsync(Config.GroupId)
			end)
		end)
		local Deadline = os.clock() + 12
		while os.clock() < Deadline and not IsInGroup() do
			local Button = FindJoinButton()
			if Button then
				SpamButton(Button, IsInGroup, 2)
			else
				task.wait(0.1)
			end
		end
		Unselect()
	end

	local CodesUi = PlayerGui:WaitForChild("Codes", 10)
	local Window = CodesUi and CodesUi:WaitForChild("Window", 5)
	if not Window then
		return false
	end
	if not CodesUi.Enabled then
		SetCodesUiOpen(true)
	end
	local UiDeadline = os.clock() + 5
	while not CodesUi.Enabled and os.clock() < UiDeadline do
		task.wait(0.1)
	end

	local EnterBox = Window.Enter:FindFirstChild("Type")
	if not EnterBox then
		return false
	end
	EnterBox.Text = Config.FavoriteCode
	task.wait(0.1)

	local YesButton = Window.ButtonHolder and Window.ButtonHolder:FindFirstChild("Yes")
	local SubmitDeadline = os.clock() + 8
	while os.clock() < SubmitDeadline do
		if HasCompassInInventory() or FindJoinButton() or FindFavoriteButton() then
			break
		end
		if YesButton and ButtonAlive(YesButton) then
			PressButton(YesButton)
		else
			break
		end
		task.wait(0.2)
	end
	Unselect()

	local PROMPT_PRESS_INTERVAL = 0.8
	local LastPromptPress = 0
	local PromptDeadline = os.clock() + 20
	while os.clock() < PromptDeadline do
		if HasCompassInInventory() then
			CloseCodesUi()
			return true
		end
		if os.clock() - LastPromptPress >= PROMPT_PRESS_INTERVAL then
			local JoinBtn = FindJoinButton()
			if JoinBtn then
				LogT("Group", "group join prompt popped - pressing join")
				LastPromptPress = os.clock()
				PressButton(JoinBtn)
			else
				local FavBtn = FindFavoriteButton()
				if FavBtn then
					LogT("Group", "favorite prompt popped - pressing Yes")
					LastPromptPress = os.clock()
					PressButton(FavBtn)
				end
			end
		end
		task.wait(0.2)
	end

	CloseCodesUi()
	return HasCompassInInventory()
end

local function GroupAndFavorite()
	if not Config.JoinGroup or CompassUnitOwned() or CompassPickSet() then
		return
	end
	EnsureCompass()
end

local Lobby = {}
local Match = {}

Lobby.LastJoinAttempt = 0

local function RedeemedSet()
	local Set = {}
	local function Add(Code)
		if Code ~= nil then
			Set[tostring(Code):upper()] = true
		end
	end
	local Raw = Account.Profile().redeemed_codes
	if type(Raw) == "table" then
		for Code, Value in pairs(Raw) do
			if type(Value) == "string" then
				Add(Value)
			elseif Value then
				Add(Code)
			end
		end
	end
	return Set
end

local function WaitForRedeemed(Code, Timeout)
	local Deadline = os.clock() + Timeout
	repeat
		if RedeemedSet()[Code] then
			return true
		end
		task.wait(0.2)
	until os.clock() >= Deadline
	return false
end

local function RewardFingerprint()
	local P = Account.Profile()
	local Inv = type(P.inventory) == "table" and P.inventory or {}
	local Items = type(Inv.normal_items) == "table" and Inv.normal_items or {}
	local function Flat(Table)
		local Keys = {}
		for Key in pairs(type(Table) == "table" and Table or {}) do
			Keys[#Keys + 1] = tostring(Key)
		end
		table.sort(Keys)
		local Parts = {}
		for _, Key in ipairs(Keys) do
			local Value = Table[Key]
			Parts[#Parts + 1] = Key .. "=" .. (type(Value) == "table" and "{}" or tostring(Value))
		end
		return table.concat(Parts, ",")
	end
	local Stats = Player:FindFirstChild("_stats")
	local function Stat(Name)
		local Value = Stats and Stats:FindFirstChild(Name)
		return Value and Value:IsA("ValueBase") and tonumber(Value.Value) or 0
	end
	return table.concat({
		"g:" .. tostring(Stat("gem_amount")) .. "/" .. tostring(tonumber(P.gem_amount) or 0),
		"m:" .. tostring(Stat("resource")) .. "/" .. tostring(tonumber(P.gold_amount) or 0),
		"t:" .. tostring(tonumber(P.trait_reroll_tokens) or 0),
		"i:" .. Flat(Items),
		"r:" .. Flat(P.resources),
		"b:" .. Flat(P.bought_items),
	}, "|")
end

function Lobby.RedeemCodes()
	if not Config.RedeemCodes then
		return
	end
	local Level = Account.Level()
	local Seen = {}
	local Now, Locked, Pending = 0, 0, 0
	local SocialCode = tostring(Config.FavoriteCode):upper()
	for _, Entry in ipairs(Config.Codes) do
		local Code = tostring(type(Entry) == "table" and Entry[1] or Entry):upper()
		if Code == SocialCode then
			continue
		end
		if not Seen[Code] then
			Seen[Code] = true
			if CodeRewarded[Code] or RedeemedSet()[Code] then
				continue
			end
			local MinLevel = type(Entry) == "table" and tonumber(Entry[2]) or nil
			if MinLevel and Level < MinLevel then
				Locked = Locked + 1
			else
				local Ok, Reply = Util.Call(10, InvokeServer, "redeem_code", Code)
				if not Ok then
					Log("code %s: request failed (%s)", Code, tostring(Reply))
					Pending += 1
				elseif tostring(Reply):lower() == "needs_social" then
					local BeforeReward = RewardFingerprint()
					local Ok2, Reply2 = Util.Call(10, InvokeServer, "redeem_code", Code, true)
					if not Ok2 then
						Log("code %s: social redeem failed (%s)", Code, tostring(Reply2))
						Pending += 1
					else
						local Granted = false
						local Deadline = os.clock() + 3
						repeat
							task.wait(0.2)
							Granted = RewardFingerprint() ~= BeforeReward
						until Granted or os.clock() >= Deadline
						if Granted then
							MarkCodeRewarded(Code)
							Now += 1
							Log("code %s: redeemed (social, reward applied)", Code)
							if ForceUICodeRefresh then
								pcall(ForceUICodeRefresh)
							end
						else
							Pending += 1
							Log("code %s: social redeem gave no reward - will retry next lobby visit", Code)
						end
					end
				else
					if WaitForRedeemed(Code, 3) then
						Now += 1
						Log("code %s redeemed", Code)
						if ForceUICodeRefresh then
							pcall(ForceUICodeRefresh)
						end
					else
						Pending += 1
						Log("code %s: %s - not confirmed in profile, will retry",
							Code, tostring(Reply))
					end
				end
				task.wait(0.3)
			end
		end
	end
	if Now > 0 or Locked > 0 or Pending > 0 then
		LogT("Codes", "%d redeemed, %d waiting for a higher level, %d pending (level %d)",
			Now, Locked, Pending, Level)
	end
end

function Lobby.ClaimDaily()
	local Profile = Account.Profile()
	local Wait = tonumber(GameplaySettings.DAILY_REWARD_WAIT) or 82800
	local Last = tonumber(Profile.last_daily_reward_claimed_time) or 0
	local Gui = PlayerGui:FindFirstChild("DailyRewards")
	local Popup = false
	if Gui then
		if Gui:IsA("ScreenGui") then
			Popup = Gui.Enabled == true
		else
			Popup = Gui.Visible == true
		end
	end
	if os.time() - Last < Wait and not Popup then
		return
	end
	Util.Invoke("claim_daily_reward")
	if Util.Changed(function()
		return tonumber(Account.Profile().last_daily_reward_claimed_time) or 0
	end, Last, 3) then
		Log("daily login claimed (streak %s)", tostring(Account.Profile().days_streak))
	end
end

function Lobby.ClaimLevels()
	local Level = Account.Level()
	local Claimed = Account.Profile().level_rewards_claimed or {}
	local Pending = {}
	for _, Def in pairs(PlayerLevelRewards) do
		local Lv = type(Def) == "table" and tonumber(Def.level)
		if Lv and Lv <= Level and Claimed[Lv] == nil and Claimed[tostring(Lv)] == nil then
			Pending[#Pending + 1] = Lv
		end
	end
	if #Pending == 0 then
		return
	end
	table.sort(Pending)
	Log("level rewards: claiming %s", table.concat(Pending, ", "))
	for _, Lv in ipairs(Pending) do
		Util.Call(3, InvokeServer, "claim_player_level_rewards", tostring(Lv))
		task.wait(0.15)
	end
end

local function QuestData()
	local Session = EndpointsClient.session
	local Handler = Session and Session.quest_handler
	local Live = Handler and Handler.quest_profile_data
	if type(Live) == "table" then
		return Live
	end
	local Mirrored = Account.Profile().quest_handler
	if type(Mirrored) == "table" then
		if type(Mirrored.quest_profile_data) == "table" then
			return Mirrored.quest_profile_data
		end
		if type(Mirrored.quests) == "table" then
			return Mirrored
		end
	end
	return nil
end

local function QuestId(Uuid, Quest)
	local Info = Quest.quest_info or {}
	return tostring(Info.id or tostring(Uuid):gsub("[{}]", ""))
end

function Lobby.ClaimMissions()
	local Ok, List = Util.Call(10, InvokeServer, "request_current_dailymissions")
	local Ids = {}
	if Ok and type(List) == "table" then
		for _, Value in pairs(List) do
			if type(Value) == "string" then
				Ids[#Ids + 1] = Value
			end
		end
	end
	if #Ids == 0 then
		return
	end

	local Data = QuestData()
	local Quests = Data and Data.quests or {}
	local Ledger = (Account.Profile().dailymissions_data or {}).claimed_missions or {}
	local ById = {}
	for Uuid, Quest in pairs(Quests) do
		if type(Quest) == "table" then
			local Id = QuestId(Uuid, Quest)
			ById[Id] = Quest
			ById[Id:gsub("__quest$", "")] = Quest
		end
	end

	local Claimed, Started = 0, 0
	for _, MissionId in ipairs(Ids) do
		local Quest = ById[MissionId]
		if Quest then
			local Need = tonumber((Quest.quest_info or {}).quest_class and (Quest.quest_info.quest_class.amount))
			local Have = tonumber((Quest.quest_progress or {}).amount) or 0
			if Need == nil or Have >= Need then
				Util.Call(10, InvokeServer, "request_claim_dailymission", MissionId)
				Claimed += 1
				task.wait(0.15)
			end
		elseif not Ledger[MissionId] and Config.AcceptMissions then
			Util.Call(10, InvokeServer, "request_claim_dailymission", MissionId)
			Started += 1
			task.wait(0.15)
		end
	end
	if Claimed + Started > 0 then
		Log("daily missions: %d claimed, %d started", Claimed, Started)
	end
end

function Lobby.ClaimQuests()
	local Data = QuestData()
	if not Data then
		return
	end
	local Quests = Data.quests or {}
	local Done = Data.unique_quests_completed or {}

	local DailyOpen = false
	for _, Quest in pairs(Quests) do
		if type(Quest) == "table" and Quest.quest_type == "daily" then
			local Need = tonumber((Quest.quest_info or {}).quest_class and Quest.quest_info.quest_class.amount)
			local Have = tonumber((Quest.quest_progress or {}).amount) or 0
			if Need and Have < Need then
				DailyOpen = true
				break
			end
		end
	end

	local Redeemed = 0
	for Uuid, Quest in pairs(Quests) do
		if type(Quest) == "table" then
			local Info = Quest.quest_info or {}
			local Bare = type(Uuid) == "string" and Uuid:gsub("[{}]", "") or Uuid
			local Id = type(Info.id) == "string" and Info.id or nil
			local Already = Done[Uuid] or Done[Bare] or (Id and Done[Id])
			if not Already and not Info.block_button_completion then
				local Class = Info.quest_class or {}
				local Need = tonumber(Class.amount)
				local Have = tonumber((Quest.quest_progress or {}).amount) or 0
				local IsMeta = Class.class == "daily_complete" or (Id and Id:find("daily_complete", 1, true))
				local Ready = Need ~= nil and Have >= Need or (Need == nil and not (IsMeta and DailyOpen))
				local Target = Quest.uuid or Uuid
				if Ready and type(Target) == "string" then
					Util.Call(10, InvokeServer, "redeem_quest", Target)
					Redeemed += 1
					task.wait(0.15)
				end
			end
		end
	end
	if Redeemed > 0 then
		Log("quests: %d redeemed", Redeemed)
	end
end

function Lobby.ClaimChristmasCalendar()
	local Cal = SafeLoad("load_data", "HolidayRewards")
	if type(Cal) ~= "table" then
		return
	end
	local StartT = tonumber(Cal._start)
	local EndT = tonumber(Cal._end)
	local PlaySeconds = tonumber(Cal._play_seconds) or 3600
	local LevelReq = tonumber(Cal._player_level_requirement) or 10
	local CalendarId = tostring(Cal._login_calendar_id or "holiday2026")
	if not (StartT and EndT and type(Cal.rewards) == "table") then
		return
	end
	local Now = workspace:GetServerTimeNow()
	if Now < StartT or Now >= EndT then
		return
	end
	if Account.Level() < LevelReq then
		return
	end
	local function State()
		local Lc = (Account.Profile().login_calendar or {})[CalendarId]
		if type(Lc) ~= "table" then
			return nil
		end
		local Play = Lc.play or {}
		return {
			Day = math.floor((workspace:GetServerTimeNow() - StartT) / 86400) + 1,
			Seconds = tonumber(Play.s) or 0,
			Claimed = Lc.days_claimed or {},
			Count = Util.Count(Lc.days_claimed or {}),
		}
	end
	local S = State()
	if not S then
		return
	end
	local Day = S.Day
	if not (Cal.rewards[Day] or Cal.rewards[tostring(Day)]) then
		return
	end
	if S.Claimed[Day] or S.Claimed[tostring(Day)] then
		return
	end
	if S.Seconds < PlaySeconds then
		return
	end
	LogT("Calendar", "christmas day %d claimable - invoking", Day)
	Util.Invoke("claim_christmas_calendar_reward")
	if Util.Changed(function()
		local Fresh = State()
		return Fresh and Fresh.Count or 0
	end, S.Count, 3) then
		Log("christmas calendar day %d claimed", Day)
	end
end

function Lobby.ClaimBattlepass()
	local Defs = SafeLoad("load_data", "BattlePass")
	local Data = Account.Profile().battlepass_data
	if type(Defs) ~= "table" or type(Data) ~= "table" then
		return
	end
	local Track = GameplaySettings.CURRENT_BATTLEPASS
	if type(Track) ~= "string" or Track == "" then
		return
	end
	local Def, Info = Defs[Track], Data[Track]
	if type(Def) ~= "table" or type(Info) ~= "table" then
		return
	end
	local Xp = tonumber(Info.xp) or 0
	local Claimed = Info.claimed_tiers or {}
	local Normal = type(Claimed.normal) == "table" and Claimed.normal or {}
	local Premium = type(Claimed.premium) == "table" and Claimed.premium or {}
	local HasPremium = Info.has_premium == true
	local Tiers = {}
	for Key, TierDef in pairs(Def.tiers or {}) do
		local Tier = tonumber(Key) or tonumber(TierDef.tier) or tonumber(TierDef.level)
		local Required = tonumber(TierDef.xp_required)
		if Tier and Required and Xp >= Required then
			local NormalOpen = TierDef.normal_reward ~= nil and not Normal[tostring(Tier)] and not Normal[Tier]
			local PremiumOpen = HasPremium and TierDef.premium_reward ~= nil
				and not Premium[tostring(Tier)] and not Premium[Tier]
			if NormalOpen or PremiumOpen then
				Tiers[#Tiers + 1] = Tier
			end
		end
	end
	table.sort(Tiers)
	local Total = 0
	for _, Tier in ipairs(Tiers) do
		Util.Call(10, InvokeServer, "claim_battlepass_rewards", Track, Tier)
		task.wait(0.2)
		Total += 1
	end
	if Total > 0 then
		Log("battlepass %s: %d tier(s) claimed", Track, Total)
	end
end

function Lobby.Claims()
	if not Config.Claims then
		return
	end
	for _, Step in ipairs(
		{ Lobby.ClaimDaily, Lobby.ClaimMissions, Lobby.ClaimLevels, Lobby.ClaimQuests, Lobby.ClaimChristmasCalendar, Lobby.ClaimBattlepass }
	) do
		local Ok, Err = pcall(Step)
		if not Ok then
			Log("claim error: %s", tostring(Err))
		end
	end
end

local TraitCatalog
local function TraitLookup()
	if not TraitCatalog then
		TraitCatalog = {}
		local Data = SafeLoad("load_data", "Traits")
		local Info = type(Data) == "table" and Data.info or nil
		if type(Info) == "table" then
			for Key, Entry in pairs(Info) do
				if type(Entry) == "table" then
					local Id = tostring(Entry.id or Key):lower()
					local Name = tostring(Entry.name or Key)
					TraitCatalog[Id] = Name
					TraitCatalog[Name:lower()] = Name
				end
			end
		end
	end
	local Catalog = TraitCatalog
	if next(Catalog) == nil then
		TraitCatalog = nil
	end
	return Catalog
end

local function NormTrait(Value)
	local Text = tostring(Value or ""):lower()
	Text = Text:gsub("^%s+", "")
	Text = Text:gsub("%s+$", "")
	return Text
end

local function UnitTraitList(Unit)
	local Out = {}
	if type(Unit) ~= "table" or type(Unit.traits) ~= "table" then
		return Out
	end
	for Key, Entry in pairs(Unit.traits) do
		if type(Entry) == "table" then
			Out[#Out + 1] = {
				id = NormTrait(Entry.trait or Entry.id or Key),
				tier = tostring(Entry.tier or ""),
			}
		elseif type(Key) == "string" then
			Out[#Out + 1] = { id = NormTrait(Key), tier = "" }
		elseif type(Entry) == "string" then
			Out[#Out + 1] = { id = NormTrait(Entry), tier = "" }
		end
	end
	table.sort(Out, function(A, B)
		if A.id ~= B.id then
			return A.id < B.id
		end
		return A.tier < B.tier
	end)
	return Out
end

local function TraitSignature(List)
	local Parts = {}
	for _, Trait in ipairs(List) do
		Parts[#Parts + 1] = Trait.id .. ":" .. Trait.tier
	end
	return table.concat(Parts, ",")
end

local function TraitLabels(List)
	local Lookup = TraitLookup()
	local Out = {}
	for _, Trait in ipairs(List) do
		Out[#Out + 1] = (Lookup[Trait.id] or Trait.id)
			.. (Trait.tier ~= "" and (" T" .. Trait.tier) or "")
	end
	table.sort(Out)
	return Out
end

Webhook.Icons = {
	Compass = 137369120766463,
	Gems = 71405874061254,
	Rerolls = 99186363801156,
	Remnants = 137988080790367,
	Unique = 106165041836099,
}

function Webhook.Icon(AssetId)
	return ("https://www.roblox.com/asset-thumbnail/image?assetId=%d&width=100&height=100&format=png")
		:format(AssetId)
end

function Webhook.Number(Value)
	local Text = tostring(math.floor(tonumber(Value) or 0))
	local Out = Text:reverse():gsub("(%d%d%d)", "%1,"):reverse()
	return (Out:gsub("^,", ""))
end

function Webhook.Url()
	local Url = Config.Webhook
	if type(Url) ~= "string" or Url == "" then
		return nil
	end
	return Url
end

function Webhook.EventEntry(Name)
	local Events = Config.WebhookEvents
	if type(Events) ~= "table" then
		return nil
	end
	return Events[Name]
end

function Webhook.EventEnabled(Name)
	local Entry = Webhook.EventEntry(Name)
	if type(Entry) == "table" then
		return Entry.enabled ~= false
	end
	if Entry == nil then
		return true
	end
	return Entry == true
end

function Webhook.EventPing(Name)
	local Entry = Webhook.EventEntry(Name)
	if type(Entry) == "table" and Entry.ping ~= nil then
		return Entry.ping == true
	end
	if Name == "Unique" then
		return true
	end
	return Config.WebhookPingAll == true
end

function Webhook.PingId()
	local Ping = Config.WebhookPing
	if Ping == nil then
		return nil
	end
	Ping = tostring(Ping)
	if Ping == "" then
		return nil
	end
	return Ping
end

function Webhook.Post(Url, Body)
	local Helpers = {
		{ "request", type(request) == "function" and request or nil },
		{ "syn.request", type(syn) == "table" and type(syn.request) == "function" and syn.request or nil },
		{ "http_request", type(http_request) == "function" and http_request or nil },
	}
	for _, Entry in ipairs(Helpers) do
		if Entry[2] then
			local OkReq, Resp = pcall(Entry[2], {
				Url = Url,
				Method = "POST",
				Headers = { ["Content-Type"] = "application/json" },
				Body = Body,
			})
			local Status = OkReq and type(Resp) == "table" and tonumber(Resp.StatusCode) or nil
			if OkReq and (not Status or (Status >= 200 and Status < 300)) then
				return true, Entry[1]
			end
			if Status == 429 then
				local Headers = type(Resp.Headers) == "table" and Resp.Headers or {}
				local After = tonumber(Headers["Retry-After"] or Headers["retry-after"])
				return false, "rate limited", After or 5, false
			end
			if Status and Status >= 400 and Status < 500 then
				return false, "HTTP " .. Status, nil, true
			end
		end
	end
	local OkPost = pcall(function()
		HttpService:PostAsync(Url, Body, Enum.HttpContentType.ApplicationJson, false)
	end)
	if OkPost then
		return true, "HttpService"
	end
	return false, "no response", nil, false
end

Webhook.Queue = {}
Webhook.Working = false

function Webhook.Send(Payload)
	local Url = Webhook.Url()
	if not Url then
		return false
	end
	local OkBody, Body = pcall(function()
		return HttpService:JSONEncode(Payload)
	end)
	if not OkBody then
		LogT("Webhook", "encode failed: %s", tostring(Body))
		return false
	end
	local Queue = Webhook.Queue
	Queue[#Queue + 1] = { Url = Url, Body = Body }
	if not Webhook.Working then
		Webhook.Working = true
		task.spawn(function()
			while #Queue > 0 do
				local Item = table.remove(Queue, 1)
				for Try = 1, 5 do
					local Posted, Info, After, Permanent = Webhook.Post(Item.Url, Item.Body)
					if Posted then
						LogT("Webhook", "sent via %s", tostring(Info))
						break
					end
					if Permanent or Try == 5 then
						LogT("Webhook", "send failed (%s) - check the URL and the executor's HTTP access",
							tostring(Info))
						break
					end
					LogT("Webhook", "send failed (%s) - retrying", tostring(Info))
					task.wait(math.clamp(After or 2 ^ Try, 1, 60))
				end
				task.wait(0.6)
			end
			Webhook.Working = false
		end)
	end
	return true
end

function Webhook.BaseFields()
	local Prof = Account.Profile()
	local Items = (type(Prof.inventory) == "table"
		and type(Prof.inventory.normal_items) == "table"
		and Prof.inventory.normal_items) or {}
	local Stats = {
		("Gems: %s"):format(Webhook.Number(Account.Gems())),
		("Gold: %s"):format(Webhook.Number(Prof.gold_amount)),
		("Reroll Tokens: %s"):format(Webhook.Number(Prof.trait_reroll_tokens)),
		("Star Remnants: %s"):format(Webhook.Number(Items.star_remnant)),
		("Limited Remnants: %s"):format(Webhook.Number(Items.star_remnant_limited)),
	}
	return {
		{ name = "User", value = ("||%s||"):format(Player.Name), inline = false },
		{ name = "Level", value = ("`Lv %d · %s XP`"):format(
			Account.Level(), Webhook.Number(Account.Xp() or Prof.player_xp)), inline = false },
		{ name = "Player Stats", value = ("```\n%s\n```"):format(table.concat(Stats, "\n")), inline = true },
	}
end

function Webhook.Embed(EventName, Title, Color, ExtraFields, Options)
	if not Webhook.Url() then
		return
	end
	if not Webhook.EventEnabled(EventName) then
		return
	end
	Options = Options or {}
	local Fields = Webhook.BaseFields()
	for _, Field in ipairs(ExtraFields or {}) do
		Fields[#Fields + 1] = Field
	end
	local Embed = {
		title = Title,
		author = { name = "Anime Adventures" },
		color = Color,
		thumbnail = { url = Webhook.Icon(Webhook.Icons.Compass) },
		fields = Fields,
		footer = { text = "AA Kaitun · " .. os.date("%Y-%m-%d %H:%M:%S") },
	}
	if Options.Image then
		Embed.image = { url = Options.Image }
	end
	local Mention = ""
	if Options.Ping and Webhook.EventPing(EventName) then
		local Ping = Webhook.PingId()
		if Ping then
			Mention = ("<@%s>"):format(Ping)
		end
	end
	Webhook.Send({ content = Mention ~= "" and Mention or nil, embeds = { Embed } })
end

function Webhook.TraitLines(TraitCounts)
	local List = {}
	for Label, Count in pairs(type(TraitCounts) == "table" and TraitCounts or {}) do
		List[#List + 1] = { label = Label, count = Count }
	end
	table.sort(List, function(A, B)
		if A.count ~= B.count then
			return A.count > B.count
		end
		return A.label < B.label
	end)
	local Lines = {}
	for _, Entry in ipairs(List) do
		Lines[#Lines + 1] = ("%dx %s"):format(Entry.count, Entry.label)
	end
	return Lines
end

function Webhook.RolledFields(Fields, TraitCounts)
	local Lines = Webhook.TraitLines(TraitCounts)
	local Chunk, Used, Total, Dropped = {}, 0, 0, 0
	local RolledCount = 0
	local function FlushChunk()
		if #Chunk == 0 then
			return
		end
		RolledCount += 1
		Fields[#Fields + 1] = {
			name = RolledCount == 1 and "Rolled" or ("Rolled %d"):format(RolledCount),
			value = ("```\n%s\n```"):format(table.concat(Chunk, "\n")),
			inline = false,
		}
		Total += Used
		Chunk, Used = {}, 0
	end
	for _, Line in ipairs(Lines) do
		if Total + Used + #Line + 1 > 5500 then
			Dropped += 1
		else
			if Used + #Line + 1 > 1000 then
				FlushChunk()
			end
			Chunk[#Chunk + 1] = Line
			Used += #Line + 1
		end
	end
	FlushChunk()
	if #Lines == 0 then
		Fields[#Fields + 1] = { name = "Rolled", value = "```\nnone\n```", inline = false }
	elseif Dropped > 0 then
		Fields[#Fields + 1] = {
			name = "Rolled (truncated)",
			value = ("+%d more result(s) (Discord limit)"):format(Dropped),
			inline = false,
		}
	end
end

function Webhook.Trait(UnitId, Hit, Rolls, TraitCounts)
	local TraitId = NormTrait(Hit and Hit.id or "unique")
	local IsUnique = TraitId == "unique"
	local Lookup = TraitLookup()
	local TraitName = Lookup[TraitId] or TraitId
	local Title = IsUnique and "**GOT UNIQUE**" or ("**GOT %s**"):format(tostring(TraitName):upper())
	local Color = IsUnique and 0x2ECC71 or 0xF1C40F
	local Fields = {
		{
			name = "Trait Result",
			value = ("```\n%s\n```"):format(table.concat({
				("Unit: %s"):format(Account.UnitName(UnitId)),
				("Rolls: %d"):format(Rolls),
				("Trait: %s"):format(TraitName),
			}, "\n")),
			inline = true,
		},
	}
	Webhook.RolledFields(Fields, TraitCounts)
	Webhook.Embed(IsUnique and "Unique" or "DesiredTrait", Title, Color, Fields, {
		Ping = true,
		Image = IsUnique and Webhook.Icon(Webhook.Icons.Unique) or nil,
	})
end

function Webhook.TraitFail(UnitId, Rolls, TraitCounts)
	local Lookup = TraitLookup()
	local Wanted = {}
	local HasCustom = false
	for _, Name in ipairs(Config.TraitKeep or {}) do
		local Id = (tostring(Name or ""):lower():gsub("^%s+", ""):gsub("%s+$", ""))
		if Id ~= "" then
			if Id ~= "unique" then
				HasCustom = true
			end
			Wanted[#Wanted + 1] = Lookup[Id] or Id
		end
	end
	if #Wanted == 0 then
		Wanted[1] = "Unique"
	end
	local Title = HasCustom and "**NO DESIRED TRAIT**" or "**NO UNIQUE**"
	local Fields = {
		{
			name = "Trait Result",
			value = ("```\n%s\n```"):format(table.concat({
				("Unit: %s"):format(Account.UnitName(UnitId)),
				("Rolls: %d"):format(tonumber(Rolls) or 0),
				("Wanted: %s"):format(table.concat(Wanted, ", ")),
			}, "\n")),
			inline = true,
		},
	}
	Webhook.RolledFields(Fields, TraitCounts)
	Webhook.Embed("FailedTrait", Title, 0xE74C3C, Fields, { Ping = true })
end

local function KeptTrait(List)
	local Keep = { unique = true }
	for _, Name in ipairs(Config.TraitKeep or {}) do
		Keep[NormTrait(Name)] = true
	end
	local Lookup = TraitLookup()
	for _, Trait in ipairs(List) do
		if Keep[Trait.id] or Keep[NormTrait(Lookup[Trait.id])] then
			return Trait
		end
	end
	return nil
end

local function TraitCopy(UnitId, Uuid)
	local Owned = Account.Collection().owned_units or {}
	if Uuid then
		local Unit = Owned[Uuid]
		return type(Unit) == "table" and { Uuid = Uuid, Unit = Unit } or nil
	end
	local Best
	for Key, Unit in pairs(Owned) do
		if type(Unit) == "table" and NormTrait(Unit.unit_id) == NormTrait(UnitId) then
			local Copy = {
				Uuid = tostring(Key),
				Unit = Unit,
				Kept = KeptTrait(UnitTraitList(Unit)) ~= nil,
				Xp = tonumber(Unit.xp) or 0,
			}
			local Better = not Best
			if Best then
				if Copy.Kept ~= Best.Kept then
					Better = Copy.Kept
				elseif Copy.Xp ~= Best.Xp then
					Better = Copy.Xp > Best.Xp
				else
					Better = Copy.Uuid < Best.Uuid
				end
			end
			if Better then
				Best = Copy
			end
		end
	end
	return Best
end

function UI.KeptTrait(UnitId)
	UnitId = Account.UnitId(UnitId)
	local TraitId = nil
	local Copy = TraitCopy(UnitId)
	if Copy then
		local Hit = KeptTrait(UnitTraitList(Copy.Unit))
		TraitId = Hit and Hit.id
	else
		local Saved = State.TraitRoll and State.TraitRoll[UnitId]
		if Saved and Saved.doneAt then
			TraitId = Saved.keptId or (Saved.gotUnique and "unique") or nil
		end
	end
	if not TraitId then
		return nil
	end
	return { id = TraitId, label = TraitLookup()[TraitId] or TraitId }
end

local function TraitResources()
	local P = Account.Profile()
	local Items = type(P.inventory) == "table"
		and type(P.inventory.normal_items) == "table"
		and P.inventory.normal_items or {}
	return {
		token = tonumber(P.trait_reroll_tokens) or 0,
		star_remnant = tonumber(Items.star_remnant) or 0,
		star_remnant_limited = tonumber(Items.star_remnant_limited) or 0,
	}
end

local function NormalizeTraitSource(Source)
	local S = tostring(Source or ""):lower()
	if S == "remnant" then
		return "star_remnant"
	elseif S == "remnant_ltd" or S == "limited" then
		return "star_remnant_limited"
	elseif S == "tokens" then
		return "token"
	end
	return S
end

local function RemnantCost(UnitId)
	local Def = type(Units[UnitId]) == "table" and Units[UnitId] or {}
	local Rarity = tostring(Def.rarity or ""):lower()
	if Rarity == "mythic" or Rarity == "mythical" or Rarity == "secret" then
		return 5
	end
	return 1
end

local function TraitRerollCost(Source, UnitId)
	if Source == "star_remnant" or Source == "star_remnant_limited" then
		return RemnantCost(UnitId)
	end
	return 1
end

local function NextTraitSource(Res, Exhausted, UnitId)
	for _, Raw in ipairs(Config.TraitSources or {}) do
		local Source = NormalizeTraitSource(Raw)
		local Cost = TraitRerollCost(Source, UnitId)
		if not (Exhausted and Exhausted[Source])
			and (tonumber(Res[Source]) or 0) - Cost >= Config.TraitMinResources then
			return Source
		end
	end
	return nil
end

local function SpendTraitReroll(Source, Uuid)
	if Source == "star_remnant" then
		return Util.Call(10, InvokeServer, "use_item", "star_remnant", { unit_uuid = Uuid })
	elseif Source == "star_remnant_limited" then
		return Util.Call(10, InvokeServer, "use_item", "star_remnant_limited", { unit_uuid = Uuid })
	end
	return Util.Call(10, InvokeServer, "request_token_trait_reroll", Uuid)
end

function Lobby.AutoRollTraits(UnitId)
	if not AutoTraitEnabled() or not UnitId then
		return
	end
	UnitId = Account.UnitId(UnitId)
	State.TraitRoll = State.TraitRoll or {}
	local Saved = State.TraitRoll[UnitId]
	if Saved and Saved.doneAt then
		return
	end
	local Copy = TraitCopy(UnitId)
	if not Copy then
		Account.WaitCollection(12)
		Copy = TraitCopy(UnitId)
	end
	if not Copy then
		LogT("Trait", "%s not in collection yet - skipping roll", Account.UnitName(UnitId))
		return
	end
	local Uuid = Copy.Uuid

	local TraitCounts, LastCountedRoll = {}, -1
	if Saved and type(Saved.traitCounts) == "table" then
		for Key, Count in pairs(Saved.traitCounts) do
			TraitCounts[Key] = Count
		end
	end
	local function NoteTraits(RollNumber, List)
		if RollNumber <= 0 or RollNumber == LastCountedRoll then
			return
		end
		LastCountedRoll = RollNumber
		local Labels = TraitLabels(List)
		local Key = #Labels > 0 and table.concat(Labels, ", ") or "none"
		TraitCounts[Key] = (TraitCounts[Key] or 0) + 1
	end

	local Current = UnitTraitList(Copy.Unit)
	local Hit = KeptTrait(Current)
	if Hit then
		State.TraitRoll[UnitId] = {
			doneAt = os.time(), gotUnique = Hit.id == "unique", keptId = Hit.id,
			traits = TraitLabels(Current), rolls = 0,
		}
		SaveState()
		Log("%s already has %s - skipping trait rolls", Account.UnitName(UnitId), Hit.id)
		return
	end

	local Exhausted = {}
	if not NextTraitSource(TraitResources(), Exhausted, UnitId) then
		Log("no trait reroll resources for %s - will retry next lobby visit", Account.UnitName(UnitId))
		return
	end

	local Rolls, GotUnique = 0, false
	while true do
		Copy = TraitCopy(UnitId, Uuid) or Copy
		Current = UnitTraitList(Copy.Unit)
		Hit = KeptTrait(Current)
		if Hit then
			GotUnique = Hit.id == "unique"
			break
		end

		local Res = TraitResources()
		local Source = NextTraitSource(Res, Exhausted, UnitId)
		if not Source or Util.Stopping() then
			break
		end

		local Cost = TraitRerollCost(Source, UnitId)
		local BeforeSig = TraitSignature(Current)
		local BeforeLeft = tonumber(Res[Source]) or 0
		local Ok, Result = SpendTraitReroll(Source, Uuid)
		local Landed = Ok and Result ~= false
		if Landed then
			local Changed = false
			local SpentAt
			local Deadline = os.clock() + Config.TraitChangeTimeout
			repeat
				task.wait(0.1)
				local Fresh = TraitCopy(UnitId, Uuid)
				local NowRes = TraitResources()
				if Fresh and TraitSignature(UnitTraitList(Fresh.Unit)) ~= BeforeSig then
					Changed = true
				elseif (tonumber(NowRes[Source]) or 0) <= BeforeLeft - Cost then
					SpentAt = SpentAt or os.clock()
					Changed = os.clock() - SpentAt >= 1
				end
			until Changed or os.clock() >= Deadline
			Landed = Changed or SpentAt ~= nil
		end
		if not Landed then
			Exhausted[Source] = true
			Log("trait reroll via %s did not land (%d left, needs %d) - trying next source",
				Source, BeforeLeft, Cost)
			continue
		end

		Rolls += 1
		Copy = TraitCopy(UnitId, Uuid) or Copy
		Current = UnitTraitList(Copy.Unit)
		NoteTraits(Rolls, Current)
		Hit = KeptTrait(Current)
		if Hit then
			GotUnique = Hit.id == "unique"
			break
		end
		task.wait(Config.TraitRollDelay)
	end

	Copy = TraitCopy(UnitId, Uuid) or Copy
	Current = UnitTraitList(Copy.Unit)
	Hit = KeptTrait(Current)
	NoteTraits(Rolls, Current)
	GotUnique = Hit and Hit.id == "unique" or false
	local Record = {
		gotUnique = GotUnique,
		traits = TraitLabels(UnitTraitList(Copy.Unit)),
		rolls = Rolls,
		traitCounts = TraitCounts,
	}
	if Hit then
		Record.doneAt = os.time()
		Record.keptId = Hit.id
	end
	State.TraitRoll[UnitId] = Record
	SaveState()
	if Hit then
		local Key = (Hit.id == "unique" and "unique:" or "trait:") .. tostring(UnitId) .. ":" .. tostring(Hit.id)
		if Webhook.ShouldSend(Key) then
			Webhook.Trait(UnitId, Hit, Rolls, TraitCounts)
			Webhook.Commit(Key)
		end
	end
	Log("traits for %s: %s (%d roll(s), unique=%s%s)", Account.UnitName(UnitId),
		table.concat(Record.traits, ", "), Rolls, tostring(GotUnique),
		Hit and "" or " - will retry next lobby visit")
	if not Hit and Rolls > 0 then
		Webhook.TraitFail(UnitId, Rolls, TraitCounts)
	end
	Lobby.EquipTeam()
end


local LEVEL_DAMAGE_GROWTH = 1.0226738909276452

local function LevelFromXp(Xp)
	Xp = tonumber(Xp) or 0
	if Xp <= 0 then
		return 1
	end
	local function Try(Service)
		if Service and type(Service.calculate_level) == "function" then
			local Ok, Level = pcall(Service.calculate_level, nil, Xp)
			if Ok and tonumber(Level) then
				return math.max(1, math.floor(tonumber(Level)))
			end
		end
		return nil
	end
	local Level = Try(UnitServiceCore) or Try(LevelServiceCore)
	if Level then
		return Level
	end
	local Growth = tonumber(GameplaySettings.XP_MULTIPLIER) or 1.5
	return math.max(1, math.floor(math.log(Xp / 100) / math.log(Growth)) + 1)
end

local function TraitBonuses(Unit)
	local Totals = {}
	for _, Entry in pairs(type(Unit.traits) == "table" and Unit.traits or {}) do
		if type(Entry) == "table" then
			local Id = tostring(Entry.trait or "")
			local Tier = tonumber(Entry.tier) or 1
			local Effect = type(Traits.effects) == "table" and Traits.effects[Id] or nil
			local Values = Effect and (type(Effect.tiers) == "table"
				and Effect.tiers[Tier] or Effect.stats) or nil
			if type(Values) == "table" then
				for Key, Value in pairs(Values) do
					Totals[Key] = (Totals[Key] or 0) + (tonumber(Value) or 0)
				end
			end
		end
	end
	return Totals
end

local function CardStats(Unit)
	if type(Unit) ~= "table" then
		return { Damage = 0, Cooldown = 0, Range = 0, Dps = 0, Level = 1 }
	end
	local Def = Units[tostring(Unit.unit_id or "")] or {}
	local IV = type(Unit.trait_stats) == "table" and Unit.trait_stats or {}
	local Potency = tonumber(IV.potency_stat) or 1
	local SpeedPot = tonumber(IV.speed_stat) or 1
	local RangePot = tonumber(IV.range_stat) or 1
	local Bonus = TraitBonuses(Unit)
	local Level = LevelFromXp(Unit.xp)

	local Damage = (tonumber(Def.damage) or 0) * Potency
		* (1 + (Bonus.damage or 0))
		* math.pow(LEVEL_DAMAGE_GROWTH, Level - 1)
	local Cooldown = (tonumber(Def.attack_cooldown) or tonumber(Def.cooldown) or 0)
		/ math.max(0.01, SpeedPot) * (1 + (Bonus.cooldown or 0))
	local Range = (tonumber(Def.range) or 0) * RangePot * (1 + (Bonus.range or 0))

	return {
		Damage = math.floor(Damage),
		Cooldown = math.floor(Cooldown * 10 + 0.5) / 10,
		Range = math.floor(Range * 10 + 0.5) / 10,
		Dps = Cooldown > 0 and (Damage / Cooldown) or Damage,
		Level = Level,
	}
end

local function UnitLevelOf(Unit)
	if type(Unit) ~= "table" then
		return 1
	end
	for _, Key in ipairs({ "level", "upgrade", "unit_level", "_level", "_upgrade", "upgrade_level" }) do
		local Value = tonumber(Unit[Key])
		if Value then
			return Value
		end
	end
	if Unit.xp ~= nil then
		return LevelFromXp(Unit.xp)
	end
	return 1
end

local PROTECTED_RARITIES = { mythic = true, secret = true }

function Lobby.AutoSell()
	if not Config.AutoSell then
		return
	end
	local Coll = Account.Collection()
	local Owned = Coll.owned_units or {}
	local Equipped = {}
	for _, Uuid in pairs(Coll.equipped_units or {}) do
		Equipped[tostring(Uuid)] = true
	end
	if next(Equipped) == nil then
		LogT("Sell", "nothing equipped - skipping sell so the team is not sold")
		return
	end

	local KeepIds = {}
	local Compass = Account.CompassUnit()
	if Compass then
		KeepIds[Compass] = true
	end
	for _, Id in ipairs(Config.Team or {}) do
		KeepIds[Account.UnitId(Id)] = true
	end

	local Kept, Sell = {}, {}
	for Uuid, Unit in pairs(Owned) do
		if type(Unit) == "table" then
			local Id = type(Unit.unit_id) == "string" and Unit.unit_id or nil
			local UuidString = type(Unit.uuid) == "string" and Unit.uuid or tostring(Uuid)
			local Def = Id and Units[Id] or nil
			local Rarity = type(Def) == "table" and type(Def.rarity) == "string"
				and Def.rarity:lower() or ""
			if type(Def) ~= "table" or PROTECTED_RARITIES[Rarity] then
				continue
			end
			if UnitLevelOf(Unit) > 1 or Unit._locked == true or Equipped[UuidString] then
				if Id and KeepIds[Id] then
					Kept[Id] = true
				end
			elseif Id and KeepIds[Id] and not Kept[Id] then
				Kept[Id] = true
			else
				Sell[#Sell + 1] = UuidString
			end
		end
	end
	if #Sell == 0 then
		return
	end

	local Before = Util.Count(Owned)
	LogT("Sell", "selling %d unit(s)", #Sell)
	for Index = 1, #Sell, 50 do
		local Batch = {}
		for J = Index, math.min(Index + 49, #Sell) do
			Batch[#Batch + 1] = Sell[J]
		end
		Util.Invoke("sell_units", Batch)
		task.wait(0.3)
	end
	local After = Util.Count(Account.Collection().owned_units or {})
	LogT("Sell", "%d -> %d units", Before, After)
end

local function CompassSlot()
	local Gui = PlayerGui:FindFirstChild("SummonGUI")
	local Frames = Gui and Gui:FindFirstChild("BannerFrames")
	local Banner = Frames and (Frames:FindFirstChild(Config.SummonBanner)
		or Frames:FindFirstChild("EventClover"))
	local Compass = Banner and Banner:FindFirstChild("CelestialCompass")
	return Compass and Compass:FindFirstChild("Slot") or nil
end

local function CompassUsedInGui()
	local Slot = CompassSlot()
	return Slot ~= nil and Slot:FindFirstChild(Config.CompassId) ~= nil
end

local function WaitForCompassGui(Timeout)
	local Deadline = os.clock() + (Timeout or 6)
	while os.clock() < Deadline do
		if CompassUsedInGui() then
			return true
		end
		task.wait(0.1)
	end
	return CompassUsedInGui()
end

local function CompassDone()
	return CompassUnitOwned() or CompassPickSet()
end

local function HasCompassItem()
	local P = Account.Profile()
	local Items = type(P.inventory) == "table"
		and type(P.inventory.normal_items) == "table"
		and P.inventory.normal_items or {}
	return (tonumber(Items[Config.CompassId]) or 0) > 0
end

local function CompassItemCount()
	local P = Account.Profile()
	local Items = type(P.inventory) == "table"
		and type(P.inventory.normal_items) == "table"
		and P.inventory.normal_items or {}
	return tonumber(Items[Config.CompassId]) or 0
end

function Lobby.UseCompass(Force)
	local Pick = Account.CompassUnit()
	if not Pick then
		return false
	end
	if CompassPickSet() then
		return true
	end
	if not HasCompassItem() then
		return false
	end

	local Ep = Util.Endpoint("set_celestial_compass_pick")
	if not Ep or not Ep:IsA("RemoteFunction") then
		Log("compass remote not found")
		return false
	end

	for Attempt = 1, 4 do
		Log("compass -> %s (try %d)", Account.UnitName(Pick), Attempt)
		local Ok, Result = Util.Call(5, function()
			return Ep:InvokeServer(Config.CompassId, Pick)
		end)
		if not Ok then
			Log("compass failed: %s", tostring(Result))
		else
			if type(Result) == "string" then
				Log("compass replied: %s", Result)
			end
			if Result ~= false then
				local ConfirmEnd = os.clock() + 4
				while os.clock() < ConfirmEnd and not CompassPickSet() do
					task.wait(0.2)
				end
				if CompassPickSet() then
					Log("compass used -> %s (pick verified)", Account.UnitName(Pick))
					return true
				end
			end
		end
		task.wait(0.6)
	end
	Log("compass pick did not land this visit")
	return false
end

Lobby.SocialAttempts = 0
Lobby.CompassGaveUp = false

function Lobby.NeedSocial()
	return Config.JoinGroup and not HasCompassItem() and not CompassDone()
end

function Lobby.TrySocial()
	Lobby.SocialAttempts += 1
	local Ok, Err = pcall(GroupAndFavorite)
	if not Ok then
		LogT("Group", "compass code flow failed: %s", tostring(Err))
	end
end

Lobby.Compass = function()
	return Lobby.UseCompass(false)
end

local function HatchFingerprint()
	local Stats = Account.Profile()._hatched_unit_stats or {}
	local Parts = {}
	for Id, Counts in pairs(Stats) do
		Parts[#Parts + 1] = tostring(Id) .. ":" .. tostring(tonumber(Counts.normal) or 0)
			.. "/" .. tostring(tonumber(Counts.shiny) or 0)
	end
	table.sort(Parts)
	return table.concat(Parts, ",")
end

local function OwnedCount()
	return Util.Count(Account.Collection().owned_units or {})
end

local function WaitForSummonCollection(HatchBefore, CountBefore)
	local Deadline = os.clock() + 8
	local Changed = false
	repeat
		task.wait(0.15)
		Changed = (HatchFingerprint() ~= HatchBefore) or (OwnedCount() ~= CountBefore)
	until Changed or os.clock() >= Deadline
	LogT("Summon", Changed and "new units replicated" or "no replication detected - proceeding")
	return Changed
end

local function SellAfterSummon(HatchBefore, CountBefore)
	WaitForSummonCollection(HatchBefore, CountBefore)
	Lobby.AutoSell()
end

local function ServerMinute()
	local Ok, Server = pcall(function()
		return workspace:GetServerTimeNow()
	end)
	local Now = (Ok and tonumber(Server)) and Server or os.time()
	return math.floor(Now % 3600 / 60), math.floor(Now / 3600) % 24
end

local function ResetMinuteOk()
	local Minute = ServerMinute()
	return Minute == 0 or Minute == 30
end

Lobby.RollSeconds = 5
Lobby.HuntHour = nil

function Lobby.Pity()
	local Ok, Server = pcall(function()
		return workspace:GetServerTimeNow()
	end)
	local Now = (Ok and tonumber(Server)) and Server or os.time()
	local Hour = math.floor(Now / 3600)
	local Banner = Banners[Config.SummonBanner] or {}
	local Featured = tonumber(Banner._show_featured_pity)
	local Goal = Featured or tonumber(Banner._show_mythic_pity) or 400
	local All = Account.Profile().pity_data
	local Data = type(All) == "table" and All[Config.SummonBanner] or nil
	local Count = 0
	if type(Data) == "table"
		and (Banner._pity_dont_reset or tostring(Data.banner_id) == tostring(Hour)) then
		Count = tonumber(Featured and Data.opens_since_featured or Data.opens_since_mythic) or 0
	end
	return Count, Goal, Hour, 3600 - Now % 3600
end

function Lobby.HuntCost()
	local Count, Goal, Hour, Left = Lobby.Pity()
	local Banner = Banners[Config.SummonBanner] or {}
	local Pull = tonumber(Banner.gem_cost) or 50
	local Rolls = math.max(math.ceil((Goal - Count) / 10), 1)
	local Needed = math.max(Rolls * Pull * 10 + Config.KeepGems, Config.HuntFrom - Count * Pull)
	return Needed, Rolls, Count, Hour, Left
end

function Lobby.HuntState()
	local Target = Account.CompassUnit()
	if not Target then
		return false, "off"
	elseif Account.HasUnit(Target) then
		return false, "owned"
	elseif not CompassPickSet() then
		return false, "compass"
	elseif os.clock() < Lobby.HuntPausedUntil then
		return false, "paused"
	end
	local Needed, Rolls, Count, Hour, Left = Lobby.HuntCost()
	if Account.Gems() < Needed then
		return false, "gems"
	end
	local Minute = ServerMinute()
	local Started = Count >= 20 or Lobby.HuntHour == Hour
	if Minute < 1 or (Minute > 40 and not Started) or Left < Rolls * Lobby.RollSeconds + 60 then
		return false, "window"
	end
	return true, "ready"
end

local HuntingValue
local function HuntingFlag()
	if HuntingValue and HuntingValue.Parent then
		return HuntingValue
	end
	HuntingValue = PlayerGui:FindFirstChild("AAKaitunHunting")
	if not HuntingValue or not HuntingValue:IsA("BoolValue") then
		HuntingValue = Instance.new("BoolValue")
		HuntingValue.Name = "AAKaitunHunting"
		HuntingValue.Value = false
		HuntingValue.Parent = PlayerGui
	end
	return HuntingValue
end

function Lobby.Hunting()
	return HuntingFlag().Value == true
end

function Lobby.SetHunting(On)
	local Flag = HuntingFlag()
	local Want = On == true
	if Flag.Value ~= Want then
		Flag.Value = Want
		Log("hunting flag = %s", tostring(Want))
	end
	return Want
end

Lobby.HuntPausedUntil = 0

local SUMMON_MIN_UNITS = 6

function Lobby.SummonOnce()
	if not Config.Summon10Once then
		return
	end
	local Count = OwnedCount()
	if Count >= SUMMON_MIN_UNITS then
		LogT("Summon", "%d units owned - slots filled, skipping summon", Count)
		return
	end
	if Account.CompassUnit() and HasCompassItem() and not CompassDone()
		and not Lobby.CompassGaveUp then
		Log("compass not used yet - deferring the first summon to the next planner tick")
		return
	end
	local Banner = Banners[Config.SummonBanner]
	if type(Banner) ~= "table" then
		Log("unknown banner %s", tostring(Config.SummonBanner))
		return
	end
	local Cost = (tonumber(Banner.gem_cost) or 50) * 10
	if Account.Gems() < Cost then
		return
	end
	local Before = Account.Gems()
	local HatchBefore = HatchFingerprint()
	local CountBefore = OwnedCount()
	Util.Call(5, InvokeServer, "buy_from_banner", Config.SummonBanner, "gems10")
	local Deadline = os.clock() + 4
	repeat
		task.wait(0.1)
	until Account.Gems() < Before or os.clock() >= Deadline
	if Account.Gems() < Before then
		LogT("Summon", "10x done on %s", Config.SummonBanner)
		WaitForSummonCollection(HatchBefore, CountBefore)
	else
		Log("10x was ignored - will retry next visit")
	end
end

function Lobby.NeedTraitRoll()
	if not AutoTraitEnabled() then
		return false
	end
	local UnitId = Account.CompassUnit()
	if not UnitId or not Account.HasUnit(UnitId) then
		return false
	end
	if Account.Level() < Config.TargetLevel then
		return false
	end
	local Record = State.TraitRoll and State.TraitRoll[UnitId]
	if Record and Record.doneAt then
		return false
	end
	local Exhausted = {}
	return NextTraitSource(TraitResources(), Exhausted, UnitId) ~= nil
end

function Lobby.HuntTarget()
	return Account.CompassUnit()
end


function Lobby.NeedHunt()
	local Ready, Reason = Lobby.HuntState()
	if Reason == "off" or Reason == "owned" then
		Lobby.SetHunting(false)
	end
	return Ready
end

function Webhook.HuntUnit(Target, Rolls, Spent)
	local Key = "hunt:" .. tostring(Target)
	if not Webhook.ShouldSend(Key) then
		return
	end
	local Name = Account.UnitName(Target)
	Webhook.Embed("HuntUnit", ("**GOT %s**"):format(tostring(Name):upper()), 0xF1C40F, {
		{
			name = "Hunt Result",
			value = ("```\n%s\n```"):format(table.concat({
				("Unit: %s"):format(Name),
				("Rolls: %d"):format(tonumber(Rolls) or 0),
				("Gems spent: %s"):format(Webhook.Number(Spent or 0)),
			}, "\n")),
			inline = true,
		},
	}, { Ping = true })
	Webhook.Commit(Key)
end

function Lobby.Hunt()
	local Target = Lobby.HuntTarget()
	local Ready, Reason = Lobby.HuntState()
	if not Ready then
		LogT("Hunt", "not starting: %s", Reason)
		return false
	end
	local Rolls, Ignored = 0, 0
	local StartGems = Account.Gems()
	local LastHatch, LastCount = HatchFingerprint(), OwnedCount()
	local Needed, RollsLeft, Count, Hour = Lobby.HuntCost()
	LogT("Hunt", "hunting %s with %d gems | pity %d | up to %d x10 (%d gems)",
		Account.UnitName(Target), StartGems, Count, RollsLeft, Needed)
	Lobby.HuntHour = Hour
	Lobby.LastRollAt = os.clock()
	State.HuntActive = true
	Lobby.SetHunting(true)
	while Rolls < Config.MaxHuntRolls and not Util.Stopping() do
		if not Account.HasUnit(Target) and not CompassPickSet() then
			local Deadline = os.clock() + 6
			repeat
				task.wait(0.2)
			until Account.HasUnit(Target) or os.clock() >= Deadline
		end
		Ready, Reason = Lobby.HuntState()
		if not Ready then
			break
		end
		local Started = os.clock()
		local Before, PityBefore = Account.Gems(), Lobby.Pity()
		Util.Call(5, InvokeServer, "buy_from_banner", Config.SummonBanner, "gems10")
		local Deadline = os.clock() + 5
		repeat
			task.wait(0.1)
		until Account.Gems() < Before or Account.HasUnit(Target) or os.clock() >= Deadline
		if Account.Gems() < Before then
			Rolls += 1
			Ignored = 0
			Lobby.LastRollAt = os.clock()
			Deadline = os.clock() + 4
			while Lobby.Pity() == PityBefore and not Account.HasUnit(Target)
				and os.clock() < Deadline do
				task.wait(0.1)
			end
			if Rolls % 5 == 0 then
				SellAfterSummon(LastHatch, LastCount)
				LastHatch, LastCount = HatchFingerprint(), OwnedCount()
			end
			Lobby.RollSeconds = Lobby.RollSeconds * 0.8 + (os.clock() - Started) * 0.2
		else
			Ignored += 1
			if Ignored == 1 or Ignored == 4 then
				Lobby.AutoSell()
			elseif Ignored >= 8 then
				Lobby.HuntPausedUntil = os.clock() + 60
				LogT("Hunt", "%s ignored %d summons in a row - pausing the hunt for 1 minute",
					tostring(Config.SummonBanner), Ignored)
				Reason = "paused"
				break
			end
			task.wait(1)
		end
	end
	State.HuntActive = false
	Lobby.EnteredAt = os.clock()
	Lobby.SetHunting(false)
	local Got = Account.HasUnit(Target)
	if Got then
		LogT("Hunt", "got %s after %d roll(s)", Account.UnitName(Target), Rolls)
		Webhook.HuntUnit(Target, Rolls, StartGems - Account.Gems())
	else
		LogT("Hunt", "stopped after %d roll(s): %s | pity %d | %d gems left",
			Rolls, tostring(Reason), (Lobby.Pity()), Account.Gems())
	end
	if Rolls % 5 ~= 0 then
		SellAfterSummon(LastHatch, LastCount)
	end
	if Got and Lobby.CanRollTraits() then
		Lobby.AutoRollTraits(Target)
	end
	return Got
end

Webhook.LastCheck = 0

function Webhook.Check()
	local Now = os.clock()
	if Now - Webhook.LastCheck < 2 then
		return
	end
	Webhook.LastCheck = Now
	if not Webhook.Url() then
		return
	end
	local Level = Account.Level()
	if Level >= Config.TargetLevel then
		local Key = "level:" .. tostring(math.floor(Config.TargetLevel))
		if Webhook.ShouldSend(Key) then
			Webhook.Embed("TargetLevel", "**TARGET LEVEL REACHED**", 0x3498DB, {
				{ name = "Target Level", value = ("`Lv %d`"):format(math.floor(Config.TargetLevel)), inline = true },
			}, { Ping = true })
			Webhook.Commit(Key)
		end
	end
	local Gems = Account.Gems()
	local Goal = math.max(math.floor(tonumber(Config.HuntFrom) or 0), 1)
	if Gems >= Goal then
		local Key = "gems:" .. tostring(Goal)
		if Webhook.ShouldSend(Key) then
			Webhook.Embed("TargetGems", "**TARGET GEMS REACHED**", 0x3498DB, {
				{
					name = "Roll At Gems",
					value = ("`%s / %s`"):format(Webhook.Number(Gems), Webhook.Number(Goal)),
					inline = true,
				},
			}, { Ping = true })
			Webhook.Commit(Key)
		end
	end
	local Target = Lobby.HuntTarget()
	if Target and Account.HasUnit(Target) then
		local Key = "hunt:" .. tostring(Target)
		if Webhook.ShouldSend(Key) then
			local Name = Account.UnitName(Target)
			Webhook.Embed("HuntUnit", ("**GOT %s**"):format(tostring(Name):upper()), 0xF1C40F, {
				{ name = "Hunt Unit", value = ("`%s`"):format(Name), inline = true },
			}, { Ping = true })
			Webhook.Commit(Key)
		end
	end
end

function Webhook.Test(Kind)
	Kind = tostring(Kind or "unique"):lower()
	local UnitId = Lobby.HuntTarget() or "unit"
	if Kind == "level" then
		Webhook.Embed("TargetLevel", "**TARGET LEVEL REACHED**", 0x3498DB, {
			{ name = "Target Level", value = ("`Lv %d`"):format(math.floor(Config.TargetLevel)), inline = true },
		}, { Ping = true })
	elseif Kind == "gems" then
		Webhook.Embed("TargetGems", "**TARGET GEMS REACHED**", 0x3498DB, {
			{
				name = "Roll At Gems",
				value = ("`%s / %s`"):format(Webhook.Number(Account.Gems()), Webhook.Number(Config.HuntFrom)),
				inline = true,
			},
		}, { Ping = true })
	elseif Kind == "hunt" then
		local Name = Account.UnitName(UnitId)
		Webhook.Embed("HuntUnit", ("**GOT %s**"):format(tostring(Name):upper()), 0xF1C40F, {
			{
				name = "Hunt Result",
				value = ("```\nUnit: %s\nRolls: 1\nGems spent: 0\n```"):format(Name),
				inline = true,
			},
		}, { Ping = true })
	elseif Kind == "trait" or Kind == "desired" then
		local TraitId = nil
		for _, Name in ipairs(Config.TraitKeep or {}) do
			if NormTrait(Name) ~= "unique" then
				TraitId = NormTrait(Name)
				break
			end
		end
		TraitId = TraitId or "celestial"
		local Lookup = TraitLookup()
		local Label = Lookup[TraitId] or TraitId
		Webhook.Trait(UnitId, { id = TraitId }, 1, { [Label] = 1 })
	elseif Kind == "fail" or Kind == "failedtrait" then
		Webhook.TraitFail(UnitId, 5, { Nimble = 4, Superior = 1 })
	else
		Webhook.Trait(UnitId, { id = "unique" }, 1, { Unique = 1 })
	end
end

local function ScoreUnit(Unit)
	local Card = CardStats(Unit)
	return Card.Dps + Card.Range * 0.000001
end

local function BestCopy(UnitId)
	local Out
	for Uuid, Unit in pairs(Account.Collection().owned_units or {}) do
		if type(Unit) == "table" and Unit.unit_id == UnitId then
			local Score = ScoreUnit(Unit)
			if not Out or Score > Out.Score then
				Out = { Uuid = tostring(Uuid), Score = Score }
			end
		end
	end
	return Out
end

local function IsFarm(UnitId)
	local Def = Units[UnitId]
	if type(Def) ~= "table" then
		return false
	end
	if Def.farm_amount ~= nil or Def._show_as_farm_unit == true then
		return true
	end
	for _, Entry in pairs(type(Def.end_of_wave) == "table" and Def.end_of_wave or {}) do
		if type(Entry) == "table" and Entry.type == "farm" then
			return true
		end
	end
	return false
end

local BuffCache = {}
local function IsBuffUnit(UnitId)
	if BuffCache[UnitId] == nil then
		local Def = Units[UnitId]
		BuffCache[UnitId] = type(Def) == "table"
			and (Def._show_as_buff_unit == true
				or Def.buff == true or Def.buffs == true or Def.aura == true
				or Def.support == true or Def.team_buff == true
				or type(Def.active_attack) == "string"
					and tostring(Def.active_attack):lower():find("buff", 1, true) ~= nil)
			and true or false
	end
	return BuffCache[UnitId]
end

local function EquippedSet()
	local Set = {}
	for _, Uuid in pairs(Account.Collection().equipped_units or {}) do
		Set[tostring(Uuid)] = true
	end
	return Set
end

function Lobby.EquipTeam()
	if not Config.EquipTeam or not Account.WaitCollection(20) then
		return
	end
	local Slots = tonumber(GameplaySettings.NUM_TEAM_SLOTS) or 6
	local Used, Want = {}, {}

	local function Add(UnitId)
		UnitId = Account.UnitId(UnitId)
		if not UnitId or Used[UnitId] or #Want >= Slots then
			return
		end
		local Copy = BestCopy(UnitId)
		if Copy then
			Used[UnitId] = true
			Want[#Want + 1] = {
				Uuid = Copy.Uuid, Farm = IsFarm(UnitId), Order = #Want + 1,
			}
		end
	end

	local Compass = Account.CompassUnit()
	if Compass and Account.HasUnit(Compass) then
		Add(Compass)
	end

	if type(Config.Team) == "table" then
		for _, Id in ipairs(Config.Team) do
			if not IsFarm(Account.UnitId(Id)) then
				Add(Id)
			end
		end
	end

	local OwnedFarms = {}
	for _, Unit in pairs(Account.Collection().owned_units or {}) do
		if type(Unit) == "table" and type(Unit.unit_id) == "string"
			and not Used[Unit.unit_id] and IsFarm(Unit.unit_id) then
			OwnedFarms[Unit.unit_id] = true
		end
	end
	local ReserveFarm = math.min(Util.Count(OwnedFarms), math.max(0, Slots - #Want))

	local Ranked = {}
	for _, Unit in pairs(Account.Collection().owned_units or {}) do
		if type(Unit) == "table" and type(Unit.unit_id) == "string" and not Used[Unit.unit_id] and not IsFarm(Unit.unit_id) then
			Ranked[#Ranked + 1] = { Id = Unit.unit_id, Score = ScoreUnit(Unit) }
		end
	end
	table.sort(Ranked, function(A, B)
		return A.Score > B.Score
	end)
	local MaxCombat = Slots - ReserveFarm
	for _, Entry in ipairs(Ranked) do
		if #Want >= MaxCombat then
			break
		end
		Add(Entry.Id)
	end

	for _, Id in ipairs(type(Config.Team) == "table" and Config.Team or {}) do
		if IsFarm(Account.UnitId(Id)) then
			Add(Id)
		end
	end

	local FarmRanked = {}
	for _, Unit in pairs(Account.Collection().owned_units or {}) do
		if type(Unit) == "table" and type(Unit.unit_id) == "string" and not Used[Unit.unit_id] and IsFarm(Unit.unit_id) then
			FarmRanked[#FarmRanked + 1] = { Id = Unit.unit_id, Score = ScoreUnit(Unit) }
		end
	end
	table.sort(FarmRanked, function(A, B)
		return A.Score > B.Score
	end)
	for _, Entry in ipairs(FarmRanked) do
		if #Want >= Slots then
			break
		end
		Add(Entry.Id)
	end

	table.sort(Want, function(A, B)
		if A.Farm ~= B.Farm then
			return not A.Farm
		end
		return A.Order < B.Order
	end)

	local Target = {}
	for Slot, Entry in ipairs(Want) do
		Target[Entry.Uuid] = Slot
	end

	local function SlotMap()
		local Map = {}
		for Slot, Uuid in pairs(Account.Collection().equipped_units or {}) do
			Map[tonumber(Slot) or 0] = tostring(Uuid)
		end
		return Map
	end
	local Current = EquippedSet()
	local SlotsNow = SlotMap()
	local Same = Util.Count(Current) == #Want
	if Same then
		for Uuid, Slot in pairs(Target) do
			if not Current[Uuid] or SlotsNow[Slot] ~= Uuid then
				Same = false
				break
			end
		end
	end
	if Same then
		LogT("Team", "already equipped %d/%d", Util.Count(Current), Slots)
		return Util.Count(Current) == Slots or Util.Count(Current) == #Want
	end

	local UnequipAll = Util.Endpoint("unequip_all")
	if UnequipAll and UnequipAll:IsA("RemoteFunction") then
		Util.Call(10, UnequipAll.InvokeServer, UnequipAll)
	else
		for Uuid in pairs(EquippedSet()) do
			Util.Call(10, InvokeServer, "unequip_unit", Uuid)
			task.wait(0.5)
		end
	end

	local Deadline = os.clock() + 8
	while os.clock() < Deadline and next(EquippedSet()) ~= nil do
		task.wait(0.3)
	end

	for Slot, Entry in ipairs(Want) do
		local Uuid = Entry.Uuid
		if not EquippedSet()[Uuid] then
			task.wait(0.5)
			Util.Call(10, InvokeServer, "equip_unit", Uuid)
		end
	end

	local VerifyDeadline = os.clock() + 8
	while os.clock() < VerifyDeadline do
		local Now = SlotMap()
		local Missing = 0
		for Slot, Entry in ipairs(Want) do
			if Now[Slot] ~= Entry.Uuid then
				Missing += 1
			end
		end
		if Missing == 0 then
			break
		end
		task.wait(0.4)
	end

	local Left = Util.Count(EquippedSet())
	local Full = Left == #Want
	LogT("Team", "equipped %d/%d slots (%s)", Left, Slots, Full and "full" or "partial")
	return Full
end


Lobby.Skip = {}

function Lobby.HasOwnerField(Model)
	if typeof(Model) ~= "Instance" or not Model:IsA("Model") then
		return false
	end
	local Owner = Model:FindFirstChild("Owner")
	return Owner ~= nil and Owner:IsA("ValueBase")
end

function Lobby.OwnerName(Model)
	if not Lobby.HasOwnerField(Model) then
		return nil
	end
	local Value = Model:FindFirstChild("Owner").Value
	if Value == nil then
		return nil
	end
	if typeof(Value) == "Instance" then
		return Value.Name
	end
	return tostring(Value)
end

function Lobby.IsFree(Model)
	if not Lobby.HasOwnerField(Model) or not Model:FindFirstChild("Players") then
		return false
	end
	if Lobby.OwnerName(Model) ~= nil then
		return false
	end
	local Folder = Model:FindFirstChild("Players")
	if Folder and #Folder:GetChildren() > 0 then
		return false
	end
	for _, Name in ipairs({ "Locked", "Active", "Teleporting" }) do
		local Flag = Model:FindFirstChild(Name)
		if Flag and Flag:IsA("ValueBase") and Flag.Value == true then
			return false
		end
	end
	return true
end

function Lobby.AllModels()
	local Models = {}
	for _, Root in ipairs({ workspace:FindFirstChild("_LOBBIES"), workspace:FindFirstChild("_CHALLENGES") }) do
		if Root then
			local function Add(Node)
				if Lobby.HasOwnerField(Node) and Node:FindFirstChild("Players") then
					Models[#Models + 1] = Node
				end
			end
			Add(Root)
			for _, Folder in ipairs(Root:GetChildren()) do
				Add(Folder)
				if Folder:IsA("Folder") then
					for _, Child in ipairs(Folder:GetChildren()) do
						Add(Child)
					end
				end
			end
		end
	end
	return Models
end

function Lobby.FindNamed(Name)
	for _, Model in ipairs(Lobby.AllModels()) do
		if Model.Name == Name then
			return Model
		end
	end
	return nil
end

function Lobby.KickStrangers(Model)
	if Config.FriendsOnly == false then
		return true
	end
	local Folder = Model and Model:FindFirstChild("Players")
	if not Folder then
		return true
	end
	local function Foreign()
		local List = {}
		for _, Entry in ipairs(Folder:GetChildren()) do
			local Who = Entry
			if typeof(Entry) == "Instance" and Entry:IsA("ObjectValue") then
				Who = Entry.Value
			end
			if typeof(Who) == "Instance" and Who:IsA("Player") and Who ~= Player then
				List[#List + 1] = Who
			end
		end
		return List
	end
	local Others = Foreign()
	if #Others == 0 then
		return true
	end
	for _, Who in ipairs(Others) do
		LogT("Lobby", "kicking %s from %s", tostring(Who.Name), tostring(Model.Name))
		Util.Invoke("kick_lobby_player", Who.UserId)
	end
	local Deadline = os.clock() + 3
	repeat
		task.wait(0.25)
		Others = Foreign()
	until #Others == 0 or os.clock() >= Deadline
	return #Others == 0
end

local function FindLobby()
	for _, Model in ipairs(Lobby.AllModels()) do
		if Lobby.OwnerName(Model) == Player.Name then
			return Model
		end
	end
	return nil
end

local function LobbyCandidates(LevelId)
	local ChallengeLevel = LevelId == "__DAILY_CHALLENGE" or LevelId == "__NORMAL_CHALLENGE"
	local RootName = ChallengeLevel and "_CHALLENGES" or "_LOBBIES"
	local Params = (LobbyServiceClient and LobbyServiceClient.more_lobby_params) or {}
	local List = {}
	for _, Model in ipairs(Lobby.AllModels()) do
		if not Lobby.Skip[Model.Name] and Lobby.IsFree(Model) then
			local Folder = Model.Parent
			local Root = Folder and Folder.Parent
			if Folder and Root and Root.Name == RootName then
				local Data = Params[Model.Name]
				local Bound = type(Data) == "table" and type(Data._level_data) == "table" and Data._level_data.id or nil
				local Lv = Model:FindFirstChild("Level")
				if (not Bound or Bound == "") and Lv and Lv:IsA("ValueBase") then
					local Value = tostring(Lv.Value or "")
					if Value ~= "" then
						Bound = Value
					end
				end
				local Rank = 0
				if ChallengeLevel then
					local Want = LevelId == "__DAILY_CHALLENGE" and "DailyChallenge" or "Challenges"
					if Folder.Name == Want then
						Rank = 1
					end
				elseif Bound == LevelId then
					Rank = 1
				elseif not Bound or Bound == "" then
					Rank = 2
				end
				if Rank > 0 then
					List[#List + 1] = { Name = Model.Name, Rank = Rank }
				end
			end
		end
	end
	table.sort(List, function(A, B)
		if A.Rank ~= B.Rank then
			return A.Rank < B.Rank
		end
		return A.Name < B.Name
	end)
	return List
end

local function EnsureLobby(LevelId)
	local Model = FindLobby()
	if Model then
		return Model
	end
	for _, Candidate in ipairs(LobbyCandidates(LevelId)) do
		local Target = Lobby.FindNamed(Candidate.Name)
		if Target and Lobby.IsFree(Target) and Util.Invoke("request_join_lobby", Candidate.Name) then
			local Deadline = os.clock() + 5
			repeat
				task.wait(0.2)
				Model = FindLobby()
			until (Model and Model.Name == Candidate.Name) or os.clock() >= Deadline
			if Model and Model.Name == Candidate.Name then
				return Model
			end
			if Model then
				return Model
			end
			Log("lobby %s was claimed by someone else - leaving it", Candidate.Name)
			Util.Invoke("request_leave_lobby", Candidate.Name)
			task.wait(0.3)
		end
		Lobby.Skip[Candidate.Name] = true
	end
	return nil
end

local function LeaveLobby()
	local Model = FindLobby()
	if Model then
		Util.Invoke("request_leave_lobby", Model.Name)
		task.wait(0.4)
	end
end

function Lobby.Queued()
	local Gui = PlayerGui:FindFirstChild("MatchmakingUI")
	return Gui ~= nil and Gui.Enabled == true
end

function Lobby.QueueMap()
	local Gui = PlayerGui:FindFirstChild("MatchmakingUI")
	if not Gui or not Gui.Enabled then
		return nil
	end
	for _, Item in ipairs(Gui:GetDescendants()) do
		if Item:IsA("TextLabel") and Item.Name == "Map" then
			return Item.Text
		end
	end
	return nil
end

local function StageOfWorld(WorldId, Act)
	local World = Worlds[WorldId]
	if type(World) ~= "table" or type(World.levels) ~= "table" then
		return nil
	end
	local Keys = {}
	for Key in pairs(World.levels) do
		Keys[#Keys + 1] = Key
	end
	table.sort(Keys, function(A, B)
		return (tonumber(A) or 9999) < (tonumber(B) or 9999)
	end)
	if #Keys == 0 then
		return nil
	end
	local Index = math.clamp(Act or 1, 1, #Keys)
	local Entry = World.levels[Keys[Index]]
	local Id = type(Entry) == "table" and (Entry.id or Entry.level_id) or Entry
	return type(Id) == "string" and Levels[Id] and Id or nil
end

function Lobby.StoryStage()
	local Order = WorldLevelOrder.WORLD_ORDER
	local WorldId = Order and Order[1] and tostring(Order[1])
	return WorldId and StageOfWorld(WorldId, Config.StoryAct) or nil
end

function Lobby.InfiniteStage()
	for _, WorldId in ipairs(WorldLevelOrder.WORLD_ORDER or {}) do
		local World = Worlds[tostring(WorldId)]
		if type(World) == "table" and type(World.infinite) == "table" then
			local Id = World.infinite.id or World.infinite.level_id
			if type(Id) == "string" then
				return Id
			end
		end
	end
	return nil
end

local function JoinSolo(LevelId, Difficulty, SkipWorld)
	Lobby.LastJoinAttempt = os.clock()
	local FriendsOnly = Config.FriendsOnly ~= false
	for Attempt = 1, 3 do
		if Util.Stopping() then
			break
		end
		local Model = EnsureLobby(LevelId)
		if not Model then
			Log("no free lobby available for %s", tostring(LevelId))
			break
		end
		local LobbyId = Model.Name
		if not Lobby.KickStrangers(Model) then
			Log("could not clear other players from %s - releasing it", LobbyId)
			Lobby.Skip[LobbyId] = true
			Util.Invoke("request_leave_lobby", LobbyId)
			task.wait(0.5)
			continue
		end
		if LobbyServiceClient then
			LobbyServiceClient.current_lobby = LobbyId
			LobbyServiceClient.current_lobby_model = Model
			LobbyServiceClient.selected_level = LevelId
			LobbyServiceClient.difficulty = Difficulty
			LobbyServiceClient.friends_only = FriendsOnly
			LobbyServiceClient.map_item_id = nil
		end
		task.wait(0.5)
		if SkipWorld then
			local _, Sent = Util.Invoke("lobby_world_skip", SkipWorld)
			if not Sent then
				Log("world skip refused for %s", tostring(SkipWorld))
				Util.Invoke("request_leave_lobby", LobbyId)
				return false
			end
			Log("world skip -> %s (acts 1-5 skipped)", tostring(SkipWorld))
			task.wait(0.5)
		end
		Log("locking %s in %s (%s, friends only %s, try %d)", LevelId, LobbyId, Difficulty, tostring(FriendsOnly), Attempt)
		if Util.Invoke("request_lock_level", LobbyId, LevelId, FriendsOnly, Difficulty) then
			if LobbyServiceClient then
				pcall(LobbyServiceClient.on_request_lock_level)
			end
			task.wait(0.4)
			if not Lobby.KickStrangers(Model) then
				Log("players joined %s before start - releasing it", LobbyId)
				Lobby.Skip[LobbyId] = true
				Util.Invoke("request_leave_lobby", LobbyId)
				task.wait(0.5)
				continue
			end
			local Reply, Sent = Util.Invoke("request_start_game", LobbyId)
			local Started = Sent and Reply ~= false and type(Reply) ~= "string"
			local Teleporting = Model:FindFirstChild("Teleporting")
			local WaitEnd = os.clock() + 3
			while not Started and os.clock() < WaitEnd and Loader.IsLobby do
				task.wait(0.2)
				Started = Teleporting ~= nil and Teleporting:IsA("ValueBase") and Teleporting.Value == true
			end
			if not Loader.IsLobby or Started then
				Log("starting %s", LevelId)
				return true
			end
			Log("start refused (%s) - releasing the lobby", tostring(Reply))
		else
			Log("lock refused - releasing the lobby and trying another one")
		end
		Lobby.Skip[LobbyId] = true
		Util.Invoke("request_leave_lobby", LobbyId)
		task.wait(1)
	end
	Lobby.Skip = {}
	return false
end

function Lobby.JoinStory()
	local Stage = Lobby.StoryStage()
	if not Stage then
		Log("no story stage found")
		return false
	end
	State.Current = { Kind = "story", LevelId = Stage }
	SaveState()
	return JoinSolo(Stage, "Normal")
end

function Lobby.JoinInfinite()
	local Stage = Lobby.InfiniteStage()
	if not Stage then
		Log("no infinite stage found")
		return false
	end
	State.Current = { Kind = "infinite", LevelId = Stage }
	SaveState()
	return JoinSolo(Stage, "Hard")
end

local function ClearedLevels()
	local Set = {}
	local Done = (Account.Profile().level_data or {}).completed_story_levels
	if type(Done) == "table" then
		for Id in pairs(Done) do
			Set[tostring(Id)] = true
		end
	end
	return Set
end

function Lobby.Act6Stage()
	local WorldId = Config.SkipWorld and tostring(Config.SkipWorld)
		or (WorldLevelOrder.WORLD_ORDER and tostring(WorldLevelOrder.WORLD_ORDER[1]))
	if not WorldId then
		return nil, nil, nil
	end
	local World = Worlds[WorldId]
	local Count = 0
	if type(World) == "table" and type(World.levels) == "table" then
		for _ in pairs(World.levels) do
			Count += 1
		end
	end
	if Count == 0 then
		return nil, WorldId, nil
	end
	local Act = math.clamp(math.floor(tonumber(Config.SkipAct) or Count), 1, Count)
	return StageOfWorld(WorldId, Act), WorldId, Act
end

function Lobby.JoinAct6()
	local Stage, WorldId, Act = Lobby.Act6Stage()
	if not Stage then
		Log("no act 6 stage found")
		return false, false
	end
	if ClearedLevels()[Stage] then
		Log("act 6 (%s) already cleared", Stage)
		return false, true
	end
	State.Current = { Kind = "act6", LevelId = Stage }
	SaveState()
	local Ok = JoinSolo(Stage, "Normal", Config.SkipStory and WorldId or nil)
	if not Ok then
		State.Current = nil
		SaveState()
	end
	return Ok, false
end

function Lobby.ChallengeDefs()
	return {
		{
			Mode = "daily",
			LevelId = "__DAILY_CHALLENGE",
			Label = "Daily Challenge",
			Map = "Daily Challenge",
			Get = "get_daily_challenge",
			MinLevel = Config.DailyChallengeLevel,
		},
		{
			Mode = "normal",
			LevelId = "__NORMAL_CHALLENGE",
			Label = "Normal Challenge",
			Map = "Challenge",
			Get = "get_normal_challenge",
			MinLevel = Config.NormalChallengeLevel,
		},
	}
end

local function ChallengeCleared(Def, Uuid)
	if not Uuid then
		return false
	end
	if State.Clear[Def.Mode] == Uuid then
		return true
	end
	local P = Account.Profile()
	local Last = Def.Mode == "daily"
		and P.last_completed_daily_challenge_uuid
		or P.last_completed_challenge_uuid
	return Last ~= nil and tostring(Last) == Uuid
end

function Lobby.ChallengeUuid(Def)
	local Data, Ok = Util.Invoke(Def.Get)
	if not Ok or type(Data) ~= "table" then
		return nil
	end
	local Uuid = Data.current_uuid and tostring(Data.current_uuid) or nil
	if not Uuid then
		return nil
	end
	if Data.completed == true or Data.cleared == true or Data.already_completed == true
		or Data.claimed == true or Data.already_claimed == true then
		State.Clear[Def.Mode] = Uuid
		SaveState()
		return nil
	end
	if ChallengeCleared(Def, Uuid) then
		return nil
	end
	return Uuid
end

local function ChallengesEnabled()
	if Config.DoChallenges ~= true then
		return false
	end
	if State.ChallengesSkippedSlot ~= nil and State.ChallengesSkippedSlot == Lobby.Slot() then
		return false
	end
	if Config.ChallengesOnlyAfterCompass then
		local Compass = Account.CompassUnit()
		return Compass ~= nil and Account.HasUnit(Compass)
	end
	return true
end

function Lobby.DailyChallengePending()
	if not ChallengesEnabled() then
		return false
	end
	if State.DailySkippedSlot ~= nil and State.DailySkippedSlot == Lobby.Slot() then
		return false
	end
	local Level = Account.Level()
	for _, Def in ipairs(Lobby.ChallengeDefs()) do
		if Def.Mode == "daily" then
			if Level < Def.MinLevel then
				return false
			end
			State.DailyPending = Lobby.ChallengeUuid(Def) ~= nil
			return State.DailyPending
		end
	end
	return false
end

function Lobby.CanRollTraits()
	return Lobby.NeedTraitRoll() and not Lobby.DailyChallengePending()
end

function Lobby.Slot()
	local Ok, Server = pcall(function()
		return workspace:GetServerTimeNow()
	end)
	local Now = (Ok and tonumber(Server)) and Server or os.time()
	return math.floor(Now / 1800)
end

local QUEUE_CONFIRM_TIMEOUT = 5

function Lobby.JoinChallenge(Def, Uuid)
	Lobby.LastJoinAttempt = os.clock()
	if Lobby.Queued() and Lobby.QueueMap() == Def.Map then
		return true
	end
	if Lobby.Queued() then
		Util.Invoke("leave_matchmaking")
		task.wait(0.5)
	end
	LeaveLobby()
	if LobbyServiceClient then
		pcall(LobbyServiceClient.cancel_selections)
	end

	State.Current = { Kind = "challenge", Mode = Def.Mode, Uuid = Uuid }
	SaveState()

	for Attempt = 1, Config.MatchmakingRetries do
		if Util.Stopping() then
			State.Current = nil
			return false
		end
		Log("queueing %s (%d/%d)", Def.Label, Attempt, Config.MatchmakingRetries)
		Util.Invoke("request_matchmaking", Def.LevelId)
		local ConfirmEnd = os.clock() + QUEUE_CONFIRM_TIMEOUT
		while os.clock() < ConfirmEnd do
			if Lobby.Queued() and Lobby.QueueMap() == Def.Map then
				Log("queued for %s", Def.Label)
				State.ChallengeFails = 0
				SaveState()
				return true
			end
			task.wait(0.2)
		end
		Log("queue not confirmed for %s - retrying", Def.Label)
		if Lobby.Queued() then
			Util.Invoke("leave_matchmaking")
			task.wait(0.5)
		end
		if Attempt < Config.MatchmakingRetries then
			task.wait(Config.MatchmakingCooldown)
		end
	end
	Log("could not queue %s", Def.Label)
	State.Current = nil
	if Def.Mode == "daily" then
		State.DailySkippedSlot = Lobby.Slot()
		Log("daily challenge join failed - skipping daily until next rotation and rolling traits")
	end
	State.ChallengeFails = (tonumber(State.ChallengeFails) or 0) + 1
	local ChallengeLimit = tonumber(Config.ChallengeFailLimit) or 3
	if State.ChallengeFails >= ChallengeLimit then
		State.ChallengesSkippedSlot = Lobby.Slot()
		State.ChallengeFails = 0
		Log(
			"challenges failed %d time(s) - skipping them until the next rotation and continuing with story / infinite",
			ChallengeLimit
		)
	end
	SaveState()
	return false
end

local function PickChallenge(Level)
	local Reachable = false
	local DailyPending = Lobby.DailyChallengePending()
	for _, Def in ipairs(Lobby.ChallengeDefs()) do
		if Def.Mode == "daily" and not DailyPending then
			continue
		end
		if Level >= Def.MinLevel then
			local Data, Ok = Util.Invoke(Def.Get)
			if Ok and type(Data) == "table" then
				Reachable = true
				local Uuid = Data.current_uuid and tostring(Data.current_uuid) or nil
				local Cleared = Data.completed == true or Data.cleared == true
					or Data.already_completed == true or Data.claimed == true
					or Data.already_claimed == true
				if Uuid then
					Cleared = Cleared or ChallengeCleared(Def, Uuid)
				end
				if Uuid and Def.Mode == "normal" then
					State.NormalDoneSlot = Cleared and Lobby.Slot() or nil
				end
				if Uuid and not Cleared then
					return Def, Uuid, true
				end
			end
		end
	end
	return nil, nil, Reachable
end

function UI.HuntGoal()
	return (Lobby.HuntCost())
end

function UI.Status()
	local function Clock(Seconds)
		Seconds = math.max(math.floor(Seconds), 0)
		if Seconds >= 3600 then
			return ("%dh %02dm"):format(Seconds // 3600, Seconds % 3600 // 60)
		end
		return ("%02d:%02d"):format(Seconds // 60, Seconds % 60)
	end
	local Out = {}
	local Target = Account.CompassUnit()
	local Name = Target and Account.UnitName(Target) or "unit"
	local Needed, Rolls, Count, _, Left = Lobby.HuntCost()
	local _, Goal = Lobby.Pity()
	local Ready, Reason = Lobby.HuntState()
	local Level = Account.Level()
	local Owned = Reason == "owned"

	if State.HuntActive then
		Out.Hunt = { ("Rolling for %s, up to %d x10 left"):format(Name, Rolls), "Active" }
	elseif Reason == "off" then
		Out.Hunt = { "Off", "Idle" }
	elseif Owned then
		Out.Hunt = { ("Got %s"):format(Name), "Good" }
	elseif Reason == "compass" then
		Out.Hunt = { "Waiting for the compass pick", "Bad" }
	elseif Reason == "paused" then
		Out.Hunt = { ("Summons ignored, retry in %s"):format(Clock(Lobby.HuntPausedUntil - os.clock())), "Bad" }
	elseif Reason == "gems" then
		Out.Hunt = { ("Needs %s more gems"):format(Webhook.Number(Needed - Account.Gems())), "Wait" }
	elseif Reason == "window" then
		local Minute = ServerMinute()
		Out.Hunt = { ("Starts in %s"):format(Clock(Minute < 1 and Left - 3540 or Left + 60)), "Wait" }
	else
		Out.Hunt = { Ready and Loader.IsLobby and "Starting now" or "Ready, starts after this match", "Active" }
	end

	Out.Pity = { ("%d / %d, new banner in %s"):format(Count, Goal, Clock(Left)), "Idle" }

	if Owned then
		Out.Compass = { "Done", "Good" }
	elseif CompassPickSet() then
		Out.Compass = { ("Set to %s"):format(Name), "Good" }
	else
		Out.Compass = { HasCompassItem() and "Ready to use" or "Waiting for the compass", "Wait" }
	end

	local Record = Target and State.TraitRoll and State.TraitRoll[Target]
	local Hit = Target and UI.KeptTrait(Target)
	if not AutoTraitEnabled() then
		Out.Traits = { "Off", "Idle" }
	elseif Hit or (Record and Record.doneAt) then
		Out.Traits = { Hit and ("Got %s"):format(Hit.label) or "Done", "Good" }
	elseif not Owned then
		Out.Traits = { ("After getting %s"):format(Name), "Wait" }
	elseif Level < Config.TargetLevel then
		Out.Traits = { ("At level %d, now %d"):format(Config.TargetLevel, Level), "Wait" }
	elseif not Lobby.NeedTraitRoll() then
		Out.Traits = { "Out of rerolls", "Wait" }
	elseif State.DailyPending then
		Out.Traits = { "After the daily challenge", "Wait" }
	else
		Out.Traits = { Loader.IsLobby and "Rolling next" or "Ready, rolls in the lobby", "Active" }
	end

	local SlotLeft = Left % 1800
	if Config.DoChallenges ~= true then
		Out.Challenges = { "Off", "Idle" }
	elseif State.Current and State.Current.Kind == "challenge" then
		Out.Challenges = { "In progress", "Active" }
	elseif Config.ChallengesOnlyAfterCompass and not Owned then
		Out.Challenges = { ("After getting %s"):format(Name), "Wait" }
	elseif Level < Config.NormalChallengeLevel then
		Out.Challenges = { ("At level %d, now %d"):format(Config.NormalChallengeLevel, Level), "Wait" }
	elseif State.ChallengesSkippedSlot ~= nil and State.ChallengesSkippedSlot == Lobby.Slot() then
		Out.Challenges = { ("Join failed, retry in %s"):format(Clock(SlotLeft)), "Bad" }
	elseif State.DailyPending and State.DailySkippedSlot ~= Lobby.Slot() then
		Out.Challenges = { "Daily is next", "Wait" }
	elseif State.NormalDoneSlot ~= nil and State.NormalDoneSlot == Lobby.Slot() then
		Out.Challenges = { ("Done, next in %s"):format(Clock(SlotLeft)), "Good" }
	else
		Out.Challenges = { "Normal is pending", "Wait" }
	end

	local Last = tonumber(Account.Profile().last_daily_reward_claimed_time) or 0
	local DailyLeft = Last + (tonumber(GameplaySettings.DAILY_REWARD_WAIT) or 82800) - os.time()
	if Config.Claims == false then
		Out.Daily = { "Off", "Idle" }
	elseif DailyLeft > 0 then
		Out.Daily = { ("Claimed, next in %s"):format(Clock(DailyLeft)), "Good" }
	else
		Out.Daily = { "Ready, claims in the lobby", "Wait" }
	end
	return Out
end

function Lobby.Plan()
	local Level = Account.Level()
	Log("level %d | gems %d | hunt %s", Level, Account.Gems(), select(2, Lobby.HuntState()))

	if Lobby.NeedSocial() then
		Lobby.TrySocial()
		return "social"
	end

	local Target = Lobby.HuntTarget()
	if Target and not Account.HasUnit(Target) and not CompassPickSet() and HasCompassItem() then
		Lobby.UseCompass(false)
	end
	if Lobby.NeedHunt() then
		if Lobby.Hunt() then
			Lobby.EquipTeam()
			Lobby.AutoSell()
			if Lobby.CanRollTraits() then
				Lobby.AutoRollTraits(Account.CompassUnit())
			end
		end
		return "hunt"
	end
	if Lobby.CanRollTraits() then
		Lobby.AutoRollTraits(Account.CompassUnit())
		Lobby.EquipTeam()
		Lobby.AutoSell()
		return "traits"
	end

	if ChallengesEnabled() then
		local Def, Uuid, Reachable = PickChallenge(Level)
		if Def then
			return Lobby.JoinChallenge(Def, Uuid) and "queued" or "idle"
		end
	end

	if Level < Config.TargetLevel then
		return Lobby.JoinStory() and "joined" or "idle"
	end

	if Config.SkipStory then
		local Joined, AlreadyCleared = Lobby.JoinAct6()
		if Joined then
			return "joined"
		end
		if not AlreadyCleared then
			return "idle"
		end
	end

	if Config.DoInfinite then
		local CompassUnit = Account.CompassUnit()
		if CompassUnit and Account.HasUnit(CompassUnit) then
			return "idle"
		end
		return Lobby.JoinInfinite() and "joined" or "idle"
	end
	return "idle"
end

function Lobby.Wait()
	local Started = os.clock()
	while Loader.IsLobby and not Util.Stopping() do
		if Lobby.Queued() then
			if os.clock() - Started >= Config.QueueTimeout then
				Log("queue timed out after %ds - leaving matchmaking", Config.QueueTimeout)
				Util.Invoke("leave_matchmaking")
				task.wait(Config.MatchmakingCooldown)
				local Def = PickChallenge(Account.Level())
				if not Def then
					return
				end
				Util.Invoke("request_matchmaking", Def.LevelId)
				Started = os.clock()
				Log("requeued %s after %ds cooldown", Def.Label, Config.MatchmakingCooldown)
			end
		elseif os.clock() - Started > 60 then
			return
		end
		task.wait(1)
	end
end

function Lobby.WaitReady()
	Log("waiting for the lobby to load")
	if not Account.WaitSession(60) then
		LogT("Lobby", "stuck loading: session never replicated")
		return false, "session"
	end
	if not Account.WaitCollection(30) then
		LogT("Lobby", "stuck loading: collection never replicated")
		return false, "collection"
	end
	local Deadline = os.clock() + 30
	while os.clock() < Deadline do
		if workspace:FindFirstChild("_LOBBIES")
			and LobbyServiceClient
			and type(LobbyServiceClient.more_lobby_params) == "table"
			and next(LobbyServiceClient.more_lobby_params) ~= nil then
			break
		end
		task.wait(0.5)
	end
	if not workspace:FindFirstChild("_LOBBIES")
		or not LobbyServiceClient
		or type(LobbyServiceClient.more_lobby_params) ~= "table"
		or next(LobbyServiceClient.more_lobby_params) == nil then
		LogT("Lobby", "stuck loading: _LOBBIES / lobby templates never appeared")
		return false, "lobbies"
	end
	task.wait(5)
	LogT("Lobby", "ready")
	return true, nil
end

local BootstrapDone = false
local EquipDone = false
local SellDone = false
local EquipAttempts = 0
local CompassAttempts = 0

function Lobby.Bootstrap()
	if BootstrapDone then
		return true
	end
	if Lobby.NeedSocial() then
		Lobby.TrySocial()
		if not HasCompassItem() and not CompassDone() then
			if Lobby.SocialAttempts >= 3 then
				LogT("Compass", "item still missing after 3 attempts - continuing")
			else
				return false
			end
		end
	end
	if HasCompassItem() and not CompassDone() then
		CompassAttempts += 1
		Lobby.UseCompass(true)
		if HasCompassItem() and not CompassDone() then
			if CompassAttempts >= 5 then
				Lobby.CompassGaveUp = true
				LogT("Compass", "pick still %s - continuing",
					tostring(Account.Profile()._celestial_compass_pick))
			else
				return false
			end
		end
	end
	Lobby.SummonOnce()
	if Config.EquipTeam and not EquipDone then
		EquipAttempts += 1
		EquipDone = Lobby.EquipTeam() == true
		if not EquipDone then
			if EquipAttempts >= 5 then
				LogT("Team", "slots still not full - skipping sell")
				EquipDone = true
				SellDone = true
			else
				LogT("Team", "slots not full (try %d) - retrying", EquipAttempts)
				return false
			end
		end
	elseif not Config.EquipTeam then
		EquipDone = true
	end
	if not SellDone then
		Lobby.AutoSell()
		SellDone = true
	end
	local CompassUnit = Account.CompassUnit()
	if CompassUnit and Lobby.CanRollTraits() then
		Lobby.AutoRollTraits(CompassUnit)
	end
	BootstrapDone = true
	return true
end

function Lobby.Run()
	LogT("Lobby", "mode")
	while true do
		local Ok, Reason = Lobby.WaitReady()
		if Ok then
			break
		end
		if Util.Stopping() then
			return
		end
		warn(("[AA Kaitun] lobby stuck loading (%s) - rejoining"):format(tostring(Reason)))
		RejoinThisPlace()
	end
	do
		local Root = ReplicatedStorage:FindFirstChild("endpoints")
		local Events = Root and Root:FindFirstChild("client_to_server")
		local Event = Events and Events:FindFirstChild("ds_nt")
		if Event and Event:IsA("RemoteFunction") then
			local Ok, Err = Util.Call(10, Event.InvokeServer, Event)
			if not Ok then
				Log("ds_nt failed: %s", tostring(Err))
			end
		end
	end
	GameSettings.Ensure("Lobby")
	local LastSettings = os.clock()
	if Config.StatsOverlay then
		UI.Overlay()
	end

	if Lobby.NeedSocial() then
		Lobby.TrySocial()
	end
	for _, Step in ipairs({ Lobby.RedeemCodes, Lobby.Claims, Lobby.Bootstrap }) do
		if Util.Stopping() then
			return
		end
		local Ok, Err = pcall(Step)
		if not Ok then
			Log("lobby step error: %s", tostring(Err))
		end
	end

	Lobby.EnteredAt = os.clock()
	Lobby.LastJoinAttempt = 0
	task.spawn(function()
		while Loader.IsLobby and not Util.Stopping() do
			local Now = os.clock()
			local Rolling = State.HuntActive and Now - (Lobby.LastRollAt or 0) < 60
			if not State.Rejoining and not Rolling then
				if Now - Lobby.EnteredAt >= Config.JoinTimeout then
					LogT("Lobby", "stuck in lobby for %ds with no match - rejoining place",
						Config.JoinTimeout)
					Lobby.EnteredAt = os.clock()
					Lobby.LastJoinAttempt = 0
					RejoinThisPlace()
				end
				Now = os.clock()
				if Lobby.LastJoinAttempt > 0
					and Now - Lobby.LastJoinAttempt >= Config.JoinTimeout then
					LogT("Lobby", "no match joined in %ds - rejoining place", Config.JoinTimeout)
					Lobby.EnteredAt = os.clock()
					Lobby.LastJoinAttempt = 0
					RejoinThisPlace()
				end
			end
			task.wait(2)
		end
	end)

	while Loader.IsLobby do
		if os.clock() - LastSettings >= 15 then
			LastSettings = os.clock()
			GameSettings.Ensure("Lobby")
			SyncConfigFile()
		end
		if Env.AAKaitunStop then
			Log("stop flag set - exiting")
			return
		end
		pcall(Webhook.Check)
		local Booted, Ready = pcall(Lobby.Bootstrap)
		if not Booted then
			Log("bootstrap error: %s", tostring(Ready))
		end
		if not Booted or not Ready then
			task.wait(2)
			continue
		end
		local Ok, Result = pcall(Lobby.Plan)
		if not Ok then
			Log("plan error: %s", tostring(Result))
			Result = nil
		end
		if Result == "queued" or Result == "joined" then
			Lobby.Wait()
		else
			task.wait(5)
		end
	end
end


Match.Core = nil
Match.Paths = nil
Match.Grid = nil
Match.Nodes = {}
Match.Lines = {}
Match.Claims = {}
Match.Occupied = {}
Match.Circles = {}
Match.Priority = {}
Match.Rank = {}
Match.Slots = {}
Match.Caps = {}
Match.Need = true
Match.LastScan = -100
Match.LastMapId = nil

local RarityTiers = type(GameplaySettings.RARITY_TIERS) == "table" and GameplaySettings.RARITY_TIERS or {}

function Match.Init()
	if not Match.Core then
		Match.Core = SafeLoad("load_core_service", "PlacementCore")
	end
	if not Match.Paths then
		Match.Paths = SafeLoad("load_core_service", "PathService")
	end
	if not Match.Grid then
		Match.Grid = SafeLoad("load_client_service", "PlacementServiceClient")
	end
end

local function DpsOf(Def)
	if type(Def) ~= "table" then
		return 0
	end
	local Damage = tonumber(Def.damage) or 0
	local Cooldown = tonumber(Def.attack_cooldown) or tonumber(Def.cooldown) or 0
	return Cooldown > 0 and Damage / Cooldown or Damage
end

local function StatsAt(UnitId, Level)
	local Def = Units[UnitId]
	if type(Def) ~= "table" then
		return nil
	end
	if not Level or Level <= 0 or type(Def.upgrade) ~= "table" then
		return Def
	end
	local Merged = {}
	for Key, Value in pairs(Def) do
		Merged[Key] = Value
	end
	for Index = 1, Level do
		local Entry = Def.upgrade[Index]
		if type(Entry) == "table" then
			for Key, Value in pairs(Entry) do
				Merged[Key] = Value
			end
		end
	end
	return Merged
end

local function SummonDps(Stats, AttackId)
	local Attack = Attacks[AttackId]
	if type(Attack) ~= "table" or type(Attack.spawn_unit) ~= "table" then
		return 0
	end
	local Damage = tonumber(Stats.damage) or 0
	local Total = 0
	for _, Group in pairs(Attack.spawn_unit) do
		if type(Group) == "table" then
			for _, Field in ipairs({ "units", "units_nonrandom" }) do
				for _, Entry in pairs(type(Group[Field]) == "table" and Group[Field] or {}) do
					if type(Entry) == "table" then
						local Minion = Units[Entry.unit]
						local Cooldown = type(Minion) == "table"
							and (tonumber(Minion.attack_cooldown) or tonumber(Minion.cooldown)) or nil
						if Cooldown and Cooldown > 0 then
							local Amount = tonumber(Entry.amount) or tonumber(Group.amount) or 1
							local Ratio = tonumber(Entry.damage_ratio) or 1
							Total += Amount * Ratio * Damage / Cooldown
						end
					end
				end
			end
		end
	end
	return Total
end

local function EffectiveDps(UnitId, Level)
	local Stats = StatsAt(UnitId, Level)
	if type(Stats) ~= "table" then
		return 0, Config.DefaultRange
	end
	local Total = DpsOf(Stats)
	if Stats.spawn_unit == true or Stats.spawn_script == true then
		local Primary = Stats.primary_attack or Stats.primary_attack_no_upgrades
		if type(Primary) == "string" then
			Total += SummonDps(Stats, Primary)
		end
		if type(Stats.active_attack) == "string" then
			Total += SummonDps(Stats, Stats.active_attack)
		end
	end
	return Total, tonumber(Stats.range) or Config.DefaultRange
end

local function MaxLevel(UnitId)
	local Def = Units[UnitId]
	return type(Def) == "table" and type(Def.upgrade) == "table" and #Def.upgrade or 0
end

function Match.RangeOf(UnitId)
	local Def = Units[UnitId]
	return tonumber(type(Def) == "table" and Def.range) or Config.DefaultRange
end

local function TierOf(UnitId)
	local Def = Units[UnitId]
	local Tier = type(Def) == "table" and RarityTiers[Def.rarity] or nil
	return type(Tier) == "number" and Tier or -1
end

function Match.CanPlaceOn(UnitId, Kind)
	local Def = Units[UnitId]
	if type(Def) ~= "table" then
		return Kind == "ground"
	end
	if Def.hybrid_placement == true then
		return true
	end
	return (Def.hill_unit == true) == (Kind == "hill")
end

local function CostScale()
	local Data = workspace:FindFirstChild("_DATA")
	local Mods = Data and Data:FindFirstChild("GameModifiers")
	local Value = Mods and Mods:FindFirstChild("player_cost_scale")
	local Scale = Value and Value:IsA("ValueBase") and tonumber(Value.Value) or 1
	return Scale and Scale > 0 and Scale or 1
end

function Match.UnitCost(UnitId)
	local Def = Units[UnitId]
	local Cost = type(Def) == "table" and tonumber(Def.cost) or nil
	return Cost and Cost * CostScale() or nil
end

local function NextUpgradeCost(UnitId, Level)
	local Def = Units[UnitId]
	if type(Def) ~= "table" or type(Def.upgrade) ~= "table" then
		return nil
	end
	local Entry = Def.upgrade[Level + 1]
	local Cost = type(Entry) == "table" and tonumber(Entry.cost) or nil
	return Cost and Cost * CostScale() or nil
end

local function StatValue(Model, Name)
	local Stats = Model:FindFirstChild("_stats")
	local Value = Stats and Stats:FindFirstChild(Name)
	return Value and Value:IsA("ValueBase") and Value.Value or nil
end

local function IsOurs(Model)
	local Stats = Model:FindFirstChild("_stats")
	local Owner = Stats and Stats:FindFirstChild("player")
	if Owner and Owner:IsA("ValueBase") then
		local Value = Owner.Value
		if typeof(Value) == "Instance" then
			return Value == Player
		elseif type(Value) == "number" then
			return Value == Player.UserId
		end
		return tostring(Value) == Player.Name or tostring(Value) == Player.DisplayName
	end
	local Uuid = StatValue(Model, "uuid")
	if Uuid then
		return type((Account.Collection().owned_units or {})[tostring(Uuid)]) == "table"
	end
	return false
end

local function IsSummon(Model)
	local Stats = Model:FindFirstChild("_stats")
	local Parent = Stats and Stats:FindFirstChild("parent_unit")
	return Parent ~= nil and Parent:IsA("ObjectValue") and Parent.Value ~= nil
end

function Match.Models()
	local Out, Seen = {}, {}
	local function Add(Model)
		if Model and Model:IsA("Model") and Model.Parent and not Seen[Model]
			and IsOurs(Model) and not IsSummon(Model) then
			Seen[Model] = true
			Out[#Out + 1] = Model
		end
	end
	for _, Model in ipairs(CollectionService:GetTagged("player_units")) do
		Add(Model)
	end
	local Folder = workspace:FindFirstChild("_UNITS")
	if Folder then
		for _, Model in ipairs(Folder:GetChildren()) do
			Add(Model)
		end
	end
	return Out
end

function Match.OccupancyModels()
	local Out, Seen = {}, {}
	local function Add(Model)
		if Model and Model:IsA("Model") and Model.Parent and not Seen[Model]
			and Model:FindFirstChild("_hitbox", true) then
			Seen[Model] = true
			Out[#Out + 1] = Model
		end
	end
	for _, Model in ipairs(CollectionService:GetTagged("player_units")) do
		Add(Model)
	end
	local Folder = workspace:FindFirstChild("_UNITS")
	if Folder then
		for _, Model in ipairs(Folder:GetChildren()) do
			Add(Model)
		end
	end
	return Out
end

Match.Pending = {}
Match.LastAction = 0
Match.CapsTried = false
Match.Rejects = {}
Match.Holds = {}
Match.HoldSeconds = {}
Match.UpgradeHolds = setmetatable({}, { __mode = "k" })

function Match.Release(Spend)
	local Index = table.find(Match.Pending, Spend)
	if Index then
		table.remove(Match.Pending, Index)
	end
end

function Match.NoteReject(Entry)
	local Uuid = Entry.Uuid
	Match.Rejects[Uuid] = (Match.Rejects[Uuid] or 0) + 1
	if Match.Rejects[Uuid] < 3 then
		return
	end
	local Seconds = Match.HoldSeconds[Uuid] or 15
	Match.Rejects[Uuid] = 0
	Match.Holds[Uuid] = os.clock() + Seconds
	Match.HoldSeconds[Uuid] = math.min(Seconds * 2, 120)
	LogT("Place", "%s was refused 3 times - skipping it for %ds", tostring(Entry.UnitId), Seconds)
end

function Match.CanAct()
	return os.clock() - Match.LastAction >= Config.ActionDelay
end

function Match.Money()
	local Raw = Account.Money()
	if not Raw then
		return nil
	end
	local Now = os.clock()
	local Pending = Match.Pending
	if #Pending > 0 then
		local Baseline, Total = Pending[1].Before, 0
		for _, Spend in ipairs(Pending) do
			Total += Spend.Cost
		end
		if Raw <= Baseline - Total + 0.5 or Now - Pending[1].At > 5 then
			for Index = #Pending, 1, -1 do
				Pending[Index] = nil
			end
		end
	end
	local Held = 0
	for _, Spend in ipairs(Pending) do
		Held += Spend.Cost
	end
	return math.max(0, Raw - Held)
end

local function Reserve(Cost)
	local Spend = {
		Cost = Cost,
		Before = Account.Money() or 0,
		At = os.clock(),
	}
	Match.Pending[#Match.Pending + 1] = Spend
	Match.LastAction = os.clock()
	return Spend
end

local function EquippedSlots()
	local List = {}
	for Slot, Uuid in pairs(Account.Collection().equipped_units or {}) do
		if type(Uuid) == "string" then
			List[#List + 1] = { Uuid = Uuid, Slot = tonumber(Slot) or 99 }
		end
	end
	table.sort(List, function(A, B)
		return A.Slot < B.Slot
	end)
	return List
end

local function UnitIdForUuid(Uuid)
	local Unit = (Account.Collection().owned_units or {})[Uuid]
	return type(Unit) == "table" and Unit.unit_id or nil
end

function Match.BuildPriority()
	local List = {}
	local Owned = Account.Collection().owned_units or {}
	for _, Entry in ipairs(EquippedSlots()) do
		if type(Owned[Entry.Uuid]) ~= "table" then
			continue
		end
		local UnitId = UnitIdForUuid(Entry.Uuid)
		if UnitId and Units[UnitId] then
			local Farm = IsFarm(UnitId)
			local Score
			if Farm then
				Score = tonumber((StatsAt(UnitId, MaxLevel(UnitId)) or {}).farm_amount) or 0
			else
				local Card = CardStats(Owned[Entry.Uuid])
				Score = Card.Dps * Card.Range
			end
			List[#List + 1] = {
				Uuid = Entry.Uuid,
				UnitId = UnitId,
				Farm = Farm,
				Tier = TierOf(UnitId),
				Score = Score,
			}
		end
	end
	table.sort(List, function(A, B)
		if A.Farm ~= B.Farm then
			return not A.Farm
		end
		if A.Tier ~= B.Tier then
			return A.Tier > B.Tier
		end
		return A.Score > B.Score
	end)
	Match.Priority = List
	Match.Rank = {}
	for Index, Entry in ipairs(List) do
		if not Match.Rank[Entry.UnitId] then
			Match.Rank[Entry.UnitId] = Index
		end
	end
end

function Match.RefreshSlots()
	local Slots = {}
	local Gui = PlayerGui:FindFirstChild("spawn_units")
	local Lives = Gui and Gui:FindFirstChild("Lives")
	local Frame = Lives and Lives:FindFirstChild("Frame")
	local List = Frame and Frame:FindFirstChild("Units")
	if List then
		for _, Slot in ipairs(List:GetChildren()) do
			if Slot:IsA("GuiObject") then
				local Uuid = Slot:GetAttribute("_equipped_frame_unit_uuid")
				if type(Uuid) == "string" then
					Slots[Uuid] = Slot
				end
			end
		end
	end
	Match.Slots = Slots
end

function Match.DiscoverCaps()
	local GuiService = game:GetService("GuiService")
	local VIM = game:GetService("VirtualInputManager")
	local function IsSelected(UnitId)
		local Now = Match.Grid and Match.Grid.unit_id or nil
		if not Now then
			return false
		end
		if tostring(Now):lower() == tostring(UnitId):lower() then
			return true
		end
		local Def = Units[UnitId]
		local Name = type(Def) == "table" and Def.name or nil
		return type(Name) == "string" and tostring(Name):lower() == tostring(Now):lower()
	end

	local function Deselect()
		pcall(function()
			VIM:SendKeyEvent(true, Enum.KeyCode.Q, false, game)
			task.wait(0.02)
			VIM:SendKeyEvent(false, Enum.KeyCode.Q, false, game)
		end)
	end

	local Resolved, Failed = 0, {}
	for Uuid, Slot in pairs(Match.Slots) do
		local UnitIdHere = UnitIdForUuid(Uuid)
		local DataDef = Units[UnitIdHere]
		if Match.Caps[Uuid] == nil
			and (type(DataDef) ~= "table" or type(DataDef.spawn_cap) ~= "number") then
			local UnitId = UnitIdHere
			local Selected = false
			pcall(function()
				Slot.Selectable = true
				GuiService.SelectedObject = Slot
				task.wait(0.08)
				VIM:SendKeyEvent(true, Enum.KeyCode.Return, false, game)
				task.wait(0.02)
				VIM:SendKeyEvent(false, Enum.KeyCode.Return, false, game)
				task.wait(0.15)
				Selected = IsSelected(UnitId)
			end)
			if Selected then
				local Max
				pcall(function()
					for _, Child in ipairs(Slot:GetDescendants()) do
						if Child:IsA("TextLabel") then
							local Value = tonumber(tostring(Child.Text):match("%d+%s*/%s*(%d+)"))
							if Value then
								Max = Value
								break
							end
						end
					end
				end)
				if Max then
					Match.Caps[Uuid] = Max
					Resolved += 1
					LogT("Caps", "%s [%s] = %d", tostring(UnitId), tostring(Uuid):sub(1, 8), Max)
				else
					Failed[#Failed + 1] = tostring(UnitId) .. " [" .. tostring(Uuid):sub(1, 8) .. "] no text"
				end
			else
				Failed[#Failed + 1] = tostring(UnitId) .. " [" .. tostring(Uuid):sub(1, 8)
					.. "] unit_id=" .. tostring(Match.Grid and Match.Grid.unit_id)
			end
			Deselect()
		end
	end
	pcall(function()
		GuiService.SelectedObject = nil
	end)
	Deselect()
	LogT("Caps", "selection cleared")
	LogT("Caps", "resolved %d/%d%s", Resolved, Util.Count(Match.Slots),
		#Failed > 0 and (" | failed: " .. table.concat(Failed, ", ")) or "")
end

function Match.SpawnCap(UnitId, Uuid)
	local Slot = Uuid and Match.Slots[Uuid] or nil
	if Slot then
		local Main = Slot:FindFirstChild("Main")
		local Icons = Main and Main:FindFirstChild("TraitIcons")
		local Unique = Icons and Icons:FindFirstChild("unique")
		if Unique and Unique:IsA("GuiObject") and Unique.Visible then
			return 1
		end
	end
	local Def = Units[UnitId]
	local DataCap = type(Def) == "table" and Def.spawn_cap or nil
	if type(DataCap) == "number" then
		return DataCap
	end
	if Uuid and Match.Caps[Uuid] then
		return Match.Caps[Uuid]
	end
	return nil
end

function Match.GlobalCapOf(UnitId)
	local Def = Units[UnitId]
	local Cap = type(Def) == "table" and Def.global_spawn_cap or nil
	return type(Cap) == "number" and Cap or nil
end

function Match.AllCounts()
	local Counts = {}
	for _, Model in ipairs(Match.OccupancyModels()) do
		local UnitId = not IsSummon(Model) and Match.UnitIdOf(Model) or nil
		if UnitId then
			Counts[UnitId] = (Counts[UnitId] or 0) + 1
		end
	end
	return Counts
end

function Match.Counts()
	local Counts, Combat, Farms = {}, 0, 0
	for _, Model in ipairs(Match.Models()) do
		local UnitId = Match.UnitIdOf(Model)
		if UnitId then
			Counts[UnitId] = (Counts[UnitId] or 0) + 1
			if IsFarm(UnitId) then
				Farms += 1
			else
				Combat += 1
			end
		end
	end
	return Counts, Combat, Farms
end

Match.Cache = setmetatable({}, { __mode = "k" })
function Match.UnitIdOf(Model)
	local Cached = Match.Cache[Model]
	if Cached then
		return Cached
	end
	local Id
	local Uuid = StatValue(Model, "uuid")
	if Uuid then
		Id = UnitIdForUuid(tostring(Uuid))
	end
	if not Id then
		local Raw = StatValue(Model, "id") or StatValue(Model, "unit_id")
		if type(Raw) == "string" then
			Id = Units[Raw] and Raw or Account.UnitId(Raw)
		end
	end
	if not Id and Units[Model.Name] then
		Id = Model.Name
	end
	if Id then
		Match.Cache[Model] = Id
	end
	return Id
end


function Match.GetPaths()
	local Out = {}
	local Cache = Match.Paths and Match.Paths.PATH_CACHE
	if type(Cache) ~= "table" then
		return Out
	end
	local function Collect(OnlyPve)
		for Base, Lanes in pairs(Cache) do
			if type(Lanes) == "table" and (not OnlyPve or tostring(Base) == "pve") then
				for _, Path in pairs(Lanes) do
					if type(Path) == "table" and type(Path.points) == "table" and Path.total_distance then
						Out[#Out + 1] = { Points = Path.points, Total = Path.total_distance }
					end
				end
			end
		end
	end
	Collect(true)
	if #Out == 0 then
		Collect(false)
	end
	return Out
end

local function PointAtDistance(Points, Distance)
	local Previous = Points[1]
	for Index = 2, #Points do
		local Point = Points[Index]
		if (Point.distance_from_spawn or 0) >= Distance then
			local Span = (Point.distance_from_spawn or 0) - (Previous.distance_from_spawn or 0)
			local T = Span > 0 and math.clamp((Distance - (Previous.distance_from_spawn or 0)) / Span, 0, 1) or 0
			return Previous.position:Lerp(Point.position, T)
		end
		Previous = Point
	end
	return Points[#Points].position
end

function Match.PathDistanceXZ(Position)
	local Best = math.huge
	for _, Line in ipairs(Match.Lines) do
		for Index = 1, #Line - 1 do
			local A, B = Line[Index], Line[Index + 1]
			local Abx, Abz = B.X - A.X, B.Z - A.Z
			local Apx, Apz = Position.X - A.X, Position.Z - A.Z
			local Length2 = Abx * Abx + Abz * Abz
			local T = Length2 > 0 and math.clamp((Apx * Abx + Apz * Abz) / Length2, 0, 1) or 0
			local Dx, Dz = Apx - Abx * T, Apz - Abz * T
			local D2 = Dx * Dx + Dz * Dz
			if D2 < Best then
				Best = D2
			end
		end
	end
	return math.sqrt(Best)
end

local function TerrainKind(Hit)
	local Core = Match.Core
	if not Hit or Hit.Name == "_donotplace" then
		return nil
	end
	if Core.HillRaycastParts and Hit:IsDescendantOf(Core.HillRaycastParts) then
		return "hill"
	end
	if Core.GroundRaycastParts and Hit:IsDescendantOf(Core.GroundRaycastParts) then
		return "ground"
	end
	return nil
end

local function DistToPartXZ(Position, Part)
	local Local = Part.CFrame:PointToObjectSpace(Position)
	local Half = Part.Size / 2
	local Closest = Part.CFrame:PointToWorldSpace(Vector3.new(
		math.clamp(Local.X, -Half.X, Half.X),
		math.clamp(Local.Y, -Half.Y, Half.Y),
		math.clamp(Local.Z, -Half.Z, Half.Z)
	))
	local Dx, Dz = Closest.X - Position.X, Closest.Z - Position.Z
	return math.sqrt(Dx * Dx + Dz * Dz)
end

local function NearRoad(Position, RoadParts)
	for _, Part in ipairs(RoadParts) do
		if DistToPartXZ(Position, Part) <= 0.01 then
			return true
		end
	end
	return false
end

local ProbeSize = Vector3.new(0.05, 2.7, 0.05)
local function BlockProbe(Positions)
	local Bounds = ReplicatedStorage:FindFirstChild("_bounds")
	local Road = workspace:FindFirstChild("_road")
	local OriginalParent = Bounds and Bounds.Parent or nil
	local Moved = false
	if Bounds and Bounds.Parent ~= workspace then
		Bounds.Parent = workspace
		Moved = true
	end
	local Restored = {}
	if Bounds then
		for _, Part in ipairs(Bounds:GetDescendants()) do
			if Part:IsA("BasePart") and not Part.CanQuery then
				Part.CanQuery = true
				Restored[#Restored + 1] = Part
			end
		end
	end

	local Probe = Instance.new("Part")
	Probe.Name = "AA_KaitunProbe"
	Probe.Anchored = true
	Probe.CanCollide = false
	Probe.CanQuery = true
	Probe.CanTouch = false
	Probe.Transparency = 1
	Probe.Size = ProbeSize
	Probe.CFrame = CFrame.new(0, -1000, 0)
	Probe.Parent = workspace

	local Params = OverlapParams.new()
	Params.FilterType = Enum.RaycastFilterType.Include
	local Filter = {}
	for _, Item in ipairs({ Bounds, Road }) do
		if Item then
			Filter[#Filter + 1] = Item
		end
	end
	Params.FilterDescendantsInstances = Filter

	local Offset = Vector3.new(0, ProbeSize.Y / 2 + 0.1, 0)
	local Results = {}
	for Index, Position in ipairs(Positions) do
		Probe.CFrame = CFrame.new(Position + Offset)
		local Blocked = false
		for _, Touched in ipairs(workspace:GetPartsInPart(Probe, Params)) do
			if (Road and Touched:IsDescendantOf(Road)) or (Bounds and Touched:IsDescendantOf(Bounds)) then
				Blocked = true
				break
			end
		end
		Results[Index] = Blocked
	end

	Probe:Destroy()
	for _, Part in ipairs(Restored) do
		Part.CanQuery = false
	end
	if Moved and Bounds and OriginalParent then
		Bounds.Parent = OriginalParent
	end
	return Results
end

function Match.Blocked(Position)
	return BlockProbe({ Position })[1] == true
end

local RayHeight = 80
local HybridDef = { hybrid_placement = true }

local function ScanCircle(Center, Face, RoadParts)
	local Nodes = {}
	local FarmOuter = Config.RadiusGround + Config.RadiusFarm
	local MaxRadius = math.max(Config.RadiusGround, Config.RadiusHill, FarmOuter)
	for Gx = -MaxRadius, MaxRadius, Config.NodeSpacing do
		for Gz = -MaxRadius, MaxRadius, Config.NodeSpacing do
			local D2 = Gx * Gx + Gz * Gz
			if D2 <= MaxRadius * MaxRadius then
				local Hit = Match.Core.raycast(Center + Vector3.new(Gx, RayHeight, Gz), Vector3.new(0, -RayHeight * 2, 0))
				local Kind = Hit and TerrainKind(Hit.Instance)
				local NodeRadius = Kind == "hill" and Config.RadiusHill or Config.RadiusGround
				local KindOk = D2 <= NodeRadius * NodeRadius
				local FarmZone = Kind == "ground"
					and D2 > Config.RadiusGround * Config.RadiusGround
					and D2 <= FarmOuter * FarmOuter
				if Kind and (KindOk or FarmZone)
					and Match.Core.is_valid_raycast_hit(Hit.Instance, HybridDef)
					and not NearRoad(Hit.Position, RoadParts) then
					Nodes[#Nodes + 1] = {
						Kind = Kind,
						Valid = true,
						KindOk = KindOk,
						FarmZone = FarmZone,
						Gx = Gx,
						Gz = Gz,
						Dist = math.sqrt(D2),
						Position = Hit.Position,
						Face = Face,
					}
				end
			end
		end
	end
	return Nodes
end

function Match.Rescan()
	local RoadParts = {}
	local Road = workspace:FindFirstChild("_road")
	if Road then
		for _, Part in ipairs(Road:GetDescendants()) do
			if Part:IsA("BasePart") then
				RoadParts[#RoadParts + 1] = Part
			end
		end
	end

	local Paths = Match.GetPaths()
	local Lines = {}
	for _, Path in ipairs(Paths) do
		local Line = {}
		for _, Point in ipairs(Path.Points) do
			Line[#Line + 1] = Point.position
		end
		if #Line > 1 then
			Lines[#Lines + 1] = Line
		end
	end
	if #Lines == 0 then
		return 0
	end
	Match.Lines = Lines

	local Nodes = {}
	for _, Path in ipairs(Paths) do
		if #Path.Points > 1 then
			local Distance = Path.Total * math.clamp(Config.Percent, 0, 100) / 100
			local Center = PointAtDistance(Path.Points, Distance)
			local Face = PointAtDistance(Path.Points, math.max(0, Distance - 15))
			local Lane = ScanCircle(Center, Face, RoadParts)

			local Positions = {}
			for Index, Node in ipairs(Lane) do
				Positions[Index] = Node.Position
			end
			if #Positions > 0 then
				local Results = BlockProbe(Positions)
				for Index, Node in ipairs(Lane) do
					Node.Valid = not Results[Index]
					Node.PathDist = Match.PathDistanceXZ(Node.Position)
					Nodes[#Nodes + 1] = Node
				end
			end
		end
	end

	Match.Nodes = Nodes
	Match.Claims = {}
	Match.Need = #Nodes == 0
	LogT("Scan", "%d nodes", #Nodes)
	return #Nodes
end

function Match.Scan()
	if not (Match.Need or #Match.Nodes == 0) then
		return
	end
	if os.clock() - Match.LastScan < 2 then
		return
	end
	Match.LastScan = os.clock()
	local Ok, Count = pcall(Match.Rescan)
	if not Ok then
		warn("[AA Kaitun] scan error: " .. tostring(Count))
	end
end

function Match.CirclesNow()
	local Out = {}
	local function Add(Model)
		local Hitbox = Model:FindFirstChild("_hitbox", true)
		if Hitbox and Hitbox:IsA("BasePart") then
			Out[#Out + 1] = {
				X = Hitbox.Position.X,
				Z = Hitbox.Position.Z,
				R = math.max(Hitbox.Size.Y, Hitbox.Size.Z) / 2 + 0.35,
			}
		end
	end
	for _, Model in ipairs(Match.OccupancyModels()) do
		Add(Model)
	end
	return Out
end

function Match.PointOccupied(Position)
	for _, Circle in ipairs(Match.Circles) do
		local Dx, Dz = Position.X - Circle.X, Position.Z - Circle.Z
		if Dx * Dx + Dz * Dz <= Circle.R * Circle.R then
			return true
		end
	end
	return false
end

function Match.Claim(Node, Seconds)
	Match.Claims[Node] = os.clock() + (Seconds or Config.ClaimSeconds)
end

function Match.Busy(Node)
	local Expiry = Match.Claims[Node]
	if Expiry then
		if Expiry > os.clock() then
			return true
		end
		Match.Claims[Node] = nil
	end
	return Match.Occupied[Node] == true
end

function Match.RefreshOccupied()
	local Circles = Match.CirclesNow()
	Match.Circles = Circles
	local Occupied = {}
	for _, Node in ipairs(Match.Nodes) do
		for _, Circle in ipairs(Circles) do
			local Dx, Dz = Node.Position.X - Circle.X, Node.Position.Z - Circle.Z
			if Dx * Dx + Dz * Dz <= Circle.R * Circle.R then
				Occupied[Node] = true
				break
			end
		end
	end
	for Node in pairs(Occupied) do
		Match.Claims[Node] = nil
	end
	Match.Occupied = Occupied
end

function Match.NearestNode(Position)
	local Best, BestD
	for _, Node in ipairs(Match.Nodes) do
		local Dx, Dz = Node.Position.X - Position.X, Node.Position.Z - Position.Z
		local D = Dx * Dx + Dz * Dz
		if (not BestD or D < BestD) and D <= Config.NodeSpacing * Config.NodeSpacing then
			Best, BestD = Node, D
		end
	end
	return Best
end


local LastWhy = {}
local function Why(Key, Format, ...)
	local Now = os.clock()
	if Now - (LastWhy[Key] or 0) >= 5 then
		LastWhy[Key] = Now
		LogT("Note", Format, ...)
	end
end

local function ShortId(Uuid)
	return tostring(Uuid or "?"):sub(1, 8)
end

local function CopyPos(Model)
	local Hitbox = Model:FindFirstChild("_hitbox", true)
	if Hitbox and Hitbox:IsA("BasePart") then
		return Hitbox.Position
	end
	local Ok, Cf = pcall(function()
		return Model:GetPivot()
	end)
	return Ok and Cf and Cf.Position or nil
end

local function CopyKey(Model)
	local Position = CopyPos(Model)
	if Position then
		return string.format("%.1f,%.1f", Position.X, Position.Z)
	end
	return tostring(Model):sub(-8)
end

function Match.PickNode(UnitId, Farm)
	local Range = Match.RangeOf(UnitId)
	local Best, BestScore
	for _, Node in ipairs(Match.Nodes) do
		if Node.Valid and not Match.Busy(Node) then
			local TerrainOk = Farm and Node.Kind == Config.FarmTerrain
				or (not Farm and Match.CanPlaceOn(UnitId, Node.Kind))
			local ZoneOk = Farm and (Node.FarmZone and Node.Dist <= Config.MaxFarmPlaceRadius)
				or (not Farm and Node.KindOk)
			if TerrainOk and ZoneOk then
				local Score
				if Farm then
					Score = -Node.Dist + (Node.FarmZone and 25 or 0)
				elseif Node.PathDist > Range then
					Score = -1000 - (Node.PathDist - Range) * 10 - Node.Dist * 0.1
				else
					Score = -Node.Dist - Node.PathDist * 0.25
					if Node.PathDist > Range * Config.RangeSafety then
						Score -= 40
					end
					if Node.Dist > Config.MaxPlaceRadius then
						Score -= 300 + (Node.Dist - Config.MaxPlaceRadius)
					end
				end
				if not BestScore or Score > BestScore then
					Best, BestScore = Node, Score
				end
			end
		end
	end
	return Best
end

function Match.TryPlace(Entry)
	local Tag = Entry.UnitId .. " [" .. ShortId(Entry.Uuid) .. "]"
	if not Match.CanAct() then
		Why("delay", "place %s: waiting %.1fs action delay", Tag,
			Config.ActionDelay - (os.clock() - Match.LastAction))
		return false
	end
	local Node = Match.PickNode(Entry.UnitId, Entry.Farm)
	if not Node then
		Why("node:" .. Entry.UnitId, "place %s: no valid free node (range %s, farm %s)",
			Tag, tostring(Match.RangeOf(Entry.UnitId)), tostring(Entry.Farm))
		return false
	end
	local Cf = Util.LookAt(Node.Position, Node.Face)
	if Match.Grid and Match.Grid.get_closest_grid_point then
		local Ok, Snapped = pcall(Match.Grid.get_closest_grid_point, Cf)
		if Ok and typeof(Snapped) == "CFrame" then
			Cf = Snapped
		end
	end
	local Landing = Match.NearestNode(Cf.Position)
	if Landing and Match.Busy(Landing) then
		Match.Claim(Node, 5)
		Why("busy:" .. Entry.UnitId, "place %s: landing node busy", Tag)
		return false
	end
	if Match.PointOccupied(Cf.Position) then
		Match.Claim(Node, 5)
		Why("occupied:" .. Entry.UnitId, "place %s: another unit hitbox covers the spot", Tag)
		return false
	end

	local Cost = Match.UnitCost(Entry.UnitId)
	if not Cost then
		Why("nocost:" .. Entry.UnitId, "place %s: no cost in unit data - skipped", Tag)
		return false
	end
	local MoneyBefore = Match.Money()
	if MoneyBefore < Cost then
		Why("money:place:" .. Entry.UnitId, "place %s: need %d, have %d - skipped", Tag, Cost, MoneyBefore)
		return false
	end
	if Match.Blocked(Cf.Position) then
		Match.Claim(Node, 30)
		Why("blocked", "place %s: bounds/road blocks the node", Tag)
		return false
	end

	local Spend = Reserve(Cost)
	local Before = #Match.Models()
	local Ok, Result = Util.Call(10, InvokeServer, "spawn_unit", Entry.Uuid, Cf)
	if not Ok or Result == false then
		if Ok then
			Match.Release(Spend)
		end
		Match.Claim(Node, 10)
		Match.NoteReject(Entry)
		Why("reject:place:" .. Entry.UnitId, "place %s: server rejected (ok=%s, result=%s)",
			Tag, tostring(Ok), tostring(Result))
		return false
	end

	local Deadline = os.clock() + 1
	repeat
		task.wait(0.1)
	until #Match.Models() > Before or os.clock() >= Deadline
	Match.Claim(Node, Config.ClaimSeconds)
	if Landing then
		Match.Claim(Landing, Config.ClaimSeconds)
	end
	if #Match.Models() > Before then
		Match.Rejects[Entry.Uuid] = nil
		Match.HoldSeconds[Entry.Uuid] = nil
	else
		Match.Claim(Node, 10)
		Match.NoteReject(Entry)
	end
	local CapText = tostring(Match.SpawnCap(Entry.UnitId, Entry.Uuid))
	if Match.GlobalCapOf(Entry.UnitId) then
		CapText = CapText .. " global/all-players"
	end
	LogT("Place", "%s @%.1f,%.1f | node %.1f,%.1f | path %.1f | cost %d | money %d -> %d | cap %s | models %d -> %d",
		Tag, Cf.Position.X, Cf.Position.Z, Node.Position.X, Node.Position.Z,
		Match.PathDistanceXZ(Cf.Position), Cost, MoneyBefore, Match.Money(),
		CapText, Before, #Match.Models())
	return true
end

function Match.PlaceTick()
	if not Match.CanAct() then
		return false
	end
	local Counts, Combat = Match.Counts()
	local AllCounts = Match.AllCounts()
	local FarmsAllowed = Combat >= Config.MinCombatFirst
	local Money = Match.Money() or 0
	for _, Entry in ipairs(Match.Priority) do
		local GlobalCap = Match.GlobalCapOf(Entry.UnitId)
		local Cap = GlobalCap or Match.SpawnCap(Entry.UnitId, Entry.Uuid)
		local Used = GlobalCap and (AllCounts[Entry.UnitId] or 0)
			or (Counts[Entry.UnitId] or 0)
		if not Cap and Match.CapsTried then
			Cap = math.huge
		end
		if Cap and Used < Cap and (not Entry.Farm or FarmsAllowed)
			and os.clock() >= (Match.Holds[Entry.Uuid] or 0) then
			local Cost = Match.UnitCost(Entry.UnitId)
			if Cost and Money >= Cost then
				if Match.TryPlace(Entry) or not Match.CanAct() then
					return true
				end
			end
		end
	end
	return false
end

local function OrderUpgradeCandidates(Candidates)
	local Pending = {}
	for Index, Candidate in ipairs(Candidates) do
		Pending[Index] = Candidate
	end
	local Picks = {}
	local Ordered = {}
	while #Pending > 0 do
		local BestIndex
		for Index, Candidate in ipairs(Pending) do
			local Best = BestIndex and Pending[BestIndex]
			local Picked = Picks[Candidate.UnitId] or 0
			local BestPicked = Best and (Picks[Best.UnitId] or 0) or 0
			if Best then
				local CBuff, BBuff = IsBuffUnit(Candidate.UnitId), IsBuffUnit(Best.UnitId)
				if CBuff ~= BBuff then
					if not CBuff then
						BestIndex = Index
					end
					continue
				end
			end
			if not Best
				or Candidate.Level < Best.Level
				or (Candidate.Level == Best.Level and Picked < BestPicked)
				or (Candidate.Level == Best.Level and Picked == BestPicked and Candidate.Rank < Best.Rank)
				or (Candidate.Level == Best.Level and Picked == BestPicked
					and Candidate.Rank == Best.Rank and Candidate.Key < Best.Key) then
				BestIndex = Index
			end
		end
		local Chosen = table.remove(Pending, BestIndex)
		Picks[Chosen.UnitId] = (Picks[Chosen.UnitId] or 0) + 1
		Ordered[#Ordered + 1] = Chosen
	end
	return Ordered
end

function Match.UpgradeTick()
	if not Match.CanAct() then
		return 0
	end
	local Candidates = {}
	local Owned = Account.Collection().owned_units or {}
	for _, Model in ipairs(Match.Models()) do
		local Uuid = StatValue(Model, "uuid")
		if Uuid and type(Owned[tostring(Uuid)]) ~= "table" then
			continue
		end
		local UnitId = Match.UnitIdOf(Model)
		local Level = tonumber(StatValue(Model, "upgrade"))
		local Max = tonumber(StatValue(Model, "max_upgrade"))
		local Held = os.clock() < (Match.UpgradeHolds[Model] or 0)
		if UnitId and Level and not Held and (not Max or Level < Max) and NextUpgradeCost(UnitId, Level) then
			Candidates[#Candidates + 1] = {
				Model = Model,
				Uuid = tostring(Uuid or "?"),
				UnitId = UnitId,
				Key = CopyKey(Model),
				Pos = CopyPos(Model),
				Level = Level,
				Rank = Match.Rank[UnitId] or 99,
			}
		end
	end

	local Money = Match.Money() or 0
	local Chosen, ChosenCost, ChosenLevel
	for _, Entry in ipairs(OrderUpgradeCandidates(Candidates)) do
		if IsBuffUnit(Entry.UnitId) and Chosen and not IsBuffUnit(Chosen.UnitId) then
			break
		end
		local LiveLevel = tonumber(StatValue(Entry.Model, "upgrade"))
		if LiveLevel and Entry.Model.Parent then
			local LiveMax = tonumber(StatValue(Entry.Model, "max_upgrade"))
			local Cost = (not LiveMax or LiveLevel < LiveMax)
				and NextUpgradeCost(Entry.UnitId, LiveLevel) or nil
			if Cost and Money >= Cost then
				if IsBuffUnit(Entry.UnitId) and Chosen then
					break
				end
				Chosen, ChosenCost, ChosenLevel = Entry, Cost, LiveLevel
				if not IsBuffUnit(Entry.UnitId) then
					break
				end
			end
		end
	end
	if not Chosen then
		return 0
	end
	if (Match.Money() or 0) < ChosenCost then
		Why("money:up", "upgrade %s: balance dropped below %d - skipped",
			Chosen.UnitId, ChosenCost)
		return 0
	end

	local Tag = Chosen.UnitId .. "@" .. Chosen.Key
	Why("upchoose", "upgrade target %s | lvl %d -> %d | cost %d | money %d | pos @%s",
		Tag, ChosenLevel, ChosenLevel + 1, ChosenCost, Money,
		Chosen.Pos and string.format("%.1f,%.1f", Chosen.Pos.X, Chosen.Pos.Z) or "?")
	local Spend = Reserve(ChosenCost)
	local Ok, Result = Util.Call(10, InvokeServer, "upgrade_unit_ingame", Chosen.Model)
	if Ok and Result ~= false then
		LogT("Upgrade", "%s %d -> %d | cost %d | money %d -> %d | model %s",
			Tag, ChosenLevel, ChosenLevel + 1, ChosenCost, Money, Match.Money(), Chosen.Model.Name)
		return 1
	end
	if Ok then
		Match.Release(Spend)
	end
	Match.UpgradeHolds[Chosen.Model] = os.clock() + 5
	Why("reject:up", "upgrade %s: server rejected (ok=%s, result=%s)",
		Tag, tostring(Ok), tostring(Result))
	return 0
end

function Match.Reset(Reason)
	Match.Nodes = {}
	Match.Lines = {}
	Match.Claims = {}
	Match.Occupied = {}
	Match.Circles = {}
	Match.Priority = {}
	Match.Rank = {}
	Match.Cache = setmetatable({}, { __mode = "k" })
	Match.Need = true
	Match.LastScan = -100
	Match.Pending = {}
	Match.LastAction = 0
	Match.Rejects = {}
	Match.Holds = {}
	Match.HoldSeconds = {}
	Match.UpgradeHolds = setmetatable({}, { __mode = "k" })
	LastWhy = {}
	LogT("Scan", "new map (%s) - state reset", tostring(Reason))
end

function Match.Tick()
	if not Match.Core then
		return
	end
	local MapId = tostring((Loader.LevelData and Loader.LevelData.id) or "")
	if MapId ~= "" and Match.LastMapId and MapId ~= Match.LastMapId then
		Match.Reset("map changed")
	end
	Match.LastMapId = MapId

	Match.Scan()
	if #Match.Nodes == 0 then
		Why("scan", "tick: no placement nodes yet - waiting for scan")
		return
	end
	Match.RefreshOccupied()
	Match.BuildPriority()
	Match.RefreshSlots()
	local Counts, Combat, Farms = Match.Counts()
	Why("tick", "tick: map %s | nodes %d | placed %d (%d combat / %d farm) | priority %d | money %d | caps %d",
		MapId, #Match.Nodes, #Match.Models(), Combat, Farms, #Match.Priority,
		Match.Money() or 0, Util.Count(Match.Caps))

	if Match.PlaceTick() then
		return
	end
	Match.UpgradeTick()
end

local function DataFlag(Name)
	local Data = workspace:FindFirstChild("_DATA")
	local Flag = Data and Data:FindFirstChild(Name)
	return Flag ~= nil and Flag:IsA("ValueBase") and Flag.Value == true
end

function Match.Active()
	return DataFlag("GameStarted") and not DataFlag("GameFinished")
end

function Match.Finished()
	return DataFlag("GameFinished")
end

function Match.Wave()
	local Value = workspace:FindFirstChild("_wave_num")
	return Value and Value:IsA("ValueBase") and tonumber(Value.Value) or nil
end

function Match.Settings()
	local Settings = Player:FindFirstChild("_settings")
	local Value = Settings and Settings:FindFirstChild("autoskip_waves")
	if Value and Value:IsA("BoolValue") and not Value.Value then
		Value.Value = true
	end
end

Match.VoteStartFired = false
Match.VoteSkipFired = false
Match.VoteStartNext = 0

local function VoteStartTick()
	if not Config.VoteStart then
		return
	end
	local Gui = PlayerGui:FindFirstChild("VoteStart")
	local Data = workspace:FindFirstChild("_DATA")
	local Vote = Data and Data:FindFirstChild("VoteStart")
	local Flag = Vote and Vote:FindFirstChild("VotingFinished")
	local Voting = Flag ~= nil and Flag:IsA("ValueBase") and Flag.Value == false
	if Gui and Gui:IsA("ScreenGui") and Gui.Enabled and Voting then
		if not Match.VoteStartFired then
			LogT("Vote", "start (spamming every 0.1s)")
		end
		Match.VoteStartFired = true
		if os.clock() >= Match.VoteStartNext then
			Match.VoteStartNext = os.clock() + 0.1
			Util.Invoke("vote_start")
		end
	else
		Match.VoteStartFired = false
		Match.VoteStartNext = 0
	end
end

function Match.Votes()
	if Config.VoteSkip then
		local Gui = PlayerGui:FindFirstChild("VoteSkip")
		if Gui and Gui:IsA("ScreenGui") and Gui.Enabled then
			if not Match.VoteSkipFired then
				Match.VoteSkipFired = true
				Util.Invoke("vote_wave_skip")
			end
		else
			Match.VoteSkipFired = false
		end
	end
end

function Match.RunKind()
	local Saved = State.Current
	if type(Saved) == "table" and Saved.Kind then
		return Saved.Kind
	end
	local LevelData = Loader.LevelData
	local Gamemode = LevelData and LevelData._gamemode
	if Gamemode == "challenge" then
		return "challenge"
	end
	if Gamemode == "infinite" or Gamemode == "infinite_tower" then
		return "infinite"
	end
	local Id = LevelData and tostring(LevelData.id or "")
	if Id and Id ~= "" then
		if Id == Lobby.Act6Stage() then
			return "act6"
		end
		if Id == Lobby.InfiniteStage() then
			return "infinite"
		end
		if Id == Lobby.StoryStage() then
			return "story"
		end
	end
	return nil
end

function Match.Decide()
	local Kind = Match.RunKind() or "story"
	local Gamemode = Loader.LevelData and Loader.LevelData._gamemode
	if Kind == "challenge" or Gamemode == "challenge" then
		LogT("End", "challenge finished -> leave")
		return "leave"
	end
	if Kind == "act6" then
		LogT("End", "act 6 cleared -> leave")
		return "leave"
	end
	if Match.HuntSeen or Lobby.NeedHunt() then
		LogT("End", "hunt window reached -> leave to lobby")
		return "leave"
	end
	if Lobby.NeedTraitRoll() then
		LogT("End", "trait reroll pending -> leave")
		return "leave"
	end
	if Kind == "story" and Account.Level() >= Config.TargetLevel then
		LogT("End", "target level reached -> leave")
		return "leave"
	end
	if Account.Level() >= Config.TargetLevel then
		local CompassUnit = Account.CompassUnit()
		if CompassUnit and Account.HasUnit(CompassUnit) then
			LogT("End", "compass owned and target reached -> leave (skip Infinite)")
			return "leave"
		end
	end
	if ChallengesEnabled() and Account.Level() >= Config.NormalChallengeLevel
		and (Match.ResetSeen or ResetMinuteOk() or Lobby.Slot() > (Match.StartSlot or 0)) then
		LogT("End", "challenge reset reached during match -> leave to queue")
		return "leave"
	end
	Why("decide:replay", "match kind %s: nothing due - replaying loop", Kind)
	return "replay"
end

function Match.Finish()
	local Current = State.Current
	if Current and Current.Kind == "challenge" and Current.Mode and Current.Uuid then
		State.Clear[Current.Mode] = Current.Uuid
		SaveState()
		Log("challenge %s (%s) marked done", Current.Mode, tostring(Current.Uuid))
	end
	task.wait(2)
	local Decision = Match.Decide()
	LogT("End", "decision=%s", Decision)
	if Decision == "replay" then
		Util.Fire("set_game_finished_vote", "replay")
	else
		Util.Fire("teleport_back_to_lobby")
	end
	local Deadline = os.clock() + 15
	while os.clock() < Deadline do
		if Match.Active() or not Match.Finished() then
			return
		end
		task.wait(0.5)
	end
	Log("still on the end screen - forcing the lobby")
	Util.Fire("teleport_back_to_lobby")
	RejoinThisPlace()
end

function Match.Run()
	LogT("Match", "entered match mode | kind=%s level=%s",
		tostring(Match.RunKind()), tostring(Loader.LevelData and Loader.LevelData.id))
	if Config.FpsBoost then
		task.spawn(function()
			local Ok, Err = pcall(Fps.Apply)
			if not Ok then
				Log("fps boost error: %s", tostring(Err))
			end
		end)
	end
	Match.Init()
	Match.Settings()
	GameSettings.Ensure("Match")
	local LastSettings = os.clock()
	task.spawn(function()
		for Attempt = 1, 12 do
			if Util.Stopping() then
				return
			end
			Match.RefreshSlots()
			local Unknown = 0
			for Uuid in pairs(Match.Slots) do
				local UnitId = UnitIdForUuid(Uuid)
				if UnitId and not Match.GlobalCapOf(UnitId) and not Match.SpawnCap(UnitId, Uuid) then
					Unknown += 1
				end
			end
			if Util.Count(Match.Slots) > 0 then
				if Unknown == 0 then
					break
				end
				local Ok, Err = pcall(Match.DiscoverCaps)
				if not Ok then
					LogT("Caps", "discovery error: %s", tostring(Err))
				end
			end
			task.wait(2)
		end
		Match.CapsTried = true
	end)
	if Config.StatsOverlay then
		UI.Overlay()
	end

	if Config.VoteStart then
		task.spawn(function()
			while not Util.Stopping() do
				pcall(VoteStartTick)
				task.wait(0.1)
			end
		end)
	end

	local Handled = false
	local LoseVoteAt = 0
	local LastUi = 0
	local WasActive = false
	local WasFinished = false
	local PreGameSince = os.clock()
	Match.ResetSeen = false
	Match.HuntSeen = false
	Match.StartSlot = Lobby.Slot()

	while true do
		if os.clock() - LastSettings >= 15 then
			LastSettings = os.clock()
			GameSettings.Ensure("Match")
			SyncConfigFile()
		end
		if Env.AAKaitunStop then
			Log("stop flag set - exiting")
			return
		end
		pcall(Webhook.Check)
		pcall(Match.Votes)

		if Match.Active() then
			PreGameSince = os.clock()
			WasFinished = false
			if not WasActive then
				WasActive = true
				Handled = false
				LoseVoteAt = 0
				Match.Reset("new match")
				Match.ResetSeen = false
				Match.HuntSeen = false
				Match.StartSlot = Lobby.Slot()
			end
			if ResetMinuteOk() then
				Match.ResetSeen = true
			end
			if Lobby.NeedHunt() then
				Match.HuntSeen = true
			end
			local RunKind = Match.RunKind()
			local Gamemode = Loader.LevelData and Loader.LevelData._gamemode
			local IsChallenge = RunKind == "challenge" or Gamemode == "challenge"
			if os.clock() >= LoseVoteAt and Config.LoseWave > 0 and RunKind ~= "act6"
				and not IsChallenge then
				local Wave = Match.Wave()
				if Wave and Wave >= Config.LoseWave then
					LoseVoteAt = os.clock() + 5
					Util.Fire("vote_lose_game", true)
					LogT("Vote", "lose at wave %d", Wave)
				end
			end
			local Ok, Err = pcall(Match.Tick)
			if not Ok and os.clock() - LastUi > 10 then
				LastUi = os.clock()
				warn("[AA Kaitun] match tick: " .. tostring(Err))
			end
		else
			WasActive = false
			local Finished = Match.Finished()
			if WasFinished and not Finished then
				PreGameSince = os.clock()
			end
			WasFinished = Finished
			if not Finished and os.clock() - PreGameSince >= Config.MatchIdleTimeout then
				LogT("Match", "idle for %ds with no game start - rejoining this place",
					Config.MatchIdleTimeout)
				Util.Fire("teleport_back_to_lobby")
				task.wait(2)
				RejoinThisPlace()
				PreGameSince = os.clock()
			end
			if Finished and not Handled then
				Handled = true
				task.spawn(Match.Finish)
			end
		end
		task.wait(0.4)
	end
end

Env.AAKaitun = {
	Config = Config,
	State = State,
	Lobby = Lobby,
	Match = Match,
	Account = Account,
	SaveState = SaveState,
	Webhook = Webhook,
	WebhookTest = Webhook.Test,
}

local function Main()
	LoadState()
	Account.AntiAfk()
	while not Account.WaitSession(90) do
		if Util.Stopping() then
			return
		end
		warn("[AA Kaitun] profile never loaded - rejoining")
		RejoinThisPlace()
	end

	if Loader.IsLobby then
		Lobby.Run()
	else
		Match.Run()
	end
end

local Ok, Err = xpcall(Main, debug.traceback)
if not Ok then
	warn("[AA Kaitun] fatal: " .. tostring(Err))
	if not Env.AAKaitunStop then
		task.wait(10)
		RejoinThisPlace()
	end
end
State.Stopped = true
if RunningMarker then
	RunningMarker:Destroy()
end
