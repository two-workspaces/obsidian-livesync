# Obsidian LiveSync server on Railway: the official Apache CouchDB image, pinned,
# behind a small entrypoint that writes the settings the Self-hosted LiveSync plugin
# needs on every boot, creates the vault database, prints a Setup URI in the deploy
# logs, and shows a notice page instead of crash-looping on a bad variable.
FROM couchdb:3.5.3

COPY --chmod=755 railway-entrypoint.sh /opt/railway/railway-entrypoint.sh
COPY railway-notice.pl /opt/railway/railway-notice.pl
# The Setup URI is made at boot with CouchDB's own Erlang (crypto) from the settings
# the plugin's generator produces; see setup-uri/.
COPY setup-uri/setup-uri.script setup-uri/settings.template.json /opt/railway/

# The volume is mounted at /opt/couchdb/data (the image's data directory).
ENTRYPOINT ["tini", "--", "/opt/railway/railway-entrypoint.sh"]
