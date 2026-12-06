import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'config.dart';
import 'device_identity.dart';
import 'visit_source.dart';
import 'strings.dart';

/// Traduce los errores de autenticación a lenguaje claro para el
/// usuario (nunca se muestra el texto técnico crudo).
String friendlyAuthError(Object e) {
  final msg = e.toString();
  if (msg.contains('over_email_send_rate_limit') ||
      msg.contains('email rate limit')) {
    return t('auth.errRateLimit');
  }
  if (msg.contains('user_already_exists') ||
      msg.contains('already registered') ||
      msg.contains('already exists')) {
    return t('auth.errAlreadyExists');
  }
  if (msg.contains('email_not_confirmed') || msg.contains('not confirmed')) {
    return t('auth.errNotConfirmed');
  }
  if (msg.contains('invalid_credentials') ||
      msg.contains('Invalid login credentials')) {
    return t('auth.errInvalidCredentials');
  }
  if (msg.contains('weak_password') || msg.contains('Password should')) {
    return t('auth.errWeakPassword');
  }
  if (msg.contains('invalid_email') || msg.contains('Unable to validate email')) {
    return t('auth.errInvalidEmail');
  }
  return t('auth.errGeneric');
}

/// Columnas legibles de un perfil: todas menos `email`. Desde la
/// auditoría de seguridad del 2026-11-25 (migración v1.20) la API
/// no concede lectura de la columna email a nadie; pedir el perfil
/// con * falla entero, así que las lecturas de perfil usan esta
/// lista explícita.
const profileColumns =
    'uid,nickname,nickname_lower,nickname_color,bio,photo_url,'
    'is_guest,global_role,language,country,gender,birth_year,'
    'theme_mode,profile_views,created_at,last_seen_at,'
    'show_in_directory,is_premium,conduct_accepted_at,'
    'dm_open,whispers_open,show_system_notices,'
    'sound_enabled,vibrate_enabled,nudges_open,skin';

/// Capa de acceso a Supabase para ONEchat (Etapa 1, MVP).
/// Toda la seguridad real la impone la base de datos con RLS;
/// esta clase solo orquesta llamadas.
class OnechatService {
  SupabaseClient get _db => Supabase.instance.client;

  User? get currentUser => _db.auth.currentUser;
  String? get myUid => currentUser?.id;
  bool get isSignedIn => currentUser != null;

  // ---------- Acceso ----------

  static final _nickRe = RegExp(r'^[A-Za-z0-9_]{3,20}$');

  static String? validateNickname(String nick) {
    if (!_nickRe.hasMatch(nick)) {
      return t('svc.nicknameRules');
    }
    return null;
  }

  Future<Map<String, dynamic>> _createProfile({
    required String uid,
    required String nickname,
    required bool isGuest,
    String? email,
  }) async {
    final row = await _db
        .from('profiles')
        .insert({
          'uid': uid,
          'nickname': nickname,
          'nickname_lower': nickname.toLowerCase(),
          'email': email,
          'is_guest': isGuest,
          'language': appLanguage.value,
          'last_seen_at': DateTime.now().toUtc().toIso8601String(),
        })
        .select(profileColumns)
        .single();
    if (!isGuest) {
      await _db.from('nickname_reservations').insert({
        'nickname_lower': nickname.toLowerCase(),
        'uid': uid,
      });
    }
    return row;
  }

  static bool _isNicknameTaken(Object e) =>
      e is PostgrestException && e.code == '23505';

  /// Crea el perfil resolviendo la trampa invitado→registrado: si
  /// una cuenta REGISTRADA (correo confirmado) intenta crear su
  /// perfil con un nick que ocupa un perfil de INVITADO (muchas
  /// veces el suyo propio, de cuando entró como invitada), el
  /// servidor reclama el nick (claim_registered_nickname, v1.33)
  /// y se reintenta la creación UNA vez. Si el nick es de otra
  /// cuenta registrada, la RPC devuelve false y se relanza el
  /// error original. Para invitados (isGuest) NO se invoca la RPC:
  /// su camino de reclamo es claim_guest_nickname (enterAsGuest).
  Future<Map<String, dynamic>> _createProfileWithClaim({
    required String uid,
    required String nickname,
    required bool isGuest,
    String? email,
  }) async {
    try {
      return await _createProfile(
          uid: uid, nickname: nickname, isGuest: isGuest, email: email);
    } catch (e) {
      if (isGuest || !_isNicknameTaken(e)) rethrow;
      final claimed = await _db.rpc('claim_registered_nickname',
          params: {'p_nickname': nickname}) as bool;
      if (!claimed) rethrow;
      try {
        return await _createProfile(
            uid: uid, nickname: nickname, isGuest: isGuest, email: email);
      } catch (_) {
        throw e; // el reintento falló: manda el error original
      }
    }
  }

  /// Entrada como invitado: sesión anónima + perfil con nickname único.
  /// Si el nickname lo dejó un invitado inactivo (>15 min), se reclama.
  Future<Map<String, dynamic>> enterAsGuest(String nickname) async {
    final res = await _db.auth.signInAnonymously();
    final user = res.user;
    if (user == null) throw Exception(t('svc.couldNotCreateGuest'));
    try {
      return await _createProfile(uid: user.id, nickname: nickname, isGuest: true);
    } catch (e) {
      if (_isNicknameTaken(e)) {
        final claimed = await _db.rpc('claim_guest_nickname',
            params: {'p_nickname': nickname}) as bool;
        if (claimed) {
          return await _createProfile(
              uid: user.id, nickname: nickname, isGuest: true);
        }
        await _db.auth.signOut();
        throw Exception(t('auth.nicknameTaken'));
      }
      await _db.auth.signOut();
      rethrow;
    }
  }

  /// Registro con correo (con confirmación activa): el nickname viaja
  /// en los datos de la cuenta y se reserva al primer inicio de sesión,
  /// DESPUÉS de confirmar el correo. Una cuenta con el correo mal
  /// escrito nunca llega a reservar nada: el nickname no se quema.
  /// Devuelve null si falta confirmar el correo.
  Future<Map<String, dynamic>?> signUp({
    required String email,
    required String password,
    required String nickname,
  }) async {
    final res = await _db.auth.signUp(
      email: email,
      password: password,
      data: {'nickname': nickname},
    );
    final user = res.user;
    if (user == null) throw Exception(t('svc.couldNotCreateAccount'));
    if (res.session == null) return null; // falta confirmar el correo
    try {
      return await _createProfileWithClaim(
          uid: user.id, nickname: nickname, isGuest: false, email: email);
    } catch (e) {
      if (_isNicknameTaken(e)) {
        throw Exception(t('svc.nicknameInUse'));
      }
      rethrow;
    }
  }

  /// Borra el historial de conversaciones privadas del usuario
  /// (v1.26). Se invoca al cerrar sesión y TAMBIÉN al entrar:
  /// así, aunque la sesión anterior se haya cerrado con una
  /// versión antigua de la app (sin el borrado), la lista de
  /// Privados amanece vacía al volver a entrar.
  Future<void> _clearPrivateHistory() async {
    try {
      await _db.rpc('clear_my_private_history');
    } catch (_) {}
  }

  /// Inicio de sesión. Devuelve el perfil o null si aún no tiene nickname.
  Future<Map<String, dynamic>?> signIn({
    required String email,
    required String password,
  }) async {
    await _db.auth.signInWithPassword(email: email, password: password);
    await _clearPrivateHistory();
    return fetchMyProfile();
  }

  /// Reenvía el correo de confirmación de registro.
  Future<void> resendConfirmation(String email) =>
      _db.auth.resend(type: OtpType.signup, email: email);

  /// Envía el correo para restablecer la contraseña.
  Future<void> recoverPassword(String email) => _db.auth.resetPasswordForEmail(
        email,
        redirectTo: 'https://onechat-support.github.io/onechat/',
      );

  /// Fija la contraseña nueva (con la sesión que abre el enlace de
  /// recuperación). La contraseña se envía EXACTAMENTE como se escribe,
  /// igual que en el registro: sin recortes.
  Future<void> updatePassword(String newPassword) =>
      _db.auth.updateUser(UserAttributes(password: newPassword));

  /// Estado de un nickname para el acceso unificado:
  /// 'registered' | 'guest' | 'free'. No expone ningún correo.
  Future<String> nicknameStatus(String nickname) async {
    final r =
        await _db.rpc('nickname_status', params: {'p_nickname': nickname});
    return r as String;
  }

  /// Acceso con nickname + contraseña (el correo vive solo en el
  /// registro): una función del servidor resuelve el correo sin
  /// exponerlo y devuelve la sesión.
  Future<Map<String, dynamic>?> loginWithNickname(
      String nickname, String password) async {
    try {
      final res = await _db.functions.invoke(
        'login-with-nickname',
        body: {'nickname': nickname, 'password': password},
      );
      final data = res.data;
      if (data is Map && data['session'] is Map) {
        await _db.auth.recoverSession(
            jsonEncode(Map<String, dynamic>.from(data['session'] as Map)));
        await _clearPrivateHistory();
        return await fetchMyProfile();
      }
      throw Exception(t('auth.errNicknameOrPassword'));
    } on FunctionException {
      throw Exception(t('auth.errNicknameOrPassword'));
    }
  }

