import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:geolocator/geolocator.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_text.dart';
import 'searching_screen.dart';

// ── Pricing constants ─────────────────────────────────────
const double _callOut       = 30.0;
const double _smallBase     = 80.0;
const double _mediumBase    = 130.0;
const double _largeBase     = 180.0;
const double _ironingAdd    = 30.0;  // medium + large only
const double _delicatesAdd  = 20.0;
const double _whitesAdd     = 15.0;
const double _duvetAdd      = 35.0;
const double _babyAdd       = 20.0;
const double _uniformAdd    = 25.0;
const double _iskropoCommission = 0.20; // 20% on service only

class LaundryOrderScreen extends StatefulWidget {
  const LaundryOrderScreen({super.key});

  @override
  State<LaundryOrderScreen> createState() => _LaundryOrderScreenState();
}

class _LaundryOrderScreenState extends State<LaundryOrderScreen>
    with SingleTickerProviderStateMixin {

  // Step 1 — bag size
  String? _bagSize; // 'small' | 'medium' | 'large'

  // Step 2 — special items
  final Set<String> _specials = {};

  // Step 3 — schedule + ironing
  String _schedule = 'today'; // 'today' | 'tomorrow' | 'date'
  DateTime? _customDate;
  bool _ironing = false;

  // Page controller for steps
  final _pageCtrl = PageController();
  int _step = 0;

  @override
  void dispose() {
    _pageCtrl.dispose();
    super.dispose();
  }

  // ── Pricing ───────────────────────────────────────────────
  double get _basePrice {
    switch (_bagSize) {
      case 'small':  return _smallBase;
      case 'medium': return _mediumBase;
      case 'large':  return _largeBase;
      default:       return 0;
    }
  }

  double get _specialsTotal {
    double t = 0;
    if (_specials.contains('delicates')) t += _delicatesAdd;
    if (_specials.contains('whites'))    t += _whitesAdd;
    if (_specials.contains('duvets'))    t += _duvetAdd;
    if (_specials.contains('baby'))      t += _babyAdd;
    if (_specials.contains('uniform'))   t += _uniformAdd;
    return t;
  }

  double get _ironingTotal =>
      (_ironing && _bagSize != 'small') ? _ironingAdd : 0;

  double get _serviceTotal => _basePrice + _specialsTotal + _ironingTotal;
  double get _iskropoFee   => _serviceTotal * _iskropoCommission;
  double get _providerEarns => _serviceTotal - _iskropoFee + _callOut;
  double get _customerPays  => _serviceTotal + _callOut;

  // ── Navigation ────────────────────────────────────────────
  void _nextStep() {
    if (_step < 2) {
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

  bool get _step1Valid => _bagSize != null;

  Future<void> _confirm() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;

    // Try to get customer GPS for radius matching in Cloud Function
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
      'customerId':    user.uid,
      'service':       'laundry',
      'bagSize':       _bagSize,
      'specials':      _specials.toList(),
      'ironing':       _ironing,
      'schedule':      _schedule,
      'customDate':    _customDate?.toIso8601String(),
      'status':        'pending',
      'providerId':    null,
      'customerLat':   customerLat,
      'customerLng':   customerLng,
      'createdAt':     FieldValue.serverTimestamp(),
      'pricing': {
        'serviceTotal':  _serviceTotal,
        'callOut':       _callOut,
        'customerPays':  _customerPays,
        'iskropoFee':    _iskropoFee,
        'providerEarns': _providerEarns,
      },
    };

    // Write booking to Firestore — Cloud Function triggers from here
    final docRef = await FirebaseFirestore.instance
        .collection('bookings')
        .add(data);

    if (!mounted) return;

    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => SearchingScreen(
          bookingData: data,
          bookingId:   docRef.id,
        ),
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
                  _Step1BagSize(
                    selected: _bagSize,
                    onSelect: (s) => setState(() => _bagSize = s),
                  ),
                  _Step2Specials(
                    selected:  _specials,
                    onToggle:  (s) => setState(() {
                      _specials.contains(s)
                          ? _specials.remove(s)
                          : _specials.add(s);
                    }),
                  ),
                  _Step3Schedule(
                    schedule:     _schedule,
                    customDate:   _customDate,
                    ironing:      _ironing,
                    bagSize:      _bagSize,
                    customerPays: _customerPays,
                    serviceTotal: _serviceTotal,
                    callOut:      _callOut,
                    iskropoFee:   _iskropoFee,
                    providerEarns: _providerEarns,
                    onSchedule:   (s) => setState(() => _schedule = s),
                    onDate:       (d) => setState(() => _customDate = d),
                    onIroning:    (v) => setState(() => _ironing = v),
                  ),
                ],
              ),
            ),
            _BottomCTA(
              step:      _step,
              canNext:   _step == 0 ? _step1Valid : true,
              total:     _customerPays,
              onNext:    _step < 2 ? _nextStep : null,
              onConfirm: _step == 2 ? _confirm : null,
            ),
          ],
        ),
      ),
    );
  }
}

