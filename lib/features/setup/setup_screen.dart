import '../../data/schedule_service.dart';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/storage/settings_store.dart';
import '../../core/ui/app_ui.dart';
import '../../core/ui/campus_drawing.dart';
import '../../data/schedule_api.dart';
import '../schedule/schedule_sync_review.dart';

class SetupScreen extends StatefulWidget {
  const SetupScreen({super.key});

  @override
  State<SetupScreen> createState() => _SetupScreenState();
}

class _SetupScreenState extends State<SetupScreen> {
  final _accountController = TextEditingController();
  final _passwordController = TextEditingController();
  bool _obscurePassword = true;
  bool _saving = false;
  @override
  void initState() {
    super.initState();
    _accountController.addListener(_refresh);
    _passwordController.addListener(_refresh);
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  bool get _valid =>
      _accountController.text.trim().isNotEmpty &&
      _passwordController.text.isNotEmpty;

  Future<void> _submit() async {
    if (!_valid || _saving) return;
    setState(() => _saving = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final synced = await context.read<ScheduleService>().signIn(
        _accountController.text,
        _passwordController.text,
        review: (value) async =>
            mounted && await reviewSchedule(context, value),
      );
      if (!synced && messenger.mounted) {
        messenger.showSnackBar(
          const SnackBar(content: Text('登录成功，教务暂时未返回完整课表，已自动重试；可进入课表页重试')),
        );
      }
    } catch (error) {
      if (mounted) {
        final message =
            error is PasswordRejectedException ||
                error is ScheduleSessionExpiredException
            ? '登录未通过，请核对教务账号和密码'
            : error is ScheduleException
            ? error.message
            : '登录失败，请稍后重试';
        messenger
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(message)));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  void dispose() {
    _accountController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final compact = MediaQuery.sizeOf(context).height < 720;
    return Scaffold(
      body: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [colors.primaryContainer, colors.surface],
            stops: const [0, .48],
          ),
        ),
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 460),
                child: AutofillGroup(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            Icons.auto_stories_rounded,
                            size: 32,
                            color: colors.primary,
                          ),
                          const SizedBox(width: 10),
                          Flexible(
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                'WeiClass',
                                style: theme.textTheme.headlineSmall,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        '威海职业学院',
                        textAlign: TextAlign.center,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                      if (!compact) ...[
                        const SizedBox(height: 16),
                        const CampusDrawing(),
                      ],
                      const SizedBox(height: 20),
                      Card(
                        child: Padding(
                          padding: const EdgeInsets.all(18),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              const SectionLabel(text: '教务登录'),
                              const SizedBox(height: 14),
                              TextField(
                                enabled: !_saving,
                                controller: _accountController,
                                textInputAction: TextInputAction.next,
                                autofillHints: const [AutofillHints.username],
                                decoration: const InputDecoration(
                                  labelText: '教务账号',
                                  prefixIcon: Icon(
                                    Icons.person_outline_rounded,
                                  ),
                                ),
                              ),
                              const SizedBox(height: 12),
                              TextField(
                                enabled: !_saving,
                                controller: _passwordController,
                                onSubmitted: (_) => _submit(),
                                obscureText: _obscurePassword,
                                textInputAction: TextInputAction.done,
                                autofillHints: const [AutofillHints.password],
                                decoration: InputDecoration(
                                  labelText: '密码',
                                  prefixIcon: const Icon(
                                    Icons.lock_outline_rounded,
                                  ),
                                  suffixIcon: IconButton(
                                    tooltip: _obscurePassword ? '显示密码' : '隐藏密码',
                                    onPressed: () => setState(
                                      () =>
                                          _obscurePassword = !_obscurePassword,
                                    ),
                                    icon: Icon(
                                      _obscurePassword
                                          ? Icons.visibility_off_outlined
                                          : Icons.visibility_outlined,
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 22),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 18),
                      PrimaryButton(
                        label: _saving ? '正在登录并同步课表…' : '登录并同步课表',
                        icon: Icons.arrow_forward_rounded,
                        loading: _saving,
                        onPressed: _valid && !_saving ? _submit : null,
                      ),
                      if (_saving)
                        const Padding(
                          padding: EdgeInsets.only(top: 8),
                          child: Text(
                            '登录后会自动获取本学期课表，请稍候。',
                            textAlign: TextAlign.center,
                          ),
                        ),
                      TextButton(
                        onPressed: _saving
                            ? null
                            : () {
                                FocusScope.of(context).unfocus();
                                context.read<SettingsStore>().setGuest(true);
                              },
                        child: const Text('跳过，暂不登录'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
