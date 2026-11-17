import time, os, csv, subprocess, glob, multiprocessing
from datetime import datetime, timezone
from codecarbon import OfflineEmissionsTracker
from conditions import collectRunConditions, findChangedConditions, readAggregateCpuTimes, cpuUtilisationPercentBetween

# Path Consts
POWERCAP_DIRECTORY_PATH = "/sys/class/powercap"
RESULTS_DIRECTORY_PATH = os.path.join(os.path.dirname(os.path.abspath(__file__)),"results")
REPEATS = 5 # how many times a run should be repeated

# Unit Conversion
MICROJOULES_PER_JOULE = 1e6
JOULES_PER_KILOWATTHOUR = 3.6e6

# Dynamically find RAPL files
def findRaplDomainDirectory(domainName):
    matchingDirectories = []
    for nameFilePath in sorted(glob.glob(os.path.join(POWERCAP_DIRECTORY_PATH, "*", "name"))):
        with open(nameFilePath) as nameFile:
            if nameFile.read().strip() == domainName:
                matchingDirectories.append(os.path.dirname(nameFilePath))
    if not matchingDirectories:
        raise RuntimeError(f"No RAPL domain named {domainName!r} under {POWERCAP_DIRECTORY_PATH}")
    # Prefer MMIO, as CodeCarbon 3.3.2 does, so both tools read the same counter
    for domainDirectory in matchingDirectories:
        if os.path.basename(domainDirectory).startswith("intel-rapl-mmio"):
            return domainDirectory
    return matchingDirectories[0]

# Get RAPL files
PKG_DOMAIN_DIRECTORY = findRaplDomainDirectory("package-0")
PSYS_DOMAIN_DIRECTORY = findRaplDomainDirectory("psys")
PKG_FILE_PATH = os.path.join(PKG_DOMAIN_DIRECTORY, "energy_uj")
PSYS_FILE_PATH = os.path.join(PSYS_DOMAIN_DIRECTORY, "energy_uj")

# Get Max Value of Counters
def readMaxEnergyRange(domainDirectory):
    with open(os.path.join(domainDirectory, "max_energy_range_uj")) as maxEnergyRangeFile:
        return int(maxEnergyRangeFile.read())
PKG_MAX_MICROJOULES = readMaxEnergyRange(PKG_DOMAIN_DIRECTORY)
PSYS_MAX_MICROJOULES = readMaxEnergyRange(PSYS_DOMAIN_DIRECTORY)

# Detect if integer overflow happened & get delta correction
def energyDelta(before, after, maxEnergyRange):
    delta = after - before
    counterWrapped = delta < 0
    if counterWrapped:
        delta += maxEnergyRange
    return delta, counterWrapped


# Read Files
def readEnergy(energyFilePath):
    with open(energyFilePath) as energyFile:
        return int(energyFile.read())

# Give CPU something to do
def runBusyLoop(seconds):
    end = time.time() + seconds
    while time.time() < end:
        sum (i*i for i in range(10000))

# Completely occupy all cores
def runAllCoreBusyLoop(seconds):
    numCores = os.cpu_count() # find cores
    workerProcesses = [
        multiprocessing.Process(target=runBusyLoop, args=(seconds,))
        for workerIndex in range(numCores)
    ] # start launching all processes
    for workerProcess in workerProcesses:
        workerProcess.start()
    for workerProcess in workerProcesses:
        workerProcess.join()