// ──────────────────────────────────────────────────────────
// TOP BAR
// ──────────────────────────────────────────────────────────
class _TopBar extends StatelessWidget {
  final int          step;
  final VoidCallback? onBack;
  const _TopBar({required this.step, this.onBack});

  static const _titles = ['How much laundry?', 'Any special items?', 'When + extras'];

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
                  Text('Laundry', style: AppText.bodySm),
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
// STEP INDICATOR
// ──────────────────────────────────────────────────────────
class _StepIndicator extends StatelessWidget {
  final int current;
  const _StepIndicator({required this.current});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
      child: Row(
        children: List.generate(3, (i) {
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
                if (i < 2) const SizedBox(width: 6),
              ],
            ),
          );
        }),
      ),
    );
  }
}

// ──────────────────────────────────────────────────────────
// STEP 1 — BAG SIZE
// ──────────────────────────────────────────────────────────
class _Step1BagSize extends StatelessWidget {
  final String?              selected;
  final ValueChanged<String> onSelect;
  const _Step1BagSize({required this.selected, required this.onSelect});

  static const _sizes = [
    _BagOption('small',  '1–2 bags',  'A few items, quick wash',       'R80',  PhosphorIconsBold.bagSimple),
    _BagOption('medium', '3–4 bags',  'Regular weekly laundry',        'R130', PhosphorIconsBold.shoppingBag),
    _BagOption('large',  '5+ bags',   'Big load, family wash or more', 'R180', PhosphorIconsBold.package),
  ];

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
      child: Column(
        children: _sizes.map((opt) {
          final active = selected == opt.key;
          return GestureDetector(
            onTap: () => onSelect(opt.key),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              margin: const EdgeInsets.only(bottom: 12),
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: active
                    ? AppColors.orange.withValues(alpha: 0.06)
                    : AppColors.surfaceLow,
                borderRadius: BorderRadius.circular(22),
                border: Border.all(
                  color: active
                      ? AppColors.orange.withValues(alpha: 0.5)
                      : Colors.transparent,
                  width: 2,
                ),
              ),
              child: Row(
                children: [
                  Container(
                    width: 56, height: 56,
                    decoration: BoxDecoration(
                      gradient: active ? AppColors.brandGradient : null,
                      color: active ? null : AppColors.surfaceMid,
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Center(
                      child: PhosphorIcon(opt.icon,
                        color: active ? Colors.white : AppColors.muted,
                        size: 26),
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(opt.label,
                          style: AppText.title.copyWith(
                            fontSize: 17,
                            color: active ? AppColors.dark : AppColors.muted,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(opt.description,
                          style: AppText.bodySm.copyWith(fontSize: 12)),
                      ],
                    ),
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(opt.price,
                        style: AppText.price.copyWith(
                          fontSize: 22,
                          color: active ? AppColors.orange : AppColors.muted,
                        ),
                      ),
                      Text('+ R30 call-out',
                        style: AppText.bodySm.copyWith(fontSize: 10)),
                    ],
                  ),
                ],
              ),
            ),
          );
        }).toList(),
      ),
    );
  }
}

class _BagOption {
  final String          key;
  final String          label;
  final String          description;
  final String          price;
  final PhosphorIconData icon;
  const _BagOption(this.key, this.label, this.description, this.price, this.icon);
}

// ──────────────────────────────────────────────────────────
// STEP 2 — SPECIAL ITEMS
// ──────────────────────────────────────────────────────────
class _Step2Specials extends StatelessWidget {
  final Set<String>        selected;
  final ValueChanged<String> onToggle;
  const _Step2Specials({required this.selected, required this.onToggle});

