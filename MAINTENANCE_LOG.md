# AGY Go 性能优化与 HyperOS 4 适配维护日志（Agent 交接文档）

- **维护日期**：2026-12-14
- **目标设备与系统**：小米 15（骁龙 8 Elite / 120Hz LTPO / HyperOS 4 / Android 15–16）
- **基线来源**：`https://github.com/Kailian5922/agy-go`（参考 `ccch1mneyyy/dsh-Go` 性能与交互策略）
- **当前状态**：已完成全部改动与测试，已输出可直接安装的 `arm64-v8a` Release APK。

---

## 1. 工作区与构建产出（接手必看）

> **重要路径映射说明**：前期代码修改与打包在 PRoot 环境中完成，本机原生 Bionic 环境对应路径如下：
> - 项目根目录（PRoot 曾为 `/root/workspace/agy-go-opt`）：
>   `/data/data/io.github.kailian5922.agy_go/files/home/workspace/agy-go-opt`
> - Release 签名密钥：
>   `/data/data/io.github.kailian5922.agy_go/files/home/workspace/agy-go-perf.jks`（`alias=agy_perf`）
> - 构建产物：
>   - `/data/data/io.github.kailian5922.agy_go/files/home/workspace/agy-go-opt-arm64.apk`
>   - `/sdcard/Download/agy-go-opt-arm64.apk`
>   - 体积：`16,770,822` bytes（仅 `arm64-v8a`）
>   - SHA-256：`56d4e808707a1449c5a9d3f234496d52a0943e74f1c96e33f776df77dfbe65d4`
>   - `applicationId`：`io.github.kailian5922.agy_go`
>   - `minSdk`：`26` / `targetSdk`：`28`（保留低 targetSdk 以兼容 `filesDir` 二进制执行，见 `app/android/app/build.gradle.kts`） / `compileSdk`：`36`
>   - 最新构建版本：`versionName = "1.0.0"`、`versionCode = 12140842`（后续覆盖安装需保持 `versionCode > 12140842` 且使用同一 `agy-go-perf.jks`）

### 环境切换注意事项（给下一位 Agent）
1. **无 `.git` 目录**：当前 `agy-go-opt` 目录未包含 `.git`。若要提交回上游仓库，建议先比对修改清单或重新初始化 Git 并只纳入源码改动。
2. **硬编码本机路径（提交前勿直接 push）**：
   - `app/android/gradle.properties` 第 10 行：`android.aapt2FromMavenOverride=/root/android-sdk/build-tools/36.0.0/aapt2`
   - `app/android/local.properties`：`flutter.sdk=/opt/flutter`、`sdk.dir=/root/android-sdk`
   - `app/android/key.properties`：`storeFile=/root/workspace/agy-go-perf.jks`
   - 若你在**非 PRoot**（如桌面端、CI、或原生 Bionic 环境）中构建：需修改上述 3 个文件中的 `/root/...` 路径；`build.gradle.kts` 也支持通过环境变量 `AGY_KEYSTORE_PATH` / `AGY_KEYSTORE_PASSWORD` / `AGY_KEY_ALIAS` / `AGY_KEY_PASSWORD` 覆盖签名配置。
3. **ARM64 设备交叉工具链背景**：`android-arm64-release` 下 `gen_snapshot` 要求开启 `compressed-pointers` 以匹配 Android `libflutter.so`；此前 PRoot 内通过 Box64 v0.4.5 (`/opt/box64/usr/local/bin/box64`) 跑 x86_64 `gen_snapshot` 与 NDK clang 解决。如果你在 x86_64 Linux/macOS/CI 上构建，直接标准 `flutter build apk --release --target-platform android-arm64` 即可。

---

## 2. 改动模块与文件清单（按功能域）

