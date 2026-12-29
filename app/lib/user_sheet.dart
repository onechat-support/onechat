import 'package:material_ui/material_ui.dart';

import 'achievements.dart';
import 'config.dart';
import 'report_pages.dart';
import 'services.dart';
import 'strings.dart';
import 'theme.dart';
import 'web_links.dart';

Color nickColor(String? hex) {
  if (hex == null || hex.length != 7 || !hex.startsWith('#')) {
    return OneChatColors.primary;
  }
  final v = int.tryParse(hex.substring(1), radix: 16);
  return v == null ? OneChatColors.primary : Color(0xFF000000 | v);
}

/// Iconos de rango junto al nickname (punto 4, designados por
/// Mario): dueño del chat y moderadores = placa de sheriff;
/// Staff = espadas ⚔️ (el set de iconos no trae espadas);
/// destacado vigente = manzana. El poder manda sobre el destacado.
List<Widget> rankIcons({
  required Map<String, dynamic>? profile,
  Map<String, dynamic>? member,
  bool isRoomOwner = false,
  double size = 15,
}) {
  final icons = <Widget>[];
  // Pastilla «BOT» de UNO, el bot anfitrión (v1.31): va primera
  // y es inconfundible — el bot siempre se identifica como bot.
  if (profile?['uid'] == AppConfig.botUid ||
      profile?['uid'] == AppConfig.novaUid) {
    icons.add(Container(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
      decoration: BoxDecoration(
        color: OneChatColors.primary,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text('BOT',
          style: TextStyle(
              fontSize: size - 4,
              fontWeight: FontWeight.bold,
              color: Colors.black)),
    ));
  }
  final role = profile?['global_role'] as String?;
  final memberRole = member?['role'] as String?;
  if (role == 'staff') {
    icons.add(Text('⚔️', style: TextStyle(fontSize: size - 1)));
  } else if (role == 'owner' ||
      role == 'moderator' ||
      isRoomOwner ||
      memberRole == 'owner' ||
      memberRole == 'moderator') {
    icons.add(Icon(Icons.local_police,
        size: size, color: OneChatColors.roomOwner));
  }
  final feat = member?['featured_until'] as String?;
  if (feat != null) {
    final until = DateTime.tryParse(feat);
    if (until != null && until.isAfter(DateTime.now())) {
      icons.add(Icon(Icons.apple,
          size: size, color: OneChatColors.favorite));
    }
  }
  return icons;
}

/// Ficha pública de un usuario: perfil mínimo + acciones sociales
/// (favorito, bloquear, reportar) y de la Etapa 2 (susurrar dentro
/// de la sala, mensaje privado 1:1).
Future<void> showUserSheet(
  BuildContext context, {
  required Map<String, dynamic> profile,
  String? roomId,
  void Function(Map<String, dynamic> profile)? onWhisper,
  void Function(Map<String, dynamic> profile)? onPrivateMessage,
  void Function(Map<String, dynamic> profile)? onMention,
  Map<String, dynamic>? memberInfo,
  bool canModerate = false,
  bool canManageRoles = false,
}) {
  return showModalBottomSheet(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (_) => _UserSheet(
      profile: profile,
      roomId: roomId,
      onWhisper: onWhisper,
      onPrivateMessage: onPrivateMessage,
      onMention: onMention,
      memberInfo: memberInfo,
      canModerate: canModerate,
      canManageRoles: canManageRoles,
    ),
  );
}

class _UserSheet extends StatefulWidget {
  const _UserSheet(
      {required this.profile,
      this.roomId,
      this.onWhisper,
      this.onPrivateMessage,
      this.onMention,
      this.memberInfo,
      this.canModerate = false,
      this.canManageRoles = false});
  final Map<String, dynamic> profile;
  final String? roomId;
  final void Function(Map<String, dynamic> profile)? onWhisper;
  final void Function(Map<String, dynamic> profile)? onPrivateMessage;
  final void Function(Map<String, dynamic> profile)? onMention;
  final Map<String, dynamic>? memberInfo;
  final bool canModerate;
  final bool canManageRoles;

  @override
  State<_UserSheet> createState() => _UserSheetState();
}

class _UserSheetState extends State<_UserSheet> {
  final _svc = OnechatService();
  bool? _isFav;
  bool _busy = false;
  Map<String, dynamic>? _member;
  Map<String, dynamic>? _lastConn;
  String _myRole = 'user';
  // Dueños actuales de la sala (rooms.owner_uid y, desde
  // v1.35, rooms.owner2_uid: hasta dos cupos): solo se
  // consultan cuando quien mira es el dueño global, para
  // ofrecer el nombramiento de dueño. _roomOwnerKnown
  // distingue «aún no cargó» de «cupo vacío» (uid nulo).
  String? _roomOwnerUid;
  String? _roomOwner2Uid;
  bool _roomOwnerKnown = false;
  List<Map<String, dynamic>> _bans = [];
  List<Map<String, dynamic>> _gallery = [];
  List<Map<String, dynamic>> _achievements = [];

  String get _uid => widget.profile['uid'] as String;
  bool get _isMe => _uid == _svc.myUid;

  @override
  void initState() {
    super.initState();
    // Galería del usuario: se muestra como carrusel en la
    // ficha (también la propia).
    _svc.galleryOf(_uid).then((rows) {
      if (mounted) setState(() => _gallery = rows);
    });
    // Logros ganados (v1.37): fila de medallas en la ficha.
    _svc.achievementsOf(_uid).then((rows) {
      if (mounted) setState(() => _achievements = rows);
    });
    if (!_isMe) {
      _svc.isFavorite(_uid).then((v) {
        if (mounted) setState(() => _isFav = v);
      });
      if (widget.roomId != null && widget.canModerate) {
        _svc.memberState(widget.roomId!, _uid).then((m) {
          if (mounted) setState(() => _member = m);
        });
      }
      // Última IP registrada: la base solo la entrega al
      // Staff global y al dueño (RLS); a los demás, null.
      _svc.lastConnection(_uid).then((c) {
        if (mounted) setState(() => _lastConn = c);
      });
      // Destierro: mi rol manda si la sección existe.
      _svc.myGlobalRole().then((r) {
        if (mounted) setState(() => _myRole = r);
        // Si soy el dueño global, resuelvo quiénes son hoy los
        // dueños de esta sala para poder ofrecer el nombramiento.
        if (r == 'owner' && widget.roomId != null) {
          _svc.fetchRoomById(widget.roomId!).then((room) {
            if (mounted) {
              setState(() {
                _roomOwnerUid = room?['owner_uid'] as String?;
                _roomOwner2Uid = room?['owner2_uid'] as String?;
                _roomOwnerKnown = true;
              });
            }
          });
        }
      });
      _reloadBans();
    }
  }

  bool get _canExile =>
      !_isMe && (_myRole == 'staff' || _myRole == 'owner');

  Future<void> _reloadBans() async {
    final bans = await _svc.activeBansFor(_uid);
    if (mounted) setState(() => _bans = bans);
  }

  String _kindLabel(String kind) => switch (kind) {
        'account' => t('exile.kindAccount'),
        'device' => t('exile.kindDevice'),
        'ip' => t('exile.kindIp'),
        _ => kind,
      };

  Future<void> _liftBan(int id) async {
    setState(() => _busy = true);
    try {
      final ok = await _svc.liftPlatformBan(id);
      if (!mounted) return;
      if (ok) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(t('exile.lifted'))));
        await _reloadBans();
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(t('exile.failed'))));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _showExileDialog() async {
    final reasonCtrl = TextEditingController();
    int? hours = 168; // 7 días por defecto
    final isOwner = _myRole == 'owner';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: Text(t('exile.title')),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(t('exile.warn'), style: const TextStyle(fontSize: 13)),
              const SizedBox(height: 14),
              DropdownButton<int?>(
                value: hours,
                isExpanded: true,
                items: [
                  DropdownMenuItem(value: 24, child: Text(t('exile.h24'))),
                  DropdownMenuItem(value: 168, child: Text(t('exile.d7'))),
                  DropdownMenuItem(value: 720, child: Text(t('exile.d30'))),
                  DropdownMenuItem(
                    value: null,
                    enabled: isOwner,
                    child: Text(t('exile.permanent')),
                  ),
                ],
                onChanged: (v) => setLocal(() => hours = v),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: reasonCtrl,
                maxLines: 2,
                decoration: InputDecoration(
                  labelText: t('exile.reason'),
                  hintText: t('exile.reasonHint'),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(t('sheet.cancel')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(t('exile.apply')),
            ),
          ],
        ),
      ),
    );
    if (confirmed != true || !mounted) return;
    final reason = reasonCtrl.text.trim();
    if (reason.length < 3) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(t('exile.failed'))));
      return;
    }
    setState(() => _busy = true);
    try {
      final layers = await _svc.applyPlatformBan(_uid, hours, reason);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(t('exile.applied', {'n': '$layers'}))));
      await _reloadBans();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(t('exile.failed'))));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _connWhen(String iso) {
    final d = DateTime.tryParse(iso)?.toLocal();
    if (d == null) return iso;
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(d.day)}-${two(d.month)}-${d.year} ${two(d.hour)}:${two(d.minute)}';
  }

  // ---------- Moderación (Etapa 3) ----------

  bool get _mutedActive {
    final until = _member?['muted_until'] as String?;
    if (until == null) return false;
    final t = DateTime.tryParse(until);
    return t != null && t.isAfter(DateTime.now());
  }

  bool get _banned => _member?['banned_at'] != null;

  bool get _featuredActive {
    final until = _member?['featured_until'] as String?;
    if (until == null) return false;
    final t = DateTime.tryParse(until);
    return t != null && t.isAfter(DateTime.now());
  }

  Future<void> _moderate(String action,
      {int? minutes, String? detail, String? confirm}) async {
    if (confirm != null) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(t('sheet.confirmTitle')),
          content: Text(confirm),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: Text(t('sheet.cancel'))),
            FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: Text(t('sheet.yesApply'))),
          ],
        ),
      );
      if (ok != true) return;
    }
    setState(() => _busy = true);
    final done = await _svc.moderateMember(
      roomId: widget.roomId!,
      targetUid: _uid,
      action: action,
      minutes: minutes,
      detail: detail,
    );
    if (!mounted) return;
    Navigator.pop(context);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
          content: Text(done
              ? t('sheet.modApplied')
              : t('sheet.modFailed'))),
    );
  }

  Future<void> _muteDialog() async {
    final choice = await showDialog<(int, String)>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: Text(t('sheet.muteTitle', {'nick': '${widget.profile['nickname']}'})),
        children: [
          for (final (mins, label) in [
            (10, t('sheet.dur10')),
            (60, t('sheet.dur60')),
            (1440, t('sheet.dur1440')),
          ])
            SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx, (mins, label)),
              child: Text(label),
            ),
        ],
      ),
    );
    if (choice == null) return;
    await _moderate('mute',
        minutes: choice.$1, detail: t('sheet.muteDetail', {'dur': choice.$2}));
  }

  Future<void> _setRole(String role, String label) async {
    setState(() => _busy = true);
    final done = await _svc.setRoomRole(
        roomId: widget.roomId!, targetUid: _uid, role: role);
    if (!mounted) return;
    Navigator.pop(context);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
          content: Text(done
              ? t('sheet.roleNow',
                  {'nick': '${widget.profile['nickname']}', 'role': label})
              : t('sheet.roleFailed'))),
    );
  }

  /// ¿Se ofrece nombrar dueño de la sala? Solo al dueño
  /// global, dentro de una sala, sobre otra persona que no
  /// sea dueña en ningún cupo y solo si queda un cupo libre
  /// (las salas tienen hasta dos dueños, v1.35).
  bool get _canMakeOwner =>
      _myRole == 'owner' &&
      widget.roomId != null &&
      !_isMe &&
      _roomOwnerKnown &&
      _roomOwnerUid != _uid &&
      _roomOwner2Uid != _uid &&
      !(_roomOwnerUid != null && _roomOwner2Uid != null);

  /// Nombrar a un co-dueño cambia el gobierno de la sala:
  /// confirmación explícita antes de llamar a set_room_role
  /// con 'owner'.
  Future<void> _makeOwnerDialog() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(t('sheet.makeOwnerTitle')),
        content: Text(t('sheet.makeOwnerBody',
            {'nick': '${widget.profile['nickname']}'})),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(t('sheet.cancel'))),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(t('sheet.makeOwnerAction'))),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    await _setRole('owner', t('dash.roleOwner'));
  }

  Future<void> _toggleFav() async {
    if (_isFav == null) return;
    setState(() => _busy = true);
    await _svc.setFavorite(_uid, !_isFav!);
    if (!mounted) return;
    setState(() {
      _isFav = !_isFav!;
      _busy = false;
    });
  }

  Future<void> _block() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(t('sheet.blockTitle')),
        content: Text(t('sheet.blockBody',
            {'nick': '${widget.profile['nickname']}'})),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(t('sheet.cancel'))),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(t('sheet.blockAction'))),
        ],
      ),
    );
    if (ok != true) return;
    await _svc.block(_uid);
    if (!mounted) return;
    Navigator.pop(context);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(t('sheet.blocked'))),
    );
  }

  /// Abre el centro de reportes con esta persona ya elegida. Si tiene
  /// poder, el selector ofrece también «abuso de poder» (v1.17).
  void _openReport() {
    final globalRole = widget.profile['global_role'] as String?;
    final memberRole = _member?['role'] as String?;
    final hasPower = globalRole == 'staff' ||
        globalRole == 'owner' ||
        memberRole == 'owner' ||
        memberRole == 'moderator';
    showReportSheet(
      context,
      roomId: widget.roomId,
      presetTarget: widget.profile,
      targetHasPower: hasPower,
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.profile;
    final isGuest = p['is_guest'] == true;
    // La ficha es DESPLAZABLE (pedido de Mario, 2026-11-27): con
    // la Galería grande, los botones y las secciones de
    // moderación no cabían en la pantalla y quedaban cortados.
    return ConstrainedBox(
      constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.9),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 4, 24, 28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
          Row(
            children: [
              CircleAvatar(
                radius: 26,
                backgroundColor: nickColor(p['nickname_color'] as String?),
                child: Text(
                  (p['nickname'] as String).substring(0, 1).toUpperCase(),
                  style: const TextStyle(
                      color: Colors.black,
                      fontWeight: FontWeight.bold,
                      fontSize: 20),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Flexible(
                          child: Text(
                            p['nickname'] as String,
                            style: TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.bold,
                              color:
                                  nickColor(p['nickname_color'] as String?),
                            ),
                          ),
                        ),
                        for (final icon in rankIcons(
                            profile: p,
                            member: widget.memberInfo ?? _member)) ...[
                          const SizedBox(width: 5),
                          icon,
                        ],
                      ],
                    ),
                    Text(isGuest ? t('profile.guest') : t('profile.registered'),
                        style: TextStyle(
                            color:
                                Theme.of(context).colorScheme.onSurfaceVariant)),
                  ],
                ),
              ),
            ],
          ),
          // Galería grande justo bajo el nick (pedido de Mario,
          // 2026-11-27), antes de la bio.
          if (_gallery.isNotEmpty) ...[
            const SizedBox(height: 16),
            Text(t('sheet.gallery'),
                style: const TextStyle(fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            _GalleryCarousel(photos: _gallery),
          ],
          // Logros ganados (v1.37): medallas BAJO la Galería
          // (regla de Mario, 2026-12-01: la foto del usuario
          // siempre primero; las insignias, después). Al tocar
          // una, su nombre y descripción.
          if (_achievements.isNotEmpty) ...[
            const SizedBox(height: 16),
            AchievementBadgeRow(rows: _achievements),
          ],
          if ((p['bio'] as String?)?.isNotEmpty == true) ...[
            const SizedBox(height: 14),
            Text(p['bio'] as String),
          ],
          if (_lastConn != null) ...[
            const SizedBox(height: 10),
            Text(
              t('sheet.lastConnection', {
                'ip': _lastConn!['ip'] as String,
                'when': _connWhen(_lastConn!['created_at'] as String),
              }),
              style: TextStyle(
                  fontSize: 12.5,
                  color: Theme.of(context).colorScheme.onSurfaceVariant),
            ),
          ],
          if (!_isMe) ...[
            const SizedBox(height: 20),
            Wrap(
              spacing: 10,
              children: [
                if (widget.onPrivateMessage != null)
                  FilledButton.icon(
                    onPressed: () {
                      Navigator.pop(context);
                      widget.onPrivateMessage!(widget.profile);
                    },
                    icon: const Icon(Icons.chat_bubble_outline),
                    label: Text(t('sheet.privateMessage')),
                  ),
                if (widget.roomId != null && widget.onWhisper != null)
                  OutlinedButton.icon(
                    onPressed: () {
                      Navigator.pop(context);
                      widget.onWhisper!(widget.profile);
                    },
                    icon: const Icon(Icons.voice_over_off_outlined),
                    label: Text(t('sheet.whisper')),
                  ),
                if (widget.roomId != null && widget.onMention != null)
                  OutlinedButton.icon(
                    onPressed: () {
                      Navigator.pop(context);
                      widget.onMention!(widget.profile);
                    },
                    icon: const Icon(Icons.alternate_email),
                    label: Text(t('sheet.mention')),
                  ),
                OutlinedButton.icon(
                  onPressed: _busy ? null : _toggleFav,
                  icon: Icon(
                    _isFav == true ? Icons.favorite : Icons.favorite_border,
                    color: OneChatColors.favorite,
                  ),
                  label: Text(
                      _isFav == true ? t('sheet.isFavorite') : t('sheet.favorite')),
                ),
                OutlinedButton.icon(
                  onPressed: _busy ? null : _block,
                  icon: const Icon(Icons.block),
                  label: Text(t('sheet.block')),
                ),
                OutlinedButton.icon(
                  onPressed: _busy ? null : _openReport,
                  icon: const Icon(Icons.flag_outlined),
                  label: Text(t('sheet.report')),
                ),
                if (!isGuest)
                  OutlinedButton.icon(
                    onPressed: () => openExternalUrl(
                        '${AppConfig.siteBaseUrl}/u/${Uri.encodeComponent(p['nickname'] as String)}'),
                    icon: const Icon(Icons.open_in_new, size: 18),
                    label: Text(t('sheet.viewPage')),
                  ),
              ],
            ),
            if (widget.roomId != null && widget.canModerate) ...[
              const SizedBox(height: 20),
              const Divider(),
              Row(
                children: [
                  Icon(Icons.shield_outlined,
                      size: 18,
                      color: Theme.of(context).colorScheme.primary),
                  const SizedBox(width: 6),
                  Text(t('mod.panelTitle'),
                      style: const TextStyle(fontWeight: FontWeight.w600)),
                ],
              ),
              if (_banned)
                Padding(
                  padding: EdgeInsets.only(top: 6),
                  child: Text(t('sheet.bannedState'),
                      style: const TextStyle(color: Colors.redAccent)),
                )
              else if (_mutedActive)
                Padding(
                  padding: EdgeInsets.only(top: 6),
                  child: Text(t('sheet.mutedState'),
                      style: const TextStyle(color: Colors.orangeAccent)),
                ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  if (_banned)
                    OutlinedButton.icon(
                      onPressed: _busy ? null : () => _moderate('unban'),
                      icon: const Icon(Icons.lock_open_outlined, size: 18),
                      label: Text(t('sheet.unban')),
                    )
                  else ...[
                    OutlinedButton.icon(
                      onPressed: _busy
                          ? null
                          : () => _moderate('ban',
                              confirm: t('sheet.banConfirm',
                                  {'nick': '${widget.profile['nickname']}'})),
                      icon: const Icon(Icons.gavel, size: 18),
                      label: Text(t('sheet.ban')),
                    ),
                    if (_mutedActive)
                      OutlinedButton.icon(
                        onPressed: _busy ? null : () => _moderate('unmute'),
                        icon: const Icon(Icons.volume_up_outlined, size: 18),
                        label: Text(t('sheet.unmute')),
                      )
                    else
                      OutlinedButton.icon(
                        onPressed: _busy ? null : _muteDialog,
                        icon: const Icon(Icons.volume_off_outlined, size: 18),
                        label: Text(t('sheet.mute')),
                      ),
                    OutlinedButton.icon(
                      onPressed: _busy
                          ? null
                          : () => _moderate('kick',
                              confirm: t('sheet.kickConfirm',
                                  {'nick': '${widget.profile['nickname']}'})),
                      icon: const Icon(Icons.exit_to_app, size: 18),
                      label: Text(t('sheet.kick')),
                    ),
                  ],
                  if (_featuredActive)
                    OutlinedButton.icon(
                      onPressed: _busy ? null : () => _moderate('unfeature'),
                      icon: const Icon(Icons.star_outline, size: 18),
                      label: Text(t('sheet.unfeature')),
                    )
                  else
                    OutlinedButton.icon(
                      onPressed: _busy ? null : () => _moderate('feature'),
                      icon: const Icon(Icons.star_border, size: 18),
                      label: Text(t('sheet.feature')),
                    ),
                  if (widget.canManageRoles && !_banned)
                    if (_member?['role'] == 'moderator')
                      OutlinedButton.icon(
                        onPressed: _busy
                            ? null
                            : () => _setRole('member', t('sheet.roleMember')),
                        icon: const Icon(Icons.shield_outlined, size: 18),
                        label: Text(t('sheet.removeMod')),
                      )
                    else
                      OutlinedButton.icon(
                        onPressed: _busy
                            ? null
                            : () => _setRole('moderator', t('sheet.roleModerator')),
                        icon: const Icon(Icons.shield, size: 18),
                        label: Text(t('sheet.makeMod')),
                      ),
                  // Nombrar dueño de la sala: solo el dueño global (v1.34/v1.35).
                  if (_canMakeOwner)
                    OutlinedButton.icon(
                      onPressed: _busy ? null : _makeOwnerDialog,
                      icon: const Icon(Icons.workspace_premium,
                          size: 18, color: OneChatColors.roomOwner),
                      label: Text(t('sheet.makeOwner')),
                    ),
                ],
              ),
            ],
            // ===== Destierro global (S1): solo Staff/dueño =====
            if (_canExile) ...[
              const SizedBox(height: 20),
              const Divider(),
              Row(
                children: [
                  const Icon(Icons.gavel, size: 18, color: Colors.redAccent),
                  const SizedBox(width: 6),
                  Text(t('exile.title'),
                      style: const TextStyle(fontWeight: FontWeight.w600)),
                ],
              ),
              if (_bans.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(t('exile.activeTitle'),
                    style: const TextStyle(
                        fontSize: 12.5, fontWeight: FontWeight.w600)),
                for (final b in _bans)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            '${_kindLabel(b['kind'] as String)} · '
                            '${b['expires_at'] == null ? t('exile.permanentLabel') : t('exile.until', {'when': _connWhen(b['expires_at'] as String)})}'
                            ' · ${b['reason']}',
                            style: const TextStyle(fontSize: 12.5),
                          ),
                        ),
                        TextButton(
                          onPressed: _busy
                              ? null
                              : () => _liftBan((b['id'] as num).toInt()),
                          child: Text(t('exile.lift')),
                        ),
                      ],
                    ),
                  ),
              ],
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: _busy ? null : _showExileDialog,
                icon: const Icon(Icons.block, size: 18, color: Colors.redAccent),
                label: Text(t('exile.button'),
                    style: const TextStyle(color: Colors.redAccent)),
              ),
            ],
          ],
          ],
        ),
      ),
    );
  }
}

