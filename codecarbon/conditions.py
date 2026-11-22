import glob, os, subprocess, getpass, platform

# Screen Brightness
def readScreenBrightnessPercent():
    for backlightDirectory in sorted(glob.glob("/sys/class/backlight/*")):
        currentBrightness = readTextFile(os.path.join(backlightDirectory, "brightness"))
        maximumBrightness = readTextFile(os.path.join(backlightDirectory, "max_brightness"))
        if currentBrightness.isdigit() and maximumBrightness.isdigit() and int(maximumBrightness) > 0:
            return round(100 * int(currentBrightness) / int(maximumBrightness))
    return "unavailable"

# Find Battery Directory
def findBatteryDirectory():
    batteryDirectories = sorted(glob.glob("/sys/class/power_supply/BAT*"))
    return batteryDirectories[0] if batteryDirectories else None


def readDistinctCpuSettingValues(settingFileName):
    settingValues = {readTextFile(settingFilePath) for settingFilePath in
                     glob.glob(f"/sys/devices/system/cpu/cpu[0-9]*/cpufreq/{settingFileName}")}
    return "|".join(sorted(settingValues)) if settingValues else "unavailable"


# Thermals
def readPackageTemperatureCelsius():
    for thermalZoneDirectory in sorted(glob.glob("/sys/class/thermal/thermal_zone*")):
        if readTextFile(os.path.join(thermalZoneDirectory, "type")) == "x86_pkg_temp":
            temperatureMillidegrees = readTextFile(os.path.join(thermalZoneDirectory, "temp"))
            if temperatureMillidegrees.isdigit():
                return int(temperatureMillidegrees) / 1000
    return "unavailable"

# Time Since Boot
def readSecondsSinceBoot():
    uptimeText = readTextFile("/proc/uptime")
    return float(uptimeText.split()[0]) if uptimeText != "unavailable" else "unavailable"

# Seconds since login / age of first process
def readSecondsSinceLogin():
    try:
        completedCommand = subprocess.run(["ps", "-u", getpass.getuser(), "-o", "etimes=", "--sort=-etimes"],
                                          capture_output=True, text=True, timeout=3, check=True)
        oldestProcessAge = completedCommand.stdout.split()[0]
        return int(oldestProcessAge)
    except (OSError, subprocess.SubprocessError, IndexError, ValueError):
        return "unavailable"

# Charger connected?
def readAcOnline():
    for supplyTypeFilePath in glob.glob("/sys/class/power_supply/*/type"):
        if readTextFile(supplyTypeFilePath) == "Mains":
            return readTextFile(os.path.join(os.path.dirname(supplyTypeFilePath), "online"))
    return "unavailable"

# Run powerprofilesctl get
def readPowerProfile():
    try:
        completedCommand = subprocess.run(["powerprofilesctl", "get"], capture_output=True, text=True, timeout=3, check=True)
        return completedCommand.stdout.strip()
    except (OSError, subprocess.SubprocessError):
        return "unavailable"

# Read system file
def readTextFile(filePath):
    try:
        with open(filePath) as textFile:
            return textFile.read().strip()
    except OSError:
        return "unavailable"

# Conditions that should stay fixed during a run
CONTROLLED_CONDITION_NAMES = ("acOnline", "powerProfile", "platformProfile", "screenBrightnessPercent", "batteryStatus", "cpuGovernors", "energyPerformancePreferences", "turboDisabled")

# Which  conditions differ between the start and end of a run
def findChangedConditions(startConditions, endConditions):
    return [conditionName for conditionName in CONTROLLED_CONDITION_NAMES
            if startConditions[conditionName] != endConditions[conditionName]]

# Total and idle CPU time since boot, from first line of /proc/stat
def readAggregateCpuTimes():
    try:
        cpuTimeValues = [int(cpuTimeField) for cpuTimeField in readTextFile("/proc/stat").splitlines()[0].split()[1:9]]
        return sum(cpuTimeValues), cpuTimeValues[3] + cpuTimeValues[4]  # total, idle + iowait
    except (IndexError, ValueError):
        return None

# Whole-machine CPU use% between two readings (same formula as wakeupLogger.sh)
def cpuUtilisationPercentBetween(startCpuTimes, endCpuTimes):
    if startCpuTimes is None or endCpuTimes is None:
        return "unavailable"
    totalCpuTimeElapsed = endCpuTimes[0] - startCpuTimes[0]
    idleCpuTimeElapsed = endCpuTimes[1] - startCpuTimes[1]
    if totalCpuTimeElapsed <= 0:
        return "unavailable"
    return round(100 * (1 - idleCpuTimeElapsed / totalCpuTimeElapsed), 2)

# Get the conditions of the run using above functions
def collectRunConditions():
    batteryDirectory = findBatteryDirectory()
    return {
        "bootId": readTextFile("/proc/sys/kernel/random/boot_id"), 
        "acOnline": readAcOnline(), # charger connected?
        "powerProfile": readPowerProfile(), # power-saver/balanced/performance (OS)
        "platformProfile": readTextFile("/sys/firmware/acpi/platform_profile"), # quiet/balanced/performance (firmware)
        "screenBrightnessPercent": readScreenBrightnessPercent(), # screen brightness (psys)
        "batteryStatus": readTextFile(os.path.join(batteryDirectory, "status")) if batteryDirectory else "unavailable", #charging/discharging
        "batteryCapacityPercent": readTextFile(os.path.join(batteryDirectory, "capacity")) if batteryDirectory else "unavailable", #battery %
        "cpuGovernors": readDistinctCpuSettingValues("scaling_governor"), #kernel CPU freq polling
        "energyPerformancePreferences": readDistinctCpuSettingValues("energy_performance_preference"), #CPU: power vs speed
        "turboDisabled": readTextFile("/sys/devices/system/cpu/intel_pstate/no_turbo"), #turbo on/off
        "packageTemperatureCelsius": readPackageTemperatureCelsius(), #cpu temp
        "secondsSinceBoot": readSecondsSinceBoot(), #busier sooner after boot
        "secondsSinceLogin": readSecondsSinceLogin(), #login apps startup busy
        "kernelRelease": platform.release(), #kernel version
    }
