
-- =========================================
-- MINI FIREBASE SYNC TEST
-- Standalone communication test
-- =========================================

local Players = game:GetService("Players")
local HttpService = game:GetService("HttpService")
local CoreGui = game:GetService("CoreGui")

local Player = Players.LocalPlayer

local API_KEY = "AIzaSyBhAo5a6VgBeKAiHEajn0YGjnVPxeXU6eI"
local DB = "https://vehicles-2ecf0-default-rtdb.firebaseio.com"

local ROOM = tostring(game.PlaceId) .. "_" ..
    tostring(game.JobId ~= "" and game.JobId or "local")

local ROOT = DB .. "/live_vehicles/" .. ROOM

-- Find executor HTTP function
local httpRequest = request or http_request

if not httpRequest and syn then
    httpRequest = syn.request
end

if not httpRequest and http then
    httpRequest = http.request
end

if not httpRequest then
    warn("[Mini Sync] No HTTP function available.")
    return
end

local function encodeURL(value)
    return tostring(value):gsub("([^%w%-_%.~])", function(c)
        return string.format("%%%02X", string.byte(c))
    end)
end

local function send(method, url, data)
    local options = {
        Url = url,
        Method = method,
        Headers = {
            ["Content-Type"] = "application/json"
        }
    }

    if data ~= nil then
        options.Body = HttpService:JSONEncode(data)
    end

    local ok, response = pcall(httpRequest, options)

    if not ok then
        return nil, tostring(response)
    end

    if type(response) ~= "table" then
        return nil, "Invalid HTTP response"
    end

    local status = tonumber(response.StatusCode or response.Status) or 0

    if status < 200 or status >= 300 then
        return nil, "HTTP " .. status .. ": " ..
            tostring(response.Body)
    end

    return response, nil
end

-- =========================================
-- GUI
-- =========================================

local guiParent

if type(gethui) == "function" then
    guiParent = gethui()
else
    guiParent = CoreGui
end

pcall(function()
    local old = guiParent:FindFirstChild("MiniFirebaseSync")
    if old then old:Destroy() end
end)

local gui = Instance.new("ScreenGui")
gui.Name = "MiniFirebaseSync"
gui.ResetOnSpawn = false

pcall(function()
    gui.Parent = guiParent
end)

local frame = Instance.new("Frame")
frame.Size = UDim2.fromOffset(350, 285)
frame.Position = UDim2.new(0, 25, 0.35, 0)
frame.BackgroundColor3 = Color3.fromRGB(28, 30, 38)
frame.Parent = gui

local corner = Instance.new("UICorner")
corner.CornerRadius = UDim.new(0, 10)
corner.Parent = frame

local function label(text, position, size)
    local obj = Instance.new("TextLabel")
    obj.BackgroundTransparency = 1
    obj.Position = position
    obj.Size = size
    obj.Font = Enum.Font.Gotham
    obj.TextSize = 13
    obj.TextColor3 = Color3.fromRGB(240, 240, 240)
    obj.TextXAlignment = Enum.TextXAlignment.Left
    obj.TextYAlignment = Enum.TextYAlignment.Center
    obj.TextWrapped = true
    obj.Text = text
    obj.Parent = frame
    return obj
end

local function button(text, position, callback)
    local obj = Instance.new("TextButton")
    obj.Position = position
    obj.Size = UDim2.fromOffset(160, 34)
    obj.BackgroundColor3 = Color3.fromRGB(58, 88, 145)
    obj.TextColor3 = Color3.new(1, 1, 1)
    obj.Font = Enum.Font.GothamBold
    obj.TextSize = 12
    obj.Text = text
    obj.Parent = frame

    local c = Instance.new("UICorner")
    c.CornerRadius = UDim.new(0, 7)
    c.Parent = obj

    obj.MouseButton1Click:Connect(callback)
    return obj
end

label(
    "MINI VEHICLE SYNC TEST",
    UDim2.fromOffset(12, 8),
    UDim2.fromOffset(320, 28)
).Font = Enum.Font.GothamBold

local statusLabel = label(
    "Status: Not connected",
    UDim2.fromOffset(12, 40),
    UDim2.fromOffset(325, 22)
)

local remoteLabel = label(
    "Waiting for another player...",
    UDim2.fromOffset(12, 68),
    UDim2.fromOffset(325, 90)
)

remoteLabel.BackgroundColor3 = Color3.fromRGB(40, 43, 52)
remoteLabel.BackgroundTransparency = 0
remoteLabel.TextYAlignment = Enum.TextYAlignment.Top

local localLabel = label(
    "Your test car: Not started",
    UDim2.fromOffset(12, 166),
    UDim2.fromOffset(325, 25)
)

