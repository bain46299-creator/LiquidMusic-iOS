# 液态音乐 · LiquidMusic

一款 iOS 26+ 的 SwiftUI 音乐播放器。可以导入本地歌曲和歌词，在应用内访问网易云音乐、QQ 音乐官网，也可以使用 iTunes 试听和自行配置的音源。

**[下载 1.1.6 未签名 IPA](https://github.com/bain46299-creator/LiquidMusic-iOS/releases/download/v1.1.6/LiquidMusic-1.1.6-unsigned.ipa)**　·　[备用 ZIP](https://github.com/bain46299-creator/LiquidMusic-iOS/releases/download/v1.1.6/LiquidMusic-1.1.6-unsigned.ipa.zip)　·　[更新记录和校验值](https://github.com/bain46299-creator/LiquidMusic-iOS/releases/tag/v1.1.6)

## 安装

1. 在 iPhone 的 Safari 下载 IPA，保存到「文件」。若浏览器不能直接下载 IPA，请选 ZIP，下载后轻点解压。
2. 导入全能签或自己的开发签名工具，使用有效证书和与设备、应用匹配的描述文件完成签名，再安装。未签名的 IPA 无法直接点开安装。无需向项目提供证书、密码或 Apple 账号。
3. 升级前备份本地文件，尽量使用与旧版相同的签名团队和 Bundle ID。卸载会清除应用内数据。项目默认标识为 `app.bain.liquidmusic`。

## 网易云音乐和 QQ 音乐

在「首页」轻点平台，也可以在「账号与音源 → 扫码登录」进入。确认顶部显示对应官网域名。用另一台设备按照网页提示扫描二维码并确认。若官网没有自动弹出二维码，请点网页上的「登录」，可双指放大。

登录后点「我的音乐」访问官方网页曲库。WebKit 检测到网页播放时，底部提供暂停和继续控制。关闭网页会停止网页播放，登录状态由系统按平台分别保存在本机。从右上角菜单可以重新加载、在 Safari 打开或清除当前平台的本机网站数据。

两个平台决定是否允许网页扫码、播放和使用会员权益，部分内容可能需要官方客户端。Safari 和应用内的登录状态相互独立。官网账号、私人歌单和音频不会被复制到原生播放器。应用没有接入 Apple Music 订阅服务。

## 原生播放器

- 从「资料库 → 导入音频」选择 MP3、FLAC、WAV、M4A 等音频，选择同名 LRC 可一起导入歌词。OGG 等 AVPlayer 不支持的格式会在导入时明确提示。资料库歌曲列表可左滑删除（同时删除本地文件与收藏/最近记录）。
- 轻点底部封面或歌名打开播放器，可使用歌词、播放队列、收藏、AirPlay 和锁屏控制。广播中的内置音乐是本地合成的离线试听。
- 「搜索」支持曲库和 iTunes 片段试听。网易云公开曲库 API、波点兼容服务及自定义接口独立于官方网页登录，使用前请确认服务可信并有权访问相关内容。

## 隐私

- 官网登录页由 WebKit 加载。应用只尝试点击官网的登录控件和「我的音乐」链接，不提取二维码、密码、登录 Cookie 或账号令牌。各平台依其自身的隐私政策处理网页访问。
- 旧版手动填写的登录 Cookie 字段已移除，升级时重写本机配置。若曾向不可信服务发送登录信息，请在原平台撤销相关会话。
- 本地曲库、收藏和最近播放保存在本机。搜索词、音频和封面请求会发送到对应服务。请使用可信的 HTTPS 接口，不要在自定义地址里放登录凭据。

## 构建和测试

在装有 Xcode 26、iOS 26 SDK 和 Python 3 的 Mac 上运行以下命令。

```bash
./scripts/build_ipa.sh
./scripts/check_simulator.sh
```

第一条命令运行 Swift 规则测试，构建 ARM64 应用并检查 IPA、Info.plist 和 SHA-256。输出位于 `build/`。第二条命令需要已安装的 iPhone 模拟器运行时，使用专门的模拟器构建测试两次启动、切歌、暂停、失败提示、曲库和离线 WebKit 控件。模拟器测试不会登录真实账号。

发布新版时更新 `Resources/Info.plist` 中的版本和构建号，添加对应的 `Releases/v版本号.md`。GitHub Actions 在主分支构建和模拟器测试都通过后创建新 Release，已存在的版本不会被覆盖。
