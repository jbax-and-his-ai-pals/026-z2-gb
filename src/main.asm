include "hardware.inc"
include "macros.inc"
include "constants.inc"
include "audio.inc"

; =============================================================================
; Interrupt Vectors
; =============================================================================
SECTION "VBlankVector", ROM0[INT_HANDLER_VBLANK]
	jp VBlankHandler

SECTION "StatVector", ROM0[INT_HANDLER_STAT]
	jp StatHandler

; =============================================================================
; Cartridge Header ($0100-$014F)
; =============================================================================
SECTION "Header", ROM0[ROM_HEADER]
	nop
	jp EntryPoint
	ds $0150 - @, 0

; =============================================================================
; Shadow OAM (256-byte aligned for OAM DMA)
; =============================================================================
SECTION "ShadowOAM", WRAM0, ALIGN[8]
wShadowOAM::
	ds OAM_SIZE

; =============================================================================
; High RAM (HRAM)
; =============================================================================
SECTION "HRAM", HRAM
hVBlankFlag::  db
hKeysHeld::    db
hKeysPressed:: db
hCurRomBank::   db
hPlayfieldBgp:: db
hGlobalFrame:: db
hOamDma::       ds 10

; Returns bitmask (1 << (A & 7)) in A
SECTION "EndingState", WRAM0
wPendingEnding:: db
wContinueInGP::  db
wThunderFlash::  db ; Frames left in the Thunder screen flash (0 = off)
wThunderBaseBgp:: db ; Playfield BGP to restore when the flash ends
wVertExitX::      db ; Link X within the 256px NES screen for pit/fly-up exits
wVertExitFacing:: db
wVertExitBuffs::  db ; Spells kept across a pit/fly-up exit (Fairy must survive a fly-up)

; =============================================================================
; ROM0 Main Entry & Dispatcher
; =============================================================================
SECTION "Main", ROM0

BitMaskA::
	and 7
	ld b, a
	ld a, 1
	inc b
.lp:
	dec b
	ret z
	add a, a
	jr .lp

EntryPoint:
	di

.waitVBlank:
	ldh a, [rLY]
	cp LY_VBLANK
	jr c, .waitVBlank

	xor a
	ldh [rLCDC], a
	ld [wActiveBuffs], a
	ld [wBuffTimer], a
	ld [wThunderCast], a
	ld [wThunderFlash], a

	; Clear WRAM ($C000-$DFFF) inline before setting SP
	ld hl, $C000
	ld bc, $2000
.clearWram:
	xor a
	ld [hli], a
	dec bc
	ld a, b
	or c
	jr nz, .clearWram

	ld sp, $E000

	; Clear HRAM ($FF80-$FFFE)
	ld hl, $FF80
	ld bc, $007F
	xor a
	call MemSet

	ld a, 1
	SetRomBank

	; Copy OAM DMA routine to HRAM
	ld hl, OamDmaRoutine
	ld de, hOamDma
	ld bc, OamDmaRoutineEnd - OamDmaRoutine
	call MemCopy

	ld a, $FF
	ld [wLoadedBgBank], a

	call LoadPermanentFontAndSprites
	call InitNewSaveSlot
	call InitAudio
	call OpenTitleScreen
	ld a, MUSIC_TITLE
	call PlayMusic

	; Set DMG palettes
	ld a, PAL_BG_DEFAULT
	ldh [rBGP], a
	ldh [hPlayfieldBgp], a
	ld a, PAL_OBJ0_DEFAULT
	ldh [rOBP0], a
	ld a, PAL_OBJ1_DEFAULT
	ldh [rOBP1], a

	xor a
	ldh [rSCX], a
	ldh [rSCY], a
	ld a, 7
	ldh [rWX], a
	xor a
	ldh [rWY], a

	call hOamDma

	; Configure LY=LYC=15 split interrupt (scanlines 0..15 = HUD Window, switches in HBlank before 16)
	ld a, 15
	ldh [rLYC], a
	ld a, STAT_LYC
	ldh [rSTAT], a

	ld a, LCDC_ON | LCDC_WIN_OFF | LCDC_WIN_9C00 | LCDC_BG_9800 | LCDC_BLOCK21 | LCDC_OBJ_16 | LCDC_OBJ_ON | LCDC_BG_ON
	ldh [rLCDC], a

	xor a
	ldh [rIF], a
	ld a, IE_VBLANK | IE_STAT
	ldh [rIE], a
	ei

; =============================================================================
; Main 60 FPS Loop
; =============================================================================
MainLoop::
	xor a
	ldh [hVBlankFlag], a
.waitFrame:
	halt
	nop
	ldh a, [hVBlankFlag]
	and a
	jr z, .waitFrame

	ldh a, [hGlobalFrame]
	inc a
	ldh [hGlobalFrame], a
	call ReadJoypad
	call UpdateAudio

	ld a, [wGameMode]
	cp MODE_TITLE
	jr z, .modeTitle
	cp MODE_OVERWORLD
	jr z, .modeOverworld
	cp MODE_SIDESCROLL
	jp z, .modeSidescroll
	cp MODE_PAUSE
	jp z, .modePause
	cp MODE_DIALOG
	jp z, .modeDialog
	cp MODE_LEVELUP
	jp z, .modeLevelUp
	cp MODE_LIVES
	jp z, .modeLives
	cp MODE_ENDING
	jp z, .modeEnding
	jp .modeGameOver

