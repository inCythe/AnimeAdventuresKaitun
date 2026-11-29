-- auto_placev2 — standalone Anime Adventures auto-placer
-- Game: [UPD 21] Anime Adventures (match places, place id varies)
--
-- Paste this into your executor while IN A MATCH. It does not need the Kaitun
-- script, does not write any config/state files, and only reads
-- getgenv().Kaitun for the placement tunables (all optional).
--
-- Stop with: getgenv().AutoPlaceV2Stop = true

if not game:IsLoaded() then
	repeat
		task.wait()
	until game:IsLoaded()
end

local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")
local CollectionService = game:GetService("CollectionService")
local Player = Players.LocalPlayer
local PlayerGui = Player:WaitForChild("PlayerGui")

local Loader = require(RS:WaitForChild("src"):WaitForChild("Loader"))

local function SafeLoad(Kind, Name)
	local Ok, Result = pcall(function()
		return Loader[Kind](nil, Name)
	end)
	return Ok and Result or nil
end

local EndpointsClient
do
	local Deadline = os.clock() + 30
	repeat
		pcall(function()
			EndpointsClient = SafeLoad("load_client_service", "EndpointsClient")
		end)
		if EndpointsClient then
			break
		end
		task.wait(0.5)
	until os.clock() >= Deadline
end
if not EndpointsClient then
	warn("[auto_placev2] EndpointsClient never loaded - wrong game or stuck bootstrap")
	return
end

local InvokeServer = EndpointsClient.invoke_server
local Units = SafeLoad("load_data", "Units") or {}
local Attacks = SafeLoad("load_data", "Attacks") or {}
local GameplaySettings = SafeLoad("load_data", "GameplaySettings") or {}
local RarityTiers = type(GameplaySettings.RARITY_TIERS) == "table"
	and GameplaySettings.RARITY_TIERS or {}

-- configuration: getgenv().Kaitun values override the defaults -------------
local User = type(getgenv().Kaitun) == "table" and getgenv().Kaitun or {}
local function Num(Value, Default)
	local N = tonumber(Value)
	return N ~= nil and N or Default
end
local Config = {
	Percent = Num(User.Percent, 5),
	NodeSpacing = Num(User.NodeSpacing, 2.5),
	RadiusGround = Num(User.RadiusGround, 40),
	RadiusHill = Num(User.RadiusHill, 40),
	RadiusFarm = Num(User.RadiusFarm, 10),
	FarmTerrain = type(User.FarmTerrain) == "string" and User.FarmTerrain or "ground",
	DefaultRange = Num(User.DefaultRange, 8),
	RangeSafety = Num(User.RangeSafety, 0.8),
	MaxPlaceRadius = Num(User.MaxPlaceRadius, 28),
	MaxFarmPlaceRadius = Num(User.MaxFarmPlaceRadius, 45),
	MinCombatFirst = Num(User.MinCombatFirst, 2),
	FarmQuota = Num(User.FarmQuota, 3),
	ClaimSeconds = Num(User.ClaimSeconds, 3),
	RejectCooldown = Num(User.RejectCooldown, 10),
	BlockedCooldown = Num(User.BlockedCooldown, 20),
	RescanAfterFails = Num(User.RescanAfterFails, 3),
	UpgradesPerTick = Num(User.UpgradesPerTick, 3),
	ActionDelay = Num(User.ActionDelay, 0.5),
}

local function Log(Format, ...)
	print(("[auto_placev2] " .. Format):format(...))
end
local function LogT(Tag, Format, ...)
	print(("[auto_placev2][%s] " .. Format):format(Tag, ...))
end

-- small util layer ----------------------------------------------------------
local Util = {}
local C2S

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

function Util.Endpoint(Name)
	if not C2S or not C2S.Parent then
		local Root = RS:FindFirstChild("endpoints")
		C2S = Root and Root:FindFirstChild("client_to_server")
	end
	return C2S and C2S:FindFirstChild(Name) or nil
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

