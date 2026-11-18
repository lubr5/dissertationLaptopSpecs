#!/usr/bin/env bash
# Pre-session check for B0 / measurement runs.
# Prints only True (every automatic check passed) or False (at least one failed).
# Exit code: 0 for True, 1 for False. It changes nothing on the laptop.
# Not checkable here (still manual): xautolock disabled, Wi-Fi/Bluetooth/Tailscale same as
# other sessions, no USB changes during the session.

MINIMUM_SECONDS_SINCE_LOGIN=300
EXPECTED_POWER_PROFILE="power-saver"
EXPECTED_BATTERY_STATUS="Not charging"
EXPECTED_SCREEN_BRIGHTNESS_PERCENT=100
EXPECTED_KEYBOARD_BACKLIGHT_LEVEL=0
APPLICATIONS_THAT_MUST_BE_CLOSED="firefox|claude|spotify|discord|signal"

allChecksPassed=true
markCheckFailed() { allChecksPassed=false; }

# 1. At least 5 minutes since login (age of the user's oldest process, as in raplLogger.sh)
secondsSinceLogin=$(ps -u "$(id -un)" -o etimes= --sort=-etimes 2>/dev/null | head -n 1 | tr -d ' ')
if [[ ! "$secondsSinceLogin" =~ ^[0-9]+$ ]] || (( secondsSinceLogin < MINIMUM_SECONDS_SINCE_LOGIN )); then
    markCheckFailed
fi

# 2. Charger connected (mains supply found by type, not by name)
acOnlineValue=""
for supplyTypeFilePath in /sys/class/power_supply/*/type; do
    if [[ "$(cat "$supplyTypeFilePath" 2>/dev/null)" == "Mains" ]]; then
        acOnlineValue=$(cat "$(dirname "$supplyTypeFilePath")/online" 2>/dev/null)
    fi
done
[[ "$acOnlineValue" == "1" ]] || markCheckFailed

# 3. Battery not charging
batteryDirectoryPath=$(ls -d /sys/class/power_supply/BAT* 2>/dev/null | head -n 1)
batteryStatus=$(cat "$batteryDirectoryPath/status" 2>/dev/null)
[[ "$batteryStatus" == "$EXPECTED_BATTERY_STATUS" ]] || markCheckFailed

# 4. Power profile
currentPowerProfile=$(powerprofilesctl get 2>/dev/null)
[[ "$currentPowerProfile" == "$EXPECTED_POWER_PROFILE" ]] || markCheckFailed

# 5. Screen brightness at 100%
backlightDirectoryPath=$(ls -d /sys/class/backlight/* 2>/dev/null | head -n 1)
currentBrightness=$(cat "$backlightDirectoryPath/brightness" 2>/dev/null)
maximumBrightness=$(cat "$backlightDirectoryPath/max_brightness" 2>/dev/null)
if [[ "$currentBrightness" =~ ^[0-9]+$ && "$maximumBrightness" =~ ^[0-9]+$ ]] && (( maximumBrightness > 0 )); then
    screenBrightnessPercent=$(( 100 * currentBrightness / maximumBrightness ))
    (( screenBrightnessPercent == EXPECTED_SCREEN_BRIGHTNESS_PERCENT )) || markCheckFailed
else
    markCheckFailed
fi

# 6. Keyboard backlight off
keyboardBacklightFilePath=$(ls -d /sys/class/leds/*kbd_backlight*/brightness 2>/dev/null | head -n 1)
keyboardBacklightLevel=$(cat "$keyboardBacklightFilePath" 2>/dev/null)
[[ "$keyboardBacklightLevel" == "$EXPECTED_KEYBOARD_BACKLIGHT_LEVEL" ]] || markCheckFailed

# 7. Background applications closed
if pgrep -i "$APPLICATIONS_THAT_MUST_BE_CLOSED" > /dev/null 2>&1; then
    markCheckFailed
fi

# 8. No Docker containers running (no Docker, or Docker not running, counts as none)
runningContainerIds=$(docker ps -q 2>/dev/null)
[[ -z "$runningContainerIds" ]] || markCheckFailed

# 9. Screen blanking off: DPMS disabled and screen saver timeout 0
xsetQueryOutput=$(xset q 2>/dev/null)
if ! grep -q "DPMS is Disabled" <<< "$xsetQueryOutput"; then
    markCheckFailed
fi
screenSaverTimeoutSeconds=$(awk '/timeout:/ {print $2; exit}' <<< "$xsetQueryOutput")
[[ "$screenSaverTimeoutSeconds" == "0" ]] || markCheckFailed

if [[ "$allChecksPassed" == true ]]; then
    echo "True"
    exit 0
else
    echo "False"
    exit 1
fi
