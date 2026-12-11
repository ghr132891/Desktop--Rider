# Desktop Rider · Windows 客户端

把网页原型装进 Electron，加上三件系统能力：

1. **一键设为系统壁纸**：按每台显示器的真实分辨率渲染当前设计，分别设置（`IDesktopWallpaper`，Windows 8 以上的多显示器壁纸接口）。
2. **桌面层**：悬浮人物的各份副本、桌面文字等"画在人物之上"的模块，渲染成一张透明 PNG，由一个透明、点击穿透的窗口显示，并挂到 Explorer 的壁纸宿主窗口下——在壁纸之上、桌面图标之下（Wallpaper Engine / Lively 的 WorkerW 方案）。
3. **动态壁纸**：网页侧 `modules/live.js` 导入的视频连同按显示器分辨率算好的分区几何一起发给客户端，桌面层窗口用 canvas 按同样的多边形裁切实时播放（间隙颜色一起画出），悬浮人物与桌面文字叠在其上；系统壁纸设为视频静帧，客户端不运行时桌面仍有图。重启后从 `layers.json` 恢复并继续播放。
4. **托盘与开机启动**：关闭窗口即隐藏到托盘；开机启动用 `--hidden` 静默拉起并恢复上次的桌面层。

目标系统：Windows 11（先行适配），Windows 10 1703 以上也应可用（同一套 API）。本客户端在 macOS 上编写；系统相关的部分由 GitHub Actions 在真实 Windows 上验证（见「验证」）：Windows Server 2025（Windows 11 24H2 内核）走 Progman 分支、Windows Server 2022（Windows 10 内核）走 WorkerW 分支，两者都确认了按显示器设壁纸、桌面层窗口成为壁纸宿主的子窗口并铺满显示器、重启恢复与清理。Win11 客户端版的托盘、开机启动等交互仍建议真机过一遍。

## 运行（Windows）

需要 Node.js 20 以上。

```bash
cd client/windows
npm install
npm start
```

网页从客户端内置的回环地址静态服务器加载（与 `tools/serve.py` 等价，Worker 与 WASM 需要 http 协议）。侧栏会多出「应用到桌面」：列出显示器，点击某一台即渲染并应用；「应用到所有显示器」逐台处理；「开机启动」开关写入系统登录项。

打包：

```bash
npm run dist
```

生成 `dist/DesktopRider-<版本>-x64.exe`（NSIS 安装包）与便携版。网页文件（`index.html`、`*.js`、`assets/`、`vendor/`、`modules/`）作为 `resources/web` 一起打进去，运行时不依赖仓库目录。

## 结构

