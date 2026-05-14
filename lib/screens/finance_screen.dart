import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../auth/auth_service.dart';
import '../core/api_client.dart';
import '../core/downloads.dart';
import '../core/format.dart';
import '../core/payments.dart';
import '../core/theme.dart';
import '../widgets/async_list.dart';
import '../widgets/neu.dart';

String _money(Object? v, String currency) =>
    currency == 'INR' ? formatRupees((v as num?) ?? 0) : '$currency ${((v as num?) ?? 0).toStringAsFixed(2)}';

/// Installment states as the server names them, in words and a colour that is not the only cue.
(String, Color) _state(String state) => switch (state) {
      'PAID' => ('Paid', const Color(0xFF2E7D32)),
      'OVERDUE' => ('Overdue', AppColors.error),
      'PARTLY_PAID' => ('Part paid', AppColors.primaryText),
      'DUE' => ('Due', AppColors.primaryText),
      _ => ('Upcoming', AppColors.onSurfaceVariant),
    };

/// What the fees screen needs besides the plans: which ways of paying the institute has set up.
class _FeesData {
  _FeesData(this.plans, this.online, this.upi);

  final List<Map<String, dynamic>> plans;
  final bool online;
  final UpiConfig? upi;
}

/// A student's own fees: what is left to pay, installments, and payments with receipts. Pay online through Razorpay
/// or from any UPI app. Staff finance desks stay on the website.
class FinanceScreen extends StatelessWidget {
  const FinanceScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final auth = context.read<AuthService>();
    if (!auth.user!.hasRole(['STUDENT'])) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text('The finance desk is available on the website.', textAlign: TextAlign.center),
        ),
      );
    }
    final api = auth.api.dio;
    final payments = Payments(api);
    return AsyncBody<_FeesData>(
      load: () async {
        final plans = ((await api.get('/api/fees/me')).data as List).cast<Map<String, dynamic>>();
        // Ways to pay are optional: if a check fails, the fees still show, just without that button.
        final online = await payments.onlineReady().catchError((_) => false);
        final upi = await payments.upiConfig().catchError((_) => null);
        return _FeesData(plans, online, upi);
      },
      isEmpty: (d) => d.plans.isEmpty,
      emptyText: 'No fee plan yet.',
      builder: (context, d, reload) => RefreshIndicator(
        onRefresh: reload,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
          children: [
            for (final p in d.plans) ...[
              _PlanView(plan: p, online: d.online, upi: d.upi, payments: payments, onPaid: reload),
              const SizedBox(height: 28),
            ],
          ],
        ),
      ),
    );
  }
}

class _PlanView extends StatefulWidget {
  const _PlanView({required this.plan, required this.online, required this.upi, required this.payments, required this.onPaid});

  final Map<String, dynamic> plan;
  final bool online;
  final UpiConfig? upi;
  final Payments payments;
  final Future<void> Function() onPaid;

  @override
  State<_PlanView> createState() => _PlanViewState();
}

class _PlanViewState extends State<_PlanView> {
  bool _paying = false;

  Map<String, dynamic> get _p => widget.plan;
  String get _cur => _p['currency'] as String? ?? 'INR';
  num get _outstanding => (_p['outstanding'] as num?) ?? 0;
  bool get _canPay => _p['status'] == 'ACTIVE' && _outstanding > 0 && (widget.online || widget.upi != null);

