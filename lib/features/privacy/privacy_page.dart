import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:workmanager/workmanager.dart';

import '../../core/privacy_consent.dart';

class PrivacyGate extends StatefulWidget {
  const PrivacyGate({super.key, required this.prefs, required this.onAccept});
  final SharedPreferences prefs;
  final Future<void> Function() onAccept;
  @override
  State<PrivacyGate> createState() => _PrivacyGateState();
}

class _PrivacyGateState extends State<PrivacyGate> {
  bool busy = false;
  bool failed = false;

  Future<void> agree() async {
    if (busy) return;
    setState(() {
      busy = true;
      failed = false;
    });
    try {
      if (!await widget.prefs.setString(consentKey, policyVersion)) {
        await widget.prefs.reload();
        throw StateError('保存失败');
      }
      await widget.onAccept();
    } catch (_) {
      if (mounted) {
        setState(() {
          busy = false;
          failed = true;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      colorSchemeSeed: const Color(0xff365fce),
      useMaterial3: true,
    ),
    home: Scaffold(
      backgroundColor: const Color(0xffe8efff),
      body: SafeArea(
        child: Center(
          child: Builder(
            builder: (ctx) => AlertDialog(
              insetPadding: const EdgeInsets.symmetric(
                horizontal: 22,
                vertical: 14,
              ),
              scrollable: true,
              title: const Text('欢迎使用 WeiClass'),
              content: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    '请先阅读隐私政策。你可以跳过教务登录。登录时，账号和密码会发送到学校教务系统，用于获取课表和自动同步。凭据和课表缓存在本机加密保存。',
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    '同意后，应用会联网获取环翠区天气、校历和版本信息，无需定位。扫码和调课通知按需申请权限。你可以在设置中撤回同意。',
                  ),
                  TextButton(
                    onPressed: busy
                        ? null
                        : () => Navigator.of(ctx).push(
                            MaterialPageRoute<void>(
                              builder: (_) =>
                                  const PrivacyPage(reviewOnly: true),
                            ),
                          ),
                    child: const Text('阅读《隐私政策》'),
                  ),
                  if (failed) const Text('启动失败，请检查设备存储后重试。'),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: busy ? null : () => SystemNavigator.pop(),
                  child: const Text('不同意并退出'),
                ),
                FilledButton(
                  onPressed: busy ? null : agree,
                  child: Text(busy ? '正在启动…' : '同意并继续'),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

class PrivacyPage extends StatefulWidget {
  const PrivacyPage({super.key, this.reviewOnly = false});
  final bool reviewOnly;
  @override
  State<PrivacyPage> createState() => _PrivacyPageState();
}

class _PrivacyPageState extends State<PrivacyPage> {
  late final policy = rootBundle.loadString('assets/privacy.txt');
  Future<void> withdraw() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('撤回隐私政策同意？'),
        content: const Text('应用将退出并停止后续定时同步。本地数据会保留，下次打开时将重新征求同意。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('撤回并退出'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!await prefs.remove(consentKey)) throw StateError('保存失败');
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('撤回失败，请重试')));
      }
      return;
    }
    if (mounted) {
      Navigator.of(context, rootNavigator: true).pushAndRemoveUntil(
        MaterialPageRoute<void>(
          builder: (_) => const PopScope(
            canPop: false,
            child: Scaffold(body: Center(child: Text('已撤回同意，正在退出…'))),
          ),
        ),
        (_) => false,
      );
    }
    try {
      await Workmanager()
          .cancelByUniqueName('newclass.electricity.periodic')
          .timeout(const Duration(seconds: 3));
    } catch (_) {}
    await SystemNavigator.pop();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('隐私政策'),
      actions: [
        IconButton(
          tooltip: '复制政策链接',
          icon: const Icon(Icons.link),
          onPressed: () async {
            await Clipboard.setData(const ClipboardData(text: privacyUrl));
            if (context.mounted)
              ScaffoldMessenger.of(context)
                  .showSnackBar(const SnackBar(content: Text('隐私政策链接已复制')));
          },
        ),
      ],
    ),
    body: SafeArea(
      child: FutureBuilder<String>(
        future: policy,
        builder: (context, snapshot) {
          if (snapshot.hasError)
            return const Center(child: Text('无法读取隐私政策，请返回重试'));
          if (!snapshot.hasData)
            return const Center(child: CircularProgressIndicator());
          final blocks = snapshot.data!
              .replaceAll('\r', '')
              .trim()
              .split('\n\n');
          return ListView(
            padding: const EdgeInsets.fromLTRB(22, 10, 22, 36),
            children: [
              for (final block in blocks) ...[
                Text(
                  block.split('\n').first,
                  style: Theme.of(context).textTheme.titleLarge
                      ?.copyWith(fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 10),
                SelectableText(
                  block.split('\n').skip(1).join('\n\n'),
                  style: const TextStyle(fontSize: 15, height: 1.65),
                ),
                const SizedBox(height: 26),
              ],
              if (!widget.reviewOnly)
                OutlinedButton(onPressed: withdraw, child: const Text('撤回同意')),
            ],
          );
        },
      ),
    ),
  );
}
