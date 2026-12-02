import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

import '../config/cloud_config.dart';
import '../models/app_user.dart';
import '../models/drink.dart';
import '../models/order_audit_log.dart';
import '../models/report_models.dart';
import '../models/sale_record.dart';
import '../models/topping.dart';
import 'printer_service.dart';

class DatabaseService extends ChangeNotifier {
  static const String _drinksStorageKey = 'pos_drinks_cache_v3';
  static const String _toppingsStorageKey = 'pos_toppings_cache_v3';
  static const String _salesStorageKey = 'pos_sales_records_cache_v3';
  static const String _usersStorageKey = 'pos_app_users_cache_v1';
  static const String _auditLogsStorageKey = 'pos_audit_logs_cache_v1';

  static const List<String> menuCategories = [
    'Cà Phê',
    'Cacao',
    'Matcha Latte',
    'Trà Trái Cây',
    'Trà Sữa',
    'Sữa Chua',
    'Soda',
  ];

  static String normalizeSearch(String input) {
    const viet =
        'àáảãạăằắẳẵặâầấẩẫậèéẻẽẹêềếểễệìíỉĩịòóỏõọôồốổỗộơờớởỡợùúủũụưừứửữựỳýỷỹỵđ';
    const latin =
        'aaaaaaaaaaaaaaaaaeeeeeeeeeeeiiiiiooooooooooooooooouuuuuuuuuuuyyyyyd';
    var res = input.toLowerCase();
    for (var i = 0; i < viet.length; i++) {
      res = res.replaceAll(viet[i], latin[i]);
    }
    return res.replaceAll('chan trau', 'tran chau').trim();
  }

