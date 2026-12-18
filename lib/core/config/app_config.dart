/// Environment configuration injected at build/run time via
/// `--dart-define-from-file=config.json`.
///
/// SECURITY: Only the Supabase URL and publishable key are permitted here.
/// Never place secret or service-role keys in Flutter source or build defines.
class AppConfig {
  const AppConfig._();

  static const String supabaseUrl = String.fromEnvironment('SUPABASE_URL');
  static const String supabasePublishableKey =
      String.fromEnvironment('SUPABASE_PUBLISHABLE_KEY');

  static bool get isConfigured =>
      supabaseUrl.isNotEmpty &&
      supabasePublishableKey.isNotEmpty &&
      !supabaseUrl.contains('YOUR_PROJECT_REF') &&
      !supabasePublishableKey.contains('PASTE_PUBLISHABLE_KEY_HERE');
}
