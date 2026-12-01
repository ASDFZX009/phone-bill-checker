import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'util.dart';

/// ฝั่งผู้ใช้: กรอกเบอร์ → ดูยอดค้าง เดือนที่ค้างจ่าย และประวัติการชำระ
class UserPage extends StatefulWidget {
  const UserPage({super.key});

  @override
  State<UserPage> createState() => _UserPageState();
}

class _UserPageState extends State<UserPage> {
  final _phoneCtrl = TextEditingController();
  bool _loading = false;
  String? _error;
  Map<String, dynamic>? _result;
  List<Bill> _bills = [];

  Future<void> _search() async {
    FocusScope.of(context).unfocus();
    final phone = onlyDigits(_phoneCtrl.text);
    if (phone.length != 10 || !phone.startsWith('0')) {
      setState(() {
        _error = 'กรุณากรอกเบอร์โทร 10 หลัก เช่น 0810000004';
        _result = null;
      });
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final res = await db.rpc('lookup_bills', params: {'p_phone': phone});
      final map = Map<String, dynamic>.from(res as Map);
      if (map['found'] != true) {
        setState(() {
          _result = null;
          _error = 'ไม่พบเบอร์ ${phoneLabel(phone)} ในระบบ';
        });
      } else {
        setState(() {
          _result = map;
          _bills = (map['bills'] as List)
              .map((b) => Bill.fromJson(Map<String, dynamic>.from(b as Map), phone: phone))
              .toList();
        });
      }
    } catch (e) {
      setState(() => _error = 'เชื่อมต่อไม่สำเร็จ: ${errorText(e)}');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 640),
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            // ช่องค้นหา
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                gradient: LinearGradient(colors: [cs.primary, const Color(0xFF115E59)]),
                borderRadius: BorderRadius.circular(20),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('ตรวจสอบยอดค่าโทรศัพท์',
                      style: TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 4),
                  Text('กรอกเบอร์โทรเพื่อดูยอดค้างชำระและประวัติการจ่าย',
                      style: TextStyle(color: Colors.white.withValues(alpha: 0.85))),
                  const SizedBox(height: 16),
                  Row(children: [
                    Expanded(
                      child: TextField(
                        controller: _phoneCtrl,
                        keyboardType: TextInputType.phone,
                        inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9-]')), LengthLimitingTextInputFormatter(12)],
                        style: const TextStyle(fontSize: 18, letterSpacing: 1.5),
                        decoration: const InputDecoration(
                          filled: true,
                          fillColor: Colors.white,
                          hintText: '08x-xxx-xxxx',
                          prefixIcon: Icon(Icons.phone),
                          border: OutlineInputBorder(borderSide: BorderSide.none, borderRadius: BorderRadius.all(Radius.circular(14))),
                        ),
                        onSubmitted: (_) => _search(),
                      ),
                    ),
                    const SizedBox(width: 10),
                    SizedBox(
                      height: 56,
                      child: FilledButton(
                        style: FilledButton.styleFrom(
                          backgroundColor: const Color(0xFFF59E0B),
                          foregroundColor: Colors.black,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                        ),
                        onPressed: _loading ? null : _search,
                        child: _loading
                            ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                            : const Text('ตรวจสอบ', style: TextStyle(fontWeight: FontWeight.bold)),
                      ),
                    ),
                  ]),
                ],
              ),
            ),
            const SizedBox(height: 16),
            if (_error != null)
              Card(
                color: Colors.red.shade50,
                child: ListTile(
                  leading: Icon(Icons.error_outline, color: Colors.red.shade700),
                  title: Text(_error!, style: TextStyle(color: Colors.red.shade800)),
                ),
              ),
            if (_result == null && _error == null) _hint(),
            if (_result != null) ..._resultWidgets(),
          ],
        ),
      ),
    );
  }

  Widget _hint() => Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('ลองค้นหาด้วยเบอร์ตัวอย่าง', style: TextStyle(fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: ['0810000001', '0810000002', '0810000003', '0810000004', '0810000005']
                  .map((p) => ActionChip(
                        label: Text(phoneLabel(p)),
                        onPressed: () {
                          _phoneCtrl.text = p;
                          _search();
                        },
                      ))
                  .toList(),
            ),
          ]),
        ),
      );

  List<Widget> _resultWidgets() {
    final r = _result!;
    final unpaid = _bills.where((b) => !b.paid).toList()..sort((a, b) => a.billMonth.compareTo(b.billMonth));
    final overdue = unpaid.where((b) => b.overdue).toList();
    final paid = _bills.where((b) => b.paid).toList()..sort((a, b) => b.billMonth.compareTo(a.billMonth));
    final totalOwed = unpaid.fold<double>(0, (s, b) => s + b.amount);
    final overdueOwed = overdue.fold<double>(0, (s, b) => s + b.amount);

    final Color tone = overdue.isNotEmpty
        ? Colors.red.shade700
        : unpaid.isNotEmpty
            ? const Color(0xFFB45309)
            : Colors.green.shade700;

    return [
      // ข้อมูลลูกค้า
      Card(
        child: ListTile(
          leading: CircleAvatar(child: Text((r['name'] as String).characters.first)),
          title: Text(r['name'] as String, style: const TextStyle(fontWeight: FontWeight.bold)),
          subtitle: Text('${phoneLabel(r['phone'] as String)} · ${r['package']}'),
        ),
      ),
      const SizedBox(height: 12),

      // สถานะ 6 เดือนล่าสุด
      _timeline(),
      const SizedBox(height: 12),

      // ยอดค้างชำระ
      Card(
        color: tone.withValues(alpha: 0.08),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: tone.withValues(alpha: 0.4))),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('ยอดค้างชำระทั้งหมด', style: TextStyle(color: tone, fontWeight: FontWeight.w600)),
            const SizedBox(height: 4),
            Text('${money(totalOwed)} บาท', style: TextStyle(fontSize: 34, fontWeight: FontWeight.bold, color: tone)),
            const SizedBox(height: 6),
            Text(
              unpaid.isEmpty
                  ? '✓ ชำระครบทุกเดือนแล้ว ไม่มียอดค้าง'
                  : overdue.isEmpty
                      ? 'ยังไม่เกินกำหนด · ${unpaid.length} บิลรอชำระ'
                      : 'เกินกำหนด ${overdue.length} เดือน รวม ${money(overdueOwed)} บาท',
              style: TextStyle(color: tone),
            ),
          ]),
        ),
      ),
      const SizedBox(height: 12),

      // ค้างจ่ายเดือนไหน
      if (overdue.isNotEmpty)
        Card(
          color: Colors.red.shade50,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Icon(Icons.warning_amber_rounded, color: Colors.red.shade700),
                const SizedBox(width: 8),
                Text('ค้างจ่ายเดือน', style: TextStyle(fontWeight: FontWeight.bold, color: Colors.red.shade800)),
              ]),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: overdue
                    .map((b) => Chip(
                          backgroundColor: Colors.white,
                          side: BorderSide(color: Colors.red.shade200),
                          label: Text(monthLabel(b.billMonth), style: TextStyle(color: Colors.red.shade800)),
                        ))
                    .toList(),
              ),
            ]),
          ),
        ),
      if (overdue.isNotEmpty) const SizedBox(height: 12),

      _section('บิลที่ยังไม่ได้ชำระ', Icons.receipt_long, unpaid.length),
      if (unpaid.isEmpty) _emptyLine('ไม่มีบิลค้างชำระ'),
      ...unpaid.map(_unpaidTile),
      const SizedBox(height: 16),

      _section('ประวัติการชำระ (จ่ายเดือนไหนไปแล้ว)', Icons.history, paid.length),
      if (paid.isEmpty) _emptyLine('ยังไม่มีประวัติการชำระ'),
      ...paid.map(_paidTile),
      const SizedBox(height: 24),
    ];
  }

  /// แถบสถานะ 6 เดือนล่าสุด: เขียว = จ่ายแล้ว, แดง = เกินกำหนด, ส้ม = รอชำระ, เทา = ไม่มีบิล
  Widget _timeline() {
    final now = DateTime.now();
    final months = List.generate(6, (i) => DateTime(now.year, now.month - 5 + i, 1));
    final byMonth = {for (final b in _bills) DateTime(b.billMonth.year, b.billMonth.month, 1): b};
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('สถานะ 6 เดือนล่าสุด', style: TextStyle(fontWeight: FontWeight.bold)),
          const SizedBox(height: 10),
          Row(
            children: months.map((m) {
              final b = byMonth[m];
              final (Color bg, Color fg, IconData icon, String label) = b == null
                  ? (Colors.grey.shade200, Colors.grey.shade700, Icons.remove, 'ไม่มีบิล')
                  : b.paid
                      ? (Colors.green.shade100, Colors.green.shade800, Icons.check, 'จ่ายแล้ว')
                      : b.overdue
                          ? (Colors.red.shade100, Colors.red.shade800, Icons.close, 'ค้างจ่าย')
                          : (Colors.orange.shade100, const Color(0xFF92400E), Icons.schedule, 'รอชำระ');
              return Expanded(
                child: Tooltip(
                  message: '${monthLabel(m)}: $label',
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 3),
                    child: Column(children: [
                      Container(
                        height: 40,
                        decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(10)),
                        child: Icon(icon, color: fg, size: 20, semanticLabel: label),
                      ),
                      const SizedBox(height: 4),
                      Text(thaiMonthsShort[m.month - 1], style: const TextStyle(fontSize: 12)),
                    ]),
                  ),
                ),
              );
            }).toList(),
          ),
        ]),
      ),
    );
  }

  Widget _section(String title, IconData icon, int count) => Padding(
        padding: const EdgeInsets.only(bottom: 8, left: 4),
        child: Row(children: [
          Icon(icon, size: 20),
          const SizedBox(width: 6),
          Text(title, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
          const SizedBox(width: 6),
          Text('($count)', style: const TextStyle(color: Colors.black54)),
        ]),
      );

  Widget _emptyLine(String t) => Padding(
        padding: const EdgeInsets.all(12),
        child: Text(t, style: const TextStyle(color: Colors.black54)),
      );

  Widget _unpaidTile(Bill b) {
    final color = b.overdue ? Colors.red.shade700 : const Color(0xFFB45309);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Card(
        child: ListTile(
          leading: Icon(b.overdue ? Icons.error : Icons.schedule, color: color),
          title: Text('บิลเดือน${monthLabel(b.billMonth)}'),
          subtitle: Text(b.overdue ? 'เกินกำหนดชำระ (ครบกำหนด ${dateLabel(b.dueDate)})' : 'ครบกำหนด ${dateLabel(b.dueDate)}',
              style: TextStyle(color: color)),
          trailing: Text('${money(b.amount)} ฿', style: TextStyle(fontWeight: FontWeight.bold, color: color, fontSize: 16)),
        ),
      ),
    );
  }

  Widget _paidTile(Bill b) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Card(
          child: ListTile(
            leading: Icon(Icons.check_circle, color: Colors.green.shade600),
            title: Text('บิลเดือน${monthLabel(b.billMonth)}'),
            subtitle: Text('ชำระแล้วเมื่อ ${dateLabel(b.paidAt!)}'),
            trailing: Text('${money(b.amount)} ฿', style: const TextStyle(fontWeight: FontWeight.w600)),
          ),
        ),
      );
}
