include "hardware.inc"
include "macros.inc"
include "constants.inc"

; =============================================================================
; Level, Room Buffer & Tile Streaming (WRAM0)
; =============================================================================
SECTION "LevelVars", WRAM0
wCurrentRoom::      db ; Palace Room or active unique Cave/Biome Room
wSceneKind::        db ; SCENE_PALACE1 / SCENE_TOWN / SCENE_CASTLE / SCENE_BATTLE / SCENE_CAVE
wCurUniqueRoom::    db ; Overworld key/random entry Cave or Biome room index
wCurAreaIsRnd::     db ; 1 if SCENE_BATTLE is a random wild battle, 0 if static unique spot
wLoadedBgBank::     db ; Cached scene tileset ID ($FF = none, 0 = P1, 1 = Town, 2 = OW)
wCamX::             dw ; 16-bit camera X in world pixels
wCamY::             dw ; 16-bit Overworld camera Y in world pixels
wPrevCamTileX::     db ; Previous floor(wCamX / 8)
wPrevCamTileY::     db ; Previous floor(wCamY / 8)

; Streaming buffers flushed in VBlank
wColStreamPending:: db ; 1 = flush 18-tile vertical column to TILEMAP0
wColStreamAddr::    dw ; Base VRAM addr ($9800 + row*32 + col)
wColStreamBuf::     ds SCREEN_HEIGHT

wRowStreamPending:: db ; 1 = flush 22-tile horizontal row to TILEMAP0 (Overworld Y scroll)
wRowStreamAddr::    dw ; Base VRAM row addr ($9800 + (row&31)*32)
wRowStreamCol::     db ; Starting VRAM column (0..31)
wRowStreamBuf::     ds 22

; Room connectivity (8 bytes for current Palace 1 room: L_r,L_s, D_r,D_s, U_r,U_s, R_r,R_s)
wRoomConn::
wConnLeftRoom::     db
wConnLeftScr::      db
wConnDownRoom::     db
wConnDownScr::      db
wConnUpRoom::       db
wConnUpScr::        db
wConnRightRoom::    db
wConnRightScr::     db

; Active 64x9 side-scroll room in WRAM for fast collision + breakable tiles
wRoomBuffer::       ds ROOM_WIDTH_META * ROOM_HEIGHT_META ; 576 bytes
wRoomWidthMeta::    db ; Active room width in metatiles (16, 32, or 64)
wRoomWidthPx::      dw ; Active room width in pixels (256, 512, or 1024)
wRoomCamMaxX::      dw ; Active room max camera X (wRoomWidthPx - 160)
wRoomSpawnX::       dw ; Custom spawn X for wExitDir == 6
wRoomSpawnY::       db ; Custom spawn Y for wExitDir == 6
wRoomSpawnFacing::  db ; Custom facing for wExitDir == 6
wRauruDoorState::   db ; Bit 0: Active Healer door open for Link, Bit 2: Heal Lady spent this visit
wTownDoorOpenMask:: db ; Bits 0..6: Wise Man / Quest door unlocked for Towns 0..6
wHealDoorRoom::     db ; Street room index of currently-open Healer door
wHealDoorCol::      db ; Column index of currently-open Healer door
wTownTalkMask::     db ; Bits 0..2: Saria ZZZ talk count, Bits 4..6: Nabooru ceiling talk count
wRauruHealState::   db ; 0=idle, 1..9=inline Healing/Magic House walk-in / restore / walk-out
wRauruHealTimer::   db ; Frame timer for inline Healing/Magic House sequence
wRauruHealDir::     db ; Exit direction when Link leaves Healing/Magic House (0=right, 1=left)
wRauruHealMode::    db ; 0=Life, 1=Magic
wCrystalSeqState::  db ; 0=idle, 1=ascending, 2=fanfare+flash, 3=xp/lvl wait
wCrystalSeqTimer::  db ; Flash frame countdown for Crystal Shrine
wCrystalTargetY::   db ; Target niche Y for ascending crystal
wBridgeCol::        db ; Crumbling MT_BRIDGE column
wBridgeRow::        db ; Crumbling MT_BRIDGE row
wBridgeTimer::      db ; Countdown until MT_BRIDGE crumbles
wTargetElevScr::    db ; Target screen (0..3) for FindElevatorColInRoom

; =============================================================================
; Palace 1..6 + Great Palace ROMX Data
; =============================================================================
include "p1_rooms.inc"
include "palaces_all.inc"

; =============================================================================
; Level Engine (ROM0)
; =============================================================================
SECTION "LevelCode", ROM0

; Returns HL = PalaceDescTable + (wCurPalace & 7) * 9
GetCurPalaceDescHL::
	ld a, [wCurPalace]
	cp 7
	jr c, .ok
	xor a
.ok:
	ld l, a
	ld h, 0
	ld d, h
	ld e, l
	add hl, hl
	add hl, hl
	add hl, hl
	add hl, de ; *9
	ld de, PalaceDescTable
	add hl, de
	ret

; Decompresses PackBits RLE from [HL] to [DE] until ctrl == 0:
; bit 7 set: repeat next byte (ctrl & $7F) times; bit 7 clear: copy ctrl literal bytes
DecompressRoomRle:
.loop:
	ld a, [hli]
	and a
	ret z
	bit 7, a
	jr nz, .run
	ld b, a
.lit:
	ld a, [hli]
	ld [de], a
	inc de
	dec b
	jr nz, .lit
	jr .loop
.run:
	and $7F
	ld b, a
	ld a, [hli]
.fill:
	ld [de], a
	inc de
	dec b
	jr nz, .fill
	jr .loop

; 7 Palaces x 9 bytes: db romBank, dw roomPtrTable, dw connTable, dw enemyPtrTable, db bossRoom, db isRle
PalaceDescTable::
	db BANK_PALACE1
	dw Palace1RoomTable, Palace1ConnTable, Palace1EnemyPtrs
	db 13, 0
	db BANK_PALACE2
	dw Palace2RoomTable, Palace2ConnTable, Palace2EnemyPtrs
	db 20, 1
	db BANK_PALACE3
	dw Palace3RoomTable, Palace3ConnTable, Palace3EnemyPtrs
	db 14, 1
	db BANK_PALACE4
	dw Palace4RoomTable, Palace4ConnTable, Palace4EnemyPtrs
	db 13, 1
	db BANK_PALACE5
	dw Palace5RoomTable, Palace5ConnTable, Palace5EnemyPtrs
	db 6, 1
	db BANK_PALACE6
	dw Palace6RoomTable, Palace6ConnTable, Palace6EnemyPtrs
	db 22, 1
	db BANK_GP
	dw GreatPalaceRoomTable, GreatPalaceConnTable, GreatPalaceEnemyPtrs
	db 54, 1

