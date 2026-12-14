-- Headless Mesen2 Lua script to generate 9-slot save-state sets (z2gb_1.mss .. z2gb_9.mss)
-- Reads active set name from build/state-sets/_active_set.txt (defaults to "core").
-- Run via: tools\mesen\Mesen.exe --testrunner play\z2gb.gb tools\gen_state_set.lua

local ROOT = "C:/jbax-and-his-ai-pals/026-z2-gb"
local SET_NAME = "core"
do
    local f = io.open(ROOT .. "/build/state-sets/_active_set.txt", "r")
    if f then
        local line = f:read("*l")
        if line and line ~= "" then
            SET_NAME = line:gsub("%s+", "")
        end
        f:close()
    end
end

local SAVE_DIR = ROOT .. "/build/state-sets/" .. SET_NAME .. "/"
local LOG_FILE = io.open(SAVE_DIR .. "gen.log", "w")
local function log(msg)
    if LOG_FILE then LOG_FILE:write(msg .. "\n"); LOG_FILE:flush() end
end
log("Starting set=" .. SET_NAME)

local SYM = {}
do
    local f = io.open(ROOT .. "/play/z2gb.sym", "r")
    if f then
        for line in f:lines() do
            local addr, name = line:match("^00:([0-9a-fA-F]+)%s+(%S+)$")
            if addr then SYM[name] = tonumber(addr, 16) end
        end
        f:close()
    end
end
local function sym(name, fb) return SYM[name] or fb end

local ADDR_CURR_ROOM    = sym("wCurrentRoom", 0xC0A0)
local ADDR_SCENE_KIND   = sym("wSceneKind", 0xC0A1)
local ADDR_CUR_UNIQUE   = sym("wCurUniqueRoom", 0xC0A2)
local ADDR_CUR_IS_RND   = sym("wCurAreaIsRnd", 0xC0A3)
local ADDR_GAME_MODE    = sym("wGameMode", 0xC409)
local ADDR_TITLE_PHASE  = sym("wTitlePhase", 0xC4C6)
local ADDR_OW_PENDING   = sym("wOwPendingEnter", 0xC4E2)
local ADDR_CUR_TOWN     = sym("wCurrentTown", 0xC4E7)
local ADDR_OW_ENC_KIND  = sym("wOwEncounterKind", 0xC52A)

local ADDR_ATK          = sym("wAtkLvl", 0xC533)
local ADDR_MAG          = sym("wMagLvl", 0xC534)
local ADDR_LIFE         = sym("wLifeLvl", 0xC535)
local ADDR_HP           = sym("wHp", 0xC536)
local ADDR_MAX_HP       = sym("wMaxHp", 0xC537)
local ADDR_MP           = sym("wMp", 0xC538)
local ADDR_MAX_MP       = sym("wMaxMp", 0xC539)
local ADDR_KEYS         = sym("wKeys", 0xC53C)
local ADDR_LIVES        = sym("wLives", 0xC53D)
local ADDR_SPELLS       = sym("wSpellsUnlocked", 0xC53E)
local ADDR_CANDLE       = sym("wHasCandle", 0xC53F)
local ADDR_P1_CLEAR     = sym("wPalace1Clear", 0xC540)
local ADDR_OW_X         = sym("wOwX", 0xC541)
local ADDR_OW_Y         = sym("wOwY", 0xC542)
local ADDR_OW_WORLD     = sym("wOwWorld", 0xC543)
local ADDR_HAMMER       = sym("wHasHammer", 0xC544)
local ADDR_DOWNTHRUST   = sym("wHasDownthrust", 0xC546)
local ADDR_UPTHRUST     = sym("wHasUpthrust", 0xC547)
local ADDR_KEY_ITEMS    = sym("wKeyItems", 0xC548)
local ADDR_PALACES      = sym("wPalacesCleared", 0xC54A)
local ADDR_CONTAINERS   = sym("wContainersFound", 0xC54B)
local ADDR_CUR_PALACE   = sym("wCurPalace", 0xC578)
local ADDR_NEXT_ROOM    = sym("wNextRoom", 0xC5E8)
local ADDR_EXIT_DIR     = sym("wExitDir", 0xC5E9)
local ADDR_PEND_ROOM    = sym("wPendingRoomChange", 0xC5EA)
local ADDR_PEND_ENDING  = sym("wPendingEnding", 0xC601)

