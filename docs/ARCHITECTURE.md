# Paste Clone 架构设计

| 项目 | 内容 |
| --- | --- |
| 文档版本 | v0.1 |
| 状态 | Draft |
| 日期 | 2026-12-02 |
| 产品范围 | macOS 单机、单用户、本地优先 |
| 目标系统 | macOS 26+，开发环境 macOS 27.2 / Xcode 27.2 |
| 关联文档 | [README](../README.md)、[PRD](PRD.md)、[功能对齐清单](FEATURE_PARITY.md) |

> 本文定义实现边界、模块职责、数据模型、关键流程、并发模型、安全策略和测试方案。产品行为以 [PRD](PRD.md) 为准；如两者冲突，先修 PRD，再改架构。

## 0. 变更记录

| 版本 | 日期 | 变更 |
| --- | --- | --- |
| v0.1 | 2026-12-02 | 初稿：原生 macOS 架构、SQLite/GRDB、捕获管线、搜索、快捷键、直贴、Paste Stack、MCP 与测试方案 |

---

## 1. 架构目标

1. **行为可预测**：捕获、搜索、粘贴、快捷键和隐私规则都通过单一状态模型驱动，避免 UI 与后台各自维护一份状态。
2. **本地优先**：历史、Pinboards、索引和设置默认不离开本机；网络能力只存在于链接预览和系统 Apple Intelligence。
3. **可测试**：剪贴板、时间、前台应用、辅助功能、网络和 OCR 都可通过协议替换，核心逻辑不依赖真实 UI。
4. **可演进**：二进制内容、搜索后端、MCP 传输和 AI 能力都隔离在独立边界内，后续替换不影响主流程。
5. **故障不扩大**：OCR、链接抓取、MCP 或 AI 失败不能阻断捕获、搜索和粘贴。
6. **权限最小化**：全局快捷键不要求辅助功能；只有直贴和 Stack 事件拦截才请求辅助功能。

## 2. 关键架构决策

| ID | 决策 | 理由 |
| --- | --- | --- |
| ADR-01 | 原生 Swift + SwiftUI + AppKit，不使用 Electron | 需要 NSPanel、剪贴板、辅助功能、事件 tap 和低资源常驻 |
| ADR-02 | 菜单栏应用，`LSUIElement=true`，不显示 Dock 图标 | 与 Paste 的常驻形态一致 |
| ADR-03 | SQLite + GRDB，WAL 模式 | 本地单文件、事务、迁移、FTS5 和可靠备份 |
| ADR-04 | 剪贴板使用轮询 `changeCount`，不使用通知 | macOS 没有公开的剪贴板变更通知 |
| ADR-05 | 全局快捷键用 Carbon 热键注册 | 不需要辅助功能权限；只有在 Stack 激活时才使用事件 tap |
| ADR-06 | 直贴使用 Accessibility + 合成 `⌘V` | 只发送标准粘贴事件，不模拟 UI 操作 |
| ADR-07 | Paste Stack 用临时 `CGEventTap` 拦截 `⌘V`，消费后转发一次合成事件 | 需要在该次粘贴前把顶部条目写入剪贴板，且不能双粘贴 |
| ADR-08 | 搜索使用 SQLite FTS5 + 自定义 token 化 | 支持中英文、OCR 和文件名；候选检索快 |
| ADR-09 | 应用不启用 App Sandbox，使用 Developer ID 签名与 notarization | 文件内容捕获、全局事件 tap、本地 MCP 和辅助功能都更直接 |
| ADR-10 | 链接预览由应用直接请求 URL，不经过代理 | 与产品行为一致，避免第三方接触用户数据 |
| ADR-11 | MCP 服务在应用进程内运行，仅监听回环地址 | 实现简单，无云依赖；用令牌和权限限制暴露面 |
| ADR-12 | 不引入 iCloud、账号、远程数据库和遥测 SDK | 产品边界与隐私承诺 |

### 2.1 主要技术栈

| 层 | 选择 |
| --- | --- |
| 语言 | Swift 6，严格并发检查 |
| UI | SwiftUI + AppKit：`NSPanel`、`NSStatusItem`、`NSTextView`、`WKWebView` |
| 数据 | SQLite + GRDB.swift，FTS5，WAL |
| OCR | Vision `VNRecognizeTextRequest` |
| 链接预览 | `URLSession` 直连 + 本地 HTML 元数据解析；按需 `WKWebView` |
| 全局快捷键 | Carbon `RegisterEventHotKey` |
| 直贴 / Stack | ApplicationServices、CoreGraphics 事件、Accessibility |
| MCP | 本地回环 HTTP + JSON-RPC 2.0；建议 NIOHTTP1，模块可替换 |
| Siri | App Intents / Siri Shortcuts |
| AI | 系统 Writing Tools；支持的设备上使用 Foundation Models |
| 构建 | Xcode App 工程 + 本地 Swift Package `PasteCloneCore` |

## 3. 系统上下文

```text
                         ┌─────────────────────────────────────┐
                         │            Paste Clone              │
  NSPasteboard ─────────▶│ ClipboardMonitor                    │
  Frontmost App ────────▶│   → CaptureCoordinator              │
                         │        → HistoryStore ──▶ SQLite     │
                         │        → SearchIndex  ──▶ FTS5       │
                         │        → OCR / Link / Thumbnail      │
                         │                                     │
  Carbon HotKey ────────▶│ ShortcutRouter → PanelController    │
  NSPanel / SwiftUI ◀────│ AppModel（MainActor）                │
                         │                                     │
  Accessibility ◀───────▶│ PasteService / StackCoordinator     │
  CGEventTap ◀──────────▶│                                     │
                         │                                     │
  MCP clients ──────────▶│ MCPServer（127.0.0.1）               │
  Shortcuts ────────────▶│ App Intents                          │
  Target URL ◀──────────▶│ LinkPreviewService（可选网络）        │
  Vision ───────────────▶│ OCRService（本地）                    │
  Apple Intelligence ───▶│ IntelligenceService（条件可用）       │
                         └─────────────────────────────────────┘
                                      │
                                      ▼
                          ~/Library/Application Support/
                              PasteClone/PasteClone.sqlite
```

### 3.1 信任边界

| 边界 | 信任级别 | 措施 |
| --- | --- | --- |
| 系统剪贴板 | 不可信输入 | 类型识别、大小限制、隐私过滤、不执行内容 |
| 来源 App | 元数据 | bundle identifier、显示名；不作为安全凭证 |
| 被复制的 URL | 不可信网络目标 | 仅 http/https、超时、重定向限制、大小限制、SSRF 防护 |
| 富文本/HTML | 不可信展示内容 | 不执行脚本，链接需显式打开 |
| MCP 客户端 | 本地但未默认信任 | 回环监听、Bearer token、逐客户端权限、限流 |
| Apple Intelligence | 系统边界 | 仅通过系统框架调用，明确披露 |
| 数据库 | 本地敏感数据 | 目录权限、事务、备份、无遥测 |

## 4. 模块划分

