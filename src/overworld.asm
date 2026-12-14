include "hardware.inc"
include "macros.inc"
include "constants.inc"

; =============================================================================
; West Hyrule Overworld State (WRAM0)
; =============================================================================
SECTION "OverworldVars", WRAM0
wOwPixX::        dw ; Link Overworld pixel X (wOwX * 16)
wOwPixY::        dw ; Link Overworld pixel Y (wOwY * 16)
wOwStepTimer:    db ; 0 = aligned on tile; 1..16 = sliding 1px/frame
wOwSlowStep:     db ; 1 = swamp half-speed step (1px every 2 frames)
wOwMoveDx:       db ; Signed -1, 0, +1
wOwMoveDy:       db ; Signed -1, 0, +1
wOwDir:          db ; 0=Down, 1=Up, 2=Left, 3=Right
wOwAnim:         db ; Walk toggle
wOwPendingEnter:: db ; 0=none, 1=Castle, 2=Town, 3=Palace1, 4=Battle, 5=Cave, 6=SealedPalace
wOwLastTerrain:: db ; Terrain ID under Link
wOwMapH:         db ; Active Overworld height (75 for WH, 46 for DM)
wOwMaxCamY:      dw ; Active max camera Y (1072 for WH, 608 for DM)
wCurrentTown::   db ; 0=Rauru, 1=Ruto, 2=Saria, 3=Mido
wSariaSide::     db ; 0=North (8,59), 1=South (8,61)
wCurCaveKind::   db ; 0=2-way passage, 1=Hammer cave, 2=Treasure cave
wCurCaveDstWorld:: db
wCurCaveDstX::   db
wCurCaveDstY::   db
wCurCaveParam::  db ; 0=CaveRoom, 1=JumpCaveRoom
wTilePatchPending:: db
wTilePatchCol::  db
wTilePatchRow::  db
wTilePatchTiles:: ds 4
; NES-style Overworld Encounter State (3-critter waves: Weak / Hard / Fairy)
wOwMonPool::     ds MAX_OW_MONS * OW_MON_STRIDE ; 6 slots x 8 bytes
wOwEncSubTimer:: db ; 20 -> 0 frame sub-divider (~3 ticks/sec)
wOwEncTimer::    db ; Encounter spawn timer (ticks down ONLY on wild terrain)
wOwMovePx::      db ; Movement pixel counter (wraps 0 every 16 tiles = 256px)
wOwRng::         dw ; 16-bit LFSR RNG
wOwEncounterKind:: db ; Active battle/fairy kind: 1=Weak, 2=Hard, 3=Fairy
wOwEncounterX::  db ; Link tile X when encounter started
wOwEncounterY::  db ; Link tile Y when encounter started
wOwTmpSpawnSkip: db
wOwTmpBucket:    db
wOwTmpRing:      db
wOwTmpLife:      db
wOwTmpTerr:      db
wOwTmpSlotPtr:   dw

SECTION "OverworldTrampolines", ROM0

InitOverworld::
	ldh a, [hCurRomBank]
	push af
	ld a, BANK_CODE_UI
	SetRomBank
	call InitOverworldBanked
	pop af
	SetRomBank
	ret

UpdateOverworld::
	ldh a, [hCurRomBank]
	push af
	ld a, BANK_CODE_UI
	SetRomBank
	call UpdateOverworldBanked
	pop af
	SetRomBank
	ret

RenderOverworld::
	ldh a, [hCurRomBank]
	push af
	ld a, BANK_CODE_UI
	SetRomBank
	call RenderOverworldBanked
	pop af
	SetRomBank
	ret

SECTION "OverworldCode", ROMX, BANK[BANK_CODE_UI]

; -----------------------------------------------------------------------------
; InitOverworldBanked: Loads Overworld tileset, draws initial 22x18 screen around
; (wOwX, wOwY) with LCD OFF!
; -----------------------------------------------------------------------------
InitOverworldBanked:
	xor a
	ld [wOwStepTimer], a
	ld [wOwSlowStep], a
	ld [wOwMoveDx], a
	ld [wOwMoveDy], a
	ld [wOwDir], a
	ld [wOwPendingEnter], a
	ld [wColStreamPending], a
	ld [wRowStreamPending], a
	ld [wTilePatchPending], a

	; Set active map dimensions: bit 0 clear (0=WH, 2=EH) -> 75 rows; bit 0 set (1=DM, 3=MI) -> 46 rows
	ld a, [wOwWorld]
	bit 0, a
	jr nz, .dmBounds
	ld a, OW_WH_MAP_H
	ld [wOwMapH], a
	ld hl, OW_MAX_CAM_Y_WH
	jr .storeCamBounds
.dmBounds:
	ld a, OW_DM_MAP_H
	ld [wOwMapH], a
	ld hl, OW_MAX_CAM_Y_DM
.storeCamBounds:
	ld a, l
	ld [wOwMaxCamY], a
	ld a, h
	ld [wOwMaxCamY + 1], a

	; Cache terrain under Link & initialize NES-style Overworld encounter pool/timers
	ld a, [wOwX]
	ld b, a
	ld a, [wOwY]
	ld c, a
	call GetOwTerrainAtBC
	ld [wOwLastTerrain], a
	call InitOwEncounters

	; Convert (wOwX, wOwY) -> pixels (wOwPixX, wOwPixY)
	call SyncOwPixelsFromTile
	call UpdateOverworldCameraImmediate

	call LoadPermanentFontAndSprites
	call LoadOwOverlaySprites
	ld a, 2 ; Overworld tileset
	call EnsureSceneBgTiles

	; Draw initial 22x18 tiles at floor(wCamX/8), floor(wCamY/8)
	call GetCamTileX
	ld [wPrevCamTileX], a
	call GetCamTileY
	ld [wPrevCamTileY], a

	ld c, a ; Save startTileY in B, wait A = startTileY
	ld b, a ; B = startTileY
	ld a, [wPrevCamTileX]
	ld c, a ; C = startTileX
	ld d, 22
.initCol:
	push bc
	push de
	call BuildOwTileColumnAtB ; C = tileX, B = startTileY
	call WriteColumnDirect
	pop de
	pop bc
	inc c
	dec d
	jr nz, .initCol

	ld a, 1
	ld [wHudSplitEnabled], a
	ld [wHudDirty], a
	ret

SyncOwPixelsFromTile:
	ld a, [wOwX]
	ld l, a
	ld h, 0
	add hl, hl
	add hl, hl
	add hl, hl
	add hl, hl ; *16
	ld a, l
	ld [wOwPixX], a
	ld a, h
	ld [wOwPixX + 1], a

	ld a, [wOwY]
	ld l, a
	ld h, 0
	add hl, hl
	add hl, hl
	add hl, hl
	add hl, hl
	ld a, l
	ld [wOwPixY], a
	ld a, h
	ld [wOwPixY + 1], a
	ret

GetCamTileY::
	ld a, [wCamY]
	ld l, a
	ld a, [wCamY + 1]
	ld h, a
	srl h
	rr l
	srl h
	rr l
	srl h
	rr l
	ld a, l
	ret

; Centers (wCamX, wCamY) on (wOwPixX, wOwPixY) clamped cleanly to Overworld bounds
UpdateOverworldCameraImmediate:
	; CamX = clamp(wOwPixX - 72, 0, OW_MAX_CAM_X)
	ld a, [wOwPixX]
	sub 72
	ld l, a
	ld a, [wOwPixX + 1]
	sbc 0
	ld h, a
	jr nc, .chkMaxX
	ld hl, 0
	jr .storeX
.chkMaxX:
	ld a, h
	cp HIGH(OW_MAX_CAM_X)
	jr c, .storeX
	jr nz, .clampX
	ld a, l
	cp LOW(OW_MAX_CAM_X)
	jr c, .storeX
.clampX:
	ld hl, OW_MAX_CAM_X
.storeX:
	ld a, l
	ld [wCamX], a
	ld a, h
	ld [wCamX + 1], a

	; CamY = clamp(wOwPixY - 56, 0, wOwMaxCamY)
	ld a, [wOwPixY]
	sub 56
	ld l, a
	ld a, [wOwPixY + 1]
	sbc 0
	ld h, a
	jr nc, .chkMaxY
	ld hl, 0
	jr .storeY
.chkMaxY:
	ld a, [wOwMaxCamY + 1]
	ld b, a
	ld a, h
	cp b
	jr c, .storeY
	jr nz, .clampY
	ld a, [wOwMaxCamY]
	ld b, a
	ld a, l
	cp b
	jr c, .storeY
.clampY:
	ld a, [wOwMaxCamY]
	ld l, a
	ld a, [wOwMaxCamY + 1]
	ld h, a
.storeY:
	ld a, l
	ld [wCamY], a
	ld a, h
	ld [wCamY + 1], a
	ret

; -----------------------------------------------------------------------------
; UpdateOverworld: Step movement, collisions, random encounters, landmarks
; -----------------------------------------------------------------------------
; NES bank 2 $8368 checks the standing tile for Three-Eye Rock,
; then the tile ahead for the River Devil.
PlayOverworldFlute:
	ld a, SFX_FLUTE
	call PlaySfx
	ld a, [wOwWorld]
	cp 2
	ret nz
	ld a, [wOwX]
	cp OW_PALACE6_X
	jr nz, .devil
	ld a, [wOwY]
	cp OW_FLUTE_Y
	ret nz
	ld hl, wTownFlags + 1
	set FLAG_P6_REVEALED, [hl]
	ld b, OW_PALACE6_X
	ld c, OW_PALACE6_Y
	call GetOwTerrainAtBC ; respects the seal after completion
	ld e, a
	jp QueueOwTerrainPatch
