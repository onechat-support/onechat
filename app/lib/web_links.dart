/// Utilidades de plataforma: abrir enlaces externos (la
/// página personal del sitio oficial) y elegir una foto del
/// equipo para la Galería. En web vive en web_links_web.dart;
/// en Android/iOS, en web_links_io.dart con plugins; en el
/// resto, un respaldo sin efecto.
library;

export 'web_links_stub.dart'
    if (dart.library.html) 'web_links_web.dart'
    if (dart.library.io) 'web_links_io.dart';