| 模块 | 职责 | 主要类型 |
| --- | --- | --- |
| AppShell | 生命周期、单实例、菜单栏、依赖装配 | `AppDelegate`、`AppEnvironment` |
| Capture | 轮询、类型识别、隐私过滤、指纹、入库 | `ClipboardMonitor`、`CaptureCoordinator` |
| Storage | SQLite、迁移、事务、历史/Board 查询、保留策略 | `HistoryStore`、`HistoryRepository` |
| Search | 查询解析、token 化、FTS、筛选、排序、重建索引 | `SearchService`、`SearchTokenizer` |
| UI | 面板、时间线、搜索、预览、编辑、Pinboards、设置 | `PanelController`、`AppModel`、SwiftUI 视图 |
| Shortcuts | 全局热键、命令注册、冲突检测、持久化 | `ShortcutRegistry`、`GlobalHotKey` |
| Paste | 目标应用、剪贴板写入、辅助功能、焦点恢复 | `PasteService`、`TargetAppTracker` |
| Stack | Stack 状态、事件 tap、顺序消费、撤销 | `StackCoordinator`、`StackEventTap` |
| Enrichment | 缩略图、OCR、链接元数据、索引更新 | `ThumbnailService`、`OCRService`、`LinkPreviewService` |
| Privacy | 忽略应用、暂停、屏幕共享、日志脱敏 | `PrivacyPolicy`、`PauseController` |
| Integrations | MCP、App Intents、Apple Intelligence | `MCPServer`、`Intents`、`IntelligenceService` |
| Diagnostics | 日志、错误、性能 signpost、诊断导出 | `AppLogger`、`DiagnosticsService` |

### 4.1 目录建议

```text
PasteClone/
  App/
    PasteCloneApp.swift
    AppDelegate.swift
    AppEnvironment.swift
    MenuBarController.swift
  Features/
    Panel/
    History/
    Search/
    Preview/
    Pinboards/
    Stack/
    Settings/
    Onboarding/
    Permissions/
  Core/
    Capture/
    Storage/
    Search/
    Shortcuts/
    Paste/
    Privacy/
    Undo/
    Diagnostics/
  Integrations/
    OCR/
    LinkPreview/
    MCP/
    Intents/
    Intelligence/
  Resources/
    Assets.xcassets
    Localizable.xcstrings
PasteCloneCore/          # 本地 Swift Package，放可测试的核心逻辑
PasteCloneTests/
PasteCloneUITests/
```

UI 代码可以依赖 Core；Core 不能依赖 SwiftUI 或具体窗口类型。Integrations 通过协议依赖 Core，避免循环依赖。

## 5. 运行时与并发模型

### 5.1 线程边界

| 上下文 | 职责 | 规则 |
| --- | --- | --- |
| MainActor | SwiftUI、NSPanel、NSStatusItem、菜单、焦点、权限弹窗 | 所有 UI 状态只在 MainActor 更新 |
| `CaptureCoordinator` actor | 剪贴板轮询、类型识别、指纹、隐私过滤 | 剪贴板 I/O 串行化，不触碰 UI |
| `HistoryStore` actor | 所有数据库写操作和事务 | 单一写者，事务内更新 FTS |
| `SearchService` actor | 查询构建、FTS 查询、排序、取消 | 只读数据库，结果带回 MainActor |
| `OCRService` actor | Vision 请求、并发限制 | 低优先级，失败不阻塞捕获 |
| `LinkPreviewService` actor | URLSession、HTML 解析、缩略图 | 独立超时和大小限制，可取消 |
| `MCPService` actor | 监听、认证、JSON-RPC、工具调用 | 只监听 127.0.0.1，权限最小化 |
| `PasteService` | 剪贴板写入、激活目标、合成按键 | MainActor 协调，事件发送在受控队列 |
| `StackEventTap` | `⌘V` 拦截、消费与转发 | 独立串行队列，禁止阻塞回调 |
| `UndoService` | 逆操作和快照 | 与 UI 同生命周期，容量受限 |

### 5.2 并发规则

- Swift 6 严格并发；跨 actor 只传递 `Sendable` DTO。
- `NSPasteboard` 和 `CGEvent` 是系统边界；只在窄封装中访问，不让它们进入 UI 状态。
- 数据库读取可以并发；写入统一经过 `HistoryStore`，避免写竞争。
- 搜索任务带 generation token；用户继续输入时取消旧任务，旧结果不能覆盖新结果。
- 所有异步增强任务在捕获后启动，但不能改变条目的存在性；失败只更新状态字段。
- 主线程不做文件读取、OCR、HTML 解析、哈希或大 BLOB 写入。
- 禁止用 `Task.sleep` 轮询 UI 状态；使用 AsyncStream/Observation 通知变更。
- 只有经过审计的系统边界适配器可以使用 `@unchecked Sendable`，并在注释中写明保护机制。

### 5.3 状态所有权

- `AppModel` 是 UI 的唯一真相源，持有当前列表、查询、筛选、选择、面板状态、暂停状态和 toast。
- 数据库是持久化真相源；UI 通过仓库查询/订阅获得快照。
- 不在多个 View 中各自持有历史副本。
- 捕获产生 `ItemChange` 事件，`AppModel` 根据当前视图决定刷新列表、搜索结果或只更新角标。

## 6. 应用生命周期

### 6.1 启动顺序

1. 检查单实例；已有实例则激活并退出。
2. 初始化日志和数据目录。
3. 打开 SQLite，执行迁移；迁移前备份。
4. 加载设置、快捷键绑定和 Pinboards。
5. 创建菜单栏控制器和面板控制器。
6. 注册全局快捷键；失败时记录并提示。
7. 启动剪贴板监听。
8. 注册登录项状态（按设置）。
9. 启动 MCP（如果用户开启）。
10. 首次启动显示 onboarding；否则保持空闲。
11. 安排保留期限清理和软删除清理。

### 6.2 运行中

- 菜单栏图标常驻；点击切换面板。
- 捕获服务持续运行；睡眠唤醒后立即重新检测一次剪贴板。
- 设置变更通过 `AppEnvironment` 广播，相关服务实时重载。
- 屏幕共享隐藏、暂停和权限变化不需要重启应用。
- MCP 可独立启停，不影响捕获。

### 6.3 退出

1. 关闭面板和 Stack。
2. 移除全局热键和事件 tap。
3. 停止剪贴板轮询。
4. 停止 MCP 监听。
5. 等待进行中的数据库写事务完成。
6. 清理软删除记录和临时文件。
7. 退出应用。

强制退出或崩溃后，下次启动执行数据库完整性检查和软删除清理。

## 7. 剪贴板捕获

### 7.1 检测方式

- 使用 `NSPasteboard.general.changeCount` 轮询，间隔 0.35–0.5 秒；默认 0.4 秒。
- 不采用通知，因为 AppKit 没有可靠的全局剪贴板变更通知。
- 应用不在前台、面板关闭、屏幕共享期间都继续捕获，除非暂停或隐私规则阻止。
- 轮询在独立串行队列执行；检测到变化后再读取剪贴板。
- 休眠唤醒后立即检查一次，避免漏掉唤醒前的复制。

### 7.2 捕获管线

```text
changeCount 变化
  → 读取前检查暂停 / 忽略应用 / 自身写入
  → 读取可用类型和最小必要数据
  → 类型识别与规范化
  → transient / confidential 过滤
  → 内容指纹
  → 去重判断
  → 事务写入 items + FTS
  → 发布 ItemChange 事件
  → 异步生成缩略图 / OCR / 链接元数据
```

### 7.3 自身写入抑制

