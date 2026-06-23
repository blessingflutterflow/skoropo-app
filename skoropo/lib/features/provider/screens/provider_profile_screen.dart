import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:intl/intl.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_text.dart';
import '../../auth/screens/auth_screen.dart';
import '../../../core/services/stream_service.dart';
import 'bank_setup_screen.dart';
import 'wallet_screen.dart';

class ProviderProfileScreen extends StatefulWidget {
  const ProviderProfileScreen({super.key});

  @override
  State<ProviderProfileScreen> createState() => _ProviderProfileScreenState();
}

class _ProviderProfileScreenState extends State<ProviderProfileScreen> {
  Map<String, dynamic>? _user;
  bool   _loading        = true;
  int    _totalCompleted = 0;
  double _weeklyEarnings = 0.0;
  double _allTimeEarnings = 0.0;

  // All services the platform supports — admin controls the master list
  // but we show them here for toggling
  static const _allServices = [
    ('laundry',     'Laundry',     PhosphorIconsBold.tShirt),
    ('barber',      'Barber',      PhosphorIconsBold.scissors),
    ('car_wash',    'Car Wash',    PhosphorIconsBold.car),
    ('cleaning',    'Cleaning',    PhosphorIconsBold.broom),
    ('plumbing',    'Plumbing',    PhosphorIconsBold.wrench),
    ('electrical',  'Electrical',  PhosphorIconsBold.lightning),
  ];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return;

    final userDoc = await FirebaseFirestore.instance.collection('users').doc(uid).get();

    // Completed bookings for this provider
    final completedSnap = await FirebaseFirestore.instance
        .collection('bookings')
        .where('providerId', isEqualTo: uid)
        .where('status', isEqualTo: 'delivered')
        .get();

    // Week starts on Monday
    final now       = DateTime.now();
    final weekStart = DateTime(now.year, now.month, now.day - (now.weekday - 1));

    double weekly  = 0.0;
    double allTime = 0.0;

    for (final doc in completedSnap.docs) {
      final data    = doc.data();
      final pricing = data['pricing'] as Map<String, dynamic>?;
      final earned  = (pricing?['providerEarns'] as num?)?.toDouble() ?? 0.0;
      allTime += earned;
      final createdAt = (data['createdAt'] as Timestamp?)?.toDate();
      if (createdAt != null && !createdAt.isBefore(weekStart)) {
        weekly += earned;
      }
    }

