import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../models/report_models.dart';
import '../models/sale_record.dart';
import '../services/database_service.dart';

class ReportsScreen extends StatefulWidget {
  final DatabaseService db;

  const ReportsScreen({super.key, required this.db});

  @override
  State<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends State<ReportsScreen> {
  static const String _allPeriodsKey = '__ALL__';

  final NumberFormat _currencyFmt =
      NumberFormat.currency(locale: 'vi_VN', symbol: '₫', decimalDigits: 0);
  final NumberFormat _compactCurrencyFmt =
      NumberFormat.compact(locale: 'vi_VN');
  final DateFormat _dateFmt = DateFormat('dd/MM/yyyy');

  ReportPeriodType _periodType = ReportPeriodType.weekly;
  String _selectedPeriodKey = _allPeriodsKey;
  String _selectedStaffUsername = _allPeriodsKey;
  late DateTime _fromDate;
  late DateTime _toDate;
  bool _compareMode = false;
  String? _compareKeyA;
  String? _compareKeyB;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _toDate = DateTime(now.year, now.month, now.day);
    _fromDate = DateTime(now.year, now.month - 2, 1);
  }

  String get _periodTitle {
    switch (_periodType) {
      case ReportPeriodType.weekly:
        return 'Tuần';
      case ReportPeriodType.monthly:
        return 'Tháng';
      case ReportPeriodType.quarterly:
        return 'Quý';
    }
  }