- `ClipboardMonitor` 和 `PasteboardWriter` 共享同一个 `PasteboardGateway` 串行边界；所有 `NSPasteboard` 读写都从这里通过，避免写入与轮询竞态。
- 所有应用发起的剪贴板写入都经过 `PasteboardWriter`。
- 写入前清空并设置内容，记录写入后的 `changeCount` 到 `suppressedChangeCounts`。
- 轮询观察到该 `changeCount` 时直接跳过，并从集合移除。
- 同时附带内部标记类型，例如 `com.pasteclone.internal-write`，作为第二道识别。
- 去重逻辑仍作为第三道保护：即使漏抑制，也不会生成重复条目。
- 直接粘贴、Quick Paste、Stack、拖拽和复制操作都走同一写入入口。

### 7.4 读取顺序与数据

读取前先看 `types`，避免为忽略内容加载大 BLOB。

| 优先级 | 检查 | 处理 |
| --- | --- | --- |
| 1 | 暂停 / 忽略应用 / 应用自身 | 不读取内容，更新 changeCount 后返回 |
| 2 | transient / concealed 类型 | 不读取内容，直接跳过 |
| 3 | `.fileURL` | 读取文件 URL 列表，建立一个 File 条目 |
| 4 | 图片类型 `.png` / `.tiff` 等 | 读取图片数据，建立一个 Image 条目 |
| 5 | 字符串 | 判断 Color、Link 或 Text |
| 6 | 其他 | 跳过并记录不可识别类型，不记录内容 |

细节：

- 文本同时保存原字符串、RTF 和 HTML 可用表示；纯文本始终可回退。
- 链接要求整段内容为单个 http/https URL；规范化只做首尾空白处理，不改变用户原文。
- 图片优先使用无损/原始表示；没有原始表示时用 TIFF/PNG 重新编码。
- 多文件作为一个 File 条目，文件顺序保留。
- 文件内容复制到本地；目录或无法读取的文件按架构待定项处理，不能静默产生空记录。
- 非沙盒应用仍可能触发“文件与文件夹”TCC；读取被拒绝时整条 File 捕获失败并提示，不保存空文件。
- 空字符串、空图片、空文件列表不创建条目。

### 7.5 来源 App

- `TargetAppTracker` 监听 `NSWorkspace.didActivateApplicationNotification`，记录最后一个非 Paste Clone 的前台应用。
- 捕获时使用该应用作为来源；如果无法确定，记录 `Unknown`。
- 来源只作为展示和筛选元数据，不作为权限或安全依据。
- 来源 App 已卸载时仍显示保存时的名称和通用图标。

### 7.6 去重

- 指纹：`SHA-256(kind || canonicalPayload)`。
  - Text：原始纯文本的 UTF-8 字节；富文本不作为指纹，避免同一正文因格式差异重复。
  - Link：URL 字符串。
  - Image：原始图片数据。
  - File：文件数量、每个文件名和文件内容哈希的拼接。
  - Color：小写十六进制值。
- 去重在 `HistoryStore` 写事务内查询同指纹、未删除的最新条目。
- 找到时更新 `captured_at`、`last_used_at`、来源 App，移动到最前；保留标题、编辑内容、Pinboard 归属和 OCR 结果。
- 找不到时插入新条目。
- 不建立数据库唯一约束，避免编辑后内容相同导致插入失败；由单写者事务保证一致性。

### 7.7 捕获失败

- 读取失败只跳过本次，不把异常内容写入日志。
- 数据库写入失败时停止新增捕获，发出 `storageUnavailable` 状态，已有历史只读。
- 大对象读取或存储失败时，整条捕获失败，不保留半条记录。
- 捕获任务必须设置超时，避免异常剪贴板数据卡住轮询。

## 8. 数据模型

### 8.1 SQLite 基础设置

- 数据库：`~/Library/Application Support/PasteClone/PasteClone.sqlite`
- WAL 模式；`foreign_keys=ON`；`busy_timeout=5000`；`synchronous=NORMAL`；`auto_vacuum=INCREMENTAL`（首次建库前设置）。
- 写事务由 `HistoryStore` 串行化；读连接使用 `DatabasePool`。
- 正常启动跳过全库扫描；启动时写入 dirty flag，正常退出清除；发现上次非正常退出或数据库迁移后执行 `PRAGMA quick_check`。
- 迁移前通过 SQLite backup API 创建备份。
- 软删除记录、旧备份和临时文件有独立清理策略。

### 8.2 `items`

| 字段 | 类型 | 说明 |
| --- | --- | --- |
| `id` | TEXT PK | UUID |
| `kind` | TEXT | `text` / `link` / `image` / `file` / `color` |
| `title` | TEXT NULL | 用户重命名；不覆盖原始内容 |
| `plain_text` | TEXT NULL | 纯文本正文或文本回退 |
| `rtf_data` | BLOB NULL | 富文本原始表示 |
| `html_data` | BLOB NULL | HTML 原始表示 |
| `url` | TEXT NULL | Link 的 URL |
| `link_title` | TEXT NULL | 页面标题 |
| `link_description` | TEXT NULL | 页面描述 |
| `link_thumbnail` | BLOB NULL | 缩略图 |
| `link_status` | TEXT | pending / ready / failed / disabled |
| `image_data` | BLOB NULL | 图片原始数据 |
| `thumbnail_data` | BLOB NULL | 卡片缩略图 |
| `color_hex` | TEXT NULL | Color 的小写 hex |
| `source_bundle_id` | TEXT NULL | 来源 App bundle identifier |
| `source_name` | TEXT NULL | 来源 App 显示名 |
| `fingerprint` | BLOB NOT NULL | 内容指纹 |
| `captured_at` | REAL NOT NULL | 复制时间；保留策略依据 |
| `last_used_at` | REAL NOT NULL | 最近召回/复制时间；时间线排序依据 |
| `pinboard_id` | TEXT NULL | 所属 Pinboard，`ON DELETE SET NULL` |
| `pinboard_position` | REAL NULL | Pinboard 内排序 |
| `ocr_status` | TEXT | pending / processing / ready / failed / skipped |
| `ocr_text` | TEXT NULL | 识别文字 |
| `ocr_blocks` | BLOB NULL | 识别块和归一化坐标 JSON |
| `deleted_at` | REAL NULL | 软删除时间 |
| `created_at` | REAL NOT NULL | 入库时间 |
| `updated_at` | REAL NOT NULL | 最后修改时间 |

### 8.3 `item_files`

| 字段 | 类型 | 说明 |
| --- | --- | --- |
| `id` | TEXT PK | UUID |
| `item_id` | TEXT NOT NULL | 外键，级联删除 |
| `position` | INTEGER NOT NULL | 多文件顺序 |
| `filename` | TEXT NOT NULL | 原文件名 |
| `uti` | TEXT NULL | 文件类型 |
| `byte_size` | INTEGER NOT NULL | 原始大小 |
| `data` | BLOB NULL | 文件内容副本；目录可能为空 |
| `bookmark` | BLOB NULL | 目录/外部引用兜底 |
| `fingerprint` | BLOB NULL | 文件内容哈希 |

### 8.4 `pinboards`

| 字段 | 类型 | 说明 |
| --- | --- | --- |
| `id` | TEXT PK | UUID |
| `name` | TEXT NOT NULL | 显示名称 |
| `color_hex` | TEXT NOT NULL | 预置色板中的颜色 |
| `sort_order` | REAL NOT NULL | 稀疏排序 |
| `created_at` | REAL NOT NULL | 创建时间 |
| `updated_at` | REAL NOT NULL | 更新时间 |