.devil:
	ld a, [wOwX]
	ld b, a
	ld a, [wOwY]
	ld c, a
	ld a, [wOwDir]
	and a
	jr z, .down
	dec a
	jr z, .up
	dec a
	jr z, .left
	inc b
	jr .check
.left:
	dec b
	jr .check
.down:
	inc c
	jr .check
.up:
	dec c
.check:
	ld a, b
	cp OW_RIVER_DEVIL_X
	ret nz
	ld a, c
	cp OW_RIVER_DEVIL_Y
	ret nz
	ld hl, wTownFlags + 1
	bit FLAG_DEVIL_GONE, [hl]
	ret nz
	set FLAG_DEVIL_GONE, [hl]
	ld e, OWT_DESERT
	call QueueOwTerrainPatch
	ld a, 10
	ld [wOwPendingEnter], a
	ret

UpdateOverworldBanked:
	ld a, [wOwAnim]
	inc a
	ld [wOwAnim], a

	; Update NES-style Overworld encounter timers, spawns, AI, and collision
	call UpdateOwEncounters
	ld a, [wOwPendingEnter]
	and a
	ret nz

	ld a, [wOwStepTimer]
	and a
	jr z, .checkInput

	; Swamp tiles slow Link down to half speed (1px every 2 frames)
	ld b, a
	ld a, [wOwSlowStep]
	and a
	jr z, .doSlide
	ld a, [wOwAnim]
	and 1
	ret nz
.doSlide:
	; Slide 1 pixel in (wOwMoveDx, wOwMoveDy)
	ld a, b
	dec a
	ld [wOwStepTimer], a
	ld hl, wOwMovePx
	inc [hl]

	ld a, [wOwMoveDx]
	bit 7, a
	jr nz, .subX
	and a
	jr z, .doY
	ld hl, wOwPixX
	inc [hl]
	jr nz, .doY
	inc hl
	inc [hl]
	jr .doY
.subX:
	ld a, [wOwPixX]
	sub 1
	ld [wOwPixX], a
	ld a, [wOwPixX + 1]
	sbc 0
	ld [wOwPixX + 1], a
.doY:
	ld a, [wOwMoveDy]
	bit 7, a
	jr nz, .subY
	and a
	jr z, .chkStepEnd
	ld hl, wOwPixY
	inc [hl]
	jr nz, .chkStepEnd
	inc hl
	inc [hl]
	jr .chkStepEnd
.subY:
	ld a, [wOwPixY]
	sub 1
	ld [wOwPixY], a
	ld a, [wOwPixY + 1]
	sbc 0
	ld [wOwPixY + 1], a

.chkStepEnd:
	call UpdateOverworldCameraImmediate
	call UpdateOverworldScroll

	ld a, [wOwStepTimer]
	and a
	ret nz
	; Just finished 16px step -> check landmarks & monster/encounters
	jp OnFinishedOverworldStep

.checkInput:
	ldh a, [hKeysPressed]
	bit B_PAD_B, a
	jr z, .chkDpad
	ld a, [wKeyItems]
	bit KEYITEM_FLUTE, a
	jr z, .chkDpad
	jp PlayOverworldFlute
.chkDpad:
	ldh a, [hKeysHeld]
	bit B_PAD_UP, a
	jr nz, .tryUp
	bit B_PAD_DOWN, a
	jr nz, .tryDown
	bit B_PAD_LEFT, a
	jr nz, .tryLeft
	bit B_PAD_RIGHT, a
	jr nz, .tryRight
	ret

.tryUp:
	ld a, 1
	ld [wOwDir], a
	ld a, [wOwY]
	and a
	ret z
	dec a
	ld c, a
	ld a, [wOwX]
	ld b, a
	ld d, 0
	ld e, -1
	jr TryStartOwStep

.tryDown:
	xor a
	ld [wOwDir], a
	ld a, [wOwMapH]
	dec a
	ld b, a
	ld a, [wOwY]
	cp b
	ret nc
	inc a
	ld c, a
	ld a, [wOwX]
	ld b, a
	ld d, 0
	ld e, 1
	jr TryStartOwStep

.tryLeft:
	ld a, 2
	ld [wOwDir], a
	ld a, [wOwX]
	and a
	ret z
	dec a
	ld b, a
	ld a, [wOwY]
	ld c, a
	ld d, -1
	ld e, 0
	jr TryStartOwStep

.tryRight:
	ld a, 3
	ld [wOwDir], a
	ld a, [wOwX]
	cp OW_MAP_W - 1
	ret nc
	inc a
	ld b, a
	ld a, [wOwY]
	ld c, a
	ld d, 1
	ld e, 0

; Input: B = target tileX, C = target tileY, D = dx, E = dy
TryStartOwStep:
	; East Hyrule (wOwWorld == 2) River Devil blocks the road until Flute is played
	ld a, [wOwWorld]
	cp 2
	jr nz, .notRiverDevil
	ld a, b
	cp OW_RIVER_DEVIL_X
	jr nz, .notRiverDevil
	ld a, c
	cp OW_RIVER_DEVIL_Y
	jr nz, .notRiverDevil
	ld a, [wTownFlags + 1]
	bit FLAG_DEVIL_GONE, a
	jr nz, .notRiverDevil
	ld a, 11
	ld [wOwPendingEnter], a
	ret
.notRiverDevil:
	push de
	push bc
	call GetOwTerrainAtBC ; A = terrain ID (0..15)
	pop bc
	pop de
	cp OWT_WATER
	ret z
	cp OWT_MOUNTAIN
	ret z
	cp OWT_RIVER
	jr z, .chkBootsWater
	; OWT_LAVA is walkable wild terrain in NES Zelda II
	cp OWT_ROCK
	jr nz, .walkable
	jr .chkHammer
