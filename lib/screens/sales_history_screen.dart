import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../models/sale_record.dart';
import '../services/database_service.dart';
import '../services/printer_service.dart';

class SalesHistoryScreen extends StatefulWidget {
  final DatabaseService db;
  final PrinterService? printer;

  const SalesHistoryScreen({
    super.key,
    required this.db,
    this.printer,
  });

  @override
  State<SalesHistoryScreen> createState() => _SalesHistoryScreenState();
}

class _SalesHistoryScreenState extends State<SalesHistoryScreen> {
  String _filterMode = 'ALL'; // ALL | ACTIVE | AUDIT

  PrinterService get _printer => widget.printer ?? PrinterService.instance;

  Future<void> _reprintRecord(SaleRecord rec) async {
    final ok = await _printer.printSaleRecords([rec]);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          _printer.lastStatus.isNotEmpty
              ? _printer.lastStatus
              : (ok ? 'Đã gửi lệnh in lại thành công' : 'In thất bại'),
        ),
      ),
    );
  }

  Future<void> _openAdminEditDialog(SaleRecord rec) async {
    final customerCtrl = TextEditingController(text: rec.customerName);
    final nameCtrl = TextEditingController(text: rec.drinkName);
    final qtyCtrl = TextEditingController(text: rec.quantity.toString());
    final amountCtrl = TextEditingController(text: rec.totalAmount.toString());
    String size = rec.size;
    String status = rec.status;
    String paymentMethod = rec.paymentMethod;

    await showDialog<void>(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            return AlertDialog(
              title: const Text('Sửa Bản Ghi DB (Admin)'),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextField(
                      controller: customerCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Tên khách',
                        hintText: 'Khách lẻ',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 10),
                    DropdownButtonFormField<String>(
                      value: paymentMethod,
                      decoration: const InputDecoration(
                        labelText: 'Thanh toán',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                      items: const [
                        DropdownMenuItem(
                          value: PaymentMethod.cash,
                          child: Text('Tiền mặt'),
                        ),
                        DropdownMenuItem(
                          value: PaymentMethod.transfer,
                          child: Text('Chuyển khoản'),
                        ),
                      ],
                      onChanged: (v) {
                        if (v != null) setDialogState(() => paymentMethod = v);
                      },
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: nameCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Tên món',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: DropdownButtonFormField<String>(
                            value: size,
                            decoration: const InputDecoration(
                              labelText: 'Size',
                              border: OutlineInputBorder(),
                              isDense: true,
                            ),
                            items: const [
                              DropdownMenuItem(value: 'M', child: Text('Size M')),
                              DropdownMenuItem(value: 'L', child: Text('Size L')),
                            ],
                            onChanged: (v) {
                              if (v != null) setDialogState(() => size = v);
                            },
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: qtyCtrl,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                              labelText: 'Số lượng',
                              border: OutlineInputBorder(),
                              isDense: true,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: amountCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Số tiền (VNĐ)',
                        suffixText: '₫',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 10),
                    DropdownButtonFormField<String>(
                      value: status,
                      decoration: const InputDecoration(
                        labelText: 'Trạng thái',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                      items: const [
                        DropdownMenuItem(
                          value: SaleRecordStatus.active,
                          child: Text('ACTIVE (Hiệu lực)'),
                        ),
                        DropdownMenuItem(
                          value: SaleRecordStatus.adjusted,
                          child: Text('ADJUSTED (Đã điều chỉnh)'),
                        ),
                        DropdownMenuItem(
                          value: SaleRecordStatus.voided,
                          child: Text('VOIDED (Đã huỷ)'),
                        ),
                      ],
                      onChanged: (v) {
                        if (v != null) setDialogState(() => status = v);
                      },
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(ctx).pop(),
                  child: const Text('Huỷ'),
                ),
                FilledButton(
                  onPressed: () async {
                    final name = nameCtrl.text.trim();
                    final qty = int.tryParse(qtyCtrl.text.trim()) ?? 1;
                    final amount = int.tryParse(amountCtrl.text.trim()) ?? 0;
                    if (name.isEmpty || qty <= 0 || amount < 0) return;

                    Navigator.of(ctx).pop();
                    await widget.db.adminUpdateSaleRecord(
                      rec.copyWith(
                        customerName: customerCtrl.text.trim(),
                        paymentMethod: paymentMethod,
                        drinkName: name,
                        size: size,
                        quantity: qty,
                        totalAmount: amount,
                        status: status,
                      ),
                    );
                    if (!mounted) return;
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('Đã cập nhật bản ghi trong Database'),
                      ),
                    );
                  },
                  child: const Text('Lưu DB'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  Future<void> _confirmDeleteRecord(SaleRecord rec) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Xoá Bản Ghi DB'),
        content: Text(
          'Bạn có chắc muốn xoá vĩnh viễn đơn "${rec.quantity}x ${rec.drinkName}" khỏi Database?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Huỷ'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.redAccent),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Xoá vĩnh viễn'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await widget.db.adminDeleteSaleRecord(rec.id);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Đã xoá bản ghi khỏi Database')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final currencyFmt =
        NumberFormat.currency(locale: 'vi_VN', symbol: '₫', decimalDigits: 0);
    final dateTimeFmt = DateFormat('dd/MM/yyyy - HH:mm:ss');

    final isAdmin = widget.db.isAdmin;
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
        title: Text(
          isAdmin ? 'Lịch Sử DB & Kiểm Toán' : 'Lịch Sử DB (Chỉ xem & In)',
        ),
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
          if (!isAdmin)
            Container(
              width: double.infinity,
              margin: const EdgeInsets.fromLTRB(14, 0, 14, 8),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: Colors.green.shade50,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: Colors.green.shade200),
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.visibility_outlined,
                    color: Colors.green.shade800,
                    size: 18,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Chế độ Nhân viên: Chỉ xem lịch sử DB & In lại bill (Không có quyền sửa hoặc xoá)',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: Colors.green.shade900,
                      ),
                    ),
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
                        isAdmin: isAdmin,
                        currencyFmt: currencyFmt,
                        dateTimeFmt: dateTimeFmt,
                        onReprint: () => _reprintRecord(rec),
                        onEdit: () => _openAdminEditDialog(rec),
                        onDelete: () => _confirmDeleteRecord(rec),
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
  final bool isAdmin;
  final NumberFormat currencyFmt;
  final DateFormat dateTimeFmt;
  final VoidCallback onReprint;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  const _SaleAuditCard({
    required this.record,
    required this.isAdmin,
    required this.currencyFmt,
    required this.dateTimeFmt,
    required this.onReprint,
    required this.onEdit,
    required this.onDelete,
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
                Row(
                  children: [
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
                    IconButton(
                      tooltip: 'In lại tem / bill',
                      visualDensity: VisualDensity.compact,
                      icon: const Icon(Icons.print_outlined, size: 18),
                      onPressed: onReprint,
                    ),
                    if (isAdmin) ...[
                      IconButton(
                        tooltip: 'Sửa trực tiếp DB',
                        visualDensity: VisualDensity.compact,
                        icon: const Icon(Icons.edit_outlined, size: 18),
                        onPressed: onEdit,
                      ),
                      IconButton(
                        tooltip: 'Xoá khỏi DB',
                        visualDensity: VisualDensity.compact,
                        icon: const Icon(
                          Icons.delete_outline,
                          size: 18,
                          color: Colors.redAccent,
                        ),
                        onPressed: onDelete,
                      ),
                    ],
                  ],
                ),
              ],
            ),
            const SizedBox(height: 4),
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
              'Khách: ${record.customerName.isEmpty ? "Khách lẻ" : record.customerName} • ${record.paymentMethodLabel}',
              style: TextStyle(
                color: Colors.teal.shade800,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 2),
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
