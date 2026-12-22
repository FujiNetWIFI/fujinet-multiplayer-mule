; Boot the game from TNFS (osisim.sh TNFS=1): CONFIG opens host slot 2 (the
; tnfsd in the namespace), mounts the disk in drive A read-only, and ESC
; boots it through the card's floppy: the lobby's tnfs:// way.
wait "HOST SLOTS" 60
sleep 1
type D
sleep 1
type \r
wait "> MULE.65D" 60
sleep 1
type \r
wait "RET R/O W R/W" 20
sleep 1
type \r
wait "ESC BACK TO THE HOSTS" 20
sleep 1
key ESC 0.3
wait "HOST SLOTS" 20
sleep 1
key ESC 0.3