; --- MODE_TITLE ---
.modeTitle:
	call UpdateTitleScreen
	and a
	jp z, MainLoop
	xor a
	ld [wContinueInGP], a
	call OpenLivesScreen
	jp MainLoop

; --- MODE_LIVES ---
.modeLives:
	call UpdateLivesScreen
	and a
	jp z, MainLoop
	ld a, [wContinueInGP]
	and a
	jr z, .startNorthCastle
	xor a
	ld [wContinueInGP], a
	ld a, 6
	ld [wCurPalace], a
	ld a, SCENE_PALACE1
	ld [wSceneKind], a
	xor a
	ld [wNextRoom], a
	ld [wExitDir], a
	ld a, MUSIC_GREAT_PALACE
	call PlayMusic
	jp EnterSideScrollScene
.startNorthCastle:
	call EnterNorthCastleStart
	jp MainLoop

; --- MODE_ENDING ---
.modeEnding:
	call UpdateEndingSequence
	and a
	jp z, MainLoop
	call OpenTitleScreen
	ld a, MUSIC_TITLE
	call PlayMusic
	jp MainLoop

; --- MODE_OVERWORLD ---
.modeOverworld:
	ldh a, [hKeysPressed]
	bit B_PAD_START, a
	jr z, .owRun
	call OpenPauseMenu
	jp MainLoop
.owRun:
	call UpdateOverworld
	call UpdatePendingXp
	ld a, [wPendingLevelUp]
	and a
	jr z, .owNoLvlUp
	call OpenLevelUpModal
	jp MainLoop
.owNoLvlUp:
	ld a, [wOwPendingEnter]
	and a
	jr z, .owRender
	call HandleOverworldEnter
	jp MainLoop
.owRender:
	call BeginFrameOam
	call RenderOverworld
	call FinishFrameOam
	call RebuildHudBuffer
	jp MainLoop

; --- MODE_SIDESCROLL ---
.modeSidescroll:
	ld a, [wCrystalSeqState]
	and a
	jr nz, .ssRun
	ldh a, [hKeysPressed]
	bit B_PAD_START, a
	jr z, .ssRun
	call OpenPauseMenu
	jp MainLoop
.ssRun:
	call UpdatePlayer
	call UpdateActors
	call UpdatePendingXp
	call UpdateThunderFlash

	; Check Ending pending (Triforce of Courage collected)
	ld a, [wPendingEnding]
	and a
	jr z, .noEnding
	xor a
	ld [wPendingEnding], a
	call OpenEndingSequence
	jp MainLoop
.noEnding:
	; Check Level-Up pending
	ld a, [wPendingLevelUp]
	and a
	jr z, .noLvlUp
	call OpenLevelUpModal
	jp MainLoop
.noLvlUp:
	; Check NPC/Event Dialog request
	ld a, [wDialogReq]
	ld l, a
	ld a, [wDialogReq + 1]
	ld h, a
	or l
	jr z, .noDlg
	xor a
	ld [wDialogReq], a
	ld [wDialogReq + 1], a
	call OpenDialog
	jp MainLoop
.noDlg:
	; Check Room Transition / Exit to Overworld
	ld a, [wPendingRoomChange]
	and a
	jr z, .chkDeath
	cp 2
	jr z, .returnOw
	call DoSideScrollTransition
	jp MainLoop
.returnOw:
	call IsEnemyEncounter
	jr z, .enemyExit
	; Don't carry a long fairy melody into the overworld on an early exit.
	cp OW_ENC_FAIRY
	call z, StopEncounterAudio
	jr .reloadOw
.enemyExit:
	ld a, SFX_ENCOUNTER_EXIT
	call PlayEncounterTransition
.reloadOw:
	call ApplyOverworldExitWarp
	call EnterOverworldFromState
	jp MainLoop

.chkDeath:
	ld a, [wNeedsRespawn]
	and a
	jr z, .ssRender
	call HandleLinkDeathOrPit
	jp MainLoop

.ssRender:
	call UpdateLevelScroll
	call BeginFrameOam
	call RenderElevator
	call RenderPlayer
	call RenderActors
	call RenderBossHealthBar
	call FinishFrameOam
	call RebuildHudBuffer
	jp MainLoop

; --- Overlay Modes ---
.modePause:
	call UpdatePauseMenu
	jp MainLoop

.modeDialog:
	call UpdateDialog
	ld a, [wPendingRoomChange]
	cp 2
	jp nz, MainLoop
	xor a
	ld [wPendingRoomChange], a
	call EnterOverworldFromState
	jp MainLoop

.modeLevelUp:
	call UpdateLevelUpModal
	jp MainLoop

.modeGameOver:
	call UpdateGameOverMenu
	and a
	jp z, MainLoop
	cp 1
	jr z, .goCont
	; Return to Title Screen cleanly
	di
