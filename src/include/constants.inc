if !def(CONSTANTS_INC)
def CONSTANTS_INC equ 1

; Default DMG 4-shade palettes (%11=Black, %10=Dark, %01=Light, %00=White)
def PAL_BG_DEFAULT   equ %11_10_01_00
def PAL_BG_UNLIT_CAVE equ %11_11_10_11 ; Unlit cave: faint dark-gray rock highlights on black
def PAL_OBJ0_DEFAULT equ %11_10_01_00 ; Link & warm enemies (1=Light, 2=Dark, 3=Black)
def PAL_OBJ0_LIVES   equ %10_01_00_00 ; Lives screen Link on black BG (1=White, 2=Light, 3=Dark)
def PAL_OBJ1_DEFAULT equ %11_01_10_00 ; Dark/Blue/Armored enemies
def PAL_OBJ1_UNLIT_CAVE equ %10_11_11_00 ; Unlit cave enemies: faint dark-gray outline, black body
def PAL_OBJ_FLASH    equ %01_00_11_00 ; Hurt flash
def PAL_OBJ1_TITLE   equ %11_00_01_00 ; Title sword & stars (2=White, 1=Light, 3=Black)
def PAL_OBJ1_CASTLE  equ %00_01_10_00 ; North Castle torches (1=Dark, 2=Light, 3=White)
def PAL_OBJ1_FOREST_SPEC equ %00_01_10_00 ; Area 0x2B Blue Aches & P-Bag on black sky (1=Dark, 2=Light, 3=White)

; Title Screen Sub-Phases (within MODE_TITLE)
def TITLE_PHASE_LOGO       equ 0
def TITLE_PHASE_SCROLL     equ 1
def TITLE_PHASE_HOLD_END   equ 2
def TITLE_PHASE_FILESELECT equ 3

; MBC5 ROM Banks
def BANK_GFX     equ 1
def BANK_PALACE1 equ 2
def BANK_WORLD   equ 3
def BANK_AUDIO   equ 4
def BANK_BATTLE  equ 5
def BANK_GFX2    equ 6
def BANK_UNIQUE  equ 7
def BANK_PALACE2 equ 8
def BANK_PALACE3 equ 9
def BANK_PALACE4 equ 10
def BANK_PALACE5 equ 11
def BANK_PALACE6 equ 12
def BANK_GP      equ 13
def BANK_GP2     equ 18
def BANK_TOWNS   equ 14
def BANK_CAVES   equ 15
def BANK_CODE_UI equ 16
def BANK_CODE_AI equ 17
def BANK_GFX3    equ 19

; Game State Machine
def MODE_TITLE      equ 0
def MODE_OVERWORLD  equ 1
def MODE_SIDESCROLL equ 2
def MODE_PAUSE      equ 3
def MODE_DIALOG     equ 4
def MODE_LEVELUP    equ 5
def MODE_GAMEOVER   equ 6
def MODE_LIVES      equ 7
def MODE_ENDING     equ 8

; Side-scroll scene subtypes
def SCENE_PALACE1 equ 0
def SCENE_TOWN    equ 1
def SCENE_CASTLE  equ 2
def SCENE_BATTLE  equ 3
def SCENE_CAVE    equ 4

; Room & Metatile dimensions (16x16 metatiles)
def ROOM_WIDTH_META  equ 64
def ROOM_HEIGHT_META equ 9
def ROOM_WIDTH_PX    equ ROOM_WIDTH_META * 16 ; 1024 px
def CAM_MAX_X        equ ROOM_WIDTH_PX - SCREEN_WIDTH_PX ; 864 px
def CASTLE_WIDTH_PX  equ 48 * 16 ; 768 px (North Castle 48-metatile hall)
def CASTLE_CAM_MAX_X equ CASTLE_WIDTH_PX - SCREEN_WIDTH_PX ; 608 px

