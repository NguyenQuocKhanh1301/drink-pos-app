class SaleRecord {
  final String id;
  final DateTime createdAt; // Ngày giờ
  final String drinkName; // Tên món
  final String size; // Size M / L
  final String sugarLevel; // Mức đường
  final String iceLevel; // Mức đá
  final List<String> toppings; // Danh sách tên topping
  final int quantity; // Số lượng ly
  final int totalAmount; // Số tiền (VNĐ)

  const SaleRecord({
    required this.id,
    required this.createdAt,
    required this.drinkName,
    required this.size,
    required this.sugarLevel,
    required this.iceLevel,
    required this.toppings,
    required this.quantity,
    required this.totalAmount,
  });

  /// Chuỗi hiển thị tóm tắt tuỳ chọn của món
  String get optionsSummary {
    final toppingText =
        toppings.isEmpty ? 'Không topping' : 'Topping: ${toppings.join(", ")}';
    return 'Size $size • Đường $sugarLevel • $iceLevel • $toppingText';
  }

  /// Công thức tính tổng tiền chuẩn cho 1 dòng chọn món
  static int calculateTotal({
    required int basePrice,
    required int sizeLExtra,
    required String size,
    required List<int> toppingPrices,
    required int quantity,
  }) {
    final sizeExtra = size.toUpperCase() == 'L' ? sizeLExtra : 0;
    final toppingsTotal =
        toppingPrices.fold<int>(0, (sum, itemPrice) => sum + itemPrice);
    return (basePrice + sizeExtra + toppingsTotal) * quantity;
  }

  factory SaleRecord.fromJson(Map<String, dynamic> json) {
    final rawToppings = json['toppings'];
    final List<String> parsedToppings = rawToppings is List
        ? rawToppings.map((e) => e.toString()).toList()
        : <String>[];

    return SaleRecord(
      id: json['id'].toString(),
      createdAt: DateTime.parse(json['created_at'].toString()).toLocal(),
      drinkName: json['drink_name'] as String,
      size: (json['size'] as String?) ?? 'M',
      sugarLevel: (json['sugar_level'] as String?) ?? '100%',
      iceLevel: (json['ice_level'] as String?) ?? 'Bình thường',
      toppings: parsedToppings,
      quantity: (json['quantity'] as num?)?.toInt() ?? 1,
      totalAmount: (json['total_amount'] as num).toInt(),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'created_at': createdAt.toUtc().toIso8601String(),
      'drink_name': drinkName,
      'size': size,
      'sugar_level': sugarLevel,
      'ice_level': iceLevel,
      'toppings': toppings,
      'quantity': quantity,
      'total_amount': totalAmount,
    };
  }
}
