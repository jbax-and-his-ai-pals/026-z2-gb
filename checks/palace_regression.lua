-- Run through checks/run.ps1, which supplies the absolute path and a disposable ROM.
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
local function x(kind,n)
    local p=actor(kind,n)
    return p and word(p+1)
end
-- Restore a single fresh overworld state so every case uses the real walk
-- and entrance handlers without carrying over prior transition state.
local snapshot,request
emu.addMemoryCallback(function()
    if request=="save" then snapshot=emu.createSavestate()
    elseif request=="load" then emu.loadSavestate(snapshot) end
    request=nil
end,emu.callbackType.exec,0,0x3fff)
local function state(action)
    request=action
    frames(1)
    assert(not request and snapshot,"snapshot failed")
end
local function checkLifeWarning()
    write("wHp",0)
    frames(2)
    check("No warning at zero HP",read("wLowHpDelay"),0)
    write("wHp",17)
    frames(3)
    check("No warning above one container",read("wLowHpDelay"),0)
    write("wHp",16)
    waitFor("wLowHpDelay",47)
    check("Warning pulse",word("wSfx1Ptr"),addr("SfxData_SFX_LOW_HP")+2)
    check("Warning volume",emu.read(0xff12,emu.memType.gameboyDebug),0x60)
    check("Warning length after first tick",read("wSfx1Rem"),12)
    waitFor("wLowHpDelay",34)
    check("Warning releases channel during gap",read("wSfx1Active"),0)
    waitFor("wLowHpDelay",0)
    frames(1)
    check("Warning repeats after 48 ticks",read("wLowHpDelay"),47)
    write("wHp",17)
    frames(2)
    check("Healing cuts off warning",read("wSfx1Active"),0)
    write("wHp",1)
    waitFor("wLowHpDelay",47)
    frames(2,{a=true})
    check("Jump interrupts warning",read("wSfx1Prio"),2)
    check("Jump pulse enabled",emu.read(0xff12,emu.memType.gameboyDebug)>0,true)
    write("wHp",64)
    frames(1)
    check("Healing preserves jump",read("wSfx1Active"),1)
    frames(45)
    check("Jump released",read("wSfx1Active"),0)
    write("wHp",16)
    waitFor("wLowHpDelay",47)
    waitFor("wGameMode",3,{start=true})
    frames(4)
    check("Warning suspended in pause menu",read("wLowHpDelay"),0)
    check("Pause sound survives menu draw",word("wSfx1Ptr")-2*(11-read("wSfx1Rem")),addr("SfxData_SFX_PAUSE"))
    frames(55)
    check("No pulse during pause",read("wSfx1Active"),0)
    frames(1,{down=true})
    frames(1)
    check("Pause down plays cursor",word("wSfx1Ptr"),addr("SfxData_SFX_CURSOR")+2)
    frames(2)
    frames(1,{up=true})
    frames(1)
    check("Pause up plays cursor",word("wSfx1Ptr"),addr("SfxData_SFX_CURSOR")+2)
    frames(2)
    local oldSpells,oldMp,oldBuffs=read("wSpellsUnlocked"),read("wMp"),read("wActiveBuffs")
    if oldSpells%2==0 then write("wSpellsUnlocked",oldSpells+1) end
    write("wMp",64)
    waitFor("wGameMode",2,{a=true})
    for i=1,100 do
        if read("wSfx1Active")==1 and read("wSfx1Rem")<=33 then break end
        frames(1)
    end
    check("Spell CH1 stays enabled after gap",emu.read(0xff26,emu.memType.gameboyDebug)%2,1)
    check("Spell CH1 volume nonzero after gap",emu.read(0xff12,emu.memType.gameboyDebug)>0,true)
    write("wSpellsUnlocked",oldSpells)
    write("wMp",oldMp)
    write("wActiveBuffs",oldBuffs)
    waitFor("wLowHpDelay",47)
    write("wHp",64)
    frames(2)
