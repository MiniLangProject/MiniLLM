; SPDX-License-Identifier: Apache-2.0
; Win64 AVX2 / FMA / F16C primitives for MiniLLM. No CRT, no allocation.
; All buffer sizes and GGUF layouts are checked by std.llm_packed_cpu.
option casemap:none
.const
align 16
mask15 dd 15
mask3 dd 3
bias32 dd 32
one real4 1.0
zero real4 0.0
.code
CpuReady PROC
    push rbx
    mov eax, 1
    cpuid
    and ecx, 38001000h          ; OSXSAVE, AVX, F16C, FMA
    cmp ecx, 38001000h
    jne no_avx
    xor ecx, ecx
    xgetbv
    and eax, 6
    cmp eax, 6
    jne no_avx
    mov eax, 7
    xor ecx, ecx
    cpuid
    mov eax, ebx
    shr eax, 5
    and eax, 1
    pop rbx
    ret
no_avx:
    xor eax, eax
    pop rbx
    ret
CpuReady ENDP

; Unpack the low and high bit planes in groups of 8. The base scales are
; stored as FP16. As in the scalar decoder, each Q4/5 group has 32 values,
; each Q6 group has 16 and each Q8 group has 32.
UnsignedGroup MACRO g, bits
    IF g LT 4
        movzx eax, byte ptr [rsi+4+g]
        and eax, 63
        movzx edx, byte ptr [rsi+8+g]
        and edx, 63
    ELSE
        movzx eax, byte ptr [rsi+g]
        shr eax, 6
        shl eax, 4
        movzx edx, byte ptr [rsi+8+g]
        and edx, 15
        or eax, edx
        movzx edx, byte ptr [rsi+4+g]
        shr edx, 6
        shl edx, 4
        movzx ecx, byte ptr [rsi+8+g]
        shr ecx, 4
        or edx, ecx
    ENDIF
    vcvtsi2ss xmm1,xmm0,eax
    vcvtsi2ss xmm2,xmm0,edx
    vmulss xmm1,xmm1,xmm0
    vshufps xmm3,xmm0,xmm0,55h
    vmulss xmm2,xmm2,xmm3
    vbroadcastss ymm1,xmm1
    vbroadcastss ymm2,xmm2
    k = 0
    REPEAT 4
        vpmovzxbd ymm3,qword ptr [rsi+16+(bits-4)*32+(g/2)*32+k]
        IF g AND 1
            vpsrld ymm3,ymm3,4
        ENDIF
        vpand ymm3,ymm3,ymm5
        IF bits EQ 5
            vpmovzxbd ymm4,qword ptr [rsi+16+k]
            vpslld ymm4,ymm4,31-g
            vpsrld ymm4,ymm4,31
            vpslld ymm4,ymm4,4
            vpor ymm3,ymm3,ymm4
        ENDIF
        vcvtdq2ps ymm3,ymm3
        vfmsub132ps ymm3,ymm2,ymm1
        vmovups ymmword ptr [rdi+(g*32+k)*4],ymm3
        k = k + 8
    ENDM
ENDM

SignedGroup MACRO g
    movsx eax,byte ptr [rsi+192+g]
    vcvtsi2ss xmm1,xmm0,eax
    vmulss xmm1,xmm0,xmm1
    vbroadcastss ymm1,xmm1
    k = 0
    REPEAT 2
        vpmovzxbd ymm2,qword ptr [rsi+(g/8)*64+(g AND 3)*16+k]
        vpmovzxbd ymm3,qword ptr [rsi+128+(g/8)*32+(g AND 1)*16+k]
        IF g AND 4
            vpsrld ymm2,ymm2,4
        ENDIF
        vpand ymm2,ymm2,ymm5
        vpsrld ymm3,ymm3,((g/2) AND 3)*2
        vpand ymm3,ymm3,ymm4
        vpslld ymm3,ymm3,4
        vpor ymm2,ymm2,ymm3
        vpsubd ymm2,ymm2,ymm6
        vcvtdq2ps ymm2,ymm2
        vmulps ymm2,ymm2,ymm1
        vmovups ymmword ptr [rdi+(g*16+k)*4],ymm2
        k = k + 8
    ENDM
