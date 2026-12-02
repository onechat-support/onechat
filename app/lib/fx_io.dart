// Efectos en plataformas con dart:io (Android/iOS): sonidos
// del chat con audioplayers, vibración real, pantalla
// encendida con wakelock_plus y reproductores de YouTube con
// youtube_player_iframe (WebView del sistema).
//
// «Cine juntos» encaja con la sincronización existente sin
// tocarla: la app nunca lee la posición del reproductor — la
// calcula desde el estado compartido en el servidor — y solo
// le envía comandos (playVideo / pauseVideo / seekTo /
// unMute), que es exactamente la superficie que
// YoutubePlayerController expone. Los reproductores se
// cachean por video/sesión igual que en web, para que una
// reconstrucción de la pantalla no reinicie la reproducción.
import 'dart:convert';
import 'dart:io';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/services.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:material_ui/material_ui.dart';
import 'package:vibration/vibration.dart';
import 'package:wakelock_plus/wakelock_plus.dart';
import 'package:youtube_player_iframe/youtube_player_iframe.dart';

final AudioPlayer _soundPlayer = AudioPlayer();

/// Reproduce uno de los sonidos cortos del chat:
/// assets/sounds/NAME.wav (mismo volumen que en web: 0,45).
void playSound(String name) {
  () async {
    try {
      await _soundPlayer.stop();
      await _soundPlayer.play(
        AssetSource('sounds/$name.wav'),
        volume: 0.45,
      );
    } catch (_) {}
  }();
}

Future<bool>? _hasVibrator;

/// Vibración corta (menciones y Zumbido): vibración real del
/// equipo si la hay; si no, respuesta háptica del sistema.
void buzz() {
  () async {
    try {
      _hasVibrator ??= Vibration.hasVibrator();
      if (await _hasVibrator!) {
        await Vibration.vibrate(duration: 200);
        return;
      }
    } catch (_) {}
    try {
      await HapticFeedback.heavyImpact();
    } catch (_) {}
  }();
}

/// Pantalla encendida mientras el chat está abierto.
/// Desde v2026.12.01.8 el ÚNICO llamador es el controlador
/// central de «Mantenerse conectado» (keep_connected.dart):
/// ninguna pantalla enciende ni apaga el wakelock por su
/// cuenta, para que no se pisen al cambiar de vista.
void setWakelock(bool on) {
  () async {
    try {
      if (on) {
        await WakelockPlus.enable();
      } else {
        await WakelockPlus.disable();
      }
    } catch (_) {}
  }();
}

// ---- «Mantenerse conectado»: servicio en primer plano -------
// Solo Android: con el servicio vivo, Android no duerme el
// proceso al cambiar de app y la conexión en tiempo real de
// Supabase sigue abierta. El precio — dicho en el ajuste — es
// la notificación fija que Android obliga a mostrar y un
// mayor consumo de batería. En iOS no hay equivalente y esta
// función no hace nada.

bool _fgInitialized = false;

void _initForegroundTask() {
  if (_fgInitialized) return;
  _fgInitialized = true;
  FlutterForegroundTask.init(
    androidNotificationOptions: AndroidNotificationOptions(
      channelId: 'onechat_connected',
      channelName: 'ONEchat · Conectado',
      channelDescription:
          'Aviso fijo mientras «Mantenerse conectado» está activo',
      channelImportance: NotificationChannelImportance.LOW,
      priority: NotificationPriority.LOW,
    ),
    iosNotificationOptions: const IOSNotificationOptions(),
    foregroundTaskOptions: ForegroundTaskOptions(
      eventAction: ForegroundTaskEventAction.nothing(),
      // CPU y Wi-Fi despiertos: es lo que mantiene viva la
      // conexión con la pantalla apagada o en otra app.
      allowWakeLock: true,
      allowWifiLock: true,
      // Si el usuario retira la app de «recientes», el
      // servicio se detiene: cambiar de app no es cerrar.
      stopWithTask: true,
    ),
  );
}

/// Manejador del servicio: no hay tarea periódica que correr;
/// el servicio existe solo para que el proceso (y su conexión)
/// siga vivo. Debe ser función de primer nivel y marcada como
/// punto de entrada para que el compilador no la elimine.
@pragma('vm:entry-point')
void _keepAliveServiceCallback() {
  FlutterForegroundTask.setTaskHandler(_KeepAliveTaskHandler());
}

class _KeepAliveTaskHandler extends TaskHandler {
  @override
  Future<void> onStart(DateTime timestamp, TaskStarter starter) async {}

  @override
  void onRepeatEvent(DateTime timestamp) {}

  @override
  Future<void> onDestroy(DateTime timestamp, bool isTimeout) async {}
}

