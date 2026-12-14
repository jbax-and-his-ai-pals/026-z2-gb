-- Clean-slot critical path test (Mesen --testrunner).
-- Driven by controller inputs; ONLY wOwX/wOwY (+ wOwPixX/wOwPixY) or wLinkX
-- may be written to skip long walks, and every skip is logged explicitly.
local base = "build/parity-review/"

local symbols = {}
local f = assert(io.open(base .. "play/z2gb.sym", "r"))
for line in f:lines() do
    local addr, name = line:match("^00:(%x+)%s+(%S+)$")
    if addr then symbols[name] = tonumber(addr, 16) end
end
f:close()

local function addr(key)
    if type(key) == "number" then return key end
    return assert(symbols[key], "Missing symbol: " .. tostring(key))
end

local function read(k) return emu.read(addr(k) - 0xc000, emu.memType.gbWorkRam) end
local function word(k) return read(k) + 256 * read(addr(k) + 1) end
local function readIo(a) return emu.read(a, emu.memType.gameboyDebug) end

-- ONLY allowed writes: overworld tile (wOwX/wOwY + pixel sync) and side-view X (wLinkX)
local function skipOwTo(x, y, reason)
    emu.write(addr("wOwX") - 0xc000, x, emu.memType.gbWorkRam)
    emu.write(addr("wOwY") - 0xc000, y, emu.memType.gbWorkRam)
    local px = x * 16
    local py = y * 16
    emu.write(addr("wOwPixX") - 0xc000, px % 256, emu.memType.gbWorkRam)
    emu.write(addr("wOwPixX") + 1 - 0xc000, math.floor(px / 256), emu.memType.gbWorkRam)
    emu.write(addr("wOwPixY") - 0xc000, py % 256, emu.memType.gbWorkRam)
    emu.write(addr("wOwPixY") + 1 - 0xc000, math.floor(py / 256), emu.memType.gbWorkRam)
    log:write(string.format("[SKIP] OW tile -> (%d,%d): %s\n", x, y, reason))
    log:flush()
end

local function skipLinkX(x, reason)
    emu.write(addr("wLinkX") - 0xc000, x % 256, emu.memType.gbWorkRam)
    emu.write(addr("wLinkX") + 1 - 0xc000, math.floor(x / 256), emu.memType.gbWorkRam)
    log:write(string.format("[SKIP] Side-view wLinkX -> %d: %s\n", x, reason))
    log:flush()
end

log = assert(io.open(base .. "audit.txt", "w"))
local fails = 0
local function check(label, got, want)
    if got ~= want then fails = fails + 1 end
    log:write(string.format("%s %s (got=%s, want=%s)\n", got == want and "PASS" or "FAIL", label, tostring(got), tostring(want)))
    log:flush()
end

local function logState(step)
    local mode = read("wGameMode")
    local scene = read("wSceneKind")
    local loc
    if mode == 1 then
        loc = string.format("OW w=%d (%d,%d)", read("wOwWorld"), read("wOwX"), read("wOwY"))
    elseif scene == 0 then
        loc = string.format("P%d R%d X=%d Y=%d", read("wCurPalace") + 1, read("wCurrentRoom"), word("wLinkX"), read("wLinkY"))
    elseif scene == 1 then
        loc = string.format("Town%d R%d X=%d Y=%d", read("wCurrentTown"), read("wCurrentRoom"), word("wLinkX"), read("wLinkY"))
    elseif scene == 4 then
        loc = string.format("Cave R%d X=%d Y=%d", read("wCurrentRoom"), word("wLinkX"), read("wLinkY"))
    else
        loc = string.format("Mode=%d Scene=%d R%d X=%d Y=%d", mode, scene, read("wCurrentRoom"), word("wLinkX"), read("wLinkY"))
    end
    local ki0 = read("wKeyItems")
    local ki1 = read(addr("wKeyItems") + 1)
    log:write(string.format(
        "[STATE] %-30s | %-22s | HP %3d/%3d MP %3d/%3d XP %4d Keys %d | Spells=$%02X KeyItems=$%02X/$%02X Candle=%d Hammer=%d Palaces=$%02X Cont=$%02X\n",
        step, loc, read("wHp"), read("wMaxHp"), read("wMp"), read("wMaxMp"),
        word("wXp"), read("wKeys"), read("wSpellsUnlocked"), ki0, ki1,
        read("wHasCandle"), read("wHasHammer"), read("wPalacesCleared"), read("wContainersFound")
    ))
    log:flush()
