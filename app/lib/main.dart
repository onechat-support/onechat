import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'achievements.dart';
import 'auth_pages.dart';
import 'config.dart';
import 'fx.dart';
import 'home_page.dart';
import 'keep_connected.dart';
import 'revoked_page.dart';
import 'services.dart';
import 'strings.dart';
import 'theme.dart';
import 'version_gate.dart';
import 'web_links.dart';
import 'welcome_page.dart';

bool backendReady = false;

/// ¿La app se abrió desde el enlace de «¿Olvidaste tu contraseña?»?
/// Se detecta en la dirección ANTES de que Supabase la procese y la
/// limpie; si no, la pantalla de cambio de clave nunca aparece.
bool startInRecovery = false;

/// ONEchat — punto de entrada.
/// Etapa 1 (MVP): inicializa Supabase y decide la primera pantalla
/// según la sesión del usuario.
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  startInRecovery = Uri.base.toString().contains('type=recovery');
  await Supabase.initialize(
    url: AppConfig.supabaseUrl,
    publishableKey: AppConfig.supabasePublishableKey,
  );
  // «Mantenerse conectado»: si la preferencia del aparato
  // quedó encendida, sus efectos (pantalla despierta y, en
  // Android, el servicio en primer plano) vuelven al abrir.
  await initKeepConnected();
  backendReady = true;
  runApp(const OneChatApp());
}

class OneChatApp extends StatelessWidget {
  const OneChatApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<ThemeMode>(
      valueListenable: appThemeMode,
      builder: (context, mode, _) => ValueListenableBuilder<String>(
        valueListenable: appLanguage,
        builder: (context, lang, _) => ValueListenableBuilder<String>(
          valueListenable: appSkin,
          builder: (context, skin, _) => MaterialApp(
            title: 'ONEchat',
            navigatorKey: onechatNavigatorKey,
            debugShowCheckedModeBanner: false,
            // Skin nostálgico activo (v1.28): manda su tema claro.
            theme: skin == 'mensajero'
                ? buildMessengerTheme()
                : buildOneChatLightTheme(),
            darkTheme: buildOneChatDarkTheme(),
            themeMode: skin == 'mensajero' ? ThemeMode.light : mode,
            home: const SessionGate(),
            // Zumbido global (v2026.12.01.1): envuelve al
            // Navigator para que la sacudida mueva TODA la
            // pantalla, también las rutas empujadas (el privado).
            builder: (context, child) => _GlobalNudgeEffect(
              child: child ?? const SizedBox.shrink(),
            ),
          ),
        ),
      ),
    );
  }
}

/// Zumbido global (v2026.12.01.1): el zumbido afecta a toda la
/// app — estés en la sala que estés, en otra pestaña o dentro
/// del privado al que llega, la pantalla completa se sacude y
/// el sonido se escucha.
///
/// Vive aquí, por encima del Navigator (builder de MaterialApp),
/// porque las conversaciones privadas son rutas empujadas sobre
/// HomePage: un transform en HomePage no movería esa pantalla.
/// Una sola suscripción a los inserts de direct_messages con
/// kind='nudge' dirigidos a mí; el efecto se dispara UNA sola
/// vez y la vista de privados ya no lo dispara por su cuenta
/// (solo pinta el zumbido en el hilo).
class _GlobalNudgeEffect extends StatefulWidget {
  const _GlobalNudgeEffect({required this.child});

  final Widget child;

  @override
  State<_GlobalNudgeEffect> createState() => _GlobalNudgeEffectState();
}

