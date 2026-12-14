# GitHub 发布与云端自动构建操作指南（NE0RUA/agy-go）

本指南适用于在当前 Windows 电脑上将工作区 `F:\Gemini-work\agy-go-opt` 推送到你的 GitHub 仓库 **`https://github.com/NE0RUA/agy-go`**，并通过 GitHub Actions 在云端自动完成：
- Rust 交叉编译 Appine 用户态内核运行器（`libappine_run.so`）
- 下载并 SHA-256 校验 Debian 13 (`trixie`) arm64 镜像（`appine-debian13.tar.gz`）并离线打包进 APK
- 运行 Dart / Flutter / Kotlin 单元测试与静态检查
- 自动生成测试版 APK 及正式版 GitHub Release（内置应用内更新将直连 `NE0RUA/agy-go`）

---

## 第一步：确认 Fork 仓库权限与 Actions 设置

你已经 Fork 了原仓库到 **`https://github.com/NE0RUA/agy-go`**（仓库内已有上游 `main` 分支历史）。推送前请在 GitHub 仓库页面确认以下设置：

1. 打开 **`https://github.com/NE0RUA/agy-go/settings/actions`**（即 **Settings → Actions → General**）。
2. 在 **Actions permissions** 中确认允许运行 Actions（`Allow all actions and reusable workflows`）。
3. 向下滚动到 **Workflow permissions**，勾选 **`Read and write permissions`** 并点击 **Save**（否则自动发布 Release 时会没有权限创建标签和上传 APK）。

---

## 第二步：推送前安全检查（确保不泄露密钥与本机路径）

当前工作区已按如下方式做好隔离：
- `.gitignore` 已忽略 `app/android/local.properties`、`app/android/key.properties`、`*.jks`、`*.keystore`、`runtime/.cache/`、`runtime/.work/`、`runtime/out/`。
- `app/android/gradle.properties` 中原先硬编码的 PRoot `aapt2` 路径已移除。
- 若你本地工作区外存在 `agy-go-perf.jks` 签名文件，请**勿**把它放进 Git 仓库提交，应通过下方第四步的 **GitHub Secrets** 注入。

---

## 第三步：关联 Fork 远端历史并推送到 GitHub

因为 `NE0RUA/agy-go` 是 Fork 仓库（远端已有上游 `main` 提交历史），**不要**直接新建空提交强推，而是先拉取 `origin/main` 作为基线，再把本地优化改动作为正常提交叠加上去（不会丢失或覆盖你本地的修改）。

在 Windows 上打开 **PowerShell**，依次执行以下命令：

```powershell
# 1. 进入工作区
cd F:\Gemini-work\agy-go-opt

# 2. 初始化本地 Git 并将默认分支设为 main
git init -b main

# 3. 关联你的 Fork 仓库并拉取上游 main 历史（仅拉取历史对象，不会改动本地文件）
git remote add origin https://github.com/NE0RUA/agy-go.git
git fetch origin main

# 4. 将本地 HEAD 和暂存区对齐到 origin/main（--mixed 保留工作区所有优化改动）
git reset --mixed origin/main

# 5. 初始化已固定在 origin/main 中的 Appine 子模块（v1.4.0 / ad9590ed）
git submodule update --init --depth 1 third_party/appine

# 6. 检查改动清单（确认包含你的优化文件，且不包含 key.properties / local.properties / *.jks）
git status

# 7. 提交并推送到你的 Fork 仓库 main 分支
git add .
git commit -m "feat: AGY Go NE0RUA optimized edition with bundled Appine Debian 13, predictive back toggle, and live sidebar blur"
git push -u origin main
```

> **提示（认证与子模块）**：
> - 若首次 `git push` 弹出登录窗口，直接用浏览器登录 GitHub 即可；若使用命令行凭据提示，密码处需填写 GitHub **Personal Access Token（classic，勾选 `repo` 与 `workflow` 权限）** 或改用 SSH 地址 `git@github.com:NE0RUA/agy-go.git`。
> - 不要再执行 `git submodule add`（Fork 的 `origin/main` 索引中已存在 `third_party/appine` 记录，执行 `git submodule update --init` 即可）。
> - 即使某个环节未检出 `third_party/appine`，`runtime/build-appine.sh` 也已内置自动按固定 commit 拉取并校验的回退逻辑。

---

## 第四步：配置 APK 发布签名 Secrets（推荐）

如果不配置签名 Secrets，CI 仍可构建 APK，但会回退为临时 Debug 签名（每次云端构建签名不同，手机无法直接覆盖升级）。配置后即可稳定覆盖安装并使用应用内自更新。

### 4.1 准备签名密钥（二选一）

