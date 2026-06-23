import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:image_picker/image_picker.dart';
import 'package:http/http.dart' as http;
import 'dart:convert';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_text.dart';

// Google Maps API key (same one used in AndroidManifest)
const _mapsKey = 'AIzaSyBH5ihxxGTSMzHs1U39mAR43kgbXNmTToA';

const _services = [
  ('laundry', 'Laundry'),
  ('haircut', 'Haircut'),
  ('cleaning', 'Cleaning'),
  ('grocery_delivery', 'Grocery Delivery'),
  ('car_wash', 'Car Wash'),
  ('handyman', 'Handyman'),
];

class KycSubmissionScreen extends StatefulWidget {
  final Map<String, dynamic>? userData;

  const KycSubmissionScreen({super.key, this.userData});

  @override
  State<KycSubmissionScreen> createState() => _KycSubmissionScreenState();
}

class _KycSubmissionScreenState extends State<KycSubmissionScreen> {
  final _form = GlobalKey<FormState>();
  final _picker = ImagePicker();

  // Controllers
  late final TextEditingController _nameCtrl;
  late final TextEditingController _phoneCtrl;
  late final TextEditingController _idNumCtrl;
  late final TextEditingController _addressCtrl;

  String _idType = 'SA ID';
  XFile? _idFront;
  XFile? _selfie;
  final Set<String> _selectedServices = {};

  // Address autocomplete state
  List<Map<String, String>> _addressSuggestions = [];
  bool _loadingSuggestions = false;
  bool _submitting = false;
  String? _submitError;

  @override
  void initState() {
    super.initState();
    final d = widget.userData;
    _nameCtrl = TextEditingController(text: d?['name'] as String? ?? '');
    _phoneCtrl = TextEditingController(text: d?['phone'] as String? ?? '');
    _idNumCtrl = TextEditingController();
    _addressCtrl = TextEditingController();

    // Pre-select services from previous submission if re-submitting after rejection
    final prevServices = d?['services'] as List<dynamic>?;
    if (prevServices != null) {
      _selectedServices.addAll(prevServices.cast<String>());
    }
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _phoneCtrl.dispose();
    _idNumCtrl.dispose();
    _addressCtrl.dispose();
    super.dispose();
  }

  // ── Places Autocomplete ──────────────────────────────────
  Future<void> _searchAddress(String query) async {
    if (query.length < 3) {
      setState(() => _addressSuggestions = []);
      return;
    }
    setState(() => _loadingSuggestions = true);

    try {
      final uri = Uri.https(
        'maps.googleapis.com',
        '/maps/api/place/autocomplete/json',
        {
          'input': query,
          'key': _mapsKey,
          'components': 'country:za',
          'types': 'address',
        },
      );
      final res = await http.get(uri);
      final body = jsonDecode(res.body) as Map<String, dynamic>;
      final predictions = (body['predictions'] as List? ?? [])
          .cast<Map<String, dynamic>>();
      setState(() {
        _addressSuggestions = predictions
            .map(
              (p) => {
                'description': p['description'] as String,
                'place_id': p['place_id'] as String,
              },
            )
            .toList();
      });
    } catch (_) {
      setState(() => _addressSuggestions = []);
    } finally {
      setState(() => _loadingSuggestions = false);
    }
  }

  // ── Image Pickers ────────────────────────────────────────
  Future<void> _pickIdFront() async {
    final img = await _picker.pickImage(
      source: ImageSource.gallery,
      imageQuality: 80,
      maxWidth: 1200,
    );
    if (img != null) setState(() => _idFront = img);
  }

  Future<void> _captureSelfie() async {
    final img = await _picker.pickImage(
      source: ImageSource.camera,
      preferredCameraDevice: CameraDevice.front,
      imageQuality: 80,
      maxWidth: 800,
    );
    if (img != null) setState(() => _selfie = img);
  }

