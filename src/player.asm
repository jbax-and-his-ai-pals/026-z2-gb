include "hardware.inc"
include "macros.inc"
include "constants.inc"
include "audio.inc"

; =============================================================================
; Player WRAM State
; =============================================================================
SECTION "PlayerVars", WRAM0
wLinkX::            dw ; 16-bit world X (left edge of 16x32 body)
wLinkXSub::          db ; Fractional X (0..255)
wLinkVelXLo::       db ; Signed 8.8 horizontal velocity
wLinkVelXHi::       db
wLinkY::            db ; World Y of Link's feet
wLinkYSub:          db ; Fractional Y (0..255)
wLinkVelYLo::       db ; Signed 8.8 vertical velocity
wLinkVelYHi::       db
wLinkPrevY:         db ; Previous frame Y (for one-way platforms)
wLinkGrounded::     db ; 1 if standing on floor/platform, 0 if airborne
wLinkFacing::       db ; 0 = right, 1 = left
wLinkState::        db ; LSTATE_*
wLinkStabTimer::    db ; Countdown frames during stab
wLinkAnimTimer::    db ; Walk cycle counter
wSwordStance::      db ; SWORD_* visual stance
wLinkIFrames::      db ; Post-hit invulnerability frames
wLinkKnockback:     db ; Knockback steering lock frames
wNeedsRespawn::     db ; 1 if Link fell into a pit or died
wPendingRoomChange:: db ; 1=Palace room/elev, 2=Exit to Overworld
wNextRoom::         db ; Target ROOM_* ID
wExitDir::          db ; 1=L, 2=D, 3=U, 4=R (for room connectivity spawn)
wRoomEdgeCooldown:  db ; Prevents instant re-triggering on room entry
wLastExitSide::     db ; 0=left edge exit, 1=right edge exit
wElevState::        db ; ELEV_* (0=idle, 1=exit down, 2=exit up, 3=enter down, 4=enter up)
wElevX::            dw ; 16-bit world X of active elevator (left edge)
wElevY::            db ; Current world Y of active elevator floor
wElevTargetY::      db ; Target world Y for ELEV_ENTER_*
wElevSoundTimer:    db ; Frame countdown for looping SFX_ELEVATOR

; =============================================================================
; Player Engine (ROM0)
; =============================================================================
SECTION "PlayerCode", ROM0

InitPlayer::
	ld de, LINK_START_X
	ld b, LINK_START_Y
	ld hl, 0
	jr ResetPlayerState

; Initializes Link at DE = X, B = Y, HL = CamX
; TryVerticalExit: A = linked room ($FF = none), C = exit dir (7 = pit drop, 8 = fly up).
; Palaces only. Queues the room change, keeping Link's X within the NES screen, his
; facing and active spells. Carry set if queued.
TryVerticalExit:
	cp $FF
	jr z, .no
	ld b, a
	ld a, [wSceneKind]
	and a ; SCENE_PALACE1
	jr nz, .no
	ld a, b
	ld [wNextRoom], a
	ld a, c
	ld [wExitDir], a
	cp 7
	ld a, [wConnDownScr]
	jr z, .gotScr
	ld a, [wConnUpScr]
.gotScr:
	ld [wTargetElevScr], a
	ld a, [wLinkX]
	ld [wVertExitX], a
	ld a, [wLinkFacing]
	ld [wVertExitFacing], a
	ld a, [wActiveBuffs]
	ld [wVertExitBuffs], a
	ld a, 1
	ld [wPendingRoomChange], a
	scf
	ret
.no:
	and a
	ret

InitPlayerAtPos::
	jr ResetPlayerState

ResetPlayerState:
	ld a, e
	ld [wLinkX], a
	ld a, d
	ld [wLinkX + 1], a
	ld a, b
	ld [wLinkY], a
	ld [wLinkPrevY], a
	ld a, l
	ld [wCamX], a
	ld a, h
	ld [wCamX + 1], a

	xor a
	ld [wLinkXSub], a
	ld [wLinkVelXLo], a
	ld [wLinkVelXHi], a
	ld [wLinkYSub], a
	ld [wLinkVelYLo], a
	ld [wLinkVelYHi], a
	ld [wLinkFacing], a
	ld [wLinkState], a
	ld [wLinkStabTimer], a
	ld [wLinkAnimTimer], a
	ld [wSwordStance], a
	ld [wLinkIFrames], a
	ld [wLinkKnockback], a
	ld [wNeedsRespawn], a
	ld [wPendingRoomChange], a
	ld [wRauruHealState], a
	ld [wRauruHealMode], a
	ld [wCrystalSeqState], a
	ld [wCrystalSeqTimer], a
	ld [wCrystalTargetY], a
	ld [wExitDir], a
	ld [wElevState], a
	ld [wElevSoundTimer], a
	ld a, 12
	ld [wRoomEdgeCooldown], a

	ld a, 1
	ld [wLinkGrounded], a
	ret

; -----------------------------------------------------------------------------
; BouncePlayer: Pogo bounce when Link Down-Thrust hits an enemy
; -----------------------------------------------------------------------------
BouncePlayer::
	xor a
	ld [wLinkGrounded], a
	ld [wLinkYSub], a
	ld a, LOW(-$0280)
	ld [wLinkVelYLo], a
	ld a, HIGH(-$0280)
	ld [wLinkVelYHi], a
	ld a, SFX_JUMP
	jp PlaySfx

; -----------------------------------------------------------------------------
; DamageLink: Inflicts A raw damage onto Link, attacker on C (0=left, 1=right)
; -----------------------------------------------------------------------------
DamageLink::
	ld b, a
	ld a, [wLinkIFrames]
	and a
	ret nz

	; Scale incoming damage by wLifeLvl defense table, then halve if SHIELD active
	push bc
	call ScaleDamageByLifeLvlROM0
	pop bc
	ld b, a
	ld a, [wActiveBuffs]
	bit BUFF_SHIELD, a
	ld a, b
	jr z, .apply
	srl a
	jr nz, .apply
	ld a, 1
.apply:
	ld b, a
	ld a, [wHp]
	sub b
	jr z, .dead
	jr c, .dead
	ld [wHp], a
	jr .knockback
.dead:
	xor a
	ld [wHp], a
	ld a, 1
	ld [wNeedsRespawn], a
.knockback:
	ld a, 45
	ld [wLinkIFrames], a
	ld a, 12
	ld [wLinkKnockback], a
	ld a, 1
	ld [wHudDirty], a

	; Knock away from attacker C (0=left -> push right, 1=right -> push left)
	ld a, c
	and a
	jr nz, .pushL
	ld a, LOW($0120)
	ld [wLinkVelXLo], a
	ld a, HIGH($0120)
	ld [wLinkVelXHi], a
	jr .hop
.pushL:
	ld a, LOW(-$0120)
	ld [wLinkVelXLo], a
	ld a, HIGH(-$0120)
	ld [wLinkVelXHi], a
.hop:
	xor a
	ld [wLinkGrounded], a
	ld a, LOW(-$01C0)
	ld [wLinkVelYLo], a
	ld a, HIGH(-$01C0)
	ld [wLinkVelYHi], a
	ld a, SFX_HURT
	jp PlaySfx

; -----------------------------------------------------------------------------
; UpdatePlayer: Reads joypad state and updates Link movement, combat, transitions
; -----------------------------------------------------------------------------
UpdatePlayer::
	ld a, [wCrystalSeqState]
	and a
	ret nz ; Freeze Link during Crystal Shrine cutscene
	ld a, [wRauruHealState]
	and a
	jp nz, UpdateRauruHealSequenceTrampoline
	ld a, [wElevState]
	and a
	jp nz, UpdateElevatorRide

	ld a, [wLinkY]
	ld [wLinkPrevY], a

	ld a, [wLinkIFrames]
	and a
	jr z, .noIDec
	dec a
	ld [wLinkIFrames], a
.noIDec:
	ld a, [wLinkKnockback]
	and a
	jr z, .noKDec
	dec a
	ld [wLinkKnockback], a
.noKDec:
	ld a, [wRoomEdgeCooldown]
	and a
	jr z, .noCDec
	dec a
	ld [wRoomEdgeCooldown], a
.noCDec:
	; FAIRY buff persists until room/screen exit (NES parity)

	call CheckElevatorTrigger
	ld a, [wPendingRoomChange]
	and a
	ret nz

	call UpdateCrumblingBridge

	call CheckTownDoorTrigger
	ld a, [wPendingRoomChange]
	and a
	ret nz

	call CheckTownSignTrigger
	ld a, [wDialogReq]
	ld b, a
	ld a, [wDialogReq + 1]
	or b
	ret nz

	call CheckScreenEdgeTransitions
	ld a, [wPendingRoomChange]
	and a
	ret nz

	call UpdateLinkStateMachine
	call UpdateLinkHorizontal
	call UpdateLinkVertical
	call UpdateSwordStance
	call CheckSwordBreaksBlock
	call CheckBossArenaTrigger
	call UpdateCamera
	ret