class _GlobalNudgeEffectState extends State<_GlobalNudgeEffect>
    with SingleTickerProviderStateMixin {
  final _svc = OnechatService();
  late final AnimationController _shakeCtrl;
  StreamSubscription<AuthState>? _authSub;
  RealtimeChannel? _nudgeChannel;
  // Instante en que empezó la suscripción: las filas más viejas
  // que esto (p. ej. reenviadas al reconectar) se descartan.
  DateTime? _nudgeSubSince;

  @override
  void initState() {
    super.initState();
    _shakeCtrl = AnimationController(
        vsync: this, duration: const Duration(milliseconds: 550));
    // La sesión puede aparecer después (acceso desde la
    // bienvenida) o desaparecer (cierre de sesión).
    _authSub =
        Supabase.instance.client.auth.onAuthStateChange.listen((data) {
      if (data.event == AuthChangeEvent.signedIn) {
        _maybeSubscribe();
      } else if (data.event == AuthChangeEvent.signedOut) {
        _unsubscribeNudges();
      }
    });
    _maybeSubscribe();
  }

  @override
  void dispose() {
    _authSub?.cancel();
    _unsubscribeNudges();
    _shakeCtrl.dispose();
    super.dispose();
  }

  void _maybeSubscribe() {
    if (_nudgeChannel != null || !_svc.isSignedIn) return;
    _nudgeSubSince = DateTime.now().toUtc();
    _nudgeChannel = _svc.subscribeNudgesToMe(_onNudge);
  }

  void _unsubscribeNudges() {
    final ch = _nudgeChannel;
    _nudgeChannel = null;
    _nudgeSubSince = null;
    if (ch != null) _svc.unsubscribe(ch);
  }

  /// Sacude la pantalla completa, como el zumbido de MSN
  /// (misma animación de 550 ms de la vista de privados).
  void _shake() {
    if (_shakeCtrl.isAnimating) return;
    _shakeCtrl.forward(from: 0);
  }

  void _onNudge(Map<String, dynamic> row) {
    // No es para mí (lo envié yo: mi propio envío ya tiene su
    // sacudida local en la vista de privados) o no es un
    // zumbido: se descarta.
    if (row['sender_uid'] == _svc.myUid) return;
    if (row['kind'] != 'nudge') return;
    // Fila antigua al reconectar: el reloj del equipo puede ir
    // unos segundos por delante del servidor, así que solo se
    // descartan las claramente anteriores a la suscripción.
    final since = _nudgeSubSince;
    final created = row['created_at'];
    if (since != null && created is String) {
      final at = DateTime.tryParse(created);
      if (at != null &&
          at.isBefore(since.subtract(const Duration(seconds: 5)))) {
        return;
      }
    }
    if (!mounted) return;
    _shake();
    // Logros en tiempo real (v2026.12.01.6): el primer zumbido
    // RECIBIDO desbloquea «Zumbador»; se celebra estés donde
    // estés, con el contexto del Navigator (este widget vive
    // por encima de él y su propio contexto no puede mostrar
    // diálogos).
    final navCtx = onechatNavigatorKey.currentContext;
    if (navCtx != null) {
      maybeCelebrateAchievementsNow(_svc, navCtx);
    }
    // Sonido y vibración según los interruptores del perfil,
    // leídos en el momento: siempre frescos, aunque se acaben
    // de cambiar en Perfil.
    () async {
      final p = await _svc.fetchMyProfile();
      if (p == null) return;
      if (p['sound_enabled'] != false) playSound('nudge');
      if (p['vibrate_enabled'] != false) buzz();
    }();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _shakeCtrl,
      builder: (context, child) => Transform.translate(
        offset: Offset(
            _shakeCtrl.isAnimating
                ? math.sin(_shakeCtrl.value * math.pi * 7) *
                    9 *
                    (1 - _shakeCtrl.value)
                : 0.0,
            0),
        child: child,
      ),
      child: widget.child,
    );
  }
}

/// Sin sesión → bienvenida. Con sesión y perfil → inicio.
/// Con sesión sin perfil → completar nickname.
/// Si se llegó por el enlace de recuperación → nueva contraseña.
class SessionGate extends StatefulWidget {
  const SessionGate({super.key});

  @override
  State<SessionGate> createState() => _SessionGateState();
}

class _SessionGateState extends State<SessionGate> {
  StreamSubscription<AuthState>? _sub;
  bool _recovery = startInRecovery;
  // Veredicto de la puerta (registro + Destierro), por uid.
  String? _entryUid;
  Future<Map<String, dynamic>>? _entryFuture;
  // Compuerta de versión mínima (v1.30): solo en app nativa;
  // en web queda null y la entrada es la de siempre.
  Future<VersionGateResult>? _gateFuture;
  bool _softNoticeShown = false;

