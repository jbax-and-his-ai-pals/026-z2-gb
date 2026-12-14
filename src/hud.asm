include "hardware.inc"
include "macros.inc"
include "constants.inc"

; =============================================================================
; Top Window HUD & UI Text Renderer (WRAM0)
; =============================================================================
SECTION "HudVars", WRAM0
wHudDirty::        db ; Nonzero when wHudBuf needs rebuilding / VBlank blit
wHudBuf::          ds 40 ; 2 rows x 20 tiles
wHudSplitEnabled:: db ; 1 = enable LY=LYC=15 split (HUD only on rows 0..1)
wWinTopY::         db ; Window WY (0 default; 88 for bottom dialog box)

SECTION "HudGfxTmp", WRAM0
wGfxBankTmp: db

SECTION "HudCode", ROM0

; -----------------------------------------------------------------------------
; LoadPermanentFontAndSprites: Loads UI font ($8A00) and all sprites ($8000)
; Requires LCD OFF. Preserves/restores active ROM bank.
; -----------------------------------------------------------------------------
LoadPermanentFontAndSprites::
	ldh a, [hCurRomBank]
	push af
	ld a, BANK_GFX
	SetRomBank

	ld hl, AllSpriteTiles
	ld de, TILEBLOCK0
	ld bc, AllSpriteTilesEnd - AllSpriteTiles
	call MemCopy

	ld hl, UiFontTiles
	ld de, $8A00
	ld bc, UiFontTilesEnd - UiFontTiles
	call MemCopy

	ld hl, CastleFlameSprites
	ld de, $8DE0
	ld bc, CastleFlameSpritesEnd - CastleFlameSprites
	call MemCopy

	ld hl, HammerSprite
	ld de, $8E20
	ld bc, FairyWingUpSpritesEnd - HammerSprite
	call MemCopy

	pop af
	SetRomBank
	ret

; -----------------------------------------------------------------------------
; LoadTownOverlaySprites / LoadPalaceOverlaySprites / LoadTitleSwordSprites
; -----------------------------------------------------------------------------
LoadPalaceOverlaySprites::
	ld hl, ElevatorBarSprite
	ld de, $88A0
	ld bc, ElevatorBarSpriteEnd - ElevatorBarSprite
	call LoadGfxBlockToVram

	ld hl, PalaceDeathPoofSprite
	ld de, $8980
	ld bc, PalaceDeathPoofSpriteEnd - PalaceDeathPoofSprite
	call LoadGfxBlockToVram
	ld hl, PalaceDeathPoof2Sprite
	ld de, $8FA0
	ld bc, PalaceDeathPoof2SpriteEnd - PalaceDeathPoof2Sprite
	call LoadGfxBlockToVram

	; Load Heart/Magic Container ($89C0) and 1-Up Doll ($89E0) from BANK_GFX2
	ld hl, ItemAndExtraSpritesBank2
	ld de, $89C0
	ld bc, 64
	ld a, BANK_GFX2
	call LoadGfxBlockBankA

	; Boss rooms load the 8-bar Boss Health Meter at $88C0..$895F
	call GetCurPalaceDescHL
	ld de, 7
	add hl, de
	ld a, [hl] ; bossRoom
	ld b, a
	ld a, [wCurrentRoom]
	cp b
	jr z, .loadBossBars
	ld a, [wCurPalace]
	cp 5
	jr nz, .chkGp53Bar
	ld a, [wCurrentRoom]
	cp 8
	jr z, .loadBossBars
	cp 17
	jr z, .loadBossBars
	jr .notBossOverlay
.chkGp53Bar:
	cp 6
	jr nz, .notBossOverlay
	ld a, [wCurrentRoom]
	cp 53
	jr nz, .notBossOverlay
.loadBossBars:
	ld hl, BossBarSprites
	ld de, $88C0
	ld bc, BossBarSpritesEnd - BossBarSprites
	ld a, BANK_GFX3
	call LoadGfxBlockBankA
	jr .chkBossSprite

.notBossOverlay:
	; Great Palace uses Fokka + Wizrobe overlay; Palaces 1..6 use Wosu
	ld a, [wCurPalace]
	cp 6
	jr nz, .notGpOverlay
	ld hl, GpOverlaySprites
	ld de, $88C0
	ld bc, GpOverlaySpritesEnd - GpOverlaySprites
	ld a, BANK_GFX3
	call LoadGfxBlockBankA
	jr .chkBossSprite
