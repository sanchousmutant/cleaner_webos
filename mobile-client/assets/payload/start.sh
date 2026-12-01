#!/bin/sh
DIR=/var/lib/webosbrew/cleaner
PIDFILE=/tmp/cleaner-daemon.pid
LOGFILE=/tmp/cleaner-daemon.log

if [ -f "$PIDFILE" ]; then
    PID=$(cat "$PIDFILE" 2>/dev/null)
    if [ -n "$PID" ] && kill -0 "$PID" 2>/dev/null; then
        exit 0
    fi
fi

mkdir -p "$DIR"
nohup /usr/bin/node "$DIR/cleaner-daemon.js" >>"$LOGFILE" 2>&1 &
echo $! >"$PIDFILE"
exit 0
