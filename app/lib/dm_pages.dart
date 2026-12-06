import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart' as fservices;
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'achievements.dart';
import 'cine_catalog.dart';
import 'fx.dart';
import 'services.dart';
import 'strings.dart';
import 'theme.dart';
import 'user_sheet.dart';
import 'youtube_card.dart';

/// Rótulo visible de un grupo: su título si el creador le puso
/// uno; si no, «Grupo de <nicks>» con los primeros miembros.
String groupDisplayTitle(
    Map<String, dynamic> conv, List<Map<String, dynamic>> members) {
  final title = conv['title'] as String?;
  if (title != null && title.trim().isNotEmpty) return title;
  final nicks = members
      .take(3)
      .map((m) => m['nickname'] as String? ?? '···')
      .join(', ');
  return t('group.defaultTitle', {'nicks': nicks});
}

/// Texto de un mensaje de sistema de grupo (kind='system', el
/// código va en el cuerpo: 'sys:created', 'sys:joined',
/// 'sys:left', 'sys:removed:<uid>'). [nickOf] resuelve el nick
/// de un uid (emisor o, en 'removed', el retirado).
String? groupSystemText(
    Map<String, dynamic> m, String Function(String uid) nickOf) {
  final body = m['body'] as String? ?? '';
  if (!body.startsWith('sys:')) return null;
  final parts = body.split(':');
  final code = parts.length > 1 ? parts[1] : '';
  final sender = m['sender_uid'] as String? ?? '';
  switch (code) {
    case 'created':
      return t('group.created', {'nick': nickOf(sender)});
    case 'joined':
      return t('group.joined', {'nick': nickOf(sender)});
    case 'left':
      return t('group.memberLeft', {'nick': nickOf(sender)});
    case 'removed':
      final target = parts.length > 2 ? parts[2] : '';
      return t('group.removed', {'nick': nickOf(target)});
    default:
      return null;
  }
}

String _when(String? iso) {
  if (iso == null) return '';
  final t = DateTime.tryParse(iso)?.toLocal();
  if (t == null) return '';
  final now = DateTime.now();
  final hhmm =
      '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
  if (t.year == now.year && t.month == now.month && t.day == now.day) {
    return hhmm;
  }
  return '${t.day}/${t.month} $hhmm';
}

/// Pestaña «Privados»: mis conversaciones 1:1 (Etapa 2).
class ConversationsTab extends StatefulWidget {
  const ConversationsTab({super.key, required this.myProfile});
  final Map<String, dynamic> myProfile;

  @override
  State<ConversationsTab> createState() => ConversationsTabState();
}

class ConversationsTabState extends State<ConversationsTab> {
  final _svc = OnechatService();
  late Future<List<Map<String, dynamic>>> _convs = _svc.fetchConversations();
  late Future<List<Map<String, dynamic>>> _invites =
      _svc.fetchMyGroupInvites();
  RealtimeChannel? _inbox;

  @override
  void initState() {
    super.initState();
    // Si me escriben con la app abierta, la lista se refresca sola
    // (antes solo cargaba una vez y los privados nuevos no salían).
    _inbox = _svc.subscribeInbox((row) {
      if (row['sender_uid'] != _svc.myUid && mounted) _reload();
    });
  }

  @override
  void dispose() {
    final ch = _inbox;
    if (ch != null) _svc.unsubscribe(ch);
    super.dispose();
  }

  /// Recarga pedida desde fuera (al volver a la pestaña).
  void reload() => _reload();

  void _reload() => setState(() {
        _convs = _svc.fetchConversations();
        _invites = _svc.fetchMyGroupInvites();
      });

  Future<void> _open(Map<String, dynamic> c) async {
    if (c['kind'] == 'group') {
      final members =
          (c['members'] as List?)?.cast<Map<String, dynamic>>() ?? [];
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => DmChatPage(
            conversationId: c['id'] as String,
            // En grupos no hay «el otro»: la cabecera usa el
            // rótulo del grupo y los nombres salen de los
            // miembros; este perfil sintético solo rellena el
            // parámetro histórico.
            other: {
              'uid': '',
              'nickname': groupDisplayTitle(c, members),
              'nickname_color': null,
            },
            myProfile: widget.myProfile,
            group: c,
          ),
        ),
      );
      _reload();
      return;
    }
    final other = c['other'] as Map<String, dynamic>?;
    if (other == null) return;
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => DmChatPage(
          conversationId: c['id'] as String,
          other: other,
          myProfile: widget.myProfile,
        ),
      ),
    );
    _reload();
  }

  /// Responder una invitación de grupo: al aceptar, el grupo
  /// aparece en la lista (y se puede abrir al toque).
  Future<void> _respondInvite(
      Map<String, dynamic> inv, bool accept) async {
    try {
      await _svc.respondGroupInvite(inv['invite_id'] as String, accept);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text('$e'.contains('group_full')
              ? t('group.errFull')
              : t('group.inviteFailed', {'e': '$e'}))));
    }
    if (mounted) _reload();
  }

  /// Tarjetas de invitaciones de grupo pendientes, arriba de la
  /// lista de conversaciones.
  Widget _invitesSection() {
    return FutureBuilder<List<Map<String, dynamic>>>(
      future: _invites,
      builder: (context, snap) {
        final invites = snap.data ?? [];
        if (invites.isEmpty) return const SizedBox.shrink();
        return Container(
          width: double.infinity,
          color: Theme.of(context).colorScheme.primaryContainer,
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(t('group.invitesTitle'),
                  style: const TextStyle(fontWeight: FontWeight.bold)),
              for (final inv in invites)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Row(
                    children: [
                      const Icon(Icons.group_add, size: 20),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(t('group.inviteCard', {
                          'nick': inv['inviter_nickname'] as String? ??
                              '···',
                          'n': '${inv['member_count'] ?? 0}',
                        })),
                      ),
                      TextButton(
                        onPressed: () => _respondInvite(inv, true),
                        child: Text(t('group.accept')),
                      ),
                      TextButton(
                        onPressed: () => _respondInvite(inv, false),
                        child: Text(t('group.decline')),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        _invitesSection(),
        Expanded(
          child: FutureBuilder<List<Map<String, dynamic>>>(
            future: _convs,
            builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snap.hasError) {
          return Center(
              child:
                  Text(t('dm.errorLoading', {'e': '${snap.error}'})));
        }
        final convs = snap.data ?? [];
        if (convs.isEmpty) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(28),
              child: Text(
                t('dm.empty'),
                textAlign: TextAlign.center,
              ),
            ),
          );
        }
        return RefreshIndicator(
          onRefresh: () async {
            _reload();
            await _convs;
          },
          child: ListView.separated(
            padding: const EdgeInsets.all(14),
            itemCount: convs.length,
            separatorBuilder: (_, _) => const Divider(height: 1),
            itemBuilder: (context, i) {
              final c = convs[i];
              final other = c['other'] as Map<String, dynamic>?;
              final last = c['last'] as Map<String, dynamic>?;
              final unread = c['unread'] as int? ?? 0;
              final nick = other?['nickname'] as String? ?? '···';
              final lastMine = last != null &&
                  last['sender_uid'] == widget.myProfile['uid'];
              if (c['kind'] == 'group') {
                return _groupTile(c, last, unread, lastMine);
              }
              return ListTile(
                leading: CircleAvatar(
                  backgroundColor:
                      nickColor(other?['nickname_color'] as String?),
                  child: Text(
                    nick.substring(0, 1).toUpperCase(),
                    style: const TextStyle(
                        color: Colors.black, fontWeight: FontWeight.bold),
                  ),
                ),
                title: Text(nick,
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      color: nickColor(other?['nickname_color'] as String?),
                    )),
                subtitle: Text(
                  last == null
                      ? t('dm.created')
                      : last['kind'] == 'nudge'
                          ? t('dm.nudgePreview')
                          : '${lastMine ? t('dm.youPrefix') : ''}${last['body'] ?? ''}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      fontWeight:
                          unread > 0 ? FontWeight.bold : FontWeight.normal),
                ),
                trailing: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(_when(last?['created_at'] as String? ??
                        c['created_at'] as String?),
                        style: const TextStyle(fontSize: 12)),
                    if (unread > 0) ...[
                      const SizedBox(height: 4),
                      Badge(label: Text('$unread')),
                    ],
                  ],
                ),
                onTap: () => _open(c),
              );
            },
          ),
        );
            },
          ),
        ),
      ],
    );
  }

  /// Fila de un grupo en la lista: rótulo del grupo, n.º de
  /// miembros y el último mensaje con el nick de su autor
  /// delante (o «Tú:» si es mío).
  Widget _groupTile(Map<String, dynamic> c,
      Map<String, dynamic>? last, int unread, bool lastMine) {
    final members =
        (c['members'] as List?)?.cast<Map<String, dynamic>>() ?? [];
    final title = groupDisplayTitle(c, members);
    final count = c['member_count'] as int? ?? members.length;
    final sender = c['last_sender'] as Map<String, dynamic>?;
    String preview;
    if (last == null) {
      preview = t('dm.created');
    } else if (last['kind'] == 'nudge') {
      preview = t('dm.nudgePreview');
    } else if (last['kind'] == 'system') {
      final body = last['body'] as String? ?? '';
      preview = body.startsWith('sys:removed')
          ? t('group.removedPreview')
          : groupSystemText(
                  last,
                  (uid) => uid == last['sender_uid']
                      ? (sender?['nickname'] as String? ?? '···')
                      : '···') ??
              '';
    } else if (lastMine) {
      preview = '${t('dm.youPrefix')}${last['body'] ?? ''}';
    } else {
      preview = '${sender?['nickname'] ?? '···'}: ${last['body'] ?? ''}';
    }
    return ListTile(
      leading: CircleAvatar(
        backgroundColor: Theme.of(context).colorScheme.primaryContainer,
        child: const Icon(Icons.groups, size: 20),
      ),
      title: Text(title, style: const TextStyle(fontWeight: FontWeight.bold)),
      subtitle: Text(
        preview,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
            fontWeight: unread > 0 ? FontWeight.bold : FontWeight.normal),
      ),
      trailing: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Text(
              _when(last?['created_at'] as String? ??
                  c['created_at'] as String?),
              style: const TextStyle(fontSize: 12)),
          const SizedBox(height: 2),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(t('group.membersCount', {'n': '$count'}),
                  style: const TextStyle(fontSize: 11)),
              if (unread > 0) ...[
                const SizedBox(width: 6),
                Badge(label: Text('$unread')),
              ],
            ],
          ),
        ],
      ),
      onTap: () => _open(c),
    );
  }
}

