// the browser version in one go: the packages if they're missing, a fresh build, then it opens in your browser
//   npm run web            (or: node tools/web.mjs [--port 8080] [--lan])
// built-in keys come from NOONIX_TMDB_* / NOONIX_TRAKT_* like the other builds; without them, Settings › TMDB key
import { spawnSync, spawn } from "node:child_process"
import fs from "node:fs"
import path from "node:path"
import { fileURLToPath } from "node:url"

const tv = path.dirname(path.dirname(fileURLToPath(import.meta.url)))
const npm = process.platform === "win32" ? "npm.cmd" : "npm"
const run = (cmd, args) => {
    const r = spawnSync(cmd, args, { cwd: tv, stdio: "inherit", shell: process.platform === "win32" })
    if (r.status !== 0) process.exit(r.status || 1)
}
if (!fs.existsSync(path.join(tv, "node_modules", "esbuild")) || !fs.existsSync(path.join(tv, "node_modules", "typescript"))) {
    console.log("first run: getting the build tools (esbuild, typescript)…")
    run(npm, ["ci", "--no-audit", "--no-fund"])
}
run(process.execPath, ["tools/build.mjs", "--web"])
if (!process.env.NOONIX_TMDB_API_KEY && !process.env.NOONIX_TMDB_READ_TOKEN)
    console.log("no built-in TMDB key in this build: add yours in Settings › TMDB key (free at themoviedb.org)")
const serve = spawn(process.execPath, ["tools/serve-web.mjs", "--open", ...process.argv.slice(2)], { cwd: tv, stdio: "inherit" })
serve.on("exit", (c) => process.exit(c || 0))
