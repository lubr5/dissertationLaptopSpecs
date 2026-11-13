import time
from codecarbon import EmissionsTracker

# CodeCarbon setup
PKG = "/sys/class/powercap/intel-rapl-mmio:0/energy_uj"
PSYS = "/sys/class/powercap/intel-rapl:1/energy_uj"
read = lambda path: int(open(path).read())

# Give CPU something to do
def workload(seconds):
    end = time.time() + seconds
    while time.time() < end:
        sum (i*i for i in range(10000))

# Start emissions tracker
for workloadName, workloadFunction in [("idle", lambda: time.sleep(30)),("load", lambda: workload(30))]:
    tracker=EmissionsTracker(measure_power_secs=1, save_to_file=False, log_level="error")
    pkgBefore = read(PKG)
    psysBefore = read(PSYS)
    windowStart = time.perf_counter()
    tracker.start()
    workloadFunction()
    tracker.stop()
    windowEnd = time.perf_counter()
    pkgAfter = read(PKG)
    psysAfter = read(PSYS)
    emissionsData = tracker.final_emissions_data
   
    # Calculations 
    windowDuration = windowEnd - windowStart
    pkgJoules = (pkgAfter - pkgBefore) / 1e6 # convert microjoules to joules
    psysJoules = (psysAfter - psysBefore) / 1e6 # convert microjoules to joules
    codecarbonCpuJoules = emissionsData.cpu_energy * 3.6e6 # convert  kilowatthours to joules

    # Joules Output
    print("--JOULES OUTPUT: RAPL PACKAGE-0, RAPL PSYS, CODECARBON PACKAGE-0---")
    print(workloadName,"| raw pkg J: ",round(pkgJoules,3), "| raw psys J: ",round(psysJoules,3), "| codecarbon cpu J: ",round(codecarbonCpuJoules,3),"\n")
    # Watt Output
    print("---WATT OUTPUT: COMPARISON OF RAPL/CODECARBON SECONDS & RAPL/CODECARBON WATTAGE---")
    print( workloadName, "| raw duration (seconds):", round(windowDuration, 3), "| codecarbon duration (seconds):", round(emissionsData.duration, 3),
        "| raw pkg W:", round(pkgJoules / windowDuration, 3), "| codecarbon cpu W:", round(codecarbonCpuJoules / emissionsData.duration, 3),"\n")
