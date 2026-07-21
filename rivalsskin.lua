local SOURCE = [==[
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TeleportService = game:GetService("TeleportService")
local HttpService = game:GetService("HttpService")
local UserInputService = game:GetService("UserInputService")
local VirtualUser = game:GetService("VirtualUser")
local CoreGui = game:GetService("CoreGui")

local LocalPlayer = Players.LocalPlayer
while not LocalPlayer do
	Players:GetPropertyChangedSignal("LocalPlayer"):Wait()
	LocalPlayer = Players.LocalPlayer
end
local Env = (getgenv and getgenv()) or _G
local BOUNTY_THRESHOLD = 100000
local ARREST_SECONDS = 4
local EMPTY_SERVER_TIMEOUT = 4
local SERVER_SEARCH_PAGE_LIMIT = 8
local SERVER_SEARCH_TARGET = 12
local LOW_SERVER_MAX_OCCUPANCY = 0.40
local LOW_SERVER_MAX_PLAYERS = 3
local SERVER_REVISIT_COOLDOWN = 60 * 60
local TOTAL_KEY = "SecurityArrestTotalEarned"
local VISITED_KEY = "SecurityArrestVisitedServers"
local HOP_MODE_KEY = "SecurityArrestHopMode"
local GUI_NAME = "SecurityArrestDashboard"

if type(Env.SecurityArrestController) == "table" and type(Env.SecurityArrestController.Shutdown) == "function" then
	pcall(Env.SecurityArrestController.Shutdown)
end

local Controller = {
	Running = true,
	Connections = {},
	CurrentTarget = nil,
	CompletionSerial = 0,
	IgnoredTargets = {},
	LastRenderKey = nil,
	Hopping = false,
	HopStartedAt = 0,
}
Env.SecurityArrestController = Controller

local Remotes = ReplicatedStorage:WaitForChild("Remotes")
local RequestStartJobSession = Remotes:WaitForChild("RequestStartJobSession")
local RequestArrestCriminal = Remotes:WaitForChild("RequestArrestCriminal")
local NotifyStartArresting = Remotes:WaitForChild("NotifyStartArresting")
local NotifyStopArresting = Remotes:WaitForChild("NotifyStopArresting")
local LocalSecurityArrestCompleted = Remotes:WaitForChild("LocalSecurityArrestCompleted")

pcall(RequestStartJobSession.FireServer, RequestStartJobSession, "Security", "jobPad")

local Stats = ReplicatedStorage:WaitForChild("Stats")

local function connect(signal, callback)
	local connection = signal:Connect(callback)
	table.insert(Controller.Connections, connection)
	return connection
end

connect(LocalPlayer.Idled, function()
	pcall(function()
		VirtualUser:CaptureController()
		VirtualUser:ClickButton2(Vector2.new(0, 0))
	end)
end)

local function make(className, properties, parent)
	local object = Instance.new(className)
	for key, value in pairs(properties or {}) do
		object[key] = value
	end
	object.Parent = parent
	return object
end

local function corner(parent, radius)
	return make("UICorner", { CornerRadius = UDim.new(0, radius or 6) }, parent)
end

local oldGui = CoreGui:FindFirstChild(GUI_NAME)
if oldGui then
	oldGui:Destroy()
end

local gui = make("ScreenGui", {
	Name = GUI_NAME,
	ResetOnSpawn = false,
	IgnoreGuiInset = true,
	ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
}, nil)

local guiParent = CoreGui
local parentOk = pcall(function()
	gui.Parent = guiParent
end)
if not parentOk then
	gui.Parent = LocalPlayer:WaitForChild("PlayerGui")
end

local main = make("Frame", {
	Name = "Main",
	Size = UDim2.fromOffset(350, 360),
	Position = UDim2.new(0, 24, 0.5, -180),
	BackgroundColor3 = Color3.fromRGB(20, 23, 29),
	BorderSizePixel = 0,
}, gui)
corner(main, 7)
make("UIStroke", { Color = Color3.fromRGB(62, 69, 82), Thickness = 1 }, main)

local header = make("Frame", {
	Size = UDim2.new(1, 0, 0, 42),
	BackgroundColor3 = Color3.fromRGB(29, 34, 42),
	BorderSizePixel = 0,
}, main)
corner(header, 7)
make("Frame", {
	Position = UDim2.new(0, 0, 1, -7),
	Size = UDim2.new(1, 0, 0, 7),
	BackgroundColor3 = header.BackgroundColor3,
	BorderSizePixel = 0,
}, header)

make("Frame", {
	Position = UDim2.fromOffset(12, 12),
	Size = UDim2.fromOffset(5, 18),
	BackgroundColor3 = Color3.fromRGB(55, 190, 120),
	BorderSizePixel = 0,
}, header)

make("TextLabel", {
	Position = UDim2.fromOffset(26, 0),
	Size = UDim2.new(1, -100, 1, 0),
	BackgroundTransparency = 1,
	Font = Enum.Font.GothamSemibold,
	Text = "SECURITY OPERATIONS",
	TextColor3 = Color3.fromRGB(238, 242, 247),
	TextSize = 13,
	TextXAlignment = Enum.TextXAlignment.Left,
}, header)

local minimizeButton = make("TextButton", {
	Position = UDim2.new(1, -68, 0, 7),
	Size = UDim2.fromOffset(28, 28),
	BackgroundColor3 = Color3.fromRGB(43, 49, 59),
	BorderSizePixel = 0,
	Font = Enum.Font.GothamBold,
	Text = "_",
	TextColor3 = Color3.fromRGB(200, 207, 218),
	TextSize = 15,
}, header)
corner(minimizeButton, 5)

local closeButton = make("TextButton", {
	Position = UDim2.new(1, -35, 0, 7),
	Size = UDim2.fromOffset(28, 28),
	BackgroundColor3 = Color3.fromRGB(90, 43, 49),
	BorderSizePixel = 0,
	Font = Enum.Font.GothamBold,
	Text = "X",
	TextColor3 = Color3.fromRGB(255, 220, 223),
	TextSize = 12,
}, header)
corner(closeButton, 5)

local body = make("Frame", {
	Position = UDim2.fromOffset(0, 42),
	Size = UDim2.new(1, 0, 1, -42),
	BackgroundTransparency = 1,
}, main)

local statusLabel = make("TextLabel", {
	Position = UDim2.fromOffset(14, 10),
	Size = UDim2.new(1, -28, 0, 30),
	BackgroundColor3 = Color3.fromRGB(35, 40, 49),
	BorderSizePixel = 0,
	Font = Enum.Font.GothamMedium,
	Text = "Checking for criminals",
	TextColor3 = Color3.fromRGB(109, 217, 163),
	TextSize = 12,
	TextXAlignment = Enum.TextXAlignment.Left,
}, body)
corner(statusLabel, 5)
make("UIPadding", { PaddingLeft = UDim.new(0, 10), PaddingRight = UDim.new(0, 10) }, statusLabel)

local earnedLabel = make("TextLabel", {
	Position = UDim2.fromOffset(14, 49),
	Size = UDim2.new(0.5, -18, 0, 45),
	BackgroundColor3 = Color3.fromRGB(27, 31, 38),
	BorderSizePixel = 0,
	Font = Enum.Font.GothamBold,
	Text = "EARNED\n$0",
	TextColor3 = Color3.fromRGB(238, 242, 247),
	TextSize = 13,
}, body)
corner(earnedLabel, 5)

local countLabel = make("TextLabel", {
	Position = UDim2.new(0.5, 4, 0, 49),
	Size = UDim2.new(0.5, -18, 0, 45),
	BackgroundColor3 = Color3.fromRGB(27, 31, 38),
	BorderSizePixel = 0,
	Font = Enum.Font.GothamBold,
	Text = "OUTLAWS 0\nELIGIBLE 0",
	TextColor3 = Color3.fromRGB(238, 242, 247),
	TextSize = 12,
}, body)
corner(countLabel, 5)

local targetLabel = make("TextLabel", {
	Position = UDim2.fromOffset(14, 102),
	Size = UDim2.new(1, -28, 0, 22),
	BackgroundTransparency = 1,
	Font = Enum.Font.GothamMedium,
	Text = "Target: none",
	TextColor3 = Color3.fromRGB(178, 187, 200),
	TextSize = 11,
	TextXAlignment = Enum.TextXAlignment.Left,
	TextTruncate = Enum.TextTruncate.AtEnd,
}, body)

local progressBack = make("Frame", {
	Position = UDim2.fromOffset(14, 128),
	Size = UDim2.new(1, -28, 0, 6),
	BackgroundColor3 = Color3.fromRGB(43, 48, 58),
	BorderSizePixel = 0,
}, body)
corner(progressBack, 3)
local progressFill = make("Frame", {
	Size = UDim2.fromScale(0, 1),
	BackgroundColor3 = Color3.fromRGB(55, 190, 120),
	BorderSizePixel = 0,
}, progressBack)
corner(progressFill, 3)

make("TextLabel", {
	Position = UDim2.fromOffset(14, 143),
	Size = UDim2.new(1, -28, 0, 20),
	BackgroundTransparency = 1,
	Font = Enum.Font.GothamSemibold,
	Text = "CRIMINALS IN SERVER",
	TextColor3 = Color3.fromRGB(128, 139, 154),
	TextSize = 10,
	TextXAlignment = Enum.TextXAlignment.Left,
}, body)

local list = make("ScrollingFrame", {
	Position = UDim2.fromOffset(14, 166),
	Size = UDim2.new(1, -28, 1, -178),
	BackgroundColor3 = Color3.fromRGB(24, 28, 34),
	BorderSizePixel = 0,
	ScrollBarThickness = 3,
	ScrollBarImageColor3 = Color3.fromRGB(85, 96, 112),
	CanvasSize = UDim2.new(),
	AutomaticCanvasSize = Enum.AutomaticSize.Y,
}, body)
corner(list, 5)
local listLayout = make("UIListLayout", {
	Padding = UDim.new(0, 4),
	SortOrder = Enum.SortOrder.LayoutOrder,
}, list)
make("UIPadding", {
	PaddingTop = UDim.new(0, 6),
	PaddingBottom = UDim.new(0, 6),
	PaddingLeft = UDim.new(0, 6),
	PaddingRight = UDim.new(0, 6),
}, list)

local dragStart
local startPosition
local dragging = false
connect(header.InputBegan, function(input)
	if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
		dragging = true
		dragStart = input.Position
		startPosition = main.Position
	end
end)
connect(UserInputService.InputChanged, function(input)
	if dragging and (input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch) then
		local delta = input.Position - dragStart
		main.Position = UDim2.new(startPosition.X.Scale, startPosition.X.Offset + delta.X, startPosition.Y.Scale, startPosition.Y.Offset + delta.Y)
	end
end)
connect(UserInputService.InputEnded, function(input)
	if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
		dragging = false
	end
end)

local minimized = false
connect(minimizeButton.MouseButton1Click, function()
	minimized = not minimized
	body.Visible = not minimized
	main.Size = minimized and UDim2.fromOffset(350, 42) or UDim2.fromOffset(350, 360)
	minimizeButton.Text = minimized and "+" or "_"
end)

local function setStatus(text, color)
	statusLabel.Text = tostring(text)
	statusLabel.TextColor3 = color or Color3.fromRGB(109, 217, 163)
end

local function setProgress(value)
	progressFill.Size = UDim2.fromScale(math.clamp(value or 0, 0, 1), 1)
end

local function formatMoney(value)
	local integer = math.floor(tonumber(value) or 0)
	local formatted = tostring(math.abs(integer))
	repeat
		local replaced, count = formatted:gsub("^(%d+)(%d%d%d)", "%1,%2")
		formatted = replaced
	until count == 0
	return (integer < 0 and "-$" or "$") .. formatted
end

local function getTeleportValue(key)
	local ok, value = pcall(function()
		return TeleportService:GetTeleportSetting(key)
	end)
	return ok and value or nil
end

local totalEarned = tonumber(Env.SecurityArrestPersistedTotal) or tonumber(getTeleportValue(TOTAL_KEY)) or 0
earnedLabel.Text = "EARNED\n" .. formatMoney(totalEarned)

local function getVisitedServers()
	local raw = Env.SecurityArrestVisited or getTeleportValue(VISITED_KEY)
	if type(raw) == "string" and raw ~= "" then
		local ok, decoded = pcall(HttpService.JSONDecode, HttpService, raw)
		if ok and type(decoded) == "table" then
			raw = decoded
		end
	end
	if type(raw) ~= "table" then
		return {}
	end
	local now = os.time()
	local normalized = {}
	for key, value in pairs(raw) do
		if type(key) == "string" and type(value) == "number" then
			normalized[key] = value
		elseif type(value) == "string" then
			normalized[value] = now
		elseif type(value) == "table" and type(value.id) == "string" then
			normalized[value.id] = tonumber(value.visitedAt) or now
		end
	end
	return normalized
end

local visitedServers = getVisitedServers()
local hopMode = "low"
local serverCache = Env.SecurityArrestServerCache
if type(serverCache) == "string" then
	local ok, decoded = pcall(HttpService.JSONDecode, HttpService, serverCache)
	serverCache = ok and decoded or nil
end
if type(serverCache) ~= "table" then
	serverCache = {}
end
local serverCacheAt = tonumber(Env.SecurityArrestServerCacheAt) or 0
local serverCursor = type(Env.SecurityArrestServerCursor) == "string" and Env.SecurityArrestServerCursor ~= "" and Env.SecurityArrestServerCursor or nil
local serverCacheCount = 0
for _ in pairs(serverCache) do
	serverCacheCount = serverCacheCount + 1
end

local function saveState()
	Env.SecurityArrestPersistedTotal = totalEarned
	Env.SecurityArrestVisited = visitedServers
	Env.SecurityArrestHopMode = hopMode
	Env.SecurityArrestServerCache = serverCache
	Env.SecurityArrestServerCacheAt = serverCacheAt
	Env.SecurityArrestServerCursor = serverCursor
	pcall(function()
		TeleportService:SetTeleportSetting(TOTAL_KEY, totalEarned)
		TeleportService:SetTeleportSetting(VISITED_KEY, HttpService:JSONEncode(visitedServers))
		TeleportService:SetTeleportSetting(HOP_MODE_KEY, hopMode)
	end)
end

local function addVisited(serverId)
	if not serverId or serverId == "" then
		return
	end
	visitedServers[serverId] = os.time()
end

local function removeVisited(serverId)
	if serverId then
		visitedServers[serverId] = nil
	end
end

local function isVisited(serverId)
	local visitedAt = tonumber(visitedServers[serverId])
	if not visitedAt then
		return false
	end
	if os.time() - visitedAt < SERVER_REVISIT_COOLDOWN then
		return true
	end
	visitedServers[serverId] = nil
	return false
end

local function pruneVisitedServers()
	local now = os.time()
	for serverId, visitedAt in pairs(visitedServers) do
		if type(serverId) ~= "string" or type(visitedAt) ~= "number" or now - visitedAt >= SERVER_REVISIT_COOLDOWN then
			visitedServers[serverId] = nil
		end
	end
end

local function getLocalStat(name)
	local folder = Stats:FindFirstChild(LocalPlayer.Name .. "'s Stats")
	local value = folder and folder:FindFirstChild(name)
	if value and value:IsA("ValueBase") then
		return value
	end
	local leaderstats = LocalPlayer:FindFirstChild("leaderstats")
	value = leaderstats and leaderstats:FindFirstChild(name)
	return value and value:IsA("ValueBase") and value or nil
end

local function parsePayout(text)
	local normalized = tostring(text or ""):lower():gsub(",", "")
	local amount = tonumber(normalized:match("([%d%.]+)"))
	if not amount then
		return nil
	end
	if normalized:find("k", 1, true) then
		amount = amount * 1000
	elseif normalized:find("m", 1, true) then
		amount = amount * 1000000
	end
	return math.floor(amount + 0.5)
end

local function getOverheadPart(player)
	local overheads = workspace:FindFirstChild("PlayerOverheads")
	if overheads then
		for _, part in ipairs(overheads:GetDescendants()) do
			if part:IsA("BasePart") and tonumber(part:GetAttribute("PlayerUserId")) == player.UserId then
				return part
			end
		end
	end
	return nil
end

local function getBounty(player)
	local overheadPart = getOverheadPart(player)
	if overheadPart then
		local label = overheadPart:FindFirstChild("CriminalCharacterTextLabel", true)
		if label and label:IsA("TextLabel") then
			return parsePayout(label.Text)
		end
	end
	local character = player.Character
	local label = character and character:FindFirstChild("CriminalCharacterTextLabel", true)
	if label and label:IsA("TextLabel") then
		return parsePayout(label.Text)
	end
	return nil
end

local function getRoot(timeout)
	local deadline = os.clock() + (timeout or 10)
	repeat
		local character = LocalPlayer.Character
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		local root = character and character:FindFirstChild("HumanoidRootPart")
		if humanoid and humanoid.Health > 0 and root then
			return character, root
		end
		task.wait(0.15)
	until not Controller.Running or os.clock() >= deadline
	return nil, nil
end

local function scanCriminals()
	local all = {}
	local eligible = {}
	for _, player in ipairs(Players:GetPlayers()) do
		if player ~= LocalPlayer and player.Team and player.Team.Name == "Outlaw" and player:GetAttribute("JobId") == "Criminal" then
			local bounty = getBounty(player)
			local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
			local record = {
				Player = player,
				Bounty = bounty or 0,
				Root = root,
				Eligible = bounty ~= nil and bounty > BOUNTY_THRESHOLD and not Controller.IgnoredTargets[player.UserId],
			}
			table.insert(all, record)
			if record.Eligible then
				table.insert(eligible, record)
			end
		end
	end
	table.sort(all, function(a, b)
		if a.Eligible ~= b.Eligible then
			return a.Eligible
		end
		if a.Bounty ~= b.Bounty then
			return a.Bounty > b.Bounty
		end
		return a.Player.Name:lower() < b.Player.Name:lower()
	end)
	table.sort(eligible, function(a, b)
		if a.Bounty ~= b.Bounty then
			return a.Bounty > b.Bounty
		end
		return a.Player.Name:lower() < b.Player.Name:lower()
	end)
	return all, eligible
end

local function renderCriminals(all, eligibleCount)
	local keyParts = { tostring(eligibleCount) }
	for _, record in ipairs(all) do
		keyParts[#keyParts + 1] = string.format("%d:%s:%s", record.Player.UserId, tostring(record.Bounty), record.Eligible and "1" or "0")
	end
	local renderKey = table.concat(keyParts, "|")
	if Controller.LastRenderKey == renderKey then
		return
	end
	Controller.LastRenderKey = renderKey
	for _, child in ipairs(list:GetChildren()) do
		if child:IsA("GuiObject") then
			child:Destroy()
		end
	end
	countLabel.Text = string.format("OUTLAWS %d\nELIGIBLE %d", #all, eligibleCount)
	if #all == 0 then
		make("TextLabel", {
			Size = UDim2.new(1, 0, 0, 28),
			BackgroundTransparency = 1,
			Font = Enum.Font.Gotham,
			Text = "No outlaws detected",
			TextColor3 = Color3.fromRGB(130, 139, 151),
			TextSize = 11,
		}, list)
		return
	end
	for index, record in ipairs(all) do
		local row = make("Frame", {
			LayoutOrder = index,
			Size = UDim2.new(1, 0, 0, 32),
			BackgroundColor3 = record.Eligible and Color3.fromRGB(33, 57, 47) or Color3.fromRGB(32, 36, 44),
			BorderSizePixel = 0,
		}, list)
		corner(row, 4)
		make("TextLabel", {
			Position = UDim2.fromOffset(9, 0),
			Size = UDim2.new(0.6, -9, 1, 0),
			BackgroundTransparency = 1,
			Font = Enum.Font.GothamMedium,
			Text = record.Player.DisplayName,
			TextColor3 = Color3.fromRGB(225, 231, 239),
			TextSize = 11,
			TextXAlignment = Enum.TextXAlignment.Left,
			TextTruncate = Enum.TextTruncate.AtEnd,
		}, row)
		make("TextLabel", {
			Position = UDim2.new(0.6, 0, 0, 0),
			Size = UDim2.new(0.4, -9, 1, 0),
			BackgroundTransparency = 1,
			Font = Enum.Font.GothamBold,
			Text = formatMoney(record.Bounty),
			TextColor3 = record.Eligible and Color3.fromRGB(104, 221, 161) or Color3.fromRGB(172, 181, 194),
			TextSize = 11,
			TextXAlignment = Enum.TextXAlignment.Right,
		}, row)
	end
end

local function targetState(player)
	if not player or player.Parent ~= Players then
		return false, "left"
	end
	if not player.Team or player.Team.Name ~= "Outlaw" then
		return false, "arrested"
	end
	if player:GetAttribute("JobId") ~= "Criminal" then
		return false, "arrested"
	end
	local bounty = getBounty(player)
	if bounty == nil then
		return false, "character"
	end
	if bounty <= BOUNTY_THRESHOLD then
		return false, "bounty"
	end
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if not humanoid or humanoid.Health <= 0 or not root then
		return false, "character"
	end
	return true, root
end

local function isSecurity()
	local teamOk = LocalPlayer.Team and LocalPlayer.Team.Name == "Security"
	local jobId = LocalPlayer:GetAttribute("JobId")
	return teamOk or jobId == "Security"
end

local function ensureSecurity()
	if isSecurity() then
		return true
	end
	setStatus("Starting Security shift", Color3.fromRGB(245, 196, 92))
	for attempt = 1, 5 do
		if not Controller.Running then
			return false
		end
		pcall(RequestStartJobSession.FireServer, RequestStartJobSession, "Security", "jobPad")
		local deadline = os.clock() + 4
		repeat
			if isSecurity() then
				return true
			end
			task.wait(0.2)
		until not Controller.Running or os.clock() >= deadline
		setStatus(string.format("Security retry %d/5", attempt), Color3.fromRGB(245, 196, 92))
	end
	setStatus("Unable to start Security shift", Color3.fromRGB(241, 103, 112))
	return false
end

connect(LocalSecurityArrestCompleted.OnClientEvent, function()
	Controller.CompletionSerial = Controller.CompletionSerial + 1
end)

local function collectCashDelta(before)
	local best = 0
	local deadline = os.clock() + 3
	repeat
		local cash = getLocalStat("Cash")
		if cash then
			best = math.max(best, (tonumber(cash.Value) or before) - before)
		end
		if best > 0 then
			break
		end
		task.wait(0.2)
	until not Controller.Running or os.clock() >= deadline
	if best > 0 then
		totalEarned = totalEarned + best
		earnedLabel.Text = "EARNED\n" .. formatMoney(totalEarned)
		saveState()
	end
end

local function arrestTarget(record)
	local player = record.Player
	for attempt = 1, 2 do
		if not Controller.Running then
			return false
		end
		local _, localRoot = getRoot(8)
		if not localRoot then
			setStatus("Waiting for character", Color3.fromRGB(245, 196, 92))
			return false
		end
		local valid, targetRoot = targetState(player)
		if not valid then
			if targetRoot == "left" or targetRoot == "arrested" or targetRoot == "bounty" then
				return true
			end
			setStatus(string.format("Streaming %s's character", player.DisplayName), Color3.fromRGB(245, 196, 92))
			local targetDeadline = os.clock() + 8
			repeat
				local overheadPart = getOverheadPart(player)
				if overheadPart and localRoot then
					pcall(function()
						localRoot.CFrame = overheadPart.CFrame * CFrame.new(0, 3, 0)
						localRoot.AssemblyLinearVelocity = Vector3.zero
					end)
				end
				task.wait(0.2)
				valid, targetRoot = targetState(player)
			until valid or targetRoot ~= "character" or not Controller.Running or os.clock() >= targetDeadline
			if not valid then
				if targetRoot == "character" then
					Controller.IgnoredTargets[player.UserId] = true
					setStatus(string.format("Skipping unloaded target %s", player.DisplayName), Color3.fromRGB(241, 103, 112))
				end
				return targetRoot == "left" or targetRoot == "arrested" or targetRoot == "bounty"
			end
		end

		Controller.CurrentTarget = player
		targetLabel.Text = string.format("Target: %s | %s", player.DisplayName, formatMoney(getBounty(player)))
		setStatus(string.format("Arresting %s", player.DisplayName))
		setProgress(0)

		local cashValue = getLocalStat("Cash")
		local cashBefore = cashValue and tonumber(cashValue.Value) or 0
		local completionStart = Controller.CompletionSerial
		local startTime = workspace:GetServerTimeNow()
		local lastRequestAt = 0
		local success = false
		local started = os.clock()

		pcall(function()
			localRoot.CFrame = targetRoot.CFrame * CFrame.new(0, 0, -2)
			localRoot.AssemblyLinearVelocity = Vector3.zero
			localRoot.AssemblyAngularVelocity = Vector3.zero
			NotifyStartArresting:FireServer(player, startTime)
		end)

		while Controller.Running and os.clock() - started < 10 do
			local invalidReason
			valid, targetRoot = targetState(player)
			if not valid then
				invalidReason = targetRoot
				success = invalidReason == "arrested" or invalidReason == "bounty"
				break
			end
			local _, refreshedRoot = getRoot(0.5)
			if refreshedRoot then
				localRoot = refreshedRoot
				pcall(function()
					localRoot.CFrame = targetRoot.CFrame * CFrame.new(0, 0, -2)
					localRoot.AssemblyLinearVelocity = Vector3.zero
					localRoot.AssemblyAngularVelocity = Vector3.zero
				end)
			end

			local elapsed = workspace:GetServerTimeNow() - startTime
			setProgress(elapsed / ARREST_SECONDS)
			if elapsed >= ARREST_SECONDS + 0.15 and os.clock() - lastRequestAt >= 0.8 then
				lastRequestAt = os.clock()
				pcall(RequestArrestCriminal.FireServer, RequestArrestCriminal, player)
			end
			if Controller.CompletionSerial > completionStart then
				success = true
				break
			end
			task.wait(0.05)
		end

		pcall(NotifyStopArresting.FireServer, NotifyStopArresting, player)
		setProgress(success and 1 or 0)
		if success then
			setStatus(string.format("Arrested %s", player.DisplayName))
			collectCashDelta(cashBefore)
			Controller.CurrentTarget = nil
			task.wait(0.5)
			return true
		end
		setStatus(string.format("Retrying %s (%d/2)", player.DisplayName, attempt), Color3.fromRGB(245, 196, 92))
		task.wait(0.8)
	end
	Controller.CurrentTarget = nil
	Controller.IgnoredTargets[player.UserId] = true
	setProgress(0)
	return false
end

local function httpGet(url)
	local ok, body = pcall(function()
		return game:HttpGet(url)
	end)
	if ok and type(body) == "string" then
		return body
	end
	local requestFunction = (syn and syn.request) or http_request or request
	if type(requestFunction) == "function" then
		local requestOk, response = pcall(requestFunction, { Url = url, Method = "GET" })
		if requestOk and type(response) == "table" and tonumber(response.StatusCode) == 200 then
			return response.Body
		end
	end
	return nil
end

local function queueResume()
	local source = Env.SecurityArrestSource
	local queueFunction = queue_on_teleport or queueonteleport or (syn and syn.queue_on_teleport)
	if type(queueFunction) ~= "function" or type(source) ~= "string" then
		return false
	end
	local cacheJson = HttpService:JSONEncode(serverCache)
	local payload = "local e=(getgenv and getgenv()) or _G;" ..
		"e.SecurityArrestPersistedTotal=" .. tostring(totalEarned) .. ";" ..
		"e.SecurityArrestHopMode=" .. string.format("%q", hopMode) .. ";" ..
		"e.SecurityArrestServerCache=" .. string.format("%q", cacheJson) .. ";" ..
		"e.SecurityArrestServerCacheAt=" .. tostring(serverCacheAt) .. ";" ..
		"e.SecurityArrestServerCursor=" .. string.format("%q", serverCursor or "") .. ";" ..
		"e.SecurityArrestSource=" .. string.format("%q", source) .. ";" ..
		"loadstring(e.SecurityArrestSource)()"
	local ok = pcall(queueFunction, payload)
	return ok
end

local function addServerCandidate(server, candidates, seen)
	local serverId = type(server.id) == "string" and server.id or nil
	local playing = tonumber(server.playing) or 0
	local maxPlayers = tonumber(server.maxPlayers) or 0
	local occupancy = maxPlayers > 0 and playing / maxPlayers or 1
	if serverId and not seen[serverId] and serverId ~= game.JobId and maxPlayers > 0 and playing < maxPlayers and playing <= LOW_SERVER_MAX_PLAYERS and occupancy <= LOW_SERVER_MAX_OCCUPANCY and not isVisited(serverId) then
		seen[serverId] = true
		table.insert(candidates, server)
	end
end

local function collectCachedServers(candidates, seen)
	if os.time() - serverCacheAt > 120 then
		table.clear(serverCache)
		serverCacheCount = 0
		return
	end
	for _, server in pairs(serverCache) do
		if type(server) == "table" then
			addServerCandidate(server, candidates, seen)
		end
	end
end

local function collectServers(sortOrder, candidates, seen)
	local cursor = serverCursor
	for _ = 1, SERVER_SEARCH_PAGE_LIMIT do
		local url = string.format("https://games.roblox.com/v1/games/%d/servers/Public?sortOrder=%s&limit=100", game.PlaceId, sortOrder)
		if cursor then
			url = url .. "&cursor=" .. HttpService:UrlEncode(cursor)
		end
		local page
		for attempt = 1, 2 do
			local body = httpGet(url)
			if body then
				local decodeOk, decoded = pcall(HttpService.JSONDecode, HttpService, body)
				if decodeOk and type(decoded) == "table" and type(decoded.data) == "table" then
					page = decoded
					break
				end
			end
			if attempt < 2 then
				task.wait(0.25)
			else
				break
			end
		end
		if not page then
			break
		end
		serverCursor = type(page.nextPageCursor) == "string" and page.nextPageCursor or nil
		for _, server in ipairs(page.data or {}) do
			local serverId = type(server.id) == "string" and server.id or nil
			if serverId and (serverCache[serverId] or serverCacheCount < 100) then
				if not serverCache[serverId] then
					serverCacheCount = serverCacheCount + 1
				end
				serverCache[serverId] = {
					id = serverId,
					playing = tonumber(server.playing) or 0,
					maxPlayers = tonumber(server.maxPlayers) or 0,
				}
			end
			addServerCandidate(server, candidates, seen)
		end
		serverCacheAt = os.time()
		if #candidates >= SERVER_SEARCH_TARGET or type(page.nextPageCursor) ~= "string" or page.nextPageCursor == "" then
			if type(page.nextPageCursor) ~= "string" or page.nextPageCursor == "" then
				serverCursor = nil
			end
			break
		end
		cursor = serverCursor
	end
end

local function findServer(mode)
	pruneVisitedServers()
	local candidates = {}
	local seen = {}
	local sortOrder = mode == "low" and "Asc" or "Desc"
	local targetOccupancy = mode == "low" and 0 or 0.80
	collectCachedServers(candidates, seen)
	if #candidates < 4 then
		collectServers(sortOrder, candidates, seen)
	end
	if #candidates == 0 then
		return nil
	end
	table.sort(candidates, function(a, b)
		local aOccupancy = (tonumber(a.playing) or 0) / math.max(tonumber(a.maxPlayers) or 1, 1)
		local bOccupancy = (tonumber(b.playing) or 0) / math.max(tonumber(b.maxPlayers) or 1, 1)
		local aDistance = math.abs(aOccupancy - targetOccupancy)
		local bDistance = math.abs(bOccupancy - targetOccupancy)
		if math.abs(aDistance - bDistance) > 0.001 then
			return aDistance < bDistance
		end
		return (tonumber(a.playing) or 0) < (tonumber(b.playing) or 0)
	end)
	local pool = math.min(5, #candidates)
	return candidates[math.random(1, pool)].id
end

local function serverHop()
	if Controller.Hopping then
		return false
	end
	Controller.Hopping = true
	Controller.HopStartedAt = os.clock()
	local selectedMode = hopMode
	setStatus(string.format("Server hopping - %s population", selectedMode), Color3.fromRGB(113, 176, 245))
	targetLabel.Text = "Target: none"
	setProgress(0)
	addVisited(game.JobId)

	for hopAttempt = 1, 2 do
		local serverId = findServer(selectedMode)
		if not serverId then
			Controller.Hopping = false
			saveState()
			setStatus("No unvisited servers available - retrying", Color3.fromRGB(245, 196, 92))
			task.wait(2)
			return false
		end

		hopMode = "low"
		addVisited(serverId)
		Controller.PendingServerId = serverId
		Controller.HopRetryRequested = false
		saveState()
		queueResume()

		local ok = pcall(TeleportService.TeleportToPlaceInstance, TeleportService, game.PlaceId, serverId, LocalPlayer)
		if not ok then
			Controller.PendingServerId = nil
			Controller.HopRetryRequested = true
		end
		for _ = 1, 50 do
			if Controller.HopRetryRequested or not Controller.Running then
				break
			end
			task.wait(0.1)
		end
		if not Controller.HopRetryRequested then
			setStatus("Teleporting to new server", Color3.fromRGB(113, 176, 245))
			return false
		end

		hopMode = selectedMode
		Controller.PendingServerId = nil
		saveState()
		if hopAttempt == 1 then
			setStatus("Teleport failed - trying another server", Color3.fromRGB(241, 103, 112))
		end
	end
	Controller.Hopping = false
	setStatus("Server hop failed - retrying", Color3.fromRGB(241, 103, 112))
	task.wait(2)
	return false
end

function Controller.Shutdown()
	if not Controller.Running then
		return
	end
	Controller.Running = false
	if Controller.CurrentTarget then
		pcall(NotifyStopArresting.FireServer, NotifyStopArresting, Controller.CurrentTarget)
	end
	saveState()
	for _, connection in ipairs(Controller.Connections) do
		pcall(function()
			connection:Disconnect()
		end)
	end
	table.clear(Controller.Connections)
	if gui and gui.Parent then
		gui:Destroy()
	end
	if Env.SecurityArrestController == Controller then
		Env.SecurityArrestController = nil
	end
end

connect(closeButton.MouseButton1Click, Controller.Shutdown)
connect(TeleportService.TeleportInitFailed, function(player)
	if player == LocalPlayer and Controller.Running then
		Controller.PendingServerId = nil
		Controller.HopRetryRequested = true
		Controller.Hopping = false
		saveState()
	end
end)

task.spawn(function()
	local emptySince = nil
	while Controller.Running do
		if Controller.Hopping then
			if os.clock() - Controller.HopStartedAt >= 20 then
				Controller.Hopping = false
				Controller.PendingServerId = nil
				setStatus("Teleport stalled - retrying", Color3.fromRGB(241, 103, 112))
			else
				task.wait(0.5)
				continue
			end
		end
		if not ensureSecurity() then
			task.wait(5)
			continue
		end

		setStatus("Checking for criminals")
		local all, eligible = scanCriminals()
		renderCriminals(all, #eligible)

		if #eligible == 0 then
			emptySince = emptySince or os.clock()
			local remaining = math.max(0, math.ceil(EMPTY_SERVER_TIMEOUT - (os.clock() - emptySince)))
			setStatus(string.format("Checking for criminals - hopping in %ds", remaining), Color3.fromRGB(245, 196, 92))
			if remaining <= 0 and Controller.Running then
				if Env.SecurityArrestDisableHop then
					setStatus("No eligible criminals - hop paused for testing", Color3.fromRGB(245, 196, 92))
					emptySince = os.clock()
				else
					serverHop()
				end
			else
				task.wait(1)
			end
		else
			emptySince = nil
			for _, record in ipairs(eligible) do
				if not Controller.Running then
					break
				end
				if not isSecurity() then
					break
				end
				arrestTarget(record)
				local refreshedAll, refreshedEligible = scanCriminals()
				renderCriminals(refreshedAll, #refreshedEligible)
			end
			setStatus("Checking for criminals")
			targetLabel.Text = "Target: none"
			setProgress(0)
			task.wait(3)
			local settledAll, settledEligible = scanCriminals()
			renderCriminals(settledAll, #settledEligible)
			if #settledEligible == 0 and Controller.Running then
				if Env.SecurityArrestDisableHop then
					setStatus("Server cleared - hop paused for testing", Color3.fromRGB(245, 196, 92))
					emptySince = os.clock()
				else
					serverHop()
				end
			end
		end
	end
end)
]==]

local Env = (getgenv and getgenv()) or _G
Env.SecurityArrestSource = SOURCE

local chunk, compileError = loadstring(SOURCE)
assert(chunk, compileError)

if Env.SecurityArrestCompileOnly then
	print("[SecurityArrest] syntax OK")
	return
end

chunk()
