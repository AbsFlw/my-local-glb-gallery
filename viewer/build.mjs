#!/usr/bin/env node
// 扫描 ../GameAssets 下的 .glb，解析 GLB 头部信息，生成 manifest.json
// 用法: node viewer/build.mjs
import fs from 'node:fs';
import path from 'node:path';

const VIEWER_DIR = path.dirname(new URL(import.meta.url).pathname);
const ROOT = path.resolve(VIEWER_DIR, '..');
const ASSETS = path.join(ROOT, 'GameAssets');
const OUT = path.join(VIEWER_DIR, 'manifest.json');

/** 读取 GLB 的 JSON chunk */
function readGLTF(file) {
  const buf = fs.readFileSync(file);
  if (buf.length < 12 || buf.readUInt32LE(0) !== 0x46546c67) throw new Error('不是合法的 GLB 文件');
  const total = buf.readUInt32LE(8);
  let off = 12;
  while (off + 8 <= Math.min(total, buf.length)) {
    const len = buf.readUInt32LE(off);
    const type = buf.readUInt32LE(off + 4);
    if (type === 0x4e4f534a) {
      const json = new TextDecoder().decode(buf.subarray(off + 8, off + 8 + len));
      return JSON.parse(json.replace(/\0+$/, '').trim());
    }
    off += 8 + len;
  }
  throw new Error('没有找到 JSON chunk');
}

function stats(file) {
  const g = readGLTF(file);
  const acc = g.accessors || [];
  let tris = 0;
  let verts = 0;
  let points = 0;
  const lo = [Infinity, Infinity, Infinity];
  const hi = [-Infinity, -Infinity, -Infinity];

  for (const mesh of g.meshes || []) {
    for (const p of mesh.primitives || []) {
      const mode = p.mode === undefined ? 4 : p.mode;
      const posIdx = p.attributes && p.attributes.POSITION;
      const count = posIdx !== undefined && acc[posIdx] ? acc[posIdx].count : 0;
      if (mode === 4) {
        const n = p.indices !== undefined && acc[p.indices] ? acc[p.indices].count : count;
        tris += Math.floor(n / 3);
      } else if (mode === 0) {
        points += count;
      }
      verts += count;
      // 用 accessor 的 min/max 直接算包围盒，不需要解码二进制
      if (p.attributes) {
        for (const a of Object.values(p.attributes)) {
          const ac = acc[a];
          if (ac && ac.min && ac.max && ac.type === 'VEC3' && ac.min.length === 3) {
            for (let i = 0; i < 3; i++) {
              lo[i] = Math.min(lo[i], ac.min[i]);
              hi[i] = Math.max(hi[i], ac.max[i]);
            }
          }
        }
      }
    }
  }

  const dims = lo[0] === Infinity ? [0, 0, 0] : hi.map((h, i) => +(h - lo[i]).toFixed(3));

  return {
    tris,
    verts,
    points,
    dims,
    center: lo[0] === Infinity ? [0, 0, 0] : hi.map((h, i) => +((h + lo[i]) / 2).toFixed(3)),
    meshes: (g.meshes || []).length,
    nodes: (g.nodes || []).length,
    materials: (g.materials || []).length,
    images: (g.images || []).length,
    textures: (g.textures || []).length,
    animations: (g.animations || []).length,
    skins: (g.skins || []).length,
    generator: (g.asset && g.asset.generator) || '',
    extensions: Object.keys(g.extensionsUsed || {}).length ? g.extensionsUsed : [],
  };
}

function walk(dir, out = []) {
  for (const e of fs.readdirSync(dir, { withFileTypes: true })) {
    if (e.name.startsWith('.')) continue;
    const full = path.join(dir, e.name);
    if (e.isDirectory()) walk(full, out);
    else if (e.name.toLowerCase().endsWith('.glb')) out.push(full);
  }
  return out;
}

if (!fs.existsSync(ASSETS)) {
  // 仓库里不含示例资产：产出空 manifest，页面会显示"空目录"提示
  fs.writeFileSync(OUT, JSON.stringify({ generatedAt: new Date().toISOString(), count: 0, totalBytes: 0, items: [] }, null, 2));
  console.log(`⚠ 没有资产目录 ${path.relative(ROOT, ASSETS) || ASSETS}（可 ln -s <你的模型目录> GameAssets）→ 已写入空 manifest`);
  process.exit(0);
}

const items = [];
for (const file of walk(ASSETS).sort()) {
  const rel = path.relative(ROOT, file).split(path.sep).join('/');
  const relFromAssets = path.relative(ASSETS, file).split(path.sep);
  const dirs = relFromAssets.slice(0, -1);
  const name = path.basename(file, path.extname(file));
  let s = {};
  let error = null;
  try {
    s = stats(file);
  } catch (err) {
    error = String(err.message || err);
  }
  items.push({
    name,
    file: rel,
    bytes: fs.statSync(file).size,
    group: dirs[0] || '',
    subgroup: dirs.slice(1).join(' / '),
    hasForma: fs.existsSync(file.replace(/\.glb$/i, '.forma')),
    error,
    ...s,
  });
}

const manifest = {
  generatedAt: new Date().toISOString(),
  count: items.length,
  totalBytes: items.reduce((n, i) => n + i.bytes, 0),
  items,
};

fs.writeFileSync(OUT, JSON.stringify(manifest, null, 2));
console.log(`✓ ${items.length} 个 GLB → ${path.relative(process.cwd(), OUT) || OUT}`);
const bad = items.filter((i) => i.error);
if (bad.length) console.log(`⚠ ${bad.length} 个解析失败: ${bad.map((b) => b.name).join(', ')}`);
