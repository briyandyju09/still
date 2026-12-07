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

- The token is stored only on the phone, in the keychain (or in app storage if the keychain is unavailable). Relay talks only to `slack.com`.
- The home screen shows your recent DMs, up to 12 channels you choose, and a Mentions tab. Relay never loads the full channel or member list.
- Background checks (iOS decides when, roughly every 15 minutes or more) notify you about DMs and mentions only. Channels never notify.
- Reading a conversation in Relay marks it read on Slack too.

## Scopes and why

| Scope | Used for |
|---|---|
| `im:*`, `mpim:*` | List and read DMs and group DMs, mark them read |
| `channels:*`, `groups:*` | Read the channels you picked, mark them read |
| `users:read` | Show names (looked up one at a time and cached) |
| `chat:write` | Send messages and thread replies as you |
| `search:read` | Mentions tab |
| `files:read` | Image thumbnails |
| `reactions:read`, `reactions:write` | Show and toggle reactions |
| `emoji:read` | Reserved for custom emoji |

To revoke access, remove the app at api.slack.com/apps, or tap **Sign out** in Relay.
