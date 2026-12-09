// Snapshot of the Forever Workshop CurseForge projects from public endpoints.
// Usage: node stats/cf-snapshot.mjs   (writes stats/out/*.json|csv, appends stats/cf-history.csv)
import { readFileSync, writeFileSync, appendFileSync, existsSync, mkdirSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";

const DIR = dirname(fileURLToPath(import.meta.url));
const OUT = join(DIR, "out");
const HIST = join(DIR, "cf-history.csv");
const API = "https://www.curseforge.com/api/v1/mods";
const UA = { "User-Agent": "Mozilla/5.0 (forever-workshop stats)" };
const STATUS = { 1: "Elbírálásra vár (új)", 6: "Elbírálásra vár (újraküldve)" };

const catalog = readFileSync(join(DIR, "cf-catalog.txt"), "utf8").split(/\r?\n/)
  .filter((l) => l && !l.startsWith("#")).map((l) => { const [id, name, st] = l.split("|"); return { id: Number(id), name, portal: Number(st) }; });

async function getJson(url) {
  for (let i = 0; i < 3; i++) {
    try {
      const r = await fetch(url, { headers: UA, signal: AbortSignal.timeout(20000) });
      if (r.status === 404) return { notFound: true };
      if (r.ok) return await r.json();
    } catch { /* retry */ }
    await new Promise((res) => setTimeout(res, 1500 * (i + 1)));
  }
  return { failed: true };
}

const strip = (h) => String(h ?? "").replace(/<[^>]*>/g, " ").replace(/&nbsp;/g, " ").replace(/&amp;/g, "&").replace(/&lt;/g, "<").replace(/&gt;/g, ">").replace(/&quot;/g, '"').replace(/&#39;/g, "'").replace(/\s+/g, " ").trim();

async function one(p) {
  // Unapproved projects answer "not found" on the public comments endpoint.
  const com = await getJson(`${API}/${p.id}/comments?index=0&pageSize=20`);
  if (com.notFound) return { ...p, public: false, downloads: 0, files: 0, comments: [] };
  const files = await getJson(`${API}/${p.id}/files?pageIndex=0&pageSize=50&sort=dateCreated&sortDescending=true`);
  const list = files.data || [];
  const downloads = list.reduce((s, f) => s + (Number(f.totalDownloads) || 0), 0);
  const latest = list[0];
  const comments = (com.data || []).map((c) => ({
    project: p.name, projectId: p.id,
    author: c.user?.username || c.user?.displayName || c.author?.username || c.author?.name || c.username || "?",
    date: c.dateCreated || c.datePosted || c.date || "",
    text: strip(c.content || c.text || c.body || c.message).slice(0, 400),
  }));
  return { ...p, public: true, failed: !!(files.failed || com.failed), downloads, files: list.length,
    latestFile: latest?.displayName || "", latestDate: latest?.dateCreated || "", comments, commentCount: com.pagination?.totalCount ?? comments.length };
}

async function pool(items, n, fn) {
  const out = []; let i = 0;
  await Promise.all(Array.from({ length: n }, async () => { while (i < items.length) { const k = i++; out[k] = await fn(items[k]); } }));
  return out;
}

const at = new Date().toISOString();
const rows = await pool(catalog, 6, one);

// history: at,id,downloads
if (!existsSync(HIST)) writeFileSync(HIST, "at,id,downloads\n");
appendFileSync(HIST, rows.filter((r) => r.public).map((r) => `${at},${r.id},${r.downloads}`).join("\n") + "\n");
const hist = readFileSync(HIST, "utf8").trim().split(/\r?\n/).slice(1).map((l) => { const [a, id, d] = l.split(","); return { at: a, id: Number(id), d: Number(d) }; });
const dayAgo = Date.parse(at) - 24 * 3600e3;
const baseline = (id) => { // the snapshot closest to 24 hours ago (or the oldest one)
  const hs = hist.filter((h) => h.id === id);
  if (!hs.length) return null;
  return hs.reduce((b, h) => (Math.abs(Date.parse(h.at) - dayAgo) < Math.abs(Date.parse(b.at) - dayAgo) ? h : b));
};

mkdirSync(OUT, { recursive: true });
const projects = rows.map((r) => {
  const b = r.public ? baseline(r.id) : null;
  return {
    id: r.id, name: r.name,
    status: r.public ? "Elfogadva" : (STATUS[r.portal] || "Elbírálásra vár"),
    approved: r.public ? 1 : 0,
    downloads: r.downloads,
    change24h: b ? r.downloads - b.d : 0,
    since: b ? b.at : at,
    comments: r.commentCount || 0,
    latestFile: r.latestFile || "",
    url: `https://www.curseforge.com/projects/${r.id}`,
  };
}).sort((a, b) => b.approved - a.approved || b.downloads - a.downloads || a.name.localeCompare(b.name));
writeFileSync(join(OUT, "projects.json"), JSON.stringify(projects, null, 1));

const comments = rows.flatMap((r) => r.comments || []).sort((a, b) => String(b.date).localeCompare(String(a.date)));
writeFileSync(join(OUT, "comments.json"), JSON.stringify(comments, null, 1));

// totals over time (approved projects only)
const byAt = new Map();
for (const h of hist) byAt.set(h.at, (byAt.get(h.at) || 0) + h.d);
const totals = [...byAt.entries()].sort((a, b) => a[0].localeCompare(b[0])).map(([a, d]) => ({ at: a, downloads: d }));
writeFileSync(join(OUT, "totals.json"), JSON.stringify(totals));

const pub = projects.filter((p) => p.approved);
console.log(JSON.stringify({ at, approved: pub.length, waiting: projects.length - pub.length, downloads: pub.reduce((s, p) => s + p.downloads, 0), comments: comments.length, failed: rows.filter((r) => r.failed).map((r) => r.name) }));