; -----------------------------------------------------------------------------
; SelectRoom: Loads room A (Palace room or preset town/castle/battle)
; into wRoomBuffer + wRoomConn.
; -----------------------------------------------------------------------------
SelectRoom::
	ld [wCurrentRoom], a
	; Default 64-metatile room bounds (overridden below for 16/32-metatile rooms)
	ld a, ROOM_WIDTH_META
	ld [wRoomWidthMeta], a
	ld hl, ROOM_WIDTH_PX
	ld a, l
	ld [wRoomWidthPx], a
	ld a, h
	ld [wRoomWidthPx + 1], a
	ld hl, CAM_MAX_X
	ld a, l
	ld [wRoomCamMaxX], a
	ld a, h
	ld [wRoomCamMaxX + 1], a

	ld a, [wSceneKind]
	cp SCENE_PALACE1
	jr nz, .nonPalace

	; Data-driven Palace lookup via PalaceDescTable[wCurPalace]
	call GetCurPalaceDescHL
	ld a, [hli] ; romBank
	ld c, a
	ld a, [hli] ; roomPtrTable lo
	ld e, a
	ld a, [hli] ; roomPtrTable hi
	ld d, a
	push de
	ld a, [hli] ; connTable lo
	ld e, a
	ld a, [hli] ; connTable hi
	ld d, a
	push de
	inc hl ; skip enemyPtrTable lo
	inc hl ; skip enemyPtrTable hi
	inc hl ; skip roomCount
	ld a, [hl] ; isRle

	ldh a, [hCurRomBank]
	push af
	ld a, [hl] ; isRle
	ld b, a
	ld a, c
	SetRomBank
	pop af
	pop de ; connTable
	pop hl ; roomPtrTable
	push af ; saved caller bank
	push de ; connTable
	push bc ; B = isRle

	ld a, [wCurrentRoom]
	add a, a
	ld e, a
	ld d, 0
	add hl, de
	ld a, [hli]
	ld h, [hl]
	ld l, a
	ld de, wRoomBuffer
	pop bc ; B = isRle
	ld a, b
	and a
	jr nz, .rleRoom
	ld bc, ROOM_WIDTH_META * ROOM_HEIGHT_META
	call MemCopy
	jr .copyConn
.rleRoom:
	ld a, [wCurPalace]
	cp 6
	jr nz, .rleDecomp
	ld a, [wCurrentRoom]
	cp 28
	jr c, .rleDecomp
	ld a, BANK_GP2
	SetRomBank
.rleDecomp:
	call DecompressRoomRle
.copyConn:
	call GetCurPalaceDescHL
	ld a, [hl]
	SetRomBank
	pop hl ; connTable
	ld a, [wCurrentRoom]
	add a, a
	add a, a
	add a, a
	ld e, a
	ld d, 0
	add hl, de
	ld de, wRoomConn
	ld bc, 8
	call MemCopy

	pop af
	SetRomBank
	ret

.nonPalace:
	ldh a, [hCurRomBank]
	push af
	ld a, BANK_WORLD
	SetRomBank

	ld a, [wSceneKind]
	cp SCENE_TOWN
	jp z, .town
	cp SCENE_CASTLE
	jp z, .castle
	cp SCENE_CAVE
	jp z, .cave
	; SCENE_BATTLE: BiomeRoomMetaTable[wCurrentRoom * 7] in BANK_BATTLE
	ld a, BANK_BATTLE
	SetRomBank
	ld a, [wCurrentRoom]
	ld l, a
	ld h, 0
	ld d, h
	ld e, l
	add hl, hl ; *2
	add hl, hl ; *4
	add hl, hl ; *8
	ld a, l
	sub e
	ld l, a
	ld a, h
	sbc d
	ld h, a ; HL = room * 7
	ld de, BiomeRoomMetaTable
	add hl, de
	ld a, [hli] ; rleBank
	ld b, a
	ld a, [hli] ; rlePtr lo
	ld e, a
	ld a, [hli] ; rlePtr hi
	ld d, a
	ld a, [hli] ; width (16 / 48 / 64)
	push hl     ; conn ptr (connL, connR, isRnd)
	push de     ; rlePtr
	push bc     ; B = rleBank
	call .setVarWidthBounds
	pop bc
	pop hl      ; HL = rlePtr
	pop de      ; DE = conn ptr
	push hl
	push bc
	ld a, [de]
	ld [wConnLeftRoom], a
	inc de
	ld a, [de]
	ld [wConnRightRoom], a
	inc de
	ld a, [de]
	ld [wCurAreaIsRnd], a
	xor a
	ld [wConnLeftScr], a
	ld [wConnRightScr], a
	dec a
	ld [wConnDownRoom], a
	ld [wConnUpRoom], a
	pop af      ; rleBank
	SetRomBank
	pop hl      ; HL = rlePtr
	ld de, wRoomBuffer
	call DecompressRoomRle
	pop af
	SetRomBank
	ret
.cave:
	ld a, BANK_CAVES
	SetRomBank
	ld a, [wCurrentRoom]
	ld l, a
	ld h, 0
	ld b, h
	ld c, l
	add hl, hl ; *2
	add hl, hl ; *4
	add hl, bc ; *5
	add hl, hl ; *10
	add hl, bc ; *11
	ld de, CaveRoomMetaTable
	add hl, de
	ld a, [hli] ; rlePtr lo
	ld e, a
	ld a, [hli] ; rlePtr hi
	ld d, a
	ld a, [hli] ; width (16 / 64)
	push hl     ; HL -> 8 bytes of wRoomConn
	push de     ; rlePtr
	call .setVarWidthBounds
	pop hl      ; HL = rlePtr
	ld de, wRoomBuffer
	call DecompressRoomRle
	pop hl      ; HL -> 8 bytes of wRoomConn
	ld de, wRoomConn
	ld bc, 8
	call MemCopy
	xor a
	ld [wCurAreaIsRnd], a
	pop af
	SetRomBank
	ret
.town:
	ld a, BANK_TOWNS
	SetRomBank
	; HL = TownDescTable + wCurrentTown * 10
	ld a, [wCurrentTown]
	ld l, a
	ld h, 0
	add hl, hl ; *2
	ld d, h
	ld e, l
	add hl, hl ; *4
	add hl, hl ; *8
	add hl, de ; *10
	ld de, TownDescTable
	add hl, de
	ld a, [hli] ; roomPtrs lo
	ld c, a
	ld a, [hli] ; roomPtrs hi
	ld b, a
	ld a, [hli] ; roomWidths lo
	ld e, a
	ld d, [hl]  ; roomWidths hi
	push bc     ; roomPtrs
	ld a, [wCurrentRoom]
	ld l, a
	ld h, 0
	add hl, de
	ld a, [hl]  ; width (16 / 32 / 64)
	call .setVarWidthBounds
	pop hl      ; roomPtrs
	ld a, [wCurrentRoom]
	add a, a
	ld e, a
	ld d, 0
	add hl, de
	ld a, [hli]
	ld h, [hl]
	ld l, a     ; HL = TownRle_*
	ld de, wRoomBuffer
	call DecompressRoomRle
	; Saria (town 2) Room 0 River Bridge (cols 48..55 row 8 -> 11 solid Stone Slab) when wTownFlags bit 2 set
	ld a, [wCurrentTown]
	cp 2
	jr nz, .notSariaBridgePatch
	ld a, [wCurrentRoom]
	and a
	jr nz, .notSariaBridgePatch
	ld a, [wTownFlags]
	bit 2, a
	jr z, .notSariaBridgePatch
	ld hl, wRoomBuffer + 48 * 9 + 8
	ld de, 9
	ld b, 8
.sariaBrLp:
	ld [hl], 11 ; Stone Slab (COLL_SOLID); 94 is a passable town wall
	add hl, de
	dec b
	jr nz, .sariaBrLp
.notSariaBridgePatch:
	ld a, BANK_TOWNS
	SetRomBank
	call PatchTownUnlockedDoorsInBuffer
	jp .clearConn

; Sets wRoomWidthMeta, wRoomWidthPx, wRoomCamMaxX from A = width in metatiles
.setVarWidthBounds:
	ld [wRoomWidthMeta], a
	ld l, a
	ld h, 0
	add hl, hl
	add hl, hl
	add hl, hl
	add hl, hl
	ld a, l
	ld [wRoomWidthPx], a
	ld a, h
	ld [wRoomWidthPx + 1], a
	ld de, -SCREEN_WIDTH_PX
	add hl, de
	ld a, l
	ld [wRoomCamMaxX], a
	ld a, h
	ld [wRoomCamMaxX + 1], a
	ret

