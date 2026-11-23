"""
b1.py - calculate the AI-NNC's idle cost (B1 - B0) from paired B0 and B1 sessions.

Same format as b0.py
Each pair is one B0 session (stack off) and one B1 session (AI-NNC running, idle) measured in the same boot, B0 first.

  Step 1. Each run: watts = energy (J) / measurement window (s)
  Step 2. Run 0 of every session is excluded (CodeCarbon start-up)
  Step 3. Session mean = mean of runs 1-6.
  Step 4. Each B0 session is paired with the B1 session from the same boot.
  Step 5. Difference per boot = B1 session mean - B0 session mean;
          B1 - B0 = mean of the differences.
  Step 6. Standard deviation between boots (n - 1)
  Step 7. 95% confidence interval of B1 - B0 (standard error x t value)
  Step 8. Range of the differences (lowest and highest).
"""
from b0 import (readMeasurementRows, summariseSession, calculateStats, VALID_B0_SESSION_TIMESTAMPS, EXCLUDED_INDEX, SAME_BOOT_SECONDS, ENERGY_BY_DOMAIN)

# Valid B0/B1 pairs: (B0 session, B1 session), one pair per boot.
B0_B1_PAIRS = [("2026-11-22_22-05-53", "2026-11-22_22-48-34"),("2026-11-23_13-33-28", "2026-11-23_14-14-09"),("2026-11-23_17-37-42","2026-11-23_18-21-15"),]
B0_LABEL = "b0"
B1_LABEL = "b1"
RUN_COUNT = 6

def checkSession(sessionTimestamp, expectedLabel):
    # Strict checks on one session: correct label, and exactly 6 runs after run 0 is excluded.
    measurementRows = readMeasurementRows(sessionTimestamp)
    sessionLabels = {runRow["label"] for runRow in measurementRows}
    if sessionLabels != {expectedLabel}:
        raise ValueError(f"{sessionTimestamp}: label is {sessionLabels}, expected '{expectedLabel}'")
    includedRunCount = sum(1 for runRow in measurementRows if runRow["repeatIndex"] != EXCLUDED_INDEX)
    if includedRunCount != RUN_COUNT:
        raise ValueError(f"{sessionTimestamp}: {includedRunCount} runs after excluding run 0, expected {EXPECTED_INCLUDED_RUN_COUNT}")
    return {runRow.get("bootId", "") for runRow in measurementRows}

def pairSameBoot(b0SessionSummary, b1SessionSummary, b0BootIds, b1BootIds):
    # Step 4: the B0 and B1 sessions must come from the same boot, with B0 measured first.
    b0SessionTimestamp = b0SessionSummary["sessionTimestamp"]
    b1SessionTimestamp = b1SessionSummary["sessionTimestamp"]
    secondsBetweenBootMoments = abs((b1SessionSummary["bootMomentUtc"] - b0SessionSummary["bootMomentUtc"]).total_seconds())
    if secondsBetweenBootMoments > SAME_BOOT_SECONDS:
        raise ValueError(f"{b0SessionTimestamp} and {b1SessionTimestamp} are from different boots ({secondsBetweenBootMoments:.0f} s apart)")
    if b0BootIds != b1BootIds:
        raise ValueError(f"{b0SessionTimestamp} and {b1SessionTimestamp} have different bootId values")
    if b0SessionTimestamp >= b1SessionTimestamp:
        raise ValueError(f"{b0SessionTimestamp} (B0) must be measured before {b1SessionTimestamp} (B1)")
    if b0SessionTimestamp not in VALID_B0_SESSION_TIMESTAMPS:
        raise ValueError(f"{b0SessionTimestamp} is not in b0.py's list of valid B0 sessions")

if __name__ == "__main__":
    differenceWattsByDomain = {domainName: [] for domainName in ENERGY_BY_DOMAIN}

    print(f"{'boot (UTC)':<14}{'B0 session':<22}{'B1 session':<22}"
          f"{'B0 pkg W':>10}{'B1 pkg W':>10}{'diff W':>9}{'B0 psys W':>11}{'B1 psys W':>11}{'diff W':>9}")
    for b0SessionTimestamp, b1SessionTimestamp in B0_B1_PAIRS:
        b0BootIds = checkSession(b0SessionTimestamp, B0_LABEL)
        b1BootIds = checkSession(b1SessionTimestamp, B1_LABEL)
        # Steps 1-3 for both sessions
        b0SessionSummary = summariseSession(b0SessionTimestamp)
        b1SessionSummary = summariseSession(b1SessionTimestamp)
        # Step 4: confirm the pair is from one boot
        pairSameBoot(b0SessionSummary, b1SessionSummary, b0BootIds, b1BootIds)
        # Step 5: difference within this boot = B1 - B0
        for domainName in ENERGY_BY_DOMAIN:
            differenceWatts = b1SessionSummary[f"{domainName}MeanWatts"] - b0SessionSummary[f"{domainName}MeanWatts"]
            differenceWattsByDomain[domainName].append(differenceWatts)

        print(f"{b0SessionSummary['bootMomentUtc'].strftime('%d %b %H:%M'):<14}{b0SessionTimestamp:<22}{b1SessionTimestamp:<22}"
              f"{b0SessionSummary['packageMeanWatts']:>10.4f}{b1SessionSummary['packageMeanWatts']:>10.4f}{differenceWattsByDomain['package'][-1]:>+9.4f}"
              f"{b0SessionSummary['psysMeanWatts']:>11.4f}{b1SessionSummary['psysMeanWatts']:>11.4f}{differenceWattsByDomain['psys'][-1]:>+9.4f}")

    # Steps 5-7
    print(f"\nB1 - B0 ({len(B0_B1_PAIRS)} boots):")
    for domainName, differenceWatts in differenceWattsByDomain.items():
        meanWatts, standardDeviationWatts, lowerWatts, upperWatts = calculateStats(differenceWatts)
        print(f"  {domainName:<8} {meanWatts:+.3f} ± {standardDeviationWatts:.3f} W "
              f"(between-boot SD; 95% CI {lowerWatts:+.3f} to {upperWatts:+.3f} W; "
              f"range {min(differenceWatts):+.3f} to {max(differenceWatts):+.3f} W)")  # Step 8: lowest and highest difference
