-- XP drain on contact (NES $E2EF/$D477) and Thunder flash. Run: ./checks/run.ps1 -Script xp_drain_thunder.lua
local base = "build/parity-review/"
local symbols = {}
local f = assert(io.open(base.."play/z2gb.sym", "r"))
for line in f:lines() do
    local addr, name = line:match("^00:(%x+)%s+(%S+)$")
    if not addr then addr, name = line:match("^%x+:(%x+)%s+(SfxData_%S+)$") end
    if addr then symbols[name] = tonumber(addr, 16) end
end
f:close()
local function addr(key)
    if type(key) == "number" then return key end
    return assert(symbols[key], key)
end
local function read(k) return emu.read(addr(k)-0xc000, emu.memType.gbWorkRam) end
local function word(k) return read(k)+256*read(addr(k)+1) end
local function write(k,v) emu.write(addr(k)-0xc000,v,emu.memType.gbWorkRam) end
local function setWord(k,v)
    write(k,v%256)
    write(addr(k)+1,math.floor(v/256))
end
local function actor(kind,n)
    for i=0,11 do
        local p=addr("wActors")+16*i
        if read(p)==kind then
            if not n or n==1 then return p end
            n=n-1
        end
    end
end
local log=assert(io.open(base.."audit.txt","w"))
local fails=0
local function check(label,got,want)
    if got~=want then fails=fails+1 end
    log:write(got==want and "PASS " or "FAIL ",label," got ",tostring(got)," expected ",tostring(want),"\n")
    log:flush()
end
local input={}
emu.addEventCallback(function() emu.setInput(input,0) end,emu.eventType.inputPolled)
local function frames(n,buttons)
    input=buttons or {}
    for i=1,n do coroutine.yield() end
    input={}
end
local function waitFor(key,value,buttons)
    for i=1,600 do
        if read(key)==value then return end
        frames(1,buttons)
    end
    error("timeout waiting for "..key.."="..value)
end
local function room(p,r)
    write("wCurPalace",p-1)
    write("wNextRoom",r)
    write("wExitDir",4)
    write("wPendingRoomChange",1)
    frames(30)
    assert(read("wCurrentRoom")==r and read("wCurPalace")==p-1,"room load failed")
end
local function hram(k) return emu.read(addr(k), emu.memType.gameboyDebug) end
local function touch(kind, frames_max)
    for i=1,frames_max do
        local p=actor(kind)
        if not p then frames(1) else
        write("wLinkIFrames",0)
        setWord("wLinkX",word(p+1))
        write("wLinkY",read(p+3)+8)
        frames(1)
        if read("wLinkIFrames")>0 then return true end
        end
    end
    return false
end
local function audit()
    frames(30)
    for i=1,30 do
        if read("wTitlePhase")==3 then break end
        frames(4,{start=true}); frames(12)
    end
    waitFor("wTitlePhase",3); frames(20)
    frames(4,{start=true})
    waitFor("wGameMode",2); frames(15)
    waitFor("wGameMode",1,{left=true})
    write("wOwWorld",0); write("wOwX",61); write("wOwY",2)
    waitFor("wGameMode",2,{right=true}); frames(20)
    setWord("wNextXp",9999)
    write("wHp",128); write("wMaxHp",128)
    -- Tinsuit (Wosu) in P1 R1 steals 10
    room(1,1)
    setWord("wXp",500)
    check("Wosu contact hurt Link",touch(47,900),true)
    check("Wosu queued 10 XP",read("wXpStealPending")>=9,true)
    frames(25)
    check("Wosu drained 10 XP",word("wXp"),490)
    check("Drain finished",read("wXpStealPending"),0)
    -- GP R5's "Moa" are NES Ra (ENT_MOA param 1): 10 XP. Raw code-6 Moa (20 XP) only
    -- appears outdoors in this build.
    write("wKeyItems",read("wKeyItems")|8)
    write("wHp",128)
    room(7,5)
    setWord("wXp",500)
    check("GP Ra contact hurt Link",touch(27,240),true)
    frames(30)
    check("GP Ra drained 10 XP",word("wXp"),490)
    -- Palace Moa (bank 4 code 7) steals 10
    write("wHp",128)
    room(2,11)
    setWord("wXp",500)
    check("P2 Moa contact hurt Link",touch(27,240),true)
    frames(30)
    check("P2 Moa drained 10 XP",word("wXp"),490)
    -- Bot does not steal
    write("wHp",128)
    room(1,2)
    setWord("wXp",500)
    check("Bot contact hurt Link",touch(1,120),true)
    frames(20)
    check("Bot drains nothing",word("wXp"),500)
    -- Floors at zero
    write("wHp",128)
    room(1,1)
    setWord("wXp",4)
    touch(47,900); frames(25)
    check("Drain floors at 0",word("wXp"),0)
    -- Thunder flash
    write("wHp",128)
    local base=hram("hPlayfieldBgp")
    write("wSpellsUnlocked",255); write("wMagLvl",8); write("wMp",128)
    frames(3,{start=true}); waitFor("wGameMode",3); frames(6)
    write("wMenuCursor",7); frames(3,{a=true}); waitFor("wGameMode",2)
    local white,maxT=false,read("wThunderFlash")
    for i=1,30 do
        if hram("hPlayfieldBgp")==0 then white=true end
        frames(1)
    end
    check("Thunder flash started",maxT>0,true)
    check("Thunder flash went white",white,true)
    check("Palette restored",hram("hPlayfieldBgp"),base)
    check("Flash finished",read("wThunderFlash"),0)
    log:write("Failures ",fails,"\n"); log:close()
end
local task=coroutine.create(audit)
emu.addEventCallback(function()
    local ok,err=coroutine.resume(task)
    if not ok then log:write("ERROR ",tostring(err),"\n"); log:close(); emu.stop(2) end
    if coroutine.status(task)=="dead" then emu.stop(fails==0 and 0 or 1) end
end,emu.eventType.endFrame)




