include "hardware.inc"
include "macros.inc"
include "constants.inc"
include "audio.inc"

; =============================================================================
; Title / File Select, Pause / Spells, Dialog, Level Up, Game Over (WRAM0)
; =============================================================================
SECTION "MenuVars", WRAM0
wGameMode::      db ; MODE_*
wPrevGameMode::  db ; Mode to return to when leaving Pause / Dialog / LevelUp
wMenuCursor::    db ; Active menu selection (0..3)
wDialogPtr::     dw ; Pointer in BANK_WORLD to null-terminated string
wDialogBoxX:     db ; Top-left BG tilemap col (0..31)
wDialogBoxY:     db ; Top-left BG tilemap row (0..31)
wDialogBoxW:     db ; Width in tiles (6..20)
wDialogBoxH:     db ; Height in tiles (3..7)
wDialogScrCol:   db ; Screen-relative tile col (0..19)
wDialogScrRow:   db ; Screen-relative tile row (0..17)
wDialogBackup:   ds 140 ; Saved TILEMAP0 tiles under dialog box (up to 20x7)
wDialogOamY:     ds 40  ; Saved wShadowOAM Y bytes during dialog
wDialogTextPtr:  dw     ; Current read pointer in BANK_WORLD
wDialogCurRow:   db     ; Current TILEMAP0 row (0..31)
wDialogCurCol:   db     ; Current TILEMAP0 col (0..31)
wDialogLineLen:  db     ; Characters printed on current line (0..18)
wDialogTypeTimer: db    ; Frame countdown until next character
wDialogDone:     db     ; 1 once null terminator reached
wDialogFast:     db     ; 1 when fast-forwarding remaining text
wDialogQueueCnt:: db    ; Pending VBlank dialog tile writes (0..8)
wDialogQueue::   ds 24  ; Queued (addrLo, addrHi, tile) entries
wMenuNeedsRedraw: db
wTitleBgActive:: db ; 1 = VBlank shows BG ($9800) + OBJs scrolled by wTitleScrollY
wTitlePhase:     db ; TITLE_PHASE_* (0=Logo, 1=Scroll, 2=HoldEnd, 3=FileSelect)
wTitleTimer:     dw ; 16-bit frame countdown for title hold / end hold
wTitleScrollY::  db ; Hardware rSCY for vanilla title & story crawl
wTitleScrollSub: db ; Sub-frame scroll divider (0..2)
wTitleStoryPtr::  dw ; Pointer into TitleStoryLines (BANK_GFX)
wTitleStoryDone: db ; 1 once $FF terminator reached
wTitlePostRows:  db ; Extra scroll rows after last line before hold
wTitleAnimTick:  db ; Frame tick for blink & star twinkle
wTitleSprGone:   db ; 1 once title art/sprites have scrolled off top
wMenuRedrawKind:: db ; 0=none, 1=FileSelect, 2=Pause, 3=LevelUp, 4=GameOver
wLivesOamActive:: db ; 1 during MODE_LIVES so VBlank keeps WIN_ON | OBJ_ON
wLivesTimer:      db ; Frame countdown for Lives Remaining screen

SECTION "MenuTrampolines", ROM0

OpenTitleScreen::
	ld hl, OpenTitleScreenBanked
	jr CallBankUiHL
UpdateTitleScreen::
	ld hl, UpdateTitleScreenBanked
	jr CallBankUiHL
OpenPauseMenu::
	ld hl, OpenPauseMenuBanked
	jr CallBankUiHL
UpdatePauseMenu::
	ld hl, UpdatePauseMenuBanked
	jr CallBankUiHL
OpenDialog::
	ld b, h
	ld c, l
	ldh a, [hCurRomBank]
	push af
	ld a, BANK_CODE_UI
	SetRomBank
	ld h, b
	ld l, c
	call OpenDialogBanked
	pop af
	SetRomBank
	ret
UpdateDialog::
	ld hl, UpdateDialogBanked
	jr CallBankUiHL
OpenLevelUpModal::
	ld hl, OpenLevelUpModalBanked
	jr CallBankUiHL
UpdateLevelUpModal::
	ld hl, UpdateLevelUpModalBanked
	jr CallBankUiHL
OpenGameOverMenu::
	ld hl, OpenGameOverMenuBanked
	jr CallBankUiHL
UpdateGameOverMenu::
	ld hl, UpdateGameOverMenuBanked
	jr CallBankUiHL
FlushMenuRedrawVBlank::
	ld hl, FlushMenuRedrawVBlankBanked
	jr CallBankUiHL
OpenLivesScreen::
	ld hl, OpenLivesScreenBanked
	jr CallBankUiHL
UpdateLivesScreen::
	ld hl, UpdateLivesScreenBanked
	jr CallBankUiHL
OpenEndingSequence::
	ld hl, OpenEndingSequenceBanked
	jr CallBankUiHL
UpdateEndingSequence::
	ld hl, UpdateEndingSequenceBanked
CallBankUiHL:
	ldh a, [hCurRomBank]
	push af
	ld a, BANK_CODE_UI
	SetRomBank
	call .callHL
	ld b, a
	pop af
	SetRomBank
	ld a, b
	ret
.callHL:
	jp hl

; Flushes queued dialog typewriter characters to TILEMAP0 during VBlank
FlushDialogQueueVBlank::
	ld a, [wDialogQueueCnt]
	and a
	ret z
	ld b, a
	xor a
	ld [wDialogQueueCnt], a
	ld de, wDialogQueue
.loop:
	ld a, [de]
	inc de
	ld l, a
	ld a, [de]
	inc de
	ld h, a
	ld a, [de]
	inc de
	ld [hl], a
	dec b
	jr nz, .loop
	ret

SECTION "MenuCode", ROMX, BANK[BANK_CODE_UI]

; -----------------------------------------------------------------------------
; OpenTitleScreenBanked: Initializes Vanilla Zelda II Title Screen onto TILEMAP0 ($9800)
; Requires LCD OFF!
; -----------------------------------------------------------------------------
OpenTitleScreenBanked:
	ld a, MODE_TITLE
	ld [wGameMode], a
	xor a
	ld [wMenuCursor], a
	ld [wHudSplitEnabled], a
	ld [wWinTopY], a
	ld [wDialogFlags], a
	ld [wTitleScrollY], a
	ld [wTitleScrollSub], a
	ld [wTitleStoryDone], a
	ld [wTitleAnimTick], a
	ld [wTitleSprGone], a
	ld [wRowStreamPending], a
	ld [wColStreamPending], a
	ld [wMenuRedrawKind], a
	ld [wLivesOamActive], a

	ld a, 1
	ld [wTitleBgActive], a
	ld a, TITLE_PHASE_LOGO
	ld [wTitlePhase], a
	ld a, 10
	ld [wTitlePostRows], a
	ld a, LOW(600)
	ld [wTitleTimer], a
	ld a, HIGH(600)
	ld [wTitleTimer + 1], a

	ld a, PAL_OBJ0_DEFAULT
	ldh [rOBP0], a
	ld a, PAL_OBJ1_TITLE
	ldh [rOBP1], a

	; Load Title BG tileset (3) into $9000..$97FF and Title Sword sprites ($88C0)
	ld a, 3
	call EnsureSceneBgTiles
	call LoadTitleSwordSprites

	; Clear entire 32x32 BG tilemap ($9800..$9BFF) to TILE_SPACE ($A0, solid black)
	ld hl, TILEMAP0
	ld bc, TILEMAP_AREA
	ld a, TILE_SPACE
	call MemSet

	; Copy 20x16 TitleScreenTilemap from BANK_GFX to TILEMAP0 rows 0..15
	ld hl, CopyTitleTilemapBankGfx
	call CallBankGfxHL

	; Row 16: "PUSH START", Row 17: "@1987 NINTENDO"
	ld hl, StrTitlePushStart
	ld de, TILEMAP0 + 16 * 32 + 5
	call DrawWinTextAt
	ld hl, StrTitleCopyright
	ld de, TILEMAP0 + 17 * 32 + 3
	call DrawWinTextAt

	call RenderTitleSprites
	ret

; Turns LCD off safely in VBlank, resets to Vanilla Title Screen, turns LCD back on
RestartTitleScreen:
	di
.waitVB:
	ldh a, [rLY]
	cp LY_VBLANK
	jr c, .waitVB
	xor a
	ldh [rLCDC], a

	call OpenTitleScreen
	call hOamDma
	ld a, MUSIC_TITLE
	call PlayMusic
	xor a
	ldh [rSCX], a
	ldh [rSCY], a

	ld a, LCDC_ON | LCDC_WIN_OFF | LCDC_WIN_9C00 | LCDC_BG_9800 | LCDC_BLOCK21 | LCDC_OBJ_16 | LCDC_OBJ_ON | LCDC_BG_ON
	ldh [rLCDC], a
	xor a
	ldh [rIF], a
	ei
	ret

; -----------------------------------------------------------------------------
; OpenFileSelect: Transitions from Vanilla Title/Scroll to 3-Slot Save Select
; -----------------------------------------------------------------------------
OpenFileSelect:
	xor a
	call PlayMusic
	xor a
	ld [wTitleBgActive], a
	ld [wLivesOamActive], a
	ld [wTitleScrollY], a
	ld [wRowStreamPending], a
	ld [wColStreamPending], a
	ld [wMenuRedrawKind], a
	ld [wMenuCursor], a
	ld a, TITLE_PHASE_FILESELECT
	ld [wTitlePhase], a

	di
.waitVB:
	ldh a, [rLY]
	cp LY_VBLANK
	jr c, .waitVB
	xor a
	ldh [rLCDC], a

	ld a, PAL_OBJ0_LIVES
	ldh [rOBP0], a
	ld a, PAL_OBJ1_DEFAULT
	ldh [rOBP1], a

	call BeginFrameOam
	call FinishFrameOam
	call hOamDma

	call ClearWindowTilemap
	; Outer frame 20x18
	ld b, 0
	ld c, 0
	ld d, 20
	ld e, 18
	call DrawWindowBox

	; Draw Triforce emblems flanking ZELDA II title banner
	ld a, TILE_TRIFORCE
	ld [TILEMAP1 + 2 * 32 + 4], a
	ld [TILEMAP1 + 2 * 32 + 15], a

	ld hl, StrTitleBanner
	ld de, TILEMAP1 + 2 * 32 + 6
	call DrawWinTextAt
	ld hl, StrTitleSub
	ld de, TILEMAP1 + 3 * 32 + 2
	call DrawWinTextAt

	call RefreshSaveSlotRows

	ld hl, StrTitleControls
	ld de, TILEMAP1 + 13 * 32 + 3
	call DrawWinTextAt
	ld hl, StrTitleSelectHint
	ld de, TILEMAP1 + 15 * 32 + 3
	call DrawWinTextAt

	xor a
	ldh [rSCX], a
	ldh [rSCY], a
	ld a, LCDC_ON | LCDC_WIN_ON | LCDC_WIN_9C00 | LCDC_BG_9800 | LCDC_BLOCK21 | LCDC_OBJ_16 | LCDC_OBJ_OFF | LCDC_BG_ON
	ldh [rLCDC], a
	xor a
	ldh [rIF], a
	ei
	ret

; -----------------------------------------------------------------------------
; RenderTitleSprites: Draws Master Sword & twinkling stars/waterfall sparkles
; -----------------------------------------------------------------------------
RenderTitleSprites:
	call BeginFrameOam
	ld a, [wTitleSprGone]
	and a
	jp nz, FinishFrameOam

	; Master Sword (4 rows of 8x16 pairs at screen X=72,80 -> OAM X=80,88)
	ld hl, TitleSwordSpec
	ld c, 4
.swordLp:
	push bc
	ld a, [hli] ; base OAM Y
	ld b, a
	ld a, [wTitleScrollY]
	ld e, a
	ld a, b
	sub e
	jr c, .skipRow
	jr z, .skipRow
	cp 160
	jr nc, .skipRow
	ld d, a ; D = OAM Y

	ld a, [hli] ; Left tile
	ld b, 80    ; OAM X left
	ld e, OAM_PAL1
	push hl
	call PushOamSprite
	pop hl

	ld a, [hli] ; Right tile
	ld b, 88    ; OAM X right
	ld e, OAM_PAL1
	push hl
	call PushOamSprite
	pop hl
	jr .nextRow
.skipRow:
	inc hl
	inc hl
.nextRow:
	pop bc
	dec c
	jr nz, .swordLp

	; Twinkling Stars & Waterfall Sparkles (8 entries: baseOamY, baseOamX, phase)
	ld hl, TitleStarSpec
	ld c, 8
.starLp:
	push bc
	ld a, [hli] ; base OAM Y
	ld b, a
	ld a, [wTitleScrollY]
	ld e, a
	ld a, b
	sub e
	jr c, .skipStar2
	jr z, .skipStar2
	cp 160
	jr nc, .skipStar2
	ld d, a ; D = OAM Y

	ld a, [hli] ; OAM X
	ld b, a
	ld a, [hli] ; phase offset
	ld e, a
	ld a, [wTitleAnimTick]
	rrca
	rrca
	rrca
	and $07
	add a, e
	and $07
	cp 3
	jr nc, .nextStar
	cp 1
	ld a, SPR_TITLE_STAR_A
	jr nz, .drawStar
	ld a, SPR_TITLE_STAR_B
.drawStar:
	ld e, OAM_PAL1
	push hl
	call PushOamSprite
	pop hl
	jr .nextStar
.skipStar2:
	inc hl
	inc hl
.nextStar:
	pop bc
	dec c
	jr nz, .starLp

	jp FinishFrameOam

TitleSwordSpec:
	db 80,  SPR_TITLE_HILT_L,  SPR_TITLE_HILT_R
	db 96,  SPR_TITLE_GUARD_L, SPR_TITLE_GUARD_R
	db 112, SPR_TITLE_BLADE_L, SPR_TITLE_BLADE_R
	db 128, SPR_TITLE_BLADE_L, SPR_TITLE_BLADE_R

TitleStarSpec:
	db 22,  24,  0 ; Top-left sky
	db 24,  148, 3 ; Top-right sky
	db 30,  14,  5 ; Upper-left sky
	db 48,  152, 2 ; Mid-right sky
	db 84,  28,  6 ; Left above forest
	db 84,  142, 1 ; Right above forest
	db 104, 22,  4 ; Waterfall sparkle 1
	db 122, 30,  7 ; Waterfall sparkle 2

RefreshSaveSlotRows:
	xor a
.slotLoop:
	push af
	; Row = 6 + slot*2, col = 3 -> VRAM = TILEMAP1 + (6+slot*2)*32 + 3
	add a, a
	add a, 6
	ld l, a
	ld h, 0
	add hl, hl
	add hl, hl
	add hl, hl
	add hl, hl
	add hl, hl
	ld bc, TILEMAP1 + 3
	add hl, bc
	pop af
	push af

	; Draw cursor '>' or ' '
	ld b, a
	ld a, [wMenuCursor]
	cp b
	ld a, TILE_SPACE
	jr nz, .noCur
	ld a, TILE_CURSOR
.noCur:
	ld [hli], a
	ld a, TILE_SPACE
	ld [hli], a

	; Peek SRAM slot B
	ld a, b
	push hl
	call PeekSramSlot ; CY=1 empty, B=AtkLvl
	pop hl
	jr c, .emptySlot

	; "SLOT N ATK X"
	push bc
	ld d, h
	ld e, l
	ld hl, StrSlotPrefix
	call DrawWinTextAt
	pop bc
	pop af
	push af
	add a, TILE_DIGIT0 + 1
	ld [de], a
	inc de
	ld a, TILE_SPACE
	ld [de], a
	inc de
	ld a, TILE_LETTER_A
	ld [de], a
	inc de
	ld a, TILE_LETTER_A + ('T' - 'A')
	ld [de], a
	inc de
	ld a, TILE_LETTER_A + ('K' - 'A')
	ld [de], a
	inc de
	ld a, b
	add a, TILE_DIGIT0
	ld [de], a
	jr .nextSlot

.emptySlot:
	ld d, h
	ld e, l
	ld hl, StrNewQuest
	call DrawWinTextAt
	pop af
	push af
	add a, TILE_DIGIT0 + 1
	ld [de], a

.nextSlot:
	pop af
	inc a
	cp 3
	jr c, .slotLoop
	ret

; UpdateTitleScreen: Returns A = 1 if starting game into MODE_OVERWORLD, 0 otherwise
UpdateTitleScreenBanked:
	ld hl, wTitleAnimTick
	inc [hl]

	ld a, [wTitlePhase]
	cp TITLE_PHASE_FILESELECT
	jp z, TitleFileSelect

	; Any START or A during Title Graphic / Story Crawl opens File Select!
	ldh a, [hKeysPressed]
	and PAD_START | PAD_A
	jr z, .runAttract
	ld a, SFX_CONFIRM
	call PlaySfx
	call OpenFileSelect
	xor a
	ret

.runAttract:
	ld a, [wTitlePhase]
	and a
	jr z, .phaseLogo
	cp TITLE_PHASE_SCROLL
	jr z, .phaseScroll

	; TITLE_PHASE_HOLD_END: wait for timer then restart Title Graphic
	call DecTitleTimer
	jr nz, .retZero
	call RestartTitleScreen
	xor a
	ret

.phaseLogo:
	; Blink "PUSH START" every 32 frames on row 16
	ld a, [wTitleAnimTick]
	and 31
	jr nz, .noBlink
	call QueueTitleBlinkRow
