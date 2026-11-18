#!/usr/bin/env bash
# After a measurement session: turn screen locking and display power saving back on.
xautolock -enable
xset +dpms
xset s on
