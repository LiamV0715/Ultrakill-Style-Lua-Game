--==================================================
-- DOOMER SHOOTER - MOVEMENT CONTROLLER V9
--==================================================

local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")
local RunService = game:GetService("RunService")

local player = Players.LocalPlayer

--==================================================
-- SETTINGS
--==================================================

-- NORMAL MOVEMENT
local NORMAL_SPEED = 30
local JUMP_POWER = 80

-- SLIDE / CROUCH
local SLIDE_FRICTION = 0
local SLIDE_MIN_SPEED = 5
local SLIDE_CAMERA_DROP = 1.2
local CROUCH_HEIGHT_SCALE = 0.7

-- CROUCH BURST
local CROUCH_BURST_SPEED = 65
local CROUCH_BURST_THRESHOLD = 15

-- AIR SLAM
local AIR_SLAM_SPEED = 110

-- DASH
local MAX_DASHES = 3
local DASH_RECHARGE_TIME = 3

local DASH_DURATION = 0.5
local DASH_START_SPEED = 45
local DASH_PEAK_SPEED = 150

-- AIR CONTROL
local AIR_ACCELERATION = 50
local MAX_AIR_SPEED = 10000

-- WALL JUMP
local WALL_JUMP_HORIZONTAL = 48
local WALL_JUMP_VERTICAL = 55
local WALL_JUMP_COOLDOWN = 0.35
local WALL_CHECK_DISTANCE = 3.5

-- CAMERA
local NORMAL_FOV = 70
local DASH_FOV = 90
local CAMERA_SMOOTHNESS = 10

--==================================================
-- VARIABLES
--==================================================

local character
local humanoid
local rootPart
local camera

local sliding = false
local dashing = false

local crouchHeld = false
local crouchBurstPending = false

local dashDirection = Vector3.zero
local dashTimer = 0

local dashCharges = MAX_DASHES
local rechargeTimer = 0

local lastWallJump = 0

-- Double jump
local canDoubleJump = true

-- Air slam
local airSlamming = false

-- Shared horizontal momentum
local momentum = Vector3.zero

-- Crouch restoration values
local originalHipHeight = 0
local originalBodyHeightScale = 1
local bodyHeightScale = nil

-- Camera
local originalCameraOffset = Vector3.zero
local targetCameraOffset = Vector3.zero

-- Forward declaration
local stopDash

--==================================================
-- CHARACTER SETUP
--==================================================

local function setupCharacter(newCharacter)

    character = newCharacter

    humanoid = character:WaitForChild("Humanoid")
    rootPart = character:WaitForChild("HumanoidRootPart")

    camera = workspace.CurrentCamera

    humanoid.UseJumpPower = true
    humanoid.JumpPower = JUMP_POWER
    humanoid.WalkSpeed = NORMAL_SPEED

    -- Save original character dimensions
    originalHipHeight = humanoid.HipHeight

    bodyHeightScale = humanoid:FindFirstChild("BodyHeightScale")

    if bodyHeightScale then
        originalBodyHeightScale = bodyHeightScale.Value
    else
        originalBodyHeightScale = 1
    end

    -- Save camera position
    originalCameraOffset = humanoid.CameraOffset
    targetCameraOffset = originalCameraOffset

    -- Reset movement states
    sliding = false
    dashing = false
    crouchHeld = false
    crouchBurstPending = false
    airSlamming = false

    -- Reset double jump
    canDoubleJump = true

    -- Reset dash charges
    dashCharges = MAX_DASHES
    rechargeTimer = 0

    -- Initialize shared momentum
    local velocity = rootPart.AssemblyLinearVelocity

    momentum = Vector3.new(
        velocity.X,
        0,
        velocity.Z
    )

    camera.FieldOfView = NORMAL_FOV

end

player.CharacterAdded:Connect(setupCharacter)

if player.Character then
    setupCharacter(player.Character)
end

--==================================================
-- HELPER FUNCTIONS
--==================================================

local function isGrounded()

    return humanoid
        and humanoid.FloorMaterial ~= Enum.Material.Air

end

local function getHorizontalVelocity()

    local velocity = rootPart.AssemblyLinearVelocity

    return Vector3.new(
        velocity.X,
        0,
        velocity.Z
    )

end

local function getMovementDirection()

    local direction = humanoid.MoveDirection

    if direction.Magnitude > 0.1 then
        return direction.Unit
    end

    local look = camera.CFrame.LookVector

    local flatLook = Vector3.new(
        look.X,
        0,
        look.Z
    )

    if flatLook.Magnitude > 0.1 then
        return flatLook.Unit
    end

    return Vector3.new(0, 0, -1)

end

--==================================================
-- SLIDE / CROUCH
--==================================================

local function stopSlide()

    if not sliding then return end

    sliding = false

    -- Restore character dimensions
    humanoid.HipHeight = originalHipHeight

    if bodyHeightScale then
        bodyHeightScale.Value = originalBodyHeightScale
    end

    -- Restore camera
    targetCameraOffset = originalCameraOffset

    humanoid.WalkSpeed = NORMAL_SPEED

    -- Preserve horizontal momentum

