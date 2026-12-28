// npm audit for the torrent engine's packages (tv/engine), minus the advisories looked at and found not to reach
// the app. fails on anything else from moderate up
//   node tools/audit.mjs
import { spawnSync } from "node:child_process"
import path from "node:path"
import { fileURLToPath } from "node:url"

const LOOKED_AT = {
    // ip.isPublic takes odd spellings of private addresses for public ones: nothing in the engine asks it
    "GHSA-2p57-rm9w-gvfp": "ip",
    // ws: the websocket package isn't in the bundle (dist/app/engine/NOTICES.txt lists what is)
    "GHSA-3h5v-q93c-6h6q": "ws",
    "GHSA-96hv-2xvq-fx4p": "ws",
    "GHSA-5v72-xg48-5rpm": "ws",
    "GHSA-37g9-w4hg-h9qr": "ws",
}

const engine = path.join(path.dirname(path.dirname(fileURLToPath(import.meta.url))), "engine")
const r = spawnSync("npm", ["audit", "--json", "--package-lock-only"], { cwd: engine, encoding: "utf8" })
const report = JSON.parse(r.stdout)
if (!report.vulnerabilities) throw new Error(`npm audit didn't answer: ${r.stdout.slice(0, 400)}`)
const found = new Map()
for (const v of Object.values(report.vulnerabilities)) {
    for (const a of v.via) if (typeof a === "object") found.set(a.url.split("/").pop(), a)
}
const open = [...found].filter(([id, a]) => !(id in LOOKED_AT) && a.severity !== "low" && a.severity !== "info")
for (const [id, a] of open) console.error(`::error::${a.name}: ${a.title} (${a.severity}, ${id})`)
for (const id of Object.keys(LOOKED_AT)) if (!found.has(id)) console.log(`${id} is gone: take it off the list`)
console.log(`${found.size} advisories, ${open.length} not looked at yet`)
process.exit(open.length ? 1 : 0)
