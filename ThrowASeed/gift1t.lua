local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local CoreGui = game:GetService("CoreGui")

local LocalPlayer = Players.LocalPlayer
local RequestRemote = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("Request")
local Balance = require(ReplicatedStorage:WaitForChild("Balance"))

-- Pencari ClientState otomatis (Anti Infinite Yield)
local function resolveClientState()
	-- 1. Cek lokasi standar (PlayerScripts / ReplicatedStorage / LocalPlayer)
	local candidates = {
		LocalPlayer.PlayerScripts:FindFirstChild("ClientState", true),
		ReplicatedStorage:FindFirstChild("ClientState", true),
	}

	local ps = LocalPlayer:FindFirstChild("PlayerScripts")
	if ps then
		table.insert(candidates, ps:FindFirstChild("ClientState", true))
	end

	for _, mod in ipairs(candidates) do
		if mod and mod:IsA("ModuleScript") then
			local ok, res = pcall(require, mod)
			if ok and type(res) == "table" and type(res.plants) == "table" then
				return res
			end
		end
	end

	-- 2. Scan module yang sudah di-load oleh game di executor
	if type(getloadedmodules) == "function" then
		for _, mod in ipairs(getloadedmodules()) do
			if mod.Name == "ClientState" or mod.Name:find("State") then
				local ok, res = pcall(require, mod)
				if ok and type(res) == "table" and type(res.plants) == "table" then
					return res
				end
			end
		end
	end

	-- 3. Fallback scan garbage collector (getgc) jika module disamarkan
	if type(getgc) == "function" then
		for _, v in ipairs(getgc(true)) do
			if type(v) == "table" and type(rawget(v, "plants")) == "table" then
				local first = v.plants[1]
				if first == nil or (type(first) == "table" and rawget(first, "id") ~= nil) then
					return v
				end
			end
		end
	end

	return nil
end

local ClientState = resolveClientState()
if not ClientState then
	warn("[DirectGifter] Gagal menemukan tabel ClientState.plants!")
	return
end

local TARGET_USER_ID = 12097033177
local MIN_INCOME = 1e12 -- 1T/s
local MAX_INCOME = 2e12 -- Eksklusif (< 2T/s, mencakup 1T sampai 1.999T)

-- Hapus UI lama jika di-execute ulang
local parentGui = (gethui and gethui()) or CoreGui
local oldGui = parentGui:FindFirstChild("InteliusDirectGifter1T")
if oldGui then oldGui:Destroy() end

local isRunning = false
local sentCount = 0

local function getTargetInServer()
	for _, plr in ipairs(Players:GetPlayers()) do
		if plr.UserId == TARGET_USER_ID then
			return plr
		end
	end
	return nil
end

-- Ambil semua tanaman di inventory (not placed) dalam rentang 1T - 1.999T
local function getMatchingPlants()
	local matches = {}
	local plantsList = ClientState.plants

	if type(plantsList) ~= "table" then
		return matches
	end

	for _, plant in ipairs(plantsList) do
		local inc = tonumber(plant.income) or 0
		if not plant.placed and inc >= MIN_INCOME and inc < MAX_INCOME then
			table.insert(matches, plant)
		end
	end

	table.sort(matches, function(a, b)
		local incA = tonumber(a.income) or 0
		local incB = tonumber(b.income) or 0
		if incA ~= incB then
			return incA > incB
		end
		return tostring(a.id) < tostring(b.id)
	end)

	return matches
end

-- UI Minimalis Hitam-Merah
local screenGui = Instance.new("ScreenGui")
screenGui.Name = "InteliusDirectGifter1T"
screenGui.ResetOnSpawn = false
screenGui.Parent = parentGui

local mainFrame = Instance.new("Frame")
mainFrame.Size = UDim2.new(0, 275, 0, 165)
mainFrame.Position = UDim2.new(0.5, -137, 0.5, -82)
mainFrame.BackgroundColor3 = Color3.fromRGB(14, 14, 17)
mainFrame.BorderSizePixel = 0
mainFrame.Active = true
mainFrame.Draggable = true
mainFrame.Parent = screenGui

