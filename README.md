# BrewTea 2.1

BrewTea 是一款原生 Swift / SwiftUI 编写的 macOS 桌面应用，是 [WailBrew](https://github.com/wickenico/WailBrew)（Homebrew GUI 管理器）的 Swift 原生实现。界面为中文（内置英文基础翻译），直接调用本机 `brew` CLI 完成所有操作，所有命令均以参数数组传递，不拼接 shell 字符串。

## 功能

### 软件包管理
- **概览**：已安装 Formula / Cask / 可更新数量、Homebrew 环境、收藏、最近 `brew update` 时间、快捷操作。
- **已安装 Formula / Cask**：搜索、排序（名称 / 最近安装 / 可更新优先）、筛选（仅可更新 / 仅收藏 / Formula 的「仅作为依赖」）、多选批量操作（升级 / 固定 / 取消固定 / 卸载）。
- **软件包详情**：版本（含多版本）、安装时间、依赖与 Cask 依赖、`brew deps --tree` 依赖树、被依赖情况（本地反查 + `brew uses --installed`）、Cask 应用路径、`--zap` 残留路径预览、卸载前提示「被 X 个已安装包依赖」。
- **可更新**：按 Formula / Cask 分组，支持单个、所选、全部升级；「更新 Homebrew 并检查更新」组合操作；批量升级前自动快照（默认开启），失败时一键从快照恢复。
- **发现软件包**：搜索 Formula / Cask（描述 + 30 天安装量，来自 formulae.brew.sh API，失败时回退 `brew search`）；热门排行（30/90/365 天，全部安装含依赖 / 仅直接安装）；重装（`brew reinstall`）；切换 Formula/Cask 自动清空选择；排行支持代理、磁盘缓存与手动刷新。
- **可纳入管理的应用**：扫描本机应用并匹配 Cask，按「可纳入管理 / 版本不同 / 匹配不确定」分类；纳入前确认弹窗展示已安装版本、Cask 版本、应用路径、目标目录与将执行的命令；匹配不确定的 Cask 需二次确认；支持同版本应用批量纳入；扫描进度提示与元数据磁盘缓存。
- **软件源 Taps**：查看、添加、删除 Tap，展示官方/信任状态与 Formula / Cask 数量。

### 系统与安全
- **后台服务**：`brew services` 列表、启动/停止/重启/仅运行一次、开机自启状态（读取 launchd plist `RunAtLoad`）、打开日志、查看服务信息、`brew services cleanup`、以及 sudo 服务说明。
- **维护工具**：`brew update`、`brew doctor`、`brew cleanup`（支持先预览）、`brew autoremove`（支持先预览）。
- **Brewfile 与快照**：导出、导入（导入前自动刷新列表并预览）、创建/恢复/删除快照；恢复前展示新增/移除差异预览；mas 条目状态说明。
- **卸载安全**：普通卸载 / `--zap` 卸载前提示依赖该包的已安装 Formula 与受影响残留路径数量。
- **安装行为**：`--no-quarantine` 通过 `HOMEBREW_CASK_OPTS` 生效（必要时回退 `xattr` 并提示）；自定义 Cask 目录自动转义含空格路径；检测到密码/交互式提示时明确报错而不是挂起。

### 工程与体验
- **流式执行**：`BrewShell` 使用进程组管理子进程，取消/超时会终止整棵进程树；管道读取有优雅排空与兜底；30 分钟总超时 + 10 分钟无输出判定；50ms 批量流式输出；输出内存上限；ANSI（CSI/OSC）清理。
- **刷新与缓存**：首屏快速加载（版本/前缀/Formula/Cask/可更新），Taps/服务/Leaves 延迟加载；启动时先显示磁盘快照缓存并标注「显示缓存」；`brew update` 时间记录。
- **日志与通知**：日志按天持久化到 `logs/yyyy-MM-dd.jsonl`（保留 30 天）；日志与操作输出支持导出/复制；后台操作完成与自动刷新发现可更新项（仅应用不在前台）发送系统通知。
- **外观与本地化**：浅色简约 / 深色 / 跟随系统；String Catalog 本地化基础（zh-Hans 完整、English 可运行，其余字符串回退中文）。
- **无障碍**：侧边栏/列表行/复选框/筛选器 VoiceOver 标签与操作；列表行可键盘聚焦，`Return` 打开详情、`Space` 勾选；`⌘1`–`⌘0` 快速切换页面，`⌘R` 刷新、`⌘⇧U` 检查更新、`⌘⇧F` 发现、`⌘,` 设置。
- **应用更新检查**：可配置是否检查 BrewTea 新版本（GitHub Releases `latest`），设置页可手动检查。

## 环境要求

- macOS 15.0 及以上
- Swift 6.0 及以上（Xcode 16+；仅使用系统原生 SwiftUI / AppKit，无第三方 UI 依赖）
- 已安装 [Homebrew](https://brew.sh)

## 构建与运行

```bash
# 开发模式直接运行
swift run BrewTea

# 构建
swift build

# 单元测试（默认跳过真实 brew 集成测试）
swift test

# 只读集成冒烟测试（只执行 brew --version / --prefix / info / outdated 等只读命令）
BREWTEA_INTEGRATION=1 swift test --filter IntegrationSmokeTests

# 打包为通用二进制（arm64 + x86_64）的 dist/BrewTea.app，ad-hoc 签名
./scripts/build-app.sh

# 打包后直接打开
./scripts/build-app.sh --open

# 仅构建本机架构（缺少 x86_64 SDK 时脚本也会自动回退）
./scripts/build-app.sh --native
```

`scripts/build-app.sh` 会：
1. 以 `swift build -c release --arch arm64 --arch x86_64` 构建通用二进制（失败时提示并回退本机架构）；
2. 生成 `dist/BrewTea.app`（含 `AppIcon.icns`、`BrewTea_BrewTea.bundle` 本地化资源、版本 2.1.0 / build 210 的 `Info.plist`）；
3. 默认使用 ad-hoc 签名，并生成 `dist/BrewTea-2.1.0.zip`（不含 AppleDouble 元数据，解压后签名不失效）；传入 `--notarize` 时执行 Developer ID 签名与 Apple 公证。

> 若移动过项目目录后构建报 `missing required module 'SwiftShims'` / `PCH was compiled with module cache path ...`，说明 `.build` 里残留了旧路径的模块缓存，执行 `rm -rf .build` 后重新构建即可。

### 公证与发布（可选）

需要 Apple Developer 账号：

```bash
# 1. 准备开发者证书（只需一次），确认钥匙串中存在：
security find-identity -v -p codesigning | grep "Developer ID Application"

# 2. 保存公证凭据到钥匙串（只需一次）：
xcrun notarytool store-credentials "brewtea-notary" \
  --apple-id "you@example.com" --team-id "TEAMID" --password "app-specific-password"

# 3. 带公证构建：
DEVELOPER_ID_APPLICATION="Developer ID Application: Your Name (TEAMID)" \
NOTARY_PROFILE="brewtea-notary" \
./scripts/build-app.sh --notarize
```

脚本会使用 hardened runtime 与 `Resources/BrewTea.entitlements` 签名，生成 `dist/BrewTea-2.1.0.zip`，执行 `notarytool submit --wait`、`stapler staple` 与 `spctl` 验证。未配置凭据时仍保持 ad-hoc 签名，不影响本地运行。

## 测试与 Fixtures

- `Tests/BrewTeaCoreTests/`：核心逻辑单元测试（解析器、命令构造、进程组取消/超时、设置损坏备份、刷新缓存、Caskroom 时间、依赖解析、zap 解析、版本比较、String Catalog 等）。
- `Tests/Fixtures/`：由 Homebrew 7.0.22 只读命令采集的真实输出（`info_formula.json`、`info_cask.json`、`payload_formula.json`、`outdated.json`、`tap_info.json`、`services.json`），以及一条按 brew 7 schema 手写的 `services_sample.json` 用于非空服务解析覆盖。详见 `Tests/Fixtures/README.md`。
- `IntegrationSmokeTests`：仅在 `BREWTEA_INTEGRATION=1` 时运行，执行只读 brew 命令验证真实环境；不会安装、卸载或修改任何软件包/服务。

## 项目结构

```
Sources/
  BrewTeaCore/              核心逻辑库（不依赖 SwiftUI/AppKit，可独立测试）
    BrewClient.swift        对 brew 子命令的类型化封装
    BrewCommands.swift      命令参数构造、Cask 选项转义、greedy 参数
    BrewParsers.swift       brew JSON / 文本输出解析
    AppAdoption.swift       已安装应用扫描、Cask 匹配与纳入管理分类
    BrewShell.swift         子进程执行（进程组、流式输出、超时、不活跃检测、取消）
    BrewEnvironment.swift   brew 路径探测与环境变量注入
    Models.swift            软件包、服务、Tap 等数据模型
    AppSettings.swift       设置模型与持久化（容错解码、损坏备份）
    RefreshCache.swift      刷新结果磁盘缓存
    SnapshotStore.swift     快照目录管理与文件命名
    LogStore.swift          按天持久化日志
    TrendingClient.swift    安装分析排行拉取与缓存
    PackageSummaryClient.swift 包描述与安装量查询
    StringCatalog.swift     .xcstrings 运行时读取与语言回退
    UpdateChecker.swift     GitHub Releases 更新检查与版本比较
  BrewTea/                  SwiftUI 应用
    BrewTeaApp.swift        应用入口、菜单命令、主布局
    BrewStore.swift         全局状态与业务操作
    Notifier.swift          系统通知
    L10n.swift              本地化入口
    Resources/              Localizable.xcstrings（String Catalog）
    Views/                  各页面视图与通用组件
Resources/                  应用图标与签名 entitlements
Tests/BrewTeaCoreTests/     单元测试 + 集成冒烟测试
Tests/Fixtures/             真实 brew 输出夹具
scripts/build-app.sh        通用二进制打包 / ad-hoc 签名 / 可选公证
.github/workflows/ci.yml    macOS CI（构建、测试、打包）
```

## 配置与数据位置

- 设置文件：`~/Library/Application Support/BrewTea/settings.json`（损坏时自动备份为 `settings.json.bak` 并在界面提示）
- Brewfile 快照：`~/Library/Application Support/BrewTea/snapshots/`
- 日志：`~/Library/Application Support/BrewTea/logs/yyyy-MM-dd.jsonl`（保留 30 天）
- 缓存：`~/Library/Application Support/BrewTea/cache/`（刷新快照、热门排行、Cask 元数据）
- 测试或临时配置可用环境变量 `BREWTEA_CONFIG_DIR` 覆盖配置目录。

## 说明与限制

- 代理、镜像与 Cask 选项仅通过环境变量（`http_proxy`/`https_proxy`/`all_proxy`、`HOMEBREW_BOTTLE_DOMAIN`、`HOMEBREW_CASK_OPTS` 等）作用于 BrewTea 启动的 `brew` 进程，不会修改 Homebrew 自身的 Git 远程地址或 shell 配置。
- 监听特权端口或需要 root 的服务需在终端手动执行 `sudo brew services start <名称>`，BrewTea 不会收集 sudo 密码。
- 应用内更新检查指向 GitHub Releases（默认仓库 `jasonsuuu/BrewTea`），可通过代码中的 `UpdateChecker.defaultRepository` 调整。
- 英文本地化为基础覆盖（导航、页面标题、常用按钮/标签），未翻译字符串会回退中文。
- mas 条目的实际安装状态无法直接检测，界面会标注「需 App Store 确认」。

## 2.1 更新摘要

- **UI 架构**：回归原生 SwiftUI / AppKit + 自有 token 层（`AppTheme` / `AppSpacing` / `AppRadius`），移除第三方 UI 依赖，零外部包、零网络拉取。
- **视觉**：统一浅色简约风，以系统语义色为底；概览统计卡与左右列等高对齐、环境状态标签对比度提升、收藏空状态密度收紧、维护工具按钮降视觉重量、侧边栏去除重复分组标题。
- **平台**：部署目标提升至 macOS 15.0；快捷键、VoiceOver 标签与全部业务逻辑保持不变。

## 2.0 更新摘要

- **P0 稳定性**：进程组取消/超时与输出上限、操作后刷新一致性、失败重试/复制输出、Cask 批量升级 greedy 参数一致、`HOMEBREW_CASK_OPTS` 安全转义与 `--no-quarantine`、交互式提示检测、设置损坏备份/保存失败提示/防抖/重置。
- **P1 体验**：Cask 依赖与 zap 预览、Caskroom 安装时间、多版本显示、热门代理/缓存/手动刷新、纳入管理确认与批量、发现页重装与描述、Brewfile 撤销/差异恢复、日志持久化与导出、通知、更新检查、首屏拆分刷新与启动缓存、更新 Homebrew 组合操作。
- **P2 进阶**：依赖树与反向依赖、卸载依赖提示、升级前快照与一键恢复、残留预览、多选批量操作、「仅作为依赖」筛选、服务自启/日志/清理/sudo 说明、本地化基础、无障碍与键盘操作。
- **工程**：通用二进制打包与可选公证、应用更新检查、macOS CI、真实 brew 7 Fixtures 与集成冒烟测试。
