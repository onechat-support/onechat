/// Compuerta de versión mínima de la app nativa (v1.30).
///
/// Solo corre en app nativa (Android/iOS): en web la
/// comprobación ni siquiera se lanza — la web siempre ejecuta
/// la última versión publicada. En nativo, al arrancar y
/// ANTES del login, la app lee su propio versionCode y la
/// política del servidor (RPC app_version_policy):
///
///  * propio < min_code     → pantalla bloqueante de
///    «Actualización obligatoria» con el botón a la APK.
///  * propio < latest_code  → aviso suave descartable, una
///    vez por sesión (lo muestra SessionGate).
///  * cualquier error de red o de lectura → se deja entrar
///    (fail-open): la compuerta nunca encierra a un usuario
///    por un fallo que no es suyo.
library;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';

import 'config.dart';
import 'services.dart';
import 'strings.dart';
import 'web_links.dart';

/// ¿La compuerta aplica en esta plataforma? Solo en nativo.
bool get versionGateApplies => !kIsWeb;

/// Resultado de la comprobación de arranque.
class VersionGateResult {
  const VersionGateResult({
    required this.blocked,
    required this.softUpdate,
    required this.apkUrl,
  });

  /// true si la versión instalada quedó bajo el mínimo.
  final bool blocked;

  /// true si hay una versión más nueva, sin ser obligatoria.
  final bool softUpdate;

  /// URL estable de descarga de la APK (botón de actualizar).
  final String apkUrl;

  /// Puerta abierta de par en par (también el resultado ante
  /// cualquier fallo: fail-open).
  static const open =
      VersionGateResult(blocked: false, softUpdate: false, apkUrl: '');
}

/// Lee el versionCode propio y la política del servidor y
/// decide. Nunca lanza: cualquier problema devuelve «open».
Future<VersionGateResult> checkVersionGate() async {
  if (!versionGateApplies) return VersionGateResult.open;
  try {
    final info = await PackageInfo.fromPlatform();
    final own = int.tryParse(info.buildNumber) ?? 0;
    if (own <= 0) return VersionGateResult.open;
    final policy = await OnechatService().appVersionPolicy();
    if (policy == null) return VersionGateResult.open;
    final minCode = (policy['min_code'] as num?)?.toInt() ?? 0;
    final latestCode = (policy['latest_code'] as num?)?.toInt() ?? 0;
    final apkUrl = (policy['apk_url'] as String?) ?? '';
    if (apkUrl.isEmpty) return VersionGateResult.open;
    if (own < minCode) {
      return VersionGateResult(
        blocked: true,
        softUpdate: false,
        apkUrl: apkUrl,
      );
    }
    if (own < latestCode) {
      return VersionGateResult(
        blocked: false,
        softUpdate: true,
        apkUrl: apkUrl,
      );
    }
  } catch (_) {
    // Fail-open deliberado.
  }
  return VersionGateResult.open;
}

/// Pantalla bloqueante de actualización obligatoria: sin
/// acceso a la app hasta instalar la APK nueva. El botón
/// abre la URL estable de descarga en el navegador.
class UpdateRequiredPage extends StatelessWidget {
  const UpdateRequiredPage({super.key, required this.apkUrl});

  final String apkUrl;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Image.asset('assets/logo_onechat.png', height: 84),
                const SizedBox(height: 28),
                Text(
                  t('update.requiredTitle'),
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 24,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 14),
                Text(
                  t('update.requiredBody', {'version': AppConfig.appVersion}),
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 16, height: 1.4),
                ),
                const SizedBox(height: 28),
                ElevatedButton.icon(
                  onPressed: () => openExternalUrl(apkUrl),
                  icon: const Icon(Icons.system_update),
                  label: Text(t('update.now')),
                  style: ElevatedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 28,
                      vertical: 14,
                    ),
                    textStyle: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
