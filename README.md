# Deploy and Host Obsidian LiveSync on Railway

[![Deploy on Railway](https://railway.com/button.svg)](https://railway.com/deploy/livesync?referralCode=sLjDXb&utm_medium=integration&utm_source=button&utm_campaign=livesync)

[Self-hosted LiveSync](https://github.com/vrtmrz/obsidian-livesync) is the community Obsidian plugin that syncs your vault between desktop and mobile devices in near real time through a server you own. This template runs that server: the official Apache CouchDB image, pinned to a release, set up the way the plugin's own documentation asks, with your vault database created and a ready Setup URI printed in the deploy logs.

## About Hosting Obsidian LiveSync

- **Ready for the plugin.** Every boot writes the settings the plugin's "Check server requirements" looks for: login required everywhere, the `WWW-Authenticate` header, CORS for `app://obsidian.md`, `capacitor://localhost` and `http://localhost` with credentials, a 4 GB request limit and 50 MB documents. All checks pass on a fresh deploy.
- **Locked from the start.** CouchDB's admin user and password are generated at deploy. Without them every path answers 401, including the Fauxton admin UI; only `/_up`, which says "ok", is open so Railway can check the service.
- **One service, one volume.** CouchDB keeps every database on a volume at `/opt/couchdb/data`, so your notes survive redeploys and upgrades.
- **Setup URI in the logs.** The deploy logs print a Setup URI made with the plugin's own settings and encryption format, so the first device is set up by pasting it. Vault end-to-end encryption is on, with a generated passphrase.
- **A clear page instead of a crash loop.** If a variable is malformed or the service has too little memory, the domain shows a page that says what to fix.

## Common Use Cases

- Syncing one Obsidian vault between a laptop, a phone and a tablet without a paid sync subscription
- Keeping several vaults in sync, one CouchDB database each, on a single server
- End-to-end encrypted notes on a server you control
- A backend that our Obsidian desktop-in-the-browser template (railway.com/deploy/obsidian) can sync with too

## Dependencies for Obsidian LiveSync Hosting

- The Self-hosted LiveSync plugin, installed from Obsidian's Community plugins on each device
- Nothing else: CouchDB is included

### Deployment Dependencies

- [Self-hosted LiveSync on GitHub](https://github.com/vrtmrz/obsidian-livesync)
- [Quick setup guide](https://github.com/vrtmrz/obsidian-livesync/blob/main/docs/quick_setup.md)
- [Apache CouchDB documentation](https://docs.couchdb.org/)
- [Template source on GitHub](https://github.com/two-workspaces/obsidian-livesync)

### Implementation Details

**First device.** When the deploy is up, open the service's **Deployments** tab, view the logs and copy the line that starts with `obsidian://setuplivesync`. In Obsidian, install and enable Self-hosted LiveSync, open the "Welcome to Self-hosted LiveSync" notice, choose *I am setting this up for the first time*, then *Use a Setup URI*. Paste the URI, enter `SETUP_URI_PASSPHRASE` from the service's **Variables** tab, and follow the prompts to initialise the server. Each restart prints a fresh URI for the same vault.

**More devices.** On the working first device run *Self-hosted LiveSync: Copy settings as a new Setup URI* and use that on the next device (*I am adding a device*), as the plugin's guide recommends.

**Manual setup.** Instead of the URI you can choose *Configure a remote manually* and enter: URL `https://` plus the service's domain (no trailing slash), username `COUCHDB_USER`, password `COUCHDB_PASSWORD`, database `COUCHDB_DATABASE` (`obsidiannotes`), and turn on end-to-end encryption with `LIVESYNC_PASSPHRASE` or a passphrase of your own.

**Keep these safe.** `LIVESYNC_PASSPHRASE` encrypts your notes on the devices before they reach the server, so without it the server data can't be read; keep a copy, and don't change it once a device is syncing. The Setup URI contains the server password, so treat the deploy logs as private.

**More vaults.** Each vault needs its own database: in the plugin's manual setup, enter a new database name and the plugin creates it, or create it in Fauxton at `https://<domain>/_utils`.

**Fauxton and other users.** CouchDB's admin UI is at `/_utils`, behind the same login. Server settings come from the variables on every boot; changes made in Fauxton's *Configuration* page last until the next restart. Users you add to the `_users` database are kept on the volume and can't open a vault until you add them to its permissions. The server is already set up the way the plugin's `couchdb-init.sh` would leave it, so there is no need to run it.

**First boot.** CouchDB logs one `database_does_not_exist` error about `_users` on its very first start while it creates its system databases; it is harmless and doesn't come back.

**Wrong passwords.** CouchDB locks a username for five minutes after repeated failed logins. Behind Railway's proxy CouchDB sees the proxy's addresses rather than your devices', so a lock hits every device using that username; that is why the generated username is not a guessable `admin`.

**Large files.** The plugin splits files into small chunks (100 KB by default), and Railway's proxy and CouchDB take much larger requests: a 50 MB attachment and a 40 MB document went through the public domain intact.

**Custom domain.** Add it to the service, set `LIVESYNC_URL` to `https://your.domain` and redeploy, so the Setup URI points at it.

**Memory.** Measured on Railway: CouchDB uses about 0.1 GB at rest and peaked at 0.17 GB while three vaults of 1,000 notes each replicated at once next to a 50 MB upload, so it fits the 0.5 GB of Railway's Free plan. The one thing that needs more is reading a single JSON document of tens of MB, which the plugin never writes (40 MB took about 0.5 GB); if CouchDB is ever killed for memory it starts again by itself. Below 192 MB the service shows a page that says to raise the limit.

**Upgrades.** The template pins a CouchDB release. Each new release is tested and pushed to the template's repository, and Railway offers it to your deploys as an update; CouchDB upgrades its database files in place.

## Why Deploy Obsidian LiveSync on Railway?

Railway is a singular platform to deploy your infrastructure stack. Railway will host your infrastructure so you don't have to deal with configuration, while allowing you to vertically and horizontally scale it.

By deploying Obsidian LiveSync on Railway, you are one step closer to supporting a complete full-stack application with minimal burden. Host your servers, databases, AI agents, and more on Railway.

---

This is an independent community template, not affiliated with or endorsed by Obsidian (Dynalist Inc.), the Self-hosted LiveSync project or the Apache Software Foundation. Obsidian is a trademark of Dynalist Inc.; Apache CouchDB and CouchDB are trademarks of the Apache Software Foundation. Self-hosted LiveSync is MIT-licensed and CouchDB Apache-2.0; the template's own files are MIT, and `setup-uri/` includes two files copied unchanged from Self-hosted LiveSync (MIT).
