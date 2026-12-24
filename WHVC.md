# WeiClass 威职适配版

基于 https://github.com/adnogpu/newclass 的 cba04e8，保留原 MIT 许可。使用 Flutter 3.50.1，Android SDK 36、JDK 17。
在项目根目录运行 flutter pub get 和 flutter build apk --release --target-platform android-arm64。
签名配置沿用上游构建脚本。自行构建的签名和本次测试包可能不同。

## 使用
首次启动填写威海职业学院移动教务账号和密码。仅在自己设备上操作。首次同步请求整个学期，后续同日自动检查本周和下一周，每日首次成功同步和手动刷新读取整个学期。课表变动过大需在课表页手动复核。
前台打开或恢复时检查是否已过 15 分钟，停留前台每 15 分钟检查。Android 后台任务请求间隔为 30 分钟，实际执行由系统决定。无服务端推送。账号密码和会话沿用原项目的本地安全存储。
本版适配课表、威海环翠区天气和校园地图。威职校历尚未核对，暂不显示上游校历日期并清除旧校历缓存；保留个人倒计时，请以学校通知为准。未使用真实账号验证，课表节次按移动教务返回值解析，按用户提供的 11 节作息表设置，5 月至 9 月使用 14 点下午开课的模板，其他月份使用 13 点 40 分开课的模板。周次列表不完整时按 19 周尝试补齐。

## 离线测试
flutter test test/whvc_ui_test.dart test/whvc_test.dart test/whvc_sync_test.dart test/schedule_history_test.dart test/schedule_edits_test.dart test/schedule_adjustments_test.dart test/schedule_layout_test.dart
原项目中针对旧学校 CAS、验证码、每日同步及夜间暂停的历史测试不适用。
