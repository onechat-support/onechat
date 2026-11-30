// Identidad del dispositivo en plataformas con dart:io
// (Android/iOS): el identificador se guarda en
// SharedPreferences, así que SOBREVIVE entre sesiones (el
// respaldo en memoria anterior cambiaba en cada apertura y
// el Destierro por dispositivo no podía morder). La huella
// combina señales estables del sistema, con el mismo FNV-1a
// de 32 bits que usa la versión web.
import 'dart:io';
import 'dart:math';

import 'package:shared_preferences/shared_preferences.dart';

import 'device_identity.dart';

DeviceIdentity? _cached;

String _newId() {
  final rnd = Random.secure();
  String hex(int n) =>
      List.generate(n, (_) => rnd.nextInt(16).toRadixString(16)).join();
  return 'dev-${hex(8)}-${hex(4)}-${hex(4)}-${hex(12)}';
}

/// FNV-1a de 32 bits → huella corta y estable.
String _fnv(String input) {
  var h = 0x811c9dc5;
  for (final c in input.codeUnits) {
    h ^= c;
    h = (h * 0x01000193) & 0xffffffff;
  }
  return 'fp${h.toRadixString(16).padLeft(8, '0')}';
}

Future<DeviceIdentity> getDeviceIdentity() async {
  if (_cached != null) return _cached!;
  final prefs = await SharedPreferences.getInstance();
  var id = prefs.getString('onechat_device_id');
  if (id == null || id.isEmpty) {
    id = _newId();
    await prefs.setString('onechat_device_id', id);
  }
  final fingerprint = _fnv([
    Platform.operatingSystem,
    Platform.operatingSystemVersion,
    '${Platform.numberOfProcessors}',
    Platform.localeName,
  ].join('|'));
  _cached = DeviceIdentity(deviceId: id, fingerprint: fingerprint);
  return _cached!;
}