; Palace 1 Metatile IDs (0..15)
def MT_EMPTY       equ 0
def MT_WALL_BG     equ 1
def MT_BRICK       equ 2
def MT_GROUND      equ 3
def MT_COL_TOP     equ 4
def MT_COL_BODY    equ 5
def MT_STATUE_TOP  equ 6
def MT_STATUE_BOT  equ 7
def MT_PEDESTAL    equ 8
def MT_WINDOW_TOP  equ 9
def MT_WINDOW_BOT  equ 10
def MT_CURTAIN_TOP equ 11
def MT_CURTAIN_BOT equ 12
def MT_BREAKABLE   equ 13
def MT_ELEVATOR    equ 14
def MT_BRIDGE      equ 15
def MT_SHRINE_C0   equ 16
def MT_SHRINE_C1   equ 17
def MT_LAVA        equ 18
def MT_FALSE_WALL  equ 19
def MT_PILLAR      equ 20
def MT_SHRINE_C5   equ 21
def MT_SHRINE_C6   equ 22
def MT_SHRINE_C7   equ 23
def MT_SHRINE_C8   equ 24
def MT_SHRINE_C9   equ 25
def MT_SHRINE_CA   equ 26
def MT_SHRINE_CB   equ 27
def MT_SHRINE_CC   equ 28
def MT_SHRINE_CD   equ 29
def MT_SHRINE_CE   equ 30

; Metatile collision types
def COLL_PASSABLE   equ 0
def COLL_SOLID      equ 1
def COLL_PLATFORM   equ 2
def COLL_LAVA       equ 3
def COLL_WATER      equ 4
def COLL_FALSE_WALL equ 5

; Overworld dimensions & terrain types (West Hyrule 64x75, Death Mountain 64x46)
def OW_MAP_W          equ 64
def OW_WH_MAP_H       equ 75
def OW_DM_MAP_H       equ 46
def OW_MAP_H          equ 75
def OW_MAX_CAM_X      equ OW_MAP_W * 16 - 160 ; 864 px
def OW_MAX_CAM_Y_WH   equ OW_WH_MAP_H * 16 - 128 ; 1072 px (128px viewport below 16px HUD)
def OW_MAX_CAM_Y_DM   equ OW_DM_MAP_H * 16 - 128 ; 608 px
def OW_VIEW_H         equ 128
def OW_NORTH_CASTLE_X equ 23
def OW_NORTH_CASTLE_Y equ 22
def OW_RAURU_X        equ 46
def OW_RAURU_Y        equ 24
def OW_RUTO_X         equ 2
def OW_RUTO_Y         equ 6
def OW_SARIA_N_X      equ 8
def OW_SARIA_N_Y      equ 59
def OW_SARIA_S_X      equ 8
def OW_SARIA_S_Y      equ 61
def OW_MIDO_X         equ 60
def OW_MIDO_Y         equ 45
def OW_PALACE1_X      equ 62
def OW_PALACE1_Y      equ 2
def OW_PALACE2_X      equ 11
def OW_PALACE2_Y      equ 34
def OW_PALACE3_X      equ 57
def OW_PALACE3_Y      equ 68
def OW_WH_RAFT_X      equ 61
def OW_WH_RAFT_Y      equ 67
def OW_EH_RAFT_X      equ 1
def OW_EH_RAFT_Y      equ 46
def OW_EH_MAZE_X      equ 63
def OW_EH_MAZE_Y      equ 10
def OW_MI_DOCK_X      equ 32
def OW_MI_DOCK_Y      equ 37
def OW_NABOORU_X      equ 23
def OW_NABOORU_Y      equ 30
def OW_DARUNIA_X      equ 3
def OW_DARUNIA_Y      equ 3
def OW_RIVER_DEVIL_X equ 19
def OW_RIVER_DEVIL_Y equ 44
def OW_FLUTE_Y       equ 70 ; two tiles north of Three-Eye Rock
; Persistent bits in wTownFlags + 1 (bit 1 is the Magic Key spell).
def FLAG_DEVIL_GONE equ 0
def FLAG_P6_REVEALED equ 2
def FLAG_KASUTO_REVEALED equ 3
def OW_NEW_KASUTO_X   equ 61
def OW_NEW_KASUTO_Y   equ 51
def OW_OLD_KASUTO_X   equ 34
def OW_OLD_KASUTO_Y   equ 69
def OW_PALACE4_X      equ 60
def OW_PALACE4_Y      equ 28
def OW_PALACE5_X      equ 62
def OW_PALACE5_Y      equ 30
def OW_PALACE6_X      equ 45
def OW_PALACE6_Y      equ 72
def OW_GP_X           equ 4
def OW_GP_Y           equ 43

