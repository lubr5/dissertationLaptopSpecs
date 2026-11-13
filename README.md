# Scripts
### System Details
`bash systemSnapshot.sh 300 5`
### CPU Wakeup Logger
`bash wakeupLogger.sh 300 5`
### RAPL Logger (default only root/sudo can access, see group setup)
`bash raplLogger.sh 300 5`
### CodeCarbon Basic Iteration
```source .venv/bin/activate
python3 codeCarbonBasic.py```

# Results
supercededRuns/ = do not use
wakeupLogs/ = % CPU utilistation after wakeup to determine when CPU becomes settled after a boot
results/ = system snapshots by datetime ran, 15 subfolders containing the info breakdown
raplLogs/ = pkg and psys snapshot with current time, brightness, battery, etc. metrics that impact psys

# CodeCarbon Setup (venv, install, group addition)
