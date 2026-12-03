# Paste Clone

> 一句话目标：做一个 macOS 本地剪贴板历史管理器，在单机范围内对齐 Paste 当前 macOS 版的功能；文本、链接、图片、文件、颜色都可以搜索、召回和固定。

## 项目状态

当前处于 **验收通过（有条件）**阶段：M1–M4 已实现可运行版本，M5 按用户决定跳过。用户已接受 6 项环境性差异，详见 [验收报告](docs/ACCEPTANCE_REPORT.md)。

- **功能基线**：Paste 官方 macOS 版，以 2026-12 的公开帮助文档和更新记录为准。
- **交付范围**：macOS 单机全功能；不做 iOS / iPadOS、iCloud 同步和共享 Pinboards。
- **完成标准**：以 [功能对齐清单](docs/FEATURE_PARITY.md) 和验收报告为准；用户已接受 6 项环境性差异，首个可运行版本不代表后续版本范围。
- **实现原则**：功能与交互行为对齐，界面自行设计；不使用 Paste 的商标、图标和专有视觉素材。

<img src="docs/assets/app-icon-256.png" width="128" alt="Paste Clone App Icon">

![M4 Pinboard 视图：测试数据](docs/assets/m4-pinboards.png)

紧凑模式：

![M4 紧凑模式](docs/assets/m4-compact.png)

暂停捕获与隐私状态：

![M4 暂停捕获](docs/assets/m4-pause.png)

Pinboard 编辑器：

![M4 Pinboard 编辑器](docs/assets/m4-pinboard-editor.png)

## 产品定位

macOS 自带剪贴板只保留最近一次复制。Paste Clone 要成为一套完整的本地剪贴板工作流：持续记录复制内容，快速搜索和筛选，预览或编辑后直接粘贴，再用 Pinboards 长期组织常用内容。

产品坚持三个原则：

1. **本地优先**：历史、Pinboards 和设置保存在本机，不使用账号体系，不做数据统计。
2. **键盘优先**：打开、搜索、选择、粘贴和切换 Pinboard 都能不用鼠标完成。
3. **行为对齐**：功能范围、默认快捷键和核心交互与 Paste 的 macOS 单机体验一致；快捷键自定义能力在 Paste 基础上扩展到全部命令级动作。

## 功能范围

| 模块 | 目标能力 |
| --- | --- |
| 内容捕获 | 文本、链接、图片、文件、颜色；记录来源 App 和时间；默认跳过临时内容和敏感内容 |
| 历史时间线 | 最近内容优先；预览、来源、时间；多选、拖拽、Quick Look；多显示器与紧凑模式 |
| 搜索与筛选 | 即时全文搜索；按类型、来源 App、Pinboard、日期筛选；搜索图片内文字并高亮 |
| 预览与编辑 | 文本编辑、重命名、新建文本；图片旋转、OCR 提取文字；颜色调整；链接内置浏览器预览 |
| 召回与粘贴 | 直接粘贴到前台应用；无辅助功能权限时回退为写回剪贴板；纯文本粘贴；多选批量粘贴 |
| 快速操作 | Quick Paste `⌘1`–`⌘9`；Paste Stack 顺序粘贴；拖拽到目标应用；图片/文件按文件粘贴 |
| Pinboards | 创建、命名、配色、排序；Pin/Unpin；拖拽归档；每个条目归属一个 Pinboard；固定内容不随历史过期 |
| 快捷键 | 所有命令级动作可自定义；默认键位对齐 Paste；冲突检测、单项恢复默认、全部重置 |
| 隐私与控制 | 忽略指定 App；忽略临时/机密内容；暂停捕获；历史保留期限；清空历史；共享屏幕时隐藏 |
| 系统集成 | 菜单栏常驻；全局快捷键；辅助功能直贴；Quick Look；本地 OCR；Apple Intelligence（条件可用）；本地 MCP；Siri Shortcuts / App Intents |

详细行为、默认快捷键和逐项验收标准见 [docs/FEATURE_PARITY.md](docs/FEATURE_PARITY.md)。

## 快捷键设置

快捷键是核心功能，不是附属设置。