; Input: A = width in metatiles (16/32/64), BC = src room ptr in current ROM bank
.loadVarWidthRoom:
	call .setVarWidthBounds
	ld a, [wRoomWidthMeta]
	ld l, a
	ld h, 0
	ld d, h
	ld e, l
	add hl, hl
	add hl, hl
	add hl, hl
	add hl, de ; HL = width * 9
	push bc
	ld b, h
	ld c, l ; BC = byte count
	pop hl  ; HL = src ptr
	ld de, wRoomBuffer
	jp MemCopy

.castle:
	ld hl, NorthCastleRoom
.copy48ColRoom:
	push hl
	ld a, 48
	ld [wRoomWidthMeta], a
	ld hl, CASTLE_WIDTH_PX
	ld a, l
	ld [wRoomWidthPx], a
	ld a, h
	ld [wRoomWidthPx + 1], a
	ld hl, CASTLE_CAM_MAX_X
	ld a, l
	ld [wRoomCamMaxX], a
	ld a, h
	ld [wRoomCamMaxX + 1], a
	pop hl
	ld de, wRoomBuffer
	ld bc, 48 * ROOM_HEIGHT_META
	call MemCopy
	jr .clearConn
.copyWorldRoom:
	ld de, wRoomBuffer
	ld bc, ROOM_WIDTH_META * ROOM_HEIGHT_META
	call MemCopy

.clearConn:
	ld a, $FF
	ld hl, wRoomConn
	ld bc, 8
	call MemSet

	pop af
	SetRomBank
	ret

; -----------------------------------------------------------------------------
; EnsureSceneBgTiles: Loads scene BG tiles ($9000) if different from wLoadedBgBank
; Input A = target tileset (0=Palace1, 1=Town/Battle, 2=Overworld, 3=Title, 4=Castle, 5=Cave)
; Requires LCD OFF!
; -----------------------------------------------------------------------------
EnsureSceneBgTiles::
	ld b, a
	ld a, [wLoadedBgBank]
	cp b
	ret z
	ld a, b
	ld [wLoadedBgBank], a

	ldh a, [hCurRomBank]
	push af
	ld a, BANK_GFX
	SetRomBank

	ld a, b
	and a
	jr z, .p1
	cp 1
	jr z, .town
	cp 3
	jr z, .title
	cp 4
	jr z, .castle
	cp 5
	jr z, .cave
	cp 6
	jr z, .biome
	ld hl, OverworldBgTiles
	ld bc, OverworldBgTilesEnd - OverworldBgTiles
	jr .copy
.biome:
	ld a, BANK_GFX2
	SetRomBank
	ld hl, BiomeBgTiles
	ld bc, BiomeBgTilesEnd - BiomeBgTiles
	jr .copy
.cave:
	ld hl, CaveBgTiles
	ld bc, CaveBgTilesEnd - CaveBgTiles
	jr .copy
.castle:
	ld hl, CastleBgTiles
	ld bc, CastleBgTilesEnd - CastleBgTiles
	jr .copy
.title:
	ld hl, TitleBgTiles
	ld bc, TitleBgTilesEnd - TitleBgTiles
	jr .copy
.p1:
	ld hl, Palace1BgTiles
	ld bc, Palace1BgTilesEnd - Palace1BgTiles
	jr .copy
.town:
	ld hl, TownBgTiles
	ld bc, TownBgTilesEnd - TownBgTiles
.copy:
	ld de, TILEBLOCK2
	call MemCopy

	pop af
	SetRomBank
	ret

; -----------------------------------------------------------------------------
; InitLevel: Draws initial 22 tile columns starting from floor(wCamX / 8).
; Requires LCD to be OFF (writes directly to VRAM).
; -----------------------------------------------------------------------------
InitLevel::
	xor a
	ld [wTilePatchPending], a
	ld [wColStreamPending], a
	ld [wRowStreamPending], a
	ld [wBridgeTimer], a
	ld [wCamY], a
	ld [wCamY + 1], a

	ld a, [wSceneKind]
	and a
	jr z, .tilesP1
	cp SCENE_CASTLE
	jr z, .tilesCastle
	cp SCENE_CAVE
	jr z, .tilesCave
	cp SCENE_BATTLE
	jr z, .tilesBiome
	ld a, 1
	jr .tilesP1
.tilesBiome:
	ld a, 6
	jr .tilesP1
.tilesCave:
	ld a, 5
	jr .tilesP1
.tilesCastle:
	ld a, 4
.tilesP1:
	call EnsureSceneBgTiles

	ld hl, TILEMAP0
	ld bc, TILEMAP_AREA
	xor a
	call MemSet

	call GetCamTileX
	ld [wPrevCamTileX], a
	ld c, a
	ld b, 22
.initColLoop:
	push bc
	call BuildTileColumn
	call WriteColumnDirect
	pop bc
	inc c
	dec b
	jr nz, .initColLoop
	ret

; -----------------------------------------------------------------------------
; UpdateLevelScroll: Streams newly exposed 18-tile columns on X scroll
; -----------------------------------------------------------------------------
UpdateLevelScroll::
	ld a, [wColStreamPending]
	and a
	ret nz
	call GetCamTileX
	ld b, a
	ld a, [wPrevCamTileX]
	cp b
	ret z

	jr c, .scrolledRight

.scrolledLeft:
	ld a, b
	ld [wPrevCamTileX], a
	ld c, a
	call BuildTileColumn
	ld a, 1
	ld [wColStreamPending], a
	ret

.scrolledRight:
	ld a, b
	ld [wPrevCamTileX], a
	add SCREEN_WIDTH
	ld c, a
	call BuildTileColumn
	ld a, 1
	ld [wColStreamPending], a
	ret

GetCamTileX::
	ld a, [wCamX]
	ld l, a
	ld a, [wCamX + 1]
	ld h, a
	srl h
	rr l
	srl h
	rr l
	srl h
	rr l
	ld a, l
	ret

; -----------------------------------------------------------------------------
; BuildTileColumn: Fills wColStreamBuf (18 tiles) for world 8x8 column C (0..127)
; -----------------------------------------------------------------------------
BuildTileColumn::
	ld a, c
	and 31
	ld [wColStreamAddr], a
	ld a, HIGH(TILEMAP0)
	ld [wColStreamAddr + 1], a

	ldh a, [hCurRomBank]
	push af

	ld a, c
	and 1
	push af

	ld a, c
	srl a
	ld hl, wRoomWidthMeta
	cp [hl]
	jr c, .colInBounds
	ld a, [hl]
	dec a
.colInBounds:
	ld l, a
	ld h, 0
	ld b, h
	ld c, l
	add hl, hl
	add hl, hl
	add hl, hl
	add hl, bc ; *9
	ld bc, wRoomBuffer
	add hl, bc

	ld a, [wSceneKind]
	and a
	jr z, .bankOk
	cp SCENE_CAVE
	jr z, .bankCave
	cp SCENE_BATTLE
	jr z, .bankBattle
	ld a, BANK_WORLD
	jr .setLutBank
.bankCave:
	ld a, BANK_CAVES
	jr .setLutBank
.bankBattle:
	ld a, BANK_BATTLE
.setLutBank:
	SetRomBank
.bankOk:
	pop af
	ld c, a ; C = 0 (left) or 1 (right)
	ld de, wColStreamBuf
	ld b, ROOM_HEIGHT_META