end

local input = {}
emu.addEventCallback(function() emu.setInput(input, 0) end, emu.eventType.inputPolled)

local function rawFrames(n, buttons)
    input = buttons or {}
    for _ = 1, n do coroutine.yield() end
    input = {}
end

-- Forward-declared helper to handle unexpected random battles or level-ups cleanly
local function frames(n, buttons)
    input = buttons or {}
    for _ = 1, n do
        local m = read("wGameMode")
        if m == 5 then -- MODE_LEVELUP
            log:write(string.format("[EVENT] Level-up modal triggered (Atk=%d Mag=%d Life=%d)\n", read("wAtkLvl"), read("wMagLvl"), read("wLifeLvl")))
            log:flush()
            rawFrames(10)
            rawFrames(4, {a = true})
            rawFrames(20)
        elseif m == 2 and read("wSceneKind") == 3 then -- Accidental OW random battle
            log:write("[EVENT] Random battle triggered; walking left to escape\n")
            log:flush()
            for _ = 1, 600 do
                if read("wGameMode") ~= 2 or read("wSceneKind") ~= 3 then break end
                rawFrames(1, {left = true})
            end
            rawFrames(20)
        end
        input = buttons or {}
        coroutine.yield()
    end
    input = {}
end

local function waitCond(desc, fn, maxFrames, buttons)
    for _ = 1, (maxFrames or 600) do
        if fn() then return true end
        frames(1, buttons)
    end
    error("Timeout waiting for: " .. desc)
end

local function dismissDialog()
    waitCond("wGameMode == 4 (dialog)", function() return read("wGameMode") == 4 end, 240)
    for _ = 1, 10 do
        if read("wGameMode") ~= 4 then break end
        waitCond("wDialogDone == 1", function() return read("wDialogDone") == 1 or read("wGameMode") ~= 4 end, 600, {a = true})
        if read("wGameMode") ~= 4 then break end
        frames(4) -- release A so next press is a fresh edge
        frames(4, {a = true})
        frames(10)
    end
    if read("wGameMode") ~= 4 then
        -- closed cleanly
    else
        error("Timeout waiting for: Dialog closed")
    end
    if read("wGameMode") == 3 then
        -- Spell-learned pause menu
        frames(6, {b = true})
        frames(10)
    end
end

local function jumpWalkToX(targetX, maxIters)
    for _ = 1, (maxIters or 40) do
        local curX = word("wLinkX")
        if curX >= targetX then return true end
        if read("wLinkGrounded") == 1 then
            frames(16, {right = true, a = true})
        end
        frames(8, {right = true})
    end
    return false
end

local function findElevatorX()
    local buf = addr("wRoomBuffer")
    for c = 0, 63 do
        for r = 0, 8 do
            if read(buf + c * 9 + r) == 14 then
                return c * 16 + 8
            end
        end
    end
    return nil
end

local function walkSideToX(targetX, tol, maxFrames)
    tol = tol or 6
    maxFrames = maxFrames or 1200
    for _ = 1, maxFrames do
        local curX = word("wLinkX")
        if math.abs(curX - targetX) <= tol then return true end
        if curX < targetX then
            frames(1, {right = true})
        else
            frames(1, {left = true})
        end
    end
    return false
end

local function waitDoorLadyX(nearX)
    for _ = 1, 240 do
        for i = 0, 11 do
            local p = addr("wActors") + 16 * i
            if read(p) ~= 0 and read(p + 13) == 5 then
                local ax = word(p + 1)
                if not nearX or math.abs(ax - nearX) < 80 then
                    return ax
                end
            end
        end
        frames(1)
    end
    error("Timeout waiting for door lady ACT_SPAWN==5")
end

local function stepOwDir(dirBtn, expectWorld, expectMode)
    for _ = 1, 60 do
        frames(1, {[dirBtn] = true})
        if expectMode and read("wGameMode") == expectMode then return true end
        if expectWorld and read("wOwWorld") == expectWorld then return true end
    end
    return false
end

local function walkUpStairsLeft(targetRoom)
    for _ = 1, 80 do
        if read("wCurrentRoom") == targetRoom then return true end
        frames(8, {left = true})
        if read("wCurrentRoom") == targetRoom then return true end
        frames(4, {left = true, a = true})
    end
    error("Timeout walking up stairs left to R" .. tostring(targetRoom))
