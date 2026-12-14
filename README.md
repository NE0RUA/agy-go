<p align="center">
  <img src="docs/logo.png" width="108" height="108" alt="AGY Go Logo" />
</p>

<h1 align="center">AGY Go · NE0RUA 优化版</h1>

<p align="center">
  <b>Google <a href="https://github.com/google-antigravity/antigravity-cli">Antigravity CLI (<code>agy</code>)</a> 的 Android 手机客户端、离线本机运行环境与 HyperOS 4 / 高刷优化分支</b><br />
  <sub>Modified fork by <b>NE0RUA</b> based on <a href="https://github.com/Kailian5922/agy-go"><code>Kailian5922/agy-go</code></a> — Bundled Appine Debian 13, 120Hz LTPO &amp; thermal control, MIUIX progressive blur, live sidebar blur, predictive back toggle, Super Island Live Updates &amp; full GNU AGPL-3.0 compliance</sub>
</p>

<p align="center">
  <a href="https://github.com/NE0RUA/agy-go/releases/latest"><img src="https://img.shields.io/github/v/release/NE0RUA/agy-go?style=flat-square&color=5E81F4&logo=github" alt="Latest Release" /></a>
  <img src="https://img.shields.io/badge/Forked%20From-Kailian5922%2Fagy--go-6366F1?style=flat-square&logo=github" alt="Upstream" />
  <img src="https://img.shields.io/badge/Android-8.0%2B%20%7C%20arm64-3DDC84?style=flat-square&logo=android&logoColor=white" alt="Android 8.0+ arm64" />
  <img src="https://img.shields.io/badge/Appine-Debian%2013%20Bundled-2BB673?style=flat-square" alt="Appine Debian 13 Bundled" />
  <img src="https://img.shields.io/badge/Protocol-ACP%20%26%20MCP-8B5CF6?style=flat-square" alt="ACP & MCP" />
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-AGPL--3.0-lightgrey?style=flat-square" alt="AGPL-3.0" /></a>
</p>