- **默认呼出**：`⌘⇧V`，可在设置中修改。
- **全部命令级动作可自定义**：呼出/隐藏、搜索、粘贴、纯文本粘贴、Quick Paste、Paste Stack、新建 Pinboard、暂停捕获等动作都允许重新绑定。
- **模式修饰键可改**：Quick Paste 的 `⌘` 和纯文本粘贴的 `⇧` 可改成单个 `⌘` / `⇧` / `⌃` / `⌥`。
- **冲突处理**：保存前检测应用内冲突和常见系统保留组合；冲突时阻止保存并给出提示。
- **恢复默认**：支持单个动作恢复默认和全部重置。
- **菜单同步**：菜单项、按钮提示和 Quick Paste 角标始终显示当前生效的快捷键。

补充约束：

- 全局呼出快捷键在应用失焦时仍然生效；直贴功能需要辅助功能权限。
- 方向键、`Tab`、`⇧`+方向键等列表导航键保持固定，不参与自定义，避免与文本输入冲突。
- 单条内容级快捷键不在范围内，Paste 当前同样不支持。
- 用户修改菜单中惯用的快捷键（如 `⌘C`、`⌘F`）时给出二次确认，避免破坏既有操作习惯。

## 核心使用流程

1. 在任意应用复制文本、链接、图片、文件或颜色。
2. Paste Clone 在后台识别类型、来源 App 和时间，写入本地历史。
3. 按 `⌘⇧V` 呼出面板，直接输入关键词或添加筛选条件。
4. 用方向键选择条目，按 `Space` 预览，按 `⌘E` 编辑或按 `⌘R` 重命名。
5. 按 `Return` 直接粘贴；没有辅助功能权限时写回剪贴板，由用户按 `⌘V` 完成粘贴。
6. 需要长期保留的内容 Pin 到 Pinboard，之后不受历史保留期限和清空历史影响。

## 交互与界面

- 菜单栏常驻，主面板从当前工作屏幕底部出现。
- 面板高度可拖拽调整；高度较小时进入 Compact Mode。
- 历史以视觉时间线展示，默认最近内容在前；固定内容同时保留在历史中，并在 Pinboards 中集中展示。
- 搜索框支持自然输入和结构化筛选，筛选条件以可移除的 token 展示。
- 支持鼠标框选式多选、`⌘` / `⇧` 多选和拖拽排序。
- 所有列表操作都有键盘路径；`Esc` 关闭面板或退出搜索。
- 空历史、无搜索结果、权限未授予和数据库异常都有明确空状态。

## 明确不做（macOS 单机范围）

- iOS / iPadOS 客户端和 Paste Keyboard
- iCloud 同步、跨设备历史和“设备”筛选
- 共享 Pinboards、团队协作、账号与订阅
- Windows 版本
- 复制 Paste 的商标、图标、截图或专有视觉素材
- 云端 OCR、云端 AI 分析或任何遥测

因此，这个项目追求的是**Paste 在 macOS 单机上的功能覆盖**，不是包含多端协作的完整 Paste 商业产品。

## 数据与隐私

- 数据库位置（计划）：`~/Library/Application Support/PasteClone/PasteClone.sqlite`
- 历史、Pinboards 和设置默认只保存在本机 SQLite；不注册账号，不上传统计数据。
- OCR 和 MCP 在本机运行，MCP 只监听本机连接；Apple Intelligence 由系统框架处理，可能按 Apple 的隐私策略使用 Private Cloud Compute，应用自身不上传剪贴板内容。
- Apple Intelligence 和链接预览都可在设置中关闭；关闭后不影响剪贴板、搜索和 Pinboards。
- 链接预览需要直接访问被复制的 URL 以获取页面元数据；不经过第三方代理，可在设置中关闭。
- 密码管理器等敏感来源可通过“忽略应用”排除；临时内容和可识别的机密内容默认不保存。
- 屏幕共享时可以隐藏 Paste Clone 面板，避免历史内容出现在录制或会议画面中。
- 日志不记录剪贴板正文、文件名或链接全文。
- 历史默认保留 30 天，可选 1 天、1 周、1 个月、1 年或永久；Pinboard 内容不受期限影响。
- 清空历史只删除未固定的历史记录，不删除 Pinboards。
- 不使用 iCloud 时，换机备份依赖 Time Machine；这是相对官方 Paste 的预期差异。

## 技术方向（暂定）

