import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:geolocator/geolocator.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_text.dart';
import 'searching_screen.dart';

// ── Pricing ───────────────────────────────────────────────
const double _barberCallOut    = 30.0;
const double _shapeUpBase      = 80.0;
const double _taperBase        = 100.0;
const double _fullCutBase      = 120.0;
const double _beardTrimAdd     = 30.0;
const double _beardShapeAdd    = 40.0;
const double _cleanShaveAdd    = 50.0;
const double _barberCommission = 0.20;

class BarberOrderScreen extends StatefulWidget {
  const BarberOrderScreen({super.key});

  @override
  State<BarberOrderScreen> createState() => _BarberOrderScreenState();
}

class _BarberOrderScreenState extends State<BarberOrderScreen>
    with SingleTickerProviderStateMixin {

  String? _cutType;   // 'shape_up' | 'taper' | 'full_cut'
  String? _beardWork; // null | 'trim' | 'shape' | 'clean_shave'
  String  _schedule  = 'today';

  final _pageCtrl = PageController();
  int _step = 0;

  @override
  void dispose() {
    _pageCtrl.dispose();
    super.dispose();
  }

  // ── Pricing ───────────────────────────────────────────────
  double get _basePrice {
    switch (_cutType) {
      case 'shape_up':  return _shapeUpBase;
      case 'taper':     return _taperBase;
      case 'full_cut':  return _fullCutBase;
      default:          return 0;
    }
  }

  double get _beardPrice {
    switch (_beardWork) {
      case 'trim':        return _beardTrimAdd;
      case 'shape':       return _beardShapeAdd;
      case 'clean_shave': return _cleanShaveAdd;
      default:            return 0;
    }
  }

  double get _serviceTotal  => _basePrice + _beardPrice;
  double get _iskropoFee    => _serviceTotal * _barberCommission;
  double get _providerEarns => _serviceTotal - _iskropoFee + _barberCallOut;
  double get _customerPays  => _serviceTotal + _barberCallOut;

  void _nextStep() {
    if (_step < 1) {
      setState(() => _step++);
      _pageCtrl.animateToPage(_step,
          duration: const Duration(milliseconds: 350),
          curve: Curves.easeOutCubic);
    }
  }

  void _prevStep() {
    if (_step > 0) {
      setState(() => _step--);
      _pageCtrl.animateToPage(_step,
          duration: const Duration(milliseconds: 350),
          curve: Curves.easeOutCubic);
    }
  }

  bool get _step1Valid => _cutType != null;

  Future<void> _confirm() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;

    double? customerLat;
    double? customerLng;
    try {
      final pos = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(accuracy: LocationAccuracy.high),
      );
      customerLat = pos.latitude;
      customerLng = pos.longitude;
    } catch (_) {}

    final data = {
      'customerId':  user.uid,
      'service':     'barber',
      'cutType':     _cutType,
      'beardWork':   _beardWork,
      'schedule':    _schedule,
      'status':      'pending',
      'providerId':  null,
      'customerLat': customerLat,
      'customerLng': customerLng,
      'createdAt':   FieldValue.serverTimestamp(),
      'pricing': {
        'serviceTotal':  _serviceTotal,
        'callOut':       _barberCallOut,
        'customerPays':  _customerPays,
        'iskropoFee':    _iskropoFee,
        'providerEarns': _providerEarns,
      },
    };

    final docRef = await FirebaseFirestore.instance
        .collection('bookings')
        .add(data);

    if (!mounted) return;
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => SearchingScreen(bookingData: data, bookingId: docRef.id),
      ),
    );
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
        body: Column(
          children: [
            _TopBar(step: _step, onBack: _step > 0 ? _prevStep : null),
            _StepIndicator(current: _step),
            Expanded(
              child: PageView(
                controller: _pageCtrl,
                physics:    const NeverScrollableScrollPhysics(),
                children: [
                  _Step1CutType(
                    selected: _cutType,
                    onSelect: (s) => setState(() => _cutType = s),
                  ),
                  _Step2Extras(
                    beardWork:    _beardWork,
                    schedule:     _schedule,
                    customerPays: _customerPays,
                    serviceTotal: _serviceTotal,
                    providerEarns: _providerEarns,
                    onBeard:      (v) => setState(() => _beardWork = v),
                    onSchedule:   (s) => setState(() => _schedule = s),
                  ),
                ],
              ),
            ),
            _BottomCTA(
              step:      _step,
              canNext:   _step == 0 ? _step1Valid : true,
              total:     _customerPays,
              onNext:    _step < 1 ? _nextStep : null,
              onConfirm: _step == 1 ? _confirm : null,
            ),
          ],
        ),
      ),
    );
  }
}

// ──────────────────────────────────────────────────────────
class _TopBar extends StatelessWidget {
  final int           step;
  final VoidCallback? onBack;
  const _TopBar({required this.step, this.onBack});