.metaRowLoop:
	ld a, [hli] ; Metatile ID
	push hl
	push bc
	ld l, a
	ld h, 0
	add hl, hl
	add hl, hl
	ld b, 0
	add hl, bc
	ld b, h
	ld c, l
	ld a, [wSceneKind]
	and a
	jr z, .p1Lut
	cp SCENE_CASTLE
	jp z, .castleLut
	cp SCENE_CAVE
	jr z, .caveLut
	cp SCENE_BATTLE
	jr z, .biomeLut
	ld hl, TownMetatileTiles
	jr .addLut
.biomeLut:
	ld hl, BiomeMetatileTiles
	jr .addLut
.caveLut:
	ld hl, CaveMetatileTiles
	jr .addLut
.castleLut:
	ld hl, CastleMetatileTiles
	jr .addLut
.p1Lut:
	ld hl, MetatileTiles
.addLut:
	add hl, bc
	ld a, [hl]
	ld [de], a
	inc de
	inc hl
	inc hl
	ld a, [hl]
	ld [de], a
	inc de
	pop bc
	pop hl
	dec b
	jr nz, .metaRowLoop

	pop af
	SetRomBank
	ret

; -----------------------------------------------------------------------------
; WriteColumnDirect: Copies wColStreamBuf to VRAM starting at wColStreamAddr
; (Safe during LCD OFF only!)
; -----------------------------------------------------------------------------
WriteColumnDirect::
	ld a, [wColStreamAddr]
	ld l, a
	ld a, [wColStreamAddr + 1]
	ld h, a
	ld de, wColStreamBuf
	ld b, SCREEN_HEIGHT
	ld c, TILEMAP_WIDTH
.loop:
	ld a, [de]
	inc de
	ld [hl], a
	ld a, l
	add c
	ld l, a
	jr nc, .noCarry
	inc h
	ld a, h
	cp HIGH(TILEMAP0) + 4
	jr c, .noCarry
	ld h, HIGH(TILEMAP0)
.noCarry:
	dec b
	jr nz, .loop
	ret

; -----------------------------------------------------------------------------
; FlushColumnStreamVBlank: Fast VBlank column copy (18 tiles, wraps 32-row map)
; -----------------------------------------------------------------------------
FlushColumnStreamVBlank::
	ld a, [wColStreamAddr]
	ld l, a
	ld a, [wColStreamAddr + 1]
	ld h, a
	ld de, wColStreamBuf
	ld bc, TILEMAP_WIDTH
	ld a, SCREEN_HEIGHT
.loop:
	push af
	ld a, [de]
	inc de
	ld [hl], a
	add hl, bc
	ld a, h
	cp HIGH(TILEMAP0) + 4
	jr c, .wrapOk
	ld h, HIGH(TILEMAP0)
.wrapOk:
	pop af
	dec a
	jr nz, .loop

	xor a
	ld [wColStreamPending], a
	ret

; -----------------------------------------------------------------------------
; FlushRowStreamVBlank: Fast VBlank 22-tile horizontal row copy (wraps 32 cols)
; -----------------------------------------------------------------------------
FlushRowStreamVBlank::
	ld a, [wRowStreamAddr]
	ld l, a
	ld a, [wRowStreamAddr + 1]
	ld h, a
	ld a, [wRowStreamCol]
	and 31
	ld c, a ; C = current col 0..31 within row
	ld de, wRowStreamBuf
	ld b, 22
.loop:
	push hl
	ld a, l
	and $E0
	or c
	ld l, a
	ld a, [de]
	inc de
	ld [hl], a
	pop hl
	inc c
	ld a, c
	and 31
	ld c, a
	dec b
	jr nz, .loop

	xor a
	ld [wRowStreamPending], a
	ret

; -----------------------------------------------------------------------------
; BreakMetatileAtPixel: Breaks MT_BREAKABLE or MT_BRIDGE at world (DE = X, B = Y)
; Returns Carry set if tile changed, Carry clear if not breakable.
; Queues left/right 8px column redraw! Preserves DE, B.
; -----------------------------------------------------------------------------
BreakMetatileAtPixel::
	call GetMetatileAddrAtPixel ; HL = ptr in wRoomBuffer, C = col, A = metaRow
	ret c ; Out of bounds
	ld a, [hl]
	cp MT_BREAKABLE
	jr z, .doBreak
	cp MT_BRIDGE
	jr z, .doBreak
	and a
	ret
.doBreak:
	ld a, [hl]
	cp MT_BRIDGE
	jr z, .toEmpty
	ld a, MT_WALL_BG
	jr .writeTile
.toEmpty:
	ld a, MT_EMPTY
.writeTile:
WritePalaceTile::
	ld [hl], a
	; Queue 2x2 VRAM patch for both 8px halves (TL, BL, TR, BR)
	push de
	push bc
	ld e, a ; new metatile ID
	ld a, c
	add a, a
	ld [wTilePatchCol], a
	ld a, b
	swap a
	and $0F
	add a, a
	ld [wTilePatchRow], a
	ld l, e
	ld h, 0
	add hl, hl
	add hl, hl
	ld bc, MetatileTiles
	add hl, bc
	ld a, [hli] ; TL
	ld [wTilePatchTiles], a
	ld a, [hli] ; TR
	ld [wTilePatchTiles + 2], a
	ld a, [hli] ; BL
	ld [wTilePatchTiles + 1], a
	ld a, [hl]  ; BR
	ld [wTilePatchTiles + 3], a
	ld a, 1
	ld [wTilePatchPending], a
	pop bc
	pop de
	scf
	ret


; DE = aligned X, B = top of a landed block. Only patch the live ring
; buffer near the camera. Offscreen columns stream from WRAM on demand.
LandPalaceBlock::
	call GetMetatileAddrAtPixel
	ret c
	ld a, [hl]
	cp MT_WALL_BG
	jr z, .empty
	and a
	ret nz
.empty:
	; The 32-column tilemap wraps every 256px. Restrict writes to
	; [camera-16, camera+176) so they cannot alias a visible tile.
	push bc
	ld a, [wCamX]
	ld c, a
	ld a, [wCamX + 1]
	ld b, a
	ld a, e
	sub c
	ld c, a
	ld a, d
	sbc b
	jr z, .right
	cp $FF
	jr nz, .offscreen
	ld a, c
	cp -16
	jr c, .offscreen
	jr .visible
.right:
	ld a, c
	cp SCREEN_WIDTH_PX + 16
	jr nc, .offscreen
.visible:
	pop bc
	ld a, MT_BREAKABLE
	jp WritePalaceTile
.offscreen:
	pop bc
	ld [hl], MT_BREAKABLE
	ret

; Helper: DE = world X, B = world Y -> HL = wRoomBuffer addr, C = metaCol (0..63), CY=1 if OOB
GetMetatileAddrAtPixel:
	ld a, b
	cp SCREEN_HEIGHT_PX
	jr nc, .oob
	swap a
	and $0F
	ld c, a ; metaRow 0..8

	push de
	srl d
	rr e
	srl d
	rr e
	srl d
	rr e
	srl d
	rr e
	ld a, d
	and a
	jr nz, .oobPop
	ld a, e
	ld hl, wRoomWidthMeta
	cp [hl]
	jr nc, .oobPop
	pop de

	push de
	push bc
	ld l, a ; E = metaCol
	ld h, 0
	ld b, 0
	ld c, l
	add hl, hl
	add hl, hl
	add hl, hl
	add hl, bc ; *9
	pop bc
	push bc
	ld a, c ; metaRow
	add a, l
	ld l, a
	jr nc, .nc
	inc h
