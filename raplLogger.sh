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

# Read from both RAPL counters (sudo)
energy_pkg=$(cat $pkg/energy_uj)
energy_psys=$(cat $psys/energy_uj)
echo "package counter: $energy_pkg   psys counter: $energy_psys"
echo "time_utc package_Watts psys_Watts" > "$out"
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
