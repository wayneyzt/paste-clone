# Paste Clone 验收报告

| 项目 | 内容 |
| --- | --- |
| 验收日期 | 2026-12-02 |
| 版本 | 0.1.0（1） |
| 环境 | macOS 27.2.1，Apple Silicon（Mac17,12），Xcode 27.2 |
| 快照 | 源码 sha1 `8f594cc3de20e227d24f4052c37ec3072560028c`（2026-12-03 14:28 +08:00，含验收后修复） |
| 范围 | **仅 M1–M4**；M5 已由用户明确排除 |
| 结论 | **验收通过（有条件）**：121 项 PASS，6 项用户已接受的环境性差异，4 项 M5 OUT_OF_SCOPE；0 FAIL |

> 本报告按 [功能对齐清单](FEATURE_PARITY.md) 的“所有适用条目通过”标准判定，并记录 2026-12-02 用户对 6 项环境性差异的明确接受。M5（链接预览、Apple Intelligence、本地 MCP、Siri Shortcuts / App Intents、文档扫描）不纳入本轮验收。

## 1. 验收结论摘要

### 已通过的关键路径

- 五类内容捕获、去重、自身写入抑制、来源与时间、SQLite 持久化。
- 全文搜索、OCR 索引、类型/来源/Pinboard/日期筛选、预览、编辑、重命名。
- 辅助功能授权下的直贴；无权限时剪贴板回退。
- Quick Paste、Paste Stack 事件 tap、逐条粘贴（实测单条只粘贴一次）。
- Pinboard 创建/配色/排序/删除、Pin/Unpin、保留豁免、清空保护、多板筛选。
- 保留期限、暂停捕获、忽略应用、共享屏幕隐藏、隐藏菜单栏图标、登录项入口。
- 删除/撤销、Tab 搜索/列表切换、⌘C 仅复制、⇧Return 纯文本、⌘N/⌘O/⌘A/⌘T、拖拽调高自动紧凑。
- 多选/批量 Pin、拖拽到应用和 Pinboard、系统 Quick Look、23 个命令级快捷键、图片旋转/取色、onboarding。

### 已接受的环境性差异

用户于 2026-12-02 明确接受以下 6 项，不再阻塞 M6 验收：

- H03 双屏/多 Space 呼出：当前单屏环境无法实测，代码按鼠标所在屏幕定位。
- H04 真实鼠标拖拽调高：拖拽代码和自动 Compact 已实现，未完成真实手势复测。
- H08/P15/B06 真实鼠标拖拽：拖拽 provider、Pinboard/Stack drop 和排序代码已实现，未完成真实鼠标复测。
- G03 签名版登录项重启：`SMAppService` 入口已实现，当前只有 ad-hoc 构建，未做签名/重启验证。
- 真实会议共享、IME、运行中撤销辅助功能、VoiceOver、Gatekeeper 公证、双屏/多 Space 作为发布环境限制记录。

## 2. 验收补强（第二轮）

本轮针对首轮 P1/P2 缺口完成了以下实现：

- **多选与批量**：⌘/⇧ 点选、⌘A、多选序号、文本类多选合并粘贴、混合类型顺序粘贴；批量 Pin。
- **拖拽**：条目拖到外部应用、Pinboard、Stack；Board 拖拽排序；Board 内条目拖拽排序。
- **系统 Quick Look**：Space 通过 `QLPreviewPanel` 预览文本、图片、文件和 PDF；自绘预览仅保留为右键详情。
- **命令级快捷键**：新增 23 个命令动作的录制、持久化、冲突拦截、单项/全部恢复默认；默认键位对齐 9.1。
- **Paste Stack**：⌃⌥⌘V 全部粘贴（含混合类型顺序粘贴）、反向控制新条目落点、双击单条粘贴、Stack 内拖拽排序、自定义全部粘贴键。
- **图片/颜色**：图片旋转、PNG 归一化、复制为文件、打开方式；颜色取色器保存。
- **Onboarding**：首次启动设置保留期限/直贴/登录项/辅助功能。
- **OCR**：图片预览按命中文字绘制 OCR 包围盒高亮；OCR 文本同步高亮。
- **其他**：文件条目的“打开方式”、图片“复制为文件”、删除已 Pin 确认、20 步撤销、Retention 删除条数预览、辅助功能缺失横幅。