.notGpOverlay:
	ld hl, PalaceWosuSprites
	ld de, $88C0
	ld bc, PalaceWosuSpritesEnd - PalaceWosuSprites
	call LoadGfxBlockToVram

.chkBossSprite:
	; Load shared Palace walk-cycle frames (Stalfos/Knuckle) into $8F20-$8F9F
	ld hl, PalaceEnemyAnimSprites
	ld de, $8F20
	ld bc, PalaceEnemyAnimSpritesEnd - PalaceEnemyAnimSprites
	ld a, BANK_GFX3
	call LoadGfxBlockBankA

	; Swap $8780-$87FF with the current Palace's boss sprite when in its boss room,
	; or load Horsehead's extra walk/mace frames ($8EC0-$8FDF) in Palace 1 Room 13.
	ld a, [wCurPalace]
	and a
	jr nz, .chkOtherPalaceBoss
	ld a, [wCurrentRoom]
	cp 13
	ret nz
	ld hl, HorseheadExtraSprites
	ld de, $8EC0
	ld bc, HorseheadExtraSpritesEnd - HorseheadExtraSprites
	ld a, BANK_GFX3
	jp LoadGfxBlockBankA
.chkOtherPalaceBoss:
	ld b, a ; B = wCurPalace (1..6)
	ld a, [wCurrentRoom]
	cp 20
	jr nz, .chkP3Boss
	ld a, b
	cp 1 ; Palace 2 Room 20: Helmethead
	ret nz
	ld hl, HelmetheadSprites
	jr .loadBoss128
.chkP3Boss:
	cp 14
	jr nz, .chkP4Boss
	ld a, b
	cp 2 ; Palace 3 Room 14: Rebonack
	ret nz
	ld hl, RebonackSprites
	jr .loadBoss128
.chkP4Boss:
	cp 13
	jr nz, .chkP5Boss
	ld a, b
	cp 3 ; Palace 4 Room 13: Carock
	ret nz
	ld hl, CarockSprites
	jr .loadBoss128
.chkP5Boss:
	cp 6
	jr nz, .chkP6Boss
	ld a, b
	cp 4 ; Palace 5 Room 6: Gooma
	ret nz
	ld hl, GoomaSprites
	jr .loadBoss128
.chkP6Boss:
	ld c, a ; C = wCurrentRoom
	ld a, b
	cp 5 ; Palace 6?
	jr nz, .chkGpBird
	ld a, c
	cp 22 ; Palace 6 Room 22: Barba
	jr nz, .chkP6Mini
	ld hl, BarbaSprites
	jr .loadBoss128
.chkP6Mini:
	cp 8
	jr z, .loadP6Reb
	cp 17
	ret nz
.loadP6Reb:
	ld hl, RebonackSprites
	jr .loadBoss128
.chkGpBird:
	ld a, c
	cp 53
	ret nz
	ld a, b
	cp 6 ; Great Palace Room 53: Thunderbird
	ret nz
	ld hl, ThunderbirdAnimSprites
	ld de, $8F20
	ld bc, ThunderbirdAnimSpritesEnd - ThunderbirdAnimSprites
	ld a, BANK_GFX3
	call LoadGfxBlockBankA
	ld hl, ThunderbirdSprites
.loadBoss128:
	ld de, $8780
	ld bc, 128
	ld a, BANK_GFX3
	jp LoadGfxBlockBankA

LoadCaveOverlaySprites::
	; Load Cave sprite overlays (World-aware: WH/DM CHR1 or EH/MI CHR2) + ElevatorBar + Heart/Doll
	call LoadWorldBattleOverlays
	ld hl, ElevatorBarSprite
	ld de, $88A0
	ld bc, ElevatorBarSpriteEnd - ElevatorBarSprite
	call LoadGfxBlockToVram
	ld hl, PalaceDeathPoofSprite
	ld de, $8980
	ld bc, PalaceDeathPoofSpriteEnd - PalaceDeathPoofSprite
	call LoadGfxBlockToVram
	ld hl, PalaceDeathPoof2Sprite
	ld de, $8FA0
	ld bc, PalaceDeathPoof2SpriteEnd - PalaceDeathPoof2Sprite
	call LoadGfxBlockToVram
	ld hl, ItemAndExtraSpritesBank2
	ld de, $89C0
	ld bc, 64
	ld a, BANK_GFX2
	jp LoadGfxBlockBankA

