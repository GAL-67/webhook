local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local CoreGui = game:GetService("CoreGui")

local LocalPlayer = Players.LocalPlayer
local RequestRemote = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("Request")
local Balance = require(ReplicatedStorage:WaitForChild("Balance"))

local MIN_INCOME = 1e12 -- Minimal 1T/s (1.000.000.000.000)

-- Hapus UI lama jika di-execute ulang
local parentGui = (gethui and gethui()) or CoreGui
local oldGui = parentGui:FindFirstChild("InteliusAutoReceiver1T")
if oldGui then oldGui:Destroy() end

local isAutoAcceptOn = true
local acceptedCount = 0
local declinedCount = 0

-- UI Minimalis Hitam-Merah
local screenGui = Instance.new("ScreenGui")
screenGui.Name = "InteliusAutoReceiver1T"
screenGui.ResetOnSpawn = false
screenGui.Parent = parentGui

local mainFrame = Instance.new("Frame")
mainFrame.Size = UDim2.new(0, 265, 0, 165)
mainFrame.Position = UDim2.new(0.5, -132, 0.5, -82)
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
titleLabel.Text = "AUTO RECEIVER (1T/s+)"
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

local counterLabel = Instance.new("TextLabel")
counterLabel.Size = UDim2.new(1, -24, 0, 20)
counterLabel.Position = UDim2.new(0, 12, 0, 38)
counterLabel.BackgroundTransparency = 1
counterLabel.Text = "Accepted: 0  |  Declined: 0"
counterLabel.TextColor3 = Color3.fromRGB(160, 160, 170)
counterLabel.Font = Enum.Font.Gotham
counterLabel.TextSize = 11
counterLabel.TextXAlignment = Enum.TextXAlignment.Left
counterLabel.Parent = mainFrame

local statusLabel = Instance.new("TextLabel")
statusLabel.Size = UDim2.new(1, -24, 0, 34)
statusLabel.Position = UDim2.new(0, 12, 0, 62)
statusLabel.BackgroundTransparency = 1
statusLabel.Text = "Status: Listening for 1T/s+ gifts..."
statusLabel.TextColor3 = Color3.fromRGB(74, 222, 128)
statusLabel.Font = Enum.Font.GothamSemibold
statusLabel.TextSize = 11
statusLabel.TextWrapped = true
statusLabel.TextXAlignment = Enum.TextXAlignment.Left
statusLabel.TextYAlignment = Enum.TextYAlignment.Top
statusLabel.Parent = mainFrame

local toggleBtn = Instance.new("TextButton")
toggleBtn.Size = UDim2.new(1, -24, 0, 38)
toggleBtn.Position = UDim2.new(0, 12, 0, 112)
toggleBtn.BackgroundColor3 = Color3.fromRGB(22, 163, 74)
toggleBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
toggleBtn.Text = "AUTO FILTER: ON"
toggleBtn.Font = Enum.Font.GothamBold
toggleBtn.TextSize = 13
toggleBtn.Parent = mainFrame
Instance.new("UICorner", toggleBtn).CornerRadius = UDim.new(0, 6)

local function updateCounter()
	counterLabel.Text = string.format("Accepted: %d  |  Declined: %d", acceptedCount, declinedCount)
end

-- Hubungkan ke ClientState.Event untuk menangkap GiftOffer masuk
local ClientState = require(LocalPlayer.PlayerScripts:WaitForChild("ClientState"))

local offerConnection
offerConnection = ClientState.Event.Event:Connect(function(eventName, payload)
	if not isAutoAcceptOn or not screenGui.Parent then return end
	if eventName ~= "GiftOffer" or type(payload) ~= "table" or not payload.offer then return end

	local income = tonumber(payload.income) or 0
	local plantName = tostring(payload.plant or "Plant")
	local senderName = tostring(payload.from or "Unknown")
	local formattedIncome = "$" .. tostring(Balance.Short(income)) .. "/s"

	local shouldAccept = income >= MIN_INCOME

	task.spawn(function()
		local ok, success = pcall(function()
			return RequestRemote:InvokeServer("GiftReply", {
				offer = payload.offer,
				accept = shouldAccept
			})
		end)

		if shouldAccept then
			if ok and success then
				acceptedCount += 1
				updateCounter()
				statusLabel.Text = string.format("ACCEPTED: %s (%s) from %s", plantName, formattedIncome, senderName)
				statusLabel.TextColor3 = Color3.fromRGB(74, 222, 128)
			else
				statusLabel.Text = string.format("Failed accept %s (%s)", plantName, formattedIncome)
				statusLabel.TextColor3 = Color3.fromRGB(251, 191, 36)
			end
		else
			declinedCount += 1
			updateCounter()
			statusLabel.Text = string.format("DECLINED (<1T): %s (%s) from %s", plantName, formattedIncome, senderName)
			statusLabel.TextColor3 = Color3.fromRGB(248, 113, 113)
		end
	end)
end)

-- Toggle ON / OFF
toggleBtn.MouseButton1Click:Connect(function()
	isAutoAcceptOn = not isAutoAcceptOn
	if isAutoAcceptOn then
		toggleBtn.Text = "AUTO FILTER: ON"
		toggleBtn.BackgroundColor3 = Color3.fromRGB(22, 163, 74)
		statusLabel.Text = "Status: Listening for 1T/s+ gifts..."
		statusLabel.TextColor3 = Color3.fromRGB(74, 222, 128)
	else
		toggleBtn.Text = "AUTO FILTER: OFF"
		toggleBtn.BackgroundColor3 = Color3.fromRGB(220, 38, 38)
		statusLabel.Text = "Status: OFF (Manual mode)"
		statusLabel.TextColor3 = Color3.fromRGB(200, 200, 210)
	end
end)

closeBtn.MouseButton1Click:Connect(function()
	isAutoAcceptOn = false
	if offerConnection then
		offerConnection:Disconnect()
	end
	screenGui:Destroy()
end)
