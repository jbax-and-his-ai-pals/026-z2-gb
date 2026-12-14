if !def(MACROS_INC)
def MACROS_INC equ 1

; Load two 8-bit immediates into a 16-bit register pair: lb bc, high, low
MACRO lb
	ld \1, ((\2) << 8) | (\3)
ENDM

; Switch MBC5 ROM bank (banks 1-255) and track active bank in HRAM
MACRO SetRomBank
	ldh [hCurRomBank], a
	ld [rROMB0], a
ENDM

; Convert ASCII character in register A (uppercase / digits / punctuation) to UI tile index
; Clobbers A (note: handled mostly via LookupAsciiTile subroutine in hud.asm)

ENDC ; MACROS_INC