/// Carrusel de la Galería dentro de la ficha del usuario
/// (pedido de Mario, 2026-11-26): las fotos se deslizan de
/// lado; en cuentas básicas son hasta 3. Contador «1 / 3».
class _GalleryCarousel extends StatefulWidget {
  const _GalleryCarousel({required this.photos});
  final List<Map<String, dynamic>> photos;

  @override
  State<_GalleryCarousel> createState() => _GalleryCarouselState();
}

class _GalleryCarouselState extends State<_GalleryCarousel> {
  final _controller = PageController();
  int _page = 0;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final photos = widget.photos;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          height: 300,
          child: PageView.builder(
            controller: _controller,
            itemCount: photos.length,
            onPageChanged: (i) => setState(() => _page = i),
            itemBuilder: (context, i) => Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: Image.network(
                  photos[i]['url'] as String,
                  fit: BoxFit.cover,
                  width: double.infinity,
                  errorBuilder: (_, __, ___) => Container(
                    color: Theme.of(context)
                        .colorScheme
                        .surfaceContainerHighest,
                    child: const Center(
                        child: Icon(Icons.broken_image_outlined)),
                  ),
                ),
              ),
            ),
          ),
        ),
        if (photos.length > 1) ...[
          const SizedBox(height: 6),
          Text('${_page + 1} / ${photos.length}',
              style: TextStyle(
                  fontSize: 12,
                  color:
                      Theme.of(context).colorScheme.onSurfaceVariant)),
        ],
      ],
    );
  }
}