def OWT_TOWN      equ 0
def OWT_CAVE      equ 1
def OWT_CASTLE    equ 2
def OWT_BRIDGE    equ 3
def OWT_DESERT    equ 4
def OWT_GRASS     equ 5
def OWT_FOREST    equ 6
def OWT_SWAMP     equ 7
def OWT_GRAVE     equ 8
def OWT_ROAD      equ 9
def OWT_LAVA      equ 10
def OWT_MOUNTAIN  equ 11
def OWT_WATER     equ 12
def OWT_RIVER     equ 13
def OWT_PALACE    equ 14
def OWT_ROCK      equ 15

; Link physics & combat constants (8.8 fixed point for subpixels)
def LINK_START_X     equ 32          ; Outdoors left of Palace 1 steps
def LINK_START_Y     equ 128         ; Standing on outdoor ground (row 8)
def LINK_ELEV_X      equ 632         ; Centered on elevator (cols 39..40)
def LINK_ELEV_Y_ENT  equ 96          ; Elevator Y in Entrance (row 6)
def LINK_ELEV_Y_HALL equ 112         ; Elevator Y in Central Hall (row 7)

def LINK_HITBOX_W    equ 10          ; Collision width (centered within 16px sprite)
def LINK_HITBOX_OFS  equ 3           ; Left offset from sprite X to collision box
def LINK_STAND_H     equ 26          ; Standing collision height
def LINK_CROUCH_H    equ 18          ; Crouching collision height

def LINK_ACCEL_SUB   equ $48
def LINK_DECEL_SUB   equ $60
def LINK_MAX_VX_FP   equ $0180
def LINK_JUMP_VEL_FP equ -$03A0
def LINK_GRAVITY_SUB equ $30
def LINK_FAST_GRAV   equ $58
def LINK_MAX_VY      equ 4

def LINK_STAB_FRAMES equ 14
def LINK_STAB_ACTIVE equ 4

; Elevator ride states (wElevState)
def ELEV_IDLE       equ 0
def ELEV_EXIT_DOWN  equ 1
def ELEV_EXIT_UP    equ 2
def ELEV_ENTER_DOWN equ 3
def ELEV_ENTER_UP   equ 4

; Link states
def LSTATE_NORMAL      equ 0
def LSTATE_CROUCH      equ 1
def LSTATE_STAB        equ 2
def LSTATE_CROUCH_STAB equ 3

; Sword visual stance passed to renderer
def SWORD_NONE equ 0
def SWORD_MID  equ 1
def SWORD_LOW  equ 2
def SWORD_UP   equ 3
def SWORD_DOWN equ 4

; Enemy / Interactive Actor types
def MAX_ACTORS      equ 12
def ACTOR_STRIDE    equ 16

