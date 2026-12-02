import 'package:drink_pos_app/models/drink.dart';
import 'package:drink_pos_app/models/report_models.dart';
import 'package:drink_pos_app/models/sale_record.dart';
import 'package:drink_pos_app/services/database_service.dart';
import 'package:drink_pos_app/services/printer_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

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

  group('Kiểm thử Plan 1 (Sổ cái bất biến) & Phân quyền Admin / Nhân viên', () {
    test('Admin tạo tài khoản nhân viên, Nhân viên không xem được DB', () async {
      SharedPreferences.setMockInitialValues({});
      final db = DatabaseService();
      await db.initialize();

      // Chưa đăng nhập không xem được DB
      expect(db.isLoggedIn, false);
      expect(db.salesRecords, isEmpty);

      // Đăng nhập tài khoản quản trị
      expect(db.login('admin', 'admin123'), isNull);
      expect(db.isAdmin, true);

      // Admin thêm món & tạo tài khoản nhân viên
      await db.upsertDrink(
        name: 'Trà đào cam sả',
        basePrice: 30000,
        sizeLExtra: 5000,
      );
      await db.upsertDrink(
        name: 'Cà phê sữa đá',
        basePrice: 20000,
        sizeLExtra: 5000,
      );
      final createErr = await db.createStaffUser(
        username: 'nv01',
        password: '123456',
        displayName: 'Nhân viên A',
      );
      expect(createErr, isNull);

      // Đăng nhập bằng tài khoản Nhân viên
      db.logout();
      expect(db.login('nv01', '123456'), isNull);
      expect(db.isAdmin, false);

      final traDao = db.drinks.firstWhere((d) => d.name == 'Trà đào cam sả');
      final caPhe = db.drinks.firstWhere((d) => d.name == 'Cà phê sữa đá');

      // Nhân viên bán 2 ly Trà đào (60.000đ)
      final order = db.buildSaleRecord(
        drink: traDao,
        size: 'M',
        sugarLevel: '100%',
        iceLevel: 'Bình thường',
        selectedToppings: const [],
        quantity: 2,
      );
      await db.saveSaleRecords([order]);

      // Nhân viên xem được Lịch sử DB để in lại, nhưng KHÔNG xem được Audit Log, Báo cáo hay Tài khoản
      expect(db.salesRecords.length, 1);
      expect(db.activeSalesRecords.length, 1);
      expect(db.auditLogs, isEmpty);
      expect(db.users, isEmpty);
      expect(db.getReportBuckets(ReportPeriodType.weekly), isEmpty);
      // Nhân viên KHÔNG có quyền sửa hoặc xoá bản ghi DB trực tiếp
      await db.adminUpdateSaleRecord(order.copyWith(totalAmount: 99999));
      expect(db.salesRecords.first.totalAmount, 60000);
      await db.adminDeleteSaleRecord(order.id);
      expect(db.salesRecords.length, 1);
      // Và nhân viên xem được đơn vừa tạo trong phiên hiện tại
      expect(db.sessionActiveOrders.length, 1);

      // Nhân viên sửa thành 1 ly Cà phê sữa đá (20.000đ) kèm lý do bắt buộc
      await db.modifySaleRecord(
        original: order,
        newDrink: caPhe,
        newSize: 'M',
        newSugar: '100%',
        newIce: 'Bình thường',
        newToppings: const [],
        newQuantity: 1,
        reason: 'Nhập sai món / số lượng',
      );

      // Admin đăng nhập hậu kiểm
      db.logout();
      expect(db.login('admin', 'admin123'), isNull);
      expect(db.salesRecords.length, 2);
      expect(db.activeSalesRecords.length, 1);
      expect(db.activeSalesRecords.first.totalAmount, 20000);
      expect(db.auditLogs.length, 1);
      expect(db.auditLogs.first.amountDiff, -40000);
      expect(db.auditLogs.first.performedBy, 'nv01');

      // Báo cáo doanh thu chỉ tính đơn ACTIVE (20.000đ)
      final weekly = db.getReportBuckets(ReportPeriodType.weekly);
      expect(weekly.first.totalRevenue, 20000);

      // Admin sửa trực tiếp và xoá bản ghi khỏi DB
      final target = db.activeSalesRecords.first;
      await db.adminUpdateSaleRecord(target.copyWith(totalAmount: 25000));
      expect(db.activeSalesRecords.first.totalAmount, 25000);

      await db.adminDeleteSaleRecord(target.id);
      expect(db.salesRecords.length, 1);
    });

    test('Range thời gian sinh đủ các kỳ và để trống kỳ chưa có đơn', () {
      final records = [
        SaleRecord(
          id: 'r-nov',
          createdAt: DateTime(2026, 11, 15, 10, 0),
          drinkName: 'Trà đào cam sả',
          size: 'M',
          sugarLevel: '100%',
          iceLevel: 'Bình thường',
          toppings: const [],
          quantity: 1,
          totalAmount: 30000,
        ),
      ];

      final months = ReportAggregator.aggregateInRange(
        records,
        ReportPeriodType.monthly,
        DateTime(2026, 9, 1),
        DateTime(2026, 11, 30),
      );
      // 3 tháng: 11/2026 (có đơn), 10/2026 (trống), 09/2026 (trống)
      expect(months.length, 3);
      expect(months[0].key, '2026-11');
      expect(months[0].hasOrders, true);
      expect(months[1].key, '2026-10');
      expect(months[1].hasOrders, false);
      expect(months[2].key, '2026-09');
      expect(months[2].hasOrders, false);
    });

    test('Khởi tạo mặc định nạp đủ 70 món (7 danh mục) & 13 topping từ Canva',
        () async {
      SharedPreferences.setMockInitialValues({});
      final db = DatabaseService();
      await db.initialize();

      expect(db.drinks.length, 70);
      expect(db.toppings.length, 13);
      for (final cat in DatabaseService.menuCategories) {
        expect(db.drinks.where((d) => d.category == cat), isNotEmpty);
      }
      expect(
        DatabaseService.normalizeSearch('Cà phê kem buôn mê')
            .contains('buon me'),
        true,
      );
    });

    test('Lưu Tên khách, Tiền mặt / Chuyển khoản và lọc Báo cáo theo ID nhân viên',
        () async {
      SharedPreferences.setMockInitialValues({});
      final db = DatabaseService();
      await db.initialize();
      expect(db.login('admin', 'admin123'), isNull);
      await db.createStaffUser(
        username: 'nv01',
        password: '123',
        displayName: 'Nhân viên 01',
      );
      await db.createStaffUser(
        username: 'nv02',
        password: '123',
        displayName: 'Nhân viên 02',
      );

      final drink = db.drinks.first;

      db.logout();
      expect(db.login('nv01', '123'), isNull);
      final o1 = db.buildSaleRecord(
        drink: drink,
        size: 'M',
        sugarLevel: '100%',
        iceLevel: 'Bình thường',
        selectedToppings: const [],
        quantity: 2,
        customerName: 'Anh Minh',
        paymentMethod: PaymentMethod.transfer,
      );
      await db.saveSaleRecords([o1]);

      db.logout();
      expect(db.login('nv02', '123'), isNull);
      final o2 = db.buildSaleRecord(
        drink: drink,
        size: 'M',
        sugarLevel: '70%',
        iceLevel: 'Ít đá',
        selectedToppings: const [],
        quantity: 1,
        customerName: 'Chị Lan',
        paymentMethod: PaymentMethod.cash,
      );
      await db.saveSaleRecords([o2]);

      db.logout();
      expect(db.login('admin', 'admin123'), isNull);
      expect(db.activeSalesRecords.length, 2);
      expect(o1.customerName, 'Anh Minh');
      expect(o1.paymentMethod, PaymentMethod.transfer);
      expect(o2.customerName, 'Chị Lan');
      expect(o2.paymentMethod, PaymentMethod.cash);

      final nv01Buckets = db.getReportBucketsInRange(
        ReportPeriodType.monthly,
        DateTime(2026, 1, 1),
        DateTime(2026, 12, 31),
        staffUsername: 'nv01',
      );
      final popNv01 = nv01Buckets.where((b) => b.hasOrders).toList();
      expect(popNv01.length, 1);
      expect(popNv01.first.totalCups, 2);
      expect(popNv01.first.totalRevenue, drink.basePrice * 2);
    });

    test('Cấu hình máy in LAN/Wi-Fi IP và tính đúng vùng in tem 50x30 (mm)',
        () async {
      SharedPreferences.setMockInitialValues({});
      final g50x30 = PaperGeometry.compute('50x30');
      expect(g50x30.contentWMm, 44);
      expect(g50x30.contentHMm, 14);
      expect(g50x30.leftOffsetMm, 22);
      expect(g50x30.feedMm, 18);
      expect(g50x30.defaultFeedMm, 18);
      expect(g50x30.useDefaultFeed, isTrue);
      expect(g50x30.gapMm, 2);
      expect(g50x30.contentWidthDots, 352);
      expect(g50x30.contentHeightDots, 112);
      expect(g50x30.offsetDots, 176);
      expect(g50x30.feedDots, 144);

      const customSpecs = PrinterHardwareSpecs(
        dpi: 300,
        headWidthMm: 82,
        contentWMm: 45,
        contentHMm: 25,
        leftOffsetMm: 20,
        feedMm: 5,
        gapMm: 3,
        maxSpeed: '150 mm/s',
      );
      const cfgLan = PrinterConfig(
        connectionMode: PrinterConnectionMode.lanBridge,
        lanIp: '192.168.1.86',
        lanPort: 8090,
        customSpecs: customSpecs,
      );
      expect(cfgLan.bridgeBaseUrl, 'http://192.168.1.86:8090');
      expect(
        cfgLan.statusEndpoint.toString(),
        contains('mode=LAN_BRIDGE&lanIp=192.168.1.86&lanPort=8090'),
      );
      expect(cfgLan.geometry.dpi, 300);
      expect(cfgLan.geometry.headWidthMm, 82);
      expect(cfgLan.geometry.contentWMm, 45);
      expect(cfgLan.geometry.contentHMm, 25);
      expect(cfgLan.geometry.leftOffsetMm, 20);
      expect(cfgLan.geometry.feedMm, 5);
      expect(cfgLan.geometry.gapMm, 3);
      expect(cfgLan.geometry.maxSpeed, '150 mm/s');

      await service.loadSettingsForAccount('admin', syncRemote: false);
      await service.updateConfig(cfgLan);
      await service.loadSettingsForAccount('nv01', syncRemote: false);
      expect(service.config.connectionMode, PrinterConnectionMode.lanDirect);
      expect(service.config.lanIp, '192.168.1.111');
      await service.updateConfig(
        const PrinterConfig(
          connectionMode: PrinterConnectionMode.usb,
          paperSize: '40x30',
        ),
      );

      final reloaded = PrinterService();
      await reloaded.loadSettingsForAccount('admin', syncRemote: false);
      expect(reloaded.config.connectionMode, PrinterConnectionMode.lanBridge);
      expect(reloaded.config.lanIp, '192.168.1.86');
      expect(reloaded.config.lanPort, 8090);
      expect(reloaded.config.customSpecs?.dpi, 300);
      expect(reloaded.config.customSpecs?.leftOffsetMm, 20);
      expect(reloaded.config.customSpecs?.gapMm, 3);

      await reloaded.loadSettingsForAccount('nv01', syncRemote: false);
      expect(reloaded.config.connectionMode, PrinterConnectionMode.usb);
      expect(reloaded.config.paperSize, '40x30');
    });
  });
}