.nc:
	ld de, wRoomBuffer
	add hl, de
	pop bc
	ld c, e ; wait E was clobbered? Let's restore metaCol safely:
	pop de
	; Recompute metaCol cleanly into C from E/D >> 4
	push de
	srl d
	rr e
	srl d
	rr e
	srl d
	rr e
	srl d
	rr e
	ld c, e
	pop de
	and a
	ret
.oobPop:
	pop de
.oob:
	scf
	ret

; -----------------------------------------------------------------------------
; GetMetatileAtPixel: Returns A = metatile ID at world (DE = X, B = Y)
; Preserves DE, B; clobbers HL, C
; -----------------------------------------------------------------------------
GetMetatileAtPixel::
	ld a, b
	cp SCREEN_HEIGHT_PX
	jr c, .yInRange
	ld a, MT_BRICK
	ret
.yInRange:
	swap a
	and $0F
	ld c, a

	push de
	srl d
	rr e
	srl d
	rr e
	srl d
	rr e
	srl d
	rr e
	ld a, d
	and a
	jr nz, .outOfBounds
	ld a, e
	ld hl, wRoomWidthMeta
	cp [hl]
	jr nc, .outOfBounds

	ld l, a
	ld h, 0
	push bc
	ld b, 0
	ld c, l
	add hl, hl
	add hl, hl
	add hl, hl
	add hl, bc ; *9
	pop bc
	ld a, c
	add a, l
	ld l, a
	jr nc, .noCarry
	inc h
.noCarry:
	ld de, wRoomBuffer
	add hl, de
	ld a, [hl]
	pop de
	ret

.outOfBounds:
	pop de
	ld a, MT_BRICK
	ret

; -----------------------------------------------------------------------------
; GetCollisionAtPixel: Queries collision type at world pixel (DE = X, B = Y)
; Returns A = COLL_PASSABLE / COLL_SOLID / COLL_PLATFORM
; Preserves DE, B; clobbers HL, C
; -----------------------------------------------------------------------------
GetCollisionAtPixel::
	push bc
	push de
	call GetMetatileAtPixel
	ld c, a
	ld a, [wSceneKind]
	and a
	jr z, .p1Coll
	cp SCENE_CASTLE
	jp z, .castleColl
	cp SCENE_CAVE
	jr z, .caveColl
	cp SCENE_BATTLE
	jr z, .biomeColl
	ld a, c
	cp 123
	jr nc, .passable
	ld bc, TownCollisionTable
	ld d, BANK_WORLD
	jr .bankedColl
.biomeColl:
	ld a, c
	cp BIOME_MT_COUNT
	jr nc, .passable
	ld bc, BiomeCollisionTable
	ld d, BANK_BATTLE
	jr .bankedColl
.caveColl:
	ld a, c
	cp CAVE_MT_COUNT
	jr nc, .passable
	ld bc, CaveCollisionTable
	ld d, BANK_CAVES
	jr .bankedColl
.passable:
	pop de
	pop bc
	ld a, COLL_PASSABLE
	ret
.castleColl:
	ld a, c
	cp 16
	jr nc, .passable
	ld bc, CastleCollisionTable
	ld d, BANK_WORLD
.bankedColl:
	ld l, a
	ld h, 0
	add hl, bc
	ldh a, [hCurRomBank]
	push af
	ld a, d
	SetRomBank
	ld c, [hl]
	pop af
	SetRomBank
	ld a, c
	pop de
	pop bc
	ret
.worldColl:
	ld l, a
	ld h, 0
	add hl, bc
	ldh a, [hCurRomBank]
	push af
	ld a, BANK_WORLD
	SetRomBank
	ld c, [hl]
	pop af
	SetRomBank
	ld a, c
	pop de
	pop bc
	ret
.p1Coll:
	ld a, c
	cp 31
	jr nc, .passable
	ld l, a
	ld h, 0
	ld bc, MetatileCollisionTable
	add hl, bc
	pop de
	pop bc
	ld a, [hl]
	ret

SECTION "PalaceMetatiles", ROM0

; -----------------------------------------------------------------------------
; Palace 1 Metatile Tables (2x2 tiles: TL, TR, BL, BR -> wait: TL, TR, BL, BR!)
; Wait: Notice BuildTileColumn does:
;   [hl] = Top tile for half C, [hl+2] = Bottom tile for half C!
; So 4 bytes per metatile = TL, TR, BL, BR!
; -----------------------------------------------------------------------------
MetatileTiles::
	db $00, $00, $00, $00 ; MT_EMPTY
	db $01, $02, $01, $02 ; MT_WALL_BG
	db $03, $04, $03, $04 ; MT_BRICK
	db $05, $05, $05, $05 ; MT_GROUND
	db $06, $08, $07, $09 ; MT_COL_TOP
	db $0A, $0B, $0A, $0B ; MT_COL_BODY
	db $0C, $0E, $0D, $0F ; MT_STATUE_TOP
	db $10, $12, $11, $13 ; MT_STATUE_BOT
	db $14, $16, $15, $17 ; MT_PEDESTAL
	db $18, $1A, $19, $1B ; MT_WINDOW_TOP
	db $19, $1B, $1C, $1D ; MT_WINDOW_BOT
	db $1E, $20, $1F, $21 ; MT_CURTAIN_TOP
	db $1F, $21, $1F, $21 ; MT_CURTAIN_BOT
	db $22, $24, $23, $25 ; MT_BREAKABLE
	db $00, $00, $00, $00 ; MT_ELEVATOR (shaft is black; bars drawn as OAM sprites)
	db $27, $28, $01, $02 ; MT_BRIDGE
	db $35, $37, $38, $39 ; MT_SHRINE_C0 ($C0: 88,8C / A8,AA)
	db $38, $39, $38, $39 ; MT_SHRINE_C1 ($C1: A8,AA / A8,AA)
	db $27, $28, $27, $28 ; MT_LAVA
	db $03, $04, $03, $04 ; MT_FALSE_WALL (brick look, passable!)
	db $0A, $0B, $0A, $0B ; MT_PILLAR (solid column)
	db $35, $36, $38, $29 ; MT_SHRINE_C5 ($C5: 88,8A / A8,70)
	db $2B, $2C, $38, $30 ; MT_SHRINE_C6 ($C6: 72,73 / A8,77)
	db $38, $30, $2F, $30 ; MT_SHRINE_C7 ($C7: A8,77 / 76,77)
	db $38, $30, $38, $33 ; MT_SHRINE_C8 ($C8: A8,77 / A8,7A)
	db $38, $30, $38, $30 ; MT_SHRINE_C9 ($C9: A8,77 / A8,77)
	db $36, $37, $2A, $39 ; MT_SHRINE_CA ($CA: 8A,8C / 71,AA)
	db $2D, $2E, $31, $39 ; MT_SHRINE_CB ($CB: 74,75 / 78,AA)
	db $32, $39, $32, $39 ; MT_SHRINE_CC ($CC: 79,AA / 79,AA)
	db $32, $39, $34, $39 ; MT_SHRINE_CD ($CD: 79,AA / 7B,AA)
	db $30, $39, $30, $39 ; MT_SHRINE_CE ($CE: 77,AA / 77,AA)

