#!/bin/sh
# Karakeep entrypoint: db migrations, then web + workers.
# Replaces s6-overlay from the upstream image (no riscv64 build).
# dumb-init is PID 1 and forwards SIGTERM to this script's children.
#
# Exits non-zero when either process dies -> podman Restart=always.
#
# --no-turbofan --no-concurrent-marking on every node: V8 13.6
# segfaults on riscv64 when TurboFan compiles hot code, and
# crashes in concurrent GC marking (ConcurrentMarking::RunMajor) — observed in pnpm's fetch worker during
# the image build (2026-10-14, node 24.18.1 / V8 13.6.233.17). The
# runtime node (Fedora nodejs24 = 24.4.1) is the same V8 major, and the
# runtime JS is different code, but a segfaulting server is worse than a
# slower one (Sparkplug/Maglev only; ~1.5-3x on CPU-bound paths). Drop
# the flag once Fedora's riscv64 nodejs24 ships a node with a fixed V8
# (checked 2026-10-14: the whole 24.x line pins V8 13.6; 13.7+ only
# lands in node 25/26, and the F44 riscv64 repo has no nodejs26).
set -u

echo "[entry] db migrations"
cd /db_migrations
node --no-turbofan --no-concurrent-marking index.js || { echo "[entry] db migration failed" >&2; exit 1; }
echo "[entry] migrations ok"

echo "[entry] starting web"
cd /app-runtime/apps/web
node --no-turbofan --no-concurrent-marking server.js &
WEB_PID=$!

echo "[entry] starting workers"
cd /app-runtime/apps/workers
node --no-turbofan --no-concurrent-marking dist/index.js &
WORKERS_PID=$!

trap 'kill $WEB_PID $WORKERS_PID 2>/dev/null' TERM INT

# exit with the status of whichever process died first
wait -n $WEB_PID $WORKERS_PID
STATUS=$?
kill $WEB_PID $WORKERS_PID 2>/dev/null
wait $WEB_PID $WORKERS_PID 2>/dev/null
exit $STATUS
