-- Headless Mesen2 Lua script to generate 9 save states (z2gb_1.mss .. z2gb_9.mss)
-- build.ps1 supplies ROOT when generating the runnable script.

local SAVE_DIR = ROOT .. "/tools/mesen/SaveStates/"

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
local function sym(name) return assert(SYM[name], name) end

local ADDR_GAME_MODE   = sym("wGameMode")
local ADDR_OW_PENDING  = sym("wOwPendingEnter")
local ADDR_TITLE_PHASE = sym("wTitlePhase")
local MODE_OVERWORLD = 1
local MODE_SIDESCROLL = 2

-- WRAM SRAM-mirror addresses (resolved from z2gb.sym)
local ADDR_CUR_PALACE = assert(SYM.wCurPalace)
local ADDR_ATK        = sym("wAtkLvl")
local ADDR_MAG        = sym("wMagLvl")
local ADDR_LIFE       = sym("wLifeLvl")
local ADDR_HP         = sym("wHp")
local ADDR_MAX_HP     = sym("wMaxHp")
local ADDR_MP         = sym("wMp")
local ADDR_MAX_MP     = sym("wMaxMp")
local ADDR_LIVES      = sym("wLives")
local ADDR_SPELLS     = sym("wSpellsUnlocked")
local ADDR_CANDLE     = sym("wHasCandle")
local ADDR_P1_CLEAR   = sym("wPalace1Clear")
local ADDR_OW_X       = sym("wOwX")
local ADDR_OW_Y       = sym("wOwY")
local ADDR_OW_WORLD   = sym("wOwWorld")
local ADDR_HAMMER     = sym("wHasHammer")
local ADDR_DOWNTHRUST = sym("wHasDownthrust")
local ADDR_UPTHRUST   = sym("wHasUpthrust")
local ADDR_KEY_ITEMS  = sym("wKeyItems")
local ADDR_PALACES    = sym("wPalacesCleared")
local ADDR_CONTAINERS = sym("wContainersFound")
local ADDR_XP         = sym("wXp")
local ADDR_NEXT_XP    = sym("wNextXp")
local ADDR_PEND_XP    = sym("wPendingXp")

local XP_TABLE_ATK  = { 200, 500, 1000, 2000, 3000, 5000, 8000, 9999 }
local XP_TABLE_MAG  = { 100, 300, 700, 1200, 2200, 3500, 6000, 9999 }
local XP_TABLE_LIFE = { 50, 150, 400, 800, 1500, 2500, 4000, 9999 }

local function rd(addr)
    return emu.read(addr - 0xC000, emu.memType.gbWorkRam)
end

local function wr(addr, val)
    emu.write(addr - 0xC000, val, emu.memType.gbWorkRam)
end

local function writeStats(s)
    wr(ADDR_ATK, s.atk or 1)
    wr(ADDR_MAG, s.mag or 1)
    wr(ADDR_LIFE, s.life or 1)
    wr(ADDR_HP, s.hp or 64)
    wr(ADDR_MAX_HP, s.hp or 64)
    wr(ADDR_MP, s.mp or 64)
    wr(ADDR_MAX_MP, s.mp or 64)
    wr(ADDR_LIVES, s.lives or 3)
    wr(ADDR_SPELLS, s.spells or 0)
    wr(ADDR_CANDLE, s.candle or 0)
    wr(ADDR_P1_CLEAR, s.p1_clear or 0)
    wr(ADDR_HAMMER, s.hammer or 0)
    wr(ADDR_DOWNTHRUST, s.downthrust or 0)
    wr(ADDR_UPTHRUST, s.upthrust or 0)
    wr(ADDR_KEY_ITEMS, s.key_items or 0)
    wr(ADDR_PALACES, s.palaces or 0)
    wr(ADDR_CONTAINERS, s.containers or 0)
    local atk = math.max(1, math.min(8, s.atk or 1))
    local mag = math.max(1, math.min(8, s.mag or 1))
    local life = math.max(1, math.min(8, s.life or 1))
    local nx = math.min(XP_TABLE_ATK[atk], XP_TABLE_MAG[mag], XP_TABLE_LIFE[life])
    local xp = s.xp or 0
    wr(ADDR_XP, xp % 256)
    wr(ADDR_XP + 1, math.floor(xp / 256))
    wr(ADDR_NEXT_XP, nx % 256)
    wr(ADDR_NEXT_XP + 1, math.floor(nx / 256))
    wr(ADDR_PEND_XP, 0)
    wr(ADDR_PEND_XP + 1, 0)
end