.waitVBTitle:
	ldh a, [rLY]
	cp LY_VBLANK
	jr c, .waitVBTitle
	xor a
	ldh [rLCDC], a
	ld [wActiveBuffs], a
	ld [wBuffTimer], a
	ld [wThunderCast], a
	ld [wThunderFlash], a
	ld [wXpStealPending], a
	call OpenTitleScreen
	call hOamDma
	xor a
	ldh [rSCX], a
	ldh [rSCY], a
	ld a, MUSIC_TITLE
	call PlayMusic
	ld a, LCDC_ON | LCDC_WIN_OFF | LCDC_WIN_9C00 | LCDC_BG_9800 | LCDC_BLOCK21 | LCDC_OBJ_16 | LCDC_OBJ_ON | LCDC_BG_ON
	ldh [rLCDC], a
	xor a
	ldh [rIF], a
	ei
	jp MainLoop
.goCont:
	call OpenLivesScreen
	jp MainLoop

; =============================================================================
; Scene Transitions
; =============================================================================
EnterOverworldFromState::
	di
.waitVB:
	ldh a, [rLY]
	cp LY_VBLANK
	jr c, .waitVB

	xor a
	ldh [rLCDC], a
	ld [wActiveBuffs], a
	ld [wBuffTimer], a
	ld [wThunderCast], a
	ld [wThunderFlash], a
	ld [wXpStealPending], a
	ld [wTitleBgActive], a
	ld [wLivesOamActive], a
	ld [wMenuRedrawKind], a

	ld a, PAL_BG_DEFAULT
	ldh [hPlayfieldBgp], a
	ldh [rBGP], a
	ld a, PAL_OBJ0_DEFAULT
	ldh [rOBP0], a
	ld a, PAL_OBJ1_DEFAULT
	ldh [rOBP1], a

	ld a, MODE_OVERWORLD
	ld [wGameMode], a
	xor a
	ld [wActiveBuffs], a
	ld [wBuffTimer], a
	ld [wThunderCast], a
	ld [wThunderFlash], a
	ld [wXpStealPending], a
	call InitOverworld
	call InitHudWindow

	call BeginFrameOam
	call RenderOverworld
	call FinishFrameOam
	call hOamDma

	ld a, [wCamX]
	ldh [rSCX], a
	ld a, [wCamY]
	sub 16
	ldh [rSCY], a

	ld a, MUSIC_OVERWORLD
	call PlayMusic

	ld a, LCDC_ON | LCDC_WIN_ON | LCDC_WIN_9C00 | LCDC_BG_9800 | LCDC_BLOCK21 | LCDC_OBJ_16 | LCDC_OBJ_OFF | LCDC_BG_ON
	ldh [rLCDC], a
	xor a
	ldh [rIF], a
	ei
	ret

; Z for weak or hard encounters only. Preserve fairy and item cues.
IsEnemyEncounter:
	ld a, [wOwEncounterKind]
	cp OW_ENC_WEAK
	ret z
	cp OW_ENC_HARD
	ret

; A = entry or exit sweep. Keep the LCD clock running with all layers
; hidden so each sound frame lasts one display frame. The scene loader
; that follows disables the LCD, clears pending IRQs and restores IME.
PlayEncounterTransition:
	push af
	di
.waitVB:
	ldh a, [rLY]
	cp LY_VBLANK
	jr c, .waitVB
	ld a, LCDC_ON
	ldh [rLCDC], a
	call StopEncounterAudio
	pop af
	call PlaySfx
.tick:
	call UpdateAudio
.waitVisible:
	ldh a, [rLY]
	cp LY_VBLANK
	jr nc, .waitVisible
.nextVB:
	ldh a, [rLY]
	cp LY_VBLANK
	jr c, .nextVB
	ld a, [wSfx1Rem]
	and a
	jr nz, .tick
	jp UpdateAudio ; Release the final pulse before loading the next scene.

HandleOverworldEnter:
	ld a, [wOwPendingEnter]
	ld b, a
	xor a
	ld [wOwPendingEnter], a
	ld [wDialogFlags], a

	ld a, b
	cp 1
	jp z, .castle
	cp 2
	jp z, .town
	cp 3
	jp z, .palace1
	cp 5
	jr z, .cave
	cp 6
	jr z, .sealedPalace
	cp 7
	jp z, EnterOverworldFromState
	cp 8
	jr z, .needRaft
	cp 9
	jr z, .gpSealed
	cp 10
	jr z, .fluteUsed
	cp 11
	jr z, .riverDevilMsg

	; 4 = Battle / Fairy Clearing / Unique Biome Spot
	ld a, SCENE_BATTLE
	ld [wSceneKind], a
	ld a, [wCurUniqueRoom]
	ld [wNextRoom], a
	call IsEnemyEncounter
	jr nz, .battleMusic
	ld a, SFX_ENCOUNTER
	call PlayEncounterTransition
.battleMusic:
	ld a, MUSIC_BATTLE
	call PlayMusic
	ld a, [wOwEncounterKind]
	cp OW_ENC_FAIRY
	jr z, .playFairyDitty
	ld a, [wCurUniqueRoom]
	cp 5 ; BiomeWhFairy
	jr z, .playFairyDitty
	cp 33 ; BiomeEhFairy
	jr nz, .enterBattle
