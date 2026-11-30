/// Efectos del chat (Lote C): sonidos, vibración, pantalla
/// encendida (wakelock) y el reproductor de YouTube incrustado.
/// En web vive en fx_web.dart; en Android/iOS, en fx_io.dart
/// con plugins; en el resto, un respaldo sin efecto.
library;

export 'fx_stub.dart'
    if (dart.library.html) 'fx_web.dart'
    if (dart.library.io) 'fx_io.dart';