  // ── Upload to Firebase Storage ───────────────────────────
  Future<String> _uploadFile(XFile file, String path) async {
    final ref = FirebaseStorage.instance.ref(path);
    final task = await ref.putFile(File(file.path));
    return task.ref.getDownloadURL();
  }

  // ── Submit ───────────────────────────────────────────────
  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    if (_idFront == null) {
      setState(() => _submitError = 'Please upload a photo of your ID.');
      return;
    }
    if (_selfie == null) {
      setState(() => _submitError = 'Please take a selfie.');
      return;
    }
    if (_selectedServices.isEmpty) {
      setState(() => _submitError = 'Select at least one service you offer.');
      return;
    }

    setState(() {
      _submitting = true;
      _submitError = null;
    });

    try {
      final uid = FirebaseAuth.instance.currentUser!.uid;

      // Upload images in parallel
      final results = await Future.wait([
        _uploadFile(_idFront!, 'kyc/$uid/id_front.jpg'),
        _uploadFile(_selfie!, 'kyc/$uid/selfie.jpg'),
      ]);
      final idFrontUrl = results[0];
      final selfieUrl = results[1];

      // Call Cloud Function
      final fn = FirebaseFunctions.instance.httpsCallable('submitProviderKyc');
      await fn.call({
        'fullName': _nameCtrl.text.trim(),
        'phone': _phoneCtrl.text.trim(),
        'idType': _idType,
        'idNumber': _idNumCtrl.text.trim(),
        'idFrontUrl': idFrontUrl,
        'selfieUrl': selfieUrl,
        'address': _addressCtrl.text.trim(),
        'services': _selectedServices.toList(),
      });

      // The gate screen (listening to Firestore) will auto-navigate to pending_approval
    } on FirebaseFunctionsException catch (e) {
      setState(
        () =>
            _submitError = e.message ?? 'Submission failed. Please try again.',
      );
    } catch (e) {
      setState(() => _submitError = 'Submission failed. Please try again.');
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  // ── Build ────────────────────────────────────────────────
  @override
  Widget build(BuildContext context) {
    final rejectionReason = widget.userData?['rejectionReason'] as String?;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.dark,
      ),
      child: Scaffold(
        backgroundColor: AppColors.surfaceBase,
        body: SafeArea(
          child: Form(
            key: _form,
            child: ListView(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
              children: [
                // Header
                Text(
                  'Provider verification',
                  style: AppText.title.copyWith(fontSize: 26),
                ),
                const SizedBox(height: 8),
                Text(
                  'We need to verify your identity before you can start taking jobs. '
                  'This usually takes under 24 hours.',
                  style: AppText.bodyMd.copyWith(color: AppColors.muted),
                ),
                const SizedBox(height: 16),

                // Rejection banner
                if (rejectionReason != null) ...[
                  _Banner(
                    color: AppColors.error.withValues(alpha: 0.1),
                    icon: Icons.cancel_outlined,
                    iconColor: AppColors.error,
                    text:
                        'Previous submission was rejected: $rejectionReason\n\nPlease update your details and resubmit.',
                  ),
                  const SizedBox(height: 16),
                ],

                // ── Section: Personal Details ────────────────
                _SectionHeader('Personal details'),
                const SizedBox(height: 12),
                _field(
                  controller: _nameCtrl,
                  label: 'Full name (as on ID)',
                  validator: (v) =>
                      (v ?? '').trim().isEmpty ? 'Required' : null,
                ),
                const SizedBox(height: 12),
                _field(
                  controller: _phoneCtrl,
                  label: 'Phone number',
                  keyboard: TextInputType.phone,
                ),
                const SizedBox(height: 12),

                // ID Type
                DropdownButtonFormField<String>(
                  initialValue: _idType,
                  decoration: _inputDeco('ID type'),
                  items: const [
                    DropdownMenuItem(
                      value: 'SA ID',
                      child: Text('South African ID'),
                    ),
                    DropdownMenuItem(
                      value: 'Passport',
                      child: Text('Passport'),
                    ),
                  ],
                  onChanged: (v) => setState(() => _idType = v!),
                ),
                const SizedBox(height: 12),
                _field(
                  controller: _idNumCtrl,
                  label: _idType == 'SA ID'
                      ? 'SA ID number'
                      : 'Passport number',
                  keyboard: TextInputType.number,
                  validator: (v) =>
                      (v ?? '').trim().isEmpty ? 'Required' : null,
                ),

                const SizedBox(height: 24),

                // ── Section: Documents ───────────────────────
                _SectionHeader('Identity documents'),
                const SizedBox(height: 12),

                _PhotoPicker(
                  label: 'ID photo (front)',
                  hint: 'Tap to upload from gallery',
                  icon: Icons.badge_outlined,
                  file: _idFront,
                  onTap: _pickIdFront,
                ),
                const SizedBox(height: 12),
                _PhotoPicker(
                  label: 'Selfie',
                  hint: 'Tap to take a selfie',
                  icon: Icons.face_outlined,
                  file: _selfie,
                  onTap: _captureSelfie,
                ),

                const SizedBox(height: 24),

                // ── Section: Home Address ────────────────────
                _SectionHeader('Home address'),
                const SizedBox(height: 12),

                TextFormField(
                  controller: _addressCtrl,
                  decoration: _inputDeco('Start typing your address…'),
                  onChanged: _searchAddress,
                  validator: (v) =>
                      (v ?? '').trim().isEmpty ? 'Required' : null,
                ),

                // Suggestions overlay
                if (_loadingSuggestions)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 8),
                    child: Center(
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  ),
                if (_addressSuggestions.isNotEmpty)
                  Container(
                    margin: const EdgeInsets.only(top: 4),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(12),
                      boxShadow: [
                        BoxShadow(color: Colors.black12, blurRadius: 8),
                      ],
                    ),
                    child: Column(
                      children: _addressSuggestions
                          .map(
                            (s) => ListTile(
                              dense: true,
                              leading: const Icon(
                                Icons.location_on_outlined,
                                size: 18,
                              ),
                              title: Text(
                                s['description']!,
                                style: AppText.bodySm,
                              ),
                              onTap: () {
                                _addressCtrl.text = s['description']!;
                                setState(() => _addressSuggestions = []);
                              },
                            ),
                          )
                          .toList(),
                    ),
                  ),

                const SizedBox(height: 24),

                // ── Section: Services ────────────────────────
                _SectionHeader('Services you offer'),
                const SizedBox(height: 4),
                Text(
                  'Select all that apply.',
                  style: AppText.bodySm.copyWith(color: AppColors.muted),
                ),
                const SizedBox(height: 12),

                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: _services.map((entry) {
                    final (code, label) = entry;
                    final selected = _selectedServices.contains(code);
                    return FilterChip(
                      label: Text(
                        label,
                        style: AppText.bodySm.copyWith(
                          color: selected ? Colors.white : AppColors.dark,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      selected: selected,
                      onSelected: (v) => setState(() {
                        if (v) {
                          _selectedServices.add(code);
                        } else {
                          _selectedServices.remove(code);
                        }
                      }),
                      selectedColor: AppColors.orange,
                      backgroundColor: AppColors.surfaceLow,
                      checkmarkColor: Colors.white,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(20),
                        side: BorderSide(
                          color: selected
                              ? AppColors.orange
                              : AppColors.surfaceMid,
                        ),
                      ),
                    );
                  }).toList(),
                ),

                const SizedBox(height: 32),

                // Error
                if (_submitError != null) ...[
                  _Banner(
                    color: AppColors.error.withValues(alpha: 0.08),
                    icon: Icons.error_outline,
                    iconColor: AppColors.error,
                    text: _submitError!,
                  ),
                  const SizedBox(height: 16),
                ],

                // Submit
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton(
                    onPressed: _submitting ? null : _submit,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.dark,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 18),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                    ),
                    child: _submitting
                        ? const SizedBox(
                            width: 22,
                            height: 22,
                            child: CircularProgressIndicator(
                              color: Colors.white,
                              strokeWidth: 2,
                            ),
                          )
                        : Text(
                            'Submit for review',
                            style: TextStyle(
                              fontFamily: AppText.display,
                              fontWeight: FontWeight.w700,
                              fontSize: 16,
                            ),
                          ),
                  ),
                ),
                const SizedBox(height: 32),
              ],
            ),
          ),
        ),
      ),
    );
  }

  InputDecoration _inputDeco(String label) => InputDecoration(
    labelText: label,
    filled: true,
    fillColor: Colors.white,
    border: OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: BorderSide(color: AppColors.surfaceMid),
    ),
    enabledBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: BorderSide(color: AppColors.surfaceMid),
    ),
    focusedBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: BorderSide(color: AppColors.orange, width: 2),
    ),
  );

  TextFormField _field({
    required TextEditingController controller,
    required String label,
    TextInputType keyboard = TextInputType.text,
    String? Function(String?)? validator,
  }) => TextFormField(
    controller: controller,
    keyboardType: keyboard,
    decoration: _inputDeco(label),
    validator: validator,
  );
}

