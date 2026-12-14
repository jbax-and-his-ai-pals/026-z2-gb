include "hardware.inc"
include "macros.inc"
include "constants.inc"

; =============================================================================
; Player RPG State & Persistent Progress (WRAM0)
; =============================================================================
SECTION "RpgStatsVars", WRAM0
wSaveSlot::       db ; 0..2
wSramStart::
wAtkLvl::         db ; 1..8
wMagLvl::         db ; 1..8
wLifeLvl::        db ; 1..8
wHp::             db ; Current HP (0..128)
wMaxHp::          db ; Max HP (64..128, 16 per container)
wMp::             db ; Current MP (0..128)
wMaxMp::          db ; Max MP (64..128, 16 per container)
wXp::             dw ; 16-bit Experience Points (0..9999)
wKeys::           db ; Palace keys held (0..9)
wLives::          db ; Remaining lives (0..9)
wSpellsUnlocked:: db ; Bitmask: SPELL_BIT_*
wHasCandle::      db ; 1 if collected Palace 1 Candle
wPalace1Clear::   db ; 1 if Horsehead defeated / Crystal placed
wOwX::            db ; Saved Overworld tile X (0..63)
wOwY::            db ; Saved Overworld tile Y (0..74)
wOwWorld::        db ; 0=WH, 1=DM, 2=EH, 3=MI
wHasHammer::      db ; 1 if collected Hammer in Death Mountain
wBrokenBoulders:: db ; Bitmask of shattered boulders (bits 0..4 and 7) + secret P-bags (5..6)
wHasDownthrust::  db ; 1 if Downthrust learned from Mido Sword Master
wHasUpthrust::    db ; 1 if Upthrust learned from Darunia Sword Master
wKeyItems::       dw ; 16-bit key items bitmask (Glove, Raft, Boots, Flute, Cross, MagicKey, Trophy, Med, Water, Child, Letter, Mirror, Clear)
wPalacesCleared:: db ; Bits 0..6 = P1..P6 + GP
wContainersFound:: db ; Bits 0..3 = Heart Containers, 4..7 = Magic Containers
wDollsFound::     db ; Bits 0..7 = 1-Up Dolls
wTownFlags::      dw ; Quest/Bridge/Hidden Town flags
wUnlockedDoors::  ds 24 ; 192 unique palace door bits (covers all 181 palace rooms)
wCollectedItems:: ds 24 ; 192 unique palace item bits (covers all 181 palace rooms)
wUniqueBagsFound:: db ; Persistent P-bag bits (0..7) in unique caves/biomes
wSramEnd::
; Transient (not persisted to SRAM)
wNextXp::         dw ; Cached next-level threshold
wActiveBuffs::    db ; Bitmask: BUFF_*
wBuffTimer::      db ; Reserved buff timer
wPendingLevelUp:: db ; 1 when XP reaches threshold
wPendingXp::      dw ; Queued XP to tick into wXp gradually (10/frame or 1/frame)
wThunderCast::    db ; 1 if THUNDER cast in current room (breaks Thunderbird shield)
wCurPalace::      db ; 0..6 = Palace 1..6 + Great Palace
wXpStealPending:: db ; XP still to drain, 1 per frame (NES $05E8, set by steal-bit enemy contact)

SECTION "SramCode", ROM0