MetatileCollisionTable::
	db COLL_PASSABLE ; MT_EMPTY
	db COLL_PASSABLE ; MT_WALL_BG
	db COLL_SOLID    ; MT_BRICK
	db COLL_SOLID    ; MT_GROUND
	db COLL_PASSABLE ; MT_COL_TOP
	db COLL_PASSABLE ; MT_COL_BODY
	db COLL_PASSABLE ; MT_STATUE_TOP
	db COLL_PASSABLE ; MT_STATUE_BOT
	db COLL_SOLID    ; MT_PEDESTAL
	db COLL_PASSABLE ; MT_WINDOW_TOP
	db COLL_PASSABLE ; MT_WINDOW_BOT
	db COLL_PASSABLE ; MT_CURTAIN_TOP
	db COLL_PASSABLE ; MT_CURTAIN_BOT
	db COLL_SOLID    ; MT_BREAKABLE
	db COLL_PLATFORM ; MT_ELEVATOR
	db COLL_PLATFORM ; MT_BRIDGE
	db COLL_PASSABLE ; MT_SHRINE_C0
	db COLL_PASSABLE ; MT_SHRINE_C1
	db COLL_LAVA     ; MT_LAVA
	db COLL_PASSABLE ; MT_FALSE_WALL
	db COLL_SOLID    ; MT_PILLAR
	db COLL_PASSABLE ; MT_SHRINE_C5
	db COLL_PASSABLE ; MT_SHRINE_C6
	db COLL_PASSABLE ; MT_SHRINE_C7
	db COLL_PASSABLE ; MT_SHRINE_C8
	db COLL_PASSABLE ; MT_SHRINE_C9
	db COLL_PASSABLE ; MT_SHRINE_CA
	db COLL_PASSABLE ; MT_SHRINE_CB
	db COLL_PASSABLE ; MT_SHRINE_CC
	db COLL_PASSABLE ; MT_SHRINE_CD
	db COLL_PASSABLE ; MT_SHRINE_CE

SECTION "CastleMetatiles", ROMX, BANK[BANK_WORLD]

; North Castle Metatile Tables (0..10: TL, TR, BL, BR)
CastleMetatileTiles::
	db $00, $00, $00, $00 ; 0: Black chamber backdrop
	db $01, $01, $02, $02 ; 1: Palace stone brick (solid ceiling)
	db $01, $01, $02, $02 ; 2: Palace stone brick (passable dais corner)
	db $03, $03, $03, $03 ; 3: Palace flat floor (solid)
	db $04, $06, $04, $06 ; 4: Draped curtain top
	db $04, $06, $05, $07 ; 5: Draped curtain scalloped bottom
	db $08, $09, $0A, $0B ; 6: Column capital
	db $0C, $0D, $0C, $0D ; 7: Fluted column shaft
	db $0E, $0F, $12, $12 ; 8: Sleeping Zelda Left + bier
	db $10, $11, $12, $12 ; 9: Sleeping Zelda Right + bier
	db $13, $13, $14, $14 ; 10: Altar carpet step (passable)

CastleCollisionTable::
	db COLL_PASSABLE ; 0: Black backdrop
	db COLL_SOLID    ; 1: Ceiling brick
	db COLL_PASSABLE ; 2: Decorative dais brick
	db COLL_SOLID    ; 3: Palace flat floor
	db COLL_PASSABLE ; 4: Curtain top
	db COLL_PASSABLE ; 5: Curtain bottom
	db COLL_PASSABLE ; 6: Column capital
	db COLL_PASSABLE ; 7: Column shaft
	db COLL_PASSABLE ; 8: Sleeping Zelda Left
	db COLL_PASSABLE ; 9: Sleeping Zelda Right
	db COLL_PASSABLE ; 10: Altar carpet step
	db COLL_PASSABLE ; 11: Unused
	db COLL_PASSABLE ; 12: Unused
	db COLL_PASSABLE ; 13: Unused
	db COLL_PASSABLE ; 14: Unused
	db COLL_PASSABLE ; 15: Unused

SECTION "TownTablesBanked", ROMX, BANK[BANK_WORLD]

