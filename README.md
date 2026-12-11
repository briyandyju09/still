# Still

A monochrome minimalism kit for an iPhone 7 on iOS 15.8: six small apps, ten widgets and an icon pack, all in the same light-grey, white-tile, black-ink look.

| App | What it does |
|---|---|
| **Still** | Hub and widget host. Did I…? habits, a short Today list, focus timer, countdowns, NIV verse and quote of the day, launcher for the others. |
| **Edition** | Particle-style daily news. Pulls ~23 feeds (Tech & AI, Hardware & makers, World + UAE/India), Hack Club AI clusters them into ~10 neutral stories, then "That's today." |
| **Murmur** | Slate-style voice journal. Record, Gemini (through Hack Club AI) returns transcript, title, short reflection, a question to sit with, tags and mood. Apple speech is the fallback. |
| **Relay** | Slack client for Hack Club Slack with your own user token, laid out like Slack's iOS app: every channel and DM, starred and muted channels, profile pictures, custom and standard emoji, threads, reactions, edit/delete, search, Activity. Setup: [docs/slack-setup.md](docs/slack-setup.md). |
| **Ask** | ChatGPT-style chat. OpenAI models through Hack Club AI by default, or your own OpenAI key. |
| **Pane** | Calm browser, one page at a time: no tabs, new windows open in place, a link to another site asks first, distracting sites are blocked. Can be the default browser. |

Widgets (Still): Did I…? (small, per-habit), Did I… all (medium/large), Today, Verse, Quote, Date, Day progress, Clock, Countdown, Focus.

## Pane

- **One page.** No tabs. `target=_blank` links and `window.open` load in the same view. Close a page with ✕ to start fresh.
- **Focus** (on by default): a link to a different site asks "Leave …?" first. Typed addresses and Places open straight away.
- **Blocked sites**: YouTube, Instagram, TikTok, X/Twitter, Reddit, Facebook, Netflix, Twitch and 9GAG to start, subdomains and embeds included. There's no bypass on the block screen. To unblock, go to Settings and type the domain out.
- **Places** instead of history: add a page from the ••• menu. Search uses DuckDuckGo, Google or Bing.
- **Default browser**: the `com.apple.developer.web-browser` entitlement in `Support/Entitlements/Pane.entitlements` is kept by TrollStore, so iOS shows **Settings › Pane › Default Browser App**. Pick Pane and links from other apps open there. Without TrollStore (a normal re-sign) that option won't appear.

## iOS 15 limits

- Widgets are home-screen only. Lock-screen widgets need iOS 16; tapping a toggle inside a widget needs iOS 17. Here a tap opens Still, flips the answer and offers Undo.
- No push notifications for sideloaded apps. Relay and Edition use background refresh, which iOS runs when it decides to (often every 15–60 min).

## Build

No Mac needed. Codemagic runs `codemagic.yaml` (Xcode **26.6**, pinned: Xcode 27 drops iOS 15). GitHub Actions runs the same script on push.

```
brew install xcodegen ldid
./scripts/package.sh        # -> dist/Still.ipa, Edition.ipa, Murmur.ipa, Relay.ipa, Ask.ipa, Pane.ipa
```

The IPAs are unsigned but fake-signed with `ldid` and the entitlements in `Support/Entitlements` (app group for widgets, shared keychain group so the Hack Club AI key is entered once). Install with **TrollStore** (or AppSync on a jailbreak). A free Apple ID re-sign would also work, but it strips the shared group, so you'd enter the key in each app and the widgets may not see Still's data.

## Icons

`design/icons/render.mjs` renders the Still Mono pack (Lucide + Simple Icons + custom marks):

- `out/SnowBoard/Still Mono.theme`: copy to `/var/jb/Library/Themes/` (rootless) and enable in SnowBoard.
- `out/png/*.png`: for Shortcuts › Open App › Add to Home Screen.

```
cd design/icons && npm install && node render.mjs
```

## Content

- `Apps/Still/Model/verses.json`: 154 NIV verses fetched by `scripts/fetch_verses.py` (NIV allows up to 500 quoted verses for non-commercial use).
- `Apps/Still/Model/quotes.json`: 99 quotes, only ones with solid attributions.

## Layout

```
Shared/            design system (Theme, Components), AIClient, storage — compiled into every app
Apps/<App>/        one folder per target; Apps/StillWidgets is the widget extension
Support/Entitlements  used by ldid at packaging time
scripts/           package.sh, fetch_verses.py, gen_intents.py (widget intent definition)
```
