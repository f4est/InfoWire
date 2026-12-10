import fs from 'node:fs';
import http from 'node:http';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const rootDir = path.resolve(__dirname, '..');
const port = Number(process.env.PORT || 8080);

const MIME_TYPES = {
  '.html': 'text/html; charset=utf-8',
  '.css': 'text/css; charset=utf-8',
  '.js': 'application/javascript; charset=utf-8',
  '.json': 'application/json; charset=utf-8',
  '.png': 'image/png',
  '.jpg': 'image/jpeg',
  '.webp': 'image/webp',
  '.svg': 'image/svg+xml',
};

function loadFirebaseConfig() {
  const candidates = [
    path.join(rootDir, 'android', 'app', 'google-services.json'),
    path.join(rootDir, 'google-services.json'),
  ];
  for (const filePath of candidates) {
    if (!fs.existsSync(filePath)) continue;
    try {
      const json = JSON.parse(fs.readFileSync(filePath, 'utf8'));
      const projectId = json?.project_info?.project_id;
      const client = Array.isArray(json?.client) ? json.client[0] : null;
      const apiKey = client?.api_key?.[0]?.current_key;
      const appId = client?.client_info?.mobilesdk_app_id;
      if (projectId && apiKey && appId) {
        return {
          apiKey,
          authDomain: `${projectId}.firebaseapp.com`,
          projectId,
          storageBucket: json?.project_info?.storage_bucket || `${projectId}.appspot.com`,
          appId,
        };
      }
    } catch {
      // Try next candidate
    }
  }
  return null;
}

const server = http.createServer((req, res) => {
  const reqUrl = new URL(req.url || '/', `http://localhost:${port}`);
  if (reqUrl.pathname === '/api/firebase-config') {
    const cfg = loadFirebaseConfig();
    if (!cfg) {
      res.writeHead(404, { 'Content-Type': 'application/json; charset=utf-8' });
      res.end(
        JSON.stringify({
          error:
            'google-services.json не найден в корне или android/app/. Положите файл и перезапустите сервер.',
        })
      );
      return;
    }
    res.writeHead(200, { 'Content-Type': 'application/json; charset=utf-8' });
    res.end(JSON.stringify(cfg));
    return;
  }

  let relPath = reqUrl.pathname === '/' ? '/index.html' : reqUrl.pathname;
  relPath = path.normalize(relPath).replace(/^(\.\.[/\\])+/, '');
  const filePath = path.join(__dirname, relPath);

  if (!filePath.startsWith(__dirname) || !fs.existsSync(filePath)) {
    res.writeHead(404, { 'Content-Type': 'text/plain; charset=utf-8' });
    res.end('Not found');
    return;
  }

  const ext = path.extname(filePath).toLowerCase();
  res.writeHead(200, {
    'Content-Type': MIME_TYPES[ext] || 'application/octet-stream',
  });
  fs.createReadStream(filePath).pipe(res);
});

server.listen(port, '127.0.0.1', () => {
  console.log(`InfoWire Web Dashboard running at http://localhost:${port}`);
});
