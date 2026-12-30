# 我的电脑 · MyComputer

把 **Windows 资源管理器的使用体验** 搬到 macOS 的一个访达（Finder）替代品：原生 Swift + AppKit，
真正的剪切粘贴（⌘X / ⌘V）、可输入路径的地址栏、7z / ZIP 直接浏览、双栏模式，
另外还有访达式的**分栏递进**视图（9 种布局里的第 9 种，⌃⇧9）：一列一列往右展开，逐层查看目录。

> 本仓库是开源项目 **[Arbor](https://github.com/iebb/arbor)** 的个性化分支，
> **功能绝大部分来自原作者，本分支改了品牌与图标，并新增了一个「分栏」视图**。

---

## 致谢 · Credits

感谢 **ieb**（[@iebb](https://github.com/iebb)）开源了 Arbor —— 这份代码的绝大部分都是他的工作：

- 上游仓库：<https://github.com/iebb/arbor>（MIT License）
- 上游官网：<https://arbor.ieb.app>
- 上游完整功能说明：见本仓库 [`docs/README.upstream.md`](docs/README.upstream.md)

如果这个工具帮到了你，请优先给上游项目点个 ⭐，那才是真正的心血所在。

---

## 本分支改了什么

| 项目 | 上游 Arbor | 本分支 我的电脑 |
|---|---|---|
| 应用名（访达 / 菜单栏 / 关于面板） | Arbor | 我的电脑（英文界面为 My Computer） |
| 应用图标 | 绿色树形 squircle | Windows「我的电脑」显示器造型，按 macOS 图标规格绘制 |
| Bundle ID | `io.github.iebb.arbor` | `io.github.mufude.mycomputer`（可与上游 Arbor 并存，互不覆盖） |
| 版本号 | 0.6.0 | 1.2.5（分支自留版本号） |
| 英文界面 | 直接回退到 key | 新增 `en.lproj`，英文界面显示 My Computer |
| 视图布局 | 8 种（图标 4 档、列表、详细信息、平铺、内容） | 9 种：新增「分栏」（⌃⇧9），按访达的分栏递进方式一列列展开目录树，最右侧带 Quick Look 预览列 |
| 无权限提示 | 只有一行文字，让用户自己去翻系统设置 | 提示下方多一颗「打开系统设置…」按钮，直接跳到「隐私与安全性 › 文件与文件夹」；废纸篓读不到时也给了同样的入口 |

图标不是拿图片拉伸出来的，而是 `tools/make_mycomputer_icon.py` 用 Pillow 矢量式绘制：
1024 画布、824 主体、圆角 ≈185（0.2247 × 824）的 macOS 规格，再导出 10 个尺寸的 appiconset。

其余 UI 文案里的品牌词也做了替换，覆盖 19 种语言，其中中文做了去空格处理（“关于我的电脑”而不是“关于 我的电脑”）。

---

## 改动记录

- **1.2.5** — 「查看 ▾」按钮前面那个小图标跟着当前布局走（详细信息是列表图标、分栏是三栏图标、大图标是网格图标），之前固定是四宫格；鼠标悬停的提示也带上当前布局名。右键菜单里的「查看」小图标同样跟随。
- **1.2.4** — 预览列两处打磨：预览区高度不再固定 300pt，改成跟着窗口走（约占可视高度 55%，夹在 200–520pt，长文档和图片能看更大）；文件没有可预览内容（0 字节 / Quick Look 给不出渲染）时，预览卡片里显示灰字「没有可预览的内容」，不再把一个巨大的默认图标（比如 PDF 显示成 Edge 图标）摆出来让人以为预览坏了。顺带把「预览列刚出现时向右滚一屏」的判定收紧，避免布局早期的陈旧宽度把第一列裁掉一截。
- **1.2.3** — 预览列宽度改成可拖拽：预览列左边界加了一条细分隔线（鼠标移上去变蓝变粗、光标变成左右箭头），拖动即可调整宽度，范围 200–640pt，双击恢复默认 320pt，宽度记在 `ColumnPreviewWidth` 里，下次打开沿用。同时修掉了列宽变化后预览卡片宽度不跟随的问题。
- **1.2.2** — 预览列补齐两处：标签按 Finder 颜色显示彩色圆点；底部加「更多内容…」直接打开属性窗口（常规 / 详细信息 / 权限）。另外「查看」菜单（以及工具栏 查看 ▾ › 显示）新增「预览列」开关，可随时关掉最右侧预览列。
- **1.2.1** — 分栏视图补上访达最右侧的「预览列」：选中末列的单个文件，右边立刻显示 Quick Look 预览、名称、类型与大小，以及创建 / 修改时间和标签（`ColumnPreviewView`）。
- **1.2.0** — 新增「分栏」视图（`ViewMode.columns`，⌃⇧9）：按访达的分栏递进方式逐层展开子目录，父列自动选中"通往下一列的那个文件夹"，点击列内文件夹即下钻并保持分栏，地址栏 / 后退 / 上移父目录照常联动。实现见 `Arbor/UI/Content/ColumnPresenter.swift`。
- **1.1.2** — 修 1.1.1 装好后打不开的问题：自签名证书没有 Team ID，硬化运行时的库校验会拒绝内嵌的 `Sparkle.framework`（报错写成 Team ID 不一致）。新增 `LocalSigning.entitlements` 关掉库校验，本机构建专用。
- **1.1.1** — 改用本地自签名证书 `MyComputer Local Signing` 签名（`tools/make-signing-cert.sh` 一键生成）。ad-hoc 签名每次编译换一个 cdhash，系统当成换了个 App，权限要重新给；换成固定证书后指定要求变成 `identifier + 证书指纹`，重编译、重装都不再重新授权。顺便在无权限提示里补了一句「授予后请重新打开我的电脑」。
- **1.1.0** — 无权限提示里加了「打开系统设置…」按钮（`PermissionGuidance`），点一下直达「隐私与安全性 › 文件与文件夹」；废纸篓读取失败的弹窗同样给了这个入口。消息组件 `ContentHostViewController.setMessage` 现在支持附带一个动作按钮。
- **1.0.0** — 品牌改名、换图标、改 bundle id、补 en.lproj。

---

## 构建与运行

需要 macOS 14+、Xcode 16+、[XcodeGen](https://github.com/yonaskolb/XcodeGen)（`brew install xcodegen`）。

```bash
make run     # 生成工程、编译 Debug 并启动
make app     # 编译 Release，产物在 build/我的电脑.app
make test    # 跑单元测试
make icon    # 重新生成图标并写回 Assets.xcassets
```

首次编译前跑一次 `./tools/make-signing-cert.sh`：它会在登录钥匙串里生成一张本地自签名证书
`MyComputer Local Signing`，`project.yml` 里用的就是这张证书。没有它 Xcode 会退回 ad-hoc 签名，
TCC 权限每次编译都会重置。（只对本机有效；要分发给别人仍需 Apple 开发者证书 + 公证。）

只想装来用：把 `build/我的电脑.app` 拖进「应用程序」即可。首次启动会问要不要「使用我的电脑代替访达」，
默认不勾选，勾了也能在「文件夹选项」里一键还原。

---

## License

MIT License，见 [LICENSE](LICENSE)。原版权归 **ieb / Arbor** 所有，本分支的修改部分归 © 2026 MufuDe。

按 MIT 协议，分发本项目的任何版本都必须保留原作者的版权声明与许可文本。
