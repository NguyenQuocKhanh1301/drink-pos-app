class CloudConfig {
  /// Điền URL và Anon Key từ Supabase Project Settings -> API
  /// Nếu để trống hoặc giá trị mặc định, ứng dụng sẽ tự động chạy ở chế độ
  /// Local Storage (lưu cục bộ trên thiết bị) và đồng bộ ngay khi được cấu hình.
  static const String supabaseUrl = String.fromEnvironment(
    'SUPABASE_URL',
    defaultValue: 'YOUR_SUPABASE_PROJECT_URL',
  );

  static const String supabaseAnonKey = String.fromEnvironment(
    'SUPABASE_ANON_KEY',
    defaultValue: 'YOUR_SUPABASE_ANON_KEY',
  );

  static bool get isCloudConfigured =>
      supabaseUrl.isNotEmpty &&
      supabaseUrl != 'YOUR_SUPABASE_PROJECT_URL' &&
      supabaseAnonKey.isNotEmpty &&
      supabaseAnonKey != 'YOUR_SUPABASE_ANON_KEY';
}