ENDM

Reduce MACRO
    vextractf128 xmm1,ymm0,1
    vaddps xmm0,xmm0,xmm1
    vmovhlps xmm1,xmm0,xmm0
    vaddps xmm0,xmm0,xmm1
    vshufps xmm1,xmm0,xmm0,55h
    vaddss xmm0,xmm0,xmm1
ENDM

; (weights at first row, inputs, outputs at first row, scratch,
;  kind, width in bytes of floats, output stride, rows, batch)
; A batch of zero is a request to decode a single embedding into scratch.
CpuProject PROC
    mov r11,rsp
    push rbx
    push rsi
    push rdi
    push rbp
    push r12
    push r13
    push r14
    push r15
    sub rsp,16
    vmovdqu xmmword ptr [rsp],xmm6
    mov rsi,rcx
    mov r12,rdx
    mov r13,r8
    mov r14,r9
    mov r15,[r11+48]
    mov rbx,[r11+64]
    vpbroadcastd ymm5,mask15
decode_row:
    mov rdi,r14
    lea rbp,[rdi+r15]
    mov eax,[r11+40]
    cmp eax,12
    je unpack4
    cmp eax,14
    je unpack6
    cmp eax,13
    je unpack5
    cmp eax,8
    je unpack8
    ; FP32
    mov rcx,r15
    shr rcx,3
    rep movsq
    jmp decoded
align 16
unpack4:
    vcvtph2ps xmm0,qword ptr [rsi]
    g4 = 0
    REPEAT 8
        UnsignedGroup %g4, 4
        g4 = g4+1
    ENDM
    add rsi,144
    add rdi,1024
    cmp rdi,rbp
    jb unpack4
    jmp decoded
align 16
unpack5:
    vcvtph2ps xmm0,qword ptr [rsi]
    g5 = 0
    REPEAT 8
        UnsignedGroup %g5, 5
        g5 = g5+1
    ENDM
    add rsi,176
    add rdi,1024
    cmp rdi,rbp
    jb unpack5
    jmp decoded
align 16
unpack6:
    vpbroadcastd ymm4,mask3
    vpbroadcastd ymm6,bias32
    movzx eax,word ptr [rsi+208]
    vmovd xmm0,eax
    vcvtph2ps xmm0,xmm0
    g6 = 0
    REPEAT 16
        SignedGroup %g6
        g6 = g6+1
    ENDM
    add rsi,210
    add rdi,1024
    cmp rdi,rbp
    jb unpack6
    jmp decoded
align 16
unpack8:
    vcvtph2ps xmm0,qword ptr [rsi]
    vbroadcastss ymm0,xmm0
    k = 0
    REPEAT 4
        vpmovsxbd ymm1,qword ptr [rsi+2+k]
        vcvtdq2ps ymm1,ymm1
        vmulps ymm1,ymm1,ymm0
        vmovups ymmword ptr [rdi+k*4],ymm1
        k = k+8
    ENDM
    add rsi,34
    add rdi,128
    cmp rdi,rbp
    jb unpack8
decoded:
    mov r10,[r11+72]
    test r10,r10
    jz done_project
    mov rdx,r12
    mov r8,r13
dot_row:
    vxorps ymm0,ymm0,ymm0
    vxorps ymm1,ymm1,ymm1
    vxorps ymm2,ymm2,ymm2
    vxorps ymm3,ymm3,ymm3
    xor ecx,ecx
align 16
dot_columns:
    vmovups ymm4,ymmword ptr [r14+rcx]
    vfmadd231ps ymm0,ymm4,ymmword ptr [rdx+rcx]
    vmovups ymm4,ymmword ptr [r14+rcx+32]
    vfmadd231ps ymm1,ymm4,ymmword ptr [rdx+rcx+32]
    vmovups ymm4,ymmword ptr [r14+rcx+64]
    vfmadd231ps ymm2,ymm4,ymmword ptr [rdx+rcx+64]
    vmovups ymm4,ymmword ptr [r14+rcx+96]
    vfmadd231ps ymm3,ymm4,ymmword ptr [rdx+rcx+96]
    add rcx,128
    cmp rcx,r15
    jb dot_columns
    vaddps ymm0,ymm0,ymm1
    vaddps ymm2,ymm2,ymm3
    vaddps ymm0,ymm0,ymm2
    Reduce
    vmovss dword ptr [r8],xmm0
    add rdx,r15
    add r8,[r11+56]
    dec r10
    jnz dot_row
    add r13,4
    dec rbx
    jnz decode_row
