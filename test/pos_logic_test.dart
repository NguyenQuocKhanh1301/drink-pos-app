import 'package:drink_pos_app/models/drink.dart';
import 'package:drink_pos_app/models/report_models.dart';
import 'package:drink_pos_app/models/sale_record.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Kiểm thử tính giá & lưu bản ghi POS Bán Nước', () {
    test('Tính đúng tổng tiền theo Size M/L, Topping và Số lượng', () {
      // Trà đào 30.000đ, Size L +5.000đ, 2 topping (5.000đ + 7.000đ), 2 ly
      final total = SaleRecord.calculateTotal(
        basePrice: 30000,
        sizeLExtra: 5000,
        size: 'L',
        toppingPrices: [5000, 7000],
        quantity: 2,
      );

      // (30000 + 5000 + 12000) * 2 = 94000
      expect(total, 94000);
    });

    test('SaleRecord serialize/deserialize đầy đủ Ngày giờ, Tên món, Số tiền', () {
      final now = DateTime(2026, 11, 20, 19, 0, 0);
      final record = SaleRecord(
        id: 'rec-001',
        createdAt: now,
        drinkName: 'Trà sữa truyền thống',
        size: 'L',
        sugarLevel: '70%',
        iceLevel: 'Ít đá',
        toppings: ['Trân châu đen', 'Pudding trứng'],
        quantity: 1,
        totalAmount: 42000,
      );

      final json = record.toJson();
      expect(json['drink_name'], 'Trà sữa truyền thống');
      expect(json['total_amount'], 42000);
      expect(json['created_at'], isNotNull);

      final restored = SaleRecord.fromJson(json);
      expect(restored.drinkName, 'Trà sữa truyền thống');
      expect(restored.size, 'L');
      expect(restored.sugarLevel, '70%');
      expect(restored.iceLevel, 'Ít đá');
      expect(restored.toppings.length, 2);
      expect(restored.totalAmount, 42000);
    });

    test('Drink tính giá theo Size chính xác', () {
      final drink = Drink(
        id: 'd-01',
        name: 'Cà phê sữa đá',
        basePrice: 20000,
        sizeLExtra: 5000,
        updatedAt: DateTime.now(),
      );

      expect(drink.priceForSize('M'), 20000);
      expect(drink.priceForSize('L'), 25000);
    });
  });

  group('Kiểm thử tổng hợp báo cáo Tuần / Tháng / Quý', () {
    final sampleRecords = [
      SaleRecord(
        id: '1',
        createdAt: DateTime(2026, 11, 30, 9, 0), // Tuần W49, T11, Q4
        drinkName: 'Trà đào cam sả',
        size: 'L',
        sugarLevel: '70%',
        iceLevel: 'Ít đá',
        toppings: const ['Thạch dừa'],
        quantity: 2,
        totalAmount: 80000,
      ),
      SaleRecord(
        id: '2',
        createdAt: DateTime(2026, 11, 25, 14, 0), // Tuần W48, T11, Q4
        drinkName: 'Trà sữa truyền thống',
        size: 'M',
        sugarLevel: '100%',
        iceLevel: 'Bình thường',
        toppings: const [],
        quantity: 1,
        totalAmount: 25000,
      ),
      SaleRecord(
        id: '3',
        createdAt: DateTime(2026, 10, 15, 11, 0), // Tuần W42, T10, Q4
        drinkName: 'Cà phê sữa đá',
        size: 'M',
        sugarLevel: '100%',
        iceLevel: 'Bình thường',
        toppings: const [],
        quantity: 3,
        totalAmount: 60000,
      ),
      SaleRecord(
        id: '4',
        createdAt: DateTime(2026, 9, 10, 16, 0), // Tuần W37, T09, Q3
        drinkName: 'Trà đào cam sả',
        size: 'M',
        sugarLevel: '50%',
        iceLevel: 'Ít đá',
        toppings: const [],
        quantity: 2,
        totalAmount: 60000,
      ),
    ];

    test('Nhóm doanh thu theo từng Tuần chính xác', () {
      final weekly =
          ReportAggregator.aggregate(sampleRecords, ReportPeriodType.weekly);
      expect(weekly.length, 4);
      expect(weekly.first.key, '2026-W49');
      expect(weekly.first.totalRevenue, 80000);
      expect(weekly.first.totalCups, 2);
    });

    test('Nhóm doanh thu theo từng Tháng chính xác', () {
      final monthly =
          ReportAggregator.aggregate(sampleRecords, ReportPeriodType.monthly);
      expect(monthly.length, 3);
      expect(monthly[0].key, '2026-11');
      expect(monthly[0].totalRevenue, 105000);
      expect(monthly[0].totalCups, 3);
      expect(monthly[1].key, '2026-10');
      expect(monthly[1].totalRevenue, 60000);
      expect(monthly[2].key, '2026-09');
      expect(monthly[2].totalRevenue, 60000);
    });

    test('Nhóm doanh thu theo từng Quý chính xác', () {
      final quarterly =
          ReportAggregator.aggregate(sampleRecords, ReportPeriodType.quarterly);
      expect(quarterly.length, 2);
      expect(quarterly[0].key, '2026-Q4');
      expect(quarterly[0].totalRevenue, 165000);
      expect(quarterly[0].totalCups, 6);
      expect(quarterly[1].key, '2026-Q3');
      expect(quarterly[1].totalRevenue, 60000);
      expect(quarterly[1].totalCups, 2);
    });
  });
}
