// The site with the Pocket pages on http://127.0.0.1:4391, unfinished owner fields marked.
import { readFile } from "node:fs/promises";
import { createServer } from "node:http";
import { extname } from "node:path";
import { createPocket } from "../server/pocket.mjs";

const dist = new URL("../dist-pocket", import.meta.url).pathname;
const pocket = createPocket({ dist });
const types = { ".html": "text/html; charset=utf-8", ".css": "text/css", ".js": "text/javascript", ".svg": "image/svg+xml", ".webp": "image/webp", ".png": "image/png", ".jpg": "image/jpeg", ".woff2": "font/woff2", ".xml": "application/xml" };

createServer(async (request, response) => {
  const { pathname } = new URL(request.url, "http://site");
  if (/^\/pocket(\/|$)/.test(pathname)) return pocket(request, response);
  const file = pathname === "/" ? "/index.html" : extname(pathname) ? pathname : `${pathname}.html`;
  try {
    const body = await readFile(dist + decodeURIComponent(new URL(file, "http://site").pathname));
    response.writeHead(200, { "Content-Type": types[extname(file)] ?? "application/octet-stream" }).end(body);
  } catch {
    response.writeHead(404).end();
  }
}).listen(4391, "127.0.0.1", () => console.log("http://127.0.0.1:4391/pocket"));