def ENT_NONE        equ 0
def ENT_BOT         equ 1
def ENT_STALFOS     equ 2
def ENT_KNUCKLE_ORG equ 3
def ENT_KNUCKLE_RED equ 4
def ENT_KNUCKLE_BLU equ 5
def ENT_HORSEHEAD   equ 6
def ENT_BUBBLE      equ 7
def ENT_KEY         equ 8
def ENT_RED_JAR     equ 9
def ENT_PBAG        equ 10
def ENT_FAIRY       equ 11
def ENT_LOCKED_DOOR equ 12
def ENT_CRYSTAL     equ 13
def ENT_TOWN_WIZARD equ 14
def ENT_TOWN_NPC    equ 15
def ENT_CANDLE      equ 16
def ENT_BEAM        equ 17
def ENT_ENEMY_BOLT  equ 18
def ENT_TORCH_FLAME equ 19
def ENT_HAMMER      equ 20
def ENT_LOWDER      equ 21
def ENT_MOBLIN      equ 22
def ENT_OCTOROK     equ 23
def ENT_DEELER      equ 24
def ENT_GELDARM     equ 25
def ENT_MEGMAT      equ 26
def ENT_MOA         equ 27
def ENT_DAIRA       equ 28
def ENT_GORIYA      equ 29
def ENT_DEATH_POOF  equ 30
def ENT_HEART_CONT  equ 31
def ENT_MAGIC_CONT  equ 32
def ENT_1UP_DOLL    equ 33
def ENT_BLUE_JAR    equ 34
def ENT_KEY_ITEM    equ 35
def ENT_HELMETHEAD  equ 36
def ENT_REBONACK    equ 37
def ENT_CAROCK      equ 38
def ENT_GOOMA       equ 39
def ENT_BARBA       equ 40
def ENT_FOKKA       equ 41
def ENT_WIZROBE     equ 42
def ENT_THUNDERBIRD equ 43
def ENT_DARK_LINK   equ 44
def ENT_SWORD_MASTER equ 45
def ENT_ACHE        equ 46
def ENT_WOSU        equ 47
def ENT_BAGOBAGO    equ 48
def ENT_MYU         equ 49
def ENT_TEKTITE     equ 50
def ENT_LEEVER      equ 51
def ENT_ARULOWDER   equ 52
def ENT_ZORA        equ 53
def ENT_GIROBOKKU   equ 54
def ENT_BOON        equ 55
def ENT_LIZALFOS    equ 56
def ENT_BUBBLE_GEN  equ 57
def ENT_ROCK_GEN    equ 58
def ENT_MOBLIN_GEN  equ 59
def ENT_ACHE_GEN    equ 60
def ENT_ORB_SHOOTER equ 61
def ENT_ENERGY_ORB  equ 62
def ENT_BLOCK_GEN   equ 63
def ENT_FALL_BLOCK  equ 64
def ENT_GP_BARRIER  equ 65
; These rooms have no boss overlay. Reuse the first two boss OBJ pairs.
def SPR_HAZARD      equ $78

; Permanent UI/Font tile indices at $8A00-$8FFF (Window & Dialog tiles, signed byte)
def TILE_SPACE     equ $A0
def TILE_DIGIT0    equ $A1 ; 0..9 -> $A1..$AA
def TILE_LETTER_A  equ $AB ; A..Z -> $AB..$C4
def TILE_COLON     equ $C5
def TILE_DASH      equ $C6
def TILE_SLASH     equ $C7
def TILE_PERIOD    equ $C8
def TILE_EXCLAM    equ $C9
def TILE_QUESTION  equ $CA
def TILE_COMMA     equ $CB
def TILE_CURSOR    equ $CC
def TILE_BAR_0     equ $CD
def TILE_BAR_1     equ $CE
def TILE_BAR_2     equ $CF
def TILE_KEY_ICON  equ $D0
def TILE_HEART     equ $D1
def TILE_BOX_TL    equ $D2
def TILE_BOX_T     equ $D3
def TILE_BOX_TR    equ $D4
def TILE_BOX_L     equ $D5
def TILE_BOX_R     equ $D6
def TILE_BOX_BL    equ $D7
def TILE_BOX_B     equ $D8
def TILE_BOX_BR    equ $D9
def TILE_SWORD     equ $DA
def TILE_TRIFORCE  equ $DB
def TILE_COPYRIGHT equ $DC
def TILE_JAR       equ $DD