; Copies Heart/Magic Container ($89C0) and 1-Up Doll ($89E0) sprites (LCD OFF)
LoadHeartOrDollSprite::
	ld hl, ItemAndExtraSpritesBank2
	ld de, $89C0
	ld bc, 64
	ld a, BANK_GFX2
	jp LoadGfxBlockBankA

; Loads WH/DM (wOwWorld < 2) or EH/MI (wOwWorld >= 2) side-scroll enemy sprite overlays
LoadWorldBattleOverlays::
	ld a, BANK_GFX
	SetRomBank
	call LoadBattleOverlaySprites

	ld a, [wOwWorld]
	cp 2
	jr nc, .ehMiOverlays

	ld hl, WhExtraOverlaySprites
	ld de, $8640
	ld bc, WhExtraOverlaySpritesEnd - WhExtraOverlaySprites
	ld a, BANK_GFX2
	jp LoadGfxBlockBankA

.ehMiOverlays:
	ld hl, ItemAndExtraSpritesBank2 + 96 ; Tektite F1/F2 L/R (4 pairs = 128 B)
	ld de, $8580
	ld bc, 128
	ld a, BANK_GFX2
	call LoadGfxBlockBankA

	ld hl, EhOverlayASprites
	ld de, $8640
	ld bc, EhOverlayASpritesEnd - EhOverlayASprites
	ld a, BANK_GFX2
	call LoadGfxBlockBankA

	ld hl, EhOverlayBSprites
	ld de, $88A0
	ld bc, EhOverlayBSpritesEnd - EhOverlayBSprites
	ld a, BANK_GFX2
	call LoadGfxBlockBankA

	ld hl, EhOverlayCSprites
	ld de, $8780
	ld bc, EhOverlayCSpritesEnd - EhOverlayCSprites
	ld a, BANK_GFX2
	jp LoadGfxBlockBankA

LoadTownOverlaySprites::
	ld a, [wCurrentTown]
	cp 7 ; Old Kasuto has Moas ($80 = $8800) instead of street doors/crystals
	jr nz, .noMoaTile
	ld hl, BattleOverlayCSprites + 128
	ld de, $8800
	ld bc, 32
	call LoadGfxBlockToVram
.noMoaTile:
	ld hl, TownWomanSprites
	ld de, $8F20
	ld bc, TownWomanSpritesEnd - TownWomanSprites
	call LoadGfxBlockToVram
	ld hl, TownOverlaySprites
	ld de, $88A0
	ld bc, TownOverlaySpritesEnd - TownOverlaySprites
	call LoadGfxBlockToVram
	ld hl, PalaceDeathPoofSprite
	ld de, $89E0
	ld bc, PalaceDeathPoofSpriteEnd - PalaceDeathPoofSprite
	call LoadGfxBlockToVram
	ld a, KEYITEM_MAGIC_KEY
	; Fall through to also stage Magic Key at $89A0 for New Kasuto SPELL

; -----------------------------------------------------------------------------
; LoadKeyItemSprite: Copies 8x16 sprite for KEYITEM_* (A=0..11) to $89A0 (LCD OFF)
; -----------------------------------------------------------------------------
LoadKeyItemSprite::
	cp 12
	jr c, .idxOk
	xor a
.idxOk:
	cp 6
	jr nc, .extraItem
	swap a ; A * 16
	add a, a ; A * 32 (max 5*32 = 160 < 256)
	ld e, a
	ld d, 0
	ld hl, KeyItemSprites
	add hl, de
	ld de, $89A0
	ld bc, 32
	jr LoadGfxBlockToVram
.extraItem:
	sub 6
	swap a
	add a, a
	ld e, a
	ld d, 0
	ld hl, ExtraKeyItemSprites
	add hl, de
	ld de, $89A0
	ld bc, 32
	ld a, BANK_GFX3
	jp LoadGfxBlockBankA