  static const _items = [
    _SpecialItem('delicates', 'Delicates',      '+R20', PhosphorIconsBold.tShirt),
    _SpecialItem('whites',    'Whites',          '+R15', PhosphorIconsBold.sun),
    _SpecialItem('duvets',    'Duvets/Blankets', '+R35', PhosphorIconsBold.bed),
    _SpecialItem('baby',      'Baby clothes',    '+R20', PhosphorIconsBold.baby),
    _SpecialItem('uniform',   'Work uniform',    '+R25', PhosphorIconsBold.briefcase),
  ];

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Select any items that need special treatment. Each adds a small fee.',
            style: AppText.bodyMd,
          ),
          const SizedBox(height: 16),
          Text('NONE — skip if no special items',
            style: AppText.bodySm.copyWith(fontSize: 11)),
          const SizedBox(height: 12),
          ..._items.map((item) {
            final active = selected.contains(item.key);
            return GestureDetector(
              onTap: () => onToggle(item.key),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.symmetric(
                    horizontal: 16, vertical: 14),
                decoration: BoxDecoration(
                  color: active
                      ? AppColors.orange.withValues(alpha: 0.06)
                      : AppColors.surfaceLow,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: active
                        ? AppColors.orange.withValues(alpha: 0.4)
                        : Colors.transparent,
                    width: 1.5,
                  ),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 38, height: 38,
                      decoration: BoxDecoration(
                        gradient: active ? AppColors.brandGradient : null,
                        color:    active ? null : AppColors.surfaceMid,
                        borderRadius: BorderRadius.circular(11),
                      ),
                      child: Center(
                        child: PhosphorIcon(item.icon,
                          color: active ? Colors.white : AppColors.muted,
                          size: 18),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(item.label,
                        style: AppText.chip.copyWith(
                          fontSize: 14,
                          color: active ? AppColors.dark : AppColors.muted,
                        ),
                      ),
                    ),
                    Text(item.price,
                      style: AppText.bodySm.copyWith(
                        color: active ? AppColors.orange : AppColors.muted,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(width: 10),
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 200),
                      width: 22, height: 22,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: active ? AppColors.brandGradient : null,
                        border: active ? null : Border.all(
                          color: AppColors.surfaceHigh, width: 1.5),
                      ),
                      child: active
                          ? const Center(
                              child: Icon(Icons.check,
                                  color: Colors.white, size: 13))
                          : null,
                    ),
                  ],
                ),
              ),
            );
          }),
        ],
      ),
    );
  }
}

class _SpecialItem {
  final String          key;
  final String          label;
  final String          price;
  final PhosphorIconData icon;
  const _SpecialItem(this.key, this.label, this.price, this.icon);
}

// ──────────────────────────────────────────────────────────
// STEP 3 — SCHEDULE + IRONING + PRICE SUMMARY
// ──────────────────────────────────────────────────────────
class _Step3Schedule extends StatelessWidget {
  final String    schedule;
  final DateTime? customDate;
  final bool      ironing;
  final String?   bagSize;
  final double    customerPays;
  final double    serviceTotal;
  final double    callOut;
  final double    iskropoFee;
  final double    providerEarns;
  final ValueChanged<String>   onSchedule;
  final ValueChanged<DateTime> onDate;
  final ValueChanged<bool>     onIroning;

  const _Step3Schedule({
    required this.schedule,
    required this.customDate,
    required this.ironing,
    required this.bagSize,
    required this.customerPays,
    required this.serviceTotal,
    required this.callOut,
    required this.iskropoFee,
    required this.providerEarns,
    required this.onSchedule,
    required this.onDate,
    required this.onIroning,
  });

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Schedule
          Text('WHEN DO YOU WANT IT COLLECTED?', style: AppText.label),
          const SizedBox(height: 12),
          Row(
            children: [
              _scheduleChip(context, 'today',    'Today'),
              const SizedBox(width: 8),
              _scheduleChip(context, 'tomorrow', 'Tomorrow'),
              const SizedBox(width: 8),
              _scheduleChip(context, 'date',
                customDate != null
                    ? '${customDate!.day}/${customDate!.month}'
                    : 'Pick date'),
            ],
          ),

          const SizedBox(height: 28),