.noBlink:
	call RenderTitleSprites
	call DecTitleTimer
	jr nz, .retZero
	; Switch to Story Crawl
	ld a, TITLE_PHASE_SCROLL
	ld [wTitlePhase], a
	xor a
	ld [wTitleScrollSub], a
	ld [wTitleStoryDone], a
	ld a, LOW(TitleStoryLines)
	ld [wTitleStoryPtr], a
	ld a, HIGH(TitleStoryLines)
	ld [wTitleStoryPtr + 1], a
	jr .retZero

.phaseScroll:
	ld a, [wTitleScrollSub]
	inc a
	cp 3
	jr c, .saveSub
	xor a
	ld [wTitleScrollSub], a

	ld a, [wTitleScrollY]
	inc a
	ld [wTitleScrollY], a
	cp 136
	jr c, .chkRowBoundary
	ld a, 1
	ld [wTitleSprGone], a
	ld a, [wTitleScrollY]
.chkRowBoundary:
	and 7
	call z, QueueNextTitleStoryRow
	jr .drawScrollSpr
.saveSub:
	ld [wTitleScrollSub], a
.drawScrollSpr:
	call RenderTitleSprites
.retZero:
	xor a
	ret

; Decrements 16-bit wTitleTimer; returns Z=1 when it reaches 0
DecTitleTimer:
	ld a, [wTitleTimer]
	ld l, a
	ld a, [wTitleTimer + 1]
	ld h, a
	dec hl
	ld a, l
	ld [wTitleTimer], a
	ld a, h
	ld [wTitleTimer + 1], a
	or l
	ret

; Queues row 16 ("PUSH START" or blank) into wRowStreamBuf for VBlank blit
QueueTitleBlinkRow:
	ld hl, TILEMAP0 + 16 * 32
	ld a, l
	ld [wRowStreamAddr], a
	ld a, h
	ld [wRowStreamAddr + 1], a
	xor a
	ld [wRowStreamCol], a

	ld hl, wRowStreamBuf
	ld a, TILE_SPACE
	ld bc, 22
	call MemSet

	ld a, [wTitleAnimTick]
	and 32
	jr nz, .sendBlink

	ld hl, StrTitlePushStart
	ld de, wRowStreamBuf + 5
.copyBlink:
	ld a, [hli]
	and a
	jr z, .sendBlink
	call AsciiToUiTile
	ld [de], a
	inc de
	jr .copyBlink
.sendBlink:
	ld a, 1
	ld [wRowStreamPending], a
	ret

; Queues next story line from TitleStoryLines (BANK_GFX) into newly entering row
QueueNextTitleStoryRow:
	; Target row = ((wTitleScrollY >> 3) + 18) & 31
	ld a, [wTitleScrollY]
	rrca
	rrca
	rrca
	and $1F
	add a, 18
	and $1F
	ld l, a
	ld h, 0
	add hl, hl
	add hl, hl
	add hl, hl
	add hl, hl
	add hl, hl
	ld bc, TILEMAP0
	add hl, bc
	ld a, l
	ld [wRowStreamAddr], a
	ld a, h
	ld [wRowStreamAddr + 1], a
	xor a
	ld [wRowStreamCol], a

	; Clear 22-byte row buffer to TILE_SPACE
	ld hl, wRowStreamBuf
	ld a, TILE_SPACE
	ld bc, 22
	call MemSet

	ld a, [wTitleStoryDone]
	and a
	jr nz, .postPad

	ld hl, ReadNextTitleStoryRowBankGfx
	call CallBankGfxHL
	ld a, b
	and a
	jr z, .endOfStory
	ld a, 1
	ld [wRowStreamPending], a
	ret

.endOfStory:
	ld a, 1
	ld [wTitleStoryDone], a

.postPad:
	ld a, 1
	ld [wRowStreamPending], a
	ld a, [wTitlePostRows]
	dec a
	ld [wTitlePostRows], a
	ret nz

	ld a, TITLE_PHASE_HOLD_END
	ld [wTitlePhase], a
	ld a, LOW(180)
	ld [wTitleTimer], a
	ld a, HIGH(180)
	ld [wTitleTimer + 1], a
	ret

TitleFileSelect:
	ldh a, [hKeysPressed]
	bit B_PAD_B, a
	jr nz, .backToTitle
	bit B_PAD_UP, a
	jr nz, .up
	bit B_PAD_DOWN, a
	jr nz, .down
	bit B_PAD_SELECT, a
	jr nz, .erase
	bit B_PAD_START, a
	jr nz, .confirm
	bit B_PAD_A, a
	jr nz, .confirm
	xor a
	ret

.backToTitle:
	ld a, SFX_CLINK
	call PlaySfx
	call RestartTitleScreen
	xor a
	ret

.up:
	ld a, [wMenuCursor]
	and a
	jr z, .doneMove
	dec a
	ld [wMenuCursor], a
	jr .redrawSlots
.down:
	ld a, [wMenuCursor]
	cp 2
	jr nc, .doneMove
	inc a
	ld [wMenuCursor], a
.redrawSlots:
	ld a, SFX_CURSOR
	call PlaySfx
	ld a, 1
	ld [wMenuRedrawKind], a
.doneMove:
	xor a
	ret

.erase:
	ld a, [wMenuCursor]
	call EraseSramSlot
	ld a, SFX_HIT
	call PlaySfx
	ld a, 5
	ld [wMenuRedrawKind], a
	xor a
	ret

.confirm:
	ld a, [wMenuCursor]
	call LoadFromSram
	jr nc, .loaded
	call InitNewSaveSlot
	call SaveToSram
.loaded:
	ld a, SFX_CONFIRM
	call PlaySfx
	ld a, 1
	ret

; -----------------------------------------------------------------------------
; OpenPauseMenu: Full Window overlay ($9C00) for Spells, Stats, & SRAM Save
; Preserves gameplay VRAM ($9800) untouched!
; -----------------------------------------------------------------------------
OpenPauseMenuBanked:
	ld a, [wGameMode]
	ld [wPrevGameMode], a
	ld a, MODE_PAUSE
	ld [wGameMode], a
	xor a
	ld [wMenuCursor], a
	ld [wHudSplitEnabled], a
	ld [wWinTopY], a

	di
.waitVB:
	ldh a, [rLY]
	cp LY_VBLANK
	jr c, .waitVB
	xor a
	ldh [rLCDC], a

	call ClearWindowTilemap
	ld b, 0
	ld c, 0
	ld d, 20
	ld e, 18
	call DrawWindowBox

	ld hl, StrPauseHeader
	ld de, TILEMAP1 + 1 * 32 + 4
	call DrawWinTextAt

	call DrawPauseItems

	ld a, LCDC_ON | LCDC_WIN_ON | LCDC_WIN_9C00 | LCDC_BG_9800 | LCDC_BLOCK21 | LCDC_OBJ_16 | LCDC_OBJ_OFF | LCDC_BG_ON
	ldh [rLCDC], a
	xor a
	ldh [rIF], a
	ei
	ld a, SFX_PAUSE
	jp PlaySfx

DrawPauseItems:
	; Rows: 4..11 = 8 Spells, 12 = SAVE QUEST, 14 = STATUS
	ld b, 1 << SPELL_BIT_SHIELD
	ld hl, StrSpellShield
	ld de, TILEMAP1 + 4 * 32 + 4
	call DrawSpellIfUnlocked

	ld b, 1 << SPELL_BIT_JUMP
	ld hl, StrSpellJump
	ld de, TILEMAP1 + 5 * 32 + 4
	call DrawSpellIfUnlocked

	ld b, 1 << SPELL_BIT_LIFE
	ld hl, StrSpellLife
	ld de, TILEMAP1 + 6 * 32 + 4
	call DrawSpellIfUnlocked

	ld b, 1 << SPELL_BIT_FAIRY
	ld hl, StrSpellFairy
	ld de, TILEMAP1 + 7 * 32 + 4
	call DrawSpellIfUnlocked

	ld b, 1 << SPELL_BIT_FIRE
	ld hl, StrSpellFire
	ld de, TILEMAP1 + 8 * 32 + 4
	call DrawSpellIfUnlocked

	ld b, 1 << SPELL_BIT_REFLECT
	ld hl, StrSpellReflect
	ld de, TILEMAP1 + 9 * 32 + 4
	call DrawSpellIfUnlocked

	ld b, 1 << SPELL_BIT_SPELL
	ld hl, StrSpellSpell
	ld de, TILEMAP1 + 10 * 32 + 4
	call DrawSpellIfUnlocked

	ld b, 1 << SPELL_BIT_THUNDER
	ld hl, StrSpellThunder
	ld de, TILEMAP1 + 11 * 32 + 4
	call DrawSpellIfUnlocked

	ld hl, StrSaveGame
	ld de, TILEMAP1 + 12 * 32 + 4
	call DrawWinTextAt

	; Show Candle / Hammer / Palace Clear status on row 14
	ld hl, StrStatusLine
	ld de, TILEMAP1 + 14 * 32 + 2
	call DrawWinTextAt
	ld a, [wHasCandle]
	add a, TILE_DIGIT0
	ld [TILEMAP1 + 14 * 32 + 6], a
	ld a, [wHasHammer]
	add a, TILE_DIGIT0
	ld [TILEMAP1 + 14 * 32 + 12], a
	ld a, [wPalace1Clear]
	add a, TILE_DIGIT0
	ld [TILEMAP1 + 14 * 32 + 17], a

	; Update cursor arrows on col 2 for rows 4..12