CheckBossArenaTrigger:
	ld a, [wBossHasArena]
	and a
	ret z
	ld a, [wBossFightState]
	and a
	ret nz
	ld a, [wBossCurHp]
	and a
	ret z
	ld a, [wBossTrigX + 1]
	ld b, a
	ld a, [wLinkX + 1]
	cp b
	ret c
	jr nz, .trigger
	ld a, [wBossTrigX]
	ld b, a
	ld a, [wLinkX]
	cp b
	ret c
.trigger:
	ld a, 1
	ld [wBossFightState], a
	ld a, SFX_BOSS_ROAR
	call PlaySfx
	ld a, [wCurPalace]
	cp 6
	ld a, MUSIC_GP_BOSS
	jr z, .playBossMus
	ld a, MUSIC_BOSS
.playBossMus:
	jp PlayMusic

UpdateRauruHealSequenceTrampoline:
	ldh a, [hCurRomBank]
	push af
	ld a, BANK_CODE_AI
	SetRomBank
	call UpdateRauruHealSequenceBanked
	pop af
	SetRomBank
	ret

; -----------------------------------------------------------------------------
; CheckElevatorTrigger: Ride elevator Down/Up using wConnDownRoom / wConnUpRoom
; -----------------------------------------------------------------------------
CheckElevatorTrigger:
	ld a, [wSceneKind]
	cp SCENE_PALACE1
	jr z, .sceneOk
	cp SCENE_CAVE
	ret nz
.sceneOk:
	ld a, [wLinkGrounded]
	and a
	ret z
	ld a, [wLinkStabTimer]
	and a
	ret nz

	; Probe Link's center, then left/right edges
	ld a, [wLinkX]
	add 8
	ld e, a
	ld a, [wLinkX + 1]
	adc 0
	ld d, a
	ld a, [wLinkY]
	ld b, a
	call GetMetatileAtPixel
	cp MT_ELEVATOR
	jr z, .onElev
	ld a, [wLinkX]
	add 3
	ld e, a
	ld a, [wLinkX + 1]
	adc 0
	ld d, a
	call GetMetatileAtPixel
	cp MT_ELEVATOR
	jr z, .onElev
	ld a, [wLinkX]
	add 12
	ld e, a
	ld a, [wLinkX + 1]
	adc 0
	ld d, a
	call GetMetatileAtPixel
	cp MT_ELEVATOR
	ret nz
.onElev:
	ldh a, [hKeysPressed]
	bit B_PAD_DOWN, a
	jr nz, .tryDown
	bit B_PAD_UP, a
	ret z

	ld a, [wConnUpRoom]
	cp $FF
	ret z
	ld [wNextRoom], a
	ld a, [wConnUpScr]
	ld [wTargetElevScr], a
	ld a, 3 ; Exit UP
	ld [wExitDir], a
	ld a, ELEV_EXIT_UP
	jr .startRide

.tryDown:
	ld a, [wConnDownRoom]
	cp $FF
	ret z
	ld [wNextRoom], a
	ld a, [wConnDownScr]
	ld [wTargetElevScr], a
	ld a, 2 ; Exit DOWN
	ld [wExitDir], a
	ld a, ELEV_EXIT_DOWN

.startRide:
	ld [wElevState], a
	; Compute left column of the 2-col elevator from probe X in DE
	ld l, e
	ld h, d
	srl h
	rr l
	srl h
	rr l
	srl h
	rr l
	srl h
	rr l ; L = probe col
	ld a, l
	and a
	jr z, .gotElevCol
	dec a
	push hl
	ld l, a
	ld h, 0
	ld e, l
	add hl, hl
	add hl, hl
	add hl, hl
	add hl, de ; *9
	ld a, [wLinkY]
	swap a
	and $0F
	ld e, a
	ld d, 0
	add hl, de
	ld de, wRoomBuffer
	add hl, de
	ld a, [hl]
	pop hl
	cp MT_ELEVATOR
	jr nz, .gotElevCol
	dec l
.gotElevCol:
	ld h, 0
	add hl, hl
	add hl, hl
	add hl, hl
	add hl, hl ; HL = elevCol * 16
	ld a, l
	ld [wElevX], a
	ld a, h
	ld [wElevX + 1], a
	; Center Link horizontally on 32px elevator
	ld de, 8
	add hl, de
	ld a, l
	ld [wLinkX], a
	ld a, h
	ld [wLinkX + 1], a

	ld a, [wLinkY]
	ld [wElevY], a
	ld [wElevTargetY], a
	xor a
	ld [wLinkVelXLo], a
	ld [wLinkVelXHi], a
	ld [wLinkVelYLo], a
	ld [wLinkVelYHi], a
	ld [wLinkState], a
	ld [wLinkStabTimer], a
	ld [wSwordStance], a
	ld [wElevSoundTimer], a
	ret

; -----------------------------------------------------------------------------
; UpdateElevatorRide: Manual Up/Down elevator control (hold to move, stop mid-shaft)
; -----------------------------------------------------------------------------
UpdateElevatorRide:
	ldh a, [hKeysHeld]
	bit B_PAD_DOWN, a
	jr nz, .holdDown
	bit B_PAD_UP, a
	jr nz, .holdUp
	xor a
	ld [wElevSoundTimer], a
	ret

.holdDown:
	ld a, [wElevY]
	ld b, a
	ld a, [wElevTargetY]
	cp b
	jr c, .atOrBelowDown
	jr z, .atOrBelowDown

	; wElevY < wElevTargetY: moving down toward floor wElevTargetY
	call .tickElevSfx
	ld a, [wElevY]
	add 2
	ld b, a
	ld a, [wElevTargetY]
	cp b
	jp c, .arrivedAtFloor
	jp z, .arrivedAtFloor
	jp .applyY

.atOrBelowDown:
	ld a, [wConnDownRoom]
	cp $FF
	jr z, .snapToFloor
	call .tickElevSfx
	ld a, [wElevY]
	add 2
	ld b, a
	cp 184
	jr c, .applyY
	ld a, [wConnDownRoom]
	ld [wNextRoom], a
	ld a, [wConnDownScr]
	ld [wTargetElevScr], a
	ld a, 2 ; Exit DOWN
	ld [wExitDir], a
	ld a, 1
	ld [wPendingRoomChange], a
	ret

.holdUp:
	ld a, [wElevTargetY]
	ld b, a
	ld a, [wElevY]
	cp b
	jr c, .atOrAboveUp
	jr z, .atOrAboveUp

	; wElevY > wElevTargetY: moving up toward floor wElevTargetY
	call .tickElevSfx
	ld a, [wElevY]
	sub 2
	ld b, a
	ld a, [wElevTargetY]
	cp b
	jr nc, .arrivedAtFloor
	jr .applyY

.atOrAboveUp:
	ld a, [wConnUpRoom]
	cp $FF
	jr z, .snapToFloor
	call .tickElevSfx
	ld a, [wElevY]
	sub 2
	ld b, a
	cp 9
	jr nc, .applyY
	ld a, [wConnUpRoom]
	ld [wNextRoom], a
	ld a, [wConnUpScr]
	ld [wTargetElevScr], a
	ld a, 3 ; Exit UP
	ld [wExitDir], a
	ld a, 1
	ld [wPendingRoomChange], a
	ret

.snapToFloor:
	ld a, [wElevTargetY]
.arrivedAtFloor:
	ld [wElevY], a
	ld [wLinkY], a
	ld [wLinkPrevY], a
	ld a, 1
	ld [wLinkGrounded], a
	xor a
	ld [wElevState], a
	ld [wElevSoundTimer], a
	jp UpdateCamera

.applyY:
	ld a, b
	ld [wElevY], a
	ld [wLinkY], a
	ld [wLinkPrevY], a
	jp UpdateCamera

.tickElevSfx:
	ld a, [wElevSoundTimer]
	and a
	jr nz, .sndDec
	ld a, 8
	ld [wElevSoundTimer], a
	ld a, SFX_ELEVATOR
	jp PlaySfx
.sndDec:
	dec a
	ld [wElevSoundTimer], a
	ret

; -----------------------------------------------------------------------------
; RenderElevator: Draws NES-style top & bottom elevator bars via OAM sprites
; -----------------------------------------------------------------------------
RenderElevator::
	ld a, [wSceneKind]
	and a ; SCENE_PALACE1 == 0
	jr z, .okElevScene
	cp SCENE_CAVE
	ret nz
.okElevScene:

	ld a, [wElevState]
	and a
	jr z, .scanVisible
	ld a, [wElevX]
	ld e, a
	ld a, [wElevX + 1]
	ld d, a
	ld a, [wElevY]
	ld c, a
	jp DrawElevatorAtDE_C

