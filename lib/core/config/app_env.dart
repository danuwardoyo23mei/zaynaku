/// Environment configuration supplied via `--dart-define`.
/// Never hardcode API keys in source files.
abstract final class AppEnv {
  static const String supabaseUrl = String.fromEnvironment('SUPABASE_URL');
  static const String supabaseAnonKey = String.fromEnvironment('SUPABASE_ANON_KEY');
  static const String appVersion =
      String.fromEnvironment('APP_VERSION', defaultValue: '0.2.12');
  static const int appBuildNumber =
      int.fromEnvironment('APP_BUILD', defaultValue: 16);
  static const String githubRepo = 'danuwardoyo23mei/zaynaku';

  static bool get isCloudSyncConfigured =>
      supabaseUrl.isNotEmpty && supabaseAnonKey.isNotEmpty;
}