    if (mounted) {
      setState(() {
        _user            = userDoc.data();
        _totalCompleted  = completedSnap.docs.length;
        _weeklyEarnings  = weekly;
        _allTimeEarnings = allTime;
        _loading         = false;
      });
    }
  }

  Future<void> _toggleService(String service) async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return;
    final current = List<String>.from(_user?['services'] ?? []);
    if (current.contains(service)) {
      if (current.length == 1) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('You must offer at least one service.')),
        );
        return;
      }
      current.remove(service);
    } else {
      current.add(service);
    }
    setState(() => _user = {...?_user, 'services': current});
    await FirebaseFirestore.instance.collection('users').doc(uid).update({'services': current});
  }

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.dark,
      ),
      child: Scaffold(
        backgroundColor: AppColors.surfaceBase,
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : _buildContent(),
      ),
    );
  }

  Widget _buildContent() {
    final u        = _user ?? {};
    final name     = u['name']        as String? ?? 'Provider';
    final email    = u['email']       as String? ?? '';
    final verified = u['isVerified']  as bool?   ?? false;
    final rating   = (u['rating']     as num?)?.toDouble() ?? 0.0;
    final jobs     = (u['totalJobs']  as num?)?.toInt()    ?? 0;
    final services = List<String>.from(u['services'] ?? []);
    final brand          = u['deviceBrand']     as String? ?? 'Unknown';
    final model          = u['deviceModel']     as String? ?? 'Unknown';
    final os             = u['deviceOS']        as String? ?? 'Unknown';
    final subaccount     = u['subaccountCode']  as String?;
    final bankName       = u['bankName']        as String?;
    final accountNumber  = u['accountNumber']   as String?;
    final initials = name.trim().split(' ')
        .take(2).map((w) => w.isNotEmpty ? w[0].toUpperCase() : '').join();

    return SafeArea(
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 40),
        children: [

          // ── Header ─────────────────────────────────────────
          const SizedBox(height: 8),
          Text('My Profile', style: AppText.title.copyWith(fontSize: 22)),
          const SizedBox(height: 24),

          // ── Avatar + identity ───────────────────────────────
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: AppColors.surfaceMid),
            ),
            child: Row(
              children: [
                Container(
                  width: 64, height: 64,
                  decoration: BoxDecoration(
                    gradient: AppColors.brandGradient,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Center(
                    child: Text(
                      initials,
                      style: TextStyle(
                        fontFamily: AppText.display,
                        fontWeight: FontWeight.w800,
                        fontSize: 24,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(name,
                              style: AppText.title.copyWith(fontSize: 17),
                              overflow: TextOverflow.ellipsis),
                          ),
                          if (verified) ...[
                            const SizedBox(width: 6),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                              decoration: BoxDecoration(
                                color: AppColors.success.withValues(alpha: 0.1),
                                borderRadius: BorderRadius.circular(99),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  PhosphorIcon(PhosphorIconsBold.seal,
                                    color: AppColors.success, size: 11),
                                  const SizedBox(width: 4),
                                  Text('Verified',
                                    style: AppText.chip.copyWith(
                                      fontSize: 10, color: AppColors.success)),
                                ],
                              ),
                            ),
                          ] else ...[
                            const SizedBox(width: 6),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                              decoration: BoxDecoration(
                                color: AppColors.error.withValues(alpha: 0.1),
                                borderRadius: BorderRadius.circular(99),
                              ),
                              child: Text('Unverified',
                                style: AppText.chip.copyWith(
                                  fontSize: 10, color: AppColors.error)),
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(email, style: AppText.bodySm),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          _StatChip(
                            icon: PhosphorIconsBold.star,
                            label: rating.toStringAsFixed(1),
                            color: const Color(0xFFF59E0B),
                          ),
                          const SizedBox(width: 8),
                          _StatChip(
                            icon: PhosphorIconsBold.briefcase,
                            label: '$jobs jobs',
                            color: AppColors.muted,
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 16),

          // ── Earnings + completed orders ─────────────────────
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              gradient: AppColors.brandGradient,
              borderRadius: BorderRadius.circular(20),
              boxShadow: [
                BoxShadow(
                  color: AppColors.orange.withValues(alpha: 0.25),
                  blurRadius: 20, offset: const Offset(0, 6),
                ),
              ],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'This week',
                  style: TextStyle(
                    fontFamily: AppText.body,
                    color: Colors.white.withValues(alpha: 0.75),
                    fontSize: 12, fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  NumberFormat.currency(locale: 'en_ZA', symbol: 'R ')
                      .format(_weeklyEarnings),
                  style: TextStyle(
                    fontFamily: AppText.display,
                    fontWeight: FontWeight.w800,
                    fontSize: 36, color: Colors.white, height: 1,
                  ),
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    _EarningStat(
                      label: 'All-time earnings',
                      value: NumberFormat.currency(locale: 'en_ZA', symbol: 'R ')
                          .format(_allTimeEarnings),
                    ),
                    const SizedBox(width: 24),
                    _EarningStat(
                      label: 'Completed jobs',
                      value: '$_totalCompleted',
                    ),
                  ],
                ),
              ],
            ),
          ),

          const SizedBox(height: 16),

          // ── Wallet ──────────────────────────────────────────
          GestureDetector(
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const WalletScreen())),
            child: Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: AppColors.surfaceMid),
              ),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: AppColors.orange.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: PhosphorIcon(PhosphorIconsBold.wallet,
                      color: AppColors.orange, size: 20),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Wallet & Payouts',
                          style: AppText.chip.copyWith(fontSize: 13, color: AppColors.dark)),
                        Text(
                          NumberFormat.currency(locale: 'en_ZA', symbol: 'R ')
                              .format(((_user?['pendingPayoutKobo'] as num?)?.toDouble() ?? 0) / 100),
                          style: AppText.bodySm.copyWith(
                            fontWeight: FontWeight.w700, color: AppColors.orange),
                        ),
                      ],
                    ),
                  ),
                  PhosphorIcon(PhosphorIconsBold.caretRight,
                    color: AppColors.muted, size: 16),
                ],
              ),
            ),
          ),

          const SizedBox(height: 16),

          // ── Bank account ────────────────────────────────────
          _InfoCard(
            icon: PhosphorIconsBold.bank,
            title: 'Bank Account',
            child: subaccount != null
                ? Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: AppColors.success.withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: PhosphorIcon(PhosphorIconsBold.checkCircle,
                          color: AppColors.success, size: 20),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              bankName ?? 'Bank verified',
                              style: AppText.bodySm.copyWith(
                                fontWeight: FontWeight.w700, color: AppColors.dark),
                            ),
                            if (accountNumber != null)
                              Text(
                                '••••${accountNumber.length > 4 ? accountNumber.substring(accountNumber.length - 4) : accountNumber}',
                                style: AppText.bodySm.copyWith(color: AppColors.muted),
                              ),
                          ],
                        ),
                      ),
                      GestureDetector(
                        onTap: () async {
                          await Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => const BankSetupScreen()));
                          _load();
                        },
                        child: Text('Update',
                          style: AppText.chip.copyWith(
                            color: AppColors.orange, fontSize: 12)),
                      ),
                    ],
                  )
                : GestureDetector(
                    onTap: () async {
                      final ok = await Navigator.of(context).push<bool>(
                        MaterialPageRoute(
                          builder: (_) => const BankSetupScreen()));
                      if (ok == true) _load();
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      decoration: BoxDecoration(
                        color: AppColors.orange.withValues(alpha: 0.06),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: AppColors.orange.withValues(alpha: 0.25)),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          PhosphorIcon(PhosphorIconsBold.plus,
                            color: AppColors.orange, size: 16),
                          const SizedBox(width: 8),
                          Text('Add bank account',
                            style: AppText.chip.copyWith(
                              color: AppColors.orange, fontSize: 13)),
                        ],
                      ),
                    ),
                  ),
          ),

          const SizedBox(height: 16),

          // ── Service radius ──────────────────────────────────
          _InfoCard(
            icon: PhosphorIconsBold.mapPin,
            title: 'Service Radius',
            child: Row(
              children: [
                Text('7 km',
                  style: AppText.title.copyWith(
                    fontSize: 28, color: AppColors.orange)),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    'You receive job requests from customers within 7 km of your current location.',
                    style: AppText.bodySm,
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 16),

          // ── Services offered ────────────────────────────────
          _InfoCard(
            icon: PhosphorIconsBold.listChecks,
            title: 'Services I Offer',
            child: Column(
              children: _allServices.map((rec) {
                final (id, label, icon) = rec;
                final active = services.contains(id);
                return Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: GestureDetector(
                    onTap: () => _toggleService(id),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 200),
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                      decoration: BoxDecoration(
                        color: active
                            ? AppColors.orange.withValues(alpha: 0.08)
                            : AppColors.surfaceBase,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: active ? AppColors.orange : AppColors.surfaceMid,
                          width: active ? 1.5 : 1,
                        ),
                      ),
                      child: Row(
                        children: [
                          PhosphorIcon(icon,
                            color: active ? AppColors.orange : AppColors.muted,
                            size: 20),
                          const SizedBox(width: 12),
                          Text(label,
                            style: AppText.bodySm.copyWith(
                              fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                              color: active ? AppColors.dark : AppColors.muted,
                            )),
                          const Spacer(),
                          AnimatedContainer(
                            duration: const Duration(milliseconds: 200),
                            width: 22, height: 22,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: active ? AppColors.orange : Colors.transparent,
                              border: Border.all(
                                color: active ? AppColors.orange : AppColors.surfaceMid,
                              ),
                            ),
                            child: active
                                ? const Icon(Icons.check, color: Colors.white, size: 13)
                                : const SizedBox.shrink(),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              }).toList(),
            ),
          ),

          const SizedBox(height: 16),

          // ── Device info ─────────────────────────────────────
          _InfoCard(
            icon: PhosphorIconsBold.deviceMobile,
            title: 'Device',
            child: Column(
              children: [
                _DeviceRow(label: 'Brand', value: _capitalize(brand)),
                const SizedBox(height: 8),
                _DeviceRow(label: 'Model', value: model),
                const SizedBox(height: 8),
                _DeviceRow(label: 'OS',    value: os),
              ],
            ),
          ),

          const SizedBox(height: 16),

          // ── Verification status ─────────────────────────────
          if (!verified)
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
                    color: AppColors.error, size: 20),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      'Your account is pending verification. Contact admin to get verified and start receiving jobs.',
                      style: AppText.bodySm.copyWith(color: AppColors.error),
                    ),
                  ),
                ],
              ),
            ),

          const SizedBox(height: 24),

          // ── Log out ─────────────────────────────────────────
          OutlinedButton.icon(
            onPressed: _logout,
            icon: PhosphorIcon(PhosphorIconsBold.signOut,
              color: AppColors.error, size: 18),
            label: Text('Log out',
              style: AppText.chip.copyWith(color: AppColors.error)),
            style: OutlinedButton.styleFrom(
              side: BorderSide(color: AppColors.error.withValues(alpha: 0.4)),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14)),
              padding: const EdgeInsets.symmetric(vertical: 14),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _logout() async {
    await StreamService.disconnectUser();
    await FirebaseAuth.instance.signOut();
    if (!mounted) return;
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const AuthScreen()),
      (_) => false,
    );
  }

  String _capitalize(String s) =>
      s.isEmpty ? s : '${s[0].toUpperCase()}${s.substring(1)}';
}

