// Makes one small page per video in v/, so that a shared link shows the video's picture and
// title in chat apps (Discord, WhatsApp, ...). Those apps read the page without running any
// code, which is why each video needs a real page of its own. A person who opens the page is
// sent straight to the video in YemVideo.
//
// Run by .github/workflows/previews.yml. It only reads public data with the publishable key.
import { readFileSync, writeFileSync, mkdirSync, readdirSync, unlinkSync, existsSync } from 'node:fs';

const SITE = 'https://10mohamednasser10.github.io/YemVideo/';
const index = readFileSync('index.html', 'utf8');
const settings = /var YEM_SUPABASE = \{ url: '([^']+)', key: '([^']+)' \}/.exec(index);
const API = process.env.YV_API || (settings && settings[1]);
const KEY = settings && settings[2];
const samplesOnly = process.argv.includes('--samples-only');

const esc = text => String(text).replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;').replace(/"/g, '&quot;');
const unesc = text => text.replace(/&lt;/g, '<').replace(/&gt;/g, '>').replace(/&quot;/g, '"').replace(/&#39;/g, "'").replace(/&amp;/g, '&');

function page(slug, title, channel, picture, big) {
  const address = SITE + 'v/' + slug;
  const lines = [
    '<!DOCTYPE html>', '<html lang="en">', '<head>', '<meta charset="utf-8">',
    '<title>' + esc(title) + ' - YemVideo</title>',
    '<meta property="og:site_name" content="YemVideo">',
    '<meta property="og:type" content="website">',
    '<meta property="og:title" content="' + esc(title) + '">',
    '<meta property="og:description" content="' + esc(channel && channel !== 'YemVideo' ? channel + ' on YemVideo' : 'Watch on YemVideo') + '">',
    '<meta property="og:url" content="' + esc(address) + '">',
    '<meta property="og:image" content="' + esc(picture) + '">',
    '<meta name="twitter:card" content="' + (big ? 'summary_large_image' : 'summary') + '">',
    '<meta name="twitter:title" content="' + esc(title) + '">',
    '<meta name="twitter:image" content="' + esc(picture) + '">',
    '<meta name="theme-color" content="#ff0000">',
    '<meta http-equiv="refresh" content="0; url=../#v=' + slug + '">',
    '<script>location.replace("../#v=' + slug + '");</script>',
    '</head>', '<body style="background:#0f0f0f;color:#fff;font-family:sans-serif">',
    '<p><a style="color:#fff" href="../#v=' + slug + '">' + esc(title) + ' - watch on YemVideo</a></p>',
    '</body>', '</html>', ''
  ];
  return lines.join('\n');
}

const pages = {};

// The videos built into the app.
const card = /<div class="video-card" data-video="media\/v(\d+)\.mp4"[\s\S]*?<img class="thumbnail" src="([^"]+)"[\s\S]*?<div class="video-title">([\s\S]*?)<\/div>\s*<div class="channel-name">([\s\S]*?)<\/div>/g;
let found;
while ((found = card.exec(index))) {
  pages['s' + found[1]] = page('s' + found[1], unesc(found[3].trim()), unesc(found[4].trim()), unesc(found[2]), true);
}

// The videos people posted.
if (!samplesOnly) {
  const get = async path => {
    const answer = await fetch(API + path, { headers: { apikey: KEY } });
    if (!answer.ok) throw new Error(path.split('?')[0] + ' answered ' + answer.status);
    return answer.json();
  };
  const posts = await get('/rest/v1/yv_posts?select=owner,local_id,title,picture_url&kind=eq.video&order=created_at.desc&limit=1000');
  const owners = [...new Set(posts.map(post => post.owner))];
  const names = {};
  for (let at = 0; at < owners.length; at += 50) {
    const rows = await get('/rest/v1/yv_channels?select=id,name&id=in.(' + owners.slice(at, at + 50).join(',') + ')');
    rows.forEach(row => { names[row.id] = row.name; });
  }
  posts.forEach(post => {
    const slug = post.owner + '_' + post.local_id;
    if (!/^[A-Za-z0-9_-]+$/.test(slug)) return;
    const picture = /^https:\/\//.test(post.picture_url || '') ? post.picture_url : '';
    pages[slug] = page(slug, post.title || 'Video', names[post.owner] || '', picture || SITE + 'icons/icon-512.png', !!picture);
  });
}

mkdirSync('v', { recursive: true });
let written = 0, removed = 0;
for (const slug of Object.keys(pages)) {
  const file = 'v/' + slug + '.html';
  if (existsSync(file) && readFileSync(file, 'utf8') === pages[slug]) continue;
  writeFileSync(file, pages[slug]);
  written++;
}
// A deleted video loses its page (only when the full list was read).
if (!samplesOnly) for (const file of readdirSync('v')) {
  if (file.endsWith('.html') && !pages[file.slice(0, -5)]) { unlinkSync('v/' + file); removed++; }
}
console.log(Object.keys(pages).length + ' videos, ' + written + ' pages written, ' + removed + ' removed');
