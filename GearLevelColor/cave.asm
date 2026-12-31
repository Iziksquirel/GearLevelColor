; Source of Data.Code (NASM: nasm -f bin cave.asm -o cave.bin; the bytes after the first 1280 are Data.Code).
; The block starts with the level table, 10 categories x 128 item numbers, one byte each. Plugin.cs fills it from Data.Levels.
; Each part below is entered from one replaced instruction, saves the registers it uses, tints if needed, runs the
; replaced instruction and goes back. The equipment page's three also run the instructions up to the one that sets the colour, since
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

; "Offered items" list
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
        movzx ecx, byte [r13 + 0x99]
        movzx edx, word [r13 + 0x86]
        mov rax, [rbp + 0x5E8]
        call check
        restore
        mov [rsp + 0x28], r15           ; replaced instruction
        movss [rsp + 0x20], xmm12       ; skipped instruction
        colour
        exit

; "Equipped ..." above that list
        align 16, int3
slot:   push rax
        push rcx
        push rdx
        movzx ecx, byte [r12 + 0x99]
        movzx edx, word [r12 + 0x86]
        mov rax, [rbp + 0x5E8]
        call check
        restore
        movdqu xmm0, [r12 + 8]          ; replaced instruction
        movshdup xmm1, xmm6             ; skipped instructions
        movdqu [rsp + 0x28], xmm0
        movss [rsp + 0x20], xmm1
        colour
        exit

; "Equipment:" on the Status page. The same page shows other players (byte +0x535A = 1); their gear stays white.
        align 16, int3
status: push rax
        push rcx
        push rdx
        movzx ecx, byte [r13 + rdi + 0x99]
        movzx edx, word [r13 + rdi + 0x86]
        mov rax, [rbp + 0x5E8]
        cmp byte [rax + 0x535A], 1
        je .other
        call check
        jmp .done
.other: clc
.done:  restore
        movups xmm0, [r13 + rdi + 8]    ; replaced instruction
        movups [rsp + 0x28], xmm0       ; skipped instructions
        movss [rsp + 0x20], xmm10
        colour
        exit

; Trade window: the item list and both offers. One place draws the rows of all its parts. It has no item records there, only
; entries of 4 bytes: word item number, byte category, signed byte count.
; Part = qword [rbp + 0xA0] - 1: 1 = own offer, 2 = the other player's offer (3 entries each), 6 = item list. r14 = row, from 0.
        align 16, int3
trade:  push rax
        push rcx
        push rdx
        push r8
        push r9
        mov r8, [rbp + 0x270]           ; game state
        mov rax, [rbp + 0xA0]
        cmp r14, 5
        jae .skip
        cmp eax, 7
        je .list
        cmp r14, 3
        jae .skip
        lea rdx, [r8 + r14*4 + 0x224C]
        cmp eax, 2
        je .entry
        add rdx, 12
        cmp eax, 3
        je .entry
        jmp .skip
.list:  mov rax, [r8 + 0x1F58]          ; first row on the screen
        add rax, r14
        cmp rax, 104
        jae .skip
        lea rdx, [r8 + rax*4 + 0x2068]
.entry: mov edx, [rdx]
        test edx, 0x808000              ; an empty entry, as the game checks it
        jnz .skip
        test edx, edx                   ; no more than 0 of it: no name either
        js .skip
        cmp edx, 0x1000000
        jb .skip
        mov ecx, edx
        shr ecx, 16
        movzx ecx, cl                   ; category
        movzx edx, dx                   ; item number
; Items that a player made have a stand-in number. The game's table for those: control bytes at +0x1ED8 (below 0x80 = in use),
; size - 1 at +0x1EE0, number in use at +0x1EF0. Its entries of 24 bytes lie before the control bytes, last one first:
; word stand-in, word item number, byte category, byte +6 = 2 when it stands for nothing.
        cmp qword [r8 + 0x1EF0], 0
        je .check
        mov r9, [r8 + 0x1ED8]
        mov rax, [r8 + 0x1EE0]
        cmp rax, 4096
        jae .check
        push rbx
        lea rbx, [r9 - 24]
.find:  cmp byte [r9], 0x80
        jae .next
        cmp [rbx], dx
        je .found
.next:  inc r9
        sub rbx, 24
        dec rax
        jns .find
        pop rbx
        jmp .check
.found: movzx edx, word [rbx + 2]
        movzx ecx, byte [rbx + 4]
        cmp byte [rbx + 6], 2
        pop rbx
        je .skip
.check: mov rax, r8
        call check
        jnc .skip
        tint rbp + 0x224
.skip:  pop r9
        pop r8
        restore
        mov ecx, 0x3F000000             ; replaced instruction
        exit