| 项 | 选择 |
| --- | --- |
| 平台 | macOS 26+（开发机为 macOS 27.2 / Xcode 27.2） |
| 语言 / UI | Swift + SwiftUI，底部浮层用 AppKit `NSPanel` 承载 |
| 数据库 | SQLite（通过 GRDB） |
| 搜索 | SQLite FTS + 本地 Vision OCR 索引 |
| 全局快捷键 | 系统级热键注册；快捷键模型支持所有命令级动作重绑定 |
| 直贴 | Accessibility API 激活前台应用并发送粘贴事件 |
| 应用形态 | 菜单栏常驻，不显示 Dock 图标 |
| 工程 | Xcode App 工程 |

## 验收标准

- [x] 文本、链接、图片、文件和颜色五类内容都能捕获，并记录来源 App 与时间。
- [x] 复制内容在 1 秒内出现在历史中；100 次面板 show 路径 P95 23.7ms。
- [x] 文本、链接、文件名和图片内文字都能被搜索到，且图片内命中文字高亮。
- [x] 类型、来源 App、Pinboard、日期筛选可组合使用。
- [x] 预览、文本编辑、重命名、新建文本、图片旋转和 OCR 提取文字可用。
- [x] 有辅助功能权限时可直接粘贴到前台应用；无权限时正确回退为写回剪贴板。
- [x] 支持纯文本粘贴、多选粘贴、Quick Paste 和 Paste Stack 顺序粘贴。
- [x] Pinboards 支持创建、配色、排序、Pin/Unpin、拖拽和删除；固定内容不受历史过期影响。
- [x] 所有命令级动作都能重新绑定快捷键，支持冲突检测和恢复默认。
- [x] 忽略应用、忽略敏感/临时内容、暂停捕获、保留期限和清空历史行为符合定义。
- [x] 历史、Pinboards 和设置重启后保持；数据库异常不会导致应用崩溃或静默丢数据。
- [x] 应用自身不发起未声明的网络请求；M5 的链接预览/Apple Intelligence 不实现。
- [x] 功能对齐清单适用条目通过，6 项环境性差异已由用户接受。

## 里程碑

| 阶段 | 内容 | 状态 |
| --- | --- | --- |
| M0 | 产品范围、README、功能对齐清单、PRD、架构、测试计划 | 初稿完成 |
| M1 | Xcode 工程、菜单栏、SQLite、五类内容捕获、历史时间线、基础复制、清理 | 首版完成 |
| M2 | 搜索、类型/来源/时间筛选、OCR 索引、预览、文本编辑与重命名 | 首版完成 |
| M3 | 全局快捷键、直贴与回退、Quick Paste、Paste Stack、快捷键设置 | 首版完成 |
| M4 | Pinboards、隐私控制、保留策略、多显示器与紧凑模式 | 首版完成 |
| M5 | 链接预览、Apple Intelligence、本地 MCP、Siri Shortcuts / App Intents | 跳过（用户决定） |
| M6 | 按功能对齐清单逐项验收与打包 | 验收通过（用户接受 6 项环境性差异） |

## 验收状态

[验收报告](docs/ACCEPTANCE_REPORT.md) 记录了 2026-12-02 的逐项判定：121 项 PASS、6 项用户已接受的环境性差异、4 项 M5 OUT_OF_SCOPE，0 FAIL；30 个核心测试通过（另有 2 个 opt-in 性能测试：10k 搜索 P95 15.6ms、10k/1GB 查询 9ms）。

## M3/M4 边界

- 直贴和 Paste Stack 需要辅助功能权限；未授权时会回退到写剪贴板并提示。
- Quick Paste 默认使用 `⌘1`–`⌘9`，修饰键可在设置中切换。
- 设置支持全局呼出、Paste Stack、23 个命令动作、Quick Paste 和纯文本修饰键。
- Paste Stack 支持顺序消费、拖拽排序、双击单条粘贴、反转、撤销、纯文本、文本/混合类型 Paste All 和自定义全部粘贴快捷键。
- Pinboard 支持创建、重命名、配色、拖拽排序、删除、Pin/Unpin、独立视图、拖入 Pinboard、条目拖拽排序和多选批量 Pin。
- 保留期限支持 1 天、1 周、1 个月、1 年和永久；Pinboard 内容不受期限影响。
- 隐私控制支持暂停捕获、忽略应用、共享屏幕时隐藏面板；临时/机密内容始终跳过。
- 紧凑模式支持底部按钮和顶部边缘拖拽；高度低于 320px 自动切换紧凑布局。
- 多显示器定位按鼠标所在屏幕选择面板位置。
- 已接受差异：H03 双屏/多 Space、H04 真实拖拽调高、H08/P15/B06 真实鼠标拖拽、G03 签名版登录项重启；代码路径已实现，环境性手工证据未在本次机器复测。

