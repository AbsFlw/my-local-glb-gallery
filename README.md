# my-local-glb-gallery

> 本地 GLB 资产画廊 —— 原生 macOS App + 浏览器模式，Persona 5 风格 UI。
> 扫描一个文件夹里的 `.glb`，并排浏览、悬停自转、点开放大，顺手读出面数 / 体积 / 真实尺寸 / 材质 / 动画。

![网格](docs/screenshot-grid.jpg)

![大图](docs/screenshot-detail.jpg)

## 特性

- **不开服务**：原生 App 用 `WKWebView` + 自定义 scheme 直接读磁盘，1.5 MB、离线可用、不占端口
- **两种模式**：`GLB Viewer.app`（双击即用）或 `node viewer/serve.mjs`（改前端时热刷新）
- **Finder 集成**：注册 `.glb` 查看器，双击直接定位到那个模型；支持把文件夹/模型拖进窗口
- **卡片信息**：三角面数、文件体积、包围盒真实尺寸（米）、材质/贴图/动画、是否有配套 `.forma`
- **不解析二进制**：只读 GLB 头里的 JSON chunk，18 个模型解析 < 50 ms
- **搜索 / 分类 / 4 种排序**，深浅两套主题（Persona 5 黑红版 / 白菜单版）
- **纯 CSS 皮肤**：红黑硬色、斜切面板、半调网点、硬投影拼贴，无图片素材、不联网

## 快速开始

### 用打包好的 App

从 [Releases](../../releases) 下载 `GLB-Viewer-1.0.0-macos-arm64.zip`，解压后双击。
（本地 ad-hoc 签名，首次打开若被 Gatekeeper 拦：右键 → 打开）

### 自己构建

```bash
git clone https://github.com/AbsFlw/my-local-glb-gallery.git
cd my-local-glb-gallery
bash viewer/mac/build-app.sh          # 需要 Xcode Command Line Tools (swiftc)
open "viewer/dist/GLB Viewer.app"
```

### 浏览器模式

```bash
node viewer/serve.mjs                 # → http://localhost:5173/viewer/
node viewer/serve.mjs 8080            # 换端口
```

```bash
# 仓库不含示例资产，浏览器模式需要有 GameAssets/ 目录（软链到你自己的模型目录即可）
ln -s ~/path/to/models GameAssets
```

> 浏览器模式必须走 http，不能双击 `index.html` —— `file://` 下浏览器禁止加载 GLB。
> 原生 App 没有这个限制，就是它存在的理由。

## 用法

| 操作 | 说明 |
|---|---|
| ⌘O / `📂 打开文件夹` | 选目录，或直接选一个 `.glb` |
| 拖放 | 文件夹或 `.glb` 拖进窗口 |
| `open -a "GLB Viewer" <目录\|文件>` | 命令行打开 |
| ⌘R / `⟲` | 重新扫描当前目录 |
| 点击卡片 | 大图：拖拽旋转、滚轮缩放、`←` `→` 切换、`R` 重置、`Esc` 关闭 |
| `◐` | 切换黑红 / 白菜单主题 |
| `#模型名` | 深链接，例如 `glbviewer://local/index.html#SimpleBed` |

## 原理

```
GLB Viewer.app
└── WKWebView ── index.html + style.css + vendor/model-viewer.min.js
        │
        └── glbviewer:// 自定义 scheme（Swift 实现，见 viewer/mac/app.swift）
              ├── glbviewer://local/index.html          → .app 内置资源
              ├── glbviewer://local/manifest.json       → 递归扫描目录，现生成
              └── glbviewer://local/assets/<相对路径>    → 磁盘上的 .glb
```

三条同源 → 没有 CORS 问题，也不需要 http 服务器。目录穿越在 `SchemeHandler` 里做了前缀校验。

面数和尺寸不靠解码：读 GLB 的 JSON chunk，按 `primitive.mode == 4` 累加三角形，
包围盒取所有 `POSITION` accessor 的 `min`/`max`。

## 目录结构

```
viewer/
├── mac/app.swift          # AppKit + WKWebView 外壳、scheme handler、目录扫描（含 --selftest）
├── mac/make-icon.swift    # 程序化生成 AppIcon.icns
├── mac/build-app.sh       # 一条命令出 .app
├── index.html             # 画廊 UI（App / 浏览器双模式）
├── style.css              # Persona 5 皮肤
├── build.mjs              # 浏览器模式：扫描 → manifest.json
├── serve.mjs              # 浏览器模式：零依赖静态服务器
└── vendor/                # model-viewer 4.4.0 (Apache-2.0) + Anton (OFL)
```

## 要求

- macOS 13+（当前只编 arm64 二进制，脚本按 `uname -m` 选 target）
- Swift 构建需要 Xcode Command Line Tools；浏览器模式只需要 Node

## 第三方

- [model-viewer](https://github.com/google/model-viewer) 4.4.0 — Apache-2.0（`viewer/vendor/model-viewer.LICENSE`）
- [Anton](https://fonts.google.com/specimen/Anton) — SIL Open Font License 1.1（`viewer/vendor/anton-OFL.txt`）

仓库不包含示例资产，第一次打开按 ⌘O 选一个放 `.glb` 的目录即可。