  Future<Map<String, dynamic>?> fetchMyProfile() async {
    final uid = myUid;
    if (uid == null) return null;
    final rows = await _db
        .from('profiles')
        .select(profileColumns)
        .eq('uid', uid)
        .limit(1);
    if (rows.isEmpty) return null;
    return rows.first;
  }

  Future<Map<String, dynamic>> completeProfile(String nickname) async {
    final user = currentUser;
    // Si la sesión se cayó antes de guardar el nickname, se avisa
    // con un mensaje amable en vez de un error técnico (2026-12-01).
    if (user == null) throw Exception(t('auth.sessionExpired'));
    return _createProfileWithClaim(
      uid: user.id,
      nickname: nickname,
      isGuest: user.isAnonymous,
      email: user.email,
    );
  }

  /// Elimina la cuenta del usuario actual (requisito de Google
  /// Play: borrado desde la app; también existe desde la web).
  /// El servidor verifica la contraseña en las cuentas
  /// registradas y borra todo: perfil, mensajes, fotos de la
  /// Galería y el usuario de acceso. Los invitados se borran
  /// solo con su sesión.
  Future<void> deleteMyAccount({String? password}) async {
    try {
      final res = await _db.functions.invoke(
        'delete-account',
        body: {if (password != null) 'password': password},
      );
      final data = res.data;
      if (data is Map && data['error'] != null) {
        throw Exception(data['error'].toString());
      }
    } on FunctionException catch (e) {
      final details = e.details;
      if (details is Map && details['error'] != null) {
        throw Exception(details['error'].toString());
      }
      rethrow;
    }
  }

  /// Al salir, el invitado libera su nickname borrando su perfil;
  /// las cuentas registradas conservan el suyo (está reservado).
  Future<void> signOut() async {
    final uid = myUid;
    if (uid != null) {
      // Limpieza (Mario, 2026-11-26): al cerrar la sesión, las
      // notificaciones del usuario se borran. Si en cambio
      // elimina la cuenta, caen en cascada desde el perfil.
      try {
        await _db.from('notifications').delete().eq('uid', uid);
      } catch (_) {}
      // Privacidad (Mario, 2026-11-27): al cerrar la sesión se
      // borra también el historial de conversaciones privadas
      // (la conversación completa, con sus mensajes). El récord
      // de juegos vs vive en game_records y se conserva.
      await _clearPrivateHistory();
      final profile = await fetchMyProfile();
      if (profile != null && profile['is_guest'] == true) {
        await _db.from('profiles').delete().eq('uid', uid);
      }
    }
    await _db.auth.signOut();
  }

  Future<void> touchLastSeen() async {
    final uid = myUid;
    if (uid == null) return;
    await _db.from('profiles').update(
        {'last_seen_at': DateTime.now().toUtc().toIso8601String()}).eq('uid', uid);
  }

  /// Puerta de entrada (v1.14 + S1): la función del servidor
  /// registra la conexión (IP observada por el servidor,
  /// dispositivo declarado por la app) y verifica el
  /// Destierro. Devuelve el veredicto: {'ok': true} o
  /// {'banned': true, 'permanent': bool, 'expires_at': ...}.
  /// Si la red falla, se deja pasar (fail-open): el control
  /// se repite en cada apertura de la app.
  Future<Map<String, dynamic>> entryCheck() async {
    try {
      final id = await getDeviceIdentity();
      final vs = captureVisitSource();
      final res = await _db.functions.invoke('log-visit', body: {
        'device_id': id.deviceId,
        'fingerprint': id.fingerprint,
        'referrer': vs.referrer,
        'landing': vs.landing,
        'client_hint': vs.landing.isNotEmpty ? 'web' : 'app',
      });
      final data = res.data;
      if (data is Map) return Map<String, dynamic>.from(data);
    } catch (_) {}
    return {'ok': true};
  }

  /// Política de versiones de la app nativa (v1.30): el RPC
  /// público app_version_policy() devuelve {'min_code': int,
  /// 'latest_code': int, 'apk_url': String}. La compuerta del
  /// arranque (version_gate.dart) la usa para exigir la
  /// actualización de la APK antes del login. Fail-open: ante
  /// cualquier error o tardanza devuelve null y la app deja
  /// entrar — un fallo de red jamás deja fuera a un usuario.
  Future<Map<String, dynamic>?> appVersionPolicy() async {
    try {
      final r = await _db
          .rpc('app_version_policy')
          .timeout(const Duration(seconds: 6));
      if (r is Map) return Map<String, dynamic>.from(r);
    } catch (_) {}
    return null;
  }

  /// Mi rol global ('user' | 'staff' | 'owner').
  Future<String> myGlobalRole() async {
    final uid = myUid;
    if (uid == null) return 'user';
    try {
      final row = await _db
          .from('profiles')
          .select('global_role')
          .eq('uid', uid)
          .maybeSingle();
      return (row?['global_role'] as String?) ?? 'user';
    } catch (_) {
      return 'user';
    }
  }

  /// Panel de control global (v1.29): agregados de la
  /// plataforma para Staff y dueño. Devuelve
  /// {'error': 'forbidden'} si el usuario no tiene permiso.
  Future<Map<String, dynamic>> dashboardGlobal() async {
    final r = await _db.rpc('dashboard_global');
    return Map<String, dynamic>.from(r as Map);
  }

  /// Panel de control (v1.29): salas que el usuario puede
  /// administrar en panel (Staff: todas; dueño de sala: las
  /// suyas; moderador: solo donde modera) y si es Staff global.
  Future<Map<String, dynamic>> dashboardMyRooms() async {
    final r = await _db.rpc('dashboard_my_rooms');
    return Map<String, dynamic>.from(r as Map);
  }

  /// Panel de una sala (v1.29): historial de moderación,
  /// sancionados actuales y equipo de moderación con su
  /// actividad y ranking. El servidor verifica el permiso.
  Future<Map<String, dynamic>> dashboardRoom(String roomId) async {
    final r = await _db.rpc('dashboard_room', params: {'p_room': roomId});
    return Map<String, dynamic>.from(r as Map);
  }

  /// Panel de folios de Nova (v1.47): SOLO dueño y Staff
  /// global (el servidor lo verifica en cada RPC). Lista de
  /// solicitudes que Nova registra, con su estado.
  Future<Map<String, dynamic>> staffRequests({String? status}) async {
    final r = await _db.rpc('staff_list_requests',
        params: {'p_status': status});
    return Map<String, dynamic>.from(r as Map);
  }

  /// Resuelve un folio: 'done' | 'rejected' | 'pending'
  /// (reabrir). El servidor firma con el nick de quien resuelve
  /// y guarda el MOTIVO (v1.48), que Nova cuenta al usuario.
  Future<Map<String, dynamic>> staffSetRequestStatus(
      int id, String status, {String? note}) async {
    final r = await _db.rpc('staff_set_request_status', params: {
      'p_id': id,
      'p_status': status,
      'p_note': note,
    });
    return Map<String, dynamic>.from(r as Map);
  }

  /// Brechas de conocimiento de Nova (v1.47, solo lectura).
  Future<Map<String, dynamic>> staffGaps() async {
    final r = await _db.rpc('staff_list_gaps');
    return Map<String, dynamic>.from(r as Map);
  }

  /// Estado de servicios (v1.32): última comprobación de cada
  /// servicio primordial (registro por correo, Auth, sitio web,
  /// bot UNO, Centinel, filtro anti-enlaces, trabajos pg_cron)
  /// para el panel del Dashboard global. Devuelve
  /// {'error': 'forbidden'} si el usuario no es Staff/dueño.
  Future<Map<String, dynamic>> dashboardServices() async {
    final r = await _db.rpc('dashboard_services');
    return Map<String, dynamic>.from(r as Map);
  }

  /// Aplicar el Destierro (S1): bloquea cuenta + dispositivo
  /// + IP del objetivo en una sola llamada del servidor.
  /// [hours] null = permanente (solo el dueño). Devuelve el
  /// número de capas bloqueadas; lanza si no hay permiso.
  Future<int> applyPlatformBan(
      String targetUid, int? hours, String reason) async {
    final r = await _db.rpc('apply_platform_ban', params: {
      'p_target': targetUid,
      'p_hours': hours,
      'p_reason': reason,
    });
    return (r as num).toInt();
  }

  /// Levantar una fila del Destierro. True si se levantó.
  Future<bool> liftPlatformBan(int banId) async {
    final r = await _db.rpc('lift_platform_ban', params: {'p_ban_id': banId});
    return r == true;
  }

  /// Destierros vigentes de un usuario (solo Staff/dueño:
  /// la RLS devuelve vacío a los demás).
  Future<List<Map<String, dynamic>>> activeBansFor(String uid) async {
    try {
      final rows = await _db
          .from('platform_bans')
          .select(
              'id, kind, reason, expires_at, created_at, applied_by_nickname')
          .eq('target_uid', uid)
          .isFilter('lifted_at', null)
          .order('created_at', ascending: false);
      final now = DateTime.now().toUtc();
      return rows
          .map((e) => Map<String, dynamic>.from(e as Map))
          .where((b) {
            final exp = b['expires_at'] as String?;
            if (exp == null) return true;
            final t = DateTime.tryParse(exp);
            return t != null && t.isAfter(now);
          })
          .toList();
    } catch (_) {
      return [];
    }
  }