DrawPauseCursor:
	ld hl, TILEMAP1 + 4 * 32 + 2
	ld c, 9
	ld de, 32
	jp DrawVerticalCursorStepDE

DrawSpellIfUnlocked:
	ld a, [wSpellsUnlocked]
	and b
	ret z
	jp DrawWinTextAt

UpdatePauseMenuBanked:
	ldh a, [hKeysPressed]
	bit B_PAD_START, a
	jp nz, .close
	bit B_PAD_B, a
	jp nz, .close
	bit B_PAD_UP, a
	jr nz, .up
	bit B_PAD_DOWN, a
	jr nz, .down
	bit B_PAD_A, a
	jr nz, .select
	ret

.up:
	ld a, [wMenuCursor]
	and a
	ret z
	dec a
	ld [wMenuCursor], a
	ld a, SFX_CURSOR
	call PlaySfx
	ld a, 2
	ld [wMenuRedrawKind], a
	ret

.down:
	ld a, [wMenuCursor]
	cp 8
	ret nc
	inc a
	ld [wMenuCursor], a
	ld a, SFX_CURSOR
	call PlaySfx
	ld a, 2
	ld [wMenuRedrawKind], a
	ret

.select:
	ld a, [wMenuCursor]
	cp 8
	jp z, .doSave
	; Disallow casting sideview spells on the Overworld
	ld b, a
	ld a, [wPrevGameMode]
	cp MODE_OVERWORLD
	jp z, .cantCast
	ld a, b
	; Try cast spell A (0..3)
	push af
	call BitMaskA_Menu
	ld b, a
	ld a, [wSpellsUnlocked]
	and b
	pop bc ; B = spell index
	jp z, .cantCast

	; Read cost from SpellCostMatrix (BANK_WORLD)
	push bc
	call GetSpellCostROM0 ; C = MP cost
	pop af ; A = spell index

	ld b, a ; B = spell index
	ld a, [wMp]
	cp c
	jp c, .cantCast
	sub c
	ld [wMp], a
	ld a, 1
	ld [wHudDirty], a

	ld a, b
	and a
	jr z, .castShield
	cp 1
	jr z, .castJump
	cp 2
	jr z, .castLife
	cp 3
	jr z, .castFairy
	cp 4
	jr z, .castFire
	cp 5
	jr z, .castReflect
	cp 6
	jr z, .castSpell
	; The target handler breaks the shield only during the active fight.
	call CastThunderDamage
	call StartThunderFlash
	ld a, SFX_EXPLODE
	call PlaySfx
	jr .castOk
.castFairy:
	ld a, [wActiveBuffs]
	set BUFF_FAIRY, a
	ld [wActiveBuffs], a
	jr .castOk
.castFire:
	ld a, [wActiveBuffs]
	set BUFF_FIRE, a
	ld [wActiveBuffs], a
	jr .castOk
.castReflect:
	ld a, [wActiveBuffs]
	set BUFF_REFLECT, a
	ld [wActiveBuffs], a
	jr .castOk
.castSpell:
	call CastSpellTransformBots
	jr .castOk
.castShield:
	ld a, [wActiveBuffs]
	set BUFF_SHIELD, a
	ld [wActiveBuffs], a
	jr .castOk
.castJump:
	ld a, [wActiveBuffs]
	set BUFF_JUMP, a
	ld [wActiveBuffs], a
	jr .castOk
.castLife:
	ld a, [wHp]
	add a, 48
	ld b, a
	ld a, [wMaxHp]
	cp b
	jr nc, .hpOk
	ld b, a
.hpOk:
	ld a, b
	ld [wHp], a
.castOk:
	ld a, SFX_SPELL
	call PlaySfx
	jr .close

.cantCast:
	ld a, SFX_CLINK
	jp PlaySfx

.doSave:
	call SaveToSram
	ld a, SFX_CONFIRM
	call PlaySfx
	jr .close

.close:
	ld a, [wMusicTrack]
	cp MUSIC_TRIFORCE
	jr nz, .closeMenu
	ld a, MUSIC_TOWN
	call PlayMusic
.closeMenu:
	call CloseMenuOverlayToPrev
	ret

BitMaskA_Menu:
	ld b, a
	ld a, 1
	inc b
.lp:
	dec b
	ret z
	add a, a
	jr .lp

CloseMenuOverlayToPrev::
	di
.waitVB:
	ldh a, [rLY]
	cp LY_VBLANK
	jr c, .waitVB
	xor a
	ldh [rLCDC], a

	call ClearWindowTilemap
	ld a, 1
	ld [wHudSplitEnabled], a
	ld [wHudDirty], a
	xor a
	ld [wWinTopY], a
	call RebuildHudBuffer
	call BlitHudToVram

	ld a, [wPrevGameMode]
	ld [wGameMode], a
	ld a, LCDC_ON | LCDC_WIN_ON | LCDC_WIN_9C00 | LCDC_BG_9800 | LCDC_BLOCK21 | LCDC_OBJ_16 | LCDC_OBJ_OFF | LCDC_BG_ON
	ldh [rLCDC], a
	xor a
	ldh [rIF], a
	ei
	ret

; -----------------------------------------------------------------------------
; OpenDialog: Displays centered head-level BG dialogue box from BANK_WORLD HL
; Keeps HUD split, camera scroll, and non-overlapping sprites visible!
; -----------------------------------------------------------------------------
OpenDialogBanked:
	ld a, l
	ld [wDialogPtr], a
	ld a, h
	ld [wDialogPtr + 1], a
	ld a, [wGameMode]
	ld [wPrevGameMode], a
	ld a, MODE_DIALOG
	ld [wGameMode], a
	ld a, 1
	ld [wHudSplitEnabled], a
	xor a
	ld [wWinTopY], a

	di
.waitVB:
	ldh a, [rLY]
	cp LY_VBLANK
	jr c, .waitVB
	xor a
	ldh [rLCDC], a

	call RebuildHudBuffer
	call BlitHudToVram

	ld hl, DialogOpenBank3
	call CallBankWorldHL

	jr FinishDialogHardwareSync

CloseDialog:
	di
.waitVB:
	ldh a, [rLY]
	cp LY_VBLANK
	jr c, .waitVB
	xor a
	ldh [rLCDC], a

	ld hl, DialogCloseBank3
	call CallBankWorldHL

	ld a, [wPrevGameMode]
	ld [wGameMode], a

FinishDialogHardwareSync:
	ld a, [wCamX]
	ldh [rSCX], a
	ld a, [wPrevGameMode]
	cp MODE_OVERWORLD
	jr nz, .ssScy
	ld a, [wCamY]
	sub 16
	jr .setScy
.ssScy:
	xor a
.setScy:
	ldh [rSCY], a
	xor a
	ldh [rWY], a
	ld a, 7
	ldh [rWX], a
	ld a, PAL_BG_DEFAULT
	ldh [rBGP], a
	ld a, LCDC_ON | LCDC_WIN_ON | LCDC_WIN_9C00 | LCDC_BG_9800 | LCDC_BLOCK21 | LCDC_OBJ_16 | LCDC_OBJ_OFF | LCDC_BG_ON
	ldh [rLCDC], a
	xor a
	ldh [rIF], a
	ei
	ret

def DIALOG_CHAR_DELAY equ 4

UpdateDialogBanked:
	ld a, [wDialogDone]
	and a
	jr nz, .waitClose

	; Fast-forward remaining text if player presses A/B/Start mid-stream
	ldh a, [hKeysPressed]
	and PAD_A | PAD_B | PAD_START
	jr z, .chkFast
	ld a, 1
	ld [wDialogFast], a
	xor a
	ld [wDialogTypeTimer], a
.chkFast:
	ld a, [wDialogFast]
	and a
	jr nz, .fastStep

	ld a, [wDialogTypeTimer]
	and a
	jr z, .singleStep
	dec a
	ld [wDialogTypeTimer], a
	ret
.singleStep:
	ld hl, DialogStepBank3
	call CallBankWorldHL
	ld a, b
	and a
	ret z
	ld a, DIALOG_CHAR_DELAY - 1
	ld [wDialogTypeTimer], a
	ld a, b
	cp 2 ; Play blip on non-space characters
	ret nz
	ld a, SFX_TEXT_BLIP
	jp PlaySfx

.fastStep:
	ld c, 8
.fastLoop:
	push bc
	ld hl, DialogStepBank3
	call CallBankWorldHL
	ld a, b
	pop bc
	and a
	ret z
	dec c
	jr nz, .fastLoop
	ret

