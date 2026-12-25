import 'package:shared_preferences/shared_preferences.dart';

const policyVersion = '2026-12-25.1';
const consentKey = 'privacy.acceptedVersion';
const privacyUrl = 'https://ar-hx.github.io/WeiClass/privacy.html';

bool hasConsent(SharedPreferences prefs) =>
    prefs.get(consentKey) == policyVersion;