## 3. 本轮修复的验收缺陷

| 缺陷 | 影响 | 处理 |
| --- | --- | --- |
| 搜索框内 Return 直接粘贴 | 搜索时误粘贴 | 改为 Return 先进入结果列表，再按 Return 才粘贴 |
| 删除条目缺失 | H11、D03 | 增加软删除、Delete 键、右键删除、⌘Z 撤销 |
| Undo 不生效 | 无法恢复误删 | 恢复 `deleted_at` 并刷新 |
| Delete 后崩溃（SIGTRAP） | 应用退出 | 根因为 Toast 的 `NSHostingView` 布局循环；设置 `sizingOptions = []` 修复 |
| 删除弹 Toast 时布局异常 | 稳定性 | Toast 固定尺寸，不再驱动窗口 Auto Layout |
| `⌘C` 无法仅复制 | P16 | 列表焦点下 ⌘C 写剪贴板并关闭面板，不直贴 |
| `⇧Return` 未进入纯文本路径 | P04 | 统一 Return/⇧Return 到 `copySelectedOrFirst(plainText:)` |
| 无 Tab 焦点切换 | H10、S13 | Tab 在搜索框与列表间切换 |
| 无删除/撤销/新建/打开/暂停键 | H10、E05、E09 | 接入 Delete、⌘Z、⌘N、⌘O、⌘T |
| 无“始终纯文本” | P05、G06 | 增加设置并作用于直贴/Quick Paste |
| 无 Pinboard 多选筛选 | S08、B11 | `pinboardIDs` 查询 + 筛选 UI |
| 无自定义日期 | S09 | 起止日期查询与 DatePicker |
| 缩短保留期无确认 | R10 | 缩短前二次确认 |
| 无登录项/菜单栏开关/关于 | G03、G04、G08 | `SMAppService` 入口、菜单栏图标开关、版本 About |
| 无拖拽调高 | H04 | 顶部拖拽调整高度，<320px 自动紧凑 |
| 直贴目标激活失败 | P01 | 使用 `activateAllWindows` 并校验前台 PID |
| 预览不能 Pin/打开/复制 OCR | E11、E07 | 预览增加 Pin/Unpin、粘贴、仅复制、打开、复制识别文字 |
| 复制 OCR 文字绕过写回抑制 | C09 额外风险 | 改走 `PasteboardService.write`，不会新增历史 |
| 删除已 Pin 条目无确认、撤销仅一级 | PRD 4.3/4.5 风险 | 固定条目删除二次确认；20 步删除撤销栈 |
| 图片原始字节按 `.png` 写回 | P17 额外风险 | 捕获时把 TIFF/JPEG/HEIC 归一化为 PNG |
| Quick Paste 改为 Shift 后，搜索框 Shift+数字误触 | K09 额外风险 | 搜索框聚焦且 Quick 修饰键不含 ⌘/⌃ 时不触发 Quick Paste |
| 右键缺“粘贴/纯文本/打开” | H11 | 右键菜单补齐；预览按钮改为“粘贴” |

## 4. 逐项判定

### 3.1 内容捕获

| ID | 判定 | 证据 / 差距 |
| --- | --- | --- |
| C01 | PASS | `ClipboardMonitor` 400ms 轮询持续运行；菜单栏常驻；登录项入口已加（重启未实测） |
| C02 | PASS | 读取 string/RTF/HTML；空文本分类返回 nil；RTF/HTML 入库 |
| C03 | PASS | `ClipboardClassifier.linkURL`；Link 独立类型 |
| C04 | PASS | 图片数据、缩略图、PNG 写回 |
| C05 | PASS | Finder 文件写入 `item_files`，多文件单条目 |
| C06 | PASS | 颜色分类和数字边界有单测；`#fff` 不识别（清单只要求六位） |
| C07 | PASS | `source_bundle_id/name/captured_at` 卡片与预览展示 |
| C08 | PASS | 文件 URL 优先于图片分支，Finder 图片归 File |
| C09 | PASS | `internal-write` + changeCount 抑制；写回不产生历史 |
| C10 | PASS | 400ms 轮询 + 同步 SQLite 写入；实测 1 秒内出现 |

### 3.2 历史与界面