# Start emissions tracker - can pass in any code as a parameter e.g. LSTM workloads
def measureEnergy(label, workloadFunction, codeCarbonCsvPath, repeatIndex, ccEnabled):
    runConditions = collectRunConditions() # battery, charging, conditions
    if ccEnabled:
        emissionsTracker = OfflineEmissionsTracker(country_iso_code="IRL", force_ram_power=0,
            project_name=label, measure_power_secs=1, save_to_file=True,
            output_dir=os.path.dirname(codeCarbonCsvPath), output_file=os.path.basename(codeCarbonCsvPath),
            log_level="error") # define emissions tracker
    pkgBefore = readEnergy(PKG_FILE_PATH)					#pkg counter at start
    psysBefore = readEnergy(PSYS_FILE_PATH)					#psys counter at start
    startCpuTimes = readAggregateCpuTimes()					#cpu busy/idle totals at start
    startUTC = datetime.now(timezone.utc).isoformat()				#clock at start
    windowStart = time.perf_counter()					        #start run precise timer
    if ccEnabled:
        emissionsTracker.start()							#sampling begins
    workloadFunction()								#work invoked
    if ccEnabled:
        emissionsTracker.stop()							#sampling stops
    windowEnd = time.perf_counter()						#end run precise timer
    endCpuTimes = readAggregateCpuTimes()					#cpu busy/idle totals at end
    endUTC = datetime.now(timezone.utc).isoformat()				#clock at end
    pkgAfter = readEnergy(PKG_FILE_PATH)					#pkg counter at end
    psysAfter = readEnergy(PSYS_FILE_PATH)					#psys counter at end
    endConditions = collectRunConditions()				        #post-run conditions
    changedConditionNames = findChangedConditions(runConditions, endConditions) # did any conditions change
    emissionsData = emissionsTracker.final_emissions_data if ccEnabled else None   # CodeCarbon's results, or None

    # Run overflow check
    pkgDelta, pkgCounterWrapped = energyDelta(pkgBefore, pkgAfter, PKG_MAX_MICROJOULES)
    psysDelta, psysCounterWrapped = energyDelta(psysBefore, psysAfter, PSYS_MAX_MICROJOULES)

    return {
        "label": label,                                                                       #workload name
        "startUTC": startUTC, 								      #clock time opened
        "endUTC": endUTC,								      #clock time closed
        "windowDurationSeconds": windowEnd - windowStart,				      #length RAPL window
        "codeCarbonEnabled": ccEnabled,						      #CodeCarbon switched on?
        "codeCarbonDurationSeconds": emissionsData.duration if ccEnabled else "",	      #length CodeCarbon window
        "packageJoules": pkgDelta / MICROJOULES_PER_JOULE,				      #RAPL pkg-0 read
        "psysJoules": psysDelta / MICROJOULES_PER_JOULE,				      #RAPL psys read
        "codeCarbonCpuJoules": emissionsData.cpu_energy * JOULES_PER_KILOWATTHOUR if ccEnabled else "",            #CodeCarbon read
        "pkgCounterWrapped": pkgCounterWrapped,						      #Did pkg overflow?
        "psysCounterWrapped": psysCounterWrapped,					      #Did psys overflow?
        "codeCarbonRunId": str(emissionsData.run_id) if ccEnabled else "",		      #Run id for csv
        **runConditions,								      #conditions.py
        "cpuUtilisationPercent": cpuUtilisationPercentBetween(startCpuTimes, endCpuTimes),    #how busy machine was
        "endPackageTemperatureCelsius": endConditions["packageTemperatureCelsius"],	      #CPU temp post-run
        "endBatteryCapacityPercent": endConditions["batteryCapacityPercent"],		      #Battery % post-run
        "conditionsChanged": bool(changedConditionNames),				      #Did conditions change mid-run?
        "changedConditionNames": "|".join(changedConditionNames),			      #Which conditions changed?
        "repeatIndex": repeatIndex,							      #Iteration
    }

# Append CodeCarbon's Results to CSV
def appendResultToCsv(csvPath, result):
    os.makedirs(os.path.dirname(csvPath), exist_ok=True)
    newFile = not os.path.exists(csvPath)
    with open(csvPath, "a", newline="") as csvFile:
        csvWriter = csv.DictWriter(csvFile, fieldnames=list(result.keys()))
        if newFile:
            csvWriter.writeheader()
        csvWriter.writerow(result)

# Main
if __name__ == "__main__":
    print("package-0 counter:", PKG_FILE_PATH)
    print("psys counter:", PSYS_FILE_PATH)
    print("package-0 max range (µJ):", PKG_MAX_MICROJOULES)
    print("psys max range (µJ):", PSYS_MAX_MICROJOULES)
    sessionTimestamp = datetime.now(timezone.utc).strftime('%Y-%m-%d_%H-%M-%S')
    csvPath = os.path.join(RESULTS_DIRECTORY_PATH, f"measurements_{sessionTimestamp}.csv")
    codeCarbonCsvPath = os.path.join(RESULTS_DIRECTORY_PATH, f"codecarbon_{sessionTimestamp}.csv")

    workloadsLabel = [("idle", lambda: time.sleep(30)), ("load", lambda: runBusyLoop(30)), ("allCoreLoad", lambda: runAllCoreBusyLoop(30))]
    for repeatIndex in range(REPEATS): # repeat each run
        for label, workloadFunction in workloadsLabel:
            measurementResult = measureEnergy(label, workloadFunction, codeCarbonCsvPath, repeatIndex)
            appendResultToCsv(csvPath, measurementResult)
            packageWatts = measurementResult["packageJoules"] / measurementResult["windowDurationSeconds"]
            codeCarbonWatts = measurementResult["codeCarbonCpuJoules"] / measurementResult["codeCarbonDurationSeconds"]

            print("--JOULES OUTPUT: RAPL PACKAGE-0, RAPL PSYS, CODECARBON PACKAGE-0---")
            print(label, "| raw pkg J: ", round(measurementResult["packageJoules"], 3), "| raw psys J: ", round(measurementResult["psysJoules"], 3),
                  "| codecarbon cpu J: ", round(measurementResult["codeCarbonCpuJoules"], 3), "\n")
            print("---WATT OUTPUT: COMPARISON OF RAPL/CODECARBON SECONDS & RAPL/CODECARBON WATTAGE---")
            print(label, "| raw duration (seconds):", round(measurementResult["windowDurationSeconds"], 3),
                  "| codecarbon duration (seconds):", round(measurementResult["codeCarbonDurationSeconds"], 3),
                  "| raw pkg W:", round(packageWatts, 3), "| codecarbon cpu W:", round(codeCarbonWatts, 3), "\n")
