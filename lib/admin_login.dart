import 'package:flutter/material.dart';

import 'admin_home.dart';
import 'util.dart';

/// เข้าสู่ระบบผู้ดูแลด้วยรหัสอย่างเดียว (ไม่ต้องใช้อีเมล)
/// ครั้งแรกที่ยังไม่มีรหัส จะเป็นหน้าตั้งรหัสผู้ดูแล
class AdminLoginPage extends StatefulWidget {
  const AdminLoginPage({super.key});

  @override
  State<AdminLoginPage> createState() => _AdminLoginPageState();
}

class _AdminLoginPageState extends State<AdminLoginPage> {
  final _code = TextEditingController();
  final _confirm = TextEditingController();
  bool? _hasCode; // null = กำลังตรวจ
  bool _loading = false;
  bool _show = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _checkStatus();
  }

  Future<void> _checkStatus() async {
    try {
      final res = Map<String, dynamic>.from(await db.rpc('admin_status') as Map);
      setState(() => _hasCode = res['has_code'] == true);
    } catch (e) {
      setState(() {
        _hasCode = true;
        _error = 'เชื่อมต่อไม่สำเร็จ: ${errorText(e)}';
      });
    }
  }

  void _enter(String code) {
    AdminSession.code = code;
    Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => const AdminHome()));
  }

  Future<void> _login() async {
    final code = _code.text;
    if (code.isEmpty) {
      setState(() => _error = 'กรุณาใส่รหัสผู้ดูแล');
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final res = Map<String, dynamic>.from(await db.rpc('admin_login', params: {'p_code': code}) as Map);
      if (!mounted) return;
      if (res['ok'] == true) {
        _enter(code);
      } else {
        setState(() => _error = res['locked'] == true
            ? 'ใส่รหัสผิดหลายครั้งเกินไป กรุณารอ 10 นาทีแล้วลองใหม่'
            : 'รหัสผู้ดูแลไม่ถูกต้อง');
      }
    } catch (e) {
      setState(() => _error = errorText(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _setup() async {
    final code = _code.text;
    if (code.length < 6) {
      setState(() => _error = 'รหัสต้องมีอย่างน้อย 6 ตัวอักษร');
      return;
    }
    if (code != _confirm.text) {
      setState(() => _error = 'รหัสทั้งสองช่องไม่ตรงกัน');
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      await db.rpc('admin_setup', params: {'p_code': code});
      if (!mounted) return;
      showMsg(context, 'ตั้งรหัสผู้ดูแลแล้ว');
      _enter(code);
    } catch (e) {
      setState(() => _error = errorText(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final setup = _hasCode == false;
    return Scaffold(
      appBar: AppBar(title: Text(setup ? 'ตั้งรหัสผู้ดูแล' : 'เข้าสู่ระบบผู้ดูแล')),
      body: _hasCode == null
          ? const Center(child: CircularProgressIndicator())
          : Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 400),
                child: ListView(
                  shrinkWrap: true,
                  padding: const EdgeInsets.all(24),
                  children: [
                    Icon(setup ? Icons.key : Icons.admin_panel_settings,
                        size: 64, color: Theme.of(context).colorScheme.primary),
                    const SizedBox(height: 12),
                    Text(
                      setup
                          ? 'ยังไม่มีรหัสผู้ดูแล ตั้งรหัสสำหรับเข้าหน้า Admin (อย่างน้อย 6 ตัวอักษร)'
                          : 'ใส่รหัสผู้ดูแลเพื่อจัดการลูกค้าและบิล',
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 16),
                    TextField(
                      controller: _code,
                      obscureText: !_show,
                      autofocus: true,
                      decoration: InputDecoration(
                        labelText: setup ? 'รหัสใหม่' : 'รหัสผู้ดูแล',
                        prefixIcon: const Icon(Icons.lock_outline),
                        suffixIcon: IconButton(
                          tooltip: _show ? 'ซ่อนรหัส' : 'แสดงรหัส',
                          icon: Icon(_show ? Icons.visibility_off : Icons.visibility),
                          onPressed: () => setState(() => _show = !_show),
                        ),
                      ),
                      onSubmitted: (_) {
                        if (!setup) _login();
                      },
                    ),
                    if (setup) ...[
                      const SizedBox(height: 12),
                      TextField(
                        controller: _confirm,
                        obscureText: !_show,
                        decoration: const InputDecoration(labelText: 'ยืนยันรหัสใหม่', prefixIcon: Icon(Icons.lock_outline)),
                        onSubmitted: (_) => _setup(),
                      ),
                    ],
                    if (_error != null) ...[
                      const SizedBox(height: 12),
                      Text(_error!, style: TextStyle(color: Colors.red.shade700)),
                    ],
                    const SizedBox(height: 20),
                    FilledButton(
                      onPressed: _loading ? null : (setup ? _setup : _login),
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Text(_loading ? 'กำลังตรวจสอบ...' : (setup ? 'ตั้งรหัสและเข้าสู่ระบบ' : 'เข้าสู่ระบบ')),
                      ),
                    ),
                    if (!setup) ...[
                      const SizedBox(height: 16),
                      const Text('สำหรับอาจารย์ / ผู้ตรวจงาน: ใช้รหัสผู้ดูแลที่แจ้งไว้ในงานที่ส่ง',
                          textAlign: TextAlign.center, style: TextStyle(fontSize: 13, color: Colors.black54)),
                    ],
                  ],
                ),
              ),
            ),
    );
  }
}
