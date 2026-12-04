# 照片快清 · 在 Apple Photos 图库里逐张清理

一个 macOS 应用：**打开任意相册，一张一张翻，用键盘决定留还是删**，包括只存在 iCloud 里的照片。删除先进「待删除」，确认后一次性送进照片 App 的「最近删除」（30 天内可恢复）。

## 这个项目从哪来（不是从零写的）

按「先找开源、不造轮子」的要求做了检索，结论与选型：

| 候选 | 结论 |
| --- | --- |
| [phiewer Select](https://phiewer.com/blog/phiewer-select-photo-culling-mac)、PhotoCuller、Narrative、Aftershoot | 商业软件，来源不可改 |
| [JohnW-07/photoCull](https://github.com/JohnW-07/photoCull) | MIT，键盘筛选做得很好，但只读 SD 卡的 `DCIM/`，**不读 Photos 图库、删的是卡上的文件** |
| [sheshbabu/riffle](https://github.com/sheshbabu/riffle) | Go + Docker 自托管相册，不是 Mac 本机 App |
| **[alimuqeem/winnow](https://github.com/alimuqeem/winnow)** | **MIT、Swift/PhotoKit、直接操作 Photos 图库**，已有 iCloud 按需下载、批量删除、可撤回的「待删除」箱、相册树、Vision 查重 |

winnow 的能力正好覆盖本需求里最难、最容易写错的那一半（PhotoKit 授权、iCloud 下载、批量删除、暂存箱持久化、撤销），但它的审阅界面是**相似组**式的——`ScanModel.filteredGroups` 里写死 `members.count > 1`，**单张照片永远不会出现在审阅里**，所以它只能清重复/连拍，不能「逐张过一遍整个相册」。

因此本仓库 = **winnow 的 PhotoKit 与删除底座 + 一个新增的「快清」顺序审阅视图**（交互范式参考 photoCull：滑窗预取、标记后自动前进、撤销栈、断点续清）。上游一行未删，只做增量。

## 改动清单

新增（约 780 行，全部是增量）：

- `Sources/WinnowCore/QuickCullSession.swift` — 纯状态机：顺序、光标、已标记集合、撤销栈、提交后 `drop`、翻序后保持同一张。不碰 PhotoKit。
- `Sources/WinnowCore/QuickCullKeyMap.swift` — 键位表（硬件 keyCode + 功能键字符码兜底 + 字母键），纯函数，可单测。
- `Sources/Winnow/Model/QuickCullModel.swift` — 读相册、移动光标、标记/撤回、滑窗预取（`PHCachingImageManager`）、iCloud 可用性探测、光标断点持久化、批量提交。
- `Sources/Winnow/Views/QuickCullView.swift` — 全屏单张视图、标记红框、iCloud 下载进度、底部按钮与提示行、帮助面板。
- `Tests/WinnowCoreTests/QuickCullSessionTests.swift`（13 个）、`QuickCullKeyMapTests.swift`（8 个）。

改动：

- `PhotoLibraryService.swift`：`fetchPhotos(in:descending:)`（新→旧）、`requestPreview`（带 iCloud 下载进度）、`prefetch`/`stopPrefetch`（滑窗缓存）、`isLocallyAvailable`（判断是否在 iCloud）。
- `AnalysisCache.swift`：用 `meta` 表存 `cull_cursor:<collectionID>`，重开相册回到原处。
- `AppModel.swift`：`SidebarItem.quickCull`、每相册一个 `QuickCullModel`、`activeCull`（⌘Z 路由）、`commitBin` 后通知所有快清会话移除已删照片。
- `WinnowApp.swift`：路由、⌘Z 同时服务两种审阅、新增「快清」菜单（⌘⇧C 进入、⌘↩ 提交）。
- `CollectionView.swift` / `SidebarView.swift`：入口按钮与右键菜单。
- `SelfTest.swift`：新增只读自检 `--culltest`。
- `project.yml`：显示名「照片快清」、中文 Photos 权限说明。

## 用起来

打开 `/Applications/照片快清.app`（首次会让你允许访问照片）。在左侧选一个相册 → 点「**逐张快清（键盘）**」，或右键相册，或按 **⌘⇧C**。

| 键 | 作用 |
| --- | --- |
| `←` `→` | 上一张 / 下一张（`↑` `↓`、`P` `N`、`Space` 同效） |
| `⌫` 或 `D` | 标记删除，并自动跳到下一张 |
| `S` | 只切换当前这张的删除标记（不跳转） |
| `Z` / `U` / `⌘Z` | 撤回删除，目标可预期（见下） |
| `↩` | 把「待删除」一次性移到照片 App 的「最近删除」 |
| `F` | 适应窗口 / 填满窗口 |
| `I` | 显示 / 隐藏照片信息 |
| `R` | 回到这个相册的第一张 |
| `?` | 键位说明 |
| `Esc` | 返回相册 |

键位全部可改：点右上角的键盘图标（或按 `?` 后在说明面板里点「自定义键位…」），点一下某个键，再按下你想换成的键。改完立刻生效、下次打开还在。同一个键只属于一个动作，绑到新动作时会从别处移走；被替换下来的旧键保留成别名（界面上以灰字列出），所以不会丢习惯。

### `Z` 撤回删除的目标顺序

旧版本按「最近一次标记」撤销并跳回那张，翻多了之后会莫名其妙跳到很早以前删的照片上。现在按三步判断，每一屏都能预期：

1. **屏幕上这张已被标记**（红框）→ 撤它，画面不动。
2. **上一张是刚删的**（光标前一张）→ 撤它，并退回去让你看到它恢复。
3. **更早的标记** → 只撤标记，**画面不跳**，并在提示行写明「已撤回第 N 张的删除（按 ← 可回去看）」。

删除语义：**标记 ≠ 删除**。标记只写进应用的「待删除」箱（SQLite 持久化，跨相册共享，可在左侧 `To Delete` 里逐张撤回）。按 `↩` 才调用 `PHAssetChangeRequest.deleteAssets` 批量提交，macOS 会弹一次系统确认；提交后照片进照片 App 的「最近删除」，30 天内可从那里恢复。

iCloud：原图不在本机时，PhotoKit 按需下载后显示（右上角有 `iCloud` 标记，下载时显示百分比），删除同样作用于 iCloud 图库里的那份。

断点：每个相册的光标存在本地 SQLite，关掉应用再回来仍在原处。

## 构建

```sh
# 只需要 Xcode 命令行工具 + xcodegen
WINNOW_TEAM= WINNOW_BUNDLE_PREFIX=local.photosweep xcodegen generate
xcodebuild -scheme Winnow -configuration Release -destination 'platform=macOS,arch=arm64' \
  -derivedDataPath build/DD ARCHS=arm64 ONLY_ACTIVE_ARCH=YES \
  CODE_SIGN_IDENTITY=- CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM= build
codesign --force --deep --sign - build/DD/Build/Products/Release/Winnow.app
```

单元测试：`xcodebuild test -scheme Winnow -destination 'platform=macOS' -only-testing:WinnowCoreTests`

只读自检（会读真实图库、绝不删除）：`scripts/verify-cull.sh`

> 应用是 ad-hoc 签名。**重新构建/重装后，macOS 可能要求你重新允许照片访问**（TCC 与代码签名绑定）。

## 已验证

- `WinnowCoreTests` 42 个单元测试全绿（原有 21 + 新增 21）。
- 只读自检在一份真实图库上通过（约 3 万张照片 / 8 千余段视频 / 73 个相册）：用户相册计数与侧栏一致、顺序为新→旧；一个 28 张的胶片扫描相册里 **27 张为纯 iCloud 照片**，预览下载成功；状态机 mark→advance→undo 正确。跑 `scripts/verify-cull.sh` 可复现，**报告含你的图库信息，不要提交**。
- 用真实按键事件驱动实测：`→` 逐张前进、`⌫` 标记（待删除 +1，SQLite `pending` 写入 1 行）、`Z` 撤回（回到原张，`pending` 归 0）、`Esc` 返回相册。全程未提交任何删除，图库张数前后一致。

## 界面上还没做的

- 只处理照片，不含视频（视频压缩在 winnow 原有的 `Compress Videos` 里）。
- 「待删除」箱是全局的，不是每相册独立。
- 界面语言混排：新增的「快清」视图是中文，winnow 原有的查重/视频界面仍是英文。
- 3:2 竖图/超大图的缩放漫游没做，只有适应/填充。

## 许可

上游 [winnow](https://github.com/alimuqeem/winnow) 为 MIT，本仓库沿用同一许可，见 `LICENSE`。交互范式参考 [photoCull](https://github.com/JohnW-07/photoCull)（MIT）。

## Fork 说明

本仓库是 [alimuqeem/winnow](https://github.com/alimuqeem/winnow) 的 fork（GitHub 上保留 `forked from` 关系）。上游 MIT，`LICENSE` 里两行版权都保留：上游一行 + 本 fork 一行。逐项改动见 `NOTICE.md`。

如果你再 fork 这份仓库去自己发布：

- 改 `project.yml` 的 `bundleIdPrefix`（本仓库不含任何写死的 bundle 前缀，构建时用 `local.env` 注入），以及应用显示名，避免和上游、本仓库混淆。
- 不要提交 `local.env`（你的 Team ID）和任何自检报告——两者都已在 `.gitignore`。
