import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'fx.dart';
import 'services.dart';
import 'strings.dart';

/// Logros de ONEchat (v1.37): catálogo de insignias, medalla,
/// hoja de detalle al tocar, vitrina «Mis logros» y el aviso
/// animado de desbloqueo. El catálogo vive en el cliente (con
/// sus textos ES/EN); el servidor solo guarda la clave ganada
/// y la fecha (user_achievements) y decide los hitos con
/// evaluate_achievements().

enum AchRarity { comun, especial, raro, epico, limitado }

Color achRarityColor(AchRarity r) => switch (r) {
      AchRarity.comun => const Color(0xFF90A4AE),
      AchRarity.especial => const Color(0xFF00C2A8),
      AchRarity.raro => const Color(0xFF4F8CFF),
      AchRarity.epico => const Color(0xFFB388FF),
      AchRarity.limitado => const Color(0xFFFFD54F),
    };

int _rarityWeight(AchRarity r) => switch (r) {
      AchRarity.limitado => 5,
      AchRarity.epico => 4,
      AchRarity.raro => 3,
      AchRarity.especial => 2,
      AchRarity.comun => 1,
    };

class AchDef {
  const AchDef(this.key, this.icon, this.rarity, {this.goal});
  final String key;
  final IconData icon;
  final AchRarity rarity;

  /// Meta numérica del progreso (null = sin contador visible).
  final int? goal;

  String get name => t('ach.$key.name');
  String get desc => t('ach.$key.desc');
}

/// Orden de vitrina = orden de la propuesta aprobada.
const achCatalog = <AchDef>[
  AchDef('pionero', Icons.flag, AchRarity.limitado),
  AchDef('primera_generacion', Icons.workspace_premium,
      AchRarity.limitado),
  AchDef('constante', Icons.local_fire_department, AchRarity.comun,
      goal: 7),
  AchDef('de_la_casa', Icons.home, AchRarity.especial, goal: 30),
  AchDef('veterano', Icons.shield, AchRarity.raro, goal: 90),
  AchDef('rompehielos', Icons.ac_unit, AchRarity.comun, goal: 1),
  AchDef('conversador', Icons.forum, AchRarity.especial, goal: 500),
  AchDef('alma_sala', Icons.favorite, AchRarity.epico, goal: 2500),
  AchDef('viajero', Icons.explore, AchRarity.especial, goal: 5),
  AchDef('ciudadano_mundo', Icons.public, AchRarity.epico, goal: 10),
  AchDef('con_estilo', Icons.portrait, AchRarity.comun, goal: 3),
  AchDef('estrella_galeria', Icons.collections, AchRarity.especial,
      goal: 3),
  AchDef('primer_gato', Icons.grid_3x3, AchRarity.comun, goal: 1),
  AchDef('campeon_gato', Icons.emoji_events, AchRarity.raro,
      goal: 25),
  AchDef('cinefilo', Icons.movie, AchRarity.especial, goal: 5),
  AchDef('anfitrion', Icons.vpn_key, AchRarity.raro),
  AchDef('guardian', Icons.security, AchRarity.especial),
  AchDef('zumbador', Icons.vibration, AchRarity.comun, goal: 1),
];

AchDef? achByKey(String key) {
  for (final d in achCatalog) {
    if (d.key == key) return d;
  }
  return null;
}

/// La medalla: anillo del color de la rareza, interior oscuro
/// y el glifo. Bloqueada: gris y atenuada, con candado.
class AchievementBadge extends StatelessWidget {
  const AchievementBadge({
    super.key,
    required this.def,
    required this.unlocked,
    this.size = 54,
    this.onTap,
  });
  final AchDef def;
  final bool unlocked;
  final double size;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final ring =
        unlocked ? achRarityColor(def.rarity) : const Color(0xFF616161);
    final glyph = unlocked ? ring : const Color(0xFF9E9E9E);
    final medallion = Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: const Color(0xFF1E1E1E),
        border: Border.all(color: ring, width: size * 0.055),
        boxShadow: unlocked
            ? [
                BoxShadow(
                    color: ring.withValues(alpha: 0.45),
                    blurRadius: size * 0.22,
                    spreadRadius: size * 0.02)
              ]
            : null,
      ),
      child: Stack(
        alignment: Alignment.center,
        children: [
          Icon(def.icon, size: size * 0.5, color: glyph),
          if (!unlocked)
            Positioned(
              right: size * 0.04,
              bottom: size * 0.04,
              child: Icon(Icons.lock,
                  size: size * 0.24, color: const Color(0xFFBDBDBD)),
            ),
        ],
      ),
    );
    final faded = unlocked
        ? medallion
        : Opacity(opacity: 0.55, child: medallion);
    if (onTap == null) return faded;
    return InkWell(
      customBorder: const CircleBorder(),
      onTap: onTap,
      child: faded,
    );
  }
}