function Util.LookAt(Position, Target)
	local Flat = Vector3.new(Target.X, Position.Y, Target.Z)
	if (Flat - Position).Magnitude < 0.05 then
		return CFrame.new(Position)
	end
	return CFrame.lookAt(Position, Flat)
end

local Account = {}
function Account.Profile()
	local Session = EndpointsClient.session
	return Session and Session.profile_data or {}
end
function Account.Collection()
	return Account.Profile().collection or {}
end
function Account.Money()
	local Stats = Player:FindFirstChild("_stats")
	local Value = Stats and Stats:FindFirstChild("resource")
	return Value and tonumber(Value.Value) or 0
end

-- match-only settings (matches the Kaitun match settings) -------------------
local function SettingValue(Name)
	local Folder = Player:FindFirstChild("_settings")
	local Value = Folder and Folder:FindFirstChild(Name)
	if Value and Value:IsA("ValueBase") then
		return Value.Value
	end
	return nil
end

local function EnsureMatchSettings()
	local Ep = Util.Endpoint("toggle_setting")
	if not Ep or not Ep:IsA("RemoteFunction") then
		return
	end
	local Wanted = {
		{ "disable_effects", true },
		{ "show_overheads", false },
		{ "disable_auto_open_overhead", true },
		{ "show_all_unit_health", false },
	}
	for _, Entry in ipairs(Wanted) do
		if SettingValue(Entry[1]) ~= Entry[2] then
			local Ok, Result = Util.Call(5, Ep.InvokeServer, Ep, Entry[1], Entry[2])
			if Ok and Result ~= false then
				LogT("Settings", "%s = %s", Entry[1], tostring(Entry[2]))
			end
			task.wait(0.15)
		end
	end
end

-- ===========================================================================
-- auto place
-- ===========================================================================
local Match = {}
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
Match.Cache = setmetatable({}, { __mode = "k" })
Match.Pending = {}
Match.Fails = 0
Match.Need = true
Match.Tries = 0
Match.LastScan = -100
Match.LastMapId = nil
Match.LastAction = 0

local LastWhy = {}
local function Why(Key, Format, ...)
	local Now = os.clock()
	if Now - (LastWhy[Key] or 0) >= 5 then
		LastWhy[Key] = Now
		LogT("Note", Format, ...)
	end
end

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

-- unit data -----------------------------------------------------------------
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

local function RangeOf(UnitId)
	local Def = Units[UnitId]
	return tonumber(type(Def) == "table" and Def.range) or Config.DefaultRange
end

local function TierOf(UnitId)
	local Def = Units[UnitId]
	local Tier = type(Def) == "table" and RarityTiers[Def.rarity] or nil
	return type(Tier) == "number" and Tier or -1
end

local function CanPlaceOn(UnitId, Kind)
	local Def = Units[UnitId]
	if type(Def) ~= "table" then
		return Kind == "ground"
	end
	if Def.hybrid_placement == true then
		return true
	end
	return (Def.hill_unit == true) == (Kind == "hill")
end

local function UnitCost(UnitId)
	local Def = Units[UnitId]
	return type(Def) == "table" and tonumber(Def.cost) or nil
end

local function NextUpgradeCost(UnitId, Level)
	local Def = Units[UnitId]
	if type(Def) ~= "table" or type(Def.upgrade) ~= "table" then
		return nil
	end
	local Entry = Def.upgrade[Level + 1]
	return type(Entry) == "table" and tonumber(Entry.cost) or nil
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

-- placed units --------------------------------------------------------------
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

local function Models()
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

local function Money()
	local Raw = Account.Money()
	if not Raw then
		return nil
	end
	local Now = os.clock()
	local Held = 0
	for Index = #Match.Pending, 1, -1 do
		local Spend = Match.Pending[Index]
		if Now - Spend.At > 2 or Raw < Spend.Before then
			table.remove(Match.Pending, Index)
		else
			Held += Spend.Cost
		end
	end
	return math.max(0, Raw - Held)
end

local function CanAct()
	return os.clock() - Match.LastAction >= Config.ActionDelay