; Shared Sprite 8x16 tile pair base indices ($8000-$88DF)
def SPR_BEAM       equ $46
def SPR_KEY        equ $48
def SPR_JAR        equ $4A
def SPR_PBAG       equ $4C
def SPR_FAIRY      equ $4E
def SPR_FAIRY2     equ $FE
def SPR_OW_LINK_DOWN  equ $50
def SPR_OW_LINK_SIDE1 equ $52
def SPR_OW_MON_L      equ $54
def SPR_OW_MON_R      equ $56
def SPR_OW_LINK_SIDE2 equ $9C
def SPR_OW_LINK_UP    equ $9E
def SPR_WIZARD_TOP    equ $58 ; $58/$5A
def SPR_WIZARD_BOT    equ $5C ; $5C/$5E
def SPR_BOT_REST   equ $60
def SPR_BOT_JUMP   equ $62
def SPR_STALFOS    equ $64 ; 4 pairs: $64..$6A
def SPR_KNUCKLE    equ $6C ; 6 pairs: $6C..$76
def SPR_HORSEHEAD  equ $78 ; 6 pairs: $78..$82 (Head $78/$7A, Torso $7C/$7E, Legs0 $80/$82)
def SPR_HORSEHEAD_LEGS1 equ $EC ; $EC/$EE: Palace 1 Boss Room overlay walk frame 1 legs
def SPR_HORSEHEAD_ATK1  equ $F0 ; $F0/$F2: Palace 1 Boss Room overlay windup torso
def SPR_HORSEHEAD_MACE1 equ $F4 ; $F4:     Palace 1 Boss Room overlay windup mace (8x16)
def SPR_HORSEHEAD_MACE2 equ $F6 ; $F6/$F8: Palace 1 Boss Room overlay thrust mace (16x16)
def SPR_HORSEHEAD_ATK2  equ $FA ; $FA/$FC: Palace 1 Boss Room overlay thrust torso
def SPR_BUBBLE     equ $84
def SPR_DOOR       equ $86
def SPR_CRYSTAL    equ $88
def SPR_ELEVATOR_BAR equ $8A ; Palace overlay ($88A0)
def SPR_WOSU_TOP     equ $8C ; Palace overlay ($88C0-$897F: Top $8C/$8E, Bot F1 $90/$92, Bot F2 $94/$96)
def SPR_WOSU_BOT1    equ $90
def SPR_WOSU_BOT2    equ $94
def SPR_BOSS_BAR_0   equ $8C ; Boss room overlay ($88C0-$895F: 0/4..4/4 bars)
def SPR_OLDWOM_TOP    equ $8A ; $8A/$8C (Town overlay)
def SPR_MAN_TOP       equ $8E ; $8E/$90 (Town overlay)
def SPR_MAN_BOT1      equ $92 ; $92/$94 (Town overlay stand)
def SPR_MAN_BOT2      equ $96 ; $96/$98 (Town overlay walk)
def SPR_TITLE_HILT_L  equ $8C
def SPR_TITLE_HILT_R  equ $8E
def SPR_TITLE_GUARD_L equ $90
def SPR_TITLE_GUARD_R equ $92
def SPR_TITLE_BLADE_L equ $94
def SPR_TITLE_BLADE_R equ $96
def SPR_TITLE_STAR_A  equ $98
def SPR_TITLE_STAR_B  equ $9A
def SPR_TORCH_FLAME   equ $DE
def SPR_TORCH_STAND   equ $E0
def SPR_TORCH_A       equ $DE
def SPR_TORCH_B       equ $E0
def SPR_HAMMER        equ $E2
def SPR_CANDLE        equ $E4
def SPR_LOWDER_L1     equ $E6
def SPR_LOWDER_R      equ $E8
def SPR_LOWDER_L2     equ $EA
def SPR_OW_MON2_L     equ $EE
def SPR_OW_MON2_R     equ $F0
def SPR_OW_FAIRY1_L   equ $54
def SPR_OW_FAIRY1_R   equ $56
def SPR_OW_FAIRY2_L   equ $EE
def SPR_OW_FAIRY2_R   equ $F0
; Overworld Encounter Overlay ($88C0-$897F, loaded on Overworld entry)
def SPR_OW_WEAK1_L    equ $8C
def SPR_OW_WEAK1_R    equ $8E
def SPR_OW_WEAK2_L    equ $90
def SPR_OW_WEAK2_R    equ $92
def SPR_OW_HARD_L     equ $94
def SPR_OW_HARD_R     equ $96
def SPR_KEY_ITEM      equ $9A ; Dynamic Key Item slot ($89A0-$89BF in Palace/Town)
def SPR_HEART_CONT    equ $9C ; Heart/Magic Container ($89C0 in Side-Scroll)
def SPR_1UP_DOLL      equ $9E ; 1-Up Doll ($89E0 in Side-Scroll)
def SPR_FOKKA_TL      equ $8C ; Great Palace overlay ($88C0-$895F)
def SPR_FOKKA_TR      equ $8E
def SPR_FOKKA_BOT     equ $90
def SPR_WIZROBE_TOP   equ $94
def SPR_WIZROBE_BOT   equ $94
def SPR_WOMAN_TOP     equ $F2 ; $F2/$F4
def SPR_WOMAN_BOT1    equ $F6 ; $F6/$F8 (stand)
def SPR_WOMAN_BOT2    equ $FA ; $FA/$FC (walk)
def SPR_STALFOS_WALK2 equ $F2 ; $F2/$F4 (Palace overlay)
def SPR_KNUCKLE_WALK2 equ $F6 ; $F6/$F8 (Palace overlay)
def SPR_THUNDER_F2_TL equ $F2 ; $F2/$F4 (GP Room 53 overlay)
def SPR_THUNDER_F2_BL equ $F6 ; $F6/$F8 (GP Room 53 overlay)

