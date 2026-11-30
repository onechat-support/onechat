// Capacidades en plataformas con dart:io (Android/iOS):
// abrir enlaces externos en el navegador del sistema y
// elegir fotos del equipo para la Galería / foto de perfil.
import 'dart:typed_data';

import 'package:image_picker/image_picker.dart';
import 'package:url_launcher/url_launcher.dart';

/// Abre el enlace en el navegador del sistema (la app no
/// secuestra al usuario en un visor interno).
void openExternalUrl(String url) {
  () async {
    try {
      final uri = Uri.parse(url);
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {}
  }();
}

final ImagePicker _picker = ImagePicker();

/// Abre el selector de fotos del sistema y devuelve los bytes
/// de la imagen elegida junto a su nombre, o null si el
/// usuario cancela. El selector limita el tamaño (máx.
/// 1600 px, calidad 85) como hace la conversión a JPEG de la
/// web: las fotos no suben a tamaño completo.
Future<(Uint8List, String)?> pickImageBytes() async {
  try {
    final file = await _picker.pickImage(
      source: ImageSource.gallery,
      maxWidth: 1600,
      maxHeight: 1600,
      imageQuality: 85,
    );
    if (file == null) return null;
    final bytes = await file.readAsBytes();
    var name = file.name;
    if (!name.contains('.')) name = '$name.jpg';
    return (bytes, name);
  } catch (_) {
    return null;
  }
}