LoadTitleSwordSprites::
	ld hl, TitleSwordSprites
	ld de, $88C0
	ld bc, TitleSwordSpritesEnd - TitleSwordSprites
	jr LoadGfxBlockToVram

LoadOwOverlaySprites::
	ld hl, OwEncounterOverlaySprites
	ld de, $88C0
	ld bc, OwEncounterOverlaySpritesEnd - OwEncounterOverlaySprites
LoadGfxBlockToVram:
	ld a, BANK_GFX
LoadGfxBlockBankA:
	ld [wGfxBankTmp], a
	ldh a, [hCurRomBank]
	push af
	ld a, [wGfxBankTmp]
	SetRomBank
	call MemCopy
	pop af
	SetRomBank
	ret

; Loads floating XP popup digits (0,1,2,3 -> $8500, 5,7 -> $8EE0) for side-scroll scenes
LoadXpPopupDigits::
	ld hl, XpPopupDigitSprites
	ld de, $8500
	ld bc, 128
	call LoadGfxBlockToVram
	; P1 Room 13: Horsehead's extra frames own $8EC0-$8FDF; keep digits 5/7 out of them
	ld a, [wSceneKind]
	and a ; SCENE_PALACE1
	jr nz, .load57
	ld a, [wCurPalace]
	and a
	jr nz, .load57
	ld a, [wCurrentRoom]
	cp 13
	ret z
.load57:
	ld hl, XpPopupDigitSprites + 128
	ld de, $8EE0
	ld bc, 64
	jr LoadGfxBlockToVram

SECTION "BattleOverlayLoader", ROMX, BANK[BANK_GFX]
LoadBattleOverlaySprites::
	ld hl, BattleOverlayASprites
	ld de, $88A0
	ld bc, BattleOverlayASpritesEnd - BattleOverlayASprites
	call MemCopy

	ld hl, BattleOverlayBSprites
	ld de, $8F20
	ld bc, BattleOverlayBSpritesEnd - BattleOverlayBSprites
	call MemCopy

	ld hl, BattleOverlayCSprites
	ld de, $8780
	ld bc, BattleOverlayCSpritesEnd - BattleOverlayCSprites
	call MemCopy

	ld hl, BattleOverlayDSprites
	ld de, $8580
	ld bc, BattleOverlayDSpritesEnd - BattleOverlayDSprites
	jp MemCopy

; Copies 20x16 TitleScreenTilemap from BANK_GFX to TILEMAP0 (called via CallBankGfxHL)
CopyTitleTilemapBankGfx::
	ld hl, TitleScreenTilemap
	ld de, TILEMAP0
	ld b, 16
.rowLp:
	push bc
	ld bc, 20
	call MemCopy
	ld a, e
	add a, 12
	ld e, a
	jr nc, .nc
	inc d
.nc:
	pop bc
	dec b
	jr nz, .rowLp
	ret

; Reads next line from wTitleStoryPtr (in BANK_GFX) into wRowStreamBuf+1.
; Returns B = 0 if $FF end-of-story reached, B = 1 if row buffered.
ReadNextTitleStoryRowBankGfx::
	ld a, [wTitleStoryPtr]
	ld l, a
	ld a, [wTitleStoryPtr + 1]
	ld h, a
	ld a, [hl]
	cp $FF
	jr nz, .notEnd
	ld b, 0
	ret
.notEnd:
	ld de, wRowStreamBuf + 1
	ld b, 18
.chLp:
	ld a, [hli]
	and a
	jr z, .lineDone
	call AsciiToUiTile
	ld [de], a
	inc de
	dec b
	jr nz, .chLp
.skipNul:
	ld a, [hli]
	and a
	jr nz, .skipNul
.lineDone:
	ld a, l
	ld [wTitleStoryPtr], a
	ld a, h
	ld [wTitleStoryPtr + 1], a
	ld b, 1
	ret

SECTION "HudCode2", ROM0

; -----------------------------------------------------------------------------
; InitHudWindow: Initializes HUD split & formats initial top bar (LCD OFF ok)
; -----------------------------------------------------------------------------
InitHudWindow::
	call ClearWindowTilemap
	ld a, 1
	ld [wHudSplitEnabled], a
	ld [wHudDirty], a
	xor a
	ld [wWinTopY], a
	call RebuildHudBuffer
	call BlitHudToVram
	ret

