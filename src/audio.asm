include "hardware.inc"
include "macros.inc"
include "constants.inc"
include "audio.inc"

; =============================================================================
; Zelda II DMG 4-Channel Audio Engine (drives audio_data.asm in AUDIO_BANK)
; =============================================================================
SECTION "AudioVars", WRAM0
wAudioMuted::  db
wMusicTrack::  db ; High-level MUSIC_* (0..9)
wCurSong::     db ; Internal SONG_* ($FF = none)
wSecListPtr:   dw ; Pointer to SongSecs_* in AUDIO_BANK
wLoopSecIdx:   db
wNextSongId:   db
wSecIdx:       db

; Section channel properties
wSecCh2Env:    db
wSecCh2Duty:   db
wSecCh1Env:    db
wSecCh1Duty:   db
wSecFlags:     db
wVibPhase:     db
wCh3NoteActive: db
wCh1BgmPlaying: db
wCh1BgmPeriod:  dw

; Stream pointers & frame countdowns
wCh2Ptr:       dw
wCh2Timer:     db
wCh1Ptr:       dw
wCh1Timer:     db
wCh3Ptr:       dw
wCh3Timer:     db
wCh4Ptr:       dw
wCh4Timer:     db

; Concurrent SFX drivers (CH1 melodic/sweep SFX & CH4 noise SFX)
wSfx1Rem::     db
wSfx1Ptr:      dw
wSfx1First:    db
wSfx1Active:   db
wSfx1Pending:  db
wSfx1Duty:     db
wSfx1Env:      db
wSfx1Prio:     db
wSfx1Rich:     db
wSfx4Rem:      db
wSfx4Ptr:      dw
wSfx4First:    db
wSfx4Active:   db
wSfx4Pending:  db
wSfx4Env:      db
wSfx4Prio:     db
wSfx4EnvMode:  db
wSfx4LastEnv:  db
wTmpSfxPrio:   db
wLowHpDelay:   db
wSfxEnd:

SECTION "AudioTrampolines", ROM0

; Release both SFX channels
; before stopping music, since normal song changes preserve active effects.
StopEncounterAudio::
	call ClearSfxState
	xor a
	ldh [rAUD1SWEEP], a
	ld a, MUSIC_OFF
	jp PlayMusic

ClearSfxState:
	ld hl, wSfx1Rem
	ld bc, wSfxEnd - wSfx1Rem
	xor a
	jp MemSet

InitAudio::
	ldh a, [hCurRomBank]
	push af
	ld a, AUDIO_BANK
	SetRomBank
	call InitAudioBanked
	pop af
	SetRomBank
	ret

PlayMusic::
	ld b, a
	ldh a, [hCurRomBank]
	push af
	ld a, AUDIO_BANK
	SetRomBank
	ld a, b
	call PlayMusicBanked
	pop af
	SetRomBank
	ret

PlaySfx::
	ld b, a
	ldh a, [hCurRomBank]
	push af
	ld a, AUDIO_BANK
	SetRomBank
	ld a, b
	call PlaySfxBanked
	pop af
	SetRomBank
	ret

UpdateAudio::
	ldh a, [hCurRomBank]
	push af
	ld a, AUDIO_BANK
	SetRomBank
	call UpdateAudioBanked
	pop af
	SetRomBank
	ret

SECTION "AudioCode", ROMX, BANK[AUDIO_BANK]

; -----------------------------------------------------------------------------
; InitAudioBanked: Enables DMG APU, loads 4-bit triangle wave into CH3 Wave RAM
; -----------------------------------------------------------------------------
InitAudioBanked:
	ld a, AUDENA_ON
	ldh [rAUDENA], a
	ld a, $77
	ldh [rAUDVOL], a
	ld a, $FF
	ldh [rAUDTERM], a

	call ClearSfxState
	xor a
	ld [wAudioMuted], a
	ld [wMusicTrack], a
	ld [wCh1BgmPlaying], a
	ld [wCh3NoteActive], a
	ld [wVibPhase], a
	ld a, SONG_NONE
	ld [wCurSong], a

	; Copy 16-byte triangle waveform into Wave RAM ($FF30-$FF3F)
	xor a
	ldh [rAUD3ENA], a
	ld hl, AudioTriWave
	ld de, rAUD3WAVE_0
	ld b, 16