local connected = false
local moving = false
local running = true

local uid
local token

local x = 0
local z = 0
local speed = 0
local counter = 0

local connectButton
local moveButton

local function setStatus(text)
    statusLabel.Text = "Status: " .. text
end

-- =========================================
-- FIREBASE AUTHENTICATION
-- =========================================

local function connectFirebase()
    setStatus("Connecting...")

    local response, err = send(
        "POST",
        "https://identitytoolkit.googleapis.com/v1/accounts:signUp?key=" ..
            API_KEY,
        {
            returnSecureToken = true
        }
    )

    if not response then
        setStatus("Sign-in failed: " .. tostring(err))
        return
    end

    local ok, result = pcall(function()
        return HttpService:JSONDecode(response.Body)
    end)

    if not ok or not result.idToken or not result.localId then
        setStatus("Could not read sign-in response")
        return
    end

    uid = result.localId
    token = result.idToken
    connected = true

    setStatus("Connected as " .. Player.Name)

    connectButton.Text = "CONNECTED"
    connectButton.BackgroundColor3 = Color3.fromRGB(45, 130, 75)

    print("[Mini Sync] Firebase connected.")
end

-- =========================================
-- WRITE TEST CAR DATA
-- =========================================

local function publishTest()
    local data = {
        name = Player.Name,
        userId = Player.UserId,
        x = x,
        z = z,
        speed = speed,
        moving = moving,
        counter = counter,
        updatedAt = os.time()
    }

    local url = ROOT .. "/" .. uid ..
        "/mini_test.json?auth=" .. encodeURL(token)

    return send("PUT", url, data)
end

-- =========================================
-- READ OTHER USERS
-- =========================================

local function fetchOthers()
    local url = ROOT .. ".json?auth=" .. encodeURL(token)

    local response, err = send("GET", url)

    if not response then
        return nil, err
    end

    local ok, data = pcall(function()
        return HttpService:JSONDecode(response.Body)
    end)

    if not ok or type(data) ~= "table" then
        return {}
    end

    local results = {}

    for otherUID, entry in pairs(data) do
        if otherUID ~= uid and type(entry) == "table" then
            local test = entry.mini_test

            if type(test) == "table" then
                local age = os.time() - (tonumber(test.updatedAt) or 0)

                if age <= 5 then
                    table.insert(results, string.format(
                        "%s\nX: %.2f | Z: %.2f\nSpeed: %.1f | Update: %d",
                        tostring(test.name or "Unknown"),
                        tonumber(test.x) or 0,
                        tonumber(test.z) or 0,
                        tonumber(test.speed) or 0,
                        tonumber(test.counter) or 0
                    ))
                end
            end
        end
    end

    return results
end

-- =========================================
-- BUTTONS
-- =========================================

connectButton = button(
    "CONNECT",
    UDim2.fromOffset(12, 198),
    function()
        if connected then return end
        task.spawn(connectFirebase)
    end
)

moveButton = button(
    "START MOVING",
    UDim2.fromOffset(178, 198),
    function()
        if not connected then
            setStatus("Connect first!")
            return
        end

        moving = true
        speed = 25
        moveButton.Text = "MOVING"
    end
)

button(
    "STOP MOVING",
    UDim2.fromOffset(12, 240),
    function()
        moving = false
        speed = 0
        moveButton.Text = "START MOVING"
    end
)

button(
    "CLOSE",
    UDim2.fromOffset(178, 240),
    function()
        running = false
        moving = false

        if connected then
            local url = ROOT .. "/" .. uid ..
                "/mini_test.json?auth=" .. encodeURL(token)

            pcall(send, "DELETE", url)
        end

        gui:Destroy()
    end
)

-- =========================================
-- LIVE TEST LOOP
-- =========================================

task.spawn(function()
    while running and gui.Parent do
        if connected then
            counter += 1

            if moving then
                x += 2
                z = math.sin(counter / 4) * 5
            else
                speed = 0
            end

            local response, err = publishTest()

            if not response then
                setStatus("Write error: " .. tostring(err))
            else
                localLabel.Text = string.format(
                    "YOUR TEST CAR | X: %.1f | Z: %.1f | SPEED: %.1f",
                    x, z, speed
                )
            end

            local others, readError = fetchOthers()

            if others then
                if #others == 0 then
                    remoteLabel.Text =
                        "No other active test users.\nAsk your friend to connect."
                else
                    remoteLabel.Text = table.concat(others, "\n\n")
                end
            elseif readError then
                remoteLabel.Text = "Read error: " .. tostring(readError)
            end
        end

        task.wait(1)
    end
end)
