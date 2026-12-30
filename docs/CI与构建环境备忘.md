# CI 与构建环境备忘

> 写给后续接手这个仓库开发的会话。本仓库从 `iebb/arbor` fork 而来，改成「我的电脑」之后，有三处「只在原作者那台机器上成立」的假设，导致 CI/Release/TestFlight 连续失败。2026-12-29 已修（commit `350b89c`、`9001d4e`）。下面是结论和边界，别重新踩。

## 一、已修的三处

三层问题是一层层盖着的：修好第一层，第二层才露出来。所以看到「又红了」不代表改错了。

| 层 | 症状（日志原文） | 根因 | 修法 |
|---|---|---|---|
| 1 | `xcodebuild: error: 'Arbor.xcodeproj' does not exist.` → exit 66 | 三个 workflow 还写着上游的工程名和 scheme | 三处统一改成 `MyComputer.xcodeproj` + `MyComputer` / `MyComputer App Store` |
| 2 | `No certificate matching 'MyComputer Local Signing' found` → exit 65 | `project.yml` 把签名身份钉成本机自签证书，runner 上没有 | CI/Release 的 xcodebuild 命令行加 `CODE_SIGN_IDENTITY="-"`（ad-hoc） |
| 3 | `Unable to find module dependency: 'Arbor'` | `PRODUCT_NAME: 我的电脑`，Swift 模块名变成 `我的电脑`，测试里的 `@testable import Arbor` 解析不了 | `project.yml` 加 `PRODUCT_MODULE_NAME: MyComputer`；10 个测试文件改 `@testable import MyComputer` |

## 二、本地开发要注意的四件事

### 1. 本机自签证书的名字对不上，`xcodebuild test` 会直接失败

`project.yml` 里写的是：

```yaml
CODE_SIGN_IDENTITY: "MyComputer Local Signing"
CODE_SIGN_STYLE: Manual
```

这是**故意的**，不是遗留：换成本地自签证书是为了让 TCC（文件访问、屏幕录制等）授权跟着证书走，重编译重装都不用重新授权。

但本机 `security find-identity -v -p codesigning` 现在只列出一张 `IceLite Local Signing`，名字对不上，所以命令行跑 `xcodebuild test` 会报 `No certificate matching`。

两个选择，任选其一：

- 跑 `tools/make-signing-cert.sh`（按项目名生成的话会得到 `MyComputer Local Signing`）
- 或在 `project.yml` 里把值改成 keychain 里已有的名字

**改完 `project.yml` 一定要 `xcodegen generate`**，否则 `.xcodeproj` 还是旧的。

这条不影响 CI —— CI 用 `CODE_SIGN_IDENTITY="-"` 覆盖。

### 2. 模块名固定为 `MyComputer`

新增测试文件请写 `@testable import MyComputer`。不要写 `Arbor`（已经没了），也不要写 `我的电脑`（中文模块名虽然 Xcode 能编译，但 `import` 写起来很别扭，而且已经用 `PRODUCT_MODULE_NAME` 覆盖掉了）。

### 3. 产物路径与名字

| 东西 | 值 |
|---|---|
| 主 App 产物 | `build/DerivedData/Build/Products/Release/我的电脑.app` |
| 发布 zip | `MyComputer-$VERSION.zip`（CI 与 Release 都按这个） |
| App Store 版产物 | `MyComputerAppStore.app`，bundle `io.github.mufude.mycomputer.appstore` |
| 工程文件 | `MyComputer.xcodeproj`（由 `xcodegen generate` 生成，不进版本库） |

### 4. 本机跑测试会有 11 个「假的」失败

中文系统下，测试返回的是本地化字串（`副本`、`访达`、`500 字节`、`今天`、`其他`），而断言写死了英文（`Copy`、`Finder`、`500 bytes`、`Today`、`Other`）。CI 是英文环境，全部通过——已实测：CI run `52475718370` 的 step 6「Build and run unit tests」成功。

涉及用例：

- `NameGeneratorTests.testCopyNamesFollowExplorer`
- `GroupingTests.testNameRanges` / `testSizeBucketsBiggestFirstAndFoldersLast` / `testDateBucketsNewestFirst`
- `DefaultFileManagerTests.testAppNamesDropTheAppExtension`
- `FormatTests.testStatusBarSizes`
- `DataSafetyTests.testPastingIntoTheSameFolderUnderAnotherCaseNeverTrashesTheSource`
- `NetworkDragAndTrashTests.testMountFailuresSayWhy`

要么让测试去读本地化字符串（正确做法），要么用 `LANG=en_US.UTF-8` 跑。**不要**为了让它变绿把断言改回英文——那是掩盖。

### 5. 本机证书"存在但不在有效身份里"，已修（2026-12-29 追加）

`security find-identity -v -p codesigning` 之前只列出 `IceLite Local Signing`，`MyComputer Local Signing` 明明在 keychain 里（指纹 `244555BE…82A7`，与签名 DR 一致）却不算有效身份 —— 因为自签证书没设信任。修法（**不要重新生成证书**，那会换指纹、TCC 授权要全部重给）：

```bash
security find-certificate -c "MyComputer Local Signing" -p > /tmp/mc-cert.pem
security add-trusted-cert -r trustRoot -k ~/Library/Keychains/login.keychain-db /tmp/mc-cert.pem
```

修完 `find-identity` 就列出两张，`make test` 也不再报 `No certificate matching`。

### 6. 单测断言已改成语言无关（2026-12-29 追加）

以前 8 个用例在本机中文系统会红、在英文 CI 绿。现在断言不再写死英文：