end

local function Reserve(Cost)
	Match.Pending[#Match.Pending + 1] = {
		Cost = Cost, Before = Account.Money() or 0, At = os.clock(),
	}
	Match.LastAction = os.clock()
end

-- priority ------------------------------------------------------------------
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

local function BuildPriority()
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
				local Dps, Range = EffectiveDps(UnitId, MaxLevel(UnitId))
				Score = Dps * Range
			end
			List[#List + 1] = {
				Uuid = Entry.Uuid, UnitId = UnitId, Farm = Farm,
				Tier = TierOf(UnitId), Score = Score,
			}
		end
	end
	table.sort(List, function(A, B)
		if A.Farm ~= B.Farm then return not A.Farm end
		if A.Tier ~= B.Tier then return A.Tier > B.Tier end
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

local function RefreshSlots()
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

local function DiscoverCaps()
	local GuiService = game:GetService("GuiService")
	local VIM = game:GetService("VirtualInputManager")
	local function IsSelected(UnitId)
		local Now = Match.Grid and Match.Grid.unit_id or nil
		if not Now then return false end
		if tostring(Now):lower() == tostring(UnitId):lower() then return true end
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
	local Resolved = 0
	for Uuid, Slot in pairs(Match.Slots) do
		if Match.Caps[Uuid] == nil then
			local UnitId = UnitIdForUuid(Uuid)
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
							if Value then Max = Value; break end
						end
					end
				end)
				if Max then
					Match.Caps[Uuid] = Max
					Resolved += 1
					LogT("Caps", "%s [%s] = %d", tostring(UnitId), tostring(Uuid):sub(1, 8), Max)
				end
			end
			Deselect()
		end
	end
	pcall(function() GuiService.SelectedObject = nil end)
	Deselect()
	LogT("Caps", "resolved %d/%d", Resolved, Util.Count(Match.Slots))
end

local function SpawnCap(UnitId, Uuid)
	local Slot = Uuid and Match.Slots[Uuid] or nil
	if Slot then
		local Main = Slot:FindFirstChild("Main")
		local Icons = Main and Main:FindFirstChild("TraitIcons")
		local Unique = Icons and Icons:FindFirstChild("unique")
		if Unique and Unique:IsA("GuiObject") and Unique.Visible then
			return 1
		end
	end
	if Uuid and Match.Caps[Uuid] then
		return Match.Caps[Uuid]
	end
	local Def = Units[UnitId]
	if type(Def) == "table" and type(Def.spawn_cap) == "number" then
		return Def.spawn_cap
	end
	return nil
end

local UnitIdForModel

local function Counts()
	local Out, Combat, Farms = {}, 0, 0
	for _, Model in ipairs(Models()) do
		local UnitId = UnitIdForModel(Model)
		if UnitId then
			Out[UnitId] = (Out[UnitId] or 0) + 1
			if IsFarm(UnitId) then Farms += 1 else Combat += 1 end
		end
	end
	return Out, Combat, Farms
end

UnitIdForModel = function(Model)
	local Cached = Match.Cache[Model]
	if Cached then return Cached end
	local Id
	local Uuid = StatValue(Model, "uuid")
	if Uuid then Id = UnitIdForUuid(tostring(Uuid)) end
	if not Id then
		local Raw = StatValue(Model, "id")
		if type(Raw) == "string" and Units[Raw] then Id = Raw end
	end
	if not Id and Units[Model.Name] then Id = Model.Name end
	if Id then Match.Cache[Model] = Id end
	return Id
end

-- lane geometry -------------------------------------------------------------
local function GetPaths()
	local Out = {}
	local Cache = Match.Paths and Match.Paths.PATH_CACHE
	if type(Cache) ~= "table" then return Out end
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
	if #Out == 0 then Collect(false) end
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

local function PathDistanceXZ(Position)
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
			if D2 < Best then Best = D2 end
		end
	end
	return math.sqrt(Best)
end

