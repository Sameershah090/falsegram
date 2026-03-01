const fs = require('fs');
const path = require('path');
const { validateConfig, config } = require('./config');
const { setupGlobalErrorHandlers } = require('./utils/errorHandler');
const logger = require('./utils/logger');

// ─── Validate configuration ────────────────────────────────────────────────────
try {
  validateConfig();
} catch (error) {
  console.error('❌ Configuration Error:', error.message);
  console.error('Please edit your .env file');
  process.exit(1);
}

setupGlobalErrorHandlers();

const telegramService = require('./services/telegram');
const whatsappService = require('./services/whatsapp');
const mediaHandler = require('./services/mediaHandler');
const schedulerService = require('./services/scheduler');
const dashboardService = require('./services/dashboard');
const incomingHandler = require('./handlers/incomingWhatsApp');
const outgoingHandler = require('./handlers/outgoingWhatsApp');
const telegramCommandsHandler = require('./handlers/telegramCommands');
const telegramReplyHandler = require('./handlers/telegramReply');
const callHandler = require('./handlers/callHandler');
const whatsappEventsHandler = require('./handlers/whatsappEvents');
const { getDatabase } = require('./database');
const { runMigrations } = require('./database/migrations');

// ─── Shutdown guard ─────────────────────────────────────────────────────────────
let shutdownInProgress = false;

// ─── Preflight: ensure runtime directories and clean stale artifacts ────────────
function preflightCleanup() {
  const dirs = [
    path.resolve(config.paths.media, 'incoming'),
    path.resolve(config.paths.media, 'outgoing'),
    path.resolve(config.paths.media, 'temp'),
    path.resolve(config.paths.logs),
    path.dirname(path.resolve(config.paths.db)),
    path.resolve(config.paths.waSession),
  ];

  for (const dir of dirs) {
    if (!fs.existsSync(dir)) {
      fs.mkdirSync(dir, { recursive: true });
    }
  }

  // Clear temp media from a previous run
  const tempDir = path.resolve(config.paths.media, 'temp');
  try {
    const tempFiles = fs.readdirSync(tempDir);
    for (const file of tempFiles) {
      fs.unlinkSync(path.join(tempDir, file));
    }
    if (tempFiles.length > 0) {
      logger.info('Cleaned ' + tempFiles.length + ' stale temp file(s)');
    }
  } catch (err) {
    // Non-critical — directory may not exist yet
  }

  // Clean stale Puppeteer / Chrome lockfiles from wa_session
  whatsappService.cleanStaleLocks();
}

// ─── Main ───────────────────────────────────────────────────────────────────────
async function main() {
  logger.info('============================================');
  logger.info('  WhatsApp-Telegram Bridge v2.0 Starting...');
  logger.info('============================================');

  // Step 0: Preflight cleanup
  preflightCleanup();

  // Step 1: Database + Migrations
  logger.info('Initializing database...');
  getDatabase();
  runMigrations();

  // Step 2: Telegram bot
  logger.info('Initializing Telegram bot...');
  await telegramService.initialize();

  // Step 3: Telegram handlers
  setupTelegramHandlers();

  // Step 4: WhatsApp handlers
  setupWhatsAppHandlers();

  // Step 5: WhatsApp connection
  if (whatsappService.hasSession()) {
    logger.info('Existing WhatsApp session found. Auto-connecting...');
    await whatsappService.initialize();
  } else {
    logger.info('No WhatsApp session found. Use /login in Telegram to connect.');
    await telegramService.sendToAdmin(
      '🤖 <b>Bridge is online!</b>\n\nNo WhatsApp session found.\nUse /login to scan a QR code and connect.'
    );
  }

  // Step 6: Start scheduler
  schedulerService.start(
    async (waId, message) => await whatsappService.sendMessage(waId, message),
    async (text) => await telegramService.sendToAdmin(text)
  );

  // Step 7: Start dashboard / health check
  dashboardService.registerStatus('whatsapp', () => whatsappService.isReady ? 'connected' : 'disconnected');
  dashboardService.registerStatus('whatsapp_auth', () => whatsappService.isAuthenticated ? 'authenticated' : 'not authenticated');
  dashboardService.registerStatus('telegram', () => telegramService.isReady ? 'ready' : 'not ready');
  dashboardService.registerStatus('forum_group', () => telegramService.forumGroupId ? 'configured' : 'not set');
  dashboardService.start();

  // Step 8: Periodic tasks — media purge every 24h
  setInterval(() => {
    try { mediaHandler.cleanupOldFiles(7); } catch (e) { }
  }, 24 * 60 * 60 * 1000);

  logger.info('✅ Bridge is running!');
  logger.info('Dashboard: http://localhost:' + (process.env.DASHBOARD_PORT || 3001));
}

