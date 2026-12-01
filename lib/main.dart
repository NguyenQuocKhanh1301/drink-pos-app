import 'package:flutter/material.dart';

import 'screens/login_screen.dart';
import 'screens/menu_price_screen.dart';
import 'screens/pos_order_screen.dart';
import 'screens/reports_screen.dart';
import 'screens/sales_history_screen.dart';
import 'screens/staff_accounts_screen.dart';
import 'services/database_service.dart';
import 'services/printer_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final dbService = DatabaseService();
  await dbService.initialize();
  await PrinterService.instance.initialize();
  PrinterService.instance.checkStatus();
  runApp(DrinkPosApp(dbService: dbService));
}

class DrinkPosApp extends StatelessWidget {
  final DatabaseService dbService;

  const DrinkPosApp({super.key, required this.dbService});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'POS Bán Nước',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.teal),
        useMaterial3: true,
      ),
      home: MainShellPage(db: dbService),
    );
  }
}

class MainShellPage extends StatefulWidget {
  final DatabaseService db;

  const MainShellPage({super.key, required this.db});

  @override
  State<MainShellPage> createState() => _MainShellPageState();
}

class _MainShellPageState extends State<MainShellPage> {
  int _currentIndex = 0;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.db,
      builder: (context, _) {
        if (!widget.db.isLoggedIn) {
          return LoginScreen(db: widget.db);
        }

        // Nhân viên: truy cập Chọn món (POS) và Lịch sử DB (chỉ xem & in, không sửa/xoá)
        if (!widget.db.isAdmin) {
          final staffPages = [
            PosOrderScreen(db: widget.db),
            SalesHistoryScreen(db: widget.db),
          ];
          final safeStaffIdx = _currentIndex == 1 ? 1 : 0;
          return Scaffold(
            body: staffPages[safeStaffIdx],
            bottomNavigationBar: NavigationBar(
              selectedIndex: safeStaffIdx,
              onDestinationSelected: (idx) {
                setState(() => _currentIndex = idx == 1 ? 1 : 0);
              },
              destinations: [
                const NavigationDestination(
                  icon: Icon(Icons.point_of_sale_outlined),
                  selectedIcon: Icon(Icons.point_of_sale),
                  label: 'Chọn món',
                ),
                NavigationDestination(
                  icon: Badge(
                    isLabelVisible: widget.db.salesRecords.isNotEmpty,
                    label: Text('${widget.db.salesRecords.length}'),
                    child: const Icon(Icons.receipt_long_outlined),
                  ),
                  selectedIcon: const Icon(Icons.receipt_long),
                  label: 'Lịch sử DB',
                ),
              ],
            ),
          );
        }

        // Admin: toàn quyền 5 tab
        final pages = [
          PosOrderScreen(db: widget.db),
          MenuPriceScreen(db: widget.db),
          SalesHistoryScreen(db: widget.db),
          ReportsScreen(db: widget.db),
          StaffAccountsScreen(db: widget.db),
        ];

        final safeIndex = _currentIndex.clamp(0, pages.length - 1);

        return Scaffold(
          body: pages[safeIndex],
          bottomNavigationBar: NavigationBar(
            selectedIndex: safeIndex,
            onDestinationSelected: (idx) {
              setState(() => _currentIndex = idx);
            },
            destinations: [
              const NavigationDestination(
                icon: Icon(Icons.point_of_sale_outlined),
                selectedIcon: Icon(Icons.point_of_sale),
                label: 'Chọn món',
              ),
              const NavigationDestination(
                icon: Icon(Icons.price_change_outlined),
                selectedIcon: Icon(Icons.price_change),
                label: 'Giá món',
              ),
              NavigationDestination(
                icon: Badge(
                  isLabelVisible: widget.db.salesRecords.isNotEmpty,
                  label: Text('${widget.db.salesRecords.length}'),
                  child: const Icon(Icons.receipt_long_outlined),
                ),
                selectedIcon: const Icon(Icons.receipt_long),
                label: 'Lịch sử DB',
              ),
              const NavigationDestination(
                icon: Icon(Icons.bar_chart_outlined),
                selectedIcon: Icon(Icons.bar_chart),
                label: 'Báo cáo',
              ),
              const NavigationDestination(
                icon: Icon(Icons.group_outlined),
                selectedIcon: Icon(Icons.group),
                label: 'Nhân viên',
              ),
            ],
          ),
        );
      },
    );
  }
}