end
local function encounterSounds()
    state("save")
    local function checkSweep(name,length,mode,buttons)
        local start=addr("SfxData_SFX_"..name)
        local count=0
        for i=1,600 do
            if read("wGameMode")==mode then break end
            if read("wSfx1Active")==1 and word("wSfx1Ptr")==start+3*(count+1) then
                count=count+1
                assert(emu.read(0xff40,emu.memType.gameboyDebug)==0x80,name.." visible during sweep")
                assert(read("wMusicTrack")==0,name.." overlapped music")
                assert(read("wSfx4Active")==0,name.." overlapped noise")
            end
            frames(1,buttons)
        end
        check(name.." blank frames",count,length)
        check(name.." destination",read("wGameMode"),mode)
        check(name.." released",read("wSfx1Active"),0)
    end
    for kind=1,3 do
        state("load")
        frames(20)
        -- Use the empty road arena so combat cannot interrupt the cue.
        write("wOwEncounterKind",kind)
        write("wCurUniqueRoom",kind==3 and 5 or 57)
        write("wExitDir",kind==3 and 4 or 5)
        write("wOwPendingEnter",4)
        if kind==3 then waitFor("wGameMode",2)
        else checkSweep("ENCOUNTER",79,2) end
        frames(15)
        if kind==3 then
            check("Fairy cue priority",read("wSfx1Prio"),5)
            frames(70)
            write("wPendingRoomChange",2)
        else
            check("Battle music after sweep",read("wMusicTrack"),6)
            if kind==1 then checkLifeWarning() end
            if kind==2 then
                -- Exit with both pulse and noise effects in flight.
                frames(2,{a=true,b=true})
                check("Jump active before exit",read("wSfx1Active"),1)
                check("Sword active before exit",read("wSfx4Active"),1)
                write("wPendingRoomChange",2)
            end
        end
        if kind==3 then waitFor("wGameMode",1,{left=true})
        else checkSweep("ENCOUNTER_EXIT",32,1,{left=true}) end
        if kind==2 then
            check("Sword stopped on exit",read("wSfx4Active"),0)
            check("No queued noise on exit",read("wSfx4Pending"),0)
            check("No remaining noise frames",read("wSfx4Rem"),0)
        end
        frames(15)
        if kind==3 then
            check("No enemy sweep on fairy exit",read("wSfx1Active"),0)
        else
            check("Overworld music after sweep",read("wMusicTrack"),1)
        end
    end
    state("load")
end
local function entrances()
    state("save")
    for p,t in ipairs({{0,62,2,0},{0,11,34,1},{0,57,68,2},
                       {3,60,28,16},{2,62,30,4},{2,45,72,8}}) do
        for flags=0,3 do
            state("load")
            write("wOwWorld",t[1])
            write("wOwX",t[2]-1)
            write("wOwY",t[3])
            local crystal=flags%2
            local item=math.floor(flags/2)
            write("wPalacesCleared",crystal*2^(p-1))
            write("wPalace1Clear",p==1 and crystal or 0)
            write("wHasCandle",p==1 and item or 0)
            write("wKeyItems",t[4]*item)
            if p==6 then write(addr("wTownFlags")+1,4) end
            for i=1,60 do
                frames(1,{right=true})
                if read("wGameMode")==2 then break end
            end
            local label="P"..p.." crystal="..crystal.." item="..item
            if flags==3 then
                check(label.." sealed",read("wGameMode")==1 and read("wOwX")==t[2]-1,true)
            else
                check(label.." entered",read("wGameMode")==2 and read("wCurPalace")==p-1,true)
            end
        end
    end
    state("load")