// ── Reusable widgets ───────────────────────────────────────

class _InfoCard extends StatelessWidget {
  final PhosphorIconData icon;
  final String title;
  final Widget child;
  const _InfoCard({required this.icon, required this.title, required this.child});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColors.surfaceMid),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              PhosphorIcon(icon, color: AppColors.orange, size: 18),
              const SizedBox(width: 8),
              Text(title, style: AppText.chip.copyWith(fontSize: 13, color: AppColors.dark)),
            ],
          ),
          const SizedBox(height: 16),
          child,
        ],
      ),
    );
  }
}

class _StatChip extends StatelessWidget {
  final PhosphorIconData icon;
  final String label;
  final Color color;
  const _StatChip({required this.icon, required this.label, required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(99),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          PhosphorIcon(icon, color: color, size: 13),
          const SizedBox(width: 5),
          Text(label, style: AppText.chip.copyWith(fontSize: 12, color: color)),
        ],
      ),
    );
  }
}

class _EarningStat extends StatelessWidget {
  final String label;
  final String value;
  const _EarningStat({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          value,
          style: TextStyle(
            fontFamily: AppText.display,
            fontWeight: FontWeight.w800,
            fontSize: 18,
            color: Colors.white,
          ),
        ),
        Text(
          label,
          style: TextStyle(
            fontFamily: AppText.body,
            color: Colors.white.withValues(alpha: 0.65),
            fontSize: 11,
          ),
        ),
      ],
    );
  }
}

class _DeviceRow extends StatelessWidget {
  final String label;
  final String value;
  const _DeviceRow({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        SizedBox(
          width: 52,
          child: Text(label, style: AppText.bodySm.copyWith(color: AppColors.muted)),
        ),
        Expanded(
          child: Text(value,
            style: AppText.bodySm.copyWith(
              fontWeight: FontWeight.w600, color: AppColors.dark)),
        ),
      ],
    );
  }
}