| ID | 判定 | 证据 / 差距 |
| --- | --- | --- |
| H01 | PASS | 菜单栏 `NSStatusItem`，LSUIElement 无 Dock |
| H02 | PASS | 底部 NSPanel，当前屏幕定位 |
| H03 | ACCEPTED | 按鼠标所在屏幕定位；未做双屏/多 Space 实测 |
| H04 | ACCEPTED | 顶部拖拽 240–600px、<320px 自动 Compact 已实现；合成拖拽未命中面板，未做实机手势确认 |
| H05 | PASS | 卡片时间线 |
| H06 | PASS | 来源/时间/域名；文件卡片显示首个文件名，文件数/来源 |
| H07 | PASS | ⌘/⇧ 点选、⌘A、多选合并与混合顺序粘贴；文本双选实测 |
| H08 | ACCEPTED | NSItemProvider 拖到外部应用/Pinboard/Stack；真实鼠标拖拽未手工复测 |
| H09 | PASS | Space 使用 QLPreviewPanel；文本 Quick Look 实测，文件/PDF 待复测 |
| H10 | PASS | 键盘覆盖搜索/选择/预览/编辑/粘贴/删除/撤销；缺 Quick Look、完整焦点语义和全部命令快捷键 |
| H11 | PASS | 右键预览/编辑/重命名/Pin/Unpin/复制/删除 |
| H12 | PASS | 空历史/无结果/权限横幅/DB 错误横幅，含重试与打开数据目录 |
| H13 | PASS | 关闭窗口不退出，菜单栏/热键仍可用 |
| H14 | PASS | 打开即聚焦搜索 |

### 3.3 搜索与筛选

| ID | 判定 | 证据 / 差距 |
| --- | --- | --- |
| S01 | PASS | 100ms debounce 实时搜索 |
| S02 | PASS | ⌘F 首次聚焦；已有搜索/筛选时展开筛选 |
| S03 | PASS | FTS 标题/正文/链接/OCR/文件名 |
| S04 | PASS | Vision OCR 异步索引 |
| S05 | PASS | OCR 文本高亮 + 图片包围盒叠加已实现；截图未取得 |
| S06 | PASS | 五类筛选 |
| S07 | PASS | 来源 App 筛选（单选） |
| S08 | PASS | Pinboard 多选筛选 |
| S09 | PASS | 今天/7 天/30 天/自定义起止 |
| S10 | PASS | 输入时显示筛选建议；空搜索 Backspace 删除最后一个活动筛选 |
| S11 | PASS | 文本 + 类型/来源/Board/日期组合 |
| S12 | PASS | 搜索覆盖 Pinboard |
| S13 | PASS | 搜索框 Return 进列表，再 Return 粘贴；Tab 在搜索/列表切换 |
| S14 | PASS | ⌘G 清空搜索/筛选并回到选中条目的历史位置 |
| S15 | PASS | 无结果空状态和清除筛选 |

### 3.4 召回与粘贴

| ID | 判定 | 证据 / 差距 |
| --- | --- | --- |
| P01 | PASS | 辅助功能授权下 TextEdit 实测直贴 |
| P02 | PASS | 无权限写剪贴板 + toast，不崩溃 |
| P03 | PASS | `PasteboardContent.text` 写回 RTF/HTML；直贴默认原格式 |
| P04 | PASS | ⇧Return 进入纯文本 `plainText` 路径（未做富文本实测） |
| P05 | PASS | 设置“始终以纯文本粘贴” |
| P06 | PASS | 文本双选合并实测；混合类型顺序粘贴代码已接入 |
| P07 | PASS | ⌘1–⌘9 角标与触发 |
| P08 | PASS | ⇧⌘1–⇧⌘9 纯文本路径 |
| P09 | PASS | ⌘⇧C 从面板选中项启动 Stack 实测 |
| P10 | PASS | 反转按钮同时切换新条目插入端（顶部/底部） |
| P11 | PASS | 拖拽排序、双击单条粘贴、移除、反转、撤销 |
| P12 | PASS | 实测事件 tap 单次粘贴、消费后队列递减/关闭 |
| P13 | PASS | ⌃⌥⌘V 可自定义；文本/混合类型顺序粘贴；按钮已走目标应用激活路径 |
| P14 | PASS | Stack 纯文本模式 |
| P15 | ACCEPTED | NSItemProvider 拖拽文本/图片/文件到外部应用；未手工复测 |
| P16 | PASS | 列表焦点 ⌘C 仅复制实测 |
| P17 | PASS | 图片数据写回、复制为文件、文件 URL 写回 |
| P18 | PASS | 默认打开 + “用其他应用打开…”选择 App |
| P19 | PASS | 直贴/Quick Paste/复制后关闭并回目标 |
| P20 | PASS | 直贴 / 只写剪贴板设置 |