  /// Última conexión registrada de un usuario. La RLS de
  /// connection_log solo deja leer al Staff global y al
  /// dueño: para cualquier otro, esto devuelve null.
  Future<Map<String, dynamic>?> lastConnection(String uid) async {
    try {
      final rows = await _db
          .from('connection_log')
          .select('ip, created_at')
          .eq('uid', uid)
          .order('created_at', ascending: false)
          .limit(1);
      if (rows.isEmpty) return null;
      return Map<String, dynamic>.from(rows.first as Map);
    } catch (_) {
      return null;
    }
  }

  // ---------- Salas y chat ----------

  static const _categoryRank = {
    'general': -1,
    'plataforma': 0,
    'latino': 1,
    'norteamerica': 2,
    'europa': 3,
    'tematicos': 4,
  };

  /// Salas públicas ordenadas por sección (Plataforma, Latino,
  /// Norteamérica, Europa, Temáticos) y su orden dentro de ella.
  /// Clave de orden alfabético en español: minúsculas y sin
  /// acentos, para que «México» ordene como «Mexico».
  static String _alphaKey(String s) => s
      .toLowerCase()
      .replaceAll(RegExp('[áàä]'), 'a')
      .replaceAll(RegExp('[éèë]'), 'e')
      .replaceAll(RegExp('[íìï]'), 'i')
      .replaceAll(RegExp('[óòö]'), 'o')
      .replaceAll(RegExp('[úùü]'), 'u')
      .replaceAll('ñ', 'n');

  Future<List<Map<String, dynamic>>> fetchRooms() async {
    final rows = await _db.from('rooms').select().eq('is_public', true);
    final list = List<Map<String, dynamic>>.from(rows);
    list.sort((a, b) {
      final ra = _categoryRank[a['category']] ?? 9;
      final rb = _categoryRank[b['category']] ?? 9;
      if (ra != rb) return ra.compareTo(rb);
      // Las salas de país se ordenan alfabéticamente por país
      // (pedido de Mario, 2026-11-26); el resto, por su orden.
      final ca = a['country'] as String?;
      final cb = b['country'] as String?;
      if (ca != null && cb != null) {
        return _alphaKey(ca).compareTo(_alphaKey(cb));
      }
      return ((a['sort'] as num?) ?? 0).compareTo((b['sort'] as num?) ?? 0);
    });
    return list;
  }

  Future<void> joinRoom(String roomId) async {
    // Idempotente: si ya eres miembro, no hace nada (sin UPDATE).
    await _db.from('room_members').upsert(
      {'room_id': roomId, 'uid': myUid},
      onConflict: 'room_id,uid',
      ignoreDuplicates: true,
    );
  }

  /// Historial con el perfil del autor incluido en UNA sola consulta
  /// (antes eran dos viajes: mensajes y luego perfiles).
  /// Devuelve (mensajes, perfilesPorUid).
  Future<(List<Map<String, dynamic>>, Map<String, Map<String, dynamic>>)>
      fetchMessagesWithProfiles(String roomId, {int limit = 60}) async {
    final rows = await _db
        .from('room_messages')
        .select(
            '*, sender:profiles!room_messages_sender_uid_fkey(nickname, nickname_color)')
        .eq('room_id', roomId)
        .order('created_at', ascending: false)
        .limit(limit);
    final messages = <Map<String, dynamic>>[];
    final profiles = <String, Map<String, dynamic>>{};
    for (final raw in rows.reversed) {
      final row = Map<String, dynamic>.from(raw);
      final sender = row.remove('sender');
      final uid = row['sender_uid'] as String?;
      if (uid != null && sender is Map) {
        profiles[uid] = {'uid': uid, ...Map<String, dynamic>.from(sender)};
      }
      messages.add(row);
    }
    return (messages, profiles);
  }

  RealtimeChannel subscribeMessages(
      String roomId, void Function(Map<String, dynamic> row) onInsert) {
    final channel = _db.channel('room-messages-$roomId');
    channel
        .onPostgresChanges(
          event: PostgresChangeEvent.insert,
          schema: 'public',
          table: 'room_messages',
          filter: PostgresChangeFilter(
            type: PostgresChangeFilterType.eq,
            column: 'room_id',
            value: roomId,
          ),
          callback: (payload) => onInsert(payload.newRecord),
        )
        .subscribe();
    return channel;
  }

  Future<void> unsubscribe(RealtimeChannel channel) =>
      _db.removeChannel(channel);

  /// Mi propio nickname (para firmar los avisos que genero).
  Future<String?> myNickname() async {
    final p = await profileByUid(myUid!);
    return p?['nickname'] as String?;
  }

  Future<String?> roomNameById(String roomId) async {
    final rows =
        await _db.from('rooms').select('name').eq('id', roomId).limit(1);
    return rows.isEmpty ? null : rows.first['name'] as String?;
  }

  Future<Map<String, dynamic>?> fetchRoomById(String roomId) async {
    final rows = await _db.from('rooms').select().eq('id', roomId).limit(1);
    return rows.isEmpty ? null : rows.first;
  }

  /// Mis notificaciones en vivo (para los contadores de la barra
  /// principal: que avise sin tener que entrar a la pestaña).
  RealtimeChannel subscribeNotifications(
      void Function(Map<String, dynamic> row) onInsert) {
    final channel = _db.channel('notif-$myUid');
    channel
        .onPostgresChanges(
          event: PostgresChangeEvent.insert,
          schema: 'public',
          table: 'notifications',
          filter: PostgresChangeFilter(
            type: PostgresChangeFilterType.eq,
            column: 'uid',
            value: myUid,
          ),
          callback: (payload) => onInsert(payload.newRecord),
        )
        .subscribe();
    return channel;
  }

  /// Avisos en vivo de privados nuevos (la RLS limita la suscripción
  /// a las conversaciones donde participo).
  RealtimeChannel subscribeInbox(void Function(Map<String, dynamic> row) onInsert) {
    final channel = _db.channel('dm-inbox-$myUid');
    channel
        .onPostgresChanges(
          event: PostgresChangeEvent.insert,
          schema: 'public',
          table: 'direct_messages',
          callback: (payload) => onInsert(payload.newRecord),
        )
        .subscribe();
    return channel;
  }

  /// Zumbidos entrantes a nivel de app (v2026.12.01.1): inserts
  /// de direct_messages con kind='nudge' en conversaciones
  /// donde participo (la RLS limita la suscripción a esas).
  /// El efecto (sacudida de toda la pantalla + sonido +
  /// vibración) vive en la raíz de la app; la vista de privados
  /// ya no lo dispara por su cuenta.
  RealtimeChannel subscribeNudgesToMe(
      void Function(Map<String, dynamic> row) onInsert) {
    final channel = _db.channel('dm-nudges-$myUid');
    channel
        .onPostgresChanges(
          event: PostgresChangeEvent.insert,
          schema: 'public',
          table: 'direct_messages',
          filter: PostgresChangeFilter(
            type: PostgresChangeFilterType.eq,
            column: 'kind',
            value: 'nudge',
          ),
          callback: (payload) => onInsert(payload.newRecord),
        )
        .subscribe();
    return channel;
  }

  Future<Map<String, dynamic>?> profileByUid(String uid) async {
    final rows = await _db
        .from('profiles')
        .select(profileColumns)
        .eq('uid', uid)
        .limit(1);
    return rows.isEmpty ? null : rows.first;
  }

  Future<List<Map<String, dynamic>>> profilesByUids(List<String> uids) async {
    if (uids.isEmpty) return [];
    final rows =
        await _db.from('profiles').select(profileColumns).inFilter('uid', uids);
    return List<Map<String, dynamic>>.from(rows);
  }

  /// Envía un mensaje; detecta @menciones y avisa en la Sala Status
  /// de cada mencionado (sin avisar a bloqueados ni a uno mismo).
  /// Devuelve la fila insertada (para el eco optimista en pantalla).
  Future<Map<String, dynamic>> sendMessage({
    required String roomId,
    required String body,
    required Set<String> blockedUids,
    required String senderNickname,
  }) async {
    final mentionedLowers = RegExp(r'@([A-Za-z0-9_]{3,20})')
        .allMatches(body)
        .map((m) => m.group(1)!.toLowerCase())
        .toSet();
    var mentionUids = <String>[];
    if (mentionedLowers.isNotEmpty) {
      final rows = await _db
          .from('profiles')
          .select('uid')
          .inFilter('nickname_lower', mentionedLowers.toList());
      mentionUids = rows
          .map((r) => r['uid'] as String)
          .where((u) => u != myUid && !blockedUids.contains(u))
          .toList();
    }
    final inserted = await _db
        .from('room_messages')
        .insert({
          'room_id': roomId,
          'sender_uid': myUid,
          'sender_nickname': senderNickname,
          'body': body,
          'mentions': mentionUids,
        })
        .select()
        .single();
    // Avisos de mención EN SEGUNDO PLANO: el envío termina en
    // cuanto el mensaje queda guardado. Antes se esperaban dos
    // consultas extra (mi nick y el nombre de la sala) y un
    // insert por mencionado ANTES de devolver, y el botón de
    // enviar quedaba congelado 1-2 s tras cada mensaje
    // (reportado por Mario en la sala USA, 2026-11-30).
    if (mentionUids.isNotEmpty) {
      unawaited(_notifyMentions(
        roomId: roomId,
        messageId: inserted['id'] as int,
        mentionUids: mentionUids,
        fromNickname: senderNickname,
      ));
    }
    return inserted;
  }

