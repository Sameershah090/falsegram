# 🌉 WhatsApp-Telegram Bridge

A **bidirectional bridge** that mirrors your WhatsApp messages, media, and calls into a Telegram group with organized forum topics — one thread per contact, one unified call log. Reply directly from Telegram to send messages back to WhatsApp.

---

## ✨ Features

| Category | Details |
|----------|---------|
| **Message Bridging** | Incoming + outgoing messages, media (photos, videos, audio, voice, docs, stickers, GIFs, locations, contacts), quoted-message threading, edit/delete sync, delivery receipts (✅ 👀 🔊), reaction sync |
| **Call Logging** | All calls → single "📞 Call Logs" topic (voice/video, direction, name, timestamp) |
| **Contacts** | Auto-generates forum topics, aliases, mute/unmute, archive inactive, group events (join/leave/rename), search |
| **Session** | On-demand QR via `/login`, clean `/logout`, auto-reconnect with exponential backoff |
| **Scheduled Messages** | `/schedule`, `/scheduled`, `/cancelschedule` — background scheduler every 30s |
| **Broadcast** | `/broadcast confirm <msg>` — sends to all active contacts with safety confirmation |
| **Search** | `/find <keyword>` — searches encrypted message history |
| **Backup / Restore** | `/backup` exports DB to Telegram, `/restore` by replying to a `.db` file |
| **Stories** | `/stories` — view recent WhatsApp statuses |
| **Typing** | Typing in a Telegram topic sends typing indicator to WhatsApp |
| **Dashboard** | Web UI at `http://localhost:3001` — health, metrics (Prometheus-compatible), live stats |
| **Security** | Admin-only, AES-256-GCM encryption, log redaction, input validation, rate limiting |
| **Crash Recovery** | Auto-cleans stale session locks and temp files on startup and shutdown, preventing conflicts |

---

## 📋 Prerequisites