// ─── Telegram handler wiring ────────────────────────────────────────────────────
function setupTelegramHandlers() {
  const bot = telegramService.getBot();

  bot.on('message', async (msg) => {
    try {
      if (!msg.from || msg.from.id.toString() !== config.telegram.adminChatId) return;
      const text = msg.text || '';

      if (text.startsWith('/')) {
        await telegramCommandsHandler.handleCommand(msg);
        return;
      }

      // Handle replies in forum group — send typing indicator to WA
      if (telegramService.forumGroupId &&
        msg.chat.id.toString() === telegramService.forumGroupId.toString() &&
        msg.message_thread_id) {

        const { Contact } = require('./database');
        const contact = Contact.findByTopicId(msg.message_thread_id);
        if (contact && contact.wa_id) {
          whatsappService.sendTyping(contact.wa_id).catch(() => { });
        }

        await telegramReplyHandler.handleReply(msg);

        if (contact && contact.wa_id) {
          whatsappService.clearTyping(contact.wa_id).catch(() => { });
        }
      }
    } catch (error) {
      logger.error('Error in Telegram handler:', error);
    }
  });

  bot.on('callback_query', async (query) => {
    try {
      if (!query.from || query.from.id.toString() !== config.telegram.adminChatId) {
        await bot.answerCallbackQuery(query.id, { text: '⛔ Unauthorized', show_alert: true });
        return;
      }
      await bot.answerCallbackQuery(query.id);

      const action = query.data;
      if (!action || !action.startsWith('cmd_')) return;
      const command = '/' + action.replace('cmd_', '');

      const needsArgs = ['/search', '/send', '/alias', '/mute', '/unmute', '/schedule', '/find', '/unarchive', '/cancelschedule'];
      if (needsArgs.includes(command)) {
        const usageHints = {
          '/search': '🔍 Type: <code>/search &lt;name or number&gt;</code>',
          '/send': '📤 Type: <code>/send &lt;phone&gt; &lt;message&gt;</code>',
          '/alias': '🏷 Type: <code>/alias &lt;phone&gt; &lt;nickname&gt;</code>',
          '/mute': '🔇 Type: <code>/mute &lt;phone&gt;</code>',
          '/unmute': '🔊 Type: <code>/unmute &lt;phone&gt;</code>',
          '/schedule': '⏰ Type: <code>/schedule &lt;phone&gt; &lt;time&gt; &lt;message&gt;</code>',
          '/find': '📨 Type: <code>/find &lt;keyword&gt;</code>',
          '/unarchive': '📤 Type: <code>/unarchive &lt;phone&gt;</code>',
          '/cancelschedule': '❌ Type: <code>/cancelschedule &lt;id&gt;</code>',
        };
        await bot.sendMessage(query.message.chat.id, usageHints[command] || 'Type the command with arguments.',
          { parse_mode: 'HTML', message_thread_id: query.message.message_thread_id });
        return;
      }

      const fakeMsg = { ...query.message, from: query.from, text: command, message_thread_id: query.message.message_thread_id };
      await telegramCommandsHandler.handleCommand(fakeMsg);
    } catch (error) {
      logger.error('Error in callback_query handler:', error);
    }
  });

  // Handle Telegram reactions → forward to WhatsApp
  bot.on('message_reaction', async (reaction) => {
    try {
      // Only process reactions from admin
      if (!reaction.user || reaction.user.id.toString() !== config.telegram.adminChatId) return;
      if (!whatsappService.isReady) return;

      const chatId = reaction.chat.id.toString();
      const messageId = reaction.message_id;

      // Find the corresponding WhatsApp message
      const { MessageMap } = require('./database');
      const mapped = MessageMap.findByTelegramMessageId(messageId, chatId);
      if (!mapped || !mapped.wa_message_id) return;

      // Get the new reaction emoji (empty array = reaction removed)
      const newReactions = reaction.new_reaction || [];
      const emoji = newReactions.length > 0 ? newReactions[0].emoji : null;

      try {
        // Fetch the WA message and react to it
        const waMsg = await whatsappService.getClient().getMessageById(mapped.wa_message_id);
        if (waMsg) {
          await waMsg.react(emoji || ''); // empty string removes reaction
          logger.info('Forwarded reaction ' + (emoji || '(removed)') + ' to WA message: ' + mapped.wa_message_id);
        }
      } catch (e) {
        logger.debug('Could not send reaction to WA:', e.message);
      }
    } catch (error) {
      logger.error('Error forwarding Telegram reaction:', error);
    }
  });

  logger.info('Telegram handlers configured');
}

