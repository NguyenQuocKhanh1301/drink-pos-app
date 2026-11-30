import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../models/drink.dart';
import '../models/sale_record.dart';
import '../models/topping.dart';
import '../services/database_service.dart';

class PosOrderScreen extends StatefulWidget {
  final DatabaseService db;

  const PosOrderScreen({super.key, required this.db});

  @override
  State<PosOrderScreen> createState() => _PosOrderScreenState();
}

class _PosOrderScreenState extends State<PosOrderScreen> {
  final NumberFormat _currencyFmt =
      NumberFormat.currency(locale: 'vi_VN', symbol: '₫', decimalDigits: 0);
  final List<SaleRecord> _cart = [];
  bool _isSaving = false;

  int get _cartTotalAmount =>
      _cart.fold<int>(0, (sum, item) => sum + item.totalAmount);

  void _openCustomizeSheet(Drink drink) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        return _DrinkCustomizeSheet(
          drink: drink,
          availableToppings:
              widget.db.toppings.where((t) => t.isActive).toList(),
          currencyFmt: _currencyFmt,
          onSaveImmediately: (record) async {
            Navigator.of(ctx).pop();
            await _saveRecordsToDatabase([record]);
          },
          onAddToCart: (record) {
            Navigator.of(ctx).pop();
            setState(() {
              _cart.add(record);
            });
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text('Đã thêm ${record.drinkName} vào đơn hiện tại'),
                duration: const Duration(seconds: 2),
              ),
            );
          },
          buildRecord: widget.db.buildSaleRecord,
        );
      },
    );
  }

  Future<void> _saveRecordsToDatabase(List<SaleRecord> records) async {
    if (records.isEmpty) return;
    setState(() => _isSaving = true);
    try {
      await widget.db.saveSaleRecords(records);
      if (!mounted) return;
      final total = records.fold<int>(0, (s, r) => s + r.totalAmount);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: Colors.green.shade700,
          content: Text(
            'Đã lưu ${records.length} món (${_currencyFmt.format(total)}) vào Database!',
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: Colors.red.shade700,
          content: Text('Lỗi khi lưu đơn: $e'),
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _isSaving = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final activeDrinks = widget.db.drinks.where((d) => d.isActive).toList();

    return Scaffold(
      appBar: AppBar(
        title: const Text('Chọn Món Bán Nước (POS)'),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: Chip(
              avatar: Icon(
                widget.db.isCloudConnected ? Icons.cloud_done : Icons.storage,
                size: 16,
                color: widget.db.isCloudConnected
                    ? Colors.green.shade700
                    : Colors.orange.shade800,
              ),
              label: Text(
                widget.db.isCloudConnected ? 'Cloud Online' : 'Local Mode',
                style: const TextStyle(fontSize: 12),
              ),
            ),
          ),
        ],
      ),
      body: Column(
        children: [
          if (widget.db.lastError != null)
            Container(
              width: double.infinity,
              color: Colors.amber.shade100,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Text(
                widget.db.lastError!,
                style: TextStyle(color: Colors.amber.shade900, fontSize: 12),
              ),
            ),
          Expanded(
            child: activeDrinks.isEmpty
                ? const Center(
                    child: Text(
                      'Chưa có món nước nào.\nHãy sang tab "Thiết lập giá" để thêm món.',
                      textAlign: TextAlign.center,
                    ),
                  )
                : GridView.builder(
                    padding: const EdgeInsets.all(14),
                    gridDelegate:
                        const SliverGridDelegateWithMaxCrossAxisExtent(
                      maxCrossAxisExtent: 220,
                      mainAxisSpacing: 12,
                      crossAxisSpacing: 12,
                      childAspectRatio: 1.05,
                    ),
                    itemCount: activeDrinks.length,
                    itemBuilder: (context, index) {
                      final drink = activeDrinks[index];
                      return InkWell(
                        borderRadius: BorderRadius.circular(16),
                        onTap: () => _openCustomizeSheet(drink),
                        child: Card(
                          elevation: 2,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.all(14),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                CircleAvatar(
                                  backgroundColor: Colors.teal.shade50,
                                  child: Icon(
                                    Icons.local_cafe_rounded,
                                    color: Colors.teal.shade700,
                                  ),
                                ),
                                Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      drink.name,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.bold,
                                        fontSize: 15,
                                      ),
                                    ),
                                    const SizedBox(height: 6),
                                    Text(
                                      'Size M: ${_currencyFmt.format(drink.basePrice)}',
                                      style: TextStyle(
                                        color: Colors.teal.shade800,
                                        fontWeight: FontWeight.w700,
                                        fontSize: 14,
                                      ),
                                    ),
                                    Text(
                                      'Size L: +${_currencyFmt.format(drink.sizeLExtra)}',
                                      style: TextStyle(
                                        color: Colors.grey.shade600,
                                        fontSize: 12,
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  ),
          ),
          if (_cart.isNotEmpty) _buildCartSummaryBar(),
        ],
      ),
    );
  }

  Widget _buildCartSummaryBar() {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
      decoration: BoxDecoration(
        color: Colors.white,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.08),
            blurRadius: 10,
            offset: const Offset(0, -3),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Icon(Icons.shopping_bag_outlined, color: Colors.teal.shade700),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Đơn đang chọn (${_cart.length} món)',
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 15,
                  ),
                ),
              ),
              TextButton(
                onPressed: () => setState(() => _cart.clear()),
                child: const Text('Xoá giỏ'),
              ),
            ],
          ),
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 110),
            child: ListView.builder(
              shrinkWrap: true,
              itemCount: _cart.length,
              itemBuilder: (context, idx) {
                final item = _cart[idx];
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          '${item.quantity}x ${item.drinkName} (${item.size})',
                          style: const TextStyle(fontSize: 13),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      Text(
                        _currencyFmt.format(item.totalAmount),
                        style: const TextStyle(
                          fontWeight: FontWeight.w600,
                          fontSize: 13,
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.close, size: 16),
                        visualDensity: VisualDensity.compact,
                        onPressed: () {
                          setState(() => _cart.removeAt(idx));
                        },
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: _isSaving
                  ? null
                  : () async {
                      final itemsToSave = List<SaleRecord>.from(_cart);
                      setState(() => _cart.clear());
                      await _saveRecordsToDatabase(itemsToSave);
                    },
              icon: const Icon(Icons.check_circle_outline),
              label: Text(
                'Lưu Đơn Vào Database • ${_currencyFmt.format(_cartTotalAmount)}',
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _DrinkCustomizeSheet extends StatefulWidget {
  final Drink drink;
  final List<Topping> availableToppings;
  final NumberFormat currencyFmt;
  final ValueChanged<SaleRecord> onSaveImmediately;
  final ValueChanged<SaleRecord> onAddToCart;
  final SaleRecord Function({
    required Drink drink,
    required String size,
    required String sugarLevel,
    required String iceLevel,
    required List<Topping> selectedToppings,
    required int quantity,
  }) buildRecord;

  const _DrinkCustomizeSheet({
    required this.drink,
    required this.availableToppings,
    required this.currencyFmt,
    required this.onSaveImmediately,
    required this.onAddToCart,
    required this.buildRecord,
  });

  @override
  State<_DrinkCustomizeSheet> createState() => _DrinkCustomizeSheetState();
}

class _DrinkCustomizeSheetState extends State<_DrinkCustomizeSheet> {
  static const List<String> _sugarOptions = ['100%', '70%', '50%', '30%', '0%'];
  static const List<String> _iceOptions = [
    'Bình thường',
    'Ít đá',
    'Không đá',
  ];

  String _selectedSize = 'M';
  String _selectedSugar = '100%';
  String _selectedIce = 'Bình thường';
  final Set<String> _selectedToppingIds = {};
  int _quantity = 1;

  List<Topping> get _chosenToppings => widget.availableToppings
      .where((t) => _selectedToppingIds.contains(t.id))
      .toList();

  int get _currentTotal => SaleRecord.calculateTotal(
        basePrice: widget.drink.basePrice,
        sizeLExtra: widget.drink.sizeLExtra,
        size: _selectedSize,
        toppingPrices: _chosenToppings.map((t) => t.price).toList(),
        quantity: _quantity,
      );

  SaleRecord _createRecord() {
    return widget.buildRecord(
      drink: widget.drink,
      size: _selectedSize,
      sugarLevel: _selectedSugar,
      iceLevel: _selectedIce,
      selectedToppings: _chosenToppings,
      quantity: _quantity,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.only(
        left: 20,
        right: 20,
        top: 16,
        bottom: MediaQuery.of(context).viewInsets.bottom + 20,
      ),
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    widget.drink.name,
                    style: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
            const Divider(),

            // 1. Chọn Size (M / L)
            const Text(
              '1. Chọn Size',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: ChoiceChip(
                    label: Text(
                      'Size M (${widget.currencyFmt.format(widget.drink.basePrice)})',
                    ),
                    selected: _selectedSize == 'M',
                    onSelected: (_) => setState(() => _selectedSize = 'M'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: ChoiceChip(
                    label: Text(
                      'Size L (+${widget.currencyFmt.format(widget.drink.sizeLExtra)})',
                    ),
                    selected: _selectedSize == 'L',
                    onSelected: (_) => setState(() => _selectedSize = 'L'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),

            // 2. Chọn Mức đường
            const Text(
              '2. Mức đường',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: _sugarOptions.map((sugar) {
                return ChoiceChip(
                  label: Text(sugar),
                  selected: _selectedSugar == sugar,
                  onSelected: (_) => setState(() => _selectedSugar = sugar),
                );
              }).toList(),
            ),
            const SizedBox(height: 14),

            // 3. Chọn Mức đá
            const Text(
              '3. Mức đá',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: _iceOptions.map((ice) {
                return ChoiceChip(
                  label: Text(ice),
                  selected: _selectedIce == ice,
                  onSelected: (_) => setState(() => _selectedIce = ice),
                );
              }).toList(),
            ),
            const SizedBox(height: 14),

            // 4. Chọn Topping
            if (widget.availableToppings.isNotEmpty) ...[
              const Text(
                '4. Topping thêm',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: widget.availableToppings.map((topping) {
                  final isSelected = _selectedToppingIds.contains(topping.id);
                  return FilterChip(
                    label: Text(
                      '${topping.name} (+${widget.currencyFmt.format(topping.price)})',
                    ),
                    selected: isSelected,
                    onSelected: (val) {
                      setState(() {
                        if (val) {
                          _selectedToppingIds.add(topping.id);
                        } else {
                          _selectedToppingIds.remove(topping.id);
                        }
                      });
                    },
                  );
                }).toList(),
              ),
              const SizedBox(height: 14),
            ],

            // 5. Số lượng ly
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text(
                  'Số lượng ly',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                ),
                Row(
                  children: [
                    IconButton.outlined(
                      onPressed: _quantity > 1
                          ? () => setState(() => _quantity--)
                          : null,
                      icon: const Icon(Icons.remove),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      child: Text(
                        '$_quantity',
                        style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    IconButton.outlined(
                      onPressed: () => setState(() => _quantity++),
                      icon: const Icon(Icons.add),
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 16),

            // Tổng tiền & Nút thao tác
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.teal.shade50,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    'Thành tiền:',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                  ),
                  Text(
                    widget.currencyFmt.format(_currentTotal),
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.bold,
                      color: Colors.teal.shade800,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => widget.onAddToCart(_createRecord()),
                    icon: const Icon(Icons.add_shopping_cart),
                    label: const Text('Thêm vào giỏ'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: FilledButton.icon(
                    onPressed: () => widget.onSaveImmediately(_createRecord()),
                    icon: const Icon(Icons.save_alt),
                    label: const Text('Lưu đơn ngay'),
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
