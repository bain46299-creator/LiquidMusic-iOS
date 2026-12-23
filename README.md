# LiquidMusic-iOS

基于 **Apple Design Skill（Apple Human Interface Guidelines）** 审美规范与 **Apple iOS 26 原生 SwiftUI Liquid Glass API** 构建的液态玻璃多源音乐播放器，通过 GitHub Actions（`macos-26-intel` + Xcode 26）自动打包未签名 `arm64` IPA，适配 **全能签 / 轻松签 / 巨魔** 安装。

## 审美与技术架构

- **原生系统级 Liquid Glass（非伪模糊）**：
  - 使用 iOS 26 原生 `TabView` + `Tab(..., role: .search)` + `.tabBarMinimizeBehavior(.onScrollDown)` + `.tabViewBottomAccessory`（结合 `@Environment(\.tabViewBottomAccessoryPlacement)`），在滚动时自动将底部悬浮玻璃栏与迷你播放器流畅形变为三段式液态胶囊。
  - 全屏播放控制按钮采用 `GlassEffectContainer` 与 `.glassEffect(.regular.interactive(), in: Circle())` / `Capsule()`，严格遵循 Apple Design Skill 的 **Layer Discipline（仅在导航层与浮动控件层使用液态玻璃，内容层保持纯净高对比度）**。
- **1:1 复刻原生 Apple Music 四大视图**：
  - **首页**：红宝石 3D 玻璃球展示卡、深蓝发光声波均衡器卡片、网易云精选、波点热门与最近播放。
  - **广播**：黑色悬浮横幅、绿色 `LIVE` 音乐不停歇卡片、`1 / HITS / COUNTRY / MÚSICA UNO / club / Chill` 3×2 电台网格与免费在线电台。
  - **资料库**：原生双图标液态玻璃工具栏胶囊、分组导航列表（播放列表 / 艺人 / 专辑 / 歌曲 / 已连接音乐源）与最近添加。
  - **搜索**：原生 `.searchable` 搜索栏、音源范围切换胶囊、聚合源卡片与双列高饱和度分类块。
- **多源音乐连接引擎**：
  - **网易云音乐**：配置 `NetEaseCloudMusicApi` 地址（可选 Cookie），支持歌单链接/ID 一键导入、在线搜歌、自动解析高音质链接与同步 LRC 歌词。
  - **波点音乐**：内置波点/酷我聚合源预设（支持 `128k / 320k / FLAC` 音质）、在线搜歌与歌单文本批量导入。
  - **iTunes 实时试听**：无需配置，支持在线实时搜歌与试听。
  - **本地无损导入**：支持通过 iPhone「文件」App 导入 `MP3 / FLAC / WAV / M4A / ALAC` 与同名 `.lrc` 歌词，自动读取内嵌专辑封面。
  - **后台与锁屏播放**：完整集成 `AVAudioSession(.playback)`、`MPNowPlayingInfoCenter` 与 `MPRemoteCommandCenter`。

## 下载与全能签安装

前往本仓库 **[Releases](../../releases)** 下载最新版的 `LiquidMusic-1.0.0-unsigned.ipa`，导入 **全能签** 签名即可直接安装至运行 **iOS 26.0+** 的 iPhone。