  static List<Drink> defaultCanvaDrinks() {
    final now = DateTime(2026, 1, 1);
    const raw = <(String, String, String, int, int)>[
      ('cf-01', 'Cà Phê', 'Cà phê kem buôn mê', 29000, 6000),
      ('cf-02', 'Cà Phê', 'Cà phê đen (phin)', 15000, 3000),
      ('cf-03', 'Cà Phê', 'Cà phê sữa (phin)', 20000, 10000),
      ('cf-04', 'Cà Phê', 'Cà phê muối', 25000, 10000),
      ('cf-05', 'Cà Phê', 'Phindi hạnh nhân (sữa TH)', 28000, 12000),
      ('cf-06', 'Cà Phê', 'Bạc xỉu', 20000, 10000),
      ('cf-07', 'Cà Phê', 'Bạc xỉu kem muối', 25000, 10000),
      ('cf-08', 'Cà Phê', 'Bạc xỉu sốt caramel muối', 28000, 12000),
      ('cf-09', 'Cà Phê', 'Bạc xỉu kem buôn mê', 28000, 12000),
      ('cf-10', 'Cà Phê', 'Sữa tươi cà phê', 20000, 7000),
      ('cf-11', 'Cà Phê', 'Sữa tươi cà phê kem buôn mê', 28000, 10000),
      ('cf-12', 'Cà Phê', 'Sữa tươi sương sáo', 18000, 7000),
      ('cf-13', 'Cà Phê', 'Sữa tươi sương sáo cà phê', 25000, 10000),
      ('cf-14', 'Cà Phê', 'Sữa tươi cà phê bạc hà', 25000, 10000),
      ('cf-15', 'Cà Phê', 'Sữa tươi cà phê sốt caramel muối', 30000, 12000),
      ('cc-01', 'Cacao', 'Cacao sữa (sữa đặc)', 25000, 10000),
      ('cc-02', 'Cacao', 'Sữa tươi cacao', 25000, 10000),
      ('cc-03', 'Cacao', 'Cacao kem muối', 30000, 10000),
      ('cc-04', 'Cacao', 'Cacao kem muối oreo', 35000, 13000),
      ('cc-05', 'Cacao', 'Cacao kem buôn mê', 30000, 13000),
      ('cc-06', 'Cacao', 'Cacao sốt dẻo', 25000, 10000),
      ('cc-07', 'Cacao', 'Cacao bạc hà', 28000, 9000),
      ('cc-08', 'Cacao', 'Cacao sữa chuối', 25000, 10000),
      ('cc-09', 'Cacao', 'Cacao dầm full topping (trân châu đen, flan, oreo)', 35000, 0),
      ('mc-01', 'Matcha Latte', 'Matcha MK4', 38000, 12000),
      ('mc-02', 'Matcha Latte', 'Matcha Đài', 25000, 10000),
      ('mc-03', 'Matcha Latte', 'Matcha Olong', 25000, 10000),
      ('mc-04', 'Matcha Latte', 'Matcha Uji', 30000, 12000),
      ('mc-05', 'Matcha Latte', 'Matcha Uji Jasmine', 30000, 12000),
      ('mc-06', 'Matcha Latte', 'Matcha Fuji 01', 35000, 13000),
      ('mc-07', 'Matcha Latte', 'Matcha Satoen', 35000, 13000),
      ('mc-08', 'Matcha Latte', 'Matcha Tằng Vĩnh An (Việt Nam)', 35000, 13000),
      ('mc-09', 'Matcha Latte', 'Houjicha (Trà rang)', 30000, 12000),
      ('mc-10', 'Matcha Latte', 'Matcha kem muối oreo (đài)', 35000, 13000),
      ('mc-11', 'Matcha Latte', 'Coco matcha (đài)', 28000, 12000),
      ('mc-12', 'Matcha Latte', 'Cacao matcha (đài)', 25000, 10000),
      ('ttc-01', 'Trà Trái Cây', 'Trà nho xanh (siêu nho)', 39000, 0),
      ('ttc-02', 'Trà Trái Cây', 'Trà atiso mix nho', 35000, 0),
      ('ttc-03', 'Trà Trái Cây', 'Trà atiso', 25000, 10000),
      ('ttc-04', 'Trà Trái Cây', 'Trà atiso đào', 28000, 9000),
      ('ttc-05', 'Trà Trái Cây', 'Trà đào', 20000, 5000),
      ('ttc-06', 'Trà Trái Cây', 'Trà xoài chanh dây', 20000, 5000),
      ('ttc-07', 'Trà Trái Cây', 'Trà ổi hồng', 20000, 5000),
      ('ttc-08', 'Trà Trái Cây', 'Trà đào ổi hồng', 23000, 7000),
      ('ttc-09', 'Trà Trái Cây', 'Trà vải', 20000, 0),
      ('ttc-10', 'Trà Trái Cây', 'Hồng trà sốt tắc', 20000, 5000),
      ('ttc-11', 'Trà Trái Cây', 'Hồng trà sốt chanh dây tươi', 13000, 4000),
      ('ttc-12', 'Trà Trái Cây', 'Hồng trà chân trâu đen', 13000, 4000),
      ('ts-01', 'Trà Sữa', 'Lục trà lài', 25000, 10000),
      ('ts-02', 'Trà Sữa', 'Trà sữa truyền thống', 25000, 10000),
      ('ts-03', 'Trà Sữa', 'Olong lài', 28000, 9000),
      ('ts-04', 'Trà Sữa', 'Trà sữa gạo rang', 28000, 9000),
      ('ts-05', 'Trà Sữa', 'Trà sữa xoài hạt nổ củ năng', 28000, 9000),
      ('ts-06', 'Trà Sữa', 'Lài hạnh nhân', 30000, 9000),
      ('ts-07', 'Trà Sữa', 'Sữa tươi chân trâu đường đen', 25000, 10000),
      ('sc-01', 'Sữa Chua', 'Sữa chua đá', 23000, 0),
      ('sc-02', 'Sữa Chua', 'Sữa chua dâu', 25000, 0),
      ('sc-03', 'Sữa Chua', 'Sữa chua việt quất', 25000, 0),
      ('sc-04', 'Sữa Chua', 'Sữa chua xoài', 25000, 0),
      ('sc-05', 'Sữa Chua', 'Sữa chua ổi', 25000, 0),
      ('sc-06', 'Sữa Chua', 'Sữa chua đào', 25000, 0),
      ('sc-07', 'Sữa Chua', 'Sữa chua kem dẻo phô mai sấy', 35000, 0),
      ('sc-08', 'Sữa Chua', 'Sữa chua kem dẻo dâu sấy thăng hoa', 39000, 0),
      ('sd-01', 'Soda', 'Soda chanh', 30000, 0),
      ('sd-02', 'Soda', 'Soda việt quất', 30000, 0),
      ('sd-03', 'Soda', 'Soda bạc hà', 30000, 0),
      ('sd-04', 'Soda', 'Soda dâu', 30000, 0),
      ('sd-05', 'Soda', 'Soda đào', 30000, 0),
      ('sd-06', 'Soda', 'Soda xoài', 30000, 0),
      ('sd-07', 'Soda', 'Soda ổi', 30000, 0),
    ];
    return raw
        .map(
          (e) => Drink(
            id: e.$1,
            category: e.$2,
            name: e.$3,
            basePrice: e.$4,
            sizeLExtra: e.$5,
            isActive: true,
            updatedAt: now,
          ),
        )
        .toList();
  }

