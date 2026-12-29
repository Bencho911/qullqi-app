import 'package:inti/core/api/api_client.dart';
import 'package:inti/core/api/json.dart';
import 'package:inti/core/clock/clock.dart';
import 'package:inti/core/format/dates.dart';
import 'package:inti/features/profile/data/devices_repository.dart';

class ApiDevicesRepository implements DevicesRepository {
  const ApiDevicesRepository(this._api, {required this.now});

  final ApiClient _api;
  final DateTime Function() now;

  @override
  Future<List<SignedDevice>> others() async {
    final all = (await _api.get('/me/devices'))! as List;
    return [
      for (final d in all.cast<Json>())
        if (d['current'] != true)
          SignedDevice(
            id: d['id']! as String,
            name: d['name']! as String,
            isTablet: d['isTablet'] == true,
            lastSeen: _lastSeen(d.instant('lastSeenAt')!, now()),
          ),
    ];
  }

  @override
  Future<void> closeOthers() => _api.send('POST', '/me/devices/close-others');

  /// Sin la ciudad: la que se saca de la red del celular suele estar mal, y una
  /// equivocada asusta a quien busca un intruso.
  static String _lastSeen(DateTime at, DateTime now) =>
      switch (daysBetween(at, now)) {
        <= 0 => 'Se usó hoy',
        1 => 'Se usó ayer',
        final days when days < 30 => 'Se usó hace $days días',
        _ => 'Se usó el ${Dates.day(at, now)}',
      };
}
