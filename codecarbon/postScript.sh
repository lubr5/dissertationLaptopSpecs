#!/usr/bin/env bash
# After a measurement session: turn screen locking and display power saving back on.
# Restores the laptop's normal settings as recorded in the 7 Nov system snapshot:
#   xautolock on (locks after 5 min), DPMS on (its 600 s timers are unchanged by xset -dpms).
# The screen saver timeout is left at 0, because that is its normal setting on this laptop.
i3-msg 'exec --no-startup-id xautolock -time 5 -locker ~/.config/i3/lock.sh'
xautolock -enable
xset +dpms