  static List<Topping> defaultCanvaToppings() {
    const raw = <(String, String, int)>[
      ('top-01', 'Trân Châu Đen', 3000),
      ('top-02', 'Trân Châu Trắng', 3000),
      ('top-03', 'Bánh FLAN', 3000),
      ('top-04', 'Thạch Cà Phê', 3000),
      ('top-05', 'Thạch Sương Sáo', 3000),
      ('top-06', 'Thạch Dừa', 3000),
      ('top-07', 'Thạch Vải', 3000),
      ('top-08', 'Thạch Đào', 3000),
      ('top-09', 'Thạch Nổ Củ Năng Hồng', 5000),
      ('top-10', 'Kem Muối', 5000),
      ('top-11', 'Kem Dẻo Phomai', 5000),
      ('top-12', 'Vụn Bánh Oreo', 5000),
      ('top-13', 'Đổi OATSIDE / Mix dâu, xoài', 5000),
    ];
    return raw
        .map((e) => Topping(id: e.$1, name: e.$2, price: e.$3, isActive: true))
        .toList();
  }

  final Uuid _uuid = const Uuid();
  bool _isLoading = false;
  bool _isCloudConnected = false;
  String? _lastError;

  List<Drink> _drinks = [];
  List<Topping> _toppings = [];
  List<SaleRecord> _salesRecords = [];
  List<AppUser> _users = [];
  List<OrderAuditLog> _auditLogs = [];
  final List<String> _sessionOrderIds = [];
  AppUser? _currentUser;

  bool get isLoading => _isLoading;
  bool get isCloudConnected => _isCloudConnected;
  String? get lastError => _lastError;
  AppUser? get currentUser => _currentUser;
  bool get isLoggedIn => _currentUser != null;
  bool get isAdmin => _currentUser?.isAdmin ?? false;

  List<Drink> get drinks => List.unmodifiable(_drinks);
  List<Topping> get toppings => List.unmodifiable(_toppings);

  /// Admin và Nhân viên xem được Lịch sử DB (nhân viên chỉ xem & in, không sửa/xoá)
  List<SaleRecord> get salesRecords =>
      isLoggedIn ? List.unmodifiable(_salesRecords) : const [];
  List<SaleRecord> get activeSalesRecords => isLoggedIn
      ? List.unmodifiable(_salesRecords.where((r) => r.isActive))
      : const [];
  List<OrderAuditLog> get auditLogs =>
      isAdmin ? List.unmodifiable(_auditLogs) : const [];
  List<AppUser> get users =>
      isAdmin ? List.unmodifiable(_users) : const [];

  /// Nhân viên chỉ xem được các đơn vừa tạo trong phiên hiện tại để sửa/đổi món khi cần
  List<SaleRecord> get sessionActiveOrders {
    if (_currentUser == null) return const [];
    final idSet = _sessionOrderIds.toSet();
    return List.unmodifiable(
      _salesRecords.where((r) => idSet.contains(r.id) && r.isActive),
    );
  }

  List<PeriodReportBucket> getReportBuckets(
    ReportPeriodType type, {
    String? staffUsername,
  }) {
    if (!isAdmin) return const [];
    final scoped = (staffUsername == null || staffUsername == '__ALL__')
        ? _salesRecords
        : _salesRecords.where((r) => r.createdBy == staffUsername).toList();
    return ReportAggregator.aggregate(scoped, type);
  }

  List<PeriodReportBucket> getReportBucketsInRange(
    ReportPeriodType type,
    DateTime fromDate,
    DateTime toDate, {
    String? staffUsername,
  }) {
    if (!isAdmin) return const [];
    final scoped = (staffUsername == null || staffUsername == '__ALL__')
        ? _salesRecords
        : _salesRecords.where((r) => r.createdBy == staffUsername).toList();
    return ReportAggregator.aggregateInRange(
      scoped,
      type,
      fromDate,
      toDate,
    );
  }

  int get totalAuditActions => isAdmin ? _auditLogs.length : 0;

  int get totalAuditReducedAmount {
    if (!isAdmin) return 0;
    return _auditLogs
        .where((l) => l.amountDiff < 0)
        .fold<int>(0, (sum, l) => sum + l.amountDiff);
  }

