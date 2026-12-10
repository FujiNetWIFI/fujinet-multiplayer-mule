; k36back.inc -- the 36-column kernel's way back into this bank. LAST in a
; text bank, after its data: the kernel's last bank selects this one back
; from $17FA, so the next fetch is $17FD of this bank (disp36.inc).
        IF      * > K36BACK
        FATAL   "the bank runs into $17FD, where the kernel comes back"
        ENDIF
        ORG     K36BACK
        jmp     DLBACK