约束：

- 名称去除首尾空白后不能为空。
- 每个条目最多一个 `pinboard_id`。
- 删除 Pinboard 时外键置空，不级联删除条目。

### 8.5 FTS 表

- `search_fts` 为 FTS5 虚表，列：`item_id UNINDEXED`、`title`、`body`、`ocr`、`files`。
- tokenizer 使用 `unicode61`，启用大小写不敏感和音调折叠（`remove_diacritics 2`）。
- 不在 FTS 表中存原始文本；存 token 化后的文本，便于 CJK 检索。
- 所有插入/更新/删除与主表在同一事务中完成。
- 支持从主表重建索引，重建期间搜索仍可返回已索引内容。

### 8.6 `settings` 与 MCP

| 表 | 用途 |
| --- | --- |
| `settings` | key/value JSON：保留期限、隐私开关、快捷键绑定、onboarding 完成、MCP 开关、面板偏好 |
| `mcp_clients` | 客户端名称、token 哈希、权限范围、创建时间、最近使用、撤销时间 |

- 快捷键绑定以 JSON 存储在 `settings`，每个动作一条记录，便于迁移和用户重置。
- MCP token 明文只在创建时显示一次，数据库只保存 SHA-256 哈希；比较使用常量时间实现。
- 不存密码、账号 cookie 或网页登录状态。
- `settings` 与主库一起备份；MCP token 哈希也在主库，客户端配置由用户自行保存。

### 8.7 索引

至少建立：

- `items(last_used_at DESC)`：时间线。
- `items(kind, last_used_at DESC)`：类型筛选。
- `items(source_bundle_id, last_used_at DESC)`：来源筛选。
- `items(pinboard_id, pinboard_position)`：Pinboard 视图。
- `items(fingerprint)`：去重查询。
- `items(deleted_at)`：软删除清理。
- `items(ocr_status)`：OCR 队列恢复。
- `pinboards(sort_order)`。
- `item_files(item_id, position)`。
- `mcp_clients(token_hash)`。

### 8.8 大对象策略

- 初版按 PRD 使用 SQLite BLOB 保存图片和文件副本。
- `PayloadStore` 协议隔离二进制读写；如果压测发现 32MB 以上对象导致内存峰值或 UI 卡顿，可切换为本地附件目录，数据库只保留路径和哈希。
- 无论采用哪种实现，数据必须留在 `Application Support/PasteClone/`，不得变为云端对象。
- 在切换实现前，文件大小上限和失败提示由架构压测结果决定；不得静默截断或写入空文件。

## 9. 搜索索引

### 9.1 Token 化

`SearchTokenizer` 负责把文本变成 FTS5 可索引的 token：

- Unicode NFKC 规范化，统一全角/半角；拉丁文本转小写并去音调。
- 拉丁字母/数字按单词切分，保留代码标识符中的下划线和连字符。
- 拉丁单词写入完整词和字符 trigram，用于词内中缀匹配；完整词同时支持前缀查询。
- CJK 连续文本生成单字 token 和相邻双字 token。
- 文件名按路径分隔符、空格和标点切分，同时保留完整文件名。
- FTS 的 title 列使用用户重命名；没有重命名时使用链接标题或文件名。
- 查询使用同一 tokenizer：拉丁查询 1–2 字符使用前缀，3 字符及以上使用 trigram；CJK 使用单/双字 token。
- 搜索特殊字符全部转义或作为普通文本处理，禁止拼接 FTS 表达式。

示例：`季度报告-2026` 生成 `季 度 报 告 季度 度报 报告 2026` 等 token。查询 `报告` 命中双字 token；查询 `季` 命名单字 token。拉丁文本 `reporting` 会索引 `rep epo por ort rti tin ing` 等 trigram，查询 `port` 可通过 `por + ort` 命中。

### 9.2 查询流程

1. 解析搜索框文本，提取自由文本和筛选 token。
2. token 化自由文本，生成 FTS `MATCH`。
3. 应用 Type / App / Pinboard / Date 筛选条件。
4. 使用 `bm25` 权重：title 最高，files 次之，body 再次，OCR 最低。
5. 同分时按 `last_used_at` 倒序。
6. 返回 item ID 和排序信息；UI 再批量加载条目详情。
7. 在原始文本和 OCR 文本上计算匹配片段和高亮范围，不使用 FTS token 文本作为展示内容。
8. 图片预览使用 `ocr_blocks` 的归一化坐标叠加高亮，避免重新识别。

### 9.3 索引更新

- 捕获写入：同一事务插入 `items` 和 `search_fts`。
- 编辑/重命名：同一事务更新主表和 FTS。
- OCR 完成：更新 `ocr_text`、`ocr_blocks` 和 FTS 的 OCR 列。
- Pinboard 名称参与筛选而非全文索引；Pinboard 改名不需要重建条目 FTS。
- 删除/软删除：从 FTS 移除或标记不可见；重建时只索引未删除条目。
- 索引损坏：提供重建功能，不删除原始内容。

### 9.4 搜索性能与边界

- 搜索输入 100ms debounce；任务可取消。
- 首屏只返回 50–100 条，后续分页。
- 1 万条历史下首批结果目标 P95 < 150ms。
- CJK 双字 token 和拉丁 trigram 会增大索引，需要监控数据库体积；必要时按压测结果调整 token 策略。
- 查询结果必须受当前隐私过滤和删除状态约束。
- 搜索无结果时不回退到未索引的模糊扫描，避免大库卡顿；中英文 1–2 字符查询由前缀/单双字 token 覆盖。

## 10. UI 架构

### 10.1 组成

| 组件 | 职责 |
| --- | --- |
| `PanelController` | `NSPanel` 生命周期、定位、显示/隐藏、外部点击、屏幕共享属性 |
| `AppModel` | UI 状态、列表、查询、选择、暂停状态、toast |
| `PanelRootView` | SwiftUI 根布局、搜索栏、列表、底部快捷键提示 |
| `HistoryListView` | 时间线、虚拟化、选择、拖拽、Quick Paste 序号 |
| `ItemCardView` | 类型化卡片、缩略图、来源、时间、Pin 标记 |
| `PreviewPane` | 内联预览、Quick Look 触发、编辑入口 |
| `PinboardBar` | 列表切换、创建、排序、筛选 |
| `StackPanelController` | 独立 Stack 面板 |
| `SettingsWindowController` | SwiftUI 设置窗口 |
| `OnboardingWindowController` | 首次启动引导 |
| `PermissionSheet` | 辅助功能和快捷键失败说明 |

### 10.2 NSPanel

- 使用无边框 `NSPanel`，`styleMask` 包含 `.nonactivatingPanel`、`.borderless`。
- `level = .floating`；`collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]`。
- `canBecomeKey` 返回 true，使面板可在不激活应用的情况下接收键盘输入。
- 打开时记录目标应用；面板本身不成为“来源应用”。
- 底部定位使用当前 `NSScreen.main`，找不到时使用鼠标所在屏幕；边距由设计规范提供。
- 点击外部通过窗口 resign key + 短延迟判断，排除菜单、popover、拖拽和系统弹窗。
- 关闭时隐藏而非销毁，保留布局和滚动状态；临时查询和选择清空。
- 开启屏幕共享隐藏时设置 `sharingType = .none`，不依赖不稳定的实时采集检测。
- 设置窗口是普通窗口，可以激活应用；主面板始终非激活。

