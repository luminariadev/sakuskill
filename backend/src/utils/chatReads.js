const db = require('../config/database');

async function markThreadRead(userId, threadType, threadId) {
  if (!userId || !threadType || !threadId) return;
  await db.query(
    `INSERT INTO chat_read_states (user_id, thread_type, thread_id, last_read_at)
     VALUES ($1, $2, $3, NOW())
     ON CONFLICT (user_id, thread_type, thread_id)
     DO UPDATE SET last_read_at = NOW()`,
    [userId, threadType, threadId]
  );
}

module.exports = { markThreadRead };