- **方案 A：复用你现有的 `agy-go-perf.jks`**（如果你之前已在手机上安装过本优化版且保留了该密钥，可无缝覆盖安装；密钥信息参见 `MAINTENANCE_LOG.md` 第 1 节）。
- **方案 B：生成你自己的全新 Release 密钥**（推荐对外公开发布使用；若手机上装过旧签名包，首次安装新签名包需先卸载旧包）：
  ```powershell
  # 若本地装有 JDK，可用 keytool 生成新密钥（保存在仓库目录之外，例如 F:\Keys\）
  mkdir F:\Keys -Force
  keytool -genkeypair -v -keystore F:\Keys\neorua-agy-go.jks -keyalg RSA -keysize 2048 -validity 10000 -alias agy_neorua
  ```

### 4.2 将 `.jks` 转为 Base64 并写入 GitHub Secrets

在 PowerShell 中运行以下命令复制 Base64 字符串：

```powershell
# 将路径替换为你的 .jks 实际路径
[Convert]::ToBase64String([IO.File]::ReadAllBytes("F:\Keys\neorua-agy-go.jks")) | Set-Clipboard
Write-Host "已复制到剪贴板！"
```

打开你的仓库页面 **`https://github.com/NE0RUA/agy-go/settings/secrets/actions`**，点击 **`New repository secret`**，添加以下 4 个 Secrets：

| Secret 名称 | 填写内容 |
| :--- | :--- |
| `AGY_KEYSTORE_BASE64` | 刚刚复制的 `.jks` 文件 Base64 字符串 |
| `AGY_KEYSTORE_PASSWORD` | 密钥库密码（`storePassword`） |
| `AGY_KEY_ALIAS` | 密钥别名（例如 `agy_neorua` 或 `agy_perf`） |
| `AGY_KEY_PASSWORD` | 密钥密码（`keyPassword`） |

---

## 第五步：云端编译测试包 & 发布正式版 Release

### 方式 1：推送代码自动触发测试构建（`CI & Test APK`）

只要 `git push` 到 `main` 分支，GitHub Actions 会自动运行 [`.github/workflows/ci.yml`](../.github/workflows/ci.yml)：
1. `dart-packages`：分析并测试 `acp_client` 与 `agy_remote`。
2. `appine-runner`：执行 `bash runtime/build-appine.sh --host-test` 与 `--with-rootfs`，交叉编译 `libappine_run.so` 并下载/校验 `appine-debian13.tar.gz`。
3. `android-test-apk`：运行 `flutter analyze`、`flutter test`、`gradlew :app:testDebugUnitTest`，构建标准版 APK，并用 `unzip -Z1` 强制校验 APK 内已包含 `lib/arm64-v8a/libappine_run.so` 与 `assets/runtime/appine-debian13.tar.gz`。
4. `android-proot-apk`：额外打包 PRoot Ubuntu 24.04 并校验生成双容器全量离线 APK。

完成后进入仓库 **`Actions → CI & Test APK → 最新一次运行`** 页面的 **Artifacts** 区域，即可下载：
- `agy-go-arm64-test-apk`（标准版，已内置 Appine Debian 13）
- `agy-go-arm64-proot-test-apk`（全量离线版，内置 Appine Debian 13 + PRoot Ubuntu 24.04）

### 方式 2：一键发布正式版 GitHub Release（`Publish GitHub Release`）

1. 打开 **`https://github.com/NE0RUA/agy-go/actions/workflows/release.yml`**。
2. 点击右侧 **`Run workflow`**：
   - **`tag`**：输入版本号，例如 `v1.0.1`（格式须为 `vX.Y.Z`）。
   - **`title`**：留空则自动生成 `AGY Go v1.0.1`。
   - **`ci_run_id`**：留空则会全新编译并发布；若想直接复用刚跑完的 `CI & Test APK` 产物，可填入该次 CI 运行的网址末尾数字 ID 以秒级发布。
3. 点击绿色的 **`Run workflow`**，等待完成即可在 `https://github.com/NE0RUA/agy-go/releases` 看到正式版发布页与 SHA-256 校验值。

---

## 第六步：手机端验证清单

安装打包好的 `agy-go-arm64.apk` 后，建议在手机上核对以下项目：
1. **Appine Debian 13 离线安装**：首次打开选择 **Appine Linux（Debian 13）** 或进入「本机引擎」，应显示 **“内置镜像待导入”** 并直接从 APK 本地资产导入到 `files/runtime/appine/store`（只需拉取/更新官方 `agy` 二进制，无需再下载 50 MB Debian rootfs）。
2. **预见式返回开关**：进入 **「设置 › 通用 › 预见式返回手势」** 切换开关，验证关闭后二级页面左侧滑手势与系统跟手返回预览关闭、常规返回仍正常退出。
3. **侧边栏实时模糊**：在主页向右滑出「会话抽屉」或向左滑出「快捷面板」，在手指滑动过程中即可观察到实时高斯模糊背景。
4. **应用内更新检查**：进入 **「设置 › 关于 AGY Go › 检查应用更新」**，确认可正常读取 `NE0RUA/agy-go` 最新 Release。
