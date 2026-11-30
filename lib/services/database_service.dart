import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

import '../config/cloud_config.dart';
import '../models/drink.dart';
import '../models/report_models.dart';
import '../models/sale_record.dart';
import '../models/topping.dart';

class DatabaseService extends ChangeNotifier {
  static const String _drinksStorageKey = 'pos_drinks_cache_v2';
  static const String _toppingsStorageKey = 'pos_toppings_cache_v2';
  static const String _salesStorageKey = 'pos_sales_records_cache_v2';

  final Uuid _uuid = const Uuid();
  bool _isLoading = false;
  bool _isCloudConnected = false;
  String? _lastError;

  List<Drink> _drinks = [];
  List<Topping> _toppings = [];
  List<SaleRecord> _salesRecords = [];

  bool get isLoading => _isLoading;
  bool get isCloudConnected => _isCloudConnected;
  String? get lastError => _lastError;

  List<Drink> get drinks => List.unmodifiable(_drinks);
  List<Topping> get toppings => List.unmodifiable(_toppings);
  List<SaleRecord> get salesRecords => List.unmodifiable(_salesRecords);

  List<PeriodReportBucket> getReportBuckets(ReportPeriodType type) {
    return ReportAggregator.aggregate(_salesRecords, type);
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
            .limit(200);
        _salesRecords = (salesData as List)
            .map((item) => SaleRecord.fromJson(item as Map<String, dynamic>))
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

  /// Thêm mới hoặc cập nhật thông tin & giá tiền của món nước
  Future<void> upsertDrink({
    String? id,
    required String name,
    required int basePrice,
    required int sizeLExtra,
    bool isActive = true,
  }) async {
    final drink = Drink(
      id: id ?? _uuid.v4(),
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

  /// Xoá một món nước khỏi thực đơn
  Future<void> deleteDrink(String id) async {
    if (_isCloudConnected && _supabase != null) {
      await _supabase!.from('drinks').delete().eq('id', id);
    }
    _drinks.removeWhere((d) => d.id == id);
    await _saveLocalCache();
    notifyListeners();
  }

  /// Thêm mới hoặc cập nhật giá Topping
  Future<void> upsertTopping({
    String? id,
    required String name,
    required int price,
    bool isActive = true,
  }) async {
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
    if (_isCloudConnected && _supabase != null) {
      await _supabase!.from('toppings').delete().eq('id', id);
    }
    _toppings.removeWhere((t) => t.id == id);
    await _saveLocalCache();
    notifyListeners();
  }

  /// Lưu danh sách món nhân viên đã chọn vào Database
  /// Bao gồm đầy đủ: Ngày giờ (createdAt), Tên món (drinkName), Tuỳ chọn & Số tiền (totalAmount)
  Future<void> saveSaleRecords(List<SaleRecord> records) async {
    if (records.isEmpty) return;

    if (_isCloudConnected && _supabase != null) {
      final payload = records.map((r) => r.toJson()).toList();
      await _supabase!.from('sales_records').insert(payload);
    }

    _salesRecords.insertAll(0, records);
    await _saveLocalCache();
    notifyListeners();
  }

  /// Tạo đối tượng SaleRecord chuẩn khi nhân viên chọn món
  SaleRecord buildSaleRecord({
    required Drink drink,
    required String size,
    required String sugarLevel,
    required String iceLevel,
    required List<Topping> selectedToppings,
    required int quantity,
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
    );
  }

  Future<void> _loadLocalCacheOrSeed() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('pos_drinks_cache_v1');
    await prefs.remove('pos_toppings_cache_v1');
    await prefs.remove('pos_sales_records_cache_v1');

    final drinksRaw = prefs.getString(_drinksStorageKey);
    if (drinksRaw != null && drinksRaw.isNotEmpty) {
      final decoded = jsonDecode(drinksRaw) as List;
      _drinks = decoded
          .map((e) => Drink.fromJson(e as Map<String, dynamic>))
          .toList();
    } else {
      _drinks = [];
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

    final salesRaw = prefs.getString(_salesStorageKey);
    if (salesRaw != null && salesRaw.isNotEmpty) {
      final decoded = jsonDecode(salesRaw) as List;
      _salesRecords = decoded
          .map((e) => SaleRecord.fromJson(e as Map<String, dynamic>))
          .toList();
    } else {
      _salesRecords = [];
    }

    await _saveLocalCache();
  }

  /// Xoá toàn bộ dữ liệu trên thiết bị về trạng thái trắng
  Future<void> resetAllLocalData() async {
    _drinks = [];
    _toppings = [];
    _salesRecords = [];
    await _saveLocalCache();
    notifyListeners();
  }

  Future<void> _saveLocalCache() async {
    final prefs = await SharedPreferences.getInstance();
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
  }
}
