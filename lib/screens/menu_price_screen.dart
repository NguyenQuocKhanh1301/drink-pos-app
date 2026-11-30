import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../models/drink.dart';
import '../models/topping.dart';
import '../services/database_service.dart';

class MenuPriceScreen extends StatefulWidget {
  final DatabaseService db;

  const MenuPriceScreen({super.key, required this.db});

  @override
  State<MenuPriceScreen> createState() => _MenuPriceScreenState();
}

class _MenuPriceScreenState extends State<MenuPriceScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;
  final NumberFormat _currencyFmt =
      NumberFormat.currency(locale: 'vi_VN', symbol: '₫', decimalDigits: 0);

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  Future<void> _showDrinkDialog({Drink? existing}) async {
    final categories = [...DatabaseService.menuCategories, 'Khác'];
    String selectedCategory = existing?.category ?? categories.first;
    if (!categories.contains(selectedCategory)) {
      categories.add(selectedCategory);
    }
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    final basePriceCtrl = TextEditingController(
      text: existing != null ? existing.basePrice.toString() : '25000',
    );
    final sizeLExtraCtrl = TextEditingController(
      text: existing != null ? existing.sizeLExtra.toString() : '5000',
    );
    bool isActive = existing?.isActive ?? true;

    await showDialog<void>(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            return AlertDialog(
              title: Text(
                existing == null ? 'Thêm Món Nước Mới' : 'Thiết Lập Giá Món',
              ),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    DropdownButtonFormField<String>(
                      value: selectedCategory,
                      decoration: const InputDecoration(
                        labelText: 'Danh mục',
                        border: OutlineInputBorder(),
                      ),
                      items: categories
                          .map(
                            (c) => DropdownMenuItem(value: c, child: Text(c)),
                          )
                          .toList(),
                      onChanged: (v) {
                        if (v != null) setDialogState(() => selectedCategory = v);
                      },
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: nameCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Tên món nước',
                        hintText: 'VD: Trà sữa Ô Long',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: basePriceCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Giá tiền Size M (VNĐ)',
                        hintText: 'VD: 25000',
                        suffixText: '₫',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: sizeLExtraCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Phụ thu Size L (+VNĐ)',
                        hintText: 'VD: 5000',
                        suffixText: '₫',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 8),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Đang mở bán'),
                      value: isActive,
                      onChanged: (v) => setDialogState(() => isActive = v),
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
                    final basePrice = int.tryParse(basePriceCtrl.text.trim());
                    final sizeLExtra =
                        int.tryParse(sizeLExtraCtrl.text.trim()) ?? 0;

                    if (name.isEmpty || basePrice == null || basePrice < 0) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text('Vui lòng nhập tên món và giá hợp lệ'),
                        ),
                      );
                      return;
                    }

                    Navigator.of(ctx).pop();
                    await widget.db.upsertDrink(
                      id: existing?.id,
                      category: selectedCategory,
                      name: name,
                      basePrice: basePrice,
                      sizeLExtra: sizeLExtra,
                      isActive: isActive,
                    );
                  },
                  child: const Text('Lưu Giá'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  Future<void> _showToppingDialog({Topping? existing}) async {
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    final priceCtrl = TextEditingController(
      text: existing != null ? existing.price.toString() : '5000',
    );
    bool isActive = existing?.isActive ?? true;

    await showDialog<void>(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            return AlertDialog(
              title: Text(
                existing == null ? 'Thêm Topping Mới' : 'Thiết Lập Giá Topping',
              ),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: nameCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Tên Topping',
                      hintText: 'VD: Trân châu hoàng kim',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: priceCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Giá tiền cộng thêm (VNĐ)',
                      suffixText: '₫',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 8),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Đang phục vụ'),
                    value: isActive,
                    onChanged: (v) => setDialogState(() => isActive = v),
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
                    final price = int.tryParse(priceCtrl.text.trim());
                    if (name.isEmpty || price == null || price < 0) return;

                    Navigator.of(ctx).pop();
                    await widget.db.upsertTopping(
                      id: existing?.id,
                      name: name,
                      price: price,
                      isActive: isActive,
                    );
                  },
                  child: const Text('Lưu Topping'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final drinks = widget.db.drinks;
    final toppings = widget.db.toppings;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Thiết Lập Thực Đơn & Giá Tiền'),
        bottom: TabBar(
          controller: _tabController,
          tabs: [
            Tab(text: 'Món nước (${drinks.length})'),
            Tab(text: 'Topping (${toppings.length})'),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tabController,
        children: [
          // Tab 1: Danh sách món nước & giá tiền
          ListView.separated(
            padding: const EdgeInsets.all(14),
            itemCount: drinks.length,
            separatorBuilder: (_, __) => const SizedBox(height: 8),
            itemBuilder: (context, index) {
              final drink = drinks[index];
              return Card(
                child: ListTile(
                  leading: CircleAvatar(
                    backgroundColor: drink.isActive
                        ? Colors.teal.shade50
                        : Colors.grey.shade200,
                    child: Icon(
                      Icons.local_drink,
                      color: drink.isActive ? Colors.teal : Colors.grey,
                    ),
                  ),
                  title: Text(
                    drink.name,
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      decoration:
                          drink.isActive ? null : TextDecoration.lineThrough,
                    ),
                  ),
                  subtitle: Text(
                    '${drink.category}  •  ${drink.sizeLExtra > 0 ? 'Size M/L: ${_currencyFmt.format(drink.basePrice)} • L/XL: +${_currencyFmt.format(drink.sizeLExtra)}' : 'Giá: ${_currencyFmt.format(drink.basePrice)}'}',
                  ),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        tooltip: 'Sửa giá',
                        icon: const Icon(Icons.edit_outlined),
                        onPressed: () => _showDrinkDialog(existing: drink),
                      ),
                      IconButton(
                        tooltip: 'Xoá món',
                        icon: const Icon(
                          Icons.delete_outline,
                          color: Colors.redAccent,
                        ),
                        onPressed: () => widget.db.deleteDrink(drink.id),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),

          // Tab 2: Danh sách Topping & giá tiền
          ListView.separated(
            padding: const EdgeInsets.all(14),
            itemCount: toppings.length,
            separatorBuilder: (_, __) => const SizedBox(height: 8),
            itemBuilder: (context, index) {
              final topping = toppings[index];
              return Card(
                child: ListTile(
                  leading: CircleAvatar(
                    backgroundColor: Colors.orange.shade50,
                    child: Icon(
                      Icons.add_circle_outline,
                      color: Colors.orange.shade800,
                    ),
                  ),
                  title: Text(
                    topping.name,
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                  subtitle: Text(
                    'Giá thêm: +${_currencyFmt.format(topping.price)}',
                  ),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        icon: const Icon(Icons.edit_outlined),
                        onPressed: () => _showToppingDialog(existing: topping),
                      ),
                      IconButton(
                        icon: const Icon(
                          Icons.delete_outline,
                          color: Colors.redAccent,
                        ),
                        onPressed: () => widget.db.deleteTopping(topping.id),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () {
          if (_tabController.index == 0) {
            _showDrinkDialog();
          } else {
            _showToppingDialog();
          }
        },
        icon: const Icon(Icons.add),
        label: const Text('Thêm mới'),
      ),
    );
  }
}
