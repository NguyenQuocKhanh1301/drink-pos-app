import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../models/drink.dart';
import '../models/sale_record.dart';
import '../models/topping.dart';
import '../services/database_service.dart';
import '../services/printer_service.dart';

class PosOrderScreen extends StatefulWidget {
  final DatabaseService db;
  final PrinterService? printer;

  const PosOrderScreen({
    super.key,
    required this.db,
    this.printer,
  });

  @override
  State<PosOrderScreen> createState() => _PosOrderScreenState();
}

class _PosOrderScreenState extends State<PosOrderScreen> {
  static const List<String> _adjustmentReasons = [
    'Nhập sai món / số lượng',
    'Khách đổi món / đổi size',
    'Khách gọi thêm topping / món',
    'Khách huỷ món tại quầy',
  ];

  final NumberFormat _currencyFmt =
      NumberFormat.currency(locale: 'vi_VN', symbol: '₫', decimalDigits: 0);
  final List<SaleRecord> _cart = [];
  final TextEditingController _searchCtrl = TextEditingController();
  final TextEditingController _customerNameCtrl = TextEditingController();
  String _searchQuery = '';
  String _selectedCategory = 'ALL';
  String _paymentMethod = PaymentMethod.cash;
  bool _isSaving = false;

  PrinterService get _printer => widget.printer ?? PrinterService.instance;

  @override
  void dispose() {
    _searchCtrl.dispose();
    _customerNameCtrl.dispose();
    super.dispose();
  }

  int get _cartTotalAmount =>
      _cart.fold<int>(0, (sum, item) => sum + item.totalAmount);

  void _syncCustomerToCart() {
    final name = _customerNameCtrl.text.trim();
    for (var i = 0; i < _cart.length; i++) {
      _cart[i] = _cart[i].copyWith(
        customerName: name,
        paymentMethod: _paymentMethod,
      );
    }
  }

  void _startNewCustomerCycle() {
    setState(() {
      _customerNameCtrl.clear();
      _paymentMethod = PaymentMethod.cash;
      _cart.clear();
    });
  }