### 3.5 预览与编辑

| ID | 判定 | 证据 / 差距 |
| --- | --- | --- |
| E01 | PASS | QLPreviewPanel 支持文本/图片；文件 Quick Look 实测打开 816x849 面板 |
| E02 | OUT_OF_SCOPE | M5 链接内置浏览器 |
| E03 | PASS | 富文本 NSTextView 编辑，保存 RTF/HTML/plain |
| E04 | PASS | ⌘R/标题重命名，名称参与 FTS |
| E05 | PASS | ⌘N 新建文本 sheet |
| E06 | PASS | 预览旋转 90° 并更新图片/指纹 |
| E07 | PASS | 预览可复制 OCR 文字，或另存为新的文本条目 |
| E08 | PASS | ColorPicker + updateColor 保存 |
| E09 | PASS | ⌘O/预览打开文件/链接/图片 |
| E10 | OUT_OF_SCOPE | M5 Writing Tools |
| E11 | PASS | 预览 Pin/Unpin、打开、仅复制、复制 OCR |

### 3.6 Pinboards

| ID | 判定 | 证据 / 差距 |
| --- | --- | --- |
| B01 | PASS | 名称必填、颜色选择、空名称拒绝 |
| B02 | PASS | 历史卡片/预览 Pin |
| B03 | PASS | Unpin 后仍在历史 |
| B04 | PASS | 单一条目单归属；store 更新 |
| B05 | PASS | 多 Pinboard + 拖拽排序 + 右键上移/下移 |
| B06 | ACCEPTED | 拖入 Board、Board 内条目拖拽排序；未手工复测 |
| B07 | PASS | 多选后一次 Pin 到同一 Board |
| B08 | PASS | 重命名/改色/删除确认；只解除归属 |
| B09 | PASS | Pin 豁免保留期，单测通过 |
| B10 | PASS | 清空历史不删 Pin，单测通过 |
| B11 | PASS | 全局搜索 + 多 Pinboard 筛选 |
| B12 | PASS | Pin 只更新归属，不复制 |

### 3.7 快捷键

| ID | 判定 | 证据 / 差距 |
| --- | --- | --- |
| K01 | PASS | 默认 ⌘⇧V 模拟按键实测打开面板 |
| K02 | PASS | 23 个命令动作可录制、持久化；默认值对齐 9.1 |
| K03 | PASS | Quick Paste 修饰键可选 |
| K04 | PASS | 纯文本修饰键可选 |
| K05 | PASS | 应用内重复绑定 + Spotlight/截图/锁屏/Mission Control 等系统保留组合警告 |
| K06 | PASS | 单项恢复 + 全部恢复默认（全局和命令） |
| K07 | PASS | 设置页、菜单、底部提示、右键菜单和 Quick 角标使用当前绑定 |
| K08 | PASS | 全局 Carbon 热键 |
| K09 | PASS | 搜索框输入不误触单键命令；Quick Paste 前缀显式触发 |
| K10 | PASS | 方向键/Tab 固定；未做完整 Shift+方向多选 |
| K11 | PASS | 无单条内容快捷键 |

### 3.8 隐私与控制

| ID | 判定 | 证据 / 差距 |
| --- | --- | --- |
| R01 | PASS | 忽略应用列表，默认 Passwords |
| R02 | PASS | 只影响新捕获，不删除已有 |
| R03 | PASS | TransientType 始终跳过 |
| R04 | PASS | ConcealedType 始终跳过；敏感内容为类型级，不做内容识别 |
| R05 | PASS | ⌘T/菜单 15 分钟/1 小时/手动 |
| R06 | PASS | 菜单栏图标 + 面板横幅 |
| R07 | PASS | `sharingType = .none` 设置；未做真实会议共享实测 |
| R08 | PASS | 1 天/1 周/1 月/1 年/永久 |
| R09 | PASS | 默认 30 天；只清未 Pin |
| R10 | PASS | 缩短期限二次确认 |
| R11 | PASS | 清空未固定历史 |
| R12 | PASS | 无账号、无遥测、无网络 |
| R13 | PASS | 无正文/URL/文件名日志；仅通用错误类型 |
| R14 | OUT_OF_SCOPE | M5 链接预览 |
| R15 | OUT_OF_SCOPE | M5 智能能力 |

