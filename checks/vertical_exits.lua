-- Pit drops and Fairy fly-ups between palace rooms (NES down/up links without an elevator).
-- Run: ./checks/run.ps1 -Script vertical_exits.lua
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
local buf=addr("wRoomBuffer")
local function mt(c,r) return read(buf+c*9+r) end
local open={[0]=true,[1]=true,[9]=true,[10]=true,[11]=true,[12]=true,[19]=true}
local function clear(c,r0,r1)
    for r=r0,r1 do if not open[mt(c,r)] then return false end end
    return true
end
local function findCol(r0,r1)
    for c=1,62 do
        if clear(c,r0,r1) and clear(c+1,r0,r1) then return c end
    end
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
    write("wHp",128); write("wMaxHp",128); write("wLives",5)
    -- P4 R9 has a pit down to R15 (the only way to the Boots)
    room(4,9)
    check("P4 R9 down link",read("wConnDownRoom"),15)
    local c=findCol(3,8)
    check("P4 R9 has an open pit",c~=nil,true)
    if c then
        local px=c*16+8
        setWord("wLinkX",px); write("wLinkY",60); write("wLinkGrounded",0)
        local lives=read("wLives")
        for i=1,180 do frames(1); if read("wCurrentRoom")==15 then break end end
        check("Pit drop entered P4 R15",read("wCurrentRoom"),15)
        check("Pit drop cost no life",read("wLives"),lives)
        check("Pit drop kept X within the NES screen",word("wLinkX")%256,px%256)
        -- R15 has its own pit (to R19); Link may keep falling, as on the NES
        frames(60)
        check("Still alive after the drop",read("wLives"),lives)
    end
    -- Fly-up: no GB room is confirmed to need it yet (GP R11's NES ceiling is solid),
    -- so only the no-link case is checked here.
    -- No up link: flying off the top still clamps
    room(1,0)
    write("wActiveBuffs",4)
    setWord("wLinkX",64); write("wLinkY",60)
    frames(90,{up=true})
    check("No up link keeps P1 R0",read("wCurrentRoom"),0)
    log:write("Failures ",fails,"\n"); log:close()
end
local task=coroutine.create(audit)
emu.addEventCallback(function()
    local ok,err=coroutine.resume(task)
    if not ok then log:write("ERROR ",tostring(err),"\nFailures 1\n"); log:close(); emu.stop(2) end
    if coroutine.status(task)=="dead" then emu.stop(fails==0 and 0 or 1) end
end,emu.eventType.endFrame)
