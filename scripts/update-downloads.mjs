// Turns the latest CurseForge snapshot (stats/out/projects.json, written by
// stats/cf-snapshot.mjs) into per-addon download counts for the website:
// scripts/cf-downloads.json = { asOf, counts: { <site slug>: downloads } }.
// An addon's count is its own project's downloads plus the downloads of every
// approved pack that contains it (each pack download installs the addon).
// Addons with no approved project or pack are left out, so the site shows "New".
import { readFileSync, writeFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";

const ROOT = join(dirname(fileURLToPath(import.meta.url)), "..");
const norm = (s) => String(s).toLowerCase().replace(/[^a-z0-9]/g, "");

const projects = JSON.parse(readFileSync(join(ROOT, "stats/out/projects.json"), "utf8"));
const packs = JSON.parse(readFileSync(join(ROOT, "scripts/packs.json"), "utf8")).packs;
const site = readFileSync(join(ROOT, "scripts/build-site.js"), "utf8");
const addons = [...site.matchAll(/"?slug"?: ?"([^"]+)", ?"?name"?: ?"([^"]+)"/g)]
  .map((m) => ({ slug: m[1], keys: [norm(m[1]), norm(m[2])] }));

// The site addon a project or folder name belongs to: the longest site name
// or slug that the given name starts with.
function slugFor(name) {
  const n = norm(name);
  let best = null, len = 0;
  for (const a of addons) for (const k of a.keys) {
    if (k && n.startsWith(k) && k.length > len) { best = a.slug; len = k.length; }
  }
  if (best) return best;
  // "Travel Postcards" style names: the site name appears later in the title.
  for (const a of addons) for (const k of a.keys) {
    if (k.length >= 6 && n.includes(k) && k.length > len) { best = a.slug; len = k.length; }
  }
  return best;
}

const counts = {};
const add = (slug, n) => { counts[slug] = (counts[slug] || 0) + n; };
const unmatched = [];
for (const p of projects.filter((x) => x.approved)) {
  const pack = packs.find((k) => p.name.startsWith(k.name));
  if (pack) {
    for (const folder of pack.addons) {
      const s = slugFor(folder);
      if (s) add(s, p.downloads); else unmatched.push(`${pack.name}/${folder}`);
    }
    continue;
  }
  const s = slugFor(p.name);
  if (s) add(s, p.downloads); else unmatched.push(p.name);
}

const asOf = new Date().toISOString().slice(0, 10);
writeFileSync(join(ROOT, "scripts/cf-downloads.json"), JSON.stringify({ asOf, counts }, null, 1) + "\n");
console.log(JSON.stringify({ asOf, addons: Object.keys(counts).length, total: Object.values(counts).reduce((a, b) => a + b, 0), unmatched }));
