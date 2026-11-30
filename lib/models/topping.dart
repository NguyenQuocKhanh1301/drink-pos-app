class Topping {
  final String id;
  final String name;
  final int price; // Giá cộng thêm (VNĐ)
  final bool isActive;

  const Topping({
    required this.id,
    required this.name,
    required this.price,
    this.isActive = true,
  });

  Topping copyWith({
    String? id,
    String? name,
    int? price,
    bool? isActive,
  }) {
    return Topping(
      id: id ?? this.id,
      name: name ?? this.name,
      price: price ?? this.price,
      isActive: isActive ?? this.isActive,
    );
  }

  factory Topping.fromJson(Map<String, dynamic> json) {
    return Topping(
      id: json['id'].toString(),
      name: json['name'] as String,
      price: (json['price'] as num).toInt(),
      isActive: (json['is_active'] as bool?) ?? true,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'name': name,
      'price': price,
      'is_active': isActive,
    };
  }
}
