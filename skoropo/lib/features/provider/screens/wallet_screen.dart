import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:intl/intl.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_text.dart';
import '../../../core/services/paystack_service.dart';

class WalletScreen extends StatefulWidget {
  const WalletScreen({super.key});

  @override
  State<WalletScreen> createState() => _WalletScreenState();
}

class _WalletScreenState extends State<WalletScreen> {
  Map<String, dynamic>? _userData;
  List<Map<String, dynamic>> _withdrawals = [];
  bool   _loading         = true;
  bool   _withdrawing     = false;
  String? _error;

  final _amountCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _amountCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() { _loading = true; _error = null; });
    try {
      final uid = FirebaseAuth.instance.currentUser?.uid;
      if (uid == null) return;

      final userDoc = await FirebaseFirestore.instance.collection('users').doc(uid).get();

      final wSnap = await FirebaseFirestore.instance
          .collection('users').doc(uid)
          .collection('withdrawals')
          .orderBy('createdAt', descending: true)
          .limit(20)
          .get();

      if (mounted) {
        setState(() {
          _userData    = userDoc.data();
          _withdrawals = wSnap.docs.map((d) => {'id': d.id, ...d.data()}).toList();
          _loading     = false;
        });
      }
    } catch (e) {
      if (mounted) setState(() { _loading = false; _error = e.toString(); });
    }
  }

  Future<void> _withdraw() async {
    final amountRands = double.tryParse(_amountCtrl.text.trim());
    if (amountRands == null || amountRands <= 0) {
      setState(() => _error = 'Enter a valid amount.');
      return;
    }

    final pendingKobo = (_userData?['pendingPayoutKobo'] as num?)?.toInt() ?? 0;
    final amountKobo  = PaystackService.rToKobo(amountRands);

    if (amountKobo > pendingKobo) {
      setState(() => _error = 'Amount exceeds available balance.');
      return;
    }

    if (amountKobo < 100) { // R1 minimum
      setState(() => _error = 'Minimum withdrawal is R1.');
      return;
    }

    setState(() { _withdrawing = true; _error = null; });
    try {
      await PaystackService.withdraw(
        amountKobo: amountKobo,
        reason:     'Skoropo earnings withdrawal',
      );
      _amountCtrl.clear();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Withdrawal initiated! Funds arrive within minutes.'),
          backgroundColor: Color(0xFF22C55E),
        ),
      );
      await _load();
    } catch (e) {
      if (mounted) {
        setState(() => _error = e.toString().replaceAll('Exception: ', ''));
      }
    } finally {
      if (mounted) setState(() => _withdrawing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: const SystemUiOverlayStyle(
        statusBarColor:          Colors.transparent,
        statusBarIconBrightness: Brightness.dark,
      ),
      child: Scaffold(
        backgroundColor: AppColors.surfaceBase,
        appBar: AppBar(
          backgroundColor:          Colors.white,
          elevation:                0,
          surfaceTintColor:         Colors.transparent,
          leading: GestureDetector(
            onTap: () => Navigator.of(context).pop(),
            child: const Icon(Icons.arrow_back_ios_new,
              size: 18, color: AppColors.dark),
          ),
          title: Text('Wallet', style: AppText.title.copyWith(fontSize: 20)),
          bottom: PreferredSize(
            preferredSize: const Size.fromHeight(1),
            child: Container(height: 1, color: AppColors.surfaceMid),
          ),
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : _buildBody(),
      ),
    );
  }

  Widget _buildBody() {
    final pendingKobo    = (_userData?['pendingPayoutKobo'] as num?)?.toInt() ?? 0;
    final pendingRands   = PaystackService.koboToR(pendingKobo);
    final lastPayout     = (_userData?['lastPayoutAmount'] as num?)?.toDouble();
    final hasBankSetup   = _userData?['subaccountCode'] != null;
    final bankName       = _userData?['bankName'] as String?;

    final fmt = NumberFormat.currency(locale: 'en_ZA', symbol: 'R ');

    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 24, 20, 40),
        children: [

          // ── Balance card ──────────────────────────────────
          Container(
            padding: const EdgeInsets.all(24),
            decoration: BoxDecoration(
              gradient: AppColors.brandGradient,
              borderRadius: BorderRadius.circular(24),
              boxShadow: [
                BoxShadow(
                  color: AppColors.orange.withValues(alpha: 0.3),
                  blurRadius: 24, offset: const Offset(0, 8),
                ),
              ],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Available balance',
                  style: TextStyle(
                    fontFamily: AppText.body,
                    color: Colors.white.withValues(alpha: 0.75),
                    fontSize: 13, fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  fmt.format(pendingRands),
                  style: TextStyle(
                    fontFamily: AppText.display,
                    fontWeight: FontWeight.w800,
                    fontSize: 40, color: Colors.white, height: 1.1,
                  ),
                ),
                if (lastPayout != null) ...[
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      PhosphorIcon(PhosphorIconsBold.arrowUp,
                        color: Colors.white.withValues(alpha: 0.7), size: 13),
                      const SizedBox(width: 5),
                      Text(
                        'Last payout: ${fmt.format(lastPayout)}',
                        style: TextStyle(
                          fontFamily: AppText.body,
                          color: Colors.white.withValues(alpha: 0.7),
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ],
                if (bankName != null) ...[
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      PhosphorIcon(PhosphorIconsBold.bank,
                        color: Colors.white.withValues(alpha: 0.7), size: 13),
                      const SizedBox(width: 5),
                      Text(bankName,
                        style: TextStyle(
                          fontFamily: AppText.body,
                          color: Colors.white.withValues(alpha: 0.7),
                          fontSize: 12,
                        )),
                    ],
                  ),
                ],
              ],
            ),
          ),

          const SizedBox(height: 28),

          if (!hasBankSetup) ...[
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: AppColors.error.withValues(alpha: 0.06),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: AppColors.error.withValues(alpha: 0.2)),
              ),
              child: Row(
                children: [
                  PhosphorIcon(PhosphorIconsBold.warning,
                    color: AppColors.error, size: 18),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      'Add your bank account in Profile to enable withdrawals.',
                      style: AppText.bodySm.copyWith(color: AppColors.error),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 28),
          ] else ...[

            // ── Withdraw form ───────────────────────────────
            Text('Withdraw funds',
              style: AppText.chip.copyWith(fontSize: 13, color: AppColors.dark)),
            const SizedBox(height: 10),

            Row(
              children: [
                Expanded(
                  child: TextFormField(
                    controller:   _amountCtrl,
                    style:        AppText.input.copyWith(fontSize: 15),
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    inputFormatters: [
                      FilteringTextInputFormatter.allow(RegExp(r'^\d+\.?\d{0,2}')),
                    ],
                    decoration: InputDecoration(
                      hintText:  'Amount in Rands',
                      hintStyle: AppText.input.copyWith(color: AppColors.muted, fontSize: 14),
                      prefixText: 'R ',
                      prefixStyle: AppText.input.copyWith(fontSize: 15, color: AppColors.dark),
                      filled:     true,
                      fillColor:  Colors.white,
                      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: BorderSide(color: AppColors.surfaceMid),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: BorderSide(color: AppColors.surfaceMid),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: BorderSide(color: AppColors.orange, width: 1.5),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                ElevatedButton(
                  onPressed: (_withdrawing || pendingKobo == 0) ? null : _withdraw,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.orange,
                    foregroundColor: Colors.white,
                    elevation:       0,
                    padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 18),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14)),
                  ),
                  child: _withdrawing
                      ? const SizedBox(
                          width: 18, height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2, color: Colors.white),
                        )
                      : Text('Withdraw',
                          style: TextStyle(
                            fontFamily: AppText.display,
                            fontWeight: FontWeight.w800,
                            fontSize: 13,
                          )),
                ),
              ],
            ),

            // Quick-fill chips
            const SizedBox(height: 10),
            Row(
              children: [50, 100, 200, 500].map((v) =>
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: GestureDetector(
                    onTap: () => _amountCtrl.text = v.toString(),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(99),
                        border: Border.all(color: AppColors.surfaceMid),
                      ),
                      child: Text('R$v',
                        style: AppText.chip.copyWith(fontSize: 12, color: AppColors.dark)),
                    ),
                  ),
                ),
              ).toList(),
            ),

            const SizedBox(height: 28),
          ],

          // ── Error ───────────────────────────────────────
          if (_error != null) ...[
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: AppColors.error.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppColors.error.withValues(alpha: 0.3)),
              ),
              child: Row(
                children: [
                  PhosphorIcon(PhosphorIconsBold.warningCircle,
                    color: AppColors.error, size: 18),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(_error!,
                      style: AppText.bodySm.copyWith(color: AppColors.error, fontSize: 12)),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 24),
          ],

          // ── Withdrawal history ───────────────────────────
          Text('Withdrawal history',
            style: AppText.chip.copyWith(fontSize: 13, color: AppColors.dark)),
          const SizedBox(height: 10),

          if (_withdrawals.isEmpty)
            Container(
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: AppColors.surfaceMid),
              ),
              child: Center(
                child: Text('No withdrawals yet.',
                  style: AppText.bodySm.copyWith(color: AppColors.muted)),
              ),
            )
          else
            ...(_withdrawals.map((w) {
              final status   = w['status'] as String? ?? 'pending';
              final amount   = (w['amount'] as num?)?.toDouble() ?? 0.0;
              final ts       = (w['createdAt'] as dynamic);
              final dateStr  = ts != null
                  ? DateFormat('d MMM, h:mm a').format(ts.toDate())
                  : '—';
              final isOk     = status == 'success';
              final isFailed = status == 'failed' || status == 'reversed';
              final color    = isOk ? AppColors.success
                  : isFailed ? AppColors.error
                  : AppColors.muted;
              final icon     = isOk ? PhosphorIconsBold.checkCircle
                  : isFailed ? PhosphorIconsBold.xCircle
                  : PhosphorIconsBold.clock;

              return Container(
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: AppColors.surfaceMid),
                ),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: color.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: PhosphorIcon(icon, color: color, size: 16),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(fmt.format(amount),
                            style: AppText.bodySm.copyWith(
                              fontWeight: FontWeight.w700, color: AppColors.dark)),
                          Text(dateStr, style: AppText.bodySm.copyWith(fontSize: 11)),
                        ],
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: color.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(99),
                      ),
                      child: Text(
                        status[0].toUpperCase() + status.substring(1),
                        style: AppText.chip.copyWith(color: color, fontSize: 11),
                      ),
                    ),
                  ],
                ),
              );
            })),
        ],
      ),
    );
  }
}
