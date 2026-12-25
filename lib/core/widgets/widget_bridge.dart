import 'legacy_widgets.dart';

import 'dart:async';

import 'widget_bridge_stub.dart'
    if (dart.library.io) 'widget_bridge_io.dart'
    as impl;

Future<void> publishWidgetData({
  required String key,
  required String data,
  required String provider,
  required String qualifiedProvider,
}) => !legacyDesktopWidgetsEnabled
    ? Future<void>.value()
    : impl.publishWidgetData(
        key: key,
        data: data,
        provider: provider,
        qualifiedProvider: qualifiedProvider,
      );

Future<Uri?> initialWidgetLaunch() => impl.initialWidgetLaunch();

Stream<Uri?> widgetClickStream() => impl.widgetClickStream();

Future<bool> requestWidgetPin({
  required String provider,
  required String qualifiedProvider,
}) => !legacyDesktopWidgetsEnabled
    ? Future<bool>.value(false)
    : impl.requestWidgetPin(
        provider: provider,
        qualifiedProvider: qualifiedProvider,
      );
