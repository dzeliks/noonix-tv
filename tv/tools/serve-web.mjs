// serves the browser version (dist/web) on this computer, no packages needed:
//   node tools/serve-web.mjs [--port 8080] [--lan] [--open] [--dir dist/web]
// --lan: other devices on your network can open it too (http://<this computer>:8080). videos and the cache stay
// in each browser; this only hands out the app's files
import http from "node:http"
import fs from "node:fs"
import os from "node:os"
import path from "node:path"
import { spawn } from "node:child_process"
import { fileURLToPath } from "node:url"

const args = process.argv.slice(2)
const opt = (name, def) => { const i = args.indexOf(name); return i >= 0 && args[i + 1] ? args[i + 1] : def }
const tv = path.dirname(path.dirname(fileURLToPath(import.meta.url)))
const root = path.resolve(tv, opt("--dir", "dist/web"))
const port = +opt("--port", process.env.PORT || 8080)
const host = args.includes("--lan") ? "0.0.0.0" : "127.0.0.1"
if (!fs.existsSync(path.join(root, "index.html"))) {
    console.error(`no build in ${root}: run  node tools/build.mjs --web  first (or  npm run web)`)
    process.exit(1)
}
const types = {
    ".html": "text/html; charset=utf-8", ".js": "text/javascript; charset=utf-8", ".css": "text/css; charset=utf-8",
    ".json": "application/json", ".webmanifest": "application/manifest+json", ".png": "image/png", ".svg": "image/svg+xml",
    ".ttf": "font/ttf", ".txt": "text/plain; charset=utf-8", ".mp4": "video/mp4", ".webm": "video/webm", ".srt": "text/plain; charset=utf-8",
}
const server = http.createServer((req, res) => {
    let rel
    try { rel = decodeURIComponent(new URL(req.url, "http://x").pathname) } catch { res.writeHead(400); res.end(); return }
    const file = path.join(root, path.normalize(rel === "/" ? "/index.html" : rel))
    if (!file.startsWith(root + path.sep)) { res.writeHead(403); res.end(); return }
    fs.stat(file, (err, st) => {
        if (err || !st.isFile()) { res.writeHead(404, { "Content-Type": "text/plain" }); res.end("not found"); return }
        const head = {
            "Content-Type": types[path.extname(file).toLowerCase()] || "application/octet-stream",
            "Accept-Ranges": "bytes",
            // the service worker and the page always ask for the newest
            "Cache-Control": /\.(html|js|webmanifest)$/.test(file) ? "no-cache" : "max-age=3600",
        }
        const m = /^bytes=(\d*)-(\d*)$/.exec(req.headers.range || "")
        if (m) {
            const a = m[1] ? +m[1] : Math.max(0, st.size - +m[2]), b = m[1] && m[2] ? Math.min(+m[2], st.size - 1) : st.size - 1
            if (a > b || a >= st.size) { res.writeHead(416, { "Content-Range": `bytes */${st.size}` }); res.end(); return }
            res.writeHead(206, { ...head, "Content-Range": `bytes ${a}-${b}/${st.size}`, "Content-Length": b - a + 1 })
            if (req.method === "HEAD") { res.end(); return }
            fs.createReadStream(file, { start: a, end: b }).pipe(res)
        } else {
            res.writeHead(200, { ...head, "Content-Length": st.size })
            if (req.method === "HEAD") { res.end(); return }
            fs.createReadStream(file).pipe(res)
        }
    })
})
server.on("error", (e) => {
    console.error(e.code === "EADDRINUSE" ? `port ${port} is taken: --port <another>` : String(e))
    process.exit(1)
})
server.listen(port, host, () => {
    const url = `http://localhost:${port}/`
    console.log(`Noonix TV (browser version): ${url}`)
    if (host === "0.0.0.0") {
        for (const list of Object.values(os.networkInterfaces())) for (const a of list || [])
            if (a.family === "IPv4" && !a.internal) console.log(`  on your network: http://${a.address}:${port}/  (installing as an app and offline start need https or localhost)`)
    }
    console.log("Ctrl+C stops it")
    if (args.includes("--open")) {
        const cmd = process.platform === "darwin" ? "open" : process.platform === "win32" ? "explorer" : "xdg-open"
        try { spawn(cmd, [url], { stdio: "ignore", detached: true }).unref() } catch { /* open it by hand */ }
    }
})