| 文件 | 作用 |
| --- | --- |
| `main.js` | Electron 主进程：静态服务器、主窗口、托盘、登录项、IPC；每台显示器一个桌面层 / 人物窗口；响应屏幕插拔和布局变化，完整设计记录独立于活动窗口保存 |
| `preload.js` | `window.desktopRider`：`monitors / applyWallpaper / clearLayer / layers / getSettings / setSettings / onStatus` |
| `lib/server.js` | 回环静态服务器，只服务网页根目录，拒绝越界路径；`routes` 把 `/client/`、`/data/` 映射到客户端目录与数据目录；`api` 钩子接外部 AI 接口 |
| `lib/native.js` | 调起 `native/bridge.ps1` 并解析 JSON；参数全部作为 PowerShell 参数传递，不拼接字符串 |
| `lib/display-geometry.js` | 原生物理像素与 Electron DIP 坐标转换：核对显示器中心、范围和缩放，计算人物窗口及拖动后的保存位置，不依赖显示器枚举顺序；人物移动固定请求矩形的宽高，避免分数缩放下窗口尺寸读回误差反复累积 |
| `native/bridge.ps1` | Windows PowerShell 5.1 脚本，`Add-Type` 内嵌 C#：`IDesktopWallpaper`（枚举显示器、设壁纸）、`EnumDisplaySettings`（物理分辨率与位置，不受 DPI 虚拟化影响）、WorkerW 查找、`SetParent` / `SetWindowPos`、线程级每显示器 DPI 感知 |
| `layer.html` | 桌面层窗口页面（由回环服务以 `/client/layer.html` 提供，媒体文件走 `/data/`，与网页同源，因此能加载 Worker / WASM / 模型）：`?img=` 透明叠加 PNG；`?live=` 时按几何方案播放分区视频，带 `person` 时加载 `portrait.js` + `live-person.js` 逐帧分割人物、用学习到的背景遮盖原位、把移动的人物画到各副本位置；`?clips=` 时逐帧绘制图层视频（位置、旋转、翻转、圆角、滤镜、混合模式、人物上下）；`?lyrics=` 时用 `?lib=` / `?css=` 指向的共享渲染器 `lyrics-view.js` / `lyrics-view.css`（网页根目录，打包时随 web 资源一起）显示桌面歌词，主进程通过 `__setLyrics` / `__setMedia` 推送歌词与播放位置。只要有视频，整页就在一块 canvas 上合成 |
| `lib/power.js` | 桌面层视频的节能决策（纯函数）：锁屏、休眠始终暂停；桌面被全屏 / 最大化窗口遮住、电池供电时按「节能暂停」设置暂停 |
| `lib/lyrics.js` | 桌面歌词：曲目匹配，以及 QQ音乐（`musicu.fcg` GetPlayLyricInfo 的逐字 QRC，回退到 base64 LRC 接口）与网易云音乐（逐行 LRC + 翻译）的公开接口（非官方、无需登录，接口可能变动；`fetch` 可注入以便单元测试）；解析交给网页根目录的 `lyrics-view.js`，预览与桌面层解析结果一致 |
| `lib/qrc.js` | QQ音乐 QRC 逐字歌词解密：QQ 自己的 DES 变体（两处 S 盒与标准不同，普通 3DES 库解不出）三趟 ECB + zlib，移植自开源实现并用其测试向量核对；单元测试里再做加密 → 解密 → 解析的闭环 |
| `mascot.html` / `preload-mascot.js` | 萌版人物窗口：置顶、无边框、透明，整窗点击穿透，指针落在人物头 / 身 / 气泡上时经预加载桥把命中状态发给主进程切换 `setIgnoreMouseEvents`；拖人物即移动窗口；主进程推送指令、音乐状态、节能暂停。渲染用 web 根的 `mascot-view.js` / `mascot-view.css` |
| `lib/live.js` | 校验网页侧发来的动态壁纸数据（视频字节、容器类型、每块分区的多边形与目标矩形） |
| `../../modules/client.js` | 网页侧模块，只有在 `window.desktopRider` 存在时注册 |
| `test/lib.test.cjs` | 单元测试（任何系统）：参数构造、句柄转换、JSON 解析、静态服务器 |
| `test/restore.test.cjs` / `test/display-geometry.test.cjs` | 模拟不同分辨率 / 缩放、负坐标、主屏切换与插拔，检查窗口重建、离线记录保留、删除竞争、加载 / 挂接失败后的重试，以及人物拖动坐标和保存恢复 |
| `test/desktop-pixels.cjs` / `test/desktop-pixels.test.cjs` | 从真实桌面截图采样叠加图中的不透明文字像素，与原壁纸对照，识别“窗口可见但文字没有实际显示”；单元测试覆盖坐标、遮挡与采样边界 |
| `test/mascot-bounds.cjs` | 仅 Windows：在每块已连接显示器创建真实 Electron 透明人物测试窗口，执行 100 次静止更新及 120 次往返移动，检查 DIP / 原生物理尺寸不持续膨胀、渲染缩放与所在屏幕一致；可独立运行，也由 `test/windows.cjs` 调用。只覆盖当前实际连接的缩放组合，报告会注明单屏或无混合缩放的限制 |
| `test/video-fixture.cjs` | 在独立、临时的软件渲染 Electron 宿主生成测试 WebM，避免本机 GPU 路径画布录制为空；被测客户端保持正常 GPU 设置，仍走真实导入、播放、画面变化与人物分割检查 |
| `../../tools/verify-mascot-desktop.cjs` | 浏览器加载真实 `mascot.html` 与共享渲染器，验证 150% / 200% 人物尺寸、拖动事件顺序、按住时命中判断及释放清理；模拟预加载桥，不代替原生窗口移动测试 |
| `test/smoke.cjs` | 用 Playwright 启动真实 Electron：页面加载、桥存在、显示器列表、非 Windows 下应用失败并提示 |
| `test/windows.cjs` | 仅 Windows：真实调用 `bridge.ps1`，应用到主显示器后用 `IDesktopWallpaper` 与 Win32 回查壁纸文件、桌面层窗口的父窗口与矩形；再把左侧分区画面推出露白，分别以间隙色、本机扩图、重新开启不露白应用，用 `nativeImage` 读系统正在显示的 PNG 左缘像素核对填充结果；动态壁纸步骤里人物悬浮是开着的，所以播放方案带 `person`：确认层窗口在 90 s 内产出多帧人物遮罩且无错误（真机上应看到人物在桌面视频里动）；再录一段颜色循环的 WebM 加为人物之上的视频图层并应用，读层窗口画布确认图层中心逐帧变化、旁边壁纸不变；再把主窗口最大化遮住桌面，确认层窗口被判定为 covered、所有视频暂停且画布不再重绘，还原窗口后恢复播放；再打开萌版人物并应用，确认出现置顶的人物窗口（Win32 回查可见且有尺寸）、页面骨架就绪，并通过 `mascot-api.json` 里的令牌调用本机 HTTP 接口：无令牌 401、事件流收到指令触发的 emote、状态接口返回骨架、`say` 指令出现在气泡里；再启用手动 QRC 歌词（卡拉 OK 模式）并应用，读层窗口 DOM 确认共享渲染器与样式表已从 web 根加载、三句按自身时钟循环、某个字处于逐字填充中、字号为显示器高度的 5%、颜色与点亮色正确（运行器没有媒体会话，跟随播放的路径见真机清单）；再导入独立软件录制宿主生成的 WebM 作为动态壁纸，确认层窗口真的在解码并逐帧绘制，重启后恢复并继续播放，清理、还原原壁纸；整屏截图与 `report.json` 写到 `test/out/` |
| `test/screenshot.ps1` | 以每显示器 DPI 感知线程截取整个虚拟屏幕，输出物理像素的左上角及宽高，供桌面像素断言与 CI artifact 使用 |
| `../../.github/workflows/windows.yml` | GitHub Actions：在 `windows-2025`（Win11 24H2 内核）与 `windows-2022` 上跑全部测试并上传截图；另一个任务产出 x64 安装包 |

