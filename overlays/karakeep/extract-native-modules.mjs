// Extract riscv64 native modules from the riscv CI job's pnpm tree
// into a flat layout for the assembly image (see Containerfile).
//
// Run from the repo root inside the riscv native build container:
//   node extract-native-modules.mjs /out/native-modules
//
// Resolves each package through the app contexts (pnpm symlinks),
// copies the real tree (symlinks resolved) to <out>/<package-name>,
// so the assembly image can overlay it onto the host-built
// standalone tree's node_modules.
import { execSync } from 'node:child_process';
import { createRequire } from 'node:module';
import fs from 'node:fs';
import path from 'node:path';

const outDir = process.argv[2] ?? '/out/native-modules';
const root = process.cwd();

// direct-dep contexts: pnpm links a package into the node_modules of
// the workspace package that depends on it
const contexts = ['apps/web', 'apps/workers', 'packages/db', '.'];

const targets = [
  'better-sqlite3',                 // source build (no riscv64 prebuild)
  're2',                            // source build (no prebuilds at all)
  '@parcel/watcher',                // source build
  'esbuild',                        // JS wrapper
  '@esbuild/linux-riscv64',         // riscv64 prebuild
  'sharp',                          // glibc-riscv64 prebuild (0.35.x)
  '@img/sharp-linux-riscv64',       // prebuilt binding
  '@img/sharp-libvips-linux-riscv64', // bundled libvips
];

fs.mkdirSync(outDir, { recursive: true });
const copied = new Set();
const missing = [];

function copyTree(src, dest) {
  fs.mkdirSync(dest, { recursive: true });
  execSync(`cp -rL "${src}/." "${dest}/"`);
}

for (const name of targets) {
  let real = null;
  for (const ctx of contexts) {
    try {
      const req = createRequire(path.join(root, ctx, 'noop.js'));
      const pkgJson = req.resolve(`${name}/package.json`);
      real = fs.realpathSync(path.dirname(pkgJson));
      break;
    } catch { /* try next context */ }
  }
  if (!real) { missing.push(name); continue; }
  if (copied.has(real)) continue;
  copied.add(real);
  copyTree(real, path.join(outDir, name));
  console.log(`native: ${name} <- ${real}`);
}

if (missing.length) {
  console.error(`native: missing targets (upstream dependency renamed/dropped?): ${missing.join(', ')}`);
  process.exit(1);
}
console.log('native: extraction complete');