          // Ironing (medium + large only)
          if (bagSize != 'small') ...[
            Text('ADD-ONS', style: AppText.label),
            const SizedBox(height: 12),
            GestureDetector(
              onTap: () => onIroning(!ironing),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: ironing
                      ? AppColors.orange.withValues(alpha: 0.06)
                      : AppColors.surfaceLow,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(
                    color: ironing
                        ? AppColors.orange.withValues(alpha: 0.4)
                        : Colors.transparent,
                    width: 1.5,
                  ),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 42, height: 42,
                      decoration: BoxDecoration(
                        gradient: ironing ? AppColors.brandGradient : null,
                        color:    ironing ? null : AppColors.surfaceMid,
                        borderRadius: BorderRadius.circular(13),
                      ),
                      child: Center(
                        child: PhosphorIcon(
                          PhosphorIconsBold.thermometerSimple,
                          color: ironing ? Colors.white : AppColors.muted,
                          size: 20),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Add ironing',
                            style: AppText.chip.copyWith(
                              fontSize: 14,
                              color: ironing ? AppColors.dark : AppColors.muted,
                            ),
                          ),
                          Text('Crisp and flat, ready to wear',
                            style: AppText.bodySm.copyWith(fontSize: 11)),
                        ],
                      ),
                    ),
                    Text('+R30',
                      style: AppText.price.copyWith(
                        fontSize: 16,
                        color: ironing ? AppColors.orange : AppColors.muted,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 28),
          ],

          // Price breakdown
          Text('PRICE BREAKDOWN', style: AppText.label),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: AppColors.surfaceLow,
              borderRadius: BorderRadius.circular(20),
            ),
            child: Column(
              children: [
                _priceRow('Service', 'R${serviceTotal.toStringAsFixed(0)}'),
                const SizedBox(height: 8),
                _priceRow('Call-out fee', 'R${callOut.toStringAsFixed(0)}'),
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: Divider(color: AppColors.surfaceMid, thickness: 1),
                ),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text('You pay',
                      style: AppText.chip.copyWith(
                          fontSize: 15, color: AppColors.dark)),
                    Text('R${customerPays.toStringAsFixed(0)}',
                      style: AppText.price),
                  ],
                ),
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppColors.success.withValues(alpha: 0.06),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    children: [
                      PhosphorIcon(PhosphorIconsBold.checkCircle,
                        color: AppColors.success, size: 16),
                      const SizedBox(width: 8),
                      Text(
                        'Provider earns R${providerEarns.toStringAsFixed(0)} · Iskropo fee R${iskropoFee.toStringAsFixed(0)}',
                        style: AppText.bodySm.copyWith(
                          color: AppColors.success,
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _scheduleChip(BuildContext context, String key, String label) {
    final active = schedule == key;
    return Expanded(
      child: GestureDetector(
        onTap: () async {
          if (key == 'date') {
            final picked = await showDatePicker(
              context:      context,
              initialDate:  DateTime.now().add(const Duration(days: 2)),
              firstDate:    DateTime.now().add(const Duration(days: 1)),
              lastDate:     DateTime.now().add(const Duration(days: 30)),
            );
            if (picked != null) {
              onDate(picked);
              onSchedule('date');
            }
          } else {
            onSchedule(key);
          }
        },
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.symmetric(vertical: 12),
          decoration: BoxDecoration(
            gradient: active ? AppColors.brandGradient : null,
            color:    active ? null : AppColors.surfaceLow,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Center(
            child: Text(label,
              style: AppText.chip.copyWith(
                fontSize: 13,
                color: active ? Colors.white : AppColors.muted,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _priceRow(String label, String value) => Row(
    mainAxisAlignment: MainAxisAlignment.spaceBetween,
    children: [
      Text(label, style: AppText.bodySm),
      Text(value, style: AppText.bodySm.copyWith(
        color: AppColors.dark, fontWeight: FontWeight.w700)),
    ],
  );
}

// ──────────────────────────────────────────────────────────
// BOTTOM CTA
// ──────────────────────────────────────────────────────────
class _BottomCTA extends StatelessWidget {
  final int          step;
  final bool         canNext;
  final double       total;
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
    final safePad = MediaQuery.of(context).padding.bottom;
    final isLast  = step == 2;

    return Container(
      padding: EdgeInsets.fromLTRB(20, 14, 20, 14 + safePad),
      decoration: const BoxDecoration(
        color: Colors.white,
        boxShadow: [
          BoxShadow(
            color:      Color(0x14000000),
            blurRadius: 20,
            offset:     Offset(0, -4),
          ),
        ],
      ),
      child: SizedBox(
        height: 56,
        child: ElevatedButton(
          onPressed: canNext ? (isLast ? onConfirm : onNext) : null,
          style: ElevatedButton.styleFrom(
            backgroundColor: canNext ? AppColors.orange : AppColors.surfaceMid,
            foregroundColor: Colors.white,
            elevation: 0,
            shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(18)),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                isLast
                    ? 'Find me a provider  ·  R${total.toStringAsFixed(0)}'
                    : step == 0
                        ? 'Next — add special items'
                        : 'Next — pick a time',
                style: TextStyle(
                  fontFamily:  AppText.display,
                  fontWeight:  FontWeight.w800,
                  fontSize:    15,
                ),
              ),
              if (!isLast) ...[
                const SizedBox(width: 8),
                const Icon(Icons.arrow_forward_rounded, size: 18),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