分割线为弧形 / 波浪时方案里的多边形最多 50 个点（校验上限 128）；换成自己图片的分区不在播放方案里，层页面把静帧 PNG 铺在底下，那块就显示静帧。萌版人物：`apply` 的 `mascot` 载荷经 `checkMascot` 校验后，每台显示器开一个 `mascot.html` 窗口（脚下位置、大小来自样式），`mascots.json` 记录以便重启恢复；主进程每 0.4 s 把歌词控制器的播放位置换算成当前句、进度与"能量"（字数 / 时长）推给窗口，锁屏 / 休眠时暂停。外部 AI 接口挂在回环静态服务上（`lib/server.js` 的 `api` 钩子）：`/api/mascot/command|state|rig|events`，令牌随机生成写在 `%APPDATA%\desktop-rider-windows\mascot-api.json`，详见 `docs/mascot-api.md`。桌面歌词：只要有层窗口开着歌词，主进程就起一个常驻的 `bridge.ps1 -Command watch-media` 进程，每 250ms 通过 WinRT 的 `GlobalSystemMediaTransportControlsSessionManager` 读取系统媒体会话（QQ音乐、网易云音乐、Spotify、浏览器等凡是向 Windows 媒体控件报告曲目的播放器），曲目 / 状态 / 位置变化时输出一行 JSON；曲目变化后按歌名 + 歌手在所选歌词站（`lib/lyrics.js`：网易云音乐、QQ音乐，或先 QQ 后网易云）搜索并取 LRC（含翻译），缓存后推给层窗口；媒体状态与位置每 250ms 检查一次，层窗口按系统时间线的更新时间插值，避免重复位置快照造成回跳。切歌时先清除旧歌词，再等待新歌取词；旧请求不能覆盖后续曲目或重新配置的歌词。手动 LRC 模式也跟随播放器位置；没有媒体会话时层窗口用自己的时钟循环。节能：每个有视频的层窗口由一个常驻的 `bridge.ps1 -Command watch` 进程每秒检查该显示器的桌面是否被可见、未最小化、未 cloaked、非点击穿透的顶层窗口最大化或整幅覆盖（排除 Progman / WorkerW / 任务栏等外壳窗口），状态变化时输出一行 JSON；主进程结合 `powerMonitor` 的锁屏 / 电池 / 休眠事件由 `lib/power.js` 决定是否暂停，并调用层页面的 `window.__setPaused`。层页面只在视频出新帧时重绘（`requestVideoFrameCallback`），暂停时零重绘。逐帧人物提取：预览里的算法在 `live-person.js`（网页根目录，随 web 资源打包）里有一份独立实现供层窗口使用——每帧 384 px 分割、70/30 时域平滑、三张 alpha 图、以补全底图初始化并向无人区域学习的背景板；层窗口合成顺序为 静帧 → 分区视频 → 遮盖块 → 人物之下的视频层 → 移动副本 → 叠加 PNG → 人物之上的视频层。图层模块的视频层（最多 6 个）作为 `clips` 一起交给客户端：每个视频写成 `<key>-clip-<n>-<stamp>.<ext>`，层页面按方案在同一块画布上逐帧绘制——静帧壁纸、动态壁纸分块、人物之下的视频层、叠加 PNG、人物之上的视频层——变换、圆角、滤镜与混合模式与预览一致（混合模式以画布里的内容为底）。

