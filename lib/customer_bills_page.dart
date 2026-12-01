import 'package:flutter/material.dart';

import 'util.dart';

/// admin: บิลทั้งหมดของลูกค้า 1 คน — เพิ่ม / แก้ยอด / ทำเครื่องหมายจ่ายแล้ว / ลบ
class CustomerBillsPage extends StatefulWidget {
  final Customer customer;
  const CustomerBillsPage({super.key, required this.customer});

  @override
  State<CustomerBillsPage> createState() => _CustomerBillsPageState();
}

class _CustomerBillsPageState extends State<CustomerBillsPage> {
  List<Bill> _bills = [];
  bool _loading = true;

  Customer get c => widget.customer;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final rows = await db.from('bills').select().eq('phone', c.phone).order('bill_month', ascending: false);
      setState(() => _bills = rows.map(Bill.fromJson).toList());
    } catch (e) {
      if (mounted) showMsg(context, errorText(e), error: true);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _togglePaid(Bill b, bool paid) async {
    if (!paid) {
      final ok = await confirmDialog(context, 'ยกเลิกการชำระ', 'เปลี่ยนบิลเดือน${monthLabel(b.billMonth)} กลับเป็นยังไม่จ่าย?');
      if (!ok) return;
    }
    try {
      await db.from('bills').update({'paid_at': paid ? DateTime.now().toUtc().toIso8601String() : null}).eq('id', b.id);
      _load();
    } catch (e) {
      if (mounted) showMsg(context, errorText(e), error: true);
    }
  }

  /// รับชำระทุกบิลที่ค้างของเบอร์นี้ในครั้งเดียว
  Future<void> _payAll(List<Bill> unpaid) async {
    final total = unpaid.fold<double>(0, (s, b) => s + b.amount);
    final ok = await confirmDialog(context, 'รับชำระทั้งหมด',
        'บันทึกว่า ${c.name} จ่ายแล้ว ${unpaid.length} บิล รวม ${money(total)} บาท?');
    if (!ok) return;
    try {
      await db
          .from('bills')
          .update({'paid_at': DateTime.now().toUtc().toIso8601String()})
          .inFilter('id', unpaid.map((b) => b.id).toList());
      if (mounted) showMsg(context, 'บันทึกการชำระ ${money(total)} บาทแล้ว');
      _load();
    } catch (e) {
      if (mounted) showMsg(context, errorText(e), error: true);
    }
  }

  Future<void> _addOrEdit([Bill? b]) async {
    final saved = await showDialog<bool>(context: context, builder: (_) => BillDialog(customer: c, bill: b));
    if (saved == true) _load();
  }

  Future<void> _delete(Bill b) async {
    final ok = await confirmDialog(context, 'ลบบิล', 'ลบบิลเดือน${monthLabel(b.billMonth)} ยอด ${money(b.amount)} บาท?');
    if (!ok) return;
    try {
      await db.from('bills').delete().eq('id', b.id);
      _load();
    } catch (e) {
      if (mounted) showMsg(context, errorText(e), error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final unpaid = _bills.where((b) => !b.paid).toList();
    final owed = unpaid.fold<double>(0, (s, b) => s + b.amount);
    final overdue = unpaid.where((b) => b.overdue).toList()..sort((a, b) => a.billMonth.compareTo(b.billMonth));

    return Scaffold(
      appBar: AppBar(title: Text(c.name)),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _addOrEdit(),
        icon: const Icon(Icons.add),
        label: const Text('เพิ่มบิล'),
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
          children: [
            Card(
              child: ListTile(
                title: Text('${phoneLabel(c.phone)} · ${c.package}'),
                subtitle: Text('ค่าบริการ ${money(c.monthlyFee)} บาท/เดือน'),
                trailing: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [
                  const Text('ยอดค้าง', style: TextStyle(fontSize: 12)),
                  Text('${money(owed)} ฿',
                      style: TextStyle(fontWeight: FontWeight.bold, color: owed > 0 ? Colors.red.shade700 : Colors.green.shade700)),
                ]),
              ),
            ),
            if (overdue.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text('ค้างจ่ายเดือน: ${overdue.map((b) => monthShort(b.billMonth)).join(', ')}',
                  style: TextStyle(color: Colors.red.shade700, fontWeight: FontWeight.w600)),
            ],
            if (unpaid.isNotEmpty) ...[
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: () => _payAll(unpaid),
                icon: const Icon(Icons.price_check),
                label: Text('รับชำระยอดค้างทั้งหมด ${money(owed)} บาท'),
              ),
            ],
            const SizedBox(height: 12),
            if (_loading) const Center(child: Padding(padding: EdgeInsets.all(24), child: CircularProgressIndicator())),
            if (!_loading && _bills.isEmpty) const Center(child: Padding(padding: EdgeInsets.all(24), child: Text('ยังไม่มีบิล'))),
            ..._bills.map((b) {
              final color = b.paid ? Colors.green.shade700 : b.overdue ? Colors.red.shade700 : const Color(0xFFB45309);
              return Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Card(
                  child: Column(children: [
                    SwitchListTile(
                      value: b.paid,
                      onChanged: (v) => _togglePaid(b, v),
                      title: Text('บิลเดือน${monthLabel(b.billMonth)} · ${money(b.amount)} ฿'),
                      subtitle: Text(
                        b.paid
                            ? 'จ่ายแล้ว ${dateLabel(b.paidAt!)}'
                            : '${b.overdue ? 'เกินกำหนด' : 'ครบกำหนด'} ${dateLabel(b.dueDate)}',
                        style: TextStyle(color: color),
                      ),
                    ),
                    Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                      TextButton.icon(onPressed: () => _addOrEdit(b), icon: const Icon(Icons.edit, size: 18), label: const Text('แก้ไข')),
                      TextButton.icon(
                        onPressed: () => _delete(b),
                        icon: Icon(Icons.delete_outline, size: 18, color: Colors.red.shade700),
                        label: Text('ลบ', style: TextStyle(color: Colors.red.shade700)),
                      ),
                      const SizedBox(width: 8),
                    ]),
                  ]),
                ),
              );
            }),
          ],
        ),
      ),
    );
  }
}

