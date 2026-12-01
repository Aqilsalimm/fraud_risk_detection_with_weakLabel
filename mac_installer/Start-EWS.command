#!/usr/bin/env bash
set -euo pipefail

# Ensure Homebrew binaries are on PATH even when launched from Finder double-click
export PATH="/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin:$PATH"

# Prefer Homebrew PHP 8.4 (avoid PHP 8.6+ incompatibility with composer.lock)
PHP_BIN=""
for candidate in \
    "/opt/homebrew/opt/php@8.4/bin/php" \
    "/usr/local/opt/php@8.4/bin/php" \
    "/opt/homebrew/opt/php@8.5/bin/php" \
    "/usr/local/opt/php@8.5/bin/php" \
    "/opt/homebrew/opt/php@8.3/bin/php" \
    "/usr/local/opt/php@8.3/bin/php"; do
    if [[ -x "$candidate" ]]; then
        PHP_BIN="$candidate"
        break
    fi
done
if [[ -z "$PHP_BIN" ]]; then
    PHP_BIN="$(command -v php)"
fi

# Resolve real script directory (handles Desktop symlinks cleanly on macOS)
REAL_SCRIPT="$(python3 -c 'import os, sys; print(os.path.realpath(sys.argv[1]))' "$0")"
MAC_DIR="$(cd "$(dirname "$REAL_SCRIPT")" && pwd)"
PROJECT_ROOT="$(cd "$MAC_DIR/.." && pwd)"
LARAVEL_DIR="$PROJECT_ROOT/ews_dashboard"
ML_DIR="$PROJECT_ROOT/Dashboard_EWS"
VENV_PY="$ML_DIR/.venv/bin/python"

LOG_DIR="$MAC_DIR/logs"
PID_DIR="$MAC_DIR/pids"
mkdir -p "$LOG_DIR" "$PID_DIR"

if [[ ! -x "$VENV_PY" ]]; then
    echo "[ERROR] Virtual environment tidak ditemukan di $VENV_PY"
    echo "Jalankan installer terlebih dahulu: bash \"$MAC_DIR/install-mac.sh\""
    exit 1
fi

# Stop existing instances cleanly if already running
if [[ -f "$MAC_DIR/Stop-EWS.command" ]]; then
    bash "$MAC_DIR/Stop-EWS.command" --quiet || true
fi

echo "=================================================="
echo "  Menyalakan EWS Fraud Detection (Native macOS)   "
echo "=================================================="

# 1. Start FastAPI ML Engine on 127.0.0.1:8000
echo "[1/3] Menyalakan FastAPI ML Server (port 8000)..."
(
    cd "$ML_DIR"
    nohup "$VENV_PY" -m uvicorn app:app --host 127.0.0.1 --port 8000 \
        </dev/null > "$LOG_DIR/fastapi.log" 2>&1 &
    echo $! > "$PID_DIR/fastapi.pid"
)

# 2. Start Laravel Web Dashboard on 127.0.0.1:8010 (direct php -S avoids artisan serve stdout Broken pipe)
echo "[2/3] Menyalakan Laravel Dashboard (port 8010)..."
(cd "$LARAVEL_DIR" && "$PHP_BIN" artisan config:clear >/dev/null 2>&1 || true)
(
    cd "$LARAVEL_DIR/public"
    nohup "$PHP_BIN" -d upload_max_filesize=100M -d post_max_size=100M -d max_execution_time=120 \
        -S 127.0.0.1:8010 "$MAC_DIR/router.php" \
        </dev/null > "$LOG_DIR/laravel.log" 2>&1 &
    echo $! > "$PID_DIR/laravel.pid"
)

# 3. Wait until both endpoints respond HTTP 200
echo "[3/3] Menunggu kedua server siap..."
READY=0
for _ in $(seq 1 30); do
    if curl -sf http://127.0.0.1:8000/ >/dev/null 2>&1 && curl -sf http://127.0.0.1:8010/ >/dev/null 2>&1; then
        READY=1
        break
    fi
    sleep 1
done

if [[ "$READY" -eq 1 ]]; then
    echo ""
    echo "[OK] Semua layanan aktif!"
    echo "     Dashboard : http://127.0.0.1:8010/dashboard"
    echo "     FastAPI   : http://127.0.0.1:8000/docs"
    echo "     Logs      : $LOG_DIR"
    echo ""
    echo "Membuka browser..."
    open "http://127.0.0.1:8010/dashboard"
else
    echo "[WARN] Salah satu server membutuhkan waktu lebih lama untuk siap."
    echo "Periksa log di:"
    echo "  - $LOG_DIR/fastapi.log"
    echo "  - $LOG_DIR/laravel.log"
    open "http://127.0.0.1:8010/dashboard" || true
fi

