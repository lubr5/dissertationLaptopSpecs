"""
b0.py - calculate the idle baseline (B0) from the valid B0 sessions.

  Step 1. Each run: watts = energy (J) / measurement window (s).
  Step 2. Run 0 of every session is excluded (CodeCarbon start-up).
  Step 3. Session mean = mean of runs 1-6.
  Step 4. Sessions from the same boot are averaged into one boot mean.
  Step 5. B0 = mean of the boot means.
  Step 6. Standard deviation between boots (n - 1): how much boots differ.
  Step 7. 95% confidence interval of B0 (standard error x t value).
  Step 8. Range of boot means (lowest and highest).
"""
import csv, math, os, statistics
from datetime import datetime, timedelta
RESULTS_DIRECTORY_PATH = os.path.dirname(os.path.abspath(__file__))
# Valid B0 sessions
VALID_B0_SESSION_TIMESTAMPS = ["2026-11-18_22-26-49", "2026-11-18_23-01-59","2026-11-19_11-04-18","2026-11-19_12-00-05", "2026-11-21_22-33-23", "2026-11-21_23-14-42","2026-11-21_23-50-55",
    "2026-11-22_13-08-07","2026-11-22_14-06-01","2026-11-22_15-54-21","2026-11-22_17-47-09","2026-11-22_22-05-53","2026-11-23_13-33-28","2026-11-23_17-37-42", "2026-12-06_14-54-55",
    "2026-12-06_15-34-22", "2026-12-06_16-50-43"
]
EXCLUDED_INDEX = "0" # Step 2: the run number that is left out (CodeCarbon start-up)
SAME_BOOT_SECONDS = 60  # boot moments closer than this are the same boot
ENERGY_BY_DOMAIN = {"package": "packageJoules", "psys": "psysJoules"}

# Two-sided 95% t critical values by degrees of freedom.
T_CRITICAL_95_BY_DEGREES_OF_FREEDOM = {1: 12.706, 2: 4.303, 3: 3.182, 4: 2.776, 5: 2.571, 6: 2.447, 7: 2.365,
    8: 2.306, 9: 2.262, 10: 2.228, 11: 2.201, 12: 2.179, 13: 2.160, 14: 2.145,
    15: 2.131, 16: 2.120, 17: 2.110, 18: 2.101, 19: 2.093, 20: 2.086,
}

def readMeasurementRows(sessionTimestamp):
    measurementFilePath = os.path.join(RESULTS_DIRECTORY_PATH, f"measurements_{sessionTimestamp}.csv")
    with open(measurementFilePath, newline="") as measurementFile:
        return list(csv.DictReader(measurementFile))

def summariseSession(sessionTimestamp):
    measurementRows = readMeasurementRows(sessionTimestamp)
    # Step 2: keep every run except run 0
    includedRunRows = [runRow for runRow in measurementRows if runRow["repeatIndex"] != EXCLUDED_INDEX]
    sessionSummary = {
        "sessionTimestamp": sessionTimestamp,
        "bootMomentUtc": calculateBootMomentUtc(measurementRows[0]),
    }
    #energy in joules ÷ window in seconds = watts
    for domainName, energyColumnName in ENERGY_BY_DOMAIN.items():
        # Step 1: each run -> watts
        runWatts = [float(runRow[energyColumnName]) / float(runRow["windowDurationSeconds"]) for runRow in includedRunRows]
        #average over the 6 samples from the run
        # Step 3: session mean = average of runs 1-6
        sessionSummary[f"{domainName}MeanWatts"] = statistics.fmean(runWatts)
    return sessionSummary

def calculateBootMomentUtc(firstRunRow):
    # Step 4: find when the laptop was switched on, so sessions can be grouped by boot.
    runStartUtc = datetime.fromisoformat(firstRunRow["startUTC"])
    secondsSinceBoot = float(firstRunRow["secondsSinceBoot"])
    return runStartUtc - timedelta(seconds=secondsSinceBoot)

def groupSessionsByBoot(sessionSummaries):
    # Step 4: put sessions from the same boot together
    bootGroups = []
    for sessionSummary in sorted(sessionSummaries, key=lambda summary: summary["bootMomentUtc"]):
        if bootGroups:
            previousBootMomentUtc = bootGroups[-1][0]["bootMomentUtc"]
            secondsBetweenBoots = abs((sessionSummary["bootMomentUtc"] - previousBootMomentUtc).total_seconds())
            if secondsBetweenBoots <= SAME_BOOT_SECONDS:
                bootGroups[-1].append(sessionSummary)
                continue
        bootGroups.append([sessionSummary])
    return bootGroups

def calculateStats(values):
    numberOfValues = len(values)
    # Step 5: B0 = average of the boot means
    meanValue = statistics.fmean(values)
    # Step 6: standard deviation between boots (distance from mean, squared, summed, / (n - 1), square root)
    standardDeviation = statistics.stdev(values)  # uses n - 1
    # Step 7: 95% confidence interval
    degreesOfFreedom = numberOfValues - 1  # Step 7: n boots -> n-1
    tCritical = T_CRITICAL_95_BY_DEGREES_OF_FREEDOM[degreesOfFreedom]  # Step 7: look up t for n-1
    standardError = standardDeviation / math.sqrt(numberOfValues)  # Step 7: SD / sqrt(n)
    halfWidth = tCritical * standardError  # Step 7: x 2.306
    return meanValue, standardDeviation, meanValue - halfWidth, meanValue + halfWidth  # Step 7: mean - half, mean + half

if __name__ == "__main__":
    # Steps 1-3 for every session
    sessionSummaries = [summariseSession(sessionTimestamp) for sessionTimestamp in VALID_B0_SESSION_TIMESTAMPS]
    # Step 4: group the sessions by boot
    bootGroups = groupSessionsByBoot(sessionSummaries)

    print(f"{'session':<22}{'UTC':<14}{'package W':>12}{'psys W':>10}")
    for sessionSummary in sessionSummaries:
        print(f"{sessionSummary['sessionTimestamp']:<22}"
              f"{sessionSummary['bootMomentUtc'].strftime('%d %b %H:%M'):<14}"
              f"{sessionSummary['packageMeanWatts']:>12.4f}"
              f"{sessionSummary['psysMeanWatts']:>10.4f}")

    # Step 4: average the sessions in each boot
    bootMeanWattsByDomain = {domainName: [] for domainName in ENERGY_BY_DOMAIN}
    for bootGroup in bootGroups:
        for domainName in ENERGY_BY_DOMAIN:
            bootMeanWatts = statistics.fmean(summary[f"{domainName}MeanWatts"] for summary in bootGroup)
            bootMeanWattsByDomain[domainName].append(bootMeanWatts)

    # Steps 5-7, then print; Step 8 is the min/max on the last line
    for domainName, bootMeanWatts in bootMeanWattsByDomain.items():
        meanWatts, standardDeviationWatts, lowerWatts, upperWatts = calculateStats(bootMeanWatts)
        print(f"  {domainName:<8} {meanWatts:.3f} ± {standardDeviationWatts:.3f} W "
              f"(between-boot SD; 95% CI {lowerWatts:.3f}-{upperWatts:.3f} W; "
              f"boot range {min(bootMeanWatts):.3f}-{max(bootMeanWatts):.3f} W)")  # Step 8: lowest and highest boot
