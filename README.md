# BiuBiu便签

macOS 桌面便签。原生 SwiftUI + AppKit，菜单栏常驻，每条便签是一个独立的悬浮窗口——贴在屏幕边缘会自己侧移出去，只留一条圆角边，随时能再拉出来。

免费开源，代码在 https://github.com/luffydz/BiuBiu-Notes

<img src="docs/images/00-cover.png" width="520" alt="BiuBiu便签封面">

## 特性

- **独立的便签窗口**：每条便签一个窗口，可拖动、缩放，位置和大小自动记住
- **边缘自动缩进**：贴到屏幕左/右边缘后自动侧移出去，只留一条 12pt 的圆角边，鼠标碰到就滑出来；鼠标离开又立刻收回，且在所有桌面都可见
- **任务清单**：一行行勾选，回车接着加，已完成的自动加删除线
- **两层提醒**：整条便签可以设提醒，清单里的**每条任务也有自己的铃铛**，互不覆盖，各按各的时间提醒
- **六套配色**：奶油黄、樱花粉、晴空蓝、薄荷绿、薰衣草、石墨灰
- **置顶可选**：默认跟普通窗口一样，点图钉才浮在最上层
- **纯本地**：无账号、无网络请求，数据是两份可读 JSON

## 界面

| 文字便签 | 任务清单 |
| --- | --- |
| <img src="docs/images/01-text-note.png" width="420"> | <img src="docs/images/02-checklist.png" width="420"> |

| 提醒弹窗 | 边缘收起 |
| --- | --- |
| <img src="docs/images/03-reminder.png" width="420"> | <img src="docs/images/04-dock.png" width="420"> |

## 编译 / 运行

需要 macOS 14+ 与 Xcode 命令行工具。

```bash
./build.sh                    # 编译并打包出 dist/BiuBiu便签.app
open "dist/BiuBiu便签.app"     # 启动
```

首次启动会自动创建一条欢迎便签。

> 本工程用 SwiftPM，`swift build` 在带沙箱的环境里需要 `--disable-sandbox`（`build.sh` 已带上）。

## 快捷键

| 操作 | 快捷键 |
| --- | --- |
| 新建便签 | `⌥⌘N` |
| 收起 / 展开全部窗口 | `⌥⌘H` |

其余操作都在菜单栏下拉菜单和窗口右上角。

## 用法速览

| 想做的事 | 怎么做 |
| --- | --- |
| 新建 | 菜单栏图标 → 新建便签，或 `⌥⌘N` |
| 移动 / 缩放 | 拖窗口空白处 / 拖窗口边缘 |
| 换颜色 | 右上角调色板 |
| 置顶 | 右上角图钉（默认不置顶） |
| 变清单 | 右上角清单图标，把现有文字按行拆成任务 |
| 整条提醒 | 右上角铃铛 → 15/30/60 分钟、自定义分钟、或指定日期时间 |
| 单条提醒 | 清单每行最右侧的小铃铛 → 同一套时间选项，只提醒这一条 |
| 删除一条任务 | 鼠标悬停该行 → 右侧 ✕ |
| 关闭窗口 | 右上角 ✕（便签仍留在菜单栏列表） |
| 彻底删除 | 菜单栏图标 → 删除便签 → 选那条，或窗口内右键 → 删除 |

详细说明（含多桌面行为、提醒不弹的排查）见 [docs/使用指南.md](docs/使用指南.md)。

## 已知限制

- **全屏 App 所在的空间**：普通窗口进不去全屏空间，所以便签在全屏 App 的空间里无法选中，也可能在调度中心里被系统带到便签原本所属的桌面。这是 macOS 对跨空间窗口的限制，不是便签自身的行为。
- **通知是否弹横幅**由系统决定：如果「通知样式」被设成"无"、开了专注模式或「定时推送摘要」，通知只会进通知中心、不弹横幅。App 端无法绕过。
- 应用未做签名公证，首次打开如被系统拦，请在「系统设置 → 隐私与安全性」里允许。

## 数据位置

```
~/Library/Application Support/StickyNotes/notes.json    # 便签内容、颜色、置顶、清单条目、提醒时间
~/Library/Application Support/StickyNotes/layout.json   # 每条便签的窗口位置和大小
```

两份都是可读 JSON，复制这两个文件即可完成备份/迁移。

## 源码结构

```
Sources/StickyNotes/
  StickyNotesApp.swift       入口，只留一个占位的 Settings 场景
  AppDelegate.swift          启动流程、全局快捷键注册
  Note.swift                 便签模型（文字/清单条目/提醒）+ 六套配色
  NoteStore.swift            内存状态 + JSON 持久化（内容与布局分文件）
  NoteWindowManager.swift    便签窗口的打开/关闭/新建/删除
  NoteWindowController.swift 单条便签窗口（无标题栏样式、位置记忆、边缘缩进、层级同步）
  NoteView.swift             便签界面（工具栏 / 编辑器 / 清单 / 提醒弹窗 / 状态栏）
  StatusMenuController.swift 菜单栏图标 + 原生下拉菜单（NSStatusItem + NSMenu）
  HotKeyManager.swift        Carbon 全局快捷键（无需辅助功能权限）
  ReminderScheduler.swift    系统本地通知（整条提醒 + 单条提醒）
Resources/
  AppIcon.icns               应用图标
  icon-1024.png              图标源图
tools/
  make-icon.swift            重新生成图标（在仓库根目录执行：swift tools/make-icon.swift）
  make-mockups.swift         重新生成文档里的界面图（1080×1440，一套 5 张）
  check-icon.swift           检查系统实际读到的 app 图标
build.sh                     编译 + 打包 + ad-hoc 签名
```

## 许可证

MIT 许可，免费使用、修改、分发（含商用），保留版权声明即可。详见 [LICENSE](LICENSE)。