  Future<void> _payOnline(num? amount) async {
    final user = context.read<AuthService>().user!;
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _paying = true);
    try {
      final message = await widget.payments.payFee(
        feePlanId: (_p['id'] as num).toInt(),
        amount: amount,
        name: user.fullName,
        email: user.email,
        contact: user.phone,
      );
      if (message == null) return; // closed the checkout
      messenger.showSnackBar(SnackBar(content: Text(message)));
      await widget.onPaid();
    } on PaymentFailed catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(apiErrorMessage(e, 'The payment could not be completed.'))));
    } finally {
      if (mounted) setState(() => _paying = false);
    }
  }

  Future<void> _openPaySheet() async {
    final choice = await showModalBottomSheet<_PayChoice>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (_) => _PaySheet(plan: _p, online: widget.online, upi: widget.upi != null),
    );
    if (choice == null || !mounted) return;
    if (choice.upi) {
      await _payByUpi(choice.amount ?? _outstanding);
    } else {
      await _payOnline(choice.amount);
    }
  }

  Future<void> _payByUpi(num amount) async {
    final done = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (_) => _UpiSheet(plan: _p, amount: amount, config: widget.upi!, payments: widget.payments),
    );
    if (done == true) await widget.onPaid();
  }

  Future<void> _receipt(Map<String, dynamic> pay) async {
    final messenger = ScaffoldMessenger.of(context);
    final dio = context.read<AuthService>().api.dio;
    messenger.showSnackBar(const SnackBar(content: Text('Opening the receipt...')));
    try {
      final problem = await downloadAndOpen(dio, '/api/payments/${pay['id']}/receipt/pdf', 'Receipt-${pay['receiptNo']}.pdf');
      if (problem != null) messenger.showSnackBar(SnackBar(content: Text(problem)));
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(apiErrorMessage(e, 'Could not open the receipt.'))));
    }
  }

  @override
  Widget build(BuildContext context) {
    final net = (_p['netFee'] as num?) ?? 0;
    final paid = (_p['paid'] as num?) ?? 0;
    final overdue = (_p['overdue'] as num?) ?? 0;
    final installments = ((_p['installments'] as List?) ?? const []).cast<Map<String, dynamic>>();
    final payments = ((_p['payments'] as List?) ?? const []).cast<Map<String, dynamic>>();
    final nextDue = _p['nextDueDate'] as String?;

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      NeuBox(
        distance: 8,
        padding: const EdgeInsets.all(20),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          NeuLabel(_outstanding > 0 ? 'Left to pay' : 'Fees', color: overdue > 0 ? AppColors.error : AppColors.onSurfaceVariant),
          const SizedBox(height: 6),
          Text(_outstanding > 0 ? _money(_outstanding, _cur) : 'All paid',
              style: TextStyle(fontSize: 32, fontWeight: FontWeight.w500, color: _outstanding > 0 ? AppColors.onSurface : const Color(0xFF2E7D32))),
          if (overdue > 0) ...[
            const SizedBox(height: 4),
            Text('${_money(overdue, _cur)} is overdue', style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500, color: AppColors.error)),
          ] else if (nextDue != null) ...[
            const SizedBox(height: 4),
            Text('Next: ${_money(_p['nextDueAmount'], _cur)} by ${dayLabel(nextDue)}',
                style: const TextStyle(fontSize: 14, color: AppColors.onSurfaceVariant)),
          ],
          const SizedBox(height: 16),
          NeuProgress(value: net > 0 ? (paid / net).toDouble() : 1),
          const SizedBox(height: 8),
          Text('${_money(paid, _cur)} paid of ${_money(net, _cur)}', style: const TextStyle(fontSize: 13, color: AppColors.onSurfaceVariant)),
          if (_canPay) ...[
            const SizedBox(height: 18),
            SizedBox(
              width: double.infinity,
              child: NeuButton(primary: true, icon: Icons.payments_outlined, label: 'Pay fees', busy: _paying, onPressed: _openPaySheet),
            ),
          ],
        ]),
      ),
      if (installments.isNotEmpty) ...[
        const SizedBox(height: 24),
        const Text('Installments', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w500)),
        const SizedBox(height: 12),
        NeuBox(
          depth: NeuDepth.pressed,
          radius: 16,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          child: Column(children: [
            for (final (n, i) in installments.indexed) ...[
              if (n > 0) const Divider(height: 1, color: AppColors.outlineVariant),
              _InstallmentRow(
                item: i,
                currency: _cur,
                onPay: widget.online && _p['status'] == 'ACTIVE' && ((i['remaining'] as num?) ?? 0) > 0 && !_paying
                    ? () => _payOnline(((i['remaining'] as num).clamp(0, _outstanding)))
                    : null,
              ),
            ],
          ]),
        ),
      ],
      if (payments.isNotEmpty) ...[
        const SizedBox(height: 24),
        const Text('Payments and receipts', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w500)),
        const SizedBox(height: 12),
        NeuBox(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Column(children: [
            for (final (n, pay) in payments.indexed) ...[
              if (n > 0) const Divider(height: 1, indent: 16, endIndent: 16, color: AppColors.outlineVariant),
              ListTile(
                title: Text('${_money(pay['amount'], _cur)} · ${_method(pay['method'] as String?)}',
                    style: TextStyle(
                      fontWeight: FontWeight.w500,
                      decoration: pay['status'] == 'REVERSED' ? TextDecoration.lineThrough : null,
                    )),
                subtitle: Text('${dayLabel(pay['paymentDate'] as String?)} · ${pay['receiptNo']}'
                    '${pay['status'] == 'REVERSED' ? ' · reversed' : ''}'),
                trailing: pay['status'] == 'REVERSED'
                    ? null
                    : IconButton(
                        tooltip: 'Receipt PDF',
                        icon: const Icon(Icons.receipt_long_outlined, color: AppColors.primaryText),
                        onPressed: () => _receipt(pay),
                      ),
              ),
            ],
          ]),
        ),
      ],
    ]);
  }

  static String _method(String? m) => switch (m) {
        'ONLINE' => 'Online',
        'UPI' => 'UPI',
        'CASH' => 'Cash',
        'CARD' => 'Card',
        'BANK_TRANSFER' => 'Bank transfer',
        'CHEQUE' => 'Cheque',
        _ => m ?? '',
      };
}

