import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_text.dart';
import '../../../core/models/service_model.dart';
import '../../../core/repositories/service_repository.dart';
import 'verification_gate_screen.dart';

class AuthScreen extends StatefulWidget {
  const AuthScreen({super.key});

  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen>
    with SingleTickerProviderStateMixin {
  final _formKey   = GlobalKey<FormState>();
  final _emailCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  final _nameCtrl  = TextEditingController();
  final _passCtrl  = TextEditingController();

  bool _isLogin     = true;
  bool _obscurePass = true;
  bool _loading     = false;
  String? _errorMsg;

  // Role selection for signup
  String _role = 'customer'; // Default to customer

  // Services offered (providers only — multi-select)
  final Set<String> _services = {'laundry'};
  List<ServiceModel> _activeServices = [];

  late final AnimationController _sheetCtrl;
  late final Animation<Offset>   _sheetSlide;

  @override
  void initState() {
    super.initState();
    _loadServices();
    _sheetCtrl = AnimationController(
        vsync: this, duration: const Duration(milliseconds: 600));
    _sheetSlide = Tween(begin: const Offset(0, 0.3), end: Offset.zero)
        .animate(CurvedAnimation(parent: _sheetCtrl, curve: Curves.easeOutCubic));
    _sheetCtrl.forward();
  }

  Future<void> _loadServices() async {
    final services = await ServiceRepository.getActiveServices();
    if (!mounted) return;
    setState(() {
      _activeServices = services;
      if (_services.isEmpty && services.isNotEmpty) {
        _services.add(services.first.slug);
      }
    });
  }

  @override
  void dispose() {
    _sheetCtrl.dispose();
    _emailCtrl.dispose();
    _phoneCtrl.dispose();
    _nameCtrl.dispose();
    _passCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    setState(() { _loading = true; _errorMsg = null; });

    try {
      if (_isLogin) {
        // ── Sign in ──────────────────────────────────────────
        await FirebaseAuth.instance.signInWithEmailAndPassword(
          email:    _emailCtrl.text.trim(),
          password: _passCtrl.text,
        );
      } else {
        // ── Sign up ──────────────────────────────────────────
        final cred = await FirebaseAuth.instance.createUserWithEmailAndPassword(
          email:    _emailCtrl.text.trim(),
          password: _passCtrl.text,
        );

        // Write user profile to Firestore
        await FirebaseFirestore.instance
            .collection('users')
            .doc(cred.user!.uid)
            .set({
          'uid':       cred.user!.uid,
          'name':      _nameCtrl.text.trim(),
          'email':     _emailCtrl.text.trim(),
          'phone':     _phoneCtrl.text.trim(),
          'role':      _role,
          'createdAt': FieldValue.serverTimestamp(),
          'isVerified':  false,
          'isOnline':    false,
          'services':    _role == 'provider' ? _services.toList() : null,
          'rating':      _role == 'provider' ? 0.0 : null,
          'totalJobs':   _role == 'provider' ? 0 : null,
          'fcmToken':    null,
        });

        // Send email verification
        await cred.user!.sendEmailVerification();
      }

      if (!mounted) return;
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(builder: (_) => const VerificationGateScreen()),
      );
    } on FirebaseAuthException catch (e) {
      setState(() => _errorMsg = _friendlyError(e.code));
    } catch (e) {
      setState(() => _errorMsg = 'Something went wrong. Please try again.');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  String _friendlyError(String code) {
    switch (code) {
      case 'user-not-found':      return 'No account found with that email.';
      case 'wrong-password':      return 'Incorrect password.';
      case 'email-already-in-use': return 'An account with that email already exists.';
      case 'weak-password':       return 'Password must be at least 6 characters.';
      case 'invalid-email':       return 'Please enter a valid email address.';
      case 'invalid-credential':  return 'Email or password is incorrect.';
      default:                    return 'Something went wrong. Please try again.';
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottomPad = MediaQuery.of(context).viewInsets.bottom;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: const SystemUiOverlayStyle(
        statusBarColor:          Colors.transparent,
        statusBarIconBrightness: Brightness.light,
      ),
      child: Scaffold(
        body: Stack(
          children: [
            // Blue gradient background
            Container(
              decoration: const BoxDecoration(gradient: AppColors.splashGradient),
            ),

            // Glow orbs
            Positioned(
              top: -60, left: -80,
              child: _blurOrb(250, const Color(0x731A5FA8)),
            ),
            Positioned(
              bottom: 100, right: -60,
              child: _blurOrb(300, const Color(0x4C0F3460)),
            ),

            // Top wordmark
            Positioned(
              top: 0, left: 0, right: 0,
              child: SafeArea(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 20),
                  child: Row(
                    children: [
                      Container(
                        width: 40, height: 40,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(14),
                          gradient: AppColors.logoGradient,
                        ),
                        child: Center(
                          child: PhosphorIcon(
                            PhosphorIconsBold.lightning,
                            color: Colors.white, size: 20,
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Text("'Skoropo",
                        style: AppText.title.copyWith(
                          color: Colors.white,
                          fontWeight: FontWeight.w900,
                          fontSize: 22,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),

            // Bottom glass sheet
            Align(
              alignment: Alignment.bottomCenter,
              child: SlideTransition(
                position: _sheetSlide,
                child: SingleChildScrollView(
                  padding: EdgeInsets.only(bottom: bottomPad),
                  child: Container(
                    width: double.infinity,
                    decoration: const BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.vertical(top: Radius.circular(36)),
                    ),
                    padding: const EdgeInsets.fromLTRB(28, 28, 28, 32),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        // Handle
                        Center(
                          child: Container(
                            width: 40, height: 4,
                            margin: const EdgeInsets.only(bottom: 24),
                            decoration: BoxDecoration(
                              color: AppColors.surfaceHigh,
                              borderRadius: BorderRadius.circular(99),
                            ),
                          ),
                        ),

                        Text(
                          _isLogin ? 'Welcome back' : 'Join the hustle',
                          style: AppText.headline.copyWith(fontSize: 32),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          _isLogin
                              ? "Sign in to continue to 'Skoropo"
                              : "Create your account — it's free",
                          style: AppText.bodyMd,
                        ),
                        const SizedBox(height: 28),

                        // Login / Register tabs
                        Container(
                          padding: const EdgeInsets.all(4),
                          decoration: BoxDecoration(
                            color: AppColors.surfaceLow,
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: Row(
                            children: [
                              _tab('Sign in', _isLogin,
                                  () => setState(() { _isLogin = true; _errorMsg = null; })),
                              _tab('Create account', !_isLogin,
                                  () => setState(() { _isLogin = false; _errorMsg = null; })),
                            ],
                          ),
                        ),
                        const SizedBox(height: 24),

                        Form(
                          key: _formKey,
                          child: Column(
                            children: [
                              if (!_isLogin) ...[
                                _field(
                                  controller: _nameCtrl,
                                  hint:       'Full name',
                                  icon:       PhosphorIconsRegular.user,
                                  validator:  (v) => (v == null || v.trim().isEmpty)
                                      ? 'Enter your name' : null,
                                ),
                                const SizedBox(height: 14),
                              ],
                              _field(
                                controller: _emailCtrl,
                                hint:       'Email address',
                                icon:       PhosphorIconsRegular.envelope,
                                keyboard:   TextInputType.emailAddress,
                                validator:  (v) => (v == null || !v.contains('@'))
                                    ? 'Enter a valid email' : null,
                              ),
                              const SizedBox(height: 14),
                              if (!_isLogin) ...[
                                _field(
                                  controller: _phoneCtrl,
                                  hint:       'Phone number',
                                  icon:       PhosphorIconsRegular.phone,
                                  keyboard:   TextInputType.phone,
                                  prefix:     '+27 ',
                                  validator:  (v) => (v == null || v.trim().length < 9)
                                      ? 'Enter your phone number' : null,
                                ),
                                const SizedBox(height: 14),

                                // Role selection
                                _RoleSelector(
                                  selected: _role,
                                  onChanged: (r) => setState(() => _role = r),
                                ),
                                const SizedBox(height: 14),

                                // Service selection (providers only)
                                if (_role == 'provider') ...[
                                  _ServiceSelector(
                                    selected:  _services,
                                    activeServices: _activeServices,
                                    onToggle:  (s) => setState(() {
                                      _services.contains(s)
                                          ? _services.remove(s)
                                          : _services.add(s);
                                    }),
                                  ),
                                  const SizedBox(height: 14),
                                ],
                              ],
                              _passwordField(),
                            ],
                          ),
                        ),

                        // Error message
                        if (_errorMsg != null) ...[
                          const SizedBox(height: 14),
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 14, vertical: 10),
                            decoration: BoxDecoration(
                              color: AppColors.error.withValues(alpha: 0.08),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Row(
                              children: [
                                PhosphorIcon(PhosphorIconsRegular.warningCircle,
                                    color: AppColors.error, size: 16),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(_errorMsg!,
                                    style: AppText.bodySm.copyWith(
                                        color: AppColors.error,
                                        fontWeight: FontWeight.w600)),
                                ),
                              ],
                            ),
                          ),
                        ],

                        const SizedBox(height: 28),

                        // CTA button
                        SizedBox(
                          width: double.infinity,
                          height: 56,
                          child: ElevatedButton(
                            onPressed: _loading ? null : _submit,
                            style: ElevatedButton.styleFrom(
                              backgroundColor: AppColors.orange,
                              foregroundColor: Colors.white,
                              elevation: 0,
                              shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(18)),
                            ),
                            child: _loading
                                ? const SizedBox(
                                    width: 22, height: 22,
                                    child: CircularProgressIndicator(
                                        strokeWidth: 2.5, color: Colors.white),
                                  )
                                : Text(
                                    _isLogin ? 'Sign in' : 'Create account',
                                    style: TextStyle(
                                      fontFamily:  AppText.display,
                                      fontWeight:  FontWeight.w800,
                                      fontSize:    16,
                                    ),
                                  ),
                          ),
                        ),

                        const SizedBox(height: 18),
                        Center(
                          child: GestureDetector(
                            onTap: () => setState(() {
                              _isLogin = !_isLogin;
                              _errorMsg = null;
                            }),
                            child: RichText(
                              text: TextSpan(
                                style: AppText.bodySm,
                                children: [
                                  TextSpan(
                                    text: _isLogin
                                        ? "Don't have an account? "
                                        : 'Already have an account? ',
                                  ),
                                  TextSpan(
                                    text: _isLogin ? 'Create one' : 'Sign in',
                                    style: AppText.bodySm.copyWith(
                                      color:      AppColors.orange,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _tab(String label, bool active, VoidCallback onTap) {
    return Expanded(
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: BoxDecoration(
            color:        active ? Colors.white : Colors.transparent,
            borderRadius: BorderRadius.circular(10),
            boxShadow: active
                ? [const BoxShadow(
                    color: Color(0x14000000), blurRadius: 8, offset: Offset(0, 2))]
                : [],
          ),
          child: Text(
            label,
            textAlign: TextAlign.center,
            style: AppText.chip.copyWith(
              color: active ? AppColors.dark : AppColors.muted,
            ),
          ),
        ),
      ),
    );
  }

  Widget _field({
    required TextEditingController controller,
    required String hint,
    required PhosphorIconData icon,
    TextInputType keyboard = TextInputType.text,
    String? prefix,
    String? Function(String?)? validator,
  }) {
    return TextFormField(
      controller:   controller,
      keyboardType: keyboard,
      style:        AppText.input,
      validator:    validator,
      decoration: InputDecoration(
        hintText: hint,
        prefixIcon: Padding(
          padding: const EdgeInsets.only(left: 14, right: 8),
          child: PhosphorIcon(icon, color: AppColors.muted, size: 20),
        ),
        prefixIconConstraints: const BoxConstraints(minWidth: 0, minHeight: 0),
        prefix: prefix != null
            ? Text(prefix,
                style: AppText.input.copyWith(color: AppColors.muted))
            : null,
        filled:    true,
        fillColor: AppColors.surfaceLow,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: const BorderSide(color: AppColors.orange, width: 1.5),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: const BorderSide(color: AppColors.error, width: 1.5),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: const BorderSide(color: AppColors.error, width: 1.5),
        ),
      ),
    );
  }

  Widget _passwordField() {
    return TextFormField(
      controller:  _passCtrl,
      obscureText: _obscurePass,
      style:       AppText.input,
      validator:   (v) => (v == null || v.length < 6)
          ? 'Password must be at least 6 characters' : null,
      decoration: InputDecoration(
        hintText: 'Password',
        prefixIcon: Padding(
          padding: const EdgeInsets.only(left: 14, right: 8),
          child: PhosphorIcon(PhosphorIconsRegular.lockSimple,
              color: AppColors.muted, size: 20),
        ),
        prefixIconConstraints: const BoxConstraints(minWidth: 0, minHeight: 0),
        suffixIcon: GestureDetector(
          onTap: () => setState(() => _obscurePass = !_obscurePass),
          child: Padding(
            padding: const EdgeInsets.only(right: 14),
            child: PhosphorIcon(
              _obscurePass
                  ? PhosphorIconsRegular.eye
                  : PhosphorIconsRegular.eyeSlash,
              color: AppColors.muted, size: 20,
            ),
          ),
        ),
        suffixIconConstraints: const BoxConstraints(minWidth: 0, minHeight: 0),
        filled:    true,
        fillColor: AppColors.surfaceLow,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: const BorderSide(color: AppColors.orange, width: 1.5),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: const BorderSide(color: AppColors.error, width: 1.5),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: const BorderSide(color: AppColors.error, width: 1.5),
        ),
      ),
    );
  }

  Widget _blurOrb(double size, Color color) {
    return ImageFiltered(
      imageFilter: ui.ImageFilter.blur(sigmaX: 60, sigmaY: 60),
      child: Container(
        width: size, height: size,
        decoration: BoxDecoration(shape: BoxShape.circle, color: color),
      ),
    );
  }
}

// ──────────────────────────────────────────────────────────
// SERVICE SELECTOR (providers only)
// ──────────────────────────────────────────────────────────
class _ServiceSelector extends StatelessWidget {
  final Set<String>          selected;
  final List<ServiceModel>   activeServices;
  final ValueChanged<String> onToggle;
  const _ServiceSelector({required this.selected, required this.activeServices, required this.onToggle});

  PhosphorIconData _getIcon(String name) {
    if (name == 'tshirt') return PhosphorIconsBold.tShirt;
    if (name == 'scissors') return PhosphorIconsBold.scissors;
    if (name == 'broom') return PhosphorIconsBold.broom;
    if (name == 'car') return PhosphorIconsBold.carProfile;
    return PhosphorIconsBold.star;
  }

  @override
  Widget build(BuildContext context) {
    if (activeServices.isEmpty) {
      return Text('Loading services...', style: AppText.bodySm);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Services I offer', style: AppText.label),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: activeServices.map((svc) {
            final active = selected.contains(svc.slug);
            return GestureDetector(
              onTap: () => onToggle(svc.slug),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                decoration: BoxDecoration(
                  color: active
                      ? AppColors.orange.withValues(alpha: 0.12)
                      : AppColors.surfaceLow,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: active
                        ? AppColors.orange.withValues(alpha: 0.4)
                        : Colors.transparent,
                    width: 1.5,
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    PhosphorIcon(_getIcon(svc.icon),
                      color: active ? AppColors.orange : AppColors.muted,
                      size: 18),
                    const SizedBox(width: 8),
                    Text(svc.name,
                      style: AppText.chip.copyWith(
                        fontSize: 13,
                        color: active ? AppColors.orange : AppColors.muted,
                      )),
                  ],
                ),
              ),
            );
          }).toList(),
        ),
      ],
    );
  }
}

// ──────────────────────────────────────────────────────────
// ROLE SELECTOR
// ──────────────────────────────────────────────────────────
class _RoleSelector extends StatelessWidget {
  final String             selected;
  final ValueChanged<String> onChanged;
  const _RoleSelector({required this.selected, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('I want to', style: AppText.label),
        const SizedBox(height: 8),
        Row(
          children: [
            _roleChip('customer', 'Book services',
                PhosphorIconsBold.shoppingBag),
            const SizedBox(width: 10),
            _roleChip('provider', 'Offer services',
                PhosphorIconsBold.wrench),
          ],
        ),
      ],
    );
  }

  Widget _roleChip(String role, String label, PhosphorIconData icon) {
    final active = selected == role;
    return Expanded(
      child: GestureDetector(
        onTap: () => onChanged(role),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          padding: const EdgeInsets.symmetric(vertical: 12),
          decoration: BoxDecoration(
            color: active
                ? AppColors.orange.withValues(alpha: 0.08)
                : AppColors.surfaceLow,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: active
                  ? AppColors.orange.withValues(alpha: 0.4)
                  : Colors.transparent,
              width: 1.5,
            ),
          ),
          child: Column(
            children: [
              PhosphorIcon(icon,
                color: active ? AppColors.orange : AppColors.muted,
                size: 22),
              const SizedBox(height: 6),
              Text(label,
                style: AppText.chip.copyWith(
                  fontSize: 12,
                  color: active ? AppColors.orange : AppColors.muted,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