String _fmtDate(DateTime d) =>
    '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';

/// Hoja de detalle al tocar un icono: nombre, rareza,
/// descripción, fecha de desbloqueo o progreso propio.
void showAchievementDetail(
  BuildContext context,
  AchDef def, {
  DateTime? unlockedAt,
  int? progressCur,
}) {
  final unlocked = unlockedAt != null;
  showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (ctx) => Padding(
      padding: const EdgeInsets.fromLTRB(24, 4, 24, 30),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          AchievementBadge(def: def, unlocked: unlocked, size: 92),
          const SizedBox(height: 14),
          Text(def.name,
              textAlign: TextAlign.center,
              style: const TextStyle(
                  fontSize: 20, fontWeight: FontWeight.bold)),
          const SizedBox(height: 4),
          Text(t('ach.rarity.${def.rarity.name}'),
              style: TextStyle(
                  color: achRarityColor(def.rarity),
                  fontWeight: FontWeight.w600)),
          const SizedBox(height: 10),
          Text(def.desc,
              textAlign: TextAlign.center,
              style: TextStyle(
                  color:
                      Theme.of(ctx).colorScheme.onSurfaceVariant)),
          const SizedBox(height: 14),
          if (unlocked)
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.check_circle,
                    size: 18, color: Color(0xFF00C2A8)),
                const SizedBox(width: 6),
                Text(t('ach.unlockedOn',
                    {'date': _fmtDate(unlockedAt.toLocal())})),
              ],
            )
          else ...[
            Text(t('ach.locked'),
                style: const TextStyle(fontWeight: FontWeight.w600)),
            if (progressCur != null && def.goal != null) ...[
              const SizedBox(height: 10),
              ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: LinearProgressIndicator(
                  value: (progressCur / def.goal!).clamp(0.0, 1.0),
                  minHeight: 8,
                  color: achRarityColor(def.rarity),
                ),
              ),
              const SizedBox(height: 6),
              Text(t('ach.progress', {
                'cur': '$progressCur',
                'goal': '${def.goal}',
              })),
            ],
          ],
        ],
      ),
    ),
  );
}

/// Fila de insignias ganadas (ficha de usuario): las más
/// raras primero. Al tocar, la hoja de detalle.
class AchievementBadgeRow extends StatelessWidget {
  const AchievementBadgeRow({super.key, required this.rows});
  final List<Map<String, dynamic>> rows;

  @override
  Widget build(BuildContext context) {
    final items = <(AchDef, DateTime?)>[];
    for (final r in rows) {
      final def = achByKey(r['achievement_key'] as String? ?? '');
      if (def == null) continue;
      items.add((
        def,
        DateTime.tryParse(r['unlocked_at'] as String? ?? ''),
      ));
    }
    if (items.isEmpty) return const SizedBox.shrink();
    items.sort((a, b) =>
        _rarityWeight(b.$1.rarity).compareTo(_rarityWeight(a.$1.rarity)));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(t('ach.sheetTitle'),
            style: const TextStyle(fontWeight: FontWeight.bold)),
        const SizedBox(height: 8),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            for (final (def, at) in items)
              AchievementBadge(
                def: def,
                unlocked: true,
                size: 44,
                onTap: () => showAchievementDetail(context, def,
                    unlockedAt: at),
              ),
          ],
        ),
      ],
    );
  }
}

/// Vitrina «Mis logros» de la pestaña Perfil: las 18
/// insignias, en color las ganadas y en gris las demás, con
/// el progreso propio calculado de los contadores.
class AchievementsShowcase extends StatefulWidget {
  const AchievementsShowcase({super.key, required this.profile});
  final Map<String, dynamic> profile;

  @override
  State<AchievementsShowcase> createState() =>
      _AchievementsShowcaseState();
}