done_project:
    vmovdqu xmm6,xmmword ptr [rsp]
    add rsp,16
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbp
    pop rdi
    pop rsi
    pop rbx
    vzeroupper
    ret
CpuProject ENDP

; (inputs, weights or null for L2, result, head bytes, heads, epsilon*)
CpuNorm PROC
    mov r10,[rsp+40]
norm_head:
    xor eax,eax
    vxorps ymm0,ymm0,ymm0
norm_squares:
    vmovups ymm1,ymmword ptr [rcx+rax]
    vfmadd231ps ymm0,ymm1,ymm1
    add rax,32
    cmp rax,r9
    jb norm_squares
    Reduce
    test rdx,rdx
    jz norm_l2
    mov eax,r9d
    shr eax,2
    vcvtsi2ss xmm1,xmm0,eax
    vdivss xmm0,xmm0,xmm1
norm_l2:
    mov rax,[rsp+48]
    vaddss xmm0,xmm0,dword ptr [rax]
    vsqrtss xmm0,xmm0,xmm0
    vmovss xmm1,one
    vdivss xmm0,xmm1,xmm0
    vbroadcastss ymm0,xmm0
    xor eax,eax
norm_apply:
    vmulps ymm1,ymm0,ymmword ptr [rcx+rax]
    test rdx,rdx
    jz norm_store
    vmulps ymm1,ymm1,ymmword ptr [rdx+rax]
norm_store:
    vmovups ymmword ptr [r8+rax],ymm1
    add rax,32
    cmp rax,r9
    jb norm_apply
    add rcx,r9
    add r8,r9
    dec r10
    jnz norm_head
    vzeroupper
    ret
CpuNorm ENDP

.const
log2e real4 1.44269504089
negLn2 real4 -0.69314718056
expMin real4 -80.0
expMax real4 80.0
inv720 real4 0.00138888889
inv120 real4 0.00833333333
inv24 real4 0.04166666667
inv6 real4 0.16666666667
halfValue real4 0.5
exponentBias dd 127
.code
; exp(x) = 2^n * exp(x - n*ln2), |remainder| <= ln2/2.
; Degree-six Taylor polynomial evaluated with FMA. Preserves ymm4 and ymm5.
Exp8 MACRO
    vbroadcastss ymm1,expMin
    vmaxps ymm0,ymm0,ymm1
    vbroadcastss ymm1,expMax
    vminps ymm0,ymm0,ymm1
    vbroadcastss ymm1,log2e
    vmulps ymm1,ymm0,ymm1
    vroundps ymm1,ymm1,0
    vbroadcastss ymm2,negLn2
    vfmadd231ps ymm0,ymm1,ymm2
    vcvtps2dq ymm1,ymm1
    vpbroadcastd ymm2,exponentBias
    vpaddd ymm1,ymm1,ymm2
    vpslld ymm1,ymm1,23
    vbroadcastss ymm2,inv720
    FOR coeff,<inv120,inv24,inv6,halfValue,one,one>
        vbroadcastss ymm3,coeff
        vfmadd213ps ymm2,ymm0,ymm3
    ENDM
    vmulps ymm0,ymm2,ymm1
ENDM

; (gate, other, output, byte count, op) 0 SiLU*x, 1 sigmoid*x, 2 add, 3 SiLU
CpuGate PROC
    mov r10d,[rsp+40]
    xor eax,eax
    cmp r10d,2
    je sum_loop
    vbroadcastss ymm5,one
gate_loop:
    vmovups ymm4,ymmword ptr [rcx+rax]
    vxorps ymm0,ymm0,ymm0
    vsubps ymm0,ymm0,ymm4
    Exp8
    vaddps ymm0,ymm0,ymm5
    cmp r10d,1
    jne use_gate
    vmovaps ymm4,ymm5
