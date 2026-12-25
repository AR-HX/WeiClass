import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show MethodChannel;
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'core/background/background_tasks.dart';
import 'core/usage_tracker.dart';
import 'core/ui/app_ui.dart' show AppHaptics;
import 'features/schedule/cat_profile.dart';

import 'core/storage/settings_store.dart';
import 'core/schedule/schedule_change_alerts.dart';
import 'core/widgets/widget_bridge.dart';
import 'core/widgets/widget_data.dart';
import 'data/electricity_service.dart';
import 'data/schedule_service.dart';
import 'features/calendar/campus_calendar.dart';
import 'features/tasks/tasks.dart';
import 'features/schedule/insights.dart';
import 'features/weather/weather_service.dart';
import 'theme/app_background.dart';
import 'theme/appearance.dart';
import 'features/schedule/schedule_screen.dart';
import 'features/settings/settings_screen.dart';
import 'features/update/update_preferences.dart';
import 'features/setup/setup_screen.dart';
import 'features/study/study_screen.dart';
import 'theme/app_theme.dart';

part 'main_shell.dart';

class NewClassApp extends StatefulWidget {
  const NewClassApp({
    super.key,
    required this.store,
    required this.electricityService,
    required this.scheduleService,
    required this.widgets,
    this.enablePlatformServices = true,
    this.now = DateTime.now,
    this.usage,
  });

  final SettingsStore store;
  final ElectricityService electricityService;
  final ScheduleService scheduleService;
  final WidgetPublisher widgets;
  final bool enablePlatformServices;
  final UsageTracker? usage;
  final DateTime Function() now;

  @override
  State<NewClassApp> createState() => _NewClassAppState();
}

enum _MainTab { today, week, study, settings }

typedef _Destination = ({_MainTab main});

class _NewClassAppState extends State<NewClassApp> with WidgetsBindingObserver {
  final _destination = ValueNotifier<_Destination>((main: _MainTab.today));
  final GlobalKey<NavigatorState> _navigatorKey = GlobalKey<NavigatorState>();
  StreamSubscription<Uri?>? _widgetClickSubscription;

  final _taskShares = TaskShareReceiver();
  Timer? _scheduleTimer;
  int? _lastRevision;
  DateTime? _lastUpdateCheck;
  Timer? _updateTimer;
  bool _updateInFlight = false;
  int _updateRetries = 0;

  void _onIdentityChanged() {
    if (_lastRevision == widget.store.revision) return;
    final changed = _lastRevision != null;
    _lastRevision = widget.store.revision;
    if (widget.store.isConfigured &&
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) {
      unawaited(ScheduleChangeAlerts.request(automatic: true));
    }
    if (changed && widget.store.isConfigured) {
      _refreshScheduleSilently(reload: false);
    }
    unawaited(syncTasks(widget.store).catchError((_) {}));
  }

