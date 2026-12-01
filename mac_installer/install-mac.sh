#!/usr/bin/env bash
set -euo pipefail

# ==============================================================================
# EWS Fraud Detection — One-Command Native macOS Installer (No Docker / No MySQL)
# Supports Apple Silicon (M1-M4) and Intel Macs.
# ==============================================================================

REPO_URL="${EWS_REPO_URL:-https://github.com/Aqilsalimm/fraud_risk_detection_with_weakLabel.git}"
DEFAULT_INSTALL_DIR="${EWS_INSTALL_DIR:-$HOME/EWS-Fraud-Detection}"

BOLD="\033[1m"
GREEN="\033[0;32m"
YELLOW="\033[0;33m"
RED="\033[0;31m"
BLUE="\033[0;34m"
RESET="\033[0m"

info()  { echo -e "${BLUE}[INFO]${RESET} $*"; }
ok()    { echo -e "${GREEN}[OK]${RESET}   $*"; }
warn()  { echo -e "${YELLOW}[WARN]${RESET} $*"; }
fail()  { echo -e "${RED}[ERR]${RESET}  $*" >&2; exit 1; }

if [[ "$(uname -s)" != "Darwin" ]]; then
    fail "Skrip ini khusus untuk macOS (terdeteksi: $(uname -s))."
fi

echo -e "${BOLD}================================================================${RESET}"
echo -e "${BOLD}  EWS Fraud Detection — Native macOS Installer (Zero Docker)    ${RESET}"
echo -e "${BOLD}================================================================${RESET}"

# 1. Ensure Homebrew is installed and loaded in PATH
if ! command -v brew >/dev/null 2>&1; then
    if [[ -x "/opt/homebrew/bin/brew" ]]; then
        eval "$(/opt/homebrew/bin/brew shellenv)"
    elif [[ -x "/usr/local/bin/brew" ]]; then
        eval "$(/usr/local/bin/brew shellenv)"
    else
        info "Homebrew tidak ditemukan. Memasang Homebrew terlebih dahulu..."
        NONINTERACTIVE=1 /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
        if [[ -x "/opt/homebrew/bin/brew" ]]; then
            eval "$(/opt/homebrew/bin/brew shellenv)"
        elif [[ -x "/usr/local/bin/brew" ]]; then
            eval "$(/usr/local/bin/brew shellenv)"
        else
            fail "Homebrew gagal dimuat ke PATH."
        fi
    fi
fi
ok "Homebrew siap: $(brew --prefix)"

# 2. Install native runtime dependencies via Homebrew
BREW_PKGS=(git php@8.4 composer node python@3.12 libomp)
info "Memeriksa dependensi macOS via Homebrew (${BREW_PKGS[*]})..."
for pkg in "${BREW_PKGS[@]}"; do
    if brew list --formula "$pkg" >/dev/null 2>&1; then
        ok "$pkg sudah terpasang"
    else
        info "Memasang $pkg..."
        brew install "$pkg"
    fi
done

# Pin php@8.4 explicitly (Homebrew rolling 'php' may install 8.6+, which breaks composer.lock bounds 8.1-8.5)
PHP_PREFIX="$(brew --prefix php@8.4)"
PHP_BIN="$PHP_PREFIX/bin/php"
if [[ ! -x "$PHP_BIN" ]]; then
    fail "PHP 8.4 tidak ditemukan di $PHP_BIN"
fi
export PATH="$PHP_PREFIX/bin:$PHP_PREFIX/sbin:$PATH"

# Ensure python@3.12 binary is discoverable
PY312_BIN="$(brew --prefix python@3.12)/bin/python3.12"
if [[ ! -x "$PY312_BIN" ]]; then
    PY312_BIN="$(command -v python3.12 || command -v python3)"
fi
ok "PHP: $("$PHP_BIN" -v | head -n 1)"
ok "Python: $($PY312_BIN --version)"
ok "Node: $(node -v)"

# 3. Locate project root (local repo if run from checkout, otherwise clone from GitHub)
SCRIPT_PATH="${BASH_SOURCE[0]:-}"
PROJECT_ROOT=""
if [[ -n "$SCRIPT_PATH" && -f "$SCRIPT_PATH" ]]; then
    CANDIDATE_DIR="$(cd "$(dirname "$SCRIPT_PATH")/.." && pwd)"
    if [[ -d "$CANDIDATE_DIR/ews_dashboard" && -d "$CANDIDATE_DIR/Dashboard_EWS" ]]; then
        PROJECT_ROOT="$CANDIDATE_DIR"
    fi
fi

