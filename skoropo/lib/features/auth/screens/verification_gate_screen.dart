import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_text.dart';
import '../../home/screens/home_screen.dart';
import '../../provider/screens/bank_setup_screen.dart';
import 'auth_screen.dart';
import 'kyc_submission_screen.dart';
import 'pending_approval_screen.dart';

/// Central post-auth router. Listens to the user's Firestore doc and
/// renders the right screen for every onboarding state.
///
///  ┌─ not email-verified     → EmailVerificationView
///  ├─ customer               → HomeScreen
///  └─ provider
///     ├─ null / rejected     → KycSubmissionScreen
///     ├─ pending             → PendingApprovalScreen
///     ├─ approved (no bank)  → BankSetupScreen
///     └─ approved/active     → HomeScreen
class VerificationGateScreen extends StatelessWidget {
  const VerificationGateScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<User?>(
      stream: FirebaseAuth.instance.userChanges(),
      builder: (context, authSnap) {
        // Use cached user while stream loads to avoid flash
        final user = authSnap.data ?? FirebaseAuth.instance.currentUser;
        if (user == null) return const AuthScreen();

        if (!user.emailVerified) {
          return const _EmailVerificationView();
        }

        return StreamBuilder<DocumentSnapshot>(
          stream: FirebaseFirestore.instance
              .collection('users')
              .doc(user.uid)
              .snapshots(),
          builder: (context, snapshot) {
            if (!snapshot.hasData) {
              return const _LoadingView();
            }

            final data = snapshot.data!.data() as Map<String, dynamic>? ?? {};
            final role               = data['role']               as String? ?? 'customer';
            final verificationStatus = data['verificationStatus'] as String?;
            final subaccountCode     = data['subaccountCode']     as String?;

            if (role != 'provider') {
              return const HomeScreen();
            }

            switch (verificationStatus) {
              case 'pending':
                return const PendingApprovalScreen();

              case 'approved':
                if (subaccountCode == null || subaccountCode.isEmpty) {
                  return const _BankSetupGate();
                }
                return const HomeScreen();

              case 'active':
                return const HomeScreen();

              case 'rejected':
                return KycSubmissionScreen(userData: data);

              default:
                return KycSubmissionScreen(userData: data);
            }
          },
        );
      },
    );
  }
}

// ── Bank setup gate ──────────────────────────────────────
// Wraps BankSetupScreen with a sign-out option and an explanatory header.
class _BankSetupGate extends StatelessWidget {
  const _BankSetupGate();

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.dark,
      ),
      child: Scaffold(
        backgroundColor: AppColors.surfaceBase,
        body: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 24, 24, 0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 52, height: 52,
                      decoration: BoxDecoration(
                        color: AppColors.success.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: const Icon(Icons.verified_rounded,
                        color: AppColors.success, size: 28),
                    ),
                    const SizedBox(height: 14),
                    Text('Identity verified!',
                      style: AppText.title.copyWith(fontSize: 22)),
                    const SizedBox(height: 6),
                    Text(
                      'One last step — add your bank account so we can pay you for completed jobs.',
                      style: AppText.bodyMd.copyWith(color: AppColors.muted),
                    ),
                    const SizedBox(height: 20),
                  ],
                ),
              ),
              Expanded(
                child: BankSetupScreen(required: true),
              ),
              Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: TextButton(
                  onPressed: () async {
                    await FirebaseAuth.instance.signOut();
                  },
                  child: Text('Sign out',
                    style: AppText.bodySm.copyWith(fontWeight: FontWeight.w600)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ── Email verification view ──────────────────────────────
class _EmailVerificationView extends StatefulWidget {
  const _EmailVerificationView();

  @override
  State<_EmailVerificationView> createState() => _EmailVerificationViewState();
}

class _EmailVerificationViewState extends State<_EmailVerificationView> {
  Timer? _timer;
  bool _checking = false;
  bool _emailSent = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 5), (_) => _poll());
  }

  Future<void> _poll() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;
    try {
      await user.reload();
      if (user.emailVerified) {
        // Gate will rebuild automatically via StreamBuilder above
        _timer?.cancel();
        if (mounted) setState(() {});
      }
    } catch (_) {}
  }

  Future<void> _resend() async {
    if (_checking) return;
    setState(() { _checking = true; _error = null; });
    try {
      await FirebaseAuth.instance.currentUser?.sendEmailVerification();
      setState(() => _emailSent = true);
    } on FirebaseAuthException catch (e) {
      setState(() => _error = e.code == 'too-many-requests'
        ? 'Please wait a minute before requesting another email.'
        : 'Failed to send email. Please try again.');
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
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
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Container(
                  width: 80, height: 80,
                  decoration: BoxDecoration(
                    color: AppColors.orange.withValues(alpha: 0.1),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(Icons.mail_outline_rounded,
                    color: AppColors.orange, size: 40),
                ),
                const SizedBox(height: 32),
                Text('Verify your email',
                  style: AppText.title.copyWith(fontSize: 28),
                  textAlign: TextAlign.center),
                const SizedBox(height: 12),
                Text(
                  'We sent a link to ${FirebaseAuth.instance.currentUser?.email ?? 'your email'}. '
                  'Check your inbox and spam folder.\n\n'
                  'This screen disappears automatically once you click the link.',
                  style: AppText.bodyMd.copyWith(color: AppColors.muted),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 48),

                if (_error != null) ...[
                  Text(_error!,
                    style: AppText.bodySm.copyWith(color: AppColors.error),
                    textAlign: TextAlign.center),
                  const SizedBox(height: 16),
                ],

                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton(
                    onPressed: _checking || _emailSent ? null : _resend,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.dark,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 16),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16)),
                    ),
                    child: _checking
                      ? const SizedBox(width: 20, height: 20,
                          child: CircularProgressIndicator(
                            color: Colors.white, strokeWidth: 2))
                      : Text(_emailSent ? 'Email sent!' : 'Resend link',
                          style: TextStyle(
                            fontFamily: AppText.display,
                            fontWeight: FontWeight.w700)),
                  ),
                ),
                const SizedBox(height: 24),
                TextButton(
                  onPressed: () async {
                    await FirebaseAuth.instance.signOut();
                  },
                  child: Text('Sign out or use another account',
                    style: AppText.bodySm.copyWith(fontWeight: FontWeight.w600)),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ── Loading view ─────────────────────────────────────────
class _LoadingView extends StatelessWidget {
  const _LoadingView();

  @override
  Widget build(BuildContext context) => const Scaffold(
    backgroundColor: AppColors.surfaceBase,
    body: Center(
      child: CircularProgressIndicator(color: AppColors.orange),
    ),
  );
}
