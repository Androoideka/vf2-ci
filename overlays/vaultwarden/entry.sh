#!/bin/sh
set -e
# Refresh the web-vault from the baked image on every start, so a rebuilt
# image actually replaces the copy in the data volume. Swap via a temp dir
# so a kill mid-copy leaves the old vault (or nothing) rather than a
# half-written one; a failed copy exits before the server starts.
rm -rf /data/.web-vault.tmp
cp -r /web-vault /data/.web-vault.tmp
rm -rf /data/web-vault
mv /data/.web-vault.tmp /data/web-vault
exec /bin/vaultwarden