渲染分层由网页侧 `wallpaperCanvas(s,width,{layers})` 提供：`background`（壁纸 + 人物之下的模块）设为系统壁纸，`overlay`（透明：人物副本 + 人物之上的模块）给桌面层；两者叠加与导出 PNG 逐像素一致（`tools/verify-client.cjs` 校验）。没有任何悬浮内容时不创建桌面层。

## 桌面层的工作方式与边界

- 应用时向 `Progman` 发送 `0x052C`，Explorer 会生成壁纸宿主 `WorkerW`；Windows 11 24H2 的图标视图与壁纸 `WorkerW` 也可能同为 `Progman` 的子窗口。桥会设置 `WS_CHILD`、清除 `WS_POPUP` 后执行 `SetParent`，并将层放在图标视图之下、系统壁纸之上；直接放在 `Progman` 最底部会被壁纸挡住。桥返回实际宿主（`workerw` / `progman`），拆离时恢复原窗口样式。
- 桌面层保留逐像素透明和 `setIgnoreMouseEvents(true)`，不在任务栏与 Alt-Tab 出现。挂接后，若窗口没有 `WS_EX_LAYERED`（有 GPU 时 Chromium 走 DirectComposition，不会设置它），桥会加上该样式并把全局 alpha 初始化为 255；否则可能出现 Chromium 已绘制、Win32 也报告可见，但实际桌面没有内容的情况。全局 alpha 为 255 不会把 PNG 的透明区域变成不透明。窗口已经带 `WS_EX_LAYERED` 时（无 GPU 的机器，如 CI 运行器，Chromium 自己用 `UpdateLayeredWindow` 绘制）桥不碰它：对这种窗口调用过 `SetLayeredWindowAttributes` 后，`UpdateLayeredWindow` 会一直失败，桌面层会变成空白（CI #46 就是这样失败的）。
- 原生桌面桥与导出的设计使用物理像素；Electron 窗口位置、大小和系统鼠标位置使用 DIP。客户端匹配每块屏幕的两种坐标后创建窗口，人物大小也按缩放换算，拖动保存时再转换回相对该屏的物理像素。不能直接把虚拟桌面起点除以缩放比例；混合缩放下，即使是 100% 的副屏也可能有不同的 DIP 起点。人物按住期间使用系统鼠标的绝对 DIP 位置计算位移，避免窗口移动或跨缩放边界时渲染器坐标变化导致自行漂移。
- 人物移动缓存客户端请求的完整矩形，以固定宽高调用 `setBounds`，鼠标位置不变时跳过窗口更新，松手时也保存请求矩形。Electron 33 的 `setPosition` 会先读回当前 DIP 尺寸再写入；125% 等分数缩放下，透明且不可调整大小的窗口读回值可能向上取整，反复移动便把舍入误差累积成窗口膨胀，表现为人物按住后自行偏移。不能把 `getBounds()` 的读回值继续用作下一次移动或持久化的尺寸基准。
- 插拔屏幕、改变分辨率 / 缩放或更换主屏后，客户端自动关闭离线屏幕的活动窗口，按新几何重建受影响的桌面层和人物窗口，使 Chromium 使用正确的渲染缩放；不变屏幕不重建。应用、清理和重建串行执行，短时间的显示事件合并处理；原生与 Electron 枚举尚未一致或挂接暂时失败时，最多再尝试两次，失败窗口会清理，保存记录仍保留。已导出的 PNG 与视频方案继续使用；需要按新分辨率重新导出设计内容时，再点「应用」。
- 视频用 `requestVideoFrameCallback` 在新帧到达时重绘 canvas；主进程关闭渲染后台节流和原生遮挡判断，避免图标后面的窗口停画。视频文件写在 `%APPDATA%/desktop-rider-windows/desktop/`，每台显示器只保留最新一份。Explorer 重启（例如资源管理器崩溃）后宿主窗口失效，需要重新应用。
- 系统壁纸由 Windows 自行持久化；客户端重启只恢复桌面层窗口（读取 `%APPDATA%/desktop-rider-windows/desktop/layers.json`）。
- 断开的显示器暂不创建桌面层或萌版人物窗口，但其 `layers.json` / `mascots.json` 记录会保留；运行中接回后自动恢复，重新启动时也会恢复在线屏幕。更新其他显示器不会覆盖离线记录。删除操作只移除指定显示器的记录；面板清理仍作用于当前枚举到的显示器，托盘隐藏仍作用于活动桌面层。
- 不修改注册表以外的系统设置；开机启动使用 Electron 的登录项接口（`HKCU\...\Run`）。
- `SetParent` 失败时桥脚本会带 Win32 错误码报错，而不是静默继续。以管理员身份运行并不影响：CI 任务本身就是高完整性进程（`elevated=True`，与资源管理器同一会话），桌面层照样挂到了 WorkerW / Progman 之下。