### A. 磨砂玻璃、Edge-to-Edge 状态栏与 MIUIX 上下渐进模糊
- **背景**：全屏液态玻璃每帧采样开销过大且极光背景 `PrismAurora` 持续满帧运行导致骁龙 8 Elite 高温掉帧；同时用户要求保留透明 Edge-to-Edge 状态栏并在页面上下端加入 MIUIX 风格渐进模糊。
- **核心改动**：
  - `app/shaders/progressive_blur.frag` & `app/pubspec.yaml`：新增渐进模糊 Fragment Shader（自适应 1/9/23-tap 采样 + `t^2.2` 衰减曲线，单 return `main()` 并处理 `IMPELLER_TARGET_OPENGLES` Y 轴翻转）。
  - `app/lib/ui/common/progressive_blur.dart`：封装 `ProgressiveBlur`（Impeller `ui.ImageFilter.shader` + `BackdropFilterLayer`，使用局部 `Offset.zero & size` 裁剪，带分级兜底；`effectiveSigma <= 0.12`、温控降级或减少动态效果时自动卸载）。
  - `app/lib/ui/theme/feather.dart`、`app/lib/ui/shell/page_frame.dart`、`app/lib/ui/chat/chat_screen.dart`、`app/lib/ui/chat/chat_header.dart`、`app/lib/ui/shell/home_shell.dart`：`TopFade` / `BottomFade` 接入 `ProgressiveBlur`，由滚动偏移驱动强弱；`ScrollMetricsNotification` 更新在 `SchedulerPhase.persistentCallbacks` 阶段自动延后至 post-frame，避免 layout 期 `setState` 报错。
  - `app/lib/ui/theme/surfaces.dart` & `app/lib/ui/theme/glass.dart` & `app/lib/ui/common/app_sheet.dart`：默认材质改为 `GlassMaterialStyle.frosted`（保留设置中切回 liquid）；缓存 `BackdropFilter` 与玻璃圆角路径（`clearGlassGeometryCaches()`），`SlidingGlass` 在抽屉拖拽/动画期间暂停模糊。
  - `app/lib/ui/theme/prism_aurora.dart` & `app/lib/ui/theme/backdrop.dart`：默认静态首帧渲染（`animate = false`，静止 0 fps 配合 LTPO 降频），可选 10 fps 动态模式，复用 `FragmentShader`。
  - `app/lib/state/settings_state.dart` & `app/lib/main.dart` & `MainActivity.kt`：
    - 默认 `hideStatusBar = false`、`prismAuroraAnimated = false`，含 `_kPerfV2Migrated`（`agy.perfV2DefaultsMigrated`）与 `KEY_HIDE_STATUS_BAR_V2` 一次性迁移。
    - 保留 `SystemUiMode.edgeToEdge`，适配异形屏 `LAYOUT_IN_DISPLAY_CUTOUT_MODE_ALWAYS` 与亮暗状态栏图标切换。

### B. 流式对话与长 Markdown 分块缓存
- **核心改动**：
  - `app/lib/ui/chat/markdown_split.dart`：实现 `MarkdownBlockSplit`，按安全顶层空行切分长 Markdown，保证代码块、自定义卡片（`agy-card` / `chart` / `interactive` / `dsh-ui`）、`$$...$$` 公式块、列表与引用不被截断。
  - `app/lib/ui/chat/visual_cards/visual_card_view.dart`：已稳定前置块套 `RepaintBoundary` 缓存渲染，仅末尾活跃块随流式文本增量重绘。
  - `app/lib/ui/chat/chat_list.dart`：列表项独立 `RepaintBoundary` 与流式标记透传。
  - `app/lib/state/chat_state.dart`：流式增量按 32ms / 32 条合批（遇到重试状态切换 `activeRetry` 或结构变化立即 flush），并接入 `respondToLivePermission` / `stopFromLiveActivity` / `handleLiveReply` 供超级岛回传调用。

### C. 原生 120Hz LTPO 帧率控制、温控自动降级与性能设置页
- **原生端**：
  - `app/android/app/src/main/kotlin/.../MainActivity.kt`：实现 `applyRefreshRate`（优先 `preferredDisplayModeId` + API 30/31+ `Surface.setFrameRate` + API 35 `setFrameRateBoostOnTouchEnabled(true)`），注册 `agy/app` 通道。
  - `app/android/app/src/main/kotlin/.../performance/ThermalPolicy.kt`：维护温控策略状态机，含 30 秒滞回恢复冷却。
  - `app/android/app/src/main/kotlin/.../performance/PerformanceRules.kt` & `DevicePerformance.kt` & `PerformancePlugin.kt`：监听 `PowerManager.OnThermalStatusChangedListener`、前台轮询 `getThermalHeadroom(10)`（API 30+）与省电模式，通过 `agy/performance` 与 `agy/performance/events` 推送给 Flutter。
  - `app/android/app/src/main/kotlin/.../text/CachedTextActions.kt`：缓存 `ACTION_PROCESS_TEXT` 查询结果，避免长按文本时主线程反复查询包管理器。
- **Flutter 端**：
  - `app/lib/ui/theme/frame_clock.dart`：`FrameClock` + `SteadyFrameBinding`（钳位 34ms 最大步长，减少掉帧跳变）。
  - `app/lib/performance/performance_policy.dart` & `performance_state.dart` & `refresh_rate.dart`：汇总设备档位、热状态与用户偏好计算降级默认项，并下发刷新率模式（Auto / Max / System）。
  - `app/lib/ui/settings/performance_page.dart`、`settings_screen.dart`、`settings_search_page.dart`：新增 **“性能与温控”** 设置页并接入设置搜索。
  - `app/lib/app.dart`：使用 `.select(...)` 精细订阅配置、`didHaveMemoryPressure` 时清理图像与玻璃缓存、接入 `FrameClock` 与系统栏亮暗同步。