| Requirement | Details |
|-------------|---------|
| **Node.js** | **v18 – v22** (v20 LTS recommended). ⚠️ Node v23+ is NOT supported (native modules won't compile) |
| **Telegram Bot** | Create via [@BotFather](https://t.me/BotFather) |
| **Telegram User ID** | Get from [@userinfobot](https://t.me/userinfobot) |
| **Telegram Group** | With **Topics/Forum Mode** enabled |

---

## 🚀 Setup — Linux (Ubuntu / Debian)

### Option A: Automated Setup (Recommended)

The setup script handles **everything** — system deps, Node.js, Chromium libs, `sharp`, directory creation, and `.env` generation:

```bash
# 1. Clone / upload the project to your server
cd ~/wa-tg-bridge

# 2. Run the setup script (requires sudo for system packages)
chmod +x setup.sh
sudo ./setup.sh

# 3. Edit .env with your Telegram credentials
nano .env

# 4. Start
node src/index.js
```

The script will:
- ✅ Check/install Node.js 20 LTS
- ✅ Warn if you're on Node v23+ (incompatible)
- ✅ Install Chromium shared libraries (handles `libasound2` vs `libasound2t64`)
- ✅ Install build tools for native modules (`better-sqlite3`, `sharp`)
- ✅ Install npm dependencies + fix `sharp` platform binaries
- ✅ Create runtime directories
- ✅ Generate `.env` with a random encryption key

> Use `sudo ./setup.sh --clean` to wipe runtime data (database, session, media) for a fresh start.

### Option B: Manual Setup

```bash
# Install Node.js 20 LTS
curl -fsSL https://deb.nodesource.com/setup_20.x | sudo bash -
sudo apt install -y nodejs

# Install Chromium dependencies + build tools
# Note: use libasound2t64 instead of libasound2 on Ubuntu 24.04+
sudo apt install -y \
  libatk1.0-0 libatk-bridge2.0-0 libcups2 libdbus-1-3 \
  libdrm2 libgbm1 libgtk-3-0 libnspr4 libnss3 \
  libxcomposite1 libxdamage1 libxrandr2 xdg-utils \
  fonts-liberation libasound2 ca-certificates \
  build-essential python3 --no-install-recommends

# Install dependencies
npm install

# Fix sharp for Linux
npm install --os=linux --cpu=x64 sharp

# Create runtime directories
mkdir -p data logs media/incoming media/outgoing media/temp wa_session

# Create .env from template
cp .env.example .env
nano .env   # Set TELEGRAM_BOT_TOKEN, TELEGRAM_ADMIN_CHAT_ID, ADMIN_PASSWORD

# Start
node src/index.js
```

### Running 24/7 with pm2

```bash
sudo npm install -g pm2
pm2 start src/index.js --name wa-tg-bridge
pm2 save && pm2 startup
# pm2 will print a command — copy and run it with sudo
```

| pm2 Command | Description |
|-------------|-------------|
| `pm2 status` | Check process status |
| `pm2 logs wa-tg-bridge` | View live logs |
| `pm2 restart wa-tg-bridge` | Restart |
| `pm2 stop wa-tg-bridge` | Stop |
| `pm2 monit` | Live monitoring dashboard |

---

## 🚀 Setup — Windows

### Option A: PowerShell Script

```powershell
# Open PowerShell in the project directory, then:
powershell -ExecutionPolicy Bypass -File setup.ps1

# Edit .env with your credentials
notepad .env

# Start
node src/index.js
```

### Option B: Manual Setup

```powershell
# Verify Node.js 18-22 (v20 recommended)
node -v

# Install dependencies
npm install

# Create .env
copy .env.example .env
notepad .env

# Start
node src/index.js
```

---

## 🔧 First-Time Configuration

After starting the bridge for the first time:

1. Open your Telegram bot → Send `/start`
2. Create a Telegram **Group** → Enable **Topics** → Add the bot as **Admin**
3. In the group, send `/setgroup`
4. Send `/login` → Scan the QR code with WhatsApp (Settings → Linked Devices)

---

## 📦 Building a Standalone Binary

Package the bridge as a single executable using [pkg](https://github.com/vercel/pkg):

```bash
npm install -g pkg
npm run build
# Output: dist/wa-tg-bridge-linux, dist/wa-tg-bridge-win.exe
```

> **Note:** The binary still requires Chromium to be installed on the target system. Ship `.env.example` alongside the binary.

---

## 🐳 Docker

```bash
docker compose up -d        # Build and run
docker compose logs -f      # View logs
docker compose down         # Stop
```

---

## 📖 Commands Reference

| Command | Description |
|---------|-------------|
| `/start` | Welcome + button keyboard |
| `/help` | All commands + buttons |
| `/login` | Connect WhatsApp (QR code) |
| `/logout` | Disconnect + clear session |
| `/restart` | Restart WhatsApp client |
| `/status` | Full status overview |
| `/setgroup` | Link forum group |
| `/send <phone> <msg>` | Send to a phone number |
| `/broadcast confirm <msg>` | Send to all contacts |
| `/schedule <phone> <time> <msg>` | Schedule a message (e.g. `30m`, `2h`) |
| `/scheduled` | View pending scheduled |
| `/cancelschedule <id>` | Cancel a scheduled message |
| `/find <keyword>` | Search message history |
| `/contacts` | List active contacts |
| `/search <query>` | Search contacts |
| `/alias <phone> <name>` | Set contact nickname |
| `/mute <phone>` | Mute (stop forwarding) |
| `/unmute <phone>` | Unmute contact |
| `/muted` | List muted contacts |
| `/calls` | Recent call log |
| `/stories` | View WhatsApp statuses |
| `/archive` | Show/archive inactive contacts |
| `/unarchive <phone>` | Unarchive a contact |
| `/backup` | Export database file |
| `/restore` | Restore DB (reply to .db file) |
| `/cleanup` | Delete old media files |

---

## 📊 Monitoring

| Endpoint | Format | Description |
|----------|--------|-------------|
| `http://localhost:3001/` | HTML | Live dashboard |
| `http://localhost:3001/health` | JSON | Health check |
| `http://localhost:3001/metrics` | JSON | Detailed metrics |
| `http://localhost:3001/metrics?format=prometheus` | Text | Prometheus scrape target |

---

## 📁 Project Structure

```
wa-tg-bridge/
├── src/
│   ├── index.js                 # Entry point (preflight cleanup + crash recovery)
│   ├── config/index.js          # Config validation
│   ├── database/
│   │   ├── connection.js        # SQLite (WAL mode)
│   │   ├── migrations.js        # Auto-versioned schema migrations
│   │   └── models/              # Contact, MessageMap, CallRecord, ScheduledMessage, ReactionMap
│   ├── handlers/
│   │   ├── callHandler.js       # Unified call log topic
│   │   ├── incomingWhatsApp.js  # WA → TG (with encryption)
│   │   ├── outgoingWhatsApp.js  # Phone → TG mirror
│   │   ├── telegramCommands.js  # 26 bot commands + inline keyboard
│   │   ├── telegramReply.js     # TG → WA reply + typing
│   │   └── whatsappEvents.js    # Receipts, reactions, edits, groups
│   ├── middleware/security.js   # Auth + input validation
│   ├── services/
│   │   ├── dashboard.js         # Web dashboard + Prometheus metrics
│   │   ├── encryption.js        # AES-256-GCM
│   │   ├── mediaHandler.js      # Save / convert / cleanup media
│   │   ├── messageMapper.js     # Contact ↔ topic management
│   │   ├── scheduler.js         # Background scheduled message sender
│   │   ├── telegram.js          # Telegram bot service
│   │   └── whatsapp.js          # WA client + auto-reconnect + lock cleanup
│   └── utils/                   # Logger, rate limiter, sanitizer, error handler
├── tests/test.js                # 11 automated tests
├── .env.example                 # Configuration template
├── package.json                 # Dependencies + build scripts
├── Dockerfile                   # Container with Chromium
├── docker-compose.yml           # Orchestration with persistent volumes
├── setup.sh                     # Linux setup (installs everything)
└── setup.ps1                    # Windows setup (PowerShell)
```

---

## 🛠️ Troubleshooting

| Problem | Solution |
|---------|----------|
| QR not appearing | Run `/login` (QR is only shown on demand) |
| Messages not forwarding | Check `/setgroup` was run and bot is group admin |
| `better-sqlite3` build error | You need Node.js v18-v22 (not v23+). Use `nvm install 20` |
| `sharp` module error | Run `npm install --os=linux --cpu=x64 sharp` |
| `libatk-1.0.so.0` missing | Run `sudo apt install libatk1.0-0 libatk-bridge2.0-0 libgtk-3-0 libnss3 libgbm1` |
| `libasound2` not found | Use `libasound2t64` on Ubuntu 24.04+ |
| Session conflict after Ctrl+C | Auto-cleaned on next startup. If stuck: `/logout` → `/login` |
| "Disconnected" error | Auto-reconnect runs. Or use `/login` |
| Port 3001 in use | Change `DASHBOARD_PORT` in `.env` |
| Out of memory (1GB VPS) | Add swap: `sudo fallocate -l 2G /swapfile && sudo chmod 600 /swapfile && sudo mkswap /swapfile && sudo swapon /swapfile` |

---

## 🔒 Security Checklist

- [ ] `TELEGRAM_BOT_TOKEN` never committed (`.env` is in `.gitignore`)
- [ ] `ADMIN_PASSWORD` changed from default
- [ ] `ENCRYPTION_KEY` is a random 32+ character string
- [ ] Bot is admin only in your private group
- [ ] Dashboard port not exposed publicly (or behind reverse proxy with HTTPS)

---

## 📄 License

MIT