  SupabaseClient? get _supabase =>
      _isCloudConnected ? Supabase.instance.client : null;

  Future<void> initialize() async {
    _isLoading = true;
    notifyListeners();

    try {
      if (CloudConfig.isCloudConfigured) {
        await Supabase.initialize(
          url: CloudConfig.supabaseUrl,
          anonKey: CloudConfig.supabaseAnonKey,
        );
        _isCloudConnected = true;
      }
    } catch (e) {
      _isCloudConnected = false;
      _lastError = 'Không thể kết nối Cloud, đang dùng dữ liệu cục bộ: $e';
    }

    await refreshAll();
  }

  Future<void> refreshAll() async {
    _isLoading = true;
    _lastError = null;
    notifyListeners();

    try {
      if (_isCloudConnected && _supabase != null) {
        final usersData = await _supabase!
            .from('app_users')
            .select()
            .order('created_at', ascending: true);
        _users = (usersData as List)
            .map((item) => AppUser.fromJson(item as Map<String, dynamic>))
            .toList();
        _ensureDefaultAdminExists();

        final drinksData = await _supabase!
            .from('drinks')
            .select()
            .order('name', ascending: true);
        _drinks = (drinksData as List)
            .map((item) => Drink.fromJson(item as Map<String, dynamic>))
            .toList();

        final toppingsData = await _supabase!
            .from('toppings')
            .select()
            .order('name', ascending: true);
        _toppings = (toppingsData as List)
            .map((item) => Topping.fromJson(item as Map<String, dynamic>))
            .toList();

        final salesData = await _supabase!
            .from('sales_records')
            .select()
            .order('created_at', ascending: false)
            .limit(300);
        _salesRecords = (salesData as List)
            .map((item) => SaleRecord.fromJson(item as Map<String, dynamic>))
            .toList();

        final auditData = await _supabase!
            .from('order_audit_logs')
            .select()
            .order('created_at', ascending: false)
            .limit(300);
        _auditLogs = (auditData as List)
            .map((item) => OrderAuditLog.fromJson(item as Map<String, dynamic>))
            .toList();

        await _saveLocalCache();
      } else {
        await _loadLocalCacheOrSeed();
      }
    } catch (e) {
      _lastError = 'Lỗi đồng bộ Cloud ($e). Đang hiển thị dữ liệu lưu trên máy.';
      await _loadLocalCacheOrSeed();
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  // ==========================================================
  // XÁC THỰC & QUẢN LÝ TÀI KHOẢN (ADMIN / NHÂN VIÊN)
  // ==========================================================

  String? login(String username, String password) {
    final cleanUser = username.trim().toLowerCase();
    final matched = _users.where(
      (u) => u.username.toLowerCase() == cleanUser && u.password == password,
    );
    if (matched.isEmpty) {
      return 'Sai tên đăng nhập hoặc mật khẩu';
    }
    final user = matched.first;
    if (!user.isActive) {
      return 'Tài khoản này đã bị Admin tạm khoá';
    }
    _currentUser = user;
    _sessionOrderIds.clear();
    unawaited(PrinterService.instance.loadSettingsForAccount(user.username));
    notifyListeners();
    return null;
  }

  void logout() {
    _currentUser = null;
    _sessionOrderIds.clear();
    notifyListeners();
  }

  Future<String?> createStaffUser({
    required String username,
    required String password,
    required String displayName,
    String role = 'staff',
  }) async {
    if (!isAdmin) return 'Chỉ Admin mới có quyền tạo tài khoản';
    final cleanUsername = username.trim().toLowerCase();
    final cleanName = displayName.trim();
    final safeRole = role == 'admin' ? 'admin' : 'staff';
    if (cleanUsername.isEmpty || password.trim().isEmpty || cleanName.isEmpty) {
      return 'Vui lòng nhập đầy đủ tên nhân viên, tên đăng nhập và mật khẩu';
    }
    if (_users.any((u) => u.username.toLowerCase() == cleanUsername)) {
      return 'Tên đăng nhập "$cleanUsername" đã tồn tại';
    }

    final newUser = AppUser(
      id: _uuid.v4(),
      username: cleanUsername,
      password: password.trim(),
      displayName: cleanName,
      role: safeRole,
      isActive: true,
      createdAt: DateTime.now(),
    );

    if (_isCloudConnected && _supabase != null) {
      await _supabase!.from('app_users').insert(newUser.toJson());
    }

    _users.add(newUser);
    await _saveLocalCache();
    notifyListeners();
    return null;
  }

  Future<void> updateUserRole(String userId, String newRole) async {
    if (!isAdmin) return;
    final idx = _users.indexWhere((u) => u.id == userId);
    if (idx < 0) return;
    final target = _users[idx];
    if (target.username.toLowerCase() == 'admin') return;
    if (_currentUser != null && target.id == _currentUser!.id) return;

    final safeRole = newRole == 'admin' ? 'admin' : 'staff';
    final updated = target.copyWith(role: safeRole);
    if (_isCloudConnected && _supabase != null) {
      await _supabase!
          .from('app_users')
          .update({'role': safeRole}).eq('id', userId);
    }
    _users[idx] = updated;
    await _saveLocalCache();
    notifyListeners();
  }

  Future<void> toggleUserActive(String userId) async {
    if (!isAdmin) return;
    final idx = _users.indexWhere((u) => u.id == userId);
    if (idx < 0) return;
    final target = _users[idx];
    if (target.username.toLowerCase() == 'admin') return;
    if (_currentUser != null && target.id == _currentUser!.id) return;

    final updated = target.copyWith(isActive: !target.isActive);
    if (_isCloudConnected && _supabase != null) {
      await _supabase!
          .from('app_users')
          .update({'is_active': updated.isActive}).eq('id', userId);
    }
    _users[idx] = updated;
    await _saveLocalCache();
    notifyListeners();
  }

  Future<void> deleteUser(String userId) async {
    if (!isAdmin) return;
    final target = _users.where((u) => u.id == userId).firstOrNull;
    if (target == null || target.username.toLowerCase() == 'admin') return;
    if (_currentUser != null && target.id == _currentUser!.id) return;

    if (_isCloudConnected && _supabase != null) {
      await _supabase!.from('app_users').delete().eq('id', userId);
    }
    _users.removeWhere((u) => u.id == userId);
    await _saveLocalCache();
    notifyListeners();
  }

  // ==========================================================
  // QUẢN LÝ MENU & GIÁ TIỀN (CHỈ ADMIN)
  // ==========================================================

  Future<void> upsertDrink({
    String? id,
    String category = 'Cà Phê',
    required String name,
    required int basePrice,
    required int sizeLExtra,
    bool isActive = true,
  }) async {
    if (!isAdmin) return;
    final drink = Drink(
      id: id ?? _uuid.v4(),
      category: category.trim().isEmpty ? 'Khác' : category.trim(),
      name: name.trim(),
      basePrice: basePrice,
      sizeLExtra: sizeLExtra,
      isActive: isActive,
      updatedAt: DateTime.now(),
    );

    if (_isCloudConnected && _supabase != null) {
      await _supabase!.from('drinks').upsert(drink.toJson());
    }

    final index = _drinks.indexWhere((d) => d.id == drink.id);
    if (index >= 0) {
      _drinks[index] = drink;
    } else {
      _drinks.add(drink);
    }
    await _saveLocalCache();
    notifyListeners();
  }

  Future<void> deleteDrink(String id) async {
    if (!isAdmin) return;
    if (_isCloudConnected && _supabase != null) {
      await _supabase!.from('drinks').delete().eq('id', id);
    }
    _drinks.removeWhere((d) => d.id == id);
    await _saveLocalCache();
    notifyListeners();
  }

  Future<void> upsertTopping({
    String? id,
    required String name,
    required int price,
    bool isActive = true,
  }) async {
    if (!isAdmin) return;
    final topping = Topping(
      id: id ?? _uuid.v4(),
      name: name.trim(),
      price: price,
      isActive: isActive,
    );

    if (_isCloudConnected && _supabase != null) {
      await _supabase!.from('toppings').upsert(topping.toJson());
    }

    final index = _toppings.indexWhere((t) => t.id == topping.id);
    if (index >= 0) {
      _toppings[index] = topping;
    } else {
      _toppings.add(topping);
    }
    await _saveLocalCache();
    notifyListeners();
  }

  Future<void> deleteTopping(String id) async {
    if (!isAdmin) return;
    if (_isCloudConnected && _supabase != null) {
      await _supabase!.from('toppings').delete().eq('id', id);
    }
    _toppings.removeWhere((t) => t.id == id);
    await _saveLocalCache();
    notifyListeners();
  }

  // ==========================================================
  // BÁN HÀNG & SỔ CÁI BẤT BIẾN PLAN 1 (SỬA / HUỶ KHÔNG XÓA VẾT)
  // ==========================================================

  Future<void> saveSaleRecords(List<SaleRecord> records) async {
    if (records.isEmpty) return;

    if (_isCloudConnected && _supabase != null) {
      final payload = records.map((r) => r.toJson()).toList();
      await _supabase!.from('sales_records').insert(payload);
    }

    _salesRecords.insertAll(0, records);
    _sessionOrderIds.insertAll(0, records.map((r) => r.id));
    await _saveLocalCache();
    notifyListeners();
  }

  SaleRecord buildSaleRecord({
    required Drink drink,
    required String size,
    required String sugarLevel,
    required String iceLevel,
    required List<Topping> selectedToppings,
    required int quantity,
    String customerName = '',
    String paymentMethod = PaymentMethod.cash,
  }) {
    final totalAmount = SaleRecord.calculateTotal(
      basePrice: drink.basePrice,
      sizeLExtra: drink.sizeLExtra,
      size: size,
      toppingPrices: selectedToppings.map((t) => t.price).toList(),
      quantity: quantity,
    );

    return SaleRecord(
      id: _uuid.v4(),
      createdAt: DateTime.now(),
      drinkName: drink.name,
      size: size,
      sugarLevel: sugarLevel,
      iceLevel: iceLevel,
      toppings: selectedToppings.map((t) => t.name).toList(),
      quantity: quantity,
      totalAmount: totalAmount,
      customerName: customerName.trim(),
      paymentMethod: paymentMethod == PaymentMethod.transfer
          ? PaymentMethod.transfer
          : PaymentMethod.cash,
      status: SaleRecordStatus.active,
      createdBy: _currentUser?.username ?? 'admin',
    );
  }

  /// Plan 1: Sửa / đổi món trên đơn đã tạo.
  /// Giữ nguyên bản ghi gốc (ADJUSTED), sinh bản ghi mới (ACTIVE) gắn parentRecordId,
  /// và ghi nhật ký kiểm toán vào order_audit_logs.
  Future<SaleRecord> modifySaleRecord({
    required SaleRecord original,
    required Drink newDrink,
    required String newSize,
    required String newSugar,
    required String newIce,
    required List<Topping> newToppings,
    required int newQuantity,
    required String reason,
  }) async {
    final now = DateTime.now();
    final actor = _currentUser?.username ?? 'admin';
    final newTotal = SaleRecord.calculateTotal(
      basePrice: newDrink.basePrice,
      sizeLExtra: newDrink.sizeLExtra,
      size: newSize,
      toppingPrices: newToppings.map((t) => t.price).toList(),
      quantity: newQuantity,
    );
    final diff = newTotal - original.totalAmount;

    final replacement = SaleRecord(
      id: _uuid.v4(),
      createdAt: now,
      drinkName: newDrink.name,
      size: newSize,
      sugarLevel: newSugar,
      iceLevel: newIce,
      toppings: newToppings.map((t) => t.name).toList(),
      quantity: newQuantity,
      totalAmount: newTotal,
      customerName: original.customerName,
      paymentMethod: original.paymentMethod,
      status: SaleRecordStatus.active,
      createdBy: actor,
      parentRecordId: original.id,
      adjustmentReason: reason.trim(),
      amountDiff: diff,
      adjustedAt: now,
      adjustedBy: actor,
    );

    final updatedOriginal = original.copyWith(
      status: SaleRecordStatus.adjusted,
      replacedById: replacement.id,
      adjustmentReason: reason.trim(),
      adjustedAt: now,
      adjustedBy: actor,
    );

    final auditLog = OrderAuditLog(
      id: _uuid.v4(),
      createdAt: now,
      actionType: 'EDIT',
      originalRecordId: original.id,
      newRecordId: replacement.id,
      oldSummary: original.fullSummary,
      newSummary: replacement.fullSummary,
      oldAmount: original.totalAmount,
      newAmount: replacement.totalAmount,
      amountDiff: diff,
      reason: reason.trim(),
      performedBy: actor,
    );

    if (_isCloudConnected && _supabase != null) {
      await _supabase!.from('sales_records').insert(replacement.toJson());
      await _supabase!
          .from('sales_records')
          .update({
            'status': SaleRecordStatus.adjusted,
            'replaced_by_id': replacement.id,
            'adjustment_reason': reason.trim(),
            'adjusted_at': now.toUtc().toIso8601String(),
            'adjusted_by': actor,
          })
          .eq('id', original.id);
      await _supabase!.from('order_audit_logs').insert(auditLog.toJson());
    }

    final idx = _salesRecords.indexWhere((r) => r.id == original.id);
    if (idx >= 0) {
      _salesRecords[idx] = updatedOriginal;
    }
    _salesRecords.insert(0, replacement);
    _auditLogs.insert(0, auditLog);

    final sIdx = _sessionOrderIds.indexOf(original.id);
    if (sIdx >= 0) {
      _sessionOrderIds[sIdx] = replacement.id;
    } else {
      _sessionOrderIds.insert(0, replacement.id);
    }

    await _saveLocalCache();
    notifyListeners();
    return replacement;
  }

  /// Plan 1: Huỷ đơn nhập sai mà không xóa mất dữ liệu gốc (chuyển sang VOIDED + ghi Audit Log).
  Future<void> voidSaleRecord({
    required SaleRecord original,
    required String reason,
  }) async {
    final now = DateTime.now();
    final actor = _currentUser?.username ?? 'admin';
    final diff = -original.totalAmount;

    final voidedOriginal = original.copyWith(
      status: SaleRecordStatus.voided,
      adjustmentReason: reason.trim(),
      amountDiff: diff,
      adjustedAt: now,
      adjustedBy: actor,
    );

    final auditLog = OrderAuditLog(
      id: _uuid.v4(),
      createdAt: now,
      actionType: 'VOID',
      originalRecordId: original.id,
      newRecordId: null,
      oldSummary: original.fullSummary,
      newSummary: 'ĐÃ HUỶ ĐƠN',
      oldAmount: original.totalAmount,
      newAmount: 0,
      amountDiff: diff,
      reason: reason.trim(),
      performedBy: actor,
    );

    if (_isCloudConnected && _supabase != null) {
      await _supabase!
          .from('sales_records')
          .update({
            'status': SaleRecordStatus.voided,
            'adjustment_reason': reason.trim(),
            'amount_diff': diff,
            'adjusted_at': now.toUtc().toIso8601String(),
            'adjusted_by': actor,
          })
          .eq('id', original.id);
      await _supabase!.from('order_audit_logs').insert(auditLog.toJson());
    }

    final idx = _salesRecords.indexWhere((r) => r.id == original.id);
    if (idx >= 0) {
      _salesRecords[idx] = voidedOriginal;
    }
    _auditLogs.insert(0, auditLog);
    _sessionOrderIds.remove(original.id);

    await _saveLocalCache();
    notifyListeners();
  }

  /// Admin sửa trực tiếp bản ghi trong Database (chỉnh tên món, size, số lượng, số tiền, trạng thái)
  Future<void> adminUpdateSaleRecord(SaleRecord updated) async {
    if (!isAdmin) return;

    if (_isCloudConnected && _supabase != null) {
      await _supabase!
          .from('sales_records')
          .update(updated.toJson())
          .eq('id', updated.id);
    }

    final idx = _salesRecords.indexWhere((r) => r.id == updated.id);
    if (idx >= 0) {
      _salesRecords[idx] = updated;
    }
    await _saveLocalCache();
    notifyListeners();
  }

  /// Admin xoá vĩnh viễn 1 bản ghi khỏi DB (gỡ liên kết audit logs liên quan)
  Future<void> adminDeleteSaleRecord(String recordId) async {
    if (!isAdmin) return;

    if (_isCloudConnected && _supabase != null) {
      await _supabase!
          .from('order_audit_logs')
          .delete()
          .or('original_record_id.eq.$recordId,new_record_id.eq.$recordId');
      await _supabase!
          .from('sales_records')
          .update({'parent_record_id': null})
          .eq('parent_record_id', recordId);
      await _supabase!
          .from('sales_records')
          .update({'replaced_by_id': null})
          .eq('replaced_by_id', recordId);
      await _supabase!.from('sales_records').delete().eq('id', recordId);
    }

    _salesRecords.removeWhere((r) => r.id == recordId);
    _auditLogs.removeWhere(
      (l) => l.originalRecordId == recordId || l.newRecordId == recordId,
    );
    _sessionOrderIds.remove(recordId);

    await _saveLocalCache();
    notifyListeners();
  }

  /// Admin xoá toàn bộ các bản ghi trong khoảng thời gian [start, endExclusive) từ Báo cáo
  Future<void> adminDeleteRecordsInPeriod(
    DateTime start,
    DateTime endExclusive,
  ) async {
    if (!isAdmin) return;
    final targetIds = _salesRecords
        .where((r) {
          final local = r.createdAt.toLocal();
          return !local.isBefore(start) && local.isBefore(endExclusive);
        })
        .map((r) => r.id)
        .toList();

    for (final id in targetIds) {
      await adminDeleteSaleRecord(id);
    }
  }

  void _ensureDefaultAdminExists() {
    if (!_users.any((u) => u.username.toLowerCase() == 'admin')) {
      _users.insert(
        0,
        AppUser(
          id: 'admin-default',
          username: 'admin',
          password: 'admin123',
          displayName: 'Quản trị viên',
          role: 'admin',
          isActive: true,
          createdAt: DateTime(2026, 1, 1),
        ),
      );
    }
  }

  Future<void> _loadLocalCacheOrSeed() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('pos_drinks_cache_v1');
    await prefs.remove('pos_toppings_cache_v1');
    await prefs.remove('pos_drinks_cache_v2');
    await prefs.remove('pos_toppings_cache_v2');
    await prefs.remove('pos_sales_records_cache_v1');
    await prefs.remove('pos_sales_records_cache_v2');

    final usersRaw = prefs.getString(_usersStorageKey);
    if (usersRaw != null && usersRaw.isNotEmpty) {
      final decoded = jsonDecode(usersRaw) as List;
      _users = decoded
          .map((e) => AppUser.fromJson(e as Map<String, dynamic>))
          .toList();
    } else {
      _users = [];
    }
    _ensureDefaultAdminExists();

    final drinksRaw = prefs.getString(_drinksStorageKey);
    if (drinksRaw != null && drinksRaw.isNotEmpty) {
      final decoded = jsonDecode(drinksRaw) as List;
      _drinks = decoded
          .map((e) => Drink.fromJson(e as Map<String, dynamic>))
          .toList();
    } else {
      _drinks = [];
    }
    if (_drinks.isEmpty) {
      _drinks = defaultCanvaDrinks();
    }

    final toppingsRaw = prefs.getString(_toppingsStorageKey);
    if (toppingsRaw != null && toppingsRaw.isNotEmpty) {
      final decoded = jsonDecode(toppingsRaw) as List;
      _toppings = decoded
          .map((e) => Topping.fromJson(e as Map<String, dynamic>))
          .toList();
    } else {
      _toppings = [];
    }
    if (_toppings.isEmpty) {
      _toppings = defaultCanvaToppings();
    }

    final salesRaw = prefs.getString(_salesStorageKey);
    if (salesRaw != null && salesRaw.isNotEmpty) {
      final decoded = jsonDecode(salesRaw) as List;
      _salesRecords = decoded
          .map((e) => SaleRecord.fromJson(e as Map<String, dynamic>))
          .toList();
    } else {
      _salesRecords = [];
    }

    final auditRaw = prefs.getString(_auditLogsStorageKey);
    if (auditRaw != null && auditRaw.isNotEmpty) {
      final decoded = jsonDecode(auditRaw) as List;
      _auditLogs = decoded
          .map((e) => OrderAuditLog.fromJson(e as Map<String, dynamic>))
          .toList();
    } else {
      _auditLogs = [];
    }

    await _saveLocalCache();
  }

  /// Xoá toàn bộ dữ liệu trên thiết bị về trạng thái trắng (giữ lại tài khoản)
  Future<void> resetAllLocalData() async {
    if (!isAdmin) return;
    _drinks = [];
    _toppings = [];
    _salesRecords = [];
    _auditLogs = [];
    _sessionOrderIds.clear();
    await _saveLocalCache();
    notifyListeners();
  }

  Future<void> _saveLocalCache() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _usersStorageKey,
      jsonEncode(_users.map((u) => u.toJson()).toList()),
    );
    await prefs.setString(
      _drinksStorageKey,
      jsonEncode(_drinks.map((d) => d.toJson()).toList()),
    );
    await prefs.setString(
      _toppingsStorageKey,
      jsonEncode(_toppings.map((t) => t.toJson()).toList()),
    );
    await prefs.setString(
      _salesStorageKey,
      jsonEncode(_salesRecords.map((s) => s.toJson()).toList()),
    );
    await prefs.setString(
      _auditLogsStorageKey,
      jsonEncode(_auditLogs.map((l) => l.toJson()).toList()),
    );
  }
}
