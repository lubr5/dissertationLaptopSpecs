#!/usr/bin/env bash

# Script needs to be run with sudo to access RAPL counters
# e.g. sudo bash raplLogger.sh 300 5
duration=$1
interval=$2
mkdir -p raplLogs
out="raplLogs/raplLog_$(date -u +%Y-%m-%d_%H-%M-%S).txt"
echo "writing to $out for $duration s, every $interval s"

# Find RAPL domains package-0 & psys
domain=/sys/class/powercap
pkg=$(dirname "$(grep -lx package-0 $domain/intel-rapl:*/name)")
psys=$(dirname "$(grep -lx psys $domain/intel-rapl:*/name)")
echo "package: $pkg   psys: $psys"

# Record backlight & brightness status (impacts psys)
backlight=$(ls -d /sys/class/backlight/* | head -1)
brightness=$(( 100 * $(cat $backlight/brightness) / $(cat $backlight/max_brightness) ))
echo "brightness: $brightness %"
echo "backlight: $backlight"

# Record battery (impacts psys)
battery=$(ls -d /sys/class/power_supply/BAT* | head -1)
echo "battery: $(cat $battery/status), $(cat $battery/capacity) %"

# Login time: age of the oldest process owned by the logged-in user
login_user=${SUDO_USER:-$(id -un)}
login_age=$(ps -u "$login_user" -o etimes= --sort=-etimes | head -n 1)
login_epoch=$(( $(date +%s) - login_age ))

# Read from both RAPL counters (sudo)
energy_pkg=$(cat $pkg/energy_uj)
energy_psys=$(cat $psys/energy_uj)
echo "package counter: $energy_pkg   psys counter: $energy_psys"
# Write the conditions at the top of the log file
{
  echo "# start_utc: $(date -u +%Y-%m-%d_%H:%M:%S)"
  echo "# boot_utc: $(date -u -d "$(uptime -s)" +%Y-%m-%d_%H:%M:%S)"
  echo "# secs_since_boot_at_start: $(cut -d' ' -f1 /proc/uptime)"
  echo "# login_time_utc: $(date -u -d "@$login_epoch" +"%Y-%m-%d %H:%M:%S")"
  echo "# secs_since_login_at_start: $(( $(date +%s) - login_epoch ))"
  echo "# brightness_%: $brightness"
  echo "# battery: $(cat $battery/status), $(cat $battery/capacity) %"
  echo "# duration_s: $duration   interval_s: $interval"
  echo "time_utc package_Watts psys_Watts"
} > "$out"
end=$((SECONDS + duration))

# Get maximum RAPL value for both domains
max_pkg=$(cat $pkg/max_energy_range_uj)
max_psys=$(cat $psys/max_energy_range_uj)


# Repeat until the duration is up
while [ $SECONDS -lt $end ]; do
  sleep $interval
  new_pkg=$(cat $pkg/energy_uj)
  new_psys=$(cat $psys/energy_uj)
  # Subtract to get RAPL values for this run only
  watts=$(awk -v old_pkg="$energy_pkg" -v new_pkg="$new_pkg" -v max_pkg="$max_pkg" \
              -v old_psys="$energy_psys" -v new_psys="$new_psys" -v max_psys="$max_psys" \
              -v secs="$interval" \
    'BEGIN{
       diff_pkg  = new_pkg  - old_pkg;   if (diff_pkg  < 0) diff_pkg  += max_pkg
       diff_psys = new_psys - old_psys;  if (diff_psys < 0) diff_psys += max_psys # If ans is negative, add back max number, RAPL can overflow
       printf "%.2f %.2f", diff_pkg/secs/1e6, diff_psys/secs/1e6
     }')
  echo "$(date -u +%H:%M:%S) $watts" >> "$out"
  energy_pkg=$new_pkg
  energy_psys=$new_psys
done
