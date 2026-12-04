/**
 * Dev-only OpenAI-compatible gateway stub.
 * Listens on 127.0.0.1:8787 — same port Tauri will own once Rust is installed.
 * MVP: /health only. /v1/* returns 501 until Step 6.
 */
import http from "node:http";

const HOST = "127.0.0.1";
const PORT = Number(process.env.POLYROUTE_GATEWAY_PORT || 8787);
const startedAt = Date.now();

const server = http.createServer((req, res) => {
  const url = new URL(req.url || "/", `http://${HOST}:${PORT}`);

  if (req.method === "GET" && url.pathname === "/health") {
    const body = JSON.stringify({
      ok: true,
      version: "0.0.0-stub",
      uptimeMs: Date.now() - startedAt,
    });
    res.writeHead(200, {
      "content-type": "application/json; charset=utf-8",
      "access-control-allow-origin": "*",
    });
    res.end(body);
    return;
  }

  if (req.method === "OPTIONS") {
    res.writeHead(204, {
      "access-control-allow-origin": "*",
      "access-control-allow-methods": "GET,POST,OPTIONS",
      "access-control-allow-headers": "authorization,content-type",
    });
    res.end();
    return;
  }

  if (url.pathname.startsWith("/v1/")) {
    res.writeHead(501, {
      "content-type": "application/json; charset=utf-8",
      "access-control-allow-origin": "*",
    });
    res.end(
      JSON.stringify({
        error: {
          message: "gateway stub — /v1 not implemented yet (Step 6)",
          type: "not_implemented",
        },
      }),
    );
    return;
  }

  res.writeHead(404, { "content-type": "application/json; charset=utf-8" });
  res.end(JSON.stringify({ error: { message: "not found" } }));
});

server.listen(PORT, HOST, () => {
  console.log(`[polyroute] gateway stub http://${HOST}:${PORT}/health`);
});