### 10.3 时间线与虚拟化

- 使用横向 `LazyHStack` 或 AppKit collection view；只创建可见卡片附近的内容。
- 卡片尺寸固定或有明确上下限，避免滚动抖动。
- 图片缩略图使用缓存和异步加载，不阻塞列表滚动。
- 选中项滚动到可见区域，但用户主动滚动后不强制拉回。
- 多选时卡片显示稳定的选中覆盖层，不改变内容尺寸。
- Quick Paste 角标仅在修饰键按下时渲染，避免常驻 UI 成本。

### 10.4 Compact Mode

- `PanelController` 根据用户拖拽后的高度计算 `isCompact`。
- 阈值由设计规范定义，初版建议 240pt。
- Compact 只改变展示，不改变数据、选择、搜索和快捷键。
- 切换时保留选中项和滚动锚点。

### 10.5 菜单栏与设置

- `NSStatusItem` 使用模板图像，随系统深色/浅色自动适配。
- 左键切换面板，右键显示菜单；暂停状态使用独立图标或角标。
- 菜单项由 `ShortcutRegistry` 动态设置 key equivalent。
- 设置窗口使用 `Settings` 场景或独立 WindowController；关闭后不退出应用。
- 屏幕共享隐藏、登录项、隐私设置修改后立即生效。

### 10.6 焦点与文本输入

- 打开面板时 `@FocusState` 把焦点放到搜索框；列表第一条选中。
- 搜索框使用原生 NSTextField/NSSearchField 行为，输入法组合期间不提交快捷键。
- 文本编辑器使用 `NSTextView` 包装，支持富文本、撤销栈和系统 Writing Tools。
- 列表和搜索框之间用 `Tab` 切换；方向键只移动列表选择。
- 面板关闭前，如果编辑器有未保存内容，必须拦截并确认。

## 11. 快捷键架构

### 11.1 全局热键

- `GlobalHotKey` 封装 Carbon `RegisterEventHotKey` / `UnregisterEventHotKey`。
- 支持全局呼出和 Stack 启动两个全局动作；其他命令只在应用面板/Stack 内生效。
- 注册失败返回明确错误，UI 要求重新绑定或取消。
- 不依赖辅助功能权限。
- 修改快捷键时先注册新热键，成功后再注销旧热键；失败保留旧值。

### 11.2 命令快捷键

- `ShortcutRegistry` 保存动作 ID、默认绑定、当前绑定、作用域和显示名。
- 面板内所有命令由 `PanelKeyHandler` 通过 `ShortcutRegistry` 分发；不能依赖 `NSMenuItem` key equivalent，因为 nonactivating panel 可能在应用未激活时接收键盘。
- 菜单项仍设置 key equivalent 用于展示，并在应用激活时作为辅助入口；真实执行路径必须统一到 Registry。
- 非菜单动作（Quick Paste、部分上下文动作）同样由 `PanelKeyHandler` 处理。
- 文本输入上下文优先交给 `NSTextView`/`NSTextField`，不触发单键命令。
- 固定导航键由列表视图直接处理，不进入 Registry。
- `ShortcutRegistry` 支持单项恢复默认和全部重置。

### 11.3 冲突检测

- 应用内重复绑定：阻止保存，内联显示冲突动作。
- 已知系统保留组合：阻止或警告，包括 `⌘Space`、`⌃Space`、`⌘Tab`、`⌘⇧3/4/5`。
- 全局呼出必须有至少一个非修饰键和一个修饰键。
- 无法检测的系统级冲突允许保存，但提示可能不生效。
- 修改 `⌘C`、`⌘F` 等系统习惯快捷键时要求二次确认。

### 11.4 持久化与显示

- 快捷键存于 `settings` 表的 JSON，不写入代码常量。
- 默认值由代码提供，用户修改后覆盖；恢复默认删除覆盖值。
- 菜单项、按钮提示和 Quick Paste 角标从 Registry 读取，不能硬编码。
- 键盘布局变化时重新生成显示字符串，但保留物理 key code + modifiers。
- 录制快捷键时只接受一次完整按下，`Esc` 取消，`Delete` 清除可选动作。

## 12. 直贴与剪贴板写回

### 12.1 目标应用

- `TargetAppTracker` 记录最后一个非本体前台应用。
- 面板打开时冻结目标 PID 和 bundle ID。
- 目标应用退出或无法激活时，降级为写剪贴板。
- 用户点击其他应用导致面板关闭时，目标失效，不继续粘贴。

### 12.2 写剪贴板

- 所有写入统一经过 `PasteboardWriter`：
  1. `clearContents()`；
  2. 设置原始类型和纯文本回退；
  3. 记录新的 `changeCount`；
  4. 发布写入事件。
- 文本条目写入 UTF-8 字符串、RTF/HTML（如存在）。
- 链接写入 URL 和字符串。
- 图片写入 PNG/TIFF 及“按文件”时可用的文件 URL。
- 文件写入文件 URL 列表；文件副本必须存在。
- 颜色写入 hex 字符串。
- 每次写入都附带内部标记类型，供捕获抑制使用。

### 12.3 直贴流程

```text
Return / 双击
  → 检查目标应用和选中内容
  → PasteboardWriter 写入
  → 隐藏面板
  → 激活目标应用
  → 检查辅助功能 + IsSecureEventInputEnabled
  → 等待目标成为前台（超时 300–500ms）
  → 合成一次 ⌘V
  → 更新 last_used_at
  → 关闭面板，焦点留在目标应用
```

- 合成事件使用 `CGEvent`，只设置 `⌘` 和 `V` 的 keyDown/keyUp。
- 不在目标应用中执行其他按键、鼠标或 UI 自动化。
- 安全输入、权限撤销、激活超时和目标退出都走同一降级路径。
- 降级时内容已写入剪贴板，显示“已复制，请按 ⌘V”提示，不弹出阻塞式错误。
- 直贴成功后关闭面板；复制到剪贴板也关闭面板。

### 12.4 多选与纯文本

- 多选按列表顺序构造剪贴板内容。
- 文本/链接按换行连接，图片/文件作为多项目写入。
- 纯文本模式只转换文本表示，图片和文件保持原类型。
- 多选只合成一次 `⌘V`，不循环发送。
- 目标应用不支持多项目时，至少第一项可用，并通过 toast 提示。

### 12.5 Quick Paste

- `PanelKeyHandler` 监听 Quick Paste 修饰键和数字键，显示当前可见结果的序号。
- 数字对应当前结果顺序，不改变选择；触发后复用 `PasteService`，走相同的直贴/回退路径。
- 当前结果少于 9 条时只绑定存在的序号。
- 修饰键来自 `ShortcutRegistry`；切换修饰键后立即重算角标。
- 文本输入框获得焦点时不拦截数字键。

## 13. Paste Stack

### 13.1 状态

`StackCoordinator` 持有：

- 有序条目 ID/内容快照。
- 当前目标应用。
- 是否纯文本。
- 是否反转顺序。
- 是否正在消费。
- 撤销快照。
- 事件 tap 状态。

Stack 是内存状态，不跨应用退出持久化；条目本身仍在历史中。