.waitClose:
	ldh a, [hKeysPressed]
	and PAD_A | PAD_B | PAD_START
	ret z

	ld a, [wDialogFlags]
	cp 1
	jr z, .crystalVictory
	cp 2
	jr z, .spellLearned
	xor a
	ld [wDialogFlags], a
	ld a, [wMusicTrack]
	cp MUSIC_TRIFORCE
	jr nz, .doneDlg
	ld a, [wSceneKind]
	cp SCENE_PALACE1
	jr z, .palMus
	ld a, MUSIC_TOWN
	call PlayMusic
	jr .doneDlg
.palMus:
	ld a, MUSIC_PALACE
	call PlayMusic
.doneDlg:
	jp CloseDialog

.spellLearned:
	xor a
	ld [wDialogFlags], a
	call CloseDialog
	ld a, MUSIC_TRIFORCE
	call PlayMusic
	jp OpenPauseMenu

.crystalVictory:
	; Clear Palace 1 & return outside Palace 1 on Overworld!
	xor a
	ld [wDialogFlags], a
	ld a, 2
	ld [wPendingRoomChange], a ; Trigger Overworld return after closing!
	jp CloseDialog

; -----------------------------------------------------------------------------
; OpenLevelUpModal: Lets player choose ATK / MAG / LIFE to upgrade (+1)
; -----------------------------------------------------------------------------
OpenLevelUpModalBanked:
	xor a
	ld [wPendingLevelUp], a
	ld a, [wGameMode]
	ld [wPrevGameMode], a
	ld a, MODE_LEVELUP
	ld [wGameMode], a
	xor a
	ld [wMenuCursor], a
	ld [wHudSplitEnabled], a
	ld [wWinTopY], a

	di
.waitVB:
	ldh a, [rLY]
	cp LY_VBLANK
	jr c, .waitVB
	xor a
	ldh [rLCDC], a

	call ClearWindowTilemap
	ld b, 1
	ld c, 0
	ld d, 20
	ld e, 15
	call DrawWindowBox

	ld hl, StrLevelUpHdr
	ld de, TILEMAP1 + 2 * 32 + 2
	call DrawWinTextAt

	ld hl, StrXpPrefix
	ld de, TILEMAP1 + 2 * 32 + 12
	call DrawWinTextAt
	ld a, [wXp]
	ld e, a
	ld a, [wXp + 1]
	ld d, a
	ld hl, TILEMAP1 + 2 * 32 + 15
	call WriteDec4Digits

	call PickDefaultLevelUpCursor
	call DrawLevelUpChoices

	ld a, LCDC_ON | LCDC_WIN_ON | LCDC_WIN_9C00 | LCDC_BG_9800 | LCDC_BLOCK21 | LCDC_OBJ_16 | LCDC_OBJ_OFF | LCDC_BG_ON
	ldh [rLCDC], a
	xor a
	ldh [rIF], a
	ei
	ld a, SFX_LEVELUP
	jp PlaySfx

PickDefaultLevelUpCursor:
	ld a, [wAtkLvl]
	cp 8
	jr nc, .chkMag
	ld b, a
	xor a
	call GetXpNeedByStatROM0
	call CheckXpEnoughDE
	jr c, .chkMag
	xor a
	jr .set
.chkMag:
	ld a, [wMagLvl]
	cp 8
	jr nc, .chkLife
	ld b, a
	ld a, 1
	call GetXpNeedByStatROM0
	call CheckXpEnoughDE
	jr c, .chkLife
	ld a, 1
	jr .set
.chkLife:
	ld a, [wLifeLvl]
	cp 8
	jr nc, .defCancel
	ld b, a
	ld a, 2
	call GetXpNeedByStatROM0
	call CheckXpEnoughDE
	jr c, .defCancel
	ld a, 2
	jr .set
.defCancel:
	ld a, 3
.set:
	ld [wMenuCursor], a
	ret

DrawLevelUpChoices:
	ld hl, StrChoiceAtk
	ld de, TILEMAP1 + 4 * 32 + 4
	ld a, [wAtkLvl]
	ld b, a
	ld c, TILE_SWORD
	xor a
	call DrawLevelUpStatRow

	ld hl, StrChoiceMag
	ld de, TILEMAP1 + 7 * 32 + 4
	ld a, [wMagLvl]
	ld b, a
	ld c, TILE_JAR
	ld a, 1
	call DrawLevelUpStatRow

	ld hl, StrChoiceLife
	ld de, TILEMAP1 + 10 * 32 + 4
	ld a, [wLifeLvl]
	ld b, a
	ld c, TILE_HEART
	ld a, 2
	call DrawLevelUpStatRow

	ld hl, StrCancel
	ld de, TILEMAP1 + 13 * 32 + 4
	call DrawWinTextAt

DrawLevelUpCursor:
	ld hl, TILEMAP1 + 4 * 32 + 2
	ld c, 4
	ld de, 96
	jp DrawVerticalCursorStepDE

; Draws one stat row: A=stat(0..2), B=level(1..8), C=icon tile, HL=label, DE=base VRAM (col 4)
DrawLevelUpStatRow:
	push af
	push bc
	push de
	call DrawWinTextAt
	pop de
	pop bc
	pop af

	push bc
	push de
	ld hl, 11
	add hl, de
	ld d, h
	ld e, l
	ld h, a
	ld a, b
	cp 8
	jr nc, .isMax
	ld a, h
	call GetXpNeedByStatROM0
	pop hl
	push hl
	ld bc, 11
	add hl, bc
	call WriteDec4Digits
	jr .drawIcons
.isMax:
	ld hl, StrMax
	call DrawWinTextAt
.drawIcons:
	pop hl
	ld bc, 32
	add hl, bc
	pop bc
	ld a, b
	and a
	ret z
	cp 9
	jr c, .cntOk
	ld a, 8
.cntOk:
	ld b, a
.iconLp:
	ld a, c
	ld [hli], a
	dec b
	jr nz, .iconLp
	ret

UpdateLevelUpModalBanked:
	ldh a, [hKeysPressed]
	bit B_PAD_UP, a
	jr nz, .up
	bit B_PAD_DOWN, a
	jr nz, .down
	bit B_PAD_B, a
	jr nz, .declineLevelUp
	bit B_PAD_A, a
	jr nz, .pick
	bit B_PAD_START, a
	jr nz, .pick
	ret
.declineLevelUp:
	call RefreshNextXpAfterDeclineROM0
	jp CloseMenuOverlayToPrev
.up:
	ld a, [wMenuCursor]
	and a
	ret z
	dec a
	ld [wMenuCursor], a
	ld a, SFX_CURSOR
	call PlaySfx
	ld a, 3
	ld [wMenuRedrawKind], a
	ret
.down:
	ld a, [wMenuCursor]
	cp 3
	ret nc
	inc a
	ld [wMenuCursor], a
	ld a, SFX_CURSOR
	call PlaySfx
	ld a, 3
	ld [wMenuRedrawKind], a
	ret
.pick:
	ld a, [wMenuCursor]
	and a
	jr z, .upAtk
	cp 1
	jr z, .upMag
	cp 3
	jr z, .declineLevelUp
	; LIFE
	ld a, [wLifeLvl]
	cp 8
	jp nc, CloseMenuOverlayToPrev
	ld b, a
	ld a, 2
	call GetXpNeedByStatROM0
	call CheckXpEnoughDE
	jr c, .notEnough
	call SubtractXp
	ld hl, wLifeLvl
	inc [hl]
	jr .donePick

.notEnough:
	ld a, SFX_CLINK
	jp PlaySfx

.upAtk:
	ld a, [wAtkLvl]
	cp 8
	jp nc, CloseMenuOverlayToPrev
	ld b, a
	xor a
	call GetXpNeedByStatROM0
	call CheckXpEnoughDE
	jr c, .notEnough
	call SubtractXp
	ld hl, wAtkLvl
	inc [hl]
	jr .donePick

.upMag:
	ld a, [wMagLvl]
	cp 8
	jp nc, CloseMenuOverlayToPrev
	ld b, a
	ld a, 1
	call GetXpNeedByStatROM0
	call CheckXpEnoughDE
	jr c, .notEnough
	call SubtractXp
	ld hl, wMagLvl
	inc [hl]

.donePick:
	call RefreshNextXpTarget
	ld a, SFX_LEVELUP
	call PlaySfx
	jp CloseMenuOverlayToPrev

; Returns CY=1 if wXp < DE, CY=0 if wXp >= DE. Preserves DE.
CheckXpEnoughDE:
	ld a, [wXp + 1]
	cp d
	ret c
	jr nz, .ok
	ld a, [wXp]
	cp e
	ret
.ok:
	and a
	ret

