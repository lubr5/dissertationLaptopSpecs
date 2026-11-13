#!/usr/bin/env bash
set -euo pipefail # kill script at first failed command

# Stage 1: Python virtual environment and CodeCarbon
python3 -m venv .venv
source .venv/bin/activate
pip install codecarbon==3.3.2
pip freeze > requirements-lock.txt

# Stage 2: group that will be allowed to read the RAPL counters
sudo groupadd -f codecarbon
sudo usermod -aG codecarbon "$USER"
getent group codecarbon

# Stage 3: systemd service that applies the permissions at every boot
sudo tee /etc/systemd/system/rapl-permissions.service > /dev/null <<'EOF'
[Unit]
Description=Grant codecarbon group read access to RAPL energy counters
After=systemd-modules-load.service systemd-udev-trigger.service
# Path is specific to Intel i7-1365U CPU. Change the below line if different CPU is used
ConditionPathExists=/sys/class/powercap

[Service]
Type=oneshot
RemainAfterExit=yes
ExecStart=/bin/sh -c 'for raplCounterFile in /sys/class/powercap/intel-rapl-mmio:0/energy_uj /sys/class/powercap/intel-rapl:0/energy_uj /sys/class/powercap/intel-rapl:0:0/energy_uj /sys/class/powercap/intel-rapl:0:1/energy_uj /sys/class/powercap/intel-rapl:1/energy_uj; do chgrp codecarbon "$raplCounterFile" && chmod 0440 "$raplCounterFile"; done'

[Install]
WantedBy=multi-user.target
EOF

sudo systemctl daemon-reload
sudo systemctl enable --now rapl-permissions.service