.waveLoop:
	ld a, [hli]
	ld [de], a
	inc de
	dec b
	jr nz, .waveLoop
	ld a, AUD3ENA_ON
	ldh [rAUD3ENA], a
	ld a, AUD3LEVEL_MUTE
	ldh [rAUD3LEVEL], a
	ret

; -----------------------------------------------------------------------------
; PlayMusicBanked: Switches to high-level MUSIC_* track A (no-op if already playing)
; -----------------------------------------------------------------------------
PlayMusicBanked:
	ld b, a
	ld a, [wMusicTrack]
	cp b
	ret z
	; Keep overworld intro/main seamless when transitioning between North Castle & Overworld
	cp MUSIC_OVERWORLD_INTRO
	jr nz, .switchTrack
	ld a, b
	cp MUSIC_OVERWORLD
	ret z
.switchTrack:
	ld a, b
	ld [wMusicTrack], a

	and a
	jr z, .stopAll

	ld a, [wMusicTrack]
	cp NUM_MUSIC_TRACKS
	jr c, .inRange
	xor a
.inRange:
	ld e, a
	ld d, 0
	ld hl, MusicTrackToSong
	add hl, de
	ld a, [hl]
	jr StartSongBanked

.stopAll:
	ld a, SONG_NONE
	ld [wCurSong], a
	jp SilenceBgmChannels

SilenceBgmChannels:
	ld a, [wSfx1Active]
	and a
	jr nz, .skipCh1
	xor a
	ldh [rAUD1ENV], a
.skipCh1:
	xor a
	ldh [rAUD2ENV], a
	ld a, AUD3LEVEL_MUTE
	ldh [rAUD3LEVEL], a
	ld a, [wSfx4Active]
	and a
	ret nz
	xor a
	ldh [rAUD4ENV], a
	ret

; Expects AUDIO_BANK active, A = SONG_* ID
StartSongBanked:
	cp SONG_NONE
	jr z, .stopSong
	cp NUM_SONGS
	jr nc, .stopSong

	ld [wCurSong], a
	call SilenceBgmChannels
	ld a, [wCurSong]
	; SongTable entry = 4 bytes: loop_sec, next_song, dw SectionList
	add a, a
	add a, a
	ld e, a
	ld d, 0
	ld hl, SongTable
	add hl, de
	ld a, [hli]
	ld [wLoopSecIdx], a
	ld a, [hli]
	ld [wNextSongId], a
	ld a, [hli]
	ld [wSecListPtr], a
	ld a, [hl]
	ld [wSecListPtr + 1], a

	xor a
	ld [wSecIdx], a
	jr LoadSectionBanked

.stopSong:
	ld a, SONG_NONE
	ld [wCurSong], a
	jp SilenceBgmChannels

; Expects AUDIO_BANK active. Loads section wSecListPtr[wSecIdx].
; Handles section list end ($0000) -> loop or chain next song.
LoadSectionBanked:
	ld a, [wSecIdx]
	add a, a
	ld e, a
	ld d, 0
	ld a, [wSecListPtr]
	ld l, a
	ld a, [wSecListPtr + 1]
	ld h, a
	add hl, de
	ld a, [hli]
	ld h, [hl]
	ld l, a
	or h
	jr nz, .haveSec

	; Reached end of section list ($0000)
	ld a, [wLoopSecIdx]
	cp $FF
	jr z, .checkChain
	ld [wSecIdx], a
	jr LoadSectionBanked