// ── Reusable widgets ─────────────────────────────────────

class _SectionHeader extends StatelessWidget {
  final String text;
  const _SectionHeader(this.text);

  @override
  Widget build(BuildContext context) => Text(
    text,
    style: AppText.label.copyWith(
      color: AppColors.dark,
      fontWeight: FontWeight.w700,
      fontSize: 13,
      letterSpacing: 0.5,
    ),
  );
}

class _Banner extends StatelessWidget {
  final Color color, iconColor;
  final IconData icon;
  final String text;

  const _Banner({
    required this.color,
    required this.icon,
    required this.iconColor,
    required this.text,
  });

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: color,
      borderRadius: BorderRadius.circular(12),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, color: iconColor, size: 20),
        const SizedBox(width: 10),
        Expanded(
          child: Text(text, style: AppText.bodySm.copyWith(color: iconColor)),
        ),
      ],
    ),
  );
}

class _PhotoPicker extends StatelessWidget {
  final String label, hint;
  final IconData icon;
  final XFile? file;
  final VoidCallback onTap;

  const _PhotoPicker({
    required this.label,
    required this.hint,
    required this.icon,
    required this.file,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final hasFile = file != null;
    return GestureDetector(
      onTap: onTap,
      child: Container(
        height: 110,
        decoration: BoxDecoration(
          color: hasFile
              ? AppColors.success.withValues(alpha: 0.08)
              : AppColors.surfaceLow,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: hasFile ? AppColors.success : AppColors.surfaceMid,
            width: hasFile ? 2 : 1,
          ),
        ),
        child: hasFile
            ? Row(
                children: [
                  ClipRRect(
                    borderRadius: const BorderRadius.only(
                      topLeft: Radius.circular(13),
                      bottomLeft: Radius.circular(13),
                    ),
                    child: Image.file(
                      File(file!.path),
                      width: 100,
                      height: 110,
                      fit: BoxFit.cover,
                    ),
                  ),
                  const SizedBox(width: 14),
                  Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        Icons.check_circle,
                        color: AppColors.success,
                        size: 24,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        label,
                        style: AppText.bodySm.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      Text(
                        'Tap to change',
                        style: AppText.bodySm.copyWith(color: AppColors.muted),
                      ),
                    ],
                  ),
                ],
              )
            : Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(icon, color: AppColors.muted, size: 32),
                  const SizedBox(height: 6),
                  Text(
                    label,
                    style: AppText.bodySm.copyWith(fontWeight: FontWeight.w600),
                  ),
                  Text(
                    hint,
                    style: AppText.bodySm.copyWith(color: AppColors.muted),
                  ),
                ],
              ),
      ),
    );
  }
}
