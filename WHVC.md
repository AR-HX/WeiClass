# WeiClass 威职适配版

基于 https://github.com/adnogpu/newclass 的 cba04e8，保留原 MIT 许可。使用 Flutter 3.50.1，Android SDK 36、JDK 17。
开发调试使用 flutter pub get 和 flutter build apk --debug。Windows 发布机使用 ./tools/build-release.ps1 --target-platform android-arm64。脚本从当前用户的本地配置读取加密口令并保留 Dart 符号和 R8 映射，禁止提交这些文件。其他环境需提供 WEICLASS_KEYSTORE、WEICLASS_KEY_PASSWORD，证书别名为 weiclass，使用 flutter build apk --release --obfuscate --split-debug-info=<仓库外私有目录>。

旧版 1.8.10 使用调试证书。新证书无法直接覆盖该版本，也无法为旧客户端签发更新清单。新签名包不得推送到旧版更新线路。发布前请单独离线备份密钥和恢复口令，Windows 用户加密的口令文件无法单独用于跨机器恢复。

## 使用
首次启动填写威海职业学院移动教务账号和密码。仅在自己设备上操作。首次同步请求整个学期，后续同日自动检查本周和下一周，每日首次成功同步和手动刷新读取整个学期。课表变动过大需在课表页手动复核。
前台打开或恢复时检查是否已过 15 分钟，停留前台每 15 分钟检查。Android 后台任务请求间隔为 30 分钟，实际执行由系统决定。无服务端推送。账号密码和会话沿用原项目的本地安全存储。
本版适配课表、威海环翠区天气和校园地图。威职校历使用官网2026–2027学年PDF核验后的数据，自动同步本仓库 whvc-calendar-data 分支的 calendar.json，联网失败时保留内置或已核验缓存。旧上游缓存不再读取，个人倒计时继续保留。2027年节假日调休及暑假返校时间以学校后续通知为准。未使用真实账号验证，课表节次按移动教务返回值解析，按用户提供的 11 节作息表设置，5 月至 9 月使用 14 点下午开课的模板，其他月份使用 13 点 40 分开课的模板。周次列表不完整时按 19 周尝试补齐。

## 离线测试
flutter test test/whvc_ui_test.dart test/whvc_test.dart test/whvc_sync_test.dart test/schedule_history_test.dart test/schedule_edits_test.dart test/schedule_adjustments_test.dart test/schedule_layout_test.dart
原项目中针对旧学校 CAS、验证码、每日同步及夜间暂停的历史测试不适用。

## 校历维护（不需要重新打包 APK）

- 官方目录：https://www.whvc.edu.cn/190/list.htm
- 当前学年校历：https://www.whvc.edu.cn/2026/0828/c190a137149/page.htm
- 在学校发布新 PDF 或调休通知后，提取日期并逐项对照原文，记录官方出处、发布日期、PDF SHA-256 和已核验的时间。
- 按 `calendar.json` 中的 version 2 / school WHVC 数据结构维护学年、学期与事件；新 JSON 提交到 `whvc-calendar-data` 分支根目录，保留当前学年数据及个人倒计时。只修改数据不需要发布 APK。
- 应用启动/恢复时每天自动检查一次（失败后次日重试），校历页下拉/刷新可立即检查。缓存独立于旧上游校历。联网失败或数据不合法时继续使用已核验的校历；没有明确通知的日期不作为调休补课。

## 调课通知和桌面组件

- Android 开启通知权限后，前台或后台教务同步已成功保存同学期的课表变动时发送一条本地通知，点击打开课表变动记录；首次同步、账号/学期切换、相同课表、未接受的可疑数据及同步失败不发送。不会将课程或教务账号发送到服务器，后台检查时间仍受系统限制。
- 应用内添加组件采用 Android 原生 AppWidgetManager 的实际返回值；不支持应用内请求的桌面需要长按桌面空白处，从 WeiClass 的小部件/原子组件手动添加。后台诊断会显示已注册组件数、桌面是否支持应用内添加及实例数。

## 免费 GitHub 自动更新

- 统一包名为 com.arhx.weiclass，正式签名证书 SHA-256 为 EC12D5B298072E34BDDFE21CE7D07976DEF3235CC864B5355B4F2DFDF75930B1。旧包与新版可共存，首次安装需重新登录。请先保留旧应用中的手动数据。
- 新包只读 GitHub main 和 Gitee master 的 official/signed-version.json。先核验两端安装包，再同步 official/version.json 与 official/signed-version.json。保留 whvc-update-data 和仓库根目录的旧清单，不向旧客户端推送新包。
- 每次发布同签名、同 applicationId 的稳定版 APK，确保 versionCode 递增，并命名 `WeiClass-版本号.apk`（例如 WeiClass-1.8.9.apk），上传到对应 `v版本号` GitHub Release，之后更新 official 目录。记录真实 versionName、versionCode、文件名、精确字节数、SHA-256、发布时间及更新内容。
- 先上传并验证 APK，再发布 version.json；不将开发测试包当稳定版，以免误提醒用户。下载仅允许 GitHub 官方 HTTPS 地址和有界官方资产重定向，保留文件大小、SHA-256、APK 包名、签名及版本校验。网络不通时提供 GitHub Releases 手动下载入口。
- 不需要购买域名、服务器或开通其他服务。Android 更新需要用户允许此来源安装并在系统安装器确认，不静默安装。iOS 更新不在本次范围内。

### 更新与原生组件（1.8.9）
- 普通桌面组件暂时下线：应用入口和 APK Provider 已停用；保留历史实现供后续适配 vivo 等厂商。
- Android 每次冷启动检查，前景恢复最多每 5 分钟一次（避免切换安装器反复弹窗）；不受旧版开关和跳过设置影响。更新可选择暂不下载安装。
- 发布正式版：上传同一签名的 WeiClass-版本.apk 到 GitHub Releases；在两端 official 目录同步 version.json 和 signed-version.json。
- 生成 signed-version.json：在原签名电脑设置 WEICLASS_STORE_PASSWORD、WEICLASS_KEY_PASSWORD 环境变量，使用 JDK 17 执行 tools/SignUpdateManifest.java <keystore> <alias> version.json signed-version.json <APK签名证书SHA256>。勿提交密钥或密码。APK 必须与已安装包签名匹配。
- 更新数据同时从 GitHub 直连、jsDelivr 和固定加速线路读取，客户端仅接受安装包签名证书验证通过的信息；APK 下载自动切换线路，并核验大小、SHA-256、包名、版本和签名。第三方加速线路没有可用性保证；长期可增设经匿名下载实测的个人国内镜像。

- Gitee 国内镜像：ARHX/weiclass，公开仓库默认分支的 official/signed-version.json 为匿名版本查询入口；同一个 v版本号发行版附件必须与 GitHub APK 完全一致。先上传并验证匿名下载，再同步已签名版本清单。不要在客户端或源码内填写私人令牌。
