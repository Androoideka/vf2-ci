#!/bin/sh
# Dawarich database entrypoint (Alpine postgresql19 + postgis, riscv64).
#
# First boot only: initdb as the postgres user (uid 70), set the
# POSTGRES_PASSWORD on a temporary unix-socket-only server, then stop it.
# Subsequent boots skip straight to the foreground server. Trust is
# local-only; host connections require scram-sha-256. The container
# reaches the network only via the dawarich-net podman network (no
# published port), and the app's first migration enables postgis.
set -e

PGDATA=${PGDATA:-/var/lib/postgresql/data}
POSTGRES_USER=${POSTGRES_USER:-postgres}
POSTGRES_PASSWORD=${POSTGRES_PASSWORD:-}
export PGDATA POSTGRES_USER POSTGRES_PASSWORD

# /var/run/postgresql is per-container tmpfs: it must exist on every
# boot, not just first boot, or postgres dies on the socket lock file.
if [ "$(id -u)" = "0" ]; then
  mkdir -p /var/run/postgresql
  chown postgres:postgres /var/run/postgresql
fi

if [ "$(id -u)" = "0" ] && [ ! -f "$PGDATA/PG_VERSION" ]; then
  mkdir -p "$PGDATA"
  chown -R postgres:postgres "$PGDATA"
  gosu postgres initdb -D "$PGDATA" -U "$POSTGRES_USER" \
    --auth-local=trust --auth-host=scram-sha-256 --encoding=UTF8
  # initdb only writes pg_hba host entries for loopback; the app
  # connects via the container IP, so allow all hosts (scram only —
  # the network is podman-internal, no published port).
  echo "host all all 0.0.0.0/0 scram-sha-256" >> "$PGDATA/pg_hba.conf"
  echo "host all all ::0/0 scram-sha-256" >> "$PGDATA/pg_hba.conf"
  # Temp socket-only server for first-boot setup: set the password
  # and create POSTGRES_DB (the official postgres image does both;
  # without the latter, the web entrypoint's one-shot createdb races
  # initdb and the database never gets created).
  if [ -n "$POSTGRES_PASSWORD" ] || [ -n "$POSTGRES_DB" ]; then
    gosu postgres pg_ctl -D "$PGDATA" -o "-c listen_addresses='' -k /var/run/postgresql" -w start
    if [ -n "$POSTGRES_PASSWORD" ]; then
      gosu postgres psql -v ON_ERROR_STOP=1 --username "$POSTGRES_USER" --dbname template1 \
        -c "ALTER USER \"$POSTGRES_USER\" WITH PASSWORD '$POSTGRES_PASSWORD';"
    fi
    if [ -n "$POSTGRES_DB" ] && [ "$POSTGRES_DB" != "$POSTGRES_USER" ]; then
      # Check first, then create loudly: a failed createdb must
      # abort the first boot (set -e), not be swallowed and surface
      # later as a missing database in the app entrypoint.
      db_exists="$(gosu postgres psql -v ON_ERROR_STOP=1 --username "$POSTGRES_USER" \
        --dbname template1 --set db="$POSTGRES_DB" -tA \
        -c "SELECT 1 FROM pg_database WHERE datname = :'db';")"
      if [ "$db_exists" != "1" ]; then
        gosu postgres createdb --username "$POSTGRES_USER" "$POSTGRES_DB"
      fi
    fi
    gosu postgres pg_ctl -D "$PGDATA" -m fast -w stop
  fi
fi

# listen_addresses='*': the default is localhost-only, but the app
# connects via the container's network IP (pg_isready over the unix
# socket inside this container would still pass, hiding that).
exec gosu postgres postgres -D "$PGDATA" -c listen_addresses='*'