.playFairyDitty:
	ld a, SFX_FAIRY
	call PlaySfx
.enterBattle:
	jp EnterSideScrollScene

.sealedPalace:
	ld hl, MsgPalaceSealed
	jp OpenDialog
.needRaft:
	ld hl, MsgNeedRaft
	jp OpenDialog
.gpSealed:
	ld hl, MsgGpSealed
	jp OpenDialog
.fluteUsed:
	ld hl, MsgFluteUsed
	jp OpenDialog
.riverDevilMsg:
	ld hl, MsgRiverDevil
	jp OpenDialog

.cave:
	ld a, SCENE_CAVE
	ld [wSceneKind], a
	ld a, [wCurUniqueRoom]
	ld [wNextRoom], a
	ld a, MUSIC_BATTLE
	call PlayMusic
	jp EnterSideScrollScene

.castle:
	ld a, 1 ; Enter North Castle from right side (NES parity)
	jp EnterNorthCastleWithDir

.town:
	xor a
	ld [wRauruDoorState], a
	ld [wTownDoorOpenMask], a
	ld [wTownTalkMask], a
	ld a, SCENE_TOWN
	ld [wSceneKind], a
	ldh a, [hCurRomBank]
	push af
	ld a, BANK_TOWNS
	SetRomBank
	ld a, [wCurrentTown]
	cp 2 ; Saria: North (0) enters Room 0 Left, South (1) enters Room 2 Right
	jr nz, .notSariaEnt
	ld a, [wSariaSide]
	and a
	jr z, .sariaEntN
	ld a, 2
	ld b, 1 ; Enter from right edge
	jr .gotTownEnt
.sariaEntN:
	xor a
	ld b, 4 ; Enter from left edge
	jr .gotTownEnt
.notSariaEnt:
	add a, a
	add a, a ; *4
	ld e, a
	ld d, 0
	ld hl, TownEntryRoomTable
	add hl, de
	ld a, [hli] ; roomId
	ld c, a
	inc hl
	inc hl     ; skip spawnX_lo/hi
	ld a, [hl] ; facing (0=Left entry, 1=Right entry)
	and a
	ld b, 4
	jr z, .entDirSet
	ld b, 1
.entDirSet:
	ld a, c
.gotTownEnt:
	ld [wNextRoom], a
	ld a, b
	ld [wExitDir], a
	pop af
	SetRomBank
	ld a, 3
	call PlayMusic
	jr EnterSideScrollScene

.palace1:
	ld a, SCENE_PALACE1
	ld [wSceneKind], a
	xor a ; Start at Palace 1 Room 0
	ld [wNextRoom], a
	ld [wExitDir], a ; Special Entrance outdoor start (X=32, Y=128)
	ld a, 2 ; Palace theme
	call PlayMusic
	jr EnterSideScrollScene

EnterNorthCastleStart::
	ld a, OW_NORTH_CASTLE_X
	ld [wOwX], a
	ld a, OW_NORTH_CASTLE_Y
	ld [wOwY], a
	xor a
	ld [wOwWorld], a
	ld a, MUSIC_OVERWORLD_INTRO
	call PlayMusic
	ld a, 5 ; Spawn near Sleeping Zelda's altar
EnterNorthCastleWithDir:
	ld [wExitDir], a
	ld a, SCENE_CASTLE
	ld [wSceneKind], a
	xor a
	ld [wNextRoom], a
	ld [wDialogFlags], a
	ld a, MUSIC_OVERWORLD
	call PlayMusic

EnterSideScrollScene:
	ld a, MODE_SIDESCROLL
	ld [wGameMode], a
	jp DoSideScrollTransition

; Switches to wNextRoom using wSceneKind and wExitDir
DoSideScrollTransition::
	di
.waitVB:
	ldh a, [rLY]
	cp LY_VBLANK
	jr c, .waitVB

	xor a
	ldh [rLCDC], a
	ld [wActiveBuffs], a
	ld [wBuffTimer], a
	ld [wThunderCast], a
	ld [wThunderFlash], a

	ld a, PAL_BG_DEFAULT
	ldh [rBGP], a
	ld b, a
	ld c, PAL_OBJ1_DEFAULT
	ld a, [wSceneKind]
	cp SCENE_CASTLE
	jr nz, .chkBattlePal
	ld c, PAL_OBJ1_CASTLE
	jr .setPlayBgp
.chkBattlePal:
	cp SCENE_BATTLE
	jr nz, .chkCavePal
	ld a, [wCurUniqueRoom]
	cp 11 ; BiomeWhSpec50
	jr z, .useSpec50Pal
	ld a, [wOwEncounterKind]
	cp OW_ENC_SPEC_50
	jr nz, .setPlayBgp
.useSpec50Pal:
	ld c, PAL_OBJ1_FOREST_SPEC
	jr .setPlayBgp
.chkCavePal:
	cp SCENE_CAVE
	jr nz, .setPlayBgp
	ld a, [wHasCandle]
	and a
	jr nz, .setPlayBgp
	ld b, PAL_BG_UNLIT_CAVE   ; Faint rock outlines unless Link has the Candle
	ld c, PAL_OBJ1_UNLIT_CAVE ; Faint enemy outlines on OBP1
