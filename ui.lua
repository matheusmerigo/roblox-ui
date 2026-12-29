-- [Bootstrap & Environment]
local GlobalEnv = (type(getgenv) == "function" and getgenv()) or _G
local cloneReference = (type(cloneref) == "function" and cloneref)
    or (type(clonereference) == "function" and clonereference)
    or function(instance)
        return instance
    end
if type(rawget(GlobalEnv, "LPH_NO_VIRTUALIZE")) ~= "function" then
    rawset(GlobalEnv, "LPH_NO_VIRTUALIZE", function(fn)
        return fn
    end)
end
if type(rawget(GlobalEnv, "LPH_ENCSTR")) ~= "function" then
    rawset(GlobalEnv, "LPH_ENCSTR", function(str)
        return str
    end)
end

local Services = setmetatable({}, {
    __index = LPH_NO_VIRTUALIZE(function(self, serviceName)
        local ok, service = pcall(game.GetService, game, serviceName)
        if ok and service then
            service = cloneReference(service)
            rawset(self, serviceName, service)
            return service
        end
        error("Invalid Service: " .. tostring(serviceName))
    end),
})

if not game:IsLoaded() then
    game.Loaded:Wait()
end
while game.GameId == 0 or not Services.Players.LocalPlayer do
    task.wait()
end

local LocalPlayer = Services.Players.LocalPlayer
local RunService = Services.RunService

local RuntimeKey = "Midgard_Runtime"
local previousRuntime = GlobalEnv[RuntimeKey]
if type(previousRuntime) == "table" then
    if type(previousRuntime.Unload) == "function" then
        local ok, err = pcall(previousRuntime.Unload)
        if not ok then
            warn("[Midgard] Previous runtime unload failed: " .. tostring(err))
        end
    elseif
        type(previousRuntime.Library) == "table"
        and previousRuntime.Library.Unloaded ~= true
        and type(previousRuntime.Library.Unload) == "function"
    then
        local ok, err = pcall(previousRuntime.Library.Unload, previousRuntime.Library)
        if not ok then
            warn("[Midgard] Previous library unload failed: " .. tostring(err))
        end
    end
end

local Runtime = {
    State = "Booting",
    Library = nil,
    Unload = nil,
}
GlobalEnv[RuntimeKey] = Runtime

-- [Project Config]
local ProjectConfig = {
    SourceMode = "Local",
    LocalFolder = "Midgard-Dev",
    Repo = {
        LibraryUrl = LPH_ENCSTR(
            "https://raw.githubusercontent.com/matheusmerigo/Midgard-Roblox/refs/heads/main/UI/Library.lua"
        ),
    },
    DiscordInvite = "https://discord.gg/pW2X3GtveU",
    Window = {
        Title = "Midgard",
        Icon = 124851527934795,
        ShowToggleButton = true,
        Font = Enum.Font.BuilderSans,
    },
    Banner = {
        BrandName = "Midgard",
        BrandColorHex = "#FFFFFF",
        Height = 88,
    },
    AutoSave = {
        Folder = "Midgard/" .. tostring(game.GameId),
        SubFolder = LocalPlayer.Name,
        Debounce = 1,
    },
    Runtime = {
        PauseBypassInterval = 2,
    },
}

-- [Source Loader]
local function LoadRequired(name, url, filename)
    local sourceMode = ProjectConfig.SourceMode
    if sourceMode ~= "Local" and sourceMode ~= "GitHub" then
        error("[Midgard] Invalid SourceMode: " .. tostring(sourceMode))
    end

    local isLocal = sourceMode == "Local"
    local sourcePath = isLocal and (ProjectConfig.LocalFolder .. "/" .. filename) or url
    local maxAttempts = isLocal and 1 or 3
    if isLocal and type(readfile) ~= "function" then
        error("[Midgard] Local mode requires readfile: " .. sourcePath)
    end

    local lastReason
    for attempt = 1, maxAttempts do
        if GlobalEnv[RuntimeKey] ~= Runtime then
            return nil
        end

        local readOk, source = pcall(function()
            if isLocal then
                return readfile(sourcePath)
            end
            return (game :: any).HttpGet(game, sourcePath)
        end)
        if readOk and type(source) == "string" then
            local chunk, compileError = loadstring(source)
            if chunk then
                local runOk, result = pcall(chunk)
                if runOk and result ~= nil then
                    return result
                end
                lastReason = runOk and (name .. " returned nil") or tostring(result)
            else
                lastReason = name .. " failed: " .. tostring(compileError)
            end
        elseif not readOk then
            lastReason = tostring(source)
        else
            lastReason = ("readfile returned %s instead of source text"):format(type(source))
        end

        if attempt < maxAttempts then
            task.wait(1.5)
            if GlobalEnv[RuntimeKey] ~= Runtime then
                return nil
            end
        end
    end

    error(
        ("[Midgard] Failed to load %s from %s: %s | reason: %s"):format(
            tostring(name),
            sourceMode,
            sourcePath,
            tostring(lastReason)
        )
    )
end

local cacheBust = "?t=" .. math.floor(tick())
local Library = LoadRequired("Library", ProjectConfig.Repo.LibraryUrl .. cacheBust, "Midgard - Library.lua")
if not Library or GlobalEnv[RuntimeKey] ~= Runtime then
    if type(Library) == "table" and type(Library.Unload) == "function" then
        pcall(Library.Unload, Library)
    end
    return
end

Runtime.State = "Running"
Runtime.Library = Library

local Options = Library.Options
local Toggles = Library.Toggles

-- [Runtime State & Helpers]
local UI = {}
local Shared = {
    _Unloading = false,
    Support = {
        Clipboard = Library:HasClipboardSupport(),
        FpsCap = (type(setfpscap) == "function"),
    },
}

local cachedCharacter, cachedHumanoid, cachedRootPart

local function getMovementParts()
    local character = LocalPlayer.Character
    if not character then
        cachedCharacter, cachedHumanoid, cachedRootPart = nil, nil, nil
        return nil, nil, nil
    end

    if
        character ~= cachedCharacter
        or not (cachedHumanoid and cachedHumanoid.Parent == character)
        or not (cachedRootPart and cachedRootPart.Parent == character)
    then
        cachedCharacter = character
        cachedHumanoid = character:FindFirstChildOfClass("Humanoid")
        cachedRootPart = character:FindFirstChild("HumanoidRootPart")
    end

    return character, cachedHumanoid, cachedRootPart
end