  static const _titles = ['What cut do you want?', 'Beard + schedule'];

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      bottom: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 20, 0),
        child: Row(
          children: [
            GestureDetector(
              onTap: onBack ?? () => Navigator.of(context).pop(),
              child: Container(
                width: 44, height: 44,
                decoration: BoxDecoration(
                  color: AppColors.surfaceLow, shape: BoxShape.circle),
                child: Center(
                  child: PhosphorIcon(PhosphorIconsBold.arrowLeft,
                    color: AppColors.dark, size: 20),
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Barber', style: AppText.bodySm),
                  Text(_titles[step], style: AppText.title.copyWith(fontSize: 18)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ──────────────────────────────────────────────────────────
class _StepIndicator extends StatelessWidget {
  final int current;
  const _StepIndicator({required this.current});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
      child: Row(
        children: List.generate(2, (i) {
          final done   = i < current;
          final active = i == current;
          return Expanded(
            child: Row(
              children: [
                Expanded(
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 300),
                    height: 4,
                    decoration: BoxDecoration(
                      color: (done || active)
                          ? AppColors.orange
                          : AppColors.surfaceMid,
                      borderRadius: BorderRadius.circular(99),
                    ),
                  ),
                ),
                if (i < 1) const SizedBox(width: 6),
              ],
            ),
          );
        }),
      ),
    );
  }
}

// ──────────────────────────────────────────────────────────
// Step 1 — Cut type
// ──────────────────────────────────────────────────────────
class _Step1CutType extends StatelessWidget {
  final String?              selected;
  final ValueChanged<String> onSelect;
  const _Step1CutType({required this.selected, required this.onSelect});

  static const _options = [
    _CutOption('shape_up',  'Shape-Up',  'Clean edges & lines',       'R80',  PhosphorIconsBold.scissors),
    _CutOption('taper',     'Taper/Fade','Gradual fade, any length',  'R100', PhosphorIconsBold.arrowDown),
    _CutOption('full_cut',  'Full Cut',  'Full style & shape',        'R120', PhosphorIconsBold.star),
  ];

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
      children: _options.map((opt) {
        final active = selected == opt.value;
        return GestureDetector(
          onTap: () => onSelect(opt.value),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            margin: const EdgeInsets.only(bottom: 12),
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              gradient: active ? AppColors.brandGradient : null,
              color:    active ? null : Colors.white,
              borderRadius: BorderRadius.circular(20),
              border: active ? null : Border.all(color: AppColors.surfaceMid),
              boxShadow: active
                  ? [BoxShadow(color: AppColors.orange.withValues(alpha: 0.3),
                      blurRadius: 16, offset: const Offset(0, 6))]
                  : [],
            ),
            child: Row(
              children: [
                Container(
                  width: 48, height: 48,
                  decoration: BoxDecoration(
                    color: active
                        ? Colors.white.withValues(alpha: 0.2)
                        : AppColors.surfaceLow,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Center(
                    child: PhosphorIcon(opt.icon,
                      color: active ? Colors.white : AppColors.orange, size: 22),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(opt.label,
                        style: AppText.chip.copyWith(
                          fontSize: 15,
                          color: active ? Colors.white : AppColors.dark,
                        )),
                      Text(opt.subtitle,
                        style: AppText.bodySm.copyWith(
                          color: active
                              ? Colors.white.withValues(alpha: 0.8)
                              : AppColors.muted,
                        )),
                    ],
                  ),
                ),
                Text(opt.price,
                  style: AppText.price.copyWith(
                    fontSize: 18,
                    color: active ? Colors.white : AppColors.orange,
                  )),
              ],
            ),
          ),
        );
      }).toList(),
    );
  }
}

class _CutOption {
  final String         value;
  final String         label;
  final String         subtitle;
  final String         price;
  final PhosphorIconData icon;
  const _CutOption(this.value, this.label, this.subtitle, this.price, this.icon);
}

// ──────────────────────────────────────────────────────────
// Step 2 — Beard + schedule
// ──────────────────────────────────────────────────────────
class _Step2Extras extends StatelessWidget {
  final String?              beardWork;
  final String               schedule;
  final double               customerPays;
  final double               serviceTotal;
  final double               providerEarns;
  final ValueChanged<String?> onBeard;
  final ValueChanged<String>  onSchedule;

  const _Step2Extras({
    required this.beardWork,
    required this.schedule,
    required this.customerPays,
    required this.serviceTotal,
    required this.providerEarns,
    required this.onBeard,
    required this.onSchedule,
  });

  static const _beardOptions = [
    _BeardOption('trim',        'Beard Trim',    'R30', PhosphorIconsBold.knife),
    _BeardOption('shape',       'Beard Shape',   'R40', PhosphorIconsBold.sparkle),
    _BeardOption('clean_shave', 'Clean Shave',   'R50', PhosphorIconsBold.star),
  ];

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
      children: [
        Text('Beard work', style: AppText.title.copyWith(fontSize: 16)),
        const SizedBox(height: 4),
        Text('Optional — skip if not needed', style: AppText.bodySm),
        const SizedBox(height: 12),

        // No beard option
        GestureDetector(
          onTap: () => onBeard(null),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
            decoration: BoxDecoration(
              gradient: beardWork == null ? AppColors.brandGradient : null,
              color:    beardWork == null ? null : Colors.white,
              borderRadius: BorderRadius.circular(16),
              border: beardWork == null ? null : Border.all(color: AppColors.surfaceMid),
            ),
            child: Text('No beard work',
              style: AppText.chip.copyWith(
                fontSize: 14,
                color: beardWork == null ? Colors.white : AppColors.muted,
              )),
          ),
        ),