  /// Inserta las notificaciones de mención sin bloquear el
  /// envío. Si algo falla aquí, el mensaje ya está publicado.
  Future<void> _notifyMentions({
    required String roomId,
    required int messageId,
    required List<String> mentionUids,
    required String fromNickname,
  }) async {
    try {
      final roomName = await roomNameById(roomId);
      for (final uid in mentionUids) {
        await _db.from('notifications').insert({
          'uid': uid,
          'kind': 'mention',
          'payload': {
            'room_id': roomId,
            'message_id': messageId,
            'from_uid': myUid,
            'from_nickname': fromNickname,
            'room_name': roomName,
          },
        });
      }
    } catch (_) {
      // Los avisos son un extra: nunca deben tumbar el envío.
    }
  }

  // ---------- Presencia ----------

  RealtimeChannel joinPresence({
    required String roomId,
    required Map<String, dynamic> me,
    required void Function(List<Map<String, dynamic>> occupants) onSync,
  }) {
    final channel = _db.channel(
      'room-presence-$roomId',
      opts: RealtimeChannelConfig(key: myUid!),
    );
    channel
        .onPresenceSync((payload) {
          // Una persona, un ocupante: si el mismo usuario está
          // conectado dos veces (salió a la web y volvió, o dos
          // pestañas), Presence guarda una presencia por
          // conexión y el contador lo contaba repetido
          // (reportado por Mario, 2026-11-26). Se deduplica
          // por uid.
          final seen = <String>{};
          final occupants = <Map<String, dynamic>>[];
          for (final state in channel.presenceState()) {
            for (final presence in state.presences) {
              final data = presence.payload;
              final uid = data['uid'] as String?;
              if (uid == null || seen.add(uid)) occupants.add(data);
            }
          }
          onSync(occupants);
        })
        .subscribe((status, error) async {
          if (status == RealtimeSubscribeStatus.subscribed) {
            await channel.track(me);
          }
        });
    return channel;
  }

  /// Presencia de un privado 1:1: canal propio por conversación
  /// (`dm-presence-<id>`), espejo de joinPresence. Sirve para el
  /// encabezado «En línea / Desconectado» y para los avisos
  /// locales de conexión/desconexión del otro (desconexión
  /// visible). onSync recibe los ocupantes deduplicados por uid.
  RealtimeChannel joinDmPresence({
    required String conversationId,
    required Map<String, dynamic> me,
    required void Function(List<Map<String, dynamic>> occupants) onSync,
  }) {
    final channel = _db.channel(
      'dm-presence-$conversationId',
      opts: RealtimeChannelConfig(key: myUid!),
    );
    channel
        .onPresenceSync((payload) {
          final seen = <String>{};
          final occupants = <Map<String, dynamic>>[];
          for (final state in channel.presenceState()) {
            for (final presence in state.presences) {
              final data = presence.payload;
              final uid = data['uid'] as String?;
              if (uid == null || seen.add(uid)) occupants.add(data);
            }
          }
          onSync(occupants);
        })
        .subscribe((status, error) async {
          if (status == RealtimeSubscribeStatus.subscribed) {
            await channel.track(me);
          }
        });
    return channel;
  }

  // ---------- Status (notificaciones) ----------

  Future<List<Map<String, dynamic>>> fetchNotifications({int limit = 50}) async {
    final rows = await _db
        .from('notifications')
        .select()
        .eq('uid', myUid!)
        .order('created_at', ascending: false)
        .limit(limit);
    return List<Map<String, dynamic>>.from(rows);
  }

  Future<int> unreadCount() async {
    final rows = await _db
        .from('notifications')
        .select('id')
        .eq('uid', myUid!)
        .isFilter('read_at', null);
    return rows.length;
  }

  Future<void> markAllRead() async {
    await _db
        .from('notifications')
        .update({'read_at': DateTime.now().toUtc().toIso8601String()})
        .eq('uid', myUid!)
        .isFilter('read_at', null);
  }

  // ---------- Susurros (Etapa 2) ----------
  // Privados DENTRO de la sala: la base solo los entrega al emisor y
  // al destinatario (RLS), nadie más puede leerlos ni por accidente.

  /// Susurros de esta sala en los que participo (como emisor o
  /// destinatario), con los perfiles de ambos incluidos.
  Future<List<Map<String, dynamic>>> fetchWhispers(String roomId,
      {int limit = 100}) async {
    final rows = await _db
        .from('whispers')
        .select(
            '*, sender:profiles!whispers_sender_uid_fkey(nickname, nickname_color), target:profiles!whispers_target_uid_fkey(nickname, nickname_color)')
        .eq('room_id', roomId)
        .order('created_at', ascending: false)
        .limit(limit);
    return List<Map<String, dynamic>>.from(rows.reversed);
  }

  Future<Map<String, dynamic>> sendWhisper({
    required String roomId,
    required String targetUid,
    required String body,
  }) async {
    final inserted = await _db
        .from('whispers')
        .insert({
          'room_id': roomId,
          'sender_uid': myUid,
          'target_uid': targetUid,
          'body': body,
        })
        .select()
        .single();
    // El aviso va en segundo plano: antes el envío esperaba
    // dos consultas extra (nick y nombre de sala) y el botón
    // quedaba congelado tras cada susurro, igual que en los
    // mensajes de sala (arreglo del 2026-11-30).
    unawaited(_notifyWhisper(roomId: roomId, targetUid: targetUid));
    return inserted;
  }

  /// Inserta la notificación de susurro sin bloquear el envío.
  Future<void> _notifyWhisper({
    required String roomId,
    required String targetUid,
  }) async {
    try {
      await _db.from('notifications').insert({
        'uid': targetUid,
        'kind': 'whisper',
        'payload': {
          'room_id': roomId,
          'from_uid': myUid,
          'from_nickname': await myNickname(),
          'room_name': await roomNameById(roomId),
        },
      });
    } catch (_) {
      // El aviso es un extra: el susurro ya está publicado.
    }
  }

  RealtimeChannel subscribeWhispers(
      String roomId, void Function(Map<String, dynamic> row) onInsert) {
    final channel = _db.channel('room-whispers-$roomId');
    channel
        .onPostgresChanges(
          event: PostgresChangeEvent.insert,
          schema: 'public',
          table: 'whispers',
          filter: PostgresChangeFilter(
            type: PostgresChangeFilterType.eq,
            column: 'room_id',
            value: roomId,
          ),
          callback: (payload) => onInsert(payload.newRecord),
        )
        .subscribe();
    return channel;
  }

  // ---------- Mensajes privados 1:1 (Etapa 2) ----------

  /// La conversación con otra persona (se crea si no existe).
  /// La pareja se guarda siempre en orden (user_a < user_b).
  Future<Map<String, dynamic>> getOrCreateConversation(
      String otherUid) async {
    final me = myUid!;
    final a = me.compareTo(otherUid) < 0 ? me : otherUid;
    final b = me.compareTo(otherUid) < 0 ? otherUid : me;
    final existing = await _db
        .from('conversations')
        .select()
        .eq('user_a', a)
        .eq('user_b', b)
        // v1.38: la pareja solo casa con el 1:1. Si ese privado
        // se convirtió en grupo, un privado nuevo entre los dos
        // crea OTRA conversación kind='dm'.
        .eq('kind', 'dm')
        .limit(1);
    if (existing.isNotEmpty) return existing.first;
    return await _db
        .from('conversations')
        .insert({'user_a': a, 'user_b': b})
        .select()
        .single();
  }

