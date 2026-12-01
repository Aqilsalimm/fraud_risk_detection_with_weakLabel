#!/usr/bin/env bash
set -euo pipefail

export PATH="/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin:$PATH"

REAL_SCRIPT="$(python3 -c 'import os, sys; print(os.path.realpath(sys.argv[1]))' "$0")"
MAC_DIR="$(cd "$(dirname "$REAL_SCRIPT")" && pwd)"
PID_DIR="$MAC_DIR/pids"
QUIET="${1:-}"

stop_pid_file() {
    local name="$1"
    local pid_file="$PID_DIR/$name.pid"
    if [[ -f "$pid_file" ]]; then
        local pid
        pid="$(cat "$pid_file" 2>/dev/null || true)"
        if [[ -n "$pid" ]] && kill -0 "$pid" >/dev/null 2>&1; then
            kill "$pid" >/dev/null 2>&1 || true
            sleep 0.5
            kill -9 "$pid" >/dev/null 2>&1 || true
            [[ "$QUIET" != "--quiet" ]] && echo "[OK] $name (PID $pid) dihentikan."
        fi
        rm -f "$pid_file"
    fi
}

stop_port_fallback() {
    local port="$1"
    if command -v lsof >/dev/null 2>&1; then
        local pids
        pids="$(lsof -ti tcp:"$port" 2>/dev/null || true)"
        if [[ -n "$pids" ]]; then
            echo "$pids" | xargs kill >/dev/null 2>&1 || true
            sleep 0.5
            pids="$(lsof -ti tcp:"$port" 2>/dev/null || true)"
            if [[ -n "$pids" ]]; then
                echo "$pids" | xargs kill -9 >/dev/null 2>&1 || true
            fi
        fi
    fi
}

stop_pid_file "fastapi"
stop_pid_file "laravel"
stop_port_fallback 8000
stop_port_fallback 8010

if [[ "$QUIET" != "--quiet" ]]; then
    echo "Semua server EWS Fraud Detection telah dimatikan."
fi

