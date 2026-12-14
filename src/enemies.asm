include "hardware.inc"
include "macros.inc"
include "constants.inc"
include "audio.inc"

; =============================================================================
; Enemy Actor Pool & Shuffled OAM Renderer (WRAM0)
; =============================================================================
SECTION "EnemyVars", WRAM0
wActors::      ds MAX_ACTORS * ACTOR_STRIDE ; 6 * 16 = 96 bytes
wOamStartIdx:: db ; Prime-stepped base slot for scanline sprite rotation
wOamCursor::   db ; Current write slot (0..39)
wOamCount::    db ; Sprites pushed this frame (0..40)

; Active actor pointer/scratch during loop
wCurActorPtr:  dw
wSwordBoxAct:: db ; 1 if Link sword hitbox active this frame
wSwordBoxX::   dw ; Left X (world)
wSwordBoxY::   db ; Top Y (world)
wSwordBoxR::   dw ; Right X (world)
wSwordBoxB::   db ; Bottom Y (world)
wDialogReq::   dw ; Pending dialogue string ptr ($0000 if none)
wDialogFlags:: db ; 1 = Boss win, 2 = Rauru Wizard spells, 3 = Castle heal, 4 = Elder spells
wSmallKillCount:: db ; NES 6-kill counter for small enemies
wLargeKillCount:: db ; NES 6-kill counter for large enemies
wBossFightState:: db ; 0 = inactive/unlocked, 1 = active fight, 2 = dying explosion
wBossHasArena::   db ; 1 if current room has a locked boss arena
wBossMaxHp::      db ; Boss max HP for 8-bar HUD scaling
wBossCurHp::      db ; Boss current HP for 8-bar HUD scaling
wBossArenaMinX::  dw ; Left edge of boss arena (e.g. 256)
wBossArenaMaxX::  dw ; Right edge of boss arena (e.g. 512)
wBossTrigX::      dw ; Link X threshold to trigger boss fight (e.g. 272)

; Actor field byte offsets
def ACT_TYPE   equ 0
def ACT_XLO    equ 1
def ACT_XHI    equ 2
def ACT_Y      equ 3
def ACT_VX     equ 4
def ACT_VY     equ 5
def ACT_HP     equ 6
def ACT_STATE  equ 7
def ACT_TIMER  equ 8
def ACT_FACING equ 9
def ACT_FLASH  equ 10
def ACT_ANIM   equ 11
def ACT_PARAM  equ 12
def ACT_SPAWN  equ 13
def ACT_XSUB   equ 14
def ACT_YSUB   equ 15

SECTION "EnemyCode", ROM0

; =============================================================================
; Frame-Rotated OAM Allocator (Defeats DMG 10-sprites-per-scanline limit)
; =============================================================================
BeginFrameOam::
	; Clear all 40 Shadow OAM Y-bytes, then reserve slots 0..5 for Link
	ld hl, wShadowOAM
	ld de, 4
	ld b, 40
	xor a
.clrY:
	ld [hl], a
	add hl, de
	dec b
	jr nz, .clrY
	ld [wOamCursor], a
	ld [wOamCount], a
	ret

BeginActorOam::
	ld a, 6
	ld [wOamCount], a
	ld a, [wOamStartIdx]
	add a, 11
.mod34:
	cp 34
	jr c, .ok
	sub 34
	jr .mod34
.ok:
	ld [wOamStartIdx], a
	add a, 6
	ld [wOamCursor], a
	ret

; PushOamSprite: Queues one 8x16 OAM sprite into next rotated slot.
; Input: D = OAM Y, B = OAM X, A = Tile ID, E = Flags
; Clobbers: A (preserves BC, DE, HL)
PushOamSprite::
	push af
	ld a, [wOamCount]
	cp 40
	jr nc, .skip
	ld a, b
	cp SCREEN_WIDTH_PX + OAM_X_OFS
	jr nc, .skip
	ld a, d
	and a
	jr z, .skip

	pop af
	push hl
	push bc
	push af

	ld a, [wOamCursor]
	ld c, a
	inc a
	cp 40
	jr c, .wrapOk
	ld a, 6
.wrapOk:
	ld [wOamCursor], a

	ld a, [wOamCount]
	inc a
	ld [wOamCount], a

	; HL = wShadowOAM + C * 4
	ld a, c
	add a, a
	add a, a
	ld l, a
	ld h, HIGH(wShadowOAM)
	pop af ; Tile ID in A
	pop bc ; B = OAM X, C = caller C
	push af
	ld a, [wGameMode]
	cp MODE_SIDESCROLL
	jr nz, .noPalaceYOfs
	ld a, [wSceneKind]
	and a ; SCENE_PALACE1 == 0
	jr nz, .noPalaceYOfs
	ld a, d
	add a, 8
	jr .storeOamY
.noPalaceYOfs:
	ld a, d
.storeOamY:
	ld [hl], a ; Y
	inc hl
	ld [hl], b ; X
	inc hl
	pop af
	ld [hli], a ; Tile
	ld [hl], e ; Flags
	pop hl
	ret

.skip:
	pop af
	ret

FinishFrameOam::
	ret

; Input: A = actor type. Output: Carry set if Palace boss, Carry clear otherwise.
IsPalaceBossA::
	cp ENT_HORSEHEAD
	jr z, .yes
	cp ENT_HELMETHEAD
	jr c, .no
	cp ENT_BARBA + 1
	jr c, .yes
	cp ENT_THUNDERBIRD
	jr z, .yes
	cp ENT_DARK_LINK
	jr z, .yes
.no:
	and a
	ret
.yes:
	scf
	ret

; Input: HL = AddActor return (0 if failed, else actor + 0)
InitBossArenaIfBoss:
	ld a, h
	or l
	ret z
	ld a, [hl] ; ACT_TYPE
	call IsPalaceBossA
	ret nc
	push af
	ld de, ACT_HP
	add hl, de
	ld a, [hl]
	ld [wBossMaxHp], a
	ld [wBossCurHp], a
	pop af
	cp ENT_DARK_LINK
	jr nz, .notDarkLink
	ld a, 1
	ld [wBossFightState], a
	ret
.notDarkLink:
	cp ENT_THUNDERBIRD
	jr z, .thunderArena
	; Palaces 1..6 bosses fight in screen 1 (X=256..560) before col 36 locked door
	ld a, 1
	ld [wBossHasArena], a
	ld hl, 256
	ld a, l
	ld [wBossArenaMinX], a
	ld a, h
	ld [wBossArenaMinX + 1], a
	ld hl, 560
	ld a, l
	ld [wBossArenaMaxX], a
	ld a, h
	ld [wBossArenaMaxX + 1], a
	ld hl, 272
	ld a, l
	ld [wBossTrigX], a
	ld a, h
	ld [wBossTrigX + 1], a
	ret
.thunderArena:
	ld a, 1
	ld [wBossHasArena], a
	ld hl, 448
	ld a, l
	ld [wBossArenaMinX], a
	ld a, h
	ld [wBossArenaMinX + 1], a
	ld hl, 768
	ld a, l
	ld [wBossArenaMaxX], a
	ld a, h
	ld [wBossArenaMaxX + 1], a
	ld hl, 464
	ld a, l
	ld [wBossTrigX], a
	ld a, h
	ld [wBossTrigX + 1], a
	ret

; ClampBossToArena and RenderBossExplosion moved to BANK_CODE_AI (EnemyAiCode)
; =============================================================================
; Actor Spawning
; =============================================================================
ClearActors::
	ld hl, wActors
	ld bc, MAX_ACTORS * ACTOR_STRIDE
	xor a
	jp MemSet

; Two alternating lightning frames, 8x16 each.
BarrierTiles:
	dw `00033000, `00323000, `00320000, `03230000
	dw `03200000, `03233300, `03322300, `00032000
	dw `00323000, `00320000, `03230000, `03233330
	dw `03332230, `00032000, `00323000, `00330000
	dw `00033000, `00032300, `00002300, `00003230
	dw `00000230, `00333230, `00322330, `00023000
	dw `00032300, `00002300, `00003230, `03333230
	dw `03223330, `00002300, `00032300, `00003300

ASSERT @ - BarrierTiles == 64

; Stone emitter and energy orb use the same two pairs as the other
; hazard overlays. These three controller types occupy separate rooms.
ShooterTiles:
	dw `00000000, `33333300, `31111230, `31222123
	dw `31233223, `32311333, `33133333, `32133333
	dw `32133333, `33133333, `32311333, `31233223
	dw `31222123, `31111230, `33333300, `00000000
	dw `00000000, `00000000, `00000000, `00030000
	dw `00333000, `03312330, `03111230, `33112233
	dw `03222330, `03333300, `00030000, `00000000
	dw `00000000, `00000000, `00000000, `00000000

ASSERT @ - ShooterTiles == 64

; Spawns actors for current wSceneKind / wCurrentRoom
SpawnRoomActors::
	call ClearActors
	xor a
	ld [wPalaceWosuGen], a
	ld [wBossFightState], a
	ld [wBossHasArena], a
	ld [wBossMaxHp], a
	ld [wBossCurHp], a
	ld [wCrystalSeqState], a
	ld [wCrystalSeqTimer], a
	ld a, [wSceneKind]
	cp SCENE_PALACE1
	jr z, .palace1
	cp SCENE_TOWN
	jp z, .town
	cp SCENE_CASTLE
	jp z, .castle
	cp SCENE_CAVE
	jp z, .cave
	jp .battle

.palace1:
	call GetCurPalaceDescHL
	ld a, [hli] ; romBank
	ld c, a
	ld de, 4
	add hl, de
	ld a, [hli] ; enemyPtrTable lo
	ld h, [hl]  ; enemyPtrTable hi
	ld l, a

	ldh a, [hCurRomBank]
	push af
	ld a, c
	SetRomBank

	ld a, [wCurrentRoom]
	add a, a
	ld e, a
	ld d, 0
	add hl, de
	ld a, [hli]
	ld h, [hl]
	ld l, a
	ld b, [hl] ; Count
	inc hl
	xor a
	cp b
	jp z, .p1Done

	ld c, 0 ; spawn slot idx
.p1Loop:
	push bc
	ld a, [hli] ; Type
	push af
	ld e, [hl]  ; XLo
	inc hl
	ld d, [hl]  ; XHi
	inc hl
	ld b, [hl]  ; Y
	inc hl
	ld a, [hli] ; Param
	ld c, a
	pop af      ; A = Type
	; Check if already collected Key/Candle/Crystal/UnlockedDoor:
	cp ENT_CRYSTAL
	jr z, .chkPalaceDoneSpawn
	cp ENT_HORSEHEAD
	jr z, .chkPalaceDoneSpawn
	cp ENT_HELMETHEAD
	jr c, .notBossOrCry
	cp ENT_BARBA + 1
	jr c, .chkPalaceDoneSpawn
	cp ENT_DARK_LINK
	jr nz, .notBossOrCry
.chkPalaceDoneSpawn:
	push bc
	push af
	ld a, [wCurPalace]
	call BitMaskA
	ld b, a
	ld a, [wPalacesCleared]
	and b
	jr nz, .skipBossOrCry
	pop af
	pop bc
	jr .notDoor
.skipBossOrCry:
	pop af
	pop bc
	jp .skipSpawn
.notBossOrCry:
	cp ENT_CANDLE
	jr nz, .notCandle
	ld a, [wHasCandle]
	and a
	jp nz, .skipSpawn
	ld a, ENT_CANDLE
.notCandle:
	cp ENT_KEY_ITEM
	jr nz, .chkDoorSpawn
	push bc
	ld a, c
	cp 8
	jr nc, .chkHiKiSpawn
	call BitMaskA
	ld b, a
	ld a, [wKeyItems]
	jr .chkKiMask
.chkHiKiSpawn:
	sub 8
	call BitMaskA
	ld b, a
	ld a, [wKeyItems + 1]
.chkKiMask:
	and b
	pop bc
	ld a, ENT_KEY_ITEM
	jp nz, .skipSpawn
	push hl
	push de
	push bc
	ld a, c
	call LoadKeyItemSprite
	pop bc
	pop de
	pop hl
	ld a, ENT_KEY_ITEM
	jp .notDoor
.chkDoorSpawn:
	cp ENT_LOCKED_DOOR
	jr nz, .notDoor
	; Check wUnlockedDoors bit for (wCurPalace, wCurrentRoom)
	push bc
	push hl
	call GetPalaceDoorFlagHL
	ld a, [hl]
	and b
	pop hl
	pop bc
	ld a, ENT_LOCKED_DOOR
	jr nz, .skipSpawn
.notDoor:
	cp ENT_KEY
	jr nz, .notKey
	push bc
	push hl
	push de
	call GetPalaceItemFlagHL
	pop de
	ld a, [hl]
	and b
	pop hl
	pop bc
	ld a, ENT_KEY
	jr nz, .skipSpawn
.notKey:
	; LCD is off and palace BG data is resident. Only these rooms use
	; the hazard overlay, so boss and normal enemy tiles stay intact.
	cp ENT_BLOCK_GEN
	jr z, .blockTiles
	cp ENT_ORB_SHOOTER
	jr nz, .notShooter
	push hl
	ld hl, ShooterTiles
	jr .loadHazard
.notShooter:
	cp ENT_GP_BARRIER
	jr nz, .checkMusic
	push hl
	ld hl, BarrierTiles
	jr .loadHazard
.blockTiles:
	push hl
	ld hl, TILEBLOCK2 + $22 * 16 ; MT_BREAKABLE in OBJ column order
.loadHazard:
	push af
	push bc
	push de
	ld de, TILEBLOCK0 + SPR_HAZARD * 16
	ld bc, 64
	call MemCopy
	pop de
	pop bc
	pop af
	pop hl
.checkMusic:
	cp ENT_DARK_LINK
	jr nz, .notDarkLinkMusic
	push af
	push hl
	push bc
	push de
	ld a, MUSIC_DARK_LINK
	call PlayMusic
	pop de
	pop bc
	pop hl
	pop af
.notDarkLinkMusic:
	cp ENT_WOSU
	jr nz, .notWosuGen
	push af
	ld a, 1
	ld [wPalaceWosuGen], a
	ld a, 60
	ld [wBattleRespawnTimer], a
	pop af
.notWosuGen:
	; Spawn into actor array!
	push hl
	call AddActor ; A=type, DE=X, B=Y, C=param
	call InitBossArenaIfBoss
	pop hl
.skipSpawn:
	pop bc
	inc c
	dec b
	jp nz, .p1Loop

.p1Done:
	pop af
	SetRomBank
	ret