/// Enciende o apaga el servicio en primer plano (Android).
/// [notificationTitle] y [notificationText] llegan ya
/// traducidos desde keep_connected.dart («ONEchat» /
/// «Conectado»).
void setForegroundConnected(
  bool on, {
  required String notificationTitle,
  required String notificationText,
}) {
  if (!Platform.isAndroid) return;
  () async {
    try {
      _initForegroundTask();
      if (on) {
        // Android 13+: sin este permiso la notificación fija
        // no se muestra; se pide al activar, como se aprobó.
        await FlutterForegroundTask.requestNotificationPermission();
        if (!await FlutterForegroundTask.isRunningService) {
          await FlutterForegroundTask.startService(
            serviceId: 421,
            serviceTypes: [ForegroundServiceTypes.remoteMessaging],
            notificationTitle: notificationTitle,
            notificationText: notificationText,
            callback: _keepAliveServiceCallback,
          );
        }
      } else if (await FlutterForegroundTask.isRunningService) {
        await FlutterForegroundTask.stopService();
      }
    } catch (_) {}
  }();
}

final Map<String, YoutubePlayerController> _ytControllers = {};
final Map<String, Widget> _ytPlayers = {};

/// Reproductor de YouTube (tarjetas y reproductor flotante):
/// con controles propios y autoplay, como en web. Cacheado
/// por video para que reconstruir la pantalla no lo reinicie.
Widget youtubePlayer(String videoId) {
  return _ytPlayers.putIfAbsent(videoId, () {
    final controller = _ytControllers.putIfAbsent(
      videoId,
      () => YoutubePlayerController.fromVideoId(
        videoId: videoId,
        autoPlay: true,
        params: const YoutubePlayerParams(
          showControls: true,
          strictRelatedVideos: true,
        ),
      ),
    );
    return AspectRatio(
      aspectRatio: 16 / 9,
      child: YoutubePlayer(controller: controller),
    );
  });
}

final Map<String, YoutubePlayerController> _cineControllers = {};
final Map<String, String> _cineVideoIds = {};
final Map<String, Widget> _cinePlayers = {};
final Map<String, void Function()> _cineTapHandlers = {};

/// Reproductor de «Cine juntos»: sin controles propios (los
/// controles son los de la app y mandan sobre los dos lados a
/// la vez vía el estado compartido), arranca solo y en
/// silencio, igual que el iframe de la web.
Widget cinePlayer(String key, String videoId) {
  var controller = _cineControllers[key];
  if (controller == null) {
    controller = YoutubePlayerController.fromVideoId(
      videoId: videoId,
      autoPlay: true,
      params: const YoutubePlayerParams(
        mute: true,
        showControls: false,
        showFullscreenButton: false,
        strictRelatedVideos: true,
      ),
    );
    _cineControllers[key] = controller;
    _cineVideoIds[key] = videoId;
  } else if (_cineVideoIds[key] != videoId) {
    _cineVideoIds[key] = videoId;
    controller.loadVideoById(videoId: videoId);
  }
  return _cinePlayers.putIfAbsent('$key|$videoId', () {
    return AspectRatio(
      aspectRatio: 16 / 9,
      child: YoutubePlayer(controller: controller!),
    );
  });
}

/// Comando al reproductor de cine: los mismos nombres de
/// función que usa la versión web contra la API de iframe
/// (playVideo, pauseVideo, seekTo con segundos, unMute).
void cineCommand(String key, String func, [double? arg]) {
  final controller = _cineControllers[key];
  if (controller == null) return;
  () async {
    try {
      switch (func) {
        case 'playVideo':
          await controller.playVideo();
        case 'pauseVideo':
          await controller.pauseVideo();
        case 'seekTo':
          await controller.seekTo(
            seconds: arg ?? 0,
            allowSeekAhead: true,
          );
        case 'unMute':
          await controller.unMute();
        case 'mute':
          await controller.mute();
      }
    } catch (_) {}
  }();
}

/// Registra qué hacer cuando el usuario toca el reproductor
/// de cine (mostrar/ocultar el chip de sonido).
void setCineTapHandler(String key, void Function() handler) {
  _cineTapHandlers[key] = handler;
}

/// Capa de toques sobre el reproductor de cine: en móvil un
/// detector de gestos de Flutter sobre el WebView recibe los
/// toques antes que el reproductor, así que el botón de
/// YouTube del video no se roba al usuario del chat.
Widget cineTapOverlay(String key) {
  return GestureDetector(
    behavior: HitTestBehavior.opaque,
    onTap: () {
      final h = _cineTapHandlers[key];
      if (h != null) h();
    },
    child: const SizedBox.expand(),
  );
}

/// Título de un video de YouTube vía su oEmbed oficial (sin
/// clave). Si algo falla devuelve null y la interfaz muestra
/// solo «YouTube» como texto del enlace.
Future<String?> fetchYoutubeTitle(String videoId) async {
  HttpClient? client;
  try {
    client = HttpClient();
    final url = 'https://www.youtube.com/oembed?url='
        'https://www.youtube.com/watch?v=$videoId&format=json';
    final req = await client.getUrl(Uri.parse(url));
    final res = await req.close();
    if (res.statusCode != 200) return null;
    final body = await res.transform(utf8.decoder).join();
    final data = jsonDecode(body);
    if (data is Map && data['title'] is String) {
      return data['title'] as String;
    }
  } catch (_) {
    return null;
  } finally {
    client?.close(force: true);
  }
  return null;
}