; -----------------------------------------------------------------------------
; OpenGameOverMenu / UpdateGameOverMenu
; -----------------------------------------------------------------------------
OpenGameOverMenuBanked:
	; NES parity: Game Over inside Great Palace continues at Great Palace Entrance
	xor a
	ld [wContinueInGP], a
	ld a, [wSceneKind]
	cp SCENE_PALACE1
	jr nz, .notGpGo
	ld a, [wCurPalace]
	cp 6
	jr nz, .notGpGo
	ld a, 1
	ld [wContinueInGP], a
.notGpGo:
	ld a, MUSIC_GAMEOVER
	call PlayMusic
	xor a
	ld [wActiveBuffs], a
	ld [wBuffTimer], a
	ld [wXp], a
	ld [wXp + 1], a
	call RefreshNextXpTarget
	ld a, MODE_GAMEOVER
	ld [wGameMode], a
	xor a
	ld [wMenuCursor], a
	ld [wHudSplitEnabled], a
	ld [wWinTopY], a

	di
.waitVB:
	ldh a, [rLY]
	cp LY_VBLANK
	jr c, .waitVB
	xor a
	ldh [rLCDC], a

	call ClearWindowTilemap
	ld b, 2
	ld c, 2
	ld d, 16
	ld e, 10
	call DrawWindowBox

	ld hl, StrGameOver
	ld de, TILEMAP1 + 4 * 32 + 5
	call DrawWinTextAt
	ld hl, StrContinue
	ld de, TILEMAP1 + 7 * 32 + 6
	call DrawWinTextAt
	ld hl, StrSaveQuit
	ld de, TILEMAP1 + 9 * 32 + 6
	call DrawWinTextAt
	call DrawGameOverCursor

	ld a, LCDC_ON | LCDC_WIN_ON | LCDC_WIN_9C00 | LCDC_BG_9800 | LCDC_BLOCK21 | LCDC_OBJ_16 | LCDC_OBJ_OFF | LCDC_BG_ON
	ldh [rLCDC], a
	xor a
	ldh [rIF], a
	ei
	ret

DrawGameOverCursor:
	ld a, [wMenuCursor]
	and a
	jr z, .r0
	ld a, TILE_SPACE
	ld [TILEMAP1 + 7 * 32 + 4], a
	ld a, TILE_CURSOR
	ld [TILEMAP1 + 9 * 32 + 4], a
	ret
.r0:
	ld a, TILE_CURSOR
	ld [TILEMAP1 + 7 * 32 + 4], a
	ld a, TILE_SPACE
	ld [TILEMAP1 + 9 * 32 + 4], a
	ret

; Returns A = 1 to continue at North Castle Overworld, A = 2 to return to Title
UpdateGameOverMenuBanked:
	ldh a, [hKeysPressed]
	bit B_PAD_UP, a
	jr nz, .tog
	bit B_PAD_DOWN, a
	jr nz, .tog
	and PAD_A | PAD_START
	jr nz, .ok
	xor a
	ret
.tog:
	ld a, [wMenuCursor]
	xor 1
	ld [wMenuCursor], a
	ld a, SFX_CURSOR
	call PlaySfx
	ld a, 4
	ld [wMenuRedrawKind], a
	xor a
	ret
.ok:
	call ApplyFullRestore
	ld a, 3
	ld [wLives], a
	ld a, OW_NORTH_CASTLE_X
	ld [wOwX], a
	ld a, OW_NORTH_CASTLE_Y
	ld [wOwY], a
	xor a
	ld [wOwWorld], a
	call SaveToSram
	ld a, SFX_CONFIRM
	call PlaySfx
	ld a, [wMenuCursor]
	inc a ; 1 = Overworld, 2 = Title
	ret

; =============================================================================
; Fixed ROM0 UI Strings
; =============================================================================
StrTitleBanner:     db "ZELDA II", 0
StrTitleSub:        db "GAME BOY EDITION", 0
StrTitlePushStart:  db "PUSH START", 0
StrTitleCopyright:  db "@1987 NINTENDO", 0
StrSlotPrefix:      db "SLOT ", 0
StrNewQuest:        db "NEW QUEST ", 0
StrTitleControls:   db "A/START: PLAY", 0
StrTitleSelectHint: db "SELECT : ERASE", 0

StrPauseHeader:     db "MAGIC & SAVE", 0
StrSpellShield:     db "SHIELD", 0
StrSpellJump:       db "JUMP", 0
StrSpellLife:       db "LIFE", 0
StrSpellFairy:      db "FAIRY", 0
StrSpellFire:       db "FIRE", 0
StrSpellReflect:    db "REFLECT", 0
StrSpellSpell:      db "SPELL", 0
StrSpellThunder:    db "THUNDER", 0
StrSaveGame:        db "SAVE QUEST", 0
StrStatusLine:      db "CND:0 HMR:0 P1:0", 0

StrLevelUpHdr:      db "LEVEL UP", 0
StrXpPrefix:        db "XP:", 0
StrChoiceAtk:       db "ATTACK", 0
StrChoiceMag:       db "MAGIC", 0
StrChoiceLife:      db "LIFE", 0
StrCancel:          db "CANCEL", 0
StrMax:             db " MAX", 0

StrGameOver:        db "GAME OVER", 0
StrContinue:        db "CONTINUE", 0
StrSaveQuit:        db "SAVE/TITLE", 0
StrLivesPrefix:     db "X ", 0

; -----------------------------------------------------------------------------
; FlushMenuRedrawVBlank: Executes deferred menu cursor/row redraws in VBlank
; -----------------------------------------------------------------------------
FlushMenuRedrawVBlankBanked:
	ld a, [wMenuRedrawKind]
	and a
	ret z
	ld b, a
	xor a
	ld [wMenuRedrawKind], a
	ld a, b
	cp 1
	jp z, DrawSaveSlotCursor
	cp 2
	jp z, DrawPauseCursor
	cp 3
	jp z, DrawLevelUpCursor
	cp 4
	jp z, DrawGameOverCursor
	jp RefreshErasedSaveSlot

DrawSaveSlotCursor:
	ld hl, TILEMAP1 + 6 * 32 + 3
	ld c, 3
; Input: HL = first cursor VRAM addr, C = item count
DrawVerticalCursor:
	ld de, 64
DrawVerticalCursorStepDE:
	ld b, 0
.lp:
	ld a, [wMenuCursor]
	cp b
	ld a, TILE_SPACE
	jr nz, .no
	ld a, TILE_CURSOR
.no:
	ld [hl], a
	add hl, de
	inc b
	dec c
	jr nz, .lp
	ret

RefreshErasedSaveSlot:
	ld a, [wMenuCursor]
	push af
	add a, a
	add a, 6
	ld l, a
	ld h, 0
	add hl, hl
	add hl, hl
	add hl, hl
	add hl, hl
	add hl, hl
	ld bc, TILEMAP1 + 5
	add hl, bc
	ld d, h
	ld e, l
	ld hl, StrNewQuest
	call DrawWinTextAt
	pop af
	add a, TILE_DIGIT0 + 1
	ld [de], a
	ret

; -----------------------------------------------------------------------------
; OpenLivesScreen / UpdateLivesScreen: Vanilla "[Link]  X N" intro card
; -----------------------------------------------------------------------------
OpenLivesScreenBanked:
	xor a
	call PlayMusic
	ld a, MODE_LIVES
	ld [wGameMode], a
	xor a
	ld [wTitleBgActive], a
	ld [wHudSplitEnabled], a
	ld [wWinTopY], a
	ld [wMenuRedrawKind], a
	ld [wRowStreamPending], a
	ld [wColStreamPending], a
	ld a, 1
	ld [wLivesOamActive], a
	ld a, 120
	ld [wLivesTimer], a

	di
.waitVB:
	ldh a, [rLY]
	cp LY_VBLANK
	jr c, .waitVB
	xor a
	ldh [rLCDC], a

	ld a, PAL_OBJ0_LIVES
	ldh [rOBP0], a
	ld a, PAL_OBJ1_DEFAULT
	ldh [rOBP1], a

	call ClearWindowTilemap

	ld hl, StrLivesPrefix
	ld de, TILEMAP1 + 8 * 32 + 10
	call DrawWinTextAt
	ld a, [wLives]
	add a, TILE_DIGIT0
	ld [TILEMAP1 + 8 * 32 + 12], a

	; Draw Link standing sprite (16x32 facing right) at screen X=56, Y=56
	call BeginFrameOam
	ld e, OAM_XFLIP
	ld d, 56 + 16
	ld b, 56 + 8
	ld a, $02
	call PushOamSprite
	ld b, 56 + 16
	ld a, $00
	call PushOamSprite
	ld d, 72 + 16
	ld b, 56 + 8
	ld a, $06
	call PushOamSprite
	ld b, 56 + 16
	ld a, $04
	call PushOamSprite
	call FinishFrameOam
	call hOamDma

	xor a
	ldh [rSCX], a
	ldh [rSCY], a
	ld a, LCDC_ON | LCDC_WIN_ON | LCDC_WIN_9C00 | LCDC_BG_9800 | LCDC_BLOCK21 | LCDC_OBJ_16 | LCDC_OBJ_ON | LCDC_BG_ON
	ldh [rLCDC], a
	xor a
	ldh [rIF], a
	ei
	ret

