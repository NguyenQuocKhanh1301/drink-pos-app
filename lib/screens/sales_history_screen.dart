import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../models/sale_record.dart';
import '../services/database_service.dart';

class SalesHistoryScreen extends StatefulWidget {
  final DatabaseService db;

  const SalesHistoryScreen({super.key, required this.db});

  @override
  State<SalesHistoryScreen> createState() => _SalesHistoryScreenState();
}

class _SalesHistoryScreenState extends State<SalesHistoryScreen> {
  String _filterMode = 'ALL'; // ALL | ACTIVE | AUDIT

  @override
  Widget build(BuildContext context) {
    final currencyFmt =
        NumberFormat.currency(locale: 'vi_VN', symbol: '₫', decimalDigits: 0);
    final dateTimeFmt = DateFormat('dd/MM/yyyy - HH:mm:ss');

    final allRecords = widget.db.salesRecords;
    final activeRecords = widget.db.activeSalesRecords;
    final totalRevenue =
        activeRecords.fold<int>(0, (sum, item) => sum + item.totalAmount);
    final totalCups =
        activeRecords.fold<int>(0, (sum, item) => sum + item.quantity);

    final auditCount = widget.db.totalAuditActions;
    final reducedAmount = widget.db.totalAuditReducedAmount;

    final displayedRecords = allRecords.where((r) {
      if (_filterMode == 'ACTIVE') return r.isActive;
      if (_filterMode == 'AUDIT') {
        return !r.isActive || r.parentRecordId != null;
      }
      return true;
    }).toList();

    return Scaffold(
      appBar: AppBar(
        title: const Text('Lịch Sử DB & Kiểm Toán'),
        actions: [
          IconButton(
            tooltip: 'Tải lại từ Database',
            onPressed: widget.db.isLoading ? null : () => widget.db.refreshAll(),
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: Column(
        children: [
          Container(
            margin: const EdgeInsets.fromLTRB(14, 14, 14, 8),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [Colors.teal.shade700, Colors.teal.shade500],
              ),
              borderRadius: BorderRadius.circular(16),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceAround,
              children: [
                Column(
                  children: [
                    const Text(
                      'Số ly hiệu lực',
                      style: TextStyle(color: Colors.white70, fontSize: 12),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '$totalCups ly',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
                Container(width: 1, height: 36, color: Colors.white30),
                Column(
                  children: [
                    const Text(
                      'Doanh thu thực',
                      style: TextStyle(color: Colors.white70, fontSize: 12),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      currencyFmt.format(totalRevenue),
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          if (auditCount > 0)
            Container(
              width: double.infinity,
              margin: const EdgeInsets.fromLTRB(14, 0, 14, 8),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
              decoration: BoxDecoration(
                color: Colors.orange.shade50,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: Colors.orange.shade200),
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.warning_amber_rounded,
                    color: Colors.orange.shade800,
                    size: 20,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Kiểm toán Plan 1: $auditCount lần sửa/huỷ • Tiền giảm trừ: ${currencyFmt.format(reducedAmount)}',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: Colors.orange.shade900,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Row(
              children: [
                ChoiceChip(
                  label: Text('Tất cả (${allRecords.length})'),
                  selected: _filterMode == 'ALL',
                  onSelected: (_) => setState(() => _filterMode = 'ALL'),
                ),
                const SizedBox(width: 8),
                ChoiceChip(
                  label: Text('Hiệu lực (${activeRecords.length})'),
                  selected: _filterMode == 'ACTIVE',
                  onSelected: (_) => setState(() => _filterMode = 'ACTIVE'),
                ),
                const SizedBox(width: 8),
                ChoiceChip(
                  label: Text('Sửa/Huỷ ($auditCount)'),
                  selected: _filterMode == 'AUDIT',
                  onSelected: (_) => setState(() => _filterMode = 'AUDIT'),
                ),
              ],
            ),
          ),
          const SizedBox(height: 6),
          Expanded(
            child: displayedRecords.isEmpty
                ? const Center(
                    child: Text(
                      'Chưa có bản ghi phù hợp trong Database.',
                      textAlign: TextAlign.center,
                    ),
                  )
                : ListView.separated(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 6,
                    ),
                    itemCount: displayedRecords.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 8),
                    itemBuilder: (context, index) {
                      final rec = displayedRecords[index];
                      return _SaleAuditCard(
                        record: rec,
                        currencyFmt: currencyFmt,
                        dateTimeFmt: dateTimeFmt,
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

class _SaleAuditCard extends StatelessWidget {
  final SaleRecord record;
  final NumberFormat currencyFmt;
  final DateFormat dateTimeFmt;

  const _SaleAuditCard({
    required this.record,
    required this.currencyFmt,
    required this.dateTimeFmt,
  });

  @override
  Widget build(BuildContext context) {
    final isStrikethrough = record.isAdjusted || record.isVoided;
    final badgeBg = record.isActive
        ? Colors.green.shade50
        : (record.isAdjusted ? Colors.orange.shade50 : Colors.red.shade50);
    final badgeFg = record.isActive
        ? Colors.green.shade800
        : (record.isAdjusted ? Colors.orange.shade900 : Colors.red.shade800);
    final badgeLabel = record.isActive
        ? (record.parentRecordId != null ? 'Đơn sửa mới' : 'Hiệu lực')
        : (record.isAdjusted ? 'ĐÃ ĐIỀU CHỈNH' : 'ĐÃ HUỶ');

    return Card(
      elevation: 1,
      color: isStrikethrough ? Colors.grey.shade50 : null,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  children: [
                    const Icon(Icons.access_time, size: 15, color: Colors.grey),
                    const SizedBox(width: 4),
                    Text(
                      dateTimeFmt.format(record.createdAt),
                      style: TextStyle(
                        color: Colors.grey.shade700,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: badgeBg,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    badgeLabel,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                      color: badgeFg,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Text(
                    '${record.quantity}x ${record.drinkName}',
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 15,
                      decoration:
                          isStrikethrough ? TextDecoration.lineThrough : null,
                    ),
                  ),
                ),
                Text(
                  currencyFmt.format(record.totalAmount),
                  style: TextStyle(
                    color: isStrikethrough
                        ? Colors.grey.shade600
                        : Colors.teal.shade800,
                    fontWeight: FontWeight.bold,
                    fontSize: 16,
                    decoration:
                        isStrikethrough ? TextDecoration.lineThrough : null,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              '${record.optionsSummary} • Tạo bởi: @${record.createdBy}',
              style: TextStyle(color: Colors.grey.shade700, fontSize: 12.5),
            ),
            if (record.adjustmentReason != null &&
                record.adjustmentReason!.isNotEmpty) ...[
              const SizedBox(height: 6),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: Colors.orange.shade50,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  'Lý do: ${record.adjustmentReason} • Người sửa: @${record.adjustedBy ?? record.createdBy}'
                  '${record.amountDiff != 0 ? " • Chênh lệch: ${record.amountDiff > 0 ? "+" : ""}${currencyFmt.format(record.amountDiff)}" : ""}',
                  style: TextStyle(
                    fontSize: 12,
                    color: Colors.orange.shade900,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
