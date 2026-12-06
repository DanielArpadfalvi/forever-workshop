// Prints today's Wanderlust adventures as a ready-to-post message (Discord / X).
// Usage: node scripts/daily-post.js [YYYY-MM-DD]
const W = require("../site/assets/wanderlust.js");
const day = process.argv[2] ? new Date(process.argv[2] + "T12:00:00") : new Date();
const list = W.pick(W.dateKey(day), 3);
const nice = day.toLocaleDateString("en-GB", { weekday: "long", day: "numeric", month: "long" });
console.log(`🧭 Wanderlust, ${nice}: today's small adventures in WoW: Forever\n` +
  list.map((a, i) => `${i + 1}. ${a.text}`).join("\n") +
  `\nSame three for everyone. Who finishes first? (Free addon: Wanderlust on CurseForge)`);
