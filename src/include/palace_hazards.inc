; Palace-only controllers and projectiles. Called with A = type and
; wCurActorPtr still pointing at the controller during AddActor.
UpdatePalaceHazard:
	cp ENT_ORB_SHOOTER
	jr z, FirePalaceOrb
	cp ENT_ENERGY_ORB
	jp z, MovePalaceOrb
	cp ENT_BLOCK_GEN
	jp z, GeneratePalaceBlock
	cp ENT_FALL_BLOCK
	jp z, FallPalaceBlock
	cp ENT_GP_BARRIER
	jp z, UpdatePalaceBarrier
	ret

; DE = actor X, B = feet Y
ReadHazardPosition:
	ld de, ACT_XLO
	call GetCurPtrPlusDE
	ld a, [hli]
	ld e, a
	ld a, [hli]
	ld d, a
	ld b, [hl]
	ret

; Bank 4 $9BDD. One opportunity per 32 updates, only toward the
; shooter's open side and within its eight 16-pixel distance bands.
FirePalaceOrb:
	call ReadCurActorAnim
	and 31
	ret nz
	ld de, ACT_PARAM
	call GetCurPtrPlusDE
	ld c, [hl]
	call ReadHazardPosition
	bit 0, c
	jr nz, .left
	ld a, [wLinkX]
	sub e
	ld l, a
	ld a, [wLinkX + 1]
	sbc d
	jr .range
.left:
	ld a, [wLinkX]
	ld l, a
	ld a, e
	sub l
	ld l, a
	ld a, [wLinkX + 1]
	ld h, a
	ld a, d
	sbc h
.range:
	and a
	ret nz
	ld a, l
	sub 20
	cp 128
	ret nc
	and $70
	swap a
	add a, a
	push af
	push bc
	ld c, 0 ; both directions use the magic projectile class
	ld a, ENT_ENERGY_ORB
	call AddActor
	pop bc
	pop af
	ld e, a
	ld d, 0
	ld a, h
	or l
	ret z
	push hl
	ld hl, .speeds
	add hl, de
	ld a, [hli]
	ld b, [hl]
	pop hl
	ld de, ACT_VX
	add hl, de
	ld [hli], a
	ld [hl], b
	ld de, ACT_FACING - ACT_VY
	add hl, de
	ld [hl], c
	ret
.speeds:
	; 4.4 fixed-point X/Y. Steeper shots for Link at close range.
	; Adjust the vertical component for the compressed DMG room height.
	db 8,19, 12,17, 15,15, 17,13, 18,11, 19,10, 20,9, 21,8

MovePalaceOrb:
	ld de, ACT_XSUB
	call GetCurPtrPlusDE
	push hl
	ld de, ACT_VX
	call GetCurPtrPlusDE
	ld a, [hli]
	ld b, [hl]
	pop hl
	add [hl]
	ld c, a
	and 15
	ld [hli], a
	ld a, b
	add [hl]
	ld b, a
	and 15
	ld [hl], a
	ld a, b
	swap a
	and 15
	ld de, ACT_Y
	call GetCurPtrPlusDE
	add [hl]
	cp 144
	jp nc, KillCurActorSilent
	ld [hl], a
	ld a, c
	swap a
	and 15
	ld b, a
	call ReadCurActorFacing
	and a
	jr z, .move
	xor a
	sub b
	ld b, a
.move:
	call AddSignedBToActorX
	call ReadHazardPosition
	dec b
	call GetCollisionAtPixel
	cp COLL_SOLID
	jp z, KillCurActorSilent
	jp CheckBoltHitsLinkShieldOrBody

; Bank 4 $AB98. Pick one of ten aligned columns in page 1 every
; 16 updates. Limit generation to the vicinity of the source.
GeneratePalaceBlock:
	call ReadCurActorAnim
	and 15
	ret nz
	ld a, [wLinkX + 1]
	cp 1
	jr z, .spawn
	cp 2
	ret nz
	ld a, [wLinkX]
	cp 64
	ret nc
.spawn:
	ld c, 6
.retry:
	call GetBattleRngByte
	and $F0
	cp $60
	jr nc, .column
	dec c
	jr nz, .retry
	ret
.column:
	ld e, a
	ld d, 1
	ld b, 16
	call GetCollisionAtPixel
	cp COLL_SOLID
	ret z
	ld a, ENT_FALL_BLOCK
	ld c, 0
	jp AddActor

FallPalaceBlock:
	; A sword strike shatters an airborne block. A landed block uses
	; normal palace terrain and the existing glove/break rules.
	ld a, [wSwordBoxAct]
	and a
	jr z, .touch
	call CheckSwordBoxOverlapActor
	jr c, .shatter
.touch:
	call CheckPlayerTouchesActor16
	jr nc, .fall
	ld b, 10
	call ApplyEnemyHitToLink
.shatter:
	call KillCurActorSilent
	ld a, SFX_CLINK
	jp PlaySfx
.fall:
	call ReadHazardPosition
	call GetCollisionAtPixel
	cp COLL_SOLID
	jr z, .land
	ld de, ACT_Y
	call GetCurPtrPlusDE
	inc [hl]
	call ReadCurActorAnim
	cp 8
	ret c
	ld de, ACT_Y
	call GetCurPtrPlusDE
	ld a, [hl]
	and 15
	ret z
	inc [hl]
	ret
.land:
	ld a, b
	cp 32
	jp c, KillCurActorSilent
	ld a, [wTilePatchPending]
	and a
	ret nz
	ld a, b
	sub 16
	ld b, a
	call LandPalaceBlock
	jp KillCurActorSilent

; Bank 5 $A234. The gate is in the entrance room. It starts opening
; when the six crystals are placed and Link reaches X=$C0.
UpdatePalaceBarrier:
	ld a, [wPalacesCleared]
	and $3F
	cp $3F
	jr nz, .block
	ld a, [wLinkX + 1]
	and a
	jp nz, KillCurActorSilent
	ld a, [wLinkX]
	cp $C0
	ret c
	ld de, ACT_STATE
	call GetCurPtrPlusDE
	inc [hl]
	ld a, [hl]
	cp 24
	jp nc, KillCurActorSilent
	cp 1
	ret nz
	ld a, SFX_LEVELUP ; NES 5:$A257 writes $EC=$40 (shared with SFX_LEVELUP)
	jp PlaySfx
.block:
	ld a, [wLinkX + 1]
	and a
	ret z
	ld a, 1
	ld [wLinkX + 1], a
	xor a
	ld [wLinkX], a
	ld [wLinkXSub], a
	ld [wLinkVelXLo], a
	ld [wLinkVelXHi], a
	ld de, ACT_STATE
	call GetCurPtrPlusDE
	ld a, [hl]
	and a
	ret nz
	inc [hl]
	ld hl, MsgGpSealed
	jp TriggerDialogWorld

DrawPalaceShooter:
	push de
	ld de, ACT_PARAM
	call GetCurPtrPlusDE
	ld a, [hl]
	pop de
	ld e, 0
	and a
	jr z, .draw
	ld e, OAM_XFLIP
.draw:
	ld a, SPR_HAZARD
	jp PushOamSprite

DrawPalaceOrb:
	push de
	call ReadCurActorAnim
	pop de
	ld e, 0
	bit 1, a
	jr z, .draw
	ld e, OAM_PAL1
.draw:
	ld a, SPR_HAZARD + 2
	jp PushOamSprite

DrawFallingBlock:
	ld e, 0
	ld a, SPR_HAZARD
	call PushOamSprite
	ld a, b
	add 8
	ld b, a
	ld a, SPR_HAZARD + 2
	jp PushOamSprite

DrawPalaceBarrier:
	; Retract one segment every four updates after activation.
	push de
	ld de, ACT_STATE
	call GetCurPtrPlusDE
	ld a, [hl]
	and $1C
	add a, a
	add a, a
	ld h, a
	pop de
	ld a, d
	sub h
	ret c
	ret z
	ld d, a
	push de
	call ReadCurActorAnim
	and 4
	rrca
	add SPR_HAZARD
	ld c, a
	pop de
	ld e, 0
.loop:
	ld a, c
	call PushOamSprite
	ld a, d
	sub 16
	ret c
	ld d, a
	jr nz, .loop
	ret