        ..._beardOptions.map((opt) {
          final active = beardWork == opt.value;
          return GestureDetector(
            onTap: () => onBeard(opt.value),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                gradient: active ? AppColors.brandGradient : null,
                color:    active ? null : Colors.white,
                borderRadius: BorderRadius.circular(16),
                border: active ? null : Border.all(color: AppColors.surfaceMid),
              ),
              child: Row(
                children: [
                  PhosphorIcon(opt.icon,
                    color: active ? Colors.white : AppColors.orange, size: 20),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(opt.label,
                      style: AppText.chip.copyWith(
                        fontSize: 14,
                        color: active ? Colors.white : AppColors.dark,
                      )),
                  ),
                  Text(opt.price,
                    style: AppText.price.copyWith(
                      fontSize: 15,
                      color: active ? Colors.white : AppColors.orange,
                    )),
                ],
              ),
            ),
          );
        }),

        const SizedBox(height: 20),
        Text('When?', style: AppText.title.copyWith(fontSize: 16)),
        const SizedBox(height: 12),

        ...[('today', 'Today'), ('tomorrow', 'Tomorrow')].map((s) {
          final active = schedule == s.$1;
          return GestureDetector(
            onTap: () => onSchedule(s.$1),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
              decoration: BoxDecoration(
                gradient: active ? AppColors.brandGradient : null,
                color:    active ? null : Colors.white,
                borderRadius: BorderRadius.circular(16),
                border: active ? null : Border.all(color: AppColors.surfaceMid),
              ),
              child: Text(s.$2,
                style: AppText.chip.copyWith(
                  fontSize: 14,
                  color: active ? Colors.white : AppColors.dark,
                )),
            ),
          );
        }),

        const SizedBox(height: 20),

        // Summary card
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: AppColors.surfaceLow,
            borderRadius: BorderRadius.circular(16),
          ),
          child: Column(
            children: [
              _SummaryRow('Service', 'R${serviceTotal.toStringAsFixed(0)}'),
              _SummaryRow('Call-out fee', 'R${_barberCallOut.toStringAsFixed(0)}'),
              const Divider(height: 16),
              _SummaryRow('Total', 'R${customerPays.toStringAsFixed(0)}', bold: true),
            ],
          ),
        ),
      ],
    );
  }
}

class _BeardOption {
  final String         value;
  final String         label;
  final String         price;
  final PhosphorIconData icon;
  const _BeardOption(this.value, this.label, this.price, this.icon);
}

class _SummaryRow extends StatelessWidget {
  final String label;
  final String value;
  final bool   bold;
  const _SummaryRow(this.label, this.value, {this.bold = false});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Expanded(child: Text(label,
            style: bold
                ? AppText.chip.copyWith(fontSize: 14, color: AppColors.dark)
                : AppText.bodySm)),
          Text(value,
            style: bold
                ? AppText.price.copyWith(fontSize: 16)
                : AppText.chip.copyWith(fontSize: 13, color: AppColors.dark)),
        ],
      ),
    );
  }
}

// ──────────────────────────────────────────────────────────
class _BottomCTA extends StatelessWidget {
  final int           step;
  final bool          canNext;
  final double        total;
  final VoidCallback? onNext;
  final VoidCallback? onConfirm;
  const _BottomCTA({
    required this.step,
    required this.canNext,
    required this.total,
    this.onNext,
    this.onConfirm,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.fromLTRB(20, 14, 20,
          MediaQuery.of(context).padding.bottom + 14),
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(top: BorderSide(color: Color(0xFFEDE8E3))),
      ),
      child: Row(
        children: [
          if (step == 1) ...[
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('Total', style: AppText.bodySm),
                Text('R${total.toStringAsFixed(0)}',
                  style: AppText.price.copyWith(fontSize: 22)),
              ],
            ),
            const SizedBox(width: 16),
          ],
          Expanded(
            child: ElevatedButton(
              onPressed: canNext ? (onNext ?? onConfirm) : null,
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.orange,
                foregroundColor: Colors.white,
                disabledBackgroundColor: AppColors.surfaceMid,
                elevation:       0,
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16)),
                padding: const EdgeInsets.symmetric(vertical: 16),
              ),
              child: Text(
                step == 1 ? 'Find a barber' : 'Next',
                style: TextStyle(
                  fontFamily:  AppText.display,
                  fontWeight:  FontWeight.w800,
                  fontSize:    16,
                  color:       canNext ? Colors.white : AppColors.muted,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
