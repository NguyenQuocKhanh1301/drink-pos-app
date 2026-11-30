import 'sale_record.dart';

enum ReportPeriodType {
  weekly,
  monthly,
  quarterly,
}

class DrinkStat {
  final String drinkName;
  final int cups;
  final int revenue;

  const DrinkStat({
    required this.drinkName,
    required this.cups,
    required this.revenue,
  });

  DrinkStat add(int addCups, int addRevenue) {
    return DrinkStat(
      drinkName: drinkName,
      cups: cups + addCups,
      revenue: revenue + addRevenue,
    );
  }
}

class PeriodReportBucket {
  final String key;
  final String label;
  final String shortLabel;
  final DateTime startDate;
  final DateTime endDate;
  final int totalRevenue;
  final int totalCups;
  final int orderCount;
  final Map<String, DrinkStat> drinkBreakdown;

  const PeriodReportBucket({
    required this.key,
    required this.label,
    required this.shortLabel,
    required this.startDate,
    required this.endDate,
    required this.totalRevenue,
    required this.totalCups,
    required this.orderCount,
    required this.drinkBreakdown,
  });

  bool get hasOrders => orderCount > 0;

  List<DrinkStat> get topDrinks {
    final list = drinkBreakdown.values.toList()
      ..sort((a, b) {
        final cmp = b.revenue.compareTo(a.revenue);
        return cmp != 0 ? cmp : b.cups.compareTo(a.cups);
      });
    return list;
  }
}

class _MutableBucket {
  final String key;
  final String label;
  final String shortLabel;
  final DateTime startDate;
  final DateTime endDate;
  int totalRevenue = 0;
  int totalCups = 0;
  int orderCount = 0;
  final Map<String, DrinkStat> drinkBreakdown = {};

  _MutableBucket({
    required this.key,
    required this.label,
    required this.shortLabel,
    required this.startDate,
    required this.endDate,
  });

  PeriodReportBucket toImmutable() {
    return PeriodReportBucket(
      key: key,
      label: label,
      shortLabel: shortLabel,
      startDate: startDate,
      endDate: endDate,
      totalRevenue: totalRevenue,
      totalCups: totalCups,
      orderCount: orderCount,
      drinkBreakdown: Map.unmodifiable(drinkBreakdown),
    );
  }
}

class _PeriodMeta {
  final String key;
  final String label;
  final String shortLabel;
  final DateTime startDate;
  final DateTime endDate;

  const _PeriodMeta({
    required this.key,
    required this.label,
    required this.shortLabel,
    required this.startDate,
    required this.endDate,
  });
}

class ReportAggregator {
  static String _twoDigits(int n) => n.toString().padLeft(2, '0');

  static String _ddMm(DateTime d) => '${_twoDigits(d.day)}/${_twoDigits(d.month)}';

  static int _isoWeekNumber(DateTime date) {
    final thursday = DateTime.utc(date.year, date.month, date.day + (4 - date.weekday));
    final firstJan = DateTime.utc(thursday.year, 1, 1);
    final dayOfYear = thursday.difference(firstJan).inDays + 1;
    return ((dayOfYear - 1) ~/ 7) + 1;
  }

  static int _isoWeekYear(DateTime date) {
    final thursday = DateTime.utc(date.year, date.month, date.day + (4 - date.weekday));
    return thursday.year;
  }

  static _PeriodMeta _metaForDate(DateTime local, ReportPeriodType type) {
    switch (type) {
      case ReportPeriodType.weekly:
        final monday = DateTime(
          local.year,
          local.month,
          local.day - (local.weekday - 1),
        );
        final sunday = DateTime(monday.year, monday.month, monday.day + 6);
        final nextMonday = DateTime(monday.year, monday.month, monday.day + 7);
        final isoYear = _isoWeekYear(monday);
        final isoWeek = _isoWeekNumber(monday);
        return _PeriodMeta(
          key: '$isoYear-W${_twoDigits(isoWeek)}',
          label: monday.year == sunday.year
              ? 'Tuần ${_ddMm(monday)} - ${_ddMm(sunday)}/${sunday.year}'
              : 'Tuần ${_ddMm(monday)}/${monday.year} - ${_ddMm(sunday)}/${sunday.year}',
          shortLabel: 'T${_ddMm(monday)}',
          startDate: monday,
          endDate: nextMonday,
        );

      case ReportPeriodType.monthly:
        final start = DateTime(local.year, local.month, 1);
        final end = DateTime(local.year, local.month + 1, 1);
        return _PeriodMeta(
          key: '${local.year}-${_twoDigits(local.month)}',
          label: 'Tháng ${_twoDigits(local.month)}/${local.year}',
          shortLabel: 'T${local.month}/${local.year % 100}',
          startDate: start,
          endDate: end,
        );

      case ReportPeriodType.quarterly:
        final quarter = ((local.month - 1) ~/ 3) + 1;
        final startMonth = (quarter - 1) * 3 + 1;
        final endMonth = quarter * 3;
        final start = DateTime(local.year, startMonth, 1);
        final end = DateTime(local.year, startMonth + 3, 1);
        return _PeriodMeta(
          key: '${local.year}-Q$quarter',
          label: 'Quý $quarter/${local.year} (T$startMonth - T$endMonth)',
          shortLabel: 'Q$quarter/${local.year % 100}',
          startDate: start,
          endDate: end,
        );
    }
  }