.setPlayBgp:
	ld a, b
	ldh [hPlayfieldBgp], a
	ld a, c
	ldh [rOBP1], a

	ld a, PAL_OBJ0_DEFAULT
	ldh [rOBP0], a
	ld a, [wNextRoom]
	call SelectRoom

	; Boss music in Palace boss room, Town Interior music in town houses/basements
	ld a, [wSceneKind]
	cp SCENE_TOWN
	jr nz, .chkPalaceMusic
	ldh a, [hCurRomBank]
	push af
	ld a, BANK_TOWNS
	SetRomBank
	ld a, [wCurrentTown]
	ld e, a
	ld d, 0
	ld hl, TownStreetCountTable
	add hl, de
	ld b, [hl] ; street room count
	pop af
	SetRomBank
	ld a, [wCurrentRoom]
	cp b
	ld a, MUSIC_TOWN
	jr c, .setTownMus
	ld a, MUSIC_TOWN_INTERIOR
.setTownMus:
	call PlayMusic
	jr .pickSpawn
.chkPalaceMusic:
	cp SCENE_PALACE1
	jr nz, .pickSpawn
	; Boss music starts when Link enters the boss chamber (see UpdatePlayer)
	ld a, [wCurPalace]
	cp 6
	ld a, MUSIC_GREAT_PALACE
	jr z, .playPMus
	ld a, MUSIC_PALACE
.playPMus:
	call PlayMusic
	jr .pickSpawn

.pickSpawn:
	ld a, [wExitDir]
	and a
	jp z, .entStart ; Entrance outside start
	cp 1
	jr z, .enterFromRight
	cp 2
	jp z, .enterElevator
	cp 3
	jp z, .enterElevator
	cp 5
	jr z, .castleStart
	cp 6
	jr z, .customSpawn
	cp 7
	jp z, .enterVertical
	cp 8
	jp z, .enterVertical

	; 4 = Exit right -> enter left side of new room
	ld de, 24
	call ComputeSpawnYFromScene
	ld hl, 0
	jp .applySpawn

.castleStart:
	ld a, [wSceneKind]
	cp SCENE_BATTLE
	jr z, .battleCenter
	ld de, 376
	ld b, 128
	ld hl, 304
	jr .centerReady
.battleCenter:
	ld a, [wRoomWidthPx + 1]
	srl a
	ld d, a
	ld a, [wRoomWidthPx]
	rra
	sub 8
	ld e, a
	ld a, d
	sbc 0
	ld d, a
	call FindFloorYAtPixelDE
	call ComputeCamXCenteredOnDE
.centerReady:
	call InitPlayerAtPos
	xor a
	ld [wLinkFacing], a
	jp .postSpawn

.customSpawn:
	ld a, [wRoomSpawnX]
	ld e, a
	ld a, [wRoomSpawnX + 1]
	ld d, a
	ld a, [wRoomSpawnY]
	and a
	ld b, a
	jr nz, .customGotY
	call FindFloorYAtPixelDE
.customGotY:
	call ComputeCamXCenteredOnDE
	call InitPlayerAtPos
	ld a, [wRoomSpawnFacing]
	ld [wLinkFacing], a
	jp .postSpawn

.enterFromRight:
	ld a, [wRoomWidthPx]
	sub 48
	ld e, a
	ld a, [wRoomWidthPx + 1]
	sbc 0
	ld d, a
	call ComputeSpawnYFromScene
	ld a, [wRoomCamMaxX]
	ld l, a
	ld a, [wRoomCamMaxX + 1]
	ld h, a
	call InitPlayerAtPos
	ld a, 1
	ld [wLinkFacing], a
	jr .postSpawn

.enterElevator:
	ld a, [wExitDir]
	push af
	call FindElevatorColInRoom ; Returns DE = pixel X, B = pixel Y
	ld a, e
	ld [wElevX], a
	ld a, d
	ld [wElevX + 1], a
	ld a, b
	ld [wElevTargetY], a
	ld hl, 8
	add hl, de
	ld d, h
	ld e, l
	call ComputeCamXCenteredOnDE
	pop af
	cp 2
	jr z, .enterElevFromTop
	ld b, 184
	call InitPlayerAtPos
	ld a, 184
	ld [wElevY], a
	ld a, ELEV_ENTER_UP
	ld [wElevState], a
	jr .postSpawn
.enterElevFromTop:
	ld b, 8
	call InitPlayerAtPos
	ld a, 8
	ld [wElevY], a
	ld a, ELEV_ENTER_DOWN
	ld [wElevState], a
	jr .postSpawn

.enterVertical:
	; Same X within NES screen wTargetElevScr; top of room after a pit, bottom after a fly-up
	ld a, [wTargetElevScr]
	ld d, a
	ld a, [wVertExitX]
	ld e, a
	call ComputeCamXCenteredOnDE
	ld a, [wExitDir]
	cp 7
	ld b, 24
	jr z, .vertY
	ld b, 140
.vertY:
	call InitPlayerAtPos
	ld a, [wVertExitFacing]
	ld [wLinkFacing], a
	ld a, [wVertExitBuffs]
	ld [wActiveBuffs], a
	jp .postSpawn