/// Chat privado 1:1: historial + tiempo real + leídos (Etapa 2).
/// Solo los dos participantes pueden verlo (RLS).
/// Desde v1.38 también atiende GRUPOS: si [group] no es null,
/// la conversación es kind='group' y la página cambia a modo
/// grupo (miembros, invitaciones, zumbido grupal; sin Gato ni
/// Cine, que son de pareja). En ese modo [other] es un perfil
/// sintético con el rótulo del grupo y no se usa como persona.
class DmChatPage extends StatefulWidget {
  const DmChatPage({
    super.key,
    required this.conversationId,
    required this.other,
    required this.myProfile,
    this.group,
  });
  final String conversationId;
  final Map<String, dynamic> other;
  final Map<String, dynamic> myProfile;
  final Map<String, dynamic>? group;

  @override
  State<DmChatPage> createState() => _DmChatPageState();
}

class _DmChatPageState extends State<DmChatPage>
    with WidgetsBindingObserver, SingleTickerProviderStateMixin {
  final _svc = OnechatService();
  final _input = TextEditingController();
  final _scroll = ScrollController();
  final List<Map<String, dynamic>> _messages = [];
  final Set<int> _knownIds = {};
  final Map<int, String> _translations = {};
  RealtimeChannel? _channel;

  // Reacciones en privados (v1.36): message_id → filas de
  // dm_reactions ({id, emoji, uid}) de los mensajes cargados.
  final Map<int, List<Map<String, dynamic>>> _reactions = {};
  RealtimeChannel? _reactionsChannel;

  // Desconexión visible en el privado: presencia propia de la
  // conversación (canal 'dm-presence-<id>'). El encabezado
  // muestra «En línea / Desconectado» al instante; en el hilo,
  // la línea local «se desconectó» espera una gracia de 8 s
  // por si el otro solo refrescó la página o cambió de
  // pestaña, y si vuelve se pinta «se conectó».
  RealtimeChannel? _dmPresenceChannel;
  bool? _otherOnline;
  bool? _otherPresent;
  bool _dmLeftLineShown = false;
  Timer? _dmLeaveTimer;

  bool _loading = true;
  bool _sending = false;

  // Privados grupales (v1.38): la conversación (kind/title/
  // created_by) si es grupo —llega por el constructor o nace al
  // convertir este 1:1—, sus miembros con perfil, el mapa de
  // perfiles para pintar el autor de cada mensaje y cuántos
  // miembros hay en línea (presencia de la conversación).
  Map<String, dynamic>? _group;
  List<Map<String, dynamic>> _members = [];
  final Map<String, Map<String, dynamic>> _profileByUid = {};
  int? _onlineCount;

  bool get _isGroup => _group != null;
  bool get _iAmCreator =>
      _group != null && _group!['created_by'] == _svc.myUid;

  /// Título visible del grupo en esta página.
  String get _groupTitle =>
      _group == null ? '' : groupDisplayTitle(_group!, _members);

  /// Uids de los demás miembros (para avisos y zumbido grupal).
  List<String> get _otherMemberUids => _members
      .map((m) => m['uid'] as String)
      .where((u) => u != _svc.myUid)
      .toList();

  /// Perfil de quien envió un mensaje del grupo (de los
  /// miembros o del mapa resuelto al cargar el historial).
  Map<String, dynamic>? _senderProfile(String uid) {
    if (uid == _svc.myUid) return widget.myProfile;
    return _profileByUid[uid];
  }

  // Gato 1 vs 1 dentro del privado
  Map<String, dynamic>? _game;
  Map<String, int>? _vsRecord;
  RealtimeChannel? _gameChannel;
  bool _gameBusy = false;
  final Set<String> _dismissedGames = {};

  // Ventana flotante de YouTube en el privado (como en salas).
  String? _floatVideo;

  // Zumbido estilo MSN (v1.27): al ENVIARLO, sacudida local de
  // la ventana, sonido y vibración; espera de 20 s entre envíos.
  // Al RECIBIRLO, el efecto lo dispara el nivel global
  // (v2026.12.01.1, toda la pantalla): aquí solo se pinta.
  late final AnimationController _shakeCtrl;
  bool _nudgeCooling = false;

  // Cine juntos Premium (punto 17, migración v1.24)
  Map<String, dynamic>? _cine;
  RealtimeChannel? _cineChannel;
  RealtimeChannel? _cineConvChannel;
  bool _cineBusy = false;
  Timer? _cineTicker;
  // El video parte solo y EN SILENCIO al aceptarse (los
  // navegadores no dejan que arranque con sonido sin un toque
  // en ESE teléfono); el chip «Activar sonido» lo desmutea y
  // re-sincroniza. _cinePrimedFor: sesión ya llevada a la
  // posición compartida tras cargar el reproductor.
  bool _cineSoundOn = false;
  String? _cinePrimedFor;

  String get _otherUid => widget.other['uid'] as String;

  // Lote C: teclado (punto 5) y sonidos (punto 16), como en salas.
  double _lastInset = 0;
  bool get _soundOn => widget.myProfile['sound_enabled'] != false;

  @override
  void didChangeMetrics() {
    super.didChangeMetrics();
    final view = WidgetsBinding.instance.platformDispatcher.views.first;
    final inset = view.viewInsets.bottom / view.devicePixelRatio;
    final opened = inset > _lastInset + 80;
    _lastInset = inset;
    if (opened) {
      Future.delayed(const Duration(milliseconds: 280), _jumpToBottom);
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // Pantalla encendida: la controla «Mantenerse conectado»
    // a nivel de app (keep_connected.dart), no esta pantalla.
    _shakeCtrl = AnimationController(
        vsync: this, duration: const Duration(milliseconds: 550));
    _group = widget.group;
    _init();
  }

  bool get _vibrateOn => widget.myProfile['vibrate_enabled'] != false;

  /// Sacude la ventana del privado, como el zumbido de MSN.
  void _shake() {
    if (_shakeCtrl.isAnimating) return;
    _shakeCtrl.forward(from: 0);
  }

  Future<void> _sendNudge() async {
    if (_nudgeCooling) return;
    if (_isGroup) {
      // Zumbido grupal: una sola fila en la conversación; el
      // nivel global sacude la pantalla de cada miembro (su
      // propio interruptor manda en su teléfono).
      setState(() => _nudgeCooling = true);
      _shake();
      if (_soundOn) playSound('nudge');
      if (_vibrateOn) buzz();
      try {
        await _svc.sendGroupNudge(
          conversationId: widget.conversationId,
          recipientUids: _otherMemberUids,
        );
        if (mounted) maybeCelebrateAchievementsNow(_svc, context);
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
              content: Text(t('chat.sendFailed', {'e': '$e'}))));
        }
      }
      await Future.delayed(const Duration(seconds: 20));
      if (mounted) setState(() => _nudgeCooling = false);
      return;
    }
    // Si el otro desactivó los zumbidos, ni lo intentamos.
    if (!await _svc.canNudge(_otherUid)) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(t('chat.nudgesClosed',
              {'nick': widget.other['nickname'] as String}))));
      return;
    }
    setState(() => _nudgeCooling = true);
    _shake();
    if (_soundOn) playSound('nudge');
    if (_vibrateOn) buzz();
    try {
      await _svc.sendNudge(
          conversationId: widget.conversationId, otherUid: _otherUid);
      // Logros en tiempo real: el primer zumbido enviado
      // desbloquea «Zumbador» en el momento.
      if (mounted) maybeCelebrateAchievementsNow(_svc, context);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text('$e'.contains('nudges_closed')
                ? t('chat.nudgesClosed',
                    {'nick': widget.other['nickname'] as String})
                : '$e'.contains('dm_closed')
                    ? t('chat.dmClosed')
                    : t('chat.sendFailed', {'e': '$e'}))));
      }
    }
    await Future.delayed(const Duration(seconds: 20));
    if (mounted) setState(() => _nudgeCooling = false);
  }

  Future<void> _init() async {
    final rows = await _svc.fetchDirectMessages(widget.conversationId);
    await _svc.markConversationRead(widget.conversationId);
    if (!mounted) return;
    setState(() {
      for (final r in rows) {
        _messages.add(r);
        final id = r['id'];
        if (id is int) _knownIds.add(id);
      }
      _loading = false;
    });
    _jumpToBottom();
    if (_isGroup) {
      // Grupo: miembros + perfiles de quienes aparecen en el
      // historial (autores y retirados de los mensajes de
      // sistema). Sin Gato ni Cine: son de pareja.
      await _loadMembers();
      await _resolveMessageProfiles(rows);
    } else {
      _loadGame();
      _loadCine();
      // La invitación de cine aparece en vivo aunque ya estés
      // dentro del privado (no genera ningún mensaje).
      _cineConvChannel =
          _svc.subscribeConversationCine(widget.conversationId, () {
        if (mounted) _loadCine();
      });
    }
    _channel = _svc.subscribeDirectMessages(widget.conversationId, (row) {
      if (!_isGroup) {
        _loadGame();
        _loadCine();
      } else if (row['kind'] == 'system') {
        // Alguien entró, salió o fue retirado: la lista de
        // miembros (y la cabecera) se refresca sola.
        _loadMembers();
      }
      if (_isGroup &&
          row['sender_uid'] != _svc.myUid &&
          !_profileByUid.containsKey(row['sender_uid'])) {
        _resolveMessageProfiles([row]);
      }
      final id = row['id'];
      if (id is int && _knownIds.contains(id)) return;
      if (!mounted) return;
      setState(() {
        final ti = row['sender_uid'] == _svc.myUid
            ? _messages.indexWhere((m) =>
                (m['id'] is int && (m['id'] as int) < 0) &&
                m['body'] == row['body'])
            : -1;
        if (ti >= 0) {
          _messages[ti] = row;
        } else {
          _messages.add(row);
        }
        if (id is int) _knownIds.add(id);
      });
      _jumpToBottom();
      if (row['sender_uid'] != _svc.myUid) {
        // El zumbido entrante ya lo atiende el nivel global
        // (v2026.12.01.1: sacude TODA la pantalla, suena y
        // vibra estés donde estés): aquí solo se pinta en el
        // hilo, sin disparar nada más ni el sonido de mensaje.
        if (row['kind'] != 'nudge' && _soundOn) {
          playSound('receive');
        }
        _svc.markConversationRead(widget.conversationId);
      }
    });
    _reactionsChannel =
        _svc.subscribeDmReactions(widget.conversationId, _applyReactionEvent);
    _loadReactions();
    _dmPresenceChannel = _svc.joinDmPresence(
      conversationId: widget.conversationId,
      me: {
        'uid': _svc.myUid,
        'nickname': widget.myProfile['nickname'],
      },
      onSync: _onDmPresence,
    );
  }

  /// Carga (o recarga) los miembros del grupo y su mapa de
  /// perfiles. Si descubro que ya no soy miembro (me retiraron
  /// o salí en otro dispositivo), cierro la página con aviso.
  Future<void> _loadMembers() async {
    if (!_isGroup) return;
    final members = await _svc.fetchGroupMembers(widget.conversationId);
    if (!mounted) return;
    // En una recarga, si ya no aparezco (o la lista vuelve
    // vacía por la RLS), es que me retiraron del grupo.
    final wasLoaded = _members.isNotEmpty;
    final stillMember = members.any((m) => m['uid'] == _svc.myUid);
    setState(() {
      _members = members;
      for (final m in members) {
        _profileByUid[m['uid'] as String] = m;
      }
    });
    if (wasLoaded && !stillMember) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(t('group.youWereRemoved'))),
      );
      Navigator.of(context).pop();
    }
  }

  /// Resuelve los perfiles de los autores que aparecen en el
  /// historial del grupo y de los retirados nombrados en los
  /// mensajes de sistema ('sys:removed:<uid>').
  Future<void> _resolveMessageProfiles(
      List<Map<String, dynamic>> rows) async {
    final wanted = <String>{};
    for (final r in rows) {
      final s = r['sender_uid'] as String?;
      if (s != null) wanted.add(s);
      final body = r['body'] as String? ?? '';
      if (body.startsWith('sys:removed:')) {
        wanted.add(body.substring('sys:removed:'.length));
      }
    }
    wanted.removeWhere(
        (u) => u == _svc.myUid || _profileByUid.containsKey(u));
    if (wanted.isEmpty) return;
    final profiles = await _svc.profilesByUids(wanted.toList());
    if (!mounted) return;
    setState(() {
      for (final p in profiles) {
        _profileByUid[p['uid'] as String] = p;
      }
    });
  }

  // ---------- Grupo: invitar, miembros, salir (v1.38) ----------

  String _memberSubtitle(Map<String, dynamic> m) {
    final parts = <String>[
      if (m['uid'] == _svc.myUid) t('group.youBadge'),
      if (_group?['created_by'] == m['uid']) t('group.creatorBadge'),
    ];
    return parts.join(' · ');
  }

  /// Botón «Invitar a esta conversación»: en un 1:1 primero
  /// pide confirmación y CONVIERTE (conservando el historial);
  /// después abre el selector de personas.
  Future<void> _inviteToConversation() async {
    if (!_isGroup) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(t('group.convertTitle')),
          content: Text(t('group.convertBody')),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(t('group.cancel')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(t('group.convertAction')),
            ),
          ],
        ),
      );
      if (ok != true || !mounted) return;
      try {
        await _svc.convertToGroup(widget.conversationId);
      } catch (e) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(t('group.inviteFailed', {'e': '$e'}))));
        return;
      }
      if (!mounted) return;
      final conv = await _svc.fetchConversation(widget.conversationId);
      if (!mounted) return;
      setState(() => _group = conv ?? {'kind': 'group'});
      await _loadMembers();
    }
    if (!mounted) return;
    await _pickPersonToInvite();
  }

  /// Selector de persona y envío de la invitación (con los
  /// errores del servidor traducidos a mensajes claros).
  Future<void> _pickPersonToInvite() async {
    final picked = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _InvitePersonSheet(
        svc: _svc,
        excludeUids: {
          if (_svc.myUid != null) _svc.myUid!,
          ..._members.map((m) => m['uid'] as String),
        },
      ),
    );
    if (picked == null || !mounted) return;
    final nick = picked['nickname'] as String? ?? '···';
    try {
      await _svc.inviteToGroup(
          widget.conversationId, picked['uid'] as String);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(t('group.inviteSent', {'nick': nick}))));
    } catch (e) {
      if (!mounted) return;
      final msg = '$e'.contains('dm_closed')
          ? t('group.errDmClosed', {'nick': nick})
          : '$e'.contains('group_full')
              ? t('group.errFull')
              : '$e'.contains('already_member')
                  ? t('group.errAlreadyMember', {'nick': nick})
                  : '$e'.contains('already_invited')
                      ? t('group.errAlreadyInvited', {'nick': nick})
                      : t('group.inviteFailed', {'e': '$e'});
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(msg)));
    }
  }

  /// Hoja de miembros: ficha al tocar a alguien, invitar,
  /// renombrar/retirar si soy el creador y salir del grupo.
  Future<void> _showMembers() async {
    await _loadMembers();
    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheetCtx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
              child: Text(
                '${t('group.members')} · ${_members.length}',
                style: const TextStyle(
                    fontWeight: FontWeight.bold, fontSize: 16),
              ),
            ),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                children: [
                  for (final m in _members)
                    ListTile(
                      leading: CircleAvatar(
                        backgroundColor:
                            nickColor(m['nickname_color'] as String?),
                        child: Text(
                          (m['nickname'] as String)
                              .substring(0, 1)
                              .toUpperCase(),
                          style: const TextStyle(
                              color: Colors.black,
                              fontWeight: FontWeight.bold),
                        ),
                      ),
                      title: Text(m['nickname'] as String,
                          style: TextStyle(
                              color: nickColor(
                                  m['nickname_color'] as String?))),
                      subtitle: _memberSubtitle(m).isEmpty
                          ? null
                          : Text(_memberSubtitle(m)),
                      trailing: _iAmCreator && m['uid'] != _svc.myUid
                          ? IconButton(
                              icon: const Icon(
                                  Icons.person_remove_outlined),
                              tooltip: t('group.removeMember'),
                              onPressed: () {
                                Navigator.pop(sheetCtx);
                                _removeMember(m);
                              },
                            )
                          : null,
                      onTap: () {
                        Navigator.pop(sheetCtx);
                        showUserSheet(context, profile: m);
                      },
                    ),
                ],
              ),
            ),
            const Divider(height: 1),
            ListTile(
              leading: const Icon(Icons.person_add),
              title: Text(t('group.inviteToConversation')),
              onTap: () {
                Navigator.pop(sheetCtx);
                _pickPersonToInvite();
              },
            ),
            if (_iAmCreator)
              ListTile(
                leading: const Icon(Icons.edit_outlined),
                title: Text(t('group.rename')),
                onTap: () {
                  Navigator.pop(sheetCtx);
                  _renameGroup();
                },
              ),
            ListTile(
              leading: const Icon(Icons.exit_to_app),
              title: Text(t('group.leave')),
              onTap: () {
                Navigator.pop(sheetCtx);
                _leaveGroup();
              },
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _renameGroup() async {
    final ctrl =
        TextEditingController(text: _group?['title'] as String? ?? '');
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(t('group.rename')),
        content: TextField(
          controller: ctrl,
          maxLength: 60,
          decoration: InputDecoration(hintText: t('group.renameHint')),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(t('group.cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(t('group.save')),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final title = ctrl.text.trim();
    if (title.isEmpty) return;
    try {
      await _svc.renameGroup(widget.conversationId, title);
      if (!mounted) return;
      setState(() => _group = {...?_group, 'title': title});
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(t('group.inviteFailed', {'e': '$e'}))));
    }
  }

  Future<void> _removeMember(Map<String, dynamic> m) async {
    final nick = m['nickname'] as String;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(t('group.removeMember')),
        content: Text(t('group.removeConfirm', {'nick': nick})),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(t('group.cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(t('group.remove')),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    try {
      await _svc.removeGroupMember(
          widget.conversationId, m['uid'] as String);
      await _loadMembers();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(t('group.inviteFailed', {'e': '$e'}))));
    }
  }

  Future<void> _leaveGroup() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(t('group.leave')),
        content: Text(t('group.leaveConfirm')),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(t('group.cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(t('group.leaveAction')),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    try {
      await _svc.leaveGroup(widget.conversationId);
    } catch (_) {
      // Si el servidor ya no me cuenta como miembro, el efecto
      // buscado (salir) ya se cumplió.
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(t('group.left'))));
    Navigator.of(context).pop();
  }

  /// Mantener presionado un mensaje privado: UNA sola hoja con
  /// la fila de reacciones arriba (v1.36, solo mensajes de texto
  /// ya guardados) y debajo las acciones de siempre — copiar el
  /// texto ORIGINAL y traducirlo al idioma del perfil (o volver
  /// al original), igual que en las salas. Las reacciones no
  /// tocan ni el copiado ni la traducción.
  Future<void> _translateMenu(Map<String, dynamic> m) async {
    final id = m['id'] as int;
    final body = m['body'] as String? ?? '';
    final has = _translations.containsKey(id);
    final canReact = m['kind'] == 'text' && id > 0;
    final action = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (sheetCtx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (canReact) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 2, 16, 0),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(t('dm.react'),
                      style: TextStyle(
                          fontSize: 12.5,
                          color: Theme.of(sheetCtx)
                              .colorScheme
                              .onSurfaceVariant)),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    for (final e in OnechatService.dmReactionEmojis)
                      _reactionButton(sheetCtx, id, e),
                  ],
                ),
              ),
              const Divider(height: 1),
            ],
            ListTile(
              leading: const Icon(Icons.content_copy),
              title: Text(t('chat.copy')),
              onTap: () => Navigator.pop(sheetCtx, 'copy'),
            ),
            ListTile(
              leading: const Icon(Icons.translate),
              title:
                  Text(has ? t('chat.showOriginal') : t('chat.translate')),
              onTap: () => Navigator.pop(sheetCtx, 'go'),
            ),
          ],
        ),
      ),
    );
    if (action != null && action.startsWith('react:')) {
      await _react(id, action.substring('react:'.length));
      return;
    }
    if (action == 'copy') {
      await fservices.Clipboard.setData(
          fservices.ClipboardData(text: body));
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(t('chat.copied'))),
        );
      }
      return;
    }
    if (action != 'go' || !mounted) return;
    if (has) {
      setState(() => _translations.remove(id));
      return;
    }
    try {
      final r = await _svc.translateText(body);
      if (!mounted) return;
      final detected = r['detected'] as String? ?? '';
      if (detected == appLanguage.value) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(t('chat.alreadyYourLanguage'))),
        );
        return;
      }
      final translated = r['translated'] as String? ?? '';
      if (translated.isEmpty) throw Exception('empty');
      setState(() => _translations[id] = translated);
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(t('chat.translateFailed'))),
      );
    }
  }

  /// Mi reacción actual a un mensaje (null si no reaccioné).
  String? _myReaction(int messageId) {
    final list = _reactions[messageId];
    if (list == null) return null;
    for (final r in list) {
      if (r['uid'] == _svc.myUid) return r['emoji'] as String?;
    }
    return null;
  }

  /// Un emoji del selector de la hoja de mensaje; el mío se
  /// pinta destacado. Al tocarlo, la hoja se cierra con el
  /// código «react:» seguido del emoji, y _translateMenu
  /// aplica el toggle.
  Widget _reactionButton(BuildContext ctx, int messageId, String emoji) {
    final mine = _myReaction(messageId) == emoji;
    return InkWell(
      borderRadius: BorderRadius.circular(24),
      onTap: () => Navigator.pop(ctx, 'react:$emoji'),
      child: Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: mine
              ? Theme.of(ctx).colorScheme.primaryContainer
              : Colors.transparent,
          shape: BoxShape.circle,
        ),
        child: Text(emoji, style: const TextStyle(fontSize: 26)),
      ),
    );
  }

  /// Carga las reacciones de los mensajes ya traídos.
  Future<void> _loadReactions() async {
    final map = await _svc
        .fetchDmReactions(_knownIds.where((i) => i > 0).toList());
    if (!mounted) return;
    setState(() {
      _reactions
        ..clear()
        ..addAll(map);
    });
  }

  /// Recarga las reacciones de UN mensaje (al reconciliar si
  /// un toggle optimista falló contra el servidor).
  Future<void> _refreshReactionsFor(int messageId) async {
    final map = await _svc.fetchDmReactions([messageId]);
    if (!mounted) return;
    setState(() {
      final rows = map[messageId];
      if (rows == null || rows.isEmpty) {
        _reactions.remove(messageId);
      } else {
        _reactions[messageId] = rows;
      }
    });
  }

  /// Aplica el toggle de mi reacción con pintado optimista: la
  /// vista se mueve al toque y el eco en tiempo real la
  /// reconcilia con la fila real del servidor.
  Future<void> _react(int messageId, String emoji) async {
    setState(() {
      final list =
          List<Map<String, dynamic>>.from(_reactions[messageId] ?? []);
      final i = list.indexWhere((r) => r['uid'] == _svc.myUid);
      if (i >= 0 && list[i]['emoji'] == emoji) {
        list.removeAt(i);
      } else if (i >= 0) {
        list[i] = {...list[i], 'emoji': emoji};
      } else {
        list.add(
            {'message_id': messageId, 'uid': _svc.myUid, 'emoji': emoji});
      }
      if (list.isEmpty) {
        _reactions.remove(messageId);
      } else {
        _reactions[messageId] = list;
      }
    });
    try {
      await _svc.toggleDmReaction(messageId, emoji);
    } catch (_) {
      _refreshReactionsFor(messageId);
    }
  }

  /// Aplica un cambio en vivo de dm_reactions al mapa local.
  /// En los borrados, filaAnterior solo trae el id de la fila:
  /// se busca en qué mensaje estaba y se quita de ahí.
  void _applyReactionEvent(PostgresChangeEvent event,
      Map<String, dynamic> newRow, Map<String, dynamic> oldRow) {
    if (!mounted) return;
    setState(() {
      if (event == PostgresChangeEvent.delete) {
        final rid = oldRow['id'];
        for (final list in _reactions.values) {
          list.removeWhere((r) => r['id'] == rid);
        }
        _reactions.removeWhere((_, v) => v.isEmpty);
        return;
      }
      final mid = newRow['message_id'];
      if (mid is! int || !_knownIds.contains(mid)) return;
      final list =
          List<Map<String, dynamic>>.from(_reactions[mid] ?? []);
      list.removeWhere((r) => r['uid'] == newRow['uid']);
      list.add(newRow);
      _reactions[mid] = list;
    });
  }

  /// Chips compactos bajo un mensaje: emoji (+ conteo si hay
  /// más de una del mismo tipo), con mi reacción destacada.
  /// Tocar un chip aplica el mismo toggle: si es mi reacción,
  /// la quita; si es otra, pasa a ser la mía.
  Widget _reactionChips(int messageId) {
    final list = _reactions[messageId]!;
    final counts = <String, int>{};
    for (final r in list) {
      final e = r['emoji'] as String;
      counts[e] = (counts[e] ?? 0) + 1;
    }
    final mine = _myReaction(messageId);
    return Padding(
      padding: const EdgeInsets.only(top: 3),
      child: Wrap(
        spacing: 5,
        children: [
          for (final e in OnechatService.dmReactionEmojis)
            if (counts[e] != null)
              GestureDetector(
                onTap: () => _react(messageId, e),
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                  decoration: BoxDecoration(
                    color: mine == e
                        ? Theme.of(context).colorScheme.primaryContainer
                        : Theme.of(context)
                            .colorScheme
                            .surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    counts[e]! > 1 ? '$e ${counts[e]}' : e,
                    style: const TextStyle(fontSize: 12.5),
                  ),
                ),
              ),
        ],
      ),
    );
  }

  /// Sincronización de la presencia del privado. El
  /// encabezado se actualiza al instante; las líneas del hilo
  /// usan la máquina de estados con gracia: la primera
  /// sincronización es la foto inicial (sin líneas), la salida
  /// espera 8 s antes de pintarse y el regreso solo se pinta
  /// si la salida ya se había pintado.
  void _onDmPresence(List<Map<String, dynamic>> occupants) {
    if (!mounted) return;
    if (_isGroup) {
      // En un grupo no hay «el otro»: la cabecera muestra
      // cuántos miembros están en línea ahora mismo.
      setState(() => _onlineCount = occupants.length);
      return;
    }
    final online = occupants.any((o) => o['uid'] == _otherUid);
    setState(() => _otherOnline = online);
    if (_otherPresent == null) {
      _otherPresent = online;
      return;
    }
    if (online == _otherPresent) return;
    if (online) {
      _dmLeaveTimer?.cancel();
      _dmLeaveTimer = null;
      _otherPresent = true;
      if (_dmLeftLineShown) {
        _dmLeftLineShown = false;
        _appendDmSystemLine('join');
      }
    } else {
      _otherPresent = false;
      _dmLeaveTimer?.cancel();
      _dmLeaveTimer = Timer(const Duration(seconds: 8), () {
        _dmLeaveTimer = null;
        if (!mounted || _otherPresent != false) return;
        _dmLeftLineShown = true;
        _appendDmSystemLine('leave');
      });
    }
  }

  /// Línea de sistema LOCAL del privado (no se guarda en la
  /// base): conexión/desconexión del otro, con el mismo estilo
  /// discreto de las salas. El cuerpo va vacío y el código en
  /// '_local_system', para que nunca choque con el reemplazo
  /// del eco de mis mensajes ni con reacciones/copia/traducción
  /// (que solo actúan sobre mensajes reales de texto).
  void _appendDmSystemLine(String code) {
    setState(() {
      _messages.add({
        'id': -DateTime.now().microsecondsSinceEpoch,
        'conversation_id': widget.conversationId,
        'sender_uid': _otherUid,
        'body': '',
        'kind': 'system',
        '_local_system': code,
      });
    });
    _jumpToBottom();
  }

  void _jumpToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.jumpTo(_scroll.position.maxScrollExtent);
      }
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _cineTicker?.cancel();
    _dmLeaveTimer?.cancel();
    final pch = _dmPresenceChannel;
    if (pch != null) _svc.unsubscribe(pch);
    final cc = _cineChannel;
    if (cc != null) _svc.unsubscribe(cc);
    final cvc = _cineConvChannel;
    if (cvc != null) _svc.unsubscribe(cvc);
    final ch = _channel;
    if (ch != null) _svc.unsubscribe(ch);
    final rch = _reactionsChannel;
    if (rch != null) _svc.unsubscribe(rch);
    final gch = _gameChannel;
    if (gch != null) _svc.unsubscribe(gch);
    _input.dispose();
    _scroll.dispose();
    _shakeCtrl.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final text = _input.text.trim();
    if (text.isEmpty || _sending) return;
    _input.clear();
    final temp = <String, dynamic>{
      'id': -DateTime.now().microsecondsSinceEpoch,
      'conversation_id': widget.conversationId,
      'sender_uid': _svc.myUid,
      'body': text,
      'kind': 'text',
    };
    setState(() {
      _messages.add(temp);
      _sending = true;
    });
    _jumpToBottom();
    try {
      final inserted = _isGroup
          ? await _svc.sendGroupMessage(
              conversationId: widget.conversationId,
              recipientUids: _otherMemberUids,
              body: text,
            )
          : await _svc.sendDirectMessage(
              conversationId: widget.conversationId,
              otherUid: _otherUid,
              body: text,
            );
      if (_soundOn) playSound('send');
      final realId = inserted['id'];
      if (realId is int) _knownIds.add(realId);
      if (!mounted) return;
      setState(() {
        // Si el eco en tiempo real llegó antes que la respuesta del
        // servidor, la fila real ya está en la lista: se quita el
        // temporal en vez de reemplazarlo (sin esto, el emisor veía
        // su propio mensaje duplicado, a veces sí y a veces no).
        final dup = _messages
            .indexWhere((m) => m['id'] == realId && !identical(m, temp));
        if (dup >= 0) {
          _messages.remove(temp);
        } else {
          final i = _messages.indexOf(temp);
          if (i >= 0) _messages[i] = inserted;
        }
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _messages.remove(temp));
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
            content: Text('$e'.contains('dm_closed')
                ? t('chat.dmClosed')
                : t('chat.sendFailed', {'e': '$e'}))),
      );
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _loadGame() async {
    _loadVsRecord();
    final g = await _svc.fetchPairGame(_otherUid);
    if (!mounted) return;
    if (g == null || g['status'] == 'declined' ||
        _dismissedGames.contains(g['id'])) {
      if (_game != null) setState(() => _game = null);
      return;
    }
    setState(() => _game = g);
    _subscribeGame(g['id'] as String);
  }

  void _subscribeGame(String gameId) {
    if (_gameChannel != null) return;
    _gameChannel = _svc.subscribeGame(gameId, (row) {
      if (!mounted) return;
      final justFinished =
          row['status'] == 'finished' && _game?['status'] != 'finished';
      setState(() => _game = {...?_game, ...row});
      if (justFinished) {
        _loadVsRecord();
        // Logros en tiempo real: la partida pudo dar una
        // victoria («Primer Gato» / «Campeón del Gato»).
        maybeCelebrateAchievementsNow(_svc, context);
      }
    });
  }

  /// Récord vs contra esta persona (v1.26): se carga al abrir el
  /// privado y cada vez que termina una partida.
  Future<void> _loadVsRecord() async {
    final r = await _svc.gameRecordVs(_otherUid);
    if (mounted) setState(() => _vsRecord = r);
  }

  Widget _vsLine() {
    final r = _vsRecord;
    if (r == null) return const SizedBox.shrink();
    final total = r['wins']! + r['losses']! + r['draws']!;
    if (total == 0) return const SizedBox.shrink();
    return Text(
      t('game.vsScore', {
        'nick': widget.other['nickname'] as String,
        'w': '${r['wins']}',
        'l': '${r['losses']}',
        'd': r['draws'].toString(),
      }),
      style: TextStyle(
          fontSize: 12.5,
          color: Theme.of(context).colorScheme.onSurfaceVariant),
    );
  }

  Future<void> _refreshGame() async {
    final id = _game?['id'] as String?;
    if (id == null) return;
    final g = await _svc.fetchGameById(id);
    if (!mounted || g == null) return;
    if (g['status'] == 'declined') {
      setState(() => _game = null);
    } else {
      setState(() => _game = g);
    }
  }

  Future<void> _invite() async {
    setState(() => _gameBusy = true);
    try {
      final id = await _svc.inviteGame(_otherUid);
      if (id != null) {
        final g = await _svc.fetchGameById(id);
        if (mounted && g != null) {
          setState(() => _game = g);
          _subscribeGame(id);
        }
      }
    } finally {
      if (mounted) setState(() => _gameBusy = false);
    }
  }

  Future<void> _respond(bool accept) async {
    final id = _game?['id'] as String?;
    if (id == null) return;
    setState(() => _gameBusy = true);
    try {
      await _svc.respondGame(id, accept);
      await _refreshGame();
    } finally {
      if (mounted) setState(() => _gameBusy = false);
    }
  }

  Future<void> _move(int cell) async {
    final g = _game;
    if (g == null || _gameBusy) return;
    if (g['turn_uid'] != _svc.myUid) return;
    setState(() => _gameBusy = true);
    try {
      final r = await _svc.moveGame(g['id'] as String, cell);
      if (r != null) await _refreshGame();
    } finally {
      if (mounted) setState(() => _gameBusy = false);
    }
  }

  Future<void> _resign() async {
    final id = _game?['id'] as String?;
    if (id == null) return;
    await _svc.resignGame(id);
    await _refreshGame();
  }

  // ---------- Cine juntos Premium (punto 17) ----------

  /// Posición actual del video según el estado compartido:
  /// la posición guardada más lo transcurrido si está sonando.
  double _cinePosition() {
    final c = _cine;
    if (c == null) return 0;
    final base = (c['position_sec'] as num?)?.toDouble() ?? 0;
    if (c['play_state'] != 'playing') return base;
    final upd = DateTime.tryParse(c['updated_at'] as String? ?? '');
    if (upd == null) return base;
    final elapsed =
        DateTime.now().toUtc().difference(upd).inMilliseconds / 1000.0;
    return base + (elapsed > 0 ? elapsed : 0);
  }

  String _cineClock() {
    final s = _cinePosition().floor();
    final mm = (s ~/ 60).toString().padLeft(2, '0');
    final ss = (s % 60).toString().padLeft(2, '0');
    return '$mm:$ss';
  }

  void _setCine(Map<String, dynamic>? session) {
    _cineTicker?.cancel();
    _cineTicker = null;
    if (session == null || session['id'] != _cine?['id']) {
      _cineSoundOn = false;
    }
    setState(() => _cine = session);
    if (session != null &&
        session['status'] == 'active' &&
        _cinePrimedFor != session['id']) {
      // Recién activada (o recién abierta a media sesión): el
      // reproductor parte solo desde 0; hay que llevarlo a la
      // posición compartida en cuanto carga.
      _cinePrimedFor = session['id'] as String;
      final id = _cinePrimedFor!;
      Future.delayed(const Duration(milliseconds: 1400), () {
        if (!mounted || _cine?['id'] != id) return;
        cineCommand(id, 'seekTo', _cinePosition());
        cineCommand(id,
            _cine?['play_state'] == 'playing' ? 'playVideo' : 'pauseVideo');
      });
    }
    if (session != null && session['status'] == 'active') {
      // Toques sobre el video: el primero activa el sonido; los
      // siguientes pausan/reanudan para ambos.
      final sid = session['id'] as String;
      setCineTapHandler(sid, () {
        if (!mounted || _cine?['id'] != sid) return;
        if (!_cineSoundOn) {
          _enableCineSound(sid);
        } else if (!_cineBusy) {
          _cineTogglePlay();
        }
      });
      // Reloj de la posición mientras suena (solo redibuja).
      _cineTicker = Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted && _cine?['play_state'] == 'playing') {
          setState(() {});
        }
      });
    }
  }

  Future<void> _loadCine() async {
    final s = await _svc.fetchConversationCine(widget.conversationId);
    if (!mounted) return;
    if (s == null) {
      if (_cine != null) _setCine(null);
      return;
    }
    _setCine(s);
    _subscribeCine(s['id'] as String);
  }

  void _subscribeCine(String sessionId) {
    if (_cineChannel != null) return;
    _cineChannel = _svc.subscribeCine(sessionId, (row) {
      if (!mounted) return;
      final status = row['status'] as String?;
      if (status == 'ended' || status == 'declined') {
        final ch = _cineChannel;
        _cineChannel = null;
        if (ch != null) _svc.unsubscribe(ch);
        _setCine(null);
        return;
      }
      final wasActive = _cine?['status'] == 'active';
      final justActivated = status == 'active' && !wasActive;
      _setCine({...?_cine, ...row});
      // Logros en tiempo real: la sesión de Cine que pasa a
      // activa suma para «Cinéfilo» (anfitrión e invitado).
      if (justActivated) {
        maybeCelebrateAchievementsNow(_svc, context);
      }
      // Si el cambio lo hizo la otra persona, mi reproductor
      // obedece: salta a la posición compartida y suena o pausa.
      if (row['updated_by'] != _svc.myUid &&
          (status == 'active' || wasActive)) {
        final target = _cinePosition();
        cineCommand(sessionId, 'seekTo', target);
        cineCommand(sessionId,
            row['play_state'] == 'playing' ? 'playVideo' : 'pauseVideo');
      }
    });
  }

  Future<void> _inviteCine() async {
    final me = widget.myProfile;
    // Cine juntos libre en el Early (v1.45): puede abrir
    // sesión cualquier cuenta registrada; el servidor tiene
    // la última palabra (flag app_policy.cine_free_all).
    final canHost = me['is_premium'] == true ||
        me['global_role'] == 'owner' ||
        me['global_role'] == 'staff' ||
        me['is_guest'] != true;
    if (!canHost) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(t('cine.premiumOnly'))),
      );
      return;
    }
    final ctrl = TextEditingController();
    final action = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(t('cine.inviteTitle')),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            FilledButton.icon(
              onPressed: () => Navigator.pop(ctx, 'CATALOG'),
              icon: const Icon(Icons.movie_outlined, size: 19),
              label: Text(t('cine.catalog')),
            ),
            const SizedBox(height: 14),
            Text(t('cine.orLink'),
                style: TextStyle(
                    fontSize: 13,
                    color: Theme.of(ctx).colorScheme.onSurfaceVariant)),
            const SizedBox(height: 6),
            TextField(
              controller: ctrl,
              decoration: InputDecoration(hintText: t('cine.linkHint')),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(t('cine.cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, 'SEND'),
            child: Text(t('cine.sendInvite')),
          ),
        ],
      ),
    );
    if (!mounted) return;
    if (action == 'CATALOG') {
      final picked = await Navigator.of(context).push<String>(
        MaterialPageRoute(builder: (_) => const CineCatalogPage()),
      );
      if (picked != null && mounted) {
        await _inviteCineWithId(picked);
      }
      return;
    }
    if (action != 'SEND') return;
    final videoId = youtubeIdFromText(ctrl.text.trim());
    if (videoId == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(t('cine.invalidLink'))),
      );
      return;
    }
    await _inviteCineWithId(videoId);
  }

  Future<void> _inviteCineWithId(String videoId) async {
    setState(() => _cineBusy = true);
    try {
      final id =
          await _svc.inviteCine(widget.conversationId, _otherUid, videoId);
      if (!mounted) return;
      if (id == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(t('cine.inviteFailed'))),
        );
        return;
      }
      final s = await _svc.fetchCineById(id);
      if (mounted && s != null) {
        _setCine(s);
        _subscribeCine(id);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(t('cine.inviteSent'))),
        );
      }
    } finally {
      if (mounted) setState(() => _cineBusy = false);
    }
  }

  Future<void> _respondCine(bool accept) async {
    final id = _cine?['id'] as String?;
    if (id == null) return;
    setState(() => _cineBusy = true);
    try {
      await _svc.respondCine(id, accept);
      var s = await _svc.fetchCineById(id);
      if (!mounted) return;
      if (s != null && accept && s['status'] == 'active') {
        // Al aceptar, el video ARRANCA SOLO en los dos teléfonos
        // (en silencio; el sonido se activa con un toque): el
        // estado compartido parte en «playing» desde 0.
        await _svc.controlCine(id, 'playing', 0);
        s = await _svc.fetchCineById(id);
        if (!mounted) return;
      }
      if (s == null ||
          s['status'] == 'declined' ||
          s['status'] == 'ended') {
        _setCine(null);
      } else {
        _setCine(s);
        // Logros en tiempo real: si al responder la sesión
        // quedó activa, suma para «Cinéfilo» en el momento
        // (la suscripción también lo detecta; el candado y
        // el freno evitan el doble disparo).
        if (accept && s['status'] == 'active') {
          maybeCelebrateAchievementsNow(_svc, context);
        }
      }
    } finally {
      if (mounted) setState(() => _cineBusy = false);
    }
  }

  /// Chip «Activar sonido»: desmutea (gesto del usuario en su
  /// propio teléfono, lo que el navegador exige) y re-sincroniza
  /// al segundo compartido.
  void _enableCineSound(String id) {
    cineCommand(id, 'unMute');
    cineCommand(id, 'seekTo', _cinePosition());
    if (_cine?['play_state'] == 'playing') {
      cineCommand(id, 'playVideo');
    }
    setState(() => _cineSoundOn = true);
  }

  Future<void> _endCine() async {
    final id = _cine?['id'] as String?;
    if (id == null) return;
    await _svc.endCine(id);
    if (mounted) _setCine(null);
  }

  Future<void> _cineTogglePlay() async {
    final c = _cine;
    if (c == null || _cineBusy) return;
    final id = c['id'] as String;
    final playing = c['play_state'] == 'playing';
    final pos = _cinePosition();
    // Mi reproductor responde al instante; el estado compartido
    // lleva el cambio al otro lado.
    if (playing) {
      cineCommand(id, 'pauseVideo');
    } else {
      cineCommand(id, 'seekTo', pos);
      cineCommand(id, 'playVideo');
    }
    setState(() => _cineBusy = true);
    try {
      await _svc.controlCine(id, playing ? 'paused' : 'playing', pos);
    } finally {
      if (mounted) setState(() => _cineBusy = false);
    }
  }

  Future<void> _cineSeek(double delta) async {
    final c = _cine;
    if (c == null || _cineBusy) return;
    final id = c['id'] as String;
    var pos = _cinePosition() + delta;
    if (pos < 0) pos = 0;
    cineCommand(id, 'seekTo', pos);
    setState(() => _cineBusy = true);
    try {
      await _svc.controlCine(
          id, c['play_state'] as String? ?? 'paused', pos);
    } finally {
      if (mounted) setState(() => _cineBusy = false);
    }
  }

  Widget _cineArea() {
    final otherNick = widget.other['nickname'] as String;
    final c = _cine;
    if (c == null) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
        child: Align(
          alignment: Alignment.centerLeft,
          child: OutlinedButton.icon(
            onPressed: _cineBusy ? null : _inviteCine,
            icon: const Icon(Icons.movie_outlined, size: 18),
            label: Text(t('cine.button')),
          ),
        ),
      );
    }
    final me = _svc.myUid;
    final iAmHost = c['host_uid'] == me;
    final status = c['status'] as String;
    final videoId = c['video_id'] as String;
    if (status == 'invited') {
      final header = Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: Image.network(
              'https://i.ytimg.com/vi/$videoId/hqdefault.jpg',
              height: 90,
              fit: BoxFit.cover,
              errorBuilder: (_, __, ___) => const SizedBox(height: 90),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            iAmHost
                ? t('cine.waiting', {'nick': otherNick})
                : t('cine.invitedBy', {'nick': otherNick}),
            style: const TextStyle(fontWeight: FontWeight.bold),
            textAlign: TextAlign.center,
          ),
        ],
      );
      final actions = iAmHost
          ? [
              _gameButton(
                  t('cine.cancel'), _cineBusy ? null : () => _respondCine(false)),
            ]
          : [
              _gameButton(
                  t('cine.accept'), _cineBusy ? null : () => _respondCine(true),
                  primary: true),
              const SizedBox(width: 8),
              _gameButton(t('cine.decline'),
                  _cineBusy ? null : () => _respondCine(false)),
            ];
      return _gameCard(header, actions, null);
    }
    // Activa: reproductor + controles compartidos.
    final playing = c['play_state'] == 'playing';
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 6, 12, 0),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              const Icon(Icons.movie, size: 18),
              const SizedBox(width: 6),
              Expanded(
                child: Text(t('cine.watchingWith', {'nick': otherNick}),
                    style: const TextStyle(fontWeight: FontWeight.bold)),
              ),
              TextButton(
                onPressed: _endCine,
                child: Text(t('cine.end')),
              ),
            ],
          ),
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: Stack(
              children: [
                cinePlayer(c['id'] as String, videoId),
                // Capa web real sobre el iframe: recibe TODOS los
                // toques (los widgets del lienzo no los reciben
                // sobre un iframe). Así ni el botón rojo ni el
                // botón «Ver en YouTube» se pueden apretar: el
                // primer toque activa el sonido y los demás
                // pausan/reanudan para ambos.
                Positioned.fill(
                  child: cineTapOverlay(c['id'] as String),
                ),
                if (!_cineSoundOn)
                  // El botón de sonido, en el CENTRO del
                  // reproductor, donde iría el botón rojo de
                  // YouTube (es solo visual: el toque lo recibe
                  // la capa completa).
                  Positioned.fill(
                    child: IgnorePointer(
                      child: Center(
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 20, vertical: 12),
                          decoration: BoxDecoration(
                            color: Colors.black87,
                            borderRadius: BorderRadius.circular(28),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(Icons.volume_up,
                                  size: 22, color: Colors.white),
                              const SizedBox(width: 8),
                              Text(t('cine.enableSound'),
                                  style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 16,
                                      fontWeight: FontWeight.bold)),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 6),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              IconButton(
                onPressed: _cineBusy ? null : () => _cineSeek(-10),
                icon: const Icon(Icons.replay_10),
              ),
              IconButton.filled(
                onPressed: _cineBusy ? null : _cineTogglePlay,
                icon: Icon(playing ? Icons.pause : Icons.play_arrow),
              ),
              IconButton(
                onPressed: _cineBusy ? null : () => _cineSeek(10),
                icon: const Icon(Icons.forward_10),
              ),
              const SizedBox(width: 8),
              Text(_cineClock()),
            ],
          ),
        ],
      ),
    );
  }

  Widget _gameArea() {
    final g = _game;
    final otherNick = widget.other['nickname'] as String;
    if (g == null) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton.icon(
                onPressed: _gameBusy ? null : _invite,
                icon: const Icon(Icons.grid_3x3, size: 18),
                label: Text(t('game.play')),
              ),
            ),
            if (_vsRecord != null) ...[
              const SizedBox(height: 4),
              _vsLine(),
            ],
          ],
        ),
      );
    }
    final me = _svc.myUid;
    final iAmA = g['player_a'] == me;
    final myMark = iAmA ? 'X' : 'O';
    final status = g['status'] as String;
    final board = (g['state']?['board'] as List?) ?? const [];
    Widget header;
    List<Widget> actions = [];
    if (status == 'invited') {
      if (iAmA) {
        header = Text(t('game.waiting'));
        actions = [
          _gameButton(
              t('game.cancel'), _gameBusy ? null : () => _respond(false)),
        ];
      } else {
        header = Text(t('game.invitedYou', {'nick': otherNick}),
            style: const TextStyle(fontWeight: FontWeight.bold));
        actions = [
          _gameButton(
              t('game.accept'), _gameBusy ? null : () => _respond(true),
              primary: true),
          const SizedBox(width: 8),
          _gameButton(
              t('game.decline'), _gameBusy ? null : () => _respond(false)),
        ];
      }
      return _gameCard(header, actions, null);
    }
    if (status == 'active') {
      final myTurn = g['turn_uid'] == me;
      header = Text(
        myTurn
            ? '${t('game.yourTurn')} · ${t('game.youAre', {'mark': myMark})}'
            : t('game.theirTurn', {'nick': otherNick}),
        style: const TextStyle(fontWeight: FontWeight.bold),
      );
      actions = [
        _gameButton(t('game.resign'), _gameBusy ? null : _resign),
      ];
      return _gameCard(header, actions, board);
    }
    // finished
    final winner = g['winner_uid'] as String?;
    final result = winner == null
        ? t('game.draw')
        : winner == me
            ? t('game.youWon')
            : t('game.theyWon', {'nick': otherNick});
    header = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(result,
            style: const TextStyle(
                fontWeight: FontWeight.bold, color: OneChatColors.primary)),
        if (_vsRecord != null) ...[
          const SizedBox(height: 3),
          _vsLine(),
        ],
      ],
    );
    actions = [
      _gameButton(t('game.rematch'), _gameBusy ? null : _invite,
          primary: true),
      const SizedBox(width: 8),
      _gameButton(t('game.close'), () => setState(() {
        _dismissedGames.add(g['id'] as String);
        _game = null;
      })),
    ];
    return _gameCard(header, actions, board);
  }

  Widget _gameButton(String label, VoidCallback? onTap,
      {bool primary = false}) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(20),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 9),
        decoration: BoxDecoration(
          color: primary ? OneChatColors.primary : Colors.transparent,
          border: Border.all(color: OneChatColors.primary),
          borderRadius: BorderRadius.circular(20),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontWeight: FontWeight.bold,
            color: primary ? Colors.white : OneChatColors.primary,
          ),
        ),
      ),
    );
  }

  Widget _gameCard(Widget header, List<Widget> actions, List? board) {
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 6, 12, 0),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          header,
          if (board != null) ...[
            const SizedBox(height: 8),
            SizedBox(
              width: 168,
              child: GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                gridDelegate:
                    const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 3,
                  crossAxisSpacing: 4,
                  mainAxisSpacing: 4,
                ),
                itemCount: 9,
                itemBuilder: (context, i) {
                  final v = i < board.length ? board[i] : null;
                  final g = _game!;
                  final canTap = v == null &&
                      g['status'] == 'active' &&
                      g['turn_uid'] == _svc.myUid &&
                      !_gameBusy;
                  return InkWell(
                    onTap: canTap ? () => _move(i) : null,
                    child: Container(
                      decoration: BoxDecoration(
                        color: Theme.of(context).colorScheme.surface,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      alignment: Alignment.center,
                      child: Text(
                        v?.toString() ?? '',
                        style: TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.w800,
                          color: v == 'X'
                              ? OneChatColors.primary
                              : OneChatColors.secondary,
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
          const SizedBox(height: 6),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: actions,
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final otherNick = widget.other['nickname'] as String;
    return Scaffold(
      appBar: AppBar(
        title: _isGroup
            ? InkWell(
                onTap: _showMembers,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(_groupTitle),
                    Text(
                      _onlineCount == null
                          ? t('group.membersCount',
                              {'n': '${_members.length}'})
                          : t('group.membersOnline', {
                              'n': '${_members.length}',
                              'm': '$_onlineCount',
                            }),
                      style: const TextStyle(fontSize: 12),
                    ),
                  ],
                ),
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(otherNick,
                      style: TextStyle(
                          color: nickColor(
                              widget.other['nickname_color'] as String?))),
                  // Estado en vivo del otro (presencia del privado):
                  // antes de la primera sincronización se mantiene el
                  // rótulo genérico; después, punto + En línea /
                  // Desconectado, sin gracia (es solo el encabezado).
                  if (_otherOnline == null)
                    Text(t('dm.privateChat'),
                        style: const TextStyle(fontSize: 12))
                  else
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 8,
                          height: 8,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: _otherOnline!
                                ? const Color(0xFF43D17C)
                                : Colors.grey,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          _otherOnline!
                              ? t('dm.online')
                              : t('dm.offline'),
                          style: const TextStyle(fontSize: 12),
                        ),
                      ],
                    ),
                ],
              ),
        actions: [
          if (_isGroup)
            IconButton(
              onPressed: _showMembers,
              icon: const Icon(Icons.groups),
              tooltip: t('group.members'),
            ),
          IconButton(
            onPressed: _inviteToConversation,
            icon: const Icon(Icons.person_add),
            tooltip: t('group.inviteToConversation'),
          ),
        ],
      ),
      body: Stack(
        children: [
          AnimatedBuilder(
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
            child: Column(
            children: [
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _messages.isEmpty
                    ? Center(
                        child: Text(_isGroup
                            ? t('group.greeting')
                            : t('dm.greeting', {'nick': otherNick})))
                    : ListView.builder(
                        controller: _scroll,
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 10),
                        itemCount: _messages.length,
                        itemBuilder: (context, i) {
                          final m = _messages[i];
                          if (m['kind'] == 'system') {
                            // Dos orígenes: la línea LOCAL de
                            // presencia del 1:1 (clave
                            // '_local_system', sin guardar) y los
                            // mensajes de sistema DEL GRUPO que
                            // inserta el servidor (v1.38).
                            final String sysText;
                            if (m['_local_system'] != null) {
                              sysText = t(
                                  m['_local_system'] == 'join'
                                      ? 'chat.systemJoined'
                                      : 'chat.systemLeft',
                                  {'nick': otherNick});
                            } else {
                              sysText = groupSystemText(
                                    m,
                                    (uid) =>
                                        _senderProfile(uid)?['nickname']
                                            as String? ??
                                        '···',
                                  ) ??
                                  '';
                            }
                            return Padding(
                              padding:
                                  const EdgeInsets.symmetric(vertical: 5),
                              child: Center(
                                child: Text(
                                  sysText,
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    fontStyle: FontStyle.italic,
                                    color: Theme.of(context)
                                        .colorScheme
                                        .onSurfaceVariant,
                                  ),
                                ),
                              ),
                            );
                          }
                          if (m['kind'] == 'nudge') {
                            final mineN = m['sender_uid'] == _svc.myUid;
                            // En grupo, el zumbido recibido nombra
                            // a su autor y el enviado va al grupo.
                            final nudgeTarget = _isGroup
                                ? _groupTitle
                                : otherNick;
                            final nudgeSender = _isGroup
                                ? (_senderProfile(
                                            m['sender_uid'] as String)
                                        ?['nickname'] as String? ??
                                    '···')
                                : otherNick;
                            return Padding(
                              padding:
                                  const EdgeInsets.symmetric(vertical: 6),
                              child: Center(
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 12, vertical: 5),
                                  decoration: BoxDecoration(
                                    color: Theme.of(context)
                                        .colorScheme
                                        .surfaceContainerHighest,
                                    borderRadius: BorderRadius.circular(20),
                                  ),
                                  child: Text(
                                    mineN
                                        ? t('dm.nudgeSent',
                                            {'nick': nudgeTarget})
                                        : t('dm.nudgeReceived',
                                            {'nick': nudgeSender}),
                                    style: TextStyle(
                                        fontSize: 12.5,
                                        color: Theme.of(context)
                                            .colorScheme
                                            .onSurfaceVariant),
                                  ),
                                ),
                              ),
                            );
                          }
                          final isMe = m['sender_uid'] == _svc.myUid;
                          // En grupo cada mensaje nombra a SU
                          // autor (miembro), no a «el otro».
                          final senderP = _isGroup && !isMe
                              ? _senderProfile(m['sender_uid'] as String)
                              : null;
                          final nick = isMe
                              ? widget.myProfile['nickname'] as String
                              : _isGroup
                                  ? (senderP?['nickname'] as String? ??
                                      '···')
                                  : otherNick;
                          final colorHex = isMe
                              ? widget.myProfile['nickname_color'] as String?
                              : _isGroup
                                  ? (senderP?['nickname_color']
                                      as String?)
                                  : widget.other['nickname_color']
                                      as String?;
                          return GestureDetector(
                            onLongPress: (m['kind'] == 'text' ||
                                    m['kind'] == 'voice')
                                ? () => _translateMenu(m)
                                : null,
                            child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 4),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                RichText(
                              text: TextSpan(
                                style: DefaultTextStyle.of(context).style,
                                children: [
                                  TextSpan(
                                    text: '$nick: ',
                                    style: TextStyle(
                                      fontWeight: FontWeight.bold,
                                      color: nickColor(colorHex),
                                    ),
                                  ),
                                  TextSpan(
                                      text: bodyWithoutYoutubeUrl(
                                          m['body'] as String? ?? '')),
                                  if (isMe)
                                    TextSpan(
                                      text: t('chat.youSuffix'),
                                      style: const TextStyle(
                                          fontSize: 11, color: Colors.grey),
                                    ),
                                  if (_translations[m['id']] != null)
                                    TextSpan(
                                      text:
                                          '\n🌐 ${_translations[m['id']]}',
                                      style: const TextStyle(
                                          fontSize: 13,
                                          fontStyle: FontStyle.italic,
                                          color: Colors.grey),
                                    ),
                                ],
                              ),
                            ),
                                if (youtubeIdFromText(
                                        m['body'] as String? ?? '') !=
                                    null)
                                  ConstrainedBox(
                                    constraints: const BoxConstraints(
                                        maxWidth: 340),
                                    child: YoutubeTitleLink(
                                        videoId: youtubeIdFromText(
                                            m['body'] as String)!,
                                        onPlay: (id) => setState(
                                            () => _floatVideo = id)),
                                  ),
                                if (m['kind'] == 'text' &&
                                    (_reactions[m['id']] ?? const [])
                                        .isNotEmpty)
                                  _reactionChips(m['id'] as int),
                              ],
                            ),
                          ),
                          );
                        },
                      ),
          ),
          // Gato y Cine juntos son de pareja: en grupos no van.
          if (!_isGroup) _gameArea(),
          if (!_isGroup) _cineArea(),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 6, 12, 10),
              child: Row(
                children: [
                  IconButton(
                    onPressed: _nudgeCooling ? null : _sendNudge,
                    icon: const Icon(Icons.vibration),
                    tooltip:
                        t(_isGroup ? 'group.nudgeToGroup' : 'dm.nudge'),
                  ),
                  const SizedBox(width: 2),
                  Expanded(
                    child: TextField(
                      controller: _input,
                      textInputAction: TextInputAction.send,
                      onSubmitted: (_) => _send(),
                      decoration: InputDecoration(
                        hintText: t('dm.hint'),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton.filled(
                    onPressed: _sending ? null : _send,
                    icon: const Icon(Icons.send),
                    tooltip: t('chat.sendTooltip'),
                  ),
                ],
              ),
            ),
          ),
            ],
            ),
          ),
          if (_floatVideo != null)
            FloatingVideoPlayer(
              videoId: _floatVideo!,
              onClose: () => setState(() => _floatVideo = null),
            ),
        ],
      ),
    );
  }
}

