import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'customer_bills_page.dart';
import 'util.dart';

/// ฝั่ง admin: แท็บลูกค้า และแท็บบิลรายเดือน
class AdminHome extends StatelessWidget {
  const AdminHome({super.key});

  /// ล้างข้อมูลแล้วใส่ลูกค้าตัวอย่าง 5 เบอร์กลับมา (สำหรับทดสอบ/ตรวจงาน)
  Future<void> _resetDemo(BuildContext context) async {
    final ok = await confirmDialog(context, 'คืนข้อมูลตัวอย่าง',
        'ลบลูกค้าและบิลทั้งหมด แล้วใส่ข้อมูลตัวอย่าง 5 เบอร์ (0810000001–0810000005) กลับมาแทน?');
    if (!ok || !context.mounted) return;
    try {
      await adminRpc('admin_reset_demo');
      if (!context.mounted) return;
      showMsg(context, 'คืนข้อมูลตัวอย่างแล้ว');
      Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => const AdminHome()));
    } catch (e) {
      if (context.mounted) showMsg(context, errorText(e), error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('ผู้ดูแลระบบ'),
          actions: [
            IconButton(
              tooltip: 'คืนข้อมูลตัวอย่าง',
              icon: const Icon(Icons.restart_alt),
              onPressed: () => _resetDemo(context),
            ),
            IconButton(
              tooltip: 'เปลี่ยนรหัสผู้ดูแล',
              icon: const Icon(Icons.key_outlined),
              onPressed: () => showDialog(context: context, builder: (_) => const ChangeCodeDialog()),
            ),
            IconButton(
              tooltip: 'ออกจากระบบ',
              icon: const Icon(Icons.logout),
              onPressed: () {
                AdminSession.code = null;
                Navigator.pop(context);
              },
            ),
          ],
          bottom: const TabBar(tabs: [
            Tab(icon: Icon(Icons.people_alt_outlined), text: 'ลูกค้า'),
            Tab(icon: Icon(Icons.calendar_month_outlined), text: 'บิลรายเดือน'),
          ]),
        ),
        body: const TabBarView(children: [CustomersTab(), MonthlyBillsTab()]),
      ),
    );
  }
}

// ───────────────────────── ลูกค้า ─────────────────────────

class CustomersTab extends StatefulWidget {
  const CustomersTab({super.key});

  @override
  State<CustomersTab> createState() => _CustomersTabState();
}

