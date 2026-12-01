#!/bin/sh
PIDFILE=/tmp/cleaner-daemon.pid

if [ -f "$PIDFILE" ]; then
    PID=$(cat "$PIDFILE" 2>/dev/null)
    if [ -n "$PID" ]; then
        kill "$PID" 2>/dev/null
    fi
    rm -f "$PIDFILE"
fi

if [ -x /usr/bin/pkill ]; then
    pkill -f "/var/lib/webosbrew/cleaner/cleaner-daemon.js" 2>/dev/null
fi

exit 0
