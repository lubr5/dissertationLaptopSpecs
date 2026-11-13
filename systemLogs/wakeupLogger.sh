#!/usr/bin/env bash
DURATION_SECS="${1:-900}"
INTERVAL_SECS="${2:-5}"
SAMPLES=$((DURATION_SECS / INTERVAL_SECS))

# Keep the monitor on while the logger runs, then put the setting back as it was.
DPMS_WAS=$(xset q 2>/dev/null | awk '/DPMS is/ {print $3}')
restore_screen () {
    if [ "$DPMS_WAS" = "Enabled" ]; then
        xset +dpms
    fi
}
if [ "$DPMS_WAS" = "Enabled" ]; then
    xset -dpms
fi
trap restore_screen EXIT

LOGIN_AGE=$(ps -u "$(id -un)" -o etimes= --sort=-etimes | head -n 1)
LOGIN_EPOCH=$(( $(date +%s) - LOGIN_AGE ))
mkdir -p wakeupLogs
LOG_FILE="wakeupLogs/cpuLog_$(date -u +%Y-%m-%d_%H-%M-%S).txt"
{
    echo "# boot_time_utc: $(date -u -d "$(uptime -s)" +"%Y-%m-%d %H:%M:%S")"
    echo "# login_time_utc: $(date -u -d "@$LOGIN_EPOCH" +"%Y-%m-%d %H:%M:%S")"
    echo "# dpms_before_run: ${DPMS_WAS:-unknown}"
    echo "secs_since_login time_utc cpu_percent locked monitor"
} > "$LOG_FILE"

prev=$(head -n 1 /proc/stat)
for ((i = 0; i < SAMPLES; i++)); do
    sleep "$INTERVAL_SECS"
    now=$(head -n 1 /proc/stat)
    percent=$(printf '%s\n%s\n' "$prev" "$now" | awk '
        NR==1 { t1 = $2+$3+$4+$5+$6+$7+$8+$9; i1 = $5+$6 }
        NR==2 { t2 = $2+$3+$4+$5+$6+$7+$8+$9; i2 = $5+$6 }
        END   { if (t2 > t1) printf "%.2f", 100*(1-(i2-i1)/(t2-t1))
                else printf "NA" }')
    locked=$(pgrep -x i3lock > /dev/null && echo yes || echo no)
    monitor=$(xset q 2>/dev/null | awk '/Monitor is/ {print $3}')
    if [ -z "$monitor" ]; then
        if [ "$DPMS_WAS" = "Enabled" ]; then monitor="kept-on"; else monitor="unknown"; fi
    fi
    elapsed=$(( $(date +%s) - LOGIN_EPOCH ))
    echo "$elapsed $(date -u +%H:%M:%S) $percent $locked $monitor" | tee -a "$LOG_FILE"
    prev="$now"
done