## 验证

运行器测不到的部分（托盘实际交互、登录时自动启动、锁屏 / 电池暂停、多显示器、性能）见 [REAL-DEVICE-TEST.md](REAL-DEVICE-TEST.md)，按编号在 Win11 真机上过一遍。

```bash
npm test                # 单元测试、歌词同步、多屏恢复 / 拖动和桌面像素判定回归（任何系统）
npm run smoke           # Electron 启动烟测、设置面板与托盘勾选同步（任何系统）
node test/windows.cjs   # 仅 Windows：真调用桥、回查系统状态、截图
node test/mascot-bounds.cjs # 仅 Windows：独立验证当前各屏幕的原生人物移动尺寸
node ../../tools/verify-mascot-desktop.cjs # 浏览器侧人物缩放与指针生命周期；需已配置 Playwright / 浏览器
```

`test/mascot-bounds.cjs` 使用独立临时数据目录，只创建自己的测试窗口，不改壁纸或登录项；独立运行时报告写到 `test/out/mascot-bounds-report.json`，可用 `DESKTOP_RIDER_OUT` 指定目录。`test/windows.cjs` 则会临时应用测试壁纸与图层，在结束时还原原壁纸；文字可见性断言要求测试文字区域没有其他窗口遮挡，被遮挡会报错，不能据此判定产品显示成功。GitHub 运行器没有 GPU，Chromium 用 `UpdateLayeredWindow` 绘制桌面层，整屏截图里从来没有这个分层窗口（CI #49 用修复前的挂接算法重试也一样，而 `PrintWindow` 能取到文字）；所以在运行器上这条断言只降级为 `::warning`，真机上仍是错误。断言失败时测试会额外记录 Chromium 的 `capturePage`、`PrintWindow`、窗口样式和旧算法重挂的结果（`test/layer-diagnostics.ps1`，仅测试用）。