function Shared.PerformUnload()
    if Shared._Unloading then
        return
    end
    Shared._Unloading = true

    Runtime.State = "Unloaded"
    if GlobalEnv[RuntimeKey] == Runtime then
        GlobalEnv[RuntimeKey] = nil
    end

    cachedCharacter, cachedHumanoid, cachedRootPart = nil, nil, nil

    if Library and Library.Unloaded ~= true then
        Library:Unload()
    end

    table.clear(UI)
end

Runtime.Unload = Shared.PerformUnload

-- [Main UI]
function Shared.BuildMainUI()
    UI.Window = Library:CreateWindow({
        Title = ProjectConfig.Window.Title,
        Icon = ProjectConfig.Window.Icon,
        ShowToggleButton = ProjectConfig.Window.ShowToggleButton,
        Font = ProjectConfig.Window.Font,
    })

    local HomeTab = UI.Window:AddTab("Home", 98122048728580)
    local SettingsTab = UI.Window:AddTab("Settings", 95940780435079, true)

    -- Home
    local displayName = ((LocalPlayer.DisplayName and LocalPlayer.DisplayName ~= "") and LocalPlayer.DisplayName)
        or LocalPlayer.Name
    HomeTab:AddBanner({
        AvatarId = LocalPlayer.UserId,
        Title = string.format(
            "<b>Welcome To</b> <font color='%s'><b>%s</b></font>, <b>%s</b>!",
            ProjectConfig.Banner.BrandColorHex,
            ProjectConfig.Banner.BrandName,
            displayName
        ),
        Height = ProjectConfig.Banner.Height,
    })

    local communitySection = HomeTab:AddLeftCollapse("Community", 98122048728580)
    communitySection:AddButton({
        Text = "Discord Invite",
        Func = function()
            Library:CopyToClipboard(ProjectConfig.DiscordInvite, "Discord Invite Copied")
        end,
        Disabled = not Shared.Support.Clipboard,
    })

    -- Settings (Left: Menu, Optimization | Right: Settings, Player)
    local menuSection = SettingsTab:AddLeftCollapse("Menu", 121879189012078)

    if not Library.IsMobile then
        menuSection:AddLabel("Menu"):AddKeybind("MenuKeybind", {
            Default = "U",
            NoUI = true,
            Text = "Menu keybind",
            Modes = { "Toggle", "Hold" },
            Mode = "Toggle",
        })
        UI.Window:SetToggleKeybind(Options.MenuKeybind)
    end

    menuSection:AddToggle("AutoShowUI", {
        Text = "Show UI",
        Default = false,
    })

    if not Library.IsMobile then
        menuSection:AddToggle("KeybindMenuOpen", {
            Default = Library.KeybindFrame.Visible,
            Text = "Key Bind Menu",
            Callback = function(value)
                Library.KeybindFrame.Visible = value
            end,
        })
    end

    menuSection:AddDivider()
    menuSection:AddDropdown("DPIDropdown", {
        Values = { "50%", "75%", "100%" },
        Default = Library.IsMobile and "75%" or "100%",
        Callback = function(value)
            local numericValue = value:gsub("%%", "")
            Library:SetDPIScale(tonumber(numericValue))
        end,
    })

    menuSection:AddButton("Unload", Shared.PerformUnload)

    local optimizationTab = SettingsTab:AddLeftCollapse("Optimization", 95950014318449)

    Library:ConfigureAutoSave({
        Folder = ProjectConfig.AutoSave.Folder,
        SubFolder = ProjectConfig.AutoSave.SubFolder,
        Debounce = ProjectConfig.AutoSave.Debounce,
    })
    local configSection = SettingsTab:AddRightCollapse("Settings", 95940780435079, 122811892296432)
    configSection:AddButton("Reset Settings", function()
        Library:ResetSettings()
        Library:Notify("Settings Reset", 2)
    end)

    local playerTabs = SettingsTab:AddRightCollapseTabs("Player", 115682965549777)
    local utilityTab = playerTabs:AddTab(115682965549777)
    local cameraTab = playerTabs:AddTab(98861525434450)

    -- Player -> Utility
    utilityTab:AddToggle("Noclip", { Text = "Noclip" })

    utilityTab:AddToggleWithSlider({
        ToggleId = "JumpPower",
        ToggleText = "Jump",
        SliderId = "JumpHeight",
        Default = 50,
        Limits = { 15, 200 },
        Increment = 5,
    })

    utilityTab:AddToggle("InfiniteJump", { Text = "Infinite Jump", Default = false })

    utilityTab:AddToggleWithSlider({
        ToggleId = "SpeedEnabled",
        ToggleText = "Speed",
        KeybindId = "SpeedKeybind",
        SliderId = "SpeedValue",
        Default = 30,
        Limits = { 15, 200 },
        Increment = 5,
    })

    utilityTab:AddToggleWithSlider({
        ToggleId = "FlightEnabled",
        ToggleText = "Flight",
        KeybindId = "FlightKeybind",
        SliderId = "FlightSpeed",
        Default = 50,
        Limits = { 10, 300 },
    })

    -- Player -> Camera
    cameraTab:AddSlider("CameraFOV", { Text = "Camera FOV", Default = 70, Limits = { 0, 200 }, Increment = 5 })
    cameraTab:AddToggle("InfiniteCamera", { Text = "Infinite Camera", Default = false })
    cameraTab:AddDivider()
    cameraTab:AddDropdown("SpectateTarget", {
        SpecialType = "Player",
        ExcludeLocalPlayer = true,
        Text = "Select Player",
        Variant = "Popup",
    })
    cameraTab:AddToggle("SpectateEnabled", { Text = "Spectate Player", Default = false })
    cameraTab:AddDivider()
    cameraTab:AddToggleWithSlider({
        ToggleId = "FreecamEnabled",
        ToggleText = "Freecam",
        KeybindId = "FreecamKeybind",
        SliderId = "FreecamSpeed",
        SliderText = "Speed",
        Default = 60,
        Limits = { 10, 300 },
    })

    -- Optimization
    optimizationTab:AddToggle("NoFog", { Text = "No Fog", Default = false })
    optimizationTab:AddToggle("Fullbright", { Text = "Fullbright", Default = false })
    optimizationTab:AddToggle("PerformanceMode", { Text = "Performance", Default = false })
    optimizationTab:AddToggle("Disable3DRender", { Text = "Black Screen" })
    optimizationTab:AddInput("FpsCapValue", {
        Text = "FPS",
        Default = "60",
        Numeric = true,
        DigitsOnly = true,
        MaxLength = 3,
        AllowEmpty = false,
        EmptyReset = "60",
        Finished = true,
        ClearTextOnFocus = false,
        Placeholder = "60",
        Compact = true,
        BoxWidth = 60,
        Disabled = not Shared.Support.FpsCap,
    })

    Library:StartAutoSave()
    if Toggles.AutoShowUI then
        UI.Window:SetAutoShow(Toggles.AutoShowUI.Value == true)
    end