.checkChain:
	ld a, [wNextSongId]
	cp SONG_NONE
	jp z, .endStop
	jp StartSongBanked

.endStop:
	ld [wCurSong], a
	jp SilenceBgmChannels

.haveSec:
	; 13-byte section header
	ld a, [hli]
	ld [wSecCh2Env], a
	ld a, [hli]
	ld [wSecCh2Duty], a
	ld a, [hli]
	ld [wSecCh1Env], a
	ld a, [hli]
	ld [wSecCh1Duty], a
	ld a, [hli]
	ld [wSecFlags], a
	xor a
	ld [wCh1BgmPlaying], a
	ld [wCh3NoteActive], a

	ld a, [hli]
	ld [wCh2Ptr], a
	ld a, [hli]
	ld [wCh2Ptr + 1], a
	ld a, [hli]
	ld [wCh1Ptr], a
	ld a, [hli]
	ld [wCh1Ptr + 1], a
	ld a, [hli]
	ld [wCh3Ptr], a
	ld a, [hli]
	ld [wCh3Ptr + 1], a
	ld a, [hli]
	ld [wCh4Ptr], a
	ld a, [hl]
	ld [wCh4Ptr + 1], a

	ld a, 1
	ld [wCh2Timer], a
	ld [wCh1Timer], a
	ld [wCh3Timer], a
	ld [wCh4Timer], a
	ret

; -----------------------------------------------------------------------------
; PlaySfx: Starts NES-accurate SFX A (1..NUM_SFX) on CH1 or CH4
; -----------------------------------------------------------------------------
PlaySfxBanked:
	ld b, a
	ld a, [wAudioMuted]
	and a
	ret nz
	ld a, b
	and a
	ret z
	cp NUM_SFX + 1
	ret nc

	; Check SFX priority from SfxPrioTable[B - 1]
	dec b ; 0-based
	push bc
	ld e, b
	ld d, 0
	ld hl, SfxPrioTable
	add hl, de
	ld a, [hl]
	ld [wTmpSfxPrio], a
	pop bc

	; SfxTable entry (6 bytes): kind, duty, env, len, dw data
	ld a, b
	add a, a
	add a, b ; *3
	add a, a ; *6
	ld e, a
	ld d, 0
	ld hl, SfxTable
	add hl, de

	ld a, [hli] ; kind
	ld b, [hl]  ; duty
	inc hl
	ld c, [hl]  ; env
	inc hl
	ld d, [hl]  ; len
	inc hl
	ld e, [hl]  ; data lo
	inc hl
	ld h, [hl]  ; data hi
	ld l, e

	push af
	bit 0, a
	jr nz, .ch4Sfx

	; Priority check against active/pending CH1 SFX
	ld a, [wSfx1Active]
	ld e, a
	ld a, [wSfx1Pending]
	or e
	jr z, .ch1PrioOk
	ld a, [wSfx1Prio]
	ld e, a
	ld a, [wTmpSfxPrio]
	cp e
	jr nc, .ch1PrioOk
	pop af
	ret
.ch1PrioOk:
	pop af
	and $02
	ld [wSfx1Rich], a
	ld a, [wTmpSfxPrio]
	ld [wSfx1Prio], a
	; SFX_KIND_CH1_SWEEP (queued for UpdateAudioBanked to avoid mid-frame NR12 glitch)
	ld a, b
	ld [wSfx1Duty], a
	ld a, c
	ld [wSfx1Env], a
	ld a, d
	ld [wSfx1Rem], a
	ld a, l
	ld [wSfx1Ptr], a
	ld a, h
	ld [wSfx1Ptr + 1], a
	ld a, 1
	ld [wSfx1Pending], a
	ret

.ch4Sfx:
	ld a, [wSfx4Active]
	ld e, a
	ld a, [wSfx4Pending]
	or e
	jr z, .ch4PrioOk
	ld a, [wSfx4Prio]
	ld e, a
	ld a, [wTmpSfxPrio]
	cp e
	jr nc, .ch4PrioOk
	pop af
	ret