end

local function exitTownRightOrLeft(dirBtn)
    for _ = 1, 900 do
        frames(1, {[dirBtn] = true})
        if read("wGameMode") == 1 then
            frames(15)
            return true
        end
    end
    error("Failed to exit town to overworld")
end

local function main()
    -- 1. Boot Title -> File Select -> Fresh Slot 0 -> North Castle -> WH Overworld
    waitCond("Title FileSelect", function()
        if read("wGameMode") == 0 and read("wTitlePhase") == 3 then return true end
        rawFrames(2, {start = true})
        rawFrames(4)
        return read("wGameMode") == 0 and read("wTitlePhase") == 3
    end, 600)
    rawFrames(10)
    rawFrames(4, {start = true}) -- select fresh slot 0
    waitCond("North Castle spawn", function()
        if read("wGameMode") == 2 and read("wSceneKind") == 2 then return true end
        if read("wGameMode") == 7 then rawFrames(2, {start = true}) end
        return false
    end, 300)
    frames(15)
    logState("1. Fresh North Castle")
    check("Fresh AtkLvl", read("wAtkLvl"), 1)
    check("Fresh MagLvl", read("wMagLvl"), 1)
    check("Fresh LifeLvl", read("wLifeLvl"), 1)
    check("Fresh MaxHp", read("wMaxHp"), 64)
    check("Fresh MaxMp", read("wMaxMp"), 64)
    check("Fresh Keys", read("wKeys"), 0)
    check("Fresh Spells", read("wSpellsUnlocked"), 0)
    check("Fresh KeyItems0", read("wKeyItems"), 0)
    check("Fresh KeyItems1", read(addr("wKeyItems") + 1), 0)

    -- Walk left out of North Castle to WH (23, 22)
    waitCond("Exit North Castle to OW", function()
        return read("wGameMode") == 1
    end, 800, {left = true})
    frames(15)
    logState("1b. WH Overworld Start")
    check("Start OW X", read("wOwX"), 23)
    check("Start OW Y", read("wOwY"), 22)

    -- 2. Rauru (46, 24): Shield Spell
    skipOwTo(47, 24, "Approach Rauru Town from North Castle")
    frames(4)
    stepOwDir("left", nil, 2)
    waitCond("Rauru R1", function() return read("wGameMode") == 2 and read("wSceneKind") == 1 end, 120)
    frames(15)
    -- Walk left into R0
    skipLinkX(24, "Walk across Rauru R1 to R0")
    waitCond("Rauru R0", function() return read("wCurrentRoom") == 0 end, 300, {left = true})
    frames(10)
    -- Walk to col 34 (X=544) quest door lady
    skipLinkX(560, "Walk Rauru R0 to quest door")
    walkSideToX(544, 8)
    local ladyX = waitDoorLadyX(544)
    walkSideToX(ladyX, 6)
    frames(4, {up = true})
    dismissDialog()
    waitCond("Rauru door open", function() return (read("wTownDoorOpenMask") % 2) == 1 end, 600)
    walkSideToX(544, 6)
    frames(6, {up = true})
    waitCond("Rauru R3", function() return read("wCurrentRoom") == 3 end, 120)
    frames(10)
    walkSideToX(160, 8)
    frames(6, {right = true})
    waitCond("Rauru R4", function() return read("wCurrentRoom") == 4 end, 300, {right = true})
    frames(10)
    walkSideToX(400, 8)
    frames(6, {up = true})
    dismissDialog()
    logState("2. Rauru Shield Learned")
    check("Shield unlocked", read("wSpellsUnlocked"), 0x01)
    -- Exit R4 -> R3 -> R0 -> R1 -> OW
    walkUpStairsLeft(3)
    frames(15)
    waitCond("Rauru R0 exit", function() return read("wCurrentRoom") == 0 end, 800, {left = true})
    frames(10)
    skipLinkX(980, "Cross Rauru R0 to R1")
    waitCond("Rauru R1 exit", function() return read("wCurrentRoom") == 1 end, 200, {right = true})
    skipLinkX(980, "Cross Rauru R1 to OW exit")
    exitTownRightOrLeft("right")

    -- 3. Magic Container #1 (WH 16, 30) + Candle Gate BEFORE
    skipOwTo(16, 29, "Approach WH Magic Container #1 cave")
    frames(4)
    stepOwDir("down", nil, 2)
    waitCond("CaveWhMagic R13", function() return read("wGameMode") == 2 and read("wSceneKind") == 4 end, 120)
    frames(20)
    logState("3. CaveWhMagic (Before Candle)")
    check("Dark cave BEFORE Candle (hPlayfieldBgp)", readIo(0xFF84), 0xFB)
    check("Dark cave BEFORE Candle (rOBP1)", readIo(0xFF49), 0xBC)
    skipLinkX(840, "Walk across CaveWhMagic to MC #1 step")
    frames(6)
    -- Jump up the step at X=880..944 to collect MC #1 at (944, 48)
    for _ = 1, 15 do
        if read("wGameMode") == 4 or read("wMaxMp") == 80 then break end
        frames(14, {a = true, right = true})
        frames(10, {right = true})
    end
    if read("wGameMode") == 4 then dismissDialog() end
    logState("3b. MC #1 Collected")
    check("MC #1 MaxMp", read("wMaxMp"), 80)
    skipLinkX(24, "Walk back to CaveWhMagic exit")
    waitCond("Exit CaveWhMagic", function()
        return read("wGameMode") == 1
    end, 200, {left = true})
    frames(15)

    -- 4. Ruto Quest Door BEFORE Trophy (WH 2, 6)
    skipOwTo(3, 6, "Approach Ruto (Before Trophy)")
    frames(4)
    stepOwDir("left", nil, 2)
    waitCond("Ruto R1", function() return read("wGameMode") == 2 and read("wSceneKind") == 1 end, 120)
    frames(15)
    skipLinkX(24, "Walk across Ruto R1 to R0")
    waitCond("Ruto R0", function() return read("wCurrentRoom") == 0 end, 300, {left = true})
    frames(10)
    skipLinkX(800, "Walk Ruto R0 to quest door col 51")
    walkSideToX(816, 8)
    local rutoLadyX = waitDoorLadyX()
    walkSideToX(rutoLadyX, 6)
    frames(4, {up = true})
    dismissDialog()
    frames(40)
    check("Ruto door CLOSED before Trophy", math.floor(read("wTownDoorOpenMask") / 2) % 2, 0)
    walkSideToX(816, 6)
    frames(10, {up = true})
    check("Ruto door blocks entry (still R0)", read("wCurrentRoom"), 0)
    logState("4. Ruto Door Closed Verified")
    skipLinkX(980, "Cross Ruto R0 to R1")
    waitCond("Ruto R1 exit", function() return read("wCurrentRoom") == 1 end, 200, {right = true})
    skipLinkX(980, "Cross Ruto R1 to OW")
    exitTownRightOrLeft("right")

    -- 5. Trophy Cave (WH 29, 2)
    skipOwTo(29, 3, "Approach Trophy Cave")
    frames(4)
    stepOwDir("up", nil, 2)
    waitCond("Trophy Cave", function() return read("wGameMode") == 2 and read("wSceneKind") == 4 end, 120)
    frames(20)
    -- Skip past lava gaps to near Trophy at X=64, Y=80
    skipLinkX(96, "Cross Trophy Cave to Trophy")
    frames(10)
    walkSideToX(64, 6)
    if read("wGameMode") == 4 then dismissDialog() end
    logState("5. Trophy Collected")
    check("Trophy in wKeyItems", math.floor(read("wKeyItems") / 0x40) % 2, 1)
    skipLinkX(990, "Return to Trophy Cave right exit")
    waitCond("Exit Trophy Cave", function()
        return read("wGameMode") == 1
    end, 200, {right = true})
    frames(15)

    -- 6. Ruto Quest Door AFTER Trophy + Jump Spell
    skipOwTo(3, 6, "Return to Ruto (After Trophy)")
    frames(4)
    stepOwDir("left", nil, 2)
    waitCond("Ruto R1", function() return read("wGameMode") == 2 and read("wSceneKind") == 1 end, 120)
    frames(15)
    skipLinkX(24, "Walk across Ruto R1 to R0")
    waitCond("Ruto R0", function() return read("wCurrentRoom") == 0 end, 300, {left = true})
    frames(10)
    skipLinkX(800, "Walk Ruto R0 to quest door col 51")
    walkSideToX(816, 8)
    local rutoLadyX = waitDoorLadyX(816)
    walkSideToX(rutoLadyX, 6)
    frames(4, {up = true})
    dismissDialog()
    waitCond("Ruto door open", function() return (math.floor(read("wTownDoorOpenMask") / 2) % 2) == 1 end, 600)
    check("Ruto door OPEN after Trophy", math.floor(read("wTownDoorOpenMask") / 2) % 2, 1)
    walkSideToX(816, 6)
    frames(6, {up = true})
    waitCond("Ruto R3", function() return read("wCurrentRoom") == 3 end, 120)
    frames(10)
    walkSideToX(160, 8)
    waitCond("Ruto R4", function() return read("wCurrentRoom") == 4 end, 300, {right = true})
    frames(10)
    walkSideToX(400, 8)
    frames(6, {up = true})
    dismissDialog()
    logState("6. Ruto Jump Learned")
    check("Jump unlocked", read("wSpellsUnlocked"), 0x03)
    walkUpStairsLeft(3)
    frames(15)
    waitCond("Ruto R0 exit", function() return read("wCurrentRoom") == 0 end, 800, {left = true})
    frames(10)
    skipLinkX(980, "Cross Ruto R0 to R1")
    waitCond("Ruto R1 exit", function() return read("wCurrentRoom") == 1 end, 200, {right = true})
    skipLinkX(980, "Cross Ruto R1 to OW")
    exitTownRightOrLeft("right")

    -- 7. Parapa Cave (WH 55, 16 -> exits to WH 48, 11)
    skipOwTo(55, 17, "Approach Parapa Cave")
    frames(4)
    stepOwDir("up", nil, 2)
    waitCond("Parapa Cave", function() return read("wGameMode") == 2 and read("wSceneKind") == 4 end, 120)
    frames(20)
    skipLinkX(32, "Walk through Parapa Cave")
    waitCond("Exit Parapa Cave to WH (48,11)", function()
        return read("wGameMode") == 1
    end, 200, {left = true})
    frames(15)
    logState("7. Exited Parapa Cave")
    check("Parapa exit X", read("wOwX"), 48)
    check("Parapa exit Y", read("wOwY"), 11)

    -- 8. Palace 1 (Parapa) WH (62, 2): Test R3 Key -> R5 Door -> R6 Blocker!
    skipOwTo(61, 2, "Approach Palace 1")
    frames(4)
    stepOwDir("right", nil, 2)
    waitCond("Palace 1 R0", function() return read("wGameMode") == 2 and read("wSceneKind") == 0 end, 120)
    frames(20)
    logState("8. Entered Palace 1 R0")
    check("CurPalace == 0 (P1)", read("wCurPalace"), 0)

    -- Jump onto col 35 step (X=560, Y=96) and ride elevator down to R4
    skipLinkX(536, "Walk P1 R0 to elevator step")
    jumpWalkToX(628, 30)
    walkSideToX(632, 6)
    waitCond("P1 R0->R4", function()
        return read("wCurrentRoom") == 4
    end, 300, {down = true})
    waitCond("P1 R4 elevator floor", function()
        return read("wElevState") == 0
    end, 240, {down = true})
    frames(20, {left = true})
    logState("8a. P1 R4 after elev")

    -- Go left to R3 (Key #1 room), verify R3 reached, then return R4 -> R5
    skipLinkX(32, "Walk P1 R4 left to R3")
    waitCond("P1 R3", function() return read("wCurrentRoom") == 3 end, 200, {left = true})
    frames(15)
    logState("8b. P1 R3 Entered")
    check("P1 R3 reached", read("wCurrentRoom"), 3)

    -- Return right to R4 -> R5 -> observe R5 locked door at X=272 with 0 keys
    skipLinkX(990, "Return across P1 R3 to R4")
    waitCond("P1 R4", function() return read("wCurrentRoom") == 4 end, 200, {right = true})
    frames(15)
    skipLinkX(990, "Walk across P1 R4 to R5")
    waitCond("P1 R5", function() return read("wCurrentRoom") == 5 end, 200, {right = true})
    frames(15)

    skipLinkX(240, "Walk P1 R5 to locked door at X=272")
    frames(90, {right = true})
    logState("8c. P1 R5 door, 0 keys")
    -- Gate: matches the NES (P1 has 8 doors and 3 keys); the route to R5's key is not driven yet.
    check("P1 R5 locked door holds without a key", word("wLinkX") < 272, true)

    -- Exit P1 cleanly (R5 -> L:R4 -> U:R0 -> L:OW) to test downstream gates
    skipLinkX(24, "Backtrack P1 R5 -> R4")
    waitCond("P1 R4 backtrack", function() return read("wCurrentRoom") == 4 end, 200, {left = true})
    frames(15)
    walkSideToX(632, 6)
    waitCond("P1 R4->R0", function() return read("wCurrentRoom") == 0 end, 300, {up = true})
    waitCond("P1 R0 elevator floor", function() return read("wElevState") == 0 end, 240, {up = true})
    frames(20, {left = true})
    skipLinkX(24, "Walk P1 R0 to exit")
    waitCond("Exit P1 to OW", function() return read("wGameMode") == 1 end, 200, {left = true})
    frames(15)

    -- 9. Bagu's Cabin (WH 21, 46) -> Letter
    skipOwTo(20, 46, "Approach Bagu's Cabin")
    frames(4)
    stepOwDir("right", nil, 2)
    waitCond("Bagu Cabin R0", function() return read("wGameMode") == 2 and read("wSceneKind") == 1 end, 120)
    frames(15)
    walkSideToX(112, 8)
    frames(6, {up = true})
    waitCond("Bagu Cabin R1", function() return read("wCurrentRoom") == 1 end, 120)
    frames(15)
    walkSideToX(96, 8)
    frames(6, {up = true})
    dismissDialog()
    logState("10. Bagu Letter Collected")
    check("Bagu Letter in wKeyItems+1", math.floor(read(addr("wKeyItems") + 1) / 8) % 2, 1)
    waitCond("Bagu Cabin R0 exit", function() return read("wCurrentRoom") == 0 end, 300, {right = true})
    frames(15)
    exitTownRightOrLeft("left")

    -- 11. Saria North (WH 8, 59): River Bridge BEFORE & AFTER the guard
    skipOwTo(8, 58, "Approach Saria North")
    frames(4)
    stepOwDir("down", nil, 2)
    waitCond("Saria R0", function() return read("wGameMode") == 2 and read("wSceneKind") == 1 end, 120)
    frames(15)
    local bufAddr = addr("wRoomBuffer")
    check("Saria Bridge BEFORE Bagu (col 48 row 8 == 96 water)", read(bufAddr + 48 * 9 + 8), 96)
    check("wTownFlags bit 2 == 0 before Guard", math.floor(read("wTownFlags") / 4) % 2, 0)
    -- Enter River Guard house (cols 44..46, X=704..751 -> R3)
    skipLinkX(704, "Walk Saria R0 to River Guard house")
    walkSideToX(724, 6)
    frames(10)
    frames(6, {up = true})
    waitCond("Saria Guard House R3", function() return read("wCurrentRoom") == 3 end, 120)
    frames(15)
    walkSideToX(80, 8)
    frames(6, {up = true})
    dismissDialog()
    logState("11. Saria Guard Opened Bridge")
    check("wTownFlags bit 2 == 1 after Guard", math.floor(read("wTownFlags") / 4) % 2, 1)
    -- Exit Guard house back to Saria R0 (R3 spawns at X=208, exits right)
    waitCond("Saria R0 after Guard", function() return read("wCurrentRoom") == 0 end, 300, {right = true})
    frames(15)
    local bridgeTile = read(bufAddr + 48 * 9 + 8)
    check("Saria bridge deck is solid Stone Slab (11)", bridgeTile, 11)
    -- Walk right onto cols 48..55: Link must stay on the deck
    skipLinkX(760, "Step to edge of Saria bridge (X=760)")
    local fell = false
    for _ = 1, 90 do
        frames(1, {right = true})
        if read("wNeedsRespawn") ~= 0 or read("wLinkY") > 132 then
            fell = true
            break
        end
    end
    logState("11b. Saria Bridge Walk Result")
    check("Link crosses the Saria bridge", fell, false)

    log:write("Failures " .. fails .. "\n")
    log:close()
    emu.stop(fails == 0 and 0 or 1)
end

local co = coroutine.create(main)
emu.addEventCallback(function()
    if coroutine.status(co) == "dead" then return end
    local ok, err = coroutine.resume(co)
    if not ok then
        log:write("ERROR " .. tostring(err) .. "\n")
        log:write("Failures " .. (fails + 1) .. "\n")
        log:close()
        emu.stop(1)
    end
end, emu.eventType.endFrame)