2026-11-04 修复托盘设置不同步：菜单原先只在启动或点击托盘选项时重建，面板经 IPC 修改设置后仍显示旧勾选。现在统一在 `setSettings()` 保存成功后刷新菜单。烟测通过真实面板、IPC 和 Electron 菜单验证「开机启动」「节能暂停」反复开关及两项互不覆盖，也检查托盘选项原有行为。测试使用独立临时数据目录，并替换系统登录项接口以避免修改当前用户的开机启动；真实托盘鼠标交互及注销后自启动仍按真机清单验证。

2026-11-04 当时在 Windows 本机通过 15 项客户端单元测试及扩展后的 Electron 烟测；未重新运行完整桌面桥集成测试。

2026-11-08 修复离线显示器恢复记录丢失：旧逻辑按活动窗口重写记录，副屏离线期间启动后，会丢掉副屏的桌面层和萌版人物；全部屏幕离线时还会清空桌面层记录。现在完整记录独立于活动窗口保存，启动恢复不回写临时状态，应用设计与人物拖动只更新目标显示器，明确删除时才移除该记录。保存使用不可变快照和按文件串行写入，恢复快照中已被删除或更新的项会跳过，避免旧操作覆盖新状态。

2026-11-08 当时 `test/restore.test.cjs` 包含 10 项回归：双屏/单屏/全离线及重连、主屏更新与人物拖动保留副屏、在线和离线记录的明确删除、旧保存与恢复期间删除的竞争。在 Windows 上 25 项测试与 Electron 烟测通过；另用真实 Electron 主进程、窗口和文件读写，模拟显示器枚举与原生挂接，完成五阶段断连/重连验证。当时尚未完成实体拔插与混合缩放；后续结果见下方 2026-11-22 记录。旧版本已经丢失的记录无法由本次修复自动找回，需要重新应用对应设计。

2026-11-08 修复真实播放器的桌面歌词同步：QQ音乐 22.13 曾在进度正常前进时一直报告 `Changing`，原先因此不显示歌词。现在仅对 QQ音乐且曲目、时长、位置有效，控制信息明确为「可以暂停、不能播放」时推断播放，保留原始状态和 `playingInferred` 诊断；其他播放器和空闲状态不套用此兼容规则。媒体桥复用会话管理器并每 250ms 检查状态，保留 UTF-8 BOM；传输按 UTF-8 流解码，避免中文曲名跨数据块损坏。

换曲或退出会立即清除旧歌词、逐字元素及索引；异步取词结果同时校验曲目、来源和请求身份，防止快速来回切歌或重新配置后被旧请求覆盖。播放时以有效的系统时间戳补偿延迟，重复快照保持同一时间基准；暂停不补偿，沿用旧快照恢复时从恢复时刻开始，换曲清除旧基准。手动歌词在无媒体会话时仍自行循环。