; Battle Overlay Sprites (loaded into $88A0, $8F20, $8780, $8580 during combat SCENE_BATTLE)
def SPR_MOBLIN_F1_TL equ $8A
def SPR_MOBLIN_F1_TR equ $8C
def SPR_MOBLIN_F1_BL equ $8E
def SPR_MOBLIN_F1_BR equ $90
def SPR_MOBLIN_F2_TL equ $8A
def SPR_MOBLIN_F2_TR equ $8C
def SPR_MOBLIN_F2_BL equ $92
def SPR_MOBLIN_F2_BR equ $94
def SPR_SPEAR        equ $96
def SPR_WEB_STRAND   equ $98
def SPR_MEGMAT_L     equ $9A
def SPR_MEGMAT_R     equ $9C
def SPR_BATTLE_POOF  equ $9E
def SPR_PALACE_POOF  equ $98
def SPR_PALACE_POOF2 equ $FA
def SPR_XP_0         equ $50
def SPR_XP_1         equ $52
def SPR_XP_2         equ $54
def SPR_XP_3         equ $56
def SPR_XP_5         equ $EE
def SPR_XP_7         equ $F0
def SPR_OCTOROK_L    equ $F2
def SPR_OCTOROK_R    equ $F4
def SPR_DEELER_L     equ $F6
def SPR_DEELER_R     equ $F8
def SPR_GELDARM      equ $FA
def SPR_GELDARM_SEG  equ $FC
def SPR_DAIRA_TL     equ $78
def SPR_DAIRA_TR     equ $7A
def SPR_DAIRA_BL     equ $7C
def SPR_DAIRA_BR     equ $7E
def SPR_MOA          equ $80
def SPR_ROCK         equ $82
def SPR_ACHE_PERCH   equ $84
def SPR_ACHE_F1      equ $86
def SPR_ACHE_F2      equ $88
def SPR_GORIYA_TL    equ $58
def SPR_GORIYA_TR    equ $5A
def SPR_GORIYA_BL    equ $5C
def SPR_GORIYA_BR    equ $5E

; WH/DM Extra Overlay ($8640..$86BF: $64..$6A)
def SPR_BAGO_F1      equ $64
def SPR_BAGO_F2      equ $66
def SPR_MYU          equ $68
def SPR_BLUE_JAR     equ $6A

; EH/MI Overlay ($8580..$85FF = Tektite $58..$5E, $8640..$877F = Leever/Aru/Zora/Giro,
;                $8780..$87BF = Boon $78..$7A, $88A0..$897F = Lizalfos/Bago)
def SPR_TEKTITE_F1_L equ $58
def SPR_TEKTITE_F1_R equ $5A
def SPR_TEKTITE_F2_L equ $5C
def SPR_TEKTITE_F2_R equ $5E
def SPR_LEEVER_EMRG  equ $64
def SPR_LEEVER_S1    equ $66
def SPR_LEEVER_S2    equ $68
def SPR_ARULOWDER_L  equ $6A
def SPR_ARULOWDER_R  equ $6C
def SPR_ZORA_RIPPLE  equ $6E
def SPR_ZORA_F1      equ $70
def SPR_ZORA_F2      equ $72
def SPR_GIRO_F1      equ $74
def SPR_GIRO_F2      equ $76
def SPR_BOON_F1      equ $78
def SPR_BOON_F2      equ $7A
def SPR_LIZ_TL       equ $8A
def SPR_LIZ_TR       equ $8C
def SPR_LIZ_BL       equ $8E
def SPR_LIZ_BR       equ $90
def SPR_LIZ_ALT      equ $92
def SPR_EH_BAGO_F1   equ $94
def SPR_EH_BAGO_F2   equ $96