class BillDialog extends StatefulWidget {
  final Customer customer;
  final Bill? bill;
  const BillDialog({super.key, required this.customer, this.bill});

  @override
  State<BillDialog> createState() => _BillDialogState();
}

class _BillDialogState extends State<BillDialog> {
  late final List<DateTime> _months = () {
    final list = recentMonths();
    final m = widget.bill?.billMonth;
    if (m != null && !list.contains(m)) list.add(m);
    return list;
  }();
  late DateTime _month = widget.bill?.billMonth ?? DateTime(DateTime.now().year, DateTime.now().month, 1);
  late final _amount = TextEditingController(
      text: (widget.bill?.amount ?? widget.customer.monthlyFee).toStringAsFixed(2));
  late DateTime _due = widget.bill?.dueDate ?? DateTime(_month.year, _month.month + 1, 15);
  String? _error;
  bool _saving = false;

  Future<void> _pickDue() async {
    final d = await showDatePicker(
      context: context,
      initialDate: _due,
      firstDate: DateTime(2020),
      lastDate: DateTime(2035),
    );
    if (d != null) setState(() => _due = d);
  }

  Future<void> _save() async {
    final amount = double.tryParse(_amount.text.trim());
    if (amount == null || amount < 0) { setState(() => _error = 'ยอดเงินต้องเป็นตัวเลข'); return; }
    setState(() => _saving = true);
    final data = {'bill_month': isoDate(_month), 'amount': amount, 'due_date': isoDate(_due)};
    try {
      if (widget.bill == null) {
        await db.from('bills').insert({'phone': widget.customer.phone, ...data});
      } else {
        await db.from('bills').update(data).eq('id', widget.bill!.id);
      }
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      setState(() {
        _saving = false;
        _error = errorText(e).contains('ซ้ำ') ? 'เบอร์นี้มีบิลเดือน${monthLabel(_month)}แล้ว' : errorText(e);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.bill == null ? 'เพิ่มบิล' : 'แก้ไขบิล'),
      content: SizedBox(
        width: 340,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          DropdownButtonFormField<DateTime>(
            initialValue: _month,
            decoration: const InputDecoration(labelText: 'บิลเดือน'),
            items: _months.map((m) => DropdownMenuItem(value: m, child: Text(monthLabel(m)))).toList(),
            onChanged: (m) {
              if (m == null) return;
              setState(() {
                _month = m;
                if (widget.bill == null) _due = DateTime(m.year, m.month + 1, 15);
              });
            },
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _amount,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(labelText: 'ยอดเงิน (บาท)'),
          ),
          const SizedBox(height: 10),
          InkWell(
            onTap: _pickDue,
            child: InputDecorator(
              decoration: const InputDecoration(labelText: 'ครบกำหนดชำระ', suffixIcon: Icon(Icons.event)),
              child: Text(dateLabel(_due)),
            ),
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