class _CustomersTabState extends State<CustomersTab> {
  List<Customer> _customers = [];
  Map<String, double> _owed = {};
  Map<String, int> _overdue = {};
  String _query = '';
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final cs = asRows(await adminRpc('admin_customers'));
      final bs = asRows(await adminRpc('admin_bills', {'p_unpaid_only': true}));
      final owed = <String, double>{};
      final overdue = <String, int>{};
      for (final row in bs) {
        final b = Bill.fromJson(row);
        owed[b.phone] = (owed[b.phone] ?? 0) + b.amount;
        if (b.overdue) overdue[b.phone] = (overdue[b.phone] ?? 0) + 1;
      }
      setState(() {
        _customers = cs.map(Customer.fromJson).toList();
        _owed = owed;
        _overdue = overdue;
      });
    } catch (e) {
      if (mounted) showMsg(context, errorText(e), error: true);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _edit([Customer? c]) async {
    final saved = await showDialog<bool>(context: context, builder: (_) => CustomerDialog(customer: c));
    if (saved == true) _load();
  }

  Future<void> _delete(Customer c) async {
    final ok = await confirmDialog(context, 'ลบลูกค้า',
        'ลบ ${c.name} (${phoneLabel(c.phone)}) และบิลทั้งหมดของเบอร์นี้? ย้อนกลับไม่ได้');
    if (!ok) return;
    try {
      await adminRpc('admin_delete_customer', {'p_phone': c.phone});
      if (mounted) showMsg(context, 'ลบ ${c.name} แล้ว');
      _load();
    } catch (e) {
      if (mounted) showMsg(context, errorText(e), error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final q = _query.trim();
    final list = _customers
        .where((c) => q.isEmpty || c.name.contains(q) || c.phone.contains(onlyDigits(q).isEmpty ? q : onlyDigits(q)))
        .toList();
    final totalOwed = _owed.values.fold<double>(0, (a, b) => a + b);
    final overduePeople = _overdue.length;

    return Scaffold(
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _edit(),
        icon: const Icon(Icons.person_add_alt_1),
        label: const Text('เพิ่มลูกค้า'),
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
          children: [
            Row(children: [
              Expanded(child: _stat('ลูกค้า', '${_customers.length} เบอร์', Icons.people_alt, Colors.teal)),
              const SizedBox(width: 10),
              Expanded(child: _stat('ค้างเกินกำหนด', '$overduePeople เบอร์', Icons.warning_amber, Colors.red)),
              const SizedBox(width: 10),
              Expanded(child: _stat('ยอดค้างรวม', '${money(totalOwed)} ฿', Icons.payments_outlined, Colors.orange)),
            ]),
            const SizedBox(height: 12),
            TextField(
              decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'ค้นหาชื่อหรือเบอร์', isDense: true),
              onChanged: (v) => setState(() => _query = v),
            ),
            const SizedBox(height: 12),
            if (_loading) const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator())),
            if (!_loading && list.isEmpty) const Padding(padding: EdgeInsets.all(24), child: Center(child: Text('ไม่พบลูกค้า'))),
            ...list.map((c) {
              final owed = _owed[c.phone] ?? 0;
              final od = _overdue[c.phone] ?? 0;
              final color = od > 0 ? Colors.red.shade700 : owed > 0 ? const Color(0xFFB45309) : Colors.green.shade700;
              return Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Card(
                  child: ListTile(
                    onTap: () async {
                      await Navigator.push(context, MaterialPageRoute(builder: (_) => CustomerBillsPage(customer: c)));
                      _load();
                    },
                    leading: CircleAvatar(child: Text(c.name.characters.first)),
                    title: Text(c.name, style: const TextStyle(fontWeight: FontWeight.w600)),
                    subtitle: Text('${phoneLabel(c.phone)} · ${c.package}'),
                    trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                      Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [
                        Text(owed > 0 ? '${money(owed)} ฿' : 'ไม่มียอดค้าง',
                            style: TextStyle(color: color, fontWeight: FontWeight.bold)),
                        if (od > 0) Text('ค้าง $od เดือน', style: TextStyle(color: color, fontSize: 12)),
                      ]),
                      PopupMenuButton<String>(
                        onSelected: (v) => v == 'edit' ? _edit(c) : _delete(c),
                        itemBuilder: (_) => const [
                          PopupMenuItem(value: 'edit', child: Text('แก้ไข')),
                          PopupMenuItem(value: 'delete', child: Text('ลบ')),
                        ],
                      ),
                    ]),
                  ),
                ),
              );
            }),
          ],
        ),
      ),
    );
  }

  Widget _stat(String label, String value, IconData icon, Color color) => Card(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(icon, color: color, size: 20),
            const SizedBox(height: 6),
            Text(label, style: const TextStyle(fontSize: 12, color: Colors.black54)),
            FittedBox(child: Text(value, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16))),
          ]),
        ),
      );
}

class CustomerDialog extends StatefulWidget {
  final Customer? customer;
  const CustomerDialog({super.key, this.customer});

  @override
  State<CustomerDialog> createState() => _CustomerDialogState();
}

class _CustomerDialogState extends State<CustomerDialog> {
  late final _phone = TextEditingController(text: widget.customer?.phone ?? '');
  late final _name = TextEditingController(text: widget.customer?.name ?? '');
  late final _package = TextEditingController(text: widget.customer?.package ?? 'รายเดือน');
  late final _fee = TextEditingController(
      text: widget.customer == null ? '' : widget.customer!.monthlyFee.toStringAsFixed(0));
  String? _error;
  bool _saving = false;

