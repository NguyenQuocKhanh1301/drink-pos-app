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
    String selectedRole = 'staff';
    String? errorMsg;

    await showDialog<void>(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            return AlertDialog(
              title: const Text('Tạo Tài Khoản Mới'),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextField(
                      controller: displayNameCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Tên hiển thị',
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
                        hintText: 'Nhập mật khẩu',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      value: selectedRole,
                      decoration: const InputDecoration(
                        labelText: 'Phân quyền tài khoản',
                        border: OutlineInputBorder(),
                      ),
                      items: const [
                        DropdownMenuItem(
                          value: 'staff',
                          child: Text('Nhân viên (Chọn món & Xem/In DB)'),
                        ),
                        DropdownMenuItem(
                          value: 'admin',
                          child: Text('Admin (Toàn quyền quản trị)'),
                        ),
                      ],
                      onChanged: (val) {
                        if (val != null) {
                          setDialogState(() => selectedRole = val);
                        }
                      },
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
                      role: selectedRole,
                    );
                    if (err != null) {
                      setDialogState(() => errorMsg = err);
                      return;
                    }
                    if (!ctx.mounted) return;
                    Navigator.of(ctx).pop();
                    if (!mounted) return;
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(
                          'Đã tạo tài khoản ${selectedRole == 'admin' ? 'Admin' : 'Nhân viên'} thành công',
                        ),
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
    final currentUserId = widget.db.currentUser?.id;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Quản Lý Tài Khoản & Phân Quyền'),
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
              'Phân quyền: Admin có thể tạo tài khoản và phân quyền Admin (toàn quyền quản trị) hoặc Nhân viên (gọi món, sửa/huỷ đơn trong phiên & xem/in Lịch sử DB).',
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
                final isRoot = user.username.toLowerCase() == 'admin';
                final isSelf = currentUserId != null && user.id == currentUserId;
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
                      '${user.isAdmin ? "Admin (Toàn quyền)" : "Nhân viên (Xem & In DB)"}  •  @${user.username}',
                    ),
                    trailing: isRoot
                        ? const Chip(label: Text('Admin gốc'))
                        : Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              DropdownButton<String>(
                                value: user.isAdmin ? 'admin' : 'staff',
                                underline: const SizedBox.shrink(),
                                items: const [
                                  DropdownMenuItem(
                                    value: 'staff',
                                    child: Text('Nhân viên', style: TextStyle(fontSize: 12.5)),
                                  ),
                                  DropdownMenuItem(
                                    value: 'admin',
                                    child: Text('Admin', style: TextStyle(fontSize: 12.5)),
                                  ),
                                ],
                                onChanged: isSelf
                                    ? null
                                    : (val) {
                                        if (val != null) {
                                          widget.db.updateUserRole(user.id, val);
                                        }
                                      },
                              ),
                              if (!isSelf) ...[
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
        label: const Text('Tạo tài khoản'),
      ),
    );
  }
}