新增 `test/media.test.cjs` 和 `test/lyrics-sync.test.cjs`，覆盖异常状态边界、中文流解码、真实控制器与共享渲染器、旧请求竞争、换曲清空、暂停和时间戳边界；2026-11-08 当时共 44 项测试及 Electron 烟测通过。真实 QQ音乐的复测与测量边界见 [真机清单第 7 节](REAL-DEVICE-TEST.md#7-桌面歌词运行器没有播放器跟随播放只能真机测)。在线取词耗时与已有歌词的状态/位置响应分别记录，不能承诺网络请求必在 1 秒内完成。

2026-11-22 修复实体双屏测试发现的人物偏位、运行中显示变化未更新，以及桌面层文字不可见。人物采用物理像素 / DIP 双向换算，拖动改以系统鼠标位置为基准；进一步定位到 Electron 33 `setPosition` 在 125% 下反复读回、写入取整尺寸，会使透明人物窗口逐次增大。现在缓存请求矩形，移动只改变位置并固定宽高，静止更新直接跳过，松手保存请求值，避免跨次拖动及重启继续累积误差。单元测试模拟尺寸读回偏大；另用 `test/mascot-bounds.cjs` 检查真实窗口，以免模拟对象掩盖 Electron 的原生取整行为。

显示变化自动重建受影响的窗口并保留完整设计记录，应用 / 删除 / 重建共用串行队列，失败可有限重试。降低分辨率后，超界人物宿主临时约束到所属屏幕，保留原设计位置，恢复原分辨率后恢复原位置。桌面桥补齐真实子窗口样式、图标与壁纸之间的层级及全局 alpha 初始化，保留逐像素透明。`test/windows.cjs` 增加子窗口样式、alpha 和层级检查，并直接采样整屏截图中的文字像素；仅检查 HWND 可见、矩形正确或页面已解码，不能证明内容出现在桌面。

最终在本机 Win11（10.0.26200）通过 78 项客户端测试、Electron 烟测、完整 `test/windows.cjs`，以及浏览器 `verify-mascot`、`verify-mascot-desktop` 回归。真实窗口移动回归分别覆盖 125% / 100% 和 150% / 100%，每屏各 100 次相同目标及 120 次往返，尺寸不累计增长；用户确认 A 屏拖动和按住静止正常，B 屏此前也确认正常。实体主屏切换、不同分辨率下的层窗口及 DPR、刷新后应用到所有屏、缩小分辨率时人物收回与恢复原位置均有实测记录。真实桌面文字在 150% 下 497/497、125% 下 452/452 个采样点匹配；视频播放、遮挡暂停 / 恢复、歌词、人物接口、动态分割、重启恢复及移除检查均通过。

完整集成测试同时修正两处夹具问题：本机默认 GPU 路径的画布录制得到空文件，现由独立软件宿主生成视频，被测客户端仍保持正常 GPU；歌词原 6 秒观察窗口短于夹具 7.5 秒循环，现观察最多 12 秒，收齐三句与逐字填充证据即结束。所有原行为断言保留。测试窗口和服务已退出，原壁纸及显示设置已与基线核对一致。本地报告为 `.test-results/real-multi-monitor-2026-11-22/windows-pass/report.json`，其余证据和未覆盖范围见 [真机清单第 5 节](REAL-DEVICE-TEST.md#5-多显示器运行器只有一块屏)。本次为 Win11 Progman 真机结果；Windows 10 WorkerW 分支仍由后续 CI 验证。锁屏、睡眠等系统恢复测试按约定留到最后。

仓库根目录另有 `node tools/verify-client.cjs`，用假的 `window.desktopRider` 在普通 Chromium 中验证网页侧模块与分层渲染。

Windows CI 在推送到 `main` 或更新拉取请求时，检查客户端代码、根目录的 JS/CSS、`index.html`、`modules/`、`assets/`、`vendor/` 及工作流自身的改动；仅修改根目录或本目录的 `README.md` 不触发。2026-11-04 修复了共享渲染器（`lyrics-view.*`、`mascot-view.*`、`live-person.js`）修改不触发 CI 的问题，并补齐拉取请求对抠像脚本、后台处理脚本和资源目录的覆盖。两种事件使用一致的路径清单；新增共享文件时需同时核对 `package.json` 的 `extraResources` 打包清单。

**没有 Windows 机器时**：推送到 `main`（或手动触发 Actions 里的 "Windows client"）后，GitHub 的 Windows 运行器会跑完上面三项。运行器带交互桌面且 Explorer 在运行，所以 `bridge.ps1` 是真的在设壁纸、挂桌面层；`windows-2025` 走 Progman 分支，`windows-2022` 走 WorkerW 分支。每次运行的 artifact 里有应用前后的整屏截图（`desktop-<os>`）与 x64 安装包（`DesktopRider-windows-x64`）。它是 Windows Server 而非 Win11 客户端版，托盘与开机启动的交互还是要在真机上看。

Windows 真机上建议按顺序检查：显示器列表与分辨率是否正确 → 应用后壁纸是否按屏幕变化 → 开启人物悬浮再应用，人物是否出现在图标之下、能否被图标遮挡、点击是否穿透到桌面 → 退出后重开是否恢复桌面层 → 开机启动。