end

local function startSlide(allowBurst)

    if sliding or dashing then return false end
    if not isGrounded() then return false end

    -- Capture current physical velocity
    local velocity = rootPart.AssemblyLinearVelocity

    momentum = Vector3.new(
        velocity.X,
        0,
        velocity.Z
    )

    -- Determine whether the player is actually moving
    local hasMovementInput =
        humanoid.MoveDirection.Magnitude > 0.1

    local hasMomentum =
        momentum.Magnitude >= CROUCH_BURST_THRESHOLD

    -- STATIONARY CROUCH BURST
    if allowBurst and not hasMovementInput and not hasMomentum then

        local direction = getMovementDirection()

        momentum = direction * CROUCH_BURST_SPEED

        -- Immediately apply the burst
        rootPart.AssemblyLinearVelocity = Vector3.new(
            direction.X * CROUCH_BURST_SPEED,
            velocity.Y,
            direction.Z * CROUCH_BURST_SPEED
        )

    end

    sliding = true

    -- Disable normal walking
    humanoid.WalkSpeed = 0

    -- Compress character
    humanoid.HipHeight =
        originalHipHeight * CROUCH_HEIGHT_SCALE

    if bodyHeightScale then
        bodyHeightScale.Value =
            originalBodyHeightScale * CROUCH_HEIGHT_SCALE
    end

    -- Lower camera
    targetCameraOffset =
        originalCameraOffset
        - Vector3.new(0, SLIDE_CAMERA_DROP, 0)

    return true

end

--==================================================
-- DASH
--==================================================

local function startDash()

    if dashing then return end
    if dashCharges <= 0 then return end

    -- Consume one charge
    dashCharges -= 1

    -- End slide if necessary
    if sliding then
        stopSlide()
    end

    dashing = true
    dashTimer = 0

    dashDirection = getMovementDirection()

    -- Disable normal walking
    humanoid.WalkSpeed = 0

end

stopDash = function()

    if not dashing then return end

    dashing = false

    humanoid.WalkSpeed = NORMAL_SPEED

    -- Preserve momentum after dash

end

--==================================================
-- AIR SLAM
--==================================================

local function startAirSlam()

    if isGrounded() then
        return false
    end

    -- Cancel dash if necessary
    if dashing then
        stopDash()
    end

    airSlamming = true

    -- Preserve horizontal momentum
    local velocity = rootPart.AssemblyLinearVelocity

    rootPart.AssemblyLinearVelocity = Vector3.new(
        velocity.X,
        -AIR_SLAM_SPEED,
        velocity.Z
    )

    -- Does not consume the double jump
    return true

end

--==================================================
-- WALL JUMP
--==================================================

local function tryWallJump()

    if isGrounded() then return false end

    if os.clock() - lastWallJump < WALL_JUMP_COOLDOWN then
        return false
    end

    local direction = getMovementDirection()

    local rayParams = RaycastParams.new()

    rayParams.FilterType = Enum.RaycastFilterType.Exclude
    rayParams.FilterDescendantsInstances = {character}

    local result = workspace:Raycast(
        rootPart.Position,
        direction * WALL_CHECK_DISTANCE,
        rayParams
    )

    if not result then return false end

    -- Ignore floors and ceilings
    if math.abs(result.Normal.Y) > 0.3 then
        return false
    end

    lastWallJump = os.clock()

    if sliding then
        stopSlide()
    end

    if dashing then
        stopDash()
    end

    local wallNormal = Vector3.new(
        result.Normal.X,
        0,
        result.Normal.Z
    )

    if wallNormal.Magnitude < 0.1 then
        return false
    end

    wallNormal = wallNormal.Unit

    -- Update shared momentum
    momentum = wallNormal * WALL_JUMP_HORIZONTAL

    rootPart.AssemblyLinearVelocity =
        momentum
        + Vector3.new(0, WALL_JUMP_VERTICAL, 0)

    humanoid:ChangeState(
        Enum.HumanoidStateType.Jumping
    )

    return true

end

--==================================================
-- DOUBLE JUMP
--==================================================

local function tryDoubleJump()

    if isGrounded() then return end

    if not canDoubleJump then return end

    -- Consume double jump
    canDoubleJump = false

    -- Preserve horizontal momentum
    local velocity = rootPart.AssemblyLinearVelocity

    rootPart.AssemblyLinearVelocity = Vector3.new(
        velocity.X,
        JUMP_POWER,
        velocity.Z
    )

    humanoid:ChangeState(
        Enum.HumanoidStateType.Jumping
    )

end

--==================================================
-- INPUT
--==================================================

UserInputService.InputBegan:Connect(function(input, gameProcessed)

    if not humanoid or humanoid.Health <= 0 then return end
    if gameProcessed then return end

    if input.KeyCode == Enum.KeyCode.LeftShift then

        startDash()

    elseif input.KeyCode == Enum.KeyCode.LeftControl then

        crouchHeld = true

        if isGrounded() then

            -- Queue burst until crouch successfully starts
            crouchBurstPending = true

            if startSlide(true) then
                crouchBurstPending = false
            end

        else

            -- Attempt air slam
            local slammed = startAirSlam()

            -- Preserve burst request if grounding changed
            -- during the input check
            crouchBurstPending = not slammed

        end

    elseif input.KeyCode == Enum.KeyCode.Space then

        -- Wall jump takes priority
        local wallJumped = tryWallJump()

        if not wallJumped then
            tryDoubleJump()
        end

    end

end)

