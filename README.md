# Scripts
### System Details
`bash systemLogs/systemSnapshot.sh 300 5`
### CPU Wakeup Logger
`bash systemLogs/wakeupLogger.sh 300 5`
### RAPL Logger (default only root/sudo can access, see group setup)
`bash rapl/raplLogger.sh 300 5`
### CodeCarbon Basic Iteration
```source .venv/bin/activate```
```python3 codecarbon/codeCarbonBasic.py```
```deactivate```

# Results
**systemLogs/supercededRuns/** = do not use<br>
**systemLogs/wakeupLogs/** = % CPU utilistation after wakeup to determine when CPU becomes settled after a boot<br>
**systemLogs/results/** = system snapshots by datetime ran, 15 subfolders containing the info breakdown<br>
**rapl/raplLogs/** = pkg and psys snapshot with current time, brightness, battery, etc. metrics that impact psys

# CodeCarbon Setup (venv, install, group addition)
Specific to my CPU. Change `codecarbon/setup.sh` if the CPU differs<br>
This script sets up a venv, installs CodeCarbon, and gives CodeCarbon access to the RAPL counters (root-only by default) by setting up a group allowing $USER to access RAPL<br>
`bash codecarbon/setup.sh` will also allow `bash rapl/raplLogger.sh` to run without the use of `sudo`<br>
Perform a `sudo reboot` and run `bash codecarbon/verifySetup.sh` to allow group modification to take affect

# Taking Idle Baseline
From the codecarbon directory<br>
Run `bash checks/preScript.sh` to perform all of the tasks required to take an idle baseline, including but not limited to:<br>
- Turning off autolock
- Checking charging status, backlight and brightness
- Killing background processes
If `preScript.sh` returns `True`, it will automatically begin taking measurements with `codeCarbonBasic.py`<br>
The measuring process will last **35 minutes** <br>
After the measurements are taken they will be available in the `/results` folder <br>
Run `bash checks/postScript.sh` to reinstate xautolock
