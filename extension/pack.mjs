// Empaqueta la extensión para que la web la ofrezca como descarga:
//   node extension/pack.mjs build/web [--local]
// Con `--local` también funciona en http://localhost, solo para probar: la que
// se publica no debe dar la sesión a cualquier página local.
import { execFileSync } from "node:child_process";
import {
  cpSync,
  mkdtempSync,
  readFileSync,
  rmSync,
  writeFileSync,
} from "node:fs";
import { tmpdir } from "node:os";
import { dirname, join, resolve } from "node:path";
import { fileURLToPath } from "node:url";

const NAME = "streambeat-extension";
const FILES = [
  "_locales",
  "background.js",
  "bridge.js",
  "icons",
  "manifest.json",
  "youtube.js",
];

const args = process.argv.slice(2);
const local = args.includes("--local");
const target = args.find((arg) => !arg.startsWith("--"));
if (!target)
  throw new Error("Uso: node extension/pack.mjs <carpeta> [--local]");

const source = dirname(fileURLToPath(import.meta.url));
const zip = resolve(target, `${NAME}.zip`);
const work = mkdtempSync(join(tmpdir(), NAME));
try {
  const folder = join(work, NAME);
  for (const file of FILES) {
    cpSync(join(source, file), join(folder, file), { recursive: true });
  }
  if (local) {
    const path = join(folder, "manifest.json");
    const manifest = JSON.parse(readFileSync(path, "utf8"));
    manifest.content_scripts[0].matches.push("http://localhost/*");
    writeFileSync(path, JSON.stringify(manifest, null, 2));
  }
  rmSync(zip, { force: true });
  execFileSync("zip", ["-qrX", zip, NAME], { cwd: work });
} finally {
  rmSync(work, { recursive: true, force: true });
}
console.log(zip);
