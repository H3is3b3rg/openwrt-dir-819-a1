#!/bin/sh
# dryrun-pinglog.sh — timestamped reachability logger for the DIR-819 A1
# recovery dry-run (see docs/recovery-dryrun.md).
#
# Pings the two candidate bootloader/stock IPs continuously and prints a
# timestamped line every time a target changes state (down->UP or UP->down).
# Run it in its own terminal alongside tcpdump; leave it running through all
# power-cycle tests. Requires the Mac to have an IP on BOTH subnets (see the
# `ifconfig alias` step in the guide). No sudo needed.
#
# Usage: ./tools/dryrun-pinglog.sh [logfile] [interface]
#        (defaults: ~/dir819-pinglog.txt, en5)
#
# Pings are bound to the Ethernet interface (-b) so a reply arriving via
# Wi-Fi/default route can never register as a false UP.

LOG="${1:-$HOME/dir819-pinglog.txt}"
IF="${2:-en5}"
T1=192.168.2.1   # DIR-819 A1 stock LAN IP (identified 2026-07-05)
T2=192.168.0.1   # D-Link factory default — common bootloader address
S1=unknown
S2=unknown

stamp() { date "+%H:%M:%S"; }

say() {
    line="$(stamp)  $*"
    echo "$line"
    echo "$line" >> "$LOG"
}

probe() {
    # 1 ping bound to $IF, wait max 300 ms for a reply
    ping -c 1 -W 300 -b "$IF" -q "$1" >/dev/null 2>&1
}

say "=== ping logger started (targets: $T1, $T2 via $IF) ==="
say "=== log file: $LOG ==="

while :; do
    if probe "$T1"; then N1=UP; else N1=down; fi
    if [ "$N1" != "$S1" ]; then
        say "$T1 -> $N1"
        S1=$N1
    fi

    if probe "$T2"; then N2=UP; else N2=down; fi
    if [ "$N2" != "$S2" ]; then
        say "$T2 -> $N2"
        S2=$N2
    fi

    sleep 0.3
done