if [[ -z "$PROJECT_ROOT" ]]; then
    if [[ -d "$PWD/ews_dashboard" && -d "$PWD/Dashboard_EWS" ]]; then
        PROJECT_ROOT="$PWD"
    else
        PROJECT_ROOT="$DEFAULT_INSTALL_DIR"
        if [[ -d "$PROJECT_ROOT/.git" ]]; then
            info "Memperbarui repository di $PROJECT_ROOT..."
            git -C "$PROJECT_ROOT" pull --ff-only || warn "git pull dilewati; menggunakan versi lokal saat ini."
        else
            info "Meng-clone repository ke $PROJECT_ROOT..."
            git clone "$REPO_URL" "$PROJECT_ROOT"
        fi
    fi
fi
ok "Project root: $PROJECT_ROOT"

LARAVEL_DIR="$PROJECT_ROOT/ews_dashboard"
ML_DIR="$PROJECT_ROOT/Dashboard_EWS"
MAC_DIR="$PROJECT_ROOT/mac_installer"

# 4. Setup Python Virtual Environment & ML Dependencies
info "Menyiapkan Python virtual environment di Dashboard_EWS/.venv..."
if [[ ! -d "$ML_DIR/.venv" ]]; then
    "$PY312_BIN" -m venv "$ML_DIR/.venv"
fi
VENV_PY="$ML_DIR/.venv/bin/python"
"$VENV_PY" -m pip install --upgrade pip wheel setuptools --quiet

REQ_FILE="$MAC_DIR/requirements-mac.txt"
if [[ ! -f "$REQ_FILE" ]]; then
    REQ_FILE="$ML_DIR/requirements.txt"
fi
info "Menginstal paket Python ML (FastAPI, XGBoost, SHAP, PyMuPDF, scikit-learn)..."
"$VENV_PY" -m pip install -r "$REQ_FILE"

"$VENV_PY" -c "import fastapi, uvicorn, xgboost, shap, fitz, sklearn, pandas; print('ML imports OK')"
ok "Lingkungan Python ML siap."

# 5. Setup Laravel + SQLite (Tanpa Docker & Tanpa MySQL)
info "Menginstal dependensi PHP Composer..."
cd "$LARAVEL_DIR"
COMPOSER_PREFIX="$(brew --prefix composer 2>/dev/null || true)"
COMPOSER_PHAR=""
if [[ -n "$COMPOSER_PREFIX" && -d "$COMPOSER_PREFIX/" ]]; then
    COMPOSER_PHAR="$(find "$COMPOSER_PREFIX/" -maxdepth 3 -name 'composer*.phar' -type f 2>/dev/null | head -n 1 || true)"
fi
if [[ -z "$COMPOSER_PHAR" ]]; then
    for candidate in "$COMPOSER_PREFIX/bin/composer" "$(command -v composer 2>/dev/null || true)"; do
        if [[ -n "$candidate" && -f "$candidate" ]]; then
            if head -n 1 "$candidate" 2>/dev/null | grep -qi 'php'; then
                COMPOSER_PHAR="$candidate"
                break
            fi
        fi
    done
fi
if [[ -n "$COMPOSER_PHAR" ]]; then
    info "Menjalankan Composer dengan PHP 8.4 ($PHP_BIN $COMPOSER_PHAR)..."
    "$PHP_BIN" "$COMPOSER_PHAR" install --no-interaction --prefer-dist
else
    info "Menjalankan Composer via PATH ($PHP_PREFIX/bin)..."
    composer install --no-interaction --prefer-dist
fi

SQLITE_DB="$LARAVEL_DIR/database/database.sqlite"
mkdir -p "$LARAVEL_DIR/database"
touch "$SQLITE_DB"

if [[ ! -f "$LARAVEL_DIR/.env" ]]; then
    cp "$LARAVEL_DIR/.env.example" "$LARAVEL_DIR/.env"
fi

info "Mengonfigurasi .env untuk mode Native macOS (SQLite + FastAPI 127.0.0.1:8000)..."
"$VENV_PY" - "$LARAVEL_DIR/.env" "$SQLITE_DB" <<'PYEOF'
import sys, re
from pathlib import Path

env_path = Path(sys.argv[1])
sqlite_path = sys.argv[2]
lines = env_path.read_text(encoding="utf-8").splitlines()

updates = {
    "APP_URL": "http://127.0.0.1:8010",
    "APP_PORT": "8010",
    "DB_CONNECTION": "sqlite",
    "DB_DATABASE": sqlite_path,
    "SESSION_DRIVER": "database",
    "CACHE_STORE": "database",
    "QUEUE_CONNECTION": "database",
    "FASTAPI_API_URL": "http://127.0.0.1:8000",
}