end
local function eastHyrule()
    local flags=addr("wTownFlags")+1
    local function start(x,y)
        state("load")
        write("wOwWorld",2)
        write("wOwX",x)
        write("wOwY",y)
        setWord("wOwPixX",x*16)
        setWord("wOwPixY",y*16)
        write("wKeyItems",4)
    end
    local function step(buttons)
        for i=1,60 do
            frames(1,buttons)
            if read("wGameMode")==2 then break end
            if read("wOwStepTimer")>0 then
                waitFor("wOwStepTimer",0)
                frames(10)
                break
            end
        end
    end
    start(26,30)
    frames(5,{b=true})
    check("Flute away from landmarks",read(flags),0)
    start(19,43)
    write("wOwDir",1)
    frames(5,{b=true})
    check("Flute facing away",read(flags),0)
    frames(4)
    write("wOwDir",0)
    frames(5,{b=true})
    check("Flute facing River Devil",read(flags),1)
    start(19,43)
    write("wHasHammer",1)
    step({down=true})
    check("Hammer cannot clear River Devil",read("wOwY"),43)
    start(19,43)
    write(flags,1)
    step({down=true})
    check("River Devil path open",read("wOwY"),44)
    for hammer=0,1 do
        start(28,39)
        write("wHasHammer",hammer)
        step({right=true})
        check("East rock Hammer="..hammer,read("wOwX"),28+hammer)
        check("East rock flag",read("wBrokenBoulders"),128*hammer)
        start(60,51)
        write("wHasHammer",hammer)
        step({right=true})
        check("Hidden town Hammer="..hammer,read(flags),8*hammer)
        if hammer==1 then
            check("New Kasuto entry",read("wGameMode")==2 and read("wCurrentTown")==6,true)
        else
            check("Hidden forest",read("wOwLastTerrain"),6)
        end
    end
    start(45,70)
    write("wKeyItems",0)
    frames(5,{b=true})
    check("Three-Eye Rock without Flute",read(flags),0)
    frames(4)
    write("wKeyItems",4)
    frames(5,{b=true})
    check("Three-Eye Rock with Flute",read(flags),4)
    step({down=true})
    step({down=true})
    check("Walk south into P6",read("wGameMode")==2 and read("wCurPalace")==5,true)
    state("load")
end
local function vram(offset)
    return emu.read(offset,emu.memType.gbVideoRam)
end
local function hazardSprites()
    local n=0
    for i=0,39 do
        local sprite=addr("wShadowOAM")+4*i
        local tile=read(sprite+2)
        if read(sprite)>0 and (tile==0x78 or tile==0x7a) then n=n+1 end
    end
    return n
end
local function hazards()
    for _,t in ipairs({{2,12,6},{2,15,1},{5,1,1},{6,5,4}}) do
        room(t[1],t[2])
        check("P"..t[1].." R"..t[2].." shooters",actor(61,t[3])~=nil and not actor(61,t[3]+1),true)
    end
    for dir=0,1 do
        room(2,12)
        local source=actor(61,dir+1)
        -- Isolate one wall mount from the other five and roaming enemies.
        for i=0,11 do
            local slot=addr("wActors")+16*i
            if slot~=source then write(slot,0) end
        end
        local start=word(source+1)
        setWord("wLinkX",start+(dir==0 and 64 or -64))
        write("wLinkY",112)
        write(source+11,31)
        write("wLinkFacing",1-dir)
        write("wActiveBuffs",16)
        frames(3)
        local orb=actor(62)
        check("Shooter direction "..dir,orb and read(orb+9),dir)
        if orb then
            check("Magic class "..dir,read(orb+12),0)
            local y=read(orb+3)
            frames(10)
            check("Orb moves down and forward "..dir,read(orb)==62 and read(orb+3)>y and (word(orb+1)-start)*(1-dir*2)>0,true)
            local reflected=false
            for i=1,85 do
                frames(1)
                if actor(17) then reflected=true break end
            end
            check("Reflected orb "..dir,reflected,true)
        end
    end
    for _,t in ipairs({{2,7},{3,3},{5,8}}) do
        room(t[1],t[2])
        local tag="P"..t[1].." R"..t[2]
        check(tag.." block generator",x(63),432)
        setWord("wLinkX",320)
        write("wLinkY",112)
        local match=true
        for byte=0,63 do
            if vram(0x780+byte)~=vram(0x1220+byte) then match=false end
        end
        check(tag.." sprite matches terrain",match,true)
        local falling=false
        for i=1,130 do
            frames(1)
            if not falling and actor(64) then
                -- Fix the random column after verifying the actual spawn range.
                local bx=x(64)
                check(tag.." aligned block",bx>=352 and bx<=496 and bx%16==0,true)
                setWord(actor(64)+1,368)
                write(actor(63),0)
                falling=true
            end
        end
        check(tag.." falling block",falling,true)
        local landed=false
        for c=22,31 do
            if read(addr("wRoomBuffer")+c*9+6)==13 then landed=true end
        end
        check(tag.." landed terrain",landed,true)
        local tile=0x1800+12*32+14 -- column 23, row 6
        local visible=vram(tile)==0x22 and vram(tile+1)==0x24 and vram(tile+32)==0x23 and vram(tile+33)==0x25
        check(tag.." visible landed tile",visible,true)
        -- Stand on the new ledge, then try the same crouching stab with
        -- and without the glove. Disable the Moa so it cannot interrupt.
        for i=0,11 do write(addr("wActors")+16*i,0) end
        setWord("wLinkX",368)
        write("wLinkY",80)
        frames(24)
        check(tag.." solid ledge",read("wLinkY"),96)
        setWord("wLinkX",344)
        write("wLinkY",112)
        write("wLinkFacing",0)
        write("wKeyItems",0)
        frames(8)
        frames(6,{down=true,b=true})
        frames(16)
        check(tag.." glove required",read(addr("wRoomBuffer")+23*9+6),13)
        write("wKeyItems",1)
        frames(6,{down=true,b=true})
        frames(12)
        check(tag.." glove breaks block",read(addr("wRoomBuffer")+23*9+6),1)
        check(tag.." cleared tile",vram(tile),1)
        write("wKeyItems",0)
        room(t[1],t[2])
        local reset=true
        for c=22,31 do
            if read(addr("wRoomBuffer")+c*9+6)==13 then reset=false end
        end
        check(tag.." reset on reentry",reset,true)
    end
    for _,mask in ipairs({31,63}) do
        state("load")
        write("wOwWorld",2)
        write("wOwX",3)
        write("wOwY",43)
        write("wPalacesCleared",mask)
        waitFor("wGameMode",2,{right=true})
        frames(24)
        check("GP entrance",read("wCurPalace"),6)
        check("GP barrier X",x(65),272)
        setWord("wCamX",160)
        setWord("wLinkX",192)
        write("wLinkY",96)
        frames(35)
        if mask==31 then
            check("Barrier sprites",hazardSprites(),6)
            check("Five crystals keep barrier",actor(65)~=nil,true)
            setWord("wLinkX",258)
            frames(5)
            check("Barrier stops Link",word("wLinkX"),256)
            check("Barrier explains requirement",read("wGameMode"),4)
        else
            check("Six crystals open barrier",actor(65)==nil,true)
            setWord("wLinkX",258)
            frames(5)
            check("Open passage",word("wLinkX")>=258,true)
        end
    end
    state("load")
