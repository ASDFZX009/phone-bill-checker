import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

SupabaseClient get db => Supabase.instance.client;

/// รหัสผู้ดูแลที่ใส่ตอนเข้าสู่ระบบ (เก็บในหน่วยความจำเท่านั้น ปิดแอป/รีเฟรชแล้วต้องใส่ใหม่)
class AdminSession {
  static String? code;
  static bool get loggedIn => code != null;
}

/// เรียกฟังก์ชัน admin ในฐานข้อมูล โดยแนบรหัสผู้ดูแลไปทุกครั้ง
Future<dynamic> adminRpc(String fn, [Map<String, dynamic> params = const {}]) =>
    db.rpc(fn, params: {'p_code': AdminSession.code, ...params});

List<Map<String, dynamic>> asRows(dynamic res) =>
    (res as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();

const thaiMonthsFull = [
  'มกราคม', 'กุมภาพันธ์', 'มีนาคม', 'เมษายน', 'พฤษภาคม', 'มิถุนายน',
  'กรกฎาคม', 'สิงหาคม', 'กันยายน', 'ตุลาคม', 'พฤศจิกายน', 'ธันวาคม',
];
const thaiMonthsShort = [
  'ม.ค.', 'ก.พ.', 'มี.ค.', 'เม.ย.', 'พ.ค.', 'มิ.ย.',
  'ก.ค.', 'ส.ค.', 'ก.ย.', 'ต.ค.', 'พ.ย.', 'ธ.ค.',
];

/// "พฤศจิกายน 2569"
String monthLabel(DateTime d) => '${thaiMonthsFull[d.month - 1]} ${d.year + 543}';

/// "ก.ย. 69"
String monthShort(DateTime d) => '${thaiMonthsShort[d.month - 1]} ${(d.year + 543) % 100}';

/// "15 ธ.ค. 69"
String dateLabel(DateTime d) => '${d.day} ${thaiMonthsShort[d.month - 1]} ${(d.year + 543) % 100}';

/// "1,918.00"
String money(num v) {
  final fixed = v.toStringAsFixed(2);
  final parts = fixed.split('.');
  final digits = parts[0].replaceAll('-', '');
  final buf = StringBuffer();
  for (int i = 0; i < digits.length; i++) {
    if (i > 0 && (digits.length - i) % 3 == 0) buf.write(',');
    buf.write(digits[i]);
  }
  return '${v < 0 ? '-' : ''}$buf.${parts[1]}';
}

/// "081-000-0004"
String phoneLabel(String p) =>
    p.length == 10 ? '${p.substring(0, 3)}-${p.substring(3, 6)}-${p.substring(6)}' : p;

String onlyDigits(String s) => s.replaceAll(RegExp(r'[^0-9]'), '');

DateTime today() {
  final n = DateTime.now();
  return DateTime(n.year, n.month, n.day);
}

/// วันที่รูปแบบ yyyy-mm-dd สำหรับส่งเข้าฐานข้อมูล
String isoDate(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

class Bill {
  final int id;
  final String phone;
  final DateTime billMonth;
  final double amount;
  final DateTime dueDate;
  final DateTime? paidAt;
  final String? customerName;

  Bill({
    required this.id,
    required this.phone,
    required this.billMonth,
    required this.amount,
    required this.dueDate,
    this.paidAt,
    this.customerName,
  });

  bool get paid => paidAt != null;
  bool get overdue => !paid && today().isAfter(dueDate);

  factory Bill.fromJson(Map<String, dynamic> j, {String? phone}) {
    final cust = j['customers'];
    return Bill(
      id: (j['id'] as num).toInt(),
      phone: (j['phone'] ?? phone ?? '') as String,
      billMonth: DateTime.parse(j['bill_month'] as String),
      amount: (j['amount'] as num).toDouble(),
      dueDate: DateTime.parse(j['due_date'] as String),
      paidAt: j['paid_at'] == null ? null : DateTime.parse(j['paid_at'] as String).toLocal(),
      customerName: cust is Map ? cust['name'] as String? : null,
    );
  }
}

class Customer {
  final String phone;
  final String name;
  final String package;
  final double monthlyFee;

  Customer({required this.phone, required this.name, required this.package, required this.monthlyFee});

  factory Customer.fromJson(Map<String, dynamic> j) => Customer(
        phone: j['phone'] as String,
        name: j['name'] as String,
        package: (j['package'] ?? '') as String,
        monthlyFee: (j['monthly_fee'] as num).toDouble(),
      );
}

/// รายการเดือนล่าสุดสำหรับเลือก (เดือนถัดไป + ย้อนหลัง 11 เดือน)
List<DateTime> recentMonths() {
  final n = DateTime.now();
  return List.generate(13, (i) => DateTime(n.year, n.month + 1 - i, 1));
}

void showMsg(BuildContext context, String msg, {bool error = false}) {
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(
    content: Text(msg),
    backgroundColor: error ? Colors.red.shade700 : null,
  ));
}

String errorText(Object e) {
  if (e is PostgrestException) {
    if (e.code == '23505') return 'ข้อมูลนี้มีอยู่แล้ว (ซ้ำ)';
    if (e.code == '23514') return 'ข้อมูลไม่ถูกต้องตามรูปแบบ';
    return e.message;
  }
  if (e is AuthException) return e.message;
  return e.toString();
}

Future<bool> confirmDialog(BuildContext context, String title, String message) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(title),
      content: Text(message),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('ยกเลิก')),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: Colors.red.shade700),
          onPressed: () => Navigator.pop(c, true),
          child: const Text('ยืนยัน'),
        ),
      ],
    ),
  );
  return ok ?? false;
}