seen = set()
new_lines = []
for line in lines:
    stripped = line.strip()
    if not stripped or stripped.startswith("#") or "=" not in line:
        # uncomment DB_DATABASE if commented out
        if stripped.startswith("# DB_DATABASE="):
            continue
        new_lines.append(line)
        continue
    key = line.split("=", 1)[0].strip()
    if key in updates:
        val = updates[key]
        if " " in val and not (val.startswith('"') and val.endswith('"')):
            val = f'"{val}"'
        new_lines.append(f"{key}={val}")
        seen.add(key)
    else:
        new_lines.append(line)

for key, val in updates.items():
    if key not in seen:
        if " " in val:
            val = f'"{val}"'
        new_lines.append(f"{key}={val}")

env_path.write_text("\n".join(new_lines) + "\n", encoding="utf-8")
PYEOF

if ! grep -q '^APP_KEY=base64:' "$LARAVEL_DIR/.env"; then
    "$PHP_BIN" artisan key:generate --force
fi

info "Menjalankan migrasi database SQLite..."
"$PHP_BIN" artisan migrate --force

RECORD_COUNT="$("$VENV_PY" -c "import sqlite3; c=sqlite3.connect('$SQLITE_DB'); print(c.execute('SELECT COUNT(*) FROM ews_records').fetchone()[0])" 2>/dev/null || echo 0)"
if [[ "${RECORD_COUNT:-0}" -eq 0 || "${FORCE_SEED:-0}" -eq 1 ]]; then
    info "Mengisi data awal EWS (1.633 emiten-tahun + akun admin) ke SQLite..."
    "$PHP_BIN" artisan db:seed --force
else
    ok "Database SQLite sudah berisi $RECORD_COUNT baris ews_records (melewati seed ulang)."
fi

"$PHP_BIN" artisan storage:link >/dev/null 2>&1 || true
"$PHP_BIN" artisan optimize:clear

# 6. Build Frontend Vue 3 + Tailwind CSS
info "Membangun aset frontend (npm install && npm run build)..."
npm install --no-audit --no-fund
npm run build
ok "Frontend assets berhasil dikompilasi."

# 7. Generate native macOS Isolation Forest & Scaler joblib models
info "Melatih ulang model anomali Isolation Forest agar kompatibel native macOS..."
"$VENV_PY" "$ML_DIR/train_anomaly_model.py"
ok "Model anomali & scaler siap."

# 8. Make Launchers Executable & Create Desktop Shortcuts
if [[ -f "$MAC_DIR/Start-EWS.command" ]]; then
    chmod +x "$MAC_DIR/install-mac.sh" "$MAC_DIR/Start-EWS.command" "$MAC_DIR/Stop-EWS.command"
    if [[ -d "$HOME/Desktop" ]]; then
        ln -sf "$MAC_DIR/Start-EWS.command" "$HOME/Desktop/Start-EWS.command"
        ln -sf "$MAC_DIR/Stop-EWS.command" "$HOME/Desktop/Stop-EWS.command"
        ok "Shortcut dibuat di Desktop: Start-EWS.command & Stop-EWS.command"
    fi
fi

echo ""
echo -e "${GREEN}${BOLD}================================================================${RESET}"
echo -e "${GREEN}${BOLD}  INSTALASI SELESAI 100% (NATIVE macOS — TANPA DOCKER)          ${RESET}"
echo -e "${GREEN}${BOLD}================================================================${RESET}"
echo -e "  Lokasi Proyek : ${BOLD}$PROJECT_ROOT${RESET}"
echo -e "  Database      : ${BOLD}$SQLITE_DB${RESET}"
echo -e "  URL Aplikasi  : ${BOLD}http://127.0.0.1:8010/dashboard${RESET}"
echo -e "  Login Default : ${BOLD}admin@ews.com${RESET} / Password: ${BOLD}password${RESET}"
echo ""
echo -e "  ${BOLD}Cara Menjalankan:${RESET}"
echo -e "  Double-click ${BOLD}Start-EWS.command${RESET} di Desktop (atau jalankan:"
echo -e "    \"$MAC_DIR/Start-EWS.command\")"
echo ""
echo -e "  ${YELLOW}Catatan AI Commentary (Opsional):${RESET}"
echo -e "  Isi GEMINI_API_KEY=\"AIza...\" di $LARAVEL_DIR/.env"
echo -e "  jika ingin mengaktifkan komentar AI Gemini secara live."
echo ""

