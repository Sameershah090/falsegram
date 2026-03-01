#!/bin/bash
set -e

# ╔══════════════════════════════════════════════════════════════════╗
# ║  WhatsApp-Telegram Bridge — Linux Setup                         ║
# ║  Usage: chmod +x setup.sh && sudo ./setup.sh                    ║
# ║  Options: --clean   Reset runtime data (data, logs, media, etc) ║
# ║           --help    Show usage                                   ║
# ╚══════════════════════════════════════════════════════════════════╝

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
CYAN='\033[0;36m'
BOLD='\033[1m'
NC='\033[0m'

info()  { echo -e "${CYAN}[INFO]${NC}  $1"; }
ok()    { echo -e "${GREEN}[OK]${NC}    $1"; }
warn()  { echo -e "${YELLOW}[WARN]${NC}  $1"; }
fail()  { echo -e "${RED}[FAIL]${NC}  $1"; exit 1; }

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
cd "$SCRIPT_DIR"

# ── Argument parsing ─────────────────────────────────────────────────────────
CLEAN_MODE=false

for arg in "$@"; do
  case "$arg" in
    --clean)
      CLEAN_MODE=true
      ;;
    --help|-h)
      echo ""
      echo "Usage: sudo ./setup.sh [OPTIONS]"
      echo ""
      echo "Options:"
      echo "  --clean   Remove runtime data (data/, logs/, media/, wa_session/)"
      echo "  --help    Show this help message"
      echo ""
      exit 0
      ;;
  esac
done

echo ""
echo -e "${BOLD}══════════════════════════════════════════════${NC}"
echo -e "${BOLD}  🌉 WhatsApp-Telegram Bridge Setup${NC}"
echo -e "${BOLD}══════════════════════════════════════════════${NC}"
echo ""

# ── Step 1: Check Node.js ────────────────────────────────────────────────────
info "[1/7] Checking Node.js..."
if ! command -v node &> /dev/null; then
  warn "Node.js not found. Installing Node.js 20 LTS..."
  if command -v curl &> /dev/null; then
    curl -fsSL https://deb.nodesource.com/setup_20.x | bash -
    apt install -y nodejs
  else
    fail "Node.js is not installed and curl is not available. Install Node.js 20 LTS manually: https://nodejs.org"
  fi
fi

NODE_VERSION=$(node -v | cut -d. -f1 | tr -d v)
if [ "$NODE_VERSION" -gt 22 ]; then
  warn "Node.js v$(node -v) detected. This project requires Node.js v18-v22."
  warn "Native modules (better-sqlite3, sharp) may NOT compile on Node 23+."
  warn "Recommended: install Node.js 20 LTS (nvm install 20 && nvm use 20)"
  echo ""
  read -p "  Continue anyway? [y/N] " -n 1 -r
  echo ""
  if [[ ! $REPLY =~ ^[Yy]$ ]]; then
    fail "Aborted. Install Node.js 20 LTS and re-run."
  fi
elif [ "$NODE_VERSION" -lt 18 ]; then
  fail "Node.js v18+ required (found v${NODE_VERSION}). Update: https://nodejs.org"
fi
ok "Node.js $(node -v) | npm $(npm -v)"

# ── Step 2: Install system dependencies (Chromium for Puppeteer) ─────────────
info "[2/7] Installing system dependencies (Chromium libs, build tools)..."
if command -v apt &> /dev/null; then
  apt update -y 2>/dev/null || true

  # Try libasound2 first, fall back to libasound2t64 (Ubuntu 24.04+)
  LIBASOUND="libasound2"
  if ! apt-cache show libasound2 &>/dev/null 2>&1; then
    LIBASOUND="libasound2t64"
  fi

  apt install -y \
    libatk1.0-0 \
    libatk-bridge2.0-0 \
    libcups2 \
    libdbus-1-3 \
    libdrm2 \
    libgbm1 \
    libgtk-3-0 \
    libnspr4 \
    libnss3 \
    libxcomposite1 \
    libxdamage1 \
    libxrandr2 \
    xdg-utils \
    fonts-liberation \
    ca-certificates \
    build-essential \
    python3 \
    $LIBASOUND \
    --no-install-recommends 2>/dev/null || warn "Some system packages could not be installed (non-fatal)"

  ok "System dependencies installed"