local MODE_OVERWORLD  = 1
local MODE_SIDESCROLL = 2
local MODE_ENDING     = 8

local function rd(addr)
    return emu.read(addr - 0xC000, emu.memType.gbWorkRam)
end

local function wr(addr, val)
    emu.write(addr - 0xC000, val, emu.memType.gbWorkRam)
end

local function writeStats(s)
    s = s or {}
    wr(ADDR_ATK, s.atk or 1)
    wr(ADDR_MAG, s.mag or 1)
    wr(ADDR_LIFE, s.life or 1)
    wr(ADDR_HP, s.hp or 64)
    wr(ADDR_MAX_HP, s.max_hp or s.hp or 64)
    wr(ADDR_MP, s.mp or 64)
    wr(ADDR_MAX_MP, s.max_mp or s.mp or 64)
    wr(ADDR_KEYS, s.keys or 0)
    wr(ADDR_LIVES, s.lives or 3)
    wr(ADDR_SPELLS, s.spells or 0)
    wr(ADDR_CANDLE, s.candle or 0)
    wr(ADDR_P1_CLEAR, s.p1_clear or 0)
    wr(ADDR_HAMMER, s.hammer or 0)
    wr(ADDR_DOWNTHRUST, s.downthrust or 0)
    wr(ADDR_UPTHRUST, s.upthrust or 0)
    local ki = s.key_items or 0
    wr(ADDR_KEY_ITEMS, ki % 256)
    wr(ADDR_KEY_ITEMS + 1, math.floor(ki / 256) % 256)
    wr(ADDR_PALACES, s.palaces or 0)
    wr(ADDR_CONTAINERS, s.containers or 0)
end

local MID_STATS = { atk = 4, mag = 4, life = 4, hp = 96, mp = 96, keys = 2, spells = 0x0F, candle = 1, p1_clear = 1, palaces = 0x03, containers = 0x33, downthrust = 1, hammer = 1, key_items = 0x01 }
local LATE_STATS = { atk = 7, mag = 7, life = 7, hp = 112, mp = 112, keys = 4, lives = 4, spells = 0xFF, candle = 1, p1_clear = 1, palaces = 0x3F, containers = 0x77, downthrust = 1, upthrust = 1, hammer = 1, key_items = 0x3F }
local MAX_STATS = { atk = 8, mag = 8, life = 8, hp = 128, mp = 128, keys = 6, lives = 5, spells = 0xFF, candle = 1, p1_clear = 1, palaces = 0x3F, containers = 0xFF, downthrust = 1, upthrust = 1, hammer = 1, key_items = 0x3F }
local CLEAR_STATS = { atk = 8, mag = 8, life = 8, hp = 128, mp = 128, keys = 6, lives = 5, spells = 0xFF, candle = 1, p1_clear = 1, palaces = 0x7F, containers = 0xFF, downthrust = 1, upthrust = 1, hammer = 1, key_items = 0x103F }