为控制 `⌘V` 响应延迟，Stack 顶层至少 3 条内容在入队或顺序变化后预取到内存；大对象无法及时加载时显示加载状态，不能在事件回调里同步读 BLOB。

### 13.2 事件 tap

- 仅在 Stack 打开、辅助功能已授权、用户未暂停时安装。
- 使用 `.cgSessionEventTap`、`.headInsertEventTap`，监听 keyDown。
- 只拦截无额外修饰键的 `⌘V`；其他按键和组合直接放行。
- 回调命中后：

```text
拦截用户 ⌘V
  → 校验 Stack 状态和目标前台应用
  → 将顶部条目写入剪贴板
  → 合成一次带内部标记的 ⌘V
  → 将顶部条目移出 Stack
  → 更新 Stack UI
```

- 合成事件带 `eventSourceUserData` 标记，tap 必须忽略该标记，避免递归。
- 从拦截到合成事件的目标延迟预算为 50ms；回调只做入队和最少状态检查，数据库写入、UI 更新和错误处理在串行工作队列完成，大对象必须提前预取。
- 发生 tap timeout 或被系统禁用时重新启用；多次失败则停止 Stack 并提示。
- 事件 tap 在 Stack 关闭、权限撤销、应用退出时立即移除。

### 13.3 从当前选择创建 Stack

- 用户在目标应用按 `⌘⇧C` 时，合成一次 `⌘C`。
- 等待剪贴板 `changeCount` 变化，读取为临时捕获。
- 将该内容加入 Stack，同时按正常规则写入历史；自身写入抑制不能误吞这次用户选择。
- 超时或没有可复制内容时，打开空 Stack 并提示。

### 13.4 消费失败

- 写入剪贴板失败：不移除顶部，不合成按键。
- 目标应用退出：保留 Stack，恢复焦点，提示选择新目标。
- 事件 tap 无法发送：保留队列，提示辅助功能或系统限制。
- 粘贴后无法确认成功：按已消费处理，但保留撤销；不尝试读取目标应用内容确认。

### 13.5 安全限制

- 只在 Stack 会话期间安装事件 tap。
- 不记录拦截到的按键内容。
- 不拦截 `⌘C`、`⌘V` 之外的组合。
- 不在 Paste Clone 自身获得焦点时拦截。
- 不在未授权或屏幕锁定时工作。

## 14. Pinboards、保留与撤销

### 14.1 Pinboard 模型

- 条目通过可空 `pinboard_id` 归属一个 Pinboard。
- `pinboard_position` 使用 REAL 稀疏排序，拖动时取相邻位置中点；过密时重排。
- Pin 不改变历史存在性；固定条目不参与保留期限清理。
- 删除 Pinboard 通过外键 `ON DELETE SET NULL` 解除归属；老条目随后按保留规则清理。
- Pinboard 列表顺序使用 `pinboards.sort_order`。

### 14.2 保留策略

- 默认 30 天；可选 1 天、1 周、1 个月、1 年、永久。
- 清理任务按 `captured_at < cutoff AND pinboard_id IS NULL AND deleted_at IS NULL` 删除。
- 启动、每日定时、修改保留期限后执行。
- 清理前批量返回将删除数量；缩短期限需要用户确认。
- 删除后做增量 vacuum，避免数据库无限膨胀。

### 14.3 清空历史

- `DELETE ... WHERE pinboard_id IS NULL AND deleted_at IS NULL`，固定条目不删除。
- 清空不可撤销，必须二次确认。
- 清空后刷新 UI 和 FTS；保留 Pinboards 和设置。
- 软删除记录不参与清空范围，可单独清理。

### 14.4 撤销

- 删除条目使用软删除，UI 立即隐藏；撤销清空 `deleted_at`。
- 重命名、Pin/Unpin、编辑通过逆操作快照恢复。
- 编辑快照包含必要的旧内容；内存总量设上限（初版 100MB / 20 步），超限丢弃最旧的可撤销项。
- Stack 的移除/粘贴使用独立内存快照。
- 清空历史、保留期限清理、删除 Pinboard 不可撤销。
- 软删除记录在正常退出和下次启动清理。

## 15. 异步增强

### 15.1 缩略图

- 捕获后生成卡片缩略图，最大边长由设计规范定义（初版 512px）。
- 图片使用 ImageIO 解码，保留比例和透明通道。
- 文件使用系统图标或 Quick Look 缩略图；生成失败时使用类型图标。
- 缩略图写入 `thumbnail_data`，不重复生成。

### 15.2 OCR

```text
图片入库
  → 标记 ocr_status = pending
  → OCRService 队列（低优先级，最多 2 并发）
  → Vision 识别文字和归一化包围盒
  → 写 ocr_text / ocr_blocks
  → 同事务更新 FTS.ocr
  → 通知 UI
```

- 使用本地 Vision，不上传图片。
- 支持系统可用语言；语言自动检测失败时使用系统首选语言。
- 图片旋转或替换后重新 OCR，旧 OCR 结果先失效。
- OCR 失败保留图片，状态设为 failed，可手动重试。
- 被忽略/暂停期间捕获的图片不会进入 OCR 队列。

### 15.3 链接元数据

```text
Link 入库
  → link_status = pending
  → LinkPreviewService 获取 HTML
  → 解析 Open Graph / meta / title
  → 下载缩略图（可选）
  → 写入 items.link_*，更新 FTS 标题列
```

- 使用 ephemeral `URLSession`，不带 cookie、缓存或凭据。
- 仅允许 http/https；拒绝 file、data、javascript 等 scheme。
- 超时 8 秒；HTML 响应上限 2MB；重定向最多 3 次。
- 解析失败降级为域名/URL，不阻塞捕获。
- 首次使用前说明会访问目标网页；关闭后不再自动请求。
- 内置 `WKWebView` 使用非持久化数据存储，仅在用户明确打开预览时加载。

### 15.4 索引更新与失败

- 所有增强结果通过 `HistoryStore` 更新主表和 FTS。
- 增强任务失败只更新状态，不删除条目。
- 队列在启动时恢复未完成的 OCR/链接任务；超过重试次数的任务标记失败。
- OCR/链接结果到达时，如果条目已被删除，丢弃结果。

## 16. MCP、App Intents 与 Apple Intelligence

### 16.1 本地 MCP 服务

- 默认关闭，用户在设置中手动开启。
- 监听 `127.0.0.1` 的随机端口，并持久化端口供客户端配置。
- 仅 HTTP/1.1 回环，不使用 TLS；不暴露到局域网。
- Bearer token 认证；每个客户端独立 token，数据库只保存哈希。
- JSON-RPC 2.0；实现 MCP `initialize`、`tools/list`、`tools/call` 和必要的通知。
- 支持 streamable HTTP；如果客户端要求 SSE，提供单连接事件流。
- 初版工具：
  - `search_items(query, filters, limit)`
  - `get_recent_items(limit)`
  - `get_item(id)`
  - `list_pinboards`
  - `create_pinboard(name, color)`
  - `pin_item(item_id, pinboard_id)`
- 不允许写系统剪贴板、删除历史、修改隐私设置或启动事件 tap。
- 请求体限制 1MB；工具返回条目数量上限 100；错误不包含内容。
- 客户端授权记录在 `mcp_clients`；可单独撤销或全部撤销。
- 启动失败（端口占用、权限、网络栈错误）不影响主应用。
- 依赖 NIOHTTP1 时隔离在 `PasteCloneMCP` 模块；如果依赖成本过高，替换为最小 NWListener HTTP 服务器，保持工具接口不变。

