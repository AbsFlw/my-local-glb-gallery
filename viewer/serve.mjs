#!/usr/bin/env node
// 零依赖静态服务器：以仓库根目录为根，默认 http://localhost:5173/viewer/
// 用法: node viewer/serve.mjs [端口]
import http from 'node:http';
import fs from 'node:fs';
import path from 'node:path';
import { execFileSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';

const HERE = path.dirname(fileURLToPath(import.meta.url));
const ROOT = path.resolve(HERE, '..');
const PORT = Number(process.argv[2] || process.env.PORT || 5173);

const MIME = {
  '.html': 'text/html; charset=utf-8',
  '.js': 'text/javascript; charset=utf-8',
  '.mjs': 'text/javascript; charset=utf-8',
  '.css': 'text/css; charset=utf-8',
  '.json': 'application/json; charset=utf-8',
  '.glb': 'model/gltf-binary',
  '.gltf': 'model/gltf+json',
  '.bin': 'application/octet-stream',
  '.png': 'image/png',
  '.jpg': 'image/jpeg',
  '.jpeg': 'image/jpeg',
  '.webp': 'image/webp',
  '.ktx2': 'image/ktx2',
  '.hdr': 'image/vnd.radiance',
  '.forma': 'text/plain; charset=utf-8',
  '.svg': 'image/svg+xml',
  '.map': 'application/json; charset=utf-8',
};

function rebuildManifest() {
  try {
    execFileSync(process.execPath, [path.join(HERE, 'build.mjs')], { cwd: ROOT, stdio: 'pipe' });
    return true;
  } catch (e) {
    console.error('manifest 生成失败:', e.message);
    return false;
  }
}

let lastBuild = 0;
function manifestFresh() {
  if (Date.now() - lastBuild < 1000) return;
  lastBuild = Date.now();
  rebuildManifest();
}

const server = http.createServer((req, res) => {
  let urlPath;
  try {
    urlPath = decodeURIComponent(new URL(req.url, 'http://x').pathname);
  } catch {
    res.writeHead(400).end('bad request');
    return;
  }

  if (urlPath === '/') {
    res.writeHead(302, { Location: '/viewer/' }).end();
    return;
  }

  if (urlPath === '/viewer/manifest.json' && req.method === 'GET') {
    manifestFresh(); // 每次都重扫，改了资产刷新页面即可看到
  }

  if (urlPath.endsWith('/')) urlPath += 'index.html';

  const file = path.join(ROOT, path.normalize(urlPath).replace(/^(\.\.[/\\])+/, ''));
  if (!file.startsWith(ROOT)) {
    res.writeHead(403).end('forbidden');
    return;
  }

  fs.stat(file, (err, st) => {
    if (err || !st.isFile()) {
      res.writeHead(404, { 'Content-Type': 'text/plain; charset=utf-8' }).end('404 ' + urlPath);
      return;
    }
    const ext = path.extname(file).toLowerCase();
    const head = {
      'Content-Type': MIME[ext] || 'application/octet-stream',
      'Content-Length': st.size,
      'Cache-Control': ext === '.glb' ? 'public, max-age=3600' : 'no-store',
      'Access-Control-Allow-Origin': '*',
    };
    if (req.method === 'HEAD') {
      res.writeHead(200, head).end();
      return;
    }
    res.writeHead(200, head);
    fs.createReadStream(file).pipe(res);
  });
});

rebuildManifest();
server.listen(PORT, '127.0.0.1', () => {
  console.log(`\n  GLB 画廊 → http://localhost:${PORT}/viewer/\n  根目录: ${ROOT}\n  Ctrl+C 退出\n`);
});

server.on('error', (e) => {
  if (e.code === 'EADDRINUSE') {
    console.error(`端口 ${PORT} 被占用，换一个: node viewer/serve.mjs ${PORT + 1}`);
  } else console.error(e);
  process.exit(1);
});
