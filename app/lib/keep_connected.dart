import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fx.dart';
import 'strings.dart';

/// «Mantenerse conectado» (v2026.12.01.8, pedido de Mario):
/// preferencia DEL APARATO — vive en SharedPreferences, no en
/// el perfil — porque es este teléfono el que se duerme, no la
/// cuenta. Vale igual para registrados e invitados y arranca
/// apagada.
///
/// Este controlador es el ÚNICO dueño del wakelock de la app.
/// Antes chat_page y dm_pages lo encendían y apagaban por su
/// cuenta y se pisaban al cambiar de vista (al salir de un
/// privado, el dispose apagaba la pantalla aunque la sala
/// siguiera abierta detrás). Ahora ninguna pantalla lo toca.
///
/// Encendido:
/// - La pantalla queda despierta en TODA la app mientras la
///   app está abierta (en web, con la pestaña visible).
/// - En Android, un servicio en primer plano con la
///   notificación fija «ONEchat · Conectado» mantiene vivo el
///   proceso — y con él la conexión en tiempo real — al
///   cambiar de app.
/// - En web ese servicio NO existe: el navegador puede dormir
///   la pestaña oculta y la app se reconecta sola al volver.
///   El texto del ajuste lo dice sin vueltas, junto con el
///   aviso de mayor consumo de batería.
final keepConnected = ValueNotifier<bool>(false);

const _prefKey = 'keep_connected';

bool _initialized = false;

/// Lee la preferencia guardada y aplica sus efectos. Se llama
/// una vez al arrancar, antes de runApp: si quedó encendida,
/// la pantalla despierta y (en Android) el servicio en primer
/// plano vuelven solos.
Future<void> initKeepConnected() async {
  if (_initialized) return;
  _initialized = true;
  var on = false;
  try {
    final prefs = await SharedPreferences.getInstance();
    on = prefs.getBool(_prefKey) ?? false;
  } catch (_) {}
  keepConnected.value = on;
  if (on) _applyEffects(true);
}

/// Cambia la preferencia (el interruptor del Perfil): guarda
/// en el aparato y aplica los efectos al instante.
Future<void> setKeepConnected(bool on) async {
  keepConnected.value = on;
  try {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_prefKey, on);
  } catch (_) {}
  _applyEffects(on);
}

void _applyEffects(bool on) {
  setWakelock(on);
  setForegroundConnected(
    on,
    notificationTitle: t('keepalive.notificationTitle'),
    notificationText: t('keepalive.notificationText'),
  );
}