else
  warn "apt not found — skipping system dependency install (manual setup required)"
fi

# ── Step 3: Clean mode ──────────────────────────────────────────────────────
if [ "$CLEAN_MODE" = true ]; then
  warn "[3/7] Clean mode: removing runtime data..."
  rm -rf data logs media wa_session node_modules package-lock.json
  ok "Cleaned: data, logs, media, wa_session, node_modules"
else
  info "[3/7] Cleaning build artifacts..."
  rm -rf node_modules package-lock.json 2>/dev/null || true
  ok "Cleaned: node_modules, package-lock.json"
fi

# ── Step 4: Install Node.js dependencies ─────────────────────────────────────
info "[4/7] Installing Node.js dependencies (this may take 1-3 minutes)..."
if npm install 2>&1; then
  ok "Core dependencies installed"
else
  fail "npm install failed. Check the error above and try again."
fi

# ── Step 5: Fix sharp for current platform ───────────────────────────────────
info "[5/7] Installing sharp for current platform..."
npm install --os=linux --cpu=x64 sharp 2>/dev/null || warn "sharp platform install failed (non-fatal if already correct)"
ok "sharp configured"

# ── Step 6: Create directories ───────────────────────────────────────────────
info "[6/7] Creating runtime directories..."
mkdir -p data logs media/incoming media/outgoing media/temp wa_session
ok "Directories ready"

# ── Step 7: Configure .env ───────────────────────────────────────────────────
if [ ! -f .env ]; then
  RANDOM_KEY=$(node -e "console.log(require('crypto').randomBytes(24).toString('hex'))")

  if [ -f .env.example ]; then
    cp .env.example .env
    sed -i "s/change_this_to_a_random_32_char_string/$RANDOM_KEY/" .env
  else
    warn ".env.example not found — generating .env from scratch"
    cat > .env << ENVEOF
# ===== REQUIRED =====
TELEGRAM_BOT_TOKEN=your_bot_token_here
TELEGRAM_ADMIN_CHAT_ID=your_numeric_id_here

# ===== SECURITY =====
ADMIN_PASSWORD=your_strong_password_here
ENCRYPTION_KEY=$RANDOM_KEY

# ===== OPTIONAL =====
MEDIA_DIR=./media
DB_PATH=./data/bridge.db
LOG_DIR=./logs
MAX_MESSAGES_PER_MINUTE=300
MAX_MEDIA_SIZE_MB=500
WA_SESSION_DIR=./wa_session
DASHBOARD_PORT=3001
DASHBOARD_ENABLED=true
ENVEOF
  fi

  ok "Created .env with auto-generated encryption key"
  echo ""
  echo -e "${BOLD}══════════════════════════════════════════════${NC}"
  echo -e "${YELLOW}  ⚠  CONFIGURE YOUR .env FILE${NC}"
  echo -e "${BOLD}══════════════════════════════════════════════${NC}"
  echo ""
  echo "  Open .env in your editor and set:"
  echo ""
  echo "    TELEGRAM_BOT_TOKEN=your_bot_token"
  echo "    TELEGRAM_ADMIN_CHAT_ID=your_numeric_id"
  echo "    ADMIN_PASSWORD=a_strong_password"
  echo ""
  echo "  The ENCRYPTION_KEY was auto-generated ✅"
  echo ""
  echo -e "  ${BOLD}After editing .env:${NC}"
  echo "    node src/index.js          # Manual start"
  echo ""
  echo "  For 24/7 operation:"
  echo "    npm install -g pm2"
  echo "    pm2 start src/index.js --name wa-tg-bridge"
  echo "    pm2 save && pm2 startup"
  echo ""
else
  ok ".env already exists (preserved)"
  echo ""
  echo -e "${BOLD}══════════════════════════════════════════════${NC}"
  echo -e "${GREEN}  ✅ Setup complete!${NC}"
  echo -e "${BOLD}══════════════════════════════════════════════${NC}"
  echo ""
  echo "  Start:     node src/index.js"
  echo "  Dashboard: http://localhost:3001"
  echo ""
fi
