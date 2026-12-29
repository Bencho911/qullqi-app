import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:inti/app/app.dart';
import 'package:inti/app/quick_actions_service.dart';
import 'package:inti/core/async/combine.dart';
import 'package:inti/core/net/connection.dart';
import 'package:inti/core/session/forget_person.dart';
import 'package:inti/core/share/share_service.dart';
import 'package:inti/core/storage/prefs.dart';
import 'package:inti/features/bank_notices/data/bank_notice_reader.dart';
import 'package:inti/features/reminders/data/local_notifier.dart';
import 'package:inti/features/widgets/data/widget_bridge.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Widgets, avisos, atajos del ícono, lectura de red y hoja de compartir
/// existen en el teléfono; en otras plataformas (escritorio, web) la app usa
/// versiones que no hacen nada.
bool get _hasPhoneFeatures =>
    !kIsWeb &&
    (defaultTargetPlatform == TargetPlatform.iOS ||
        defaultTargetPlatform == TargetPlatform.android);

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final prefs = await SharedPreferences.getInstance();
  runApp(
    ProviderScope(
      retry: retryPolicy,
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        // Los widgets solo existen en iPhone: en Android, dejar los saldos
        // escritos para nadie sería regalarlos.
        if (!kIsWeb && defaultTargetPlatform == TargetPlatform.iOS)
          widgetBridgeProvider.overrideWithValue(HomeWidgetBridge(prefs)),
        // Leer los avisos del banco con la app cerrada: solo en Android.
        if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) ...[
          bankNoticeReaderProvider.overrideWithValue(NativeBankNoticeReader()),
          stopReadingProvider.overrideWith(
            (ref) => ref.watch(bankNoticeReaderProvider).stop,
          ),
        ],
        if (_hasPhoneFeatures) ...[
          localNotifierProvider.overrideWithValue(FlutterLocalNotifier()),
          quickActionsProvider.overrideWithValue(PluginQuickActions()),
          shareServiceProvider.overrideWithValue(const DeviceShare()),
          connectionMonitorProvider.overrideWithValue(
            const DeviceConnectionMonitor(),
          ),
        ],
      ],
      child: const IntiApp(),
    ),
  );
}