; Town / Castle / Battle Metatile Tables (0..75)
TownMetatileTiles::
	db $00, $00, $00, $00 ; 0: Sky
	db $01, $02, $01, $02 ; 1: Brick A
	db $02, $01, $02, $01 ; 2: Brick B
	db $03, $03, $03, $03 ; 3: Town Door
	db $04, $04, $01, $02 ; 4: Roof L
	db $05, $05, $02, $01 ; 5: Roof R
	db $00, $06, $06, $07 ; 6: Bush L
	db $07, $00, $07, $06 ; 7: Bush R
	db $08, $08, $08, $08 ; 8: Cobble Ground
	db $09, $0A, $09, $0A ; 9: Window L
	db $0A, $09, $0A, $09 ; 10: Window R
	db $0B, $0B, $0B, $0B ; 11: Stone Slab
	db $2A, $2B, $2C, $2D ; 12: Grass Top + Earth
	db $2C, $2D, $2C, $2D ; 13: Earth Subsoil
	db $2E, $2F, $2E, $2F ; 14: Tree Trunk
	db $00, $28, $06, $28 ; 15: Tree Canopy L
	db $29, $00, $29, $07 ; 16: Tree Canopy R
	db $30, $78, $31, $79 ; 17: Sky Cloud L
	db $24, $25, $24, $25 ; 18: Castle Carpet Floor
	db $22, $23, $22, $23 ; 19: Castle Stone Dais
	db $20, $21, $22, $23 ; 20: Castle Stairs
	db $1E, $1F, $1E, $1F ; 21: Draped Column
	db $1C, $00, $1D, $00 ; 22: Tall Candle
	db $14, $16, $15, $17 ; 23: Altar Canopy
	db $18, $1A, $19, $1B ; 24: Altar Arch
	db $0C, $0E, $0D, $0F ; 25: Sleeping Zelda L
	db $10, $12, $11, $13 ; 26: Sleeping Zelda R
	db $26, $27, $26, $27 ; 27: Castle Wall Crest
	; Rauru Town Exterior & Interior / Basement Metatiles (28..75)
	db $45, $47, $46, $48 ; 28: Bushes (0x45)
	db $44, $44, $44, $44 ; 29: Cobble Ground (0x53/54)
	db $3C, $3C, $3C, $3C ; 30: Tall Brick (0x80)
	db $3C, $67, $3C, $67 ; 31: Tall Brick R Shadow (0x81)
	db $3E, $3E, $3E, $3E ; 32: Tall Roof Top (0x84)
	db $3E, $3E, $67, $67 ; 33: Tall Roof Eave (0x85)
	db $56, $56, $56, $56 ; 34: Interior Window (0x86)
	db $36, $38, $37, $39 ; 35: Tall Window Top (0x87)
	db $37, $39, $37, $39 ; 36: Tall Window Bot (0x88)
	db $42, $43, $3A, $3A ; 37: Closed Door Top (0x89)
	db $3A, $3A, $3B, $3A ; 38: Closed Door Mid (0x8A)
	db $3A, $3A, $40, $41 ; 39: Closed Door Bot (0x8B)
	db $42, $43, $67, $67 ; 40: Open Door Top (0x8C)
	db $67, $67, $67, $67 ; 41: Open Door/Arch Black (0x91/D6)
	db $3D, $3D, $3D, $3D ; 42: 1-Story Brick (0xCD)
	db $3D, $67, $3D, $67 ; 43: 1-Story Brick R Shadow (0xCE)
	db $3F, $3F, $3F, $3F ; 44: 1-Story Roof Top (0xCF)
	db $3F, $3F, $67, $67 ; 45: 1-Story Roof Eave (0xD0)
	db $32, $34, $33, $35 ; 46: Small Window Top (0xD1)
	db $33, $35, $33, $35 ; 47: Small Window Bot (0xD2)
	db $00, $00, $49, $4A ; 48: Signpost Top (0xE3)
	db $57, $58, $57, $58 ; 49: Signpost Bot (0xE4)
	db $4E, $00, $4D, $4E ; 50: Archway R Slope Top (0xC0/E7)
	db $4D, $4D, $4D, $4D ; 51: Archway R Wall (0xC1/E8)
	db $4D, $4D, $4F, $50 ; 52: Archway R Bot (0xC2)
	db $4F, $50, $67, $67 ; 53: Archway R Lip (0xC3)
	db $00, $52, $52, $51 ; 54: Archway L Slope Top (0xC7/E5)
	db $51, $51, $51, $51 ; 55: Archway L Wall (0xC8/E6)
	db $51, $51, $53, $54 ; 56: Archway L Bot (0xC9)
	db $53, $54, $67, $67 ; 57: Archway L Lip (0xCA)
	db $4B, $4B, $4B, $4B ; 58: Interior Wall (0xCB)
	db $4C, $4C, $4C, $4C ; 59: Interior Pillar (0xCC)
	db $55, $55, $55, $55 ; 60: Interior Floor (0xE9)
	db $55, $55, $55, $55 ; 61: Basement Stairs Floor (0xEA)
	db $4C, $4C, $4C, $4C ; 62: Basement Stone (0x55)
	db $59, $59, $5A, $00 ; 63: Table/Bed L (0x46)
	db $59, $59, $00, $00 ; 64: Table/Bed M (0x47)
	db $59, $59, $00, $5A ; 65: Table/Bed R (0x48)
	db $5F, $61, $60, $62 ; 66: Fireplace Mantle (0x4A)
	db $5C, $5C, $5B, $5B ; 67: Fireplace Chimney (0x4B)
	db $5D, $5D, $5E, $00 ; 68: Fireplace Hearth L (0x4C)
	db $5D, $5D, $00, $5E ; 69: Fireplace Hearth R (0x4D)
	db $4C, $4C, $4C, $67 ; 70: Stairs Diag TL (0x8D)
	db $4C, $67, $4C, $67 ; 71: Stairs Diag BL (0x8E)
	db $4C, $4C, $67, $4C ; 72: Stairs Diag TR (0x8F)
	db $67, $4C, $67, $4C ; 73: Stairs Diag BR (0x90)
	db $4D, $4D, $4D, $4D ; 74: Solid House Wall L
	db $51, $51, $51, $51 ; 75: Solid House Wall R
	; Additional Outdoor Battle Metatiles (76..83)
	db $68, $68, $69, $69 ; 76: Desert Sand Crust
	db $69, $69, $69, $69 ; 77: Desert Sand Subsoil
	db $6A, $6A, $6B, $6B ; 78: Swamp Reeds Crust
	db $6B, $6B, $6B, $6B ; 79: Swamp Mud Subsoil
	db $6C, $6D, $6E, $6F ; 80: Graveyard Fence / Tombstone
	db $70, $71, $72, $73 ; 81: Bridge Deck
	db $74, $75, $76, $77 ; 82: Battle Cliff / Stone Outcrop
	db $28, $29, $28, $29 ; 83: Forest Canopy Full
	db $7C, $7D, $7C, $7D ; 84: Grass Ground Checkerboard
	db $6C, $6C, $6E, $6E ; 85: Grass Tufts Row
	db $6D, $00, $6F, $00 ; 86: Tall Grass Stalk 1
	db $6D, $6D, $6F, $6F ; 87: Tall Grass Stalks 2
	db $7A, $00, $7B, $00 ; 88: Sky Cloud R
	db $67, $67, $67, $67 ; 89: Forest Black Sky
	db $7E, $7F, $7E, $7F ; 90: Forest Dark Undergrowth
	db $28, $29, $28, $29 ; 91: Forest Leafy Ground (Solid)
	; Authentic Ruto / Saria / Mido Town Metatiles (92..98)
	db $18, $18, $18, $18 ; 92: Alt Tall Brick (0x82)
	db $18, $67, $18, $67 ; 93: Alt Tall Brick R Shadow (0x83)
	db $16, $16, $16, $16 ; 94: Town Stone/Brick Wall (0x4E)
	db $16, $67, $16, $67 ; 95: Town Stone/Brick Wall R Shadow (0x4F)
	db $10, $11, $12, $13 ; 96: Town Water Surface (0x40/0x51)
	db $12, $13, $12, $13 ; 97: Town Deep Water (0x56/0x92)
	db $14, $15, $14, $15 ; 98: Town Fence/Railing (0xDC)
	; Desert Encounter Metatiles (99..102)
	db $32, $00, $33, $00 ; 99: Cactus Top
	db $33, $00, $33, $00 ; 100: Cactus Stem
	db $33, $34, $33, $35 ; 101: Cactus Stem + Arm
	db $36, $38, $37, $39 ; 102: Desert Stone Platform
	; Authentic NES Area 0x2B Forest Metatiles (103..111)
	db $3E, $40, $3F, $41 ; 103: Forest Tree Trunk (NES 0x4B)
	db $42, $67, $43, $67 ; 104: Forest Fern Stalk (NES 0x81)
	db $44, $44, $45, $45 ; 105: Forest Undergrowth (NES 0x84)
	db $38, $3A, $39, $3B ; 106: Forest Canopy Full (NES 0x8C)
	db $38, $3A, $3C, $3D ; 107: Forest Canopy Bottom Edge (NES 0x8D)
	db $46, $48, $47, $49 ; 108: Forest Leafy Ground (NES 0x90)
	db $32, $34, $33, $35 ; 109: Forest Cloud L+M (NES 0xC2)
	db $34, $36, $35, $37 ; 110: Forest Cloud M+R (NES 0xC3)
	db $36, $67, $37, $67 ; 111: Forest Cloud R (NES 0xC4)
	; Bagu Cabin & King's Tomb Metatiles (112..122, TownBgTiles)
	db $18, $18, $18, $18 ; 112: Bagu Log Wall (NES 0x82)
	db $18, $67, $18, $67 ; 113: Bagu Log Wall R Shadow (NES 0x83)
	db $3F, $3F, $3F, $3F ; 114: Bagu Log Roof (NES 0x84)
	db $3F, $67, $3F, $67 ; 115: Bagu Log Roof R Eave (NES 0x85)
	db $43, $67, $44, $67 ; 116: Bagu Cabin Door Top (NES 0x8C)
	db $1D, $1F, $1E, $20 ; 117: King's Tomb Column Cap (NES 0x94)
	db $21, $22, $21, $22 ; 118: King's Tomb Column Shaft (NES 0x93)
	db $25, $27, $26, $68 ; 119: King's Tomb Center Crest (NES 0x95)
	db $19, $00, $1A, $00 ; 120: King's Tomb Urn L (NES 0x96)
	db $00, $1B, $00, $1C ; 121: King's Tomb Urn R (NES 0x97)
	db $23, $24, $23, $24 ; 122: King's Tomb Dais Stone (NES 0x98)