  /// Nhóm các bản ghi bán hàng theo Tuần, Tháng hoặc Quý (chỉ các kỳ có đơn).
  /// Chỉ tính các đơn hàng đang có hiệu lực (`status == 'ACTIVE'`).
  static List<PeriodReportBucket> aggregate(
    List<SaleRecord> records,
    ReportPeriodType type,
  ) {
    final Map<String, _MutableBucket> buckets = {};

    for (final rec in records) {
      if (!rec.isActive) continue;
      final local = rec.createdAt.toLocal();
      final meta = _metaForDate(local, type);

      final bucket = buckets.putIfAbsent(
        meta.key,
        () => _MutableBucket(
          key: meta.key,
          label: meta.label,
          shortLabel: meta.shortLabel,
          startDate: meta.startDate,
          endDate: meta.endDate,
        ),
      );

      bucket.totalRevenue += rec.totalAmount;
      bucket.totalCups += rec.quantity;
      bucket.orderCount += 1;

      final existingStat = bucket.drinkBreakdown[rec.drinkName];
      if (existingStat == null) {
        bucket.drinkBreakdown[rec.drinkName] = DrinkStat(
          drinkName: rec.drinkName,
          cups: rec.quantity,
          revenue: rec.totalAmount,
        );
      } else {
        bucket.drinkBreakdown[rec.drinkName] =
            existingStat.add(rec.quantity, rec.totalAmount);
      }
    }

    final result = buckets.values.map((b) => b.toImmutable()).toList()
      ..sort((a, b) => b.startDate.compareTo(a.startDate));
    return result;
  }

  /// Sinh đầy đủ tất cả các Tuần / Tháng / Quý trong khoảng `[fromDate, toDate]`.
  /// Những kỳ chưa có đơn vẫn tồn tại với `orderCount == 0` (`hasOrders == false`).
  static List<PeriodReportBucket> aggregateInRange(
    List<SaleRecord> records,
    ReportPeriodType type,
    DateTime fromDate,
    DateTime toDate,
  ) {
    final startBound = DateTime(fromDate.year, fromDate.month, fromDate.day);
    final endBound =
        DateTime(toDate.year, toDate.month, toDate.day, 23, 59, 59, 999);
    if (endBound.isBefore(startBound)) return const [];

    final Map<String, _MutableBucket> buckets = {};
    var cursor = _metaForDate(startBound, type).startDate;

    while (!cursor.isAfter(endBound)) {
      final meta = _metaForDate(cursor, type);
      buckets.putIfAbsent(
        meta.key,
        () => _MutableBucket(
          key: meta.key,
          label: meta.label,
          shortLabel: meta.shortLabel,
          startDate: meta.startDate,
          endDate: meta.endDate,
        ),
      );
      cursor = meta.endDate;
    }

    for (final rec in records) {
      if (!rec.isActive) continue;
      final local = rec.createdAt.toLocal();
      if (local.isBefore(startBound) || local.isAfter(endBound)) continue;

      final meta = _metaForDate(local, type);
      final bucket = buckets[meta.key];
      if (bucket == null) continue;

      bucket.totalRevenue += rec.totalAmount;
      bucket.totalCups += rec.quantity;
      bucket.orderCount += 1;

      final existingStat = bucket.drinkBreakdown[rec.drinkName];
      if (existingStat == null) {
        bucket.drinkBreakdown[rec.drinkName] = DrinkStat(
          drinkName: rec.drinkName,
          cups: rec.quantity,
          revenue: rec.totalAmount,
        );
      } else {
        bucket.drinkBreakdown[rec.drinkName] =
            existingStat.add(rec.quantity, rec.totalAmount);
      }
    }

    final result = buckets.values.map((b) => b.toImmutable()).toList()
      ..sort((a, b) => b.startDate.compareTo(a.startDate));
    return result;
  }

  /// Gộp thống kê món bán chạy từ nhiều kỳ báo cáo
  static List<DrinkStat> combineTopDrinks(Iterable<PeriodReportBucket> buckets) {
    final Map<String, DrinkStat> combined = {};
    for (final bucket in buckets) {
      for (final entry in bucket.drinkBreakdown.entries) {
        final existing = combined[entry.key];
        if (existing == null) {
          combined[entry.key] = entry.value;
        } else {
          combined[entry.key] =
              existing.add(entry.value.cups, entry.value.revenue);
        }
      }
    }
    final list = combined.values.toList()
      ..sort((a, b) {
        final cmp = b.revenue.compareTo(a.revenue);
        return cmp != 0 ? cmp : b.cups.compareTo(a.cups);
      });
    return list;
  }
}