local step = 0
local waitFrames = 40
local timeout = 0
local heldInput = {}
local pendingSlot = nil
local pendingLoadOw = false
local saveOwState = false
local owState = nil
local allDone = false

emu.addEventCallback(function()
    if next(heldInput) ~= nil then
        emu.setInput(heldInput, 0)
    end
end, emu.eventType.inputPolled)

emu.addMemoryCallback(function()
    if saveOwState then
        saveOwState = false
        owState = emu.createSavestate()
    end
    if pendingLoadOw and owState ~= nil then
        pendingLoadOw = false
        emu.loadSavestate(owState)
    end
    if pendingSlot ~= nil then
        local slot = pendingSlot
        pendingSlot = nil
        local expected = ({[4]=0,[7]=1,[8]=2,[9]=6})[slot]
        if expected and (rd(ADDR_CUR_PALACE) ~= expected or rd(SYM.wSceneKind) ~= 0 or rd(SYM.wCurrentRoom) ~= 0) then
            emu.stop(1)
            return
        end
        local data = emu.createSavestate()
        local f = io.open(SAVE_DIR .. "z2gb_" .. slot .. ".mss", "wb")
        if not f or not f:write(data) or not f:close() then
            emu.stop(1)
            return
        end
        if allDone then
            emu.stop(0)
        end
    end
end, emu.callbackType.exec, 0x0000, 0x3FFF)

