# Relay: connect your Hack Club Slack

Relay uses your own **user token**, the official route. Messages you send come from you, not a bot. Setup takes about 5 minutes on a computer.

1. Go to <https://api.slack.com/apps> and sign in to the **Hack Club** workspace.
2. **Create New App** → **From a manifest** → pick **Hack Club** → Next.
3. Choose YAML and paste [`slack-app-manifest.yml`](slack-app-manifest.yml). Relay's Settings can also copy it to the clipboard. Click **Next** → **Create**.
4. **Install to Workspace** → **Allow**.
   - Hack Club Slack may ask for workspace approval before some apps can be installed. If you see "Request to install", submit it and wait for approval.
5. Open **OAuth & Permissions** and copy the **User OAuth Token** (starts with `xoxp-`). Don't use the bot token.
6. On the iPhone, open Relay, paste the token, tap **Connect**, check the account name, then tap **Continue**.

## What Relay does with it

- The token is stored only on the phone, in the keychain (or in app storage if the keychain is unavailable). Relay talks only to Slack (`slack.com` for the API, Slack's image hosts for avatars, emoji and files).
- **Home** lists every channel you're in (one paged `users.conversations` call, refreshed at most every 10 minutes), with Unreads, Starred, Channels and Direct messages sections. Swipe a row to star, mute or mark it read.
- Unread state is checked per conversation only for DMs, starred channels and rows that scroll into view, at most every few minutes each, on a background lane limited to two requests at a time. A 429 from Slack pauses every request for the time Slack asks.
- Names and profile pictures come from the profiles Slack embeds in message history where possible; anyone else is looked up with `users.info` in batches and cached for 3 days. Custom emoji come from `emoji.list` once a day.
- Images are downsampled to the size they're shown at and cached on disk (about 120 MB at most; clear it in **You**).
- Background checks (iOS decides when, roughly every 15 minutes or more) notify you about DMs and mentions only. Muted DMs and channels never notify.
- Reading a conversation in Relay marks it read on Slack too.

## Scopes and why

| Scope | Used for |
|---|---|
| `im:*`, `mpim:*` | List and read DMs and group DMs, mark them read |
| `channels:*`, `groups:*` | List and read your channels, mark them read |
| `users:read` | Names, profile pictures and status emoji (batched and cached) |
| `chat:write` | Send, edit and delete your messages and thread replies |
| `search:read` | Activity tab and message search |
| `files:read` | Image previews and files |
| `reactions:read`, `reactions:write` | Show and toggle reactions |
| `emoji:read` | Your workspace's custom emoji |

To revoke access, remove the app at api.slack.com/apps, or tap **Sign out** in Relay.