.scanVisible:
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
	srl h
	rr l
	ld b, 11
.colLoop:
	ld a, [wRoomWidthMeta]
	cp l
	ret c
	ret z

	push bc
	push hl
	ld h, 0
	ld e, l
	ld d, h
	add hl, hl
	add hl, hl
	add hl, hl
	add hl, de ; *9
	ld de, wRoomBuffer + 6
	add hl, de
	ld a, [hli]
	cp MT_ELEVATOR
	jr z, .foundR6
	ld a, [hl]
	cp MT_ELEVATOR
	jr z, .foundR7
	pop hl
	pop bc
	inc l
	dec b
	jr nz, .colLoop
	ret

.foundR6:
	pop hl
	pop bc
	ld c, 96
	jr .foundElev
.foundR7:
	pop hl
	pop bc
	ld c, 112
.foundElev:
	push bc
	push hl
	ld a, b
	cp 11
	jr nz, .notPartialLeft
	ld a, l
	and a
	jr z, .notPartialLeft
	push hl
	dec l
	ld h, 0
	ld e, l
	ld d, h
	add hl, hl
	add hl, hl
	add hl, hl
	add hl, de
	ld de, wRoomBuffer + 6
	add hl, de
	ld a, [hli]
	cp MT_ELEVATOR
	jr z, .usePrevCol
	ld a, [hl]
	cp MT_ELEVATOR
	jr z, .usePrevCol
	pop hl
	jr .notPartialLeft
.usePrevCol:
	pop hl
	dec l
	ld d, 0
	jr .calcWorldX
.notPartialLeft:
	ld d, 1
.calcWorldX:
	push de
	ld h, 0
	add hl, hl
	add hl, hl
	add hl, hl
	add hl, hl
	ld d, h
	ld e, l
	call DrawElevatorAtDE_C
	pop de
	ld a, d
	pop hl
	pop bc
	and a
	jr z, .nextCol
	inc l
	dec b
	ret z
.nextCol:
	inc l
	dec b
	jr nz, .colLoop
	ret

; Draws 32px elevator top & bottom bars at world X = DE, floor Y = C
DrawElevatorAtDE_C:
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
	add hl, de

	ld b, 4
.sliceLoop:
	ld a, h
	and a
	jr nz, .skipSlice
	ld a, l
	cp SCREEN_WIDTH_PX + OAM_X_OFS
	jr nc, .skipSlice

	push bc
	ld b, l
	ld e, 0
	ld a, c
	add 16
	ld d, a
	ld a, SPR_ELEVATOR_BAR
	call PushOamSprite
	ld a, c
	cp 25
	jr c, .noTopBar
	sub 24
	ld d, a
	ld a, SPR_ELEVATOR_BAR
	call PushOamSprite
.noTopBar:
	pop bc
.skipSlice:
	ld de, 8
	add hl, de
	dec b
	jr nz, .sliceLoop
	ret

; Crumbling MT_BRIDGE: standing on MT_BRIDGE for 18 frames collapses the metatile
UpdateCrumblingBridge:
	ld a, [wSceneKind]
	cp SCENE_PALACE1
	ret nz
	ld a, [wLinkGrounded]
	and a
	jr z, .reset
	ld a, [wLinkX]
	add 8
	ld e, a
	ld a, [wLinkX + 1]
	adc 0
	ld d, a
	ld a, [wLinkY]
	ld b, a
	call GetMetatileAtPixel
	cp MT_BRIDGE
	jr nz, .reset
	; Same metatile (col, row)?
	ld a, e
	swap a
	and $0F
	ld c, a
	ld a, d
	swap a
	and $F0
	or c
	ld c, a ; metaCol
	ld a, [wLinkY]
	swap a
	and $0F ; metaRow
	ld h, a
	ld a, [wBridgeTimer]
	and a
	jr z, .startTimer
	ld a, [wBridgeCol]
	cp c
	jr nz, .startTimer
	ld a, [wBridgeRow]
	cp h
	jr nz, .startTimer
	ld a, [wBridgeTimer]
	dec a
	ld [wBridgeTimer], a
	ret nz
	call BreakMetatileAtPixel
	ret nc
	ld a, SFX_HIT
	jp PlaySfx
.startTimer:
	ld a, c
	ld [wBridgeCol], a
	ld a, h
	ld [wBridgeRow], a
	ld a, 18
	ld [wBridgeTimer], a
	ret
.reset:
	xor a
	ld [wBridgeTimer], a
	ret

; -----------------------------------------------------------------------------
; CheckTownDoorTrigger: Enter Rauru houses (PAD_UP) or basement stairs (PAD_DOWN)
; -----------------------------------------------------------------------------
CheckTownDoorTrigger:
	ld a, [wSceneKind]
	cp SCENE_TOWN
	ret nz
	ld a, [wRoomEdgeCooldown]
	and a
	ret nz
	ld a, [wLinkGrounded]
	and a
	ret z
	ld a, [wLinkStabTimer]
	and a
	ret nz

	ldh a, [hKeysPressed]
	and PAD_UP | PAD_DOWN
	ret z

	; C = center metatile column = (wLinkX + 8) >> 4
	ld a, [wLinkX]
	add 8
	ld e, a
	ld a, [wLinkX + 1]
	adc 0
	ld d, a
	srl d
	rr e
	srl d
	rr e
	srl d
	rr e
	srl d
	rr e
	ld c, e

	ldh a, [hCurRomBank]
	push af
	ld a, BANK_TOWNS
	SetRomBank
	call CheckTownDoorTriggerBanked
.doorCheckDone:
	pop hl ; H = previous ROM bank (preserve Carry!)
	ld a, h
	SetRomBank
	ret nc
.doCustomDoorEnter:
	ld a, 6
	ld [wExitDir], a
	ld a, 1
	ld [wPendingRoomChange], a
	ld a, SFX_DOOR
	jp PlaySfx

; -----------------------------------------------------------------------------
; CheckTownSignTrigger: Read town signpost (metatile 49) on PAD_B or PAD_UP
; -----------------------------------------------------------------------------
CheckTownSignTrigger:
	ld a, [wSceneKind]
	cp SCENE_TOWN
	ret nz
	ld a, [wCurrentTown]
	cp 8
	ret nc
	ld a, [wRoomEdgeCooldown]
	and a
	ret nz
	ld a, [wLinkGrounded]
	and a
	ret z
	ld a, [wLinkStabTimer]
	and a
	ret nz

	ldh a, [hKeysPressed]
	and PAD_B | PAD_UP
	ret z

	ld a, [wLinkY]
	sub 8
	ret c
	ld b, a ; B = torso/sign-post Y

	ld c, 8 ; Link center
	call .chkSignOffset
	jr z, .readSign
	ld c, -6 ; Left edge proximity
	call .chkSignOffset
	jr z, .readSign
	ld c, 22 ; Right edge proximity
	call .chkSignOffset
	ret nz

.readSign:
	ldh a, [hCurRomBank]
	push af
	ld a, BANK_WORLD
	SetRomBank
	ld a, [wCurrentTown]
	add a, a
	ld e, a
	ld d, 0
	ld hl, TownSignMsgs
	add hl, de
	ld a, [hli]
	ld [wDialogReq], a
	ld a, [hl]
	ld [wDialogReq + 1], a
	pop af
	SetRomBank
	ret

; Signed 8-bit offset C + wLinkX -> Z set if metatile at (DE, B) == 49
.chkSignOffset:
	ld a, [wLinkX]
	ld e, a
	ld a, [wLinkX + 1]
	ld d, a
	bit 7, c
	jr nz, .negOfs
	ld a, e
	add a, c
	ld e, a
	jr nc, .queryMt
	inc d
	jr .queryMt
.negOfs:
	ld a, e
	add a, c
	ld e, a
	jr c, .queryMt
	ld a, d
	and a
	jr z, .clampZero
	dec d
	jr .queryMt
.clampZero:
	ld e, 0
.queryMt:
	push bc
	call GetMetatileAtPixel
	pop bc
	cp 49
	ret

; -----------------------------------------------------------------------------
; CheckScreenEdgeTransitions: Handles Left/Right room exits & OW exits
; -----------------------------------------------------------------------------
CheckScreenEdgeTransitions:
	ld a, [wRoomEdgeCooldown]
	and a
	ret nz

	; Left edge exit (wLinkX < 6 while holding LEFT)
	ld a, [wLinkX + 1]
	and a
	jr nz, .checkRightEdge
	ld a, [wLinkX]
	cp 6
	jr nc, .checkRightEdge
	ldh a, [hKeysHeld]
	bit B_PAD_LEFT, a
	ret z

	ld a, [wSceneKind]
	cp SCENE_PALACE1
	jr z, .palaceLeft
	cp SCENE_CAVE
	jr z, .palaceLeft
	cp SCENE_BATTLE
	jr z, .palaceLeft
	cp SCENE_TOWN
	jr nz, .exitToOw
	ld e, 0
	jp DoTownEdgeExit