### 16.2 Siri Shortcuts / App Intents

- 使用 App Intents 暴露只读/创建类 Intent：
  - 获取最近内容。
  - 搜索历史。
  - 创建文本条目。
  - Pin 条目到 Pinboard。
- 通过系统授权控制访问；首次调用时向用户请求。
- 不自动读取系统剪贴板，只读取已保存历史。
- Intent 不打开主面板；完成后返回结果或明确错误。
- 所有写入走同一 `HistoryStore`，不绕过去重、保留策略和隐私规则。

### 16.3 Apple Intelligence

- Writing Tools：依赖 `NSTextView` 的系统菜单和系统能力，不自行实现模型。
- Intelligent Clipboard：
  - 仅在系统框架可用且用户开启时启用。
  - 使用本地 Foundation Models 或等价本地 API 对候选条目排序/推荐。
  - 输出只作为非侵入式建议，不自动粘贴、不自动修改历史。
  - 不把历史发送到自建服务。
  - 失败、超时或无模型时退回普通时间线，不显示错误。
- 关闭 Apple Intelligence 后，相关入口和建议立即消失。
- 系统可能使用 Private Cloud Compute 的能力必须在隐私说明中披露，不能宣称所有 AI 永远在设备内完成。

### 16.4 文档扫描

- 通过系统 Continuity Camera / 扫描能力获取 PDF 或图片结果。
- 扫描结果走正常捕获入库路径，作为 File 或 Image 条目，来源标记为扫描。
- 不要求安装 iOS 客户端；系统能力不可用时隐藏入口。
- 扫描产生的临时文件在入库完成后删除。

## 17. 隐私与安全

### 17.1 数据保护

- 应用不使用 App Sandbox，依赖 Developer ID 签名、Hardened Runtime 和 notarization。
- 数据目录权限为当前用户可读写（目录 0700、文件 0600）；数据库文件不设置全局可读。
- 不做应用层数据库加密，依赖系统磁盘加密和账户权限；建议用户开启 FileVault。
- 不写剪贴板正文到 `os_log`、崩溃报告或诊断文件。
- 诊断导出只包含版本、配置状态、错误码和匿名计数。
- 不集成分析、广告、崩溃上传 SDK。

### 17.2 剪贴板与权限

- 捕获前先检查暂停、来源应用和敏感类型，避免加载不应保存的内容。
- 辅助功能只在直贴/Stack 时请求，不因普通捕获请求。
- 事件 tap 只在 Stack 期间存在；监听范围限定为 `⌘V`。
- 只发送 `⌘V` 和 Stack 初始选择的 `⌘C`，不控制其他 UI。
- 安全输入状态下不发送合成事件，回退为剪贴板。
- 权限撤销后自动降级，不循环弹窗。

### 17.3 网络

- 应用自身主动网络请求只有链接预览；Apple Intelligence 的网络行为由系统控制并披露。
- 链接预览不经过代理，不附带账号、cookie 或本地历史。
- 解析 HTML 不执行 JavaScript；内置浏览器使用非持久化存储。
- 限制 HTTP 方法、重定向、响应大小和超时。
- 对私网/回环地址默认拒绝元数据抓取，除非后续产品明确支持内网预览；失败时保留 URL。
- 不自动下载链接中的文件或安装包。

### 17.4 富文本与文件

- 富文本展示只加载安全属性，不自动执行内嵌脚本。
- 自动链接需要用户点击才打开。
- 文件内容不自动执行、不自动打开。
- `WKWebView` 与主应用数据隔离，不能访问本地数据库。
- 文件名称和 URL 在 UI 中作为纯文本渲染，不拼接 HTML。

### 17.5 MCP

- 仅回环监听；token 常量时间比较。
- 请求大小、返回条数、并发连接数均有限制。
- 工具权限固定为搜索/读取/Board 管理；不允许剪贴板写入。
- 每次客户端接入都需要显式授权；可随时撤销。
- 访问日志只记录客户端、工具名、时间和结果码，不记录内容。

## 18. 错误处理与恢复

### 18.1 错误域

| 域 | 示例 | 处理 |
| --- | --- | --- |
| Storage | 打开失败、写入失败、迁移失败、磁盘满 | 停写、提示、保留原库、提供重试 |
| Capture | 读取失败、超大对象、文件权限拒绝、类型无法识别 | 跳过本次，不记录内容，必要时提示权限 |
| Permission | 辅助功能拒绝/撤销、文件与文件夹 TCC 拒绝 | 降级为剪贴板或跳过文件，提供设置入口 |
| Shortcut | 注册失败、系统冲突 | 保留旧绑定，提示重新设置 |
| Paste | 目标退出、安全输入、激活超时 | 写回剪贴板，通知手动粘贴 |
| Stack | tap 失败、目标切换、写入失败 | 保留队列，停止消费，提示 |
| OCR | 识别失败、语言包缺失 | 保留图片，允许重试 |
| Link | 超时、DNS、非 HTML、网络关闭 | 回退 URL，不阻断捕获 |
| MCP | 端口占用、未授权、请求过大 | 返回 JSON-RPC 错误，不影响主应用 |
| AI | 模型不可用、超时 | 隐藏或静默回退 |

### 18.2 恢复策略

- 数据库错误优先保护原文件，不自动覆盖或重建。
- 迁移失败回滚到备份，并在下一次启动重试。
- 软删除记录只在成功退出和启动清理时移除。
- 增强任务失败可重试；超过次数进入 failed，由用户手动触发。
- 权限状态每次直贴/Stack 前重新检查，不缓存为永久允许。
- 事件 tap 被系统禁用时重新启用；连续失败停止 Stack，不无限重试。

## 19. 性能设计

### 19.1 目标

| 指标 | 目标 |
| --- | --- |
| 捕获到可检索 | P95 < 1s |
| 面板可交互 | P95 < 300ms |
| 1 万条搜索首批结果 | P95 < 150ms |
| 面板滚动 | 稳定 60fps（受限于显示器） |
| 空闲 CPU | 接近 0，轮询不造成明显耗电 |
| 数据库体积 | 受保留策略控制，不无限增长 |

### 19.2 手段

- 剪贴板轮询只在 changeCount 变化时读取内容。
- 大对象和哈希在后台队列处理，主线程不阻塞。
- 列表虚拟化，图片缩略图异步加载并有内存缓存上限。
- 搜索 100ms debounce、分页、取消旧任务。
- FTS 只保存 token 文本，原始内容留在主表。
- 事务批量更新，避免每字段一次写。
- 缩略图固定尺寸，避免解码原图渲染。
- OCR 低优先级、并发上限 2。
- 链接请求 ephemeral、短超时、并发上限。
- 保留策略清理后做增量 vacuum。
- 性能 signpost 覆盖捕获、写库、搜索、面板显示和直贴。

## 20. 测试策略

完整测试计划、Test ID、权限矩阵和发布门禁见 [TESTING.md](TESTING.md)。

### 20.1 单元测试