> [!NOTE]
> **二次修改与开源合规声明（Secondary Modification Notice）**
> - **当前维护与二次修改**：[NE0RUA](https://github.com/NE0RUA)（仓库地址：[`https://github.com/NE0RUA/agy-go`](https://github.com/NE0RUA/agy-go)，修改日期：2026-12-14）。
> - **上游原项目**：[`Kailian5922/agy-go`](https://github.com/Kailian5922/agy-go)（GNU AGPL-3.0）。本仓库保留全部上游版权声明与第三方开源许可，并继续以 **GNU AGPL-3.0** 协议完整开源（详见 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) 与 [LICENSE](LICENSE)）。
> - **服务条款合规**：本优化版同样仅运行**未经修改**的 Google 官方 `agy` 二进制，遵循 [Antigravity Terms of Service §6](https://antigravity.google/terms/)。

---

> **English Summary:** **AGY Go (NE0RUA Optimized Edition)** is a performance- and UX-focused secondary modification of [`Kailian5922/agy-go`](https://github.com/Kailian5922/agy-go) for Android (`arm64-v8a`). On top of upstream features—unmodified official `agy` CLI over **Appine Linux (Debian 13 `trixie`)**, **Native Bionic**, **PRoot Ubuntu 24.04**, **ACP**, **SSH**, **MCP phone control (Shizuku Virtual Display + Accessibility)**, and the dual-form pixel pet (**极其喵**)—this fork adds **offline-bundled Appine Debian 13 runner + rootfs inside release APKs**, an independent **Predictive Back Gesture toggle**, **real-time Gaussian blur on sliding sidebars**, **MIUIX-style progressive edge blur**, **120Hz LTPO smart refresh rate & thermal hysteresis throttling**, **HyperOS 4 Super Island / Android 16 Live Updates**, and **block-cached streaming Markdown**.

---

## ✨ 本二次修改版核心优化与新增功能

1. **离线打包 Appine Linux（Debian 13 `trixie`）运行环境，彻底解决应用内下载/安装失败**
   - 构建脚本（`tooling/build-apk.sh --with-appine` / `runtime/build-appine.sh --with-rootfs`）与 GitHub Actions（`ci.yml` / `release.yml`）已配置为自动编译 `libappine_run.so` 并打包 SHA-256 校验的 `appine-debian13.tar.gz` 到 APK 内部。
   - 发布产物会在 CI 中通过 `unzip -Z1` 强制校验内置资产完整性，安装 APK 后即可本地直接导入启动 Debian 13，不再卡在在线拉取阶段；同时保留「原生运行」与「PRoot Ubuntu 24.04」一键切换兜底。
2. **预见式返回手势（Predictive Back）独立开关**
   - 新增持久化配置 `agy.predictiveBack`（默认开启），可在 **「设置 › 通用 › 预见式返回手势」** 或 **「设置 › 外观 › 视觉与性能 › 预见式返回手势」** 随时开启或关闭（也支持设置搜索直达）。
   - 关闭后禁用二级页面 20dp 左侧滑手势与跟手动画拦截，恢复标准系统返回过渡。
3. **侧边栏实时高斯模糊背景**
   - 左侧会话抽屉（`SessionsDrawer`）与右侧快捷面板（`QuickPanel`）启用 `SlidingGlass(..., liveBlur: true)`：手指刚滑出或拖拽过程中即可实时渲染高斯模糊背景，不再等到完全停稳后才加载模糊；完全收起时自动卸载 `BackdropFilter` 以保持零 GPU 占用。
4. **HyperOS 4 / 骁龙 8 Elite 性能与交互专项优化**
   - **MIUIX 风格上下渐进模糊**：新增 `app/shaders/progressive_blur.frag` 与 `ProgressiveBlur`，由页面滚动偏移驱动顶/底渐进模糊。
   - **120Hz LTPO 智能高刷与温控降载**：原生 `preferredDisplayModeId` + `Surface.setFrameRate` + `setFrameRateBoostOnTouchEnabled(true)`，静止 700ms 自动降频省电；结合 `PowerManager` 热状态与 30 秒滞回冷却自动退避高耗模糊，内置「性能与温控」设置页。
   - **HyperOS 4 超级岛 / Android 16 Live Updates 交互**：支持 `miui.focus.*` 焦点胶囊、锁屏认证审批（允许一次 / 拒绝 / 停止）、`RemoteInput` 快速回复与设置页 30 秒交互测试入口。
   - **流式 Markdown 分块缓存 & 续航修复**：长对话按顶层空行切分并用 `RepaintBoundary` 缓存历史块；默认采用 `frosted` 柔雾磨砂、透明 Edge-to-Edge 状态栏与 `PrismAurora` 静态首帧省电；修复 `WakeLock`/`WifiLock` 长持问题与悬浮窗原生 `FLAG_BLUR_BEHIND`。

---

## 📦 下载与安装（Download）

前往 **[NE0RUA/agy-go Releases](https://github.com/NE0RUA/agy-go/releases/latest)** 下载 Android `arm64-v8a` 安装包（Android 8.0+，免 Root，应用内「设置 › 关于 AGY Go › 检查应用更新」已指向本仓库）：

- **`agy-go-arm64.apk`（标准版，推荐）**：**已离线内置 Appine 引擎（`libappine_run.so`）与 Debian 13 (`trixie`) arm64 镜像**，安装即用完整 Debian 13 环境（Android 11+）；同时支持原生 Bionic 与按需下载 PRoot Ubuntu 24.04。
- **`agy-go-arm64-proot.apk`（全量离线版：Appine + PRoot）**：在已离线内置 Appine Debian 13 的基础上，额外离线打包完整 PRoot 与 Ubuntu 24.04 arm64 rootfs，双 Linux 容器全量开箱即用。

> 💡 如需自己 Fork / 二次推送并利用 GitHub Actions 云端自动出包（包含上述离线 Debian 13 环境），请直接查阅 **[GitHub 发布与云端打包操作指南](docs/GITHUB_RELEASE_GUIDE.md)**。

---

## 📸 实机界面预览（Screenshots）

| 极光主页与桌宠「极其喵」 | 模型选择与 5h / 周额度 | MCP 手机操控（Shizuku 虚拟屏） |
| :---: | :---: | :---: |
| <img src="docs/screenshots/01_home_aurora_pet.jpg" width="240" alt="极光主页与桌宠极其喵" /> | <img src="docs/screenshots/02_model_quota_sheet.jpg" width="240" alt="模型与额度面板" /> | <img src="docs/screenshots/03_phone_control_mcp.jpg" width="240" alt="MCP 手机操控" /> |
| `Prism Aurora` 极光背景 + 磨砂/液态玻璃 + 站立在输入胶囊上的「极其喵」 | 支持 Gemini / Claude 切换、思考深度与 5h / 周额度实时查看 | 内置 15 项 MCP 工具、Shizuku 特权虚拟屏与无障碍自动回退 |

| 本机引擎（三态无缝切换） | 双认证与双运行环境版本 | 外观与 Liquid Glass 液态玻璃 |
| :---: | :---: | :---: |
| <img src="docs/screenshots/04_local_engine.jpg" width="240" alt="本机引擎" /> | <img src="docs/screenshots/05_engine_auth_runtime.jpg" width="240" alt="认证与运行环境" /> | <img src="docs/screenshots/06_liquid_glass_appearance.jpg" width="240" alt="外观与液态玻璃" /> |
| Appine Debian 13 / 原生 Bionic / PRoot Ubuntu 24.04 自由切换 | 官方 Google OAuth / `GEMINI_API_KEY` 双认证与 CLI 一键升级 | Impeller GLSL 实时透镜折射、通透度、色散与折射强度调节 |

---

## 🐱 双形态像素桌宠「极其喵」（Pixel Pet Showcase）

内置 **正常蓝紫形态** 与 **炫彩星光形态** 两套 `504×864`（7 列 × 12 行 `72×72` 最近邻像素帧）动画图集，随 Agent 实时状态自动切换 12 种动作，支持 App 内胶囊吸附、边缘转向避让，以及应用外桌面悬浮窗「问一句」快速提问：

| 正常形态 · 巡逻漫步 | 正常形态 · 认真敲代码 | 正常形态 · 完成庆祝 | 正常形态 · 抱星枕打盹 | 炫彩形态 · 深度思考 | 炫彩形态 · 炫彩敲代码 |
| :---: | :---: | :---: | :---: | :---: | :---: |
| <img src="docs/pet/normal_walk.gif" width="110" alt="极其喵巡逻漫步" /> | <img src="docs/pet/normal_coding.gif" width="110" alt="极其喵敲代码" /> | <img src="docs/pet/normal_happy.gif" width="110" alt="极其喵庆祝" /> | <img src="docs/pet/normal_sleep.gif" width="110" alt="极其喵打盹" /> | <img src="docs/pet/prism_thinking.gif" width="110" alt="炫彩极其喵思考" /> | <img src="docs/pet/prism_coding.gif" width="110" alt="炫彩极其喵敲代码" /> |

---

## 🔧 完整核心能力一览

- **手机本机三态运行（免 Root、免 Termux）**：支持 **Appine Linux（Debian 13 `trixie`，默认且已离线打包）**、**原生 Android Bionic** 与 **PRoot Ubuntu 24.04（兜底）** 三态切换，共享宿主机 `$HOME`（Google 登录态、工作区、会话与全部扩展配置）；前台服务 + 空闲自动释放的 `WakeLock`/`WifiLock` + `ProcessReaper` 进程树回收。
- **文件交付卡片、CSV/ZIP 富预览与交互式可视化卡片**：内置 `phone_deliver_file` 交付卡片（APK 安装 / 预览 / 导出 `Downloads/AGY-Go`）、RFC-4180 CSV 表格、ZIP 目录树与 7 种零外部依赖交互图表 / 小组件卡片。
- **SSH 远程遥控、多标签终端与官方网页版（Remote Control）**：`dartssh2` 直跑远端 `agy acp`（Host Key 指纹钉死）、`agy remote-control` 守护监督器 + Chrome Custom Tabs、SFTP 在线编辑、虚拟化大文件阅读器与最多 8 标签的 `xterm` 终端。
- **本地定时自动化任务、52 周活跃热力图与子代理协作面板**：Android `AlarmManager` 调度无头 `agy -p`、52 周对话热力图回溯、`invoke_subagent` / `swarm` 并发轨迹树。
- **Antigravity 原生自定义扩展全套管理**：可视化管理 MCP 服务（`mcp_config.json`）、`SKILL.md` 技能与 `GEMINI.md` 记忆规则、Custom Agents、Lifecycle Hooks（`hooks.json`）与 Plugins 插件。
- **MCP 手机操控（Shizuku 虚拟屏 + 原生无障碍）**：15 项内置 MCP 工具、Shizuku `VirtualDisplay` 后台虚拟屏并发运行与 GPU 实时预览、独立隔离输入法、`SafetyGate` 三档安全确认、分应用规则与脚本录制回放。
- **桌面悬浮球与「问一句」悬浮输入**：支持标准悬浮窗与无障碍双通道，API 31+ 原生 `FLAG_BLUR_BEHIND` 实时高斯模糊，120Hz `Choreographer` 贴边吸附。
- **液态玻璃 / 柔雾磨砂、动态取色与多端自适应**：6 套 OKLCH 配色、随壁纸动态取色、6 套桌面图标、中英双语、平板横屏分屏与精简模式、语音听写/朗读、脱敏分享卡与回放器。

---

## 📂 仓库结构

```text
agy-go/
├── packages/acp_client/          # 纯 Dart ACP JSON-RPC 2.0 客户端 + ChatTranscript 折叠器
├── packages/agy_remote/          # 传输层：Android 本机回环令牌桥接 + SSH exec `agy acp`
├── app/                          # Flutter Android 应用（Riverpod 3 + Liquid/Frosted Glass + Progressive Blur + 桌宠 + 原生/Appine/PRoot 运行时 + Shizuku 手机操控）
├── third_party/appine/           # 固定提交的 Appine 上游 Git Submodule（v1.4.0 / ad9590ed，AGPL-3.0-or-later）
├── runtime/                      # Appine 无头适配层（appine/runner + 补丁 + build-appine.sh）与 PRoot 构建脚本（build-rootfs.sh）
├── tooling/                      # Android APK 打包脚本（build-apk.sh --with-appine）
├── docs/GITHUB_RELEASE_GUIDE.md  # 本仓库初始化、GitHub 推送与 Actions 自动打包 Release 操作指南
├── MAINTENANCE_LOG.md            # 历次性能/HyperOS 4 优化与二次修改维护日志
├── THIRD_PARTY_NOTICES.md        # 二次修改声明与第三方开源组件版权声明
└── .github/workflows/            # ci.yml & release.yml（自动编译 Appine + 打包 Debian 13 rootfs + 单测 + 签名发布 APK）
```

---

## 🛠️ 本地构建与验证

> 若你没有本地 Android NDK / Rust / Flutter 环境（例如在普通 Windows 电脑上），推荐使用仓库自带的 GitHub Actions 云端自动构建，操作步骤见 **[docs/GITHUB_RELEASE_GUIDE.md](docs/GITHUB_RELEASE_GUIDE.md)**。

```bash
# 0. 初始化子模块（首次克隆或切换分支时）
git submodule update --init --recursive

# 1. Appine 最小内核补丁校验 + Host-FUSE 单元测试 + AArch64 ELF 端到端测试
bash runtime/build-appine.sh --host-test

# 2. 交叉编译 Appine 无头运行器 libappine_run.so 并离线打包 Debian 13 rootfs（需 Android NDK）
bash runtime/build-appine.sh --with-rootfs

# 3. 纯 Dart 协议与传输包测试
(cd packages/acp_client && dart pub get && dart analyze && dart test)
(cd packages/agy_remote && dart pub get && dart analyze && dart test)

# 4. Flutter 应用静态检查与测试
(cd app && flutter pub get && flutter analyze && flutter test)

# 5. Android Kotlin 单元测试
(cd app/android && ./gradlew :app:testDebugUnitTest)

# 6. 构建离线内置 Appine Debian 13 的 Android arm64 Release APK
bash tooling/build-apk.sh --release --abi arm64 --with-appine

# 7.（可选）额外打包 PRoot Ubuntu 24.04 离线兜底容器
bash runtime/build-rootfs.sh arm64-v8a
bash tooling/build-apk.sh --release --abi arm64
```

---

## ⚖️ 合规、服务条款与开源许可

- **Antigravity ToS §6 合规**：仅运行**未经修改**的官方 `agy` 二进制，通过官方支持的 ACP、无头 CLI、Remote Control 与标准扩展机制交互；不提取/复用 OAuth Token，不直连未公开接口，不提供反代或账号池化。
- **GNU AGPL-3.0 开源许可**：
  - 本项目基于 [`Kailian5922/agy-go`](https://github.com/Kailian5922/agy-go) 进行二次修改，并集成 [Appine](https://github.com/mthli/appine)（`AGPL-3.0-or-later`）、[DSH Go](https://github.com/ccch1mneyyy/dsh-go)（GNU AGPL-3.0）、[AndroidLiquidGlass](https://github.com/Kyant0/AndroidLiquidGlass)（Apache-2.0）、[Ruto-GLM](https://github.com/iamr0s/Ruto-GLM)（Apache-2.0）、[Obsidian Prism](https://github.com/RMvdesi/obsidian-prism)（GPL-3.0）与 [agy-claude-style](https://github.com/0DNANCY/agy-claude-style)（MIT），完整声明见 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)。
  - 全部源码（含二次修改部分、`third_party/appine`、`runtime/appine/patches/` 与 `runtime/appine/runner/`）依据 [GNU AGPL-3.0](LICENSE) 开源提供。
