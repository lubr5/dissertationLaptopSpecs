#!/usr/bin/env bash
# Pre-session setup and check for B0 / measurement runs.
# First it quits the listed apps, stops automatic screen locking (xautolock) and turns off
# screen blanking. Then it checks the setup, prints a plain-English line for every check
# that fails, and ends with True (all passed) or False.
# Exit code: 0 for True, 1 for False.
# Not checkable here (still manual): Wi-Fi/Bluetooth/Tailscale same as other sessions,
# no USB changes during the session, normal charger (not the monitor-capable cable).
MINIMUM_SECONDS_SINCE_LOGIN=300
EXPECTED_POWER_PROFILE="power-saver"
EXPECTED_BATTERY_STATUS="Not charging"
EXPECTED_SCREEN_BRIGHTNESS_PERCENT=100
EXPECTED_KEYBOARD_BACKLIGHT_LEVEL=0
APPLICATIONS_THAT_MUST_BE_CLOSED="firefox|claude|spotify|discord|signal"

allChecksPassed=true
reportProblem() {
    allChecksPassed=false
    echo "- $1"
}

# 0. change everything the script is allowed to change, then check below.
pkill -i "$APPLICATIONS_THAT_MUST_BE_CLOSED"
pkill -x xautolock
xset -dpms
xset s off
sleep 5

# 1. At least 5 minutes since login (age of the user's oldest process, as in raplLogger.sh)
secondsSinceLogin=$(ps -u "$(id -un)" -o etimes= --sort=-etimes 2>/dev/null | head -n 1 | tr -d ' ')
if [[ ! "$secondsSinceLogin" =~ ^[0-9]+$ ]]; then
    reportProblem "Could not work out how long ago you logged in."
elif (( secondsSinceLogin < MINIMUM_SECONDS_SINCE_LOGIN )); then
    secondsStillToWait=$(( MINIMUM_SECONDS_SINCE_LOGIN - secondsSinceLogin ))
    reportProblem "You logged in only ${secondsSinceLogin} seconds ago. Wait another ${secondsStillToWait} seconds (5 minutes in total)."
fi

# 2. Charger connected (mains supply found by type, not by name)
acOnlineValue=""
for supplyTypeFilePath in /sys/class/power_supply/*/type; do
    if [[ "$(cat "$supplyTypeFilePath" 2>/dev/null)" == "Mains" ]]; then
        acOnlineValue=$(cat "$(dirname "$supplyTypeFilePath")/online" 2>/dev/null)
    fi
done
if [[ -z "$acOnlineValue" ]]; then
    reportProblem "Could not find the charger's status."
elif [[ "$acOnlineValue" != "1" ]]; then
    reportProblem "The charger is not plugged in. Plug it in."
fi

# 3. Battery not charging
batteryDirectoryPath=$(ls -d /sys/class/power_supply/BAT* 2>/dev/null | head -n 1)
batteryStatus=$(cat "$batteryDirectoryPath/status" 2>/dev/null)
batteryCapacityPercent=$(cat "$batteryDirectoryPath/capacity" 2>/dev/null)
if [[ -z "$batteryStatus" ]]; then
    reportProblem "Could not read the battery status."
elif [[ "$batteryStatus" != "$EXPECTED_BATTERY_STATUS" ]]; then
    reportProblem "The battery says '${batteryStatus}' (at ${batteryCapacityPercent}%). Wait until it says 'Not charging'."
fi

# 4. Power profile
currentPowerProfile=$(powerprofilesctl get 2>/dev/null)
if [[ -z "$currentPowerProfile" ]]; then
    reportProblem "Could not read the power profile (is powerprofilesctl installed?)."
elif [[ "$currentPowerProfile" != "$EXPECTED_POWER_PROFILE" ]]; then
    reportProblem "The power profile is '${currentPowerProfile}'. Switch it to '${EXPECTED_POWER_PROFILE}' (powerprofilesctl set ${EXPECTED_POWER_PROFILE})."
fi

# 5. Screen brightness at 100%
backlightDirectoryPath=$(ls -d /sys/class/backlight/* 2>/dev/null | head -n 1)
currentBrightness=$(cat "$backlightDirectoryPath/brightness" 2>/dev/null)
maximumBrightness=$(cat "$backlightDirectoryPath/max_brightness" 2>/dev/null)
if [[ "$currentBrightness" =~ ^[0-9]+$ && "$maximumBrightness" =~ ^[0-9]+$ ]] && (( maximumBrightness > 0 )); then
    screenBrightnessPercent=$(( 100 * currentBrightness / maximumBrightness ))
    if (( screenBrightnessPercent != EXPECTED_SCREEN_BRIGHTNESS_PERCENT )); then
        reportProblem "Screen brightness is ${screenBrightnessPercent}%. Turn it up to ${EXPECTED_SCREEN_BRIGHTNESS_PERCENT}%."
    fi
else
    reportProblem "Could not read the screen brightness."
fi

# 6. Keyboard backlight off
keyboardBacklightFilePath=$(ls -d /sys/class/leds/*kbd_backlight*/brightness 2>/dev/null | head -n 1)
keyboardBacklightLevel=$(cat "$keyboardBacklightFilePath" 2>/dev/null)
if [[ -z "$keyboardBacklightLevel" ]]; then
    reportProblem "Could not read the keyboard backlight."
elif [[ "$keyboardBacklightLevel" != "$EXPECTED_KEYBOARD_BACKLIGHT_LEVEL" ]]; then
    reportProblem "The keyboard backlight is on (level ${keyboardBacklightLevel}). Turn it off."
fi

# 7. Background applications closed
openApplicationNames=$(pgrep -il "$APPLICATIONS_THAT_MUST_BE_CLOSED" 2>/dev/null | awk '{print $2}' | sort -u | paste -sd ',' | sed 's/,/, /g')
if [[ -n "$openApplicationNames" ]]; then
    reportProblem "These apps are still running: ${openApplicationNames}. Close them."
fi

# 8. No Docker containers running (no Docker, or Docker not running, counts as none)
runningContainerNames=$(docker ps --format '{{.Names}}' 2>/dev/null | paste -sd ',' | sed 's/,/, /g')
if [[ -n "$runningContainerNames" ]]; then
    reportProblem "Docker containers are still running: ${runningContainerNames}. Stop them."
fi

# 9. Screen blanking off: DPMS disabled and screen saver timeout 0
xsetQueryOutput=$(xset q 2>/dev/null)
if [[ -z "$xsetQueryOutput" ]]; then
    reportProblem "Could not read the screen settings (run this from a terminal on the laptop's own screen)."
else
    if ! grep -q "DPMS is Disabled" <<< "$xsetQueryOutput"; then
        reportProblem "The screen can still switch itself off. Run: xset -dpms"
    fi
    screenSaverTimeoutSeconds=$(awk '/timeout:/ {print $2; exit}' <<< "$xsetQueryOutput")
    if [[ "$screenSaverTimeoutSeconds" != "0" ]]; then
        reportProblem "The screen saver is on (blanks after ${screenSaverTimeoutSeconds} seconds). Run: xset s off"
    fi
fi

# 10. Automatic screen locking stopped
if pgrep -x xautolock > /dev/null; then
    reportProblem "Automatic screen locking (xautolock) is still running. Run: pkill -x xautolock"
fi

if [[ "$allChecksPassed" == true ]]; then
    echo "True"
    exit 0
else
    echo "False"
    exit 1
fi