; Overworld encounter types & pool limits
def OW_ENC_NONE       equ 0
def OW_ENC_WEAK       equ 1
def OW_ENC_HARD       equ 2
def OW_ENC_FAIRY      equ 3
def OW_ENC_SPEC_50    equ 4
def OW_ENC_SPEC_100   equ 5
def OW_SECRET_PBAG50  equ $20 ; Bit 5 of wBrokenBoulders: WH (37, 12) 50 EXP P-Bag
def OW_SECRET_PBAG100 equ $40 ; Bit 6 of wBrokenBoulders: WH (20, 56) 100 EXP P-Bag
def MAX_OW_MONS       equ 6
def OW_MON_STRIDE     equ 8

; Spells bitmask (wSpellsUnlocked)
def SPELL_BIT_SHIELD  equ 0
def SPELL_BIT_JUMP    equ 1
def SPELL_BIT_LIFE    equ 2
def SPELL_BIT_FAIRY   equ 3
def SPELL_BIT_FIRE    equ 4
def SPELL_BIT_REFLECT equ 5
def SPELL_BIT_SPELL   equ 6
def SPELL_BIT_THUNDER equ 7

; Active spell buff bits (wActiveBuffs)
def BUFF_SHIELD  equ 0
def BUFF_JUMP    equ 1
def BUFF_FAIRY   equ 2
def BUFF_FIRE    equ 3
def BUFF_REFLECT equ 4

; SRAM layout ($A000..$BFFF): 3 slots of 128 bytes (v2 magic $5A/$33)
def SRAM_SLOT_SIZE equ 128
def SRAM_MAGIC_0   equ $5A
def SRAM_MAGIC_1   equ $33

; Audio SFX IDs
def SFX_NONE    equ 0
def SFX_SWORD   equ 1
def SFX_HIT     equ 2
def SFX_CLINK   equ 3
def SFX_JUMP    equ 4
def SFX_PICKUP  equ 5
def SFX_LEVELUP equ 6
def SFX_HURT    equ 7
def SFX_DOOR    equ 8
def SFX_BEAM       equ 9
def SFX_EXPLODE    equ 10
def SFX_TEXT_BLIP  equ 11
def SFX_LOW_HP     equ 12
def SFX_SPELL      equ 13
def SFX_ENEMY_DIE  equ 14
def SFX_CURSOR     equ 15
def SFX_KEY_UNLOCK equ 16
def SFX_ELEVATOR   equ 17
def SFX_LINK_DIE   equ 18
def SFX_CRYSTAL    equ 19
def SFX_DEFLECT    equ 20
def SFX_FAIRY      equ 21
def SFX_FIRE       equ 22
def SFX_BOSS_ROAR  equ 23
def SFX_ENCOUNTER  equ 24
def SFX_PAUSE      equ 25
def SFX_ENCOUNTER_EXIT equ 26
def SFX_FLUTE      equ 27
def SFX_ENEMY_HIT  equ 28
def SFX_DROP       equ 29
def SFX_CONFIRM    equ 30

; Key Items bitmasks (wKeyItems low byte: bits 0..7, high byte: bits 0..4)
def KEYITEM_GLOVE       equ 0
def KEYITEM_RAFT        equ 1
def KEYITEM_FLUTE       equ 2
def KEYITEM_CROSS       equ 3
def KEYITEM_BOOTS       equ 4
def KEYITEM_MAGIC_KEY   equ 5
def KEYITEM_TROPHY      equ 6
def KEYITEM_MIRROR      equ 7
def KEYITEM_HI_MEDICINE equ 0
def KEYITEM_HI_WATER    equ 1
def KEYITEM_HI_CHILD    equ 2
def KEYITEM_HI_LETTER   equ 3
def KEYITEM_HI_CLEAR    equ 4

; Unique Cave/Biome metatile counts & Overworld Key Area kind IDs
def CAVE_MT_COUNT  equ 20
def BIOME_MT_COUNT equ 50
def KEY_AREA_CAVE  equ 1
def KEY_AREA_BIOME equ 2
def KEY_AREA_BAGU  equ 3
def KEY_AREA_TOMB  equ 4

ENDC ; CONSTANTS_INC