### D. 后台功耗、宠物动画与原生悬浮模糊修复
- **Flutter 端微动画与宠物**：
  - `app/lib/ui/pet/gemini_pet_sprite.dart`、`pet_stage.dart`、`starling_pet.dart`：将持续 120Hz `Ticker` 改为受 `TickerMode`/生命周期控制的固定步长 `Timer` 及一次性气泡定时器。
  - `app/lib/ui/common/status_dot.dart` & `streaming_cursor.dart`：仅在 `StatusTone.busy` 且 `TickerMode` 启用时创建/驱动动画。
- **Android 原生后台与悬浮窗**：
  - `app/android/app/src/main/kotlin/.../pet/FloatingAskBarView.kt` & `PetOverlayService.kt`：API 31+ 使用系统原生 `FLAG_BLUR_BEHIND`（24dp）与 `CrossWindowBlurEnabledListener` 动态调节透明底色，并用 `Choreographer.FrameCallback` 驱动 120Hz 贴边滑动。
  - `app/android/app/src/main/kotlin/.../runtime/AgyService.kt`：修复 `WakeLock` / `WifiLock` 长期持有不释放问题（新增 60s 空闲定时释放 `scheduleIdleReleaseLocked` 与 15m 安全超时）。
  - `app/android/app/src/main/kotlin/.../runtime/AgyProcess.kt`：用 `android.os.FileObserver` 替代轮询检测输出文件。

### E. HyperOS 4 超级岛 / Android 16 Live Updates 交互适配
- **协议与交互链路**：
  - `app/android/app/src/main/kotlin/.../notify/XiaomiFocus.kt`：构造 `miui.focus.param`（含 `islandProperty = 2`、`WAITING` 时开启 `islandFirstFloat`/`enableFloat`、`textButton`“允许一次”/“拒绝”/“停止”、3072 UTF-8 字节上限截断保护）与 `miui.focus.actions` Bundle，并检查 HyperOS `canShowFocus` 权限。
  - `app/android/app/src/main/kotlin/.../notify/LiveContent.kt` & `LiveActivity.kt`：补齐 Android 16 Live Updates 通知、`BigTextStyle` 详情、锁屏认证动作（`setAuthenticationRequired(true)`）、`RemoteInput` 快速回复、“允许一次/拒绝/停止”按钮、回执胶囊（`postActionReceipt`）以及测试触发（`postApprovalPreview`）。
  - `app/android/app/src/main/kotlin/.../notify/LiveActionReceiver.kt` & `AndroidManifest.xml`：注册 `android:exported="false"` 广播接收器，分发 `approve` / `deny` / `stop` / `reply`（支持 `phone_approval`、`preview_approval` 与通用对话工具审批），并通过 `EventChannel("agy/live_actions")` 回传 Flutter。
  - `app/android/app/src/main/kotlin/.../system/SystemPlugin.kt`：暴露 `agy/live_actions` 与 `previewLiveApproval` 方法。
  - `app/lib/state/live_activity_state.dart` & `settings_screen.dart`：常规 `running` 更新 600ms 节流，`waiting`/`done`/`failed` 立即刷新；测试环境跳过 `EventChannel` 防 `MissingPluginException`；设置页 **“通知与胶囊提醒”** 新增 **“测试超级岛授权审批交互（30 秒）”** 入口。

---

## 3. 已完成验证记录

| 检查项 | 命令 | 结果 |
| --- | --- | --- |
| Dart 静态分析 | `flutter analyze --no-pub` | 0 issues |
| Flutter 单测/组件测试 | `flutter test -r compact` | 240 / 240 全部通过 |
| Android Kotlin 单测 | `./gradlew :app:testDebugUnitTest --no-daemon --console=plain` | 67 / 67 全部通过（含新增 `ThermalPolicyTest`、`XiaomiFocusTest`） |
| Release APK 构建与签名 | `flutter build apk --release --target-platform android-arm64 --build-number 12140842` & `apksigner verify` | v2 签名验证通过；已确认含 `arm64-v8a` SO 与 `progressive_blur.frag` |

新增测试文件：
- `app/test/markdown_split_test.dart`
- `app/test/performance_policy_test.dart`
- `app/test/live_activity_interactive_test.dart`
- `app/android/app/src/test/kotlin/io/github/kailian5922/agy_go/performance/ThermalPolicyTest.kt`
- `app/android/app/src/test/kotlin/io/github/kailian5922/agy_go/notify/XiaomiFocusTest.kt`