use_gate:
    vdivps ymm0,ymm4,ymm0
    cmp r10d,3
    je store_gate
    vmulps ymm0,ymm0,ymmword ptr [rdx+rax]
store_gate:
    vmovups ymmword ptr [r8+rax],ymm0
    add rax,32
    cmp rax,r9
    jb gate_loop
    vzeroupper
    ret
sum_loop:
    vmovups ymm0,ymmword ptr [rcx+rax]
    vaddps ymm0,ymm0,ymmword ptr [rdx+rax]
    vmovups ymmword ptr [r8+rax],ymm0
    add rax,32
    cmp rax,r9
    jb sum_loop
    vzeroupper
    ret
CpuGate ENDP

; (mixed, oldest-first three-row history, taps transposed, result, vector bytes)
CpuConv PROC
    mov r10,[rsp+40]
    lea r11,[r10+r10*2]
    add r11,r8
conv_loop:
    vmovups ymm0,ymmword ptr [rdx]
    vmulps ymm0,ymm0,ymmword ptr [r8]
    vmovups ymm1,ymmword ptr [rdx+r10]
    vfmadd231ps ymm0,ymm1,ymmword ptr [r8+r10]
    vmovups ymmword ptr [rdx],ymm1
    vmovups ymm1,ymmword ptr [rdx+r10*2]
    vfmadd231ps ymm0,ymm1,ymmword ptr [r8+r10*2]
    vmovups ymmword ptr [rdx+r10],ymm1
    vmovups ymm1,ymmword ptr [rcx]
    vfmadd231ps ymm0,ymm1,ymmword ptr [r11]
    vmovups ymmword ptr [rdx+r10*2],ymm1
    vmovups ymmword ptr [r9],ymm0
    add rcx,32
    add rdx,32
    add r8,32
    add r9,32
    add r11,32
    ; r10 holds the stride, the stack argument is now the byte counter.
    sub qword ptr [rsp+40],32
    jnz conv_loop
    vzeroupper
    ret
CpuConv ENDP

; One recurrent head (state, Q, K, V, result, head bytes, [decay,rate,scale]).
CpuRankUpdate PROC
    push rbx
    mov rbx,[rsp+48]
    mov r11,[rsp+56]
    mov rax,[rsp+64]
    vbroadcastss ymm4,dword ptr [rax]
    xor r10d,r10d
rank_channel:
    vxorps ymm0,ymm0,ymm0
    xor eax,eax
rank_predict:
    vmulps ymm2,ymm4,ymmword ptr [rcx+rax]
    vmovups ymmword ptr [rcx+rax],ymm2
    vfmadd231ps ymm0,ymm2,ymmword ptr [r8+rax]
    add rax,32
    cmp rax,r11
    jb rank_predict
    Reduce
    mov rax,[rsp+64]
    vmovss xmm2,dword ptr [r9+r10]
    vsubss xmm2,xmm2,xmm0
    vmulss xmm2,xmm2,dword ptr [rax+4]
    vbroadcastss ymm2,xmm2
    vxorps ymm0,ymm0,ymm0
    xor eax,eax
rank_apply:
    vmovups ymm3,ymmword ptr [r8+rax]
    vfmadd213ps ymm3,ymm2,ymmword ptr [rcx+rax]
    vmovups ymmword ptr [rcx+rax],ymm3
    vfmadd231ps ymm0,ymm3,ymmword ptr [rdx+rax]
    add rax,32
    cmp rax,r11
    jb rank_apply
    Reduce
    mov rax,[rsp+64]
    vmulss xmm0,xmm0,dword ptr [rax+8]
    vmovss dword ptr [rbx+r10],xmm0
    add rcx,r11
    add r10,4
    cmp r10,r11
    jb rank_channel
    pop rbx
    vzeroupper
    ret
CpuRankUpdate ENDP

; (heads, [cosines,sines], head bytes, pair bytes, number of heads)
CpuRotate PROC
    mov r10,[rsp+40]
    lea r11,[rdx+r9]
rotate_head:
    xor eax,eax