  Future<void> _save() async {
    final phone = onlyDigits(_phone.text);
    final fee = double.tryParse(_fee.text.trim());
    if (phone.length != 10 || !phone.startsWith('0')) { setState(() => _error = 'เบอร์โทรต้องมี 10 หลัก ขึ้นต้นด้วย 0'); return; }
    if (_name.text.trim().isEmpty) { setState(() => _error = 'กรุณากรอกชื่อ'); return; }
    if (fee == null || fee < 0) { setState(() => _error = 'ค่าบริการรายเดือนต้องเป็นตัวเลข'); return; }
    setState(() => _saving = true);
    try {
      await adminRpc('admin_save_customer', {
        'p_phone': widget.customer?.phone ?? phone,
        'p_name': _name.text.trim(),
        'p_package': _package.text.trim(),
        'p_monthly_fee': fee,
        'p_is_new': widget.customer == null,
      });
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      setState(() {
        _saving = false;
        _error = errorText(e).contains('ซ้ำ') ? 'มีเบอร์นี้ในระบบแล้ว' : errorText(e);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final editing = widget.customer != null;
    return AlertDialog(
      title: Text(editing ? 'แก้ไขลูกค้า' : 'เพิ่มลูกค้า'),
      content: SizedBox(
        width: 360,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(
            controller: _phone,
            enabled: !editing,
            keyboardType: TextInputType.phone,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(10)],
            decoration: const InputDecoration(labelText: 'เบอร์โทร (10 หลัก)'),
          ),
          const SizedBox(height: 10),
          TextField(controller: _name, decoration: const InputDecoration(labelText: 'ชื่อ-นามสกุล')),
          const SizedBox(height: 10),
          TextField(controller: _package, decoration: const InputDecoration(labelText: 'แพ็กเกจ')),
          const SizedBox(height: 10),
          TextField(
            controller: _fee,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(labelText: 'ค่าบริการรายเดือน (บาท)'),
          ),
          if (_error != null) ...[
            const SizedBox(height: 10),
            Text(_error!, style: TextStyle(color: Colors.red.shade700)),
          ],
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('ยกเลิก')),
        FilledButton(onPressed: _saving ? null : _save, child: const Text('บันทึก')),
      ],
    );
  }
}

// ───────────────────────── บิลรายเดือน ─────────────────────────

class MonthlyBillsTab extends StatefulWidget {
  const MonthlyBillsTab({super.key});

  @override
  State<MonthlyBillsTab> createState() => _MonthlyBillsTabState();
}

class _MonthlyBillsTabState extends State<MonthlyBillsTab> {
  final _months = recentMonths();
  late DateTime _month = DateTime(DateTime.now().year, DateTime.now().month, 1);
  List<Bill> _bills = [];
  bool _loading = true;
  bool _busy = false;
  String _filter = 'all'; // all | unpaid | paid

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final rows = asRows(await adminRpc('admin_bills', {'p_month': isoDate(_month)}));
      rows.sort((a, b) => (a['phone'] as String).compareTo(b['phone'] as String));
      setState(() => _bills = rows.map(Bill.fromJson).toList());
    } catch (e) {
      if (mounted) showMsg(context, errorText(e), error: true);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _createAll() async {
    setState(() => _busy = true);
    try {
      final n = await adminRpc('admin_create_month_bills', {'p_month': isoDate(_month), 'p_due_day': 15});
      if (mounted) {
        showMsg(context, n == 0 ? 'ทุกเบอร์มีบิลเดือนนี้แล้ว' : 'ออกบิล${monthLabel(_month)} ใหม่ $n รายการ');
      }
      _load();
    } catch (e) {
      if (mounted) showMsg(context, errorText(e), error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _togglePaid(Bill b, bool paid) async {
    if (!paid) {
      final ok = await confirmDialog(context, 'ยกเลิกการชำระ', 'เปลี่ยนบิลของ ${b.customerName ?? phoneLabel(b.phone)} กลับเป็นยังไม่จ่าย?');
      if (!ok) return;
    }
    try {
      await adminRpc('admin_set_paid', {'p_ids': [b.id], 'p_paid': paid});
      _load();
    } catch (e) {
      if (mounted) showMsg(context, errorText(e), error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final paidCount = _bills.where((b) => b.paid).length;
    final owed = _bills.where((b) => !b.paid).fold<double>(0, (s, b) => s + b.amount);
    final collected = _bills.where((b) => b.paid).fold<double>(0, (s, b) => s + b.amount);

    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Row(children: [
            Expanded(
              child: DropdownButtonFormField<DateTime>(
                initialValue: _month,
                decoration: const InputDecoration(labelText: 'เดือน', isDense: true),
                items: _months.map((m) => DropdownMenuItem(value: m, child: Text(monthLabel(m)))).toList(),
                onChanged: (m) {
                  if (m == null) return;
                  setState(() => _month = m);
                  _load();
                },
              ),
            ),
            const SizedBox(width: 10),
            FilledButton.icon(
              onPressed: _busy ? null : _createAll,
              icon: const Icon(Icons.post_add),
              label: const Text('ออกบิลให้ทุกเบอร์'),
            ),
          ]),
          const SizedBox(height: 6),
          const Text('ออกบิลเดือนที่เลือกให้ลูกค้าทุกคนตามค่าบริการรายเดือน ครบกำหนดวันที่ 15 ของเดือนถัดไป (เบอร์ที่มีบิลแล้วจะข้าม)',
              style: TextStyle(fontSize: 12, color: Colors.black54)),
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Row(mainAxisAlignment: MainAxisAlignment.spaceAround, children: [
                _mini('จ่ายแล้ว', '$paidCount/${_bills.length}', Colors.green.shade700),
                _mini('เก็บได้', '${money(collected)} ฿', Colors.teal.shade700),
                _mini('ยังค้าง', '${money(owed)} ฿', Colors.red.shade700),
              ]),
            ),
          ),
          const SizedBox(height: 12),
          SegmentedButton<String>(
            segments: [
              ButtonSegment(value: 'all', label: Text('ทั้งหมด (${_bills.length})')),
              ButtonSegment(value: 'unpaid', label: Text('ยังไม่จ่าย (${_bills.length - paidCount})')),
              ButtonSegment(value: 'paid', label: Text('จ่ายแล้ว ($paidCount)')),
            ],
            selected: {_filter},
            showSelectedIcon: false,
            onSelectionChanged: (v) => setState(() => _filter = v.first),
          ),
          const SizedBox(height: 12),
          if (_loading) const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator())),
          if (!_loading && _bills.isEmpty)
            Padding(
              padding: const EdgeInsets.all(24),
              child: Center(child: Text('ยังไม่มีบิล${monthLabel(_month)} กด "ออกบิลให้ทุกเบอร์" เพื่อสร้าง')),
            ),
          ..._bills.where((b) => _filter == 'all' || (_filter == 'paid') == b.paid).map((b) => Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Card(
                  child: SwitchListTile(
                    value: b.paid,
                    onChanged: (v) => _togglePaid(b, v),
                    title: Text('${b.customerName ?? '-'} · ${phoneLabel(b.phone)}'),
                    subtitle: Text(
                      b.paid
                          ? 'จ่ายแล้ว ${dateLabel(b.paidAt!)}'
                          : b.overdue
                              ? 'เกินกำหนด (${dateLabel(b.dueDate)})'
                              : 'ครบกำหนด ${dateLabel(b.dueDate)}',
                      style: TextStyle(
                          color: b.paid ? Colors.green.shade700 : b.overdue ? Colors.red.shade700 : const Color(0xFFB45309)),
                    ),
                    secondary: Text('${money(b.amount)} ฿', style: const TextStyle(fontWeight: FontWeight.bold)),
                  ),
                ),
              )),
        ],
      ),
    );
  }

  Widget _mini(String label, String value, Color color) => Column(children: [
        Text(label, style: const TextStyle(fontSize: 12, color: Colors.black54)),
        const SizedBox(height: 2),
        Text(value, style: TextStyle(fontWeight: FontWeight.bold, color: color)),
      ]);
}