class _AchievementsShowcaseState extends State<AchievementsShowcase> {
  final _svc = OnechatService();
  Map<String, DateTime?> _unlocked = {};
  Map<String, int> _progress = {};
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      // Cada entrada puede ser el primer desbloqueo de algo:
      // se evalúa antes de pintar la vitrina. Se usa la pasada
      // compartida para no consumir las claves nuevas que la
      // celebración debe anunciar.
      final fresh = await evaluateAchievementsOnce(_svc);
      final rows = await _svc.achievementsOf(_svc.myUid!);
      final stats = await _svc.myStats();
      final wins = await _svc.myGameWins();
      final gallery = await _svc.myGallery();
      if (!mounted) return;
      final unlocked = <String, DateTime?>{};
      for (final r in rows) {
        unlocked[r['achievement_key'] as String] =
            DateTime.tryParse(r['unlocked_at'] as String? ?? '');
      }
      int lenOf(String k) {
        final v = stats?[k];
        return v is List ? v.length : 0;
      }

      final p = widget.profile;
      final createdAt =
          DateTime.tryParse(p['created_at'] as String? ?? '');
      final styleParts = [
        p['photo_url'] != null,
        (p['bio'] as String?)?.isNotEmpty == true,
        (p['country'] as String?)?.isNotEmpty == true,
      ].where((x) => x).length;
      setState(() {
        _unlocked = unlocked;
        _progress = {
          'constante': stats?['connection_days'] as int? ?? 0,
          'de_la_casa': stats?['connection_days'] as int? ?? 0,
          'veterano': createdAt == null
              ? 0
              : DateTime.now().difference(createdAt).inDays,
          'rompehielos': stats?['messages_sent'] as int? ?? 0,
          'conversador': stats?['messages_sent'] as int? ?? 0,
          'alma_sala': stats?['messages_sent'] as int? ?? 0,
          'viajero': lenOf('countries'),
          'ciudadano_mundo': lenOf('countries'),
          'con_estilo': styleParts,
          'estrella_galeria': gallery.length,
          'primer_gato': wins,
          'campeon_gato': wins,
          'cinefilo': stats?['cine_sessions'] as int? ?? 0,
          'zumbador': math.max(stats?['nudges_sent'] as int? ?? 0,
              stats?['nudges_received'] as int? ?? 0),
        };
        _loaded = true;
      });
      // Delegación: si la pasada compartida dejó claves que la
      // celebración de entrada ya terminó sin mostrar (p. ej.
      // la vitrina se recreó después), se le entregan a la
      // celebración en vez de consumirlas en silencio. Si la
      // pasada de entrada aún no corre, ella misma las recoge
      // del futuro compartido: la vitrina nunca evalúa por la
      // vía directa.
      if (_entryCelebrationDone &&
          fresh.any((k) => !_shownKeys.contains(k))) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) maybeCelebrateAchievements(context);
        });
      }
    } catch (_) {
      if (mounted) setState(() => _loaded = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(t('ach.title'),
                style: const TextStyle(fontWeight: FontWeight.bold)),
            const SizedBox(width: 8),
            if (_loaded)
              Text('${_unlocked.length}/${achCatalog.length}',
                  style: TextStyle(
                      color: Theme.of(context)
                          .colorScheme
                          .onSurfaceVariant)),
          ],
        ),
        const SizedBox(height: 10),
        if (!_loaded)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 12),
            child: Center(
                child: SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(strokeWidth: 2.4))),
          )
        else
          Wrap(
            spacing: 14,
            runSpacing: 14,
            children: [
              for (final def in achCatalog)
                SizedBox(
                  width: 74,
                  child: Column(
                    children: [
                      AchievementBadge(
                        def: def,
                        unlocked: _unlocked.containsKey(def.key),
                        size: 56,
                        onTap: () => showAchievementDetail(
                          context,
                          def,
                          unlockedAt: _unlocked[def.key],
                          progressCur: _unlocked.containsKey(def.key)
                              ? null
                              : _progress[def.key],
                        ),
                      ),
                      const SizedBox(height: 5),
                      Text(
                        def.name,
                        textAlign: TextAlign.center,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11,
                          color: _unlocked.containsKey(def.key)
                              ? null
                              : Theme.of(context)
                                  .colorScheme
                                  .onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
      ],
    );
  }
}

/// Aviso animado de desbloqueo: la medalla entra con resorte
/// sobre un anillo de rayos que gira, suben burbujas de chat
/// y suena el toque de logro. El Zumbador, además, vibra.
class _UnlockCelebration extends StatefulWidget {
  const _UnlockCelebration({required this.def});
  final AchDef def;

  @override
  State<_UnlockCelebration> createState() => _UnlockCelebrationState();
}

class _UnlockCelebrationState extends State<_UnlockCelebration>
    with SingleTickerProviderStateMixin {
  late final _ctrl = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 2400));

  @override
  void initState() {
    super.initState();
    playSound('unlock');
    _ctrl.forward();
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final color = achRarityColor(widget.def.rarity);
    return Dialog(
      backgroundColor: const Color(0xFF1B1B1B),
      shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(24)),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 28, 24, 22),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 190,
              height: 190,
              child: AnimatedBuilder(
                animation: _ctrl,
                builder: (context, _) {
                  final v = _ctrl.value;
                  final scale = Curves.elasticOut
                      .transform(v.clamp(0.0, 1.0));
                  final shake = widget.def.key == 'zumbador'
                      ? math.sin(v * 40) * 5 * (1 - v)
                      : 0.0;
                  return Stack(
                    alignment: Alignment.center,
                    children: [
                      // Rayos que giran tras la medalla.
                      Transform.rotate(
                        angle: v * math.pi * 0.7,
                        child: CustomPaint(
                          size: const Size(190, 190),
                          painter: _RaysPainter(color),
                        ),
                      ),
                      // Burbujas de chat que suben.
                      for (var i = 0; i < 5; i++)
                        _bubble(i, v),
                      Transform.translate(
                        offset: Offset(shake, 0),
                        child: Transform.scale(
                          scale: scale,
                          child: AchievementBadge(
                              def: widget.def,
                              unlocked: true,
                              size: 108),
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
            const SizedBox(height: 6),
            Text(t('ach.unlocked'),
                style: TextStyle(
                    fontSize: 19,
                    fontWeight: FontWeight.bold,
                    color: color)),
            const SizedBox(height: 6),
            Text(widget.def.name,
                textAlign: TextAlign.center,
                style: const TextStyle(
                    fontSize: 17, fontWeight: FontWeight.w600)),
            const SizedBox(height: 6),
            Text(widget.def.desc,
                textAlign: TextAlign.center,
                style: TextStyle(
                    color:
                        Theme.of(context).colorScheme.onSurfaceVariant)),
            const SizedBox(height: 18),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(),
              child: Text(t('ach.great')),
            ),
          ],
        ),
      ),
    );
  }

  Widget _bubble(int i, double v) {
    final start = 0.15 + i * 0.09;
    final p = ((v - start) / 0.6).clamp(0.0, 1.0);
    if (p <= 0) return const SizedBox.shrink();
    final dx = (i.isEven ? -1 : 1) * (18.0 + i * 9);
    return Positioned(
      bottom: 20 + p * 120,
      left: 95 + dx - 7,
      child: Opacity(
        opacity: (1 - p) * 0.85,
        child: Container(
          width: 13,
          height: 13,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(
                color: const Color(0xFF00C2A8), width: 1.6),
          ),
        ),
      ),
    );
  }
}

