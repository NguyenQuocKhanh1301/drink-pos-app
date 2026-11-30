import 'package:flutter/material.dart';

import '../services/database_service.dart';

class StaffAccountsScreen extends StatefulWidget {
  final DatabaseService db;

  const StaffAccountsScreen({super.key, required this.db});

  @override
  State<StaffAccountsScreen> createState() => _StaffAccountsScreenState();
}

class _StaffAccountsScreenState extends State<StaffAccountsScreen> {
  Future<void> _showCreateStaffDialog() async {
    final displayNameCtrl = TextEditingController();
    final usernameCtrl = TextEditingController();
    final passwordCtrl = TextEditingController();
    String? errorMsg;

    await showDialog<void>(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            return AlertDialog(
              title: const Text('Tạo Tài Khoản Nhân Viên'),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextField(
                      controller: displayNameCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Tên nhân viên',
                        hintText: 'VD: Nguyễn Văn A',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: usernameCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Tên đăng nhập',
                        hintText: 'VD: nv01',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: passwordCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Mật khẩu',
                        hintText: 'VD: 123456',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    if (errorMsg != null) ...[
                      const SizedBox(height: 10),
                      Text(
                        errorMsg!,
                        style: const TextStyle(
                          color: Colors.redAccent,
                          fontSize: 12.5,
                        ),
                      ),
                    ],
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
                    final err = await widget.db.createStaffUser(
                      username: usernameCtrl.text,
                      password: passwordCtrl.text,
                      displayName: displayNameCtrl.text,
                    );
                    if (err != null) {
                      setDialogState(() => errorMsg = err);
                      return;
                    }
                    if (!ctx.mounted) return;
                    Navigator.of(ctx).pop();
                    if (!mounted) return;
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('Đã tạo tài khoản nhân viên thành công'),
                      ),
                    );
                  },
                  child: const Text('Tạo tài khoản'),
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
    final users = widget.db.users;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Quản Lý Tài Khoản Nhân Viên'),
        actions: [
          IconButton(
            tooltip: 'Đăng xuất',
            onPressed: () => widget.db.logout(),
            icon: const Icon(Icons.logout),
          ),
        ],
      ),
      body: Column(
        children: [
          Container(
            width: double.infinity,
            margin: const EdgeInsets.fromLTRB(14, 14, 14, 6),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Colors.teal.shade50,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: Colors.teal.shade200),
            ),
            child: const Text(
              'Phân quyền: Tài khoản Nhân viên chỉ dùng được màn hình Chọn món & Sửa/Huỷ đơn vừa tạo (có lý do), hoàn toàn không xem được Lịch sử DB, Báo cáo hay Giá.',
              style: TextStyle(fontSize: 12.5),
            ),
          ),
          Expanded(
            child: ListView.separated(
              padding: const EdgeInsets.all(14),
              itemCount: users.length,
              separatorBuilder: (_, __) => const SizedBox(height: 8),
              itemBuilder: (context, idx) {
                final user = users[idx];
                return Card(
                  child: ListTile(
                    leading: CircleAvatar(
                      backgroundColor: user.isAdmin
                          ? Colors.teal.shade100
                          : Colors.orange.shade50,
                      child: Icon(
                        user.isAdmin ? Icons.admin_panel_settings : Icons.person,
                        color: user.isAdmin
                            ? Colors.teal.shade800
                            : Colors.orange.shade800,
                      ),
                    ),
                    title: Text(
                      user.displayName,
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        decoration:
                            user.isActive ? null : TextDecoration.lineThrough,
                      ),
                    ),
                    subtitle: Text(
                      '${user.isAdmin ? "Admin (Toàn quyền)" : "Nhân viên (Ẩn DB)"}  •  @${user.username}',
                    ),
                    trailing: user.isAdmin
                        ? const Chip(label: Text('Admin'))
                        : Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Switch(
                                value: user.isActive,
                                onChanged: (_) =>
                                    widget.db.toggleUserActive(user.id),
                              ),
                              IconButton(
                                tooltip: 'Xoá tài khoản',
                                icon: const Icon(
                                  Icons.delete_outline,
                                  color: Colors.redAccent,
                                ),
                                onPressed: () => widget.db.deleteUser(user.id),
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
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _showCreateStaffDialog,
        icon: const Icon(Icons.person_add),
        label: const Text('Tạo nhân viên'),
      ),
    );
  }
}