.ch4PrioOk:
	pop af
	and $02
	ld [wSfx4EnvMode], a
	ld a, [wTmpSfxPrio]
	ld [wSfx4Prio], a
	ld a, c
	ld [wSfx4Env], a
	ld a, d
	ld [wSfx4Rem], a
	ld a, l
	ld [wSfx4Ptr], a
	ld a, h
	ld [wSfx4Ptr + 1], a
	ld a, 1
	ld [wSfx4Pending], a
	ret

; -----------------------------------------------------------------------------
; UpdateAudioBanked: Ticks BGM streams and active CH1/CH4 SFX frames
; -----------------------------------------------------------------------------
UpdateAudioBanked:
	ld a, [wAudioMuted]
	and a
	ret nz

	call UpdateLowHpWarning
	call TickSfx1Banked
	call TickSfx4Banked

	ld a, [wCurSong]
	cp SONG_NONE
	call nz, TickSongBanked
	ret

; NES 7:$D4D1 tests the last container (32 NES units, 16 here).
; Only queue in normal gameplay, never in the music-off encounter loop.
UpdateLowHpWarning:
	ld a, [wGameMode]
	cp MODE_SIDESCROLL
	jr nz, .reset
	ld a, [wMusicTrack]
	and a
	jr z, .reset
	ld a, [wCrystalSeqState]
	and a
	jr nz, .reset
	ld a, [wHp]
	dec a
	cp 16
	jr nc, .reset ; also rejects 0 HP
	ld hl, wLowHpDelay
	ld a, [hl]
	and a
	jr z, .try
	dec [hl]
	ret
.try:
	ld a, [wSfx1Pending]
	and a
	ret nz
	ld a, [wSfx1Active]
	and a
	ret nz
	ld [hl], 47 ; 6:$93AE starts a 48-frame cycle
	ld a, SFX_LOW_HP
	jp PlaySfxBanked
.reset:
	xor a
	ld [wLowHpDelay], a
	; Priority zero is reserved for the warning. Let TickSfx1 restore BGM.
	ld a, [wSfx1Prio]
	and a
	ret nz
	ld [wSfx1Rem], a
	ret

TickSfx1Banked:
	ld a, [wSfx1Pending]
	and a
	jr z, .noPend
	xor a
	ld [wSfx1Pending], a
	ld a, [wSfx1Rich]
	and a
	jr nz, .initRich1
	xor a
	ldh [rAUD1SWEEP], a
	ld a, [wSfx1Duty]
	ldh [rAUD1LEN], a
	ld a, [wSfx1Env]
	ldh [rAUD1ENV], a
	jr .initDone1
.initRich1:
	ld a, [wSfx1Duty]
	ldh [rAUD1SWEEP], a
.initDone1:
	ld a, 1
	ld [wSfx1First], a
	ld [wSfx1Active], a
.noPend:
	ld a, [wSfx1Active]
	and a
	ret z
	ld a, [wSfx1Rem]
	and a
	jr nz, .playFrame
	xor a
	ld [wSfx1Active], a
	ld [wSfx1Prio], a
	ld [wSfx1Rich], a
	; Restore sustained CH1 BGM note if still active, else mute
	ld a, [wCh1BgmPlaying]
	and a
	jr z, .muteCh1
	ld a, [wCh1Timer]
	cp 3
	jr c, .muteCh1
	xor a
	ldh [rAUD1SWEEP], a
	ld a, [wSecCh1Duty]
	ldh [rAUD1LEN], a
	ld a, [wSecCh1Env]
	ldh [rAUD1ENV], a
	ld a, [wCh1BgmPeriod]
	ldh [rAUD1LOW], a
	ld a, [wCh1BgmPeriod + 1]
	or AUD1HIGH_RESTART
	ldh [rAUD1HIGH], a
	ret