end

-- [Universal Features]
function Shared.RegisterUniversalFeatures()
    local Lighting = Services.Lighting
    local UserInputService = Services.UserInputService
    local KeyCode = Enum.KeyCode
    local WHITE = Color3.new(1, 1, 1)

    local function isFlightActive()
        return Toggles.FlightEnabled and Toggles.FlightEnabled.Value == true
    end

    local function getMoveInput(lookVector, rightVector, upVector)
        if UserInputService:GetFocusedTextBox() then
            return Vector3.zero
        end

        local moveDirection = Vector3.zero
        if UserInputService:IsKeyDown(KeyCode.W) then
            moveDirection += lookVector
        end
        if UserInputService:IsKeyDown(KeyCode.S) then
            moveDirection -= lookVector
        end
        if UserInputService:IsKeyDown(KeyCode.A) then
            moveDirection -= rightVector
        end
        if UserInputService:IsKeyDown(KeyCode.D) then
            moveDirection += rightVector
        end
        if UserInputService:IsKeyDown(KeyCode.Space) then
            moveDirection += upVector
        end
        if UserInputService:IsKeyDown(KeyCode.LeftShift) or UserInputService:IsKeyDown(KeyCode.LeftControl) then
            moveDirection -= upVector
        end
        return moveDirection
    end

    local originalGlobalShadows = nil
    local function syncGlobalShadows()
        local shouldDisableShadows = not Library.Unloaded
            and (
                (Toggles.Fullbright and Toggles.Fullbright.Value)
                or (Toggles.PerformanceMode and Toggles.PerformanceMode.Value)
            )
        if shouldDisableShadows then
            if originalGlobalShadows == nil then
                originalGlobalShadows = Lighting.GlobalShadows
            end
            if Lighting.GlobalShadows ~= false then
                Lighting.GlobalShadows = false
            end
        elseif originalGlobalShadows ~= nil then
            Lighting.GlobalShadows = originalGlobalShadows
            originalGlobalShadows = nil
        end
    end

    -- Noclip
    do
        local partCache = { Character = nil, Parts = {}, Dirty = true }
        local originalCollide = setmetatable({}, { __mode = "k" })

        local function resetNoclipCache()
            Library:DisconnectSignalGroup("NoclipCache")
            for part in originalCollide do
                if part and part.Parent then
                    part.CanCollide = true
                end
            end
            table.clear(originalCollide)
            table.clear(partCache.Parts)
            partCache.Character = nil
            partCache.Dirty = true
        end

        local function getNoclipParts(character)
            if not character then
                return nil
            end
            if partCache.Character ~= character then
                partCache.Character = character
                partCache.Dirty = true
                table.clear(originalCollide)
                Library:DisconnectSignalGroup("NoclipCache")
                Library:ConnectSignalGroup("NoclipCache", character.DescendantAdded, function(descendant)
                    if descendant:IsA("BasePart") then
                        partCache.Dirty = true
                    end
                end)
                Library:ConnectSignalGroup("NoclipCache", character.DescendantRemoving, function(descendant)
                    if descendant:IsA("BasePart") then
                        originalCollide[descendant] = nil
                        partCache.Dirty = true
                    end
                end)
            end

            if partCache.Dirty then
                local parts = partCache.Parts
                table.clear(parts)
                for _, descendant in character:GetDescendants() do
                    if descendant:IsA("BasePart") then
                        parts[#parts + 1] = descendant
                    end
                end
                partCache.Dirty = false
            end

            return partCache.Parts
        end

        local applyNoclip = LPH_NO_VIRTUALIZE(function()
            local character = LocalPlayer.Character
            if not character or not character.Parent then
                if partCache.Character then
                    resetNoclipCache()
                end
                return
            end
            local parts = getNoclipParts(character)
            if not parts then
                return
            end
            for _, part in parts do
                if part and part.Parent and part.CanCollide then
                    originalCollide[part] = true
                    part.CanCollide = false
                end
            end
        end)

        Library:RegisterFeature({
            Name = "Noclip",
            Toggle = Toggles.Noclip,
            Start = function(ctx)
                applyNoclip()
                ctx.Connect(RunService.Stepped, applyNoclip)
            end,
            Stop = resetNoclipCache,
        })
    end

    -- Jump
    do
        local originalJumpState = nil
        local isApplying = false

        local function applyJumpHeight()
            if isApplying then
                return
            end
            local _, humanoid = getMovementParts()
            if not humanoid then
                return
            end

            if not originalJumpState or originalJumpState.Humanoid ~= humanoid then
                originalJumpState = {
                    Humanoid = humanoid,
                    UseJumpPower = humanoid.UseJumpPower,
                    JumpPower = humanoid.JumpPower,
                    JumpHeight = humanoid.JumpHeight,
                }
            end

            local targetJumpPower = Library:GetOptionNumber(Options, "JumpHeight", 50)
            if humanoid.UseJumpPower == true and humanoid.JumpPower == targetJumpPower then
                return
            end

            isApplying = true
            if humanoid.UseJumpPower ~= true then
                humanoid.UseJumpPower = true
            end
            if humanoid.JumpPower ~= targetJumpPower then
                humanoid.JumpPower = targetJumpPower
            end
            isApplying = false
        end

        Library:RegisterFeature({
            Name = "JumpMod",
            Toggle = Toggles.JumpPower,
            Option = Options.JumpHeight,
            Respawn = true,
            OnOptionChanged = applyJumpHeight,
            Start = function(ctx)
                local _, humanoid = getMovementParts()
                if humanoid then
                    applyJumpHeight()
                    ctx.Connect(humanoid:GetPropertyChangedSignal("JumpPower"), applyJumpHeight)
                    ctx.Connect(humanoid:GetPropertyChangedSignal("JumpHeight"), applyJumpHeight)
                    ctx.Connect(humanoid:GetPropertyChangedSignal("UseJumpPower"), applyJumpHeight)
                    ctx.Connect(humanoid.StateChanged, function(_, newState)
                        if newState == Enum.HumanoidStateType.Jumping and not isFlightActive() then
                            local _, _, rootPart = getMovementParts()
                            if rootPart then
                                local targetJumpPower = Library:GetOptionNumber(Options, "JumpHeight", 50)
                                local velocity = rootPart.AssemblyLinearVelocity
                                rootPart.AssemblyLinearVelocity = Vector3.new(velocity.X, targetJumpPower, velocity.Z)
                            end
                        end
                    end)
                end
            end,
            Stop = function()
                local _, humanoid = getMovementParts()
                if humanoid and originalJumpState and originalJumpState.Humanoid == humanoid then
                    isApplying = true
                    humanoid.UseJumpPower = originalJumpState.UseJumpPower
                    humanoid.JumpPower = originalJumpState.JumpPower
                    humanoid.JumpHeight = originalJumpState.JumpHeight
                    isApplying = false
                end
                originalJumpState = nil
            end,
        })
    end

    -- Infinite Jump
    Library:RegisterFeature({
        Name = "InfiniteJump",
        Toggle = Toggles.InfiniteJump,
        Start = function(ctx)
            ctx.Connect(UserInputService.JumpRequest, function()
                if isFlightActive() or UserInputService:GetFocusedTextBox() then
                    return
                end
                local _, humanoid = getMovementParts()
                if humanoid then
                    humanoid:ChangeState(Enum.HumanoidStateType.Jumping)
                    humanoid.Jump = true
                end
            end)
        end,
    })

    -- Speed
    Library:RegisterFeature({
        Name = "Speed",
        Toggle = Toggles.SpeedEnabled,
        Start = function(ctx)
            ctx.Connect(RunService.RenderStepped, function(deltaTime)
                if isFlightActive() then
                    return
                end
                local _, humanoid, rootPart = getMovementParts()
                if not (humanoid and rootPart) then
                    return
                end

                local moveDirection = humanoid.MoveDirection
                if moveDirection.Magnitude <= 0 then
                    return
                end

                local speed = Library:GetOptionNumber(Options, "SpeedValue", 30)
                local extraSpeed = math.max(speed - humanoid.WalkSpeed, 0)
                if extraSpeed <= 0 then
                    return
                end

                rootPart.CFrame += moveDirection.Unit * (extraSpeed * math.min(deltaTime, 0.05))
            end)
        end,
    })

    -- Flight
    do
        local IS_TOUCH_ENABLED = UserInputService.TouchEnabled

        Library:RegisterFeature({
            Name = "Flight",
            Toggle = Toggles.FlightEnabled,
            Respawn = true,
            Start = function(ctx)
                local hoverPosition = nil

                ctx.Connect(RunService.RenderStepped, function(deltaTime)
                    local _, humanoid, rootPart = getMovementParts()
                    local camera = workspace.CurrentCamera
                    if not (rootPart and camera) then
                        return
                    end

                    local cameraCFrame = camera.CFrame
                    local moveDirection =
                        getMoveInput(cameraCFrame.LookVector, cameraCFrame.RightVector, cameraCFrame.UpVector)

                    if IS_TOUCH_ENABLED and humanoid and humanoid.MoveDirection.Magnitude > 0 then
                        moveDirection += humanoid.MoveDirection
                    end

                    rootPart.AssemblyAngularVelocity = Vector3.zero

                    if moveDirection.Magnitude > 0 then
                        hoverPosition = nil
                        local speed = Library:GetOptionNumber(Options, "FlightSpeed", 50)
                        local velocity = moveDirection.Unit * speed
                        rootPart.AssemblyLinearVelocity = Vector3.new(
                            velocity.X,
                            velocity.Y + 0.5 * workspace.Gravity * math.min(deltaTime, 0.05),
                            velocity.Z
                        )
                    else
                        if hoverPosition == nil or (rootPart.Position - hoverPosition).Magnitude > 20 then
                            hoverPosition = rootPart.Position
                        end
                        rootPart.AssemblyLinearVelocity = Vector3.zero
                        rootPart.CFrame = CFrame.new(hoverPosition) * rootPart.CFrame.Rotation
                    end
                end)
            end,
            Stop = function()
                local _, _, rootPart = getMovementParts()
                if rootPart then
                    rootPart.AssemblyAngularVelocity = Vector3.zero
                    rootPart.AssemblyLinearVelocity = Vector3.zero
                end
            end,
        })
    end

    -- Infinite Camera
    do
        local originalCameraMaxZoom = nil
        Library:RegisterFeature({
            Name = "InfiniteCamera",
            Toggle = Toggles.InfiniteCamera,
            Start = function()
                originalCameraMaxZoom = originalCameraMaxZoom or LocalPlayer.CameraMaxZoomDistance
                LocalPlayer.CameraMaxZoomDistance = 1e10
            end,
            Stop = function()
                if originalCameraMaxZoom ~= nil then
                    LocalPlayer.CameraMaxZoomDistance = originalCameraMaxZoom
                    originalCameraMaxZoom = nil
                end
            end,
        })
    end

    -- Camera FOV
    do
        local originalFov = nil
        local isApplying = false
        local isCameraBound = false

        local function applyFov(fov)
            local camera = workspace.CurrentCamera
            if not camera or isApplying then
                return
            end
            if originalFov == nil then
                originalFov = camera.FieldOfView
            end
            local targetFov = tonumber(fov) or 70
            if camera.FieldOfView == targetFov then
                return
            end
            isApplying = true
            camera.FieldOfView = targetFov
            isApplying = false
        end

        local function bindCamera(camera)
            Library:DisconnectSignalGroup("CameraFOVProp")
            if not camera then
                return
            end
            applyFov(Options.CameraFOV.Value)
            Library:ConnectSignalGroup("CameraFOVProp", camera:GetPropertyChangedSignal("FieldOfView"), function()
                applyFov(Options.CameraFOV.Value)
            end)
        end

        local function ensureCameraBound(ctx)
            if isCameraBound then
                return
            end
            isCameraBound = true
            bindCamera(workspace.CurrentCamera)
            ctx.Connect(workspace:GetPropertyChangedSignal("CurrentCamera"), function()
                bindCamera(workspace.CurrentCamera)
            end)
        end

        Library:RegisterFeature({
            Name = "CameraFOV",
            Option = Options.CameraFOV,
            Start = function(ctx)
                if Options.CameraFOV and Options.CameraFOV.Value ~= Options.CameraFOV.Default then
                    ensureCameraBound(ctx)
                end
            end,
            OnOptionChanged = function(fov, ctx)
                ensureCameraBound(ctx)
                applyFov(fov)
            end,
            Stop = function()
                Library:DisconnectSignalGroup("CameraFOVProp")
                isCameraBound = false
                local camera = workspace.CurrentCamera
                if camera and originalFov ~= nil then
                    isApplying = true
                    camera.FieldOfView = originalFov
                    isApplying = false
                end
                originalFov = nil
            end,
        })
    end

    -- Spectate
    do
        local SPECTATE_RENDER_KEY = "Midgard_SpectateCamera"
        local SPECTATE_PRIORITY = Enum.RenderPriority.Camera.Value - 1
        local originalCameraType = nil

        local function resolveSpectateSubject(targetCharacter)
            local humanoid = targetCharacter:FindFirstChildOfClass("Humanoid")
            if humanoid then
                return humanoid
            end

            if targetCharacter.PrimaryPart then
                return targetCharacter.PrimaryPart
            end

            local rootPart = targetCharacter:FindFirstChild("HumanoidRootPart")
            if rootPart and rootPart:IsA("BasePart") then
                return rootPart
            end

            local head = targetCharacter:FindFirstChild("Head")
            if head and head:IsA("BasePart") then
                return head
            end

            return nil
        end

        local function unbindSpectateLoop()
            pcall(RunService.UnbindFromRenderStep, RunService, SPECTATE_RENDER_KEY)
            Library:DisconnectSignalGroup("SpectateLoop")
        end

        local function bindSpectateTarget(ctx, target)
            unbindSpectateLoop()
            local targetPlayer = type(target) == "string" and Services.Players:FindFirstChild(target) or target
            if not (typeof(targetPlayer) == "Instance" and targetPlayer:IsA("Player")) then
                return false
            end

            local cachedTargetCharacter = nil
            local cachedTargetSubject = nil
            local lastStreamRequestAt = 0

            RunService:BindToRenderStep(SPECTATE_RENDER_KEY, SPECTATE_PRIORITY, function()
                if not ctx.IsActive() then
                    unbindSpectateLoop()
                    return
                end
                if not targetPlayer.Parent then
                    if Toggles.SpectateEnabled and Toggles.SpectateEnabled.Value then
                        Toggles.SpectateEnabled:SetValue(false)
                    end
                    return
                end

                local camera = workspace.CurrentCamera
                local targetCharacter = targetPlayer.Character
                if not (camera and targetCharacter) then
                    cachedTargetCharacter, cachedTargetSubject = nil, nil
                    return
                end

                if
                    targetCharacter ~= cachedTargetCharacter
                    or not (cachedTargetSubject and cachedTargetSubject:IsDescendantOf(targetCharacter))
                then
                    cachedTargetCharacter = targetCharacter
                    cachedTargetSubject = resolveSpectateSubject(targetCharacter)
                end

                if not cachedTargetSubject and workspace.StreamingEnabled then
                    local now = os.clock()
                    if now - lastStreamRequestAt >= 1.5 then
                        lastStreamRequestAt = now
                        local pivotPos = targetCharacter:GetPivot().Position
                        task.spawn(pcall, LocalPlayer.RequestStreamAroundAsync, LocalPlayer, pivotPos)
                    end
                end

                if cachedTargetSubject then
                    if camera.CameraType ~= Enum.CameraType.Custom then
                        camera.CameraType = Enum.CameraType.Custom
                    end
                    if camera.CameraSubject ~= cachedTargetSubject then
                        camera.CameraSubject = cachedTargetSubject
                    end
                end
            end)
            return true
        end

        Library:RegisterFeature({
            Name = "Spectate",
            Toggle = Toggles.SpectateEnabled,
            Option = Options.SpectateTarget,
            Start = function(ctx)
                Library:DisconnectSignalGroup("SpectateRestore")
                if Toggles.FreecamEnabled and Toggles.FreecamEnabled.Value then
                    Toggles.FreecamEnabled:SetValue(false)
                end
                local camera = workspace.CurrentCamera
                if camera and originalCameraType == nil then
                    originalCameraType = camera.CameraType
                end
                local target = Options.SpectateTarget and Options.SpectateTarget.Value
                if not target or not bindSpectateTarget(ctx, target) then
                    Library:Notify("Select A Player To Spectate", 3)
                    Toggles.SpectateEnabled:SetValue(false)
                end
            end,
            OnOptionChanged = function(target, ctx)
                if not target or not bindSpectateTarget(ctx, target) then
                    Toggles.SpectateEnabled:SetValue(false)
                end
            end,
            Stop = function()
                unbindSpectateLoop()
                Library:DisconnectSignalGroup("SpectateRestore")

                local camera = workspace.CurrentCamera
                if camera and originalCameraType ~= nil then
                    camera.CameraType = originalCameraType
                end
                originalCameraType = nil

                local _, humanoid, rootPart = getMovementParts()
                local restoreSubject = humanoid or rootPart
                if camera and restoreSubject then
                    camera.CameraSubject = restoreSubject
                else
                    Library:ConnectSignalGroup("SpectateRestore", LocalPlayer.CharacterAdded, function(character)
                        Library:DisconnectSignalGroup("SpectateRestore")
                        if Toggles.SpectateEnabled and Toggles.SpectateEnabled.Value then
                            return
                        end
                        local currentCamera = workspace.CurrentCamera
                        local nextSubject = character:WaitForChild("Humanoid", 5)
                            or character:FindFirstChild("HumanoidRootPart")
                        if currentCamera and nextSubject then
                            currentCamera.CameraSubject = nextSubject
                        end
                    end)
                end
            end,
        })
    end

    -- Freecam
    do
        local RIGHT_MOUSE_BUTTON = Enum.UserInputType.MouseButton2
        local MOUSE_SENSITIVITY = 0.004
        local MAX_PITCH = math.rad(89)
        local originalCameraType = nil
        local originalMouseBehavior = nil
        local originalAnchored = nil
        local originalAutoRotate = nil
        local anchoredRoot = nil
        local lockedHumanoid = nil
        local controlsDisabled = false
        local cachedPlayerModule = nil
        local cachedControls = nil

        local function setPlayerControlsEnabled(enabled)
            local playerScripts = LocalPlayer:FindFirstChildOfClass("PlayerScripts")
            local playerModule = playerScripts and playerScripts:FindFirstChild("PlayerModule")
            if not playerModule then
                cachedPlayerModule, cachedControls = nil, nil
                return false
            end

            if playerModule ~= cachedPlayerModule or type(cachedControls) ~= "table" then
                local ok, moduleTable = pcall(require, playerModule)
                if not ok or type(moduleTable) ~= "table" or type(moduleTable.GetControls) ~= "function" then
                    return false
                end
                local okCtrl, controls = pcall(moduleTable.GetControls, moduleTable)
                if not okCtrl or type(controls) ~= "table" then
                    return false
                end
                cachedPlayerModule = playerModule
                cachedControls = controls
            end

            local method = enabled and cachedControls.Enable or cachedControls.Disable
            return type(method) == "function" and pcall(method, cachedControls) or false
        end

        Library:RegisterFeature({
            Name = "Freecam",
            Toggle = Toggles.FreecamEnabled,
            Start = function(ctx)
                if Toggles.SpectateEnabled and Toggles.SpectateEnabled.Value then
                    Toggles.SpectateEnabled:SetValue(false)
                end

                local camera = workspace.CurrentCamera
                if not camera then
                    Toggles.FreecamEnabled:SetValue(false)
                    return
                end

                originalCameraType = camera.CameraType
                originalMouseBehavior = UserInputService.MouseBehavior

                controlsDisabled = setPlayerControlsEnabled(false)

                local _, humanoid, rootPart = getMovementParts()
                if humanoid then
                    lockedHumanoid = humanoid
                    originalAutoRotate = humanoid.AutoRotate
                    humanoid.AutoRotate = false
                    humanoid:Move(Vector3.zero)
                end
                if rootPart then
                    anchoredRoot = rootPart
                    originalAnchored = rootPart.Anchored
                    rootPart.Anchored = true
                    rootPart.AssemblyLinearVelocity = Vector3.zero
                end

                camera.CameraType = Enum.CameraType.Scriptable
                local cameraPosition = camera.CFrame.Position
                local pitch, yaw = camera.CFrame:ToEulerAnglesYXZ()

                ctx.Connect(RunService.RenderStepped, function(deltaTime)
                    local currentCamera = workspace.CurrentCamera
                    if not currentCamera then
                        return
                    end
                    if currentCamera.CameraType ~= Enum.CameraType.Scriptable then
                        currentCamera.CameraType = Enum.CameraType.Scriptable
                    end

                    local isRightMouseDown = UserInputService:IsMouseButtonPressed(RIGHT_MOUSE_BUTTON)
                    if
                        isRightMouseDown
                        and UserInputService.MouseBehavior ~= Enum.MouseBehavior.LockCurrentPosition
                    then
                        UserInputService.MouseBehavior = Enum.MouseBehavior.LockCurrentPosition
                    elseif
                        not isRightMouseDown
                        and UserInputService.MouseBehavior == Enum.MouseBehavior.LockCurrentPosition
                    then
                        UserInputService.MouseBehavior = originalMouseBehavior or Enum.MouseBehavior.Default
                    end

                    if isRightMouseDown or UserInputService.MouseBehavior == Enum.MouseBehavior.LockCenter then
                        local delta = UserInputService:GetMouseDelta()
                        yaw -= delta.X * MOUSE_SENSITIVITY
                        pitch = math.clamp(pitch - delta.Y * MOUSE_SENSITIVITY, -MAX_PITCH, MAX_PITCH)
                    end

                    local cameraRotation = CFrame.fromEulerAnglesYXZ(pitch, yaw, 0)
                    local moveDirection =
                        getMoveInput(cameraRotation.LookVector, cameraRotation.RightVector, Vector3.yAxis)

                    if moveDirection.Magnitude > 0 then
                        local speed = Library:GetOptionNumber(Options, "FreecamSpeed", 60)
                        cameraPosition += moveDirection.Unit * speed * math.min(deltaTime, 0.1)
                    end

                    currentCamera.CFrame = CFrame.new(cameraPosition) * cameraRotation
                end)
            end,
            Stop = function()
                if originalMouseBehavior ~= nil then
                    UserInputService.MouseBehavior = originalMouseBehavior
                    originalMouseBehavior = nil
                end

                if controlsDisabled then
                    setPlayerControlsEnabled(true)
                    controlsDisabled = false
                end
                cachedPlayerModule, cachedControls = nil, nil

                if lockedHumanoid and lockedHumanoid.Parent and originalAutoRotate ~= nil then
                    lockedHumanoid.AutoRotate = originalAutoRotate
                end
                lockedHumanoid = nil
                originalAutoRotate = nil

                if anchoredRoot and anchoredRoot.Parent then
                    anchoredRoot.Anchored = originalAnchored == true
                end
                anchoredRoot = nil
                originalAnchored = nil

                local camera = workspace.CurrentCamera
                local _, humanoid = getMovementParts()
                if camera then
                    camera.CameraType = originalCameraType or Enum.CameraType.Custom
                    if humanoid then
                        camera.CameraSubject = humanoid
                    end
                end
                originalCameraType = nil
            end,
        })
    end

    -- No Fog
    do
        local POST_EFFECT_CLASSES = {
            BloomEffect = true,
            SunRaysEffect = true,
            DepthOfFieldEffect = true,
            ColorCorrectionEffect = true,
            BlurEffect = true,
        }
        local savedFogState = nil

        local function disableFogInstance(instance)
            if not savedFogState then
                return
            end
            if POST_EFFECT_CLASSES[instance.ClassName] then
                if instance.Enabled then
                    savedFogState.Effects[instance] = true
                    instance.Enabled = false
                end
            elseif instance.ClassName == "Atmosphere" then
                if savedFogState.Atmospheres[instance] == nil then
                    savedFogState.Atmospheres[instance] = {
                        Density = instance.Density,
                        Haze = instance.Haze,
                        Glare = instance.Glare,
                    }
                end
                instance.Density = 0
                instance.Haze = 0
                instance.Glare = 0
            end
        end

        Library:RegisterFeature({
            Name = "NoFog",
            Toggle = Toggles.NoFog,
            Start = function(ctx)
                if savedFogState then
                    return
                end
                savedFogState = {
                    FogEnd = Lighting.FogEnd,
                    FogStart = Lighting.FogStart,
                    Effects = setmetatable({}, { __mode = "k" }),
                    Atmospheres = setmetatable({}, { __mode = "k" }),
                }
                Lighting.FogEnd, Lighting.FogStart = 1e10, 1e10
                for _, descendant in Lighting:GetDescendants() do
                    disableFogInstance(descendant)
                end
                ctx.Connect(Lighting.DescendantAdded, disableFogInstance)
                ctx.Connect(Lighting.DescendantRemoving, function(instance)
                    if not savedFogState then
                        return
                    end
                    savedFogState.Effects[instance] = nil
                    savedFogState.Atmospheres[instance] = nil
                end)
            end,
            Stop = function()
                if not savedFogState then
                    return
                end
                Lighting.FogEnd, Lighting.FogStart = savedFogState.FogEnd, savedFogState.FogStart
                for effect in savedFogState.Effects do
                    if effect and effect.Parent then
                        effect.Enabled = true
                    end
                end
                for atmosphere, savedValues in savedFogState.Atmospheres do
                    if atmosphere and atmosphere.Parent then
                        atmosphere.Density, atmosphere.Haze, atmosphere.Glare =
                            savedValues.Density, savedValues.Haze, savedValues.Glare
                    end
                end
                savedFogState = nil
            end,
        })
    end

    -- Fullbright
    do
        local LIGHTING_TARGETS = {
            Brightness = 2,
            Ambient = WHITE,
            OutdoorAmbient = WHITE,
        }
        local WATCHED_PROPS = {
            Brightness = true,
            GlobalShadows = true,
            Ambient = true,
            OutdoorAmbient = true,
        }
        local savedLightingState = nil
        local isApplying = false

        local function applyFullbright()
            if isApplying then
                return
            end
            isApplying = true
            for propertyName, targetValue in LIGHTING_TARGETS do
                if Lighting[propertyName] ~= targetValue then
                    Lighting[propertyName] = targetValue
                end
            end
            syncGlobalShadows()
            isApplying = false
        end

        Library:RegisterFeature({
            Name = "Fullbright",
            Toggle = Toggles.Fullbright,
            Start = function(ctx)
                if savedLightingState == nil then
                    local snapshot = {}
                    for propertyName in LIGHTING_TARGETS do
                        snapshot[propertyName] = Lighting[propertyName]
                    end
                    savedLightingState = snapshot
                end
                applyFullbright()
                ctx.Connect(Lighting.Changed, function(propertyName)
                    if WATCHED_PROPS[propertyName] and ctx.IsActive() then
                        applyFullbright()
                    end
                end)
            end,
            Stop = function()
                if savedLightingState then
                    local saved = savedLightingState
                    savedLightingState = nil
                    isApplying = true
                    for propertyName, originalValue in saved do
                        Lighting[propertyName] = originalValue
                    end
                    syncGlobalShadows()
                    isApplying = false
                end
            end,
        })
    end

    -- Performance Mode
    do
        local EFFECT_CLASSES = {
            ParticleEmitter = true,
            Trail = true,
            Beam = true,
            Fire = true,
            Smoke = true,
            Sparkles = true,
            PointLight = true,
            SpotLight = true,
            SurfaceLight = true,
        }

        local WATER_PROPERTIES = {
            "WaterWaveSize",
            "WaterWaveSpeed",
            "WaterReflectance",
            "WaterTransparency",
        }

        local performanceState = nil

        local function setQualityLevel(level)
            local rendering = settings().Rendering
            local previous = rendering.QualityLevel
            rendering.QualityLevel = level
            return previous
        end

        local function setTerrainDecoration(terrain, enabled)
            local previous = terrain.Decoration
            terrain.Decoration = enabled
            return previous
        end

        local function disableEffect(instance, state)
            if EFFECT_CLASSES[instance.ClassName] and instance.Enabled == true then
                instance.Enabled = false
                state.DisabledEffects[instance] = true
            end
        end

        local function runTimeSliced(items, shouldContinue, callback)
            Library:TaskSpawn(function()
                local sliceStart = os.clock()
                for _, item in items do
                    if not shouldContinue() then
                        break
                    end
                    callback(item)
                    if (os.clock() - sliceStart) >= 0.003 then
                        task.wait()
                        sliceStart = os.clock()
                    end
                end
            end)
        end

        Library:RegisterFeature({
            Name = "PerformanceMode",
            Toggle = Toggles.PerformanceMode,
            Start = function(ctx)
                local terrain = workspace.Terrain
                local current = {
                    DisabledEffects = setmetatable({}, { __mode = "k" }),
                    QualityLevel = nil,
                    Terrain = nil,
                }
                performanceState = current

                syncGlobalShadows()

                local renderOk, previousQuality = pcall(setQualityLevel, Enum.QualityLevel.Level01)
                if renderOk then
                    current.QualityLevel = previousQuality
                end

                if terrain then
                    local savedTerrain = {}
                    for _, propertyName in WATER_PROPERTIES do
                        savedTerrain[propertyName] = terrain[propertyName]
                        terrain[propertyName] = 0
                    end
                    current.Terrain = savedTerrain
                    local decorationOk, previousDecoration = pcall(setTerrainDecoration, terrain, false)
                    if decorationOk then
                        savedTerrain.Decoration = previousDecoration
                    end
                end

                ctx.Connect(workspace.DescendantAdded, function(instance)
                    disableEffect(instance, current)
                end)
                ctx.Connect(workspace.DescendantRemoving, function(instance)
                    current.DisabledEffects[instance] = nil
                end)

                runTimeSliced(workspace:GetDescendants(), function()
                    return ctx.IsActive() and performanceState == current
                end, function(instance)
                    disableEffect(instance, current)
                end)
            end,
            Stop = function()
                if not performanceState then
                    return
                end
                local current = performanceState
                performanceState = nil

                syncGlobalShadows()

                if current.QualityLevel ~= nil then
                    pcall(setQualityLevel, current.QualityLevel)
                end

                local terrain = workspace.Terrain
                if terrain and current.Terrain then
                    for _, propertyName in WATER_PROPERTIES do
                        terrain[propertyName] = current.Terrain[propertyName]
                    end
                    if current.Terrain.Decoration ~= nil then
                        pcall(setTerrainDecoration, terrain, current.Terrain.Decoration)
                    end
                end

                if Library.Unloaded then
                    for instance in current.DisabledEffects do
                        if instance and instance.Parent then
                            instance.Enabled = true
                        end
                    end
                else
                    local restoreList = {}
                    for instance in current.DisabledEffects do
                        restoreList[#restoreList + 1] = instance
                    end
                    runTimeSliced(restoreList, function()
                        return performanceState == nil and not Library.Unloaded
                    end, function(instance)
                        if instance and instance.Parent then
                            instance.Enabled = true
                        end
                    end)
                end
            end,
        })
    end

    -- Black Screen (Disable 3D Render)
    do
        local blackScreenGui = nil

        local function destroyBlackScreen()
            if blackScreenGui then
                blackScreenGui:Destroy()
                blackScreenGui = nil
            end
        end

        local function createBlackScreen()
            destroyBlackScreen()

            local screenGui = Instance.new("ScreenGui")
            screenGui.Name = "MidgardBlackScreen"
            screenGui.DisplayOrder = 998
            screenGui.IgnoreGuiInset = true
            screenGui.ResetOnSpawn = false

            local frame = Instance.new("Frame")
            frame.Name = "BlackScreen"
            frame.BackgroundColor3 = Color3.new(0, 0, 0)
            frame.BackgroundTransparency = 0
            frame.BorderSizePixel = 0
            frame.Size = UDim2.fromScale(1, 1)
            frame.Position = UDim2.fromScale(0, 0)
            frame.Parent = screenGui

            local protect = (type(protectgui) == "function" and protectgui) or (syn and syn.protect_gui)
            if type(protect) == "function" then
                pcall(protect, screenGui)
            end

            local parentTarget = nil
            if type(gethui) == "function" then
                local ok, hui = pcall(gethui)
                if ok and hui then
                    parentTarget = hui
                end
            end
            if not parentTarget then
                local ok, coreGui = pcall(function()
                    return Services.CoreGui
                end)
                if ok then
                    parentTarget = coreGui
                end
            end

            local parented = parentTarget ~= nil
                and pcall(function()
                    screenGui.Parent = parentTarget
                end)
            if not (parented and screenGui.Parent) then
                screenGui.Parent = LocalPlayer:WaitForChild("PlayerGui")
            end

            blackScreenGui = screenGui
        end

        Library:RegisterFeature({
            Name = "Disable3DRender",
            Toggle = Toggles.Disable3DRender,
            Start = function()
                createBlackScreen()
                pcall(RunService.Set3dRenderingEnabled, RunService, false)
            end,
            Stop = function()
                destroyBlackScreen()
                pcall(RunService.Set3dRenderingEnabled, RunService, true)
            end,
        })
    end

    -- FPS Cap
    do
        local originalFpsCap = nil
        local hasAppliedFpsCap = false

        local function applyFpsCap(value)
            if not Shared.Support.FpsCap then
                return
            end

            local trimmed = type(value) == "string" and Library:Trim(value) or value
            if trimmed == "" or trimmed == nil then
                if hasAppliedFpsCap then
                    pcall(setfpscap, type(originalFpsCap) == "number" and originalFpsCap or 0)
                    hasAppliedFpsCap = false
                end
                return
            end

            local targetCap = tonumber(trimmed)
            if not targetCap then
                return
            end

            if not hasAppliedFpsCap and originalFpsCap == nil and type(getfpscap) == "function" then
                local ok, current = pcall(getfpscap)
                if ok and type(current) == "number" then
                    originalFpsCap = current
                end
            end

            hasAppliedFpsCap = pcall(setfpscap, math.max(targetCap, 0)) or hasAppliedFpsCap
        end

        Library:RegisterFeature({
            Name = "FpsCap",
            Option = Options.FpsCapValue,
            Start = function()
                local rawValue = Options.FpsCapValue and Options.FpsCapValue.Value
                if type(rawValue) == "string" and rawValue:match("%S") and rawValue ~= Options.FpsCapValue.Default then
                    applyFpsCap(rawValue)
                end
            end,
            OnOptionChanged = applyFpsCap,
            Stop = function()
                if hasAppliedFpsCap then
                    applyFpsCap("")
                end
                originalFpsCap = nil
            end,
        })
    end
end

-- [Runtime Services]
function Shared.StartRuntimeServices()
    local CoreGui = Services.CoreGui
    local VirtualUser = Services.VirtualUser
    local disabledConnections = {}

    local function disableSignalConnections(signal)
        local getConnectionsFn = getconnections or get_signal_cons
        if not (signal and type(getConnectionsFn) == "function") then
            return
        end

        local ok, connections = pcall(getConnectionsFn, signal)
        if not ok or type(connections) ~= "table" then
            return
        end

        for _, connection in connections do
            local stateOk, enabled, disable, enable = pcall(function()
                return connection.Enabled, connection.Disable, connection.Enable
            end)
            if stateOk and enabled == true and type(disable) == "function" and type(enable) == "function" then
                if pcall(disable, connection) then
                    disabledConnections[connection] = enable
                end
            end
        end
    end

    Library:OnUnload(function()
        for connection, enable in disabledConnections do
            pcall(enable, connection)
            disabledConnections[connection] = nil
        end
    end)

    local function applyPauseBypass()
        if Library.Unloaded then
            return
        end

        local pauseGui = CoreGui:FindFirstChild("RobloxNetworkPauseNotification")
        if pauseGui then
            pauseGui.Enabled = false
        end
        pcall(RunService.SetRobloxGuiFocused, RunService, false)
    end

    local function nudgeAntiAFK()
        local camera = workspace.CurrentCamera
        if not camera then
            return
        end

        VirtualUser:CaptureController()
        VirtualUser:Button2Down(Vector2.zero, camera.CFrame)
        task.wait(0.15)
        VirtualUser:Button2Up(Vector2.zero, camera.CFrame)
    end

    Library:RegisterFeature({
        Name = "AntiAFK",
        Start = function(ctx)
            disableSignalConnections(LocalPlayer.Idled)
            ctx.Connect(LocalPlayer.Idled, function()
                if ctx.IsActive() then
                    pcall(nudgeAntiAFK)
                end
            end)
        end,
    })

    Library:RegisterFeature({
        Name = "PauseBypass",
        Start = function(ctx)
            local pausedSignal = LocalPlayer:GetPropertyChangedSignal("GameplayPaused")
            disableSignalConnections(pausedSignal)
            ctx.Connect(pausedSignal, applyPauseBypass)
            applyPauseBypass()

            ctx.Loop(function()
                while ctx.IsActive() do
                    task.wait(ProjectConfig.Runtime.PauseBypassInterval)
                    applyPauseBypass()
                end
            end)
        end,
    })
end

-- [Game Features]
function Shared.RegisterGameFeatures() end

-- [Entry Point]
Shared.BuildMainUI()
Library:WaitForUIReady(2)
if GlobalEnv[RuntimeKey] ~= Runtime or Library.Unloaded then
    Shared.PerformUnload()
    return
end
Shared.StartRuntimeServices()
Shared.RegisterUniversalFeatures()
Shared.RegisterGameFeatures()
