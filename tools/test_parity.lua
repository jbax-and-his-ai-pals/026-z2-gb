-- Headless Mesen2 Lua parity smoke suite for 026-z2-gb
-- Run via: tools\mesen\Mesen.exe --testrunner play\z2gb.gb tools\test_parity.lua

local REPORT_PATH = "C:/jbax-and-his-ai-pals/026-z2-gb/build/parity_smoke.txt"

local SYM = {}
do
    local f = io.open("C:/jbax-and-his-ai-pals/026-z2-gb/play/z2gb.sym", "r")
    if f then
        for line in f:lines() do
            local addr, name = line:match("^00:([0-9a-fA-F]+)%s+(%S+)$")
            if addr then SYM[name] = tonumber(addr, 16) end
        end
        f:close()
    end
end
local function sym(name, fb) return SYM[name] or fb end

local ADDR_GAME_MODE    = sym("wGameMode", 0xC405)
local ADDR_TITLE_PHASE  = sym("wTitlePhase", 0xC4C6)
local ADDR_OW_X         = sym("wOwX", 0xC53F)
local ADDR_OW_Y         = sym("wOwY", 0xC540)
local ADDR_OW_WORLD     = sym("wOwWorld", 0xC541)
local ADDR_CUR_PALACE   = sym("wCurPalace", 0xC560)
local ADDR_CUR_ROOM     = sym("wCurrentRoom", 0xC408)
local ADDR_PEND_CHANGE  = sym("wPendingRoomChange", 0xC440)
local ADDR_NEXT_ROOM    = sym("wNextRoom", 0xC441)
local ADDR_EXIT_DIR     = sym("wExitDir", 0xC442)
local ADDR_ACTORS       = sym("wActors", 0xC600)
local ADDR_BOSS_ARENA   = sym("wBossHasArena", 0xC6C1)
local ADDR_BOSS_MIN_X   = sym("wBossArenaMinX", 0xC6C4)
local ADDR_BOSS_MAX_X   = sym("wBossArenaMaxX", 0xC6C6)

local function rd(addr)
    return emu.read(addr - 0xC000, emu.memType.gbWorkRam)
end

local function rdw(addr)
    return rd(addr) + rd(addr + 1) * 256
end

local function wr(addr, val)
    emu.write(addr - 0xC000, val, emu.memType.gbWorkRam)
end

local function getActorTypes()
    local found = {}
    for i = 0, 11 do
        local t = rd(ADDR_ACTORS + i * 16)
        if t ~= 0 then
            found[t] = (found[t] or 0) + 1
        end
    end
    return found
end

local TESTS = {
    { name = "Palace1_R13_Horsehead", palace = 0, room = 13, req = { 6, 12, 13 }, arena = true },
    { name = "Palace4_R13_Carock",    palace = 3, room = 13, req = { 38, 12 },    arena = true },
    { name = "Palace5_R06_Gooma",     palace = 4, room = 6,  req = { 39, 12, 13 }, arena = true },
    { name = "Palace6_R22_Barba",     palace = 5, room = 22, req = { 40, 12, 13 }, arena = true },
    { name = "Palace6_R08_CrossReb",  palace = 5, room = 8,  req = { 37, 35 },    arena = true },
    { name = "GP_R53_Thunderbird",    palace = 6, room = 53, req = { 43 },        arena = true },
    { name = "GP_R54_DarkLink",       palace = 6, room = 54, req = { 44 },        arena = false },
}

local step = 0
local waitFrames = 30
local timeout = 0
local heldInput = {}
local testIdx = 1
local logLines = {}
local failures = 0

emu.addEventCallback(function()
    if next(heldInput) ~= nil then
        emu.setInput(heldInput, 0)
    end
end, emu.eventType.inputPolled)

local function finish(code)
    local f = io.open(REPORT_PATH, "w")
    if f then
        for _, l in ipairs(logLines) do f:write(l .. "\n") end
        f:write(string.format("SUMMARY: %d tests, %d failures\n", #TESTS, failures))
        f:close()
    end
    emu.stop(code)
end

emu.addEventCallback(function()
    if waitFrames > 0 then
        waitFrames = waitFrames - 1
        return
    end
    timeout = timeout + 1
    if timeout > 3600 then
        table.insert(logLines, "FAIL: global timeout at step " .. step)
        failures = failures + 1
        finish(1)
        return
    end

    if step == 0 then
        if rd(ADDR_GAME_MODE) == 0 and rd(ADDR_TITLE_PHASE) < 3 then
            heldInput = { start = true }
            step = 1
            waitFrames = 4
        end
    elseif step == 1 then
        heldInput = {}
        if rd(ADDR_TITLE_PHASE) == 3 then
            step = 2
            waitFrames = 20
        else
            step = 0
            waitFrames = 10
        end
    elseif step == 2 then
        heldInput = { start = true }
        step = 3
        waitFrames = 4
    elseif step == 3 then
        heldInput = {}
        if rd(ADDR_GAME_MODE) == 2 then
            step = 4
            waitFrames = 15
        end
    elseif step == 4 then
        heldInput = { left = true }
        step = 5
    elseif step == 5 then
        if rd(ADDR_GAME_MODE) == 1 then
            heldInput = {}
            wr(ADDR_OW_WORLD, 0)
            wr(ADDR_OW_X, 61)
            wr(ADDR_OW_Y, 2)
            heldInput = { right = true }
            step = 6
        end
    elseif step == 6 then
        if rd(ADDR_GAME_MODE) == 2 then
            heldInput = {}
            step = 10
            waitFrames = 20
        end
    elseif step == 10 then
        if testIdx > #TESTS then
            finish(failures == 0 and 0 or 1)
            return
        end
        local t = TESTS[testIdx]
        wr(ADDR_CUR_PALACE, t.palace)
        wr(ADDR_NEXT_ROOM, t.room)
        wr(ADDR_EXIT_DIR, 4)
        wr(ADDR_PEND_CHANGE, 1)
        step = 11
        waitFrames = 30
    elseif step == 11 then
        local t = TESTS[testIdx]
        local actors = getActorTypes()
        local ok = true
        local missing = {}
        for _, reqType in ipairs(t.req) do
            if not actors[reqType] then
                ok = false
                table.insert(missing, tostring(reqType))
            end
        end
        if t.arena then
            if rd(ADDR_BOSS_ARENA) ~= 1 then
                ok = false
                table.insert(missing, "arena!=1")
            end
            if t.palace < 6 and (rdw(ADDR_BOSS_MIN_X) ~= 256 or rdw(ADDR_BOSS_MAX_X) ~= 560) then
                ok = false
                table.insert(missing, string.format("bounds=%d..%d", rdw(ADDR_BOSS_MIN_X), rdw(ADDR_BOSS_MAX_X)))
            end
        end
        if ok then
            table.insert(logLines, "PASS: " .. t.name)
        else
            failures = failures + 1
            local dump = {}
            for i = 0, 11 do
                local at = rd(ADDR_ACTORS + i * 16)
                if at ~= 0 then table.insert(dump, tostring(at)) end
            end
            table.insert(logLines, "FAIL: " .. t.name .. " missing=[" .. table.concat(missing, ",") .. "] actors=[" .. table.concat(dump, ",") .. "]")
        end
        testIdx = testIdx + 1
        step = 10
    end
end, emu.eventType.endFrame)