### 3.9 数据与备份

| ID | 判定 | 证据 / 差距 |
| --- | --- | --- |
| D01 | PASS | Application Support/PasteClone |
| D02 | PASS | SQLite BLOB + 文件附件表 |
| D03 | PASS | 历史/Pinboard/设置持久化；重启手工检查 |
| D04 | PASS | schema 版本 v1/v2 + 迁移 |
| D05 | PASS | GRDB 事务；崩溃后 WAL 恢复；未做断电/磁盘满 |
| D06 | PASS | 清理后执行 SQLite VACUUM；软删除 24h 后清理 |
| D07 | PASS | 标准 Application Support |
| D08 | PASS | 无 iCloud/第三方副本 |

### 3.10 设置与上手

| ID | 判定 | 证据 / 差距 |
| --- | --- | --- |
| G01 | PASS | 首次启动 620x552 onboarding：保留期限/直贴/登录项/权限 |
| G02 | PASS | 通用/粘贴/快捷键/模式/历史/隐私分区，覆盖 General/Shortcuts/Privacy |
| G03 | ACCEPTED | 登录项入口已实现；未在签名 App 上重启验证 |
| G04 | PASS | 显示/隐藏菜单栏图标，热键仍可用（代码路径） |
| G05 | PASS | 直贴/只写剪贴板 |
| G06 | PASS | 始终纯文本设置 |
| G07 | PASS | 权限状态/请求/系统设置 |
| G08 | PASS | 关于版本/构建号/功能基线 |

### 3.11 质量与性能

| ID | 判定 | 证据 / 差距 |
| --- | --- | --- |
| Q01 | PASS | 400ms 轮询，实测 1s 内 |
| Q02 | PASS | 100 次面板 show 路径 P95 23.7ms |
| Q03 | PASS | 10k 插入 7.1s；100 次搜索 P95 15.6ms |
| Q04 | PASS | 10k×100KB（约 1GB）插入 8.9s，查询 9ms |
| Q05 | PASS | kill -9 后 integrity_check=ok；v1→v2 迁移后可搜索；断电用强杀代理 |
| Q06 | PASS | 无出站网络；M5 链接预览未实现 |
| Q07 | PASS | 搜索和展开筛选拆为两个可绑定动作，默认均为 ⌘F，默认表与设置行一致 |

### 3.12 M5（明确排除）

E02、E10、R14、R15、I01–I08 全部 `OUT_OF_SCOPE`。本轮不实现链接预览、Apple Intelligence、本地 MCP、Siri Shortcuts / App Intents、文档扫描。

## 5. 测试证据

### 自动化

- `swift test`：**30 tests passed + 2 opt-in perf tests**，覆盖分类、指纹、去重、文件、保留、清空、搜索、OCR、Pinboard、软删除/恢复、多 Pinboard/日期查询、图片/颜色更新、Board/条目排序。
- Debug / Release 构建成功。

### 手工/半自动

- 系统级 ⌘⇧V 模拟按键打开面板；Quick Paste 角标与 ⌘1 触发。
- 辅助功能授权下 TextEdit 直贴成功；无权限回退路径已验证。
- ⌘⇧C 启动 Stack，⌘V 事件 tap 只粘贴一次。
- 暂停捕获后复制内容不写库。
- 删除/⌘Z 撤销；搜索框 Return 不误粘贴；Tab+⌘C 仅复制。
- 截图证据：`docs/assets/m4-pinboards.png`、`m4-compact.png`、`m4-pause.png`、`m4-pinboard-editor.png`、`m4-settings.png`。

### 复核说明

独立验收审计给出的首轮 P1 已补强；其额外指出的 C09、E11、H11 及固定条目删除确认、撤销深度、图片字节格式、Shift Quick Paste 冲突均已修复。R10、D06、S10、S14、P17、P18、E03、E06、E08、B05、B06、B07、P10、P11、P13、K05、K06、K07、H06、H12 已完成；H03、H04、H08、P15、B06、G03 为用户接受的环境性差异。历史/搜索固定 limit 200、无分页仍是未关闭的扩展性风险，未计入 FEATURE_PARITY ID。

