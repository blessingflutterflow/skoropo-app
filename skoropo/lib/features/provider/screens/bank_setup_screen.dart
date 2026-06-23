import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_text.dart';
import '../../../core/services/paystack_service.dart';

class BankSetupScreen extends StatefulWidget {
  /// If true, shown as a required step before going online.
  final bool required;
  const BankSetupScreen({super.key, this.required = false});

  @override
  State<BankSetupScreen> createState() => _BankSetupScreenState();
}

class _BankSetupScreenState extends State<BankSetupScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameCtrl = TextEditingController();
  final _accountCtrl = TextEditingController();

  String? _selectedBankCode;
  bool _loading = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _prefillName();
  }

  Future<void> _prefillName() async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return;
    final doc = await FirebaseFirestore.instance
        .collection('users')
        .doc(uid)
        .get();
    if (!mounted) return;
    final name = doc.data()?['name'] as String? ?? '';
    if (name.isNotEmpty) _nameCtrl.text = name;
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _accountCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    if (_selectedBankCode == null) {
      setState(() => _error = 'Please select your bank.');
      return;
    }

    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      await PaystackService.createProviderSubaccount(
        businessName: _nameCtrl.text.trim(),
        bankCode: _selectedBankCode!,
        accountNumber: _accountCtrl.text.trim(),
        description: 'Skoropo provider account',
      );

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Bank account verified and saved!'),
          backgroundColor: Color(0xFF22C55E),
        ),
      );
      Navigator.of(context).pop(true); // true = success
    } catch (e) {
      setState(() {
        _loading = false;
        _error = e.toString().replaceAll('Exception: ', '');
      });
    }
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
        appBar: AppBar(
          backgroundColor: Colors.white,
          elevation: 0,
          surfaceTintColor: Colors.transparent,
          automaticallyImplyLeading: !widget.required,
          leading: widget.required
              ? null
              : GestureDetector(
                  onTap: () => Navigator.of(context).pop(),
                  child: const Icon(
                    Icons.arrow_back_ios_new,
                    size: 18,
                    color: AppColors.dark,
                  ),
                ),
          title: Text(
            'Bank details',
            style: AppText.title.copyWith(fontSize: 20),
          ),
          bottom: PreferredSize(
            preferredSize: const Size.fromHeight(1),
            child: Container(height: 1, color: AppColors.surfaceMid),
          ),
        ),
        body: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 24, 20, 40),
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Info banner
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: AppColors.orange.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: AppColors.orange.withValues(alpha: 0.25),
                    ),
                  ),
                  child: Row(
                    children: [
                      PhosphorIcon(
                        PhosphorIconsBold.info,
                        color: AppColors.orange,
                        size: 20,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          'Your bank account is used to receive earnings from completed jobs. It is secured via Paystack.',
                          style: AppText.bodySm.copyWith(fontSize: 12),
                        ),
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 28),

                // Account holder name
                _label('Account holder name'),
                const SizedBox(height: 6),
                TextFormField(
                  controller: _nameCtrl,
                  style: AppText.input.copyWith(fontSize: 15),
                  textCapitalization: TextCapitalization.words,
                  decoration: _inputDeco(
                    hint: 'Full name as on bank account',
                    icon: PhosphorIconsBold.user,
                  ),
                  validator: (v) => (v == null || v.trim().isEmpty)
                      ? 'Name is required'
                      : null,
                ),

                const SizedBox(height: 18),

                // Bank selector
                _label('Bank'),
                const SizedBox(height: 6),
                DropdownButtonFormField<String>(
                  initialValue: _selectedBankCode,
                  style: AppText.input.copyWith(
                    fontSize: 15,
                    color: AppColors.dark,
                  ),
                  decoration: _inputDeco(
                    hint: 'Select your bank',
                    icon: PhosphorIconsBold.bank,
                  ),
                  items: PaystackService.saBanks.entries
                      .map(
                        (e) => DropdownMenuItem(
                          value: e.key,
                          child: Text(e.value),
                        ),
                      )
                      .toList(),
                  onChanged: (v) => setState(() {
                    _selectedBankCode = v;
                    _error = null;
                  }),
                ),

                const SizedBox(height: 18),

                // Account number
                _label('Account number'),
                const SizedBox(height: 6),
                TextFormField(
                  controller: _accountCtrl,
                  style: AppText.input.copyWith(fontSize: 15),
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  maxLength: 16,
                  decoration: _inputDeco(
                    hint: 'e.g. 1234567890',
                    icon: PhosphorIconsBold.creditCard,
                  ).copyWith(counterText: ''),
                  validator: (v) {
                    if (v == null || v.trim().isEmpty) {
                      return 'Account number required';
                    }
                    if (v.trim().length < 8) return 'Account number too short';
                    return null;
                  },
                ),

                const SizedBox(height: 28),

                // Error
                if (_error != null) ...[
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: AppColors.error.withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: AppColors.error.withValues(alpha: 0.3),
                      ),
                    ),
                    child: Row(
                      children: [
                        PhosphorIcon(
                          PhosphorIconsBold.warningCircle,
                          color: AppColors.error,
                          size: 18,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            _error!,
                            style: AppText.bodySm.copyWith(
                              color: AppColors.error,
                              fontSize: 12,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 20),
                ],

                // Submit
                ElevatedButton(
                  onPressed: _loading ? null : _submit,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.orange,
                    foregroundColor: Colors.white,
                    elevation: 0,
                    padding: const EdgeInsets.symmetric(vertical: 18),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                  ),
                  child: _loading
                      ? const SizedBox(
                          width: 22,
                          height: 22,
                          child: CircularProgressIndicator(
                            strokeWidth: 2.5,
                            color: Colors.white,
                          ),
                        )
                      : Text(
                          'Verify & save bank account',
                          style: TextStyle(
                            fontFamily: AppText.display,
                            fontWeight: FontWeight.w800,
                            fontSize: 15,
                            color: Colors.white,
                          ),
                        ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _label(String text) => Text(
    text,
    style: AppText.chip.copyWith(fontSize: 13, color: AppColors.dark),
  );

  InputDecoration _inputDeco({
    required String hint,
    required PhosphorIconData icon,
  }) => InputDecoration(
    hintText: hint,
    hintStyle: AppText.input.copyWith(color: AppColors.muted, fontSize: 14),
    prefixIcon: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14),
      child: PhosphorIcon(icon, color: AppColors.muted, size: 18),
    ),
    prefixIconConstraints: const BoxConstraints(minWidth: 48),
    filled: true,
    fillColor: Colors.white,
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
    errorBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(14),
      borderSide: BorderSide(color: AppColors.error),
    ),
    focusedErrorBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(14),
      borderSide: BorderSide(color: AppColors.error, width: 1.5),
    ),
  );
}