.entStart:
	ld de, LINK_START_X
	ld b, LINK_START_Y
	ld hl, 0

.applySpawn:
	call InitPlayerAtPos
.postSpawn:
	call LoadPermanentFontAndSprites
	ld a, [wSceneKind]
	and a ; SCENE_PALACE1 == 0
	jr nz, .chkTownOverlay
	call LoadPalaceOverlaySprites
	jr .overlayDone
.chkTownOverlay:
	cp SCENE_TOWN
	jr nz, .chkBattleOverlay
	call LoadTownOverlaySprites
	jr .overlayDone
.chkBattleOverlay:
	cp SCENE_CAVE
	jr nz, .chkBattleScene
	call LoadCaveOverlaySprites
	jr .overlayDone
.chkBattleScene:
	cp SCENE_BATTLE
	jr nz, .overlayDone
	call LoadWorldBattleOverlays
.overlayDone:
	call LoadXpPopupDigits
	call InitLevel
	call InitHudWindow
	call SpawnRoomActors

	ld a, [wCamX]
	ldh [rSCX], a
	ld a, [wSceneKind]
	and a ; SCENE_PALACE1 == 0
	ld a, $F8 ; -8px: reveal bottom 8px of row 0 (palace ceiling) below 16px HUD
	jr z, .initScyOk
	xor a
.initScyOk:
	ldh [rSCY], a

	call BeginFrameOam
	call RenderElevator
	call RenderPlayer
	call RenderActors
	call RenderBossHealthBar
	call FinishFrameOam
	call hOamDma

	ld a, LCDC_ON | LCDC_WIN_ON | LCDC_WIN_9C00 | LCDC_BG_9800 | LCDC_BLOCK21 | LCDC_OBJ_16 | LCDC_OBJ_OFF | LCDC_BG_ON
	ldh [rLCDC], a
	xor a
	ldh [rIF], a
	ei
	ret

; Computes HL = clamp(DE - 72, 0, wRoomCamMaxX). Preserves DE, B.
ComputeCamXCenteredOnDE:
	push de
	ld hl, -72
	add hl, de
	bit 7, h
	jr z, .chkMaxCam
	ld hl, 0
	jr .gotCam
.chkMaxCam:
	ld a, [wRoomCamMaxX + 1]
	cp h
	jr c, .clampCam
	jr nz, .gotCam
	ld a, [wRoomCamMaxX]
	cp l
	jr nc, .gotCam
.clampCam:
	ld a, [wRoomCamMaxX]
	ld l, a
	ld a, [wRoomCamMaxX + 1]
	ld h, a
.gotCam:
	pop de
	ret

; Returns B = spawn floor Y based on wSceneKind / wCurrentTown (preserves DE)
ComputeSpawnYFromScene:
	ld a, [wSceneKind]
	cp SCENE_CASTLE
	jr z, .y128
	cp SCENE_TOWN
	jr z, .y128
.notTownSpawn:
	jr FindFloorYAtPixelDE
.y128:
	ld b, 128
	ret

; Scans active column at X=DE from r=1..8 for first (PASSABLE -> SOLID/PLATFORM) transition.
; Returns B = Y (16..128), fallback 112. Preserves DE.
FindFloorYAtPixelDE::
	push bc
	push hl
	ld b, 0
	ld c, 0 ; prev row passable flag (0=unknown/solid, 1=passable)
.rowScan:
	push bc
	push de
	call GetCollisionAtPixel
	pop de
	pop bc
	cp COLL_PASSABLE
	jr z, .isPass
	cp COLL_SOLID
	jr z, .chkStand
	cp COLL_PLATFORM
	jr z, .chkStand
	ld c, 0
	jr .nextRow
.chkStand:
	ld a, c
	and a
	jr z, .notStand
	; B is walkable surface row Y!
	ld a, b
	pop hl
	pop bc
	ld b, a
	ret
.isPass:
	ld c, 1
	jr .nextRow
.notStand:
	ld c, 0
.nextRow:
	ld a, b
	add 16
	ld b, a
	cp 144
	jr c, .rowScan
	pop hl
	pop bc
	ld b, 112
	ret

; Scans wRoomBuffer for MT_ELEVATOR; honors wTargetElevScr (0..3) first, then falls back
; Returns DE = pixel X, B = pixel Y (row * 16)
FindElevatorColInRoom:
	ld a, [wTargetElevScr]
	cp 4
	jr nc, .fullScan
	add a, a
	add a, a
	add a, a
	add a, a ; scr * 16
	ld c, a
	add a, 16
	ld d, a ; end col
	call .scanRange
	ret c
.fullScan:
	ld c, 0
	ld d, ROOM_WIDTH_META
	call .scanRange
	ret c
	ld de, LINK_ELEV_X
	ld b, LINK_ELEV_Y_HALL
	ret
.scanRange:
.colLoop:
	push de
	ld l, c
	ld h, 0
	ld e, l
	ld d, h
	add hl, hl
	add hl, hl
	add hl, hl
	add hl, de ; *9
	ld de, wRoomBuffer
	add hl, de
	ld de, 6
	add hl, de
	ld a, [hli]
	cp MT_ELEVATOR
	jr z, .foundR6
	ld a, [hl]
	cp MT_ELEVATOR
	jr z, .foundR7
	pop de
	inc c
	ld a, c
	cp d
	jr c, .colLoop
	and a
	ret