rotate_group:
    vmovups ymm0,ymmword ptr [rcx+rax]
    add rcx,r9
    vmovups ymm1,ymmword ptr [rcx+rax]
    vmovups ymm2,ymmword ptr [rdx+rax]
    vmovups ymm3,ymmword ptr [r11+rax]
    vmulps ymm4,ymm0,ymm2
    vfnmadd231ps ymm4,ymm1,ymm3
    vmulps ymm1,ymm1,ymm2
    vfmadd231ps ymm1,ymm0,ymm3
    vmovups ymmword ptr [rcx+rax],ymm1
    sub rcx,r9
    vmovups ymmword ptr [rcx+rax],ymm4
    add rax,32
    cmp rax,r9
    jb rotate_group
    add rcx,r8
    dec r10
    jnz rotate_head
    vzeroupper
    ret
CpuRotate ENDP

; One attention head (query, key, value, result, scores including padding,
; count, bytes per head, bytes per KV token, attention scale*).
CpuAttend PROC
    mov r11,rsp
    push rsi
    push rdi
    push rbx
    push rbp
    mov rsi,[r11+40]
    mov rdi,[r11+48]
    mov rbx,[r11+56]
    mov rbp,[r11+64]
    mov rax,[r11+72]
    vmovss xmm4,dword ptr [rax]
    xor eax,eax
    vxorps ymm0,ymm0,ymm0
clear_result:
    vmovups ymmword ptr [r9+rax],ymm0
    add rax,32
    cmp rax,rbx
    jb clear_result
    xor r10d,r10d
score_token:
    vxorps ymm0,ymm0,ymm0
    xor eax,eax
score_dim:
    vmovups ymm1,ymmword ptr [rcx+rax]
    vfmadd231ps ymm0,ymm1,ymmword ptr [rdx+rax]
    add rax,32
    cmp rax,rbx
    jb score_dim
    Reduce
    vmulss xmm0,xmm0,xmm4
    vmovss dword ptr [rsi+r10*4],xmm0
    test r10,r10
    jnz compare_score
    vmovaps xmm5,xmm0
compare_score:
    vmaxss xmm5,xmm5,xmm0
    add rdx,rbp
    inc r10
    cmp r10,rdi
    jb score_token
    vbroadcastss ymm5,xmm5
    xor r10d,r10d
softmax:
    vmovups ymm0,ymmword ptr [rsi+r10*4]
    vsubps ymm0,ymm0,ymm5
    Exp8
    vmovups ymmword ptr [rsi+r10*4],ymm0
    add r10,8
    cmp r10,rdi
    jb softmax
    vxorps xmm5,xmm5,xmm5
    xor r10d,r10d
weight_token:
    vbroadcastss ymm0,dword ptr [rsi+r10*4]
    vaddss xmm5,xmm5,xmm0
    xor eax,eax
weight_dim:
    vmovups ymm1,ymmword ptr [r8+rax]
    vfmadd213ps ymm1,ymm0,ymmword ptr [r9+rax]
    vmovups ymmword ptr [r9+rax],ymm1
    add rax,32
    cmp rax,rbx
    jb weight_dim
    add r8,rbp
    inc r10
    cmp r10,rdi
    jb weight_token
    vbroadcastss ymm5,xmm5
    xor eax,eax
scale_output:
    vmovups ymm0,ymmword ptr [r9+rax]
    vdivps ymm0,ymm0,ymm5
    vmovups ymmword ptr [r9+rax],ymm0
    add rax,32
    cmp rax,rbx
    jb scale_output
    pop rbp
    pop rbx
    pop rdi
    pop rsi
    vzeroupper
    ret
CpuAttend ENDP

; Strict comparison retains the first index on ties.
CpuBest PROC
    xor eax,eax
    vmovss xmm0,dword ptr [rcx]
    mov r8d,1
best_next:
    cmp r8,rdx
    jae best_done
    vmovss xmm1,dword ptr [rcx+r8*4]
    vucomiss xmm1,xmm0
    jbe best_keep
    vmovaps xmm0,xmm1
    mov rax,r8
best_keep:
    inc r8
    jmp best_next
best_done:
    ret
CpuBest ENDP
END
