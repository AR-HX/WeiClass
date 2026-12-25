import 'core/widgets/legacy_widgets.dart';

import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app.dart';
import 'core/privacy_consent.dart';
import 'features/privacy/privacy_page.dart';
import 'core/storage/settings_store.dart';
import 'core/widgets/widget_data.dart';
import 'data/electricity_api.dart';
import 'data/electricity_service.dart';
import 'data/schedule_service.dart';
import 'features/schedule/home_layout.dart';
import 'theme/appearance.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final prefs = await SharedPreferences.getInstance();
  if (!hasConsent(prefs)) {
    runApp(PrivacyGate(prefs: prefs, onAccept: () => _start(prefs)));
    return;
  }
  await _start(prefs);
}

Future<void> _start(SharedPreferences prefs) async {
  if (prefs.getString('weather.region') != 'huancui') {
    await prefs.remove('campus_weather_v1');
    await prefs.remove('campus_weather_v1.request');
    await prefs.setString('weather.region', 'huancui');
  }
  homeLayout.value = HomeLayout.load(prefs);
  final widgets = WidgetPublisher(enabled: legacyDesktopWidgetsEnabled);
  final store = SettingsStore(prefs, SecureCredentialStore(), widgets: widgets);
  await Future.wait([store.load(), loadAppearance(syncWidgets: false)]);
  final electricityService = ElectricityService(
    api: ElectricityApi(),
    store: store,
    widgets: widgets,
  );
  final scheduleService = ScheduleService(store: store, widgets: widgets);

  runApp(
    NewClassApp(
      store: store,
      electricityService: electricityService,
      scheduleService: scheduleService,
      widgets: widgets,
    ),
  );
}