.town:
	; Unified Town actor loader for ALL Towns 0..9 (Rauru..Old Kasuto, Bagu, King's Tomb)
	ldh a, [hCurRomBank]
	push af
	ld a, BANK_TOWNS
	SetRomBank

	; HL = TownDescTable[wCurrentTown].actorPtrs (+8)
	ld a, [wCurrentTown]
	ld l, a
	ld h, 0
	add hl, hl ; *2
	ld d, h
	ld e, l
	add hl, hl ; *4
	add hl, hl ; *8
	add hl, de ; *10
	ld de, TownDescTable + 8
	add hl, de
	ld a, [hli]
	ld h, [hl]
	ld l, a
	ld a, [wCurrentRoom]
	add a, a
	ld e, a
	ld d, 0
	add hl, de
	ld a, [hli]
	ld h, [hl]
	ld l, a
	ld b, [hl]
	inc hl
	xor a
	cp b
	jr z, .townActorsDone
.townLoop:
	ld a, BANK_TOWNS
	SetRomBank
	push bc
	ld a, [hli] ; Type
	push af
	ld e, [hl]  ; XLo
	inc hl
	ld d, [hl]  ; XHi
	inc hl
	ld b, [hl]  ; Y
	inc hl
	ld c, [hl]  ; Param
	inc hl
	pop af
	push hl
	call ShouldSkipSpawnTownNpc
	jr c, .skipTownActor
	call AddActor
.skipTownActor:
	pop hl
	pop bc
	dec b
	jr nz, .townLoop
.townActorsDone:
	; New Kasuto East (town 6, room 2): if SPELL was cast and Magic Key not yet collected, spawn Magic Key
	ld a, [wCurrentTown]
	cp 6
	jr nz, .townDonePop
	ld a, [wCurrentRoom]
	cp 2
	jr nz, .townDonePop
	ld a, [wTownFlags + 1]
	bit 1, a
	jr z, .townDonePop
	ld a, [wKeyItems]
	bit KEYITEM_MAGIC_KEY, a
	jr nz, .townDonePop
	ld a, ENT_KEY_ITEM
	ld de, 192
	ld b, 112
	ld c, KEYITEM_MAGIC_KEY
	call AddActor
.townDonePop:
	pop af
	SetRomBank
	ret

.cave:
	ld a, BANK_CAVES
	ld hl, CaveActorPtrs
.spawnFromRomxActorTable:
	ld b, a
	ldh a, [hCurRomBank]
	push af
	ld a, b
	SetRomBank
	ld a, [wCurrentRoom]
	add a, a
	ld e, a
	ld d, 0
	add hl, de
	ld a, [hli]
	ld h, [hl]
	ld l, a
	call SpawnStaticActorListHL
	pop af
	SetRomBank
	ret

.castle:
	; North Castle altar: Sleeping Princess Zelda + two torches flanking her on top platform
	ld a, ENT_TORCH_FLAME
	ld de, 344
	ld b, 80
	ld c, 0
	call AddActor
	ld a, ENT_TORCH_FLAME
	ld de, 416
	ld b, 80
	ld c, 4
	jp AddActor

.battle:
	ld a, [wCurAreaIsRnd]
	and a
	jr z, .staticBiome
	ld hl, SpawnBattleActorsBanked
	jp CallBankAiHL
.staticBiome:
	ld a, BANK_BATTLE
	ld hl, BiomeActorPtrs
	jr .spawnFromRomxActorTable

; Spawns all actors from static list [HL]: db count; rep { db type, xLo, xHi, y, param }
SpawnStaticActorListHL::
	ld b, [hl]
	inc hl
	ld a, b
	and a
	ret z
.sloop:
	push bc
	ld a, [hli] ; type
	ld e, [hl]  ; xLo
	inc hl
	ld d, [hl]  ; xHi
	inc hl
	ld b, [hl]  ; y
	inc hl
	ld c, [hl]  ; param
	inc hl
	push hl     ; save list pointer
	; Persistence & dynamic VRAM checks
	cp ENT_HAMMER
	jr nz, .notHam
	ld a, [wHasHammer]
	and a
	jp nz, .skipItem
	ld a, ENT_HAMMER
	jp .doSpawn
.notHam:
	cp ENT_KEY_ITEM
	jr nz, .notKi
	push bc
	ld a, c
	cp 8
	jr nc, .hiKi
	call BitMaskA
	ld b, a
	ld a, [wKeyItems]
	jr .chkKi
.hiKi:
	sub 8
	call BitMaskA
	ld b, a
	ld a, [wKeyItems + 1]
.chkKi:
	and b
	pop bc
	jp nz, .skipItem
	push hl
	push de
	push bc
	ld a, c
	call LoadKeyItemSprite
	pop bc
	pop de
	pop hl
	ld a, ENT_KEY_ITEM
	jr .doSpawn
.notKi:
	cp ENT_HEART_CONT
	jr nz, .notHc
	push bc
	ld a, c
	and 3
	call BitMaskA
	ld b, a
	ld a, [wContainersFound]
	and b
	pop bc
	jr nz, .skipItem
	push hl
	push de
	push bc
	call LoadHeartOrDollSprite
	pop bc
	pop de
	pop hl
	ld a, ENT_HEART_CONT
	jr .doSpawn
.notHc:
	cp ENT_MAGIC_CONT
	jr nz, .notMc
	push bc
	ld a, c
	and 3
	add 4
	call BitMaskA
	ld b, a
	ld a, [wContainersFound]
	and b
	pop bc
	jr nz, .skipItem
	push hl
	push de
	push bc
	call LoadHeartOrDollSprite
	pop bc
	pop de
	pop hl
	ld a, ENT_MAGIC_CONT
	jr .doSpawn
.notMc:
	cp ENT_1UP_DOLL
	jr nz, .notDl
	push bc
	ld a, c
	and 7
	call BitMaskA
	ld b, a
	ld a, [wDollsFound]
	and b
	pop bc
	jr nz, .skipItem
	push hl
	push de
	push bc
	call LoadHeartOrDollSprite
	pop bc
	pop de
	pop hl
	ld a, ENT_1UP_DOLL
	jr .doSpawn
.notDl:
	cp ENT_PBAG
	jr nz, .doSpawn
	bit 7, c
	jr z, .doSpawn
	push bc
	ld a, c
	rrca
	rrca
	and 7
	call BitMaskA
	ld b, a
	ld a, [wUniqueBagsFound]
	and b
	pop bc
	jr nz, .skipItem
	ld a, ENT_PBAG
.doSpawn:
	call AddActor
.skipItem:
	pop hl
	pop bc
	dec b
	jp nz, .sloop
	ret

; AddActor: Finds free slot in wActors and populates it.
; Input: A = ENT_*, DE = X16, B = Y, C = Param
; Returns HL = actor pointer (or $0000 if full)
AddActor::
	push af
	push bc
	ld hl, wActors
	ld b, MAX_ACTORS
.findLoop:
	ld a, [hl]
	and a
	jr z, .found
	ld a, l
	add ACTOR_STRIDE
	ld l, a
	jr nc, .nc
	inc h
.nc:
	dec b
	jr nz, .findLoop
	pop bc
	pop af
	ld hl, 0
	ret

.found:
	pop bc ; C = param
	pop af ; A = type
	;Wait B was overwritten in .findLoop! Let's save Y properly:
	;Wait: we pushed BC at start of AddActor, so pop bc gives original B=Y and C=param!!
	;YES! Because .findLoop overwrote B, then `pop bc` restored original B=Y, C=param!
	push hl
	ld [hli], a ; 0: ACT_TYPE
	ld [hl], e  ; 1: ACT_XLO
	inc hl
	ld [hl], d  ; 2: ACT_XHI
	inc hl
	ld [hl], b  ; 3: ACT_Y
	inc hl
	xor a
	ld [hli], a ; 4: ACT_VX
	ld [hli], a ; 5: ACT_VY
	; Lookup initial HP by type:
	pop hl
	push hl
	call SetActorInitialStats
	pop hl
	ret

SetActorInitialStats:
	; HL points to ACT_TYPE
	ld a, [hl]
	cp ENT_BOT
	jp z, .bot
	cp ENT_LOWDER
	jp z, .bot
	cp ENT_STALFOS
	jp z, .stalfos
	cp ENT_KNUCKLE_ORG
	jp z, .hp16
	cp ENT_KNUCKLE_RED
	jp z, .knRed
	cp ENT_KNUCKLE_BLU
	jp z, .knBlu
	; Initial HP from 4:$9421/$A921, 4:$BC76 and 5:$9421.
	cp ENT_HORSEHEAD
	jp z, .boss32
	cp ENT_HELMETHEAD
	jp z, .boss48
	cp ENT_REBONACK
	jp z, .boss72
	cp ENT_CAROCK
	jp z, .hp16
	cp ENT_GOOMA
	jp z, .boss144
	cp ENT_BARBA
	jp z, .boss192
	cp ENT_FOKKA
	jp z, .fokkaHp
	cp ENT_WIZROBE
	jp z, .wizrobeHp
	cp ENT_THUNDERBIRD
	jp z, .boss192
	cp ENT_DARK_LINK
	jp z, .darkLinkHits
	cp ENT_BUBBLE
	jp z, .bubble
	cp ENT_SWORD_MASTER
	jr z, .defaultHp
	cp ENT_ACHE
	jr z, .acheHp
	cp ENT_WOSU
	jr z, .wosuHp
	cp ENT_BAGOBAGO
	jr c, .chkOrigBattle
	cp ENT_LIZALFOS + 1
	jr c, .battleEnemyHp
	cp ENT_BUBBLE_GEN
	jp z, .bubble
	cp ENT_ROCK_GEN
	jp z, .bubble
	cp ENT_MOBLIN_GEN
	jp z, .bubble
	cp ENT_ACHE_GEN
	jp z, .bubble
	jr .defaultHp
.chkOrigBattle:
	cp ENT_HEART_CONT
	jr nc, .defaultHp
	cp ENT_MOBLIN
	jr nc, .battleEnemyHp
.defaultHp:
	ld d, 1 ; Items/NPCs/Doors/Beams default HP=1
	jr .writeRest
.acheHp:
	ld a, c
	and a
	ld d, 4 ; Red Ache (param 0)
	jr z, .writeRest
	ld d, 8 ; Blue Ache (param 1)
	jr .writeRest
.wosuHp:
	ld d, 6
	jr .writeRest
.battleEnemyHp:
	push hl
	push bc
	ldh a, [hCurRomBank]
	push af
	ld a, BANK_CODE_AI
	SetRomBank
	call GetBattleEnemyHpBanked
	pop af
	SetRomBank
	pop bc
	pop hl
	jr .writeRest
.bot:
	ld d, 4
	ld a, [hl]
	cp ENT_BOT
	jr nz, .writeRest
	ld a, c
	and a
	jr z, .writeRest
	ld d, 8 ; Red Bot
	jr .writeRest
.stalfos:
	ld d, 8
	ld a, c
	and a
	jr z, .writeRest
	ld d, 14 ; Red Stalfos
	jr .writeRest
.hp16:
	ld d, 16
	jr .writeRest
.knRed:
	ld d, 24
	jr .writeRest
.knBlu:
	ld d, 40
	jr .writeRest
.darkLinkHits:
	ld d, 8 ; 5:$979A initializes a hit counter, not attack-scaled HP
	jr .writeRest
.boss32:
	ld d, 32
	jr .writeRest
.boss48:
	ld d, 48
	jr .writeRest
.boss72:
	ld d, 72
	jr .writeRest
.boss144:
	ld d, 144
	jr .writeRest
.boss192:
	ld d, 192
	jr .writeRest
.fokkaHp:
	ld d, 20
	jr .writeRest
.wizrobeHp:
	ld d, 14
	jr .writeRest
.bubble:
	ld d, $FA

.writeRest:
	; HL+6 = HP, +7..+15 zeroed except +12 = param (C)
	push bc
	ld bc, ACT_HP
	add hl, bc
	pop bc
	ld [hl], d ; HP
	inc hl
	xor a
	ld [hli], a ; STATE
	ld a, 30
	ld [hli], a ; TIMER
	ld a, 1
	ld [hli], a ; FACING (face left toward Link)
	xor a
	ld [hli], a ; FLASH
	ld [hli], a ; ANIM
	ld a, c
	ld [hli], a ; PARAM
	xor a
	ld [hli], a ; SPAWN
	ld [hli], a ; XSUB
	ld [hl], a  ; YSUB
	ret

CastSpellTransformBots::
	ld hl, CastSpellTransformBotsBanked
	jr CallBankAiHL

CastThunderDamage::
	ld hl, CastThunderDamageBanked
	jr CallBankAiHL

SpawnSwordBeam::
	ld hl, SpawnSwordBeamBanked
	jr CallBankAiHL

UpdateActors::
	ld hl, UpdateActorsBanked
CallBankAiHL::
	ldh a, [hCurRomBank]
	push af
	ld a, BANK_CODE_AI
	SetRomBank
	call .callHL
	pop af
	SetRomBank
	ret
.callHL:
	jp hl

PalaceRoomBitBase::
	db 0, 14, 35, 50, 71, 99, 126, 181

; DE = door X. Return HL = save byte, B = mask. P4 rooms 3 and 6
; each have doors at X=288 and 688. Old saves unlocked both at once.
; Honor that room bit, but write new unlocks to spare bits 184..187.
GetPalaceDoorFlagHL::
	push de
	ld hl, wUnlockedDoors
	call AddPalaceRoomByteOfs
	pop de
	ld a, [wCurPalace]
	cp 3
	ret nz
	ld a, [hl]
	and b
	ret nz
	ld a, [wCurrentRoom]
	cp 3
	jr z, .firstPair
	cp 6
	ret nz
	ld b, %00000100
	jr .pickSide
.firstPair:
	ld b, %00000001
.pickSide:
	ld hl, wUnlockedDoors + 23
	bit 1, d ; high byte is 1 on the left, 2 on the right
	ret z
	sla b
	ret

GetPalaceItemFlagHL::
	ld hl, wCollectedItems
AddPalaceRoomByteOfs:
	push hl
	ld a, [wCurPalace]
	cp 7
	jr c, .pOk
	xor a
.pOk:
	ld e, a
	ld d, 0
	ld hl, PalaceRoomBitBase
	add hl, de
	ld a, [wCurrentRoom]
	add a, [hl]
	ld c, a
	and 7
	call BitMaskA
	ld b, a
	ld a, c
	rrca
	rrca
	rrca
	and $1F
	ld e, a
	ld d, 0
	pop hl
	add hl, de
	ret

ReadWorldWordPtrROM0:
	ldh a, [hCurRomBank]
	push af
	ld a, BANK_WORLD
	SetRomBank
	add hl, de
	ld a, [hli]
	ld h, [hl]
	ld l, a
	pop af
	SetRomBank
	ret

GetBattleEnemyXpROM0:
	ld b, a
	ldh a, [hCurRomBank]
	push af
	ld a, BANK_CODE_AI
	SetRomBank
	ld a, b
	call GetBattleEnemyXpBanked
	pop af
	SetRomBank
	ret

SECTION "EnemyAiCode", ROMX, BANK[BANK_CODE_AI]

CastSpellTransformBotsBanked:
	ld a, [wSceneKind]
	cp SCENE_TOWN
	jr nz, .transformEnemies
	ld a, [wCurrentTown]
	cp 6 ; New Kasuto Room 2 (East edge): SPELL reveals the Magic Key!
	ret nz
	ld a, [wCurrentRoom]
	cp 2
	ret nz
	ld a, [wTownFlags + 1]
	bit 1, a
	ret nz
	set 1, a
	ld [wTownFlags + 1], a
	ld a, [wKeyItems]
	bit KEYITEM_MAGIC_KEY, a
	ret nz
	ld a, [wLinkX]
	ld e, a
	ld a, [wLinkX + 1]
	ld d, a
	ld a, ENT_KEY_ITEM
	ld b, 112
	ld c, KEYITEM_MAGIC_KEY
	jp AddActor
.transformEnemies:
	ld hl, wActors
	ld b, MAX_ACTORS
.lp:
	ld a, [hl]
	cp ENT_STALFOS
	jr c, .nxt
	cp ENT_HORSEHEAD
	jr z, .nxt
	cp ENT_BUBBLE
	jr z, .nxt
	cp ENT_LOWDER
	jr nc, .chkHi
	jr .toBot
.chkHi:
	cp ENT_ACHE
	jr z, .toBot
	cp ENT_WOSU
	jr z, .toBot
	cp ENT_BAGOBAGO
	jr c, .chkLowBattle
	cp ENT_LIZALFOS + 1
	jr c, .toBot
	jr .nxt
.chkLowBattle:
	cp ENT_GORIYA + 1
	jr nc, .nxt
.toBot:
	ld [hl], ENT_BOT
.nxt:
	ld de, ACTOR_STRIDE
	add hl, de
	dec b
	jr nz, .lp
	ret

; 0:$91FB clears projectiles and checks active targets. The GB keeps the
; entire room resident, so intersect actor X..X+15 with the 160px viewport.
CastThunderDamageBanked:
	ld hl, wActors
	ld b, MAX_ACTORS
.lp:
	push bc
	push hl
	ld a, [hl]
	cp ENT_ENEMY_BOLT
	jr z, .clearShot
	cp ENT_ENERGY_ORB
	jr nz, .enemy
.clearShot:
	ld [hl], ENT_NONE
	jr .nxt
.enemy:
	and a
	jr z, .nxt
	ld c, a
	inc hl
	ld a, [hli]
	ld e, a
	ld d, [hl]
	ld hl, 15
	add hl, de
	ld a, [wCamX]
	ld e, a
	ld a, [wCamX + 1]
	ld d, a
	ld a, l
	sub e
	ld l, a
	ld a, h
	sbc d
	jr nz, .nxt
	ld a, l
	cp SCREEN_WIDTH_PX + 15
	jr nc, .nxt
	ld a, c
	ld b, 50 ; 7:$E675
	cp ENT_THUNDERBIRD
	jr nz, .normal
	ld a, [wBossFightState]
	cp 1
	jr nz, .nxt
	ld [wThunderCast], a
	ld b, 2 ; special Thunder vulnerability, 0:$9228 selects attack 1
	jr .hit
.normal:
	call IsPalaceBossA
	jr c, .nxt
	cp ENT_BUBBLE
	jr nz, .notBubble
	ld a, [wSceneKind]
	and a ; SCENE_PALACE1: wCurPalace is stale outside palaces
	jr nz, .hit
	ld a, [wCurPalace]
	cp 6
	jr z, .nxt
	jr .hit
.notBubble:
	cp ENT_KEY
	jr c, .hit
	cp ENT_LOWDER
	jr c, .nxt
	cp ENT_GORIYA + 1
	jr c, .hit
	cp ENT_FOKKA
	jr z, .hit
	cp ENT_WIZROBE
	jr z, .hit
	cp ENT_ACHE
	jr c, .nxt
	cp ENT_LIZALFOS + 1
	jr nc, .nxt
.hit:
	pop hl
	push hl
	ld a, l
	ld [wCurActorPtr], a
	ld a, h
	ld [wCurActorPtr + 1], a
	call DamageCurActorByB
.nxt:
	pop hl
	ld de, ACTOR_STRIDE
	add hl, de
	pop bc
	dec b
	jp nz, .lp
	ret

ClampBossToArena:
	ld a, [wBossHasArena]
	and a
	ret z
	ld de, ACT_XLO
	call GetCurPtrPlusDE
	ld e, [hl]
	inc hl
	ld d, [hl] ; DE = actor X
	ld a, [wBossArenaMinX + 1]
	cp d
	jr c, .chkMax
	jr nz, .clampMin
	ld a, [wBossArenaMinX]
	cp e
	jr c, .chkMax
	jr z, .chkMax
.clampMin:
	ld a, [wBossArenaMinX + 1]
	ld [hld], a
	ld a, [wBossArenaMinX]
	ld [hl], a
	ret
.chkMax:
	ld a, [wBossArenaMaxX]
	sub 16
	ld c, a
	ld a, [wBossArenaMaxX + 1]
	sbc 0
	ld b, a ; BC = maxX
	ld a, d
	cp b
	ret c
	jr nz, .clampMax
	ld a, e
	cp c
	ret c
	ret z
.clampMax:
	ld [hl], b
	dec hl
	ld [hl], c
	ret

; Draws 4 diagonal explosion bursts around (B+4, D-16) during boss death.
; Preserves BC, DE.
RenderBossExplosion:
	push bc
	push de
	ld de, ACT_TIMER
	call GetCurPtrPlusDE
	ld a, 75
	sub [hl]
.mod25:
	cp 25
	jr c, .radOk
	sub 25
	jr .mod25
.radOk:
	add a, 4
	pop de
	pop bc
	ld c, a ; C = radius (4..28)
	push bc
	push de

	; Center: cx = B + 4, cy = D - 16
	ld a, b
	add a, 4
	ld b, a
	ld a, d
	sub 16
	ld d, a

	push bc
	push de
	ld de, ACT_TIMER
	call GetCurPtrPlusDE
	ld a, [hl]
	pop de
	pop bc
	and 4
	ld l, SPR_TORCH_FLAME
	jr z, .gotTile
	ld l, SPR_CRYSTAL
.gotTile:
	ld e, 0
	; 1: (cx - r, cy - r)
	push bc
	push de
	ld a, b
	sub c
	ld b, a
	ld a, d
	sub c
	ld d, a
	ld a, l
	call PushOamSprite
	pop de
	pop bc
	; 2: (cx + r, cy - r)
	push bc
	push de
	ld a, b
	add a, c
	ld b, a
	ld a, d
	sub c
	ld d, a
	ld a, l
	call PushOamSprite
	pop de
	pop bc
	; 3: (cx - r, cy + r)
	push bc
	push de
	ld a, b
	sub c
	ld b, a
	ld a, d
	add a, c
	ld d, a
	ld a, l
	call PushOamSprite
	pop de
	pop bc
	; 4: (cx + r, cy + r)
	ld a, b
	add a, c
	ld b, a
	ld a, d
	add a, c
	ld d, a
	ld a, l
	call PushOamSprite

	pop de
	pop bc
	ret

; =============================================================================
; SpawnSwordBeamBanked: Fires friendly ENT_BEAM in Link's facing direction
; =============================================================================
SpawnSwordBeamBanked:
	; Enforce max 1 active friendly ENT_BEAM on screen (NES parity)
	ld hl, wActors
	ld b, MAX_ACTORS
.chkBeam:
	ld a, [hl]
	cp ENT_BEAM
	ret z
	ld de, ACTOR_STRIDE
	add hl, de
	dec b
	jr nz, .chkBeam

	ld a, [wLinkX]
	ld e, a
	ld a, [wLinkX + 1]
	ld d, a
	ld a, [wLinkGrounded]
	and a
	jr z, .standY
	ldh a, [hKeysHeld]
	bit B_PAD_DOWN, a
	jr z, .standY
	ld a, [wLinkY]
	sub 6
	jr .haveY
.standY:
	ld a, [wLinkY]
	sub 16
.haveY:
	ld b, a
	ld a, [wLinkFacing]
	ld c, a ; param = facing (0=right, 1=left)
	ld a, ENT_BEAM
	call AddActor
	ld a, h
	or l
	ret z
	; Give initial timer=36 & facing=c
	ld a, l
	add ACT_FACING
	ld l, a
	jr nc, .nc
	inc h
.nc:
	ld [hl], c
	dec hl
	ld [hl], 36 ; ACT_TIMER
	ld a, [wActiveBuffs]
	bit BUFF_FIRE, a
	ld a, SFX_FIRE
	jr nz, .beamSfxOk
	ld a, SFX_BEAM
.beamSfxOk:
	jp PlaySfx

; =============================================================================
; UpdateActors: AI, Combat, Pickups, Doors, NPCs
; =============================================================================
include "palace_hazards.inc"

UpdateActorsBanked:
	call RefreshSwordHitbox

	ld hl, wActors
	ld b, MAX_ACTORS
.loop:
	push bc
	push hl
	ld a, [hl]
	and a
	jp z, .next

	ld a, l
	ld [wCurActorPtr], a
	ld a, h
	ld [wCurActorPtr + 1], a

	; Decrement flash timer & increment anim frame
	ld de, ACT_FLASH
	add hl, de
	ld a, [hl]
	and a
	jr z, .noFlashDec
	dec [hl]
.noFlashDec:
	inc hl ; ACT_ANIM
	inc [hl]

	ld a, [wCurActorPtr]
	ld l, a
	ld a, [wCurActorPtr + 1]
	ld h, a
	ld a, [hl]

	ld b, a
	ld a, [wCrystalSeqState]
	and a
	jr z, .notCrySeqFreeze
	ld a, b
	cp ENT_CRYSTAL
	jp nz, .next ; Freeze other actors while Crystal Shrine sequence plays
.notCrySeqFreeze:
	ld a, b

	call IsPalaceBossA
	jr nc, .notBossPre
	ld b, a
	ld a, [wBossFightState]
	cp 2
	jp z, .doBossDeathSequence
	and a
	jr nz, .bossActiveOk
	ld a, [wBossHasArena]
	and a
	jr z, .bossActiveOk
	; Barba uses ACT_ANIM as its dive clock. Start the first rise
	; when the arena locks, independent of time spent outside.
	ld a, b
	cp ENT_BARBA
	jp nz, .next
	ld de, ACT_ANIM
	call GetCurPtrPlusDE
	ld [hl], 0
	jp .next
.bossActiveOk:
	ld a, b
.notBossPre:

	cp ENT_BOT
	jp z, .doBot
	cp ENT_STALFOS
	jp z, .doStalfos
	cp ENT_KNUCKLE_ORG
	jp z, .doKnuckle
	cp ENT_KNUCKLE_RED
	jp z, .doKnuckle
	cp ENT_KNUCKLE_BLU
	jp z, .doKnuckle
	cp ENT_HORSEHEAD
	jp z, .doHorsehead
	cp ENT_HELMETHEAD
	jp z, .doHelmethead
	cp ENT_REBONACK
	jp z, .doRebonack
	cp ENT_CAROCK
	jp z, .doCarock
	cp ENT_GOOMA
	jp z, .doGooma
	cp ENT_BARBA
	jp z, .doBarba
	cp ENT_FOKKA
	jp z, .doFokka
	cp ENT_WIZROBE
	jp z, .doWizrobe
	cp ENT_THUNDERBIRD
	jp z, .doThunderbird
	cp ENT_DARK_LINK
	jp z, .doDarkLink
	cp ENT_SWORD_MASTER
	jp z, .doNpc
	cp ENT_BUBBLE
	jp z, .doBubble
	cp ENT_BEAM
	jp z, .doBeam
	cp ENT_ENEMY_BOLT
	jp z, .doBolt
	cp ENT_LOCKED_DOOR
	jp z, .doDoor
	cp ENT_TOWN_WIZARD
	jp z, .doNpc
	cp ENT_TOWN_NPC
	jp z, .doNpc
	cp ENT_TORCH_FLAME
	jp z, .doTorchFlame
	cp ENT_DEATH_POOF
	jp z, .doDeathPoof
	cp ENT_LOWDER
	jp z, .doLowder
	cp ENT_WOSU
	jp z, .doWosu
	cp ENT_ACHE
	jp z, .doBattleEnemy
	cp ENT_BUBBLE_GEN
	jp z, .doBubbleGen
	cp ENT_ROCK_GEN
	jp z, .doRockGen
	cp ENT_MOBLIN_GEN
	jp z, .doMoblinGen
	cp ENT_ACHE_GEN
	jp z, .doAcheGen
	cp ENT_ORB_SHOOTER
	jr c, .regularActor
	call UpdatePalaceHazard
	jp .next
.regularActor:
	cp ENT_BAGOBAGO
	jr c, .chkOrigTail
	cp ENT_LIZALFOS + 1
	jp c, .doBattleEnemy
	jp .next
.chkOrigTail:
	cp ENT_HEART_CONT
	jp nc, .doPickup
	cp ENT_MOBLIN
	jp nc, .doBattleEnemy
	; Otherwise collectible item (Key/Jar/PBag/Fairy/Crystal/Candle)
	jp .doPickup

.doBubbleGen:
	call DecCurActorTimer
	call ReadCurActorTimer
	and a
	jp nz, .next
	ld de, ACT_TIMER
	call GetCurPtrPlusDE
	ld [hl], 110
	ld de, ACT_XLO
	call GetCurPtrPlusDE
	ld e, [hl]
	inc hl
	ld d, [hl]
	inc hl
	ld b, [hl]
	ld a, ENT_BUBBLE
	ld c, 0
	call AddActor
	ld a, h
	or l
	jp z, .next
	ld a, l
	add ACT_VY
	ld l, a
	jr nc, .bgNc
	inc h
.bgNc:
	ld [hl], -3
	jp .next

.doRockGen:
	call DecCurActorTimer
	call ReadCurActorTimer
	and a
	jp nz, .next
	ld de, ACT_TIMER
	call GetCurPtrPlusDE
	ld [hl], 90
	; Drop rock above Link's current horizontal band (clamped within room)
	ld a, [wLinkX]
	ld e, a
	ld a, [wLinkX + 1]
	ld d, a
	ld b, 16
	ld a, ENT_ENEMY_BOLT
	ld c, 6 ; Falling rock projectile
	call AddActor
	ld a, h
	or l
	jp z, .next
	ld a, l
	add ACT_TIMER
	ld l, a
	jr nc, .rgNc
	inc h
.rgNc:
	ld [hl], 90
	jp .next

.doMoblinGen:
	call DecCurActorTimer
	call ReadCurActorTimer
	and a
	jp nz, .next
	ld de, ACT_TIMER
	call GetCurPtrPlusDE
	ld [hl], 128 ; NES Bank 1 $9B33: AND #$7F (128-frame spawn cadence)
	call CountActiveBattleEnemiesA
	cp 4
	jp nc, .next
	ld de, ACT_PARAM
	call GetCurPtrPlusDE
	ld a, [hl]
	call PickOffscreenSpawnXForParamA
	push de
	call FindFloorYAtPixelDE
	pop de
	ld a, ENT_MOBLIN
	ld c, 3 ; Weak Orange Moblin (NES $22: 2 HP, 0 XP)
	call SpawnGenEnemyAtDE
	jp .next

.doAcheGen:
	call DecCurActorTimer
	call ReadCurActorTimer
	and a
	jp nz, .next
	ld de, ACT_TIMER
	call GetCurPtrPlusDE
	ld [hl], 128 ; NES Bank 1 $9B33: AND #$7F (128-frame spawn cadence)
	call CountActiveBattleEnemiesA
	cp 4
	jp nc, .next
	ld de, ACT_PARAM
	call GetCurPtrPlusDE
	ld a, [hl]
	call PickOffscreenSpawnXForParamA
	ld b, 48
	ld a, ENT_ACHE
	ld c, 0 ; Moby / Red Ache
	call SpawnGenEnemyAtDE
	jp .next

.doBattleEnemy:
	call UpdateBattleEnemyBanked
	ld de, ACT_TYPE
	call GetCurPtrPlusDE
	ld a, [hl]
	cp ENT_GELDARM
	jp nz, .combatEnemy
	ld de, ACT_STATE
	call GetCurPtrPlusDE
	ld a, [hl]
	and a
	jp nz, .next
	jp .combatEnemy

.doDeathPoof:
	ld de, ACT_STATE
	call GetCurPtrPlusDE
	ld a, [hl]
	and a
	jr nz, .doXpFloat
	ld de, ACT_TIMER
	call GetCurPtrPlusDE
	dec [hl]
	jp nz, .next
	; Poof finished: transition to floating XP number if XP > 0
	ld de, ACT_XSUB
	call GetCurPtrPlusDE
	ld a, [hli]
	or [hl]
	jr nz, .startXpFloat
	call KillCurActorSilent
	jp .next
.startXpFloat:
	ld de, ACT_STATE
	call GetCurPtrPlusDE
	ld [hl], 1
	ld de, ACT_TIMER
	call GetCurPtrPlusDE
	ld [hl], 28
	jp .next

.doXpFloat:
	ld de, ACT_TIMER
	call GetCurPtrPlusDE
	dec [hl]
	ld a, [hl]
	jr z, .xpFloatDone
	and 1
	jp nz, .next
	ld de, ACT_Y
	call GetCurPtrPlusDE
	dec [hl]
	jp .next
.xpFloatDone:
	ld de, ACT_XSUB
	call GetCurPtrPlusDE
	ld e, [hl]
	inc hl
	ld d, [hl]
	call AddXp
	call KillCurActorSilent
	jp .next

.doTorchFlame:
	ld de, ACT_ANIM
	call GetCurPtrPlusDE
	inc [hl]
	jp .next

.next:
	pop hl
	ld a, l
	add ACTOR_STRIDE
	ld l, a
	jr nc, .nc2
	inc h
.nc2:
	pop bc
	dec b
	jp nz, .loop
	ld a, [wSceneKind]
	cp SCENE_BATTLE
	jp z, UpdateBattleRespawnBanked
	cp SCENE_PALACE1
	ret nz
	jp UpdatePalaceWosuRespawnBanked

; --- Lowder AI (cave beetle) ---
.doLowder:
	call UpdateActorGravityFloor
	call ReadCurActorAnim
	and 1
	call z, StepActorFacingX_1px
	call ReadCurActorTimer
	and a
	jr nz, .ldDec
	call FaceActorTowardLink
	ld de, ACT_TIMER
	call GetCurPtrPlusDE
	ld [hl], 48
	jp .combatEnemy
.ldDec:
	call DecCurActorTimer
	jp .combatEnemy

; --- Bot AI (Zelda 2-style varied hops: Blue=erratic/short, Red=higher/aggressive) ---
.doBot:
	call UpdateActorGravityFloor
	ld de, ACT_VY
	call GetCurPtrPlusDE
	ld a, [hl]
	and a
	jp nz, .botAirborne
	; ACT_VY == 0: check if grounded (Y >= 128 or solid floor at feet) vs jump apex
	ld de, ACT_Y
	call GetCurPtrPlusDE
	ld a, [hl]
	cp 128
	jr nc, .botGrounded
	ld b, a
	ld de, ACT_XLO
	call GetCurPtrPlusDE
	ld a, [hli]
	add a, 8
	ld e, a
	ld a, [hl]
	adc 0
	ld d, a
	call GetCollisionAtPixel
	and a
	jp z, .botAirborne

.botGrounded:
	ld de, ACT_STATE
	call GetCurPtrPlusDE
	res 0, [hl] ; clear airborne flag
	ld a, [hl]
	bit 1, a
	jr z, .botChkTimer
	; Sliding/creeping toward Link on ground (every 4th frame)
	call ReadCurActorAnim
	and $03
	call z, StepActorFacingX_1px
.botChkTimer:
	call ReadCurActorTimer ; A = timer
	and a
	jr z, .botStartAction
	call DecCurActorTimer
	jp .combatEnemy

.botStartAction:
	; Pseudo-random byte in B from wOamStartIdx ^ rDIV ^ ACT_ANIM + ACT_XLO + wCurActorPtr
	ld de, ACT_ANIM
	call GetCurPtrPlusDE
	ld b, [hl]
	ld de, ACT_XLO
	call GetCurPtrPlusDE
	ld a, [hl]
	ld d, a ; save XLO
	ld a, [wOamStartIdx]
	rlca
	xor b
	add a, d
	ld b, a
	ld a, [wCurActorPtr]
	xor b
	ld b, a
	ldh a, [rDIV]
	xor b
	ld b, a ; B = rng byte

	; Check arena edges (bounce back into arena if near X=16 or wRoomWidthPx-40)
	inc hl ; ACT_XHI
	ld a, [hl]
	and a
	jr nz, .botChkRightEdge
	ld a, d
	cp 40
	jr nc, .botPickAction
	xor a ; face right
	jr .botForceJumpDir
.botChkRightEdge:
	ld a, [wRoomWidthPx]
	sub 40
	ld e, a
	ld a, [wRoomWidthPx + 1]
	sbc 0
	cp [hl]
	jr c, .botForceLeft
	jr nz, .botPickAction
	ld a, d
	cp e
	jr c, .botPickAction
.botForceLeft:
	ld a, 1 ; face left
.botForceJumpDir:
	ld de, ACT_FACING
	call GetCurPtrPlusDE
	ld [hl], a
	jr .botDoJump

.botPickAction:
	; ~1/3 of the time (B < 85): jump 50/50 left or right
	; ~2/3 of the time (B >= 85): move a little on the ground toward Link
	ld a, b
	cp 85
	jr nc, .botCreepTowardLink

	; 1/3: 50/50 left or right jump (bit 0 of B is independent of B < 85)
	and 1
	ld de, ACT_FACING
	call GetCurPtrPlusDE
	ld [hl], a
.botDoJump:
	ld de, ACT_PARAM
	call GetCurPtrPlusDE
	ld a, [hl]
	and a
	ld c, -2
	jr z, .botJumpVyOk
	ld c, -3
.botJumpVyOk:
	ld de, ACT_VY
	call GetCurPtrPlusDE
	ld [hl], c
	ld a, b
	and $0F
	add a, 24
	ld de, ACT_TIMER
	call GetCurPtrPlusDE
	ld [hl], a
	ld de, ACT_STATE
	call GetCurPtrPlusDE
	ld [hl], 1 ; airborne, not creeping
	jp .combatEnemy

.botCreepTowardLink:
	push bc
	call FaceActorTowardLink
	pop bc
	ld a, b
	and $0F
	add a, 20
	ld de, ACT_TIMER
	call GetCurPtrPlusDE
	ld [hl], a
	ld de, ACT_STATE
	call GetCurPtrPlusDE
	ld [hl], 2 ; creeping toward Link on ground
	jp .combatEnemy

.botAirborne:
	ld de, ACT_STATE
	call GetCurPtrPlusDE
	set 0, [hl]
	call StepActorFacingX_1px
	; Bounce off arena edges if hitting X=16 or X=ROOM_WIDTH_PX-24
	ld de, ACT_XLO
	call GetCurPtrPlusDE
	ld a, [hli]
	ld e, a
	ld a, [hl] ; XHI
	and a
	jr nz, .botAirChkR
	ld a, e
	cp 18
	jr nc, .botAirDone
	xor a ; face right
	jr .botAirSetF
.botAirChkR:
	ld a, [wRoomWidthPx]
	sub 26
	ld d, a
	ld a, [wRoomWidthPx + 1]
	sbc 0
	cp [hl]
	jr c, .botAirBounceL
	jr nz, .botAirDone
	ld a, e
	cp d
	jr c, .botAirDone
.botAirBounceL:
	ld a, 1 ; face left
.botAirSetF:
	ld de, ACT_FACING
	call GetCurPtrPlusDE
	ld [hl], a
.botAirDone:
	jp .combatEnemy

; --- Stalfos AI ---
.doStalfos:
	call UpdateActorGravityFloor
	call FaceActorTowardLink
	call ReadCurActorAnim
	and 1
	jr nz, .stNoWalk
	call MoveActorTowardLinkSlow
.stNoWalk:
	call ReadCurActorTimer
	and a
	jr nz, .stDec
	ld de, ACT_TIMER
	call GetCurPtrPlusDE
	ld [hl], 64
	; Randomize shield/hop
	ld de, ACT_VY
	call GetCurPtrPlusDE
	ld [hl], -3
	jp .combatEnemy
.stDec:
	call DecCurActorTimer
	jp .combatEnemy

; --- Wosu AI (rushes Link + occasional hop) ---
.doWosu:
	call UpdateActorGravityFloor
	call FaceActorTowardLink
	call StepActorFacingX_1px
	call ReadCurActorTimer
	and a
	jr nz, .wsDec
	ld de, ACT_TIMER
	call GetCurPtrPlusDE
	ld [hl], 72
	ld de, ACT_VY
	call GetCurPtrPlusDE
	ld [hl], -3
	jp .combatEnemy
.wsDec:
	call DecCurActorTimer
	jp .combatEnemy

; --- Iron Knuckle AI (Orange/Red/Blue with High/Low shield stance!) ---
.doKnuckle:
	call UpdateActorGravityFloor
	call FaceActorTowardLink
	call ReadCurActorAnim
	and 3
	cp 2
	call c, MoveActorTowardLinkSlow

	; Toggle high/low guard reactively (mirroring Link's crouch with ~16f delay)
	call ReadCurActorAnim
	and $0F
	jr nz, .knNoGuardSwap
	ld a, [wLinkState]
	cp LSTATE_CROUCH
	jr z, .knLowG
	cp LSTATE_CROUCH_STAB
	jr z, .knLowG
	xor a
	jr .knSetG
.knLowG:
	ld a, 1
.knSetG:
	ld de, ACT_STATE
	call GetCurPtrPlusDE
	ld [hl], a
.knNoGuardSwap:
	call ReadCurActorTimer
	and a
	jr nz, .knDec
	ld de, ACT_TIMER
	call GetCurPtrPlusDE
	ld [hl], 48

	; Only Blue Iron Knuckle shoots beams (Orange & Red are melee-only in NES Z2)
	ld de, ACT_TYPE
	call GetCurPtrPlusDE
	ld a, [hl]
	cp ENT_KNUCKLE_BLU
	jr nz, .combatEnemy
	call SpawnEnemyBoltFromActor
	jr .combatEnemy
.knDec:
	call DecCurActorTimer
.combatEnemy:
	call CheckSwordHitsActor
	call CheckEnemyHitsLink
	jp .next

; --- Palace 2 Boss: Helmethead (detaches floating heads at HP thresholds + leaps/shoots) ---
.doHelmethead:
	call UpdateActorGravityFloor
	call FaceActorTowardLink
	call ReadCurActorAnim
	and 1
	call z, MoveActorTowardLinkSlow
	; Detach floating head hazard at HP <= 32 and HP <= 16
	ld de, ACT_HP
	call GetCurPtrPlusDE
	ld a, [hl]
	cp 33
	jr nc, .hmTimer
	ld de, ACT_STATE
	call GetCurPtrPlusDE
	bit 0, [hl]
	jr nz, .hmChk2
	set 0, [hl]
	ld c, 5
	call SpawnEnemyBoltWithParam
	jr .hmTimer
.hmChk2:
	ld de, ACT_HP
	call GetCurPtrPlusDE
	ld a, [hl]
	cp 17
	jr nc, .hmTimer
	ld de, ACT_STATE
	call GetCurPtrPlusDE
	bit 1, [hl]
	jr nz, .hmTimer
	set 1, [hl]
	ld c, 5
	call SpawnEnemyBoltWithParam
.hmTimer:
	call ReadCurActorTimer
	and a
	jr nz, .hmDec
	ld de, ACT_TIMER
	call GetCurPtrPlusDE
	ld [hl], 52
	ld de, ACT_VY
	call GetCurPtrPlusDE
	ld [hl], -3
	ld c, 0
	call SpawnEnemyBoltWithParam
	jp .hhCombat
.hmDec:
	call DecCurActorTimer
	jp .hhCombat

; --- Palace 3 & 6 Boss: Rebonack (mounted Iron Horse charge -> dismounted knight duel) ---
.doRebonack:
	call UpdateActorGravityFloor
	ld de, ACT_HP
	call GetCurPtrPlusDE
	ld a, [hl]
	cp 16
	jr c, .rebDuel
	; Mounted charge phase: patrol back and forth across arena
	call StepActorFacingX_2px
	ld de, ACT_XLO
	call GetCurPtrPlusDE
	ld a, [hli]
	ld e, a
	ld d, [hl]
	ld a, d
	cp 1
	jr nz, .rebChkRight
	ld a, e
	cp 16
	jr nc, .rebChkRight
	ld de, ACT_FACING
	call GetCurPtrPlusDE
	ld [hl], 0 ; turn right
	jr .rebShoot
.rebChkRight:
	ld a, d
	cp 2
	jr c, .rebShoot
	ld a, e
	cp 32
	jr c, .rebShoot
	ld de, ACT_FACING
	call GetCurPtrPlusDE
	ld [hl], 1 ; turn left
.rebShoot:
	call ReadCurActorAnim
	and $3F
	jp nz, .hhCombat
	call FaceActorTowardLink
	ld c, 0
	call SpawnEnemyBoltWithParam
	jp .hhCombat
.rebDuel:
	call FaceActorTowardLink
	call ReadCurActorAnim
	and 1
	call z, MoveActorTowardLinkSlow
	call ReadCurActorTimer
	and a
	jr nz, .rebDec
	ld de, ACT_TIMER
	call GetCurPtrPlusDE
	ld [hl], 40
	ld de, ACT_VY
	call GetCurPtrPlusDE
	ld [hl], -3
	ld c, 0
	call SpawnEnemyBoltWithParam
	jp .hhCombat
.rebDec:
	call DecCurActorTimer
	jp .hhCombat

; --- Palace 4 Boss: Carock (teleports in arena & shoots bolts; damaged ONLY by REFLECT!) ---
.doCarock:
	call ReadCurActorTimer
	and a
	jr nz, .carDec
	ld de, ACT_TIMER
	call GetCurPtrPlusDE
	ld [hl], 60
	; Teleport within arena [288..520] away from Link
	ld a, [wLinkX]
	xor $70
	and $7F
	add a, 32
	ld e, a
	ld a, [wLinkX + 1]
	cp 1
	ld d, 1
	jr nz, .carPosOk
	ld a, [wLinkX]
	cp 128
	jr nc, .carPosOk
	ld d, 1
	ld a, e
	add a, 128
	ld e, a
	jr nc, .carPosOk
	inc d
.carPosOk:
	push de
	ld de, ACT_XLO
	call GetCurPtrPlusDE
	pop de
	ld [hl], e
	inc hl
	ld [hl], d
	call FaceActorTowardLink ; aim from the new position
	ld c, 0
	call SpawnEnemyBoltWithParam
	jp .hhCombat
.carDec:
	call DecCurActorTimer
	jp .hhCombat

; --- Palace 5 Boss: Gooma (advances & swings flail/axe bolts) ---
.doGooma:
	call UpdateActorGravityFloor
	call FaceActorTowardLink
	call ReadCurActorAnim
	and 1
	call z, MoveActorTowardLinkSlow
	call ReadCurActorTimer
	and a
	jr nz, .gooDec
	ld de, ACT_TIMER
	call GetCurPtrPlusDE
	ld [hl], 44
	ld c, 1
	call SpawnEnemyBoltWithParam
	jp .hhCombat
.gooDec:
	call DecCurActorTimer
	jp .hhCombat

; --- Palace 6 Boss: Barba (submerges into lava & emerges at new X to breathe fireballs) ---
.doBarba:
	; One pixel per update. Each half-cycle must cover the 44px rise
	; or descent before holding at the top or under the lava.
	call ReadCurActorAnim
	and $7F
	ld b, a
	ld de, ACT_Y
	call GetCurPtrPlusDE
	ld a, [hl]
	bit 6, b
	jr nz, .barbaDown
	cp 85
	jr c, .barbaTimer
	dec [hl]
	jr .barbaTimer
.barbaDown:
	cp 128
	jr nc, .barbaSubmerged
	inc [hl]
	ld a, [hl]
	cp 128
	jr c, .barbaTimer
.barbaSubmerged:
	; Relocate once per dive. All three pits are on page 1.
	ld a, b
	cp 112
	jp nz, .next
	ld de, ACT_XLO
	call GetCurPtrPlusDE
	ld a, [hl]
	cp LOW(304)
	jr z, .barbaMiddle
	cp LOW(384)
	ld a, LOW(464)
	jr z, .barbaSetX
	ld a, LOW(304)
	jr .barbaSetX
.barbaMiddle:
	ld a, LOW(384)
.barbaSetX:
	ld [hli], a
	ld [hl], HIGH(304)
	jp .next
.barbaTimer:
	call FaceActorTowardLink
	call ReadCurActorTimer
	and a
	jr nz, .barbaDec
	ld de, ACT_TIMER
	call GetCurPtrPlusDE
	ld [hl], 40
	ld c, 5
	call SpawnEnemyBoltWithParam
	jp .hhCombat
.barbaDec:
	call DecCurActorTimer
	jp .hhCombat

; --- Great Palace: Fokka (high-jumping bird knight throwing beams) ---
.doFokka:
	call UpdateActorGravityFloor
	call FaceActorTowardLink
	call StepActorFacingX_1px
	call ReadCurActorTimer
	and a
	jr nz, .fokDec
	ld de, ACT_TIMER
	call GetCurPtrPlusDE
	ld [hl], 50
	ld de, ACT_VY
	call GetCurPtrPlusDE
	ld [hl], -4
	ld c, 1
	call SpawnEnemyBoltWithParam
	jp .hhCombat
.fokDec:
	call DecCurActorTimer
	jp .hhCombat

; --- Great Palace: Wizrobe (teleports & fires magic bolts) ---
.doWizrobe:
	call FaceActorTowardLink
	call ReadCurActorTimer
	and a
	jr nz, .wizDec
	ld de, ACT_TIMER
	call GetCurPtrPlusDE
	ld [hl], 56
	ld de, ACT_XLO
	call GetCurPtrPlusDE
	ld a, [hl]
	xor $50
	ld [hl], a
	ld c, 0
	call SpawnEnemyBoltWithParam
	jp .hhCombat
.wizDec:
	call DecCurActorTimer
	jp .hhCombat

; --- Great Palace Boss 1: Thunderbird (hovering fireball boss; needs THUNDER) ---
.doThunderbird:
	call FaceActorTowardLink
	call ReadCurActorAnim
	ld b, a
	ld de, ACT_Y
	call GetCurPtrPlusDE
	bit 4, b
	jr nz, .tbDown
	ld a, [hl]
	cp 64
	jr c, .tbX
	dec [hl]
	jr .tbX
.tbDown:
	ld a, [hl]
	cp 100
	jr nc, .tbX
	inc [hl]
.tbX:
	ld a, b
	and 1
	call z, MoveActorTowardLinkSlow
	call ReadCurActorTimer
	and a
	jr nz, .tbDec
	ld de, ACT_TIMER
	call GetCurPtrPlusDE
	ld [hl], 36
	ld c, 5
	call SpawnEnemyBoltWithParam
	jp .hhCombat
.tbDec:
	call DecCurActorTimer
	jp .hhCombat

; --- Great Palace Final Boss: Dark Link (true sword-duel AI) ---
.doDarkLink:
	call UpdateActorGravityFloor
	call FaceActorTowardLink
	call ReadCurActorAnim
	and 1
	call z, StepActorFacingX_1px
	call ReadCurActorTimer
	and a
	jr nz, .dlDec
	ld de, ACT_TIMER
	call GetCurPtrPlusDE
	ld [hl], 24
	; Jump reactively when Link crouches/stabs, else lunge forward
	ld a, [wLinkState]
	cp LSTATE_CROUCH_STAB
	jr nz, .dlLunge
	ld de, ACT_VY
	call GetCurPtrPlusDE
	ld [hl], -4
	jp .hhCombat
.dlLunge:
	call StepActorFacingX_2px
	jp .hhCombat
.dlDec:
	call DecCurActorTimer
	jp .hhCombat

; --- Horsehead Boss (16x48 + mace, head-only weakspot, sweeps mace!) ---
.doHorsehead:
	call UpdateActorGravityFloor
	ld de, ACT_STATE
	call GetCurPtrPlusDE
	ld a, [hl]
	and a
	jr nz, .hhSkipWalk
	call FaceActorTowardLink
	call ReadCurActorAnim
	and 1
	call z, MoveActorTowardLinkSlow
.hhSkipWalk:
	call ReadCurActorTimer
	and a
	jr nz, .hhDec

	ld de, ACT_STATE
	call GetCurPtrPlusDE
	ld a, [hl]
	and a
	jr nz, .hhNotWalkState
	; Idle/Walk -> Windup
	ld [hl], 1
	ld de, ACT_TIMER
	call GetCurPtrPlusDE
	ld [hl], 16
	jr .hhCombat
.hhNotWalkState:
	cp 1
	jr nz, .hhFromThrust
	; Windup -> Mace Thrust (with small hop)
	ld [hl], 2
	ld de, ACT_TIMER
	call GetCurPtrPlusDE
	ld [hl], 18
	ld de, ACT_VY
	call GetCurPtrPlusDE
	ld [hl], -2
	jr .hhCombat
.hhFromThrust:
	; Thrust -> Walk
	ld [hl], 0
	ld de, ACT_TIMER
	call GetCurPtrPlusDE
	ld [hl], 50
	jr .hhCombat
.hhDec:
	call DecCurActorTimer
.hhCombat:
	call ClampBossToArena
	call CheckSwordHitsActor
	call CheckEnemyHitsLink
	ld de, ACT_STATE
	call GetCurPtrPlusDE
	ld a, [hl]
	cp 2
	call z, CheckHorseheadMaceHitsLink
	jp .next

.doBossDeathSequence:
	ld de, ACT_TIMER
	call GetCurPtrPlusDE
	dec [hl]
	ld a, [hl]
	and a
	jr z, .bossDeathDone
	cp 60
	jr z, .playExp
	cp 45
	jr z, .playExp
	cp 30
	jr z, .playExp
	cp 15
	jr nz, .waitExp
.playExp:
	ld a, SFX_EXPLODE
	call PlaySfx
.waitExp:
	jp .next

.bossDeathDone:
	ld de, ACT_TYPE
	call GetCurPtrPlusDE
	ld a, [hl]
	push af
	ld de, 50
	cp ENT_HORSEHEAD
	jr z, .xpOk
	ld de, 200
	cp ENT_HELMETHEAD
	jr z, .xpOk
	ld de, 300
	cp ENT_REBONACK
	jr z, .xpOk
	cp ENT_CAROCK
	jr z, .xpOk
	ld de, 500
	cp ENT_GOOMA
	jr z, .xpOk
	ld de, 700
	cp ENT_BARBA
	jr z, .xpOk
	ld de, 1000
	cp ENT_THUNDERBIRD
	jr z, .xpOk
	ld de, 0 ; ENT_DARK_LINK
.xpOk:
	ld a, d
	or e
	call nz, AddXp
	ld a, SFX_DROP
	call PlaySfx
	ld a, [wCurPalace]
	cp 6
	ld a, MUSIC_GREAT_PALACE
	jr z, .resMus
	ld a, MUSIC_PALACE
.resMus:
	call PlayMusic
	xor a
	ld [wBossFightState], a
	ld [wBossHasArena], a
	pop af
	cp ENT_THUNDERBIRD
	jr z, .clearBossActor
	cp ENT_REBONACK
	jr nz, .notP6Mini
	ld a, [wCurPalace]
	cp 5
	jr nz, .notP6Mini
	ld a, [wCurrentRoom]
	cp 22
	jr nz, .clearBossActor
	ld a, ENT_REBONACK
.notP6Mini:
	cp ENT_DARK_LINK
	ld b, ENT_CRYSTAL
	jr z, .setDropType
	ld b, ENT_KEY
	jr .setDropType
.clearBossActor:
	ld b, ENT_NONE
.setDropType:
	; The ending pickup must not inherit the dying boss state ($80).
	ld de, ACT_STATE
	call GetCurPtrPlusDE
	ld [hl], 0
	ld de, ACT_TYPE
	call GetCurPtrPlusDE
	ld [hl], b
	ld de, ACT_FLASH
	call GetCurPtrPlusDE
	ld [hl], 0
	ld a, b
	cp ENT_KEY
	jp nz, .next
	ld de, ACT_Y
	call GetCurPtrPlusDE
	ld a, [hl]
	sub 12
	ld [hl], a
	ld de, ACT_VY
	call GetCurPtrPlusDE
	ld [hl], -3
	jp .next

; --- Bubble (invincible bouncing orb) ---
.doBubble:
	ld de, ACT_VX
	call GetCurPtrPlusDE
	ld a, [hl]
	and a
	jr nz, .bubMove
	ld [hl], 1
	inc hl
	ld [hl], 1
.bubMove:
	; Move X by VX
	ld de, ACT_VX
	call GetCurPtrPlusDE
	ld b, [hl]
	call AddSignedBToActorX
	; Bounce off walls/bounds (keep X in 48..960)
	ld de, ACT_XHI
	call GetCurPtrPlusDE
	ld a, [hld] ; A = XHI, HL -> XLO
	and a
	jr z, .chkBubMin
	cp 3
	jr c, .bubY
	jr nz, .bubFlipX ; XHI >= 4
	ld a, [hl] ; XLO
	cp $C0
	jr c, .bubY
	jr .bubFlipX
.chkBubMin:
	ld a, [hl] ; XLO
	cp 48
	jr nc, .bubY
.bubFlipX:
	ld de, ACT_VX
	call GetCurPtrPlusDE
	ld a, [hl]
	cpl
	inc a
	ld [hl], a
.bubY:
	ld de, ACT_VY
	call GetCurPtrPlusDE
	ld b, [hl]
	ld de, ACT_Y
	call GetCurPtrPlusDE
	ld a, [hl]
	add a, b
	cp 32
	jr c, .bubFlipY
	cp 120
	jr nc, .bubFlipY
	ld [hl], a
	jr .bubHit
.bubFlipY:
	ld de, ACT_VY
	call GetCurPtrPlusDE
	ld a, [hl]
	cpl
	inc a
	ld [hl], a
.bubHit:
	call CheckEnemyHitsLink
	jp .next

; --- Friendly Sword Beam ---
.doBeam:
	; Move 4px/frame in facing direction without room-edge clamping
	call ReadCurActorFacing
	ld c, 4
	and a
	jr z, .beamDirOk
	ld c, -4
.beamDirOk:
	ld de, ACT_XLO
	call GetCurPtrPlusDE
	ld a, [hl]
	add a, c
	ld e, a
	inc hl
	ld a, [hl]
	bit 7, c
	jr nz, .beamSubHi
	adc 0
	jr .beamStoreX
.beamSubHi:
	adc $FF
.beamStoreX:
	ld d, a
	ld [hld], a
	ld [hl], e
	; Despawn immediately once completely off-screen (ScreenX <= -8 or >= 160)
	ld a, [wCamX]
	ld c, a
	ld a, [wCamX + 1]
	ld b, a
	ld a, e
	sub c
	ld c, a
	ld a, d
	sbc b
	jr z, .beamChkRight
	inc a
	jr nz, .killBeam
	ld a, c
	cp -7
	jr c, .killBeam
	jr .beamWallChk
.beamChkRight:
	ld a, c
	cp SCREEN_WIDTH_PX
	jr nc, .killBeam
.beamWallChk:
	; Destroy beam if it hits a solid wall (skip if X < 0 while sliding off left edge)
	bit 7, d
	jr nz, .beamTick
	inc hl
	inc hl
	ld b, [hl] ; ACT_Y
	call GetCollisionAtPixel
	cp COLL_SOLID
	jr z, .killBeam
.beamTick:
	call DecCurActorTimer
	call ReadCurActorTimer
	and a
	jr nz, .beamLive
.killBeam:
	call KillCurActorSilent
	jp .next
.beamLive:
	call CheckBeamHitsEnemies
	jp .next

; --- Enemy Bolt Projectile ---
.doBolt:
	ld de, ACT_PARAM
	call GetCurPtrPlusDE
	ld a, [hl]
	cp 6 ; Falling rock (vertical)
	jr nz, .boltHoriz
	call DecCurActorTimer
	call ReadCurActorTimer
	and a
	jr z, .boltKill
	ld de, ACT_Y
	call GetCurPtrPlusDE
	ld a, [hl]
	add 2
	cp 144
	jr nc, .boltKill
	ld [hl], a
	jr .boltLive
.boltKill:
	call KillCurActorSilent
	jp .next
.boltHoriz:
	call StepActorFacingX_2px
	call DecCurActorTimer
	call ReadCurActorTimer
	and a
	jr nz, .boltCheckReturn
	call KillCurActorSilent
	jp .next
.boltCheckReturn:
	cp 22
	jr nz, .boltLive
	ld de, ACT_PARAM
	call GetCurPtrPlusDE
	ld a, [hl]
	cp 4 ; Goriya Boomerang reverses mid-flight!
	jr nz, .boltLive
	ld de, ACT_FACING
	call GetCurPtrPlusDE
	ld a, [hl]
	xor 1
	ld [hl], a
.boltLive:
	call CheckBoltHitsLinkShieldOrBody
	jp .next

; --- Locked Door ---
.doDoor:
	; Fairy form flies straight through locked door keyholes!
	ld a, [wActiveBuffs]
	bit BUFF_FAIRY, a
	jp nz, .next
	; If Link overlaps door X (+-14px), push Link back unless wKeys > 0
	call CheckPlayerTouchesActor16
	jp nc, .next
	ld a, [wKeyItems]
	bit KEYITEM_MAGIC_KEY, a
	jr nz, .unlockDoorFree
	ld a, [wKeys]
	and a
	jr z, .pushLinkLeft
	dec a
	ld [wKeys], a
.unlockDoorFree:
	ld a, SFX_KEY_UNLOCK
	call PlaySfx
	; Read the same world X used at spawn, after audio has finished.
	ld de, ACT_XLO
	call GetCurPtrPlusDE
	ld a, [hli]
	ld d, [hl]
	ld e, a
	call GetPalaceDoorFlagHL
	ld a, [hl]
	or b
	ld [hl], a
	ld a, 1
	ld [wHudDirty], a
	call KillCurActorSilent
	jp .next
.pushLinkLeft:
	; Push Link back toward whichever side he approached the locked door from
	ld de, ACT_XLO
	call GetCurPtrPlusDE
	ld a, [hli]
	ld c, a
	ld b, [hl] ; BC = door X
	ld a, [wLinkX + 1]
	cp b
	jr c, .pushL
	jr nz, .pushR
	ld a, [wLinkX]
	cp c
	jr nc, .pushR
.pushL:
	ld a, c
	sub 14
	ld e, a
	ld a, b
	sbc 0
	ld d, a
	jr c, .noUnderflowDoor
	jr .applyDoorPush
.pushR:
	ld a, c
	add 18
	ld e, a
	ld a, b
	adc 0
	ld d, a
.applyDoorPush:
	ld a, e
	ld [wLinkX], a
	ld a, d
	ld [wLinkX + 1], a
	xor a
	ld [wLinkVelXLo], a
	ld [wLinkVelXHi], a
.noUnderflowDoor:
	jp .next

; --- Town NPC / Wizard / Sword Master ---
.doNpc:
	call UpdateActorGravityFloor
	ld a, [wSceneKind]
	cp SCENE_TOWN
	jr nz, .townTalk
	call IsCurNpcDoorOpener
	jr nz, .townTalk
	call HandleRauruDoorLadyBanked
	and a
	jp nz, .next

.townTalk:
	; Clear walking flag when Link is nearby; skip input if door transition or dialog already queued
	ld de, ACT_STATE
	call GetCurPtrPlusDE
	res 0, [hl]
	ld a, [wPendingRoomChange]
	and a
	jp nz, .next
	ld a, [wRauruHealState]
	and a
	jp nz, .next
	ld a, [wDialogReq]
	ld b, a
	ld a, [wDialogReq + 1]
	or b
	jp nz, .next
	call CheckPlayerTouchesActor24
	jr c, .nearNpc
	ld a, [wCurrentTown]
	cp 10
	jp c, .townPatrol
	jp .next
.nearNpc:
	call .faceLinkPeriodic
	ldh a, [hKeysPressed]
	bit B_PAD_UP, a
	jr nz, .talkNow
	bit B_PAD_B, a
	jp z, .next
.talkNow:
	call FaceActorTowardLink
	ld de, ACT_TYPE
	call GetCurPtrPlusDE
	ld a, [hl]
	cp ENT_TOWN_WIZARD
	jp z, .teachSpell
	cp ENT_SWORD_MASTER
	jp z, .teachSwordTech

	; Unified ENT_TOWN_NPC lookup in TownNpcSpecTable (5 bytes: msgNorm, msgAlt, behFlags, style, doorCol)
	call GetTownNpcSpec
	ld b, [hl] ; B = msgNorm
	inc hl
	ld c, [hl] ; C = msgAlt ($FF=none)
	inc hl
	ld a, [hl] ; behFlags
	and $0F
	jp z, .npcMsgB       ; 0: Normal / static clue
	cp 1
	jr z, .npcDoorHealer ; 1: Life Healer
	cp 2
	jr z, .npcDoorHealer ; 2: Magic Healer
	cp 3
	jr z, .npcTalk4x     ; 3: Persistent 4x talk (Saria ZZZ / Nabooru ceiling)
	cp 4
	jr z, .npcQuestDoor  ; 4: Quest Door-Opener
	cp 5
	jp z, .npcRiverGuard ; 5: Saria River Guard
	cp 6
	jp z, .npcBagu       ; 6: Bagu
	cp 7
	jp z, .npcMidoError  ; 7: Mido Error clue
	cp 8
	jp z, .npcRutoError  ; 8: Ruto Error
	cp 9
	jp z, .npcSariaMir   ; 9: Saria Mirror table spot
	; 10: Nabooru Water fountain spot
	ld a, [wKeyItems + 1]
	bit KEYITEM_HI_WATER, a
	jp nz, .npcMsgB
	set KEYITEM_HI_WATER, a
	ld [wKeyItems + 1], a
	ld a, SFX_LEVELUP
	call PlaySfx
	jp .npcMsgB

.npcDoorHealer:
	push bc
	ld de, ACT_SPAWN
	call GetCurPtrPlusDE
	ld a, [hl]
	cp 5
	jr nz, .healNpcDlg
	ld [hl], 6 ; Reopen door & step back inside after dialog
.healNpcDlg:
	pop bc
	jp .npcMsgB

.npcTalk4x:
	ld a, [wCurrentTown]
	cp 2
	jr nz, .talk4xNabooru
	ld a, [wTownTalkMask]
	and $07
	cp 3
	jp nc, .npcMsgC
	ld hl, wTownTalkMask
	inc [hl]
	jp .npcMsgB
.talk4xNabooru:
	ld a, [wTownTalkMask]
	swap a
	and $07
	cp 3
	jr nc, .npcMsgC
	ld a, [wTownTalkMask]
	add a, $10
	ld [wTownTalkMask], a
	jr .npcMsgB

.npcQuestDoor:
	push bc
	ld de, ACT_SPAWN
	call GetCurPtrPlusDE
	ld a, [hl]
	cp 5
	jr nz, .questChkCond
	ld [hl], 6
.questChkCond:
	call IsQuestDoorConditionMet
	pop bc
	jr nc, .npcMsgB
	ld a, c
	cp $FF
	jr z, .npcMsgB
	jr .npcMsgC

.npcRiverGuard:
	ld a, [wKeyItems + 1]
	bit KEYITEM_HI_LETTER, a
	jr z, .npcMsgB
	ld a, [wTownFlags]
	bit 2, a
	jr nz, .npcMsgC
	set 2, a
	ld [wTownFlags], a
	push bc
	ld a, SFX_LEVELUP
	call PlaySfx
	pop bc
	jr .npcMsgC

.npcBagu:
	ld a, [wKeyItems + 1]
	bit KEYITEM_HI_LETTER, a
	jr nz, .npcMsgB
	set KEYITEM_HI_LETTER, a
	ld [wKeyItems + 1], a
	push bc
	ld a, SFX_LEVELUP
	call PlaySfx
	pop bc
	jr .npcMsgB

.npcMidoError:
	ld a, [wTownFlags]
	set 3, a ; Told about Error of Ruto
	ld [wTownFlags], a
	jr .npcMsgB

.npcRutoError:
	ld a, [wTownFlags]
	bit 3, a
	jr z, .npcMsgB
	jr .npcMsgC

.npcSariaMir:
	ld a, [wKeyItems]
	bit KEYITEM_MIRROR, a
	jr nz, .npcMsgB
	set KEYITEM_MIRROR, a
	ld [wKeyItems], a
	push bc
	ld a, SFX_LEVELUP
	call PlaySfx
	pop bc
.npcMsgB:
	ld a, b
	jr .triggerNpcA
.npcMsgC:
	ld a, c
.triggerNpcA:
	call TriggerNesMsgA
	jp .next

.townPatrol:
	ld de, ACT_TYPE
	call GetCurPtrPlusDE
	ld a, [hl]
	cp ENT_TOWN_NPC
	jr nz, .faceLinkIdle
	call GetTownNpcSpec
	inc hl
	inc hl
	ld a, [hli] ; behFlags
	ld b, a
	ld a, [hl]  ; visualStyle
	cp $FF
	jp z, .next ; Invisible clue spot does not patrol or face
	ld a, b
	and $0F
	cp 1
	jp z, .next
	cp 2
	jp z, .next
	cp 4
	jp z, .next
	bit 7, b ; Patrol flag?
	jr z, .faceLinkIdle
	ld de, ACT_STATE
	call GetCurPtrPlusDE
	set 0, [hl]
	call ReadCurActorAnim
	and 1
	jp nz, .next
	ld de, ACT_TIMER
	call GetCurPtrPlusDE
	inc [hl]
	ld a, [hl]
	and $3F
	jr nz, .stepStreetNpc
	ld de, ACT_FACING
	call GetCurPtrPlusDE
	ld a, [hl]
	xor 1
	ld [hl], a
.stepStreetNpc:
	call StepActorFacingX_1px
	jp .next
.faceLinkIdle:
	call .faceLinkPeriodic
	jp .next

; Check every ~0.5s (30 frames) whether to reverse direction toward Link.
.faceLinkPeriodic:
	ld de, ACT_TIMER
	call GetCurPtrPlusDE
	ld a, [hl]
	and a
	jr z, .resetFaceTimer
	dec [hl]
	ret nz
.resetFaceTimer:
	ld [hl], 30
	jp FaceActorTowardLink

.teachSwordTech:
	ld de, ACT_PARAM
	call GetCurPtrPlusDE
	ld a, [hl]
	and a
	jr nz, .teachUpthrust
	ld a, [wHasDownthrust]
	and a
	jr z, .learnDownthrust
	ld a, 16 ; WH[16]: "I CANNOT HELP YOU ANYMORE. GO NOW."
	jr .techDlgNoSfx
.learnDownthrust:
	ld a, 1
	ld [wHasDownthrust], a
	ld a, 47 ; WH[47]: "WHEN YOU JUMP PRESS DOWNWARD TO STAB."
	jr .techDlg
.teachUpthrust:
	ld a, [wHasUpthrust]
	and a
	jr z, .learnUpthrust
	ld a, 52 + 19 ; EH[19]: "YOU KNOW ALL I CAN TEACH YOU. GO."
	jr .techDlgNoSfx
.learnUpthrust:
	ld a, 1
	ld [wHasUpthrust], a
	ld a, 52 + 30 ; EH[30]: "WHEN YOU JUMP PRESS UP TO STAB."
.techDlg:
	push af
	ld a, SFX_LEVELUP
	call PlaySfx
	pop af
.techDlgNoSfx:
	call TriggerNesMsgA
	jp .next

.teachSpell:
	; Check if this town's Wise Man already taught his spell (0..7)
	ld a, [wCurrentTown]
	and 7
	ld c, a
	call BitMaskA ; 1<<0..1<<7 = SHIELD..THUNDER
	ld b, a
	ld a, [wSpellsUnlocked]
	and b
	jr z, .doLearnSpell
	ld a, c
	cp 4
	ld a, 16 ; WH done
	jr c, .wizDlg
	ld a, 52 + 19 ; EH done
.wizDlg:
	call TriggerNesMsgA
	jp .next
.doLearnSpell:
	; Check Magic Container requirement: wMaxMp >= (town + 1) * 16
	ld a, c
	inc a
	swap a ; (town + 1) * 16
	ld d, a
	ld a, [wMaxMp]
	cp d
	jr nc, .grantSpellNow
	ld a, c
	cp 7
	ld a, 52 + 17 ; EH[17]: "COME BACK WHEN YOU ARE READY."
	jr nz, .wizDlg
	ld a, 52 + 43 ; EH[43]: "THE TOWN IS DEAD. LOOK EAST IN WOODS."
	jr .wizDlg
.grantSpellNow:
	; One Old Man per Town, One Spell per Old Man!
	ld a, [wSpellsUnlocked]
	or b
	ld [wSpellsUnlocked], a
	call ApplyFullRestore
	ld a, 2 ; Open spells menu with fanfare after dialog closes
	ld [wDialogFlags], a
	ld d, 0
	ld e, c
	ld hl, .townWizardLearnMsgIds
	add hl, de
	ld a, [hl]
	call TriggerNesMsgA
	jp .next

.townWizardLearnMsgIds:
	db 15, 24, 35, 46, 52 + 18, 52 + 29, 52 + 41, 52 + 44

; --- Collectible Pickups (Key, Jar, P-Bag, Fairy, Crystal, Candle, Hammer) ---
.doPickup:
	; Apply gravity to dropped pickups (except Fairy which floats)
	ld de, ACT_TYPE
	call GetCurPtrPlusDE
	ld a, [hl]
	cp ENT_FAIRY
	jr z, .fairyFloat
	cp ENT_CRYSTAL
	jp z, .doCrystal
	call UpdateActorGravityFloor
	jr .chkPickTouch
.fairyFloat:
	call ReadCurActorAnim
	ld b, a
	and 7
	jr nz, .chkPickTouch
	ld de, ACT_Y
	call GetCurPtrPlusDE
	ld a, [hl]
	cp 88
	jr c, .fairyDown
	bit 4, b
	jr nz, .fairyUp
.fairyDown:
	inc [hl]
	jr .chkPickTouch
.fairyUp:
	dec [hl]
.chkPickTouch:
	call CheckPlayerTouchesActor16
	jp nc, .next

	ld de, ACT_TYPE
	call GetCurPtrPlusDE
	ld a, [hl]
	cp ENT_KEY
	jr z, .pickKey
	cp ENT_RED_JAR
	jr z, .pickJar
	cp ENT_PBAG
	jr z, .pickPbag
	cp ENT_FAIRY
	jr z, .pickFairy
	cp ENT_CANDLE
	jp z, .pickCandle
	cp ENT_HAMMER
	jp z, .pickHammer
	cp ENT_HEART_CONT
	jp z, .pickHeartCont
	cp ENT_MAGIC_CONT
	jp z, .pickMagicCont
	cp ENT_1UP_DOLL
	jp z, .pickDoll
	cp ENT_BLUE_JAR
	jp z, .pickBlueJar
	cp ENT_KEY_ITEM
	jp z, .pickKeyItem
	call KillCurActorSilent
	jp .next

.pickKey:
	ld a, [wKeys]
	inc a
	ld [wKeys], a
	call GetPalaceItemFlagHL
	ld a, [hl]
	or b
	ld [hl], a
	ld a, SFX_PICKUP
	call PlaySfx
	ld a, 1
	ld [wHudDirty], a
	call KillCurActorSilent
	jp .next

.pickJar:
	; NES Red Magic Jar restores full MP!
	ld a, [wMaxMp]
	ld [wMp], a
	ld a, SFX_PICKUP
	call PlaySfx
	ld a, 1
	ld [wHudDirty], a
	call KillCurActorSilent
	jp .next

.pickPbag:
	call ResolvePbagBanked
	call SetupXpPopupOnly
	ld a, SFX_PICKUP
	call PlaySfx
	jp .next

.pickFairy:
	; Touching a Fairy restores Link's health to full!
	ld a, [wMaxHp]
	ld [wHp], a
	ld a, SFX_PICKUP
	call PlaySfx
	ld a, 1
	ld [wHudDirty], a
	call KillCurActorSilent
	jp .next

.pickCandle:
	ld a, 1
	ld [wHasCandle], a
	ld a, SFX_LEVELUP
	call PlaySfx
	ld hl, MsgGotCandle
	call TriggerDialogWorld
	call KillCurActorSilent
	jp .next

.pickHammer:
	ld a, 1
	ld [wHasHammer], a
	ld a, SFX_LEVELUP
	call PlaySfx
	ld hl, MsgGotHammer
	call TriggerDialogWorld
	call KillCurActorSilent
	jp .next

.pickHeartCont:
	ld de, ACT_PARAM
	call GetCurPtrPlusDE
	ld a, [hl]
	and 3
	call BitMaskA
	ld b, a
	ld a, [wContainersFound]
	or b
	ld [wContainersFound], a
	ld a, [wMaxHp]
	add 16
	cp 129
	jr c, .hcMaxOk
	ld a, 128
.hcMaxOk:
	ld [wMaxHp], a
	ld [wHp], a
	ld a, 1
	ld [wHudDirty], a
	ld a, SFX_LEVELUP
	call PlaySfx
	ld hl, MsgGotHeartCont
	call TriggerDialogWorld
	call KillCurActorSilent
	jp .next

.pickMagicCont:
	ld de, ACT_PARAM
	call GetCurPtrPlusDE
	ld a, [hl]
	and 3
	add 4
	call BitMaskA
	ld b, a
	ld a, [wContainersFound]
	or b
	ld [wContainersFound], a
	ld a, [wMaxMp]
	add 16
	cp 129
	jr c, .mcMaxOk
	ld a, 128
.mcMaxOk:
	ld [wMaxMp], a
	ld [wMp], a
	ld a, 1
	ld [wHudDirty], a
	ld a, SFX_LEVELUP
	call PlaySfx
	ld hl, MsgGotMagicCont
	call TriggerDialogWorld
	call KillCurActorSilent
	jp .next

.pickDoll:
	ld de, ACT_PARAM
	call GetCurPtrPlusDE
	ld a, [hl]
	and 7
	call BitMaskA
	ld b, a
	ld a, [wDollsFound]
	or b
	ld [wDollsFound], a
	ld a, [wLives]
	cp 9
	jr nc, .dollMax
	inc a
	ld [wLives], a
.dollMax:
	ld a, 1
	ld [wHudDirty], a
	ld a, SFX_LEVELUP
	call PlaySfx
	ld hl, MsgGotDoll
	call TriggerDialogWorld
	call KillCurActorSilent
	jp .next

.pickBlueJar:
	; NES Blue Magic Jar restores 1 block (16 MP)
	ld a, [wMp]
	add 16
	ld b, a
	ld a, [wMaxMp]
	cp b
	jr nc, .bjOk
	ld b, a
.bjOk:
	ld a, b
	ld [wMp], a
	ld a, 1
	ld [wHudDirty], a
	ld a, SFX_PICKUP
	call PlaySfx
	call KillCurActorSilent
	jp .next

.pickKeyItem:
	ld de, ACT_PARAM
	call GetCurPtrPlusDE
	ld a, [hl]
	push af
	cp 8
	jr nc, .pickHiKeyItem
	call BitMaskA
	ld b, a
	ld a, [wKeyItems]
	or b
	ld [wKeyItems], a
	jr .kiDoneSet
.pickHiKeyItem:
	sub 8
	call BitMaskA
	ld b, a
	ld a, [wKeyItems + 1]
	or b
	ld [wKeyItems + 1], a
.kiDoneSet:
	ld a, SFX_LEVELUP
	call PlaySfx
	pop af
	cp 12
	jr c, .kiMsgOk
	xor a
.kiMsgOk:
	add a, a
	ld e, a
	ld d, 0
	ld hl, MsgKeyItemMsgs
	call ReadWorldWordPtr
	call TriggerDialogWorld
	call KillCurActorSilent
	jp .next

.doCrystal:
	ld de, ACT_STATE
	call GetCurPtrPlusDE
	ld a, [hl]
	and a
	jr z, .cryState0
	cp 1
	jp z, .cryState1
	cp 2
	jp z, .cryState2
	cp 3
	jp z, .cryState3
	jp .next ; State 4: locked glowing inside shrine niche

.cryState0:
	ld a, [wLinkGrounded]
	and a
	jp z, .next
	call CheckPlayerTouchesActor16
	jp nc, .next
	; Mark palace clear immediately and freeze gameplay for crystal ascend
	ld a, [wCurPalace]
	call BitMaskA
	ld b, a
	ld a, [wPalacesCleared]
	or b
	ld [wPalacesCleared], a
	ld a, [wCurPalace]
	and a
	jr nz, .cryNotP1Start
	ld a, 1
	ld [wPalace1Clear], a
.cryNotP1Start:
	ld a, 1
	ld [wCrystalSeqState], a
	xor a
	ld [wLinkVelXLo], a
	ld [wLinkVelXHi], a
	ld [wLinkVelYLo], a
	ld [wLinkVelYHi], a
	ld [wLinkState], a
	ld [wSwordStance], a
	ld [wLinkStabTimer], a
	ld [wLinkAnimTimer], a
	ld de, ACT_PARAM
	call GetCurPtrPlusDE
	ld a, [hl]
	and a
	jr nz, .cryKeepFace
	xor a
	ld [wLinkFacing], a ; Face right toward Crystal Statue
.cryKeepFace:
	; Place crystal at Link's hands height and ascend 58px into top niche (Y=34 in P1)
	ld a, [wLinkY]
	sub 4
	ld b, a
	ld de, ACT_Y
	call GetCurPtrPlusDE
	ld [hl], b
	sub 58
	jr nc, .cryTgtOk
	ld a, 24
.cryTgtOk:
	cp 24
	jr nc, .cryTgtMinOk
	ld a, 24
.cryTgtMinOk:
	ld [wCrystalTargetY], a
	ld de, ACT_STATE
	call GetCurPtrPlusDE
	ld [hl], 1
	ld a, MUSIC_OFF
	call PlayMusic
	ld a, SFX_CRYSTAL
	call PlaySfx
	jp .next

.cryState1:
	; Ascend 1 px/frame to wCrystalTargetY while SFX_CRYSTAL plays
	ld de, ACT_Y
	call GetCurPtrPlusDE
	ld a, [wCrystalTargetY]
	ld b, a
	ld a, [hl]
	cp b
	jr c, .cryAtTop
	jr z, .cryAtTop
	dec [hl]
	ld a, [hl]
	cp b
	jr nz, .cryStillRising
.cryAtTop:
	ld [hl], b
	ld de, ACT_STATE
	call GetCurPtrPlusDE
	ld [hl], 2
	ld a, 2
	ld [wCrystalSeqState], a
	ld a, 64
	ld [wCrystalSeqTimer], a
	ld a, MUSIC_TRIFORCE
	call PlayMusic
.cryStillRising:
	jp .next

.cryState2:
	; Flash playfield palette and wait for MUSIC_TRIFORCE fanfare to finish
	ld a, [wCrystalSeqTimer]
	and a
	jr z, .cryFlashDone
	dec a
	ld [wCrystalSeqTimer], a
	jr nz, .cryDoFlash
	ld a, PAL_BG_DEFAULT
	ldh [hPlayfieldBgp], a
	jr .cryWaitFanfare
.cryDoFlash:
	and 4
	ld a, PAL_BG_DEFAULT
	jr z, .crySetBgp
	ld a, %00_01_10_11
.crySetBgp:
	ldh [hPlayfieldBgp], a
	jp .next
.cryFlashDone:
.cryWaitFanfare:
	ld a, [wCurSong]
	cp SONG_NONE
	jp nz, .next
	; Fanfare finished -> refill HP/MP and grant Experience Boost!
	call ApplyFullRestore
	ld a, [wCurPalace]
	cp 6
	jr nz, .cryGrantXp
	xor a
	ld [wCrystalSeqState], a
	ld a, 1
	ld [wPendingEnding], a
	call KillCurActorSilent
	jp .next
.cryGrantXp:
	ld a, [wAtkLvl]
	cp 8
	jr c, .cryCanLvl
	ld a, [wMagLvl]
	cp 8
	jr c, .cryCanLvl
	ld a, [wLifeLvl]
	cp 8
	jr nc, .cryMaxed
.cryCanLvl:
	; Add exact delta (wNextXp - wXp) via AddXp so XP ticks up cleanly after fanfare
	ld a, [wNextXp]
	ld l, a
	ld a, [wNextXp + 1]
	ld h, a
	ld a, [wXp]
	ld c, a
	ld a, [wXp + 1]
	ld b, a
	ld a, l
	sub c
	ld e, a
	ld a, h
	sbc a, b
	ld d, a
	jr c, .crySetLvlNow
	or e
	jr z, .crySetLvlNow
	call AddXp
	jr .cryEnterState3
.crySetLvlNow:
	ld a, 1
	ld [wPendingLevelUp], a
	jr .cryEnterState3
.cryMaxed:
	ld a, [wLives]
	cp 9
	jr nc, .cryEnterState3
	inc a
	ld [wLives], a
.cryEnterState3:
	ld de, ACT_STATE
	call GetCurPtrPlusDE
	ld [hl], 3
	ld a, 3
	ld [wCrystalSeqState], a
	jp .next

.cryState3:
	; Wait until XP tick-up and Level-Up modal have finished before palace seal dialog
	ld a, [wPendingXp]
	ld b, a
	ld a, [wPendingXp + 1]
	or b
	ld b, a
	ld a, [wPendingLevelUp]
	or b
	jp nz, .next
	xor a
	ld [wCrystalSeqState], a
	ld de, ACT_STATE
	call GetCurPtrPlusDE
	ld [hl], 4
	ld a, 1
	ld [wDialogFlags], a ; 1 = Return to Overworld after dialog!
	ld a, [wCurPalace]
	and a
	ld hl, MsgBossWin
	jr z, .cryDlg
	ld hl, MsgPalaceClear
.cryDlg:
	call TriggerDialogWorld
	jp .next

TriggerNesMsgA:
	ld l, a
	ld h, 0
	add hl, hl
	ld d, h
	ld e, l
	ld hl, NesMsgPtrs
	call ReadWorldWordPtr
	jp TriggerDialogWorld

; Returns HL -> TownNpcSpecTable[ACT_PARAM * 5] for current actor (preserves BC)
GetTownNpcSpec:
	ld de, ACT_PARAM
	call GetCurPtrPlusDE
	ld a, [hl]
	ld l, a
	ld h, 0
	add hl, hl ; *2
	add hl, hl ; *4
	ld e, a
	ld d, 0
	add hl, de ; *5
	ld de, TownNpcSpecTable
	add hl, de
	ret

; Returns Z set if current actor is a Town door-opening NPC (kind 1 LifeHealer, 2 MagicHealer, 4 QuestDoor)
IsCurNpcDoorOpener:
	ld de, ACT_TYPE
	call GetCurPtrPlusDE
	ld a, [hl]
	cp ENT_TOWN_NPC
	ret nz
	call GetTownNpcSpec
	inc hl
	inc hl
	ld a, [hl]
	and $0F
	cp 1
	ret z
	cp 2
	ret z
	cp 4
	ret

; Returns Carry set if the quest/door condition for wCurrentTown (0..6) is satisfied
IsQuestDoorConditionMet:
	ld a, [wCurrentTown]
	and a
	jr z, .questMet ; Rauru (0): always opens for father
	cp 1
	jr z, .chkTrophy
	cp 2
	jr z, .chkMirror
	cp 3
	jr z, .chkMed
	cp 4
	jr z, .chkWat
	cp 5
	jr z, .chkChd
	cp 6
	jr nz, .questNotMet
	ld a, [wMaxMp] ; New Kasuto (6): 7 Magic Containers (>= 112 MP)
	cp 112
	ccf
	ret
.chkTrophy:
	ld a, [wKeyItems]
	bit KEYITEM_TROPHY, a
	jr nz, .questMet
	jr .questNotMet
.chkMirror:
	ld a, [wKeyItems]
	bit KEYITEM_MIRROR, a
	jr nz, .questMet
	jr .questNotMet
.chkMed:
	ld a, [wKeyItems + 1]
	bit KEYITEM_HI_MEDICINE, a
	jr nz, .questMet
	jr .questNotMet
.chkWat:
	ld a, [wKeyItems + 1]
	bit KEYITEM_HI_WATER, a
	jr nz, .questMet
	jr .questNotMet
.chkChd:
	ld a, [wKeyItems + 1]
	bit KEYITEM_HI_CHILD, a
	jr nz, .questMet
.questNotMet:
	and a
	ret
.questMet:
	scf
	ret

TriggerDialogWorld:
	ld a, l
	ld [wDialogReq], a
	ld a, h
	ld [wDialogReq + 1], a
	ret

; Reads HL[wCurrentTown] word pointer from BANK_WORLD into HL
ReadTownMsgPtr:
	ld a, [wCurrentTown]
	and 7
	add a, a
	ld e, a
	ld d, 0
ReadWorldWordPtr:
	jp ReadWorldWordPtrROM0

; =============================================================================
; Physics, Combat & Hitbox Helpers
; =============================================================================
RefreshSwordHitbox:
	ld a, [wSwordStance]
	and a
	jp z, .off
	ld a, 1
	ld [wSwordBoxAct], a

	ld a, [wSwordStance]
	cp SWORD_UP
	jr z, .up
	cp SWORD_DOWN
	jp z, .down

	; Mid / Low forward stab (extends 18px in facing dir)
	ld a, [wLinkFacing]
	and a
	jr z, .right
	; Left stab: [wLinkX - 18 .. wLinkX + 4]
	ld a, [wLinkX]
	sub 18
	ld e, a
	ld a, [wLinkX + 1]
	sbc 0
	jr nc, .lOk
	xor a
	ld e, a
.lOk:
	ld d, a
	ld a, e
	ld [wSwordBoxX], a
	ld a, d
	ld [wSwordBoxX + 1], a
	add a, 0
	ld a, [wLinkX]
	add a, 4
	ld [wSwordBoxR], a
	ld a, [wLinkX + 1]
	adc 0
	ld [wSwordBoxR + 1], a
	jr .horizY

.right:
	; Right stab: [wLinkX + 12 .. wLinkX + 34]
	ld a, [wLinkX]
	add a, 12
	ld [wSwordBoxX], a
	ld a, [wLinkX + 1]
	adc 0
	ld [wSwordBoxX + 1], a
	ld a, [wLinkX]
	add a, 34
	ld [wSwordBoxR], a
	ld a, [wLinkX + 1]
	adc 0
	ld [wSwordBoxR + 1], a

.horizY:
	ld a, [wSwordStance]
	cp SWORD_LOW
	jr z, .lowY
	ld a, [wLinkY]
	sub 26
	ld [wSwordBoxY], a
	add a, 10
	ld [wSwordBoxB], a
	ret
.lowY:
	ld a, [wLinkY]
	sub 14
	ld [wSwordBoxY], a
	add a, 10
	ld [wSwordBoxB], a
	ret

.up:
	ld a, [wLinkX]
	ld [wSwordBoxX], a
	ld a, [wLinkX + 1]
	ld [wSwordBoxX + 1], a
	ld a, [wLinkX]
	add a, 16
	ld [wSwordBoxR], a
	ld a, [wLinkX + 1]
	adc 0
	ld [wSwordBoxR + 1], a
	ld a, [wLinkY]
	sub 40
	ld [wSwordBoxY], a
	add a, 14
	ld [wSwordBoxB], a
	ret

.down:
	ld a, [wLinkX]
	ld [wSwordBoxX], a
	ld a, [wLinkX + 1]
	ld [wSwordBoxX + 1], a
	ld a, [wLinkX]
	add a, 16
	ld [wSwordBoxR], a
	ld a, [wLinkX + 1]
	adc 0
	ld [wSwordBoxR + 1], a
	ld a, [wLinkY]
	sub 8
	ld [wSwordBoxY], a
	add a, 14
	ld [wSwordBoxB], a
	ret

.off:
	xor a
	ld [wSwordBoxAct], a
	ret

; Checks if active sword hitbox strikes current actor (handles Horsehead weakspot + Knuckle shields!)
CheckSwordHitsActor:
	ld a, [wSwordBoxAct]
	and a
	ret z

	; Only hit when not flashing in hurt stun (or let active sword only hit once per stab swing)
	ld de, ACT_FLASH
	call GetCurPtrPlusDE
	ld a, [hl]
	and a
	ret nz

	; AABB check against actor [ACT_X - 4 .. ACT_X + 20], [ACT_Y - H .. ACT_Y]
	call CheckSwordBoxOverlapActor
	ret nc

	; If Down-thrusting on enemy/boss, bounce Link only when falling/at apex
	ld a, [wSwordStance]
	cp SWORD_DOWN
	jr nz, .noBounce
	ld a, [wLinkVelYHi]
	bit 7, a
	jr nz, .noBounce
	call BouncePlayer
.noBounce:
	; Check Horsehead weakspot: must hit head (top 16px: wSwordBoxY <= actY - 14)
	ld de, ACT_TYPE
	call GetCurPtrPlusDE
	ld a, [hl]
	cp ENT_HORSEHEAD
	jr z, .bossWeakHead
	cp ENT_HELMETHEAD
	jr nz, .chkCarockSword
.bossWeakHead:
	ld b, 28
	cp ENT_HORSEHEAD
	jr nz, .weakSubOk
	ld b, 30
.weakSubOk:
	ld de, ACT_Y
	call GetCurPtrPlusDE
	ld a, [hl]
	sub b
	ld b, a
	ld a, [wSwordBoxY]
	cp b
	jr c, .applyDmg
	jr z, .applyDmg
	; Body hit clinks!
.clinkSwordBoss:
	ld a, SFX_DEFLECT
	call PlaySfx
	ld de, ACT_FLASH
	call GetCurPtrPlusDE
	ld [hl], 10
	ret
.chkCarockSword:
	cp ENT_CAROCK
	jr z, .clinkSwordBoss
	cp ENT_THUNDERBIRD
	jr nz, .chkGeldarmSword
	ld a, [wThunderCast]
	and a
	jr z, .clinkSwordBoss
	jr .applyDmg
.chkGeldarmSword:
	cp ENT_GELDARM
	jr nz, .notBoss
	ld de, ACT_STATE
	call GetCurPtrPlusDE
	ld a, [hl]
	and a
	ret nz ; already collapsing
	ld de, ACT_Y
	call GetCurPtrPlusDE
	ld a, [hl]
	sub 46
	ld b, a
	ld a, [wSwordBoxY]
	cp b
	jr c, .applyDmg
	jr z, .applyDmg
	jr .clinkSwordBoss

.notBoss:
	; Iron Knuckle high/low shield guard check!
	cp ENT_KNUCKLE_ORG
	jr c, .applyDmg
	cp ENT_KNUCKLE_BLU + 1
	jr nc, .applyDmg

	ld de, ACT_STATE
	call GetCurPtrPlusDE
	ld a, [hl]
	and 1
	; State 0 = High Shield (blocks standing SWORD_MID), State 1 = Low Shield (blocks SWORD_LOW)
	ld b, a
	ld a, [wSwordStance]
	cp SWORD_LOW
	jr z, .crouchAttack
	; High attack blocked if State == 0 (unless DownThrust/UpThrust!)
	cp SWORD_MID
	jr nz, .applyDmg
	ld a, b
	and a
	jr nz, .applyDmg
.blocked:
	ld a, SFX_DEFLECT
	call PlaySfx
	ld de, ACT_FLASH
	call GetCurPtrPlusDE
	ld [hl], 10
	ret
.crouchAttack:
	ld a, b
	and a
	jr z, .applyDmg
	jr .blocked

.applyDmg:
	ld de, ACT_TYPE
	call GetCurPtrPlusDE
	ld a, [hl]
	cp ENT_DARK_LINK
	ld b, 1 ; 5:$9AD3 decrements the counter once per contact
	jp z, DamageCurActorByB
	call GetAttackPower
	ld b, a
	jp DamageCurActorByB

; Handles friendly ENT_BEAM collision against enemies
CheckBeamHitsEnemies:
	ld de, ACT_XLO
	call GetCurPtrPlusDE
	ld e, [hl]
	inc hl
	ld d, [hl]
	inc hl
	ld c, [hl] ; C = beam Y
	; Check against other enemy slots
	ld hl, wActors
	ld b, MAX_ACTORS
.bLoop:
	push bc
	push de
	push hl
	ld a, [hl]
	cp ENT_BUBBLE_GEN
	jp nc, .bNext
	cp ENT_SWORD_MASTER
	jp z, .bNext
	cp ENT_HELMETHEAD
	jr nc, .bFlashChk
	cp ENT_DEATH_POOF
	jp nc, .bNext
	cp ENT_LOWDER
	jr nc, .bFlashChk
	cp ENT_BOT
	jp c, .bNext
	cp ENT_BUBBLE
	jp c, .bFlashChk
	jp nz, .bNext
	ld a, [wActiveBuffs]
	bit BUFF_FIRE, a
	jr nz, .bFlashChk
	jp .bNext
.bFlashChk:
	; Skip if flashing
	push hl
	push bc
	ld bc, ACT_FLASH
	add hl, bc
	pop bc
	ld a, [hl]
	pop hl
	and a
	jp nz, .bNext
	; Check 16-bit |beamX - actX| < 16 & |beamY - actY| < 26
	push hl
	inc hl ; XLO
	ld a, [hli]
	ld b, a ; actX lo
	ld a, [hl] ; actX hi
	ld h, a
	ld a, e
	sub b
	ld b, a
	ld a, d
	sbc h
	jr nc, .xDiffPos
	ld h, a
	xor a
	sub b
	ld b, a
	ld a, 0
	sbc h
.xDiffPos:
	and a
	jp nz, .bNo
	ld a, b
	cp 16
	jp nc, .bNo
	pop hl
	push hl
	ld de, ACT_Y
	add hl, de
	ld a, [hl]
	sub c
	jr nc, .absY
	cpl
	inc a
.absY:
	cp 26
	jp nc, .bNo
	; Hit! Save beam ACT_PARAM ($80 = reflected bolt) before switching wCurActorPtr
	ld de, ACT_PARAM
	call GetCurPtrPlusDE
	ld a, [hl]
	pop hl ; restore target actor base
	push af
	ld a, [wCurActorPtr]
	push af
	ld a, [wCurActorPtr + 1]
	push af
	ld a, l
	ld [wCurActorPtr], a
	ld a, h
	ld [wCurActorPtr + 1], a

	; 4:$94F9/$A9F9 and 5:$94F9 bit 5 blocks Flying Blade and Fire.
	; Reflected magic is a separate attack against Carock.
	ld de, ACT_TYPE
	call GetCurPtrPlusDE
	ld a, [hl]
	cp ENT_CAROCK
	jr nz, .checkImmunity
	ld hl, sp + 5 ; saved param above the two stacked pointer halves
	bit 7, [hl]
	jr nz, .bApplyDmg
	jr .bClink
.checkImmunity:
	call IsPalaceBossA
	jr c, .bClink
	cp ENT_STALFOS
	jr c, .bApplyDmg
	cp ENT_KNUCKLE_BLU + 1
	jr c, .bClink
	cp ENT_FOKKA
	jr z, .bClink
	cp ENT_WIZROBE
	jr z, .bClink
.bApplyDmg:
	call GetAttackPower
	ld b, a
	call DamageCurActorByB
	jr .bFinishHit
.bClink:
	; Deflect without granting invulnerability to the following sword hit.
	ld a, SFX_DEFLECT
	call PlaySfx
.bFinishHit:
	pop af
	ld [wCurActorPtr + 1], a
	pop af
	ld [wCurActorPtr], a
	pop af ; discard saved beam ACT_PARAM
	call KillCurActorSilent
	pop hl
	pop de
	pop bc
	ret
.bNo:
	pop hl
.bNext:
	pop hl
	ld a, l
	add ACTOR_STRIDE
	ld l, a
	jr nc, .nc
	inc h
.nc:
	pop de
	pop bc
	dec b
	jp nz, .bLoop
	ret

CheckBoltHitsLinkShieldOrBody:
	call CheckPlayerTouchesActor16
	ret nc
	; Cannot shield-block while stabbing or in Fairy form
	ld a, [wActiveBuffs]
	bit BUFF_FAIRY, a
	jr nz, .hitLink
	ld a, [wLinkState]
	cp LSTATE_STAB
	jr z, .hitLink
	cp LSTATE_CROUCH_STAB
	jr z, .hitLink
	; Check if Link faces bolt to block with shield!
	ld de, ACT_FACING
	call GetCurPtrPlusDE
	ld a, [hl] ; bolt dir: 0=moving right (came from left), 1=moving left (came from right)
	ld b, a
	ld a, [wLinkFacing]
	cp b
	jr z, .hitLink ; Facing same way as bolt travels -> hit in the back!
	; Check projectile class (param: 0/5=ReflectRequired, 3=Unblockable, 1/2/4=BasicShield)
	ld de, ACT_PARAM
	call GetCurPtrPlusDE
	ld a, [hl]
	cp 3 ; Unblockable (Daira axe)
	jr z, .hitLink
	and a ; 0 = IK/Wizrobe beam
	jr z, .chkReflect
	cp 5 ; 5 = Moa/Boss fireball
	jr z, .chkReflect
	; BasicShield blocks spears/rocks/boomerangs
	ld a, SFX_DEFLECT
	call PlaySfx
	jp KillCurActorSilent
.chkReflect:
	ld a, [wActiveBuffs]
	bit BUFF_REFLECT, a
	jr z, .hitLink
	; Bounce back as friendly ENT_BEAM with ACT_PARAM=$80 (reflected)!
	ld a, SFX_DEFLECT
	call PlaySfx
	ld de, ACT_TYPE
	call GetCurPtrPlusDE
	ld [hl], ENT_BEAM
	ld de, ACT_PARAM
	call GetCurPtrPlusDE
	ld [hl], $80
	ld de, ACT_FACING
	call GetCurPtrPlusDE
	ld a, [hl]
	xor 1
	ld [hl], a
	ld de, ACT_TIMER
	call GetCurPtrPlusDE
	ld [hl], 36
	ret
.hitLink:
	ld b, 10
	call ApplyEnemyHitToLink
	jp KillCurActorSilent

CheckEnemyHitsLink:
	ld de, ACT_TYPE
	call GetCurPtrPlusDE
	ld a, [hl]
	and a
	ret z
	call CheckPlayerTouchesActor16
	ret nc
	ld de, ACT_TYPE
	call GetCurPtrPlusDE
	ld a, [hl]
	cp ENT_BUBBLE
	jr nz, .normalDmg
	; Bubble drains 8 MP + 6 HP (respecting i-frames)
	ld a, [wLinkIFrames]
	and a
	ret nz
	ld a, [wMp]
	sub 8
	jr nc, .mpOk
	xor a
.mpOk:
	ld [wMp], a
	ld a, 1
	ld [wHudDirty], a
	ld b, 6
	jr ApplyEnemyHitToLink
.normalDmg:
	cp ENT_BOT
	jr z, .dmg6
	cp ENT_LOWDER
	jr z, .dmg6
	cp ENT_HORSEHEAD
	jr z, .dmg16
	ld b, 10
	jr ApplyEnemyHitToLink
.dmg6:
	ld b, 6
	jr ApplyEnemyHitToLink
.dmg16:
	ld b, 16
ApplyEnemyHitToLink:
	call QueueContactXpSteal
	; Pass knockback direction C = (actorX > linkX) ? 1 : 0
	push bc
	ld de, ACT_XLO
	call GetCurPtrPlusDE
	ld e, [hl]
	inc hl
	ld d, [hl]
	ld a, [wLinkX + 1]
	cp d
	jr c, .actRight
	jr nz, .actLeft
	ld a, [wLinkX]
	cp e
	jr c, .actRight
.actLeft:
	ld c, 0
	jr .callDmg
.actRight:
	ld c, 1
.callDmg:
	pop af ; A = damage (from B pushed!)
	jp DamageLink ; A = damage, C = attacker side

; QueueContactXpSteal: NES bank7_Link_Hit_Routine ($E2EF). When a vulnerable Link is
; touched by an enemy with attribute bit $10, queue 10 XP to drain, or 20 for raw
; enemy code 6. Steal bits (checks/ag/AG-E-RULES-REPORT.md): Moa (code 6 = 20 XP
; outdoors and in GP; code 7 = 10 XP in Palaces 1-6), Ra and Mau (ENT_MOA stand-ins,
; 10 XP; GP Ra is ENT_MOA param 1), Tinsuit (ENT_WOSU), Bago Bago (every bank) and the
; weak orange Moblin ($22, ENT_MOBLIN param 3). Preserves BC.
QueueContactXpSteal:
	ld a, [wLinkIFrames]
	and a
	ret nz
	push bc
	ld de, ACT_TYPE
	call GetCurPtrPlusDE
	ld a, [hl]
	ld b, 10
	cp ENT_WOSU
	jr z, .steal
	cp ENT_BAGOBAGO
	jr z, .steal
	cp ENT_MOBLIN
	jr z, .moblin
	cp ENT_MOA
	jr nz, .done
	call .inPalace1to6
	jr c, .steal
	; GP: param 1 is Ra (10 XP), param 0 is Moa (20 XP)
	ld a, [wSceneKind]
	and a ; SCENE_PALACE1
	jr nz, .moa20
	ld de, ACT_PARAM
	call GetCurPtrPlusDE
	ld a, [hl]
	and a
	jr nz, .steal
.moa20:
	ld b, 20
	jr .steal
.moblin:
	ld de, ACT_PARAM
	call GetCurPtrPlusDE
	ld a, [hl]
	cp 3
	jr nz, .done
.steal:
	ld a, b
	ld [wXpStealPending], a
.done:
	pop bc
	ret
; Carry set if in Palaces 1-6 (NES bank 4)
.inPalace1to6:
	ld a, [wSceneKind]
	cp SCENE_PALACE1
	jr nz, .notPalace
	ld a, [wCurPalace]
	cp 6
	ret
.notPalace:
	and a
	ret

DamageCurActorByB:
	ld de, ACT_HP
	call GetCurPtrPlusDE
	ld a, [hl]
	sub b
	jr z, .killed
	jr c, .killed
	ld [hl], a
	push af
	ld de, ACT_TYPE
	call GetCurPtrPlusDE
	ld a, [hl]
	call IsPalaceBossA
	jr nc, .notBossHpUpd
	pop af
	ld [wBossCurHp], a
	push af
.notBossHpUpd:
	pop af
	ld a, SFX_ENEMY_HIT
	call PlaySfx
	ld de, ACT_FLASH
	call GetCurPtrPlusDE
	ld [hl], 14
	; Knock enemy back gently away from Link (compare actorX vs wLinkX)
	ld de, ACT_XLO
	call GetCurPtrPlusDE
	ld e, [hl]
	inc hl
	ld d, [hl]
	ld a, [wLinkX + 1]
	cp d
	jr c, .pushR
	jr nz, .pushL
	ld a, [wLinkX]
	cp e
	jr c, .pushR
.pushL:
	ld b, -4
	jp AddSignedBToActorX
.pushR:
	ld b, 4
	jp AddSignedBToActorX

.killed:
	; Check Palace boss first (uses orchestrated explosion sequence)
	ld de, ACT_TYPE
	call GetCurPtrPlusDE
	ld a, [hl]
	call IsPalaceBossA
	jr nc, .notBossKill
	xor a
	ld [wBossCurHp], a
	ld a, 2
	ld [wBossFightState], a
	xor a ; MUSIC_OFF
	call PlayMusic
	ld a, SFX_EXPLODE
	call PlaySfx
	ld de, ACT_STATE
	call GetCurPtrPlusDE
	ld [hl], $80
	ld de, ACT_TIMER
	call GetCurPtrPlusDE
	ld [hl], 75
	ld de, ACT_FLASH
	call GetCurPtrPlusDE
	ld [hl], 0
	ld de, ACT_VX
	call GetCurPtrPlusDE
	xor a
	ld [hli], a
	ld [hl], a
	ret
.notBossKill:
	ld a, SFX_ENEMY_DIE
	call PlaySfx
	; Award XP based on actor type
	ld de, ACT_TYPE
	call GetCurPtrPlusDE
	ld a, [hl]
	cp ENT_GELDARM
	jr nz, .notGeldarmKill
	; Geldarm collapses down segment-by-segment before vanishing
	ld de, ACT_STATE
	call GetCurPtrPlusDE
	ld [hl], 1
	ld de, ACT_TIMER
	call GetCurPtrPlusDE
	ld [hl], 4
	ld de, ACT_FLASH
	call GetCurPtrPlusDE
	ld [hl], 0
	ret
.notGeldarmKill:
	cp ENT_BOT
	jp z, .xpBot
	cp ENT_STALFOS
	jp z, .xp30
	cp ENT_KNUCKLE_ORG
	jp z, .xp50
	cp ENT_KNUCKLE_RED
	jp z, .xp100
	cp ENT_KNUCKLE_BLU
	jp z, .xp150
	cp ENT_HORSEHEAD
	jp z, .xpBoss50
	cp ENT_BUBBLE
	jp z, .xp50
	cp ENT_HELMETHEAD
	jp z, .xpBoss200
	cp ENT_REBONACK
	jp z, .xpBoss300
	cp ENT_CAROCK
	jp z, .xpBoss300
	cp ENT_GOOMA
	jp z, .xpBoss500
	cp ENT_BARBA
	jp z, .xpBoss700
	cp ENT_DARK_LINK
	jp z, .xpBoss0
	cp ENT_THUNDERBIRD
	jp z, .xp1000
	cp ENT_FOKKA
	jp z, .xp200
	cp ENT_WIZROBE
	jp z, .xp100
	cp ENT_LOWDER
	jr z, .xp3
	cp ENT_ACHE
	jr z, .xpAche
	cp ENT_WOSU
	jr z, .xp0
	cp ENT_BAGOBAGO
	jr c, .chkLowXp
	cp ENT_LIZALFOS + 1
	jr c, .xpBattleEnemy
	jr .xp0
.chkLowXp:
	cp ENT_MOBLIN
	jr c, .xp0
	cp ENT_GORIYA + 1
	jr c, .xpBattleEnemy
.xp0:
	ld de, 0
	jr .giveXp
.xp3:
	ld de, 3
	jr .giveXp
.xpAche:
	ld de, ACT_PARAM
	call GetCurPtrPlusDE
	ld a, [hl]
	and a
	jr z, .xp3
	ld de, 10
	jr .giveXp
.xp1000:
	ld de, 1000
	jr .giveXp
.xpBattleEnemy:
	call GetBattleEnemyXpROM0
	jr .giveXp
.xpBot:
	ld de, ACT_PARAM
	call GetCurPtrPlusDE
	ld a, [hl]
	and a
	ld de, 2 ; Blue Bit
	jr z, .giveXp
	ld de, 3 ; Red Bot
	jr .giveXp
.xp30:
	ld de, ACT_PARAM
	call GetCurPtrPlusDE
	ld a, [hl]
	and a
	ld de, 30
	jr z, .giveXp
	ld de, 50
	jr .giveXp
.xp50:
	ld de, 50
	jr .giveXp
.xp100:
	ld de, 100
	jr .giveXp
.xp150:
	ld de, 150
	jr .giveXp
.xp200:
	ld de, 200
.giveXp:
	push de
	; NES 6-kill deterministic small/large enemy drop counters
	ld de, ACT_TYPE
	call GetCurPtrPlusDE
	ld a, [hl]
	cp ENT_BOT
	jr z, .smallKill
	cp ENT_LOWDER
	jr z, .smallKill
	cp ENT_OCTOROK
	jr z, .smallKill
	cp ENT_MEGMAT
	jr z, .smallKill
	cp ENT_MOA
	jr z, .smallKill
	; Large enemy kill counter
	ld a, [wLargeKillCount]
	inc a
	cp 6
	jr nc, .largeDrop
	ld [wLargeKillCount], a
	jr .poof
.largeDrop:
	pop de
	ld a, SFX_DROP
	call PlaySfx
	xor a
	ld [wLargeKillCount], a
	ld a, [wOamStartIdx]
	and 1
	jr z, .turnJar
	ld b, 3 ; 200 EXP P-Bag
	jr .turnPbagParamB
.smallKill:
	ld a, [wSmallKillCount]
	inc a
	cp 6
	jr nc, .smallDrop
	ld [wSmallKillCount], a
	jr .poof
.smallDrop:
	pop de
	ld a, SFX_DROP
	call PlaySfx
	xor a
	ld [wSmallKillCount], a
	ld a, [wOamStartIdx]
	and 1
	jr z, .turnBlueJar
	ld b, 0 ; 50 EXP P-Bag
	jr .turnPbagParamB
.poof:
	pop de
	jp SetupDeathPoofWithXp

.turnBlueJar:
	ld de, ACT_TYPE
	call GetCurPtrPlusDE
	ld [hl], ENT_BLUE_JAR
	ld de, ACT_FLASH
	call GetCurPtrPlusDE
	ld [hl], 0
	ret
.turnJar:
	ld de, ACT_TYPE
	call GetCurPtrPlusDE
	ld [hl], ENT_RED_JAR
	ld de, ACT_FLASH
	call GetCurPtrPlusDE
	ld [hl], 0
	ret
.turnPbagParamB:
	push bc
	ld de, ACT_TYPE
	call GetCurPtrPlusDE
	ld [hl], ENT_PBAG
	ld de, ACT_PARAM
	call GetCurPtrPlusDE
	pop bc
	ld [hl], b
	ld de, ACT_FLASH
	call GetCurPtrPlusDE
	ld [hl], 0
	ret

.xpBoss50:
	ld de, 50
	jr .xpBossDrop
.xpBoss200:
	ld de, 200
	jr .xpBossDrop
.xpBoss300:
	ld de, 300
	jr .xpBossDrop
.xpBoss500:
	ld de, 500
	jr .xpBossDrop
.xpBoss700:
	ld de, 700
	jr .xpBossDrop
.xpBoss0:
	ld de, 0
.xpBossDrop:
	push de
	; Turn defeated boss into the Palace Crystal / ending trigger drop!
	ld de, ACT_TYPE
	call GetCurPtrPlusDE
	ld [hl], ENT_CRYSTAL
	ld de, ACT_STATE
	call GetCurPtrPlusDE
	ld [hl], 0
	ld de, ACT_PARAM
	call GetCurPtrPlusDE
	ld [hl], 1
	ld de, ACT_FLASH
	call GetCurPtrPlusDE
	ld [hl], 0
	pop de
	ld a, d
	or e
	call nz, AddXp
	ld a, SFX_LEVELUP
	jp PlaySfx

KillCurActorSilent:
	ld de, ACT_TYPE
	call GetCurPtrPlusDE
	xor a
	ld [hl], a
	ret

SetupDeathPoofWithXp::
	ld a, 0 ; ACT_STATE = 0 (poof phase)
	ld c, 16 ; 16 frames of animated poof
	jr SetupDeathPoofCommon
SetupXpPopupOnly::
	ld a, 1 ; ACT_STATE = 1 (floating XP phase)
	ld c, 28 ; 28 frames of float
SetupDeathPoofCommon:
	push af
	push bc
	push de
	ld de, ACT_TYPE
	call GetCurPtrPlusDE
	ld [hl], ENT_DEATH_POOF
	ld de, ACT_XSUB
	call GetCurPtrPlusDE
	pop de
	ld [hl], e
	inc hl
	ld [hl], d
	ld de, ACT_TIMER
	call GetCurPtrPlusDE
	pop bc
	ld [hl], c
	ld de, ACT_STATE
	call GetCurPtrPlusDE
	pop af
	ld [hl], a
	ld de, ACT_FLASH
	call GetCurPtrPlusDE
	ld [hl], 0
	ret

SpawnEnemyBoltFromActor:
	ld c, 0 ; param = 0 (default bolt)
SpawnEnemyBoltWithParam:
	; C is the projectile class. GetCurPtrPlusDE leaves it intact.
	ld de, ACT_XLO
	call GetCurPtrPlusDE
	ld e, [hl]
	inc hl
	ld d, [hl]
	inc hl
	ld a, [hl]
	sub 16
	ld b, a
	ld a, ENT_ENEMY_BOLT
	call AddActor
	ld a, h
	or l
	ret z
	push hl
	call ReadCurActorFacing
	ld c, a
	pop hl
	ld a, l
	add ACT_FACING
	ld l, a
	jr nc, .nc
	inc h
.nc:
	ld [hl], c
	dec hl
	ld [hl], 45
	ret

; =============================================================================
; Actor Movement / AABB Utilities
; =============================================================================
GetCurPtrPlusDE:
	push af
	ld a, [wCurActorPtr]
	ld l, a
	ld a, [wCurActorPtr + 1]
	ld h, a
	add hl, de
	pop af
	ret

ReadCurActorTimer:
	ld de, ACT_TIMER
	call GetCurPtrPlusDE
	ld a, [hl]
	ret

DecCurActorTimer:
	ld de, ACT_TIMER
	call GetCurPtrPlusDE
	dec [hl]
	ret

SetActorTimer36:
	ld de, ACT_TIMER
	call GetCurPtrPlusDE
	ld [hl], 36
	ret

ReadCurActorAnim:
	ld de, ACT_ANIM
	call GetCurPtrPlusDE
	ld a, [hl]
	ret

ReadCurActorFacing:
	ld de, ACT_FACING
	call GetCurPtrPlusDE
	ld a, [hl]
	ret

; Returns C = active actor's metatile column (ActorX >> 4)
GetActorMetatileCol:
	ld de, ACT_XLO
	call GetCurPtrPlusDE
	ld e, [hl]
	inc hl
	ld d, [hl]
	srl d
	rr e
	srl d
	rr e
	srl d
	rr e
	srl d
	rr e
	ld c, e
	ret

; Returns HL = wRoomBuffer + C * 9 (preserves C)
CalcRoomColPtrC:
	ld l, c
	ld h, 0
	ld d, h
	ld e, l
	add hl, hl
	add hl, hl
	add hl, hl
	add hl, de
	ld de, wRoomBuffer
	add hl, de
	ret

FaceActorTowardLink:
	ld de, ACT_XLO
	call GetCurPtrPlusDE
	ld e, [hl]
	inc hl
	ld d, [hl]
	ld a, [wLinkX + 1]
	cp d
	jr c, .linkLeft
	jr nz, .linkRight
	ld a, [wLinkX]
	cp e
	jr c, .linkLeft
.linkRight:
	xor a
	jr .setF
.linkLeft:
	ld a, 1
.setF:
	ld de, ACT_FACING
	call GetCurPtrPlusDE
	ld [hl], a
	ret

MoveActorTowardLinkSlow:
	call ReadCurActorFacing
	and a
	jr z, .right
	ld b, -1
	jr AddSignedBToActorX
.right:
	ld b, 1
	jr AddSignedBToActorX

StepActorFacingX_1px:
	call ReadCurActorFacing
	and a
	jr z, .r
	ld b, -1
	jr AddSignedBToActorX
.r:
	ld b, 1
	jr AddSignedBToActorX

StepActorFacingX_2px:
	call ReadCurActorFacing
	and a
	jr z, .r
	ld b, -2
	jr AddSignedBToActorX
.r:
	ld b, 2

AddSignedBToActorX:
	ld de, ACT_XLO
	call GetCurPtrPlusDE
	ld c, [hl]
	inc hl
	ld d, [hl]
	bit 7, b
	jr nz, .neg
	ld a, c
	add a, b
	ld e, a
	ld a, d
	adc 0
	ld d, a
	cp 4
	jr nc, .clampMax
	jr .store
.clampMax:
	ld de, ROOM_WIDTH_PX - 24
	jr .store
.neg:
	ld a, c
	add a, b
	ld e, a
	ld a, d
	adc $FF
	ld d, a
	jr c, .chkMinX
	ld de, 16
	jr .store
.chkMinX:
	and a
	jr nz, .store
	ld a, e
	cp 16
	jr nc, .store
	ld de, 16
.store:
	; For grounded enemies (Bot..Npc), reject X moves into COLL_SOLID walls
	push de
	ld de, ACT_TYPE
	call GetCurPtrPlusDE
	ld a, [hl]
	cp ENT_BUBBLE
	jr z, .commitX
	cp ENT_BEAM
	jr z, .commitX
	cp ENT_ENEMY_BOLT
	jr z, .commitX
	ld de, ACT_Y
	call GetCurPtrPlusDE
	ld a, [hl]
	sub 12
	ld b, a ; B = torso Y
	pop de
	push de
	ld a, e
	add a, 8
	ld e, a
	ld a, d
	adc 0
	ld d, a
	call GetCollisionAtPixel
	cp COLL_SOLID
	jr nz, .commitX
	pop de
	ret
.commitX:
	ld de, ACT_XLO
	call GetCurPtrPlusDE
	pop de
	ld [hl], e
	inc hl
	ld [hl], d
	ret

UpdateActorGravityFloor:
	ld de, ACT_VY
	call GetCurPtrPlusDE
	ld b, [hl] ; signed B = ACT_VY
	call ReadCurActorAnim
	and 3
	jr nz, .applyY
	inc b
	bit 7, b
	jr nz, .saveVy
	ld a, b
	cp 3
	jr c, .saveVy
	ld b, 3
.saveVy:
	push bc
	ld de, ACT_VY
	call GetCurPtrPlusDE
	pop bc
	ld [hl], b

.applyY:
	ld de, ACT_Y
	call GetCurPtrPlusDE
	ld a, [hl]
	ld c, a ; save old Y
	add a, b
	bit 7, b
	jr nz, .rising
	cp 128
	jr c, .checkTile
	ld a, 128
	jr .checkTile
.rising:
	; Clamp top Y >= 32 without underflow wrap
	cp c
	jr nc, .clampTop
	cp 32
	jr nc, .storeRiseY
.clampTop:
	ld a, 32
.storeRiseY:
	ld [hl], a
	ret

.checkTile:
	ld [hl], a
	ld b, a
	push hl
	ld de, ACT_XLO
	call GetCurPtrPlusDE
	ld a, [hli]
	add a, 8
	ld e, a
	ld a, [hl]
	adc 0
	ld d, a
	call GetCollisionAtPixel
	pop hl
	and a
	ret z
	; Landed on floor/platform
	ld a, [hl]
	and $F0
	ld [hl], a
	ld de, ACT_VY
	call GetCurPtrPlusDE
	ld [hl], 0
	ret

; Checks Sword AABB against Actor [ACT_X - 4 .. ACT_X + 20], [ACT_Y - 30 .. ACT_Y]
CheckSwordBoxOverlapActor:
	ld de, ACT_XLO
	call GetCurPtrPlusDE
	ld e, [hl]
	inc hl
	ld d, [hl]
	inc hl
	ld c, [hl] ; C = Actor feet Y

	; Check Sword R >= Actor X - 2
	ld a, e
	sub 2
	ld l, a
	ld a, d
	sbc 0
	ld h, a
	jr nc, .lOk
	ld hl, 0
.lOk:
	ld a, [wSwordBoxR + 1]
	cp h
	jr c, .noHit
	jr nz, .chkLeft
	ld a, [wSwordBoxR]
	cp l
	jr c, .noHit
.chkLeft:
	; Check Sword L <= Actor X + 18
	ld hl, 18
	add hl, de
	ld a, h
	ld b, a
	ld a, [wSwordBoxX + 1]
	cp b
	jr c, .chkY
	ret nz
	ld a, l
	ld b, a
	ld a, [wSwordBoxX]
	cp b
	ret nc
.chkY:
	; Check Sword B >= Actor Y - H AND Sword T < Actor Y
	push bc
	ld de, ACT_TYPE
	call GetCurPtrPlusDE
	ld a, [hl]
	pop bc
	ld d, 16
	cp ENT_BOT
	jr z, .gotH
	cp ENT_LOWDER
	jr z, .gotH
	cp ENT_BUBBLE
	jr z, .gotH
	cp ENT_MEGMAT
	jr z, .gotH
	cp ENT_MOA
	jr z, .gotH
	cp ENT_ACHE
	jr z, .gotH
	cp ENT_GORIYA
	jr z, .gotH
	cp ENT_BAGOBAGO
	jr c, .chkTallBox
	cp ENT_LIZALFOS
	jr z, .chkTallBox
	cp ENT_LIZALFOS + 1
	jr c, .gotH
.chkTallBox:
	cp ENT_GELDARM
	jr z, .gotH72
	cp ENT_HORSEHEAD
	jr z, .gotH48
	ld d, 30
	jr .gotH
.gotH48:
	ld d, 48
	jr .gotH
.gotH72:
	ld d, 72
.gotH:
	ld a, c
	sub d
	jr nc, .topOk
	xor a
.topOk:
	ld b, a
	ld a, [wSwordBoxB]
	cp b
	jr c, .noHit
	ld a, [wSwordBoxY]
	cp c
	ret nc
	scf
	ret
.noHit:
	and a
	ret

CheckPlayerTouchesActor16:
	ld c, 14
	jr CheckPlayerTouchesActorDistC
CheckPlayerTouchesActor24:
	ld c, 24
CheckPlayerTouchesActorDistC:
	ld de, ACT_XLO
	call GetCurPtrPlusDE
	ld e, [hl]
	inc hl
	ld d, [hl]
	inc hl
	ld b, [hl] ; Actor Y
	; Check |wLinkX - ActorX| < C
	ld a, [wLinkX]
	sub e
	ld l, a
	ld a, [wLinkX + 1]
	sbc d
	ld h, a
	jr nc, .posX
	; Negate HL
	ld a, l
	cpl
	add a, 1
	ld l, a
	ld a, h
	cpl
	adc 0
	ld h, a
.posX:
	ld a, h
	and a
	ret nz
	ld a, l
	cp c
	ret nc
	; Check vertical interval overlap using Link's current height (crouch/stand/fairy)
	ld a, [wActiveBuffs]
	bit BUFF_FAIRY, a
	jr z, .notFairyH
	ld c, 12
	jr .gotH
.notFairyH:
	ld a, [wLinkState]
	cp LSTATE_CROUCH
	jr z, .crouchH
	cp LSTATE_CROUCH_STAB
	jr z, .crouchH
	ld c, LINK_STAND_H
	jr .gotH
.crouchH:
	ld c, LINK_CROUCH_H
.gotH:
	ld a, [wLinkY]
	sub b
	jr c, .linkAbove
	cp c
	ret nc
	scf
	ret
.linkAbove:
	; B - wLinkY < actor above-height (44 for 48px Horsehead, 18 default)
	cpl
	inc a
	ld c, a
	ld de, ACT_TYPE
	call GetCurPtrPlusDE
	ld a, [hl]
	cp ENT_HORSEHEAD
	ld a, 44
	jr z, .cmpAboveH
	ld a, 18
.cmpAboveH:
	ld b, a
	ld a, c
	cp b
	ret nc
	scf
	ret

; Checks if Horsehead's extended mace thrust (ACT_STATE == 2) strikes Link
CheckHorseheadMaceHitsLink:
	push bc
	ld de, ACT_FACING
	call GetCurPtrPlusDE
	ld c, [hl] ; C = ACT_FACING (0=right, 1=left)
	ld de, ACT_XLO
	call GetCurPtrPlusDE
	ld e, [hl]
	inc hl
	ld d, [hl]
	inc hl
	ld b, [hl] ; B = Actor feet Y
	ld a, c
	pop bc
	and a
	jr z, .maceRight
	; Facing left: mace hits when wLinkX in [ACT_X - 29 .. ACT_X - 3] (ACT_X - wLinkX in [3..29])
	ld a, e
	ld hl, wLinkX
	sub [hl]
	ld e, a
	ld a, d
	inc hl
	sbc [hl]
	ret c
	ret nz
	jr .chkMaceDist
.maceRight:
	; Facing right: mace hits when wLinkX in [ACT_X + 3 .. ACT_X + 29] (wLinkX - ACT_X in [3..29])
	ld a, [wLinkX]
	sub e
	ld e, a
	ld a, [wLinkX + 1]
	sbc d
	ret c
	ret nz
.chkMaceDist:
	ld a, e
	cp 3
	ret c
	cp 30
	ret nc
	; Vertical mace box: [ACT_Y - 28 .. ACT_Y - 18]
	ld a, b
	sub 28
	ld d, a ; D = mace top
	ld a, [wLinkY]
	cp d
	ret c
	ret z ; wLinkY <= maceTop -> jumped over
	ld a, [wActiveBuffs]
	bit BUFF_FAIRY, a
	jr z, .maceNotFairy
	ld c, 12
	jr .maceGotH
.maceNotFairy:
	ld a, [wLinkState]
	cp LSTATE_CROUCH
	jr z, .maceCrouch
	cp LSTATE_CROUCH_STAB
	jr z, .maceCrouch
	ld c, LINK_STAND_H
	jr .maceGotH
.maceCrouch:
	ld c, LINK_CROUCH_H
.maceGotH:
	ld a, [wLinkY]
	sub c
	jr nc, .mLinkTopOk
	xor a
.mLinkTopOk:
	ld e, a ; E = Link top
	ld a, b
	sub 18 ; mace bottom
	cp e
	ret c
	ret z ; Link top >= mace bottom -> ducked under!
	ld b, 16
	jp ApplyEnemyHitToLink

SECTION "EnemyTrampolines2", ROM0

; =============================================================================
; RenderActors: Draws all active actors using PushOamSprite (trampoline to BANK_CODE_AI)
; =============================================================================
RenderActors::
	call BeginActorOam
	ldh a, [hCurRomBank]
	push af
	ld a, BANK_CODE_AI
	SetRomBank
	call RenderActorsBanked
	pop af
	SetRomBank
	ret

; Returns A=1 (nz) if Link is touching a ready Town NPC/Wizard, else A=0 (z)
IsLinkTouchingTalkableNpc::
	ldh a, [hCurRomBank]
	push af
	ld a, BANK_CODE_AI
	SetRomBank
	call IsLinkTouchingTalkableNpcBanked
	ld b, a
	pop af
	SetRomBank
	ld a, b
	and a
	ret

; Flushes any active ENT_DEATH_POOF XP popups into wPendingXp (called on room/scene exit)
FlushDeathPoofXp::
	ld hl, wActors
	ld b, MAX_ACTORS
.loop:
	ld a, [hl]
	cp ENT_DEATH_POOF
	jr nz, .next
	push hl
	push bc
	ld de, ACT_XSUB
	add hl, de
	ld e, [hl]
	inc hl
	ld d, [hl]
	ld a, d
	or e
	jr z, .noXp
	xor a
	ld [hld], a
	ld [hl], a
	call AddXp
.noXp:
	pop bc
	pop hl
.next:
	ld de, ACTOR_STRIDE
	add hl, de
	dec b
	jr nz, .loop
	ret

SECTION "EnemyRenderBanked", ROMX, BANK[BANK_CODE_AI]

; Returns A=1 if Link is within talk range of a ready Town NPC/Wizard, else 0
IsLinkTouchingTalkableNpcBanked:
	ld hl, wActors
	ld b, MAX_ACTORS
.loop:
	push bc
	push hl
	ld a, [hl] ; ACT_TYPE
	cp ENT_TOWN_WIZARD
	jr z, .checkReady
	cp ENT_TOWN_NPC
	jr nz, .next
.checkReady:
	ld a, l
	ld [wCurActorPtr], a
	ld a, h
	ld [wCurActorPtr + 1], a

	; Street door-opening NPCs (Healers & Quest door-openers) must finish exiting doorway
	call IsCurNpcDoorOpener
	jr nz, .chkTouch
	ld de, ACT_SPAWN
	call GetCurPtrPlusDE
	ld a, [hl]
	cp 5
	jr nz, .next
.chkTouch:
	call CheckPlayerTouchesActor24
	jr nc, .next
	pop hl
	pop bc
	ld a, 1
	ret
.next:
	pop hl
	ld a, l
	add ACTOR_STRIDE
	ld l, a
	jr nc, .nc
	inc h
.nc:
	pop bc
	dec b
	jr nz, .loop
	xor a
	ret

; Handles Rauru door-opening ladies (ACT_SPAWN 0..15); returns A=1 if handled, 0 if outside & idle
; 0: inside, wait for Link (48px) -> open door (L)
; 1: flush open door (R), begin walking out
; 2: walk 24px out -> pause briefly
; 3: wait pause -> close door behind her (L)
; 4: flush closed door (R)
; 5: outside & idle (door locked; returns A=0 for .townTalk; .talkNow sets state 6)
; 6: after dialog closes -> face door, begin walking right up to closed door
; 7: walk up to closed door -> pause briefly
; 8: wait pause -> open door (L)
; 9: flush open door (R) -> pause briefly
; 10: wait pause -> face door, begin stepping inside
; 11: step inside open doorway -> param 3 unlocks building & despawns; param 2 unlocks door & waits (state 12)
; 12: Healing Lady inside with door open (wRauruDoorState bit 0) -> wait for Link or timeout
; 13: timeout -> flush closed door (R) -> state 14
; 14: inside behind closed door cooldown -> reset to 0 when timer expires or Link walks away
; 15: wait inside while Link completes inline healing sequence (wRauruHealState != 0)
HandleRauruDoorLadyBanked:
	ld de, ACT_SPAWN
	call GetCurPtrPlusDE
	ld a, [hl]
	and a
	jr z, .doorWait
	cp 1
	jr z, .doorOpenOutFlushR
	cp 2
	jp z, .doorWalkOut
	cp 3
	jp z, .doorCloseBehind
	cp 4
	jp z, .doorCloseFlushR
	cp 5
	jr z, .doorIdleOutside
	cp 6
	jp z, .doorWalkToDoorStart
	cp 7
	jp z, .doorWalkToDoor
	cp 8
	jp z, .doorReopenIn
	cp 9
	jp z, .doorReopenFlushR
	cp 10
	jp z, .doorStepInPause
	cp 11
	jp z, .doorWalkIn
	cp 12
	jp z, .doorWaitLinkIn
	cp 13
	jp z, .doorTimeoutFlushR
	cp 14
	jp z, .doorInsideCooldown
	cp 15
	jp z, .doorWaitHealDone
.doorIdleOutside:
	xor a
	ret

.doorWait:
	ld a, [wColStreamPending]
	and a
	jr nz, .handled
	ld c, 48
	call CheckPlayerTouchesActorDistC
	jr nc, .handled
	call AnchorRauruDoorLady
	ld a, 1
	call DoorLadyStartTileOp
	call FaceActorTowardLink
	ld de, ACT_TIMER
	call GetCurPtrPlusDE
	ld [hl], 24 ; Walk 24px out of doorway
	ld de, ACT_SPAWN
	call GetCurPtrPlusDE
	ld [hl], 1
.handled:
	ld a, 1
	ret

.doorOpenOutFlushR:
	ld a, [wColStreamPending]
	and a
	jr nz, .handled
	call DoorLadyFlushRightCol
	ld de, ACT_SPAWN
	call GetCurPtrPlusDE
	ld [hl], 2
	ld de, ACT_STATE
	call GetCurPtrPlusDE
	set 0, [hl]
	jr .handled

.doorWalkOut:
	call DoorLadyStepWalk
	jr nc, .handled
	ld de, ACT_STATE
	call GetCurPtrPlusDE
	res 0, [hl]
	ld de, ACT_TIMER
	call GetCurPtrPlusDE
	ld [hl], 8 ; Brief pause outside before closing door behind her
	ld de, ACT_SPAWN
	call GetCurPtrPlusDE
	ld [hl], 3
	jr .handled

.doorCloseBehind:
	ld de, ACT_TIMER
	call GetCurPtrPlusDE
	ld a, [hl]
	and a
	jr z, .closeNow
	dec [hl]
	jr .handled
.closeNow:
	ld a, [wColStreamPending]
	and a
	jr nz, .handled
	xor a ; Closed door (37, 38, 39)
	call DoorLadyStartTileOp
	ld de, ACT_SPAWN
	call GetCurPtrPlusDE
	ld [hl], 4
	jr .handled

.doorCloseFlushR:
	ld a, [wColStreamPending]
	and a
	jr nz, .handled
	call DoorLadyFlushRightCol
	ld de, ACT_SPAWN
	call GetCurPtrPlusDE
	ld [hl], 5
	jr .handled

.doorWalkToDoorStart:
	call DoorLadyFaceDoorAndGetDist
	cp 13
	jr c, .alreadyAtDoor
	sub 12
	ld de, ACT_TIMER
	call GetCurPtrPlusDE
	ld [hl], a ; Walk up to 12px outside closed door first
	ld de, ACT_STATE
	call GetCurPtrPlusDE
	set 0, [hl]
	ld de, ACT_SPAWN
	call GetCurPtrPlusDE
	ld [hl], 7
	jp .handled
.alreadyAtDoor:
	ld de, ACT_STATE
	call GetCurPtrPlusDE
	res 0, [hl]
	ld de, ACT_TIMER
	call GetCurPtrPlusDE
	ld [hl], 0
	ld de, ACT_SPAWN
	call GetCurPtrPlusDE
	ld [hl], 8
	jp .handled

.doorWalkToDoor:
	call DoorLadyStepWalk
	jp nc, .handled
	ld de, ACT_STATE
	call GetCurPtrPlusDE
	res 0, [hl]
	ld de, ACT_TIMER
	call GetCurPtrPlusDE
	ld [hl], 6 ; Brief pause at closed door before opening
	ld de, ACT_SPAWN
	call GetCurPtrPlusDE
	ld [hl], 8
	jp .handled

.doorReopenIn:
	ld de, ACT_TIMER
	call GetCurPtrPlusDE
	ld a, [hl]
	and a
	jr z, .openDoorNow
	dec [hl]
	jp .handled
.openDoorNow:
	ld a, [wColStreamPending]
	and a
	jp nz, .handled
	ld a, 1 ; Open door (40, 41, 41)
	call DoorLadyStartTileOp
	ld de, ACT_SPAWN
	call GetCurPtrPlusDE
	ld [hl], 9
	jp .handled

.doorReopenFlushR:
	ld a, [wColStreamPending]
	and a
	jp nz, .handled
	call DoorLadyFlushRightCol
	ld de, ACT_TIMER
	call GetCurPtrPlusDE
	ld [hl], 8 ; Brief pause after door opens before stepping inside
	ld de, ACT_SPAWN
	call GetCurPtrPlusDE
	ld [hl], 10
	jp .handled

.doorStepInPause:
	ld de, ACT_TIMER
	call GetCurPtrPlusDE
	ld a, [hl]
	and a
	jr z, .startStepIn
	dec [hl]
	jp .handled
.startStepIn:
	call DoorLadyFaceDoorAndGetDist
	and a
	jr z, .finishDoorLadyIn
	ld de, ACT_TIMER
	call GetCurPtrPlusDE
	ld [hl], a ; Walk remaining distance into open doorway
	ld de, ACT_STATE
	call GetCurPtrPlusDE
	set 0, [hl]
	ld de, ACT_SPAWN
	call GetCurPtrPlusDE
	ld [hl], 11
	jp .handled

.doorWalkIn:
	call DoorLadyStepWalk
	jp nc, .handled
.finishDoorLadyIn:
	call AnchorRauruDoorLady
	ld de, ACT_STATE
	call GetCurPtrPlusDE
	res 0, [hl]
	call GetTownNpcSpec
	inc hl
	inc hl
	ld a, [hl]
	and $0F
	cp 4
	jr nz, .healLadyInside
	; Quest Door-Opener (kind 4): unlock if condition met, else close door behind her
	call IsQuestDoorConditionMet
	jr nc, .questDoorCloseBehind
	ld a, [wCurrentTown]
	call BitMaskA
	ld b, a
	ld a, [wTownDoorOpenMask]
	or b
	ld [wTownDoorOpenMask], a
	call KillCurActorSilent
	jp .handled
.questDoorCloseBehind:
	ld a, [wColStreamPending]
	and a
	jp nz, .handled
	xor a
	call DoorLadyStartTileOp
	ld de, ACT_SPAWN
	call GetCurPtrPlusDE
	ld [hl], 13
	jp .handled
.healLadyInside:
	; Healer Lady (kind 1 = Life, kind 2 = Magic): keep door open for Link to follow inside
	dec a ; 0=Life, 1=Magic
	ld [wRauruHealMode], a
	ld a, [wCurrentRoom]
	ld [wHealDoorRoom], a
	ld de, ACT_XSUB
	call GetCurPtrPlusDE
	ld a, [hl]
	ld [wHealDoorCol], a
	ld a, [wRauruDoorState]
	or 1
	ld [wRauruDoorState], a
	ld de, ACT_SPAWN
	call GetCurPtrPlusDE
	ld [hl], 12
	jp .handled

.doorWaitLinkIn:
	ld a, [wRauruHealState]
	and a
	jr z, .chkLinkNearOpenDoor
	ld de, ACT_SPAWN
	call GetCurPtrPlusDE
	ld [hl], 15
	jp .handled
.chkLinkNearOpenDoor:
	; Keep door open while Link is within +-80px of doorway
	call GetDistLinkToCurDoorX
	ld a, h
	and a
	jr nz, .timeoutCloseDoor
	ld a, l
	cp 80
	jp c, .handled
.timeoutCloseDoor:
	ld a, [wColStreamPending]
	and a
	jp nz, .handled
	ld a, [wRauruDoorState]
	res 0, a
	ld [wRauruDoorState], a
	xor a
	call DoorLadyStartTileOp
	ld de, ACT_SPAWN
	call GetCurPtrPlusDE
	ld [hl], 13
	jp .handled

.doorTimeoutFlushR:
	ld a, [wColStreamPending]
	and a
	jp nz, .handled
	call DoorLadyFlushRightCol
	ld de, ACT_TIMER
	call GetCurPtrPlusDE
	ld [hl], 180
	ld de, ACT_SPAWN
	call GetCurPtrPlusDE
	ld [hl], 14
	jp .handled

.doorInsideCooldown:
	; Reset immediately once Link walks >= 56px away from doorway
	call GetDistLinkToCurDoorX
	ld a, h
	and a
	jr nz, .resetLady
	ld a, l
	cp 56
	jr nc, .resetLady
.tickCooldown:
	ld de, ACT_TIMER
	call GetCurPtrPlusDE
	dec [hl]
	jp nz, .handled
.resetLady:
	ld de, ACT_SPAWN
	call GetCurPtrPlusDE
	ld [hl], 0
	jp .handled

.doorWaitHealDone:
	ld a, [wRauruHealState]
	and a
	jp nz, .handled
	ld de, ACT_TIMER
	call GetCurPtrPlusDE
	ld [hl], 180
	ld de, ACT_SPAWN
	call GetCurPtrPlusDE
	ld [hl], 14
	jp .handled

; Returns HL = abs(wLinkX - ACT_XSUB * 16)
GetDistLinkToCurDoorX:
	ld de, ACT_XSUB
	call GetCurPtrPlusDE
	ld l, [hl]
	ld h, 0
	add hl, hl
	add hl, hl
	add hl, hl
	add hl, hl ; HL = doorX
	ld a, [wLinkX]
	sub l
	ld l, a
	ld a, [wLinkX + 1]
	sbc h
	ld h, a
	ret nc
	xor a
	sub l
	ld l, a
	ld a, 0
	sbc h
	ld h, a
	ret

; Sets ACT_FACING toward fixed doorway (0=right, 1=left) and returns A = pixel distance (clamped to 255)
DoorLadyFaceDoorAndGetDist:
	ld de, ACT_XSUB
	call GetCurPtrPlusDE
	ld l, [hl]
	ld h, 0
	add hl, hl
	add hl, hl
	add hl, hl
	add hl, hl ; HL = doorX
	ld b, h
	ld c, l
.gotDoorX:
	ld de, ACT_XLO
	call GetCurPtrPlusDE
	ld e, [hl]
	inc hl
	ld d, [hl]
	ld a, c
	sub e
	ld l, a
	ld a, b
	sbc d
	ld h, a
	jr c, .rightOfDoor
	xor a
	jr .storeFacing
.rightOfDoor:
	ld a, l
	cpl
	add a, 1
	ld l, a
	ld a, h
	cpl
	adc 0
	ld h, a
	ld a, 1
.storeFacing:
	push hl
	ld de, ACT_FACING
	call GetCurPtrPlusDE
	ld [hl], a
	pop hl
	ld a, h
	and a
	jr z, .distByte
	ld a, 255
	ret
.distByte:
	ld a, l
	ret

; Anchors door lady ACT_XLO/HI and ACT_XSUB to her TownNpcSpecTable doorCol
AnchorRauruDoorLady:
	call GetTownNpcSpec
	ld de, 4
	add hl, de
	ld c, [hl] ; doorCol
	ld l, c
	ld h, 0
	add hl, hl
	add hl, hl
	add hl, hl
	add hl, hl
	ld d, h
	ld e, l ; DE = doorCol * 16
.storeAnchor:
	push de
	ld de, ACT_XSUB
	call GetCurPtrPlusDE
	ld [hl], c
	ld de, ACT_XLO
	call GetCurPtrPlusDE
	pop de
	ld [hl], e
	inc hl
	ld [hl], d
	ret

; Sets wRoomBuffer door tiles (A=1 open, A=0 closed) at ACT_XSUB, streams left 8x8 col, plays SFX_DOOR
DoorLadyStartTileOp:
	push af
	ld de, ACT_XSUB
	call GetCurPtrPlusDE
	ld c, [hl]
	pop af
RauruDoorStartTileOpColC:
	push bc
	call SetRauruDoorTiles
	pop bc
	sla c
	call TryStreamTileColumnC
	ld a, SFX_DOOR
	jp PlaySfx

; Streams right 8x8 tile col for door at ACT_XSUB
DoorLadyFlushRightCol:
	ld de, ACT_XSUB
	call GetCurPtrPlusDE
	ld c, [hl]
RauruDoorFlushRightColC:
	sla c
	inc c
	jp TryStreamTileColumnC

; Steps walking door lady 1px every 2nd frame; returns Carry set when ACT_TIMER reaches 0
DoorLadyStepWalk:
	ld de, ACT_STATE
	call GetCurPtrPlusDE
	set 0, [hl]
	call ReadCurActorAnim
	and 1
	jr nz, .notDone
	call StepActorFacingX_1px
	ld de, ACT_TIMER
	call GetCurPtrPlusDE
	dec [hl]
	jr nz, .notDone
	scf
	ret
.notDone:
	and a
	ret

; Sets metatile column C rows 5..7 in wRoomBuffer to open (A!=0 -> 40,41,41) or closed (A=0 -> 37,38,39)
SetRauruDoorTiles:
	push af
	ld l, c
	ld h, 0
	ld d, h
	ld e, l
	add hl, hl
	add hl, hl
	add hl, hl
	add hl, de ; *9
	ld de, wRoomBuffer + 5
	add hl, de
	pop af
	and a
	jr nz, .open
	ld a, 37 ; Closed Door Top
	ld [hli], a
	ld a, 38 ; Closed Door Mid
	ld [hli], a
	ld a, 39 ; Closed Door Bot
	ld [hl], a
	ret
.open:
	ld a, 40 ; Open Door Top
	ld [hli], a
	ld a, 41 ; Open Door Black
	ld [hli], a
	ld [hl], a
	ret

; Queues 8x8 column C for VBlank VRAM flush if visible [camTileX .. camTileX + 21]
TryStreamTileColumnC:
	call GetCamTileX
	ld b, a
	ld a, c
	sub b
	cp 22
	ret nc
	call BuildTileColumn
	ld a, 1
	ld [wColStreamPending], a
	ret

; Patches already-unlocked town doors into wRoomBuffer on room entry (no-op wrapper; handled in BANK_TOWNS)
PatchRauruUnlockedDoorsInBuffer::
	ret

; Drives inline Town Healing/Magic House sequence (wRauruHealState 1..9) in BANK_CODE_AI
; wRauruHealMode 0 = Life, 1 = Magic; doorway column is [wHealDoorCol]
UpdateRauruHealSequenceBanked::
	ld a, [wRauruHealState]
	cp 1
	jr z, .healWalkIn
	cp 2
	jr z, .healCloseBehind
	cp 3
	jr z, .healCloseFlushR
	cp 4
	jp z, .healInsidePause
	cp 5
	jp z, .healOpenOut
	cp 6
	jp z, .healOpenOutFlushR
	cp 7
	jp z, .healWalkOut
	cp 8
	jp z, .healExitClose
	cp 9
	jp z, .healExitFlushR
	xor a
	ld [wRauruHealState], a
	ret

.healWalkIn:
	ld a, [wHealDoorCol]
	ld l, a
	ld h, 0
	add hl, hl
	add hl, hl
	add hl, hl
	add hl, hl ; HL = doorX = wHealDoorCol * 16
	ld a, [wLinkX + 1]
	cp h
	jr c, .walkRightIn
	jr nz, .walkLeftIn
	ld a, [wLinkX]
	cp l
	jr z, .arrivedIn
	jr nc, .walkLeftIn
.walkRightIn:
	xor a
	jp StepLinkHealXDirA
.walkLeftIn:
	ld a, 1
	jp StepLinkHealXDirA
.arrivedIn:
	xor a
	ld [wLinkVelXLo], a
	ld [wLinkVelXHi], a
	ld a, 2
	ld [wRauruHealState], a
	ret

.healCloseBehind:
	ld a, [wColStreamPending]
	and a
	ret nz
	call GetRauruHealDoorColC
	xor a
	call RauruDoorStartTileOpColC
	ld a, 3
	ld [wRauruHealState], a
	ret

.healCloseFlushR:
	ld a, [wColStreamPending]
	and a
	ret nz
	call GetRauruHealDoorColC
	call RauruDoorFlushRightColC
	ld a, 20
	ld [wRauruHealTimer], a
	ld a, 4
	ld [wRauruHealState], a
	ret

.healInsidePause:
	ld hl, wRauruHealTimer
	dec [hl]
	ret nz
	ld a, [wRauruHealMode]
	and a
	jr nz, .restoreMagic
	ld a, [wMaxHp]
	ld [wHp], a
	ld b, 1 ; WH[1]: "I CAN RESTORE YOUR LIFE."
	jr .finishRestore
.restoreMagic:
	ld a, [wMaxMp]
	ld [wMp], a
	ld b, 3 ; WH[3]: "I CAN GIVE YOU MAGIC. COME BACK ANYTIME."
.finishRestore:
	ld a, [wCurrentTown]
	cp 4
	ld a, b
	jr c, .healMsgOk
	add a, 52 ; EH[1]: "REVIVED!", EH[3]: "HOW ABOUT THAT? ITS MY SPECIAL MEDICINE."
.healMsgOk:
	push af
	ld a, 1
	ld [wHudDirty], a
	ld a, SFX_CONFIRM
	call PlaySfx
	pop af
	call TriggerNesMsgA
	ld a, 5
	ld [wRauruHealState], a
	ret

.healOpenOut:
	ld a, [wColStreamPending]
	and a
	ret nz
	call GetRauruHealDoorColC
	ld a, 1
	call RauruDoorStartTileOpColC
	ld a, 6
	ld [wRauruHealState], a
	ret

.healOpenOutFlushR:
	ld a, [wColStreamPending]
	and a
	ret nz
	call GetRauruHealDoorColC
	call RauruDoorFlushRightColC
	ld a, [wHealDoorCol]
	ld l, a
	ld h, 0
	add hl, hl
	add hl, hl
	add hl, hl
	add hl, hl
	ld a, l
	ld [wLinkX], a
	ld a, h
	ld [wLinkX + 1], a
	xor a
	ld [wLinkVelXHi], a
	ld a, 128
	ld [wLinkY], a
	ld a, [wRauruHealDir]
	ld [wLinkFacing], a
	ld a, 1
	ld [wLinkVelXLo], a
	ld a, 16
	ld [wRauruHealTimer], a
	ld a, 7
	ld [wRauruHealState], a
	ret

.healWalkOut:
	ld a, [wRauruHealDir]
	call StepLinkHealXDirA
	ld hl, wRauruHealTimer
	dec [hl]
	ret nz
	xor a
	ld [wLinkVelXLo], a
	ld a, 8
	ld [wRauruHealState], a
	ret

.healExitClose:
	ld a, [wColStreamPending]
	and a
	ret nz
	call GetRauruHealDoorColC
	xor a
	call RauruDoorStartTileOpColC
	ld a, 9
	ld [wRauruHealState], a
	ret

.healExitFlushR:
	ld a, [wColStreamPending]
	and a
	ret nz
	call GetRauruHealDoorColC
	call RauruDoorFlushRightColC
	xor a
	ld [wRauruHealState], a
	ld [wLinkVelXLo], a
	ld [wLinkVelXHi], a
	ret

GetRauruHealDoorColC:
	ld a, [wHealDoorCol]
	ld c, a
	ret

; Steps Link 1px in direction A (0=right, 1=left) and ticks walk animation
StepLinkHealXDirA:
	ld [wLinkFacing], a
	and a
	jr nz, .decX
	ld a, [wLinkX]
	add 1
	ld [wLinkX], a
	ld a, [wLinkX + 1]
	adc 0
	ld [wLinkX + 1], a
	jr .tickAnim
.decX:
	ld a, [wLinkX]
	sub 1
	ld [wLinkX], a
	ld a, [wLinkX + 1]
	sbc 0
	ld [wLinkX + 1], a
.tickAnim:
	ld a, 1
	ld [wLinkVelXLo], a
	ld hl, wLinkAnimTimer
	inc [hl]
	ret

RenderActorsBanked:
	ld hl, wActors
	ld b, MAX_ACTORS
.rLoop:
	push bc
	push hl
	ld a, [hl]
	and a
	jr z, .rNext

	ld a, l
	ld [wCurActorPtr], a
	ld a, h
	ld [wCurActorPtr + 1], a

	call RenderSingleActor

.rNext:
	pop hl
	ld a, l
	add ACTOR_STRIDE
	ld l, a
	jr nc, .nc
	inc h
.nc:
	pop bc
	dec b
	jr nz, .rLoop
	ret

RenderSingleActor:
	; Check flash blink
	ld de, ACT_FLASH
	call GetCurPtrPlusDE
	ld a, [hl]
	and 2
	jr z, .noFlashPal
	ld a, OAM_PAL1
	jr .havePal
.noFlashPal:
	xor a
.havePal:
	ld b, a
	ldh a, [hPlayfieldBgp]
	cp PAL_BG_UNLIT_CAVE
	jr nz, .storePal
	ld a, b
	xor OAM_PAL1 ; Unlit cave enemies use OBP1 (faint outline), flashing to OBP0 on hit
	ld b, a
.storePal:
	ld a, b
	ld [wTmpActPal], a

	; Compute screen X = ActorX - wCamX + OAM_X_OFS
	ld de, ACT_XLO
	call GetCurPtrPlusDE
	ld a, [hli]
	ld e, a
	ld d, [hl] ; DE = Actor world X
	inc hl
	ld b, [hl] ; B = Actor Y (bottom OAM Y!)

	ld a, [wCamX]
	ld l, a
	ld a, [wCamX + 1]
	ld h, a
	; ScreenX = DE - HL
	ld a, e
	sub l
	ld l, a
	ld a, d
	sbc h
	ld h, a
	jr c, .maybeLeftClip
	; Check if >= 168
	and a
	ret nz
	ld a, l
	cp SCREEN_WIDTH_PX + 8
	ret nc
	add a, OAM_X_OFS
	ld c, a ; C = Screen OAM X
	jr .onScreen
.maybeLeftClip:
	; If X between -16..-1, draw with OAM clip check? Skip if < -16
	cp $FF
	ret nz
	ld a, l
	cp -16
	ret c
	add a, OAM_X_OFS
	ld c, a
.onScreen:
	; D = bottom OAM Y = B, top OAM Y = B - 16
	ld d, b
	ld b, c ; B = OAM X, D = bottom OAM Y

	push bc
	push de
	ld de, ACT_TYPE
	call GetCurPtrPlusDE
	ld a, [hl]
	pop de
	pop bc

	call IsPalaceBossA
	jr nc, .notBossExplodeRender
	push af
	ld a, [wBossFightState]
	cp 2
	jr nz, .notBossExplodePop
	call RenderBossExplosion
	push bc
	push de
	ld de, ACT_TIMER
	call GetCurPtrPlusDE
	ld a, [hl]
	pop de
	pop bc
	cp 46
	jr c, .skipBossSpritePop
	and 2
	jr z, .skipBossSpritePop
	pop af
	jr .notBossExplodeRender
.skipBossSpritePop:
	pop af
	ret
.notBossExplodePop:
	pop af
.notBossExplodeRender:

	cp ENT_BOT
	jp z, .drawBot
	cp ENT_STALFOS
	jp z, .drawStalfos
	cp ENT_KNUCKLE_ORG
	jp z, .drawKnuckle
	cp ENT_KNUCKLE_RED
	jp z, .drawKnuckle
	cp ENT_KNUCKLE_BLU
	jp z, .drawKnuckle
	cp ENT_HORSEHEAD
	jp z, .drawHorsehead
	cp ENT_BUBBLE
	jp z, .drawSingle8x16_Bubble
	cp ENT_KEY
	jp z, .drawKey
	cp ENT_RED_JAR
	jp z, .drawJar
	cp ENT_PBAG
	jp z, .drawPbag
	cp ENT_FAIRY
	jp z, .drawFairy
	cp ENT_LOCKED_DOOR
	jp z, .drawDoor
	cp ENT_CRYSTAL
	jp z, .drawCrystal
	cp ENT_CANDLE
	jp z, .drawCandle
	cp ENT_BEAM
	jp z, .drawBeam
	cp ENT_ENEMY_BOLT
	jp z, .drawEnemyBolt
	cp ENT_TOWN_WIZARD
	jp z, .drawWizard
	cp ENT_TOWN_NPC
	jp z, .drawVillager
	cp ENT_TORCH_FLAME
	jp z, .drawTorchFlame
	cp ENT_HAMMER
	jp z, .drawHammer
	cp ENT_LOWDER
	jp z, .drawLowder
	cp ENT_WOSU
	jp z, .drawWosu
	cp ENT_MOBLIN
	jp z, .drawMoblin
	cp ENT_OCTOROK
	jp z, .drawOctorok
	cp ENT_DEELER
	jp z, .drawDeeler
	cp ENT_GELDARM
	jp z, .drawGeldarm
	cp ENT_MEGMAT
	jp z, .drawMegmat
	cp ENT_MOA
	jp z, .drawMoa
	cp ENT_DAIRA
	jp z, .drawDaira
	cp ENT_GORIYA
	jp z, .drawGoriya
	cp ENT_DEATH_POOF
	jp z, .drawDeathPoof
	cp ENT_HEART_CONT
	jp z, .drawHeartCont
	cp ENT_MAGIC_CONT
	jp z, .drawMagicCont
	cp ENT_1UP_DOLL
	jp z, .drawDoll
	cp ENT_BLUE_JAR
	jp z, .drawBlueJar
	cp ENT_KEY_ITEM
	jp z, .drawKeyItem
	cp ENT_HELMETHEAD
	jp z, .drawBoss16x32
	cp ENT_REBONACK
	jp z, .drawBoss16x32
	cp ENT_CAROCK
	jp z, .drawBoss16x32
	cp ENT_GOOMA
	jp z, .drawBoss16x32
	cp ENT_BARBA
	jp z, .drawBoss16x32
	cp ENT_FOKKA
	jp z, .drawFokka
	cp ENT_WIZROBE
	jp z, .drawWizrobe
	cp ENT_THUNDERBIRD
	jp z, .drawBoss16x32
	cp ENT_DARK_LINK
	jp z, .drawDarkLink
	cp ENT_SWORD_MASTER
	jp z, .drawWizard
	cp ENT_ACHE
	jp z, .drawAche
	cp ENT_BAGOBAGO
	jp z, .drawBagoBago
	cp ENT_MYU
	jp z, .drawMyu
	cp ENT_TEKTITE
	jp z, .drawTektite
	cp ENT_LEEVER
	jp z, .drawLeever
	cp ENT_ARULOWDER
	jp z, .drawAruLowder
	cp ENT_ZORA
	jp z, .drawZora
	cp ENT_GIROBOKKU
	jp z, .drawGirobokku
	cp ENT_BOON
	jp z, .drawBoon
	cp ENT_LIZALFOS
	jp z, .drawLizalfos
	cp ENT_ORB_SHOOTER
	jp z, DrawPalaceShooter
	cp ENT_ENERGY_ORB
	jp z, DrawPalaceOrb
	cp ENT_FALL_BLOCK
	jp z, DrawFallingBlock
	cp ENT_GP_BARRIER
	jp z, DrawPalaceBarrier
	ret

; Draws 16x16 symmetric sprite from single mirrored 8x16 tile A, X=B, Y=D, palFlags=E
.drawMirrored8x16:
	res 5, e ; clear OAM_XFLIP for left half
	call PushOamSprite
	ld c, a
	ld a, b
	add 8
	ld b, a
	set 5, e ; OAM_XFLIP for right half
	ld a, c
	jp PushOamSprite

.drawBagoBago:
	push bc
	push de
	call ReadCurActorAnim
	and 8
	ld c, a
	ld a, [wOwWorld]
	cp 2
	jr c, .bagoWh
	ld a, SPR_EH_BAGO_F1
	bit 3, c
	jr z, .bagoFrameOk
	ld a, SPR_EH_BAGO_F2
	jr .bagoFrameOk
.bagoWh:
	ld a, SPR_BAGO_F1
	bit 3, c
	jr z, .bagoFrameOk
	ld a, SPR_BAGO_F2
.bagoFrameOk:
	push af
	call ReadCurActorFacing
	and a
	ld e, OAM_PAL1
	jr nz, .bagoL
	ld e, OAM_PAL1 | OAM_XFLIP
.bagoL:
	ld a, [wTmpActPal]
	xor e
	ld e, a
	pop af
	pop hl ; D=Y
	ld d, h
	pop bc
	push af
	ld a, b
	add 4
	ld b, a
	pop af
	jp PushOamSprite

.drawMyu:
	ld a, [wTmpActPal]
	xor OAM_PAL1
	ld e, a
	ld a, SPR_MYU
	jr .drawMirrored8x16

.drawTektite:
	call ReadCurActorAnim
	and 8
	ld a, SPR_TEKTITE_F1_L
	jr z, .tekOk
	ld a, SPR_TEKTITE_F2_L
.tekOk:
	jp .draw16x16ParamPal

.drawLeever:
	push de
	push bc
	ld de, ACT_STATE
	call GetCurPtrPlusDE
	ld a, [hl]
	cp 2
	jr nz, .leevVis
	pop bc
	pop de
	ret
.leevVis:
	and a
	jr z, .leevEmrg
	call ReadCurActorAnim
	and 4
	ld a, SPR_LEEVER_S1
	jr z, .leevFrameOk
	ld a, SPR_LEEVER_S2
	jr .leevFrameOk
.leevEmrg:
	ld a, SPR_LEEVER_EMRG
.leevFrameOk:
	pop bc
	pop de
	push af
	ld a, [wTmpActPal]
	xor OAM_PAL1
	ld e, a
	pop af
	jp .drawMirrored8x16

.drawAruLowder:
	ld a, SPR_ARULOWDER_L
	jp .draw16x16ParamPal

.drawZora:
	push de
	push bc
	ld de, ACT_STATE
	call GetCurPtrPlusDE
	ld a, [hl]
	and a
	jr z, .zoraRip
	call ReadCurActorAnim
	and 8
	ld a, SPR_ZORA_F1
	jr z, .zoraFrameOk
	ld a, SPR_ZORA_F2
	jr .zoraFrameOk
.zoraRip:
	ld a, SPR_ZORA_RIPPLE
.zoraFrameOk:
	pop bc
	pop de
	push af
	ld a, [wTmpActPal]
	xor OAM_PAL1
	ld e, a
	pop af
	jp .drawMirrored8x16

.drawGirobokku:
	call ReadCurActorAnim
	and 8
	ld a, SPR_GIRO_F1
	jr z, .giroOk
	ld a, SPR_GIRO_F2
.giroOk:
	ld c, a
	ld a, [wTmpActPal]
	ld e, a
	ld a, c
	jp .drawMirrored8x16

.drawBoon:
	call ReadCurActorAnim
	and 8
	ld a, SPR_BOON_F1
	jr z, .boonOk
	ld a, SPR_BOON_F2
.boonOk:
	ld c, a
	ld a, [wTmpActPal]
	xor OAM_PAL1
	ld e, a
	ld a, c
	jp .drawMirrored8x16

.drawLizalfos:
	ld a, SPR_LIZ_TL
	ld c, SPR_LIZ_BL
	jp .draw16x32ParamPal

.drawHeartCont:
	ld a, SPR_HEART_CONT
	ld e, 0
	jp PushOamSprite
.drawMagicCont:
	ld a, SPR_HEART_CONT
	ld e, OAM_PAL1
	jp PushOamSprite
.drawBlueJar:
	ld a, SPR_JAR
	ld e, OAM_PAL1
	jp PushOamSprite
.drawDoll:
	ld a, SPR_1UP_DOLL
	ld e, 0
	jp PushOamSprite
.drawBoss16x32:
	push bc
	push de
	ld de, ACT_TYPE
	call GetCurPtrPlusDE
	ld a, [hl]
	cp ENT_THUNDERBIRD
	jr nz, .bossStatic16x32
	call ReadCurActorAnim
	and 8
	jr z, .bossStatic16x32
	ld a, SPR_THUNDER_F2_TL
	ld c, SPR_THUNDER_F2_BL
	jr .bossDraw16x32
.bossStatic16x32:
	ld a, $78
	ld c, $7C
.bossDraw16x32:
	pop de
	pop bc
	push af
	ld a, [wTmpActPal]
	xor OAM_PAL1
	ld e, a
	pop af
	jp Draw16x32Pair
.drawFokka:
	ld a, [wTmpActPal]
	xor OAM_PAL1
	ld e, a
	push bc
	push de
	ld a, d
	sub 16
	ld d, a
	ld a, SPR_FOKKA_TL
	call Draw16x16Actor
	pop de
	pop bc
	ld a, SPR_FOKKA_BOT
	jp Draw16x16Actor
.drawWizrobe:
	ld a, [wTmpActPal]
	xor OAM_PAL1
	ld e, a
	ld a, SPR_WIZROBE_TOP
	jp .drawMirrored8x16
.drawDarkLink:
	ld a, [wTmpActPal]
	xor OAM_PAL1
	ld e, a
	push bc
	push de
	ld de, ACT_VY
	call GetCurPtrPlusDE
	ld a, [hl]
	and a
	jr nz, .dlJump
	call ReadCurActorAnim
	and 8
	jr z, .dlWalk1
	ld a, $00
	ld c, $10
	jr .dlDrawPair
.dlWalk1:
	ld a, $08
	ld c, $0C
.dlDrawPair:
	pop de
	pop bc
	jp Draw16x32Pair
.dlJump:
	call ReadCurActorFacing
	pop de
	pop bc
	and a
	jr nz, .dlJumpLeft
	; Facing Right: $06 at X, $14 at X+8 with OAM_XFLIP
	set 5, e
	push bc
	push de
	ld a, $06
	call PushOamSprite
	ld a, b
	add a, 8
	ld b, a
	ld a, $14
	call PushOamSprite
	jr .dlJumpTop
.dlJumpLeft:
	; Facing Left: $14 at X, $06 at X+8
	push bc
	push de
	ld a, $14
	call PushOamSprite
	ld a, b
	add a, 8
	ld b, a
	ld a, $06
	call PushOamSprite
.dlJumpTop:
	pop de
	pop bc
	ld a, d
	sub 16
	ld d, a
	ld a, $00
	jp Draw16x16Actor
.drawKeyItem:
	ld a, SPR_KEY_ITEM
	ld e, 0
	jp PushOamSprite

.drawDeathPoof:
	push de
	ld de, ACT_STATE
	call GetCurPtrPlusDE
	ld a, [hl]
	pop de
	and a
	jr nz, .drawXpPopup
	push bc
	push de
	ld de, ACT_TIMER
	call GetCurPtrPlusDE
	ld a, [hl]
	and 4
	ld c, a ; bit 2 = frame toggle
	pop de
	pop bc
	ld e, 0
	ld a, [wSceneKind]
	cp SCENE_PALACE1
	jr z, .palPoof
	cp SCENE_CAVE
	jr z, .palPoof
	ld a, c
	and a
	jr z, .batNoFlip
	ld e, OAM_YFLIP
.batNoFlip:
	ld a, SPR_BATTLE_POOF
	jr .poofTileOk
.palPoof:
	ld a, c
	and a
	ld a, SPR_PALACE_POOF
	jr z, .poofTileOk
	ld a, SPR_PALACE_POOF2
.poofTileOk:
	call PushOamSprite
	set 5, e ; OAM_XFLIP
	push af
	ld a, b
	add a, 8
	ld b, a
	pop af
	jp PushOamSprite

.drawXpPopup:
	push de
	ld de, ACT_XSUB
	call GetCurPtrPlusDE
	ld a, [hli]
	ld h, [hl]
	ld l, a
	pop de
	; HL = 16-bit XP, B = screen X, D = screen Y
	ld c, 0 ; non-zero seen flag
	; Check 1000
	push de
	ld de, -1000
	ld a, h
	cp HIGH(1000)
	jr c, .no1000
	jr nz, .do1000
	ld a, l
	cp LOW(1000)
	jr c, .no1000
.do1000:
	add hl, de
	pop de
	ld a, SPR_XP_1
	ld e, 0
	call PushOamSprite
	ld a, b
	add a, 5
	ld b, a
	ld c, 1
	jr .chk100
.no1000:
	pop de
.chk100:
	push de
	ld de, 100
	call DivHlByDeSub
	pop de
	and a
	jr nz, .draw100
	bit 0, c
	jr z, .chk10
.draw100:
	call MapXpDigitToTile
	ld e, 0
	call PushOamSprite
	ld a, b
	add a, 5
	ld b, a
	ld c, 1
.chk10:
	push de
	ld de, 10
	call DivHlByDeSub
	pop de
	and a
	jr nz, .draw10
	bit 0, c
	jr z, .draw1
.draw10:
	call MapXpDigitToTile
	ld e, 0
	call PushOamSprite
	ld a, b
	add a, 5
	ld b, a
.draw1:
	ld a, l
	call MapXpDigitToTile
	ld e, 0
	jp PushOamSprite

.drawLowder:
	ld a, [wTmpActPal]
	ld e, a
	call ReadCurActorAnim
	and 8
	ld a, SPR_LOWDER_L1
	jr z, .ldDraw
	ld a, SPR_LOWDER_L2
.ldDraw:
	jp Draw16x16Actor

.drawEnemyBolt:
	push bc
	push de
	ld de, ACT_PARAM
	call GetCurPtrPlusDE
	ld a, [hl]
	push af
	call ReadCurActorFacing
	ld e, 0
	and a
	jr nz, .ebLeft
	set 5, e ; OAM_XFLIP
.ebLeft:
	pop af
	cp 1
	jr z, .ebSpear
	cp 2
	jr nc, .ebRock
	call ReadCurActorAnim
	and 2
	jr z, .ebBeamPalOk
	set 4, e
.ebBeamPalOk:
	ld a, SPR_BEAM
	jr .ebDraw
.ebSpear:
	ld a, SPR_SPEAR
	jr .ebDraw
.ebRock:
	call ReadCurActorAnim
	and 4
	jr z, .ebRockOk
	set 5, e ; spin rock/boomerang
.ebRockOk:
	ld a, SPR_ROCK
.ebDraw:
	pop hl ; Restore original D (Y) without clobbering E (OAM flags)
	ld d, h
	pop bc
	jp PushOamSprite

.drawMoblin:
	push bc
	push de
	ld de, ACT_PARAM
	call GetCurPtrPlusDE
	ld a, [hl]
	cp 2 ; Blue Moblin uses OBP1
	ld a, [wTmpActPal]
	jr nz, .mobPalOk
	xor OAM_PAL1
.mobPalOk:
	ld [wTmpActPal], a
	call ReadCurActorAnim
	pop de
	pop bc ; Restore X before assigning the bottom tile to C.
	and 8
	jr z, .mobF1
	ld c, SPR_MOBLIN_F2_BL
	ld a, SPR_MOBLIN_F2_TL
	jr .mobDraw
.mobF1:
	ld c, SPR_MOBLIN_F1_BL
	ld a, SPR_MOBLIN_F1_TL
.mobDraw:
	push bc
	push de
	push af
	ld a, [wTmpActPal]
	ld e, a
	pop af
	call Draw16x32Pair
	pop de
	pop bc
	; Draw held spear in front of Moblin unless just thrown (ACT_TIMER >= 68)
	push de
	call ReadCurActorTimer
	pop de
	cp 68
	ret nc
	ld a, d
	sub 10
	ld d, a
	push de
	call ReadCurActorFacing
	pop de
	ld c, a
	ld a, [wTmpActPal]
	ld e, a
	ld a, c
	and a
	jr nz, .mobSpearLeft
	set 5, e ; OAM_XFLIP
	ld a, b
	add a, 13
	ld b, a
	jr .mobSpearDraw
.mobSpearLeft:
	ld a, b
	sub 5
	ld b, a
.mobSpearDraw:
	ld a, SPR_SPEAR
	jp PushOamSprite

.drawOctorok:
	ld a, SPR_OCTOROK_L
	jp .draw16x16ParamPal

.drawDeeler:
	push bc
	push de
	ld de, ACT_STATE
	call GetCurPtrPlusDE
	ld a, [hl]
	pop de
	pop bc
	and a
	jr nz, .deelerDropDraw
	; Perched at top canopy: draw upside-down (OAM_YFLIP = $40)
	push bc
	push de
	ld a, [wTmpActPal]
	set 6, a
	ld [wTmpActPal], a
	ld a, SPR_DEELER_L
	call .draw16x16ParamPal
	pop de
	pop bc
	ret
.deelerDropDraw:
	; Draw vertical web strand from canopy (Y=56) down to spider top (D-16)
	push bc
	push de
	ld a, d
	sub 16
	ld c, a ; C = spider top Y
	ld a, 56 ; start strand Y
.webLoop:
	cp c
	jr z, .drawOneWeb
	jr nc, .webDone
.drawOneWeb:
	push af
	push bc
	push de
	ld d, a
	ld a, b
	add a, 1
	ld b, a
	ld a, [wTmpActPal]
	ld e, a
	ld a, SPR_WEB_STRAND
	call PushOamSprite
	pop de
	pop bc
	pop af
	add a, 16
	jr .webLoop
.webDone:
	pop de
	pop bc
	ld a, SPR_DEELER_L
	jp .draw16x16ParamPal

.drawMegmat:
	ld a, SPR_MEGMAT_L
	jp .draw16x16ParamPal

.drawGeldarm:
	; Tall segmented sand-worm: (4 - ACT_STATE) 2-seg SPR_GELDARM_SEG + SPR_GELDARM head
	ld a, [wTmpActPal]
	ld e, a
	ld a, b
	add a, 4 ; center 8px-wide worm in 16px actor slot
	ld b, a
	push bc
	push de
	ld de, ACT_STATE
	call GetCurPtrPlusDE
	ld a, [hl]
	pop de
	pop bc
	cp 5
	ret nc
	ld c, a
	ld a, 4
	sub c
	ld c, a ; C = number of body segment pairs (0..4)
	push bc
	push de
	call ReadCurActorAnim
	pop de
	and $10
	ld a, 0
	jr z, .geldSwayInit
	ld a, 1
.geldSwayInit:
	pop bc
	ld h, a ; H = alternating sway offset (0 or 1)
	ld a, c
	and a
	jr z, .geldHead
.geldSegLoop:
	push bc
	push hl
	ld a, b
	add a, h
	ld b, a
	ld a, SPR_GELDARM_SEG
	call PushOamSprite
	pop hl
	pop bc
	ld a, h
	xor 1
	ld h, a
	ld a, d
	sub 14
	ld d, a
	dec c
	jr nz, .geldSegLoop
.geldHead:
	ld a, b
	add a, h
	ld b, a
	ld a, SPR_GELDARM
	jp PushOamSprite

.drawMoa:
	; Moas in East Hyrule / Maze Island / Palaces 4+ are invisible without the Cross!
	ld a, [wSceneKind]
	cp SCENE_PALACE1
	jr nz, .moaChkOw
	ld a, [wCurPalace]
	cp 3
	jr c, .moaVisible
	jr .moaChkCross
.moaChkOw:
	ld a, [wOwWorld]
	cp 2
	jr c, .moaVisible
.moaChkCross:
	ld a, [wKeyItems]
	bit KEYITEM_CROSS, a
	ret z
.moaVisible:
	push bc
	push de
	ld de, ACT_PARAM
	call GetCurPtrPlusDE
	ld a, [hl]
	and a
	ld a, [wTmpActPal]
	jr z, .moaPalOk
	xor OAM_PAL1
.moaPalOk:
	pop de
	ld e, a
	pop bc
	ld a, b
	add a, 4
	ld b, a
	ld a, SPR_MOA
	jp PushOamSprite

.drawAche:
	push bc
	push de
	ld de, ACT_PARAM
	call GetCurPtrPlusDE
	ld a, [hl]
	and a
	ld a, [wTmpActPal]
	jr z, .achePalOk
	xor OAM_PAL1
.achePalOk:
	ld [wTmpActPal], a
	ld de, ACT_STATE
	call GetCurPtrPlusDE
	ld a, [hl]
	pop de
	pop bc
	and a
	jr nz, .acheFlyDraw
	; Perched (folded 8x16 hanging bat)
	ld a, [wTmpActPal]
	ld e, a
	ld a, b
	add a, 4
	ld b, a
	ld a, SPR_ACHE_PERCH
	jp PushOamSprite
.acheFlyDraw:
	; Unfolded & flapping 16x16 symmetric bat (left half + X-flipped right half)
	push bc
	push de
	call ReadCurActorAnim
	pop de
	pop bc
	and $04
	ld a, SPR_ACHE_F1
	jr z, .acheFrameOk
	ld a, SPR_ACHE_F2
.acheFrameOk:
	push af
	ld a, [wTmpActPal]
	ld e, a
	pop af
	ld c, a
	call PushOamSprite
	ld a, b
	add a, 8
	ld b, a
	set 5, e
	ld a, c
	jp PushOamSprite

.drawDaira:
	ld c, SPR_DAIRA_BL
	ld a, SPR_DAIRA_TL
	jr .draw16x32ParamPal

.drawGoriya:
	push bc
	push de
	call ReadCurActorAnim
	and 8
	ld a, SPR_GORIYA_TL
	jr z, .gorFrameOk
	ld a, SPR_GORIYA_BL
.gorFrameOk:
	pop de
	pop bc
	jp .draw16x16ParamPal
.draw16x32ParamPal:
	push af
	push bc
	push de
	ld de, ACT_PARAM
	call GetCurPtrPlusDE
	ld a, [hl]
	and a
	ld a, [wTmpActPal]
	jr z, .d32PalOk
	xor OAM_PAL1
.d32PalOk:
	pop de
	ld e, a
	pop bc
	pop af
	jp Draw16x32Pair

.draw16x16ParamPal:
	push af
	push bc
	push de
	ld de, ACT_PARAM
	call GetCurPtrPlusDE
	ld a, [hl]
	and a
	ld a, [wTmpActPal]
	jr z, .d16PalOk
	xor OAM_PAL1
.d16PalOk:
	pop de
	ld e, a
	pop bc
	pop af
	jp Draw16x16Actor

.drawHammer:
	ld a, SPR_HAMMER
	jp .draw16

.drawTorchFlame:
	; Draw candelabra stand resting on top altar platform (Y=80 -> screen Y 64..79)
	push de
	push bc
	ld e, OAM_PAL1
	ld a, SPR_TORCH_STAND
	call PushOamSprite

	; Draw flickering flame directly above stand (Y=64 -> screen Y 48..63)
	ld de, ACT_PARAM
	call GetCurPtrPlusDE
	ld b, [hl]
	call ReadCurActorAnim
	add a, b
	and 8
	ld a, OAM_PAL1
	jr z, .tFrameOk
	ld a, OAM_PAL1 | OAM_XFLIP
.tFrameOk:
	pop bc
	pop de
	ld e, a
	ld a, d
	sub 16
	ld d, a
	ld a, SPR_TORCH_FLAME
	jp PushOamSprite

.drawKey:
	ld a, SPR_KEY
	jr .draw16
.drawJar:
	ld a, SPR_JAR
.draw16:
	ld e, 0
	jp PushOamSprite
.drawPbag:
	ld a, [wTmpActPal]
	xor OAM_PAL1
	ld e, a
	ld a, SPR_PBAG
	jp PushOamSprite
.drawFairy:
	push bc
	push de
	call ReadCurActorAnim
	ld c, a
	ld a, 0
	bit 2, c
	jr z, .fPal
	ld a, OAM_PAL1 ; OAM_PAL1 shimmer
.fPal:
	pop de
	ld e, a
	ld a, SPR_FAIRY
	bit 3, c
	jr z, .fFrame
	ld a, SPR_FAIRY2
.fFrame:
	pop bc
	jp PushOamSprite
.drawCrystal:
	; Hide pre-placed shrine crystal (ACT_STATE==0 && ACT_PARAM==0) until triggered;
	; draw boss drops (ACT_PARAM!=0) and active/locked shrine crystals (ACT_STATE!=0) with shimmer
	push de
	ld de, ACT_STATE
	call GetCurPtrPlusDE
	ld a, [hl]
	and a
	jr nz, .drawCryVis
	ld de, ACT_PARAM
	call GetCurPtrPlusDE
	ld a, [hl]
	and a
	jr nz, .drawCryVis
	pop de
	ret
.drawCryVis:
	call ReadCurActorAnim
	and 2
	ld a, 0
	jr z, .drawCryPalOk
	ld a, OAM_PAL1
.drawCryPalOk:
	pop de
	ld e, a
	ld a, SPR_CRYSTAL
	jp PushOamSprite
.drawCandle:
	ld a, SPR_CANDLE
	jr .draw16
.drawBeam:
	; Face beam direction (0=right -> OAM_XFLIP, 1=left -> unflipped)
	; and flicker OBP0/OBP1 every 2 frames like NES sword beam palette cycling
	push bc
	push de
	call ReadCurActorAnim
	and 2
	ld e, 0
	jr z, .beamPalOk
	ld e, OAM_PAL1
.beamPalOk:
	call ReadCurActorFacing
	and a
	jr nz, .beamLeft
	set 5, e ; OAM_XFLIP
.beamLeft:
	ld a, e
	pop de
	pop bc
	ld e, a
	ld a, SPR_BEAM
	jp PushOamSprite
.drawSingle8x16_Bubble:
	push bc
	push de
	call ReadCurActorAnim
	ld c, a
	ld a, [wTmpActPal]
	bit 2, c
	jr z, .bubPalOk
	xor OAM_PAL1
.bubPalOk:
	bit 3, c
	jr z, .bubFlipOk
	or OAM_XFLIP
.bubFlipOk:
	pop de
	pop bc
	ld e, a
	ld a, SPR_BUBBLE
	jp PushOamSprite

.drawDoor:
	; 2 stacked 8x16 sprites ($86 at bottom & top)
	ld e, 0
	ld a, SPR_DOOR
	call PushOamSprite
	ld a, d
	sub 16
	ld d, a
	ld a, SPR_DOOR
	jp PushOamSprite

.drawBot:
	push de
	push bc
	ld de, ACT_VY
	call GetCurPtrPlusDE
	ld a, [hl]
	and a
	jr nz, .botUseJump
	ld de, ACT_STATE
	call GetCurPtrPlusDE
	ld a, [hl]
	and 1
.botUseJump:
	pop bc
	pop de
	ld a, SPR_BOT_REST
	jr z, .botDraw
	ld a, SPR_BOT_JUMP
.botDraw:
	push af
	push bc
	push de
	ld de, ACT_PARAM
	call GetCurPtrPlusDE
	ld a, [hl]
	and a
	ld a, 0
	jr z, .bPal0
	ld a, OAM_PAL1
.bPal0:
	ld hl, wTmpActPal
	xor [hl]
	pop de
	pop bc
	ld e, a
	pop af
	call PushOamSprite ; Left 8x16 half of 16x16 Bit/Bot slime
	ld c, a
	ld a, b
	add a, 8
	ld b, a
	set 5, e ; OAMF_XFLIP for mirrored right half
	ld a, c
	jp PushOamSprite

.drawWosu:
	push bc
	push de
	call ReadCurActorAnim
	and 8
	ld c, SPR_WOSU_BOT1
	jr z, .dwFrame
	ld c, SPR_WOSU_BOT2
.dwFrame:
	pop de
	pop bc
	ld a, [wTmpActPal]
	ld e, a
	ld a, SPR_WOSU_TOP
	jp Draw16x32Pair

; Draws 16x32 Stalfos (top=$64/$66 at Y=D-16, bottom=$68/$6A or $F2/$F4 at Y=D)
; Inputs: B = OAM X, D = Bottom Y
.drawStalfos:
	push bc
	push de
	ld de, ACT_PARAM
	call GetCurPtrPlusDE
	ld a, [hl]
	and a
	ld a, [wTmpActPal]
	jr z, .stPalOk
	xor OAM_PAL1
.stPalOk:
	push af
	call ReadCurActorAnim
	and 8
	ld c, SPR_STALFOS + 4 ; $68, $6A walk frame 1 legs
	jr z, .stLegOk
	ld c, SPR_STALFOS_WALK2 ; $F2, $F4 walk frame 2 legs
.stLegOk:
	pop af
	ld e, a
	pop de
	pop bc
	ld a, SPR_STALFOS ; $64, $66 skull/torso
	jp Draw16x32Pair

.drawWizard:
	ld e, 0
	push bc
	push de
	ld a, SPR_WIZARD_BOT
	call Draw16x16Actor
	pop de
	pop bc
	ld a, d
	sub 16
	ld d, a
	ld a, SPR_WIZARD_TOP
	ld e, 0
	jp Draw16x16Actor

.drawVillager:
	ld a, [wSceneKind]
	cp SCENE_CASTLE
	ret z ; Zelda is rendered in North Castle BG tiles

	push bc
	push de
	cp SCENE_TOWN
	jr nz, .drawNpcVisible
	call IsCurNpcDoorOpener
	jr nz, .drawNpcVisible
.chkDoorVis:
	ld de, ACT_SPAWN
	call GetCurPtrPlusDE
	ld a, [hl]
	cp 2
	jr c, .hideDoorLady
	cp 12
	jr c, .drawNpcVisible
.hideDoorLady:
	pop de
	pop bc
	ret
.drawNpcVisible:
	call GetTownNpcSpec
	inc hl
	inc hl
	inc hl
	ld a, [hl] ; visualStyle
	cp $FF
	jr z, .hideDoorLady ; Invisible clue spot draws no OAM sprite
	add a, a
	add a, a
	ld e, a
	ld d, 0
	ld hl, TownVillagerStyles
	add hl, de
.styleReady:
	; HL -> db topTile, botStandTile, botWalkTile, palFlags
	ld a, [hli]
	ld [wTmpNpcTop], a
	ld a, [hli]
	ld c, a ; botStand
	ld a, [hli]
	ld e, a ; botWalk
	ld a, [hl]
	ld [wTmpNpcPal], a

	push bc
	push de
	ld de, ACT_STATE
	call GetCurPtrPlusDE
	ld a, [hl]
	and 1
	jr z, .useStandFrame
	call ReadCurActorAnim
	and 8
	jr z, .useStandFrame
	pop de
	pop bc
	ld a, e ; use walk frame
	jr .draw16x32Npc
.useStandFrame:
	pop de
	pop bc
	ld a, c ; use stand frame
.draw16x32Npc:
	ld [wTmpNpcBot], a
	pop de
	pop bc
	push bc
	push de
	ld a, [wTmpNpcPal]
	ld e, a
	ld a, [wTmpNpcBot]
	call Draw16x16Actor
	pop de
	pop bc
	ld a, d
	sub 16
	ld d, a
	ld a, [wTmpNpcPal]
	ld e, a
	ld a, [wTmpNpcTop]
	jp Draw16x16Actor

.drawKnuckle:
	push bc
	push de
	ld de, ACT_TYPE
	call GetCurPtrPlusDE
	ld a, [hl]
	cp ENT_KNUCKLE_ORG
	ld a, 0
	jr z, .kPal
	ld a, OAM_PAL1
.kPal:
	ld hl, wTmpActPal
	xor [hl]
	pop de
	pop bc
	ld e, a
	jp Draw16x32Knuckle

.drawHorsehead:
	; 16x48 Giant Boss (+ 8x16/16x16 Mace):
	;   Head  $78/$7A at D - 32
	;   Torso $7C/$7E (idle), $F0/$F2 (windup + $F4 behind), $FA/$FC (thrust + $F6/$F8 in front) at D - 16
	;   Legs  $80/$82 (frame 0), $EC/$EE (frame 1) at D
	ld a, [wTmpActPal]
	ld e, a

	; Bottom 16x16 Legs at D
	push bc
	push de
	ld a, [wBossFightState]
	and a
	jr z, .hhLegs0
	push de
	call ReadCurActorAnim
	pop de
	and $08
	jr z, .hhLegs0
	ld a, SPR_HORSEHEAD_LEGS1
	jr .hhDrawLegs
.hhLegs0:
	ld a, SPR_HORSEHEAD + 8
.hhDrawLegs:
	call Draw16x16Actor
	pop de
	pop bc

	; Top 16x16 Head at D - 32
	push bc
	push de
	ld a, d
	sub 32
	ld d, a
	ld a, SPR_HORSEHEAD
	call Draw16x16Actor
	pop de
	pop bc

	; Middle 16x16 Torso + Mace at D - 16
	ld a, d
	sub 16
	ld d, a
	push bc
	push de
	ld de, ACT_STATE
	call GetCurPtrPlusDE
	ld a, [hl]
	pop de
	pop bc
	cp 1
	jr z, .hhAtk1
	cp 2
	jr z, .hhAtk2

	ld a, SPR_HORSEHEAD + 4
	jp Draw16x16Actor

.hhAtk1:
	; Windup torso ($F0/$F2) + 8x16 Mace behind ($F4)
	push bc
	push de
	ld a, SPR_HORSEHEAD_ATK1
	call Draw16x16Actor
	ld de, ACT_FACING
	call GetCurPtrPlusDE
	ld a, [hl]
	pop de
	pop bc
	and a
	jr nz, .hhAtk1Left
	; Facing right: mace behind at X - 8, X-flipped
	ld a, b
	sub 8
	ld b, a
	ld a, e
	or OAM_XFLIP
	ld e, a
	ld a, SPR_HORSEHEAD_MACE1
	jp PushOamSprite
.hhAtk1Left:
	; Facing left: mace behind at X + 16, normal
	ld a, b
	add a, 16
	ld b, a
	ld a, SPR_HORSEHEAD_MACE1
	jp PushOamSprite

.hhAtk2:
	; Thrust torso ($FA/$FC) + 16x16 Mace in front ($F6/$F8)
	push bc
	push de
	ld a, SPR_HORSEHEAD_ATK2
	call Draw16x16Actor
	ld de, ACT_FACING
	call GetCurPtrPlusDE
	ld a, [hl]
	pop de
	pop bc
	and a
	jr nz, .hhAtk2Left
	; Facing right: mace extends to X + 16
	ld a, b
	add a, 16
	ld b, a
	ld a, SPR_HORSEHEAD_MACE2
	jp Draw16x16Actor
.hhAtk2Left:
	; Facing left: mace extends to X - 16
	ld a, b
	sub 16
	ld b, a
	ld a, SPR_HORSEHEAD_MACE2
	jp Draw16x16Actor

; Counts how many times DE fits into HL (returns count in A, remainder in HL)
DivHlByDeSub:
	xor a
.loop:
	push af
	ld a, h
	cp d
	jr c, .done
	jr nz, .sub
	ld a, l
	cp e
	jr c, .done
.sub:
	ld a, l
	sub e
	ld l, a
	ld a, h
	sbc a, d
	ld h, a
	pop af
	inc a
	jr .loop
.done:
	pop af
	ret

MapXpDigitToTile:
	cp 10
	jr c, .ok
	xor a
.ok:
	push hl
	push de
	ld e, a
	ld d, 0
	ld hl, XpDigitTileTable
	add hl, de
	ld a, [hl]
	pop de
	pop hl
	ret

XpDigitTileTable:
	db SPR_XP_0, SPR_XP_1, SPR_XP_2, SPR_XP_3, SPR_XP_0
	db SPR_XP_5, SPR_XP_0, SPR_XP_7, SPR_XP_0, SPR_XP_0

; Generic 16x16 pair (two 8x16 sprites): A = left tile, A+2 = right tile, B = X, D = Y, E = flags
Draw16x16Actor:
	; Check facing (0=right->XFLIP, 1=left)
	push af
	push bc
	push de
	ld de, ACT_FACING
	call GetCurPtrPlusDE
	ld a, [hl]
	pop de
	pop bc
	and a
	jr nz, .left
	; Facing Right: swap left/right + OAM_XFLIP
	ld a, e
	or OAM_XFLIP
	ld e, a
	pop af
	push af
	add a, 2
	call PushOamSprite
	ld a, b
	add a, 8
	ld b, a
	pop af
	jp PushOamSprite
.left:
	pop af
	push af
	call PushOamSprite
	ld a, b
	add a, 8
	ld b, a
	pop af
	add a, 2
	jp PushOamSprite

Draw16x32Knuckle:
	; Draw 16x16 legs ($70/$72 or $F6/$F8) at feet Y=D, then 16x16 torso/head above
	push bc
	push de
	call ReadCurActorAnim
	and 8
	ld a, SPR_KNUCKLE + 4
	jr z, .knLegOk
	ld a, SPR_KNUCKLE_WALK2
.knLegOk:
	pop de
	pop bc
	push bc
	push de
	call Draw16x16Actor
	pop de
	pop bc

	push bc
	push de
	ld de, ACT_STATE
	call GetCurPtrPlusDE
	ld a, [hl]
	pop de
	pop bc
	and 1
	jr nz, .kLow
	ld a, d
	sub 16
	ld d, a
	ld a, SPR_KNUCKLE
	jr Draw16x16Actor
.kLow:
	ld a, d
	sub 14
	ld d, a
	ld a, SPR_KNUCKLE + 8
	jr Draw16x16Actor

; Villager visual styles (0..5): db topTile, botStandTile, botWalkTile, palFlags
TownVillagerStyles:
	db SPR_MAN_TOP,    SPR_MAN_BOT1,   SPR_MAN_BOT2,   0        ; 0: Man
	db SPR_WOMAN_TOP,  SPR_WOMAN_BOT1, SPR_WOMAN_BOT2, OAM_PAL1 ; 1: Woman (Purple)
	db SPR_WOMAN_TOP,  SPR_WOMAN_BOT1, SPR_WOMAN_BOT2, 0        ; 2: Woman (Red dress / Life Healer)
	db SPR_OLDWOM_TOP, SPR_WOMAN_BOT1, SPR_WOMAN_BOT2, 0        ; 3: Old Woman (Magic Healer / Tomb)
	db SPR_MAN_TOP,    SPR_MAN_BOT1,   SPR_MAN_BOT2,   OAM_PAL1 ; 4: Old Man / Guard
	db SPR_MAN_TOP,    SPR_MAN_BOT1,   SPR_MAN_BOT1,   0        ; 5: Sleeping Man

include "town_npcs.inc"

; Shared 16x32 renderer: A = top-left tile, C = bottom-left tile, B = X, D = bottom Y, E = flags
Draw16x32Pair:
	push af
	push bc
	push de
	ld a, c
	call Draw16x16Actor
	pop de
	pop bc
	ld a, d
	sub 16
	ld d, a
	pop af
	jp Draw16x16Actor

; =============================================================================
; Banked Battle Enemy Stats, AI & Projectiles (BANK_BATTLE)
; =============================================================================
; Input: A = ACT_TYPE -> Output: DE = table offset (typeIdx * 2) for 17 battle enemy entries
BattleEnemyTableOffsetDE:
	cp ENT_BAGOBAGO
	jr c, .origIdx
	sub ENT_BAGOBAGO
	add 8
	jr .calcDe
.origIdx:
	sub ENT_MOBLIN
.calcDe:
	add a, a
	ld e, a
	ld d, 0
	ret

; Input: HL = ACT_TYPE ptr, C = param -> Output: D = HP
GetBattleEnemyHpBanked::
	ld a, [hl]
	push af
	call BattleEnemyTableOffsetDE
	ld hl, BattleEnemyHpTable
	add hl, de
	ld a, c
	and a
	jr z, .hp0
	inc hl
.hp0:
	ld d, [hl]
	pop af
	cp ENT_MOBLIN
	jr z, .chkParam2Mob
	cp ENT_LIZALFOS
	ret nz
	ld a, c
	cp 2
	ret nz
	ld d, 48
	ret
.chkParam2Mob:
	ld a, c
	cp 2
	jr nz, .chkParam3Mob
	ld d, 18
	ret
.chkParam3Mob:
	cp 3
	ret nz
	ld d, 2 ; Weak Orange Moblin (NES $22: 1 hit at ATK 1)
	ret

BattleEnemyHpTable:
	db  4, 12 ; 0: ENT_MOBLIN (0=Orange 4, 1=Red 12, 2=Blue 18, 3=Weak Orange 2)
	db  6, 12 ; 1: ENT_OCTOROK (0=Red 6, 1=Blue 12)
	db  8, 12 ; 2: ENT_DEELER (0=Red 8, 1=Blue 12)
	db  8,  8 ; 3: ENT_GELDARM
	db 10, 10 ; 4: ENT_MEGMAT
	db  8, 10 ; 5: ENT_MOA
	db 24, 32 ; 6: ENT_DAIRA (0=Orange 24, 1=Red 32)
	db 20, 28 ; 7: ENT_GORIYA (0=Red 20, 1=Blue 28)
	db 12, 16 ; 8: ENT_BAGOBAGO
	db  8,  8 ; 9: ENT_MYU
	db 24, 24 ; 10: ENT_TEKTITE
	db 16, 16 ; 11: ENT_LEEVER
	db 16, 16 ; 12: ENT_ARULOWDER
	db 20, 20 ; 13: ENT_ZORA
	db 16, 16 ; 14: ENT_GIROBOKKU
	db 16, 16 ; 15: ENT_BOON
	db 32, 40 ; 16: ENT_LIZALFOS (param 2 = 48)

; Input: A = ACT_TYPE -> Output: DE = XP
GetBattleEnemyXpBanked::
	call BattleEnemyTableOffsetDE
	ld hl, BattleEnemyXpTable
	add hl, de
	push hl
	ld de, ACT_PARAM
	call GetCurPtrPlusDE
	ld a, [hl]
	pop hl
	and a
	jr z, .xp0
	inc hl
.xp0:
	ld e, [hl]
	ld d, 0
	push de
	ld de, ACT_TYPE
	call GetCurPtrPlusDE
	ld a, [hl]
	cp ENT_MOBLIN
	jr nz, .xpDone
	ld de, ACT_PARAM
	call GetCurPtrPlusDE
	ld a, [hl]
	cp 3 ; Weak Orange Moblin (NES $22) gives 0 XP
	jr nz, .xpDone
	pop de
	ld de, 0
	ret
.xpDone:
	pop de
	ret

BattleEnemyXpTable:
	db 10, 20  ; 0: ENT_MOBLIN (0=Orange 10, 1=Red 20, 2=Blue 20)
	db 10, 20  ; 1: ENT_OCTOROK (0=Red 10, 1=Blue 20)
	db  2,  3  ; 2: ENT_DEELER (0=Red 2, 1=Blue 3)
	db  5,  5  ; 3: ENT_GELDARM
	db  5,  5  ; 4: ENT_MEGMAT
	db 10, 50  ; 5: ENT_MOA (0=Red 10, 1=Blue/Purple 50)
	db 70, 100 ; 6: ENT_DAIRA (0=Orange 70, 1=Red 100)
	db 20, 30  ; 7: ENT_GORIYA (0=Orange 20, 1=Blue 30)
	db 10, 20  ; 8: ENT_BAGOBAGO
	db 10, 10  ; 9: ENT_MYU
	db 50, 50  ; 10: ENT_TEKTITE
	db 30, 30  ; 11: ENT_LEEVER
	db 20, 20  ; 12: ENT_ARULOWDER
	db 30, 30  ; 13: ENT_ZORA
	db 50, 50  ; 14: ENT_GIROBOKKU
	db 30, 30  ; 15: ENT_BOON
	db 150, 200 ; 16: ENT_LIZALFOS

; Dispatches AI for ENT_MOBLIN..ENT_LIZALFOS in BANK_CODE_AI
UpdateBattleEnemyBanked::
	ld de, ACT_TYPE
	call GetCurPtrPlusDE
	ld a, [hl]
	cp ENT_MOBLIN
	jp z, .aiMoblin
	cp ENT_OCTOROK
	jp z, .aiOctorok
	cp ENT_DEELER
	jp z, .aiDeeler
	cp ENT_GELDARM
	jp z, .aiGeldarm
	cp ENT_MEGMAT
	jp z, .aiMegmat
	cp ENT_MOA
	jp z, .aiMoa
	cp ENT_DAIRA
	jp z, .aiDaira
	cp ENT_GORIYA
	jp z, .aiGoriya
	cp ENT_ACHE
	jp z, .aiAche
	cp ENT_BAGOBAGO
	jp z, AiBagoBago
	cp ENT_MYU
	jp z, AiMyu
	cp ENT_TEKTITE
	jp z, AiTektite
	cp ENT_LEEVER
	jp z, AiLeever
	cp ENT_ARULOWDER
	jp z, AiAruLowder
	cp ENT_ZORA
	jp z, AiZora
	cp ENT_GIROBOKKU
	jp z, AiGirobokku
	cp ENT_BOON
	jp z, AiBoon
	cp ENT_LIZALFOS
	jp z, AiLizalfos
	ret

.aiMoblin:
	call UpdateActorGravityFloor
	ld de, ACT_PARAM
	call GetCurPtrPlusDE
	ld a, [hl]
	and a
	jr z, .mobOrg
	cp 3 ; Weak Orange Moblin uses Orange Moblin ranged spacing
	jr z, .mobOrg
	ld a, 24 ; Red/Blue Moblin closes in
	jr .mobDist
.mobOrg:
	ld a, 56 ; Orange Moblin keeps ranged distance
.mobDist:
	call PaceOrApproachLinkA
	call BounceActorAtArenaEdges
	ld de, ACT_PARAM
	call GetCurPtrPlusDE
	ld a, [hl]
	cp 2
	jr z, .mobFast
	call ReadCurActorAnim
	and 1
	call z, StepActorFacingX_1px
	jr .mobThrow
.mobFast:
	call StepActorFacingX_1px
.mobThrow:
	call ReadCurActorTimer
	and a
	jr nz, .mobDec
	call FaceActorTowardLink
	ld b, -16
	ld c, 1 ; Spear
	call SpawnEnemyProjFromActor
	ld de, ACT_TIMER
	call GetCurPtrPlusDE
	ld [hl], 80
	ret
.mobDec:
	jp DecCurActorTimer

.aiOctorok:
	call UpdateActorGravityFloor
	ld de, ACT_VY
	call GetCurPtrPlusDE
	ld a, [hl]
	and a
	jr z, .octGround
	call BounceActorAtArenaEdges
	jp StepActorFacingX_1px
.octGround:
	call ReadCurActorTimer
	and a
	jr nz, .octDec
	call FaceActorTowardLink
	ld b, -8
	ld c, 2 ; Rock
	call SpawnEnemyProjFromActor
	; Jump 50/50 left or right when within 80px of Link, else toward Link
	call GetAbsDistToLinkX
	ld a, h
	and a
	jr nz, .octJumpSet
	ld a, l
	cp 80
	jr nc, .octJumpSet
	call GetBattleRngByte
	and 1
	ld de, ACT_FACING
	call GetCurPtrPlusDE
	ld [hl], a
.octJumpSet:
	call BounceActorAtArenaEdges
	ld de, ACT_VY
	call GetCurPtrPlusDE
	ld [hl], -3
	ld de, ACT_PARAM
	call GetCurPtrPlusDE
	ld a, [hl]
	and a
	ld a, 56
	jr z, .octSetT
	ld a, 38
.octSetT:
	ld de, ACT_TIMER
	call GetCurPtrPlusDE
	ld [hl], a
	ret
.octDec:
	jp DecCurActorTimer

.aiDeeler:
	; Zelda 2 Deeler: creeps slowly on canopy (ACT_STATE=0), drops vertically on web
	; strand when near Link (ACT_STATE=1, 2px/frame), then ascends (ACT_STATE=2, 1px/frame)
	ld de, ACT_STATE
	call GetCurPtrPlusDE
	ld a, [hl]
	and a
	jr nz, .deelerVertical
	; State 0: perched on canopy at Y=56, slow horizontal creep
	call ReadCurActorAnim
	and $0F
	call z, FaceActorTowardLink
	call ReadCurActorAnim
	and $03
	call z, StepActorFacingX_1px
	call BounceActorAtArenaEdges
	call ReadCurActorTimer
	and a
	jr z, .deelerChkDrop
	jp DecCurActorTimer
.deelerChkDrop:
	call GetAbsDistToLinkX ; HL = |ActorX - LinkX|
	ld a, h
	and a
	ret nz
	ld a, l
	cp 64
	ret nc
	; Within 64px of Link: 1/32 chance per frame to drop (Zelda 2 AND #$1F)
	call GetBattleRngByte
	and $1F
	ret nz
	ld de, ACT_STATE
	call GetCurPtrPlusDE
	ld [hl], 1
	ret

.deelerVertical:
	cp 1
	jr nz, .deelerAscend
	; State 1: descend vertically at 2 px/frame (remains horizontally still)
	ld de, ACT_Y
	call GetCurPtrPlusDE
	ld a, [hl]
	add a, 2
	cp 104
	jr c, .deelerStoreY
	ld a, 104
	ld [hl], a
	ld de, ACT_STATE
	call GetCurPtrPlusDE
	ld [hl], 2
	ret
.deelerStoreY:
	ld [hl], a
	ret

.deelerAscend:
	; State 2: ascend vertically at 1 px/frame (remains horizontally still)
	ld de, ACT_Y
	call GetCurPtrPlusDE
	ld a, [hl]
	dec a
	cp 57
	jr nc, .deelerStoreY
	ld a, 56
	ld [hl], a
	ld de, ACT_STATE
	call GetCurPtrPlusDE
	ld [hl], 0
	call GetBattleRngByte
	and $1F
	add a, 32
	ld de, ACT_TIMER
	call GetCurPtrPlusDE
	ld [hl], a
	ret

.aiGeldarm:
	; Rooted desert sand-worm: stays grounded and faces Link; collapses down when killed
	ld de, ACT_STATE
	call GetCurPtrPlusDE
	ld a, [hl]
	and a
	jr nz, .geldCollapse
	call UpdateActorGravityFloor
	call ReadCurActorAnim
	and $0F
	call z, FaceActorTowardLink
	ret
.geldCollapse:
	call ReadCurActorTimer
	and a
	jr z, .geldStepCollapse
	jp DecCurActorTimer
.geldStepCollapse:
	ld de, ACT_TIMER
	call GetCurPtrPlusDE
	ld [hl], 4
	ld de, ACT_STATE
	call GetCurPtrPlusDE
	inc [hl]
	ld a, [hl]
	cp 5
	ret c
	ld a, ENT_GELDARM
	call GetBattleEnemyXpBanked
	push de
	ld a, [wLargeKillCount]
	inc a
	cp 6
	jr c, .geldSaveKill
	xor a
.geldSaveKill:
	ld [wLargeKillCount], a
	pop de
	jp SetupDeathPoofWithXp

.aiMegmat:
	call UpdateActorGravityFloor
	ld de, ACT_VY
	call GetCurPtrPlusDE
	ld a, [hl]
	and a
	jr z, .megGround
	call BounceActorAtArenaEdges
	jp StepActorFacingX_1px
.megGround:
	call ReadCurActorTimer
	and a
	jr nz, .megDec
	call GetAbsDistToLinkX
	ld a, h
	and a
	jr nz, .megToward
	ld a, l
	cp 80
	jr nc, .megToward
	call GetBattleRngByte
	and 1
	ld de, ACT_FACING
	call GetCurPtrPlusDE
	ld [hl], a
	jr .megJump
.megToward:
	call FaceActorTowardLink
.megJump:
	call BounceActorAtArenaEdges
	ld de, ACT_VY
	call GetCurPtrPlusDE
	ld [hl], -3
	ld de, ACT_TIMER
	call GetCurPtrPlusDE
	ld [hl], 36
	ret
.megDec:
	jp DecCurActorTimer

.aiMoa:
	call ReadCurActorAnim
	and $1F
	call z, FaceActorTowardLink
	call BounceActorAtArenaEdges
	call ReadCurActorAnim
	and 1
	call z, StepActorFacingX_1px
	; Red Moa (param=1) shoots fireball (param=5, ReflectRequired) every 80 frames
	ld de, ACT_PARAM
	call GetCurPtrPlusDE
	ld a, [hl]
	cp 1
	jr nz, .moaBob
	call ReadCurActorTimer
	and a
	jr nz, .moaDecT
	ld b, -8
	ld c, 5 ; Fireball
	call SpawnEnemyProjFromActor
	ld de, ACT_TIMER
	call GetCurPtrPlusDE
	ld [hl], 80
	jr .moaBob
.moaDecT:
	call DecCurActorTimer
.moaBob:
	; Vertical wave around Y=72..96
	call ReadCurActorAnim
	and $10
	ld de, ACT_Y
	call GetCurPtrPlusDE
	ld a, [hl]
	jr z, .moaUp
	cp 100
	ret nc
	inc [hl]
	ret
.moaUp:
	cp 68
	ret c
	dec [hl]
	ret

.aiDaira:
	call UpdateActorGravityFloor
	ld de, ACT_PARAM
	call GetCurPtrPlusDE
	ld a, [hl]
	and a
	ld a, 24 ; Orange Daira melee
	jr z, .dairaDist
	ld a, 56 ; Red Daira ranged
.dairaDist:
	call PaceOrApproachLinkA
	call BounceActorAtArenaEdges
	call ReadCurActorAnim
	and 1
	call z, StepActorFacingX_1px
	ld de, ACT_PARAM
	call GetCurPtrPlusDE
	ld a, [hl]
	and a
	ret z ; Orange Daira is melee-only
	call ReadCurActorTimer
	and a
	jr nz, .dairaDec
	call FaceActorTowardLink
	ld b, -16
	ld c, 3 ; Axe
	call SpawnEnemyProjFromActor
	ld de, ACT_TIMER
	call GetCurPtrPlusDE
	ld [hl], 72
	ret
.dairaDec:
	jp DecCurActorTimer

.aiGoriya:
	call UpdateActorGravityFloor
	ld a, 56
	call PaceOrApproachLinkA
	call BounceActorAtArenaEdges
	call ReadCurActorAnim
	and 1
	call z, StepActorFacingX_1px
	call ReadCurActorTimer
	and a
	jr nz, .gorDec
	call FaceActorTowardLink
	ld b, -16
	ld c, 4 ; Boomerang
	call SpawnEnemyProjFromActor
	ld de, ACT_TIMER
	call GetCurPtrPlusDE
	ld [hl], 60
	ret
.gorDec:
	jp DecCurActorTimer

.aiAche:
	; 1:1 NES Zelda 2 Ache ($DB53):
	; - Pauses during hit stun (ACT_FLASH != 0)
	; - Perched at canopy (ACT_STATE=0, Y=48); on pages 1..2 (256 <= X < 768), triggers
	;   when Link is within 32px horizontally (pages 0/3 swoop immediately)
	; - Swoops with 50/50 random +-0.5 px/frame X speed and parabolic Y arc reaching
	;   floor-skim apex Y=111 in 64 frames and re-perching at Y=48 in 128 frames
	ld de, ACT_FLASH
	call GetCurPtrPlusDE
	ld a, [hl]
	and a
	ret nz

	ld de, ACT_STATE
	call GetCurPtrPlusDE
	ld a, [hl]
	and a
	jr nz, .acheSwoop

	; Check NES page (XHI = 1 or 2 -> wait for |ActorX - LinkX| < 32; page 0 or 3 -> swoop)
	ld de, ACT_XHI
	call GetCurPtrPlusDE
	ld a, [hl]
	dec a
	cp 2
	jr nc, .achePickDir

	call GetAbsDistToLinkX ; HL = |ActorX - wLinkX|
	ld a, h
	and a
	ret nz
	ld a, l
	cp 32
	ret nc

.achePickDir:
	; 50% right (0), 50% left (1) matching NES $DB96 (random $08 vs $F8)
	call GetBattleRngByte
	and 1
	ld b, a
	ld de, ACT_FACING
	call GetCurPtrPlusDE
	ld [hl], b

	ld de, ACT_STATE
	call GetCurPtrPlusDE
	ld [hl], 1
	ld de, ACT_VX
	call GetCurPtrPlusDE
	ld [hl], $00 ; 8.8 vy low byte
	inc hl       ; ACT_VY
	ld [hl], $02 ; +2.0 px/frame initial downward velocity
	ld de, ACT_XSUB
	call GetCurPtrPlusDE
	ld [hl], 0
	inc hl       ; ACT_YSUB
	ld [hl], 0
	ret

.acheSwoop:
	; 0.5 px/frame horizontal motion in ACT_FACING (NES $F8 / $08 = +-8/16 px/frame)
	call BounceActorAtArenaEdges
	ld de, ACT_XSUB
	call GetCurPtrPlusDE
	ld a, [hl]
	add a, $80
	ld [hl], a
	call c, StepActorFacingX_1px

	; Parabolic vertical motion: Y += (ACT_VY, ACT_VX), then (ACT_VY, ACT_VX) -= 8
	; Drops 63px (48 -> 111, skimming ground at 112) in 64 frames; re-perches in 128 frames
	ld de, ACT_VX
	call GetCurPtrPlusDE
	ld c, [hl] ; vy low
	inc hl
	ld b, [hl] ; vy high (signed)

	ld de, ACT_YSUB
	call GetCurPtrPlusDE
	ld a, [hl]
	add a, c
	ld [hl], a
	ld a, b
	adc 0
	push bc
	ld b, a
	ld de, ACT_Y
	call GetCurPtrPlusDE
	ld a, [hl]
	add a, b
	ld [hl], a
	pop bc

	ld a, c
	sub 8
	ld c, a
	ld a, b
	sbc 0
	ld b, a
	ld de, ACT_VX
	call GetCurPtrPlusDE
	ld [hl], c
	inc hl
	ld [hl], b

	; Re-perch once moving upward (bit 7 of B set) and Y <= 48
	bit 7, b
	ret z
	ld de, ACT_Y
	call GetCurPtrPlusDE
	ld a, [hl]
	cp 49
	ret nc
	ld [hl], 48
	ld de, ACT_STATE
	call GetCurPtrPlusDE
	ld [hl], 0
	ret

; Returns HL = |ActorX - wLinkX|
GetAbsDistToLinkX:
	ld de, ACT_XLO
	call GetCurPtrPlusDE
	ld e, [hl]
	inc hl
	ld d, [hl]
	ld a, [wLinkX]
	sub e
	ld l, a
	ld a, [wLinkX + 1]
	sbc d
	ld h, a
	ret nc
	xor a
	sub l
	ld l, a
	sbc a, a
	sub h
	ld h, a
	ret

; Returns A = pseudo-random byte
GetBattleRngByte:
	call ReadCurActorAnim
	ld b, a
	ld a, [wOamStartIdx]
	rlca
	xor b
	ld b, a
	ldh a, [rDIV]
	xor b
	ret

; Bounces actor facing direction if near arena edges (X < 24 -> right, X >= wRoomWidthPx-40 -> left)
BounceActorAtArenaEdges:
	ld de, ACT_XLO
	call GetCurPtrPlusDE
	ld e, [hl]
	inc hl
	ld a, [hl] ; XHI
	and a
	jr nz, .chkR
	ld a, e
	cp 24
	ret nc
	xor a
	jr .setF
.chkR:
	ld a, [wRoomWidthPx]
	sub 40
	ld b, a
	ld a, [wRoomWidthPx + 1]
	sbc 0
	cp [hl]
	jr c, .forceL
	ret nz
	ld a, e
	cp b
	ret c
.forceL:
	ld a, 1
.setF:
	ld de, ACT_FACING
	call GetCurPtrPlusDE
	ld [hl], a
	ret

; Zelda 2-style pacing: A = preferred distance.
; If |dx| > A, approach Link; if |dx| < 16, back away; else pace back and forth.
PaceOrApproachLinkA:
	ld c, a
	call GetAbsDistToLinkX
	ld a, h
	and a
	jr nz, .approach
	ld a, l
	cp c
	jr nc, .approach
	cp 16
	jr c, .backAway
	; Within combat zone [16..C): pace left/right every 64 frames (staggered by slot)
	ld de, ACT_SPAWN
	call GetCurPtrPlusDE
	ld a, [hl]
	swap a
	ld b, a
	call ReadCurActorAnim
	add a, b
	bit 6, a
	ld a, 0
	jr z, .setPace
	ld a, 1
.setPace:
	ld de, ACT_FACING
	call GetCurPtrPlusDE
	ld [hl], a
	ret
.approach:
	call ReadCurActorAnim
	and $0F
	ret nz
	jp FaceActorTowardLink
.backAway:
	call ReadCurActorAnim
	and $0F
	ret nz
	call FaceActorTowardLink
	ld de, ACT_FACING
	call GetCurPtrPlusDE
	ld a, [hl]
	xor 1
	ld [hl], a
	ret

; --- New NES Unique Area Enemy AIs (ENT_BAGOBAGO..ENT_LIZALFOS) ---
AiBagoBago:
	call FaceActorTowardLink
	call ReadCurActorAnim
	and 1
	call z, StepActorFacingX_1px
	ld de, ACT_TIMER
	call GetCurPtrPlusDE
	inc [hl]
	ld a, [hl]
	and $3F
	cp 1
	jr nz, .bagoArc
	ld de, ACT_VY
	call GetCurPtrPlusDE
	ld [hl], -4
	ld de, ACT_Y
	call GetCurPtrPlusDE
	ld a, [hl]
	cp 112
	jr nc, .bagoArc
	ld [hl], 112
.bagoArc:
	call ReadCurActorAnim
	and 3
	jr nz, .bagoApplyY
	ld de, ACT_VY
	call GetCurPtrPlusDE
	ld a, [hl]
	cp 4
	jr z, .bagoApplyY
	inc [hl]
.bagoApplyY:
	ld de, ACT_VY
	call GetCurPtrPlusDE
	ld b, [hl]
	ld de, ACT_Y
	call GetCurPtrPlusDE
	ld a, [hl]
	add a, b
	cp 132
	jr c, .bagoClampLo
	ld a, 132
.bagoClampLo:
	cp 40
	jr nc, .bagoStoreY
	ld a, 40
.bagoStoreY:
	ld [hl], a
	ret

AiMyu:
	call UpdateActorGravityFloor
	call FaceActorTowardLink
	call ReadCurActorAnim
	and 3
	call z, StepActorFacingX_1px
	ret

AiTektite:
	call UpdateActorGravityFloor
	ld de, ACT_VY
	call GetCurPtrPlusDE
	ld a, [hl]
	and a
	jr z, .tekWait
	jp StepActorFacingX_1px
.tekWait:
	call DecCurActorTimer
	call ReadCurActorTimer
	and a
	ret nz
	call FaceActorTowardLink
	ld de, ACT_VY
	call GetCurPtrPlusDE
	ld [hl], -4
	ld de, ACT_TIMER
	call GetCurPtrPlusDE
	ld [hl], 45
	ret

AiLeever:
	call UpdateActorGravityFloor
	ld de, ACT_STATE
	call GetCurPtrPlusDE
	ld a, [hl]
	and a
	jr z, .leevEmerg
	cp 1
	jr z, .leevSpin
	call DecCurActorTimer
	call ReadCurActorTimer
	and a
	ret nz
	call FaceActorTowardLink
	ld de, ACT_STATE
	call GetCurPtrPlusDE
	ld [hl], 0
	ld de, ACT_TIMER
	call GetCurPtrPlusDE
	ld [hl], 24
	ret
.leevEmerg:
	call DecCurActorTimer
	call ReadCurActorTimer
	and a
	ret nz
	call FaceActorTowardLink
	ld de, ACT_STATE
	call GetCurPtrPlusDE
	ld [hl], 1
	ld de, ACT_TIMER
	call GetCurPtrPlusDE
	ld [hl], 90
	ret
.leevSpin:
	call StepActorFacingX_1px
	call DecCurActorTimer
	call ReadCurActorTimer
	and a
	ret nz
	ld de, ACT_STATE
	call GetCurPtrPlusDE
	ld [hl], 2
	ld de, ACT_TIMER
	call GetCurPtrPlusDE
	ld [hl], 55
	ret

AiAruLowder:
	call UpdateActorGravityFloor
	call BounceActorAtArenaEdges
	jp StepActorFacingX_1px

AiZora:
	ld de, ACT_STATE
	call GetCurPtrPlusDE
	ld a, [hl]
	and a
	jr z, .zoraWait
	call FaceActorTowardLink
	call DecCurActorTimer
	call ReadCurActorTimer
	cp 30
	jr nz, .zoraChkDone
	ld b, -8
	ld c, 0
	call SpawnEnemyProjFromActor
.zoraChkDone:
	call ReadCurActorTimer
	and a
	ret nz
	ld de, ACT_STATE
	call GetCurPtrPlusDE
	ld [hl], 0
	ld de, ACT_TIMER
	call GetCurPtrPlusDE
	ld [hl], 60
	ret
.zoraWait:
	call DecCurActorTimer
	call ReadCurActorTimer
	and a
	ret nz
	call FaceActorTowardLink
	ld de, ACT_STATE
	call GetCurPtrPlusDE
	ld [hl], 1
	ld de, ACT_TIMER
	call GetCurPtrPlusDE
	ld [hl], 60
	ret

AiGirobokku:
	call BounceActorAtArenaEdges
	call StepActorFacingX_1px
	call ReadCurActorAnim
	and $10
	ld de, ACT_Y
	call GetCurPtrPlusDE
	ld a, [hl]
	jr z, .giroUp
	cp 64
	ret nc
	inc [hl]
	ret
.giroUp:
	cp 28
	ret c
	dec [hl]
	ret

AiBoon:
	call BounceActorAtArenaEdges
	call ReadCurActorAnim
	and 1
	call z, StepActorFacingX_1px
	call GetAbsDistToLinkX
	ld a, h
	and a
	jr nz, .boonRise
	ld a, l
	cp 48
	jr nc, .boonRise
	ld de, ACT_Y
	call GetCurPtrPlusDE
	ld a, [hl]
	cp 96
	ret nc
	inc [hl]
	ret
.boonRise:
	ld de, ACT_Y
	call GetCurPtrPlusDE
	ld a, [hl]
	cp 36
	ret c
	dec [hl]
	ret

AiLizalfos:
	call UpdateActorGravityFloor
	ld a, 28
	call PaceOrApproachLinkA
	call BounceActorAtArenaEdges
	call ReadCurActorAnim
	and 1
	call z, StepActorFacingX_1px
	ld de, ACT_VY
	call GetCurPtrPlusDE
	ld a, [hl]
	and a
	ret nz
	call DecCurActorTimer
	call ReadCurActorTimer
	and a
	ret nz
	call FaceActorTowardLink
	ld de, ACT_VY
	call GetCurPtrPlusDE
	ld [hl], -3
	ld de, ACT_TIMER
	call GetCurPtrPlusDE
	ld [hl], 75
	ret

; Input: B = signed Y offset from actor feet, C = projectile param (1=spear, 2=rock, 3=boomerang/axe)
SpawnEnemyProjFromActor:
	push bc
	ld de, ACT_XLO
	call GetCurPtrPlusDE
	ld e, [hl]
	inc hl
	ld d, [hl]
	inc hl
	ld a, [hl]
	add a, b
	ld b, a
	ld a, ENT_ENEMY_BOLT
	call AddActor
	pop bc
	ld a, h
	or l
	ret z
	push hl
	call ReadCurActorFacing
	ld c, a
	pop hl
	ld a, l
	add ACT_FACING
	ld l, a
	jr nc, .nc
	inc h
.nc:
	ld [hl], c
	dec hl
	ld [hl], 45
	ret

; Returns DE = XP value (50, 100, 200, or 500) and records persistent overworld P-Bag secret bits
ResolvePbagBanked:
	ld de, ACT_PARAM
	call GetCurPtrPlusDE
	ld a, [hl]
	bit 7, a
	jr z, .origPbag
	; Persistent unique area P-bag: bit7=1, bits2..4=flagBit, bits0..1=xpTier (0..3)
	push af
	rrca
	rrca
	and 7
	call BitMaskA
	ld b, a
	ld a, [wUniqueBagsFound]
	or b
	ld [wUniqueBagsFound], a
	pop af
	and 3
	jr z, .p50
	cp 1
	jr z, .p100_pure
	cp 2
	jr z, .p200
	jr .p500
.origPbag:
	cp 4
	jr z, .p500
	cp 3
	jr z, .p200
	cp 2
	jr z, .p100
	cp 1
	jr nz, .p50
	ld a, [wBrokenBoulders]
	or OW_SECRET_PBAG50
	ld [wBrokenBoulders], a
.p50:
	ld de, 50
	ret
.p100:
	ld a, [wBrokenBoulders]
	or OW_SECRET_PBAG100
	ld [wBrokenBoulders], a
.p100_pure:
	ld de, 100
	ret
.p200:
	ld de, 200
	ret
.p500:
	ld de, 500
	ret

; =============================================================================
; Regional & Difficulty-Scaled Battle Encounter Spawner (BANK_CODE_AI)
; =============================================================================
SpawnBattleActorsBanked:
	jr .combatEnc

.spec50:
	ld a, [wBrokenBoulders]
	and OW_SECRET_PBAG50
	jr nz, .spec50Mons
	ld a, ENT_PBAG
	ld de, 608 ; NES col 38
	ld b, 112
	ld c, 1 ; 50 EXP + persistent bit
	call AddActor
.spec50Mons:
	; Fixed NES encounter (Area 0x2B): 3 Blue Aches hanging under central canopy, no respawn
	xor a
	ld [wBattleRowPtr], a
	ld [wBattleRowPtr + 1], a
	ld hl, Spec50BlueAcheX
	ld b, 3
.spec50Loop:
	push bc
	ld e, [hl]
	inc hl
	ld d, [hl]
	inc hl
	push hl
	ld a, ENT_ACHE
	ld b, 48
	ld c, 1 ; Blue Ache
	call AddActor
	pop hl
	pop bc
	dec b
	jr nz, .spec50Loop
	ret

.spec100:
	ld a, [wBrokenBoulders]
	and OW_SECRET_PBAG100
	jr nz, .spec100Mons
	ld a, ENT_PBAG
	ld de, 568
	ld b, 112
	ld c, 2 ; 100 EXP + persistent bit
	call AddActor
.spec100Mons:
	ld hl, Spec100EncounterRow
	jp SpawnBattleRowHL

.combatEnc:
	; Determine NES-accurate 4-quadrant region (Bank 7 $CB32 + $CC0F):
	; 0=NW (WH Y<30, DM Y<45), 1=SW (WH Y>=30, DM Y>=45),
	; 2=NE (EH Y<46, MI Y<2),   3=SE (EH Y>=46, MI Y>=2)
	ld a, [wOwWorld]
	and a
	jr z, .westHyrule
	cp 1
	jr z, .deathMtn
	cp 2
	jr z, .eastHyrule
	; world 3: Maze Island (NES $CB32[3] = $20 -> row 2)
	ld a, [wOwEncounterY]
	cp 2
	ld b, 2
	jr c, .gotRegion
	ld b, 3
	jr .gotRegion
.eastHyrule:
	ld a, [wOwEncounterY]
	cp 46 ; NES Bank 7 $CB32[2] = $4C (row 46)
	ld b, 2 ; North East Hyrule
	jr c, .gotRegion
	ld b, 3 ; South East Hyrule
	jr .gotRegion
.deathMtn:
	ld a, [wOwEncounterY]
	cp 45 ; NES Bank 7 $CB32[1] = $4B (row 45)
	ld b, 0
	jr c, .gotRegion
	ld b, 1
	jr .gotRegion
.westHyrule:
	ld a, [wOwEncounterY]
	cp 30 ; NES Bank 7 $CB32[0] = $3C (row 30)
	ld b, 0 ; North West Hyrule
	jr c, .gotRegion
	ld b, 1 ; South West Hyrule

.gotRegion:
	; Terrain slot 0..5: 0=Grass, 1=Forest, 2=Desert, 3=Swamp, 4=Grave, 5=Lava
	ld a, [wOwLastTerrain]
	ld c, 0
	cp OWT_FOREST
	jr z, .t1
	cp OWT_DESERT
	jr z, .t2
	cp OWT_SWAMP
	jr z, .t3
	cp OWT_GRAVE
	jr z, .t4
	cp OWT_LAVA
	jr z, .t5
	jr .gotTerr
.t1:
	ld c, 1
	jr .gotTerr
.t2:
	ld c, 2
	jr .gotTerr
.t3:
	ld c, 3
	jr .gotTerr
.t4:
	ld c, 4
	jr .gotTerr
.t5:
	ld c, 5

.gotTerr:
	; Index = ((region * 6 + terrainSlot) * 2 + isHard) * 14
	ld a, b
	add a, a
	add a, b ; region * 3
	add a, a ; region * 6
	add a, c ; + terrainSlot (0..23)
	add a, a ; * 2 (0..46)
	ld b, a
	ld a, [wOwEncounterKind]
	cp OW_ENC_HARD
	ld a, b
	jr nz, .weakRow
	inc a
.weakRow:
	; Multiply A (0..47) by 14 -> HL = A * 14
	ld l, a
	ld h, 0
	add hl, hl ; *2
	ld d, h
	ld e, l
	add hl, hl ; *4
	push hl
	add hl, hl ; *8
	add hl, de ; *10
	pop de
	add hl, de ; *14
	ld de, BattleEncounterTable
	add hl, de

SpawnBattleRowHL:
	ld a, l
	ld [wBattleRowPtr], a
	ld a, h
	ld [wBattleRowPtr + 1], a
	xor a
	ld [wBattleRespawnTimer], a
	; Spawn up to 7 enemies across the arena flanking Link (off-screen)
	ld de, BattleSpawnXTable
	ld b, 7
.spawnLoop:
	push bc ; loop count
	ld a, [de]
	ld c, a ; XLo
	inc de
	ld a, [de] ; XHi
	inc de
	push de ; save X ptr
	ld e, c
	ld d, a ; DE = X16
	ld a, [wRoomWidthMeta]
	cp 48
	jr nz, .xReady
	; Center arena spawns around X=376 (504 - 128) for 48-metatile random arenas
	ld a, e
	sub 128
	ld e, a
	jr nc, .xReady
	dec d
.xReady:

	ld a, [hli] ; A = type
	ld c, [hl]  ; C = param
	inc hl
	push hl     ; save table ptr
	and a
	jr z, .afterSpawn

	push af
	push bc
	call GetBattleSpawnYForTypeA
	push de ; save spawn X16 for facing check
	call AddActor
	pop de  ; DE = spawn X16
	pop bc  ; C = param
	pop af  ; A = type
	ld a, h
	or l
	jr z, .afterSpawn
	push hl
	ld de, ACT_TYPE
	add hl, de
	ld a, [hl]
	pop hl
	cp ENT_MOBLIN_GEN
	jr z, .genTimer
	cp ENT_ACHE_GEN
	jr z, .genTimer
	cp ENT_ROCK_GEN
	jr z, .genTimer
	; Face right (0) if spawned left of Link (X < wLinkX), else face left (1)
	push bc
	push hl
	ld de, ACT_XLO
	add hl, de
	ld e, [hl]
	inc hl
	ld d, [hl]
	pop hl
	ld a, [wLinkX + 1]
	cp d
	jr c, .faceLeft
	jr nz, .faceRight
	ld a, [wLinkX]
	cp e
	jr c, .faceLeft
.faceRight:
	xor a
	jr .setFacing
.faceLeft:
	ld a, 1
.setFacing:
	push hl
	ld bc, ACT_FACING
	add hl, bc
	ld [hl], a
	pop hl
	pop bc
	; Stagger initial ACT_TIMER from spawn X16 so enemies act asynchronously
	ld a, e
	add a, d
	rrca
	and $1F
	add a, 8
	ld bc, ACT_TIMER
	add hl, bc
	ld [hl], a
	jr .afterSpawn
.genTimer:
	; Stagger left (param 0: 20f) and right (param != 0: 84f) spawners by 64 frames
	ld a, c
	and a
	ld a, 20
	jr z, .setGenT
	ld a, 84
.setGenT:
	ld bc, ACT_TIMER
	add hl, bc
	ld [hl], a
.afterSpawn:
	pop hl
	pop de
	pop bc
	dec b
	jp nz, .spawnLoop
	ret

; Input: A = actor type. Output: B = spawn Y pixel. Preserves A, C, D, E, HL.
GetBattleSpawnYForTypeA:
	cp ENT_BUBBLE
	jr z, .yBub
	cp ENT_MOA
	jr z, .yMoa
	cp ENT_DEELER
	jr z, .yDeeler
	cp ENT_GIROBOKKU
	jr z, .yDeeler
	cp ENT_ACHE
	jr z, .yAche
	cp ENT_BOON
	jr z, .yAche
	push af
	call FindFloorYAtPixelDE
	pop af
	ret
.yBub:
	ld b, 76
	ret
.yMoa:
	ld b, 80
	ret
.yDeeler:
	ld b, 56
	ret
.yAche:
	ld b, 48
	ret

BattleSpawnXTable:
	dw 368, 640, 320, 688, 272, 736, 352

Spec50BlueAcheX:
	dw 448, 480, 544 ; NES cols 28, 30, 34
Spec100EncounterRow:
	db ENT_MEGMAT, 0, ENT_MEGMAT, 0, ENT_MEGMAT, 0, ENT_MEGMAT, 0, ENT_MEGMAT, 0, ENT_MEGMAT, 0, ENT_MEGMAT, 0

; 4 Quadrants x 6 Terrains x 2 Difficulties (Weak, Strong), each 7 pairs of (ENT_*, param)
; Verified 1:1 against USA PRG0 NES ROM (Bank 1 & Bank 2 $8409 / $85A1, Bank 7 $C53A & $CC0F).
BattleEncounterTable:
	; --- Region 0: North-West Hyrule & Death Mountain (Bank 1 North) ---
	; Grass (Area $22 - Weak: 2 Bits + 3 Bots | Strong: 3 Bots + inf Weak Orange Moblins)
	db ENT_BOT, 0,         ENT_BOT, 1,         ENT_BOT, 0,         ENT_BOT, 1,         ENT_BOT, 1,         ENT_NONE, 0,        ENT_NONE, 0
	db ENT_MOBLIN_GEN, 0,  ENT_BOT, 1,         ENT_BOT, 1,         ENT_BOT, 1,         ENT_MOBLIN_GEN, 1,  ENT_NONE, 0,        ENT_NONE, 0
	; Forest (Area $27 - Weak: 3 Red Deelers + inf Weak Orange Moblins | Strong: 2 Strong Orange Moblins + 2 Red Deelers)
	db ENT_MOBLIN_GEN, 0,  ENT_DEELER, 0,      ENT_DEELER, 0,      ENT_DEELER, 0,      ENT_MOBLIN_GEN, 1,  ENT_NONE, 0,        ENT_NONE, 0
	db ENT_MOBLIN, 0,      ENT_DEELER, 0,      ENT_MOBLIN, 0,      ENT_DEELER, 0,      ENT_NONE, 0,        ENT_NONE, 0,        ENT_NONE, 0
	; Desert (Area $1D - Weak: inf Rocks | Strong: inf Rocks + 2 Bits + 3 Geldarms)
	db ENT_ROCK_GEN, 0,    ENT_NONE, 0,        ENT_ROCK_GEN, 1,    ENT_NONE, 0,        ENT_NONE, 0,        ENT_NONE, 0,        ENT_NONE, 0
	db ENT_ROCK_GEN, 0,    ENT_BOT, 0,         ENT_GELDARM, 0,     ENT_GELDARM, 0,     ENT_GELDARM, 0,     ENT_BOT, 0,         ENT_ROCK_GEN, 1
	; Swamp (Area $2F - Weak: 1 Blue + 4 Red Octoroks | Strong: inf Moby/Ache + 4 Red + 1 Blue Octorok)
	db ENT_OCTOROK, 1,     ENT_OCTOROK, 0,     ENT_OCTOROK, 0,     ENT_OCTOROK, 0,     ENT_OCTOROK, 0,     ENT_NONE, 0,        ENT_NONE, 0
	db ENT_ACHE_GEN, 0,    ENT_OCTOROK, 0,     ENT_OCTOROK, 0,     ENT_OCTOROK, 0,     ENT_OCTOROK, 1,     ENT_OCTOROK, 0,     ENT_ACHE_GEN, 1
	; Grave (Area $34 - Weak: 6 Red Moas | Strong: 4 Red Moas + 2 Red Dairas)
	db ENT_MOA, 0,         ENT_MOA, 0,         ENT_MOA, 0,         ENT_MOA, 0,         ENT_MOA, 0,         ENT_MOA, 0,         ENT_NONE, 0
	db ENT_MOA, 0,         ENT_DAIRA, 1,       ENT_MOA, 0,         ENT_MOA, 0,         ENT_DAIRA, 1,       ENT_MOA, 0,         ENT_NONE, 0
	; Lava (Area $3B - Weak: 1 Blue + 4 Red Octoroks | Strong: inf Moby/Ache + 4 Red + 1 Blue Octorok)
	db ENT_OCTOROK, 1,     ENT_OCTOROK, 0,     ENT_OCTOROK, 0,     ENT_OCTOROK, 0,     ENT_OCTOROK, 0,     ENT_NONE, 0,        ENT_NONE, 0
	db ENT_ACHE_GEN, 0,    ENT_OCTOROK, 0,     ENT_OCTOROK, 0,     ENT_OCTOROK, 0,     ENT_OCTOROK, 1,     ENT_OCTOROK, 0,     ENT_ACHE_GEN, 1

	; --- Region 1: South-West Hyrule (Bank 1 South) ---
	; Grass (Area $23 - Weak: 2 Bits + 2 Megmats | Strong: 1 Megmat + 2 Orange Goriyas)
	db ENT_BOT, 0,         ENT_MEGMAT, 0,      ENT_BOT, 0,         ENT_MEGMAT, 0,      ENT_NONE, 0,        ENT_NONE, 0,        ENT_NONE, 0
	db ENT_MEGMAT, 0,      ENT_GORIYA, 0,      ENT_GORIYA, 0,      ENT_NONE, 0,        ENT_NONE, 0,        ENT_NONE, 0,        ENT_NONE, 0
	; Forest (Area $28 - Weak: 2 Red Moblins + 2 Blue/1 Red Deelers | Strong: inf Moby/Ache + 2 Blue Moblins + 2 Blue Deelers)
	db ENT_MOBLIN, 1,      ENT_DEELER, 1,      ENT_DEELER, 0,      ENT_DEELER, 1,      ENT_MOBLIN, 1,      ENT_NONE, 0,        ENT_NONE, 0
	db ENT_ACHE_GEN, 0,    ENT_MOBLIN, 2,      ENT_DEELER, 1,      ENT_DEELER, 1,      ENT_MOBLIN, 2,      ENT_ACHE_GEN, 1,    ENT_NONE, 0
	; Desert (Area $1E - Weak: inf Rocks + 5 Geldarms | Strong: 2 Lowders + 2 Blue Goriyas)
	db ENT_ROCK_GEN, 0,    ENT_GELDARM, 0,     ENT_GELDARM, 0,     ENT_GELDARM, 0,     ENT_GELDARM, 0,     ENT_GELDARM, 0,     ENT_ROCK_GEN, 1
	db ENT_LOWDER, 0,      ENT_GORIYA, 2,      ENT_GORIYA, 2,      ENT_LOWDER, 0,      ENT_NONE, 0,        ENT_NONE, 0,        ENT_NONE, 0
	; Swamp (Area $30 - Weak: 1 Blue + 4 Red Octoroks | Strong: inf Moby/Ache + 4 Red + 1 Blue Octorok)
	db ENT_OCTOROK, 1,     ENT_OCTOROK, 0,     ENT_OCTOROK, 0,     ENT_OCTOROK, 0,     ENT_OCTOROK, 0,     ENT_NONE, 0,        ENT_NONE, 0
	db ENT_ACHE_GEN, 0,    ENT_OCTOROK, 0,     ENT_OCTOROK, 0,     ENT_OCTOROK, 0,     ENT_OCTOROK, 1,     ENT_OCTOROK, 0,     ENT_ACHE_GEN, 1
	; Grave (Area $35 - Weak: 6 Red Moas | Strong: 4 Red Moas + 2 Red Dairas)
	db ENT_MOA, 0,         ENT_MOA, 0,         ENT_MOA, 0,         ENT_MOA, 0,         ENT_MOA, 0,         ENT_MOA, 0,         ENT_NONE, 0
	db ENT_MOA, 0,         ENT_DAIRA, 1,       ENT_MOA, 0,         ENT_MOA, 0,         ENT_DAIRA, 1,       ENT_MOA, 0,         ENT_NONE, 0
	; Lava (Area $3C - Weak: 1 Blue + 4 Red Octoroks | Strong: inf Moby/Ache + 4 Red + 1 Blue Octorok)
	db ENT_OCTOROK, 1,     ENT_OCTOROK, 0,     ENT_OCTOROK, 0,     ENT_OCTOROK, 0,     ENT_OCTOROK, 0,     ENT_NONE, 0,        ENT_NONE, 0
	db ENT_ACHE_GEN, 0,    ENT_OCTOROK, 0,     ENT_OCTOROK, 0,     ENT_OCTOROK, 0,     ENT_OCTOROK, 1,     ENT_OCTOROK, 0,     ENT_ACHE_GEN, 1

	; --- Region 2: North-East Hyrule (Bank 2 North) ---
	; Grass (Area $22 - Weak: 3 Tektites | Strong: 2 Tektites + 1 Boon)
	db ENT_TEKTITE, 0,     ENT_TEKTITE, 0,     ENT_TEKTITE, 0,     ENT_NONE, 0,        ENT_NONE, 0,        ENT_NONE, 0,        ENT_NONE, 0
	db ENT_TEKTITE, 0,     ENT_BOON, 0,        ENT_TEKTITE, 0,     ENT_NONE, 0,        ENT_NONE, 0,        ENT_NONE, 0,        ENT_NONE, 0
	; Forest (Area $27 - Weak: 6 Girobokkus | Strong: 3 Girobokkus + 4 Red/Blue Deelers)
	db ENT_GIROBOKKU, 0,   ENT_GIROBOKKU, 0,   ENT_GIROBOKKU, 0,   ENT_GIROBOKKU, 0,   ENT_GIROBOKKU, 0,   ENT_GIROBOKKU, 0,   ENT_NONE, 0
	db ENT_DEELER, 1,      ENT_GIROBOKKU, 0,   ENT_DEELER, 0,      ENT_GIROBOKKU, 0,   ENT_DEELER, 1,      ENT_GIROBOKKU, 0,   ENT_DEELER, 0
	; Desert (Area $1D - Weak: 5 Leevers + 2 Blue Octoroks | Strong: 5 Leevers + 1 Zora)
	db ENT_LEEVER, 0,      ENT_OCTOROK, 1,     ENT_LEEVER, 0,      ENT_LEEVER, 0,      ENT_OCTOROK, 1,     ENT_LEEVER, 0,      ENT_LEEVER, 0
	db ENT_LEEVER, 0,      ENT_LEEVER, 0,      ENT_ZORA, 0,        ENT_LEEVER, 0,      ENT_LEEVER, 0,      ENT_LEEVER, 0,      ENT_NONE, 0
	; Swamp (Area $2F - Weak: 6 Girobokkus + 1 Boon | Strong: 3 Blue Octoroks + 1 Boon)
	db ENT_GIROBOKKU, 0,   ENT_GIROBOKKU, 0,   ENT_GIROBOKKU, 0,   ENT_BOON, 0,        ENT_GIROBOKKU, 0,   ENT_GIROBOKKU, 0,   ENT_GIROBOKKU, 0
	db ENT_OCTOROK, 1,     ENT_BOON, 0,        ENT_OCTOROK, 1,     ENT_OCTOROK, 1,     ENT_NONE, 0,        ENT_NONE, 0,        ENT_NONE, 0
	; Grave (Area $34 - Weak: 6 Blue Moas | Strong: 2 Blue Lizalfos + 4 Blue Moas)
	db ENT_MOA, 1,         ENT_MOA, 1,         ENT_MOA, 1,         ENT_MOA, 1,         ENT_MOA, 1,         ENT_MOA, 1,         ENT_NONE, 0
	db ENT_LIZALFOS, 2,    ENT_MOA, 1,         ENT_MOA, 1,         ENT_MOA, 1,         ENT_MOA, 1,         ENT_LIZALFOS, 2,    ENT_NONE, 0
	; Lava (Area $3B - Weak: 4 Blue Moas + 2 Girobokkus | Strong: 2 Blue Lizalfos + 4 Blue Moas)
	db ENT_MOA, 1,         ENT_GIROBOKKU, 0,   ENT_MOA, 1,         ENT_MOA, 1,         ENT_GIROBOKKU, 0,   ENT_MOA, 1,         ENT_NONE, 0
	db ENT_LIZALFOS, 2,    ENT_MOA, 1,         ENT_MOA, 1,         ENT_MOA, 1,         ENT_LIZALFOS, 2,    ENT_MOA, 1,         ENT_NONE, 0

	; --- Region 3: South-East Hyrule & Maze Island (Bank 2 South) ---
	; Grass (Area $23 - Weak: 3 Tektites + 3 Bits | Strong: 3 Tektites + 1 Zora)
	db ENT_TEKTITE, 0,     ENT_BOT, 0,         ENT_BOT, 0,         ENT_TEKTITE, 0,     ENT_BOT, 0,         ENT_TEKTITE, 0,     ENT_NONE, 0
	db ENT_TEKTITE, 0,     ENT_ZORA, 0,        ENT_TEKTITE, 0,     ENT_TEKTITE, 0,     ENT_NONE, 0,        ENT_NONE, 0,        ENT_NONE, 0
	; Forest (Area $28 - Weak: 2 Orange Lizalfos + 2 Red Deelers | Strong: 2 Red Lizalfos + 2 Blue Deelers)
	db ENT_LIZALFOS, 0,    ENT_DEELER, 0,      ENT_LIZALFOS, 0,    ENT_DEELER, 0,      ENT_NONE, 0,        ENT_NONE, 0,        ENT_NONE, 0
	db ENT_LIZALFOS, 1,    ENT_DEELER, 1,      ENT_DEELER, 1,      ENT_LIZALFOS, 1,    ENT_NONE, 0,        ENT_NONE, 0,        ENT_NONE, 0
	; Desert (Area $1E - Weak: 2 Aru-Lowders | Strong: 2 Aru-Lowders + 3 Leevers)
	db ENT_ARULOWDER, 0,   ENT_ARULOWDER, 0,   ENT_NONE, 0,        ENT_NONE, 0,        ENT_NONE, 0,        ENT_NONE, 0,        ENT_NONE, 0
	db ENT_LEEVER, 0,      ENT_ARULOWDER, 0,   ENT_LEEVER, 0,      ENT_LEEVER, 0,      ENT_ARULOWDER, 0,   ENT_NONE, 0,        ENT_NONE, 0
	; Swamp (Area $30 - Weak: 6 Girobokkus + 1 Boon | Strong: 3 Blue Octoroks + 1 Boon)
	db ENT_GIROBOKKU, 0,   ENT_GIROBOKKU, 0,   ENT_GIROBOKKU, 0,   ENT_BOON, 0,        ENT_GIROBOKKU, 0,   ENT_GIROBOKKU, 0,   ENT_GIROBOKKU, 0
	db ENT_OCTOROK, 1,     ENT_BOON, 0,        ENT_OCTOROK, 1,     ENT_OCTOROK, 1,     ENT_NONE, 0,        ENT_NONE, 0,        ENT_NONE, 0
	; Grave (Area $35 - Weak: 6 Blue Moas | Strong: 2 Blue Lizalfos + 4 Blue Moas)
	db ENT_MOA, 1,         ENT_MOA, 1,         ENT_MOA, 1,         ENT_MOA, 1,         ENT_MOA, 1,         ENT_MOA, 1,         ENT_NONE, 0
	db ENT_LIZALFOS, 2,    ENT_MOA, 1,         ENT_MOA, 1,         ENT_MOA, 1,         ENT_MOA, 1,         ENT_LIZALFOS, 2,    ENT_NONE, 0
	; Lava (Area $3C - Weak: 4 Blue Moas + 2 Girobokkus | Strong: 2 Blue Lizalfos + 4 Blue Moas)
	db ENT_MOA, 1,         ENT_GIROBOKKU, 0,   ENT_MOA, 1,         ENT_MOA, 1,         ENT_GIROBOKKU, 0,   ENT_MOA, 1,         ENT_NONE, 0
	db ENT_LIZALFOS, 2,    ENT_MOA, 1,         ENT_MOA, 1,         ENT_MOA, 1,         ENT_LIZALFOS, 2,    ENT_MOA, 1,         ENT_NONE, 0

; =============================================================================
; Off-Screen Despawn Cleanup & Generator Helpers (BANK_CODE_AI, NES Zelda II)
; Killed finite enemies do NOT respawn; infinite spawners (ENT_MOBLIN_GEN,
; ENT_ACHE_GEN, ENT_ROCK_GEN) drive continuous spawns every 128 frames.
; =============================================================================
UpdateBattleRespawnBanked::
	ld a, [wCurAreaIsRnd]
	and a
	ret z
	ld a, [wOwEncounterKind]
	cp OW_ENC_FAIRY
	ret z
	cp OW_ENC_SPEC_50
	ret z

	; Despawn generator-spawned mobile enemies (Weak Orange Moblin param 3, Red Ache param 0) > 200px off-screen
	ld hl, wActors
	ld b, MAX_ACTORS
.scanLoop:
	ld a, [hl] ; ACT_TYPE
	cp ENT_MOBLIN
	jr z, .chkMobWeak
	cp ENT_ACHE
	jr nz, .scanNext
	push hl
	ld de, ACT_PARAM
	add hl, de
	ld a, [hl]
	pop hl
	and a
	jr nz, .scanNext
	jr .chkDespawnDist
.chkMobWeak:
	push hl
	ld de, ACT_PARAM
	add hl, de
	ld a, [hl]
	pop hl
	cp 3
	jr nz, .scanNext
.chkDespawnDist:
	push hl
	inc hl ; ACT_XLO
	ld e, [hl]
	inc hl ; ACT_XHI
	ld d, [hl]
	ld a, [wLinkX]
	sub e
	ld e, a
	ld a, [wLinkX + 1]
	sbc d
	jr nc, .absOk
	ld d, a
	xor a
	sub e
	ld e, a
	ld a, 0
	sbc d
.absOk:
	pop hl
	and a
	jr nz, .despawn
	ld a, e
	cp 200
	jr c, .scanNext
.despawn:
	ld [hl], ENT_NONE
.scanNext:
	ld a, l
	add ACTOR_STRIDE
	ld l, a
	jr nc, .scanNc
	inc h
.scanNc:
	dec b
	jr nz, .scanLoop
	ret

; Output: A = active combat enemy count in wActors (excluding generators, drops, projectiles)
CountActiveBattleEnemiesA:
	ld hl, wActors
	ld b, MAX_ACTORS
	ld c, 0
.cntLoop:
	ld a, [hl]
	and a
	jr z, .cntNext
	cp ENT_BOT
	jr z, .cntInc
	cp ENT_LOWDER
	jr c, .cntNext
	cp ENT_DEATH_POOF
	jr c, .cntInc
	cp ENT_KEY_ITEM + 1
	jr c, .cntNext
	cp ENT_BUBBLE_GEN
	jr nc, .cntNext
.cntInc:
	inc c
.cntNext:
	ld a, l
	add ACTOR_STRIDE
	ld l, a
	jr nc, .cntNc
	inc h
.cntNc:
	dec b
	jr nz, .cntLoop
	ld a, c
	ret

; Input: A = 0 (prefer left edge) or !=0 (prefer right edge) -> Output: DE = off-screen spawn X16
PickOffscreenSpawnXForParamA:
	and a
	jr nz, .tryRight
.tryLeft:
	ld a, [wCamX + 1]
	and a
	jr nz, .doLeft
	ld a, [wCamX]
	cp 36
	jr c, .doRight
.doLeft:
	ld a, [wCamX]
	sub 16
	ld e, a
	ld a, [wCamX + 1]
	sbc 0
	ld d, a
	ret
.tryRight:
	ld a, [wCamX]
	add a, 168
	ld e, a
	ld a, [wCamX + 1]
	adc 0
	ld d, a
	ld a, [wRoomWidthPx]
	sub 24
	ld l, a
	ld a, [wRoomWidthPx + 1]
	sbc 0
	cp d
	jr c, .doLeft
	ret nz
	ld a, e
	cp l
	jr nc, .doLeft
	ret
.doRight:
	ld a, [wCamX]
	add a, 168
	ld e, a
	ld a, [wCamX + 1]
	adc 0
	ld d, a
	ret

; Input: A = ENT_*, C = param, DE = X16, B = Y -> adds actor facing Link
SpawnGenEnemyAtDE:
	push de
	call AddActor
	pop de
	ld a, h
	or l
	ret z
	ld a, [wLinkX + 1]
	cp d
	jr c, .rFaceL
	jr nz, .rFaceR
	ld a, [wLinkX]
	cp e
	jr c, .rFaceL
.rFaceR:
	xor a
	jr .rSetF
.rFaceL:
	ld a, 1
.rSetF:
	push hl
	ld bc, ACT_FACING
	add hl, bc
	ld [hl], a
	pop hl
	ld bc, ACT_TIMER
	add hl, bc
	ld [hl], 24
	ret

; =============================================================================
; Periodic Off-Screen Wosu Generator Respawn (Palace Rooms with 0x0B)
; =============================================================================
UpdatePalaceWosuRespawnBanked::
	ld a, [wPalaceWosuGen]
	and a
	ret z

	; 1. Count active Wosu and despawn any > 200px off-screen
	ld hl, wActors
	ld b, MAX_ACTORS
	ld c, 0
.wScanLoop:
	ld a, [hl]
	cp ENT_WOSU
	jr nz, .wScanNext
	push hl
	inc hl ; ACT_XLO
	ld e, [hl]
	inc hl ; ACT_XHI
	ld d, [hl]
	ld a, [wLinkX]
	sub e
	ld e, a
	ld a, [wLinkX + 1]
	sbc d
	jr nc, .wAbsOk
	ld d, a
	xor a
	sub e
	ld e, a
	ld a, 0
	sbc d
.wAbsOk:
	pop hl
	and a
	jr nz, .wDespawn
	ld a, e
	cp 200
	jr c, .wKeep
.wDespawn:
	ld [hl], ENT_NONE
	jr .wScanNext
.wKeep:
	inc c
.wScanNext:
	ld a, l
	add ACTOR_STRIDE
	ld l, a
	jr nc, .wScanNc
	inc h
.wScanNc:
	dec b
	jr nz, .wScanLoop

	; 2. Respawn every ~110 frames when < 2 active Wosu
	ld a, [wBattleRespawnTimer]
	and a
	jr z, .wTryRespawn
	dec a
	ld [wBattleRespawnTimer], a
	ret

.wTryRespawn:
	ld a, 110
	ld [wBattleRespawnTimer], a
	ld a, c
	cp 2
	ret nc

	; Pick off-screen X: coin flip left (wCamX - 20) vs right (wCamX + 168)
	ldh a, [rDIV]
	bit 0, a
	jr nz, .wTryRight
.wTryLeft:
	ld a, [wCamX + 1]
	and a
	jr nz, .wDoLeft
	ld a, [wCamX]
	cp 36
	jr c, .wDoRight
.wDoLeft:
	ld a, [wCamX]
	sub 20
	ld e, a
	ld a, [wCamX + 1]
	sbc 0
	ld d, a
	jr .wGotX
.wTryRight:
	ld a, [wCamX]
	add a, 168
	ld e, a
	ld a, [wCamX + 1]
	adc 0
	ld d, a
	ld a, [wRoomWidthPx]
	sub 24
	ld l, a
	ld a, [wRoomWidthPx + 1]
	sbc 0
	cp d
	jr c, .wDoLeft
	jr nz, .wGotX
	ld a, e
	cp l
	jr nc, .wDoLeft
	jr .wGotX
.wDoRight:
	ld a, [wCamX]
	add a, 168
	ld e, a
	ld a, [wCamX + 1]
	adc 0
	ld d, a
.wGotX:
	ld a, ENT_WOSU
	ld b, 112
	ld c, 0
	push de
	call AddActor
	pop de
	ld a, h
	or l
	ret z
	; Face toward wLinkX
	ld a, [wLinkX + 1]
	cp d
	jr c, .wFaceL
	jr nz, .wFaceR
	ld a, [wLinkX]
	cp e
	jr c, .wFaceL
.wFaceR:
	xor a
	jr .wSetF
.wFaceL:
	ld a, 1
.wSetF:
	push hl
	ld bc, ACT_FACING
	add hl, bc
	ld [hl], a
	pop hl
	ld bc, ACT_TIMER
	add hl, bc
	ld [hl], 48
	ret

SECTION "EnemyTmpVars", WRAM0
wTmpActPal: db
wTmpNpcTop: db
wTmpNpcBot: db
wTmpNpcPal: db
wBattleRespawnTimer: db
wBattleRowPtr: dw
wPalaceWosuGen: db

SECTION "TownSpawnHelpers", ROMX, BANK[BANK_TOWNS]

; Returns Carry set if town actor should be skipped (unlocked quest door-opener or collected Magic Container)
ShouldSkipSpawnTownNpc:
	cp ENT_MAGIC_CONT
	jr z, .chkMagCont
	cp ENT_TOWN_NPC
	jr nz, .keep
	push af
	push bc
	push de
	ld a, [wCurrentTown]
	cp 7
	jr nc, .keepPop
	ld e, a
	ld d, 0
	ld hl, TownQuestNpcIds
	add hl, de
	ld a, [hl]
	cp c
	jr nz, .keepPop
	ld a, [wCurrentTown]
	call BitMaskA
	ld e, a
	ld a, [wTownDoorOpenMask]
	and e
	jr z, .keepPop
	pop de
	pop bc
	pop af
	scf
	ret
.chkMagCont:
	push af
	push bc
	push de
	ld a, c
	and 3
	add 4
	call BitMaskA
	ld e, a
	ld a, [wContainersFound]
	and e
	jr z, .keepPop
	pop de
	pop bc
	pop af
	scf
	ret
.keepPop:
	pop de
	pop bc
	pop af
.keep:
	and a
	ret