.muteCh1:
	xor a
	ldh [rAUD1SWEEP], a
	ldh [rAUD1ENV], a
	ret
.playFrame:
	dec a
	ld [wSfx1Rem], a

	ld a, [wSfx1Rich]
	and a
	jr nz, .playRich1

	ld a, [wSfx1Ptr]
	ld l, a
	ld a, [wSfx1Ptr + 1]
	ld h, a
	ld a, [hli]
	ldh [rAUD1LOW], a
	ld a, [hli]
	ld b, a
	ld a, l
	ld [wSfx1Ptr], a
	ld a, h
	ld [wSfx1Ptr + 1], a

	; Bit 7 of high byte = per-note retrigger flag
	bit 7, b
	jr z, .chkFirst1
	res 7, b
	jr .doRestart1
.chkFirst1:
	ld a, [wSfx1First]
	and a
	jr z, .noRestart
.doRestart1:
	xor a
	ld [wSfx1First], a
	ld a, b
	or AUD1HIGH_RESTART
	ld b, a
.noRestart:
	ld a, b
	ldh [rAUD1HIGH], a
	ret
.playRich1:
	ld a, [wSfx1Ptr]
	ld l, a
	ld a, [wSfx1Ptr + 1]
	ld h, a
	ld a, [hli]
	ld d, a ; period lo
	ld a, [hli]
	ld b, a ; period hi | bit7 retrig
	ld a, [hli]
	ld c, a ; (vol << 4) | duty
	ld a, l
	ld [wSfx1Ptr], a
	ld a, h
	ld [wSfx1Ptr + 1], a

	; Duty bits (bits 0..1 -> bits 6..7 of rAUD1LEN)
	ld a, c
	rrca
	rrca
	and $C0
	ldh [rAUD1LEN], a

	; Constant volume (bits 4..7 -> rAUD1ENV, step=0)
	ld a, c
	and $F0
	ldh [rAUD1ENV], a
	jr z, .richSilent1

	ld a, d
	ldh [rAUD1LOW], a
	bit 7, b
	jr z, .chkFirst1
	res 7, b
	jr .doRestart1
.richSilent1:
	ld a, 1
	ld [wSfx1First], a
	ret

TickSfx4Banked:
	ld a, [wSfx4Pending]
	and a
	jr z, .noPend
	xor a
	ld [wSfx4Pending], a
	ldh [rAUD4LEN], a
	ld a, [wSfx4EnvMode]
	and a
	jr nz, .initEnv4
	ld a, [wSfx4Env]
	ldh [rAUD4ENV], a
	jr .initDone4
.initEnv4:
	ld a, $FF
	ld [wSfx4LastEnv], a
.initDone4:
	ld a, 1
	ld [wSfx4First], a
	ld [wSfx4Active], a
.noPend:
	ld a, [wSfx4Active]
	and a
	ret z
	ld a, [wSfx4Rem]
	and a
	jr nz, .playFrame
	xor a
	ld [wSfx4Active], a
	ld [wSfx4Prio], a
	ld [wSfx4EnvMode], a
	ldh [rAUD4ENV], a
	ret
.playFrame:
	dec a
	ld [wSfx4Rem], a

	ld a, [wSfx4EnvMode]
	and a
	jr nz, .playEnv4

	ld a, [wSfx4Ptr]
	ld l, a
	ld a, [wSfx4Ptr + 1]
	ld h, a
	ld a, [hli]
	ldh [rAUD4POLY], a
	ld a, l
	ld [wSfx4Ptr], a
	ld a, h
	ld [wSfx4Ptr + 1], a

	ld a, [wSfx4First]
	and a
	jr z, .noRestart
	xor a
	ld [wSfx4First], a
	ld a, AUD4GO_RESTART
	ldh [rAUD4GO], a
.noRestart:
	ret
.playEnv4:
	ld a, [wSfx4Ptr]
	ld l, a
	ld a, [wSfx4Ptr + 1]
	ld h, a
	ld a, [hli]
	ldh [rAUD4POLY], a
	ld a, [hli]
	ld b, a ; rAUD4ENV byte
	ld a, l
	ld [wSfx4Ptr], a
	ld a, h
	ld [wSfx4Ptr + 1], a

	ld a, [wSfx4LastEnv]
	cp b
	ret z
	ld a, b
	ld [wSfx4LastEnv], a
	ldh [rAUD4ENV], a
	and a
	ret z
	ld a, AUD4GO_RESTART
	ldh [rAUD4GO], a
	ret

TickSongBanked:
	; Advance vibrato phase
	ld a, [wVibPhase]
	inc a
	ld [wVibPhase], a
	; --- CH2 (Master timing track!) ---
	ld a, [wCh2Timer]
	dec a
	ld [wCh2Timer], a
	jr nz, .tickCh1

	ld a, [wCh2Ptr]
	ld l, a
	ld a, [wCh2Ptr + 1]
	ld h, a
	ld a, [hli]
	and a
	jr nz, .playCh2

	; End of master section -> advance to next section (or loop/chain) immediately
	ld a, [wSecIdx]
	inc a
	ld [wSecIdx], a
	call LoadSectionBanked
	ld a, [wCurSong]
	cp SONG_NONE
	ret z
	jr TickSongBanked

.playCh2:
	ld b, a ; Note ID (1=rest, 2+=period)
	ld a, [hli]
	ld [wCh2Timer], a
	ld a, l
	ld [wCh2Ptr], a
	ld a, h
	ld [wCh2Ptr + 1], a

	ld a, b
	cp 1
	jr z, .restCh2
	call LookupNotePeriodDE
	call ApplyVibratoDE
	ld a, [wSecCh2Duty]
	ldh [rAUD2LEN], a
	ld a, [wSecCh2Env]
	ldh [rAUD2ENV], a
	ld a, e
	ldh [rAUD2LOW], a
	ld a, d
	or AUD2HIGH_RESTART
	ldh [rAUD2HIGH], a
	jr .tickCh1
.restCh2:
	xor a
	ldh [rAUD2ENV], a

.tickCh1:
	ld a, [wCh1Ptr + 1]
	and a
	jr z, .tickCh3
	ld a, [wCh1Timer]
	dec a
	ld [wCh1Timer], a
	jr nz, .tickCh3

	ld a, [wCh1Ptr]
	ld l, a
	ld a, [wCh1Ptr + 1]
	ld h, a
	ld a, [hli]
	and a
	jr z, .endCh1
	ld b, a
	ld a, [hli]
	ld [wCh1Timer], a
	ld a, l
	ld [wCh1Ptr], a
	ld a, h
	ld [wCh1Ptr + 1], a

	; Don't touch CH1 if SFX is using CH1
	ld a, [wSfx1Active]
	and a
	jr nz, .tickCh3
	ld a, b
	cp 1
	jr z, .restCh1
	call LookupNotePeriodDE
	call ApplyVibratoDE
	ld a, e
	ld [wCh1BgmPeriod], a
	ld a, d
	ld [wCh1BgmPeriod + 1], a
	ld a, 1
	ld [wCh1BgmPlaying], a
	xor a
	ldh [rAUD1SWEEP], a
	ld a, [wSecCh1Duty]
	ldh [rAUD1LEN], a
	ld a, [wSecCh1Env]
	ldh [rAUD1ENV], a
	ld a, e
	ldh [rAUD1LOW], a
	ld a, d
	or AUD1HIGH_RESTART
	ldh [rAUD1HIGH], a
	jr .tickCh3
.restCh1:
	xor a
	ld [wCh1BgmPlaying], a
	ldh [rAUD1ENV], a
	jr .tickCh3
