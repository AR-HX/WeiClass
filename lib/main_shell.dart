part of 'app.dart';

class _MainShell extends StatefulWidget {
  const _MainShell({super.key, required this.destination, required this.now});

  final DateTime Function() now;

  final ValueNotifier<_Destination> destination;

  @override
  State<_MainShell> createState() => _MainShellState();
}

class _MainShellState extends State<_MainShell>
    with SingleTickerProviderStateMixin {
  final Set<_MainTab> _visited = {_MainTab.today};
  late final _pageMotion = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 300),
    value: 1,
  );
  late _MainTab _currentTab;
  _MainTab? _outgoing;
  double _motionDirection = 0;
  double _startProgress = 0;
  double get _progress =>
      _startProgress +
      (1 - _startProgress) * Curves.easeOutCubic.transform(_pageMotion.value);
  bool _reduceMotion = false;

  static const _items = {
    _MainTab.today: (
      label: '今日课表',
      icon: Icons.today_outlined,
      active: Icons.today_rounded,
    ),
    _MainTab.week: (
      label: '课表',
      icon: Icons.grid_view_outlined,
      active: Icons.grid_view_rounded,
    ),
    _MainTab.study: (
      label: '学习',
      icon: Icons.menu_book_outlined,
      active: Icons.menu_book_rounded,
    ),
    _MainTab.settings: (
      label: '设置',
      icon: Icons.settings_outlined,
      active: Icons.settings_rounded,
    ),
  };

  @override
  void initState() {
    super.initState();
    _currentTab = widget.destination.value.main;
    _rememberDestination();
    widget.destination.addListener(_rememberDestination);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion = MediaQuery.disableAnimationsOf(context);
    if (_reduceMotion) _pageMotion.value = 1;
  }

  @override
  void dispose() {
    widget.destination.removeListener(_rememberDestination);
    _pageMotion.dispose();
    super.dispose();
  }

  void _rememberDestination() {
    final main = widget.destination.value.main;
    _visited.add(main);

    if (main == _currentTab) return;
    // Reversing a transition should pick up both cards at their current positions.
    _startProgress = _pageMotion.isAnimating && main == _outgoing
        ? 1 - _progress
        : 0;
    _outgoing = _currentTab;
    _motionDirection = main.index > _currentTab.index ? 1 : -1;
    _currentTab = main;
    if (!_reduceMotion) _pageMotion.forward(from: 0);
  }

  void _select(_MainTab tab) {
    if (tab != _currentTab) unawaited(AppHaptics.tap());
    FocusManager.instance.primaryFocus?.unfocus();
    widget.destination.value = (main: tab);
  }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final wide = width >= 840;
    final extended = width >= 1100;
    final railLabelWidth = MediaQuery.textScalerOf(context).scale(14) * 4;
    return ValueListenableBuilder<_Destination>(
      valueListenable: widget.destination,
      builder: (context, destination, _) {
        final tab = destination.main;
        return AppBackground(
          child: Scaffold(
            backgroundColor: Colors.transparent,
            body: Row(
              children: [
                if (wide)
                  SafeArea(
                    right: false,
                    child: NavigationRail(
                      extended: extended,
                      labelType: extended
                          ? NavigationRailLabelType.none
                          : NavigationRailLabelType.all,
                      minExtendedWidth: (railLabelWidth + 92).clamp(
                        184.0,
                        width / 3,
                      ),
                      scrollable: true,
                      selectedIndex: tab.index,
                      onDestinationSelected: (index) =>
                          _select(_MainTab.values[index]),
                      destinations: [
                        for (final MapEntry(key: item, value: destination)
                            in _items.entries)
                          NavigationRailDestination(
                            icon: Icon(destination.icon),
                            selectedIcon: Icon(destination.active),
                            label: Text(
                              destination.label,
                              key: ValueKey('main-${item.name}'),
                            ),
                          ),
                      ],
                    ),
                  ),
                Expanded(
                  key: const ValueKey('pages'),
                  child: ClipRect(
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        for (final item in _MainTab.values)
                          if (_visited.contains(item)) _panel(item, tab, width),
                      ],
                    ),
                  ),
                ),
              ],
            ),
            bottomNavigationBar: wide ? null : _bottomBar(context, tab),
          ),
        );
      },
    );
  }

  Widget _panel(_MainTab item, _MainTab tab, double width) {
    final selected = item == tab;
    final page = switch (item) {
      _MainTab.today || _MainTab.week => _limit(
        item == _MainTab.week || width >= 740 ? 1160 : 680,
        ScheduleScreen(
          now: widget.now,
          showToday: item == _MainTab.today,
          active: selected,
        ),
      ),
      _MainTab.study => _limit(760, StudyScreen(now: widget.now)),
      _MainTab.settings => _limit(680, const SettingsScreen()),
    };
    return AnimatedBuilder(
      key: ValueKey(item),
      animation: _pageMotion,
      child: TickerMode(
        enabled: selected,
        child: RepaintBoundary(child: page),
      ),
      builder: (context, child) {
        final moving = !_reduceMotion && _pageMotion.value < 1;
        final visible = selected || (moving && item == _outgoing);
        final t = _progress;
        final offset = _motionDirection * (selected ? 1 - t : -t);
        return Offstage(
          offstage: !visible,
          child: ExcludeFocus(
            excluding: !selected,
            child: IgnorePointer(
              ignoring: !selected,
              child: ExcludeSemantics(
                excluding: !selected,
                child: FractionalTranslation(
                  translation: Offset(offset, 0),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(
                      moving ? 88 * t * (1 - t) : 0,
                    ),
                    child: child,
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _limit(double width, Widget page) => Align(
    alignment: Alignment.topCenter,
    child: ConstrainedBox(
      constraints: BoxConstraints(maxWidth: width),
      child: page,
    ),
  );

  Widget _navigationButton(ThemeData theme, _MainTab item, bool selected) {
    final destination = _items[item]!;
    final colors = theme.colorScheme;
    final foreground = selected ? colors.primary : colors.onSurfaceVariant;
    return Semantics(
      selected: selected,
      button: true,
      child: InkWell(
        key: ValueKey('main-${item.name}'),
        customBorder: const StadiumBorder(),
        onTap: () => _select(item),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 2),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                height: 34,
                child: Center(
                  child: AnimatedScale(
                    scale: selected ? 1.08 : 1,
                    duration: _reduceMotion
                        ? Duration.zero
                        : const Duration(milliseconds: 180),
                    curve: Curves.easeOutCubic,
                    child: Icon(
                      selected ? destination.active : destination.icon,
                      size: 23,
                      color: foreground,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 3),
              Text(
                destination.label,
                textAlign: TextAlign.center,
                style: theme.textTheme.labelMedium?.copyWith(
                  fontSize: 11.7,
                  color: foreground,
                  fontWeight: selected ? FontWeight.w800 : FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _bottomBar(BuildContext context, _MainTab tab) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return SafeArea(
      top: false,
      minimum: const EdgeInsets.fromLTRB(15, 0, 15, 10),
      child: Padding(
        padding: const EdgeInsets.only(top: 6, bottom: 4),
        child: Material(
          color: colors.surfaceContainerLowest,
          elevation: 6,
          surfaceTintColor: Colors.transparent,
          shadowColor: colors.shadow.withValues(alpha: .23),
          borderRadius: BorderRadius.circular(35),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
            child: LayoutBuilder(
              builder: (context, bounds) {
                final slot = bounds.maxWidth / _items.length;
                final width = (slot * .86).clamp(0.0, 62.0).toDouble();
                final start = slot * tab.index + (slot - width) / 2;
                final indicator = IgnorePointer(
                  key: const ValueKey('main-indicator'),
                  child: DecoratedBox(
                    decoration: ShapeDecoration(
                      shape: const StadiumBorder(),
                      color: colors.primaryContainer,
                    ),
                  ),
                );
                return Stack(
                  children: [
                    if (_reduceMotion)
                      PositionedDirectional(
                        start: start,
                        top: 7,
                        width: width,
                        height: 34,
                        child: indicator,
                      )
                    else
                      AnimatedPositionedDirectional(
                        start: start,
                        top: 7,
                        width: width,
                        height: 34,
                        duration: const Duration(milliseconds: 300),
                        curve: Curves.easeOutCubic,
                        child: indicator,
                      ),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        for (final item in _items.keys)
                          Expanded(
                            child: _navigationButton(theme, item, item == tab),
                          ),
                      ],
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}