; -----------------------------------------------------------------------------
; ClearWindowTilemap: Fills TILEMAP1 ($9C00..$9FFF) with TILE_SPACE ($A0)
; Safe during LCD OFF or VBlank/force blank
; -----------------------------------------------------------------------------
ClearWindowTilemap::
	ld hl, TILEMAP1
	ld bc, TILEMAP_AREA
	ld a, TILE_SPACE
	jp MemSet

; -----------------------------------------------------------------------------
; RebuildHudBuffer: Formats 2x20 top status bar into wHudBuf if wHudDirty != 0
; -----------------------------------------------------------------------------
RebuildHudBuffer::
	ld a, [wHudDirty]
	and a
	ret z

	; --- Row 0: A<atk> LF<4-bar> L<lif> XP:<4d> ---
	ld hl, wHudBuf
	ld a, TILE_LETTER_A
	ld [hli], a
	ld a, [wAtkLvl]
	add a, TILE_DIGIT0
	ld [hli], a
	ld a, TILE_SPACE
	ld [hli], a
	ld a, TILE_LETTER_A + ('L' - 'A')
	ld [hli], a
	ld a, TILE_LETTER_A + ('F' - 'A')
	ld [hli], a

	; 4 HP bar tiles (each = 2 containers = 32 HP units; 16 per container)
	ld a, [wHp]
	call CalcContainerBoxes ; B = filled boxes (0..8)
	ld a, [wMaxHp]
	call CalcContainerBoxesForVal ; C = max boxes (1..8)
	call WriteBarTiles

	ld a, TILE_SPACE
	ld [hli], a
	ld a, TILE_LETTER_A + ('L' - 'A')
	ld [hli], a
	ld a, [wLifeLvl]
	add a, TILE_DIGIT0
	ld [hli], a
	ld a, TILE_SPACE
	ld [hli], a
	ld a, TILE_LETTER_A + ('X' - 'A')
	ld [hli], a
	ld a, TILE_LETTER_A + ('P' - 'A')
	ld [hli], a
	ld a, TILE_COLON
	ld [hli], a

	ld a, [wXp]
	ld e, a
	ld a, [wXp + 1]
	ld d, a
	call WriteDec4Digits

	; --- Row 1: M<mag> MG<4-bar> <Key><k> NX:<4d> ---
	ld a, TILE_LETTER_A + ('M' - 'A')
	ld [hli], a
	ld a, [wMagLvl]
	add a, TILE_DIGIT0
	ld [hli], a
	ld a, TILE_SPACE
	ld [hli], a
	ld a, TILE_LETTER_A + ('M' - 'A')
	ld [hli], a
	ld a, TILE_LETTER_A + ('G' - 'A')
	ld [hli], a

	ld a, [wMp]
	call CalcContainerBoxes
	ld a, [wMaxMp]
	call CalcContainerBoxesForVal
	call WriteBarTiles

	ld a, TILE_SPACE
	ld [hli], a
	ld a, TILE_KEY_ICON
	ld [hli], a
	ld a, [wKeys]
	cp 9
	jr c, .keyOk
	ld a, 9
.keyOk:
	add a, TILE_DIGIT0
	ld [hli], a
	ld a, TILE_SPACE
	ld [hli], a
	ld a, TILE_LETTER_A + ('N' - 'A')
	ld [hli], a
	ld a, TILE_LETTER_A + ('X' - 'A')
	ld [hli], a
	ld a, TILE_COLON
	ld [hli], a

	ld a, [wNextXp]
	ld e, a
	ld a, [wNextXp + 1]
	ld d, a
	call WriteDec4Digits
	ret

; Input A = stat points (0..128), Output B = box count ceil(A/16) (0..8)
CalcContainerBoxes:
	call CalcContainerBoxesForVal
	ld b, c
	ret

CalcContainerBoxesForVal:
	and a
	jr z, .zero
	add a, 15
	swap a
	and $0F
	cp 8
	jr c, .ok
	ld a, 8
.ok:
	ld c, a
	ret
.zero:
	ld c, 0
	ret

; Writes 4 bar tiles at [HL], B = filled boxes, C = max boxes
WriteBarTiles:
	ld d, 4
.loop:
	ld a, c
	and a
	jr nz, .hasMax
	ld a, TILE_SPACE
	jr .emit