- 类型识别：五类内容、优先级、颜色边界、URL 边界、多文件。
- 指纹与去重：相同/不同内容、Pin 状态保留、编辑后指纹。
- 隐私过滤：暂停、忽略应用、transient、concealed、默认 Apple Passwords。
- 搜索 tokenizer：中英文、大小写、全半角、代码标识符、OCR 文本、特殊字符。
- 筛选组合：Type/App/Pinboard/Date 的 AND/OR 和时区。
- 快捷键：默认值、冲突、恢复默认、文本输入隔离、固定导航。
- 保留策略：期限边界、Pin 豁免、清空历史。
- Pinboard：单一归属、排序、删除后归属、搜索。
- 纯文本/多选内容构造。
- 错误映射和降级路径。

### 20.2 集成测试

- 临时 SQLite + 真实迁移：捕获、去重、FTS、编辑、删除、保留清理。
- 模拟 NSPasteboard：类型组合、自身写入抑制、changeCount 跳跃。
- 模拟 TargetAppTracker：前台切换、退出、未知应用。
- 模拟 Accessibility：授权、拒绝、撤销、安全输入、激活超时。
- 模拟事件 tap：`⌘V` 命中、非 `⌘V` 放行、合成事件防递归。
- 模拟网络：成功元数据、超时、重定向、超大响应、私网地址。
- 模拟 OCR：成功、失败、延迟、删除后返回。
- MCP：认证、工具白名单、权限撤销、请求大小限制。

### 20.3 UI 测试

- 打开面板、搜索、选择、预览、编辑、粘贴回退。
- 快捷键录制与冲突提示。
- Pinboard 创建、Pin/Unpin、删除确认。
- 暂停、清空历史、保留期限修改。
- onboarding 和权限说明。
- 空状态和错误状态。

### 20.4 手工测试矩阵

必须在真实 Mac 上覆盖：

- 有/无辅助功能权限。
- 安全输入框、密码管理器、忽略应用。
- 多显示器、全屏 Space、Stage Manager。
- 中文输入法组合输入。
- 屏幕共享/录制时隐藏。
- 锁屏/唤醒/切换用户。
- Time Machine 恢复后启动。
- 强制退出后的数据恢复。
- 1 万条历史、大图片、大文件。
- 链接预览关闭、无网络、超时。
- MCP 客户端连接、撤销、端口冲突。
- Intel 机器（如构建支持）和不同 macOS 26 小版本。

### 20.5 性能与安全测试

- 10k 条目、1GB 内容下的启动、搜索、滚动、清理。
- 连续复制 1000 次的捕获吞吐和去重。
- 数据库迁移前后大小、耗时和失败回滚。
- 模糊测试类型检测和 HTML 元数据解析。
- 检查日志、诊断包、MCP 响应不含敏感内容。
- 抓包验证除链接预览/系统 AI 外无出站请求。

## 21. 工程与构建

### 21.1 目标

| Target | 职责 |
| --- | --- |
| `PasteClone` | App 入口、UI、菜单栏、生命周期 |
| `PasteCloneCore` | 捕获、存储、搜索、快捷键、粘贴抽象、测试 |
| `PasteCloneMCP` | 本地 MCP 服务（可选拆分） |
| `PasteCloneTests` | 单元和集成测试 |
| `PasteCloneUITests` | UI 测试 |

### 21.2 依赖

- GRDB.swift：SQLite、迁移、WAL、FTS。
- SwiftNIO（仅 MCP 模块，可选）：本地 HTTP/1.1 服务。
- 系统框架：AppKit、SwiftUI、Vision、WebKit、QuickLookUI、QuickLookThumbnailing、ApplicationServices、CoreGraphics、Network、AppIntents、FoundationModels（条件）。
- 不引入 Electron、Node 运行时、远程数据库、第三方分析 SDK。

### 21.3 构建设置

- Deployment target：macOS 26。
- 主架构：arm64；是否构建 Universal Binary 由发布配置决定。
- `LSUIElement = YES`。
- Hardened Runtime 开启；Developer ID 签名并 notarize。
- 不启用 App Sandbox。若未来上架 App Store，需要重新评估文件捕获、事件 tap 和 MCP。
- 不声明 Apple Events 自动化权限。
- 登录项使用 `SMAppService.mainApp`。
- 数据目录和日志目录在首次启动创建，设置权限。
- Release 构建关闭详细日志，保留错误码。

### 21.4 开发与发布

- Debug：临时数据库、可注入假时钟/假剪贴板/假权限。
- Release：真实系统服务、签名、notarization。
- 版本号和构建号写入 About；数据库 schema 独立版本。
- 发布包不包含调试符号和测试数据。
- 更新机制暂不在范围内；手动替换 App 并保留数据目录。

## 22. 已知风险与待确认

| 风险 | 影响 | 缓解 |
| --- | --- | --- |
| SQLite BLOB 存储大文件 | 内存峰值、数据库膨胀 | PayloadStore 抽象；压测后切换本地附件目录 |
| CJK FTS token 方案 | 搜索精度/体积 | 单字+双字 token；用真实语料压测 |
| 事件 tap 被系统禁用 | Stack 不可用 | 只会话期安装；超时重启；失败降级 |
| 无辅助功能权限 | 直贴不可用 | 完整剪贴板回退 |
| 安全输入阻止合成按键 | 直贴失败 | 检测并提示手动粘贴 |
| 屏幕采集隔离 | 隐私承诺 | 开启设置时直接设置 `sharingType = .none`，不依赖实时检测；能力不足时使用手动演示模式 |
| MCP HTTP 实现复杂度 | 进度和稳定性 | 隔离模块；NIO；最小工具集 |
| Apple Intelligence API 可用性 | 功能差异 | 条件编译/运行时检测；不可用时隐藏 |
| 链接抓取 SSRF/隐私 | 安全 | 仅 http/https、拒绝私网、限制大小/重定向、无 cookie |
| 非沙盒分发 | 安全与分发限制 | Developer ID + 硬运行时；不上架 App Store |
| 目录/超大文件 | 捕获失败或数据膨胀 | 作为待确认项；先支持常规文件，明确提示 |

### 22.1 待确认

1. 大对象最终使用 SQLite BLOB 还是本地附件目录；切换阈值由压测决定。
2. 文件夹复制是否保存目录结构，还是只支持常规文件。
3. 单条文件大小上限和超限提示。
4. 官方 Paste 的去重、Pinboard 删除和 `⌘C` 关闭行为，需用客户端实测校正。
5. MCP 使用 NIOHTTP1 还是最小 NWListener 实现。
6. 链接预览是否允许内网地址；默认按拒绝处理。
7. Apple Intelligence 可用机型和 API 版本。
8. 英文界面和本地化范围。

## 23. 实施顺序

| 阶段 | 架构任务 |
| --- | --- |
| M1 | Xcode 工程、Core 包、GRDB 迁移、菜单栏、NSPanel、五类捕获、时间线、保留策略基础 |
| M2 | FTS/tokenizer、OCR、预览、富文本编辑、缩略图、链接元数据基础 |
| M3 | 全局热键、命令快捷键、直贴、辅助功能、Quick Paste、Stack 事件 tap |
| M4 | Pinboards、隐私设置、暂停、屏幕共享隐藏、多显示器、Compact Mode、撤销 |
| M5 | MCP、App Intents、Apple Intelligence、文档扫描、链接内置浏览器 |
| M6 | 性能、迁移、权限矩阵、功能对齐清单逐项验收、签名与 notarization |

## 24. 参考

- [PRD](PRD.md)
- [测试计划](TESTING.md)
- [功能对齐清单](FEATURE_PARITY.md)
- [README](../README.md)