class _RaysPainter extends CustomPainter {
  _RaysPainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final paint = Paint()
      ..color = color.withValues(alpha: 0.30)
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round;
    for (var i = 0; i < 12; i++) {
      final a = (math.pi * 2 / 12) * i;
      final inner = Offset(center.dx + math.cos(a) * 62,
          center.dy + math.sin(a) * 62);
      final outer = Offset(center.dx + math.cos(a) * 84,
          center.dy + math.sin(a) * 84);
      canvas.drawLine(inner, outer, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _RaysPainter old) => old.color != color;
}

String? _entryEvalUid;
Future<List<String>>? _entryEval;

/// Una sola pasada del motor por sesión y usuario: la vitrina
/// y la celebración comparten el MISMO resultado, así ninguna
/// le roba a la otra las claves nuevas (antes la vitrina, que
/// se compone en el primer layout, consumía los desbloqueos y
/// la celebración recibía siempre la lista vacía).
Future<List<String>> evaluateAchievementsOnce(OnechatService svc) {
  if (_entryEval == null || _entryEvalUid != svc.myUid) {
    _entryEvalUid = svc.myUid;
    _entryEval = svc.evaluateAchievements();
  }
  return _entryEval!;
}

bool _celebrating = false;

/// Llave global del Navigator: permite celebrar desde
/// contextos que viven POR ENCIMA del Navigator (el efecto
/// global de zumbidos de main.dart), usando el contexto del
/// propio Navigator.
final GlobalKey<NavigatorState> onechatNavigatorKey =
    GlobalKey<NavigatorState>();

/// Claves ya celebradas en esta sesión: segunda red contra
/// duplicados (la RPC ya devuelve cada clave una sola vez,
/// al insertarla en user_achievements).
final Set<String> _shownKeys = {};

/// ¿Ya corrió la pasada de entrada en esta sesión?
bool _entryCelebrationDone = false;

/// Muestra en cola la celebración de cada clave nueva, en
/// orden de catálogo, saltando las ya celebradas. Toma el
/// candado global: si otra celebración está en pantalla, no
/// muestra nada (el llamador decide si reintenta).
Future<void> _showCelebrations(
    BuildContext context, List<String> fresh) async {
  final pending = [
    for (final def in achCatalog)
      if (fresh.contains(def.key) && !_shownKeys.contains(def.key)) def,
  ];
  if (pending.isEmpty || _celebrating) return;
  _celebrating = true;
  try {
    for (final def in pending) {
      if (!context.mounted) break;
      _shownKeys.add(def.key);
      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (_) => _UnlockCelebration(def: def),
      );
    }
  } finally {
    _celebrating = false;
  }
}