local function TerrainKind(Hit)
	local Core = Match.Core
	if not Hit or Hit.Name == "_donotplace" then return nil end
	if Core.HillRaycastParts and Hit:IsDescendantOf(Core.HillRaycastParts) then return "hill" end
	if Core.GroundRaycastParts and Hit:IsDescendantOf(Core.GroundRaycastParts) then return "ground" end
	return nil
end

local function DistToPartXZ(Position, Part)
	local Local = Part.CFrame:PointToObjectSpace(Position)
	local Half = Part.Size / 2
	local Closest = Part.CFrame:PointToWorldSpace(Vector3.new(
		math.clamp(Local.X, -Half.X, Half.X),
		math.clamp(Local.Y, -Half.Y, Half.Y),
		math.clamp(Local.Z, -Half.Z, Half.Z)))
	local Dx, Dz = Closest.X - Position.X, Closest.Z - Position.Z
	return math.sqrt(Dx * Dx + Dz * Dz)
end

local function NearRoad(Position, RoadParts)
	for _, Part in ipairs(RoadParts) do
		if DistToPartXZ(Position, Part) <= 0.01 then return true end
	end
	return false
end

local ProbeSize = Vector3.new(0.05, 2.7, 0.05)
local function BlockProbe(Positions)
	local Bounds = RS:FindFirstChild("_bounds")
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
	Probe.Name = "AutoPlaceV2_Probe"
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
		if Item then Filter[#Filter + 1] = Item end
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
	for _, Part in ipairs(Restored) do Part.CanQuery = false end
	if Moved and Bounds and OriginalParent then Bounds.Parent = OriginalParent end
	return Results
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
				local Hit = Match.Core.raycast(Center + Vector3.new(Gx, RayHeight, Gz),
					Vector3.new(0, -RayHeight * 2, 0))
				local Kind = Hit and TerrainKind(Hit.Instance)
				local NodeRadius = Kind == "hill" and Config.RadiusHill or Config.RadiusGround
				local KindOk = D2 <= NodeRadius * NodeRadius
				local FarmZone = Kind == "ground" and D2 > Config.RadiusGround * Config.RadiusGround
					and D2 <= FarmOuter * FarmOuter
				if Kind and (KindOk or FarmZone)
					and Match.Core.is_valid_raycast_hit(Hit.Instance, HybridDef)
					and not NearRoad(Hit.Position, RoadParts) then
					Nodes[#Nodes + 1] = {
						Kind = Kind, Valid = true, KindOk = KindOk, FarmZone = FarmZone,
						Gx = Gx, Gz = Gz, Dist = math.sqrt(D2),
						Position = Hit.Position, Face = Face,
					}
				end
			end
		end
	end
	return Nodes
end

local function Rescan()
	local RoadParts = {}
	local Road = workspace:FindFirstChild("_road")
	if Road then
		for _, Part in ipairs(Road:GetDescendants()) do
			if Part:IsA("BasePart") then RoadParts[#RoadParts + 1] = Part end
		end
	end
	local Paths = GetPaths()
	local Lines = {}
	for _, Path in ipairs(Paths) do
		local Line = {}
		for _, Point in ipairs(Path.Points) do Line[#Line + 1] = Point.position end
		if #Line > 1 then Lines[#Lines + 1] = Line end
	end
	if #Lines == 0 then return 0 end
	Match.Lines = Lines
	local Nodes = {}
	for _, Path in ipairs(Paths) do
		if #Path.Points > 1 then
			local Distance = Path.Total * math.clamp(Config.Percent, 0, 100) / 100
			local Center = PointAtDistance(Path.Points, Distance)
			local Face = PointAtDistance(Path.Points, math.max(0, Distance - 15))
			local Lane = ScanCircle(Center, Face, RoadParts)
			local Positions = {}
			for Index, Node in ipairs(Lane) do Positions[Index] = Node.Position end
			if #Positions > 0 then
				local Results = BlockProbe(Positions)
				for Index, Node in ipairs(Lane) do
					Node.Valid = not Results[Index]
					Node.PathDist = PathDistanceXZ(Node.Position)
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

local function Scan()
	local Missing = Match.Need or #Match.Nodes == 0
	local TooMany = Match.Fails >= Config.RescanAfterFails
	if not Missing and not TooMany then return end
	local Wait = Missing and (Match.Tries < 15 and 2 or 10) or 15
	if os.clock() - Match.LastScan < Wait then return end
	Match.LastScan = os.clock()
	Match.Tries += 1
	Match.Fails = 0
	local Ok, Count = pcall(Rescan)
	if not Ok then
		warn("[auto_placev2] scan error: " .. tostring(Count))
		return
	end
	if Count > 0 then Match.Tries = 0 end
end

-- occupancy -----------------------------------------------------------------
local function CirclesNow()
	local Out = {}
	local function Add(Model)
		local Hitbox = Model:FindFirstChild("_hitbox", true)
		if Hitbox and Hitbox:IsA("BasePart") then
			Out[#Out + 1] = {
				X = Hitbox.Position.X, Z = Hitbox.Position.Z,
				R = math.max(Hitbox.Size.Y, Hitbox.Size.Z) / 2 + 0.35,
			}
		end
	end
	for _, Model in ipairs(Models()) do Add(Model) end
	return Out
end

local function PointOccupied(Position)
	for _, Circle in ipairs(Match.Circles) do
		local Dx, Dz = Position.X - Circle.X, Position.Z - Circle.Z
		if Dx * Dx + Dz * Dz <= Circle.R * Circle.R then return true end
	end
	return false
end

local function Claim(Node, Seconds)
	Match.Claims[Node] = os.clock() + (Seconds or Config.ClaimSeconds)
end

local function Busy(Node)
	local Expiry = Match.Claims[Node]
	if Expiry then
		if Expiry > os.clock() then return true end
		Match.Claims[Node] = nil
	end
	return Match.Occupied[Node] == true
end

local function RefreshOccupied()
	Match.Circles = CirclesNow()
	local Occupied = {}
	for _, Node in ipairs(Match.Nodes) do
		for _, Circle in ipairs(Match.Circles) do
			local Dx, Dz = Node.Position.X - Circle.X, Node.Position.Z - Circle.Z
			if Dx * Dx + Dz * Dz <= Circle.R * Circle.R then
				Occupied[Node] = true
				break
			end
		end
	end
	for Node in pairs(Occupied) do Match.Claims[Node] = nil end
	Match.Occupied = Occupied
end

local function NearestNode(Position)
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

local function ShortId(Uuid)
	return tostring(Uuid or "?"):sub(1, 8)
end

local function CopyPos(Model)
	local Hitbox = Model:FindFirstChild("_hitbox", true)
	if Hitbox and Hitbox:IsA("BasePart") then return Hitbox.Position end
	local Ok, Cf = pcall(function() return Model:GetPivot() end)
	return Ok and Cf and Cf.Position or nil
end

local function PickNode(UnitId, Farm)
	local Best, BestScore
	for _, Node in ipairs(Match.Nodes) do
		if Node.Valid and not Busy(Node) then
			local TerrainOk = Farm and Node.Kind == Config.FarmTerrain
				or (not Farm and CanPlaceOn(UnitId, Node.Kind))
			local ZoneOk = Farm and (Node.FarmZone and Node.Dist <= Config.MaxFarmPlaceRadius)
				or (not Farm and Node.KindOk)
			if TerrainOk and ZoneOk then
				local Score
				if Farm then
					Score = -Node.Dist + (Node.FarmZone and 25 or 0)
				elseif Node.PathDist > RangeOf(UnitId) then
					Score = -1000 - (Node.PathDist - RangeOf(UnitId)) * 10 - Node.Dist * 0.1
				else
					Score = -Node.Dist - Node.PathDist * 0.25
					if Node.PathDist > RangeOf(UnitId) * Config.RangeSafety then Score -= 40 end
					if Node.Dist > Config.MaxPlaceRadius then
						Score -= 300 + (Node.Dist - Config.MaxPlaceRadius)
					end
				end
				if not BestScore or Score > BestScore then Best, BestScore = Node, Score end
			end
		end
	end
	return Best
end

local function TryPlace(Entry)
	local Tag = Entry.UnitId .. " [" .. ShortId(Entry.Uuid) .. "]"
	if not CanAct() then
		Why("delay", "place %s: waiting action delay", Tag)
		return false
	end
	local Node = PickNode(Entry.UnitId, Entry.Farm)
	if not Node then
		Why("node:" .. Entry.UnitId, "place %s: no valid free node", Tag)
		return false
	end
	local Cf = Util.LookAt(Node.Position, Node.Face)
	if Match.Grid and Match.Grid.get_closest_grid_point then
		local Ok, Snapped = pcall(Match.Grid.get_closest_grid_point, Cf)
		if Ok and typeof(Snapped) == "CFrame" then Cf = Snapped end
	end
	local Landing = NearestNode(Cf.Position)
	if Landing and Busy(Landing) then return false end
	if PointOccupied(Cf.Position) then return false end
	local Cost = UnitCost(Entry.UnitId)
	if not Cost then return false end
	local MoneyBefore = Money() or 0
	if MoneyBefore < Cost then return false end
	if BlockProbe({ Cf.Position })[1] == true then
		Claim(Node, Config.BlockedCooldown)
		return false
	end
	Reserve(Cost)
	local Before = #Models()
	local Ok, Result = Util.Call(10, InvokeServer, "spawn_unit", Entry.Uuid, Cf)
	if not Ok or Result == false then
		Claim(Node, Config.RejectCooldown)
		Why("reject:place:" .. Entry.UnitId, "place %s: rejected (%s)", Tag, tostring(Result))
		return false
	end
	local Deadline = os.clock() + 1
	repeat
		task.wait(0.1)
	until #Models() > Before or os.clock() >= Deadline
	Claim(Node, Config.ClaimSeconds)
	if Landing then Claim(Landing, Config.ClaimSeconds) end
	LogT("Place", "%s placed | cost %d | money %d -> %d", Tag, Cost, MoneyBefore, Money() or 0)
	return true
end

local function PlaceTick()
	local _, Combat, Farms = Counts()
	local FarmsAllowed = Combat >= Config.MinCombatFirst and Farms < Config.FarmQuota
	local MoneyNow = Money() or 0
	for _, Entry in ipairs(Match.Priority) do
		local Cap = SpawnCap(Entry.UnitId, Entry.Uuid)
		if Cap and (Counts()[Entry.UnitId] or 0) < Cap and (not Entry.Farm or FarmsAllowed) then
			local Cost = UnitCost(Entry.UnitId)
			if Cost and MoneyNow >= Cost then
				return TryPlace(Entry)
			end
		end
	end
	return false
end

-- upgrades ------------------------------------------------------------------
local function OrderUpgradeCandidates(Candidates)
	local Pending = {}
	for Index, Candidate in ipairs(Candidates) do Pending[Index] = Candidate end
	local Picks, Ordered = {}, {}
	while #Pending > 0 do
		local BestIndex
		for Index, Candidate in ipairs(Pending) do
			local Best = BestIndex and Pending[BestIndex]
			local Picked = Picks[Candidate.UnitId] or 0
			local BestPicked = Best and (Picks[Best.UnitId] or 0) or 0
			if not Best or Candidate.Level < Best.Level
				or (Candidate.Level == Best.Level and Picked < BestPicked)
				or (Candidate.Level == Best.Level and Picked == BestPicked and Candidate.Rank < Best.Rank) then
				BestIndex = Index
			end
		end
		local Chosen = table.remove(Pending, BestIndex)
		Picks[Chosen.UnitId] = (Picks[Chosen.UnitId] or 0) + 1
		Ordered[#Ordered + 1] = Chosen
	end
	return Ordered
end

local function UpgradeTick()
	if not CanAct() then return 0 end
	local Candidates = {}
	local Owned = Account.Collection().owned_units or {}
	for _, Model in ipairs(Models()) do
		local Uuid = StatValue(Model, "uuid")
		if Uuid and type(Owned[tostring(Uuid)]) ~= "table" then continue end
		local UnitId = UnitIdForModel(Model)
		local Level = tonumber(StatValue(Model, "upgrade"))
		local Max = tonumber(StatValue(Model, "max_upgrade"))
		if UnitId and Level and (not Max or Level < Max) and NextUpgradeCost(UnitId, Level) then
			local Pos = CopyPos(Model)
			Candidates[#Candidates + 1] = {
				Model = Model, Uuid = tostring(Uuid or "?"), UnitId = UnitId,
				Key = Pos and string.format("%.1f,%.1f", Pos.X, Pos.Z) or tostring(Model):sub(-8),
				Level = Level, Rank = Match.Rank[UnitId] or 99,
			}
		end
	end
	local MoneyNow = Money() or 0
	local Chosen, ChosenCost, ChosenLevel
	for _, Entry in ipairs(OrderUpgradeCandidates(Candidates)) do
		local LiveLevel = tonumber(StatValue(Entry.Model, "upgrade"))
		if LiveLevel and Entry.Model.Parent then
			local LiveMax = tonumber(StatValue(Entry.Model, "max_upgrade"))
			local Cost = (not LiveMax or LiveLevel < LiveMax)
				and NextUpgradeCost(Entry.UnitId, LiveLevel) or nil
			if Cost and MoneyNow >= Cost then
				Chosen, ChosenCost, ChosenLevel = Entry, Cost, LiveLevel
				break
			end
		end
	end
	if not Chosen then return 0 end
	Reserve(ChosenCost)
	local Ok, Result = pcall(function()
		return InvokeServer("upgrade_unit_ingame", Chosen.Model)
	end)
	if Ok and Result ~= false then
		LogT("Upgrade", "%s %d -> %d | cost %d", Chosen.UnitId,
			ChosenLevel, ChosenLevel + 1, ChosenCost)
		return 1
	end
	return 0
end

local function Reset(Reason)
	Match.Nodes = {}
	Match.Lines = {}
	Match.Claims = {}
	Match.Occupied = {}
	Match.Circles = {}
	Match.Priority = {}
	Match.Rank = {}
	Match.Cache = setmetatable({}, { __mode = "k" })
	Match.Need = true
	Match.Tries = 0
	Match.LastScan = -100
	Match.Fails = 0
	Match.Pending = {}
	Match.LastAction = 0
	LastWhy = {}
	LogT("Scan", "new map (%s) - state reset", tostring(Reason))
end

local function Tick()
	if not Match.Core then return end
	local MapId = tostring((Loader.LevelData and Loader.LevelData.id) or "")
	if MapId ~= "" and Match.LastMapId and MapId ~= Match.LastMapId then
		Reset("map changed")
	end
	Match.LastMapId = MapId
	Scan()
	if #Match.Nodes == 0 then return end
	RefreshOccupied()
	BuildPriority()
	RefreshSlots()
	local _, _, Farms = Counts()
	if Farms < Config.FarmQuota then
		-- initial cap discovery for newly equipped slots
		task.spawn(DiscoverCaps)
	end
	if PlaceTick() then return end
	UpgradeTick()
end

-- entry ---------------------------------------------------------------------
Log("[auto_placev2] loaded - waiting for a match")

if not Loader.IsLobby then
	Match.Init()
	EnsureMatchSettings()
	task.spawn(function()
		for Attempt = 1, 12 do
			RefreshSlots()
			DiscoverCaps()
			if Util.Count(Match.Slots) > 0 then
				break
			end
			task.wait(2)
		end
	end)
end

while true do
	if getgenv().AutoPlaceV2Stop then
		Log("[auto_placev2] stop flag set - exiting")
		break
	end
	if Loader.IsLobby then
		task.wait(2)
	else
		if not Match.Core then
			Match.Init()
			EnsureMatchSettings()
		end
		pcall(Tick)
		task.wait(0.4)
	end
end
