import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/app_version.dart';
import '../../core/ui/app_ui.dart';

class AboutPage extends StatelessWidget {
  const AboutPage({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Scaffold(
      appBar: AppBar(title: const Text('关于 WeiClass')),
      body: SafeArea(
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 680),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 32),
              children: [
                Card(
                  margin: EdgeInsets.zero,
                  color: scheme.primaryContainer,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(22, 24, 22, 22),
                    child: Column(
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(20),
                          child: Image.asset(
                            'assets/weiclass.png',
                            width: 76,
                            height: 76,
                          ),
                        ),
                        const SizedBox(height: 14),
                        Text(
                          'WeiClass',
                          style: theme.textTheme.headlineMedium?.copyWith(
                            color: scheme.onPrimaryContainer,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          '威海职业学院课表助手',
                          style: theme.textTheme.bodyLarge?.copyWith(
                            color: scheme.onPrimaryContainer,
                          ),
                        ),
                        const SizedBox(height: 14),
                        FutureBuilder<String>(
                          future: AppVersion.label(),
                          builder: (context, snapshot) => Text(
                            snapshot.data ?? 'WeiClass',
                            style: theme.textTheme.labelLarge?.copyWith(
                              color: scheme.onPrimaryContainer,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 18),
                const SectionLabel(text: '开发者'),
                const SizedBox(height: 10),
                Card(
                  margin: EdgeInsets.zero,
                  child: Column(
                    children: [
                      _AboutRow(
                        icon: Icons.person_outline_rounded,
                        label: '作者',
                        value: 'ARHX',
                      ),
                      const Divider(indent: 66, endIndent: 16),
                      _AboutRow(
                        icon: Icons.school_outlined,
                        label: '面向学校',
                        value: '威海职业学院',
                      ),
                      const Divider(indent: 66, endIndent: 16),
                      const _AboutRow(
                        icon: Icons.code_rounded,
                        label: '项目性质',
                        value: '学生独立开发 · 第三方应用',
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 18),
                Card(
                  margin: EdgeInsets.zero,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(18, 16, 18, 17),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('关于这个应用', style: theme.textTheme.titleMedium),
                        const SizedBox(height: 8),
                        Text(
                          'WeiClass 用于查看课表、上下课倒计时、作业待办和校园地图。应用免费、开源、无广告。',
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: scheme.onSurfaceVariant,
                            height: 1.55,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 20),
                Center(
                  child: Text(
                    '感谢每一位使用和反馈 WeiClass 的同学',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
                const SizedBox(height: 20),
                const SectionLabel(text: '官方仓库与安装包签名'),
                Card(
                  child: Column(
                    children: [
                      ListTile(
                        leading: const Icon(Icons.code),
                        title: const Text('WeiClass 官方仓库'),
                        subtitle: const Text(
                          'https://github.com/AR-HX/WeiClass',
                        ),
                        onTap: () async {
                          try {
                            if (await const MethodChannel('newclass/native')
                                    .invokeMethod<bool>('openRepository') ==
                                true) {
                              return;
                            }
                          } catch (_) {}
                          await Clipboard.setData(
                            const ClipboardData(
                              text: 'https://github.com/AR-HX/WeiClass',
                            ),
                          );
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(content: Text('仓库地址已复制')),
                            );
                          }
                        },
                      ),
                      if (!AppVersion.isIOS)
                        ListTile(
                          title: const Text('当前安装包签名证书 SHA-256'),
                          subtitle: FutureBuilder<String?>(
                            future: const MethodChannel('newclass/native')
                                .invokeMethod<String>('signerSha256'),
                            builder: (_, snapshot) => SelectableText(
                              snapshot.data ??
                                  (snapshot.connectionState ==
                                          ConnectionState.waiting
                                      ? '读取中…'
                                      : '无法读取证书'),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 20),
                const SectionLabel(text: '原项目 NewClass'),
                const SizedBox(height: 10),
                Card(
                  margin: EdgeInsets.zero,
                  child: Column(
                    children: [
                      const _AboutRow(
                        icon: Icons.person_outline_rounded,
                        label: '原作者',
                        value: 'adnogpu',
                      ),
                      const Divider(indent: 66, endIndent: 16),
                      ListTile(
                        leading: const Icon(Icons.open_in_new_rounded),
                        title: const Text('原版软件下载'),
                        subtitle: const Text('https://newclass.afsmc.cn/'),
                        onTap: () async {
                          try {
                            if (await const MethodChannel('newclass/native')
                                    .invokeMethod<bool>('openOriginalSite') ==
                                true) {
                              return;
                            }
                          } catch (_) {}
                          await Clipboard.setData(
                            const ClipboardData(
                              text: 'https://newclass.afsmc.cn/',
                            ),
                          );
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(content: Text('已复制原版下载地址')),
                            );
                          }
                        },
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _AboutRow extends StatelessWidget {
  const _AboutRow({
    required this.icon,
    required this.label,
    required this.value,
  });

  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      child: Row(
        children: [
          IconBadge(
            icon: icon,
            size: 38,
            radius: 12,
            color: scheme.primary,
            background: scheme.primary.withValues(alpha: 0.1),
          ),
          const SizedBox(width: 12),
          Text(label, style: theme.textTheme.titleMedium),
          const SizedBox(width: 12),
          Expanded(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerRight,
              child: Text(
                value,
                maxLines: 1,
                softWrap: false,
                textAlign: TextAlign.end,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