; Returns A = 1 when ready to enter North Castle, 0 otherwise
UpdateLivesScreenBanked:
	ld a, [wLivesTimer]
	dec a
	ld [wLivesTimer], a
	jr z, .done
	cp 90
	jr nc, .wait
	ldh a, [hKeysPressed]
	and PAD_A | PAD_START
	jr nz, .done
.wait:
	xor a
	ret
.done:
	xor a
	ld [wLivesOamActive], a
	ld a, 1
	ret

OpenEndingSequenceBanked:
	ld a, MODE_ENDING
	ld [wGameMode], a
	xor a
	ld [wMenuCursor], a
	ld [wHudSplitEnabled], a
	ld [wWinTopY], a
	ld a, MUSIC_AWAKENING
	call PlayMusic

	di
.waitVB:
	ldh a, [rLY]
	cp LY_VBLANK
	jr c, .waitVB
	xor a
	ldh [rLCDC], a

	call ClearWindowTilemap
	ld b, 1
	ld c, 2
	ld d, 18
	ld e, 12
	call DrawWindowBox

	ld hl, StrEndAwaken1
	ld de, TILEMAP1 + 4 * 32 + 3
	call DrawWinTextAt
	ld hl, StrEndAwaken2
	ld de, TILEMAP1 + 6 * 32 + 3
	call DrawWinTextAt
	ld hl, StrEndAwaken3
	ld de, TILEMAP1 + 8 * 32 + 3
	call DrawWinTextAt
	ld hl, StrEndAwaken4
	ld de, TILEMAP1 + 10 * 32 + 3
	call DrawWinTextAt
	ld hl, StrEndPrompt
	ld de, TILEMAP1 + 12 * 32 + 4
	call DrawWinTextAt

	ld a, LCDC_ON | LCDC_WIN_ON | LCDC_WIN_9C00 | LCDC_BG_9800 | LCDC_BLOCK21 | LCDC_OBJ_16 | LCDC_OBJ_OFF | LCDC_BG_ON
	ldh [rLCDC], a
	xor a
	ldh [rIF], a
	ei
	ret

UpdateEndingSequenceBanked:
	ldh a, [hKeysPressed]
	and PAD_A | PAD_START
	jr nz, .advance
	xor a
	ret
.advance:
	ld a, [wMenuCursor]
	and a
	jr nz, .finishEnding
	inc a
	ld [wMenuCursor], a
	ld a, [wKeyItems + 1]
	set KEYITEM_HI_CLEAR, a
	ld [wKeyItems + 1], a
	call SaveToSram
	ld a, MUSIC_ENDING
	call PlayMusic

	di
.waitVB2:
	ldh a, [rLY]
	cp LY_VBLANK
	jr c, .waitVB2
	xor a
	ldh [rLCDC], a

	call ClearWindowTilemap
	ld b, 1
	ld c, 2
	ld d, 18
	ld e, 12
	call DrawWindowBox

	ld hl, StrEndCred1
	ld de, TILEMAP1 + 4 * 32 + 4
	call DrawWinTextAt
	ld hl, StrEndCred2
	ld de, TILEMAP1 + 6 * 32 + 2
	call DrawWinTextAt
	ld hl, StrEndCred3
	ld de, TILEMAP1 + 8 * 32 + 3
	call DrawWinTextAt
	ld hl, StrEndCred4
	ld de, TILEMAP1 + 10 * 32 + 6
	call DrawWinTextAt
	ld hl, StrEndCred5
	ld de, TILEMAP1 + 12 * 32 + 6
	call DrawWinTextAt

	ld a, LCDC_ON | LCDC_WIN_ON | LCDC_WIN_9C00 | LCDC_BG_9800 | LCDC_BLOCK21 | LCDC_OBJ_16 | LCDC_OBJ_OFF | LCDC_BG_ON
	ldh [rLCDC], a
	xor a
	ldh [rIF], a
	ei
	xor a
	ret
.finishEnding:
	ld a, 1
	ret

StrEndAwaken1: db "ZELDA AWAKENS!", 0
StrEndAwaken2: db "THE TRIFORCE OF", 0
StrEndAwaken3: db "COURAGE SHINES!", 0
StrEndAwaken4: db "HYRULE IS SAVED!", 0
StrEndPrompt:  db "PRESS START", 0
StrEndCred1:   db "ZELDA II GB", 0
StrEndCred2:   db "ADVENTURE OF LINK", 0
StrEndCred3:   db "THANK YOU FOR", 0
StrEndCred4:   db "PLAYING!", 0
StrEndCred5:   db "THE END", 0

; =============================================================================
; Centered BG-Patched Dialog Implementation (BANK_WORLD / ROMX Bank 3)
; =============================================================================
SECTION "DialogBank3", ROMX, BANK[BANK_WORLD]

DialogOpenBank3:
	call DialogMeasureString
	call DialogComputeLayout
	call DialogBackupTiles
	call DialogDrawBox
	call DialogInitTypewriter
	jp DialogClipOam

DialogCloseBank3:
	xor a
	ld [wDialogQueueCnt], a
	call DialogRestoreTiles
	jp DialogRestoreOam

; Scans wDialogPtr in BANK_WORLD -> computes wDialogBoxW (6..20), wDialogBoxH (3..7)
DialogMeasureString:
	ld a, [wDialogPtr]
	ld l, a
	ld a, [wDialogPtr + 1]
	ld h, a
	ld b, 0 ; cur line len
	ld c, 0 ; max line len
	ld d, 1 ; line count
.loop:
	ld a, [hli]
	and a
	jr z, .done
	cp $0A
	jr z, .nl
	inc b
	ld a, b
	cp 18
	jr c, .loop
	; Auto-wrap at 18 unless next char is terminator/newline
	ld a, [hl]
	and a
	jr z, .loop
	cp $0A
	jr z, .loop
	ld c, 18
	ld b, 0
	inc d
	jr .loop
.nl:
	ld a, b
	cp c
	jr c, .noMax1
	ld c, a
.noMax1:
	ld b, 0
	inc d
	jr .loop
.done:
	ld a, b
	cp c
	jr c, .noMax2
	ld c, a
.noMax2:
	ld a, c
	add a, 2
	cp 6
	jr nc, .minWOk
	ld a, 6
.minWOk:
	cp 21
	jr c, .maxWOk
	ld a, 20
.maxWOk:
	ld [wDialogBoxW], a

	ld a, d
	add a, 2
	cp 3
	jr nc, .minHOk
	ld a, 3
.minHOk:
	cp 8
	jr c, .maxHOk
	ld a, 7
.maxHOk:
	ld [wDialogBoxH], a
	ret

; Computes wDialogScrCol, wDialogScrRow, wDialogBoxX, wDialogBoxY
DialogComputeLayout:
	ld a, [wDialogBoxW]
	ld b, a
	ld a, 20
	sub b
	ld b, a
	and a
	jr z, .colSet
	ld a, [wCamX]
	and 7
	cp 4
	jr c, .colDiv
	inc b
.colDiv:
	srl b
.colSet:
	ld a, b
	ld [wDialogScrCol], a

	ld a, [wDialogBoxH]
	ld b, a
	ld a, 7
	sub b
	jr nc, .rowOk
	xor a
.rowOk:
	srl a
	add a, 3
	ld [wDialogScrRow], a

	; wDialogBoxX = (floor(wCamX / 8) + wDialogScrCol) & $1F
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
	ld a, [wDialogScrCol]
	add a, l
	and $1F
	ld [wDialogBoxX], a

	; wDialogBoxY = (overworld ? ((wCamY - 16) >> 3) : 0) + wDialogScrRow, mod 32
	ld a, [wPrevGameMode]
	cp MODE_OVERWORLD
	jr nz, .ssY
	ld a, [wCamY]
	sub 16
	rrca
	rrca
	rrca
	and $1F
	ld b, a
	ld a, [wDialogScrRow]
	add a, b
	and $1F
	ld [wDialogBoxY], a
	ret
.ssY:
	ld a, [wDialogScrRow]
	ld [wDialogBoxY], a
	ret

; Saves underlying TILEMAP0 tiles into wDialogBackup
DialogBackupTiles:
	ld de, wDialogBackup
	ld a, [wDialogBoxY]
	ld b, a
	ld a, [wDialogBoxH]
	ld c, a
.rowLoop:
	push bc
	ld a, [wDialogBoxX]
	ld c, a
	call CalcBgAddrBC
	ld a, [wDialogBoxW]
	ld b, a
.colLoop:
	ld a, [hl]
	ld [de], a
	inc de
	call IncBgColHL
	dec b
	jr nz, .colLoop
	pop bc
	inc b
	dec c
	jr nz, .rowLoop
	ret