-- Target definitions per set (up to 9 slots)
local SETS = {
    core = {
        { kind = "castle", stats = { atk = 1, mag = 1, life = 1 } },
        { kind = "ow", world = 0, x = 23, y = 22, stats = { atk = 1, mag = 1, life = 1 } },
        { kind = "town", town = 0, world = 0, x = 46, y = 24, stats = { atk = 1, mag = 1, life = 1 } },
        { kind = "palace", palace = 0, world = 0, x = 62, y = 2, stats = { atk = 2, mag = 2, life = 2, hp = 64, mp = 64, spells = 0x01 } },
        { kind = "ow", world = 0, x = 60, y = 45, stats = { atk = 3, mag = 3, life = 3, hp = 80, mp = 80, spells = 0x0F, candle = 1, p1_clear = 1, palaces = 0x01, containers = 0x11, downthrust = 1 } },
        { kind = "ow", world = 1, x = 10, y = 34, stats = { atk = 4, mag = 4, life = 4, hp = 80, mp = 80, spells = 0x0F, candle = 1, p1_clear = 1, palaces = 0x01, containers = 0x11, downthrust = 1, hammer = 1 } },
        { kind = "palace", palace = 1, world = 0, x = 11, y = 34, stats = { atk = 4, mag = 4, life = 4, hp = 96, mp = 80, spells = 0x0F, candle = 1, p1_clear = 1, palaces = 0x01, containers = 0x13, downthrust = 1, hammer = 1 } },
        { kind = "palace", palace = 2, world = 0, x = 57, y = 68, stats = { atk = 5, mag = 5, life = 5, hp = 96, mp = 96, spells = 0x0F, candle = 1, p1_clear = 1, palaces = 0x03, containers = 0x33, downthrust = 1, hammer = 1, key_items = 0x01 } },
        { kind = "palace", palace = 6, world = 2, x = 4, y = 43, stats = MAX_STATS },
    },
    villages = {
        { kind = "castle", stats = { atk = 1, mag = 1, life = 1 } },
        { kind = "town", town = 0, world = 0, x = 46, y = 24, stats = { atk = 1, mag = 1, life = 1 } },
        { kind = "town", town = 1, world = 0, x = 2,  y = 6,  stats = { atk = 2, mag = 2, life = 2, spells = 0x01, candle = 1 } },
        { kind = "town", town = 2, world = 0, x = 8,  y = 59, stats = { atk = 3, mag = 3, life = 3, hp = 80, mp = 80, spells = 0x03, candle = 1, p1_clear = 1, palaces = 0x01 } },
        { kind = "town", town = 3, world = 0, x = 60, y = 45, stats = { atk = 3, mag = 3, life = 3, hp = 80, mp = 80, spells = 0x07, candle = 1, p1_clear = 1, palaces = 0x01, downthrust = 1 } },
        { kind = "town", town = 4, world = 2, x = 23, y = 30, stats = MID_STATS },
        { kind = "town", town = 5, world = 2, x = 3,  y = 3,  stats = LATE_STATS },
        { kind = "town", town = 6, world = 2, x = 61, y = 51, stats = LATE_STATS },
        { kind = "town", town = 7, world = 2, x = 34, y = 69, stats = MAX_STATS },
    },
    palaces = {
        { kind = "palace", palace = 0, world = 0, x = 62, y = 2,  stats = { atk = 2, mag = 2, life = 2, spells = 0x01, keys = 1 } },
        { kind = "palace", palace = 1, world = 0, x = 11, y = 34, stats = MID_STATS },
        { kind = "palace", palace = 2, world = 0, x = 57, y = 68, stats = MID_STATS },
        { kind = "palace", palace = 3, world = 3, x = 60, y = 28, stats = LATE_STATS },
        { kind = "palace", palace = 4, world = 2, x = 62, y = 30, stats = LATE_STATS },
        { kind = "palace", palace = 5, world = 2, x = 45, y = 72, stats = MAX_STATS },
        { kind = "palace", palace = 6, world = 2, x = 4, y = 43, stats = MAX_STATS },
        { kind = "palace", palace = 0, world = 0, x = 62, y = 2,  room = 2, exit_dir = 4, stats = { atk = 2, mag = 2, life = 2, spells = 0x03, keys = 2 } },
        { kind = "palace", palace = 5, world = 2, x = 45, y = 72, room = 12, exit_dir = 4, stats = MAX_STATS },
    },
    bosses = {
        { kind = "palace", palace = 0, world = 0, x = 62, y = 2,  room = 13, exit_dir = 4, stats = { atk = 2, mag = 2, life = 2, hp = 64, mp = 64, spells = 0x03 } },
        { kind = "palace", palace = 1, world = 0, x = 11, y = 34, room = 20, exit_dir = 4, stats = MID_STATS },
        { kind = "palace", palace = 2, world = 0, x = 57, y = 68, room = 14, exit_dir = 4, stats = { atk = 5, mag = 5, life = 5, hp = 96, mp = 96, spells = 0x0F, downthrust = 1 } },
        { kind = "palace", palace = 3, world = 3, x = 60, y = 28, room = 13, exit_dir = 4, stats = { atk = 6, mag = 6, life = 6, hp = 112, mp = 112, spells = 0x3F, downthrust = 1, upthrust = 1 } },
        { kind = "palace", palace = 4, world = 2, x = 62, y = 30, room = 6, exit_dir = 4, stats = LATE_STATS },
        { kind = "palace", palace = 5, world = 2, x = 45, y = 72, room = 22, exit_dir = 4, stats = MAX_STATS },
        { kind = "palace", palace = 6, world = 2, x = 4, y = 43, room = 53, exit_dir = 4, stats = MAX_STATS },
        { kind = "palace", palace = 6, world = 2, x = 4, y = 43, room = 54, exit_dir = 4, stats = MAX_STATS },
        { kind = "ending", stats = MAX_STATS },
    },
    endgame = {
        { kind = "town", town = 7, world = 2, x = 34, y = 69, stats = { atk = 7, mag = 7, life = 7, hp = 112, mp = 112, spells = 0x7F, candle = 1, p1_clear = 1, palaces = 0x3F, containers = 0x7F, downthrust = 1, upthrust = 1, hammer = 1, key_items = 0x3F } },
        { kind = "ow", world = 2, x = 29, y = 41, stats = MAX_STATS },
        { kind = "palace", palace = 6, world = 2, x = 4, y = 43, stats = MAX_STATS },
        { kind = "palace", palace = 6, world = 2, x = 4, y = 43, room = 40, exit_dir = 4, stats = MAX_STATS },
        { kind = "palace", palace = 6, world = 2, x = 4, y = 43, room = 53, exit_dir = 4, stats = MAX_STATS },
        { kind = "palace", palace = 6, world = 2, x = 4, y = 43, room = 54, exit_dir = 4, stats = MAX_STATS },
        { kind = "ending", stats = MAX_STATS },
        { kind = "ow", world = 2, x = 4, y = 43, stats = CLEAR_STATS },
        { kind = "castle", stats = CLEAR_STATS },
    },
    busy = {
        { kind = "palace", palace = 0, world = 0, x = 62, y = 2,  room = 5,  exit_dir = 4, stats = { atk = 3, mag = 3, life = 3, spells = 0x0F } },
        { kind = "palace", palace = 2, world = 0, x = 57, y = 68, room = 8,  exit_dir = 4, stats = MID_STATS },
        { kind = "palace", palace = 4, world = 2, x = 62, y = 30, room = 15, exit_dir = 4, stats = LATE_STATS },
        { kind = "palace", palace = 6, world = 2, x = 4, y = 43, room = 40, exit_dir = 4, stats = MAX_STATS },
        { kind = "town", town = 2, world = 0, x = 8,  y = 59, room = 1, exit_dir = 4, stats = MID_STATS },
        { kind = "town", town = 4, world = 2, x = 23, y = 30, room = 1, exit_dir = 4, stats = MID_STATS },
        { kind = "town", town = 6, world = 2, x = 61, y = 51, room = 1, exit_dir = 4, stats = LATE_STATS },
        { kind = "unique", enter = 4, uroom = 42, enc = 2, world = 2, x = 29, y = 43, stats = MAX_STATS },
        { kind = "ow", world = 1, x = 10, y = 34, stats = MID_STATS },
    },
    encounters = {
        { kind = "unique", enter = 4, uroom = 6,  enc = 1, world = 0, x = 20, y = 46, stats = { atk = 2, mag = 2, life = 2, spells = 0x03 } },
        { kind = "unique", enter = 4, uroom = 13, enc = 2, world = 0, x = 8,  y = 41, stats = MID_STATS },
        { kind = "unique", enter = 4, uroom = 5,  enc = 3, world = 0, x = 33, y = 57, stats = MID_STATS },
        { kind = "unique", enter = 4, uroom = 11, enc = 4, world = 0, x = 37, y = 12, stats = { atk = 2, mag = 2, life = 2 } },
        { kind = "unique", enter = 4, uroom = 12, enc = 5, world = 0, x = 20, y = 56, stats = { atk = 2, mag = 2, life = 2 } },
        { kind = "unique", enter = 4, uroom = 30, enc = 2, world = 2, x = 53, y = 34, stats = LATE_STATS },
        { kind = "unique", enter = 4, uroom = 42, enc = 2, world = 2, x = 29, y = 43, stats = MAX_STATS },
        { kind = "unique", enter = 4, uroom = 41, enc = 2, world = 3, x = 40, y = 37, stats = LATE_STATS },
        { kind = "ow", world = 3, x = 40, y = 37, stats = LATE_STATS },
    },
    dark_caves = {
        { kind = "unique", enter = 5, uroom = 0,  enc = 0, world = 0, x = 48, y = 11, stats = { atk = 1, mag = 1, life = 1, candle = 0 } },
        { kind = "unique", enter = 5, uroom = 0,  enc = 0, world = 0, x = 48, y = 11, stats = { atk = 2, mag = 2, life = 2, candle = 1 } },
        { kind = "unique", enter = 5, uroom = 39, enc = 0, world = 1, x = 8,  y = 34, stats = { atk = 4, mag = 4, life = 4, candle = 1 } },
        { kind = "unique", enter = 4, uroom = 0,  enc = 0, world = 0, x = 21, y = 46, stats = MID_STATS },
        { kind = "unique", enter = 4, uroom = 0,  enc = 0, world = 0, x = 50, y = 58, stats = MID_STATS },
        { kind = "ow", world = 2, x = 25, y = 30, stats = { atk = 6, mag = 6, life = 6, hp = 112, mp = 112, spells = 0x3F, candle = 1, key_items = 0x07 } },
        { kind = "ow", world = 2, x = 62, y = 30, stats = LATE_STATS },
        { kind = "town", town = 6, world = 2, x = 61, y = 51, room = 2, exit_dir = 4, stats = LATE_STATS },
        { kind = "unique", enter = 4, uroom = 6,  enc = 0, world = 0, x = 20, y = 46, stats = MID_STATS },
    },
    spells = {
        { kind = "palace", palace = 0, world = 0, x = 62, y = 2,  stats = MAX_STATS },
        { kind = "palace", palace = 0, world = 0, x = 62, y = 2,  room = 13, exit_dir = 4, stats = MAX_STATS },
        { kind = "palace", palace = 3, world = 3, x = 60, y = 28, room = 13, exit_dir = 4, stats = MAX_STATS },
        { kind = "palace", palace = 6, world = 2, x = 4, y = 43, room = 53, exit_dir = 4, stats = MAX_STATS },
        { kind = "palace", palace = 6, world = 2, x = 4, y = 43, room = 54, exit_dir = 4, stats = MAX_STATS },
        { kind = "town", town = 6, world = 2, x = 61, y = 51, room = 2, exit_dir = 4, stats = MAX_STATS },
        { kind = "unique", enter = 4, uroom = 33, enc = 3, world = 2, x = 13, y = 38, stats = MAX_STATS },
        { kind = "town", town = 3, world = 0, x = 60, y = 45, stats = MID_STATS },
        { kind = "town", town = 5, world = 2, x = 3,  y = 3,  stats = LATE_STATS },
    },
}