/// Selector de persona para invitar a un grupo (v1.38):
/// favoritos primero y buscador por nickname (el mismo
/// searchProfiles del panel). Devuelve el perfil elegido.
class _InvitePersonSheet extends StatefulWidget {
  const _InvitePersonSheet({required this.svc, required this.excludeUids});
  final OnechatService svc;
  final Set<String> excludeUids;

  @override
  State<_InvitePersonSheet> createState() => _InvitePersonSheetState();
}

class _InvitePersonSheetState extends State<_InvitePersonSheet> {
  final _search = TextEditingController();
  List<Map<String, dynamic>> _favorites = [];
  List<Map<String, dynamic>> _results = [];
  bool _searching = false;

  @override
  void initState() {
    super.initState();
    _loadFavorites();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _loadFavorites() async {
    final favs = await widget.svc.fetchFavoriteProfiles();
    if (!mounted) return;
    setState(() => _favorites = favs
        .where((p) => !widget.excludeUids.contains(p['uid']))
        .toList());
  }

  Future<void> _runSearch(String q) async {
    if (q.trim().length < 2) {
      setState(() => _results = []);
      return;
    }
    setState(() => _searching = true);
    final rows = await widget.svc.searchProfiles(q);
    if (!mounted) return;
    setState(() {
      _searching = false;
      _results = rows
          .where((p) => !widget.excludeUids.contains(p['uid']))
          .toList();
    });
  }

  Widget _row(Map<String, dynamic> p) {
    final nick = p['nickname'] as String? ?? '···';
    return ListTile(
      leading: CircleAvatar(
        backgroundColor: nickColor(p['nickname_color'] as String?),
        child: Text(nick.substring(0, 1).toUpperCase(),
            style: const TextStyle(
                color: Colors.black, fontWeight: FontWeight.bold)),
      ),
      title: Text(nick,
          style:
              TextStyle(color: nickColor(p['nickname_color'] as String?))),
      onTap: () => Navigator.pop(context, p),
    );
  }

  @override
  Widget build(BuildContext context) {
    final querying = _search.text.trim().length >= 2;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(
            bottom: MediaQuery.of(context).viewInsets.bottom),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
              child: Text(t('group.pickTitle'),
                  style: const TextStyle(
                      fontWeight: FontWeight.bold, fontSize: 16)),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: TextField(
                controller: _search,
                autofocus: true,
                decoration: InputDecoration(hintText: t('group.searchHint')),
                onChanged: _runSearch,
              ),
            ),
            if (_searching)
              const Padding(
                padding: EdgeInsets.all(16),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (querying)
              Flexible(
                child: _results.isEmpty
                    ? Padding(
                        padding: const EdgeInsets.all(16),
                        child: Text(t('group.noResults')),
                      )
                    : ListView(
                        shrinkWrap: true,
                        children: [for (final p in _results) _row(p)],
                      ),
              )
            else if (_favorites.isNotEmpty) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                child: Text(t('group.favorites'),
                    style: TextStyle(
                        fontSize: 12.5,
                        color: Theme.of(context)
                            .colorScheme
                            .onSurfaceVariant)),
              ),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  children: [for (final p in _favorites) _row(p)],
                ),
              ),
            ] else
              Padding(
                padding: const EdgeInsets.all(16),
                child: Text(t('group.noResults')),
              ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }
}