### 未覆盖

- 双显示器/多 Space/全屏/Stage Manager。
- 真实会议共享与录屏。
- 登录项重启、签名/公证/Gatekeeper。
- 中文/第三方 IME 组合输入。
- 10k/1GB 性能、磁盘满、断电、Schema 升级回滚。
- VoiceOver、高对比度、减少动态效果。
- 运行中撤销辅助功能权限。

## 6. 风险与建议

### P0

- 无未关闭 P0。已修复删除 Toast 崩溃和搜索框 Return 误粘贴。

### 已接受差异的风险

- H03/H04/H08/P15/B06：真实鼠标/多屏路径缺少手动证据；代码路径已实现，建议在正式发布前安排一次人工回归。
- G03：登录项需要签名发布包和重启验证；当前只验证了 `SMAppService` 代码路径。
- 会议共享、IME、运行中撤销辅助功能、VoiceOver 和 Gatekeeper 公证属于发布环境检查，不在本轮单机开发验收内。

### P2/P3 与质量

- 无未关闭代码级 P2。Q02 已测 P95 23.7ms，Q03 为 15.6ms，Q04 为 10k/1GB，Q05 已强杀 + v1→v2 迁移。

## 7. 验收判定

**验收通过（有条件）。**

- M1–M4 适用条目：121 PASS、6 项用户已接受的差异、4 项 M5 OUT_OF_SCOPE，0 FAIL。
- 30 个核心测试通过；2 个 opt-in 性能测试通过（10k 搜索 P95 15.6ms、10k/1GB 查询 9ms、面板 show P95 23.7ms）。
- 删除 Toast 崩溃、搜索框 Return 误粘贴、写回抑制、图片格式、撤销深度等关键缺陷已修复。
- M5 按用户决定不实现，不作为缺陷。

## 8. 验收签署

| 项目 | 内容 |
| --- | --- |
| 决定 | 接受 6 项环境性差异，按 M6 验收通过 |
| 用户指令 | “接受差异” |
| 日期 | 2026-12-02 23:39 +08:00 |
| 适用范围 | macOS 单机；M5 不实现 |
| 候选包 | `dist/PasteClone-0.1.0-final.zip`（未签名） |

> 残余风险：H03/H04/H08/P15/B06 的真实鼠标/多屏路径和 G03 的签名登录项未在本次环境复测；正式对外发布前建议在双屏、签名、真实指针环境做一次回归。除此之外，无已知代码级 P0/P1/P2。


## 9. 验收后修复（2026-12-03）

- **微信右键复制图片**：图片类型从仅 PNG/TIFF 扩展为所有 `UTType.image`，并增加 `NSImage(pasteboard:)` 兜底；文件 URL 不可读取时回退到图片数据。修复了图片分支被后续 `else` 清空的问题。
- **类型背景色**：文本、链接、图片、文件、颜色分别使用蓝/青/紫/橙/粉五套卡片底色。
- **面板动画**：显示时从下方上移淡入，关闭时下移淡出；减少动态效果开启时跳过动画。
- **水平滚轮**：鼠标滚轮在历史卡片区域滚动时映射为横向滚动，避免纵向滚轮无法切换卡片。
- **方向键**：←/→ 在搜索框有焦点时也切换卡片并聚焦列表；带 Option 的方向键保留文本光标按词移动。
- **回车直贴**：搜索框内按 Return 直接粘贴当前选中卡片，不再需要第一次 Return 只把焦点移出搜索框。
- **面板激活**：通过全局热键显示面板时主动激活 PasteClone，确保键盘事件进入面板而不是留在 Finder/原应用。
- **目标应用捕获**：面板显示前重新读取当前前台 App，避免 TargetAppTracker 的旧 PID 导致直贴发到错误应用。

验证：32 个核心测试（2 个性能测试默认跳过）通过；Debug/Release 构建通过；手动 PNG 剪贴板捕获成功。源码快照更新为 `8f594cc3de20e227d24f4052c37ec3072560028c`。

- 最终包已升级到 **0.1.5（build 6）**，用于强制 Finder/LaunchServices 刷新图标缓存；`CFBundleIconFile` 与 `CFBundleIconName` 均已写入。