  /// Mis conversaciones con: el perfil del otro, el último mensaje y
  /// cuántos privados suyos tengo sin leer. Desde v1.38 la lista
  /// también trae mis GRUPOS (kind='group'): la RLS ya limita la
  /// consulta a las conversaciones donde participo (pareja o
  /// miembro), así que no hace falta filtrar por la pareja. Cada
  /// grupo viene con 'members' (perfiles de sus miembros) y
  /// 'member_count'; cada 1:1, con 'other' como siempre.
  Future<List<Map<String, dynamic>>> fetchConversations() async {
    final me = myUid!;
    final convs = await _db
        .from('conversations')
        .select()
        .order('created_at', ascending: false);
    final result = <Map<String, dynamic>>[];
    if (convs.isEmpty) return result;
    final convIds = <String>[];
    final groupIds = <String>[];
    final wantedUids = <String>{};
    for (final c in convs) {
      convIds.add(c['id'] as String);
      if (c['kind'] == 'group') {
        groupIds.add(c['id'] as String);
      } else {
        wantedUids
            .add((c['user_a'] == me ? c['user_b'] : c['user_a']) as String);
      }
    }
    // Miembros de mis grupos (la RLS solo deja ver los grupos
    // donde participo).
    final membersByConv = <String, List<Map<String, dynamic>>>{};
    if (groupIds.isNotEmpty) {
      final mrows = await _db
          .from('conversation_members')
          .select()
          .inFilter('conversation_id', groupIds)
          .order('joined_at', ascending: true);
      for (final m in mrows) {
        membersByConv
            .putIfAbsent(m['conversation_id'] as String, () => [])
            .add(m);
        wantedUids.add(m['uid'] as String);
      }
    }
    // Últimos mensajes de todas mis conversaciones en una consulta.
    final recent = await _db
        .from('direct_messages')
        .select()
        .inFilter('conversation_id', convIds)
        .order('created_at', ascending: false)
        .limit(300);
    final lastByConv = <String, Map<String, dynamic>>{};
    final unreadByConv = <String, int>{};
    for (final m in recent) {
      final cid = m['conversation_id'] as String;
      lastByConv.putIfAbsent(cid, () => m);
      if (m['sender_uid'] != me && m['read_at'] == null) {
        unreadByConv[cid] = (unreadByConv[cid] ?? 0) + 1;
      }
      final last = lastByConv[cid];
      if (last != null) wantedUids.add(last['sender_uid'] as String);
    }
    final profiles = await profilesByUids(wantedUids.toList());
    final profileById = {for (final p in profiles) p['uid'] as String: p};
    for (final c in convs) {
      final cid = c['id'] as String;
      if (c['kind'] == 'group') {
        final members = <Map<String, dynamic>>[];
        for (final m in membersByConv[cid] ?? const []) {
          final p = profileById[m['uid']];
          if (p != null) {
            members.add({...p, 'joined_at': m['joined_at']});
          }
        }
        result.add({
          ...c,
          'members': members,
          'member_count': members.length,
          'last': lastByConv[cid],
          'last_sender': lastByConv[cid] == null
              ? null
              : profileById[lastByConv[cid]!['sender_uid']],
          'unread': unreadByConv[cid] ?? 0,
        });
      } else {
        final other = c['user_a'] == me ? c['user_b'] : c['user_a'];
        result.add({
          ...c,
          'other': profileById[other],
          'last': lastByConv[cid],
          'unread': unreadByConv[cid] ?? 0,
        });
      }
    }
    // Primero las conversaciones con actividad más reciente.
    result.sort((x, y) {
      final tx = (x['last']?['created_at'] ?? x['created_at']) as String;
      final ty = (y['last']?['created_at'] ?? y['created_at']) as String;
      return ty.compareTo(tx);
    });
    return result;
  }

  /// Total de privados sin leer (para el distintivo de la pestaña).
  Future<int> dmUnreadCount() async {
    final me = myUid!;
    final convs = await _db.from('conversations').select('id');
    if (convs.isEmpty) return 0;
    final ids = convs.map((c) => c['id'] as String).toList();
    final rows = await _db
        .from('direct_messages')
        .select('id')
        .inFilter('conversation_id', ids)
        .neq('sender_uid', me)
        .isFilter('read_at', null);
    return rows.length;
  }

  Future<List<Map<String, dynamic>>> fetchDirectMessages(
      String conversationId,
      {int limit = 100}) async {
    final rows = await _db
        .from('direct_messages')
        .select()
        .eq('conversation_id', conversationId)
        .order('created_at', ascending: false)
        .limit(limit);
    return List<Map<String, dynamic>>.from(rows.reversed);
  }

  Future<Map<String, dynamic>> sendDirectMessage({
    required String conversationId,
    required String otherUid,
    required String body,
  }) async {
    final inserted = await _db
        .from('direct_messages')
        .insert({
          'conversation_id': conversationId,
          'sender_uid': myUid,
          'body': body,
        })
        .select()
        .single();
    await _db.from('notifications').insert({
      'uid': otherUid,
      'kind': 'dm',
      'payload': {
        'conversation_id': conversationId,
        'from_uid': myUid,
        'from_nickname': await myNickname(),
      },
    });
    return inserted;
  }

  /// Zumbido estilo MSN (v1.27): una fila kind='nudge' sin
  /// cuerpo. Viaja por el mismo tiempo real que los mensajes y
  /// avisa al otro con la notificación habitual de privado.
  Future<void> sendNudge({
    required String conversationId,
    required String otherUid,
  }) async {
    await _db.from('direct_messages').insert({
      'conversation_id': conversationId,
      'sender_uid': myUid,
      'kind': 'nudge',
    });
    await _db.from('notifications').insert({
      'uid': otherUid,
      'kind': 'dm',
      'payload': {
        'conversation_id': conversationId,
        'from_uid': myUid,
        'from_nickname': await myNickname(),
        'nudge': true,
      },
    });
  }

  // ---------- Privados grupales (v1.38) ----------

  /// Convierte este 1:1 en grupo (en el lugar, con su historial).
  /// Idempotente si ya era grupo.
  Future<void> convertToGroup(String conversationId) async {
    await _db.rpc('convert_to_group',
        params: {'p_conversation': conversationId});
  }

  /// Invita a una persona al grupo. El servidor valida membresía,
  /// tope de 12 y privados cerrados (lanza 'dm_closed',
  /// 'group_full', 'already_member', 'already_invited'…).
  Future<void> inviteToGroup(
      String conversationId, String inviteeUid) async {
    await _db.rpc('invite_to_group', params: {
      'p_conversation': conversationId,
      'p_invitee': inviteeUid,
    });
  }

  /// Mis invitaciones de grupo pendientes, con el rótulo del
  /// grupo y quién invita (RPC: aún no puedo leer el grupo).
  Future<List<Map<String, dynamic>>> fetchMyGroupInvites() async {
    final rows = await _db.rpc('group_my_invites');
    return List<Map<String, dynamic>>.from(rows as List);
  }

  /// Acepta o rechaza una invitación. Devuelve la conversación.
  Future<String> respondGroupInvite(String inviteId, bool accept) async {
    final r = await _db.rpc('respond_group_invite', params: {
      'p_invite': inviteId,
      'p_accept': accept,
    });
    return r as String;
  }

  /// Salgo del grupo (el grupo continúa sin mí).
  Future<void> leaveGroup(String conversationId) async {
    await _db.rpc('leave_group',
        params: {'p_conversation': conversationId});
  }

  /// Retiro a un miembro (solo el creador del grupo).
  Future<void> removeGroupMember(
      String conversationId, String targetUid) async {
    await _db.rpc('remove_group_member', params: {
      'p_conversation': conversationId,
      'p_target': targetUid,
    });
  }

  /// Renombro el grupo (solo el creador).
  Future<void> renameGroup(String conversationId, String title) async {
    await _db.rpc('rename_group', params: {
      'p_conversation': conversationId,
      'p_title': title,
    });
  }

  /// Una conversación por su id (con la RLS de participante).
  Future<Map<String, dynamic>?> fetchConversation(
      String conversationId) async {
    final rows = await _db
        .from('conversations')
        .select()
        .eq('id', conversationId)
        .limit(1);
    return rows.isEmpty ? null : rows.first;
  }

  /// Miembros de un grupo con su perfil (orden de llegada).
  Future<List<Map<String, dynamic>>> fetchGroupMembers(
      String conversationId) async {
    final mrows = await _db
        .from('conversation_members')
        .select()
        .eq('conversation_id', conversationId)
        .order('joined_at', ascending: true);
    if (mrows.isEmpty) return [];
    final profiles =
        await profilesByUids(mrows.map((m) => m['uid'] as String).toList());
    final byId = {for (final p in profiles) p['uid'] as String: p};
    final out = <Map<String, dynamic>>[];
    for (final m in mrows) {
      final p = byId[m['uid']];
      if (p != null) {
        out.add({
          ...p,
          'joined_at': m['joined_at'],
          'invited_by': m['invited_by'],
        });
      }
    }
    return out;
  }

  /// Mensaje a un grupo: la fila del mensaje + el aviso de
  /// privado a cada otro miembro (como el 1:1, pero a todos).
  Future<Map<String, dynamic>> sendGroupMessage({
    required String conversationId,
    required List<String> recipientUids,
    required String body,
  }) async {
    final inserted = await _db
        .from('direct_messages')
        .insert({
          'conversation_id': conversationId,
          'sender_uid': myUid,
          'body': body,
        })
        .select()
        .single();
    final nick = await myNickname();
    for (final uid in recipientUids) {
      await _db.from('notifications').insert({
        'uid': uid,
        'kind': 'dm',
        'payload': {
          'conversation_id': conversationId,
          'from_uid': myUid,
          'from_nickname': nick,
          'group': true,
        },
      });
    }
    return inserted;
  }

