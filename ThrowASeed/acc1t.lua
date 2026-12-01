local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local CoreGui = game:GetService("CoreGui")

local LocalPlayer = Players.LocalPlayer
local PlayerScripts = LocalPlayer:WaitForChild("PlayerScripts")
local ClientState = require(PlayerScripts:WaitForChild("ClientState"))
local Remotes = ReplicatedStorage:WaitForChild("Remotes")
local RequestRemote = Remotes:WaitForChild("Request")

-- Hapus UI lama jika di-execute ulang
local parentGui = (gethui and gethui()) or CoreGui
local oldGui = parentGui:FindFirstChild("InteliusAutoAccept")
if oldGui then oldGui:Destroy() end

local isRunning = true
local acceptedCount = 0

-- UI Minimalis Hitam-Merah
local screenGui = Instance.new("ScreenGui")
screenGui.Name = "InteliusAutoAccept"
screenGui.ResetOnSpawn = false
screenGui.Parent = parentGui

local mainFrame = Instance.new("Frame")
mainFrame.Size = UDim2.new(0, 250, 0, 125)
mainFrame.Position = UDim2.new(0.5, -125, 0.2, 0)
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
titleLabel.Size = UDim2.new(1, -36, 0, 28)
titleLabel.Position = UDim2.new(0, 10, 0, 4)
titleLabel.BackgroundTransparency = 1
titleLabel.Text = "AUTO ACCEPT GIFT"
titleLabel.TextColor3 = Color3.fromRGB(255, 255, 255)
titleLabel.Font = Enum.Font.GothamBold
titleLabel.TextSize = 13
titleLabel.TextXAlignment = Enum.TextXAlignment.Left
titleLabel.Parent = mainFrame

local closeBtn = Instance.new("TextButton")
closeBtn.Size = UDim2.new(0, 24, 0, 24)
closeBtn.Position = UDim2.new(1, -30, 0, 6)
closeBtn.BackgroundColor3 = Color3.fromRGB(28, 28, 34)
closeBtn.Text = "X"
closeBtn.TextColor3 = Color3.fromRGB(220, 38, 38)
closeBtn.Font = Enum.Font.GothamBold
closeBtn.TextSize = 12
closeBtn.Parent = mainFrame
Instance.new("UICorner", closeBtn).CornerRadius = UDim.new(0, 6)

local statusLabel = Instance.new("TextLabel")
statusLabel.Size = UDim2.new(1, -20, 0, 32)
statusLabel.Position = UDim2.new(0, 10, 0, 34)
statusLabel.BackgroundTransparency = 1
statusLabel.Text = "Status: ON | Accepted: 0"
statusLabel.TextColor3 = Color3.fromRGB(74, 222, 128)
statusLabel.Font = Enum.Font.GothamSemibold
statusLabel.TextSize = 11
statusLabel.TextWrapped = true
statusLabel.TextXAlignment = Enum.TextXAlignment.Left
statusLabel.Parent = mainFrame

local toggleBtn = Instance.new("TextButton")
toggleBtn.Size = UDim2.new(1, -20, 0, 34)
toggleBtn.Position = UDim2.new(0, 10, 0, 76)
toggleBtn.BackgroundColor3 = Color3.fromRGB(22, 163, 74)
toggleBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
toggleBtn.Text = "AUTO ACCEPT: ON"
toggleBtn.Font = Enum.Font.GothamBold
toggleBtn.TextSize = 12
toggleBtn.Parent = mainFrame
Instance.new("UICorner", toggleBtn).CornerRadius = UDim.new(0, 6)