class _InstallmentRow extends StatelessWidget {
  const _InstallmentRow({required this.item, required this.currency, this.onPay});

  final Map<String, dynamic> item;
  final String currency;
  final VoidCallback? onPay;

  @override
  Widget build(BuildContext context) {
    final (label, color) = _state(item['state'] as String? ?? '');
    final name = (item['label'] as String?)?.isNotEmpty == true ? item['label'] as String : 'Installment ${item['installmentNo']}';
    final remaining = (item['remaining'] as num?) ?? 0;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(name, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w500)),
            const SizedBox(height: 2),
            Text('${_money(item['amount'], currency)} · due ${dayLabel(item['dueDate'] as String?)}',
                style: const TextStyle(fontSize: 13, color: AppColors.onSurfaceVariant)),
          ]),
        ),
        Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Text(label, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: color)),
          if (onPay != null && remaining > 0)
            TextButton(
              style: TextButton.styleFrom(minimumSize: const Size(48, 36), padding: const EdgeInsets.symmetric(horizontal: 8)),
              onPressed: onPay,
              child: Text('Pay ${_money(remaining, currency)}'),
            ),
        ]),
      ]),
    );
  }
}

class _PayChoice {
  const _PayChoice({this.amount, this.upi = false});

  /// Null = the whole balance.
  final num? amount;
  final bool upi;
}

/// How much and how: next installment, full balance or another amount; online checkout or a UPI app.
class _PaySheet extends StatefulWidget {
  const _PaySheet({required this.plan, required this.online, required this.upi});

  final Map<String, dynamic> plan;
  final bool online;
  final bool upi;

  @override
  State<_PaySheet> createState() => _PaySheetState();
}

class _PaySheetState extends State<_PaySheet> {
  final _custom = TextEditingController();

  @override
  void dispose() {
    _custom.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cur = widget.plan['currency'] as String? ?? 'INR';
    final outstanding = (widget.plan['outstanding'] as num?) ?? 0;
    final nextRaw = (widget.plan['nextDueAmount'] as num?) ?? 0;
    final next = nextRaw > 0 ? (nextRaw < outstanding ? nextRaw : outstanding) : null;
    final nextIsPart = next != null && next < outstanding;
    final typed = num.tryParse(_custom.text.trim());
    final typedOk = typed != null && typed >= 1 && typed <= outstanding;

    return Padding(
      padding: EdgeInsets.fromLTRB(20, 12, 20, 20 + MediaQuery.of(context).viewInsets.bottom),
      child: SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Center(
            child: Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(color: AppColors.outlineVariant, borderRadius: BorderRadius.circular(2)),
            ),
          ),
          const SizedBox(height: 16),
          const Text('Pay your fees', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w500)),
          const SizedBox(height: 4),
          Text('${_money(outstanding, cur)} is left to pay. A receipt is emailed once the payment is confirmed.',
              style: const TextStyle(fontSize: 14, color: AppColors.onSurfaceVariant)),
          const SizedBox(height: 20),
          if (widget.online) ...[
            if (nextIsPart) ...[
              NeuButton(
                primary: true,
                label: 'Pay next installment ${_money(next, cur)}',
                onPressed: () => Navigator.pop(context, _PayChoice(amount: next)),
              ),
              const SizedBox(height: 14),
            ],
            NeuButton(
              primary: !nextIsPart,
              label: 'Pay full balance ${_money(outstanding, cur)}',
              onPressed: () => Navigator.pop(context, const _PayChoice()),
            ),
            const SizedBox(height: 20),
          ],
          const Text('Another amount', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w500)),
          const SizedBox(height: 8),
          NeuBox(
            depth: NeuDepth.pressed,
            radius: 16,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: TextField(
              controller: _custom,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
              decoration: InputDecoration(border: InputBorder.none, hintText: '1 to ${outstanding.round()}', prefixText: cur == 'INR' ? '₹ ' : '$cur '),
              onChanged: (_) => setState(() {}),
            ),
          ),
          const SizedBox(height: 14),
          Row(children: [
            if (widget.online)
              Expanded(
                child: NeuButton(
                  icon: Icons.credit_card,
                  label: 'Card / netbanking',
                  onPressed: typedOk ? () => Navigator.pop(context, _PayChoice(amount: typed)) : null,
                ),
              ),
            if (widget.online && widget.upi) const SizedBox(width: 14),
            if (widget.upi)
              Expanded(
                child: NeuButton(
                  icon: Icons.qr_code_2,
                  label: 'UPI app',
                  onPressed: () => Navigator.pop(context, _PayChoice(amount: typedOk ? typed : null, upi: true)),
                ),
              ),
          ]),
          if (widget.upi)
            const Padding(
              padding: EdgeInsets.only(top: 10),
              child: Text('UPI app pays the amount above, or the full balance if it is empty.',
                  style: TextStyle(fontSize: 12, color: AppColors.onSurfaceVariant)),
            ),
        ]),
      ),
    );
  }
}

