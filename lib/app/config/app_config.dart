abstract final class AppConfig {
  static const baseUrl = String.fromEnvironment(
    'BASE_URL',
    defaultValue: 'https://desvitlo.netlify.app',
  );
  static const timeZone = 'Europe/Kyiv';
}