; Restores saved TILEMAP0 tiles from wDialogBackup
DialogRestoreTiles:
	ld de, wDialogBackup
	ld a, [wDialogBoxY]
	ld b, a
	ld a, [wDialogBoxH]
	ld c, a
.rowLoop:
	push bc
	ld a, [wDialogBoxX]
	ld c, a
	call CalcBgAddrBC
	ld a, [wDialogBoxW]
	ld b, a
.colLoop:
	ld a, [de]
	inc de
	ld [hl], a
	call IncBgColHL
	dec b
	jr nz, .colLoop
	pop bc
	inc b
	dec c
	jr nz, .rowLoop
	ret

; Draws bordered dialog box onto TILEMAP0 (wrap-safe)
DialogDrawBox:
	ld a, [wDialogBoxY]
	ld b, a
	ld a, [wDialogBoxX]
	ld c, a
	call CalcBgAddrBC

	; Top border
	ld a, TILE_BOX_TL
	ld [hl], a
	call IncBgColHL
	ld a, [wDialogBoxW]
	sub 2
	ld d, a
.topMid:
	ld a, TILE_BOX_T
	ld [hl], a
	call IncBgColHL
	dec d
	jr nz, .topMid
	ld a, TILE_BOX_TR
	ld [hl], a

	; Interior rows (H - 2)
	ld a, [wDialogBoxH]
	sub 2
	ld e, a
	inc b
.midRow:
	push bc
	push de
	ld a, [wDialogBoxX]
	ld c, a
	call CalcBgAddrBC
	ld a, TILE_BOX_L
	ld [hl], a
	call IncBgColHL
	ld a, [wDialogBoxW]
	sub 2
	ld d, a
.midFill:
	ld a, TILE_SPACE
	ld [hl], a
	call IncBgColHL
	dec d
	jr nz, .midFill
	ld a, TILE_BOX_R
	ld [hl], a
	pop de
	pop bc
	inc b
	dec e
	jr nz, .midRow

	; Bottom border
	ld a, [wDialogBoxX]
	ld c, a
	call CalcBgAddrBC
	ld a, TILE_BOX_BL
	ld [hl], a
	call IncBgColHL
	ld a, [wDialogBoxW]
	sub 2
	ld d, a
.botMid:
	ld a, TILE_BOX_B
	ld [hl], a
	call IncBgColHL
	dec d
	jr nz, .botMid
	ld a, TILE_BOX_BR
	ld [hl], a
	ret

; Initializes typewriter state for wDialogPtr (called with blank interior box)
DialogInitTypewriter:
	ld a, [wDialogPtr]
	ld [wDialogTextPtr], a
	ld a, [wDialogPtr + 1]
	ld [wDialogTextPtr + 1], a
	ld a, [wDialogBoxY]
	inc a
	and $1F
	ld [wDialogCurRow], a
	ld a, [wDialogBoxX]
	inc a
	and $1F
	ld [wDialogCurCol], a
	xor a
	ld [wDialogLineLen], a
	ld [wDialogTypeTimer], a
	ld [wDialogDone], a
	ld [wDialogFast], a
	ld [wDialogQueueCnt], a
	ret

; Steps one printable character from wDialogTextPtr (BANK_WORLD) into wDialogQueue.
; Output: B = 0 (done/none), 1 (space queued), 2 (non-space queued)
DialogStepBank3:
	ld a, [wDialogDone]
	and a
	jr z, .notDone
	ld b, 0
	ret
.notDone:
	ld a, [wDialogTextPtr]
	ld e, a
	ld a, [wDialogTextPtr + 1]
	ld d, a
.nextByte:
	ld a, [de]
	inc de
	and a
	jr z, .hitEnd
	cp $0A
	jr z, .hitNewline

	; Printable character: save ASCII char in B, convert to UI tile in C
	ld b, a
	push bc
	call AsciiToUiTile
	ld c, a

	push de
	push bc
	ld a, [wDialogCurRow]
	ld b, a
	ld a, [wDialogCurCol]
	ld c, a
	call CalcBgAddrBC ; HL = TILEMAP0 target address
	pop bc ; C = UI tile
	ld d, h
	ld e, l

	ld a, [wDialogQueueCnt]
	ld l, a
	add a, a
	add a, l ; count * 3
	ld hl, wDialogQueue
	add a, l
	ld l, a
	jr nc, .noCarry
	inc h
.noCarry:
	ld [hl], e
	inc hl
	ld [hl], d
	inc hl
	ld [hl], c
	ld a, [wDialogQueueCnt]
	inc a
	ld [wDialogQueueCnt], a
	pop de ; Restore string pointer
	pop bc ; B = original ASCII char

	ld a, [wDialogCurCol]
	inc a
	and $1F
	ld [wDialogCurCol], a
	ld a, [wDialogLineLen]
	inc a
	ld [wDialogLineLen], a
	cp 18
	jr c, .cursorDone
	; Auto-wrap at 18 unless next char is terminator/newline
	ld a, [de]
	and a
	jr z, .cursorDone
	cp $0A
	jr z, .cursorDone
	call DialogAdvanceLine
.cursorDone:
	ld a, e
	ld [wDialogTextPtr], a
	ld a, d
	ld [wDialogTextPtr + 1], a
	ld a, b
	cp ' '
	ld b, 1
	ret z
	ld b, 2
	ret

.hitNewline:
	call DialogAdvanceLine
	jr .nextByte

.hitEnd:
	ld a, 1
	ld [wDialogDone], a
	ld a, e
	ld [wDialogTextPtr], a
	ld a, d
	ld [wDialogTextPtr + 1], a
	ld b, 0
	ret

DialogAdvanceLine:
	ld a, [wDialogCurRow]
	inc a
	and $1F
	ld [wDialogCurRow], a
	ld a, [wDialogBoxX]
	inc a
	and $1F
	ld [wDialogCurCol], a
	xor a
	ld [wDialogLineLen], a
	ret

; Saves all 40 OAM Y positions & hides sprites overlapping the dialog box
DialogClipOam:
	ld hl, wShadowOAM
	ld de, wDialogOamY
	ld b, 40
.saveLoop:
	ld a, [hl]
	ld [de], a
	inc de
	ld a, l
	add a, 4
	ld l, a
	dec b
	jr nz, .saveLoop

	; B = boxTopPx, C = boxBotPx + 17
	ld a, [wDialogScrRow]
	add a, a
	add a, a
	add a, a
	ld b, a
	ld a, [wPrevGameMode]
	cp MODE_OVERWORLD
	jr nz, .topDone
	ld a, [wCamY]
	sub 16
	and 7
	ld c, a
	ld a, b
	sub c
	jr nc, .topOk
	xor a
.topOk:
	ld b, a
.topDone:
	ld a, [wDialogBoxH]
	add a, a
	add a, a
	add a, a
	add a, b
	add a, 16
	ld c, a

	; D = boxLeftPx, E = boxRightPx + 9
	ld a, [wDialogScrCol]
	add a, a
	add a, a
	add a, a
	ld d, a
	ld a, [wCamX]
	and 7
	ld e, a
	ld a, d
	sub e
	jr nc, .leftOk
	xor a
.leftOk:
	ld d, a
	ld a, [wDialogBoxW]
	add a, a
	add a, a
	add a, a
	add a, d
	add a, 8
	jr nc, .rightOk
	ld a, $FF
.rightOk:
	ld e, a

	ld hl, wShadowOAM
.clipLoop:
	ld a, [hl] ; OAM Y
	and a
	jr z, .nextOam
	cp b
	jr c, .nextOam
	jr z, .nextOam
	cp c
	jr nc, .nextOam
	inc hl
	ld a, [hld] ; OAM X
	and a
	jr z, .nextOam
	cp d
	jr c, .nextOam
	jr z, .nextOam
	cp e
	jr nc, .nextOam
	xor a
	ld [hl], a
.nextOam:
	ld a, l
	add a, 4
	ld l, a
	cp 160
	jr c, .clipLoop
	jp hOamDma

; Restores saved OAM Y positions & runs OAM DMA
DialogRestoreOam:
	ld hl, wShadowOAM
	ld de, wDialogOamY
	ld b, 40
.restLoop:
	ld a, [de]
	inc de
	ld [hl], a
	ld a, l
	add a, 4
	ld l, a
	dec b
	jr nz, .restLoop
	jp hOamDma

; Input: B = row (0..31), C = col (0..31) -> Output: HL = TILEMAP0 + row*32 + col
; Preserves BC, DE
CalcBgAddrBC:
	ld a, b
	and $1F
	ld l, a
	ld h, 0
	add hl, hl
	add hl, hl
	add hl, hl
	add hl, hl
	add hl, hl
	ld a, c
	and $1F
	or l
	ld l, a
	ld a, HIGH(TILEMAP0)
	add a, h
	ld h, a
	ret

; Advances HL one column right within its 32-tile row (wraps mod 32)
IncBgColHL:
	inc l
	ld a, l
	and $1F
	ret nz
	ld a, l
	sub 32
	ld l, a
	ret