  void _openEditCartItemSheet(int cartIndex) {
    if (cartIndex < 0 || cartIndex >= _cart.length) return;
    final item = _cart[cartIndex];
    final activeDrinks = widget.db.drinks.where((d) => d.isActive).toList();
    final matchedDrink = widget.db.drinks.firstWhere(
      (d) => d.name == item.drinkName,
      orElse: () => activeDrinks.isNotEmpty
          ? activeDrinks.first
          : Drink(
              id: 'custom',
              name: item.drinkName,
              basePrice: (item.totalAmount / (item.quantity > 0 ? item.quantity : 1)).round(),
              sizeLExtra: item.size == 'L' ? 5000 : 0,
              updatedAt: DateTime.now(),
            ),
    );
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        return _DrinkCustomizeSheet(
          drink: matchedDrink,
          availableDrinks: activeDrinks,
          availableToppings:
              widget.db.toppings.where((t) => t.isActive).toList(),
          currencyFmt: _currencyFmt,
          initialCustomerName: _customerNameCtrl.text.trim(),
          initialPaymentMethod: _paymentMethod,
          initialRecord: item,
          onCustomerChanged: (custName, payMethod) {
            setState(() {
              _customerNameCtrl.text = custName;
              _paymentMethod = payMethod;
              _syncCustomerToCart();
            });
          },
          onSaveImmediately: (record) async {
            Navigator.of(ctx).pop();
            await _saveRecordsToDatabase([record]);
            if (mounted) {
              _startNewCustomerCycle();
            }
          },
          onAddToCart: (record) {},
          onUpdateCartItem: (updated) {
            Navigator.of(ctx).pop();
            setState(() {
              _customerNameCtrl.text = updated.customerName;
              _paymentMethod = updated.paymentMethod;
              _cart[cartIndex] = updated.copyWith(id: item.id);
              _syncCustomerToCart();
            });
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  'Đã cập nhật ${updated.quantity}x ${updated.drinkName} trong giỏ hàng',
                ),
                duration: const Duration(seconds: 2),
              ),
            );
          },
          onRemoveFromCart: () {
            Navigator.of(ctx).pop();
            setState(() {
              _cart.removeAt(cartIndex);
            });
          },
          buildRecord: widget.db.buildSaleRecord,
        );
      },
    );
  }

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
          initialCustomerName: _customerNameCtrl.text.trim(),
          initialPaymentMethod: _paymentMethod,
          onCustomerChanged: (custName, payMethod) {
            setState(() {
              _customerNameCtrl.text = custName;
              _paymentMethod = payMethod;
              _syncCustomerToCart();
            });
          },
          onSaveImmediately: (record) async {
            Navigator.of(ctx).pop();
            await _saveRecordsToDatabase([record]);
            if (mounted) {
              _startNewCustomerCycle();
            }
          },
          onAddToCart: (record) {
            Navigator.of(ctx).pop();
            setState(() {
              _customerNameCtrl.text = record.customerName;
              _paymentMethod = record.paymentMethod;
              _syncCustomerToCart();
              _cart.add(record);
            });
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  'Đã thêm ${record.drinkName}${record.customerName.isNotEmpty ? " (Khách: ${record.customerName})" : ""} vào đơn',
                ),
                duration: const Duration(seconds: 2),
              ),
            );
          },
          buildRecord: widget.db.buildSaleRecord,
        );
      },
    );
  }

  void _openSessionOrdersSheet() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        final sessionOrders = widget.db.sessionActiveOrders;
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
                  const Expanded(
                    child: Text(
                      'Đơn vừa tạo trong phiên (Sửa / Đổi món)',
                      style: TextStyle(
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
              Text(
                'Plan 1: Mọi thao tác sửa hoặc huỷ đơn đều lưu vết gốc và ghi lý do cho Quản lý kiểm tra.',
                style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
              ),
              const SizedBox(height: 10),
              Flexible(
                child: sessionOrders.isEmpty
                    ? const Padding(
                        padding: EdgeInsets.symmetric(vertical: 28),
                        child: Center(
                          child: Text(
                            'Chưa có đơn nào vừa tạo trong phiên này.',
                            textAlign: TextAlign.center,
                          ),
                        ),
                      )
                    : ListView.separated(
                        shrinkWrap: true,
                        itemCount: sessionOrders.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 8),
                        itemBuilder: (_, idx) {
                          final order = sessionOrders[idx];
                          return Card(
                            elevation: 1,
                            child: Padding(
                              padding: const EdgeInsets.all(12),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    mainAxisAlignment:
                                        MainAxisAlignment.spaceBetween,
                                    children: [
                                      Expanded(
                                        child: Text(
                                          '${order.quantity}x ${order.drinkName}',
                                          style: const TextStyle(
                                            fontWeight: FontWeight.bold,
                                            fontSize: 15,
                                          ),
                                        ),
                                      ),
                                      Text(
                                        _currencyFmt.format(order.totalAmount),
                                        style: TextStyle(
                                          fontWeight: FontWeight.bold,
                                          color: Colors.teal.shade800,
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    'Khách: ${order.customerName.isEmpty ? "Khách lẻ" : order.customerName} • ${order.paymentMethodLabel}',
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                      color: Colors.teal.shade700,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    order.optionsSummary,
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      color: Colors.grey.shade700,
                                    ),
                                  ),
                                  const SizedBox(height: 8),
                                  Row(
                                    mainAxisAlignment: MainAxisAlignment.end,
                                    children: [
                                      TextButton.icon(
                                        onPressed: () {
                                          Navigator.of(ctx).pop();
                                          _openVoidOrderDialog(order);
                                        },
                                        icon: const Icon(
                                          Icons.cancel_outlined,
                                          size: 18,
                                          color: Colors.redAccent,
                                        ),
                                        label: const Text(
                                          'Huỷ đơn',
                                          style: TextStyle(
                                            color: Colors.redAccent,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      FilledButton.tonalIcon(
                                        onPressed: () {
                                          Navigator.of(ctx).pop();
                                          _openModifyOrderSheet(order);
                                        },
                                        icon: const Icon(
                                          Icons.swap_horiz,
                                          size: 18,
                                        ),
                                        label: const Text('Sửa / Đổi món'),
                                      ),
                                    ],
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
  }

  Future<void> _openModifyOrderSheet(SaleRecord original) async {
    final activeDrinks = widget.db.drinks.where((d) => d.isActive).toList();
    if (activeDrinks.isEmpty) return;

    Drink selectedDrink = activeDrinks.firstWhere(
      (d) => d.name == original.drinkName,
      orElse: () => activeDrinks.first,
    );
    String size = original.size;
    String sugar = original.sugarLevel;
    String ice = original.iceLevel;
    final activeToppings = widget.db.toppings.where((t) => t.isActive).toList();
    final Set<String> selectedToppingIds = activeToppings
        .where((t) => original.toppings.contains(t.name))
        .map((t) => t.id)
        .toSet();
    int quantity = original.quantity;
    String selectedReason = _adjustmentReasons.first;
    final customReasonCtrl = TextEditingController();

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            final chosenToppings = activeToppings
                .where((t) => selectedToppingIds.contains(t.id))
                .toList();
            final newTotal = SaleRecord.calculateTotal(
              basePrice: selectedDrink.basePrice,
              sizeLExtra: selectedDrink.sizeLExtra,
              size: size,
              toppingPrices: chosenToppings.map((t) => t.price).toList(),
              quantity: quantity,
            );
            final diff = newTotal - original.totalAmount;

            return Container(
              padding: EdgeInsets.only(
                left: 20,
                right: 20,
                top: 16,
                bottom: MediaQuery.of(ctx).viewInsets.bottom + 20,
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
                        const Expanded(
                          child: Text(
                            'Sửa / Đổi Món (Lưu vết Plan 1)',
                            style: TextStyle(
                              fontSize: 18,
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
                    Text(
                      'Đơn gốc: ${original.fullSummary} • ${_currencyFmt.format(original.totalAmount)}',
                      style: TextStyle(
                        fontSize: 12,
                        color: Colors.grey.shade700,
                      ),
                    ),
                    const Divider(),
                    DropdownButtonFormField<String>(
                      value: selectedDrink.id,
                      decoration: const InputDecoration(
                        labelText: 'Món nước mới',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                      items: activeDrinks
                          .map(
                            (d) => DropdownMenuItem(
                              value: d.id,
                              child: Text(
                                '${d.name} (${_currencyFmt.format(d.basePrice)})',
                              ),
                            ),
                          )
                          .toList(),
                      onChanged: (id) {
                        if (id == null) return;
                        setSheetState(() {
                          selectedDrink =
                              activeDrinks.firstWhere((d) => d.id == id);
                        });
                      },
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: ChoiceChip(
                            label: const Text('Size M'),
                            selected: size == 'M',
                            onSelected: (_) => setSheetState(() => size = 'M'),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: ChoiceChip(
                            label: Text(
                              'Size L (+${_currencyFmt.format(selectedDrink.sizeLExtra)})',
                            ),
                            selected: size == 'L',
                            onSelected: (_) => setSheetState(() => size = 'L'),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 6,
                      children: ['100%', '70%', '50%', '30%', '0%']
                          .map(
                            (s) => ChoiceChip(
                              label: Text('Đường $s'),
                              selected: sugar == s,
                              onSelected: (_) =>
                                  setSheetState(() => sugar = s),
                            ),
                          )
                          .toList(),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      children: ['Bình thường', 'Ít đá', 'Không đá']
                          .map(
                            (i) => ChoiceChip(
                              label: Text(i),
                              selected: ice == i,
                              onSelected: (_) => setSheetState(() => ice = i),
                            ),
                          )
                          .toList(),
                    ),
                    if (activeToppings.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 6,
                        children: activeToppings.map((t) {
                          final sel = selectedToppingIds.contains(t.id);
                          return FilterChip(
                            label: Text(
                              '${t.name} (+${_currencyFmt.format(t.price)})',
                            ),
                            selected: sel,
                            onSelected: (v) {
                              setSheetState(() {
                                if (v) {
                                  selectedToppingIds.add(t.id);
                                } else {
                                  selectedToppingIds.remove(t.id);
                                }
                              });
                            },
                          );
                        }).toList(),
                      ),
                    ],
                    const SizedBox(height: 10),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text(
                          'Số lượng ly',
                          style: TextStyle(fontWeight: FontWeight.bold),
                        ),
                        Row(
                          children: [
                            IconButton.outlined(
                              onPressed: quantity > 1
                                  ? () => setSheetState(() => quantity--)
                                  : null,
                              icon: const Icon(Icons.remove),
                            ),
                            Padding(
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 12),
                              child: Text(
                                '$quantity',
                                style: const TextStyle(
                                  fontSize: 17,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                            IconButton.outlined(
                              onPressed: () => setSheetState(() => quantity++),
                              icon: const Icon(Icons.add),
                            ),
                          ],
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    DropdownButtonFormField<String>(
                      value: selectedReason,
                      decoration: const InputDecoration(
                        labelText: 'Lý do sửa đơn (Bắt buộc)',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                      items: [
                        ..._adjustmentReasons.map(
                          (r) => DropdownMenuItem(value: r, child: Text(r)),
                        ),
                        const DropdownMenuItem(
                          value: 'Lý do khác',
                          child: Text('Lý do khác...'),
                        ),
                      ],
                      onChanged: (v) {
                        if (v != null) setSheetState(() => selectedReason = v);
                      },
                    ),
                    if (selectedReason == 'Lý do khác') ...[
                      const SizedBox(height: 8),
                      TextField(
                        controller: customReasonCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Nhập lý do chi tiết',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                    ],
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: Colors.teal.shade50,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            'Tiền mới (${diff >= 0 ? "+" : ""}${_currencyFmt.format(diff)}):',
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                          Text(
                            _currencyFmt.format(newTotal),
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.bold,
                              color: Colors.teal.shade800,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        onPressed: () async {
                          final reason = selectedReason == 'Lý do khác'
                              ? customReasonCtrl.text.trim()
                              : selectedReason;
                          if (reason.isEmpty) return;

                          Navigator.of(ctx).pop();
                          await widget.db.modifySaleRecord(
                            original: original,
                            newDrink: selectedDrink,
                            newSize: size,
                            newSugar: sugar,
                            newIce: ice,
                            newToppings: chosenToppings,
                            newQuantity: quantity,
                            reason: reason,
                          );
                          if (!mounted) return;
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(
                                'Đã cập nhật đơn và ghi nhật ký kiểm toán ($reason)',
                              ),
                            ),
                          );
                        },
                        icon: const Icon(Icons.save),
                        label: const Text('Xác nhận Sửa & Ghi Log'),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  Future<void> _openVoidOrderDialog(SaleRecord original) async {
    String selectedReason = 'Khách huỷ món tại quầy';
    final customCtrl = TextEditingController();

    await showDialog<void>(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            return AlertDialog(
              title: const Text('Huỷ Đơn Nhập Sai (Plan 1)'),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Đơn: ${original.fullSummary}\nSố tiền: ${_currencyFmt.format(original.totalAmount)}',
                    style: const TextStyle(fontSize: 13),
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    value: selectedReason,
                    decoration: const InputDecoration(
                      labelText: 'Lý do huỷ đơn (Bắt buộc)',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                    items: [
                      ..._adjustmentReasons.map(
                        (r) => DropdownMenuItem(value: r, child: Text(r)),
                      ),
                      const DropdownMenuItem(
                        value: 'Lý do khác',
                        child: Text('Lý do khác...'),
                      ),
                    ],
                    onChanged: (v) {
                      if (v != null) setDialogState(() => selectedReason = v);
                    },
                  ),
                  if (selectedReason == 'Lý do khác') ...[
                    const SizedBox(height: 8),
                    TextField(
                      controller: customCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Nhập lý do huỷ chi tiết',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                  ],
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(ctx).pop(),
                  child: const Text('Đóng'),
                ),
                FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: Colors.redAccent,
                  ),
                  onPressed: () async {
                    final reason = selectedReason == 'Lý do khác'
                        ? customCtrl.text.trim()
                        : selectedReason;
                    if (reason.isEmpty) return;
                    Navigator.of(ctx).pop();
                    await widget.db.voidSaleRecord(
                      original: original,
                      reason: reason,
                    );
                    if (!mounted) return;
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text(
                          'Đã đánh dấu huỷ đơn và lưu vết kiểm toán vào DB',
                        ),
                      ),
                    );
                  },
                  child: const Text('Xác nhận Huỷ'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  Future<void> _saveRecordsToDatabase(List<SaleRecord> records) async {
    if (records.isEmpty) return;
    setState(() => _isSaving = true);
    try {
      await widget.db.saveSaleRecords(records);
      String printNote = '';
      if (_printer.config.autoPrint) {
        final printed = await _printer.printSaleRecords(records);
        if (printed) {
          printNote = ' & đã gửi in ${_printer.config.paperSize}';
        } else if (_printer.lastStatus.isNotEmpty) {
          printNote = ' (In: ${_printer.lastStatus})';
        }
      }
      if (!mounted) return;
      final total = records.fold<int>(0, (s, r) => s + r.totalAmount);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: Colors.green.shade700,
          content: Text(
            'Đã lưu ${records.length} món (${_currencyFmt.format(total)}) vào Database$printNote!',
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

  void _openPrinterConfigSheet() {
    _printer.checkStatus();
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _PrinterConfigSheet(printer: _printer),
    );
  }

  @override
  Widget build(BuildContext context) {
    final activeDrinks = widget.db.drinks.where((d) => d.isActive).toList();
    final normQ = DatabaseService.normalizeSearch(_searchQuery);
    final filteredDrinks = activeDrinks.where((d) {
      if (_selectedCategory != 'ALL' && d.category != _selectedCategory) {
        return false;
      }
      if (normQ.isEmpty) return true;
      return DatabaseService.normalizeSearch(d.name).contains(normQ) ||
          DatabaseService.normalizeSearch(d.category).contains(normQ);
    }).toList();
    final sessionOrders = widget.db.sessionActiveOrders;
    final user = widget.db.currentUser;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Chọn Món Bán Nước (POS)'),
        actions: [
          AnimatedBuilder(
            animation: _printer,
            builder: (context, _) {
              final isWifi = _printer.config.connectionMode !=
                  PrinterConnectionMode.usb;
              return Padding(
                padding: const EdgeInsets.only(right: 4),
                child: ActionChip(
                  onPressed: _openPrinterConfigSheet,
                  avatar: Icon(
                    isWifi ? Icons.wifi : Icons.print,
                    size: 16,
                    color: _printer.connected
                        ? Colors.green.shade700
                        : Colors.grey.shade700,
                  ),
                  label: Text(
                    '${isWifi ? "Wi-Fi" : "USB"} ${_printer.config.paperSize}',
                    style: const TextStyle(fontSize: 11.5),
                  ),
                ),
              );
            },
          ),
          if (user != null)
            Padding(
              padding: const EdgeInsets.only(right: 4),
              child: Chip(
                avatar: Icon(
                  user.isAdmin ? Icons.admin_panel_settings : Icons.person,
                  size: 16,
                ),
                label: Text(
                  user.displayName,
                  style: const TextStyle(fontSize: 12),
                ),
              ),
            ),
          IconButton(
            tooltip: 'Đăng xuất',
            onPressed: () => widget.db.logout(),
            icon: const Icon(Icons.logout),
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
          if (sessionOrders.isNotEmpty)
            Container(
              margin: const EdgeInsets.fromLTRB(14, 10, 14, 0),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: Colors.teal.shade50,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: Colors.teal.shade200),
              ),
              child: Row(
                children: [
                  Icon(Icons.history, color: Colors.teal.shade700, size: 20),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Đơn vừa tạo trong phiên (${sessionOrders.length})',
                      style: const TextStyle(
                        fontWeight: FontWeight.w600,
                        fontSize: 13,
                      ),
                    ),
                  ),
                  FilledButton.tonal(
                    onPressed: _openSessionOrdersSheet,
                    child: const Text('Sửa / Đổi món'),
                  ),
                ],
              ),
            ),
          if (activeDrinks.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Card(
                    elevation: 0,
                    color: Colors.teal.shade50,
                    margin: const EdgeInsets.only(bottom: 8),
                    child: Padding(
                      padding: const EdgeInsets.all(10),
                      child: Column(
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: TextField(
                                  controller: _customerNameCtrl,
                                  onChanged: (_) => setState(_syncCustomerToCart),
                                  decoration: const InputDecoration(
                                    hintText:
                                        'Tên khách (giữ suốt 1 chu kỳ chọn nhiều món)...',
                                    prefixIcon: Icon(Icons.person_outline),
                                    isDense: true,
                                    filled: true,
                                    fillColor: Colors.white,
                                    border: OutlineInputBorder(),
                                  ),
                                ),
                              ),
                              if (_customerNameCtrl.text.isNotEmpty ||
                                  _cart.isNotEmpty) ...[
                                const SizedBox(width: 6),
                                TextButton(
                                  onPressed: _startNewCustomerCycle,
                                  child: const Text('Khách mới'),
                                ),
                              ],
                            ],
                          ),
                          const SizedBox(height: 6),
                          Row(
                            children: [
                              const Text(
                                'Thanh toán: ',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              Expanded(
                                child: ChoiceChip(
                                  label: const Text('Tiền mặt'),
                                  selected:
                                      _paymentMethod == PaymentMethod.cash,
                                  onSelected: (_) => setState(() {
                                    _paymentMethod = PaymentMethod.cash;
                                    _syncCustomerToCart();
                                  }),
                                ),
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: ChoiceChip(
                                  label: const Text('Chuyển khoản'),
                                  selected:
                                      _paymentMethod == PaymentMethod.transfer,
                                  onSelected: (_) => setState(() {
                                    _paymentMethod = PaymentMethod.transfer;
                                    _syncCustomerToCart();
                                  }),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                  TextField(
                    controller: _searchCtrl,
                    onChanged: (v) => setState(() => _searchQuery = v),
                    decoration: InputDecoration(
                      hintText: 'Tìm nhanh món nước (VD: bạc xỉu, matcha...)',
                      prefixIcon: const Icon(Icons.search),
                      suffixIcon: _searchQuery.isNotEmpty
                          ? IconButton(
                              onPressed: () {
                                _searchCtrl.clear();
                                setState(() => _searchQuery = '');
                              },
                              icon: const Icon(Icons.close),
                            )
                          : null,
                      isDense: true,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(999),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  SizedBox(
                    height: 36,
                    child: ListView(
                      scrollDirection: Axis.horizontal,
                      children: [
                        Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: ChoiceChip(
                            label: Text('Tất cả (${activeDrinks.length})'),
                            selected: _selectedCategory == 'ALL',
                            onSelected: (_) =>
                                setState(() => _selectedCategory = 'ALL'),
                          ),
                        ),
                        ...DatabaseService.menuCategories.map((cat) {
                          final cnt = activeDrinks
                              .where((d) => d.category == cat)
                              .length;
                          if (cnt == 0) return const SizedBox.shrink();
                          return Padding(
                            padding: const EdgeInsets.only(right: 6),
                            child: ChoiceChip(
                              label: Text('$cat ($cnt)'),
                              selected: _selectedCategory == cat,
                              onSelected: (_) =>
                                  setState(() => _selectedCategory = cat),
                            ),
                          );
                        }),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          Expanded(
            child: activeDrinks.isEmpty
                ? Center(
                    child: Text(
                      widget.db.isAdmin
                          ? 'Chưa có món nước nào.\nHãy sang tab "Thiết lập giá" để thêm món.'
                          : 'Chưa có món nước nào được thiết lập.\nVui lòng báo Quản lý (Admin) thêm thực đơn.',
                      textAlign: TextAlign.center,
                    ),
                  )
                : filteredDrinks.isEmpty
                    ? Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Text('Không tìm thấy món phù hợp.'),
                            const SizedBox(height: 8),
                            FilledButton.tonal(
                              onPressed: () {
                                _searchCtrl.clear();
                                setState(() {
                                  _searchQuery = '';
                                  _selectedCategory = 'ALL';
                                });
                              },
                              child: const Text('Xem tất cả món'),
                            ),
                          ],
                        ),
                      )
                    : GridView.builder(
                        padding: const EdgeInsets.all(14),
                        gridDelegate:
                            const SliverGridDelegateWithMaxCrossAxisExtent(
                          maxCrossAxisExtent: 220,
                          mainAxisSpacing: 12,
                          crossAxisSpacing: 12,
                          childAspectRatio: 1.0,
                        ),
                        itemCount: filteredDrinks.length,
                        itemBuilder: (context, index) {
                          final drink = filteredDrinks[index];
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
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceBetween,
                                  children: [
                                    Row(
                                      mainAxisAlignment:
                                          MainAxisAlignment.spaceBetween,
                                      children: [
                                        CircleAvatar(
                                          backgroundColor: Colors.teal.shade50,
                                          child: Icon(
                                            Icons.local_cafe_rounded,
                                            color: Colors.teal.shade700,
                                          ),
                                        ),
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 8,
                                            vertical: 3,
                                          ),
                                          decoration: BoxDecoration(
                                            color: Colors.teal.shade50,
                                            borderRadius:
                                                BorderRadius.circular(999),
                                          ),
                                          child: Text(
                                            drink.category,
                                            style: TextStyle(
                                              fontSize: 10.5,
                                              fontWeight: FontWeight.w700,
                                              color: Colors.teal.shade800,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                    Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          drink.name,
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            fontWeight: FontWeight.bold,
                                            fontSize: 14.5,
                                          ),
                                        ),
                                        const SizedBox(height: 6),
                                        Text(
                                          drink.sizeLExtra > 0
                                              ? 'M/L: ${_currencyFmt.format(drink.basePrice)}'
                                              : 'Giá: ${_currencyFmt.format(drink.basePrice)}',
                                          style: TextStyle(
                                            color: Colors.teal.shade800,
                                            fontWeight: FontWeight.w700,
                                            fontSize: 13.5,
                                          ),
                                        ),
                                        Text(
                                          drink.sizeLExtra > 0
                                              ? 'L/XL: +${_currencyFmt.format(drink.sizeLExtra)}'
                                              : '1 kích cỡ',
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
                  'Đơn đang chọn (${_cart.length} món • Chạm để sửa)',
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 14.5,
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
            constraints: const BoxConstraints(maxHeight: 132),
            child: ListView.builder(
              shrinkWrap: true,
              itemCount: _cart.length,
              itemBuilder: (context, idx) {
                final item = _cart[idx];
                return InkWell(
                  borderRadius: BorderRadius.circular(8),
                  onTap: () => _openEditCartItemSheet(idx),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      vertical: 4,
                      horizontal: 4,
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Flexible(
                                    child: Text(
                                      '${item.quantity}x ${item.drinkName} (${item.size})',
                                      style: const TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w600,
                                      ),
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                  const SizedBox(width: 4),
                                  Icon(
                                    Icons.edit_outlined,
                                    size: 14,
                                    color: Colors.teal.shade700,
                                  ),
                                ],
                              ),
                              Text(
                                item.optionsSummary,
                                style: TextStyle(
                                  fontSize: 11,
                                  color: Colors.grey.shade600,
                                ),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ],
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
                      final cust = _customerNameCtrl.text.trim();
                      final itemsToSave = _cart
                          .map((r) => r.copyWith(
                                customerName: cust,
                                paymentMethod: _paymentMethod,
                              ))
                          .toList();
                      await _saveRecordsToDatabase(itemsToSave);
                      if (mounted) _startNewCustomerCycle();
                    },
              icon: const Icon(Icons.check_circle_outline),
              label: Text(
                'Lưu Đơn & Kết Thúc Khách • ${_currencyFmt.format(_cartTotalAmount)}',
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
  final List<Drink> availableDrinks;
  final List<Topping> availableToppings;
  final NumberFormat currencyFmt;
  final String initialCustomerName;
  final String initialPaymentMethod;
  final SaleRecord? initialRecord;
  final void Function(String customerName, String paymentMethod)
      onCustomerChanged;
  final ValueChanged<SaleRecord> onSaveImmediately;
  final ValueChanged<SaleRecord> onAddToCart;
  final ValueChanged<SaleRecord>? onUpdateCartItem;
  final VoidCallback? onRemoveFromCart;
  final SaleRecord Function({
    required Drink drink,
    required String size,
    required String sugarLevel,
    required String iceLevel,
    required List<Topping> selectedToppings,
    required int quantity,
    String customerName,
    String paymentMethod,
  }) buildRecord;

  const _DrinkCustomizeSheet({
    required this.drink,
    this.availableDrinks = const [],
    required this.availableToppings,
    required this.currencyFmt,
    required this.initialCustomerName,
    required this.initialPaymentMethod,
    this.initialRecord,
    required this.onCustomerChanged,
    required this.onSaveImmediately,
    required this.onAddToCart,
    this.onUpdateCartItem,
    this.onRemoveFromCart,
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

  late Drink _selectedDrink;
  String _selectedSize = 'M';
  String _selectedSugar = '100%';
  String _selectedIce = 'Bình thường';
  final Set<String> _selectedToppingIds = {};
  int _quantity = 1;
  late final TextEditingController _sheetCustomerCtrl;
  late String _sheetPaymentMethod;

  bool get _isEditingCart => widget.initialRecord != null;

  @override
  void initState() {
    super.initState();
    _selectedDrink = widget.drink;
    _sheetCustomerCtrl =
        TextEditingController(text: widget.initialCustomerName);
    _sheetPaymentMethod = widget.initialPaymentMethod;
    final rec = widget.initialRecord;
    if (rec != null) {
      _selectedSize =
          (_selectedDrink.sizeLExtra > 0 && rec.size == 'L') ? 'L' : 'M';
      _selectedSugar = _sugarOptions.contains(rec.sugarLevel)
          ? rec.sugarLevel
          : _sugarOptions.first;
      _selectedIce = _iceOptions.contains(rec.iceLevel)
          ? rec.iceLevel
          : _iceOptions.first;
      _quantity = rec.quantity > 0 ? rec.quantity : 1;
      for (final top in widget.availableToppings) {
        if (rec.toppings.contains(top.name)) {
          _selectedToppingIds.add(top.id);
        }
      }
    }
  }

  @override
  void dispose() {
    _sheetCustomerCtrl.dispose();
    super.dispose();
  }

  List<Topping> get _chosenToppings => widget.availableToppings
      .where((t) => _selectedToppingIds.contains(t.id))
      .toList();

  int get _currentTotal => SaleRecord.calculateTotal(
        basePrice: _selectedDrink.basePrice,
        sizeLExtra: _selectedDrink.sizeLExtra,
        size: _selectedSize,
        toppingPrices: _chosenToppings.map((t) => t.price).toList(),
        quantity: _quantity,
      );

  SaleRecord _createRecord() {
    return widget.buildRecord(
      drink: _selectedDrink,
      size: _selectedSize,
      sugarLevel: _selectedSugar,
      iceLevel: _selectedIce,
      selectedToppings: _chosenToppings,
      quantity: _quantity,
      customerName: _sheetCustomerCtrl.text.trim(),
      paymentMethod: _sheetPaymentMethod,
    );
  }

  @override
  Widget build(BuildContext context) {
    final selectableDrinks = widget.availableDrinks.isNotEmpty
        ? widget.availableDrinks
        : [_selectedDrink];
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
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (_isEditingCart)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 4),
                          child: Chip(
                            label: const Text(
                              'SỬA MÓN TRONG GIỎ',
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            visualDensity: VisualDensity.compact,
                            backgroundColor: Colors.orange.shade50,
                          ),
                        ),
                      Text(
                        _selectedDrink.name,
                        style: const TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
            if (_isEditingCart && selectableDrinks.length > 1) ...[
              const SizedBox(height: 6),
              DropdownButtonFormField<String>(
                value: selectableDrinks.any((d) => d.id == _selectedDrink.id)
                    ? _selectedDrink.id
                    : selectableDrinks.first.id,
                decoration: const InputDecoration(
                  labelText: 'Đổi sang món khác (nếu cần)',
                  isDense: true,
                  border: OutlineInputBorder(),
                ),
                items: selectableDrinks
                    .map(
                      (d) => DropdownMenuItem(
                        value: d.id,
                        child: Text(
                          '${d.name} (${widget.currencyFmt.format(d.basePrice)})',
                        ),
                      ),
                    )
                    .toList(),
                onChanged: (nextId) {
                  if (nextId == null) return;
                  final nextDrink =
                      selectableDrinks.firstWhere((d) => d.id == nextId);
                  setState(() {
                    _selectedDrink = nextDrink;
                    if (_selectedDrink.sizeLExtra <= 0) {
                      _selectedSize = 'M';
                    }
                  });
                },
              ),
            ],
            const Divider(),
            const Text(
              '1. Chọn Size',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            if (_selectedDrink.sizeLExtra > 0)
              Row(
                children: [
                  Expanded(
                    child: ChoiceChip(
                      label: Text(
                        'Size vừa (${widget.currencyFmt.format(_selectedDrink.basePrice)})',
                      ),
                      selected: _selectedSize == 'M',
                      onSelected: (_) => setState(() => _selectedSize = 'M'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: ChoiceChip(
                      label: Text(
                        'Size lớn (+${widget.currencyFmt.format(_selectedDrink.sizeLExtra)})',
                      ),
                      selected: _selectedSize == 'L',
                      onSelected: (_) => setState(() => _selectedSize = 'L'),
                    ),
                  ),
                ],
              )
            else
              ChoiceChip(
                label: Text(
                  'Tiêu chuẩn (${widget.currencyFmt.format(_selectedDrink.basePrice)})',
                ),
                selected: true,
                onSelected: (_) {},
              ),
            const SizedBox(height: 14),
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
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  flex: 3,
                  child: TextField(
                    controller: _sheetCustomerCtrl,
                    onChanged: (v) =>
                        widget.onCustomerChanged(v, _sheetPaymentMethod),
                    decoration: const InputDecoration(
                      labelText: 'Tên khách',
                      isDense: true,
                      border: OutlineInputBorder(),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  flex: 2,
                  child: DropdownButtonFormField<String>(
                    value: _sheetPaymentMethod,
                    decoration: const InputDecoration(
                      labelText: 'Thanh toán',
                      isDense: true,
                      border: OutlineInputBorder(),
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
                      if (v == null) return;
                      setState(() => _sheetPaymentMethod = v);
                      widget.onCustomerChanged(_sheetCustomerCtrl.text, v);
                    },
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (_isEditingCart)
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.redAccent,
                        side: const BorderSide(color: Colors.redAccent),
                      ),
                      onPressed: widget.onRemoveFromCart,
                      icon: const Icon(Icons.delete_outline),
                      label: const Text('Xoá khỏi giỏ'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: () =>
                          widget.onUpdateCartItem?.call(_createRecord()),
                      icon: const Icon(Icons.check_circle_outline),
                      label: const Text('Cập nhật món'),
                    ),
                  ),
                ],
              )
            else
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
                      onPressed: () =>
                          widget.onSaveImmediately(_createRecord()),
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

class _PrinterConfigSheet extends StatefulWidget {
  final PrinterService printer;

  const _PrinterConfigSheet({required this.printer});

  @override
  State<_PrinterConfigSheet> createState() => _PrinterConfigSheetState();
}

class _PrinterConfigSheetState extends State<_PrinterConfigSheet> {
  late final TextEditingController _ipCtrl;
  late final TextEditingController _portCtrl;
  late final TextEditingController _dpiCtrl;
  late final TextEditingController _headWidthCtrl;
  late final TextEditingController _contentWMmCtrl;
  late final TextEditingController _contentHMmCtrl;
  late final TextEditingController _offsetMmCtrl;
  late final TextEditingController _feedMmCtrl;
  late final TextEditingController _gapMmCtrl;
  late final TextEditingController _speedCtrl;
  bool _testing = false;
  bool _editingSpecs = false;
  PrinterConnectionMode? _expandedMode;

  String _fmtMm(double v) =>
      v == v.roundToDouble() ? v.round().toString() : v.toString();

  @override
  void initState() {
    super.initState();
    final cfg = widget.printer.config;
    final geom = cfg.geometry;
    _ipCtrl = TextEditingController(text: cfg.lanIp);
    _portCtrl = TextEditingController(text: cfg.lanPort.toString());
    _dpiCtrl = TextEditingController(text: geom.dpi.toString());
    _headWidthCtrl = TextEditingController(text: _fmtMm(geom.headWidthMm));
    _contentWMmCtrl = TextEditingController(text: _fmtMm(geom.contentWMm));
    _contentHMmCtrl = TextEditingController(text: _fmtMm(geom.contentHMm));
    _offsetMmCtrl = TextEditingController(text: _fmtMm(geom.leftOffsetMm));
    _feedMmCtrl = TextEditingController(text: _fmtMm(geom.feedMm));
    _gapMmCtrl = TextEditingController(text: _fmtMm(geom.gapMm));
    _speedCtrl = TextEditingController(text: geom.maxSpeed);
  }

  void _syncSpecControllers(PaperGeometry geom) {
    _dpiCtrl.text = geom.dpi.toString();
    _headWidthCtrl.text = _fmtMm(geom.headWidthMm);
    _contentWMmCtrl.text = _fmtMm(geom.contentWMm);
    _contentHMmCtrl.text = _fmtMm(geom.contentHMm);
    _offsetMmCtrl.text = _fmtMm(geom.leftOffsetMm);
    _feedMmCtrl.text = _fmtMm(geom.feedMm);
    _gapMmCtrl.text = _fmtMm(geom.gapMm);
    _speedCtrl.text = geom.maxSpeed;
  }

  @override
  void dispose() {
    _ipCtrl.dispose();
    _portCtrl.dispose();
    _dpiCtrl.dispose();
    _headWidthCtrl.dispose();
    _contentWMmCtrl.dispose();
    _contentHMmCtrl.dispose();
    _offsetMmCtrl.dispose();
    _feedMmCtrl.dispose();
    _gapMmCtrl.dispose();
    _speedCtrl.dispose();
    super.dispose();
  }

  Future<void> _saveCustomSpecs() async {
    final cfg = widget.printer.config;
    final preset = PaperPreset.resolve(cfg.paperSize);
    final contentHMm =
        (double.tryParse(_contentHMmCtrl.text.trim()) ?? preset.contentHMm)
            .clamp(10.0, 150.0);
    final gapMm =
        (double.tryParse(_gapMmCtrl.text.trim()) ?? preset.defaultGapMm)
            .clamp(0.0, 20.0);
    final rawDef = preset.isLabel
        ? (preset.heightMm - contentHMm) + gapMm
        : preset.defaultFeedMm;
    final defaultFeedMm = preset.isLabel && rawDef < 2.0 ? 2.0 : rawDef;
    final feedMm =
        (double.tryParse(_feedMmCtrl.text.trim()) ?? defaultFeedMm)
            .clamp(0.0, 50.0);
    final useDefaultFeed = (feedMm - defaultFeedMm).abs() < 0.05;

    final nextSpecs = PrinterHardwareSpecs(
      dpi: (int.tryParse(_dpiCtrl.text.trim()) ?? 203).clamp(100, 600),
      headWidthMm:
          (double.tryParse(_headWidthCtrl.text.trim()) ?? 80).clamp(20, 120),
      contentWMm:
          (double.tryParse(_contentWMmCtrl.text.trim()) ?? preset.contentWMm)
              .clamp(15, 80),
      contentHMm: contentHMm,
      leftOffsetMm:
          (double.tryParse(_offsetMmCtrl.text.trim()) ?? preset.defaultLeftOffsetMm)
              .clamp(0, 35),
      feedMm: useDefaultFeed ? defaultFeedMm : feedMm,
      useDefaultFeed: useDefaultFeed,
      gapMm: gapMm,
      maxSpeed: _speedCtrl.text.trim().isNotEmpty
          ? _speedCtrl.text.trim()
          : '125 - 150 mm/s',
    );
    await widget.printer.updateConfig(cfg.copyWith(customSpecs: nextSpecs));
    if (mounted) {
      setState(() {
        _editingSpecs = false;
        _expandedMode = null;
      });
    }
  }

  Future<void> _applyConnectionAndCollapse() async {
    setState(() => _testing = true);
    final cfg = widget.printer.config;
    final parsedPort = int.tryParse(_portCtrl.text.trim()) ??
        (cfg.connectionMode == PrinterConnectionMode.lanDirect ? 9100 : 8090);
    await widget.printer.updateConfig(
      cfg.copyWith(
        lanIp: _ipCtrl.text.trim(),
        lanPort: parsedPort.clamp(1, 65535),
      ),
    );
    await widget.printer.checkStatus();
    if (mounted) {
      setState(() {
        _testing = false;
        _expandedMode = null;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            widget.printer.lastStatus.isNotEmpty
                ? widget.printer.lastStatus
                : (widget.printer.connected
                    ? 'Kết nối máy in thành công'
                    : 'Không kết nối được máy in'),
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    return AnimatedBuilder(
      animation: widget.printer,
      builder: (context, _) {
        final cfg = widget.printer.config;
        final geom = cfg.geometry;
        final ipChips = <String>{
          ...widget.printer.localLanIps,
          '192.168.1.86',
          'localhost',
        }.where((e) => e.isNotEmpty).toList();

        return Container(
          padding: EdgeInsets.fromLTRB(16, 16, 16, 16 + bottomInset),
          decoration: const BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      _editingSpecs
                          ? 'Điều Chỉnh Thông Số Máy In'
                          : 'Cấu Hình Máy In & Mạng LAN / Wi-Fi',
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.of(context).pop(),
                      icon: const Icon(Icons.close),
                    ),
                  ],
                ),
                if (_editingSpecs) ...[
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _dpiCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            labelText: 'Độ phân giải (DPI)',
                            isDense: true,
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: _headWidthCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            labelText: 'Khổ đầu in (mm)',
                            isDense: true,
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _contentWMmCtrl,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          decoration: const InputDecoration(
                            labelText: 'Vùng in Rộng (mm)',
                            isDense: true,
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: _contentHMmCtrl,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          decoration: const InputDecoration(
                            labelText: 'Vùng in Cao (mm)',
                            isDense: true,
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _offsetMmCtrl,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          decoration: const InputDecoration(
                            labelText: 'Lề trái (mm)',
                            isDense: true,
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: _feedMmCtrl,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          decoration: InputDecoration(
                            labelText: 'Bước đẩy (mm)',
                            suffixIcon: IconButton(
                              tooltip: 'Theo FEED mặc định máy in',
                              icon: const Icon(Icons.auto_fix_high, size: 18),
                              onPressed: () {
                                final defPreset =
                                    PaperPreset.resolve(cfg.paperSize);
                                final h = double.tryParse(
                                      _contentHMmCtrl.text.trim(),
                                    ) ??
                                    defPreset.contentHMm;
                                final g = double.tryParse(
                                      _gapMmCtrl.text.trim(),
                                    ) ??
                                    defPreset.defaultGapMm;
                                final raw = defPreset.isLabel
                                    ? (defPreset.heightMm - h) + g
                                    : defPreset.defaultFeedMm;
                                final defFeed =
                                    defPreset.isLabel && raw < 2 ? 2.0 : raw;
                                _feedMmCtrl.text = _fmtMm(defFeed);
                              },
                            ),
                            isDense: true,
                            border: const OutlineInputBorder(),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _gapMmCtrl,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          decoration: const InputDecoration(
                            labelText: 'Khe hở giữa 2 lần in (mm)',
                            isDense: true,
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: _speedCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Tốc độ in',
                            isDense: true,
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Bước đẩy theo FEED mặc định máy in (${_fmtMm(geom.defaultFeedMm)} mm • GS FF): ${PrinterHardwareSpecs.feedDescription}',
                    style: TextStyle(
                      fontSize: 11,
                      color: Colors.teal.shade800,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: FilledButton.icon(
                          onPressed: _saveCustomSpecs,
                          icon: const Icon(Icons.save),
                          label: const Text('Lưu thông số'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      OutlinedButton(
                        onPressed: () async {
                          await widget.printer.updateConfig(
                            cfg.copyWith(clearCustomSpecs: true),
                          );
                          _syncSpecControllers(
                            PaperGeometry.compute(cfg.paperSize),
                          );
                          if (mounted) {
                            setState(() {
                              _editingSpecs = false;
                              _expandedMode = null;
                            });
                          }
                        },
                        child: const Text('Mặc định'),
                      ),
                      TextButton(
                        onPressed: () => setState(() => _editingSpecs = false),
                        child: const Text('Huỷ'),
                      ),
                    ],
                  ),
                ] else ...[
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: widget.printer.connected
                          ? Colors.green.shade50
                          : Colors.orange.shade50,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: widget.printer.connected
                            ? Colors.green.shade200
                            : Colors.orange.shade200,
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              widget.printer.printerModel,
                              style:
                                  const TextStyle(fontWeight: FontWeight.bold),
                            ),
                            Row(
                              children: [
                                Text(
                                  widget.printer.connected
                                      ? 'ĐÃ KẾT NỐI'
                                      : 'CHƯA KẾT NỐI',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.bold,
                                    color: widget.printer.connected
                                        ? Colors.green.shade800
                                        : Colors.orange.shade900,
                                  ),
                                ),
                                const SizedBox(width: 6),
                                OutlinedButton(
                                  style: OutlinedButton.styleFrom(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 2,
                                    ),
                                    minimumSize: Size.zero,
                                    tapTargetSize:
                                        MaterialTapTargetSize.shrinkWrap,
                                  ),
                                  onPressed: () {
                                    _syncSpecControllers(geom);
                                    setState(() {
                                      _editingSpecs = true;
                                      _expandedMode = null;
                                    });
                                  },
                                  child: const Text(
                                    'Điều chỉnh',
                                    style: TextStyle(fontSize: 11),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Endpoint: ${cfg.endpointDisplay} • ${geom.preset.label}',
                          style: TextStyle(
                            fontSize: 11.5,
                            color: Colors.grey.shade800,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '${geom.dpi} × ${geom.dpi} DPI • Đầu in ${_fmtMm(geom.headWidthMm)} mm • Vùng in: ${_fmtMm(geom.contentWMm)}×${_fmtMm(geom.contentHMm)} mm • Lề: ${_fmtMm(geom.leftOffsetMm)} mm • Đẩy: ${_fmtMm(geom.feedMm)} mm${geom.useDefaultFeed ? ' (FEED mặc định)' : ''} • Khe: ${_fmtMm(geom.gapMm)} mm • Tốc độ: ${geom.maxSpeed}',
                          style: TextStyle(
                            fontSize: 11.5,
                            color: Colors.grey.shade800,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          PrinterHardwareSpecs.feedDescription,
                          style: TextStyle(
                            fontSize: 10.5,
                            color: Colors.grey.shade700,
                          ),
                        ),
                        if (widget.printer.lastStatus.isNotEmpty) ...[
                          const SizedBox(height: 4),
                          Text(
                            widget.printer.lastStatus,
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                              color: Colors.teal.shade800,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'Chế độ kết nối (Bấm vào để cấu hình)',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 8,
                    children: PrinterConnectionMode.values.map((mode) {
                      return ChoiceChip(
                        label: Text(mode.label),
                        selected: cfg.connectionMode == mode,
                        onSelected: (_) async {
                          final defaultPort =
                              mode == PrinterConnectionMode.lanDirect
                                  ? 9100
                                  : 8090;
                          _portCtrl.text = defaultPort.toString();
                          final collapse = cfg.connectionMode == mode &&
                              _expandedMode == mode;
                          setState(() {
                            _expandedMode = collapse ? null : mode;
                          });
                          await widget.printer.updateConfig(
                            cfg.copyWith(
                              connectionMode: mode,
                              lanPort: defaultPort,
                            ),
                          );
                          await widget.printer.checkStatus();
                        },
                      );
                    }).toList(),
                  ),
                  if (_expandedMode == PrinterConnectionMode.usb) ...[
                    const SizedBox(height: 8),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: Colors.teal.shade50,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: Colors.teal.shade200),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            r'Cổng USB: USB\VID_0FE6&PID_811E • Driver: Anviet RP3xx Series',
                            style: TextStyle(fontSize: 11.5),
                          ),
                          const SizedBox(height: 6),
                          SizedBox(
                            width: double.infinity,
                            child: FilledButton.tonalIcon(
                              onPressed: _testing
                                  ? null
                                  : _applyConnectionAndCollapse,
                              icon: const Icon(Icons.usb),
                              label: const Text('Kiểm tra & Lưu kết nối USB'),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ] else if (_expandedMode != null) ...[
                    const SizedBox(height: 8),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: Colors.teal.shade50,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: Colors.teal.shade200),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                flex: 2,
                                child: TextField(
                                  controller: _ipCtrl,
                                  decoration: const InputDecoration(
                                    labelText: 'IP Wi-Fi / Mạng LAN',
                                    hintText: '192.168.1.86',
                                    isDense: true,
                                    border: OutlineInputBorder(),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: TextField(
                                  controller: _portCtrl,
                                  keyboardType: TextInputType.number,
                                  decoration: const InputDecoration(
                                    labelText: 'Cổng',
                                    hintText: '8090',
                                    isDense: true,
                                    border: OutlineInputBorder(),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Wrap(
                            spacing: 6,
                            children: ipChips
                                .map(
                                  (ip) => ActionChip(
                                    label: Text(
                                      ip,
                                      style: const TextStyle(fontSize: 11),
                                    ),
                                    onPressed: () {
                                      _ipCtrl.text = ip;
                                      _applyConnectionAndCollapse();
                                    },
                                  ),
                                )
                                .toList(),
                          ),
                          const SizedBox(height: 6),
                          SizedBox(
                            width: double.infinity,
                            child: FilledButton.tonalIcon(
                              onPressed: _testing
                                  ? null
                                  : _applyConnectionAndCollapse,
                              icon: const Icon(Icons.wifi_tethering),
                              label: Text(
                                _testing
                                    ? 'Đang kiểm tra kết nối...'
                                    : (_expandedMode ==
                                            PrinterConnectionMode.lanDirect
                                        ? 'Kiểm tra & Lưu kết nối LAN 9100'
                                        : 'Kiểm tra & Lưu kết nối IP'),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String>(
                    value: cfg.paperSize,
                    decoration: const InputDecoration(
                      labelText: 'Kích thước giấy tiêu chuẩn (Mặc định máy)',
                      isDense: true,
                      border: OutlineInputBorder(),
                    ),
                    items: PaperPreset.all.values
                        .map(
                          (p) => DropdownMenuItem(
                            value: p.key,
                            child: Text(p.label),
                          ),
                        )
                        .toList(),
                    onChanged: (v) {
                      if (v == null) return;
                      final defPreset = PaperPreset.resolve(v);
                      final base = PaperGeometry.compute(
                        v,
                        customSpecs: cfg.customSpecs != null
                            ? PrinterHardwareSpecs(
                                dpi: geom.dpi,
                                headWidthMm: geom.headWidthMm,
                                contentWMm: defPreset.contentWMm,
                                contentHMm: defPreset.contentHMm,
                                leftOffsetMm: defPreset.defaultLeftOffsetMm,
                                feedMm: defPreset.defaultFeedMm,
                                useDefaultFeed: true,
                                gapMm: defPreset.defaultGapMm,
                                maxSpeed: geom.maxSpeed,
                              )
                            : null,
                      );
                      _syncSpecControllers(base);
                      widget.printer.updateConfig(
                        cfg.copyWith(
                          paperSize: v,
                          clearCustomSpecs: cfg.customSpecs == null,
                          customSpecs: cfg.customSpecs != null
                              ? PrinterHardwareSpecs(
                                  dpi: base.dpi,
                                  headWidthMm: base.headWidthMm,
                                  contentWMm: base.contentWMm,
                                  contentHMm: base.contentHMm,
                                  leftOffsetMm: base.leftOffsetMm,
                                  feedMm: base.feedMm,
                                  useDefaultFeed: true,
                                  gapMm: base.gapMm,
                                  maxSpeed: base.maxSpeed,
                                )
                              : null,
                        ),
                      );
                    },
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      ChoiceChip(
                        label: const Text('ESC/POS'),
                        selected: cfg.command == 'ESCPOS',
                        onSelected: (_) => widget.printer.updateConfig(
                          cfg.copyWith(command: 'ESCPOS'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      ChoiceChip(
                        label: const Text('TSPL'),
                        selected: cfg.command == 'TSPL',
                        onSelected: (_) => widget.printer.updateConfig(
                          cfg.copyWith(command: 'TSPL'),
                        ),
                      ),
                    ],
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Tự động in khi bấm Lưu đơn'),
                    value: cfg.autoPrint,
                    onChanged: (v) => widget.printer.updateConfig(
                      cfg.copyWith(autoPrint: v),
                    ),
                  ),
                  Row(
                    children: [
                      Expanded(
                        child: FilledButton.icon(
                          onPressed: () =>
                              widget.printer.testPrint(command: 'ESCPOS'),
                          icon: const Icon(Icons.print),
                          label: const Text('In Test ESC/POS'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () =>
                              widget.printer.testPrint(command: 'TSPL'),
                          icon: const Icon(Icons.print_outlined),
                          label: const Text('In Test TSPL'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.tonalIcon(
                      onPressed: widget.printer.feedLabel,
                      icon: const Icon(Icons.swap_horiz),
                      label: Text('Đẩy 1 tem (${cfg.paperSize})'),
                    ),
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}
