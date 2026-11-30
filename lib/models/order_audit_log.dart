class OrderAuditLog {
  final String id;
  final DateTime createdAt;
  final String actionType; // 'EDIT' | 'VOID'
  final String originalRecordId;
  final String? newRecordId;
  final String oldSummary;
  final String newSummary;
  final int oldAmount;
  final int newAmount;
  final int amountDiff;
  final String reason;
  final String performedBy;

  const OrderAuditLog({
    required this.id,
    required this.createdAt,
    required this.actionType,
    required this.originalRecordId,
    this.newRecordId,
    required this.oldSummary,
    required this.newSummary,
    required this.oldAmount,
    required this.newAmount,
    required this.amountDiff,
    required this.reason,
    required this.performedBy,
  });

  factory OrderAuditLog.fromJson(Map<String, dynamic> json) {
    return OrderAuditLog(
      id: json['id'].toString(),
      createdAt: DateTime.parse(json['created_at'].toString()).toLocal(),
      actionType: (json['action_type'] as String?) ?? 'EDIT',
      originalRecordId: json['original_record_id'].toString(),
      newRecordId: json['new_record_id']?.toString(),
      oldSummary: (json['old_summary'] as String?) ?? '',
      newSummary: (json['new_summary'] as String?) ?? '',
      oldAmount: (json['old_amount'] as num?)?.toInt() ?? 0,
      newAmount: (json['new_amount'] as num?)?.toInt() ?? 0,
      amountDiff: (json['amount_diff'] as num?)?.toInt() ?? 0,
      reason: (json['reason'] as String?) ?? '',
      performedBy: (json['performed_by'] as String?) ?? '',
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'created_at': createdAt.toUtc().toIso8601String(),
      'action_type': actionType,
      'original_record_id': originalRecordId,
      'new_record_id': newRecordId,
      'old_summary': oldSummary,
      'new_summary': newSummary,
      'old_amount': oldAmount,
      'new_amount': newAmount,
      'amount_diff': amountDiff,
      'reason': reason,
      'performed_by': performedBy,
    };
  }
}