.hasMax:
	dec c
	ld a, c
	and a
	jr z, .singleCap
	dec c
	; 2-box slot available
	ld a, b
	cp 2
	jr c, .chk1
	sub 2
	ld b, a
	ld a, TILE_BAR_2
	jr .emit
.chk1:
	and a
	jr z, .empty2
	dec b
	ld a, TILE_BAR_1
	jr .emit
.empty2:
	ld a, TILE_BAR_0
	jr .emit
.singleCap:
	ld a, b
	and a
	jr z, .empty1
	dec b
	ld a, TILE_BAR_1
	jr .emit
.empty1:
	ld a, TILE_BAR_0
.emit:
	ld [hli], a
	dec d
	jr nz, .loop
	ret

; Converts DE (0..9999) into 4 decimal tile bytes written at [HL++]
; Preserves nothing except HL += 4
WriteDec4Digits::
	push hl
	ld h, d
	ld l, e
	ld de, -1000
	call .digit ; d1000 -> A
	push af
	ld de, -100
	call .digit ; d100
	push af
	ld de, -10
	call .digit ; d10
	push af
	ld a, l
	add a, TILE_DIGIT0
	ld b, a ; d1

	pop af
	ld c, a ; d10
	pop af
	ld d, a ; d100
	pop af
	ld e, a ; d1000
	pop hl

	ld a, e
	ld [hli], a
	ld a, d
	ld [hli], a
	ld a, c
	ld [hli], a
	ld a, b
	ld [hli], a
	ret

.digit:
	ld a, TILE_DIGIT0 - 1
.dloop:
	inc a
	add hl, de
	jr c, .dloop
	; Undo last subtraction: add positive |DE|
	push af
	ld a, l
	sub e
	ld l, a
	ld a, h
	sbc a, d
	ld h, a
	pop af
	ret

; -----------------------------------------------------------------------------
; BlitHudToVram: Copies 40-byte wHudBuf to TILEMAP1 ($9C00 row 0 & $9C20 row 1)
; Fast enough for VBlank (copies 40 bytes) and clears wHudDirty.
; -----------------------------------------------------------------------------
BlitHudToVram::
	ld hl, wHudBuf
	ld de, TILEMAP1
	ld b, 20
.r0:
	ld a, [hli]
	ld [de], a
	inc de
	dec b
	jr nz, .r0

	ld de, TILEMAP1 + 32
	ld b, 20
.r1:
	ld a, [hli]
	ld [de], a
	inc de
	dec b
	jr nz, .r1

	xor a
	ld [wHudDirty], a
	ret

; -----------------------------------------------------------------------------
; AsciiToUiTile: Converts ASCII A into permanent UI tile index ($A0..$DA)
; -----------------------------------------------------------------------------
AsciiToUiTile::
	cp ' '
	jr z, .space
	cp '0'
	jr c, .punct
	cp '9' + 1
	jr c, .digit
	cp 'A'
	jr c, .punct
	cp 'Z' + 1
	jr c, .letter
.punct:
	cp ':'
	jr z, .colon
	cp '-'
	jr z, .dash
	cp '/'
	jr z, .slash
	cp '.'
	jr z, .period
	cp '!'
	jr z, .exclam
	cp '?'
	jr z, .quest
	cp ','
	jr z, .comma
	cp '>'
	jr z, .cursor
	cp '@'
	jr z, .copyright
.space:
	ld a, TILE_SPACE
	ret
.digit:
	sub '0'
	add a, TILE_DIGIT0
	ret
.letter:
	sub 'A'
	add a, TILE_LETTER_A
	ret
.colon:
	ld a, TILE_COLON
	ret
.dash:
	ld a, TILE_DASH
	ret
.slash:
	ld a, TILE_SLASH
	ret
.period:
	ld a, TILE_PERIOD
	ret
.exclam:
	ld a, TILE_EXCLAM
	ret
.quest:
	ld a, TILE_QUESTION
	ret
.comma:
	ld a, TILE_COMMA
	ret
.cursor:
	ld a, TILE_CURSOR
	ret
.copyright:
	ld a, TILE_COPYRIGHT
	ret

