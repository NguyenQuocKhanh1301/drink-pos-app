class SaleRecordStatus {
  static const String active = 'ACTIVE';
  static const String adjusted = 'ADJUSTED';
  static const String voided = 'VOIDED';
}

class PaymentMethod {
  static const String cash = 'CASH';
  static const String transfer = 'TRANSFER';
}

class SaleRecord {
  final String id;
  final DateTime createdAt; // Ngày giờ tạo đơn
  final String drinkName; // Tên món
  final String size; // Size M / L
  final String sugarLevel; // Mức đường
  final String iceLevel; // Mức đá
  final List<String> toppings; // Danh sách tên topping
  final int quantity; // Số lượng ly
  final int totalAmount; // Số tiền (VNĐ)
  final String customerName; // Tên khách trong chu kỳ đơn
  final String paymentMethod; // 'CASH' | 'TRANSFER'

  // Các trường kiểm toán theo Plan 1 (Sổ cái bất biến)
  final String status; // 'ACTIVE' | 'ADJUSTED' | 'VOIDED'
  final String createdBy; // Tài khoản người tạo
  final String? parentRecordId; // ID đơn gốc nếu là bản ghi sửa lại
  final String? replacedById; // ID bản ghi thay thế nếu đơn này đã bị sửa
  final String? adjustmentReason; // Lý do sửa hoặc huỷ
  final int amountDiff; // Chênh lệch tiền so với đơn gốc (+ tăng / - giảm)
  final DateTime? adjustedAt; // Thời điểm bị sửa hoặc huỷ
  final String? adjustedBy; // Tài khoản thực hiện sửa hoặc huỷ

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
    this.customerName = '',
    this.paymentMethod = PaymentMethod.cash,
    this.status = SaleRecordStatus.active,
    this.createdBy = 'admin',
    this.parentRecordId,
    this.replacedById,
    this.adjustmentReason,
    this.amountDiff = 0,
    this.adjustedAt,
    this.adjustedBy,
  });

  bool get isActive => status == SaleRecordStatus.active;
  bool get isAdjusted => status == SaleRecordStatus.adjusted;
  bool get isVoided => status == SaleRecordStatus.voided;
  bool get isTransfer => paymentMethod.toUpperCase() == PaymentMethod.transfer;
  String get paymentMethodLabel => isTransfer ? 'Chuyển khoản' : 'Tiền mặt';

  /// Chuỗi hiển thị tóm tắt tuỳ chọn của món
  String get optionsSummary {
    final toppingText =
        toppings.isEmpty ? 'Không topping' : 'Topping: ${toppings.join(", ")}';
    return 'Size $size • Đường $sugarLevel • $iceLevel • $toppingText';
  }

  String get fullSummary => '${quantity}x $drinkName ($optionsSummary)';

  SaleRecord copyWith({
    String? id,
    DateTime? createdAt,
    String? drinkName,
    String? size,
    String? sugarLevel,
    String? iceLevel,
    List<String>? toppings,
    int? quantity,
    int? totalAmount,
    String? customerName,
    String? paymentMethod,
    String? status,
    String? createdBy,
    String? parentRecordId,
    String? replacedById,
    String? adjustmentReason,
    int? amountDiff,
    DateTime? adjustedAt,
    String? adjustedBy,
  }) {
    return SaleRecord(
      id: id ?? this.id,
      createdAt: createdAt ?? this.createdAt,
      drinkName: drinkName ?? this.drinkName,
      size: size ?? this.size,
      sugarLevel: sugarLevel ?? this.sugarLevel,
      iceLevel: iceLevel ?? this.iceLevel,
      toppings: toppings ?? this.toppings,
      quantity: quantity ?? this.quantity,
      totalAmount: totalAmount ?? this.totalAmount,
      customerName: customerName ?? this.customerName,
      paymentMethod: paymentMethod ?? this.paymentMethod,
      status: status ?? this.status,
      createdBy: createdBy ?? this.createdBy,
      parentRecordId: parentRecordId ?? this.parentRecordId,
      replacedById: replacedById ?? this.replacedById,
      adjustmentReason: adjustmentReason ?? this.adjustmentReason,
      amountDiff: amountDiff ?? this.amountDiff,
      adjustedAt: adjustedAt ?? this.adjustedAt,
      adjustedBy: adjustedBy ?? this.adjustedBy,
    );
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
      customerName: (json['customer_name'] as String?) ?? '',
      paymentMethod: (json['payment_method'] as String?) ?? PaymentMethod.cash,
      status: (json['status'] as String?) ?? SaleRecordStatus.active,
      createdBy: (json['created_by'] as String?) ?? 'admin',
      parentRecordId: json['parent_record_id']?.toString(),
      replacedById: json['replaced_by_id']?.toString(),
      adjustmentReason: json['adjustment_reason'] as String?,
      amountDiff: (json['amount_diff'] as num?)?.toInt() ?? 0,
      adjustedAt: json['adjusted_at'] != null
          ? DateTime.parse(json['adjusted_at'].toString()).toLocal()
          : null,
      adjustedBy: json['adjusted_by'] as String?,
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
      'customer_name': customerName,
      'payment_method': paymentMethod,
      'status': status,
      'created_by': createdBy,
      'parent_record_id': parentRecordId,
      'replaced_by_id': replacedById,
      'adjustment_reason': adjustmentReason,
      'amount_diff': amountDiff,
      'adjusted_at': adjustedAt?.toUtc().toIso8601String(),
      'adjusted_by': adjustedBy,
    };
  }
}