class ChangeCodeDialog extends StatefulWidget {
  const ChangeCodeDialog({super.key});

  @override
  State<ChangeCodeDialog> createState() => _ChangeCodeDialogState();
}

class _ChangeCodeDialogState extends State<ChangeCodeDialog> {
  final _new = TextEditingController();
  final _confirm = TextEditingController();
  String? _error;
  bool _saving = false;

  Future<void> _save() async {
    if (_new.text.length < 6) {
      setState(() => _error = 'รหัสใหม่ต้องมีอย่างน้อย 6 ตัวอักษร');
      return;
    }
    if (_new.text != _confirm.text) {
      setState(() => _error = 'รหัสทั้งสองช่องไม่ตรงกัน');
      return;
    }
    setState(() => _saving = true);
    try {
      await adminRpc('admin_change_code', {'p_new_code': _new.text});
      AdminSession.code = _new.text;
      if (!mounted) return;
      Navigator.pop(context);
      showMsg(context, 'เปลี่ยนรหัสผู้ดูแลแล้ว');
    } catch (e) {
      setState(() {
        _saving = false;
        _error = errorText(e);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('เปลี่ยนรหัสผู้ดูแล'),
      content: SizedBox(
        width: 340,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: _new, obscureText: true, decoration: const InputDecoration(labelText: 'รหัสใหม่ (อย่างน้อย 6 ตัว)')),
          const SizedBox(height: 10),
          TextField(controller: _confirm, obscureText: true, decoration: const InputDecoration(labelText: 'ยืนยันรหัสใหม่')),
          if (_error != null) ...[
            const SizedBox(height: 10),
            Text(_error!, style: TextStyle(color: Colors.red.shade700)),
          ],
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('ยกเลิก')),
        FilledButton(onPressed: _saving ? null : _save, child: const Text('บันทึก')),
      ],
    );
  }
}