emu.addEventCallback(function()
    if pendingSlot ~= nil or pendingLoadOw or saveOwState then
        return
    end
    if waitFrames > 0 then
        waitFrames = waitFrames - 1
        return
    end

    timeout = timeout + 1
    if timeout > 3600 then
        emu.stop(1)
        return
    end

    if step == 0 then
        -- Wait for Title Screen (after boot ROM if enabled), then Title -> File Select
        if rd(ADDR_GAME_MODE) == 0 and rd(ADDR_TITLE_PHASE) < 3 then
            heldInput = { start = true }
            step = 1
            waitFrames = 4
        end
    elseif step == 1 then
        heldInput = {}
        if rd(ADDR_TITLE_PHASE) == 3 then
            step = 2
            waitFrames = 25
        else
            step = 0
            waitFrames = 10
        end
    elseif step == 2 then
        -- File Select Slot 1 -> North Castle
        heldInput = { start = true }
        step = 3
        waitFrames = 4
    elseif step == 3 then
        heldInput = {}
        if rd(ADDR_GAME_MODE) == MODE_SIDESCROLL then
            step = 4
            waitFrames = 20
        end
    elseif step == 4 then
        pendingSlot = 1 -- North Castle (Starting Palace)
        step = 5
    elseif step == 5 then
        heldInput = { left = true }
        step = 6
        timeout = 0
    elseif step == 6 then
        if rd(ADDR_GAME_MODE) == MODE_OVERWORLD then
            heldInput = {}
            step = 7
            waitFrames = 20
        end
    elseif step == 7 then
        saveOwState = true
        pendingSlot = 2 -- West Hyrule Overworld (outside North Castle)
        step = 8
    elseif step == 8 then
        -- Warp to (45, 24) and step right into Rauru (46, 24)
        writeStats({ atk = 1, mag = 1, life = 1 })
        wr(ADDR_OW_WORLD, 0)
        wr(ADDR_OW_X, 45)
        wr(ADDR_OW_Y, 24)
        heldInput = { right = true }
        step = 9
        timeout = 0
    elseif step == 9 then
        if rd(ADDR_GAME_MODE) == MODE_SIDESCROLL then
            heldInput = {}
            step = 10
            waitFrames = 20
        end
    elseif step == 10 then
        pendingSlot = 3 -- Rauru Town
        step = 11
    elseif step == 11 then
        -- Set Ruto/Saria/Mido coords before exiting Rauru so Overworld redraws there
        writeStats({ atk = 3, mag = 3, life = 3, hp = 80, mp = 80, spells = 0x0F, candle = 1, p1_clear = 1, palaces = 0x01, containers = 0x11, downthrust = 1 })
        wr(ADDR_OW_WORLD, 0)
        wr(ADDR_OW_X, 60)
        wr(ADDR_OW_Y, 45)
        heldInput = { left = true }
        step = 12
        timeout = 0
    elseif step == 12 then
        if rd(ADDR_GAME_MODE) == MODE_OVERWORLD then
            heldInput = {}
            step = 13
            waitFrames = 20
        end
    elseif step == 13 then
        pendingSlot = 5 -- Southern West Hyrule (Ruto / Saria / Mido)
        step = 14
    elseif step == 14 then
        -- Step into Parapa Palace (62, 2)
        writeStats({ atk = 2, mag = 2, life = 2, hp = 64, mp = 64, spells = 0x01 })
        wr(ADDR_OW_WORLD, 0)
        wr(ADDR_OW_X, 61)
        wr(ADDR_OW_Y, 2)
        heldInput = { right = true }
        step = 15
        timeout = 0
    elseif step == 15 then
        if rd(ADDR_GAME_MODE) == MODE_SIDESCROLL then
            heldInput = {}
            step = 16
            waitFrames = 20
        end
    elseif step == 16 then
        pendingSlot = 4 -- Parapa Palace (Palace 1)
        step = 17
    elseif step == 17 then
        -- Exit to Death Mountain Overworld (10, 34, world 1)
        writeStats({ atk = 4, mag = 4, life = 4, hp = 80, mp = 80, spells = 0x0F, candle = 1, p1_clear = 1, palaces = 0x01, containers = 0x11, downthrust = 1, hammer = 1 })
        wr(ADDR_OW_WORLD, 1)
        wr(ADDR_OW_X, 10)
        wr(ADDR_OW_Y, 34)
        heldInput = { left = true }
        step = 18
        timeout = 0
    elseif step == 18 then
        if rd(ADDR_GAME_MODE) == MODE_OVERWORLD then
            heldInput = {}
            step = 19
            waitFrames = 20
        end
    elseif step == 19 then
        pendingSlot = 6 -- Death Mountain
        step = 20
    elseif step == 20 then
        -- Step into Midoro Palace (11, 34, world 0)
        writeStats({ atk = 4, mag = 4, life = 4, hp = 96, mp = 80, spells = 0x0F, candle = 1, p1_clear = 1, palaces = 0x01, containers = 0x13, downthrust = 1, hammer = 1 })
        wr(ADDR_OW_WORLD, 0)
        wr(ADDR_OW_X, 10)
        wr(ADDR_OW_Y, 34)
        heldInput = { right = true }
        step = 21
        timeout = 0
    elseif step == 21 then
        if rd(ADDR_GAME_MODE) == MODE_SIDESCROLL then
            heldInput = {}
            step = 22
            waitFrames = 20
        end
    elseif step == 22 then
        pendingSlot = 7 -- Midoro Palace (Palace 2)
        step = 23
    elseif step == 23 then
        pendingLoadOw = true
        step = 24
        waitFrames = 5
        timeout = 0
    elseif step == 24 then
        if rd(ADDR_GAME_MODE) == MODE_OVERWORLD then
            heldInput = {}
            writeStats({ atk = 5, mag = 5, life = 5, hp = 96, mp = 96, spells = 0x0F, candle = 1, p1_clear = 1, palaces = 0x03, containers = 0x33, downthrust = 1, hammer = 1, key_items = 0x01 })
            wr(ADDR_OW_WORLD, 0)
            wr(ADDR_OW_X, 57)
            wr(ADDR_OW_Y, 68)
            wr(ADDR_CUR_PALACE, 2)
            wr(ADDR_OW_PENDING, 3)
            step = 25
            timeout = 0
        end
    elseif step == 25 then
        if rd(ADDR_GAME_MODE) == MODE_SIDESCROLL then
            heldInput = {}
            step = 26
            waitFrames = 20
        end
    elseif step == 26 then
        pendingSlot = 8 -- Island Palace (Palace 3)
        step = 27
    elseif step == 27 then
        pendingLoadOw = true
        step = 28
        waitFrames = 5
        timeout = 0
    elseif step == 28 then
        if rd(ADDR_GAME_MODE) == MODE_OVERWORLD then
            heldInput = {}
            writeStats({ atk = 8, mag = 8, life = 8, hp = 128, mp = 128, lives = 5, spells = 0xFF, candle = 1, p1_clear = 1, palaces = 0x3F, containers = 0xFF, downthrust = 1, upthrust = 1, hammer = 1, key_items = 0x3F })
            wr(ADDR_OW_WORLD, 2)
            wr(ADDR_OW_X, 4)
            wr(ADDR_OW_Y, 43)
            wr(ADDR_CUR_PALACE, 6)
            wr(ADDR_OW_PENDING, 3)
            step = 29
            timeout = 0
        end
    elseif step == 29 then
        if rd(ADDR_GAME_MODE) == MODE_SIDESCROLL then
            heldInput = {}
            step = 30
            waitFrames = 20
        end
    elseif step == 30 then
        allDone = true
        pendingSlot = 9 -- Great Palace
        step = 31
    end
end, emu.eventType.endFrame)
