#!/bin/sh
# Leaf QY8 Linux — real-hardware SD-card debug boot log.
# The unit has no accessible UART/JTAG, so this writes boot evidence to the SD's
# FAT32 partition, readable on any PC after a (recoverable) flash attempt.
# Use as init= (or chain to the real init at the end).

mount -t proc proc /proc 2>/dev/null
mount -t sysfs sys /sys 2>/dev/null
mount -t devtmpfs dev /dev 2>/dev/null

SD=/sdlog; mkdir -p "$SD"
# try the likely SD/MMC + USB block devices until a vfat mounts
MOUNTED=""
for d in /dev/mmcblk0p1 /dev/mmcblk1p1 /dev/mmcblk0 /dev/mmcblk1 /dev/sda1 /dev/sdb1 /dev/sda; do
    if mount -t vfat "$d" "$SD" 2>/dev/null; then MOUNTED="$d"; break; fi
done

LOG="$SD/LEAF_BOOT.LOG"
{
    echo "==================================================================="
    echo "LEAF-LINUX BOOT   uptime=$(cat /proc/uptime 2>/dev/null)"
    echo "sd-device: ${MOUNTED:-NONE-MOUNTED}"
    echo "kernel : $(cat /proc/version 2>/dev/null)"
    echo "cmdline: $(cat /proc/cmdline 2>/dev/null)"
    echo "-- cpu --";  grep -Ei 'processor|model|hardware|revision' /proc/cpuinfo 2>/dev/null
    echo "-- mem --";  head -3 /proc/meminfo 2>/dev/null
    echo "-- partitions --"; cat /proc/partitions 2>/dev/null
    echo "-- dmesg --"; dmesg 2>/dev/null
    echo "==================================================================="
} >> "$LOG" 2>&1
sync

# heartbeat: proves init kept running (and lets you time how far it got)
( n=0; while :; do
    echo "alive uptime=$(cat /proc/uptime 2>/dev/null) tick=$n" >> "$SD/LEAF_HEARTBEAT.LOG" 2>/dev/null
    sync; n=$((n+1)); sleep 5
  done ) &

# hand off to a shell (or exec the real init here)
exec /bin/sh