// ─── WhatsApp handler wiring ────────────────────────────────────────────────────
function setupWhatsAppHandlers() {
  whatsappService.on('message', async (msg) => {
    await incomingHandler.handleMessage(msg);
  });

  whatsappService.on('message_create', async (msg) => {
    await outgoingHandler.handleMessage(msg);
  });

  whatsappService.on('call', async (call) => {
    await callHandler.handleCall(call);
  });

  whatsappService.on('message_ack', async (msg, ack) => {
    await whatsappEventsHandler.handleMessageAck(msg, ack);
  });

  whatsappService.on('message_reaction', async (reaction) => {
    await whatsappEventsHandler.handleMessageReaction(reaction);
  });

  whatsappService.on('message_revoke_everyone', async (after, before) => {
    await whatsappEventsHandler.handleMessageRevoke(after, before);
  });

  whatsappService.on('message_edit', async (msg, newBody, oldBody) => {
    await whatsappEventsHandler.handleMessageEdit(msg, newBody, oldBody);
  });

  whatsappService.on('group_join', async (notification) => {
    await whatsappEventsHandler.handleGroupJoin(notification);
  });

  whatsappService.on('group_leave', async (notification) => {
    await whatsappEventsHandler.handleGroupLeave(notification);
  });

  whatsappService.on('group_update', async (notification) => {
    await whatsappEventsHandler.handleGroupUpdate(notification);
  });

  logger.info('WhatsApp handlers configured');
}

// ─── Graceful shutdown ──────────────────────────────────────────────────────────
async function shutdown(signal) {
  if (shutdownInProgress) return;
  shutdownInProgress = true;

  logger.info(signal + ' received. Shutting down gracefully...');

  // Force-exit after 15 seconds if shutdown hangs
  const forceExitTimer = setTimeout(() => {
    logger.error('Shutdown timed out after 15s — forcing exit');
    process.exit(1);
  }, 15000);
  forceExitTimer.unref();

  // Stop scheduler
  schedulerService.stop();

  // Stop dashboard
  dashboardService.stop();

  // Destroy WhatsApp client
  try {
    if (whatsappService.getClient()) {
      await whatsappService.getClient().destroy();
    }
  } catch (e) {
    logger.warn('WhatsApp client destroy error (non-critical):', e.message);
  }

  // Clean stale session locks to prevent conflicts on next startup
  try {
    whatsappService.cleanStaleLocks();
    logger.info('Cleaned session locks');
  } catch (e) { }

  // Close database
  try {
    const { closeDatabase } = require('./database');
    closeDatabase();
  } catch (e) { }

  // Stop Telegram polling
  try {
    if (telegramService.getBot()) {
      await telegramService.getBot().stopPolling();
    }
  } catch (e) { }

  // Clean temp media
  try {
    const tempDir = path.resolve(config.paths.media, 'temp');
    if (fs.existsSync(tempDir)) {
      for (const file of fs.readdirSync(tempDir)) {
        fs.unlinkSync(path.join(tempDir, file));
      }
    }
  } catch (e) { }

  logger.info('Shutdown complete');
  clearTimeout(forceExitTimer);
  process.exit(0);
}

process.on('SIGTERM', () => shutdown('SIGTERM'));
process.on('SIGINT', () => shutdown('SIGINT'));

// ─── Start with crash recovery ──────────────────────────────────────────────────
main().catch((error) => {
  logger.error('Fatal error during startup:', error);

  // Crash recovery: clean artifacts that could block the next startup
  try {
    whatsappService.cleanStaleLocks();
    logger.info('Crash recovery: cleaned stale session locks');
  } catch (e) { }

  try {
    const tempDir = path.resolve(config.paths.media, 'temp');
    if (fs.existsSync(tempDir)) {
      for (const file of fs.readdirSync(tempDir)) {
        fs.unlinkSync(path.join(tempDir, file));
      }
    }
  } catch (e) { }

  process.exit(1);
});
