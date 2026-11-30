class AppUser {
  final String id;
  final String username;
  final String password;
  final String displayName;
  final String role; // 'admin' | 'staff'
  final bool isActive;
  final DateTime createdAt;

  const AppUser({
    required this.id,
    required this.username,
    required this.password,
    required this.displayName,
    required this.role,
    this.isActive = true,
    required this.createdAt,
  });

  bool get isAdmin => role == 'admin';
  bool get isStaff => role == 'staff';

  AppUser copyWith({
    String? id,
    String? username,
    String? password,
    String? displayName,
    String? role,
    bool? isActive,
    DateTime? createdAt,
  }) {
    return AppUser(
      id: id ?? this.id,
      username: username ?? this.username,
      password: password ?? this.password,
      displayName: displayName ?? this.displayName,
      role: role ?? this.role,
      isActive: isActive ?? this.isActive,
      createdAt: createdAt ?? this.createdAt,
    );
  }

  factory AppUser.fromJson(Map<String, dynamic> json) {
    return AppUser(
      id: json['id'].toString(),
      username: json['username'] as String,
      password: (json['password_text'] ?? json['password'] ?? '') as String,
      displayName: (json['display_name'] as String?) ?? json['username'] as String,
      role: (json['role'] as String?) ?? 'staff',
      isActive: (json['is_active'] as bool?) ?? true,
      createdAt: json['created_at'] != null
          ? DateTime.parse(json['created_at'].toString()).toLocal()
          : DateTime.now(),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'username': username,
      'password_text': password,
      'display_name': displayName,
      'role': role,
      'is_active': isActive,
      'created_at': createdAt.toUtc().toIso8601String(),
    };
  }
}
