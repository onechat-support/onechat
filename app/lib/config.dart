/// Configuración pública del cliente ONEchat.
///
/// Estos dos valores son PÚBLICOS por diseño: la URL del proyecto y la
/// clave "publishable" de Supabase están hechas para vivir en las apps
/// cliente. La seguridad no depende de ocultarlos: la imponen las
/// políticas RLS de la base de datos y las funciones de servidor.
/// La clave secreta (service_role) jamás va en el cliente.
class AppConfig {
  /// Sello visible de la versión (Perfil): sirve para confirmar
  /// qué tan fresca es la copia que el navegador está ejecutando.
  static const appVersion = '2026.12.29.1';

  /// uid de UNO, el bot anfitrión (v1.31): la app lo reconoce
  /// para mostrar su pastilla «BOT» junto al nickname. UNO se
  /// identifica siempre como bot; jamás finge ser un usuario.
  static const botUid = 'f8b3165e-193a-41ad-b6eb-bc358691b780';

  /// uid de Nova, la anfitriona IA de la sala Ayuda: la app
  /// la reconoce para mostrarla presente en el listado de
  /// usuarios de Ayuda (2026-12-29, pedido de Mario: al
  /// entrar la sala parecía vacía porque Nova vive en el
  /// servidor y no mantiene conexión de presencia) y para
  /// su pastilla «BOT». Nova se identifica siempre como IA;
  /// jamás finge ser una usuaria humana.
  static const novaUid = '843eb0a7-2918-4b2b-b74a-0d3d742d87af';

  /// Sitio oficial (lugar web definitivo): portada, Comunidad
  /// y páginas personales con Galería en `/u/<nickname>`.
  static const siteBaseUrl = 'https://getonechat.com';

  static const supabaseUrl = 'https://jsdyoqmgdkqlkucebjmt.supabase.co';
  static const supabasePublishableKey =
      'sb_publishable_FE28e094cucvLYdDFlnxKQ_dxlKjXO-';
}