- 纯本地化短串（`Today`、`Other`、`Empty (0 KB)`…）用 `ArborTests/Localization.swift` 里的 `L("key")` 取 App 自己的本地化表；
- 带插值的串（`%@ - Copy`、`500 bytes`）和系统给的显示名（Finder / 访达）改成断言**结构**：保留扩展名、连续粘贴会递增、不同失败原因文案不同、显示名不带 `.app`。

`make test` 在本机（中文系统）实测 **164 个用例全绿**。

## 三、CI 侧现状，以及仍需人工做的一件事

### 三条 workflow

| 文件 | 触发 | 作用 |
|---|---|---|
| `ci.yml` | push 到 `master`（`docs/**`、`**.md`、`LICENSE` 改动会跳过） | 单测 + Release 构建 + App Store 版编译检查 + 零警告检查 |
| `release.yml` | push tag `v*` | 构建、可选 Developer ID 签名+公证、发 GitHub Release、出 Sparkle appcast |
| `testflight.yml` | push tag `v*` 或手动 | 归档 App Store 版并上传 App Store Connect / TestFlight |

### ⚠️ 需要人去 Apple 开发者后台做的事

TestFlight 的 `PROFILE_NAME` 已改成 `MyComputer Mac App Store`，`BUNDLE_ID` 改成 `io.github.mufude.mycomputer.appstore`。**必须在 Apple Developer 后台为这个 bundle id 建一个同名的 Mac App Store Distribution provisioning profile**，并把它 base64 后塞进 `APPSTORE_PROFILE_BASE64` secret。

否则一旦 `HAS_ASC_SECRETS` 为真（secrets 齐全），archive 就会卡在找不到 profile。

顺带说明：TestFlight 的第一步是「Check signing secrets」，secrets 不全就打印一句提示然后 `exit 0`。所以它显示「成功」有时是**什么都没做**，看到绿别急着庆祝。

### 其他两处上游遗留

- **appcast 已指向** `MufuDe/MyComputer`，Sparkle 的 `SUFeedURL` 也对。但 `release.yml` 末尾有个「Notify Homebrew tap (`iebb/homebrew-tap`)」步骤，是上游的；没有 `HOMEBREW_TAP_TOKEN` 会自动跳过，可以无视。想彻底干净就删掉那一步。
- **历史 tag 不要重跑**：`v1.0.0`～`v1.2.3` 的 Release 全是失败的（失败在工作流本身，不是代码）。重新发版请打新 tag，例如 `v1.2.4`。

## 四、验证与「不要做」

验证：

```bash
gh run list -R MufuDe/MyComputer -L 3
gh run view -R MufuDe/MyComputer <run-id> --log-failed
```

注意 `gh` 默认可能解析到 upstream 远端，**必须带 `-R MufuDe/MyComputer`**，否则会 404 到 `iebb/arbor` 上去。

不要做：

- 不要把源码目录 `Arbor/`、`ArborTests/` 一起改名 —— `ci.yml` 的零警告 grep 用的是 `/Arbor(Tests)?/[^ ]+\.swift`，改了目录这条检查就静默失效
- 不要在 CI 里依赖本机证书
- 不要给 `github.com` 的 hosts 加 `::1` 记录（会让整条 hosts 失效，详见 GitHub 访问排障手册）
- 不要在 `-project` / `-scheme` 里再写 `Arbor`

## 五、2026-12-29 那天的证据（备查）

```
CI #9  69dbbd2  失败  step6  xcodebuild: error: 'Arbor.xcodeproj' does not exist. (exit 66)
CI #9  350b89c  失败  step6  No certificate matching 'MyComputer Local Signing' (exit 65)
CI #9  9001d4e  step6 成功，后续步骤见 run 52475718370
```

另外：邮件里那些「失败 21 秒」而运行时长显示 10 分钟，是因为 macOS arm64 runner 排队（页面 notice: capacity constraints），不是构建慢。

## 六、2026-12-30：本机 GitHub 通路与「流水线慢」的真相

本机 `malu check` 实测：**HTTPS 到 github.com 打不开（HTTP 0，15s 超时），SSH 22 与 ssh.github.com:443 都通**。所以：

- 仓库 `origin` / `upstream` 已改成 SSH（`git@github.com:MufuDe/MyComputer.git`）。改前 `git ls-remote` 32 秒后报 `RPC failed; curl 28 Operation too slow`，改后 4.6 秒返回。clone/push/tag 都要走 SSH，再按 `git -c http.lowSpeedLimit...` 那种 HTTPS 重试套路是白费。
- `malu git --fix` 扫 `/Users/chendechuan/Doubao` 时报「没有走 https://github.com 的 remote」，没能自动改（扫不到 `chats/2026-12-29/...` 这种深层目录），是手动 `git remote set-url` 改的。

**流水线慢不是网络问题**：Release/TestFlight 的 annotation 永远是
`The job was not acquired by Runner of type hosted even after multiple attempts`，
即 GitHub 托管 macOS runner 排队（容量限制）。malu 只管本机→GitHub 的连通，管不到 GitHub 自己的 runner 池。

因此发版改成「本地打包 + 本地发布，不等 CI」：
`make app` → `ditto -c -k --sequesterRsrc --keepParent "build/我的电脑.app" build/MyComputer-X.Y.Z.zip` → `cd build && shasum -a 256 ...` →
`gh release create vX.Y.Z-mycomputer <zip> <sha256> -R MufuDe/MyComputer --title "我的电脑 X.Y.Z" --notes-file build/notes.md --verify-tag`。
本机打包约 2 分钟，排队等 runner 是 10–15 分钟起步，前者稳定更快。