.endCh1:
	xor a
	ld [wCh1BgmPlaying], a
	ld [wCh1Ptr + 1], a

.tickCh3:
	ld a, [wCh3Ptr + 1]
	and a
	jr z, .tickCh4
	ld a, [wCh3Timer]
	dec a
	ld [wCh3Timer], a
	jr z, .loadCh3
	; CH3 staccato gating on last frame of active note for crisp NES bass separation
	cp 1
	jr nz, .tickCh4
	ld a, [wCh3NoteActive]
	and a
	jr z, .tickCh4
	ld a, AUD3LEVEL_MUTE
	ldh [rAUD3LEVEL], a
	jr .tickCh4
.loadCh3:

	ld a, [wCh3Ptr]
	ld l, a
	ld a, [wCh3Ptr + 1]
	ld h, a
	ld a, [hli]
	and a
	jr z, .endCh3
	ld b, a
	ld a, [hli]
	ld [wCh3Timer], a
	ld a, l
	ld [wCh3Ptr], a
	ld a, h
	ld [wCh3Ptr + 1], a

	ld a, b
	cp 1
	jr z, .restCh3
	ld a, 1
	ld [wCh3NoteActive], a
	ld a, b
	call LookupNotePeriodDE
	xor a
	ldh [rAUD3ENA], a
	ld a, AUD3ENA_ON
	ldh [rAUD3ENA], a
	ld a, AUD3LEVEL_100
	ldh [rAUD3LEVEL], a
	ld a, e
	ldh [rAUD3LOW], a
	ld a, d
	or AUD3HIGH_RESTART
	ldh [rAUD3HIGH], a
	jr .tickCh4
.restCh3:
	xor a
	ld [wCh3NoteActive], a
	ld a, AUD3LEVEL_MUTE
	ldh [rAUD3LEVEL], a
	jr .tickCh4
.endCh3:
	xor a
	ld [wCh3NoteActive], a
	ld [wCh3Ptr + 1], a

.tickCh4:
	ld a, [wCh4Ptr + 1]
	and a
	ret z
	ld a, [wCh4Timer]
	dec a
	ld [wCh4Timer], a
	ret nz

	ld a, [wCh4Ptr]
	ld l, a
	ld a, [wCh4Ptr + 1]
	ld h, a
	ld a, [hli]
	and a
	jr z, .endCh4
	ld b, a
	ld a, [hli]
	ld [wCh4Timer], a
	ld a, l
	ld [wCh4Ptr], a
	ld a, h
	ld [wCh4Ptr + 1], a

	ld a, [wSfx4Active]
	and a
	ret nz
	ld a, b
	cp 1
	ret z ; Rest = let envelope fade naturally
	add a, a
	ld e, a
	ld d, 0
	ld hl, GbDrumTable
	add hl, de
	xor a
	ldh [rAUD4LEN], a
	ld a, [hli]
	ldh [rAUD4ENV], a
	ld a, [hl]
	ldh [rAUD4POLY], a
	ld a, AUD4GO_RESTART
	ldh [rAUD4GO], a
	ret
.endCh4:
	xor a
	ld [wCh4Ptr + 1], a
	ret

; Input A = Note ID (AUDIO_BANK active), Output DE = 11-bit GB period
LookupNotePeriodDE:
	add a, a
	ld e, a
	ld d, 0
	ld hl, GbNotePeriods
	add hl, de
	ld e, [hl]
	inc hl
	ld d, [hl]
	ret

; Applies subtle pitch vibrato to DE when wSecFlags & 1 is set
ApplyVibratoDE:
	ld a, [wSecFlags]
	and 1
	ret z
	ld a, [wVibPhase]
	rrca
	rrca
	and 3
	ret z
	cp 2
	ret z
	cp 1
	jr z, .plus1
	dec de
	ret
.plus1:
	inc de
	ret