end

local function castThunder()
    write("wSpellsUnlocked",255)
    write("wMagLvl",8)
    write("wMp",64)
    frames(3,{start=true})
    waitFor("wGameMode",3)
    frames(6)
    write("wMenuCursor",7)
    frames(3,{a=true})
    waitFor("wGameMode",2)
    frames(4)
    check("Thunder MP cost",read("wMp"),32)
end

local function combat()
    for _,t in ipairs({{1,13,6,32},{2,20,36,48},{3,14,37,72},{4,13,38,16},
                        {5,6,39,144},{6,22,40,192},{7,53,43,192},{7,54,44,8}}) do
        room(t[1],t[2])
        local tag="P"..t[1].." R"..t[2]
        local boss=assert(actor(t[3]))
        check(tag.." initial HP",read(boss+6),t[4])
        check(tag.." HUD maximum",read("wBossMaxHp"),t[4])
        for _,buff in ipairs({0,8}) do
            write("wActiveBuffs",buff)
            local beam=assert(actor(0))
            local pos=word("wCamX")+80
            setWord(boss+1,pos)
            write(boss+3,112)
            for n=0,15 do write(beam+n,0) end
            write(beam,17)
            setWord(beam+1,pos-4)
            write(beam+3,96)
            write(beam+8,36)
            frames(3)
            check(tag.." blocked "..(buff==0 and "blade" or "Fire"),read(boss+6),t[4])
            check(tag.." projectile consumed",read(beam),0)
            check(tag.." deflection leaves sword window open",read(boss+10),0)
        end
    end
    room(6,22)
    local dragon=assert(actor(40))
    frames(65)
    check("Barba cycle waits for arena",read(dragon+11),0)
    setWord("wLinkX",280)
    setWord("wCamX",256)
    local pits={}
    local low,high=255,0
    local last=word(dragon+1)
    local submerged=true
    for i=1,600 do
        write("wLinkY",64) -- keep Link above the lava while sampling
        frames(1)
        local pos,y=word(dragon+1),read(dragon+3)
        low,high=math.min(low,y),math.max(high,y)
        if pos~=last then
            pits[#pits+1]=pos
            submerged=submerged and y==128
            last=pos
            if #pits==3 then break end
        end
    end
    check("Barba rise",low,84)
    check("Barba dive",high,128)
    check("Barba pit rotation",table.concat(pits,","),"304,384,464")
    check("Barba relocates under lava",submerged,true)
    room(1,13)
    local boss=actor(6)
    setWord(boss+1,80)
    castThunder()
    check("Horsehead resists Thunder",read(boss+6),32)
    room(7,53)
    boss=actor(43)
    castThunder()
    check("Early Thunder cannot unlock Thunderbird",read("wThunderCast"),0)
    setWord("wLinkX",480)
    setWord("wCamX",448)
    frames(5)
    check("Thunderbird arena active",read("wBossFightState"),1)
    castThunder()
    check("Thunderbird exposed",read("wThunderCast"),1)
    check("Thunderbird special damage",read(boss+6),190)
    room(1,1)
    local visible,away=addr("wActors"),addr("wActors")+16
    for i=0,11 do write(addr("wActors")+i*16,0) end
    for _,slot in ipairs({visible,away}) do
        write(slot,2)
        write(slot+6,80)
        write(slot+3,112)
    end
    setWord(visible+1,80)
    setWord(away+1,500)
    local bolt=away+16
    write(bolt,18)
    setWord(bolt+1,110)
    write(bolt+3,80)
    write(bolt+8,45)
    castThunder()
    check("Thunder hits visible enemy",read(visible+6),30)
    check("Thunder spares distant enemy",read(away+6),80)
    check("Thunder clears hostile projectile",read(bolt),0)
    write("wMagLvl",1)
    write("wSpellsUnlocked",0)
    write("wMp",64)
end

local function audit()
    frames(30)
    for i=1,30 do
        if read("wTitlePhase")==3 then break end
        frames(4,{start=true})
        frames(12)
    end
    waitFor("wTitlePhase",3)
    frames(20)
    frames(4,{start=true})
    waitFor("wGameMode",2)
    frames(15)
    waitFor("wGameMode",1,{left=true})
    encounterSounds()
    entrances()
    eastHyrule()
    write("wOwWorld",0)
    write("wOwX",61)
    write("wOwY",2)
    waitFor("wGameMode",2,{right=true})
    frames(20)
    hazards()
    write("wOwWorld",0)
    write("wOwX",61)
    write("wOwY",2)
    waitFor("wGameMode",2,{right=true})
    frames(20)
    combat()
    write("wThunderCast",1)
    room(1,1)
    check("Thunder after changing rooms",read("wThunderCast"),0)
    check("P1 R1 door X",x(12),272)
    check("P1 R1 key X",x(8),976)
    room(1,3)
    check("P1 R3 extra Candle",actor(16)~=nil,false)
    room(1,8)
    check("P1 R8 Candle X",x(16),144)
    write("wHasCandle",1)
    room(1,8)
    check("P1 R8 Candle after collection",actor(16)~=nil,false)
    for _,r in ipairs({3,6}) do
        room(4,r)
        local a,b=x(12),x(12,2)
        check("P4 R"..r.." door pair",a and b and math.min(a,b)..","..math.max(a,b),"288,688")
        local first=r==3 and 288 or 688
        write("wKeys",1)
        setWord("wLinkX",first)
        write("wLinkY",112)
        frames(4)
        check("P4 R"..r.." consumed one key",read("wKeys"),0)
        room(4,r)
        check("P4 R"..r.." other door still locked",x(12),976-first)
        check("P4 R"..r.." opened door gone",actor(12,2)==nil,true)
        write("wKeys",1)
        setWord("wLinkX",976-first)
        write("wLinkY",112)
        frames(4)
        room(4,r)
        check("P4 R"..r.." both doors open",actor(12)==nil,true)
    end
    write(addr("wUnlockedDoors")+23,0)
    write(addr("wUnlockedDoors")+6,32) -- old P4 R3 bit 53
    room(4,3)
    check("Legacy P4 R3 unlock",actor(12)==nil,true)
    room(7,54)
    local shadow=x(44)
    check("GP R54 within 40 px of spawn",shadow and math.abs(shadow-464)<=40,true)
    log:write("Dark Link X = ",tostring(shadow),"\n")
    room(4,13)
    -- Freeze the boss before arena activation. Inject a right-moving reflected beam
    -- four pixels left of him at the same height, in a clear part of the viewport.
    local boss=assert(actor(38))
    local beam=assert(actor(0))
    local pos=word("wCamX")+80
    local hp=read(boss+6)
    setWord(boss+1,pos)
    write(boss+3,96)
    for i=0,15 do write(beam+i,0) end
    write(beam,17)
    setWord(beam+1,pos-4)
    write(beam+3,96)
    write(beam+8,36)
    write(beam+12,128)
    for i=1,8 do
        frames(1)
        log:write("Carock X/Y/HP ",word(boss+1),"/",read(boss+3),"/",read(boss+6),
            " beam type/X/Y ",read(beam),"/",word(beam+1),"/",read(beam+3),"\n")
        if read(beam)~=17 then break end
    end
    check("Carock damaged by reflected beam",read(boss+6)<hp,true)
    check("Reflected beam consumed",read(beam)==17,false)

    -- Start Carock left of Link. He teleports across Link before firing.
    room(4,13)
    boss=assert(actor(38))
    hp=read(boss+6)
    setWord(boss+1,300)
    write(boss+8,0)
    write("wActiveBuffs",16)
    setWord("wLinkX",352)
    setWord("wCamX",280)
    write("wLinkY",112)
    write("wLinkFacing",0)
    local shot,reflected=false,false
    for i=1,70 do
        frames(1)
        local bolt=actor(18)
        if bolt and not shot then
            shot=true
            check("Carock spell class",read(bolt+12),0)
            check("Carock fires toward Link",read(bolt+9),1)
        end
        local returned=actor(17)
        if returned and read(returned+12)==128 then reflected=true end
        if read(boss+6)<hp then break end
    end
    check("Active Carock fired",shot,true)
    check("Shield reflected incoming bolt",reflected,true)
    check("Returned bolt damaged active Carock",read(boss+6)<hp,true)
    -- Avoid a level-up modal while checking the boss reward.
    setWord("wNextXp",9999)
    for i=1,900 do
        frames(1)
        if actor(8) then break end
    end
    check("Link stayed in place during reflection",word("wLinkX"),352)
    check("Carock defeated by reflection",actor(38)==nil,true)
    check("Carock dropped a key",actor(8)~=nil,true)
    check("Arena released",read("wBossHasArena"),0)
    local key=assert(actor(8))
    setWord("wLinkX",word(key+1))
    write("wLinkY",112)
    frames(12)
    check("Boss key collected",read("wKeys"),1)
    setWord("wLinkX",576)
    frames(6)
    check("Boss door unlocked",actor(12)==nil,true)
    check("Boss key spent",read("wKeys"),0)
    setWord("wLinkX",892)
    write("wLinkY",112)
    frames(16)
    check("Fourth crystal placed",read("wPalacesCleared"),8)

    state("load")
    write("wOwWorld",0)
    write("wOwX",61)
    write("wOwY",2)
    waitFor("wGameMode",2,{right=true})
    frames(20)
    room(7,54)
    boss=assert(actor(44))
    -- Set spacing for each attack, then use the game's B-button path.
    -- Alternate attack levels so attack-scaled damage cannot pass.
    for hit=1,8 do
        write("wAtkLvl",hit%2==1 and 8 or 1)
        setWord("wLinkX",48)
        write("wLinkY",112)
        write("wLinkFacing",0)
        setWord(boss+1,76)
        write(boss+3,112)
        frames(4,{b=true})
        frames(17)
        check("Dark Link hit "..hit,read("wBossCurHp"),8-hit)
    end
    frames(100)
    check("Dark Link dropped ending pickup",read(boss),13)
    check("Ending pickup initialized",read(boss+7),0)
    setWord("wLinkX",word(boss+1))
    write("wLinkY",read(boss+3))
    for i=1,900 do
        frames(1)
        if read("wGameMode")==8 then break end
    end
    check("Ending reached",read("wGameMode"),8)
end
local task=coroutine.create(audit)
emu.addEventCallback(function()
    local ok,err=coroutine.resume(task)
    if not ok then log:write("ERROR ",tostring(err),"\n") fails=fails+1 end
    if coroutine.status(task)=="dead" then
        log:write("Failures ",fails,"\n")
        log:close()
        emu.stop(fails==0 and 0 or 1)
    end
end,emu.eventType.endFrame)
