# vf2-ci

Build-only CI for the VF2 (Vision Five 2, riscv64) homelab. This repo
contains no deployment code and no secrets: it builds riscv64 images
and publishes them to GHCR. Deployment (quadlets, secrets, data dirs,
`tailscale serve`) lives in the private `vf2` repo. The board
installs a published image; with no argument it pulls `:latest`,
which CI moves only after a successful build + smoke test.

## How it works

Each service has one workflow in `<svc>.yml`:

1. **Schedule poll** (twice weekly, staggered weekdays) or
   `workflow_dispatch` with an explicit version.
2. Resolve the latest upstream `X.Y.Z` tag via `git ls-remote`
   (or use the dispatch input). If `ghcr.io/androoideka/<svc>-riscv64:<tag>`
   already exists, skip — builds are immutable per upstream tag.
   After pushing the immutable tag, the workflow also pushes
   `:latest` (the board's no-argument default).
3. Build: arch-independent / cross-compile jobs on `ubuntu-24.04`,
   native riscv64 jobs on `ubuntu-24.04-riscv` (RISE RISC-V Runners —
   exact single label, ephemeral pods, Docker daemon). Smoke-test,
   then push to GHCR only on success.

A failed build therefore means "upstream broke the riscv64 prep"
before anyone touches the board.

## Layout

- `overlays/<svc>/` — Containerfiles and entrypoints used as build
  inputs. Upstream source is checked out at a tag by the workflow;
  it is never vendored here.
- `kiwix` and `hledger` have no workflow: their images are just
  `apk`/`dnf` installs of prebuilt riscv64 packages, built on the
  board as before.

## Images

`ghcr.io/androoideka/<svc>-riscv64:<upstream-tag>` (public, immutable),
plus a `:latest` alias moved by the workflow after each successful
push.

Dawarich publishes four images per tag: `dawarich-riscv64` (web),
`dawarich-db-riscv64`, `dawarich-redis-riscv64`,
`dawarich-sidekiq-riscv64` (the app base is a local intermediate,
never pushed).
