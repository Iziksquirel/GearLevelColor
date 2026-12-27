; Source of Data.Code (NASM: nasm -f bin cave.asm -o cave.bin; the bytes after the first 1280 are Data.Code).
; The block starts with the level table, 10 categories x 128 item numbers, one byte each. Plugin.cs fills it from Data.Levels.
; Each part below is entered from one replaced instruction, saves the registers it uses, tints if needed, runs the
; replaced instruction and goes back. The last three also run the instructions up to the one that sets the colour, since
; that one can't be replaced itself (it crosses an 8-byte block), and go back after it. "exit" jumps are 0 here; Plugin.cs writes the real distances.
;
; Item record: byte +0x99 = category (0-9 = equipment), word +0x86 = item number.
; Game state:  byte +0x190 bit 0 = level is valid, word +0x1CC = player level.
; Text colour: R, G, B bytes, 0x80 = normal. Red = G and B at a quarter of R, so dimmed rows stay dimmed.

bits 64
org 0

table:  times 1280 db 0

; ecx = category, edx = item number, rax = game state. Carry set when the item is 6 or more levels above the player.
check:  cmp ecx, 10
        jae .no
        cmp edx, 128
        jae .no
        shl ecx, 7
        add ecx, edx
        lea rdx, [rel table]
        movzx ecx, byte [rdx + rcx]     ; item level, 0 = unknown
        test ecx, ecx
        je .no
        test byte [rax + 0x190], 1
        je .no
        movsx eax, word [rax + 0x1CC]   ; player level
        test eax, eax
        jle .no
        sub ecx, eax
        cmp ecx, 6
        jl .no
        stc
        ret
.no:    clc
        ret

%macro tint 1                           ; the colour's R byte; G and B follow it
        movzx eax, byte [%1]
        shr eax, 2
        mov [%1 + 1], al
        mov [%1 + 2], al
%endmacro

%macro restore 0
        pop rdx
        pop rcx
        pop rax
%endmacro

%macro exit 0
        db 0xE9
        dd 0
%endmacro

; Item list
        align 16, int3
list:   push rax
        push rcx
        push rdx
        movzx ecx, byte [rdx + 0x99]
        movzx edx, word [rdx + 0x86]
        mov rax, [rbp + 0x348]
        call check
        jnc .skip
        tint rbp + 0x1F4
.skip:  restore
        movzx eax, byte [rdx + 0x99]    ; replaced instruction
        exit

; Shop and storage
        align 16, int3
shop:   push rax
        push rcx
        push rdx
        movzx ecx, byte [r13 + 0x99]
        movzx edx, word [r13 + 0x86]
        mov rax, rbx
        call check
        jnc .skip
        tint rbp + 0x2CC
.skip:  restore
        lea rcx, [rbp + 0x260]          ; replaced instruction
        exit

; Your own offered items in a trade
        align 16, int3
offer:  push rax
        push rcx
        push rdx
        movzx ecx, byte [r14 + 0x99]
        movzx edx, word [r14 + 0x86]
        mov rax, [rbp + 0x258]
        call check
        jnc .skip
        tint rbp + 0xCC
.skip:  restore
        mov [rbp + 0xCF], al            ; replaced instruction
        exit

; Item details. The colour is an argument on the stack of the replaced call; the return address, three pushes and
; its own place (0x38) make 0x58. The exit goes on to the function that call went to.
        align 16, int3
detail: push rax
        push rcx
        push rdx
        movzx ecx, byte [rbp + 0xE9]
        movzx edx, word [rbp + 0xD6]
        mov rax, rbx
        call check
        jnc .skip
        mov dword [rsp + 0x58], 0x202080
.skip:  restore
        nop
        exit

; Equipped item in the details (entered by a jump, so no return address: 0x50)
        align 16, int3
worn:   push rax
        push rcx
        push rdx
        movzx ecx, byte [rbp + 0x1B9]
        movzx edx, word [rbp + 0x1A6]
        mov rax, rbx
        call check
        jnc .skip
        mov dword [rsp + 0x50], 0x202080
.skip:  restore
        mov rcx, [rbp + 0x448]          ; replaced instruction
        exit

; The Equipment page's lists. Their colour is set after the replaced instruction, so it is set here.
%macro colour 0                         ; from the carry that check left; pops and mov keep it
        mov dword [rsp + 0x38], 0x808080
        jnc %%normal
        mov dword [rsp + 0x38], 0x202080
%%normal:
%endmacro

; "Available ..." list for one slot
        align 16, int3
avail:  push rax
        push rcx
        push rdx
        movzx ecx, byte [rdi + 0x99]
        movzx edx, word [rdi + 0x86]
        mov rax, [rbp + 0x5D8]
        call check
        restore
        mov [rsp + 0x28], rsi           ; replaced instruction
        movss [rsp + 0x20], xmm12       ; skipped instruction
        colour
        exit

; "Equipped ..." above that list
        align 16, int3
slot:   push rax
        push rcx
        push rdx
        movzx ecx, byte [r13 + 0x99]
        movzx edx, word [r13 + 0x86]
        mov rax, [rbp + 0x5D8]
        call check
        restore
        movdqu [rsp + 0x28], xmm0       ; replaced instruction
        movss [rsp + 0x20], xmm1        ; skipped instruction
        colour
        exit

; "Equipment:" on the Status page. The same page shows other players (byte +0x535A = 1); their gear stays white.
        align 16, int3
status: push rax
        push rcx
        push rdx
        movzx ecx, byte [r13 + rdi + 0x99]
        movzx edx, word [r13 + rdi + 0x86]
        mov rax, [rbp + 0x5D8]
        cmp byte [rax + 0x535A], 1
        je .other
        call check
        jmp .done
.other: clc
.done:  restore
        movups [rsp + 0x28], xmm0       ; replaced instruction
        movss [rsp + 0x20], xmm10       ; skipped instruction
        colour
        exit
