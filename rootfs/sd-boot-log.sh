#!/bin/sh
set -e

sd=$1
mkdir -p "$sd"
for attempt in 1 2 3 4 5 6; do
    for dev in /dev/mmcblk0p1 /dev/mmcblk1p1 /dev/mmcblk0 /dev/mmcblk1 /dev/sda1 /dev/sda; do
        if mount -t vfat "$dev" "$sd" 2>/dev/null; then
            echo "SD mounted: $dev"
            log=$sd/LEAF_BOOT.LOG
            if { echo "==== LEAF-LINUX BOOT $(uname -a)" &&
                 echo "uptime $(cat /proc/uptime)" &&
                 dmesg; } >> "$log" && sync "$log"; then
                echo "LEAF-LINUX-SD-LOG-OK"
                exit 0
            fi
            echo "SD logging failed on $dev" >&2
            exit 1
        fi
    done
    [ "$attempt" -eq 6 ] || sleep 1
done
echo "SD logging skipped: no FAT card mounted" >&2
exit 1
