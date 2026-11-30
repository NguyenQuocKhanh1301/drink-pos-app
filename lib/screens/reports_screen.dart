import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../models/report_models.dart';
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

  ReportPeriodType _periodType = ReportPeriodType.weekly;
  String _selectedPeriodKey = _allPeriodsKey;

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

  @override
  Widget build(BuildContext context) {
    final buckets = widget.db.getReportBuckets(_periodType);
    final validKeys = buckets.map((b) => b.key).toSet();
    final activeKey =
        validKeys.contains(_selectedPeriodKey) ? _selectedPeriodKey : _allPeriodsKey;

    final filteredBuckets = activeKey == _allPeriodsKey
        ? buckets
        : buckets.where((b) => b.key == activeKey).toList();

    final totalRevenue =
        filteredBuckets.fold<int>(0, (sum, b) => sum + b.totalRevenue);
    final totalCups =
        filteredBuckets.fold<int>(0, (sum, b) => sum + b.totalCups);
    final totalOrders =
        filteredBuckets.fold<int>(0, (sum, b) => sum + b.orderCount);
    final avgPerOrder =
        totalOrders > 0 ? (totalRevenue / totalOrders).round() : 0;

    final topDrinks = ReportAggregator.combineTopDrinks(filteredBuckets);
    final chartBuckets = buckets.take(6).toList().reversed.toList();
    final auditCount = widget.db.totalAuditActions;
    final reducedAmount = widget.db.totalAuditReducedAmount;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Báo Cáo Doanh Thu'),
        actions: [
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
              });
            },
          ),
          const SizedBox(height: 12),

          // 2. Bộ lọc chọn kỳ cụ thể hoặc tất cả các kỳ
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
                    child: Text(b.label),
                  ),
                ),
              ],
              onChanged: (val) {
                if (val != null) {
                  setState(() => _selectedPeriodKey = val);
                }
              },
            ),
          const SizedBox(height: 14),

          if (buckets.isEmpty)
            const Card(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text(
                  'Chưa có dữ liệu bán hàng để tổng hợp báo cáo.',
                  textAlign: TextAlign.center,
                ),
              ),
            )
          else ...[
            // 3. 3 thẻ KPI tổng quan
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
            if (auditCount > 0) ...[
              const SizedBox(height: 10),
              Card(
                color: Colors.orange.shade50,
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Row(
                    children: [
                      Icon(
                        Icons.warning_amber_rounded,
                        color: Colors.orange.shade800,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Kiểm toán đơn hàng: $auditCount lần sửa/huỷ • Tiền giảm trừ: ${_currencyFmt.format(reducedAmount)}',
                          style: TextStyle(
                            fontWeight: FontWeight.w600,
                            fontSize: 12.5,
                            color: Colors.orange.shade900,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
            const SizedBox(height: 16),

            // 4. Biểu đồ cột so sánh doanh thu giữa các kỳ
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

            // 5. Bảng xếp hạng Top Món Bán Chạy trong kỳ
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

            // 6. Bảng chi tiết từng Tuần / Tháng / Quý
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
                          subtitle: Text(
                            '${b.orderCount} đơn • ${b.totalCups} ly',
                          ),
                          trailing: Text(
                            _currencyFmt.format(b.totalRevenue),
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 14,
                              color: Colors.teal.shade800,
                            ),
                          ),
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
