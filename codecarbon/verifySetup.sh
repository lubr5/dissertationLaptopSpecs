#!/usr/bin/env bash
set -euo pipefail

uptime -s
groups
ls -l /sys/class/powercap/intel-rapl-mmio:0/energy_uj \
      /sys/class/powercap/intel-rapl:0/energy_uj \
      /sys/class/powercap/intel-rapl:0:0/energy_uj \
      /sys/class/powercap/intel-rapl:0:1/energy_uj \
      /sys/class/powercap/intel-rapl:1/energy_uj
cat /sys/class/powercap/intel-rapl-mmio:0/energy_uj
systemctl status rapl-permissions.service --no-pager

source .venv/bin/activate
codecarbon detect