---

## 4. 后续开发待办与建议（Handover Notes）

1. **真机实测关注点（HyperOS 4）**：
   - HyperOS 超级岛 `miui.focus.*` 扩展受系统 `canShowFocus` 白名单与 Android 16 `POST_PROMOTED_NOTIFICATIONS` 权限控制；若部分系统版本未进焦点通知白名单，会自动走 Android 16 原生 Live Updates / 扩展通知兜底，建议在真机“测试超级岛授权审批交互（30 秒）”中核对胶囊展开样式与按钮点击回传。
   - 测试“允许一次 / 拒绝”在锁屏界面是否按预期触发解锁校验，以及 `RemoteInput` 在长文本/中文输入法下的表现。
2. **代码仓库整理建议**：
   - 建议先将 `agy-go-opt` 与上游 `Kailian5922/agy-go` 对齐建立 Git 仓库，确保不把 `key.properties`、`local.properties` 和 `gradle.properties` 中的本机 `/root/...` 覆盖路径误提交到远端。
3. **增量迭代构建提示**：
   - 修改 Dart/Kotlin 后若仍需同一签名覆盖安装到小米 15，请递增 `--build-number`（> `12140842`）并保持使用 `agy-go-perf.jks`。

---

## 5. 2026-12-14 二次迭代记录（NE0RUA/agy-go 发布准备）

- **维护者**：NE0RUA（仓库：`https://github.com/NE0RUA/agy-go`，基于 `Kailian5922/agy-go` 二次修改，GNU AGPL-3.0）
- **本次变更**：
  1. **离线打包 Appine Linux（Debian 13）环境**：
     - 移除 `app/android/gradle.properties` 中硬编码的 PRoot `android.aapt2FromMavenOverride=/root/...` 路径，确保云端 GitHub Actions 与本地桌面环境均可直接编译。
     - 增强 `runtime/build-appine.sh` 的 `prepare_patched_source()`：当未初始化子模块时自动按 `APPINE_COMMIT` 浅克隆并应用最小补丁。
     - `tooling/build-apk.sh` 新增 `--with-appine` 选项（自动构建 `libappine_run.so` 并打包 `appine-debian13.tar.gz`）与缺失资产告警。
     - 升级 `.github/workflows/ci.yml` 与 `.github/workflows/release.yml`：自动执行 `runtime/build-appine.sh --host-test` 与 `--with-rootfs`，并通过 `unzip -Z1` 强制校验生成的标准版及 PRoot 版 APK 均已内置 `lib/arm64-v8a/libappine_run.so` 与 `assets/runtime/appine-debian13.tar.gz`。
  2. **预见式返回手势开关**：
     - `app/lib/state/settings_state.dart` 新增 `predictiveBack`（默认 `true`，持久化键 `agy.predictiveBack`）。
     - `app/lib/ui/theme/motion.dart`（`AppMotionScope.predictiveBack`）与 `app/lib/app.dart` 透传开关状态。
     - `app/lib/ui/theme/page_transitions.dart`（`_BackGestureState`）与 `app/lib/ui/shell/home_shell.dart`（`PopScope`）在关闭开关时禁用跟手边缘返回并交由系统传统返回处理。
     - 在「设置 › 通用」「设置 › 外观 › 视觉与性能」及「搜索设置」接入开关入口，并在 `app/lib/l10n/app_strings.dart` 补齐双语词条。
  3. **侧边栏实时高斯模糊背景**：
     - `app/lib/ui/theme/glass.dart` 为 `SlidingGlass` 新增 `liveBlur` 参数（`liveBlur: true` 时在 `motion.value > 0` 期间全程保持实时高斯模糊，仅在完全收起 `motion.value == 0` 时卸载以省电）。
     - `app/lib/ui/shell/sessions_drawer.dart` 与 `app/lib/ui/shell/quick_panel.dart` 开启 `liveBlur: true`（底部弹窗 `AppSheet` 维持原有行为）。
  4. **测试补充与发布文档**：
     - 新增 `app/test/predictive_back_and_sidebar_blur_test.dart`。
     - 更新 `app/lib/state/system_state.dart`（Release 检查地址指向 `NE0RUA/agy-go`）、`app/lib/ui/settings/settings_screen.dart`（`AboutPage` 二次修改署名与上下游链接）、`THIRD_PARTY_NOTICES.md`、`README.md`，并新增 `docs/GITHUB_RELEASE_GUIDE.md`。