  Future<void> _pickDate({required bool isFrom}) async {
    final initial = isFrom ? _fromDate : _toDate;
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(2024, 1, 1),
      lastDate: DateTime(2030, 12, 31),
    );
    if (picked == null) return;
    setState(() {
      if (isFrom) {
        _fromDate = picked;
        if (_fromDate.isAfter(_toDate)) _toDate = picked;
      } else {
        _toDate = picked;
        if (_toDate.isBefore(_fromDate)) _fromDate = picked;
      }
      _selectedPeriodKey = _allPeriodsKey;
    });
  }

  void _applyPreset(String preset) {
    final now = DateTime.now();
    setState(() {
      if (preset == 'MONTH') {
        _fromDate = DateTime(now.year, now.month, 1);
        _toDate = DateTime(now.year, now.month, now.day);
      } else if (preset == '6M') {
        _fromDate = DateTime(now.year, now.month - 5, 1);
        _toDate = DateTime(now.year, now.month, now.day);
      } else {
        _fromDate = DateTime(now.year, 1, 1);
        _toDate = DateTime(now.year, 12, 31);
      }
      _selectedPeriodKey = _allPeriodsKey;
    });
  }

  Future<void> _openPeriodOrdersEditor(PeriodReportBucket bucket) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            final periodRecords = widget.db.salesRecords.where((r) {
              final local = r.createdAt.toLocal();
              return !local.isBefore(bucket.startDate) &&
                  local.isBefore(bucket.endDate);
            }).toList();

            return Container(
              padding: const EdgeInsets.fromLTRB(18, 16, 18, 22),
              constraints: BoxConstraints(
                maxHeight: MediaQuery.of(context).size.height * 0.78,
              ),
              decoration: const BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Quản lý đơn: ${bucket.label}',
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                      IconButton(
                        onPressed: () => Navigator.of(ctx).pop(),
                        icon: const Icon(Icons.close),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Flexible(
                    child: periodRecords.isEmpty
                        ? const Padding(
                            padding: EdgeInsets.symmetric(vertical: 24),
                            child: Center(
                              child: Text('Không còn đơn hàng nào trong kỳ này.'),
                            ),
                          )
                        : ListView.separated(
                            shrinkWrap: true,
                            itemCount: periodRecords.length,
                            separatorBuilder: (_, __) =>
                                const SizedBox(height: 8),
                            itemBuilder: (_, idx) {
                              final rec = periodRecords[idx];
                              return Card(
                                child: ListTile(
                                  title: Text(
                                    '${rec.quantity}x ${rec.drinkName} (${rec.size})',
                                    style: const TextStyle(
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                  subtitle: Text(
                                    '${_currencyFmt.format(rec.totalAmount)} • ${rec.status}',
                                  ),
                                  trailing: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      IconButton(
                                        icon: const Icon(Icons.edit_outlined),
                                        onPressed: () async {
                                          await _showQuickEditAmountDialog(rec);
                                          setSheetState(() {});
                                        },
                                      ),
                                      IconButton(
                                        icon: const Icon(
                                          Icons.delete_outline,
                                          color: Colors.redAccent,
                                        ),
                                        onPressed: () async {
                                          await widget.db
                                              .adminDeleteSaleRecord(rec.id);
                                          setSheetState(() {});
                                        },
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            },
                          ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  Future<void> _showQuickEditAmountDialog(SaleRecord rec) async {
    final nameCtrl = TextEditingController(text: rec.drinkName);
    final qtyCtrl = TextEditingController(text: rec.quantity.toString());
    final amountCtrl = TextEditingController(text: rec.totalAmount.toString());

    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Sửa Đơn Trong Báo Cáo'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: nameCtrl,
              decoration: const InputDecoration(
                labelText: 'Tên món',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: qtyCtrl,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: 'Số lượng',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: amountCtrl,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: 'Số tiền (VNĐ)',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Huỷ'),
          ),
          FilledButton(
            onPressed: () async {
              final name = nameCtrl.text.trim();
              final qty = int.tryParse(qtyCtrl.text.trim()) ?? rec.quantity;
              final amount =
                  int.tryParse(amountCtrl.text.trim()) ?? rec.totalAmount;
              if (name.isEmpty || qty <= 0 || amount < 0) return;
              Navigator.of(ctx).pop();
              await widget.db.adminUpdateSaleRecord(
                rec.copyWith(drinkName: name, quantity: qty, totalAmount: amount),
              );
            },
            child: const Text('Lưu'),
          ),
        ],
      ),
    );
  }

  Future<void> _confirmDeletePeriod(PeriodReportBucket bucket) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Xoá Dữ Liệu Kỳ Báo Cáo'),
        content: Text(
          'Bạn có chắc muốn xoá toàn bộ đơn hàng trong "${bucket.label}"?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Huỷ'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.redAccent),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Xoá kỳ này'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await widget.db
          .adminDeleteRecordsInPeriod(bucket.startDate, bucket.endDate);
    }
  }

  @override
  Widget build(BuildContext context) {
    final staffList = widget.db.users;
    final buckets = widget.db.getReportBucketsInRange(
      _periodType,
      _fromDate,
      _toDate,
      staffUsername: _selectedStaffUsername,
    );
    final validKeys = buckets.map((b) => b.key).toSet();
    final activeKey =
        validKeys.contains(_selectedPeriodKey) ? _selectedPeriodKey : _allPeriodsKey;

    final filteredBuckets = activeKey == _allPeriodsKey
        ? buckets
        : buckets.where((b) => b.key == activeKey).toList();

    final startBound = DateTime(_fromDate.year, _fromDate.month, _fromDate.day);
    final endBound =
        DateTime(_toDate.year, _toDate.month, _toDate.day, 23, 59, 59, 999);
    final activeInRange = widget.db.activeSalesRecords.where((r) {
      final local = r.createdAt.toLocal();
      if (local.isBefore(startBound) || local.isAfter(endBound)) return false;
      if (_selectedStaffUsername != _allPeriodsKey &&
          r.createdBy != _selectedStaffUsername) {
        return false;
      }
      return true;
    }).toList();
    final cashRev = activeInRange
        .where((r) => !r.isTransfer)
        .fold<int>(0, (s, r) => s + r.totalAmount);
    final transferRev = activeInRange
        .where((r) => r.isTransfer)
        .fold<int>(0, (s, r) => s + r.totalAmount);

    final totalRevenue =
        filteredBuckets.fold<int>(0, (sum, b) => sum + b.totalRevenue);
    final totalCups =
        filteredBuckets.fold<int>(0, (sum, b) => sum + b.totalCups);
    final totalOrders =
        filteredBuckets.fold<int>(0, (sum, b) => sum + b.orderCount);
    final avgPerOrder =
        totalOrders > 0 ? (totalRevenue / totalOrders).round() : 0;

    final topDrinks = ReportAggregator.combineTopDrinks(filteredBuckets);
    final chartBuckets = buckets.take(8).toList().reversed.toList();

    final compareKeyA = validKeys.contains(_compareKeyA)
        ? _compareKeyA
        : (buckets.isNotEmpty ? buckets.first.key : null);
    final compareKeyB = validKeys.contains(_compareKeyB)
        ? _compareKeyB
        : (buckets.length > 1
            ? buckets[1].key
            : (buckets.isNotEmpty ? buckets.first.key : null));

    return Scaffold(
      appBar: AppBar(
        title: const Text('Báo Cáo Doanh Thu'),
        actions: [
          IconButton(
            tooltip: 'So sánh các kỳ',
            onPressed: buckets.isEmpty
                ? null
                : () => setState(() => _compareMode = !_compareMode),
            icon: Icon(
              Icons.compare_arrows,
              color: _compareMode ? Colors.teal : null,
            ),
          ),
          IconButton(
            tooltip: 'Làm mới số liệu',
            onPressed: widget.db.isLoading ? null : () => widget.db.refreshAll(),
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(14),
        children: [
          // 1. Thanh chọn chế độ: Theo Tuần | Theo Tháng | Theo Quý
          SegmentedButton<ReportPeriodType>(
            segments: const [
              ButtonSegment(
                value: ReportPeriodType.weekly,
                label: Text('Theo Tuần'),
                icon: Icon(Icons.date_range),
              ),
              ButtonSegment(
                value: ReportPeriodType.monthly,
                label: Text('Theo Tháng'),
                icon: Icon(Icons.calendar_month),
              ),
              ButtonSegment(
                value: ReportPeriodType.quarterly,
                label: Text('Theo Quý'),
                icon: Icon(Icons.analytics_outlined),
              ),
            ],
            selected: {_periodType},
            onSelectionChanged: (selection) {
              setState(() {
                _periodType = selection.first;
                _selectedPeriodKey = _allPeriodsKey;
                _compareKeyA = null;
                _compareKeyB = null;
              });
            },
          ),
          const SizedBox(height: 10),

          // 2. Chọn Range thời gian (Từ ngày - Đến ngày)
          Card(
            elevation: 1,
            child: Padding(
              padding: const EdgeInsets.all(10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () => _pickDate(isFrom: true),
                          icon: const Icon(Icons.calendar_today, size: 15),
                          label: Text('Từ: ${_dateFmt.format(_fromDate)}'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () => _pickDate(isFrom: false),
                          icon: const Icon(Icons.event, size: 15),
                          label: Text('Đến: ${_dateFmt.format(_toDate)}'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    children: [
                      ActionChip(
                        label: const Text('Tháng này'),
                        onPressed: () => _applyPreset('MONTH'),
                      ),
                      ActionChip(
                        label: const Text('6 tháng'),
                        onPressed: () => _applyPreset('6M'),
                      ),
                      ActionChip(
                        label: Text('Năm ${DateTime.now().year}'),
                        onPressed: () => _applyPreset('YEAR'),
                      ),
                      FilterChip(
                        label: const Text('So sánh kỳ'),
                        selected: _compareMode,
                        onSelected: (v) => setState(() => _compareMode = v),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  DropdownButtonFormField<String>(
                    value: _selectedStaffUsername,
                    decoration: const InputDecoration(
                      labelText: 'Báo cáo theo ID nhân viên',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                    items: [
                      DropdownMenuItem(
                        value: _allPeriodsKey,
                        child: Text('Tất cả nhân viên (${staffList.length})'),
                      ),
                      ...staffList.map(
                        (u) => DropdownMenuItem(
                          value: u.username,
                          child: Text(
                            '${u.displayName} (@${u.username} • ID: ${u.id})',
                          ),
                        ),
                      ),
                    ],
                    onChanged: (v) {
                      if (v != null) {
                        setState(() {
                          _selectedStaffUsername = v;
                          _selectedPeriodKey = _allPeriodsKey;
                          _compareKeyA = null;
                          _compareKeyB = null;
                        });
                      }
                    },
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),

          // 3. Chế độ So sánh báo cáo giữa 2 Tuần / Tháng / Quý
          if (_compareMode && buckets.isNotEmpty && compareKeyA != null && compareKeyB != null) ...[
            _ComparePeriodsCard(
              buckets: buckets,
              keyA: compareKeyA,
              keyB: compareKeyB,
              periodTitle: _periodTitle,
              currencyFmt: _currencyFmt,
              onSelectA: (v) => setState(() => _compareKeyA = v),
              onSelectB: (v) => setState(() => _compareKeyB = v),
            ),
            const SizedBox(height: 12),
          ],

          // 4. Bộ lọc chọn kỳ cụ thể hoặc tất cả các kỳ trong range
          if (buckets.isNotEmpty)
            DropdownButtonFormField<String>(
              value: activeKey,
              decoration: InputDecoration(
                labelText: 'Lọc $_periodTitle chi tiết',
                border: const OutlineInputBorder(),
                isDense: true,
              ),
              items: [
                DropdownMenuItem(
                  value: _allPeriodsKey,
                  child: Text('Tất cả các $_periodTitle (${buckets.length})'),
                ),
                ...buckets.map(
                  (b) => DropdownMenuItem(
                    value: b.key,
                    child: Text(
                      b.hasOrders ? b.label : '${b.label} (chưa có đơn)',
                    ),
                  ),
                ),
              ],
              onChanged: (val) {
                if (val != null) setState(() => _selectedPeriodKey = val);
              },
            ),
          const SizedBox(height: 12),

          // 5. 3 thẻ KPI tổng quan
          Row(
            children: [
              Expanded(
                child: _KpiCard(
                  title: 'Doanh thu',
                  value: _currencyFmt.format(totalRevenue),
                  icon: Icons.payments_outlined,
                  color: Colors.teal,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _KpiCard(
                  title: 'Tổng số ly',
                  value: '$totalCups ly',
                  icon: Icons.local_cafe_outlined,
                  color: Colors.orange.shade700,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _KpiCard(
                  title: 'TB / đơn',
                  value: _currencyFmt.format(avgPerOrder),
                  icon: Icons.receipt_outlined,
                  color: Colors.indigo,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: _KpiCard(
                  title: 'Tiền mặt',
                  value: _currencyFmt.format(cashRev),
                  icon: Icons.payments,
                  color: Colors.green.shade700,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _KpiCard(
                  title: 'Chuyển khoản',
                  value: _currencyFmt.format(transferRev),
                  icon: Icons.account_balance,
                  color: Colors.blue.shade700,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),

          Card(
            elevation: 1,
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Doanh thu theo từng ID Nhân viên',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                  ),
                  const SizedBox(height: 8),
                  ...staffList.map((u) {
                    final uRecs = widget.db.activeSalesRecords.where((r) {
                      final local = r.createdAt.toLocal();
                      if (local.isBefore(startBound) || local.isAfter(endBound)) {
                        return false;
                      }
                      return r.createdBy == u.username;
                    }).toList();
                    final uRev =
                        uRecs.fold<int>(0, (s, r) => s + r.totalAmount);
                    final uCups =
                        uRecs.fold<int>(0, (s, r) => s + r.quantity);
                    return ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      selected: _selectedStaffUsername == u.username,
                      onTap: () => setState(() {
                        _selectedStaffUsername =
                            _selectedStaffUsername == u.username
                                ? _allPeriodsKey
                                : u.username;
                        _selectedPeriodKey = _allPeriodsKey;
                      }),
                      title: Text(
                        '${u.displayName} (@${u.username})',
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      subtitle: Text(
                        'ID: ${u.id} • ${uRecs.length} đơn • $uCups ly',
                      ),
                      trailing: Text(
                        uRecs.isNotEmpty ? _currencyFmt.format(uRev) : '',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          color: Colors.teal.shade800,
                        ),
                      ),
                    );
                  }),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),

          if (buckets.isNotEmpty) ...[
            // 6. Biểu đồ cột so sánh doanh thu (các kỳ chưa có đơn để trống)
            Card(
              elevation: 1,
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Biểu đồ doanh thu theo $_periodTitle',
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 15,
                      ),
                    ),
                    const SizedBox(height: 14),
                    _RevenueBarChart(
                      buckets: chartBuckets,
                      selectedKey: activeKey,
                      compactFmt: _compactCurrencyFmt,
                      onBarTap: (key) {
                        setState(() {
                          _selectedPeriodKey =
                              _selectedPeriodKey == key ? _allPeriodsKey : key;
                        });
                      },
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 14),

            if (topDrinks.isNotEmpty) ...[
              Card(
                elevation: 1,
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Top món bán chạy',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 15,
                        ),
                      ),
                      const SizedBox(height: 10),
                      ...topDrinks.asMap().entries.map((entry) {
                        final rank = entry.key + 1;
                        final item = entry.value;
                        final ratio = totalRevenue > 0
                            ? item.revenue / totalRevenue
                            : 0.0;
                        final percent = (ratio * 100).toStringAsFixed(1);

                        return Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  CircleAvatar(
                                    radius: 12,
                                    backgroundColor: rank == 1
                                        ? Colors.amber.shade100
                                        : Colors.teal.shade50,
                                    child: Text(
                                      '$rank',
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.bold,
                                        color: Colors.teal.shade900,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      item.drinkName,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                  Text(
                                    '${item.cups} ly • ${_currencyFmt.format(item.revenue)} ($percent%)',
                                    style: const TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 5),
                              LinearProgressIndicator(
                                value: ratio,
                                minHeight: 6,
                                borderRadius: BorderRadius.circular(4),
                              ),
                            ],
                          ),
                        );
                      }),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 14),
            ],

            // 7. Bảng chi tiết từng Tuần / Tháng / Quý (chưa có đơn để trống + quyền Admin sửa/xoá)
            Card(
              elevation: 1,
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Chi tiết từng $_periodTitle',
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 15,
                      ),
                    ),
                    const SizedBox(height: 8),
                    ...buckets.map((b) {
                      final isSelected = activeKey == b.key;
                      return Container(
                        margin: const EdgeInsets.only(bottom: 8),
                        decoration: BoxDecoration(
                          color: isSelected
                              ? Colors.teal.shade50
                              : Colors.grey.shade50,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: isSelected
                                ? Colors.teal
                                : Colors.grey.shade200,
                          ),
                        ),
                        child: ListTile(
                          dense: true,
                          onTap: () {
                            setState(() {
                              _selectedPeriodKey =
                                  _selectedPeriodKey == b.key
                                      ? _allPeriodsKey
                                      : b.key;
                            });
                          },
                          title: Text(
                            b.label,
                            style: const TextStyle(fontWeight: FontWeight.bold),
                          ),
                          subtitle: b.hasOrders
                              ? Text('${b.orderCount} đơn • ${b.totalCups} ly')
                              : null,
                          trailing: b.hasOrders
                              ? Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      _currencyFmt.format(b.totalRevenue),
                                      style: TextStyle(
                                        fontWeight: FontWeight.bold,
                                        fontSize: 14,
                                        color: Colors.teal.shade800,
                                      ),
                                    ),
                                    IconButton(
                                      tooltip: 'Sửa đơn trong kỳ',
                                      visualDensity: VisualDensity.compact,
                                      icon: const Icon(
                                        Icons.edit_outlined,
                                        size: 18,
                                      ),
                                      onPressed: () =>
                                          _openPeriodOrdersEditor(b),
                                    ),
                                    IconButton(
                                      tooltip: 'Xoá dữ liệu kỳ',
                                      visualDensity: VisualDensity.compact,
                                      icon: const Icon(
                                        Icons.delete_outline,
                                        size: 18,
                                        color: Colors.redAccent,
                                      ),
                                      onPressed: () =>
                                          _confirmDeletePeriod(b),
                                    ),
                                  ],
                                )
                              : null,
                        ),
                      );
                    }),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _ComparePeriodsCard extends StatelessWidget {
  final List<PeriodReportBucket> buckets;
  final String keyA;
  final String keyB;
  final String periodTitle;
  final NumberFormat currencyFmt;
  final ValueChanged<String?> onSelectA;
  final ValueChanged<String?> onSelectB;

  const _ComparePeriodsCard({
    required this.buckets,
    required this.keyA,
    required this.keyB,
    required this.periodTitle,
    required this.currencyFmt,
    required this.onSelectA,
    required this.onSelectB,
  });

  @override
  Widget build(BuildContext context) {
    final bucketA = buckets.firstWhere((b) => b.key == keyA);
    final bucketB = buckets.firstWhere((b) => b.key == keyB);

    final revDiff = bucketA.totalRevenue - bucketB.totalRevenue;
    final cupDiff = bucketA.totalCups - bucketB.totalCups;
    final revPct = bucketB.totalRevenue > 0
        ? '${revDiff >= 0 ? "+" : ""}${((revDiff / bucketB.totalRevenue) * 100).toStringAsFixed(1)}%'
        : (bucketA.totalRevenue > 0 ? '+100%' : '—');

    return Card(
      elevation: 1,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'So sánh giữa các $periodTitle',
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: DropdownButtonFormField<String>(
                    value: keyA,
                    isExpanded: true,
                    decoration: InputDecoration(
                      labelText: '$periodTitle A',
                      border: const OutlineInputBorder(),
                      isDense: true,
                    ),
                    items: buckets
                        .map(
                          (b) => DropdownMenuItem(
                            value: b.key,
                            child: Text(b.shortLabel),
                          ),
                        )
                        .toList(),
                    onChanged: onSelectA,
                  ),
                ),
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 6),
                  child: Icon(Icons.compare_arrows),
                ),
                Expanded(
                  child: DropdownButtonFormField<String>(
                    value: keyB,
                    isExpanded: true,
                    decoration: InputDecoration(
                      labelText: '$periodTitle B',
                      border: const OutlineInputBorder(),
                      isDense: true,
                    ),
                    items: buckets
                        .map(
                          (b) => DropdownMenuItem(
                            value: b.key,
                            child: Text(b.shortLabel),
                          ),
                        )
                        .toList(),
                    onChanged: onSelectB,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: _CompareColumn(
                    label: bucketA.shortLabel,
                    revenue: bucketA.hasOrders
                        ? currencyFmt.format(bucketA.totalRevenue)
                        : '—',
                    cups: bucketA.hasOrders ? '${bucketA.totalCups} ly' : '—',
                    orders:
                        bucketA.hasOrders ? '${bucketA.orderCount} đơn' : '—',
                  ),
                ),
                Expanded(
                  child: _CompareColumn(
                    label: bucketB.shortLabel,
                    revenue: bucketB.hasOrders
                        ? currencyFmt.format(bucketB.totalRevenue)
                        : '—',
                    cups: bucketB.hasOrders ? '${bucketB.totalCups} ly' : '—',
                    orders:
                        bucketB.hasOrders ? '${bucketB.orderCount} đơn' : '—',
                  ),
                ),
                Expanded(
                  child: _CompareColumn(
                    label: 'Chênh lệch',
                    revenue:
                        '${revDiff >= 0 ? "+" : ""}${currencyFmt.format(revDiff)}',
                    cups: '${cupDiff >= 0 ? "+" : ""}$cupDiff ly',
                    orders: revPct,
                    highlightColor:
                        revDiff >= 0 ? Colors.teal.shade700 : Colors.redAccent,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _CompareColumn extends StatelessWidget {
  final String label;
  final String revenue;
  final String cups;
  final String orders;
  final Color? highlightColor;

  const _CompareColumn({
    required this.label,
    required this.revenue,
    required this.cups,
    required this.orders,
    this.highlightColor,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 3),
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: Colors.grey.shade50,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Colors.grey.shade200),
      ),
      child: Column(
        children: [
          Text(
            label,
            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12),
          ),
          const SizedBox(height: 6),
          Text(
            revenue,
            style: TextStyle(
              fontWeight: FontWeight.bold,
              fontSize: 12.5,
              color: highlightColor ?? Colors.teal.shade800,
            ),
          ),
          const SizedBox(height: 2),
          Text(cups, style: const TextStyle(fontSize: 11.5)),
          Text(
            orders,
            style: TextStyle(fontSize: 11, color: Colors.grey.shade600),
          ),
        ],
      ),
    );
  }
}

class _KpiCard extends StatelessWidget {
  final String title;
  final String value;
  final IconData icon;
  final Color color;

  const _KpiCard({
    required this.title,
    required this.value,
    required this.icon,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      elevation: 1,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, size: 20, color: color),
            const SizedBox(height: 6),
            Text(
              title,
              style: TextStyle(fontSize: 11, color: Colors.grey.shade600),
            ),
            const SizedBox(height: 2),
            Text(
              value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.bold,
                color: color,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RevenueBarChart extends StatelessWidget {
  final List<PeriodReportBucket> buckets;
  final String selectedKey;
  final NumberFormat compactFmt;
  final ValueChanged<String> onBarTap;

  const _RevenueBarChart({
    required this.buckets,
    required this.selectedKey,
    required this.compactFmt,
    required this.onBarTap,
  });

  @override
  Widget build(BuildContext context) {
    final maxRevenue = buckets.fold<int>(
      0,
      (maxVal, b) => b.totalRevenue > maxVal ? b.totalRevenue : maxVal,
    );

    return SizedBox(
      height: 170,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: buckets.map((bucket) {
          final ratio =
              maxRevenue > 0 ? bucket.totalRevenue / maxRevenue : 0.0;
          final isHighlighted =
              selectedKey == '__ALL__' || selectedKey == bucket.key;

          return Expanded(
            child: GestureDetector(
              onTap: () => onBarTap(bucket.key),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    if (bucket.hasOrders) ...[
                      Text(
                        compactFmt.format(bucket.totalRevenue),
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w600,
                          color: isHighlighted
                              ? Colors.teal.shade900
                              : Colors.grey.shade500,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Flexible(
                        child: FractionallySizedBox(
                          heightFactor: ratio.clamp(0.08, 1.0),
                          child: Container(
                            width: double.infinity,
                            decoration: BoxDecoration(
                              color: isHighlighted
                                  ? Colors.teal.shade600
                                  : Colors.teal.shade100,
                              borderRadius: const BorderRadius.vertical(
                                top: Radius.circular(6),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ] else
                      const Spacer(),
                    const SizedBox(height: 6),
                    Text(
                      bucket.shortLabel,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: isHighlighted
                            ? FontWeight.bold
                            : FontWeight.normal,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        }).toList(),
      ),
    );
  }
}
