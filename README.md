<p align="center"><img src="WeiClass.png" width="108" alt="WeiClass"></p>

# WeiClass

威海职业学院学生使用的非官方 Android 课表应用。通过学校移动教务账号读取个人课程，提供周课表、今日日程、官方校历与调课提醒。

**项目来源**　基于 [adnogpu/newclass](https://github.com/adnogpu/newclass) 的 [cba04e8](https://github.com/adnogpu/newclass/tree/cba04e81e439d00d5c24e6d882e4947b6c14ea2e) 修改。原作者 adnogpu，保留原项目的 [MIT 许可证](LICENSE) 和版权声明。感谢原作者提供界面、课表管理和小组件等功能。本项目独立维护，与学校及上游作者无官方隶属关系。

[下载最新 APK](https://github.com/AR-HX/WeiClass/releases/latest) · [Gitee 国内镜像](https://gitee.com/ARHX/weiclass/releases) · [全部版本](https://github.com/AR-HX/WeiClass/releases) · [更新记录](CHANGELOG.md)

**首次安装 1.8.11 请注意**　新版使用独立包名和正式签名。旧版用户请先保留旧应用，重新登录新版并核对课表。手动课程和待办不会自动迁移。[隐私政策](https://ar-hx.github.io/WeiClass/privacy.html)

## 使用

1. 在 Android 8.0 及以上的 ARM64 手机上下载安装 APK。
2. 在自己的设备上填写威海职业学院移动教务账号及密码。请勿在 Issues 中提交账号、密码、登录凭据或未打码的截图。
3. 点击「登录并同步课表」，验证成功后自动同步。也可以选择「跳过，暂不登录」，本次运行期间可从设置的教务账号或课表同步入口返回登录。首次使用请对照学校移动教务核对课程、周次与教室。调课以教务通知为准。

前台约每 15 分钟检查，后台请求间隔为 30 分钟，实际运行受系统省电策略影响。同步采用定期查询，无法保证即时更新。账号和登录会话使用原项目的本地安全存储，缓存课表可离线查看。

## 适配范围

保留原版主要界面，修改学校登录、课表解析和同步逻辑。天气固定为威海环翠区，校园地图位于学习页。校历使用威海职业学院官网公布的2026–2027学年校历，经对照 PDF 核验后内置并通过本仓库的 whvc-calendar-data 分支同步；未公布的调休不推定停课。应用启动时自动检查更新，支持直接下载、校验签名及覆盖安装；旧桌面组件暂时下线，后续单独适配厂商原生组件。请通过 WeiClass 发布源更新，避免安装上游应用。各版本都已换用海浪书页图标，历史版本保留当时的功能与问题。1.8.11 起使用独立正式签名，包名为 com.arhx.weiclass。尚未完成所有账号和机型的实机验证。

## 版本管理

每个版本对应一个 Git 标签，例如用 `git switch --detach v1.8.5` 查看旧版源码，用 `git switch main` 返回主分支。安装包在 Releases 下载，从 1.8.4 起仅上传 APK。

## 本地构建

使用 Flutter 3.50.1、JDK 17 和 Android SDK 36。在项目根目录执行

    flutter pub get
    flutter build apk --debug --target-platform android-arm64

正式发布需使用独立签名并保留混淆映射，详见 [构建说明](WHVC.md)。历史测试中针对上游学校登录流程的用例不适用于威职。