TownCollisionTable::
	db COLL_PASSABLE ; 0: Sky
	db COLL_PASSABLE ; 1: Brick A
	db COLL_PASSABLE ; 2: Brick B
	db COLL_PASSABLE ; 3: Town Door
	db COLL_PLATFORM ; 4: Roof L
	db COLL_PLATFORM ; 5: Roof R
	db COLL_PASSABLE ; 6: Bush L
	db COLL_PASSABLE ; 7: Bush R
	db COLL_SOLID    ; 8: Ground
	db COLL_PASSABLE ; 9: Window L
	db COLL_PASSABLE ; 10: Window R
	db COLL_SOLID    ; 11: Stone Slab
	db COLL_SOLID    ; 12: Grass Top + Earth
	db COLL_SOLID    ; 13: Earth Subsoil
	db COLL_PASSABLE ; 14: Tree Trunk
	db COLL_PASSABLE ; 15: Tree Canopy L
	db COLL_PASSABLE ; 16: Tree Canopy R
	db COLL_PASSABLE ; 17: Sky Cloud
	db COLL_SOLID    ; 18: Castle Carpet Floor
	db COLL_SOLID    ; 19: Castle Stone Dais
	db COLL_PLATFORM ; 20: Castle Stairs
	db COLL_PASSABLE ; 21: Draped Column
	db COLL_PASSABLE ; 22: Tall Candle
	db COLL_PASSABLE ; 23: Altar Canopy
	db COLL_PASSABLE ; 24: Altar Arch
	db COLL_PASSABLE ; 25: Sleeping Zelda L
	db COLL_PASSABLE ; 26: Sleeping Zelda R
	db COLL_PASSABLE ; 27: Castle Wall Crest
	db COLL_PASSABLE ; 28: Bushes
	db COLL_SOLID    ; 29: Cobble Ground
	db COLL_PASSABLE ; 30: Tall Brick
	db COLL_PASSABLE ; 31: Tall Brick R Shadow
	db COLL_PLATFORM ; 32: Tall Roof Top
	db COLL_PASSABLE ; 33: Tall Roof Eave
	db COLL_PASSABLE ; 34: Interior Window
	db COLL_PASSABLE ; 35: Tall Window Top
	db COLL_PASSABLE ; 36: Tall Window Bot
	db COLL_PASSABLE ; 37: Closed Door Top
	db COLL_PASSABLE ; 38: Closed Door Mid
	db COLL_PASSABLE ; 39: Closed Door Bot
	db COLL_PASSABLE ; 40: Open Door Top
	db COLL_PASSABLE ; 41: Open Door/Arch Black
	db COLL_PASSABLE ; 42: 1-Story Brick
	db COLL_PASSABLE ; 43: 1-Story Brick R Shadow
	db COLL_PLATFORM ; 44: 1-Story Roof Top
	db COLL_PASSABLE ; 45: 1-Story Roof Eave
	db COLL_PASSABLE ; 46: Small Window Top
	db COLL_PASSABLE ; 47: Small Window Bot
	db COLL_PASSABLE ; 48: Signpost Top
	db COLL_PASSABLE ; 49: Signpost Bot
	db COLL_PASSABLE ; 50: Archway R Slope Top
	db COLL_PASSABLE ; 51: Archway R Wall
	db COLL_PASSABLE ; 52: Archway R Bot
	db COLL_PASSABLE ; 53: Archway R Lip
	db COLL_PASSABLE ; 54: Archway L Slope Top
	db COLL_PASSABLE ; 55: Archway L Wall
	db COLL_PASSABLE ; 56: Archway L Bot
	db COLL_PASSABLE ; 57: Archway L Lip
	db COLL_PASSABLE ; 58: Interior Wall
	db COLL_PASSABLE ; 59: Interior Pillar
	db COLL_SOLID    ; 60: Interior Floor
	db COLL_SOLID    ; 61: Basement Stairs Floor
	db COLL_SOLID    ; 62: Basement Stone
	db COLL_PASSABLE ; 63: Table/Bed L
	db COLL_PASSABLE ; 64: Table/Bed M
	db COLL_PASSABLE ; 65: Table/Bed R
	db COLL_PASSABLE ; 66: Fireplace Mantle
	db COLL_PASSABLE ; 67: Fireplace Chimney
	db COLL_PASSABLE ; 68: Fireplace Hearth L
	db COLL_PASSABLE ; 69: Fireplace Hearth R
	db COLL_PASSABLE ; 70: Stairs Diag TL
	db COLL_PASSABLE ; 71: Stairs Diag BL
	db COLL_PASSABLE ; 72: Stairs Diag TR
	db COLL_PASSABLE ; 73: Stairs Diag BR
	db COLL_SOLID    ; 74: Solid House Wall L
	db COLL_SOLID    ; 75: Solid House Wall R
	db COLL_SOLID    ; 76: Desert Sand Crust
	db COLL_SOLID    ; 77: Desert Sand Subsoil
	db COLL_SOLID    ; 78: Swamp Reeds Crust
	db COLL_SOLID    ; 79: Swamp Mud Subsoil
	db COLL_PASSABLE ; 80: Graveyard Fence / Tombstone
	db COLL_SOLID    ; 81: Bridge Deck
	db COLL_SOLID    ; 82: Battle Cliff / Stone Outcrop
	db COLL_PASSABLE ; 83: Forest Canopy Full
	db COLL_SOLID    ; 84: Grass Ground Checkerboard
	db COLL_PASSABLE ; 85: Grass Tufts Row
	db COLL_PASSABLE ; 86: Tall Grass Stalk 1
	db COLL_PASSABLE ; 87: Tall Grass Stalks 2
	db COLL_PASSABLE ; 88: Sky Cloud R
	db COLL_PASSABLE ; 89: Forest Black Sky
	db COLL_PASSABLE ; 90: Forest Dark Undergrowth
	db COLL_SOLID    ; 91: Forest Leafy Ground
	db COLL_PASSABLE ; 92: Alt Tall Brick
	db COLL_PASSABLE ; 93: Alt Tall Brick R Shadow
	db COLL_PASSABLE ; 94: Town Stone/Brick Wall (0x4E)
	db COLL_PASSABLE ; 95: Town Stone/Brick Wall R Shadow (0x4F)
	db COLL_PASSABLE ; 96: Town Water Surface
	db COLL_PASSABLE ; 97: Town Deep Water
	db COLL_PASSABLE ; 98: Town Fence/Railing
	db COLL_PASSABLE ; 99: Cactus Top
	db COLL_PASSABLE ; 100: Cactus Stem
	db COLL_PASSABLE ; 101: Cactus Stem + Arm
	db COLL_SOLID    ; 102: Desert Stone Platform
	db COLL_PASSABLE ; 103: Forest Tree Trunk
	db COLL_PASSABLE ; 104: Forest Fern Stalk
	db COLL_PASSABLE ; 105: Forest Undergrowth
	db COLL_PASSABLE ; 106: Forest Canopy Full
	db COLL_PASSABLE ; 107: Forest Canopy Bottom Edge
	db COLL_SOLID    ; 108: Forest Leafy Ground
	db COLL_PASSABLE ; 109: Forest Cloud L+M
	db COLL_PASSABLE ; 110: Forest Cloud M+R
	db COLL_PASSABLE ; 111: Forest Cloud R
	db COLL_PASSABLE ; 112: Bagu Log Wall
	db COLL_PASSABLE ; 113: Bagu Log Wall R Shadow
	db COLL_PLATFORM ; 114: Bagu Log Roof
	db COLL_PASSABLE ; 115: Bagu Log Roof R Eave
	db COLL_PASSABLE ; 116: Bagu Cabin Door Top
	db COLL_PASSABLE ; 117: King's Tomb Column Cap
	db COLL_PASSABLE ; 118: King's Tomb Column Shaft
	db COLL_PASSABLE ; 119: King's Tomb Center Crest
	db COLL_PASSABLE ; 120: King's Tomb Urn L
	db COLL_PASSABLE ; 121: King's Tomb Urn R
	db COLL_PASSABLE ; 122: King's Tomb Dais Stone