  void _refreshPlanner() {
    if (!widget.enablePlatformServices) return;
    _lastRevision = null;
    _onIdentityChanged();
    unawaited(refreshCalendar().catchError((_) {}));
    unawaited(refreshWeatherIfNeeded().catchError((_) {}));
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (widget.enablePlatformServices) {
      widget.store.addListener(_onIdentityChanged);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        if (_mobile) {
          widget.usage?.foreground(
            WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed,
          );
          unawaited(syncWidgetPalette());
        }
        _refreshPlanner();
        unawaited(_initPlatform());
        _checkUpdateOnResume();
      });
    }
  }

  static const _launch = MethodChannel('newclass/launch');
  bool get _ios => !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;
  bool get _mobile =>
      _ios || (!kIsWeb && defaultTargetPlatform == TargetPlatform.android);

  Future<void> _initPlatform() async {
    if (!_mobile) return;
    _taskShares.start(_navigatorKey, widget.store);
    try {
      if (_ios) {
        _launch.setMethodCallHandler((call) async {
          if (mounted && call.method == 'open' && call.arguments is String) {
            _applyWidgetUri(Uri.tryParse(call.arguments as String));
          }
        });
        final initial = await _launch.invokeMethod<String>('ready');
        if (mounted && initial != null) _applyWidgetUri(Uri.tryParse(initial));
      } else {
        var receivedClick = false;
        _widgetClickSubscription = widgetClickStream().listen((uri) {
          if (!mounted || uri == null) return;
          receivedClick = true;
          _applyWidgetUri(uri);
        });
        final initial = await initialWidgetLaunch();
        if (!mounted) return;
        if (!receivedClick) _applyWidgetUri(initial);
      }
    } catch (_) {}
    try {
      await initBackgroundRefresh();
    } catch (_) {}
    try {
      await widget.store.reloadCaches(publish: true);
    } catch (_) {}
    if (widget.store.isConfigured) {
      _refreshScheduleSilently(reload: false);
    }
  }

  void _refreshScheduleSilently({bool reload = true}) {
    if (!widget.enablePlatformServices ||
        !_mobile ||
        !widget.store.isConfigured) {
      return;
    }
    _scheduleTimer?.cancel();
    _scheduleTimer = Timer(const Duration(minutes: 15), () {
      if (mounted &&
          WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) {
        _refreshScheduleSilently();
      }
    });
    unawaited(
      (reload ? widget.store.reloadCaches() : Future<void>.value())
          .then((_) => widget.scheduleService.maybeDailySilentSync())
          .catchError((_) => false),
    );
  }

  void _checkUpdateOnResume() {
    if (!widget.enablePlatformServices ||
        kIsWeb ||
        defaultTargetPlatform != TargetPlatform.android ||
        _updateInFlight ||
        _updateTimer?.isActive == true) {
      return;
    }
    if (WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
      return;
    }
    final previous = _lastUpdateCheck;
    if (previous != null &&
        DateTime.now().difference(previous) < const Duration(minutes: 1)) {
      return;
    }
    _updateRetries = 0;
    _scheduleUpdateCheck(const Duration(seconds: 1));
  }

  void _scheduleUpdateCheck(Duration delay) {
    _updateTimer?.cancel();
    _updateTimer = Timer(delay, () async {
      if (!mounted ||
          WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
        return;
      }
      final context = _navigatorKey.currentState?.overlay?.context;
      var result = AutomaticUpdateResult.deferred;
      if (context != null && context.mounted) {
        _updateInFlight = true;
        try {
          result = await checkAutomaticUpdate(
            context,
            canPresent: () =>
                mounted &&
                WidgetsBinding.instance.lifecycleState ==
                    AppLifecycleState.resumed,
          );
        } finally {
          _updateInFlight = false;
        }
      }
      if (!mounted) return;
      if (result == AutomaticUpdateResult.checked) {
        _lastUpdateCheck = DateTime.now();
        _updateRetries = 0;
      } else if (WidgetsBinding.instance.lifecycleState ==
              AppLifecycleState.resumed &&
          _updateRetries < 2) {
        _updateRetries++;
        _scheduleUpdateCheck(Duration(seconds: 15 * _updateRetries));
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (_mobile && widget.enablePlatformServices) {
      widget.usage?.foreground(state == AppLifecycleState.resumed);
    }
    if (state == AppLifecycleState.resumed) {
      _refreshPlanner();
      _refreshScheduleSilently();
      _checkUpdateOnResume();
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      _updateTimer?.cancel();
    }
  }

  void _applyWidgetUri(Uri? uri) {
    if (uri?.scheme != 'newclass') return;

    final previous = _destination.value;
    _destination.value = switch (uri!.host) {
      'schedule' || 'cat' => (main: _MainTab.today),
      'study' => (main: _MainTab.study),
      'week' => (main: _MainTab.week),
      'settings' => (main: _MainTab.settings),
      _ => previous,
    };
    if (!widget.store.isConfigured) return;
    if (const {'calendar', 'changes', 'tasks', 'cat'}.contains(uri.host)) {
      unawaited(_openPlanner(uri.host));
    }
  }

  Future<void> _openPlanner(String host) async {
    await widget.store.reloadCaches();
    final navigator = _navigatorKey.currentState;
    if (!mounted || navigator == null || !widget.store.isConfigured) return;
    await navigator.push(
      MaterialPageRoute<void>(
        builder: (_) => switch (host) {
          'calendar' => const CalendarPage(),
          'changes' => const ChangesPage(),
          'cat' => const CatProfilePage(),
          _ => const TasksPage(),
        },
      ),
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _scheduleTimer?.cancel();
    _updateTimer?.cancel();
    widget.store.removeListener(_onIdentityChanged);
    _taskShares.dispose();
    widget.usage?.foreground(false);
    _widgetClickSubscription?.cancel();
    if (_ios && widget.enablePlatformServices) {
      _launch.setMethodCallHandler(null);
    }
    _destination.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        if (_mobile && widget.usage != null)
          ChangeNotifierProvider<UsageTracker>.value(value: widget.usage!),
        ChangeNotifierProvider<SettingsStore>.value(value: widget.store),
        Provider<ElectricityService>.value(value: widget.electricityService),
        Provider<ScheduleService>.value(value: widget.scheduleService),
        Provider<WidgetPublisher>.value(value: widget.widgets),
      ],
      child: ValueListenableBuilder<String>(
        valueListenable: appPalette,
        builder: (_, palette, _) => MaterialApp(
          title: 'WeiClass',
          debugShowCheckedModeBanner: false,
          navigatorKey: _navigatorKey,
          theme: AppTheme.light(palette),
          darkTheme: AppTheme.dark(palette),
          themeMode: ThemeMode.system,
          locale: const Locale('zh', 'CN'),
          supportedLocales: const [Locale('zh', 'CN'), Locale('en')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          home: _RootGate(destination: _destination, now: widget.now),
        ),
      ),
    );
  }
}

class _RootGate extends StatelessWidget {
  const _RootGate({required this.destination, required this.now});

  final DateTime Function() now;

  final ValueNotifier<_Destination> destination;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: context.read<ScheduleService>().initialLoginSyncing,
      builder: (context, signingIn, _) => Selector<SettingsStore, bool>(
        selector: (_, store) => store.showHome,
        builder: (context, configured, _) {
          return AnimatedSwitcher(
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : const Duration(milliseconds: 350),
            switchInCurve: Curves.easeOutCubic,
            switchOutCurve: Curves.easeInCubic,
            child: configured && !signingIn
                ? _MainShell(
                    key: const ValueKey('main'),
                    destination: destination,
                    now: now,
                  )
                : const SetupScreen(key: ValueKey('setup')),
          );
        },
      ),
    );
  }
}
