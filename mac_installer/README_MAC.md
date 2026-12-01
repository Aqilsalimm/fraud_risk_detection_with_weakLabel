# Panduan Instalasi Native macOS (Tanpa Docker & Tanpa MySQL)

Folder ini berisi paket instalasi **1-perintah** agar sistem **EWS Fraud Detection** (Laravel 13 + Vue 3 + FastAPI + XGBoost + SHAP) berjalan langsung secara native di **MacBook (Apple Silicon M1/M2/M3/M4 maupun Intel)** menggunakan **SQLite** — tanpa Docker Desktop dan tanpa server MySQL terpisah.

---

## Prasyarat
- macOS 12+ (Monterey/Ventura/Sonoma/Sequoia)
- Koneksi internet saat instalasi pertama (untuk Homebrew, PHP, Python 3.12, Composer, dan paket Node/Python)

---

## Cara Instalasi (Sekali Perintah)

Buka aplikasi **Terminal** di MacBook Anda, lalu jalankan **1 perintah berikut**:

```bash
curl -fsSL https://raw.githubusercontent.com/Aqilsalimm/fraud_risk_detection_with_weakLabel/main/mac_installer/install-mac.sh | bash
```

*(Alternatif jika Anda sudah meng-clone repository ini ke MacBook)*:
```bash
cd fraud_risk_detection_with_weakLabel
bash mac_installer/install-mac.sh
```

### Yang Otomatis Dikerjakan oleh Installer:
1. Memasang **Homebrew** (jika belum ada) beserta `git`, `php@8.4`, `composer`, `node`, `python@3.12`, dan `libomp` (wajib untuk XGBoost di Apple Silicon).
2. Meng-clone repository ke `~/EWS-Fraud-Detection` (bila dijalankan langsung lewat `curl`).
3. Membuat Python virtual environment di `Dashboard_EWS/.venv` dan menginstal dependensi dari `mac_installer/requirements-mac.txt`.
4. Mengonfigurasi `ews_dashboard/.env` agar memakai **SQLite** (`database/database.sqlite`) dan **FastAPI lokal** (`http://127.0.0.1:8000`).
5. Menjalankan `php artisan migrate --force` dan `php artisan db:seed --force` (mengisi 1.633 record emiten + akun admin).
6. Mengompilasi frontend Vue 3 + Tailwind (`npm install && npm run build`).
7. Melatih ulang model anomali (`train_anomaly_model.py`) agar file `.joblib` cocok 100% dengan arsitektur Mac Anda.
8. Membuat shortcut **`Start-EWS.command`** dan **`Stop-EWS.command`** di **Desktop**.

---

## Cara Penggunaan Sehari-hari

1. **Menyalakan Aplikasi:**  
   Double-click **`Start-EWS.command`** di Desktop. Browser akan terbuka otomatis ke:  
   `http://127.0.0.1:8010/dashboard`
   - **Email Default:** `admin@ews.com`
   - **Password Default:** `password`
2. **Mematikan Aplikasi:**  
   Double-click **`Stop-EWS.command`** di Desktop.

---

## Mengaktifkan AI Executive Commentary (Opsional)
Buka file `.env` di folder proyek (`~/EWS-Fraud-Detection/ews_dashboard/.env`), lalu isi kunci Google AI Studio Anda:
```env
GEMINI_API_KEY="AIza..."
# Opsional (default: gemini-3.5-flash-lite dengan fallback otomatis):
GEMINI_MODEL="gemini-3.5-flash-lite"
```
Setelah itu restart aplikasi lewat `Stop-EWS.command` lalu `Start-EWS.command`. Jika komentar AI belum muncul, periksa pesan respons API Gemini di `~/EWS-Fraud-Detection/mac_installer/logs/fastapi.log`.

---

## Troubleshooting Ringkas di macOS
- **Error `composer.lock` / PHP 8.6.0 (`nette/schema`, `nette/utils`, `sabberworm/php-css-parser`, `dompdf/php-svg-lib` butuh PHP 8.1–8.5):** Formula rolling `php` di Homebrew memasang PHP 8.6.0, sedangkan paket Laravel + DomPDF saat ini mendukung PHP 8.3–8.5. Jalankan ulang perintah instalasi 1-baris di atas (`curl -fsSL ... | bash`) — installer terbaru sudah otomatis memasang dan mengunci `php@8.4` untuk Composer maupun Laravel.
- **Popup macOS Gatekeeper saat double-click `.command`:** Klik kanan pada `Start-EWS.command` → pilih **Open** → klik **Open** sekali saja (atau jalankan `xattr -dr com.apple.quarantine ~/Desktop/*.command`).
- **Port 8000 atau 8010 bentrok:** Jalankan `Stop-EWS.command` terlebih dahulu untuk menutup proses lama.
- **OCR PDF hasil scan (opsional):** Jika ingin fallback OCR aktif untuk PDF gambar/scan, jalankan `brew install tesseract tesseract-lang`.