; -----------------------------------------------------------------------------
; InitNewSaveSlot: Resets player stats for a fresh Zelda II quest
; -----------------------------------------------------------------------------
InitNewSaveSlot::
	ld a, 1
	ld [wAtkLvl], a
	ld [wMagLvl], a
	ld [wLifeLvl], a
	ld a, 64
	ld [wHp], a
	ld [wMaxHp], a
	ld [wMp], a
	ld [wMaxMp], a
	xor a
	ld [wXp], a
	ld [wXp + 1], a
	ld [wKeys], a
	ld [wSpellsUnlocked], a
	ld [wActiveBuffs], a
	ld [wBuffTimer], a
	ld [wHasCandle], a
	ld [wPalace1Clear], a
	ld hl, wUnlockedDoors
	ld bc, wSramEnd - wUnlockedDoors
	xor a
	call MemSet
	ld [wActiveBuffs], a
	ld [wBuffTimer], a
	ld [wPendingLevelUp], a
	ld [wPendingXp], a
	ld [wPendingXp + 1], a
	ld [wThunderCast], a
	ld [wCurPalace], a
	ld a, 3
	ld [wLives], a
	ld a, OW_NORTH_CASTLE_X
	ld [wOwX], a
	ld a, OW_NORTH_CASTLE_Y
	ld [wOwY], a
	xor a
	ld [wOwWorld], a
	ld [wHasHammer], a
	ld [wBrokenBoulders], a
	ld [wHasDownthrust], a
	ld [wHasUpthrust], a
	ld [wKeyItems], a
	ld [wKeyItems + 1], a
	ld [wPalacesCleared], a
	ld [wContainersFound], a
	ld [wDollsFound], a
	ld [wTownFlags], a
	ld [wTownFlags + 1], a
	call RefreshNextXpTarget
	ld a, 1
	ld [wHudDirty], a
	ret

; -----------------------------------------------------------------------------
; RefreshNextXpTarget: Sets wNextXp to lowest of the next ATK/MAG/LIFE thresholds
; -----------------------------------------------------------------------------
RefreshNextXpTarget::
	ldh a, [hCurRomBank]
	push af
	ld a, BANK_WORLD
	SetRomBank

	; Default to LIFE threshold (cheapest early game)
	ld a, [wLifeLvl]
	call GetXpNeedFromLife
	push de ; DE = min so far

	ld a, [wMagLvl]
	call GetXpNeedFromMagic
	pop hl
	call MinU16_HL_DE
	push hl

	ld a, [wAtkLvl]
	call GetXpNeedFromAtk
	pop hl
	call MinU16_HL_DE

	ld a, l
	ld [wNextXp], a
	ld a, h
	ld [wNextXp + 1], a

	pop af
	SetRomBank
	ret

; HL = min(HL, DE) unsigned 16-bit
MinU16_HL_DE:
	ld a, d
	cp h
	jr c, .takeDE ; D < H -> take DE
	ret nz        ; D > H -> keep HL
	ld a, e
	cp l
	ret nc        ; E >= L -> keep HL
.takeDE:
	ld h, d
	ld l, e
	ret

; Input A = level (1..8), Output DE = XP needed (BANK_WORLD must be mapped)
GetXpNeedFromAtk::
	ld hl, XpTableAttack
	jr LookupXpWord
GetXpNeedFromMagic::
	ld hl, XpTableMagic
	jr LookupXpWord
GetXpNeedFromLife::
	ld hl, XpTableLife
LookupXpWord:
	dec a
	cp 8
	jr c, .ok
	ld a, 7
.ok:
	add a, a
	ld e, a
	ld d, 0
	add hl, de
	ld e, [hl]
	inc hl
	ld d, [hl]
	ret

; ROM0 helpers for banked UI code:
; Input B = spell index (0..7) -> Output C = MP cost from SpellCostMatrix[spell*8 + (wMagLvl-1)]
GetSpellCostROM0::
	ldh a, [hCurRomBank]
	push af
	ld a, BANK_WORLD
	SetRomBank
	ld a, b
	and 7
	add a, a
	add a, a
	add a, a ; * 8
	ld b, a
	ld a, [wMagLvl]
	dec a
	and 7
	add a, b
	ld e, a
	ld d, 0
	ld hl, SpellCostMatrix
	add hl, de
	ld c, [hl]
	pop af
	SetRomBank
	ret

; Input B = raw damage -> Output A = scaled damage (max(1, (raw * LifeDefenseTable[wLifeLvl-1]) >> 8))
ScaleDamageByLifeLvlROM0::
	ld a, [wLifeLvl]
	cp 2
	jr nc, .scale
	ld a, b
	and a
	ret nz
	ld a, 1
	ret
.scale:
	ldh a, [hCurRomBank]
	push af
	ld a, BANK_WORLD
	SetRomBank
	ld a, [wLifeLvl]
	dec a
	and 7
	ld e, a
	ld d, 0
	ld hl, LifeDefenseTable
	add hl, de
	ld c, [hl] ; multiplier (1..255)
	pop af
	SetRomBank
	; HL = B * C
	ld hl, 0
	ld e, c
	ld d, 0
	ld a, b
	and a
	jr z, .min1
