import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:inti/core/scope/scope_provider.dart';
import 'package:inti/core/security/biometrics_pref.dart';
import 'package:inti/core/storage/prefs.dart';
import 'package:inti/features/auth/data/pin_attempts.dart';
import 'package:inti/features/business/data/business_back_office.dart';
import 'package:inti/features/notifications/data/notices.dart';
import 'package:inti/features/profile/data/notification_prefs.dart';
import 'package:inti/features/profile/data/push_prefs.dart';
import 'package:inti/features/rules/data/rules_provider.dart';
import 'package:inti/features/taxes/data/tax_document_provider.dart';
import 'package:inti/features/widgets/data/widget_bridge.dart';

/// Ajustes que son del teléfono y no de la persona.
const Set<String> _ofThePhone = {'theme_mode', 'haptics'};

/// Borra de este teléfono lo que era de la persona (sus reglas, su documento,
/// lo que ya vio, qué avisos quería). Se usa al eliminar la cuenta: quien
/// entre después no encuentra nada suyo.
Future<void> forgetPerson(ProviderContainer container) async {
  final prefs = container.read(sharedPreferencesProvider);
  for (final key in prefs.getKeys().toList()) {
    if (!_ofThePhone.contains(key)) await prefs.remove(key);
  }
  container
    ..invalidate(categoryRulesProvider)
    ..invalidate(taxDocumentProvider)
    ..invalidate(seenNoticesProvider)
    ..invalidate(noticePrefsProvider)
    ..invalidate(pushPrefsProvider)
    ..invalidate(biometricsEnabledProvider)
    ..invalidate(dismissedReconcileProvider)
    ..invalidate(widgetAmountsProvider)
    ..invalidate(pinAttemptsProvider)
    ..invalidate(scopeProvider);
}