Instance.new("UICorner", mainFrame).CornerRadius = UDim.new(0, 8)

local stroke = Instance.new("UIStroke")
stroke.Color = Color3.fromRGB(220, 38, 38)
stroke.Thickness = 1.5
stroke.Parent = mainFrame

local titleLabel = Instance.new("TextLabel")
titleLabel.Size = UDim2.new(1, -40, 0, 32)
titleLabel.Position = UDim2.new(0, 12, 0, 4)
titleLabel.BackgroundTransparency = 1
titleLabel.Text = "DIRECT GIFTER (1T - 1.99T)"
titleLabel.TextColor3 = Color3.fromRGB(255, 255, 255)
titleLabel.Font = Enum.Font.GothamBold
titleLabel.TextSize = 13
titleLabel.TextXAlignment = Enum.TextXAlignment.Left
titleLabel.Parent = mainFrame

local closeBtn = Instance.new("TextButton")
closeBtn.Size = UDim2.new(0, 26, 0, 26)
closeBtn.Position = UDim2.new(1, -32, 0, 7)
closeBtn.BackgroundColor3 = Color3.fromRGB(28, 28, 34)
closeBtn.Text = "X"
closeBtn.TextColor3 = Color3.fromRGB(220, 38, 38)
closeBtn.Font = Enum.Font.GothamBold
closeBtn.TextSize = 12
closeBtn.Parent = mainFrame
Instance.new("UICorner", closeBtn).CornerRadius = UDim.new(0, 6)

local infoLabel = Instance.new("TextLabel")
infoLabel.Size = UDim2.new(1, -24, 0, 20)
infoLabel.Position = UDim2.new(0, 12, 0, 38)
infoLabel.BackgroundTransparency = 1
infoLabel.Text = "Target: " .. tostring(TARGET_USER_ID) .. " | Sent: 0"
infoLabel.TextColor3 = Color3.fromRGB(160, 160, 170)
infoLabel.Font = Enum.Font.Gotham
infoLabel.TextSize = 11
infoLabel.TextXAlignment = Enum.TextXAlignment.Left
infoLabel.Parent = mainFrame

local statusLabel = Instance.new("TextLabel")
statusLabel.Size = UDim2.new(1, -24, 0, 34)
statusLabel.Position = UDim2.new(0, 12, 0, 62)
statusLabel.BackgroundTransparency = 1
statusLabel.Text = "Status: OFF (Ready: " .. tostring(#getMatchingPlants()) .. " plants)"
statusLabel.TextColor3 = Color3.fromRGB(220, 220, 230)
statusLabel.Font = Enum.Font.GothamSemibold
statusLabel.TextSize = 11
statusLabel.TextWrapped = true
statusLabel.TextXAlignment = Enum.TextXAlignment.Left
statusLabel.TextYAlignment = Enum.TextYAlignment.Top
statusLabel.Parent = mainFrame

local toggleBtn = Instance.new("TextButton")
toggleBtn.Size = UDim2.new(1, -24, 0, 38)
toggleBtn.Position = UDim2.new(0, 12, 0, 112)
toggleBtn.BackgroundColor3 = Color3.fromRGB(220, 38, 38)
toggleBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
toggleBtn.Text = "START DIRECT GIFT: OFF"
toggleBtn.Font = Enum.Font.GothamBold
toggleBtn.TextSize = 13
toggleBtn.Parent = mainFrame
Instance.new("UICorner", toggleBtn).CornerRadius = UDim.new(0, 6)

local function setStatus(text, color)
	statusLabel.Text = "Status: " .. text
	statusLabel.TextColor3 = color or Color3.fromRGB(220, 220, 230)
end

local function processPlantGift(plant, targetPlayer, remainingCount)
	local shortInc = "$" .. tostring(Balance.Short(plant.income or 0)) .. "/s"
	local plantTitle = tostring(plant.plant or "Plant") .. " (" .. shortInc .. ")"

	setStatus(string.format("Equipping %s [Sisa: %d]", plantTitle, remainingCount), Color3.fromRGB(250, 204, 21))

	local currentHold = LocalPlayer:GetAttribute("Holding")
	if currentHold ~= nil and currentHold ~= plant.id then
		pcall(function()
			RequestRemote:InvokeServer("Drop")
		end)
		task.wait(0.15)
	end

	if LocalPlayer:GetAttribute("Holding") ~= plant.id then
		local eqOk, eqSuccess, eqMsg = pcall(function()
			return RequestRemote:InvokeServer("Equip", {
				id = plant.id
			})
		end)

		if not eqOk or not eqSuccess then
			setStatus("Equip gagal: " .. tostring(eqMsg or "Error"), Color3.fromRGB(248, 113, 113))
			task.wait(1)
			return false
		end
	end

	local waitHold = 0
	while LocalPlayer:GetAttribute("Holding") ~= plant.id and waitHold < 20 do
		if not isRunning then return false end
		task.wait(0.1)
		waitHold += 1
	end

	if LocalPlayer:GetAttribute("Holding") ~= plant.id then
		return false
	end

	setStatus("Sending " .. plantTitle .. " -> " .. targetPlayer.Name, Color3.fromRGB(96, 165, 250))

	local giftOk, giftSuccess, giftMsg = pcall(function()
		return RequestRemote:InvokeServer("Gift", {
			to = targetPlayer.UserId
		})
	end)

	if not giftOk or not giftSuccess then
		setStatus("Gift gagal: " .. tostring(giftMsg or "Rejected"), Color3.fromRGB(248, 113, 113))
		task.wait(1.2)
		return false
	end

	setStatus("Waiting accept: " .. plantTitle, Color3.fromRGB(192, 132, 252))
	local elapsed = 0
	while isRunning do
		if not getTargetInServer() then
			setStatus("Target keluar server!", Color3.fromRGB(248, 113, 113))
			return false
		end

		if LocalPlayer:GetAttribute("Holding") ~= plant.id then
			sentCount += 1
			infoLabel.Text = string.format("Target: %d | Sent: %d", TARGET_USER_ID, sentCount)
			setStatus("Accepted! " .. plantTitle, Color3.fromRGB(74, 222, 128))
			task.wait(0.35)
			return true
		end

		task.wait(0.2)
		elapsed += 0.2

		if elapsed >= 22 then
			setStatus("Timeout 22s, mengulang...", Color3.fromRGB(251, 191, 36))
			return false
		end
	end

	return false
end

local function startDirectLoop()
	task.spawn(function()
		while isRunning and screenGui.Parent do
			local targetPlayer = getTargetInServer()
			if not targetPlayer then
				setStatus("Target (" .. TARGET_USER_ID .. ") tidak di server", Color3.fromRGB(248, 113, 113))
				task.wait(2)
				continue
			end

			if targetPlayer:GetAttribute("SetDeclineGifts") == true then
				setStatus("Target mematikan fitur Gift!", Color3.fromRGB(248, 113, 113))
				task.wait(2)
				continue
			end

			local queue = getMatchingPlants()
			if #queue == 0 then
				setStatus("Selesai! Tidak ada lagi tanaman 1T - 1.99T.", Color3.fromRGB(74, 222, 128))
				task.wait(3)
				continue
			end

			processPlantGift(queue[1], targetPlayer, #queue)
			task.wait(0.2)
		end
	end)
end

toggleBtn.MouseButton1Click:Connect(function()
	isRunning = not isRunning
	if isRunning then
		toggleBtn.Text = "START DIRECT GIFT: ON"
		toggleBtn.BackgroundColor3 = Color3.fromRGB(22, 163, 74)
		startDirectLoop()
	else
		toggleBtn.Text = "START DIRECT GIFT: OFF"
		toggleBtn.BackgroundColor3 = Color3.fromRGB(220, 38, 38)
		setStatus("OFF (Remaining: " .. tostring(#getMatchingPlants()) .. " plants)", Color3.fromRGB(220, 220, 230))
	end
end)

closeBtn.MouseButton1Click:Connect(function()
	isRunning = false
	screenGui:Destroy()
end)