.mulLp:
	add hl, de
	dec a
	jr nz, .mulLp
	ld a, h
	and a
	ret nz
.min1:
	ld a, 1
	ret

; Called when user presses B to decline Level-Up: advances wNextXp to next higher threshold > wXp
RefreshNextXpAfterDeclineROM0::
	ldh a, [hCurRomBank]
	push af
	ld a, BANK_WORLD
	SetRomBank
	ld bc, 9999 ; best candidate > wXp
	ld a, [wLifeLvl]
	cp 8
	jr nc, .chkMag
	call GetXpNeedFromLife
	call .tryCand
.chkMag:
	ld a, [wMagLvl]
	cp 8
	jr nc, .chkAtk
	call GetXpNeedFromMagic
	call .tryCand
.chkAtk:
	ld a, [wAtkLvl]
	cp 8
	jr nc, .storeNext
	call GetXpNeedFromAtk
	call .tryCand
.storeNext:
	ld a, c
	ld [wNextXp], a
	ld a, b
	ld [wNextXp + 1], a
	pop af
	SetRomBank
	ret
.tryCand:
	; Keep DE if DE > wXp and DE < BC
	ld a, [wXp + 1]
	cp d
	jr c, .gtXp
	ret nz
	ld a, [wXp]
	cp e
	ret nc
.gtXp:
	ld a, d
	cp b
	jr c, .takeCand
	ret nz
	ld a, e
	cp c
	ret nc
.takeCand:
	ld b, d
	ld c, e
	ret

; Input A = stat (0=Atk, 1=Mag, 2=Life), B = level (1..8) -> Output DE = XP needed
GetXpNeedByStatROM0::
	ld c, a
	ldh a, [hCurRomBank]
	push af
	ld a, BANK_WORLD
	SetRomBank
	ld a, c
	and a
	jr z, .atk
	cp 1
	jr z, .mag
	ld a, b
	call GetXpNeedFromLife
	jr .done
.atk:
	ld a, b
	call GetXpNeedFromAtk
	jr .done
.mag:
	ld a, b
	call GetXpNeedFromMagic
.done:
	pop af
	SetRomBank
	ret

; -----------------------------------------------------------------------------
; AddXp: Queues DE XP into wPendingXp (clamped to 9999) for gradual tick-up
; -----------------------------------------------------------------------------
AddXp::
	ld a, d
	or e
	ret z
	ld a, [wPendingXp]
	ld l, a
	ld a, [wPendingXp + 1]
	ld h, a
	add hl, de
	; Clamp at 9999 ($270F)
	ld a, h
	cp HIGH(9999)
	jr c, .store
	jr nz, .clamp
	ld a, l
	cp LOW(9999)
	jr c, .store
.clamp:
	ld hl, 9999
.store:
	ld a, l
	ld [wPendingXp], a
	ld a, h
	ld [wPendingXp + 1], a
	ret

; -----------------------------------------------------------------------------
; UpdatePendingXp: Transfers 10 XP/frame (or 1 if < 10) from wPendingXp to wXp
; -----------------------------------------------------------------------------
UpdatePendingXp::
	; NES $D477: drain 1 XP per frame after a steal-bit enemy hit (floors at 0)
	ld a, [wXpStealPending]
	and a
	jr z, .noSteal
	dec a
	ld [wXpStealPending], a
	ld de, 1
	call SubtractXp
	ldh a, [hGlobalFrame]
	and 1
	jr nz, .noSteal
	ld a, SFX_CURSOR
	call PlaySfx
.noSteal:
	ld a, [wPendingXp]
	ld l, a
	ld a, [wPendingXp + 1]
	ld h, a
	or l
	ret z

	; NES parity: transfer 10 if >= 10, else 1
	ld a, h
	and a
	jr nz, .step10
	ld a, l
	cp 10
	jr nc, .step10
	ld de, 1
	jr .apply
.step10:
	ld de, 10
.apply:
	ld a, l
	sub e
	ld [wPendingXp], a
	ld a, h
	sbc a, d
	ld [wPendingXp + 1], a

	call ApplyXpStepDE
	ldh a, [hGlobalFrame]
	and 1
	ret nz
	ld a, SFX_CURSOR
	jp PlaySfx

; -----------------------------------------------------------------------------
; FlushPendingXp: Immediately transfers all wPendingXp into wXp
; -----------------------------------------------------------------------------
FlushPendingXp::
	call FlushDeathPoofXp
	ld a, [wPendingXp]
	ld e, a
	ld a, [wPendingXp + 1]
	ld d, a
	or e
	ret z
	xor a
	ld [wPendingXp], a
	ld [wPendingXp + 1], a
	; fall through to ApplyXpStepDE

; -----------------------------------------------------------------------------
; ApplyXpStepDE: Adds DE XP to wXp (clamped to 9999) and flags wPendingLevelUp
; -----------------------------------------------------------------------------
ApplyXpStepDE:
	ld a, [wXp]
	ld l, a
	ld a, [wXp + 1]
	ld h, a
	add hl, de
	; Clamp at 9999 ($270F)
	ld de, 9999
	ld a, h
	cp HIGH(9999)
	jr c, .store
	jr nz, .clamp
	ld a, l
	cp LOW(9999)
	jr c, .store
.clamp:
	ld hl, 9999
.store:
	ld a, l
	ld [wXp], a
	ld a, h
	ld [wXp + 1], a

	; Compare wXp vs wNextXp: if wXp >= wNextXp and any stat < 8, flag level up
	ld a, [wAtkLvl]
	cp 8
	jr c, .canLvl
	ld a, [wMagLvl]
	cp 8
	jr c, .canLvl
	ld a, [wLifeLvl]
	cp 8
	jr nc, .chk9000OneUp
.canLvl:
	ld a, [wNextXp + 1]
	cp h
	jr c, .trigger
	jr nz, .done
	ld a, [wNextXp]
	cp l
	jr c, .trigger
	jr nz, .done
.trigger:
	ld a, 1
	ld [wPendingLevelUp], a
.done:
	ld a, 1
	ld [wHudDirty], a
	ret
.chk9000OneUp:
	; At Lv 8/8/8, every 9000 XP awards a 1-Up!
	ld a, h
	cp HIGH(9000)
	jr c, .done
	jr nz, .grant1Up
	ld a, l
	cp LOW(9000)
	jr c, .done
.grant1Up:
	ld de, 9000
	call SubtractXp
	ld a, [wLives]
	cp 9
	jr nc, .done
	inc a
	ld [wLives], a
	ld a, SFX_LEVELUP
	call PlaySfx
	jr .done

; -----------------------------------------------------------------------------
; SubtractXp: Subtracts DE from wXp (floors at 0)
; -----------------------------------------------------------------------------
SubtractXp::
	ld a, [wXp]
	sub e
	ld [wXp], a
	ld a, [wXp + 1]
	sbc a, d
	jr nc, .ok
	xor a
	ld [wXp], a
.ok:
	ld [wXp + 1], a
	ld a, 1
	ld [wHudDirty], a
	ret

; -----------------------------------------------------------------------------
; GetAttackPower: Returns current attack damage in A based on wAtkLvl (1..8)
; -----------------------------------------------------------------------------
GetAttackPower::
	ldh a, [hCurRomBank]
	push af
	ld a, BANK_WORLD
	SetRomBank
	ld a, [wAtkLvl]
	dec a
	and 7
	ld e, a
	ld d, 0
	ld hl, AtkPowerTable
	add hl, de
	ld b, [hl]
	pop af
	SetRomBank
	ld a, b
	ret

; -----------------------------------------------------------------------------
; ApplyFullRestore: Refills HP and MP to Max
; -----------------------------------------------------------------------------
ApplyFullRestore::
	ld a, [wMaxHp]
	ld [wHp], a
	ld a, [wMaxMp]
	ld [wMp], a
	ld a, 1
	ld [wHudDirty], a
	ret

