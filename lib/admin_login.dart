import 'package:flutter/material.dart';

import 'admin_home.dart';
import 'util.dart';

/// บัญชีสำหรับอาจารย์ตรวจงาน (สร้างไว้ใน Supabase > Authentication และอยู่ในตาราง admins)
const teacherEmail = 'teacher@phonebill.test';

class AdminLoginPage extends StatefulWidget {
  const AdminLoginPage({super.key});

  @override
  State<AdminLoginPage> createState() => _AdminLoginPageState();
}

class _AdminLoginPageState extends State<AdminLoginPage> {
  final _email = TextEditingController();
  final _pass = TextEditingController();
  bool _loading = false;
  String? _error;

  Future<void> _login() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      await db.auth.signInWithPassword(email: _email.text.trim(), password: _pass.text);
      final isAdmin = await db.rpc('is_admin');
      if (isAdmin != true) {
        await db.auth.signOut();
        setState(() => _error = 'บัญชีนี้ไม่ใช่ผู้ดูแลระบบ');
        return;
      }
      if (!mounted) return;
      Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => const AdminHome()));
    } catch (e) {
      setState(() => _error = e.toString().contains('Invalid login')
          ? 'อีเมลหรือรหัสผ่านไม่ถูกต้อง'
          : errorText(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('เข้าสู่ระบบผู้ดูแล')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 400),
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.all(24),
            children: [
              Icon(Icons.admin_panel_settings, size: 64, color: Theme.of(context).colorScheme.primary),
              const SizedBox(height: 16),
              TextField(
                controller: _email,
                keyboardType: TextInputType.emailAddress,
                autofillHints: const [AutofillHints.email],
                decoration: const InputDecoration(labelText: 'อีเมล', prefixIcon: Icon(Icons.email_outlined)),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _pass,
                obscureText: true,
                decoration: const InputDecoration(labelText: 'รหัสผ่าน', prefixIcon: Icon(Icons.lock_outline)),
                onSubmitted: (_) => _login(),
              ),
              if (_error != null) ...[
                const SizedBox(height: 12),
                Text(_error!, style: TextStyle(color: Colors.red.shade700)),
              ],
              const SizedBox(height: 20),
              FilledButton(
                onPressed: _loading ? null : _login,
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Text(_loading ? 'กำลังเข้าสู่ระบบ...' : 'เข้าสู่ระบบ'),
                ),
              ),
              const SizedBox(height: 24),
              Card(
                color: Theme.of(context).colorScheme.secondaryContainer,
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    const Text('สำหรับอาจารย์ / ผู้ตรวจงาน', style: TextStyle(fontWeight: FontWeight.bold)),
                    const SizedBox(height: 4),
                    const Text('ใช้บัญชีผู้ตรวจ $teacherEmail\nรหัสผ่านแจ้งไว้ในงานที่ส่ง'),
                    const SizedBox(height: 8),
                    OutlinedButton.icon(
                      onPressed: () => setState(() {
                        _email.text = teacherEmail;
                        _error = null;
                      }),
                      icon: const Icon(Icons.school_outlined),
                      label: const Text('ใส่อีเมลผู้ตรวจ'),
                    ),
                  ]),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