  /// Zumbido grupal: una sola fila kind='nudge' en la
  /// conversación (sacude a todos los miembros vía el nivel
  /// global) + el aviso a cada otro miembro.
  Future<void> sendGroupNudge({
    required String conversationId,
    required List<String> recipientUids,
  }) async {
    await _db.from('direct_messages').insert({
      'conversation_id': conversationId,
      'sender_uid': myUid,
      'kind': 'nudge',
    });
    final nick = await myNickname();
    for (final uid in recipientUids) {
      await _db.from('notifications').insert({
        'uid': uid,
        'kind': 'dm',
        'payload': {
          'conversation_id': conversationId,
          'from_uid': myUid,
          'from_nickname': nick,
          'nudge': true,
          'group': true,
        },
      });
    }
  }

  /// Mis favoritos (perfiles), para el selector de invitaciones.
  Future<List<Map<String, dynamic>>> fetchFavoriteProfiles() async {
    final rows = await _db
        .from('favorites')
        .select('favorite_uid')
        .eq('uid', myUid!);
    if (rows.isEmpty) return [];
    return profilesByUids(
        rows.map((r) => r['favorite_uid'] as String).toList());
  }

  /// Marca como leídos los privados que me enviaron en esta
  /// conversación (la regla de la base solo deja hacerlo al
  /// destinatario).
  Future<void> markConversationRead(String conversationId) async {
    await _db
        .from('direct_messages')
        .update({'read_at': DateTime.now().toUtc().toIso8601String()})
        .eq('conversation_id', conversationId)
        .neq('sender_uid', myUid!)
        .isFilter('read_at', null);
  }

  RealtimeChannel subscribeDirectMessages(
      String conversationId, void Function(Map<String, dynamic> row) onInsert) {
    final channel = _db.channel('dm-$conversationId');
    channel
        .onPostgresChanges(
          event: PostgresChangeEvent.insert,
          schema: 'public',
          table: 'direct_messages',
          filter: PostgresChangeFilter(
            type: PostgresChangeFilterType.eq,
            column: 'conversation_id',
            value: conversationId,
          ),
          callback: (payload) => onInsert(payload.newRecord),
        )
        .subscribe();
    return channel;
  }

  // ---------- Reacciones en privados (v1.36) ----------
  // Estilo WhatsApp: una reacción por usuario y mensaje; tocar
  // la misma la quita y tocar otra la cambia. Solo en privados.

  /// Set de reacciones permitidas (el mismo que impone la base
  /// con un check en dm_reactions).
  static const dmReactionEmojis = ['👍', '❤️', '😂', '😮', '😢', '😡'];

  /// Reacciones de un lote de mensajes: message_id → filas
  /// ({id, message_id, emoji, uid}). La RLS solo deja leer las
  /// de conversaciones donde participo.
  Future<Map<int, List<Map<String, dynamic>>>> fetchDmReactions(
      List<int> messageIds) async {
    if (messageIds.isEmpty) return {};
    final rows = await _db
        .from('dm_reactions')
        .select('id, message_id, emoji, uid')
        .inFilter('message_id', messageIds)
        .order('created_at');
    final out = <int, List<Map<String, dynamic>>>{};
    for (final r in rows) {
      final mid = r['message_id'];
      if (mid is int) out.putIfAbsent(mid, () => []).add(r);
    }
    return out;
  }

  /// Fija, cambia o quita MI reacción a un mensaje privado:
  /// si ya tenía ese mismo emoji, lo quita; si tenía otro, lo
  /// cambia (upsert); si no tenía, lo pone.
  Future<void> toggleDmReaction(int messageId, String emoji) async {
    final mine = await _db
        .from('dm_reactions')
        .select('emoji')
        .eq('message_id', messageId)
        .eq('uid', myUid!)
        .limit(1);
    final current = mine.isEmpty ? null : mine.first['emoji'] as String?;
    if (current == emoji) {
      await _db
          .from('dm_reactions')
          .delete()
          .eq('message_id', messageId)
          .eq('uid', myUid!);
      return;
    }
    await _db.from('dm_reactions').upsert(
      {'message_id': messageId, 'uid': myUid, 'emoji': emoji},
      onConflict: 'message_id,uid',
    );
  }

