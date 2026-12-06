# GLB 资产画廊（本地预览工具）

扫描资产目录下所有 `.glb`，并排浏览、放大细看。

两种用法：

| | 命令 | 说明 |
|---|---|---|
| **原生 App**（推荐） | `bash viewer/mac/build-app.sh` → 双击 `viewer/dist/GLB Viewer.app` | 1.5 MB 单个 .app，无需服务、离线、双击 .glb 直接打开 |
| 浏览器 | `node viewer/serve.mjs` → http://localhost:5173/viewer/ | 改前端代码时热刷新方便 |

两者共用同一套 UI：`viewer/index.html` + `viewer/style.css` + [model-viewer](https://github.com/google/model-viewer) 4.4.0（已 vendor 到 `vendor/`，Apache-2.0）。

## 视觉风格：Persona 5

红/黑/白三色、斜切面板、纸片拼贴、半调网点、Anton 标题字 —— 全部是纯 CSS（`style.css`），
没有截图素材，也不联网：

- 顶部红色斜切铭牌 + 红色跑马灯条 + 半调网点背景 + 角落红块/网点旗
- 卡片：黑色硬边 + 红色硬投影 + 轻微旋转（拼贴感），悬停摆正并抬起，左上红角标、左下大编号
- 控件：斜切双边框按钮（hover 变红）、红底 `.forma` 斜印章、虚线下统计栏
- 大图：黑底 + 红色放射光 + 巨号标题（红偏移描边）+ 红色斜切翻页箭头 + 打开时的 cut-in 动效
- `◐` 切换 Persona 5 的「白菜单」变体（`?theme=light` 也能直接预览）
- 字体：Anton（OFL，18 KB，vendor 在 `vendor/anton-latin-400.woff2`）+ 系统中文字重
- 侧边/底部留白处有巨型镂空水印 `GLB ARCHIVE`，`prefers-reduced-motion` 下自动关动效

## 原生 App

```bash
bash viewer/mac/build-app.sh        # 需要 Xcode Command Line Tools 里的 swiftc
open "viewer/dist/GLB Viewer.app"
ln -s "$PWD/viewer/dist/GLB Viewer.app" ~/Applications/   # 加到启动台/程序坞（可选）
```

- **打开文件**：⌘O 选目录（或直接选一个 .glb）；把文件夹 / .glb 拖进窗口；`open -a "GLB Viewer" <目录|文件>`
- **Finder 双击 .glb**：已注册为 .glb 的 Alternate 查看器 —— 若目标在当前目录内，直接跳到大图，不重新扫描
- **⌘R** 重新扫描当前目录，**⌘Q** 退出，**⌘M** 最小化
- 记住上次打开的目录（`UserDefaults: local.piforma.glbviewer.lastRoot`）

**为什么不需要服务器**：App 用 WKWebView 加载内置页面，通过自定义 scheme `glbviewer://` 直接读磁盘 ——
`glbviewer://local/index.html` 出页面、`glbviewer://local/manifest.json` 出现场扫描结果、
`glbviewer://local/assets/<相对路径>` 出模型（同源，因此绕开了 `file://` 的 CORS 限制）。
目录穿越在 `SchemeHandler` 里做了前缀校验。

App 是用 ad-hoc 签名（`codesign -s -`）出来的本地包，第一次打开若被 Gatekeeper 拦：
右键 → 打开，或 `xattr -dr com.apple.quarantine "viewer/dist/GLB Viewer.app"`。
换机器/换架构重建即可（脚本按 `uname -m` 选 target）。

```
viewer/
├── mac/app.swift          # AppKit + WKWebView 外壳、scheme handler、GLB 目录扫描（约 400 行）
├── mac/make-icon.swift    # 程序化生成 AppIcon.icns
├── mac/build-app.sh       # 打包 → viewer/dist/GLB Viewer.app
├── index.html             # 画廊 UI（App / 浏览器双模式）
├── style.css              # Persona 5 皮肤（红/黑/白、斜切、半边网点）
├── build.mjs              # 浏览器模式：扫描 → manifest.json
├── serve.mjs              # 浏览器模式：零依赖静态服务器
├── manifest.json
└── vendor/                # model-viewer 4.4.0 + Anton 字体（均含 LICENSE）
```

## 界面

- **网格**：每个卡片自动取景（不同尺寸的模型都能看清），悬停缓慢自转
- **搜索 / 分类 chips / 排序**：名称、面数、文件体积、包围盒体积
- **卡片信息**：三角面数、文件大小、真实尺寸（米，来自 accessor 的 min/max）、是否有配套 `.forma`
- **点击**：大图模式 —— 拖拽旋转、滚轮缩放、`←` `→` 切换、`R` 重置、`Esc` 关闭、`⧉ 路径` 复制绝对路径
- **主题**：`◐` 明暗切换（记忆在 localStorage）
- 深链接：`#SimpleBed` 直接打开某个模型

App 模式下 manifest 只带文件名和体积，面数/尺寸由页面读 GLB 头（JSON chunk）即时补全，
后台 6 路并发解析，解析完就地更新卡片，不重建已加载的模型。


## manifest.json 是怎么来的

`build.mjs` 直接读 GLB 的 JSON chunk（不解码二进制、不依赖 three.js）：

```json
{ "name": "SimpleBed", "file": "GameAssets/.../SimpleBed.glb",
  "bytes": 23476, "tris": 280, "verts": 600,
  "dims": [1.44, 0.8, 2.18], "materials": 4, "images": 0,
  "extensions": [], "generator": "forma-core 0.4", "hasForma": true }
```

面数按 `primitive.mode==4` 累计（有 `indices` 用 index 数 / 3，否则用顶点数 / 3），
尺寸取所有 `POSITION` accessor 的 `min`/`max` 合成包围盒。

## 想更进一步

- 单模型深挖材质/动画：`git clone https://github.com/donmccurdy/three-gltf-viewer` 后本地 `npm i && npm run dev`
- 校验 PBR 是否正确：Khronos 官方 [glTF-Sample-Viewer](https://github.com/KhronosGroup/glTF-Sample-Viewer)
- 命令行体检/压缩：`npx @gltf-transform/cli inspect "GameAssets/**/*.glb"`、`optimize --compress draco`