.foundR6:
	pop de
	ld b, 96
	jr .calcX
.foundR7:
	pop de
	ld b, 112
.calcX:
	ld l, c
	ld h, 0
	add hl, hl
	add hl, hl
	add hl, hl
	add hl, hl ; *16
	ld d, h
	ld e, l
	scf
	ret

; Updates (wOwWorld, wOwX, wOwY) when exiting through a passage cave or Saria Town
ApplyOverworldExitWarp:
	ld a, [wSceneKind]
	cp SCENE_CAVE
	jr z, .caveExit
	cp SCENE_BATTLE
	jr z, .caveExit
	ld b, a
	ld a, [wLastExitSide]
	and a
	ret z ; Exited left -> stay at entry Overworld tile
	ld a, b
	cp SCENE_TOWN
	ret nz
	ld a, [wCurrentTown]
	cp 2 ; Saria Town river crossing: return based on which side Link exited!
	ret nz
	ld a, [wLastExitSide]
	and a
	jr z, .sariaToN ; Exited left (A06 West) -> North Saria (8, 59)
	ld a, OW_SARIA_S_X
	ld [wOwX], a
	ld a, OW_SARIA_S_Y
	ld [wOwY], a
	ret
.sariaToN:
	ld a, OW_SARIA_N_X
	ld [wOwX], a
	ld a, OW_SARIA_N_Y
	ld [wOwY], a
	ret
.caveExit:
	ld a, [wCurCaveKind]
	bit 1, a ; bit 1 set = dead-end/treasure/bridge/random battle (no warp)
	ret nz
	rlca
	and 1 ; 0 if entered left (warp on right=1), 1 if entered right (warp on left=0)
	ld b, a
	ld a, [wLastExitSide]
	xor b
	ret z ; Exited back out entrance -> stay at entry Overworld tile
	ld a, [wCurCaveDstWorld]
	ld [wOwWorld], a
	ld a, [wCurCaveDstX]
	ld [wOwX], a
	ld a, [wCurCaveDstY]
	ld [wOwY], a
	ret

; StartThunderFlash: begin the Thunder spell's whole-screen flash (white every
; other 4 frames for 24 frames, then restore the room palette)
StartThunderFlash::
	ld a, [wThunderFlash]
	and a
	jr nz, .keepBase ; recast mid-flash: hPlayfieldBgp may be the flash colour
	ldh a, [hPlayfieldBgp]
	ld [wThunderBaseBgp], a
.keepBase:
	ld a, 24
	ld [wThunderFlash], a
	ret

UpdateThunderFlash:
	ld a, [wThunderFlash]
	and a
	ret z
	dec a
	ld [wThunderFlash], a
	ld b, a
	ld a, [wThunderBaseBgp]
	jr z, .set ; last frame: restore
	bit 2, b
	jr z, .set
	xor a ; all four shades white
.set:
	ldh [hPlayfieldBgp], a
	ret

HandleLinkDeathOrPit:
	xor a
	ld [wNeedsRespawn], a
	ld a, SFX_LINK_DIE
	call PlaySfx
	ld a, [wLives]
	dec a
	ld [wLives], a
	jr z, .gameOver
	; Restore full HP/MP & respawn cleanly in current room (or Entrance 0)
	call ApplyFullRestore
	ld a, [wSceneKind]
	cp SCENE_PALACE1
	jr nz, .respawnOW
	xor a
	ld [wNextRoom], a
	ld [wExitDir], a
	jp DoSideScrollTransition
.respawnOW:
	jp EnterOverworldFromState
.gameOver:
	jp OpenGameOverMenu

; =============================================================================
; Interrupt Handlers
; =============================================================================
VBlankHandler:
	push af
	ld a, 1
	ldh [hVBlankFlag], a

	call hOamDma

	; Top HUD & menu overlays always use default BG palette
	ld a, PAL_BG_DEFAULT
	ldh [rBGP], a

	; Set Window position & Split state
	ld a, [wWinTopY]
	ldh [rWY], a
	ld a, 7
	ldh [rWX], a

	ld a, [wHudSplitEnabled]
	and a
	jr z, .menuMode

	; HUD split active (top 16px = Window ON, OBJs OFF)
	ld a, LCDC_ON | LCDC_WIN_ON | LCDC_WIN_9C00 | LCDC_BG_9800 | LCDC_BLOCK21 | LCDC_OBJ_16 | LCDC_OBJ_OFF | LCDC_BG_ON
	ldh [rLCDC], a

	ld a, [wCamX]
	ldh [rSCX], a
	ld a, [wGameMode]
	cp MODE_DIALOG
	jr nz, .chkOwScy
	ld a, [wPrevGameMode]
.chkOwScy:
	cp MODE_OVERWORLD
	jr nz, .ssScy
	ld a, [wCamY]
	sub 16
	ldh [rSCY], a
	jr .doBlits