  /// Cambios en vivo de dm_reactions. La tabla no guarda la
  /// conversación, así que no hay filtro por ella: la RLS limita
  /// el flujo a mensajes donde participo, y la vista se queda
  /// solo con los eventos de los mensajes que tiene cargados.
  /// onChange(evento, filaNueva, filaAnterior); en los borrados
  /// filaAnterior solo trae el id de la fila eliminada.
  RealtimeChannel subscribeDmReactions(
    String conversationId,
    void Function(PostgresChangeEvent event, Map<String, dynamic> newRecord,
            Map<String, dynamic> oldRecord)
        onChange,
  ) {
    final channel = _db.channel('dm-reactions-$conversationId');
    channel
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'dm_reactions',
          callback: (payload) =>
              onChange(payload.eventType, payload.newRecord, payload.oldRecord),
        )
        .subscribe();
    return channel;
  }

  // ---------- Moderación (Etapa 3) ----------
  // Las sanciones se aplican desde funciones del servidor que
  // verifican el rol de quien actúa y dejan auditoría; la app solo
  // pide y muestra. El cumplimiento (no poder escribir estando
  // silenciado o baneado) también vive en el servidor.

  Future<Map<String, dynamic>?> memberState(String roomId, String uid) async {
    final rows = await _db
        .from('room_members')
        .select()
        .eq('room_id', roomId)
        .eq('uid', uid)
        .limit(1);
    return rows.isEmpty ? null : rows.first;
  }

  /// Todos los miembros de la sala (uid → fila), para mostrar roles
  /// y destacados junto a la presencia.
  Future<Map<String, Map<String, dynamic>>> roomMembersInfo(
      String roomId) async {
    final rows = await _db.from('room_members').select().eq('room_id', roomId);
    return {for (final r in rows) r['uid'] as String: r};
  }

  Future<bool> moderateMember({
    required String roomId,
    required String targetUid,
    required String action,
    int? minutes,
    String? detail,
  }) async {
    final r = await _db.rpc('moderate_member', params: {
      'p_room': roomId,
      'p_target': targetUid,
      'p_action': action,
      'p_minutes': minutes,
      'p_detail': detail,
    });
    return r == true;
  }

  Future<bool> setRoomRole({
    required String roomId,
    required String targetUid,
    required String role,
  }) async {
    final r = await _db.rpc('set_room_role', params: {
      'p_room': roomId,
      'p_target': targetUid,
      'p_role': role,
    });
    return r == true;
  }

  /// Sanciones vigentes de la sala (baneos y silencios activos).
  Future<List<Map<String, dynamic>>> fetchSanctioned(String roomId) async {
    final nowIso = DateTime.now().toUtc().toIso8601String();
    final rows = await _db
        .from('room_members')
        .select(
            '*, member:profiles!room_members_uid_fkey(nickname, nickname_color)')
        .eq('room_id', roomId)
        .or('banned_at.not.is.null,muted_until.gt.$nowIso');
    return List<Map<String, dynamic>>.from(rows);
  }

  /// Registro de auditoría de la sala (últimas 50 acciones).
  Future<List<Map<String, dynamic>>> fetchModActions(String roomId,
      {int limit = 50}) async {
    final rows = await _db
        .from('mod_actions')
        .select(
            '*, actor:profiles!mod_actions_actor_uid_fkey(nickname), target:profiles!mod_actions_target_uid_fkey(nickname)')
        .eq('room_id', roomId)
        .order('created_at', ascending: false)
        .limit(limit);
    return List<Map<String, dynamic>>.from(rows);
  }

  // ---------- Social: favoritos, bloqueos, reportes ----------

  Future<Set<String>> fetchBlockedUids() async {
    final rows = await _db.from('blocks').select('blocked_uid').eq('uid', myUid!);
    return rows.map((r) => r['blocked_uid'] as String).toSet();
  }

  Future<void> block(String uid) =>
      _db.from('blocks').insert({'uid': myUid, 'blocked_uid': uid});

  Future<void> unblock(String uid) => _db
      .from('blocks')
      .delete()
      .eq('uid', myUid!)
      .eq('blocked_uid', uid);

  Future<bool> isFavorite(String uid) async {
    final rows = await _db
        .from('favorites')
        .select()
        .eq('uid', myUid!)
        .eq('favorite_uid', uid)
        .limit(1);
    return rows.isNotEmpty;
  }

  Future<void> setFavorite(String uid, bool fav) async {
    if (fav) {
      await _db.from('favorites').insert({'uid': myUid, 'favorite_uid': uid});
    } else {
      await _db
          .from('favorites')
          .delete()
          .eq('uid', myUid!)
          .eq('favorite_uid', uid);
    }
  }

  Future<void> report({
    required String targetUid,
    String? roomId,
    required String reason,
  }) async {
    await _db.from('reports').insert({
      'reporter_uid': myUid,
      'target_uid': targetUid,
      'room_id': roomId,
      'reason': reason,
    });
  }

  // ---------- Centro de reportes y conducta (v1.17) ----------

  /// Envía un reporte del centro (error | user | abuse). La evidencia
  /// la captura la función del servidor, no el cliente.
  Future<int> submitReport({
    required String kind,
    String? targetUid,
    String? roomId,
    required String description,
  }) async {
    final r = await _db.rpc('submit_report', params: {
      'p_kind': kind,
      'p_target': targetUid,
      'p_room': roomId,
      'p_description': description,
      'p_app_version': AppConfig.appVersion,
    });
    return (r as num).toInt();
  }

  /// Reportes visibles para mí según mi alcance (RLS del servidor).
  Future<List<Map<String, dynamic>>> fetchReportsCenter() async {
    final rows = await _db
        .from('reports_center')
        .select()
        .order('created_at', ascending: false)
        .limit(100);
    return List<Map<String, dynamic>>.from(rows);
  }

  /// Cambia el estado de un reporte (review | resolved | dismissed).
  Future<bool> resolveReport(int id, String status, {String? note}) async {
    final r = await _db.rpc('resolve_report', params: {
      'p_id': id,
      'p_status': status,
      'p_note': note,
    });
    return r == true;
  }

  /// Mi situación de poder: {has_power, conduct_accepted,
  /// center_visible, is_owner}.
  Future<Map<String, dynamic>> myPowerStatus() async {
    final r = await _db.rpc('my_power_status');
    if (r is Map) return Map<String, dynamic>.from(r);
    return {
      'has_power': false,
      'conduct_accepted': true,
      'center_visible': false,
      'is_owner': false,
    };
  }

  /// Registra mi aceptación del código de conducta.
  Future<bool> acceptConduct() async {
    final r = await _db.rpc('accept_conduct');
    return r == true;
  }

  /// Traduce un mensaje al idioma del usuario (Etapa 5, DeepL en
  /// el servidor). Devuelve {translated, detected}.
  Future<Map<String, dynamic>> translateText(String text) async {
    final res = await _db.functions.invoke('translate', body: {
      'text': text,
      'target': appLanguage.value,
    });
    final data = res.data;
    if (data is Map) return Map<String, dynamic>.from(data);
    throw Exception('translate_bad_response');
  }

  // ---------- Juegos en privados: Gato 1 vs 1 ----------

  /// Invita al otro a jugar (o devuelve la partida vigente).
  Future<String?> inviteGame(String otherUid) async {
    final r = await _db.rpc('game_invite', params: {'p_other': otherUid});
    return r as String?;
  }

  Future<bool> respondGame(String gameId, bool accept) async {
    final r = await _db.rpc('game_respond',
        params: {'p_game': gameId, 'p_accept': accept});
    return r == true;
  }

  /// Juega una celda (0-8). Devuelve el resultado o null si el
  /// servidor rechazó la jugada (no era tu turno, celda ocupada…).
  Future<Map<String, dynamic>?> moveGame(String gameId, int cell) async {
    final r = await _db
        .rpc('game_move', params: {'p_game': gameId, 'p_cell': cell});
    return r == null ? null : Map<String, dynamic>.from(r as Map);
  }

  Future<bool> resignGame(String gameId) async {
    final r = await _db.rpc('game_resign', params: {'p_game': gameId});
    return r == true;
  }

  Future<Map<String, dynamic>?> fetchGameById(String gameId) async {
    final rows =
        await _db.from('games').select().eq('id', gameId).limit(1);
    return rows.isEmpty ? null : rows.first;
  }

  /// La partida de Gato más reciente entre el otro y yo.
  Future<Map<String, dynamic>?> fetchPairGame(String otherUid) async {
    final me = myUid!;
    final rows = await _db
        .from('games')
        .select()
        .eq('game_type', 'gato')
        .or('and(player_a.eq.$me,player_b.eq.$otherUid),and(player_a.eq.$otherUid,player_b.eq.$me)')
        .order('created_at', ascending: false)
        .limit(1);
    return rows.isEmpty ? null : rows.first;
  }

  /// Récord histórico vs contra otro jugador (v1.26): mis
  /// victorias, derrotas y empates contra esa persona. Vive en
  /// game_records y sobrevive al borrado de la conversación.
  Future<Map<String, int>?> gameRecordVs(String otherUid) async {
    final me = myUid;
    if (me == null) return null;
    final iAmA = me.compareTo(otherUid) < 0;
    final a = iAmA ? me : otherUid;
    final b = iAmA ? otherUid : me;
    final row = await _db
        .from('game_records')
        .select('a_wins, b_wins, draws')
        .eq('user_a', a)
        .eq('user_b', b)
        .maybeSingle();
    if (row == null) return null;
    return {
      'wins': (iAmA ? row['a_wins'] : row['b_wins']) as int,
      'losses': (iAmA ? row['b_wins'] : row['a_wins']) as int,
      'draws': row['draws'] as int,
    };
  }

  RealtimeChannel subscribeGame(
      String gameId, void Function(Map<String, dynamic> row) onUpdate) {
    final channel = _db.channel('game-$gameId');
    channel
        .onPostgresChanges(
          event: PostgresChangeEvent.update,
          schema: 'public',
          table: 'games',
          filter: PostgresChangeFilter(
            type: PostgresChangeFilterType.eq,
            column: 'id',
            value: gameId,
          ),
          callback: (payload) => onUpdate(payload.newRecord),
        )
        .subscribe();
    return channel;
  }

  // ---------- Cine juntos Premium (punto 17, migración v1.24) ----------

  /// Invita a ver un video juntos. Devuelve el id de la sesión, o
  /// null si el servidor lo rechazó (p. ej. quien invita no es
  /// Premium ni del equipo).
  Future<String?> inviteCine(
      String conversationId, String otherUid, String videoId) async {
    final r = await _db.rpc('cine_invite', params: {
      'p_conversation': conversationId,
      'p_other': otherUid,
      'p_video_id': videoId,
    });
    return r as String?;
  }

  Future<bool> respondCine(String sessionId, bool accept) async {
    final r = await _db.rpc('cine_respond',
        params: {'p_session': sessionId, 'p_accept': accept});
    return r == true;
  }

  Future<bool> controlCine(
      String sessionId, String playState, double positionSec) async {
    final r = await _db.rpc('cine_control', params: {
      'p_session': sessionId,
      'p_play_state': playState,
      'p_position': positionSec,
    });
    return r == true;
  }

  Future<bool> endCine(String sessionId) async {
    final r = await _db.rpc('cine_end', params: {'p_session': sessionId});
    return r == true;
  }

  /// La sesión de cine viva (invitada o activa) de esta
  /// conversación, si la hay.
  Future<Map<String, dynamic>?> fetchConversationCine(
      String conversationId) async {
    final rows = await _db
        .from('cine_sessions')
        .select()
        .eq('conversation_id', conversationId)
        .inFilter('status', ['invited', 'active'])
        .order('created_at', ascending: false)
        .limit(1);
    return rows.isEmpty ? null : rows.first;
  }

  Future<Map<String, dynamic>?> fetchCineById(String sessionId) async {
    final rows =
        await _db.from('cine_sessions').select().eq('id', sessionId).limit(1);
    return rows.isEmpty ? null : rows.first;
  }

  /// Cambios de CUALQUIER sesión de cine de la conversación
  /// (altas y bajas): así la invitación APARECE EN VIVO en la
  /// pantalla del invitado aunque ya esté dentro del privado
  /// (antes solo se enteraba al salir y volver a entrar, porque
  /// la invitación no genera ningún mensaje).
  RealtimeChannel subscribeConversationCine(String conversationId,
      void Function() onChange) {
    final channel = _db.channel('cine-conv-$conversationId');
    channel
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'cine_sessions',
          filter: PostgresChangeFilter(
            type: PostgresChangeFilterType.eq,
            column: 'conversation_id',
            value: conversationId,
          ),
          callback: (_) => onChange(),
        )
        .subscribe();
    return channel;
  }

  RealtimeChannel subscribeCine(
      String sessionId, void Function(Map<String, dynamic> row) onUpdate) {
    final channel = _db.channel('cine-$sessionId');
    channel
        .onPostgresChanges(
          event: PostgresChangeEvent.update,
          schema: 'public',
          table: 'cine_sessions',
          filter: PostgresChangeFilter(
            type: PostgresChangeFilterType.eq,
            column: 'id',
            value: sessionId,
          ),
          callback: (payload) => onUpdate(payload.newRecord),
        )
        .subscribe();
    return channel;
  }

  // ---------- Ayuda / Staff (pulido tras Etapa 5) ----------

  /// Uids del equipo: dueño global y staff.
  Future<Set<String>> staffUids() async {
    final rows = await _db
        .from('profiles')
        .select('uid')
        .inFilter('global_role', ['staff', 'owner']);
    return {for (final r in rows) r['uid'] as String};
  }

  /// Mensajes de USUARIOS sin leer en la sala Ayuda para mí: los
  /// escritos por no-Staff después de mi marcador de lectura.
  Future<int> helpUnreadCount(String roomId) async {
    final member = await memberState(roomId, myUid!);
    final marker = (member?['last_read_at'] as String?) ??
        (member?['joined_at'] as String?) ??
        '1970-01-01T00:00:00Z';
    final staff = await staffUids();
    final rows = await _db
        .from('room_messages')
        .select('sender_uid')
        .eq('room_id', roomId)
        .gt('created_at', marker)
        .order('created_at')
        .limit(300);
    var n = 0;
    for (final r in rows) {
      final sender = r['sender_uid'] as String?;
      if (sender != null && sender != myUid && !staff.contains(sender)) n++;
    }
    return n;
  }

  /// Marco la sala como leída hasta ahora (mi propia fila).
  Future<void> markHelpRead(String roomId) async {
    await _db
        .from('room_members')
        .update({'last_read_at': DateTime.now().toUtc().toIso8601String()})
        .eq('room_id', roomId)
        .eq('uid', myUid!);
  }

  Future<void> updateMyProfile(
      {String? bio,
      String? colorHex,
      String? themeMode,
      String? country,
      String? language,
      bool? showInDirectory,
      bool? dmOpen,
      bool? whispersOpen,
      bool? showSystemNotices,
      bool? soundEnabled,
      bool? vibrateEnabled,
      bool? nudgesOpen,
      String? skin}) async {
    final patch = <String, dynamic>{};
    if (bio != null) patch['bio'] = bio;
    if (colorHex != null) patch['nickname_color'] = colorHex;
    if (themeMode != null) patch['theme_mode'] = themeMode;
    if (country != null) patch['country'] = country;
    if (language != null) patch['language'] = language;
    if (showInDirectory != null) {
      patch['show_in_directory'] = showInDirectory;
    }
    if (dmOpen != null) patch['dm_open'] = dmOpen;
    if (whispersOpen != null) patch['whispers_open'] = whispersOpen;
    if (showSystemNotices != null) {
      patch['show_system_notices'] = showSystemNotices;
    }
    if (soundEnabled != null) patch['sound_enabled'] = soundEnabled;
    if (vibrateEnabled != null) {
      patch['vibrate_enabled'] = vibrateEnabled;
    }
    if (nudgesOpen != null) patch['nudges_open'] = nudgesOpen;
    if (skin != null) patch['skin'] = skin;
    if (patch.isEmpty) return;
    await _db.from('profiles').update(patch).eq('uid', myUid!);
  }

  // ---------- Integración Beta (v1.22/v1.23) ----------

  /// Cambio de nickname atómico en el servidor (punto 13).
  /// Devuelve: ok | invalid | taken | same | cooldown |
  /// no_profile | not_authenticated.
  Future<String> changeNickname(String newNick) async {
    final r = await _db.rpc('change_nickname', params: {'p_new': newNick});
    return r as String? ?? 'error';
  }

  /// ¿Puedo escribirle un privado a este usuario? (punto 11)
  Future<bool> canDm(String targetUid) async {
    final r = await _db.rpc('can_dm', params: {'p_target': targetUid});
    return r == true;
  }

  /// ¿Acepta zumbidos este usuario? (v1.28)
  Future<bool> canNudge(String targetUid) async {
    final r = await _db.rpc('can_nudge', params: {'p_other': targetUid});
    return r == true;
  }

  /// ¿Puedo susurrarle a este usuario? (punto 14)
  Future<bool> canWhisper(String targetUid) async {
    final r =
        await _db.rpc('can_whisper', params: {'p_target': targetUid});
    return r == true;
  }

  /// Panel del dueño: cambiar el rol global de otro usuario
  /// (punto 2). Solo el dueño global puede; el servidor protege
  /// al propio dueño y deja auditoría.
  Future<bool> setGlobalRole(String targetUid, String role) async {
    final r = await _db.rpc('set_global_role', params: {
      'p_target': targetUid,
      'p_role': role,
    });
    return r == true;
  }

  /// Buscar perfiles por nickname (panel del dueño).
  Future<List<Map<String, dynamic>>> searchProfiles(String query) async {
    final q = query.trim().replaceAll('%', '').replaceAll('_', '');
    if (q.length < 2) return [];
    final rows = await _db
        .from('profiles')
        .select(profileColumns)
        .ilike('nickname', '%$q%')
        .order('nickname')
        .limit(30);
    return List<Map<String, dynamic>>.from(rows);
  }

  /// Aviso del sistema en la sala (punto 12): kind 'system' con
  /// código en el cuerpo ('join' | 'leave'); las sanciones las
  /// inserta el servidor ('mod:mute' | 'mod:ban', sin nick).
  Future<Map<String, dynamic>?> sendSystemNotice(
      String roomId, String code) async {
    try {
      final row = await _db
          .from('room_messages')
          .insert({
            'room_id': roomId,
            'sender_uid': myUid,
            'sender_nickname': await myNickname(),
            'kind': 'system',
            'body': code,
          })
          .select()
          .single();
      return row;
    } catch (_) {
      return null;
    }
  }

  /// ¿Ya avisé esto en esta sala hace poco? (freno anti-spam de
  /// entradas/salidas: 10 minutos).
  Future<bool> recentOwnSystemNotice(String roomId, String code) async {
    final since =
        DateTime.now().toUtc().subtract(const Duration(minutes: 10));
    final rows = await _db
        .from('room_messages')
        .select('id')
        .eq('room_id', roomId)
        .eq('sender_uid', myUid!)
        .eq('kind', 'system')
        .eq('body', code)
        .gt('created_at', since.toIso8601String())
        .limit(1);
    return rows.isNotEmpty;
  }

  // ---------- Galería (web oficial W2) ----------

  Future<List<Map<String, dynamic>>> myGallery() async {
    final rows = await _db
        .from('gallery_photos')
        .select()
        .eq('uid', myUid!)
        .order('created_at');
    return List<Map<String, dynamic>>.from(rows);
  }

  // ---------- Logros (v1.37) ----------

  /// Motor de hitos: otorga en el servidor lo que el usuario
  /// ya cumplió y devuelve las claves NUEVAS de esta pasada.
  Future<List<String>> evaluateAchievements() async {
    try {
      final rows = await _db.rpc('evaluate_achievements');
      return [
        for (final r in List<Map<String, dynamic>>.from(rows))
          r['achievement_key'] as String
      ];
    } catch (e) {
      // Los logros son un extra: si fallan, la app sigue, pero
      // el fallo queda registrado en consola (antes era silencio).
      debugPrint('evaluateAchievements falló: $e');
      return const [];
    }
  }

  /// Insignias ganadas por un usuario (vitrina pública).
  Future<List<Map<String, dynamic>>> achievementsOf(String uid) async {
    final rows = await _db
        .from('user_achievements')
        .select()
        .eq('uid', uid)
        .order('unlocked_at');
    return List<Map<String, dynamic>>.from(rows);
  }

  /// Mis contadores persistentes (progreso de los logros).
  Future<Map<String, dynamic>?> myStats() async {
    final rows = await _db
        .from('user_stats')
        .select()
        .eq('uid', myUid!)
        .limit(1);
    final list = List<Map<String, dynamic>>.from(rows);
    return list.isEmpty ? null : list.first;
  }

  /// Mis victorias totales en Gato 1 vs 1 (game_records es
  /// por pareja: sumo mi lado de cada fila).
  Future<int> myGameWins() async {
    final rows = await _db
        .from('game_records')
        .select()
        .or('user_a.eq.$myUid,user_b.eq.$myUid');
    var wins = 0;
    for (final r in List<Map<String, dynamic>>.from(rows)) {
      wins += (r['user_a'] == myUid ? r['a_wins'] : r['b_wins']) as int? ?? 0;
    }
    return wins;
  }

  /// Galería de cualquier usuario (para verla en su ficha
  /// dentro del chat, como carrusel).
  Future<List<Map<String, dynamic>>> galleryOf(String uid) async {
    final rows = await _db
        .from('gallery_photos')
        .select()
        .eq('uid', uid)
        .order('created_at');
    return List<Map<String, dynamic>>.from(rows);
  }

  /// Sube una foto a la Galería propia (bucket «gallery»,
  /// carpeta `<uid>/`). El límite de 3 gratis lo impone el
  /// servidor: si se alcanza, lanza con mensaje gallery_limit.
  Future<void> uploadGalleryPhoto(List<int> bytes, String fileName) async {
    final ext = fileName.contains('.')
        ? fileName.split('.').last.toLowerCase().replaceAll(
            RegExp(r'[^a-z0-9]'), '')
        : 'jpg';
    final safeExt = ext.isEmpty ? 'jpg' : ext;
    final path =
        '$myUid/${DateTime.now().millisecondsSinceEpoch}.$safeExt';
    await _db.storage.from('gallery').uploadBinary(
          path,
          bytes is Uint8List ? bytes : Uint8List.fromList(bytes),
        );
    final url = _db.storage.from('gallery').getPublicUrl(path);
    await _db.from('gallery_photos').insert({'uid': myUid, 'url': url});
  }

  Future<void> deleteGalleryPhoto(Map<String, dynamic> photo) async {
    final url = photo['url'] as String;
    final marker = '/object/public/gallery/';
    final idx = url.indexOf(marker);
    if (idx >= 0) {
      final path = Uri.decodeComponent(url.substring(idx + marker.length));
      await _db.storage.from('gallery').remove([path]);
    }
    await _db.from('gallery_photos').delete().eq('id', photo['id']);
  }
}