.palaceLeft:
	ld a, [wConnLeftRoom]
	cp $FF
	jr z, .exitToOwCheckEntrance
	cp $FE
	jr z, .exitToOw
	cp $FD
	jr z, .exitToOw
	ld [wNextRoom], a
	ld a, 1 ; Left
	ld [wExitDir], a
	ld a, 1
	ld [wPendingRoomChange], a
	ret
.exitToOwCheckEntrance:
	ld a, [wSceneKind]
	cp SCENE_PALACE1
	ret nz
	ld a, [wCurrentRoom]
	and a
	ret nz ; Only Palace Room 0 exits back to Overworld!
.exitToOw:
	xor a
	ld [wLastExitSide], a
	ld a, 2
	ld [wPendingRoomChange], a
	ret

.checkRightEdge:
	; Right edge exit (wLinkX >= wRoomWidthPx - 22 while holding RIGHT)
	ld a, [wRoomWidthPx]
	sub 22
	ld l, a
	ld a, [wRoomWidthPx + 1]
	sbc 0
	ld h, a
	ld a, [wLinkX + 1]
	cp h
	ret c
	jr nz, .tryRight
	ld a, [wLinkX]
	cp l
	ret c
.tryRight:
	ldh a, [hKeysHeld]
	bit B_PAD_RIGHT, a
	ret z
	ld a, [wSceneKind]
	cp SCENE_PALACE1
	jr z, .palaceRight
	cp SCENE_CAVE
	jr z, .palaceRight
	cp SCENE_BATTLE
	jr z, .palaceRight
	cp SCENE_TOWN
	jr nz, .exitToOwRight
	ld e, 1
	jr DoTownEdgeExit
.palaceRight:
	ld a, [wConnRightRoom]
	cp $FF
	ret z
	cp $FE
	jr z, .exitToOwRight
	cp $FD
	jr z, .exitToOwRight
	ld [wNextRoom], a
	ld a, 4 ; Right
	ld [wExitDir], a
	ld a, 1
	ld [wPendingRoomChange], a
	ret
.exitToOwRight:
	ld a, 1
	ld [wLastExitSide], a
	ld a, 2
	ld [wPendingRoomChange], a
	ret

; Input: E = side (0=Left, 1=Right) for any Town 0..9
DoTownEdgeExit:
	ldh a, [hCurRomBank]
	push af
	push de ; save E = side
	ld a, BANK_TOWNS
	SetRomBank
	; HL = TownDescTable[wCurrentTown].edgeExits (+4)
	ld a, [wCurrentTown]
	ld l, a
	ld h, 0
	add hl, hl ; *2
	ld d, h
	ld e, l
	add hl, hl ; *4
	add hl, hl ; *8
	add hl, de ; *10
	ld de, TownDescTable + 4
	add hl, de
	ld a, [hli]
	ld h, [hl]
	ld l, a
	pop bc ; C = side (0=Left, 1=Right)
	ld a, [wCurrentRoom]
	add a, a
	add a, c ; room*2 + side
	ld e, a
	add a, a
	add a, a ; *4
	add a, e ; *5
	ld e, a
	ld d, 0
	add hl, de
	ld a, [hli] ; dstRoom
	cp $FE
	jr z, .blocked
	cp $FF
	jr z, .toOw
	ld [wNextRoom], a
	ld a, [hli]
	ld [wRoomSpawnX], a
	ld a, [hli]
	ld [wRoomSpawnX + 1], a
	ld a, [hli]
	ld [wRoomSpawnY], a
	ld a, [hl]
	ld [wRoomSpawnFacing], a
	pop af
	SetRomBank
	ld a, 6
	ld [wExitDir], a
	ld a, 1
	ld [wPendingRoomChange], a
	ret
.toOw:
	ld a, c ; 0=Left edge exit, 1=Right edge exit
	ld [wLastExitSide], a
	pop af
	SetRomBank
	ld a, 2
	ld [wPendingRoomChange], a
	ret
.blocked:
	pop af
	SetRomBank
	ret

; -----------------------------------------------------------------------------
; UpdateLinkStateMachine: Handles stab timer, B attack, sword beam, Down crouch
; -----------------------------------------------------------------------------
UpdateLinkStateMachine:
	ld a, [wLinkStabTimer]
	and a
	jr z, .notStabbing
	dec a
	cp LINK_STAB_ACTIVE
	jr nz, .storeStabTimer
	; Maintain air downstab while Down+B are held (requires Down-Thrust)
	ld a, [wLinkGrounded]
	and a
	jr nz, .restoreDecTimer
	ld a, [wHasDownthrust]
	and a
	jr z, .restoreDecTimer
	ldh a, [hKeysHeld]
	and PAD_DOWN | PAD_B
	cp PAD_DOWN | PAD_B
	jr nz, .restoreDecTimer
	ld a, LINK_STAB_ACTIVE + 1
	ld [wLinkStabTimer], a
	ret
.restoreDecTimer:
	ld a, LINK_STAB_ACTIVE
.storeStabTimer:
	ld [wLinkStabTimer], a
	ret nz

.notStabbing:
	; Fairy form cannot swing sword
	ld a, [wActiveBuffs]
	bit BUFF_FAIRY, a
	jr nz, .noNewStab

	ldh a, [hKeysPressed]
	bit B_PAD_B, a
	jr z, .noNewStab

	; Talking to a Town NPC/Wizard on B takes priority over swinging the sword
	ld a, [wSceneKind]
	cp SCENE_TOWN
	jr nz, .doStab
	call IsLinkTouchingTalkableNpc
	jr nz, .noNewStab
.doStab:

	ld a, LINK_STAB_FRAMES
	ld [wLinkStabTimer], a

	ld a, SFX_SWORD
	call PlaySfx

	; Full-HP Sword Beam or FIRE spell!
	ld a, [wActiveBuffs]
	bit BUFF_FIRE, a
	jr nz, .doBeam
	ld a, [wHp]
	ld b, a
	ld a, [wMaxHp]
	cp b
	jr nz, .doneSlashSfx
.doBeam:
	call SpawnSwordBeam
.doneSlashSfx:

	ld a, [wLinkGrounded]
	and a
	jr z, .airStab
	ldh a, [hKeysHeld]
	bit B_PAD_DOWN, a
	jr z, .standStab
	ld a, LSTATE_CROUCH_STAB
	ld [wLinkState], a
	ret
.standStab:
.airStab:
	ld a, LSTATE_STAB
	ld [wLinkState], a
	ret

.noNewStab:
	ld a, [wLinkGrounded]
	and a
	jr z, .normalState

	ldh a, [hKeysHeld]
	bit B_PAD_DOWN, a
	jr z, .normalState

	ld a, LSTATE_CROUCH
	ld [wLinkState], a
	ret

.normalState:
	xor a
	ld [wLinkState], a
	ret

; Breaks MT_BREAKABLE ahead of sword tip during mid/low stab
CheckSwordBreaksBlock:
	ld a, [wSceneKind]
	cp SCENE_PALACE1
	ret nz
	; Palaces 2+ require Handy Glove (KEYITEM_GLOVE) to break blocks
	ld a, [wCurPalace]
	and a
	jr z, .gloveOk
	ld a, [wKeyItems]
	bit KEYITEM_GLOVE, a
	ret z
.gloveOk:
	ld a, [wLinkStabTimer]
	cp LINK_STAB_FRAMES - 3
	ret nz
	ld a, [wSwordStance]
	cp SWORD_MID
	jr z, .mid
	cp SWORD_LOW
	ret nz
	ld a, [wLinkY]
	sub 8
	ld b, a
	jr .doX
.mid:
	ld a, [wLinkY]
	sub 22
	ld b, a
.doX:
	ld a, [wLinkFacing]
	and a
	jr z, .right
	ld a, [wLinkX]
	sub 14
	ld e, a
	ld a, [wLinkX + 1]
	sbc 0
	ret c
	ld d, a
	jr .brk
.right:
	ld a, [wLinkX]
	add 30
	ld e, a
	ld a, [wLinkX + 1]
	adc 0
	ld d, a
.brk:
	call BreakMetatileAtPixel
	ret nc
	ld a, SFX_EXPLODE
	jp PlaySfx

; -----------------------------------------------------------------------------
; UpdateLinkHorizontal: Acceleration, friction, and solid wall collision
; -----------------------------------------------------------------------------
UpdateLinkHorizontal:
	ld a, [wLinkKnockback]
	and a
	jp nz, .applyVelX

	ld a, [wLinkGrounded]
	and a
	jr z, .canSteer
	ld a, [wLinkState]
	cp LSTATE_NORMAL
	jr z, .canSteer
	cp LSTATE_CROUCH
	jr nz, .decelerate
	; Allow turning left/right while crouched on ground (no horizontal accel)
	ldh a, [hKeysHeld]
	bit B_PAD_LEFT, a
	jr z, .chkCrouchR
	ld a, 1
	ld [wLinkFacing], a
	jr .decelerate
.chkCrouchR:
	bit B_PAD_RIGHT, a
	jr z, .decelerate
	xor a
	ld [wLinkFacing], a
	jr .decelerate

.canSteer:
	ldh a, [hKeysHeld]
	bit B_PAD_LEFT, a
	jr nz, .accelLeft
	bit B_PAD_RIGHT, a
	jr nz, .accelRight

.decelerate:
	xor a
	ld [wLinkAnimTimer], a

	ld a, [wLinkVelXHi]
	bit 7, a
	jr nz, .decelNeg
	or a
	jr nz, .decelPos
	ld a, [wLinkVelXLo]
	and a
	jp z, .applyVelX

.decelPos:
	ld a, [wLinkVelXLo]
	sub LINK_DECEL_SUB
	ld [wLinkVelXLo], a
	ld a, [wLinkVelXHi]
	sbc 0
	ld [wLinkVelXHi], a
	bit 7, a
	jr z, .applyVelX
	xor a
	ld [wLinkVelXLo], a
	ld [wLinkVelXHi], a
	jr .applyVelX

.decelNeg:
	ld a, [wLinkVelXLo]
	add LINK_DECEL_SUB
	ld [wLinkVelXLo], a
	ld a, [wLinkVelXHi]
	adc 0
	ld [wLinkVelXHi], a
	bit 7, a
	jr nz, .applyVelX
	xor a
	ld [wLinkVelXLo], a
	ld [wLinkVelXHi], a
	jr .applyVelX

.accelLeft:
	ld a, 1
	ld [wLinkFacing], a
	ld hl, wLinkAnimTimer
	inc [hl]

	ld a, [wLinkVelXLo]
	sub LINK_ACCEL_SUB
	ld l, a
	ld a, [wLinkVelXHi]
	sbc 0
	ld h, a
	bit 7, h
	jr z, .storeVelX
	ld a, h
	cp HIGH(-LINK_MAX_VX_FP)
	jr c, .clampLeft
	jr nz, .storeVelX
	ld a, l
	cp LOW(-LINK_MAX_VX_FP)
	jr nc, .storeVelX
.clampLeft:
	ld hl, -LINK_MAX_VX_FP
	jr .storeVelX

.accelRight:
	xor a
	ld [wLinkFacing], a
	ld hl, wLinkAnimTimer
	inc [hl]

	ld a, [wLinkVelXLo]
	add LINK_ACCEL_SUB
	ld l, a
	ld a, [wLinkVelXHi]
	adc 0
	ld h, a
	bit 7, h
	jr nz, .storeVelX
	ld a, h
	cp HIGH(LINK_MAX_VX_FP)
	jr c, .storeVelX
	jr nz, .clampRight
	ld a, l
	cp LOW(LINK_MAX_VX_FP)
	jr c, .storeVelX
.clampRight:
	ld hl, LINK_MAX_VX_FP

.storeVelX:
	ld a, l
	ld [wLinkVelXLo], a
	ld a, h
	ld [wLinkVelXHi], a

.applyVelX:
	ld a, [wLinkVelXLo]
	ld b, a
	ld a, [wLinkVelXHi]
	ld c, a
	or b
	ret z

	ld a, [wLinkXSub]
	add b
	ld [wLinkXSub], a

	ld d, 0
	bit 7, c
	jr z, .posVelX
	ld d, $FF
.posVelX:
	ld a, [wLinkX]
	adc c
	ld l, a
	ld a, [wLinkX + 1]
	adc d
	ld h, a

	bit 7, c
	jr z, .checkWorldMaxX
	jr c, .checkBossMinX
	ld hl, 0
	jr .clampMinZero
.checkBossMinX:
	ld a, [wBossFightState]
	and a
	jr z, .storeWorldX
	ld a, [wBossHasArena]
	and a
	jr z, .storeWorldX
	ld a, [wBossArenaMinX + 1]
	cp h
	jr c, .storeWorldX
	jr nz, .clampBossMin
	ld a, [wBossArenaMinX]
	cp l
	jr c, .storeWorldX
	jr z, .storeWorldX
.clampBossMin:
	ld a, [wBossArenaMinX]
	ld l, a
	ld a, [wBossArenaMinX + 1]
	ld h, a
.clampMinZero:
	xor a
	ld [wLinkXSub], a
	ld [wLinkVelXLo], a
	ld [wLinkVelXHi], a
	jr .storeWorldX

.checkWorldMaxX:
	ld a, [wBossFightState]
	and a
	jr z, .useRoomMax
	ld a, [wBossHasArena]
	and a
	jr z, .useRoomMax
	ld a, [wBossArenaMaxX]
	sub 16
	ld e, a
	ld a, [wBossArenaMaxX + 1]
	sbc 0
	ld d, a
	jr .cmpWorldMaxX
.useRoomMax:
	ld a, [wRoomWidthPx]
	sub 16
	ld e, a
	ld a, [wRoomWidthPx + 1]
	sbc 0
	ld d, a
.cmpWorldMaxX:
	ld a, h
	cp d
	jr c, .storeWorldX
	jr nz, .clampWorldMaxX
	ld a, l
	cp e
	jr c, .storeWorldX
.clampWorldMaxX:
	ld h, d
	ld l, e
.zeroVelMaxX:
	xor a
	ld [wLinkXSub], a
	ld [wLinkVelXLo], a
	ld [wLinkVelXHi], a

.storeWorldX:
	ld a, l
	ld [wLinkX], a
	ld a, h
	ld [wLinkX + 1], a

	bit 7, c
	jr nz, .checkLeftWall

.checkRightWall:
	ld a, [wLinkX]
	add LINK_HITBOX_OFS + LINK_HITBOX_W - 1
	ld e, a
	ld a, [wLinkX + 1]
	adc 0
	ld d, a
	call CheckVerticalWallSamples
	ret z

	ld a, e
	and $F0
	sub LINK_HITBOX_OFS + LINK_HITBOX_W
	ld l, a
	ld a, d
	sbc 0
	ld h, a
	jr nc, .storeRightWallX
	ld hl, 0
.storeRightWallX:
	ld a, l
	ld [wLinkX], a
	ld a, h
	ld [wLinkX + 1], a
	xor a
	ld [wLinkXSub], a
	ld [wLinkVelXLo], a
	ld [wLinkVelXHi], a
	ret

.checkLeftWall:
	ld a, [wLinkX]
	add LINK_HITBOX_OFS
	ld e, a
	ld a, [wLinkX + 1]
	adc 0
	ld d, a
	call CheckVerticalWallSamples
	ret z

	ld a, e
	and $F0
	add 16
	ld l, a
	ld a, d
	adc 0
	ld h, a
	ld a, l
	sub LINK_HITBOX_OFS
	ld [wLinkX], a
	ld a, h
	sbc 0
	ld [wLinkX + 1], a
	xor a
	ld [wLinkXSub], a
	ld [wLinkVelXLo], a
	ld [wLinkVelXHi], a
	ret

CheckVerticalWallSamples:
	call GetLinkHeight
	sub 2
	ld c, a

	ld a, [wLinkY]
	sub c
	jr nc, .topOk
	xor a
.topOk:
	ld b, a
	call GetCollisionAtPixel
	cp COLL_SOLID
	jr z, .hit

	ld a, [wLinkY]
	sub 10
	jr nc, .midOk
	xor a
.midOk:
	ld b, a
	call GetCollisionAtPixel
	cp COLL_SOLID
	jr z, .hit

	ld a, [wLinkY]
	sub 2
	jr nc, .botOk
	xor a
.botOk:
	ld b, a
	call GetCollisionAtPixel
	cp COLL_SOLID
	jr z, .hit

	xor a
	ret
.hit:
	or 1
	ret

GetLinkHeight:
	ld a, [wLinkState]
	cp LSTATE_CROUCH
	jr z, .crouch
	cp LSTATE_CROUCH_STAB
	jr z, .crouch
	ld a, LINK_STAND_H
	ret
.crouch:
	ld a, LINK_CROUCH_H
	ret

; -----------------------------------------------------------------------------
; UpdateLinkVertical: Jump (+ JUMP / FAIRY spell), gravity, floor/ceiling
; -----------------------------------------------------------------------------
UpdateLinkVertical:
	; Check FAIRY hover flight
	ld a, [wActiveBuffs]
	bit BUFF_FAIRY, a
	jr z, .normalVert
	ldh a, [hKeysHeld]
	bit B_PAD_A, a
	jr nz, .fairyUp
	bit B_PAD_UP, a
	jr z, .normalVert
.fairyUp:
	xor a
	ld [wLinkGrounded], a
	ld a, LOW(-$0180)
	ld [wLinkVelYLo], a
	ld a, HIGH(-$0180)
	ld [wLinkVelYHi], a
	jr .moveY

.normalVert:
	ld a, [wLinkGrounded]
	and a
	jr z, .applyGravity

	ldh a, [hKeysPressed]
	bit B_PAD_A, a
	jr z, .applyGravity

	xor a
	ld [wLinkGrounded], a
	ld a, SFX_JUMP
	call PlaySfx

	ld a, [wActiveBuffs]
	bit BUFF_JUMP, a
	jr nz, .highJump
	ld a, LOW(LINK_JUMP_VEL_FP)
	ld [wLinkVelYLo], a
	ld a, HIGH(LINK_JUMP_VEL_FP)
	ld [wLinkVelYHi], a
	jr .applyGravity
.highJump:
	ld a, LOW(-$0480)
	ld [wLinkVelYLo], a
	ld a, HIGH(-$0480)
	ld [wLinkVelYHi], a

.applyGravity:
	ld b, LINK_GRAVITY_SUB
	ld a, [wLinkVelYHi]
	bit 7, a
	jr z, .addGrav
	ldh a, [hKeysHeld]
	bit B_PAD_A, a
	jr nz, .addGrav
	ld b, LINK_FAST_GRAV

.addGrav:
	ld a, [wLinkVelYLo]
	add b
	ld [wLinkVelYLo], a
	ld a, [wLinkVelYHi]
	adc 0
	ld [wLinkVelYHi], a

	bit 7, a
	jr nz, .moveY
	cp LINK_MAX_VY
	jr c, .moveY
	ld a, LINK_MAX_VY
	ld [wLinkVelYHi], a
	xor a
	ld [wLinkVelYLo], a

.moveY:
	ld a, [wLinkVelYLo]
	ld b, a
	ld a, [wLinkYSub]
	add b
	ld [wLinkYSub], a

	ld a, [wLinkVelYHi]
	ld b, a
	ld a, [wLinkY]
	adc b
	ld [wLinkY], a

	cp SCREEN_HEIGHT_PX
	jr c, .inScreenY
	bit 7, b
	jr nz, .offTop
	; NES palace pits: falling out of a room with a down link (no elevator) enters it
	ld a, [wConnDownRoom]
	ld c, 7
	call TryVerticalExit
	ret c
	ld a, 1
	ld [wNeedsRespawn], a
	ret
.offTop:
	; Flying (Fairy) out of the top of a room with an up link enters it
	ld a, [wConnUpRoom]
	ld c, 8
	call TryVerticalExit
	ret c
.clampTop:
	xor a
	ld [wLinkY], a
	ld [wLinkYSub], a
	ld [wLinkVelYLo], a
	ld [wLinkVelYHi], a
	ret

.inScreenY:
	ld a, [wLinkVelYHi]
	bit 7, a
	jr nz, .checkCeiling

.checkFloor:
	ld a, [wLinkY]
	ld b, a

	ld a, [wLinkX]
	add LINK_HITBOX_OFS
	ld e, a
	ld a, [wLinkX + 1]
	adc 0
	ld d, a
	call CheckFootLanding
	jr z, .landed

	ld a, [wLinkX]
	add LINK_HITBOX_OFS + LINK_HITBOX_W - 1
	ld e, a
	ld a, [wLinkX + 1]
	adc 0
	ld d, a
	call CheckFootLanding
	jr z, .landed

	xor a
	ld [wLinkGrounded], a
	ret

.landed:
	ld a, [wLinkY]
	and $F0
	ld [wLinkY], a
	xor a
	ld [wLinkYSub], a
	ld [wLinkVelYLo], a
	ld [wLinkVelYHi], a
	ld a, 1
	ld [wLinkGrounded], a
	ret

.checkCeiling:
	call GetLinkHeight
	ld c, a
	ld a, [wLinkY]
	sub c
	ld b, a

	ld a, [wLinkX]
	add LINK_HITBOX_OFS
	ld e, a
	ld a, [wLinkX + 1]
	adc 0
	ld d, a
	push bc
	call GetCollisionAtPixel
	pop bc
	cp COLL_SOLID
	jr z, .hitCeiling

	ld a, [wLinkX]
	add LINK_HITBOX_OFS + LINK_HITBOX_W - 1
	ld e, a
	ld a, [wLinkX + 1]
	adc 0
	ld d, a
	push bc
	call GetCollisionAtPixel
	pop bc
	cp COLL_SOLID
	ret nz

.hitCeiling:
	ld a, b
	and $F0
	add 16
	add c
	ld [wLinkY], a
	xor a
	ld [wLinkYSub], a
	ld [wLinkVelYLo], a
	ld [wLinkVelYHi], a
	ret

CheckFootLanding:
	call GetCollisionAtPixel
	cp COLL_LAVA
	jr z, .hazard
	cp COLL_WATER
	jr z, .hazard
	cp COLL_SOLID
	ret z
	cp COLL_PLATFORM
	ret nz
	jr .chkSnap
.hazard:
	ld a, [wActiveBuffs]
	bit BUFF_FAIRY, a
	ret nz ; Fairy flies over lava/water safely
	xor a
	ld [wHp], a
	inc a
	ld [wNeedsRespawn], a
	ld [wHudDirty], a
	or 1 ; return NZ so we don't snap to floor
	ret
.chkSnap:

	ld a, [wLinkY]
	and $F0
	ld c, a
	ld a, [wLinkPrevY]
	dec a
	cp c
	jr c, .canLand
	or 1
	ret
.canLand:
	xor a
	ret

; -----------------------------------------------------------------------------
; UpdateSwordStance: Determines active sword visual stance (SWORD_*)
; -----------------------------------------------------------------------------
UpdateSwordStance:
	ld a, [wLinkStabTimer]
	cp LINK_STAB_ACTIVE + 1
	jr c, .noSword

	ld a, [wLinkGrounded]
	and a
	jr nz, .groundedStance
	ldh a, [hKeysHeld]
	bit B_PAD_DOWN, a
	jr z, .chkUpThrust
	ld a, [wHasDownthrust]
	and a
	jr z, .chkUpThrust
	ld a, SWORD_DOWN
	ld [wSwordStance], a
	ret
.chkUpThrust:
	ldh a, [hKeysHeld]
	bit B_PAD_UP, a
	jr z, .midStab
	ld a, [wHasUpthrust]
	and a
	jr z, .midStab
	ld a, SWORD_UP
	ld [wSwordStance], a
	ret
.groundedStance:
	ld a, [wLinkState]
	cp LSTATE_CROUCH_STAB
	jr z, .lowStab
.midStab:
	ld a, SWORD_MID
	ld [wSwordStance], a
	ret
.lowStab:
	ld a, SWORD_LOW
	ld [wSwordStance], a
	ret

.noSword:
	xor a
	ld [wSwordStance], a
	ret

; -----------------------------------------------------------------------------
; UpdateCamera: Smoothly centers Link in 160px viewport, clamped 0..CAM_MAX_X
; -----------------------------------------------------------------------------
UpdateCamera:
	ld a, [wLinkX]
	sub 72
	ld l, a
	ld a, [wLinkX + 1]
	sbc 0
	ld h, a
	jr nc, .checkBossCamMin
	ld hl, 0
.checkBossCamMin:
	ld a, [wBossFightState]
	and a
	jr z, .checkMax
	ld a, [wBossHasArena]
	and a
	jr z, .checkMax
	ld a, [wBossArenaMinX + 1]
	cp h
	jr c, .checkBossCamMax
	jr nz, .clampCamMin
	ld a, [wBossArenaMinX]
	cp l
	jr c, .checkBossCamMax
	jr z, .checkBossCamMax
.clampCamMin:
	ld a, [wBossArenaMinX]
	ld l, a
	ld a, [wBossArenaMinX + 1]
	ld h, a
.checkBossCamMax:
	ld a, [wBossArenaMaxX]
	sub 160
	ld e, a
	ld a, [wBossArenaMaxX + 1]
	sbc 0
	ld d, a
	ld a, d
	cp h
	jr c, .clampBossCamMax
	jr nz, .haveTarget
	ld a, e
	cp l
	jr nc, .haveTarget
.clampBossCamMax:
	ld l, e
	ld h, d
	jr .haveTarget

.checkMax:
	ld a, [wRoomCamMaxX + 1]
	cp h
	jr c, .clampMax
	jr nz, .haveTarget
	ld a, [wRoomCamMaxX]
	cp l
	jr nc, .haveTarget
.clampMax:
	ld a, [wRoomCamMaxX]
	ld l, a
	ld a, [wRoomCamMaxX + 1]
	ld h, a

.haveTarget:
	ld a, [wCamX]
	ld e, a
	ld a, [wCamX + 1]
	ld d, a

	ld a, l
	sub e
	ld c, a
	ld a, h
	sbc d
	ld b, a

	or c
	ret z

	bit 7, b
	jr nz, .moveLeft
.moveRight:
	ld a, b
	and a
	jr nz, .stepPlus3
	ld a, c
	cp 4
	jr c, .applyStep
.stepPlus3:
	ld bc, 3
	jr .applyStep

.moveLeft:
	ld a, b
	cp $FF
	jr nz, .stepMinus3
	ld a, c
	cp -3
	jr nc, .applyStep
.stepMinus3:
	ld bc, -3

.applyStep:
	ld a, e
	add c
	ld [wCamX], a
	ld a, d
	adc b
	ld [wCamX + 1], a
	ret

; -----------------------------------------------------------------------------
; RenderPlayer: Renders vanilla NES Link sprites via OAM shuffler PushOamSprite.
; -----------------------------------------------------------------------------
RenderPlayer::
	ld a, [wRauruHealState]
	cp 2
	jr c, .notHealHidden
	cp 6
	ret c ; Hidden inside Healing Lady's house
.notHealHidden:
	ld a, [wLinkIFrames]
	and 2
	ret nz ; Blink invisible on odd frames during hurt invincibility

	ld a, [wActiveBuffs]
	bit BUFF_FAIRY, a
	jr z, .notFairy
	; Draw tiny Fairy sprite!
	ld a, [wCamX]
	ld e, a
	ld a, [wLinkX]
	sub e
	add OAM_X_OFS
	ld b, a
	ld a, [wLinkY]
	sub 8
	ld d, a
	ld e, 0
	ld a, [wLinkAnimTimer]
	bit 3, a
	ld a, SPR_FAIRY
	jr z, .fairyFrameOk
	ld a, SPR_FAIRY2
.fairyFrameOk:
	jp PushOamSprite

.notFairy:
	; Palette flash when SHIELD active (uses global frame so it flashes even when idle)
	ld a, [wActiveBuffs]
	bit BUFF_SHIELD, a
	jr z, .pal0
	ldh a, [hGlobalFrame]
	and 4
	jr z, .pal0
	ld a, OAM_PAL1
	jr .setPal
.pal0:
	xor a
.setPal:
	ld [wTmpLinkPal], a

	ld a, [wCamX]
	ld e, a
	ld a, [wLinkX]
	sub e
	add OAM_X_OFS
	ld c, a

	ld a, [wLinkY]
	ld e, a ; bottom OAM Y
	sub 16
	ld b, a ; top OAM Y

	ld a, [wLinkStabTimer]
	cp LINK_STAB_ACTIVE + 1
	jr c, .standardPose

	ld a, [wLinkState]
	cp LSTATE_CROUCH_STAB
	jp z, RenderCrouchStab
	jp RenderStandStab

.standardPose:
	call SelectStandardPoseIndex
	add a, a
	add a, a
	ld l, a
	ld h, 0
	ld de, LinkPoseTable
	add hl, de

	ld a, [hli]
	push af
	ld a, [hli]
	push af
	ld a, [hli]
	push af
	ld d, [hl] ; BR

	ld a, [wLinkY]
	ld e, a
	sub 16
	ld b, a

	pop af
	ld [wTmpTileBL], a
	pop af
	ld [wTmpTileTR], a
	pop af
	ld [wTmpTileTL], a

	ld a, [wLinkFacing]
	and a
	jr z, .stdRight

.stdLeft:
	push de
	ld a, [wTmpLinkPal]
	ld h, a ; save pal in H? Wait PushOamSprite takes D=Y, B=X, A=tile, E=flags!
	; Keep E_bot = e, B_top = b, C = x
	ld a, b
	ld [wTmpTopY], a
	ld a, e
	ld [wTmpBotY], a
	pop de
	ld a, d
	ld [wTmpTileBR], a

	ld a, [wTmpTopY]
	ld d, a
	ld b, c
	ld a, [wTmpLinkPal]
	ld e, a
	ld a, [wTmpTileTL]
	call PushOamSprite

	ld a, c
	add 8
	ld b, a
	ld a, [wTmpTileTR]
	call PushOamSprite

	ld a, [wTmpBotY]
	ld d, a
	ld b, c
	ld a, [wTmpTileBL]
	call PushOamSprite

	ld a, c
	add 8
	ld b, a
	ld a, [wTmpTileBR]
	jp PushOamSprite

.stdRight:
	ld a, b
	ld [wTmpTopY], a
	ld a, e
	ld [wTmpBotY], a
	ld a, d
	ld [wTmpTileBR], a

	ld a, [wTmpTopY]
	ld d, a
	ld b, c
	ld a, [wTmpLinkPal]
	or OAM_XFLIP
	ld e, a
	ld a, [wTmpTileTR]
	call PushOamSprite

	ld a, c
	add 8
	ld b, a
	ld a, [wTmpTileTL]
	call PushOamSprite

	ld a, [wTmpBotY]
	ld d, a
	ld b, c
	ld a, [wTmpTileBR]
	call PushOamSprite

	ld a, c
	add 8
	ld b, a
	ld a, [wTmpTileBL]
	jp PushOamSprite

RenderStandStab:
	ld a, b
	ld [wTmpTopY], a
	ld a, e
	ld [wTmpBotY], a
	ld a, [wLinkFacing]
	and a
	jr z, .right

.left:
	ld a, [wTmpLinkPal]
	ld e, a
	ld a, [wTmpTopY]
	ld d, a
	ld b, c
	ld a, $20
	call PushOamSprite
	ld a, c
	add 8
	ld b, a
	ld a, $22
	call PushOamSprite

	ld a, [wTmpBotY]
	ld d, a
	ld b, c
	ld a, $24
	call PushOamSprite
	ld a, c
	add 8
	ld b, a
	ld a, $26
	call PushOamSprite

	ld a, [wTmpTopY]
	ld d, a
	ld a, c
	sub 8
	jr c, .skipArmL
	ld b, a
	ld a, $1E
	call PushOamSprite
.skipArmL:
	ld a, c
	sub 16
	ret c
	ld b, a
	ld a, $28
	jp PushOamSprite

.right:
	ld a, [wTmpLinkPal]
	or OAM_XFLIP
	ld e, a
	ld a, [wTmpTopY]
	ld d, a
	ld b, c
	ld a, $22
	call PushOamSprite
	ld a, c
	add 8
	ld b, a
	ld a, $20
	call PushOamSprite

	ld a, [wTmpBotY]
	ld d, a
	ld b, c
	ld a, $26
	call PushOamSprite
	ld a, c
	add 8
	ld b, a
	ld a, $24
	call PushOamSprite

	ld a, [wTmpTopY]
	ld d, a
	ld a, c
	add 16
	ld b, a
	ld a, $1E
	call PushOamSprite
	ld a, c
	add 24
	ld b, a
	ld a, $28
	jp PushOamSprite

RenderCrouchStab:
	ld a, b
	ld [wTmpTopY], a
	ld a, e
	ld [wTmpBotY], a
	ld a, [wLinkFacing]
	and a
	jr z, .right

.left:
	ld a, [wTmpLinkPal]
	ld e, a
	ld a, [wTmpTopY]
	ld d, a
	ld b, c
	ld a, $2A
	call PushOamSprite
	ld a, c
	add 8
	ld b, a
	ld a, $2C
	call PushOamSprite

	ld a, [wTmpBotY]
	ld d, a
	ld a, c
	add 4
	ld b, a
	ld a, $30
	call PushOamSprite
	ld a, c
	add 12
	ld b, a
	ld a, $32
	call PushOamSprite

	ld a, c
	sub 4
	jr c, .skipArmL
	ld b, a
	ld a, $2E
	call PushOamSprite
.skipArmL:
	ld a, c
	sub 12
	ret c
	ld b, a
	ld a, $34
	jp PushOamSprite

.right:
	ld a, [wTmpLinkPal]
	or OAM_XFLIP
	ld e, a
	ld a, [wTmpTopY]
	ld d, a
	ld b, c
	ld a, $2C
	call PushOamSprite
	ld a, c
	add 8
	ld b, a
	ld a, $2A
	call PushOamSprite

	ld a, [wTmpBotY]
	ld d, a
	ld a, c
	sub 4
	jr c, .skipBackR
	ld b, a
	ld a, $32
	call PushOamSprite
.skipBackR:
	ld a, c
	add 4
	ld b, a
	ld a, $30
	call PushOamSprite

	ld a, c
	add 12
	ld b, a
	ld a, $2E
	call PushOamSprite
	ld a, c
	add 20
	ld b, a
	ld a, $34
	jp PushOamSprite

