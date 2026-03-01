# ╔══════════════════════════════════════════════════════════════════╗
# ║  WhatsApp-Telegram Bridge — Windows Setup (PowerShell)          ║
# ║  Usage: Right-click → Run with PowerShell, or:                  ║
# ║         powershell -ExecutionPolicy Bypass -File setup.ps1       ║
# ╚══════════════════════════════════════════════════════════════════╝

param(
    [switch]$Clean,
    [switch]$Help
)

$ErrorActionPreference = "Stop"

function Write-Info  { param($msg) Write-Host "[INFO]  $msg" -ForegroundColor Cyan }
function Write-Ok    { param($msg) Write-Host "[OK]    $msg" -ForegroundColor Green }
function Write-Warn  { param($msg) Write-Host "[WARN]  $msg" -ForegroundColor Yellow }
function Write-Fail  { param($msg) Write-Host "[FAIL]  $msg" -ForegroundColor Red; exit 1 }

if ($Help) {
    Write-Host ""
    Write-Host "Usage: .\setup.ps1 [OPTIONS]"
    Write-Host ""
    Write-Host "Options:"
    Write-Host "  -Clean   Remove runtime data (data/, logs/, media/, wa_session/)"
    Write-Host "  -Help    Show this help message"
    Write-Host ""
    exit 0
}

Set-Location $PSScriptRoot

Write-Host ""
Write-Host "===============================================" -ForegroundColor White
Write-Host "  WhatsApp-Telegram Bridge Setup" -ForegroundColor White
Write-Host "===============================================" -ForegroundColor White
Write-Host ""

# ── Step 1: Check Node.js ────────────────────────────────────────────────────
Write-Info "[1/5] Checking Node.js..."
try {
    $nodeVersion = (node -v) -replace 'v', ''
    $major = [int]($nodeVersion.Split('.')[0])
    if ($major -lt 18) {
        Write-Fail "Node.js v18+ required (found v$nodeVersion). Download: https://nodejs.org"
    }
    $npmVersion = npm -v
    Write-Ok "Node.js v$nodeVersion | npm v$npmVersion"
} catch {
    Write-Fail "Node.js is not installed. Download from https://nodejs.org"
}

# ── Step 2: Clean mode ──────────────────────────────────────────────────────
if ($Clean) {
    Write-Warn "[2/5] Clean mode: removing runtime data..."
    @("data", "logs", "media", "wa_session", "node_modules") | ForEach-Object {
        if (Test-Path $_) { Remove-Item -Recurse -Force $_ }
    }
    if (Test-Path "package-lock.json") { Remove-Item "package-lock.json" }
    Write-Ok "Cleaned: data, logs, media, wa_session, node_modules"
} else {
    Write-Info "[2/5] Cleaning build artifacts..."
    if (Test-Path "node_modules") { Remove-Item -Recurse -Force "node_modules" }
    if (Test-Path "package-lock.json") { Remove-Item "package-lock.json" }
    Write-Ok "Cleaned: node_modules, package-lock.json"
}

# ── Step 3: Install dependencies ─────────────────────────────────────────────
Write-Info "[3/5] Installing dependencies (this may take 1-3 minutes)..."
npm install --production 2>&1 | Select-Object -Last 1
Write-Ok "Dependencies installed"

# ── Step 4: Create directories ───────────────────────────────────────────────
Write-Info "[4/5] Creating runtime directories..."
@("data", "logs", "media\incoming", "media\outgoing", "media\temp", "wa_session") | ForEach-Object {
    if (-not (Test-Path $_)) { New-Item -ItemType Directory -Path $_ -Force | Out-Null }
}
Write-Ok "Directories ready"

# ── Step 5: Configure .env ───────────────────────────────────────────────────
if (-not (Test-Path ".env")) {
    $randomKey = node -e "console.log(require('crypto').randomBytes(24).toString('hex'))"
    $envContent = Get-Content ".env.example" -Raw
    $envContent = $envContent -replace "change_this_to_a_random_32_char_string", $randomKey
    Set-Content ".env" $envContent
    Write-Ok "Created .env with auto-generated encryption key"

    Write-Host ""
    Write-Host "===============================================" -ForegroundColor Yellow
    Write-Host "  CONFIGURE YOUR .env FILE" -ForegroundColor Yellow
    Write-Host "===============================================" -ForegroundColor Yellow
    Write-Host ""
    Write-Host "  Open .env in your editor and set:"
    Write-Host ""
    Write-Host "    TELEGRAM_BOT_TOKEN=your_bot_token"
    Write-Host "    TELEGRAM_ADMIN_CHAT_ID=your_numeric_id"
    Write-Host "    ADMIN_PASSWORD=a_strong_password"
    Write-Host ""
    Write-Host "  The ENCRYPTION_KEY was auto-generated" -ForegroundColor Green
    Write-Host ""
    Write-Host "  After editing .env:"
    Write-Host "    node src/index.js"
    Write-Host ""
} else {
    Write-Ok ".env already exists (preserved)"
    Write-Host ""
    Write-Host "===============================================" -ForegroundColor Green
    Write-Host "  Setup complete!" -ForegroundColor Green
    Write-Host "===============================================" -ForegroundColor Green
    Write-Host ""
    Write-Host "  Start:     node src/index.js"
    Write-Host "  Dashboard: http://localhost:3001"
    Write-Host ""
}