.chkBootsWater:
	; Boots allow walking on shallow shoal water (East Hyrule Heart #2 & Palace 5)
	ld a, [wKeyItems]
	bit KEYITEM_BOOTS, a
	ret z
	ld a, OWT_RIVER
	jr .walkable
.chkHammer:

	; Boulder: impassable unless Link has the Hammer!
	ld a, [wHasHammer]
	and a
	ret z
	push de
	push bc
	call BreakBoulderAtBC ; A = replacement terrain, or OWT_ROCK if not in table
	pop bc
	pop de
	cp OWT_ROCK
	ret z

.walkable:
	ld [wOwLastTerrain], a
	cp OWT_SWAMP
	ld a, 1
	jr z, .setSlow
	xor a
.setSlow:
	ld [wOwSlowStep], a
	ld a, b
	ld [wOwX], a
	ld a, c
	ld [wOwY], a
	ld a, d
	ld [wOwMoveDx], a
	ld a, e
	ld [wOwMoveDy], a
	ld a, 16
	ld [wOwStepTimer], a
	ret

OnFinishedOverworldStep:
	; As with rocks, walking into the hidden forest uses the Hammer.
	ld a, [wOwWorld]
	cp 2
	jr nz, .terrain
	ld a, [wOwX]
	cp OW_NEW_KASUTO_X
	jr nz, .terrain
	ld a, [wOwY]
	cp OW_NEW_KASUTO_Y
	jr nz, .terrain
	ld a, [wHasHammer]
	and a
	jr z, .terrain
	ld hl, wTownFlags + 1
	set FLAG_KASUTO_REVEALED, [hl]
.terrain:
	ld a, [wOwX]
	ld b, a
	ld a, [wOwY]
	ld c, a
	call GetOwTerrainAtBC
	ld [wOwLastTerrain], a

	; Check Landmark Coordinates by Terrain Type!
	cp OWT_CASTLE
	jr nz, .notCastle
	ld a, [wOwWorld]
	and a
	jr nz, .notCastle
	ld a, [wOwX]
	cp OW_NORTH_CASTLE_X
	jr nz, .notCastle
	ld a, [wOwY]
	cp OW_NORTH_CASTLE_Y
	jr nz, .notCastle
	ld a, 1 ; North Castle
	ld [wOwPendingEnter], a
	ret

.notCastle:
	; Check Raft docks before terrain checks (WH 61,67 <-> EH 1,46)
	ld a, [wOwWorld]
	and a
	jr nz, .chkEhRaft
	ld a, [wOwX]
	cp OW_WH_RAFT_X
	jp nz, .chkTerrainLandmarks
	ld a, [wOwY]
	cp OW_WH_RAFT_Y
	jp nz, .chkTerrainLandmarks
	ld a, [wKeyItems]
	bit KEYITEM_RAFT, a
	jp z, .needRaftMsg
	ld a, 2
	ld [wOwWorld], a
	ld a, OW_EH_RAFT_X
	ld [wOwX], a
	ld a, OW_EH_RAFT_Y
	ld [wOwY], a
	ld a, 7
	ld [wOwPendingEnter], a
	ret
.chkEhRaft:
	cp 2
	jp nz, .chkMiBridge
	ld a, [wOwX]
	cp OW_EH_RAFT_X
	jp nz, .chkEhMazeBridge
	ld a, [wOwY]
	cp OW_EH_RAFT_Y
	jp nz, .chkEhMazeBridge
	ld a, [wKeyItems]
	bit KEYITEM_RAFT, a
	jr z, .needRaftMsg
	xor a
	ld [wOwWorld], a
	ld a, OW_WH_RAFT_X
	ld [wOwX], a
	ld a, OW_WH_RAFT_Y
	ld [wOwY], a
	ld a, 7
	ld [wOwPendingEnter], a
	ret
.chkEhMazeBridge:
	ld a, [wOwX]
	cp OW_EH_MAZE_X
	jr nz, .chkTerrainLandmarks
	ld a, [wOwY]
	cp OW_EH_MAZE_Y
	jr nz, .chkTerrainLandmarks
	ld a, 3
	ld [wOwWorld], a
	ld a, OW_MI_DOCK_X + 1
	ld [wOwX], a
	ld a, OW_MI_DOCK_Y
	ld [wOwY], a
	ld a, 7
	ld [wOwPendingEnter], a
	ret
.chkMiBridge:
	cp 3
	jr nz, .chkTerrainLandmarks
	ld a, [wOwX]
	cp OW_MI_DOCK_X
	jr nz, .chkTerrainLandmarks
	ld a, [wOwY]
	cp OW_MI_DOCK_Y
	jr nz, .chkTerrainLandmarks
	ld a, 2
	ld [wOwWorld], a
	ld a, OW_EH_MAZE_X - 1
	ld [wOwX], a
	ld a, OW_EH_MAZE_Y
	ld [wOwY], a
	ld a, 7
	ld [wOwPendingEnter], a
	ret
.needRaftMsg:
	ld a, 8
	ld [wOwPendingEnter], a
	ret

.chkTerrainLandmarks:
	ld a, [wOwLastTerrain]
	cp OWT_TOWN
	jp nz, .notTown
	ld a, [wOwWorld]
	and a
	jr z, .whTowns
	cp 2
	jp nz, .notTown
	; East Hyrule towns (4=Nabooru, 5=Darunia, 6=New Kasuto, 7=Old Kasuto)
	ld a, [wOwX]
	cp OW_NABOORU_X
	jr nz, .chkDarunia
	ld a, [wOwY]
	cp OW_NABOORU_Y
	jr nz, .chkDarunia
	ld a, 4
	jp .enterTownA
.chkDarunia:
	ld a, [wOwX]
	cp OW_DARUNIA_X
	jr nz, .chkNewKasuto
	ld a, [wOwY]
	cp OW_DARUNIA_Y
	jr nz, .chkNewKasuto
	ld a, 5
	jp .enterTownA
.chkNewKasuto:
	ld a, [wOwX]
	cp OW_NEW_KASUTO_X
	jr nz, .chkOldKasuto
	ld a, [wOwY]
	cp OW_NEW_KASUTO_Y
	jr nz, .chkOldKasuto
	ld a, 6
	jp .enterTownA
.chkOldKasuto:
	ld a, [wOwX]
	cp OW_OLD_KASUTO_X
	jr nz, .notTown
	ld a, [wOwY]
	cp OW_OLD_KASUTO_Y
	jr nz, .notTown
	ld a, 7
	jp .enterTownA

.whTowns:
	ld a, [wOwX]
	cp OW_RAURU_X
	jr nz, .chkRuto
	ld a, [wOwY]
	cp OW_RAURU_Y
	jr nz, .chkRuto
	xor a ; Town 0: Rauru
	jr .enterTownA
.chkRuto:
	ld a, [wOwX]
	cp OW_RUTO_X
	jr nz, .chkSariaN
	ld a, [wOwY]
	cp OW_RUTO_Y
	jr nz, .chkSariaN
	ld a, 1 ; Town 1: Ruto
	jr .enterTownA
.chkSariaN:
	ld a, [wOwX]
	cp OW_SARIA_N_X
	jr nz, .chkSariaS
	ld a, [wOwY]
	cp OW_SARIA_N_Y
	jr nz, .chkSariaS
	xor a
	ld [wSariaSide], a
	ld a, 2 ; Town 2: Saria
	jr .enterTownA
.chkSariaS:
	ld a, [wOwX]
	cp OW_SARIA_S_X
	jr nz, .chkMido
	ld a, [wOwY]
	cp OW_SARIA_S_Y
	jr nz, .chkMido
	ld a, 1
	ld [wSariaSide], a
	ld a, 2 ; Town 2: Saria
	jr .enterTownA
.chkMido:
	ld a, [wOwX]
	cp OW_MIDO_X
	jr nz, .notTown
	ld a, [wOwY]
	cp OW_MIDO_Y
	jr nz, .notTown
	ld a, 3 ; Town 3: Mido
.enterTownA:
	ld [wCurrentTown], a
	ld a, 2
	ld [wOwPendingEnter], a
	ret

.notTown:
	cp OWT_PALACE
	jp nz, .notPalace
	ld a, [wOwWorld]
	and a
	jr z, .whPalaces
	cp 2
	jr z, .ehPalaces
	; DM (1) or MI (3): Palace 4 at (60, 28)
	ld a, [wOwX]
	cp OW_PALACE4_X
	jp nz, .sealedPalace
	ld a, [wOwY]
	cp OW_PALACE4_Y
	jp nz, .sealedPalace
	ld a, 3
	jr .chkPalaceIdx
.whPalaces:
	ld a, [wOwX]
	cp OW_PALACE1_X
	jr nz, .chkP2
	ld a, [wOwY]
	cp OW_PALACE1_Y
	jr nz, .chkP2
	xor a
	jr .chkPalaceIdx
.chkP2:
	cp OW_PALACE2_X
	jr nz, .chkP3
	ld a, [wOwY]
	cp OW_PALACE2_Y
	jr nz, .chkP3
	ld a, 1
	jr .chkPalaceIdx
.chkP3:
	ld a, [wOwX]
	cp OW_PALACE3_X
	jp nz, .sealedPalace
	ld a, [wOwY]
	cp OW_PALACE3_Y
	jp nz, .sealedPalace
	ld a, 2
	jr .chkPalaceIdx
.ehPalaces:
	ld a, [wOwX]
	cp OW_PALACE5_X
	jr nz, .chkP6
	ld a, [wOwY]
	cp OW_PALACE5_Y
	jr nz, .chkP6
	ld a, 4
	jr .chkPalaceIdx
.chkP6:
	cp OW_PALACE6_X
	jr nz, .chkGp
	ld a, [wOwY]
	cp OW_PALACE6_Y
	jr nz, .chkGp
	ld a, 5
	jr .chkPalaceIdx
.chkGp:
	ld a, [wOwX]
	cp OW_GP_X
	jr nz, .sealedPalace
	ld a, [wOwY]
	cp OW_GP_Y
	jr nz, .sealedPalace
	; The electric barrier inside the entrance checks the six crystals.
	ld a, 6
.chkPalaceIdx:
	ld [wCurPalace], a
	call BitMaskA
	call IsPalaceSealed
	jr nz, .sealedPalace
	ld a, 3 ; Palace
	ld [wOwPendingEnter], a
	ret
.sealedPalace:
	ld a, 6 ; Sealed Palace dialog
	ld [wOwPendingEnter], a
	ret

.notPalace:
	call LookupOwKeyArea
	ret c
	ld a, [wOwLastTerrain]
	cp OWT_BRIDGE
	ret nz
	ld a, [wOwWorld]
	cp 2
	ld a, 0 ; BiomeWhBridge01
	ld b, OW_ENC_WEAK
	jr c, .bridgeFallback
	ld a, 18 ; BiomeEhBridge00
	ld b, OW_ENC_HARD
.bridgeFallback:
	ld [wCurUniqueRoom], a
	ld a, b
	ld [wOwEncounterKind], a
	ld a, 6
	ld [wExitDir], a
	ld a, LOW(512)
	ld [wRoomSpawnX], a
	ld a, HIGH(512)
	ld [wRoomSpawnX + 1], a
	xor a
	ld [wRoomSpawnY], a
	ld [wRoomSpawnFacing], a
	ld a, 2 ; one-way (no warp)
	ld [wCurCaveKind], a
	ld a, 4
	ld [wOwPendingEnter], a
	ret

; Trampolines to BANK_BATTLE Overworld encounter engine
InitOwEncounters:
	ld hl, InitOwEncountersBanked
	jp CallBankBattleHL

UpdateOwEncounters:
	ld hl, UpdateOwEncountersBanked
	jp CallBankBattleHL

RenderOwMonsters:
	ld hl, RenderOwMonstersBanked
	jp CallBankBattleHL

SECTION "OverworldRom0", ROM0

; Calls HL in BANK_BATTLE, preserving current ROM bank
CallBankBattleHL::
	ldh a, [hCurRomBank]
	push af
	ld a, BANK_BATTLE
	SetRomBank
	call .callHL
	pop af
	SetRomBank
	ret
.callHL:
	jp hl

; Calls HL in BANK_WORLD, preserving current ROM bank
CallBankWorldHL::
	ldh a, [hCurRomBank]
	push af
	ld a, BANK_WORLD
	SetRomBank
	call .callHL
	pop af
	SetRomBank
	ret
.callHL:
	jp hl

; Calls HL in BANK_GFX, preserving current ROM bank
CallBankGfxHL::
	ldh a, [hCurRomBank]
	push af
	ld a, BANK_GFX
	SetRomBank
	call .callHL
	pop af
	SetRomBank
	ret
.callHL:
	jp hl

; Input B = tileX (0..63), C = tileY (0..mapH-1) -> Output A = terrain ID (0..15)
; Preserves B, C, D, E
GetOwTerrainAtBC::
	ldh a, [hCurRomBank]
	push af
	push de
	ld a, BANK_WORLD
	SetRomBank

	push bc
	; Nibble-packed: HL = OwMapPtrs[wOwWorld & 3] + C * 32 + (B >> 1)
	ld l, c
	ld h, 0
	add hl, hl
	add hl, hl
	add hl, hl
	add hl, hl
	add hl, hl ; *32
	ld e, b
	srl e
	ld d, 0
	add hl, de
	push hl
	ld a, [wOwWorld]
	and 3
	add a, a
	ld e, a
	ld d, 0
	ld hl, OwMapPtrs
	add hl, de
	ld a, [hli]
	ld d, [hl]
	ld e, a
	pop hl
	add hl, de
	ld a, [hl]
	pop bc
	bit 0, b
	jr nz, .lowNib
	swap a
.lowNib:
	and $0F
	call ResolveEastLandmark

	cp OWT_ROCK
	jr nz, .chkPalace
	call ResolveBrokenBoulderAtBC ; If bit in wBrokenBoulders set, replaces A with cleared terrain
	jr .doneTerrain
.chkPalace:
	cp OWT_PALACE
	jr nz, .doneTerrain
	call ResolveClearedPalaceAtBC ; Sealed palaces turn into mountains
.doneTerrain:
	pop de
	ld l, a
	pop af
	SetRomBank
	ld a, l
	ret

ResolveEastLandmark:
	ld d, a
	ld a, [wOwWorld]
	cp 2
	jr nz, .raw
	ld hl, wTownFlags + 1
	ld a, b
	cp OW_PALACE6_X
	jr nz, .forest
	ld a, c
	cp OW_PALACE6_Y
	jr nz, .raw
	bit FLAG_P6_REVEALED, [hl]
	jr z, .raw
	ld a, OWT_PALACE
	ret
.forest:
	cp OW_NEW_KASUTO_X
	jr nz, .devil
	ld a, c
	cp OW_NEW_KASUTO_Y
	jr nz, .raw
	bit FLAG_KASUTO_REVEALED, [hl]
	jr z, .raw
	ld a, OWT_TOWN
	ret
.devil:
	cp OW_RIVER_DEVIL_X
	jr nz, .raw
	ld a, c
	cp OW_RIVER_DEVIL_Y
	jr nz, .raw
	bit FLAG_DEVIL_GONE, [hl]
	jr z, .raw
	ld a, OWT_DESERT
	ret
.raw:
	ld a, d
	ret

; BANK_WORLD must be mapped! Input B = tileX, C = tileY.
; Output A = replacement terrain if boulder already broken, else OWT_ROCK. Preserves BC.
ResolveBrokenBoulderAtBC:
	ld hl, BoulderTable
.loop:
	ld a, [hl]
	cp $FF
	jr z, .keepRock
	ld d, a
	ld a, [wOwWorld]
	cp d
	jr nz, .next5
	inc hl
	ld a, [hli] ; x
	cp b
	jr nz, .next3
	ld a, [hli] ; y
	cp c
	jr nz, .next2
	ld d, [hl] ; bitmask
	inc hl
	ld a, [wBrokenBoulders]
	and d
	jr z, .keepRock
	ld a, [hl] ; replacement terrain
	ret
.next5:
	inc hl
	inc hl
	inc hl
	inc hl
	inc hl
	jr .loop
.next3:
	inc hl
.next2:
	inc hl
	inc hl
	jr .loop
.keepRock:
	ld a, OWT_ROCK
	ret


; NES banks 1/2 $879B. A = one palace bit. NZ only if both the crystal
; and that palace's treasure are recorded. Preserve BC for terrain reads.
IsPalaceSealed:
	ld d, a
	ld a, [wPalacesCleared]
	and d
	ret z
	bit 0, d
	jr z, .keyItem
	ld a, [wHasCandle]
	and a
	ret
.keyItem:
	ld a, [wKeyItems]
	bit 1, d
	jr nz, .glove
	bit 2, d
	jr nz, .raft
	bit 3, d
	jr nz, .boots
	bit 4, d
	jr nz, .flute
	bit 5, d
	jr nz, .cross
	or 1 ; Great Palace completion has no treasure
	ret
.glove:
	bit KEYITEM_GLOVE, a
	ret
.raft:
	bit KEYITEM_RAFT, a
	ret
.boots:
	bit KEYITEM_BOOTS, a
	ret
.flute:
	bit KEYITEM_FLUTE, a
	ret
.cross:
	bit KEYITEM_CROSS, a
	ret

; BANK_WORLD must be mapped! Input B = tileX, C = tileY.
; Output A = OWT_MOUNTAIN if palace sealed, else OWT_PALACE. Preserves BC.
ResolveClearedPalaceAtBC:
	ld hl, ClearedPalaceTable
.loop:
	ld a, [hli]
	cp $FF
	jr z, .keepPalace
	ld d, a
	ld a, [wOwWorld]
	cp d
	jr nz, .next3
	ld a, [hli] ; x
	cp b
	jr nz, .next2
	ld a, [hli] ; y
	cp c
	jr nz, .next1
	ld a, [hl] ; palace bitmask
	call IsPalaceSealed
	jr z, .keepPalace
	ld a, OWT_MOUNTAIN
	ret
.next3:
	inc hl
.next2:
	inc hl
.next1:
	inc hl
	jr .loop
.keepPalace:
	ld a, OWT_PALACE
	ret

QueueOwTerrainPatch:
	; Queue 2x2 VRAM patch for replacement terrain E at (B*2, C*2)
	ld a, b
	add a, a
	ld [wTilePatchCol], a
	ld a, c
	add a, a
	ld [wTilePatchRow], a
	ld a, e
	add a, a
	add a, a
	ld hl, wTilePatchTiles
	ld [hli], a
	inc a
	ld [hli], a
	inc a
	ld [hli], a
	inc a
	ld [hl], a
	ld a, 1
	ld [wTilePatchPending], a
	ret

; Breaks boulder at (B, C) using Hammer, updates wBrokenBoulders, plays SFX,
; queues VRAM patch, and returns replacement terrain in A (or OWT_ROCK if none).
BreakBoulderAtBC:
	ldh a, [hCurRomBank]
	push af
	ld a, BANK_WORLD
	SetRomBank

	ld hl, BoulderTable
.loop:
	ld a, [hl]
	cp $FF
	jr z, .notFound
	ld d, a
	ld a, [wOwWorld]
	cp d
	jr nz, .next5
	inc hl
	ld a, [hli] ; x
	cp b
	jr nz, .next3
	ld a, [hli] ; y
	cp c
	jr nz, .next2
	ld d, [hl] ; bitmask
	inc hl
	ld e, [hl] ; replacement terrain
	ld a, [wBrokenBoulders]
	or d
	ld [wBrokenBoulders], a

	call QueueOwTerrainPatch

	pop af
	SetRomBank
	push de
	ld a, SFX_EXPLODE
	call PlaySfx
	pop de
	ld a, e
	ret
.next5:
	inc hl
	inc hl
	inc hl
	inc hl
	inc hl
	jr .loop
.next3:
	inc hl
.next2:
	inc hl
	inc hl
	jr .loop
.notFound:
	pop af
	SetRomBank
	ld a, OWT_ROCK
	ret

; Looks up (wOwWorld, wOwX, wOwY) in OwKeyAreaTable (BANK_UNIQUE). Returns CY=1 & queues wOwPendingEnter if matched.
LookupOwKeyArea:
	ldh a, [hCurRomBank]
	push af
	ld a, BANK_UNIQUE
	SetRomBank

	ld a, [wOwX]
	ld b, a
	ld a, [wOwY]
	ld c, a
	ld hl, OwKeyAreaTable
.kaLoop:
	ld a, [hl]
	cp $FF
	jp z, .kaNotFound
	ld d, a
	ld a, [wOwWorld]
	cp d
	jp nz, .kaSkip12
	inc hl
	ld a, [hli] ; x
	cp b
	jp nz, .kaSkip10
	ld a, [hli] ; y
	cp c
	jp nz, .kaSkip9
	; Match! Entry remaining bytes: kind, roomId, exitDir, dw spawnX, dstW, dstX, dstY, ckind
	ld a, [hli] ; kind
	ld d, a
	ld a, [hli] ; roomId
	ld [wCurUniqueRoom], a
	ld a, [hli] ; exitDir
	ld [wExitDir], a
	ld a, [hli] ; spawnX lo
	ld [wRoomSpawnX], a
	ld a, [hli] ; spawnX hi
	ld [wRoomSpawnX + 1], a
	xor a
	ld [wRoomSpawnY], a
	ld [wRoomSpawnFacing], a
	ld a, [hli] ; dstW
	ld [wCurCaveDstWorld], a
	ld a, [hli] ; dstX
	ld [wCurCaveDstX], a
	ld a, [hli] ; dstY
	ld [wCurCaveDstY], a
	ld a, [hl]  ; ckind
	ld [wCurCaveKind], a

	ld a, d
	cp KEY_AREA_BAGU
	jr z, .kaBagu
	cp KEY_AREA_TOMB
	jr z, .kaTomb
	cp KEY_AREA_CAVE
	jr z, .kaCave
	; KEY_AREA_BIOME
	ld a, [wCurUniqueRoom]
	cp 5 ; BiomeWhFairy
	jr z, .kaFairy
	cp 33 ; BiomeEhFairy
	jr z, .kaFairy
	cp 11 ; BiomeWhSpec50
	jr z, .kaSpec50
	ld a, [wOwWorld]
	cp 2
	ld a, OW_ENC_WEAK
	jr c, .kaSetEnc
	ld a, OW_ENC_HARD
	jr .kaSetEnc
.kaFairy:
	ld a, OW_ENC_FAIRY
	jr .kaSetEnc
.kaSpec50:
	ld a, OW_ENC_SPEC_50
.kaSetEnc:
	ld [wOwEncounterKind], a
	ld a, 4
	jr .kaDone
.kaCave:
	ld a, 5
	jr .kaDone
.kaBagu:
	ld a, 8
	ld [wCurrentTown], a
	ld a, 2
	jr .kaDone
.kaTomb:
	ld a, 9
	ld [wCurrentTown], a
	ld a, 2
.kaDone:
	ld [wOwPendingEnter], a
	pop af
	SetRomBank
	scf
	ret
.kaSkip12:
	ld de, 12
	add hl, de
	jp .kaLoop
.kaSkip10:
	ld de, 10
	add hl, de
	jp .kaLoop
.kaSkip9:
	ld de, 9
	add hl, de
	jp .kaLoop
.kaNotFound:
	pop af
	SetRomBank
	and a
	ret

; Flushes 2x2 boulder replacement tiles to TILEMAP0 during VBlank
FlushOwTilePatchVBlank::
	ld a, [wTilePatchRow]
	and 31
	ld l, a
	ld h, 0
	add hl, hl
	add hl, hl
	add hl, hl
	add hl, hl
	add hl, hl ; *32
	ld a, [wTilePatchCol]
	and 31
	ld c, a
	or l
	ld l, a
	ld a, h
	add HIGH(TILEMAP0)
	ld h, a

	ld de, wTilePatchTiles
	ld a, [de] ; TL
	inc de
	ld [hl], a

	; BL = ((row + 1) & 31) * 32 + col
	push hl
	ld a, [wTilePatchRow]
	inc a
	and 31
	ld l, a
	ld h, 0
	add hl, hl
	add hl, hl
	add hl, hl
	add hl, hl
	add hl, hl
	ld a, c
	or l
	ld l, a
	ld a, h
	add HIGH(TILEMAP0)
	ld h, a
	ld a, [de] ; BL
	inc de
	ld [hl], a
	pop hl

	; TR = (row & 31) * 32 + ((col + 1) & 31)
	ld a, c
	inc a
	and 31
	ld c, a
	ld a, l
	and $E0
	or c
	ld l, a
	ld a, [de] ; TR
	inc de
	ld [hl], a

	; BR = ((row + 1) & 31) * 32 + ((col + 1) & 31)
	ld a, [wTilePatchRow]
	inc a
	and 31
	ld l, a
	ld h, 0
	add hl, hl
	add hl, hl
	add hl, hl
	add hl, hl
	add hl, hl
	ld a, c
	or l
	ld l, a
	ld a, h
	add HIGH(TILEMAP0)
	ld h, a
	ld a, [de] ; BR
	ld [hl], a

	xor a
	ld [wTilePatchPending], a
	ret

SECTION "OverworldScrollCode", ROMX, BANK[BANK_CODE_UI]

; -----------------------------------------------------------------------------
; UpdateOverworldScroll: Streams 8px column and/or row on camera boundary cross
; -----------------------------------------------------------------------------
UpdateOverworldScroll:
	call GetCamTileX
	ld b, a
	ld a, [wPrevCamTileX]
	cp b
	jr z, .checkY
	jr c, .scrollRight
	; Scrolled Left
	ld a, b
	ld [wPrevCamTileX], a
	ld c, a
	jr .doCol
.scrollRight:
	ld a, b
	ld [wPrevCamTileX], a
	add SCREEN_WIDTH
	ld c, a
.doCol:
	call GetCamTileY
	ld b, a
	call BuildOwTileColumnAtB
	ld a, 1
	ld [wColStreamPending], a

.checkY:
	call GetCamTileY
	ld b, a
	ld a, [wPrevCamTileY]
	cp b
	ret z
	jr c, .scrollDown
	; Scrolled Up
	ld a, b
	ld [wPrevCamTileY], a
	ld c, a ; target world tileY = b
	jr .doRow
.scrollDown:
	ld a, b
	ld [wPrevCamTileY], a
	add 16 ; 128px viewport = 16 tiles tall
	ld c, a
.doRow:
	call BuildOwTileRowAtC
	ld a, 1
	ld [wRowStreamPending], a
	ret

; Builds 18 vertical 8x8 Overworld tiles at world tileX = C, starting world tileY = B
BuildOwTileColumnAtB:
	; VRAM addr = TILEMAP0 + (B & 31)*32 + (C & 31)
	push bc
	ld a, b
	and 31
	ld l, a
	ld h, 0
	add hl, hl
	add hl, hl
	add hl, hl
	add hl, hl
	add hl, hl ; *32
	ld a, c
	and 31
	or l
	ld [wColStreamAddr], a
	ld a, h
	add HIGH(TILEMAP0)
	ld [wColStreamAddr + 1], a
	pop bc

	ld a, c
	srl a ; metaX = C >> 1
	cp OW_MAP_W
	jr c, .xOk
	ld a, OW_MAP_W - 1
.xOk:
	ld d, a ; D = metaX
	ld a, c
	and 1
	ld e, a ; E = halfX (0=left, 1=right)

	ld hl, wColStreamBuf
	ld c, SCREEN_HEIGHT ; 18 vertical tiles
.loop:
	push bc
	push de
	push hl
	ld a, b ; world tileY
	srl a ; metaY
	push hl
	ld hl, wOwMapH
	cp [hl]
	jr c, .yOk
	ld a, [hl]
	dec a
.yOk:
	pop hl
	ld h, b ; H = world tileY
	ld b, d ; B = metaX
	ld c, a ; C = metaY
	push hl
	call GetOwTerrainAtBC ; A = terrain (0..15)
	pop hl
	; tile idx = A*4 + E*2 + (H & 1)
	add a, a
	add a, a
	bit 0, e
	jr z, .leftH
	add a, 2
.leftH:
	bit 0, h
	jr z, .topH
	inc a
.topH:
	pop hl
	ld [hli], a
	pop de
	pop bc
	inc b
	dec c
	jr nz, .loop
	ret

; Builds 22 horizontal 8x8 Overworld tiles at world tileY = C
BuildOwTileRowAtC:
	ld a, c
	and 31
	ld l, a
	ld h, 0
	add hl, hl
	add hl, hl
	add hl, hl
	add hl, hl
	add hl, hl ; *32
	ld a, l
	ld [wRowStreamAddr], a
	ld a, h
	add HIGH(TILEMAP0)
	ld [wRowStreamAddr + 1], a

	call GetCamTileX
	ld [wRowStreamCol], a ; start col 0..127 (&31 handled in flush)
	ld d, a ; D = world tileX
	ld b, c ; B = world tileY
	ld a, b
	srl a
	push hl
	ld hl, wOwMapH
	cp [hl]
	jr c, .yOk
	ld a, [hl]
	dec a
.yOk:
	pop hl
	ld c, a ; C = metaY
	ld hl, wRowStreamBuf
	ld e, 22
.rloop:
	push bc
	push de
	push hl
	ld a, d
	srl a
	cp OW_MAP_W
	jr c, .xOk
	ld a, OW_MAP_W - 1
.xOk:
	ld h, b ; world tileY
	ld e, d ; world tileX
	ld b, a ; metaX
	push hl
	push de
	call GetOwTerrainAtBC ; A = terrain 0..15
	pop de
	pop hl
	add a, a
	add a, a
	bit 0, e
	jr z, .lx
	add a, 2
.lx:
	bit 0, h
	jr z, .ty
	inc a
.ty:
	pop hl
	ld [hli], a
	pop de
	pop bc
	inc d
	dec e
	jr nz, .rloop
	ret

; -----------------------------------------------------------------------------
; RenderOverworld: Draws Overworld Link & patrolling Monster via PushOamSprite
; -----------------------------------------------------------------------------
RenderOverworldBanked:
	; Overworld Link screen X = wOwPixX - wCamX + OAM_X_OFS + 4 (center 8x16 NES sprite in 16x16 tile)
	ld a, [wCamX]
	ld e, a
	ld a, [wOwPixX]
	sub e
	add OAM_X_OFS + 4
	ld b, a

	; Overworld Link screen OAM Y = wOwPixY - wCamY + 32 (viewport starts at LY=16 -> +16 + OAM_Y_OFS)
	ld a, [wCamY]
	ld e, a
	ld a, [wOwPixY]
	sub e
	add 32
	ld d, a

	; NES Overworld Link: 8x16 sprite with 8px walk stride flip/frame toggle on wOwStepTimer bit 3
	ld a, [wOwStepTimer]
	and 8
	ld c, a

	ld a, [wOwDir]
	cp 2
	jr z, .faceLeft
	cp 3
	jr z, .faceRight
	cp 1
	ld a, SPR_OW_LINK_UP
	jr z, .drawVert
	ld a, SPR_OW_LINK_DOWN
.drawVert:
	ld e, 0
	inc c
	dec c
	jr z, .pushLink
	ld e, OAM_XFLIP
	jr .pushLink

.faceLeft:
	ld e, 0
	jr .pickSideFrame

.faceRight:
	ld e, OAM_XFLIP
.pickSideFrame:
	ld a, SPR_OW_LINK_SIDE1
	inc c
	dec c
	jr z, .pushLink
	ld a, SPR_OW_LINK_SIDE2
.pushLink:
	call PushOamSprite
	jp RenderOwMonsters

; =============================================================================
; NES-Style Overworld Encounter Spawner, AI & Renderer (BANK_BATTLE)
; =============================================================================
def OM_TYPE equ 0 ; 0=empty, 1=Weak, 2=Hard, 3=Fairy
def OM_XLO  equ 1
def OM_XHI  equ 2
def OM_YLO  equ 3
def OM_YHI  equ 4
def OM_VX   equ 5 ; Signed -1, 0, +1
def OM_VY   equ 6 ; Signed -1, 0, +1
def OM_LIFE equ 7 ; Countdown in 16-frame ticks

SECTION "OwEncounterBanked", ROMX, BANK[BANK_BATTLE]

; Input: A = OW_ENC_*, B = terrain idx (0..5 wild, 6=Road) -> picks wCurUniqueRoom & wExitDir for random encounter
SelectRndBattleBiome:
	cp OW_ENC_FAIRY
	jr nz, .notFairy
	ld a, 4
	ld [wExitDir], a
	ld a, [wOwWorld]
	cp 2
	ld a, 5 ; BiomeWhFairy
	jr c, .setRoom
	ld a, 33 ; BiomeEhFairy
	jr .setRoom
.notFairy:
	push af
	ld a, 5 ; Center spawn in arena (48-col wild or 16-col empty road)
	ld [wExitDir], a
	pop af
	ld c, a ; save OW_ENC_*
	ld a, b
	cp 6 ; Road/path tile -> empty single-screen desert encounter (NES Bank 1/2 Area $39 page 1)
	jr nz, .notRoad
	ld a, [wOwWorld]
	cp 2
	ld a, 57 ; BiomeRndWhRoad (16-col empty desert, 0 enemies)
	jr c, .setRoom
	ld a, 69 ; BiomeRndEhRoad (16-col empty desert, 0 enemies)
	jr .setRoom
.notRoad:
	sla b ; B = terrainIdx * 2
	ld a, c
	cp OW_ENC_HARD
	jr nz, .notHard
	inc b
.notHard:
	ld a, [wOwWorld]
	cp 2
	ld a, b
	jr c, .whIdx
	add 12
.whIdx:
	ld e, a
	ld d, 0
	ld hl, RndBiomeTable
	add hl, de
	ld a, [hl]
.setRoom:
	ld [wCurUniqueRoom], a
	ld a, 2 ; one-way exit back to entry tile
	ld [wCurCaveKind], a
	ret

RndBiomeTable:
	; WH/DM (world < 2): Grass W/H, Desert W/H, Forest W/H, Swamp W/H, Grave W/H, Lava W/H
	db 49, 50, 47, 48, 51, 52, 53, 54, 55, 56, 68, 68
	; EH/MI (world >= 2): Grass W/H, Desert W/H, Forest W/H, Swamp W/H, Grave W/H, Lava W/H
	db 60, 61, 58, 59, 62, 63, 64, 65, 66, 67, 68, 68

ClearOwMonPoolBanked:
	ld hl, wOwMonPool
	ld bc, MAX_OW_MONS * OW_MON_STRIDE
	xor a
	jp MemSet

InitOwEncountersBanked::
	call ClearOwMonPoolBanked
	xor a
	ld [wOwEncounterKind], a
	ld a, 20
	ld [wOwEncSubTimer], a
	; Vanilla NES Zelda II initializes encounter timer to 8 (~2.7s grace period)
	ld a, 8
	ld [wOwEncTimer], a
	ld a, 1
	ld [wOwMovePx], a
	ld a, [wOwRng]
	ld b, a
	ld a, [wOwRng + 1]
	or b
	ret nz
	ld a, $E1
	ld [wOwRng], a
	ld a, $AC
	ld [wOwRng + 1], a
	ret

; 16-bit Galois LFSR + joypad entropy -> returns pseudo-random byte in A (preserves BC, DE)
StepOwRngBanked:
	push hl
	ld a, [wOwRng]
	ld l, a
	ld a, [wOwRng + 1]
	ld h, a
	or l
	jr nz, .nz
	ld hl, $ACE1
.nz:
	srl h
	rr l
	jr nc, .noXor
	ld a, h
	xor $B4
	ld h, a
.noXor:
	ldh a, [hKeysPressed]
	xor l
	ld l, a
	or h
	jr nz, .store
	ld l, $5A
.store:
	ld a, l
	ld [wOwRng], a
	ld a, h
	ld [wOwRng + 1], a
	xor l
	pop hl
	ret

; Input: A = OWT_* terrain ID. Output: CY=1 & A=0..5 if wild encounter terrain, else CY=0.
; Preserves B, C, D, E.
GetEncounterTerrainIdxA:
	push bc
	ld c, a ; C = target terrain ID
	ld hl, OwEncTerrainList
	ld b, 0
.lp:
	ld a, [hli]
	cp c
	jr z, .found
	inc b
	ld a, b
	cp 6
	jr c, .lp
	pop bc
	and a ; CY = 0
	ret
.found:
	ld a, b
	pop bc
	scf ; CY = 1
	ret

UpdateOwEncountersBanked::
	call StepOwRngBanked

	; Only tick encounter timers & spawn on wild terrain; standing on Road/Bridge/etc. pauses timers!
	ld a, [wOwLastTerrain]
	call GetEncounterTerrainIdxA
	jr nc, .onSafeTile

	ld [wOwTmpTerr], a

	; Sub-divider: 20 frames per tick (~3 ticks/sec, matching NES $0500/$0516)
	ld hl, wOwEncSubTimer
	dec [hl]
	jr nz, .chkMoveStepWrap
	ld [hl], 20
	ld hl, wOwEncTimer
	ld a, [hl]
	and a
	jr z, .chkMoveStepWrap
	dec [hl]

.chkMoveStepWrap:
	; 16-tile step counter (wOwMovePx wraps to 0 every 256px) OR encounter timer == 0
	ld a, [wOwMovePx]
	and a
	jr nz, .chkTimerZero
	ld a, 1
	ld [wOwMovePx], a
	jr .doSpawn
.chkTimerZero:
	ld a, [wOwEncTimer]
	and a
	jr nz, .updateMons
.doSpawn:
	call SpawnOwWaveBanked
	jr .updateMons

.onSafeTile:
	; Landing 16th step on a path tile cancels the step-spawn without ticking timers
	ld a, [wOwMovePx]
	and a
	jr nz, .updateMons
	ld a, 1
	ld [wOwMovePx], a

.updateMons:
	ld hl, wOwMonPool
	ld b, MAX_OW_MONS
.monLoop:
	push bc
	push hl
	ld a, [hl] ; OM_TYPE
	and a
	jp z, .nextMon

	ld a, l
	ld [wOwTmpSlotPtr], a
	ld a, h
	ld [wOwTmpSlotPtr + 1], a

	; Every 16 frames: tick lifetime & update AI velocity
	ld a, [wOwAnim]
	and $0F
	jr nz, .moveMon

	ld de, OM_LIFE
	add hl, de
	dec [hl]
	jr nz, .pickAi
	call DespawnCurOwSlot
	jp .nextMon

.pickAi:
	call UpdateOwSlotVelocity

.moveMon:
	; Move every frame (1.0 px/frame, matching NES Zelda II Bank 0 $8332)
	call MoveCurOwSlotByVel

.chkOffscreen:
	call CheckDespawnCurOwSlotOffscreen
	jr c, .nextMon

	; Check collision with Link (trigger on wild encounter terrain or Road/path tile)
	call CheckCurOwSlotHitsLink
	jr nc, .nextMon
	call GetLinkCenterTerrainA
	ld c, a ; C = OWT_* terrain at Link's center (preserved by GetEncounterTerrainIdxA)
	call GetEncounterTerrainIdxA
	jr c, .trigEnc
	ld a, c
	cp OWT_ROAD
	jr nz, .nextMon
	ld a, 6 ; Road/path terrain index
.trigEnc:
	; Trigger Encounter (Weak / Hard / Fairy / Road)!
	ld b, a ; B = terrain idx (0..5 wild, 6=Road)
	ld a, c ; A = OWT_* terrain at Link's center
	ld [wOwLastTerrain], a
	call GetCurOwSlotPtr
	ld a, [hl] ; OM_TYPE (1..3)
	ld [wOwEncounterKind], a
	call SelectRndBattleBiome
	ld a, [wOwX]
	ld [wOwEncounterX], a
	ld a, [wOwY]
	ld [wOwEncounterY], a
	call ClearOwMonPoolBanked
	ld a, 4
	ld [wOwPendingEnter], a
	pop hl
	pop bc
	ret

.nextMon:
	pop hl
	ld a, l
	add OW_MON_STRIDE
	ld l, a
	jr nc, .nc
	inc h
.nc:
	pop bc
	dec b
	jp nz, .monLoop
	ret

GetCurOwSlotPtr:
	ld a, [wOwTmpSlotPtr]
	ld l, a
	ld a, [wOwTmpSlotPtr + 1]
	ld h, a
	ret

; Returns A = OWT_* terrain at Link's pixel center ((wOwPixX + 8) >> 4, (wOwPixY + 8) >> 4)
GetLinkCenterTerrainA:
	ld a, [wOwPixX]
	add a, 8
	ld l, a
	ld a, [wOwPixX + 1]
	adc 0
	ld h, a
	srl h
	rr l
	srl h
	rr l
	srl h
	rr l
	srl h
	rr l
	ld b, l ; B = tileX

	ld a, [wOwPixY]
	add a, 8
	ld l, a
	ld a, [wOwPixY + 1]
	adc 0
	ld h, a
	srl h
	rr l
	srl h
	rr l
	srl h
	rr l
	srl h
	rr l
	ld c, l ; C = tileY
	jp GetOwTerrainAtBC

DespawnCurOwSlot:
	call GetCurOwSlotPtr
	xor a
	ld [hl], a
	ret

; Spawns 3 critters in 3 of 4 cardinal spots around Link using NES terrain tables
SpawnOwWaveBanked:
	ld a, [wOwTmpTerr]
	ld e, a
	ld d, 0

	; Reload terrain encounter timer and reset step counter so timer + step don't back-to-back spawn
	ld hl, OwTerrainTimerTable
	add hl, de
	ld a, [hl]
	ld [wOwEncTimer], a
	ld a, 1
	ld [wOwMovePx], a

	; Skip spawning if any overworld critter from the current wave is still active
	ld hl, wOwMonPool
	ld b, MAX_OW_MONS
.chkActive:
	ld a, [hl]
	and a
	ret nz
	ld a, l
	add OW_MON_STRIDE
	ld l, a
	jr nc, .chkActiveNc
	inc h
.chkActiveNc:
	dec b
	jr nz, .chkActive

	; Load critter lifetime & spawn ring
	ld hl, OwMonsterLifeTable
	add hl, de
	ld a, [hl]
	ld [wOwTmpLife], a

	ld hl, OwTerrainRingTable
	add hl, de
	ld a, [hl]
	ld [wOwTmpRing], a

	; Pick bucket (0..3) from PRNG vs 4 terrain thresholds
	call StepOwRngBanked
	ld b, a ; B = random 0..255
	ld a, e
	add a, a
	add a, a ; terrain * 4
	add a, 3
	ld e, a
	ld hl, OwTerrainBucketThresh
	add hl, de
	ld c, 3
.bucketLoop:
	ld a, b
	cp [hl]
	jr nc, .gotBucket
	dec hl
	dec c
	jr nz, .bucketLoop
.gotBucket:
	ld a, c
	ld [wOwTmpBucket], a

	; Pick 1 of 4 cardinal slots to skip (spawns 3 critters)
	call StepOwRngBanked
	and 3
	ld [wOwTmpSpawnSkip], a

	ld b, 0 ; dir = 0..3
.dirLoop:
	ld a, [wOwTmpSpawnSkip]
	cp b
	jp z, .nextDir

	; Find first empty slot in wOwMonPool
	push bc
	ld hl, wOwMonPool
	ld c, MAX_OW_MONS
.findSlot:
	ld a, [hl]
	and a
	jr z, .gotSlot
	ld a, l
	add OW_MON_STRIDE
	ld l, a
	jr nc, .sNc
	inc h
.sNc:
	dec c
	jr nz, .findSlot
	pop bc
	ret ; Pool full

.gotSlot:
	pop bc ; B = dir (0..3), HL = free slot
	ld a, l
	ld [wOwTmpSlotPtr], a
	ld a, h
	ld [wOwTmpSlotPtr + 1], a
	push bc ; save B = dir

	; Compute offset pointer: OwSpawnOffsets + (wOwTmpRing * 8) + (dir * 2)
	ld a, [wOwTmpRing]
	add a, a
	add a, a
	add a, a ; ring * 8
	ld c, b
	sla c ; dir * 2
	add a, c
	ld e, a
	ld d, 0
	ld hl, OwSpawnOffsets
	add hl, de
	ld c, [hl] ; signed dx
	inc hl
	ld e, [hl] ; signed dy

	; spawnX (HL) = wOwPixX + signed C
	ld a, [wOwPixX]
	ld l, a
	ld a, [wOwPixX + 1]
	ld h, a
	ld a, c
	call AddSignedAToHL
	bit 7, h
	jr nz, .skipSpawn
	ld a, h
	cp HIGH((OW_MAP_W - 1) * 16 + 1)
	jr c, .xOk
	jr nz, .skipSpawn
	ld a, l
	cp LOW((OW_MAP_W - 1) * 16 + 1)
	jr nc, .skipSpawn
.xOk:
	; Store spawnX into slot immediately!
	push de ; save dy in E
	push hl ; save spawnX
	call GetCurOwSlotPtr
	inc hl ; OM_XLO
	pop de ; DE = spawnX
	ld [hl], e
	inc hl
	ld [hl], d
	pop de ; E = signed dy

	; spawnY (HL) = wOwPixY + signed E
	ld a, [wOwPixY]
	ld l, a
	ld a, [wOwPixY + 1]
	ld h, a
	ld a, e
	call AddSignedAToHL
	bit 7, h
	jr nz, .skipSpawn
	; Max pixY = (wOwMapH - 1) * 16
	ld a, [wOwMapH]
	dec a
	ld e, a
	ld d, 0
	push hl
	ld l, e
	ld h, d
	add hl, hl
	add hl, hl
	add hl, hl
	add hl, hl ; HL = maxY
	ld d, h
	ld e, l
	pop hl ; HL = spawnY, DE = maxY
	ld a, h
	cp d
	jr c, .yOk
	jr nz, .skipSpawn
	ld a, l
	cp e
	jr z, .yOk
	jr nc, .skipSpawn
.yOk:
	; Store spawnY, VX=0, VY=0, LIFE=wOwTmpLife, TYPE=OwGroupTable[bucket*4 + dir]
	push hl ; spawnY
	call GetCurOwSlotPtr
	inc hl
	inc hl
	inc hl ; OM_YLO
	pop de ; DE = spawnY
	ld [hl], e
	inc hl
	ld [hl], d
	inc hl ; OM_VX
	xor a
	ld [hli], a ; VX = 0
	ld [hli], a ; VY = 0
	ld a, [wOwTmpLife]
	ld [hl], a  ; OM_LIFE

	pop bc ; B = dir (0..3)
	push bc
	ld a, [wOwTmpBucket]
	add a, a
	add a, a
	add a, b
	ld e, a
	ld d, 0
	ld hl, OwGroupTable
	add hl, de
	ld b, [hl] ; B = OW_ENC_* type (1..3)
	call GetCurOwSlotPtr
	ld [hl], b ; OM_TYPE (activates slot!)

.skipSpawn:
	pop bc ; B = dir
.nextDir:
	inc b
	ld a, b
	cp 4
	jp c, .dirLoop
	ret

; HL += signed 8-bit A
AddSignedAToHL:
	bit 7, a
	jr nz, .neg
	add a, l
	ld l, a
	ret nc
	inc h
	ret
.neg:
	add a, l
	ld l, a
	ret c
	dec h
	ret

; Updates (OM_VX, OM_VY) every 16 frames (NES $841B..$84AA style):
; Fairies always wander; Weak/Hard chase Link when aligned within 16px, else wander!
UpdateOwSlotVelocity:
	call GetCurOwSlotPtr
	ld b, [hl] ; B = OM_TYPE
	ld de, OM_VX
	add hl, de
	xor a
	ld [hli], a ; VX = 0
	ld [hl], a  ; VY = 0

	ld a, b
	cp OW_ENC_FAIRY
	jp nc, .wander
	ld a, [wOwAnim]
	cp $40
	jp c, .wander

	; Check |monX - linkX| < 16
	call GetCurOwSlotPtr
	inc hl ; OM_XLO
	ld e, [hl]
	inc hl
	ld d, [hl] ; DE = monX
	ld a, [wOwPixX]
	ld l, a
	ld a, [wOwPixX + 1]
	ld h, a
	call AbsDiff16_HL_DE
	ld a, h
	and a
	jr nz, .chkYAlign
	ld a, l
	cp 16
	jr nc, .chkYAlign

	; Aligned on X -> steer Y toward Link
	call GetCurOwSlotPtr
	ld de, OM_YLO
	add hl, de
	ld e, [hl]
	inc hl
	ld d, [hl] ; DE = monY
	ld a, [wOwPixY]
	ld l, a
	ld a, [wOwPixY + 1]
	ld h, a
	call Cmp16_HL_DE ; CY=1 if HL(linkY) < DE(monY)
	ld b, -1
	jr c, .setVy
	ld b, 1
.setVy:
	call GetCurOwSlotPtr
	ld de, OM_VY
	add hl, de
	ld [hl], b
	ret

.chkYAlign:
	call GetCurOwSlotPtr
	ld de, OM_YLO
	add hl, de
	ld e, [hl]
	inc hl
	ld d, [hl] ; DE = monY
	ld a, [wOwPixY]
	ld l, a
	ld a, [wOwPixY + 1]
	ld h, a
	call AbsDiff16_HL_DE
	ld a, h
	and a
	jr nz, .wander
	ld a, l
	cp 16
	jr nc, .wander

	; Aligned on Y -> steer X toward Link
	call GetCurOwSlotPtr
	inc hl
	ld e, [hl]
	inc hl
	ld d, [hl] ; DE = monX
	ld a, [wOwPixX]
	ld l, a
	ld a, [wOwPixX + 1]
	ld h, a
	call Cmp16_HL_DE ; CY=1 if HL(linkX) < DE(monX)
	ld b, -1
	jr c, .setVx
	ld b, 1
.setVx:
	call GetCurOwSlotPtr
	ld de, OM_VX
	add hl, de
	ld [hl], b
	ret

.wander:
	call StepOwRngBanked
	ld b, 1
	bit 7, a
	jr z, .signOk
	ld b, -1
.signOk:
	bit 2, a
	jr nz, .wanderY
	call GetCurOwSlotPtr
	ld de, OM_VX
	add hl, de
	ld [hl], b
	ret
.wanderY:
	call GetCurOwSlotPtr
	ld de, OM_VY
	add hl, de
	ld [hl], b
	ret

; HL = |HL - DE|
AbsDiff16_HL_DE:
	ld a, l
	sub e
	ld l, a
	ld a, h
	sbc d
	ld h, a
	ret nc
	ld a, l
	cpl
	add a, 1
	ld l, a
	ld a, h
	cpl
	adc 0
	ld h, a
	ret

; Compare unsigned HL vs DE -> CY=1 if HL < DE, Z=1 if HL == DE
Cmp16_HL_DE:
	ld a, h
	cp d
	ret nz
	ld a, l
	cp e
	ret

MoveCurOwSlotByVel:
	call GetCurOwSlotPtr
	ld de, OM_VX
	add hl, de
	ld a, [hli] ; VX
	ld b, [hl]  ; VY
	and a
	jr z, .doY
	push bc
	push af
	call GetCurOwSlotPtr
	inc hl
	ld e, [hl]
	inc hl
	ld d, [hl]
	pop af
	ld l, e
	ld h, d
	call AddSignedAToHL
	bit 7, h
	jr nz, .skipX
	ld a, h
	cp HIGH((OW_MAP_W - 1) * 16 + 1)
	jr c, .storeX
	jr nz, .skipX
	ld a, l
	cp LOW((OW_MAP_W - 1) * 16 + 1)
	jr nc, .skipX
.storeX:
	push hl
	call GetCurOwSlotPtr
	inc hl
	pop de
	ld [hl], e
	inc hl
	ld [hl], d
.skipX:
	pop bc
.doY:
	ld a, b
	and a
	ret z
	push af
	call GetCurOwSlotPtr
	ld de, OM_YLO
	add hl, de
	ld e, [hl]
	inc hl
	ld d, [hl]
	pop af
	ld l, e
	ld h, d
	call AddSignedAToHL
	bit 7, h
	ret nz
	push hl
	ld a, [wOwMapH]
	dec a
	ld l, a
	ld h, 0
	add hl, hl
	add hl, hl
	add hl, hl
	add hl, hl ; HL = maxY
	ld d, h
	ld e, l
	pop hl
	call Cmp16_HL_DE
	jr z, .storeY
	ret nc
.storeY:
	push hl
	call GetCurOwSlotPtr
	ld de, OM_YLO
	add hl, de
	pop de
	ld [hl], e
	inc hl
	ld [hl], d
	ret

; Despawns slot if off-screen beyond 16px margin on any edge (returns CY=1 if despawned)
CheckDespawnCurOwSlotOffscreen:
	call GetCurOwSlotPtr
	inc hl
	ld e, [hl]
	inc hl
	ld d, [hl] ; DE = monX
	ld a, [wCamX]
	ld l, a
	ld a, [wCamX + 1]
	ld h, a
	; HL = monX - wCamX + 16; must be in 0..191
	ld a, e
	sub l
	ld l, a
	ld a, d
	sbc h
	ld h, a
	ld de, 16
	add hl, de
	ld a, h
	and a
	jr nz, .despawn
	ld a, l
	cp 192
	jr nc, .despawn

	call GetCurOwSlotPtr
	ld de, OM_YLO
	add hl, de
	ld e, [hl]
	inc hl
	ld d, [hl] ; DE = monY
	ld a, [wCamY]
	ld l, a
	ld a, [wCamY + 1]
	ld h, a
	; HL = monY - wCamY + 16; must be in 0..159
	ld a, e
	sub l
	ld l, a
	ld a, d
	sbc h
	ld h, a
	ld de, 16
	add hl, de
	ld a, h
	and a
	jr nz, .despawn
	ld a, l
	cp 160
	jr nc, .despawn
	and a
	ret
.despawn:
	call DespawnCurOwSlot
	scf
	ret

; Returns CY=1 if |monX - wOwPixX| < 12 and |monY - wOwPixY| < 12
CheckCurOwSlotHitsLink:
	call GetCurOwSlotPtr
	inc hl
	ld e, [hl]
	inc hl
	ld d, [hl]
	ld a, [wOwPixX]
	ld l, a
	ld a, [wOwPixX + 1]
	ld h, a
	call AbsDiff16_HL_DE
	ld a, h
	and a
	ret nz
	ld a, l
	cp 12
	ret nc

	call GetCurOwSlotPtr
	ld de, OM_YLO
	add hl, de
	ld e, [hl]
	inc hl
	ld d, [hl]
	ld a, [wOwPixY]
	ld l, a
	ld a, [wOwPixY + 1]
	ld h, a
	call AbsDiff16_HL_DE
	ld a, h
	and a
	ret nz
	ld a, l
	cp 12
	ret nc
	scf
	ret

RenderOwMonstersBanked::
	call BeginActorOam
	ld hl, wOwMonPool
	ld b, MAX_OW_MONS
.loop:
	push bc
	push hl
	ld a, [hl] ; OM_TYPE
	and a
	jp z, .next

	ld c, a ; C = OM_TYPE
	inc hl
	ld e, [hl]
	inc hl
	ld d, [hl] ; DE = monX
	inc hl
	push hl ; save ptr to OM_YLO
	; screenX = monX - wCamX
	ld a, [wCamX]
	ld l, a
	ld a, [wCamX + 1]
	ld h, a
	ld a, e
	sub l
	ld l, a
	ld a, d
	sbc h
	ld h, a
	ld de, OAM_X_OFS
	add hl, de ; HL = screenX + 8; visible if -7..167 (left half at HL, right half at HL+8)
	ld a, h
	and a
	jr z, .xInRange
	inc a ; H == $FF?
	jr z, .xLeftClip
	pop hl
	jp .next
.xLeftClip:
	ld a, l
	cp $F9 ; -7..$FF -> right half at L+8 is visible (1..7)
	jr nc, .xDrawOk
	pop hl
	jp .next
.xInRange:
	ld a, l
	cp SCREEN_WIDTH_PX + OAM_X_OFS
	jr c, .xDrawOk
	pop hl
	jp .next
.xDrawOk:
	ld b, a ; B = OAM X (or $F9..$FF if left-clipped)
	pop hl ; HL = OM_YLO

	ld e, [hl]
	inc hl
	ld d, [hl] ; DE = monY
	ld a, [wCamY]
	ld l, a
	ld a, [wCamY + 1]
	ld h, a
	ld a, e
	sub l
	ld l, a
	ld a, d
	sbc h
	ld h, a
	ld de, 32 ; OAM Y = screenY + 32 (HUD covers OAM Y 16..31)
	add hl, de
	ld a, h
	and a
	jp nz, .next
	ld a, l
	cp 17 ; Bottom of 16px sprite > scanline 16
	jp c, .next
	cp 160 ; Top of sprite < scanline 144 (OAM Y 160)
	jp nc, .next
	ld d, a ; D = OAM Y

	; Render 16x16 sprite by C = type (1=Weak Blob, 2=Hard Monster, 3=Fairy)
	ld a, c
	cp OW_ENC_HARD
	jr z, .drawHard
	cp OW_ENC_FAIRY
	jr z, .drawFairy

	; Weak Blob (OBP0, frame 1/2 toggle on bit 3)
	ld e, 0
	ld a, [wOwAnim]
	and 8
	jr nz, .weakF2
	ld a, SPR_OW_WEAK1_L
	call PushOamSprite
	ld a, b
	add 8
	ld b, a
	ld a, SPR_OW_WEAK1_R
	call PushOamSprite
	jr .next
.weakF2:
	ld a, SPR_OW_WEAK2_L
	call PushOamSprite
	ld a, b
	add 8
	ld b, a
	ld a, SPR_OW_WEAK2_R
	call PushOamSprite
	jr .next

.drawHard:
	; Strong Monster (OBP1, walks by alternating unflipped vs X-flipped mirrored halves)
	ld a, [wOwAnim]
	and 8
	jr nz, .hardFlip
	ld e, OAM_PAL1
	ld a, SPR_OW_HARD_L
	call PushOamSprite
	ld a, b
	add 8
	ld b, a
	ld a, SPR_OW_HARD_R
	call PushOamSprite
	jr .next
.hardFlip:
	ld e, OAM_PAL1 | OAM_XFLIP
	ld a, SPR_OW_HARD_R
	call PushOamSprite
	ld a, b
	add 8
	ld b, a
	ld a, SPR_OW_HARD_L
	call PushOamSprite
	jr .next

.drawFairy:
	; Fairy (flaps wings on bit 3, shimmers OBP0/OBP1 on bit 2)
	ld e, 0
	ld a, [wOwAnim]
	and 4
	jr z, .fPalOk
	ld e, OAM_PAL1
.fPalOk:
	ld a, [wOwAnim]
	and 8
	jr nz, .fairyF2
	ld a, SPR_OW_FAIRY1_L
	call PushOamSprite
	ld a, b
	add 8
	ld b, a
	ld a, SPR_OW_FAIRY1_R
	call PushOamSprite
	jr .next
.fairyF2:
	ld a, SPR_OW_FAIRY2_L
	call PushOamSprite
	ld a, b
	add 8
	ld b, a
	ld a, SPR_OW_FAIRY2_R
	call PushOamSprite

.next:
	pop hl
	ld a, l
	add OW_MON_STRIDE
	ld l, a
	jr nc, .nc
	inc h
.nc:
	pop bc
	dec b
	jp nz, .loop
	ret

; =============================================================================
; NES Zelda II Overworld Encounter Tables (Bank 0 $8229..$8274)
; Indices 0..5: 0=Grass, 1=Desert, 2=Forest, 3=Swamp, 4=Grave, 5=Lava
; =============================================================================
OwEncTerrainList:
	db OWT_GRASS, OWT_DESERT, OWT_FOREST, OWT_SWAMP, OWT_GRAVE, OWT_LAVA

OwTerrainTimerTable:
	db 32, 24, 24, 32, 9, 3

OwMonsterLifeTable:
	db 20, 20, 30, 30, 60, 60

OwTerrainRingTable:
	db 0, 1, 1, 0, 1, 0

; 4 thresholds per terrain (matches NES Bank 0 $824D): bucket 0..3
OwTerrainBucketThresh:
	db $00, $60, $B0, $D0 ; 0: Grass
	db $00, $60, $D0, $F0 ; 1: Desert
	db $00, $60, $C0, $E0 ; 2: Forest
	db $00, $50, $BB, $F0 ; 3: Swamp
	db $00, $57, $D7, $F8 ; 4: Grave
	db $00, $57, $D7, $FF ; 5: Lava

; 4 encounter types per bucket (matches NES Bank 0 $8265): 1=Weak, 2=Hard, 3=Fairy
OwGroupTable:
	db OW_ENC_WEAK, OW_ENC_HARD,  OW_ENC_WEAK, OW_ENC_WEAK  ; Bucket 0
	db OW_ENC_WEAK, OW_ENC_WEAK,  OW_ENC_WEAK, OW_ENC_HARD  ; Bucket 1
	db OW_ENC_HARD, OW_ENC_WEAK,  OW_ENC_HARD, OW_ENC_WEAK  ; Bucket 2
	db OW_ENC_WEAK, OW_ENC_FAIRY, OW_ENC_WEAK, OW_ENC_FAIRY ; Bucket 3

; Signed (dx, dy) pixel offsets for 2 spawn rings x 4 cardinal directions
OwSpawnOffsets:
	; Ring 0 (Wide: Grass, Swamp, Lava): (-64,0), (0,-48), (+64,0), (0,+48)
	db -64, 0,  0, -48,  64, 0,  0, 48
	; Ring 1 (Close: Desert, Forest, Grave): (-48,0), (0,-32), (+48,0), (0,+32)
	db -48, 0,  0, -32,  48, 0,  0, 32
