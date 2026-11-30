class Drink {
  final String id;
  final String category;
  final String name;
  final int basePrice; // Giá gốc Size M/vừa (VNĐ)
  final int sizeLExtra; // Phụ thu Size L/XL (VNĐ, 0 nếu 1 size)
  final bool isActive;
  final DateTime updatedAt;

  const Drink({
    required this.id,
    this.category = 'Cà Phê',
    required this.name,
    required this.basePrice,
    this.sizeLExtra = 5000,
    this.isActive = true,
    required this.updatedAt,
  });

  int priceForSize(String size) {
    return size.toUpperCase() == 'L' ? basePrice + sizeLExtra : basePrice;
  }

  Drink copyWith({
    String? id,
    String? category,
    String? name,
    int? basePrice,
    int? sizeLExtra,
    bool? isActive,
    DateTime? updatedAt,
  }) {
    return Drink(
      id: id ?? this.id,
      category: category ?? this.category,
      name: name ?? this.name,
      basePrice: basePrice ?? this.basePrice,
      sizeLExtra: sizeLExtra ?? this.sizeLExtra,
      isActive: isActive ?? this.isActive,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  factory Drink.fromJson(Map<String, dynamic> json) {
    return Drink(
      id: json['id'].toString(),
      category: (json['category'] as String?)?.trim().isNotEmpty == true
          ? (json['category'] as String).trim()
          : 'Khác',
      name: json['name'] as String,
      basePrice: (json['base_price'] as num).toInt(),
      sizeLExtra: (json['size_l_extra'] as num?)?.toInt() ?? 5000,
      isActive: (json['is_active'] as bool?) ?? true,
      updatedAt: json['updated_at'] != null
          ? DateTime.parse(json['updated_at'].toString()).toLocal()
          : DateTime.now(),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'category': category,
      'name': name,
      'base_price': basePrice,
      'size_l_extra': sizeLExtra,
      'is_active': isActive,
      'updated_at': updatedAt.toUtc().toIso8601String(),
    };
  }
}