UserInputService.InputEnded:Connect(function(input, gameProcessed)

    if input.KeyCode == Enum.KeyCode.LeftControl then

        crouchHeld = false
        crouchBurstPending = false

        stopSlide()

    end

end)

--==================================================
-- MAIN MOVEMENT LOOP
--==================================================

RunService.Heartbeat:Connect(function(deltaTime)

    if not humanoid or not rootPart then return end
    if humanoid.Health <= 0 then return end

    local grounded = isGrounded()

    -- DOUBLE JUMP RESET

    if grounded then

        canDoubleJump = true
        airSlamming = false

    end

    -- SYNCHRONIZE NORMAL MOVEMENT MOMENTUM

    if not sliding and not dashing then

        local velocity = rootPart.AssemblyLinearVelocity

        momentum = Vector3.new(
            velocity.X,
            0,
            velocity.Z
        )

    end

    -- NORMAL MOVEMENT

    if not sliding and not dashing then
        humanoid.WalkSpeed = NORMAL_SPEED
    end

    -- DASH RECHARGE

    if dashCharges < MAX_DASHES then

        rechargeTimer += deltaTime

        if rechargeTimer >= DASH_RECHARGE_TIME then

            dashCharges += 1
            rechargeTimer -= DASH_RECHARGE_TIME

        end

    else

        rechargeTimer = 0

    end

    -- HOLD-TO-CROUCH
    -- Automatically crouch when landing while Control
    -- is still held.

    if crouchHeld and not sliding and not dashing and grounded then

        local started = startSlide(crouchBurstPending)

        if started then
            crouchBurstPending = false
        end

    end

    -- SLIDING
    -- PERFECT HORIZONTAL MOMENTUM PRESERVATION

    if sliding then

        -- No friction.
        -- No speed reduction.
        -- No horizontal direction changes.

        local currentY = rootPart.AssemblyLinearVelocity.Y

        rootPart.AssemblyLinearVelocity = Vector3.new(
            momentum.X,
            currentY,
            momentum.Z
        )

        -- Stop sliding if airborne.
        -- Crouch automatically resumes on landing
        -- if Left Control is still held.

        if not grounded then
            stopSlide()
        end

    end

    -- DASHING

    if dashing then

        dashTimer += deltaTime

        local alpha = math.clamp(
            dashTimer / DASH_DURATION,
            0,
            1
        )

        -- Smooth acceleration curve
        local easedAlpha = 1 - (1 - alpha) ^ 3

        local targetSpeed =
            DASH_START_SPEED
            + (DASH_PEAK_SPEED - DASH_START_SPEED) * easedAlpha

        -- Separate forward and sideways momentum
        local forwardSpeed = momentum:Dot(dashDirection)

        local sidewaysVelocity =
            momentum - dashDirection * forwardSpeed

        local finalSpeed = math.max(
            forwardSpeed,
            targetSpeed
        )

        -- Update shared momentum
        momentum =
            dashDirection * finalSpeed
            + sidewaysVelocity

        local currentY = rootPart.AssemblyLinearVelocity.Y

        rootPart.AssemblyLinearVelocity = Vector3.new(
            momentum.X,
            currentY,
            momentum.Z
        )

        if dashTimer >= DASH_DURATION then
            stopDash()
        end

    end

    -- AIR CONTROL

    if not grounded and not sliding and not dashing then

        local moveDirection = humanoid.MoveDirection

        if moveDirection.Magnitude > 0.1 then

            -- Accelerate shared momentum
            momentum += moveDirection
                * AIR_ACCELERATION
                * deltaTime

            if momentum.Magnitude > MAX_AIR_SPEED then
                momentum = momentum.Unit * MAX_AIR_SPEED
            end

        end

        local currentY = rootPart.AssemblyLinearVelocity.Y

        rootPart.AssemblyLinearVelocity = Vector3.new(
            momentum.X,
            currentY,
            momentum.Z
        )

    end

end)

--==================================================
-- CAMERA
--==================================================

RunService.RenderStepped:Connect(function(deltaTime)

    if not camera or not humanoid then return end

    local targetFOV = NORMAL_FOV

    if dashing then
        targetFOV = DASH_FOV
    end

    -- Smooth FOV transition
    camera.FieldOfView = camera.FieldOfView:Lerp(
        targetFOV,
        math.clamp(deltaTime * CAMERA_SMOOTHNESS, 0, 1)
    )

    -- Smooth crouch camera transition
    humanoid.CameraOffset = humanoid.CameraOffset:Lerp(
        targetCameraOffset,
        math.clamp(deltaTime * CAMERA_SMOOTHNESS, 0, 1)
    )

end)