/// Pay from any UPI app (GPay, PhonePe, Paytm...), then send the transaction reference so the finance desk can
/// confirm it against the bank. Until they do, the fee still shows as due.
class _UpiSheet extends StatefulWidget {
  const _UpiSheet({required this.plan, required this.amount, required this.config, required this.payments});

  final Map<String, dynamic> plan;
  final num amount;
  final UpiConfig config;
  final Payments payments;

  @override
  State<_UpiSheet> createState() => _UpiSheetState();
}

class _UpiSheetState extends State<_UpiSheet> {
  final _utr = TextEditingController();
  bool _opened = false;
  bool _sending = false;
  String? _error;

  @override
  void dispose() {
    _utr.dispose();
    super.dispose();
  }

  String get _cur => widget.plan['currency'] as String? ?? 'INR';

  Future<void> _openApp() async {
    final link = widget.config.link(amount: widget.amount, currency: _cur, note: 'Fees ${widget.plan['studentCode'] ?? ''}'.trim());
    final ok = await launchUrl(link, mode: LaunchMode.externalApplication).catchError((_) => false);
    if (!mounted) return;
    setState(() {
      _opened = true;
      _error = ok ? null : 'No UPI app found on this phone. Pay ${widget.config.upiId} from any UPI app, then enter the reference below.';
    });
  }

  Future<void> _send() async {
    final utr = _utr.text.trim();
    if (!RegExp(r'^[A-Za-z0-9]{6,30}$').hasMatch(utr)) {
      setState(() => _error = 'Enter the UPI transaction reference (UTR) shown in your UPI app after paying.');
      return;
    }
    setState(() {
      _sending = true;
      _error = null;
    });
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await widget.payments.claimUpi(feePlanId: (widget.plan['id'] as num).toInt(), amount: widget.amount, utr: utr);
      navigator.pop(true);
      messenger.showSnackBar(const SnackBar(content: Text('Sent. The finance desk will confirm your payment and email the receipt.')));
    } catch (e) {
      if (mounted) setState(() => _error = apiErrorMessage(e, 'Could not send. Try again.'));
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 12, 20, 20 + MediaQuery.of(context).viewInsets.bottom),
      child: SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Center(
            child: Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(color: AppColors.outlineVariant, borderRadius: BorderRadius.circular(2)),
            ),
          ),
          const SizedBox(height: 16),
          Text('Pay ${_money(widget.amount, _cur)} by UPI', style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w500)),
          const SizedBox(height: 4),
          Text('To ${widget.config.payeeName.isEmpty ? widget.config.upiId : '${widget.config.payeeName} (${widget.config.upiId})'}',
              style: const TextStyle(fontSize: 14, color: AppColors.onSurfaceVariant)),
          const SizedBox(height: 20),
          NeuButton(primary: !_opened, icon: Icons.open_in_new, label: _opened ? 'Open UPI app again' : '1. Open UPI app and pay', onPressed: _openApp),
          const SizedBox(height: 20),
          const Text('2. Enter the UPI reference (UTR)', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w500)),
          const SizedBox(height: 8),
          NeuBox(
            depth: NeuDepth.pressed,
            radius: 16,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: TextField(
              controller: _utr,
              textCapitalization: TextCapitalization.characters,
              decoration: const InputDecoration(border: InputBorder.none, hintText: '12-digit number from your UPI app'),
            ),
          ),
          if (_error != null) ...[
            const SizedBox(height: 10),
            Text(_error!, style: const TextStyle(fontSize: 13, color: AppColors.error)),
          ],
          const SizedBox(height: 18),
          NeuButton(primary: _opened, label: '3. I have paid, send', busy: _sending, onPressed: _send),
        ]),
      ),
    );
  }
}