## 开发与运行

需要 macOS 26+、Xcode 27.2+。工程依赖 GRDB 7.12.1，版本锁定在 `PasteCloneCore/Package.resolved`。

```bash
# 构建 Debug 应用
./scripts/build.sh

# 运行核心测试
./scripts/test.sh

# 启动应用（从菜单栏打开面板）
./scripts/run.sh
```

也可以在 Xcode 中打开 `PasteClone.xcodeproj` 运行。应用以菜单栏常驻方式启动，不显示 Dock 图标；点击菜单栏剪贴板图标打开面板。当前开发构建关闭了代码签名：

```bash
xcodebuild -project PasteClone.xcodeproj -scheme PasteClone \
  -configuration Debug -derivedDataPath .build/xcode \
  CODE_SIGNING_ALLOWED=NO build
```

Debug 构建支持以下调试参数：

- `--show-panel`：启动后直接显示面板。
- `--search <text>`：打开面板后设置搜索词。
- `--quick-mode`：显示 Quick Paste 序号。
- `--quicklook-first`：用系统 Quick Look 预览当前条目。
- `--multi-select-demo`：选中前两个文本类条目。
- `--copy-selection`：按当前多选执行一次粘贴。
- `--delete-first`：删除第一条历史，用于验证撤销。
- `--show-filters`：打开筛选面板。
- `--show-settings`：打开设置窗口。
- `--show-stack-demo`：用最近三条内容展示 Paste Stack 面板。
- `--pinboard-demo`：创建测试 Pinboard 并固定最近条目。
- `--pinboard-editor`：打开新建 Pinboard 编辑器。
- `--compact-mode`：以紧凑模式打开面板。
- `--pause-demo`：打开面板并进入暂停捕获状态。
- `--copy-first`：显示面板后复制第一条历史，用于验证召回路径。
- `--preview-first` / `--edit-first` / `--rename-first`：打开对应的详情界面。
- `--snapshot <path>`：把面板渲染为 PNG，用于本地 UI 检查。
- `--sheet-snapshot <path>`：把当前详情 sheet 渲染为 PNG。
- `--settings-snapshot <path>` / `--stack-snapshot <path>`：渲染设置或 Stack 面板。

Debug 构建产物位于 `.build/xcode/Build/Products/Debug/PasteClone.app`。最终验收包：[dist/PasteClone-0.1.5-final.zip](dist/PasteClone-0.1.5-final.zip)（未签名，仅本机使用；已包含 2026-12-03 图片捕获、图标、方向键、回车直贴、面板激活、目标应用捕获与 UI 修复）；历史候选包：[dist/PasteClone-0.1.0-acceptance.zip](dist/PasteClone-0.1.0-acceptance.zip)。

数据目录默认为 `~/Library/Application Support/PasteClone/`。测试使用 `PasteCloneCore` 的临时 SQLite，不会读写日常剪贴板历史。

`project.yml` 是 Xcode 工程的生成源；修改工程结构后运行 XcodeGen 重新生成 `PasteClone.xcodeproj`。

## 后续文档

1. [功能对齐清单](docs/FEATURE_PARITY.md)：当前 macOS 功能基线、逐项验收标准和阶段
2. [PRD](docs/PRD.md)：详细交互、状态、边界情况、异常流程和验收场景
3. [架构设计](docs/ARCHITECTURE.md)：进程结构、数据模型、搜索索引、快捷键、直贴和 Stack 实现
4. [测试计划](docs/TESTING.md)：自动化测试范围、权限矩阵、手工验收清单和发布门禁

---

Paste Clone 为工作名称，与 Paste 官方产品无关。Paste 是其权利人的商标。