/// Al entrar a la app: pasa el motor de hitos y celebra en
/// pantalla cada logro nuevo, en cola. Nunca interrumpe si
/// algo falla.
Future<void> maybeCelebrateAchievements(BuildContext context) async {
  // Si otra celebración está en pantalla (p. ej. la de un
  // zumbido que llegó justo al entrar), se espera a que se
  // cierre: salir sin más perdería las claves de esta pasada,
  // que la RPC no volverá a devolver.
  var waits = 0;
  while (_celebrating && waits < 40) {
    await Future.delayed(const Duration(milliseconds: 500));
    waits++;
  }
  if (_celebrating) return;
  _lastReEvalAt = DateTime.now();
  try {
    final svc = OnechatService();
    final fresh = await evaluateAchievementsOnce(svc);
    if (fresh.isEmpty || !context.mounted) return;
    await _showCelebrations(context, fresh);
  } catch (_) {
    // Los logros nunca bloquean la entrada.
  } finally {
    _entryCelebrationDone = true;
  }
}

// ---------- Tiempo real (v2026.12.01.6) ----------

bool _reEvalBusy = false;
DateTime? _lastReEvalAt;
DateTime? _lastMsgReEvalAt;

/// Re-evaluación DURANTE la sesión: si el usuario cruza un
/// hito sin salir de la app (su mensaje 500, una victoria en
/// el Gato, un zumbido…), la celebración aparece en el
/// momento, no en la próxima entrada. Llama a la RPC directa
/// (NO la memoizada de entrada) y celebra solo lo nuevo.
///
/// Protecciones: candado de celebración/evaluación en curso,
/// freno de ~15 s entre pasadas (y ~20 s extra para la vía de
/// mensajes de sala, la más frecuente) y descarte silencioso
/// si el contexto ya no vive. Si al volver la RPC hay otra
/// celebración en pantalla, espera unos segundos a que se
/// cierre y muestra entonces; si no se libera, las claves
/// quedan ganadas en el servidor y visibles en la vitrina
/// (nada se pierde: la RPC las insertó ya).
Future<void> maybeCelebrateAchievementsNow(
  OnechatService svc,
  BuildContext context, {
  bool fromMessage = false,
}) async {
  if (_celebrating || _reEvalBusy) return;
  final now = DateTime.now();
  final last = _lastReEvalAt;
  if (last != null &&
      now.difference(last) < const Duration(seconds: 15)) {
    return;
  }
  if (fromMessage) {
    final lm = _lastMsgReEvalAt;
    if (lm != null &&
        now.difference(lm) < const Duration(seconds: 20)) {
      return;
    }
  }
  _reEvalBusy = true;
  _lastReEvalAt = now;
  if (fromMessage) _lastMsgReEvalAt = now;
  try {
    final fresh = await svc.evaluateAchievements();
    if (fresh.isEmpty || !context.mounted) return;
    // Si la celebración de entrada (u otra) está en pantalla,
    // se espera un poco a que el usuario la cierre.
    var waits = 0;
    while (_celebrating && context.mounted && waits < 40) {
      await Future.delayed(const Duration(milliseconds: 500));
      waits++;
    }
    if (!context.mounted) return;
    await _showCelebrations(context, fresh);
  } catch (_) {
    // Los logros nunca interrumpen lo que el usuario hace.
  } finally {
    _reEvalBusy = false;
  }
}
