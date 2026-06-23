import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:firebase_auth/firebase_auth.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_text.dart';

/// Shown while the provider's KYC is in the 'pending' state.
/// The VerificationGateScreen handles navigation once status changes —
/// this screen is purely informational.
class PendingApprovalScreen extends StatelessWidget {
  const PendingApprovalScreen({super.key});

  Future<void> _signOut(BuildContext context) async {
    await FirebaseAuth.instance.signOut();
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
                // Icon
                Container(
                  width: 90, height: 90,
                  decoration: BoxDecoration(
                    color: AppColors.orange.withValues(alpha: 0.1),
                    shape: BoxShape.circle,
                  ),
                  child: const Center(
                    child: Icon(Icons.hourglass_top_rounded,
                      color: AppColors.orange, size: 44),
                  ),
                ),
                const SizedBox(height: 32),

                Text('Application under review',
                  style: AppText.title.copyWith(fontSize: 24),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 14),

                Text(
                  'Our team is reviewing your submitted details. '
                  'This usually takes under 24 hours.\n\n'
                  'You\'ll receive a notification once a decision has been made.',
                  style: AppText.bodyMd.copyWith(color: AppColors.muted),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 40),

                // What's next list
                _StepRow(
                  icon: Icons.verified_user_outlined,
                  text: 'Identity verified by admin',
                ),
                const SizedBox(height: 12),
                _StepRow(
                  icon: Icons.account_balance_outlined,
                  text: 'Add your bank account',
                ),
                const SizedBox(height: 12),
                _StepRow(
                  icon: Icons.check_circle_outline,
                  text: 'Start accepting jobs',
                ),

                const SizedBox(height: 48),

                TextButton(
                  onPressed: () => _signOut(context),
                  child: Text('Sign out',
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

class _StepRow extends StatelessWidget {
  final IconData icon;
  final String text;

  const _StepRow({required this.icon, required this.text});

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Container(
        width: 36, height: 36,
        decoration: BoxDecoration(
          color: AppColors.surfaceLow,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Icon(icon, color: AppColors.orange, size: 20),
      ),
      const SizedBox(width: 14),
      Text(text, style: AppText.bodyMd.copyWith(
        color: AppColors.dark, fontWeight: FontWeight.w600)),
    ],
  );
}
