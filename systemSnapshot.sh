#!/usr/bin/env bash
if [ "$(id -u)" -eq 0 ]; then
    echo "Run this as a normal user, not root/sudo." >&2
    exit 1
fi


STAMP=$(date -u +%Y-%m-%d_%H-%M-%S)
OUT_DIR="systemSnapshots/$STAMP"
mkdir -p "$OUT_DIR"
OUT_FILE="$OUT_DIR/00_metadata.txt"

capture () {
    echo "=== $1 ===" >> "$OUT_FILE"
    shift
    echo "\$ $*" >> "$OUT_FILE"
    if command -v "$1" > /dev/null 2>&1; then
        "$@" >> "$OUT_FILE" 2>&1
    else
        echo "SKIPPED: $1 is not installed" >> "$OUT_FILE"
    fi
}

capture "CURRENT TIME (UTC)" date -u
capture "LAST BOOT TIME" uptime -s
capture "A TOOL THAT DOES NOT EXIST" not-a-real-tool

# 01: OS & KERNAL INFO
OUT_FILE="$OUT_DIR/01_os_kernel.txt"
capture "OS RELEASE" cat /etc/os-release
capture "KERNEL" uname -srvmo
capture "KERNEL BOOT PARAMETERS" cat /proc/cmdline

# 02: CPU INFO
OUT_FILE="$OUT_DIR/02_cpu.txt"
capture "CPU SUMMARY" lscpu

# 03:
