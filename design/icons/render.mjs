// Renders the Still Mono icon pack: white tile, near-black glyph (matching the reference
// home screens). Outputs:
//   out/png/<Name>.png                                   512px, for Shortcuts "Add to Home Screen"
//   out/SnowBoard/Still Mono.theme/IconBundles/<id>-large.png   for SnowBoard / Anemone (jailbreak)
//   out/preview.png                                      contact sheet
//   ../../Apps/<App>/Assets.xcassets/AppIcon.appiconset  1024px app icons for the Still apps
//
// Glyphs: Lucide (ISC) for system apps, Simple Icons (CC0) for brands, hand-drawn marks for
// the Still apps plus OpenAI/Slack (no longer in Simple Icons).
import fs from "node:fs";
import path from "node:path";
import { createRequire } from "node:module";
import { Resvg } from "@resvg/resvg-js";

const require = createRequire(import.meta.url);
const here = path.dirname(new URL(import.meta.url).pathname.replace(/^\/([A-Za-z]:)/, "$1"));
const lucideDir = path.join(here, "node_modules", "lucide-static", "icons");
const simpleDir = path.join(here, "node_modules", "simple-icons", "icons");
const out = path.join(here, "out");
const repo = path.resolve(here, "..", "..");

const INK = "#0A0A0A";
const TILE = "#FFFFFF";

// [label, bundle id, source]
// source: "l:<lucide name>" | "s:<simple-icons slug>" | "c:<custom key>"
const ICONS = [
  // Still suite
  ["Still", "xyz.briyan.still", "c:still"],
  ["Edition", "xyz.briyan.edition", "l:newspaper"],
  ["Murmur", "xyz.briyan.murmur", "l:audio-lines"],
  ["Relay", "xyz.briyan.relay", "c:relay"],
  ["Ask", "xyz.briyan.ask", "c:ask"],
  ["Pane", "xyz.briyan.pane", "c:pane"],
  // System
  ["Phone", "com.apple.mobilephone", "l:phone"],
  ["Messages", "com.apple.MobileSMS", "l:message-circle"],
  ["Safari", "com.apple.mobilesafari", "l:compass"],
  ["Camera", "com.apple.camera", "l:camera"],
  ["Photos", "com.apple.mobileslideshow", "l:image"],
  ["Settings", "com.apple.Preferences", "l:settings"],
  ["Clock", "com.apple.mobiletimer", "l:clock"],
  ["Calendar", "com.apple.mobilecal", "l:calendar"],
  ["Notes", "com.apple.mobilenotes", "l:notebook-pen"],
  ["Reminders", "com.apple.reminders", "l:list-checks"],
  ["Maps", "com.apple.Maps", "l:navigation-2"],
  ["Weather", "com.apple.weather", "l:cloud-sun"],
  ["Mail", "com.apple.mobilemail", "l:mail"],
  ["Music", "com.apple.Music", "l:music"],
  ["App Store", "com.apple.AppStore", "l:app-window"],
  ["Files", "com.apple.DocumentsApp", "l:folder"],
  ["Calculator", "com.apple.calculator", "l:calculator"],
  ["Wallet", "com.apple.Passbook", "l:wallet"],
  ["Health", "com.apple.Health", "l:heart"],
  ["Fitness", "com.apple.Fitness", "l:activity"],
  ["Contacts", "com.apple.MobileAddressBook", "l:book-user"],
  ["FaceTime", "com.apple.facetime", "l:video"],
  ["Shortcuts", "com.apple.shortcuts", "l:layers"],
  ["Voice Memos", "com.apple.VoiceMemos", "l:mic"],
  ["Find My", "com.apple.findmy", "l:locate"],
  ["Podcasts", "com.apple.podcasts", "l:podcast"],
  ["Books", "com.apple.iBooks", "l:book-open"],
  ["Translate", "com.apple.Translate", "l:languages"],
  ["Measure", "com.apple.measure", "l:ruler"],
  ["Watch", "com.apple.Bridge", "l:watch"],
  ["Tips", "com.apple.tips", "l:lightbulb"],
  ["Home", "com.apple.Home", "l:house"],
  ["Stocks", "com.apple.stocks", "l:trending-up"],
  ["TV", "com.apple.tv", "l:tv"],
  ["Magnifier", "com.apple.Magnifier", "l:search"],
  ["iTunes Store", "com.apple.MobileStore", "l:star"],
  ["Compass", "com.apple.compass", "l:navigation"],
  // Third-party
  ["WhatsApp", "net.whatsapp.WhatsApp", "s:whatsapp"],
  ["Spotify", "com.spotify.client", "s:spotify"],
  ["Gmail", "com.google.Gmail", "s:gmail"],
  ["Google Calendar", "com.google.calendar", "s:googlecalendar"],
  ["Google Drive", "com.google.Drive", "s:googledrive"],
  ["Google Maps", "com.google.Maps", "s:googlemaps"],
  ["YouTube", "com.google.ios.youtube", "s:youtube"],
  ["GitHub", "com.github.stormbreaker.prod", "s:github"],
  ["Discord", "com.hammerandchisel.discord", "s:discord"],
  ["Notion", "notion.id", "s:notion"],
  ["Obsidian", "md.obsidian", "s:obsidian"],
  ["Telegram", "ph.telegra.Telegraph", "s:telegram"],
  ["Zoom", "us.zoom.videomeetings", "s:zoom"],
  ["ChatGPT", "com.openai.chat", "c:openai"],
  ["Slack", "com.tinyspeck.chatlyio", "c:slack"],
];

// Custom marks, 24-unit canvas. "stroke" ones get the Lucide stroke treatment.
const CUSTOM = {
  // Sun resting on a horizon: stillness.
  still: { stroke: true, body: `<circle cx="12" cy="10" r="4" fill="${INK}" stroke="none"/><path d="M3 16.5h18"/><path d="M7 20.5h10"/>` },
  // Speech bubble with a hash: chat channels.
  relay: { stroke: true, body: `<path d="M21 12a8.5 8.5 0 0 1-12.4 7.6L3 21l1.5-5A8.5 8.5 0 1 1 21 12z"/><path d="M10 8.5 9 15.5"/><path d="M14.5 8.5l-1 7"/><path d="M7.5 10.5h8.5"/><path d="M7 13.5h8.5"/>` },
  // Four-point spark: ask anything.
  ask: { stroke: true, body: `<path d="M12 2.5c.8 5 2.5 6.7 7.5 7.5-5 .8-6.7 2.5-7.5 7.5-.8-5-2.5-6.7-7.5-7.5 5-.8 6.7-2.5 7.5-7.5z"/><path d="M19 17.5v4"/><path d="M17 19.5h4"/>` },
  // One window, one page: a browser frame with a single tab bar.
  pane: { stroke: true, body: `<rect x="3" y="4" width="18" height="16" rx="3"/><path d="M3 9h18"/><circle cx="6.5" cy="6.5" r="0.9" fill="${INK}" stroke="none"/><path d="M8 14h8"/>` },
  // Six interlocking loops, read as the OpenAI knot at icon size.
  openai: { stroke: true, body: [0, 60, 120, 180, 240, 300].map(a =>
      `<path d="M9.4 9.6V5.8a3.3 3.3 0 0 1 6.2-1.6l1.2 2.1" transform="rotate(${a} 12 12)"/>`).join("") },
  // Slack's pinwheel: a long pill plus a round nub, rotated four times (54-unit source grid).
  slack: { stroke: false, body: `<g transform="scale(${24 / 54})">` + [0, 90, 180, 270].map(a =>
      `<g transform="rotate(${a} 27 27)"><rect x="1" y="14.6" width="24" height="10.6" rx="5.3"/>` +
      `<rect x="14.4" y="1" width="10.6" height="10.6" rx="5.3"/><rect x="19.7" y="6.3" width="5.3" height="5.3"/></g>`
    ).join("") + `</g>` },
};

function lucideInner(name) {
  const svg = fs.readFileSync(path.join(lucideDir, name + ".svg"), "utf8");
  return svg.replace(/^[\s\S]*?<svg[^>]*>/, "").replace(/<\/svg>[\s\S]*$/, "");
}

function simplePath(slug) {
  const svg = fs.readFileSync(path.join(simpleDir, slug + ".svg"), "utf8");
  return svg.match(/<path d="([^"]+)"/)[1];
}

function glyph(src) {
  const [kind, key] = src.split(":");
  if (kind === "l") return { stroke: true, body: lucideInner(key) };
  if (kind === "s") return { stroke: false, body: `<path d="${simplePath(key)}"/>` };
  return CUSTOM[key];
}

function tileSVG(src, { rounded = false } = {}) {
  const g = glyph(src);
  const box = g.stroke ? 540 : 470; // filled brand marks read heavier, so draw them smaller
  const s = box / 24;
  const o = (1024 - box) / 2;
  const paint = g.stroke
    ? `fill="none" stroke="${INK}" stroke-width="2.6" stroke-linecap="round" stroke-linejoin="round"`
    : `fill="${INK}"`;
  const bg = rounded
    ? `<rect width="1024" height="1024" rx="230" fill="${TILE}"/>`
    : `<rect width="1024" height="1024" fill="${TILE}"/>`;
  return `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1024 1024">${bg}` +
    `<g transform="translate(${o} ${o}) scale(${s})" ${paint}>${g.body}</g></svg>`;
}

function png(svg, size) {
  return new Resvg(svg, { fitTo: { mode: "width", value: size } }).render().asPng();
}

const slug = s => s.replace(/[^A-Za-z0-9]+/g, " ").trim();

fs.rmSync(out, { recursive: true, force: true });
const pngDir = path.join(out, "png");
const themeDir = path.join(out, "SnowBoard", "Still Mono.theme");
const bundlesDir = path.join(themeDir, "IconBundles");
fs.mkdirSync(pngDir, { recursive: true });
fs.mkdirSync(bundlesDir, { recursive: true });

for (const [label, bundle, src] of ICONS) {
  const svg = tileSVG(src);
  const img = png(svg, 512);
  fs.writeFileSync(path.join(pngDir, slug(label) + ".png"), img);
  fs.writeFileSync(path.join(bundlesDir, bundle + "-large.png"), img);
}

fs.writeFileSync(path.join(themeDir, "Info.plist"), `<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>PackageName</key>
	<string>Still Mono</string>
	<key>ThemeType</key>
	<string>Icons</string>
</dict>
</plist>
`);

// App icons for the Still suite (opaque, square: iOS applies the mask).
const appIcons = { Still: "c:still", Edition: "l:newspaper", Murmur: "l:audio-lines", Relay: "c:relay", Ask: "c:ask", Pane: "c:pane" };
for (const [app, src] of Object.entries(appIcons)) {
  const dir = path.join(repo, "Apps", app, "Assets.xcassets", "AppIcon.appiconset");
  fs.mkdirSync(dir, { recursive: true });
  fs.writeFileSync(path.join(dir, "icon-1024.png"), png(tileSVG(src), 1024));
  fs.writeFileSync(path.join(dir, "Contents.json"), JSON.stringify({
    images: [{ filename: "icon-1024.png", idiom: "universal", platform: "ios", size: "1024x1024" }],
    info: { author: "xcode", version: 1 },
  }, null, 2));
  fs.writeFileSync(path.join(repo, "Apps", app, "Assets.xcassets", "Contents.json"),
    JSON.stringify({ info: { author: "xcode", version: 1 } }, null, 2));
}

// Contact sheet on the wallpaper grey.
const cols = 6, cell = 200, pad = 40, icon = 132;
const rows = Math.ceil(ICONS.length / cols);
const W = cols * cell + pad * 2, H = rows * cell + pad * 2;
let sheet = `<svg xmlns="http://www.w3.org/2000/svg" width="${W}" height="${H}" viewBox="0 0 ${W} ${H}">` +
  `<rect width="${W}" height="${H}" fill="#F2F2F2"/>`;
ICONS.forEach(([label, , src], i) => {
  const x = pad + (i % cols) * cell + (cell - icon) / 2;
  const y = pad + Math.floor(i / cols) * cell + 14;
  const inner = tileSVG(src, { rounded: true }).replace(/^<svg[^>]*>/, "").replace(/<\/svg>$/, "");
  sheet += `<svg x="${x}" y="${y}" width="${icon}" height="${icon}" viewBox="0 0 1024 1024">${inner}</svg>`;
  sheet += `<text x="${x + icon / 2}" y="${y + icon + 28}" text-anchor="middle" font-family="Segoe UI, Arial" font-size="20" fill="#0A0A0A">${label}</text>`;
});
sheet += "</svg>";
fs.writeFileSync(path.join(out, "preview.png"),
  new Resvg(sheet, { font: { loadSystemFonts: true } }).render().asPng());

console.log(`${ICONS.length} icons -> ${out}`);