SelectStandardPoseIndex:
	ld a, [wSwordStance]
	cp SWORD_UP
	jr z, .upThrust
	cp SWORD_DOWN
	jr z, .downThrust

	ld a, [wLinkState]
	cp LSTATE_CROUCH
	jr z, .crouch
	cp LSTATE_CROUCH_STAB
	jr z, .crouch

	ld a, [wLinkGrounded]
	and a
	jr z, .jump

	ld a, [wLinkVelXLo]
	ld b, a
	ld a, [wLinkVelXHi]
	or b
	jr z, .idle

	ld a, [wLinkAnimTimer]
	rrca
	rrca
	and %0000_0011
	cp 1
	jr z, .walk1
	cp 3
	jr z, .walk2
.idle:
	xor a
	ret
.walk1:
	ld a, 1
	ret
.walk2:
	ld a, 2
	ret
.jump:
	ld a, 3
	ret
.crouch:
	ld a, 4
	ret
.upThrust:
	ld a, 5
	ret
.downThrust:
	ld a, 6
	ret

LinkPoseTable:
	db $00, $02, $04, $06 ; 0: Idle
	db $08, $0A, $0C, $0E ; 1: Walk 1
	db $00, $02, $10, $12 ; 2: Walk 2
	db $00, $02, $14, $06 ; 3: Jump
	db $16, $18, $1A, $1C ; 4: Crouch
	db $36, $38, $3A, $3C ; 5: Up Thrust
	db $3E, $40, $42, $44 ; 6: Down Thrust

SECTION "PlayerTmpVars", WRAM0
wTmpTileTL:  db
wTmpTileTR:  db
wTmpTileBL:  db
wTmpTileBR:  db
wTmpTopY:    db
wTmpBotY:    db
wTmpLinkPal: db

SECTION "PlayerBankedTowns", ROMX, BANK[BANK_TOWNS]

; Called from level.asm SelectRoom (already in BANK_TOWNS).
; Patches any currently unlocked Quest Door and open Healer Door on town street rooms.
PatchTownUnlockedDoorsInBuffer::
	ld a, [wCurrentTown]
	cp 8
	ret nc
	ld e, a
	ld d, 0
	ld hl, TownStreetCountTable
	add hl, de
	ld a, [wCurrentRoom]
	cp [hl]
	ret nc
	; Check quest-locked Wise Man / Special door (Towns 0..6)
	ld a, [wCurrentTown]
	cp 7
	jr nc, .chkHealOpenPatch
	call BitMaskA
	ld b, a
	ld a, [wTownDoorOpenMask]
	and b
	jr z, .chkHealOpenPatch
	ld a, [wCurrentTown]
	add a, a
	ld e, a
	ld d, 0
	ld hl, TownQuestDoorTable
	add hl, de
	ld a, [hli] ; streetRoom
	ld b, a
	ld a, [wCurrentRoom]
	cp b
	jr nz, .chkHealOpenPatch
	ld e, [hl] ; doorCol
	call .openDoorColE
.chkHealOpenPatch:
	ld a, [wRauruDoorState]
	bit 0, a
	ret z
	ld a, [wHealDoorRoom]
	ld b, a
	ld a, [wCurrentRoom]
	cp b
	ret nz
	ld a, [wHealDoorCol]
	ld e, a
.openDoorColE:
	ld l, e
	ld h, 0
	ld d, h
	add hl, hl
	add hl, hl
	add hl, hl
	add hl, de ; col * 9
	ld de, wRoomBuffer + 5
	add hl, de
	ld a, 40 ; Open Door Top
	ld [hli], a
	ld a, 41 ; Open Door Black
	ld [hli], a
	ld [hl], a
	ret

; Scans active town's doors table and open Healer door for metatile col C.
; Returns Carry set if room change triggered, Carry clear otherwise.
CheckTownDoorTriggerBanked:
	; 1. Check active open Healer Door on street room (PAD_UP)
	ld a, [wCurrentTown]
	cp 8
	jp nc, .scanTable
	ld e, a
	ld d, 0
	ld hl, TownStreetCountTable
	add hl, de
	ld a, [wCurrentRoom]
	cp [hl]
	jp nc, .scanTable
	ld a, [wRauruDoorState]
	bit 0, a
	jp z, .scanTable
	ld a, [wRauruHealState]
	and a
	jp nz, .scanTable
	ld a, [wHealDoorRoom]
	ld b, a
	ld a, [wCurrentRoom]
	cp b
	jr nz, .scanTable
	ldh a, [hKeysPressed]
	bit B_PAD_UP, a
	jr z, .scanTable
	ld a, [wHealDoorCol]
	sub c
	jr nc, .healPosDiff
	cpl
	inc a
.healPosDiff:
	cp 2
	jr nc, .scanTable
	; Verify door col row 7 in buffer is open (41)
	ld a, [wHealDoorCol]
	ld l, a
	ld h, 0
	ld d, h
	ld e, l
	add hl, hl
	add hl, hl
	add hl, hl
	add hl, de ; col * 9
	ld de, wRoomBuffer + 7
	add hl, de
	ld a, [hl]
	cp 41
	jr nz, .scanTable
	; Trigger inline Healer House walk-in!
	ld a, [wRauruDoorState]
	res 0, a
	ld [wRauruDoorState], a
	; Compute doorway pixel X = wHealDoorCol * 16 in DE
	ld a, [wHealDoorCol]
	ld l, a
	ld h, 0
	add hl, hl
	add hl, hl
	add hl, hl
	add hl, hl
	ld d, h
	ld e, l
	ld a, [wLinkX + 1]
	cp d
	jr c, .healDirL
	jr nz, .healDirR
	ld a, [wLinkX]
	cp e
	jr c, .healDirL
	jr z, .healDirFlip
.healDirR:
	xor a
	jr .setHealDir
.healDirL:
	ld a, 1
	jr .setHealDir
.healDirFlip:
	ld a, [wLinkFacing]
	xor 1
.setHealDir:
	ld [wRauruHealDir], a
	xor a
	ld [wLinkStabTimer], a
	ld [wSwordStance], a
	ld [wLinkState], a
	ld [wLinkVelXHi], a
	ld [wLinkVelYLo], a
	ld [wLinkVelYHi], a
	inc a
	ld [wLinkVelXLo], a
	ld [wRauruHealState], a
	and a
	ret

.scanTable:
	; HL = TownDescTable[wCurrentTown].doorsTable (+6)
	ld a, [wCurrentTown]
	ld l, a
	ld h, 0
	add hl, hl ; *2
	ld d, h
	ld e, l
	add hl, hl ; *4
	add hl, hl ; *8
	add hl, de ; *10
	ld de, TownDescTable + 6
	add hl, de
	ld a, [hli]
	ld h, [hl]
	ld l, a
.loop:
	ld a, [hli] ; flags or $FF end
	cp $FF
	jr z, .notFound
	ld b, a ; B = flags (bits0..1=key, bit4=questLock, bit5=rooftopY<64)
	ld a, [hli] ; srcRoom
	ld d, a
	ld a, [wCurrentRoom]
	cp d
	jr nz, .skip7
	ld a, [hli] ; minCol
	dec a
	cp c
	jr nc, .skip6
	ld a, [hli] ; maxCol
	cp c
	jr c, .skip5
	bit 4, b ; Quest door unlocked?
	jr z, .chkRoofY
	push hl
	ld a, [wCurrentTown]
	call BitMaskA
	ld e, a
	ld a, [wTownDoorOpenMask]
	and e
	pop hl
	jr z, .skip5
.chkRoofY:
	bit 5, b ; Rooftop Y < 64?
	jr z, .chkKey
	ld a, [wLinkY]
	cp 64
	jr nc, .skip5
.chkKey:
	ld a, b
	and $03
	ld d, a
	ldh a, [hKeysPressed]
	bit 1, d
	jr nz, .chkEither
	bit 0, d
	jr nz, .chkDown
	bit B_PAD_UP, a
	jr z, .skip5
	jr .matched
.chkDown:
	bit B_PAD_DOWN, a
	jr z, .skip5
	jr .matched
.chkEither:
	and PAD_UP | PAD_DOWN
	jr z, .skip5
.matched:
	ld a, [hli] ; dstRoom
	ld [wNextRoom], a
	ld a, [hli] ; dstX_lo
	ld [wRoomSpawnX], a
	ld a, [hli] ; dstX_hi
	ld [wRoomSpawnX + 1], a
	ld a, [hli] ; dstY
	ld [wRoomSpawnY], a
	ld a, [hl]  ; dstFacing
	ld [wRoomSpawnFacing], a
	scf
	ret
.skip7:
	inc hl
.skip6:
	inc hl
.skip5:
	ld de, 5
	add hl, de
	jr .loop
.notFound:
	and a
	ret