local TARGETS = SETS[SET_NAME] or SETS.core

local bootState = nil
local owState = nil
local pendingSaveSlot = nil
local pendingLoadSnap = nil -- "boot" | "ow"
local saveBootSnap = false
local saveOwSnap = false
local allDone = false

local phase = "boot" -- boot -> capture_boot -> capture_ow -> run_target -> wait_enter -> wait_room -> save_slot -> next_target
local targetIdx = 1
local waitFrames = 40
local timeout = 0
local heldInput = {}

emu.addEventCallback(function()
    if next(heldInput) ~= nil then
        emu.setInput(heldInput, 0)
    end
end, emu.eventType.inputPolled)

emu.addMemoryCallback(function()
    if saveBootSnap then
        saveBootSnap = false
        bootState = emu.createSavestate()
    end
    if saveOwSnap then
        saveOwSnap = false
        owState = emu.createSavestate()
    end
    if pendingLoadSnap == "boot" and bootState ~= nil then
        pendingLoadSnap = nil
        emu.loadSavestate(bootState)
    elseif pendingLoadSnap == "ow" and owState ~= nil then
        pendingLoadSnap = nil
        emu.loadSavestate(owState)
    end
    if pendingSaveSlot ~= nil then
        local slot = pendingSaveSlot
        pendingSaveSlot = nil
        local data = emu.createSavestate()
        local f = io.open(SAVE_DIR .. "z2gb_" .. slot .. ".mss", "wb")
        if f then
            f:write(data)
            f:close()
        end
        if allDone then
            emu.stop(0)
        end
    end
end, emu.callbackType.exec, 0x0000, 0x3FFF)