; -----------------------------------------------------------------------------
; SRAM Save / Load / Erase ($A000..$BFFF, MBC5 SRAM)
; Slot address = $A000 + wSaveSlot * 128
; -----------------------------------------------------------------------------
GetSlotSramAddr:
	ld a, [wSaveSlot]
	and 3
	cp 3
	jr c, .ok
	xor a
.ok:
	srl a
	ld l, 0
	jr nc, .lo0
	ld l, $80
.lo0:
	add $A0
	ld h, a
	ret

SaveToSram::
	call FlushPendingXp
	ld a, RAMG_SRAM_ENABLE
	ld [rRAMG], a
	call GetSlotSramAddr
	push hl
	ld a, SRAM_MAGIC_0
	ld [hli], a
	ld a, SRAM_MAGIC_1
	ld [hli], a

	ld de, wSramStart
	ld b, wSramEnd - wSramStart
	xor a
	ld c, a ; C = checksum accumulator
.wrLoop:
	ld a, [de]
	inc de
	ld [hli], a
	add a, c
	ld c, a
	dec b
	jr nz, .wrLoop

	ld a, c
	xor $A5
	ld [hl], a
	pop hl
	xor a
	ld [rRAMG], a
	ret

; Reads slot A (0..2) into current stats (restoring wSaveSlot = A).
; Returns Carry clear if valid save exists, Carry set if empty/corrupt.
LoadFromSram::
	ld [wSaveSlot], a
	ld a, RAMG_SRAM_ENABLE
	ld [rRAMG], a
	call GetSlotSramAddr
	ld a, [hli]
	cp SRAM_MAGIC_0
	jr nz, .invalid
	ld a, [hli]
	cp SRAM_MAGIC_1
	jr nz, .invalid

	push hl
	ld b, wSramEnd - wSramStart
	xor a
	ld c, a
.chkLoop:
	ld a, [hli]
	add a, c
	ld c, a
	dec b
	jr nz, .chkLoop
	ld a, c
	xor $A5
	cp [hl]
	pop hl
	jr nz, .invalid

	; Valid! Copy payload into WRAM stats
	ld de, wSramStart
	ld b, wSramEnd - wSramStart
.rdLoop:
	ld a, [hli]
	ld [de], a
	inc de
	dec b
	jr nz, .rdLoop

	xor a
	ld [rRAMG], a
	ld [wActiveBuffs], a
	ld [wBuffTimer], a
	ld [wPendingLevelUp], a
	ld [wPendingXp], a
	ld [wPendingXp + 1], a
	call RefreshNextXpTarget
	ld a, 1
	ld [wHudDirty], a
	and a ; Clear carry
	ret

.invalid:
	xor a
	ld [rRAMG], a
	scf
	ret

; Peeks slot A (0..2) without clobbering WRAM player stats:
; Returns Carry clear & B = wAtkLvl if valid, Carry set if empty.
PeekSramSlot::
	ld c, a
	ld a, [wSaveSlot]
	push af
	ld a, c
	ld [wSaveSlot], a
	ld a, RAMG_SRAM_ENABLE
	ld [rRAMG], a
	call GetSlotSramAddr
	ld a, [hli]
	cp SRAM_MAGIC_0
	jr nz, .empty
	ld a, [hli]
	cp SRAM_MAGIC_1
	jr nz, .empty
	ld b, [hl] ; wAtkLvl
	push bc
	ld b, wSramEnd - wSramStart
	xor a
	ld c, a
.chk:
	ld a, [hli]
	add a, c
	ld c, a
	dec b
	jr nz, .chk
	ld a, c
	xor $A5
	cp [hl]
	pop bc
	jr nz, .empty

	xor a
	ld [rRAMG], a
	pop af
	ld [wSaveSlot], a
	and a
	ret

.empty:
	xor a
	ld [rRAMG], a
	pop af
	ld [wSaveSlot], a
	scf
	ret

EraseSramSlot::
	ld [wSaveSlot], a
	ld a, RAMG_SRAM_ENABLE
	ld [rRAMG], a
	call GetSlotSramAddr
	xor a
	ld [hli], a
	ld [hli], a
	ld [rRAMG], a
	ret