  @override
  void initState() {
    super.initState();
    if (versionGateApplies) {
      _gateFuture = checkVersionGate();
    }
    if (backendReady) {
      _sub = Supabase.instance.client.auth.onAuthStateChange.listen((data) {
        if (data.event == AuthChangeEvent.passwordRecovery && mounted) {
          setState(() => _recovery = true);
        }
      });
    }
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final gateFuture = _gateFuture;
    if (gateFuture == null) return _buildSession(context);
    // App nativa: primero la compuerta de versión, antes del
    // login. Mientras responde se muestra la carga de siempre;
    // si la política no se pudo leer, checkVersionGate ya
    // devolvió «puerta abierta» (fail-open).
    return FutureBuilder<VersionGateResult>(
      future: gateFuture,
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) {
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        }
        final gate = snap.data ?? VersionGateResult.open;
        if (gate.blocked) {
          return UpdateRequiredPage(apkUrl: gate.apkUrl);
        }
        if (gate.softUpdate && !_softNoticeShown) {
          _softNoticeShown = true;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted) return;
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(t('update.softMessage')),
                duration: const Duration(seconds: 8),
                action: SnackBarAction(
                  label: t('update.softAction'),
                  onPressed: () => openExternalUrl(gate.apkUrl),
                ),
              ),
            );
          });
        }
        return _buildSession(context);
      },
    );
  }

  Widget _buildSession(BuildContext context) {
    if (!backendReady) return const WelcomePage();
    if (_recovery) {
      return UpdatePasswordPage(
        onDone: () => setState(() => _recovery = false),
      );
    }
    final svc = OnechatService();
    if (!svc.isSignedIn) return const WelcomePage();
    return FutureBuilder<Map<String, dynamic>?>(
      future: svc.fetchMyProfile(),
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) {
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        }
        final profile = snap.data;
        if (profile == null) {
          // Sin perfil. La pantalla de nickname SOLO tiene sentido
          // para un registro con correo recién confirmado cuyo
          // nickname sigue libre; todo lo demás es una sesión
          // huérfana o duplicada (invitado a mitad de entrada, una
          // segunda cuenta sin terminar, el dueño real entrando
          // por otra vía) y debe volver al acceso bueno, siempre.
          if (snap.hasError) return const NicknameSetupPage();
          final user = svc.currentUser;
          if (user == null || user.isAnonymous) {
            return const _ResetToWelcome();
          }
          final metaNick = user.userMetadata?['nickname'] as String?;
          if (metaNick == null || metaNick.isEmpty) {
            return const _ResetToWelcome();
          }
          return _NicknameCompletionGate(nickname: metaNick);
        }
        // Puerta de entrada: registra la conexión y aplica
        // el Destierro (cuenta + dispositivo + IP) antes de
        // mostrar el interior de la app.
        final uid = profile['uid'] as String;
        if (_entryUid != uid) {
          _entryUid = uid;
          _entryFuture = svc.entryCheck();
        }
        return FutureBuilder<Map<String, dynamic>>(
          future: _entryFuture,
          builder: (context, es) {
            if (es.connectionState != ConnectionState.done) {
              return const Scaffold(
                body: Center(child: CircularProgressIndicator()),
              );
            }
            final verdict = es.data ?? const {'ok': true};
            if (verdict['banned'] == true) {
              return RevokedPage(verdict: verdict);
            }
            return HomePage(profile: profile);
          },
        );
      },
    );
  }
}

/// Cierra una sesión anónima huérfana (sin perfil) y muestra la
/// pantalla de acceso. Así el login bueno es la puerta única:
/// nadie queda atrapado en «Elige tu nickname» por la sesión
/// vacía de una visita anterior (pedido de Mario, 2026-11-26).
class _ResetToWelcome extends StatefulWidget {
  const _ResetToWelcome();

  @override
  State<_ResetToWelcome> createState() => _ResetToWelcomeState();
}

class _ResetToWelcomeState extends State<_ResetToWelcome> {
  bool _done = false;

  @override
  void initState() {
    super.initState();
    () async {
      try {
        await OnechatService().signOut();
      } catch (_) {
        // Aunque la red falle, mostramos el acceso igualmente.
      }
      if (mounted) setState(() => _done = true);
    }();
  }

  @override
  Widget build(BuildContext context) {
    if (_done) return const WelcomePage();
    return const Scaffold(
      body: Center(child: CircularProgressIndicator()),
    );
  }
}

/// Decide si una sesión de correo sin perfil es un registro
/// legítimo por completar (su nickname sigue libre → pantalla de
/// nickname) o una sesión duplicada/huérfana (su nickname ya lo
/// tiene otra cuenta → volver al acceso bueno). Sin esta salida,
/// el dueño real de un nickname quedaba atrapado viendo
/// «ese nickname ya está en uso» en cada visita (Mario, 2026-11-26).
class _NicknameCompletionGate extends StatelessWidget {
  const _NicknameCompletionGate({required this.nickname});

  final String nickname;

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<String>(
      future: OnechatService().nicknameStatus(nickname),
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) {
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        }
        if (snap.hasError || snap.data == 'free') {
          return const NicknameSetupPage();
        }
        return const _ResetToWelcome();
      },
    );
  }
}