emu.addEventCallback(function()
    if pendingSaveSlot ~= nil or pendingLoadSnap ~= nil or saveBootSnap or saveOwSnap then
        return
    end
    if waitFrames > 0 then
        waitFrames = waitFrames - 1
        return
    end

    timeout = timeout + 1
    if timeout > 3600 then
        log("TIMEOUT at phase=" .. tostring(phase) .. " targetIdx=" .. tostring(targetIdx) .. " mode=" .. tostring(rd(ADDR_GAME_MODE)) .. " titlePhase=" .. tostring(rd(ADDR_TITLE_PHASE)))
        emu.stop(1)
        return
    end

    if phase == "boot" then
        if rd(ADDR_GAME_MODE) == 0 and rd(ADDR_TITLE_PHASE) < 3 then
            heldInput = { start = true }
            phase = "boot_fs"
            waitFrames = 4
        end
    elseif phase == "boot_fs" then
        heldInput = {}
        if rd(ADDR_TITLE_PHASE) == 3 then
            phase = "boot_fs_confirm"
            waitFrames = 25
        else
            phase = "boot"
            waitFrames = 10
        end
    elseif phase == "boot_fs_confirm" then
        heldInput = { start = true }
        phase = "boot_castle"
        waitFrames = 4
    elseif phase == "boot_castle" then
        heldInput = {}
        if rd(ADDR_GAME_MODE) == MODE_SIDESCROLL then
            saveBootSnap = true
            phase = "boot_to_ow"
            waitFrames = 20
        end
    elseif phase == "boot_to_ow" then
        heldInput = { left = true }
        phase = "boot_wait_ow"
        timeout = 0
    elseif phase == "boot_wait_ow" then
        if rd(ADDR_GAME_MODE) == MODE_OVERWORLD then
            heldInput = {}
            saveOwSnap = true
            phase = "run_target"
            waitFrames = 20
            timeout = 0
        end
    elseif phase == "run_target" then
        local t = TARGETS[targetIdx]
        if t == nil then
            emu.stop(0)
            return
        end
        if t.kind == "castle" then
            pendingLoadSnap = "boot"
            phase = "apply_castle"
            waitFrames = 5
            timeout = 0
        else
            pendingLoadSnap = "ow"
            phase = "apply_target"
            waitFrames = 5
            timeout = 0
        end
    elseif phase == "apply_castle" then
        local t = TARGETS[targetIdx]
        writeStats(t.stats)
        phase = "save_slot"
        waitFrames = 10
    elseif phase == "apply_target" then
        local t = TARGETS[targetIdx]
        writeStats(t.stats)
        if t.palace == 5 or t.town == 6 then
            local flags = SYM.wTownFlags + 1
            wr(flags, rd(flags) | (t.palace == 5 and 4 or 8))
        end
        if t.kind == "ow" then
            wr(ADDR_OW_WORLD, t.world)
            wr(ADDR_OW_X, t.x)
            wr(ADDR_OW_Y, t.y)
            wr(ADDR_OW_PENDING, 7)
            phase = "wait_ow"
            waitFrames = 4
            timeout = 0
        elseif t.kind == "town" then
            wr(ADDR_OW_WORLD, t.world)
            wr(ADDR_OW_X, t.x)
            wr(ADDR_OW_Y, t.y)
            wr(ADDR_CUR_TOWN, t.town)
            wr(ADDR_OW_PENDING, 2)
            phase = "wait_ss"
            timeout = 0
        elseif t.kind == "palace" then
            wr(ADDR_OW_WORLD, t.world)
            wr(ADDR_OW_X, t.x)
            wr(ADDR_OW_Y, t.y)
            wr(ADDR_CUR_PALACE, t.palace)
            wr(ADDR_OW_PENDING, 3)
            phase = "wait_ss"
            timeout = 0
        elseif t.kind == "unique" then
            wr(ADDR_OW_WORLD, t.world)
            wr(ADDR_OW_X, t.x)
            wr(ADDR_OW_Y, t.y)
            wr(ADDR_CUR_UNIQUE, t.uroom)
            wr(ADDR_CUR_IS_RND, 0)
            wr(ADDR_OW_ENC_KIND, t.enc or 0)
            wr(ADDR_OW_PENDING, t.enter)
            phase = "wait_ss"
            timeout = 0
        elseif t.kind == "ending" then
            wr(ADDR_OW_WORLD, 2)
            wr(ADDR_OW_X, 4)
            wr(ADDR_OW_Y, 43)
            wr(ADDR_CUR_PALACE, 6)
            wr(ADDR_OW_PENDING, 3)
            phase = "wait_ending_ss"
            timeout = 0
        end
    elseif phase == "wait_ow" then
        if rd(ADDR_GAME_MODE) == MODE_OVERWORLD then
            phase = "save_slot"
            waitFrames = 15
        end
    elseif phase == "wait_ss" then
        if rd(ADDR_GAME_MODE) == MODE_SIDESCROLL then
            local t = TARGETS[targetIdx]
            if t.room ~= nil then
                wr(ADDR_NEXT_ROOM, t.room)
                wr(ADDR_EXIT_DIR, t.exit_dir or 4)
                wr(ADDR_PEND_ROOM, 1)
                phase = "wait_room"
                waitFrames = 5
                timeout = 0
            else
                phase = "save_slot"
                waitFrames = 20
            end
        end
    elseif phase == "wait_room" then
        local t = TARGETS[targetIdx]
        if rd(ADDR_CURR_ROOM) == t.room and rd(ADDR_PEND_ROOM) == 0 then
            phase = "save_slot"
            waitFrames = 20
        end
    elseif phase == "wait_ending_ss" then
        if rd(ADDR_GAME_MODE) == MODE_SIDESCROLL then
            wr(ADDR_PEND_ENDING, 1)
            phase = "wait_ending"
            timeout = 0
        end
    elseif phase == "wait_ending" then
        if rd(ADDR_GAME_MODE) == MODE_ENDING then
            phase = "save_slot"
            waitFrames = 20
        end
    elseif phase == "save_slot" then
        pendingSaveSlot = targetIdx
        if targetIdx >= #TARGETS then
            allDone = true
        else
            targetIdx = targetIdx + 1
            phase = "run_target"
            timeout = 0
        end
    end
end, emu.eventType.endFrame)
