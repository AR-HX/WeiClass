import 'dart:async';
import 'dart:io';

import 'package:home_widget/home_widget.dart';
import 'package:flutter/services.dart';

import 'ios_widgets.dart';

Future<void> publishWidgetData({
  required String key,
  required String data,
  required String provider,
  required String qualifiedProvider,
}) async {
  if (IOSWidgetBridge.isIOS) return IOSWidgetBridge.publish(key, data);
  if (!Platform.isAndroid) return;
  await HomeWidget.saveWidgetData<String>(key, data);
  await HomeWidget.updateWidget(
    androidName: provider,
    qualifiedAndroidName: qualifiedProvider,
  );
}

Future<Uri?> initialWidgetLaunch() async {
  if (!Platform.isAndroid) return null;
  return HomeWidget.initiallyLaunchedFromHomeWidget();
}

Stream<Uri?> widgetClickStream() =>
    Platform.isAndroid ? HomeWidget.widgetClicked : const Stream<Uri?>.empty();

Future<bool> requestWidgetPin({
  required String provider,
  required String qualifiedProvider,
}) async {
  if (!Platform.isAndroid) return false;
  return requestAndroidWidgetPin(qualifiedProvider);
}

// The HomeWidget plugin's request method does not expose the launcher's
// actual boolean result. Keep the native result instead of assuming success.
Future<bool> requestAndroidWidgetPin(String qualifiedProvider) async {
  try {
    return await const MethodChannel('newclass/native').invokeMethod<bool>(
          'requestWidgetPin',
          {'provider': qualifiedProvider},
        ) ??
        false;
  } catch (_) {
    return false;
  }
}