; -----------------------------------------------------------------------------
; DrawWinTextAt: Draws 0-terminated ASCII string HL at Window VRAM address DE
; Safe during LCD off or VBlank/Window setup (caller switches ROM bank if needed)
; -----------------------------------------------------------------------------
DrawWinTextAt::
	ld a, [hli]
	and a
	ret z
	call AsciiToUiTile
	ld [de], a
	inc de
	jr DrawWinTextAt

; -----------------------------------------------------------------------------
; DrawWindowBox: Draws bordered UI box at Window row B, col C, width D, height E
; Safe during LCD off (writes directly to TILEMAP1)
; -----------------------------------------------------------------------------
DrawWindowBox::
	; HL = TILEMAP1 + B * 32 + C
	push de
	ld l, b
	ld h, 0
	add hl, hl
	add hl, hl
	add hl, hl
	add hl, hl
	add hl, hl ; *32
	ld b, 0
	add hl, bc
	ld bc, TILEMAP1
	add hl, bc
	pop de ; D = width, E = height

	; Top row
	push hl
	push de
	ld a, TILE_BOX_TL
	ld [hli], a
	ld a, d
	sub 2
	ld b, a
.topMid:
	ld a, TILE_BOX_T
	ld [hli], a
	dec b
	jr nz, .topMid
	ld a, TILE_BOX_TR
	ld [hl], a
	pop de
	pop hl
	ld bc, 32
	add hl, bc

	; Interior rows (E - 2)
	ld a, e
	sub 2
	ld c, a
.midRow:
	push hl
	push de
	ld a, TILE_BOX_L
	ld [hli], a
	ld a, d
	sub 2
	ld b, a
.midFill:
	ld a, TILE_SPACE
	ld [hli], a
	dec b
	jr nz, .midFill
	ld a, TILE_BOX_R
	ld [hl], a
	pop de
	pop hl
	push bc
	ld bc, 32
	add hl, bc
	pop bc
	dec c
	jr nz, .midRow

	; Bottom row
	ld a, TILE_BOX_BL
	ld [hli], a
	ld a, d
	sub 2
	ld b, a
.botMid:
	ld a, TILE_BOX_B
	ld [hli], a
	dec b
	jr nz, .botMid
	ld a, TILE_BOX_BR
	ld [hl], a
	ret

; -----------------------------------------------------------------------------
; RenderBossHealthBar: Draws 8-bar vanilla boss HP meter in upper-left playfield
; when wBossFightState != 0.
; -----------------------------------------------------------------------------
RenderBossHealthBar::
	ld a, [wBossFightState]
	and a
	ret z

	; Compute B = filled bars (0..8) = ceil(wBossCurHp * 8 / wBossMaxHp)
	ld b, 0
	ld a, [wBossCurHp]
	and a
	jr z, .drawBars
	ld l, a
	ld h, 0
	add hl, hl
	add hl, hl
	add hl, hl ; HL = cur * 8
	ld a, [wBossMaxHp]
	and a
	jr z, .drawBars
	ld e, a
	ld d, 0
	dec a
	add a, l
	ld l, a
	jr nc, .noCarry
	inc h
.noCarry:
	; Subtract DE while HL >= DE (up to 8 bars)
.divLoop:
	ld a, h
	cp d
	jr c, .drawBars
	jr nz, .doSub
	ld a, l
	cp e
	jr c, .drawBars
.doSub:
	ld a, l
	sub e
	ld l, a
	ld a, h
	sbc d
	ld h, a
	inc b
	ld a, b
	cp 8
	jr c, .divLoop

.drawBars:
	ld c, b ; C = total bars (0..8)
	; Top 4 bars (bars 5..8): max(0, C - 4)
	ld a, c
	sub 4
	jr nc, .topOk
	xor a
.topOk:
	add a, a ; *2 for 8x16 tile index
	add a, SPR_BOSS_BAR_0
	ld b, 4 + OAM_X_OFS
	ld d, 20 + OAM_Y_OFS
	ld e, 0
	call PushOamSprite

	; Bottom 4 bars (bars 1..4): min(4, C)
	ld a, c
	cp 4
	jr c, .botOk
	ld a, 4
.botOk:
	add a, a
	add a, SPR_BOSS_BAR_0
	ld b, 4 + OAM_X_OFS
	ld d, 36 + OAM_Y_OFS
	ld e, 0
	jp PushOamSprite
