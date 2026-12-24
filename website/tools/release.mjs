// Reads the newest final release from GitHub into pages/release.json: version, date, and size and checksum of every file.
// Run it by hand after a release, then look at the change and check it in:
//   node website/tools/release.mjs
// The build never goes to the internet. It only reads that file.
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const site = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
// GitHub's own machines share an address, and without a token GitHub soon refuses them. It goes to api.github.com only.
const token = process.env.GH_TOKEN;
const get = async url => { const r = await fetch(url, { headers: { 'User-Agent': 'website-build', ...(token && new URL(url).host === 'api.github.com' ? { Authorization: `Bearer ${token}` } : {}) } }); if (!r.ok) throw new Error(`${r.status} from ${url}`); return r; };
const release = await (await get('https://api.github.com/repos/GigaionLLC/Airclone/releases/latest')).json();
const files = Object.fromEntries(release.assets.map(a => [a.name, { bytes: a.size, sha256: (a.digest ?? '').replace('sha256:', '') }]));

// The release has its own list of checksums. Both must say the same.
const own = release.assets.find(a => a.name === 'SHA256SUMS');
if (!own) throw new Error('the release has no SHA256SUMS');
for (const line of (await (await get(own.browser_download_url)).text()).trim().split('\n')) {
  const [sum, name] = line.trim().split(/\s+\*?/);
  if (files[name]?.sha256 !== sum) throw new Error(`${name}: SHA256SUMS and GitHub do not agree`);
}
delete files.SHA256SUMS;
const data = { version: release.tag_name.replace(/^v/, ''), date: release.published_at.slice(0, 10), files };
fs.writeFileSync(path.join(site, 'pages/release.json'), JSON.stringify(data, null, 1) + '\n');
console.log(`${data.version}, ${Object.keys(files).length} files, checksums agree with SHA256SUMS`);