.ssScy:
	ld a, [wSceneKind]
	and a ; SCENE_PALACE1 == 0
	ld a, $F8 ; -8px: reveal bottom 8px of row 0 (palace ceiling) below 16px HUD
	jr z, .setSsScy
	xor a
.setSsScy:
	ldh [rSCY], a
	jr .doBlits

.menuMode:
	ld a, [wTitleBgActive]
	and a
	jr nz, .titleBgMode
	ld a, [wLivesOamActive]
	and a
	jr nz, .livesMode
	ld a, LCDC_ON | LCDC_WIN_ON | LCDC_WIN_9C00 | LCDC_BG_9800 | LCDC_BLOCK21 | LCDC_OBJ_16 | LCDC_OBJ_OFF | LCDC_BG_ON
	ldh [rLCDC], a
	xor a
	ldh [rSCX], a
	ldh [rSCY], a
	jr .doBlits

.livesMode:
	ld a, LCDC_ON | LCDC_WIN_ON | LCDC_WIN_9C00 | LCDC_BG_9800 | LCDC_BLOCK21 | LCDC_OBJ_16 | LCDC_OBJ_ON | LCDC_BG_ON
	ldh [rLCDC], a
	xor a
	ldh [rSCX], a
	ldh [rSCY], a
	jr .doBlits

.titleBgMode:
	ld a, LCDC_ON | LCDC_WIN_OFF | LCDC_WIN_9C00 | LCDC_BG_9800 | LCDC_BLOCK21 | LCDC_OBJ_16 | LCDC_OBJ_ON | LCDC_BG_ON
	ldh [rLCDC], a
	xor a
	ldh [rSCX], a
	ld a, [wTitleScrollY]
	ldh [rSCY], a

.doBlits:
	push bc
	push de
	push hl

	ld a, [wRowStreamPending]
	and a
	jr z, .canHudAndCol
	call FlushRowStreamVBlank
	jr .noPatchBlit
.canHudAndCol:
	ld a, [wHudSplitEnabled]
	and a
	jr z, .noHudBlit
	ld a, [wHudDirty]
	and a
	jr z, .noHudBlit
	call BlitHudToVram
.noHudBlit:
	ld a, [wColStreamPending]
	and a
	jr z, .noColBlit
	call FlushColumnStreamVBlank
	jr .noPatchBlit
.noColBlit:
	ld a, [wTilePatchPending]
	and a
	jr z, .noPatchBlit
	call FlushOwTilePatchVBlank
.noPatchBlit:
	ld a, [wMenuRedrawKind]
	and a
	jr z, .noMenuBlit
	call FlushMenuRedrawVBlank
.noMenuBlit:
	ld a, [wDialogQueueCnt]
	and a
	jr z, .noDlgBlit
	call FlushDialogQueueVBlank
.noDlgBlit:
	pop hl
	pop de
	pop bc
	pop af
	reti

; Fires at LY == 15, waits for HBlank before scanline 16: disables Window and enables OBJs cleanly!
StatHandler:
	push af
	ld a, [wHudSplitEnabled]
	and a
	jr z, .done
.waitHBlank:
	ldh a, [rSTAT]
	and STAT_MODE
	jr nz, .waitHBlank
	ld a, LCDC_ON | LCDC_WIN_OFF | LCDC_WIN_9C00 | LCDC_BG_9800 | LCDC_BLOCK21 | LCDC_OBJ_16 | LCDC_OBJ_ON | LCDC_BG_ON
	ldh [rLCDC], a
	ld a, [wGameMode]
	cp MODE_DIALOG
	jr nz, .usePlayBgp
	ld a, PAL_BG_DEFAULT
	jr .setPlayBgp
.usePlayBgp:
	ldh a, [hPlayfieldBgp]
.setPlayBgp:
	ldh [rBGP], a
.done:
	pop af
	reti

; =============================================================================
; Input & Memory Utilities
; =============================================================================
ReadJoypad:
	ld a, JOYP_GET_CTRL_PAD
	ldh [rJOYP], a
	ldh a, [rJOYP]
	ldh a, [rJOYP]
	cpl
	and $0F
	swap a
	ld b, a

	ld a, JOYP_GET_BUTTONS
	ldh [rJOYP], a
	ldh a, [rJOYP]
	ldh a, [rJOYP]
	ldh a, [rJOYP]
	cpl
	and $0F
	or b
	ld b, a

	ld a, JOYP_GET_NONE
	ldh [rJOYP], a

	ldh a, [hKeysHeld]
	xor b
	and b
	ldh [hKeysPressed], a
	ld a, b
	ldh [hKeysHeld], a
	ret

MemCopy::
	ld a, b
	or c
	ret z
.loop:
	ld a, [hli]
	ld [de], a
	inc de
	dec bc
	ld a, b
	or c
	jr nz, .loop
	ret

MemSet::
	ld d, a
	ld a, b
	or c
	ret z
.loop:
	ld a, d
	ld [hli], a
	dec bc
	ld a, b
	or c
	jr nz, .loop
	ret

OamDmaRoutine:
	ld a, HIGH(wShadowOAM)
	ldh [rDMA], a
	ld a, 40
.wait:
	dec a
	jr nz, .wait
	ret
OamDmaRoutineEnd:
