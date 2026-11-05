#!/usr/bin/env bash
export LC_ALL=C
if [ "$(id -u)" -eq 0 ]; then
    echo "Run this as a normal user, not root/sudo." >&2
    exit 1
fi

STAMP=$(date -u +%Y-%m-%d_%H-%M-%S)
OUT_DIR="systemSnapshots/$STAMP"
mkdir -p "$OUT_DIR"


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

# 00: METADATA
# DESC: When the snapshot was taken and when the laptop was last booted
OUT_FILE="$OUT_DIR/00_metadata.txt"
capture "CURRENT TIME (UTC)" date -u
capture "LAST BOOT TIME" uptime -s
capture "SCRIPT CHECKSUM (version of script)" sha256sum "$0"
capture "A TOOL THAT DOES NOT EXIST" not-a-real-tool

# 01: OS & KERNAL INFO
# DESC: The operating system, kernel version and kernel boot options
OUT_FILE="$OUT_DIR/01_os_kernel.txt"
capture "OS RELEASE" cat /etc/os-release
capture "KERNEL" uname -srvmo
capture "KERNEL BOOT PARAMETERS" cat /proc/cmdline

# 02: CPU INFO
# DESC :CPU model, core and thread counts, speed range, caches and security mitigations
OUT_FILE="$OUT_DIR/02_cpu.txt"
capture "CPU SUMMARY" lscpu

# 03: CPU CORE TYPES
# DESC: Distinguish between P-cores & E-cores 
OUT_FILE="$OUT_DIR/03_coreTypes.txt"
capture "CORE TYPES (cpu_core = fast, cpu_atom = efficient)" \
    grep -H . /sys/devices/cpu_core/cpus /sys/devices/cpu_atom/cpus

# 04: CPU POWER STATE
# DESC: How much power the CPU draws for a given workload
OUT_FILE="$OUT_DIR/04_cpu_powerState.txt"
capture "FREQUENCY DRIVER, GOVERNOR, ENERGY PREFERENCE (per CPU)" \
    grep -H . /sys/devices/system/cpu/cpu*/cpufreq/scaling_driver \
              /sys/devices/system/cpu/cpu*/cpufreq/scaling_governor \
              /sys/devices/system/cpu/cpu*/cpufreq/energy_performance_preference
capture "INTEL PSTATE GLOBAL STATE (no_turbo: 0 = turbo allowed)" \
    grep -H . /sys/devices/system/cpu/intel_pstate/status \
              /sys/devices/system/cpu/intel_pstate/no_turbo

# 05: POWER MANAGEMENT CONTROLLERS
# DESC: What controls the power policy: the vendor platform profile, the power-profiles service, and whether any power-management services are running
OUT_FILE="$OUT_DIR/05_power_management.txt"
capture "ACPI PLATFORM PROFILE (vendor power switch)" \
    grep -H . /sys/firmware/acpi/platform_profile /sys/firmware/acpi/platform_profile_choices
capture "POWER PROFILE (power-profiles-daemon)" powerprofilesctl get
capture "POWER SERVICES (active or inactive)" \
    systemctl is-active tlp thermald power-profiles-daemon auto-cpufreq

# 06: POWER SUPPLY
# DESC: AC adapter and battery: plugged in, charging, percentage
OUT_FILE="$OUT_DIR/06_power_supply.txt"
capture "POWER SUPPLY STATE (type, online, status, capacity)" \
    grep -H . /sys/class/power_supply/*/type \
              /sys/class/power_supply/*/online \
              /sys/class/power_supply/*/status \
              /sys/class/power_supply/*/capacity

# 07: SCREEN & IDLE SETTINGS
# DESC:Brightness, keyboard backlight, autolocks running
OUT_FILE="$OUT_DIR/07_screen_idle.txt"
capture "SCREEN BRIGHTNESS (current and maximum)" \
    grep -H . /sys/class/backlight/*/brightness /sys/class/backlight/*/max_brightness
capture "KEYBOARD BACKLIGHT (current and maximum)" \
    grep -H . /sys/class/leds/*kbd_backlight*/brightness /sys/class/leds/*kbd_backlight*/max_brightness
capture "X11 SCREEN SAVER AND DPMS (timers are in seconds)" xset q
capture "IDLE/LOCK TOOLS RUNNING (no output = none)" pgrep -a -x "xss-lock|xautolock|xidlehook|i3lock"


# 08: SESSION PROCESSES
# DESC: What the session is running --> user to close these apps for optimisation
OUT_FILE="$OUT_DIR/08_sessions.txt"
capture "USER PROCESSES (sorted by lifetime CPU share)" \
    ps -u "$(id -un)" -o pid,ppid,etime,pcpu,pmem,rss,comm --sort=-pcpu
capture "USER BACKGROUND SERVICES (running)" \
    systemctl --user list-units --type=service --state=running --no-pager --plain