-- Fungsi untuk menerima gift dari remote/state maupun klik tombol UI Accept
local function acceptGift(giftData)
	if not isRunning then return end

	-- 1. Coba panggil remote AcceptGift jika payload gift memiliki id / sender
	if type(giftData) == "table" then
		local giftId = giftData.id or giftData.giftId or giftData.uid
		local fromId = giftData.from or giftData.sender or (type(giftData.player) == "Instance" and giftData.player.UserId)

		if giftId ~= nil then
			pcall(function()
				RequestRemote:InvokeServer("AcceptGift", { id = giftId })
			end)
		end
		if fromId ~= nil then
			pcall(function()
				RequestRemote:InvokeServer("AcceptGift", { from = fromId })
			end)
		end
	end

	-- 2. Scan UI prompt Gift di PlayerGui dan klik tombol Accept secara instan
	local playerGui = LocalPlayer:FindFirstChild("PlayerGui")
	if playerGui then
		for _, guiObj in ipairs(playerGui:GetDescendants()) do
			if guiObj:IsA("TextButton") or guiObj:IsA("ImageButton") then
				local nameLower = guiObj.Name:lower()
				local textLower = guiObj:IsA("TextButton") and guiObj.Text:lower() or ""

				if (nameLower:find("accept") or textLower == "accept" or textLower == "yes")
					and guiObj.Visible then
					-- Pastikan parent-nya berkaitan dengan Gift prompt
					local parentStr = guiObj:GetFullName():lower()
					if parentStr:find("gift") or parentStr:find("prompt") or parentStr:find("confirm") then
						if type(firesignal) == "function" then
							pcall(firesignal, guiObj.MouseButton1Click)
							pcall(firesignal, guiObj.Activated)
						end
					end
				end
			end
		end
	end
end

-- Dengarkan semua RemoteEvent di Remotes untuk menangkap event Gift masuk
for _, rem in ipairs(Remotes:GetChildren()) do
	if rem:IsA("RemoteEvent") then
		rem.OnClientEvent:Connect(function(action, data)
			if not isRunning then return end
			local actStr = tostring(action):lower()
			if actStr:find("gift") then
				task.spawn(function()
					acceptGift(type(data) == "table" and data or { id = data })
					task.wait(0.05)
					acceptGift(type(data) == "table" and data or { id = data })
					acceptedCount += 1
					statusLabel.Text = string.format("Status: ON | Accepted: %d", acceptedCount)
				end)
			end
		end)
	end
end

-- Loop pemantau tambahan untuk prompt UI & state ClientState.gifts jika ada
task.spawn(function()
	while screenGui.Parent do
		if isRunning then
			-- Cek jika ada daftar pending gifts di dalam ClientState
			if type(ClientState) == "table" then
				local pending = ClientState.gifts or ClientState.pendingGifts or ClientState.incomingGifts
				if type(pending) == "table" then
					for k, v in pairs(pending) do
						acceptGift(type(v) == "table" and v or { id = k })
					end
				end
			end

			-- Cek UI prompt yang muncul di PlayerGui
			local playerGui = LocalPlayer:FindFirstChild("PlayerGui")
			if playerGui then
				for _, guiObj in ipairs(playerGui:GetDescendants()) do
					if guiObj:IsA("TextButton") and guiObj.Visible then
						local t = guiObj.Text:lower()
						local full = guiObj:GetFullName():lower()
						if (t == "accept" or guiObj.Name:lower():find("accept")) and full:find("gift") then
							if type(firesignal) == "function" then
								pcall(firesignal, guiObj.MouseButton1Click)
								pcall(firesignal, guiObj.Activated)
							end
						end
					end
				end
			end
		end
		task.wait(0.15)
	end
end)

toggleBtn.MouseButton1Click:Connect(function()
	isRunning = not isRunning
	if isRunning then
		toggleBtn.Text = "AUTO ACCEPT: ON"
		toggleBtn.BackgroundColor3 = Color3.fromRGB(22, 163, 74)
		statusLabel.Text = string.format("Status: ON | Accepted: %d", acceptedCount)
		statusLabel.TextColor3 = Color3.fromRGB(74, 222, 128)
	else
		toggleBtn.Text = "AUTO ACCEPT: OFF"
		toggleBtn.BackgroundColor3 = Color3.fromRGB(220, 38, 38)
		statusLabel.Text = string.format("Status: OFF | Accepted: %d", acceptedCount)
		statusLabel.TextColor3 = Color3.fromRGB(248, 113, 113)
	end
end)

closeBtn.MouseButton1Click:Connect(function()
	isRunning = false
	screenGui:Destroy()
end)