capture "ALL PROCESSES FROM EVERY USER, KERNEL THREADS HIDDEN (sorted by lifetime CPU share)" \
    ps --ppid 2 -p 2 -N -o user:20,pid,ppid,etime,pcpu,pmem,rss,comm --sort=-pcpu
capture "SYSTEM SERVICES (running)" \
    systemctl list-units --type=service --state=running --no-pager --plain
capture "SCHEDULED TIMERS (next and last run)" \
    systemctl list-timers --all --no-pager

# 09: IDLE CPU UTILISATION
# DESC: How busy the CPU is
OUT_FILE="$OUT_DIR/09_cpu_utilisation.txt"
IDLE_WINDOW=30

cpu_utilisation () {
    local secs="$1" first second
    first=$(head -n 1 /proc/stat)
    sleep "$secs"
    second=$(head -n 1 /proc/stat)
    echo "counters at start: $first"
    echo "counters at end:   $second"
    printf '%s\n%s\n' "$first" "$second" | awk '
        NR==1 { t1 = $2+$3+$4+$5+$6+$7+$8+$9; i1 = $5+$6 }
        NR==2 { t2 = $2+$3+$4+$5+$6+$7+$8+$9; i2 = $5+$6 }
        END   { if (t2 > t1) printf "cpu_utilisation_percent: %.2f\n", 100*(1-(i2-i1)/(t2-t1))
                else print "could not compute (no time elapsed)" }'
}
echo "Sampling idle CPU for ${IDLE_WINDOW}s. Do not touch the laptop."
capture "AGGREGATE CPU UTILISATION OVER ${IDLE_WINDOW}s" cpu_utilisation "$IDLE_WINDOW"

# 10: THERMALS
# DESC: Checks the temperature of the CPU and other sensors, fan speed if applicable
OUT_FILE="$OUT_DIR/10_thermals.txt"
capture "THERMAL ZONES (type, then temperature)" \
    grep -H . /sys/class/thermal/thermal_zone*/type \
              /sys/class/thermal/thermal_zone*/temp
capture "FAN SPEEDS (rpm, if exposed)" \
    grep -H . /sys/class/hwmon/hwmon*/fan*_input
capture "SENSORS SUMMARY (needs lm-sensors, skipped if not installed)" sensors

# 11: MEMORY
# DESC: Total and available memory, and swap. Limits which models can run, and memory that is already in use by other apps changes what is left.
OUT_FILE="$OUT_DIR/11_memory.txt"
capture "MEMORY SUMMARY (megabytes)" free -m
capture "KEY MEMORY FIELDS (kilobytes)" \
    grep -E '^(MemTotal|MemAvailable|SwapTotal|SwapFree):' /proc/meminfo
capture "SWAP DEVICES (no output = no swap)" swapon --show

# 12: STORAGE
# DESC: Disks, their type (SSD or spinning) and free space
OUT_FILE="$OUT_DIR/12_storage.txt"
capture "BLOCK DEVICES" lsblk -o NAME,TYPE,SIZE,ROTA,FSTYPE,MOUNTPOINTS
capture "FREE SPACE ON ROOT AND HOME" df -h / "$HOME"

# 13: PERIPHERALS
# DESC: Wifi, Bluetooth, USB, other peripherals connected
OUT_FILE="$OUT_DIR/13_peripherals.txt"
capture "RADIOS BLOCKED OR NOT (Wi-Fi, Bluetooth)" rfkill list
capture "NETWORK RADIO STATE" nmcli radio
capture "NETWORK DEVICES AND STATE (no network names)" nmcli -t -f DEVICE,TYPE,STATE device
capture "DISPLAY OUTPUTS (connected or disconnected)" grep -H . /sys/class/drm/card*-*/status
capture "USB DEVICES" lsusb
capture "PCI DEVICES (includes graphics hardware)" lspci

# 14: RAPL READINESS
# DESC: Whether RAPL energy counters exist on this machine and whether the current user can read them.
OUT_FILE="$OUT_DIR/14_rapl_prereqs.txt"
capture "RAPL DOMAINS (names)" grep -H . /sys/class/powercap/intel-rapl*/name
capture "RAPL ENERGY COUNTER PERMISSIONS (not their values)" \
    ls -l /sys/class/powercap/intel-rapl*/energy_uj
capture "RAPL POWER LIMITS (microwatts)" \
    grep -H . /sys/class/powercap/intel-rapl*/constraint_*_name \
              /sys/class/powercap/intel-rapl*/constraint_*_power_limit_uw

# 15: SOFTWARE VERSIONS
# DESC: Lists versions of softwares installed on the laptop. Git, Bash, System Packages, Python3
OUT_FILE="$OUT_DIR/15_software.txt"
capture "PYTHON VERSION" python3 --version
capture "SYSTEM PYTHON PACKAGES" python3 -m pip list
capture "GIT VERSION" git --version
capture "BASH VERSION" bash --version

# 16: CHECKSUM
# DESC: Hash of every file this run produced
( cd "$OUT_DIR" && sha256sum ./*.txt > SHA256SUMS )

echo "Snapshot written to: $OUT_DIR"
