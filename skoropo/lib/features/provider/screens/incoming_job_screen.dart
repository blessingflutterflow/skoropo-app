import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_text.dart';
import '../../../core/services/location_service.dart';

/// Shown to the provider when a new job is broadcast.
/// Accepts bookingId and the booking data map passed via FCM or deep link.
class IncomingJobScreen extends StatefulWidget {
  final String             bookingId;
  final Map<String, dynamic> bookingData;

  const IncomingJobScreen({
    super.key,
    required this.bookingId,
    required this.bookingData,
  });

  @override
  State<IncomingJobScreen> createState() => _IncomingJobScreenState();
}

class _IncomingJobScreenState extends State<IncomingJobScreen>
    with SingleTickerProviderStateMixin {

  static const _timerSeconds = 90;
  int  _remaining  = _timerSeconds;
  bool _responding = false;
  Timer? _countdown;

  late final AnimationController _pulseCtrl;
  late final Animation<double>   _pulseScale;

  @override
  void initState() {
    super.initState();

    _pulseCtrl = AnimationController(vsync: this, duration: const Duration(milliseconds: 900))
        ..repeat(reverse: true);
    _pulseScale = Tween(begin: 1.0, end: 1.08)
        .animate(CurvedAnimation(parent: _pulseCtrl, curve: Curves.easeInOut));

    // 90-second countdown — auto-decline on expiry
    _countdown = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) { t.cancel(); return; }
      setState(() => _remaining--);
      if (_remaining <= 0) {
        t.cancel();
        _decline(expired: true);
      }
    });
  }

  @override
  void dispose() {
    _countdown?.cancel();
    _pulseCtrl.dispose();
    super.dispose();
  }

  Future<void> _accept() async {
    if (_responding) return;
    setState(() => _responding = true);
    _countdown?.cancel();

    // Write providerId + status to Firestore — SearchingScreen listener picks this up
    await FirebaseFirestore.instance
        .collection('bookings')
        .doc(widget.bookingId)
        .update({
          'status':     'accepted',
          'providerId': widget.bookingData['assignedProviderId'],
          'provider': {
            'name':   widget.bookingData['providerName']   ?? 'Provider',
            'rating': widget.bookingData['providerRating'] ?? 4.5,
          },
          'acceptedAt': FieldValue.serverTimestamp(),
        });

    if (!mounted) return;
    // Navigate provider to active job management screen
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(
        builder: (_) => ActiveJobScreen(
          bookingId:   widget.bookingId,
          bookingData: widget.bookingData,
        ),
      ),
    );
  }

  Future<void> _decline({bool expired = false}) async {
    if (_responding) return;
    setState(() => _responding = true);
    _countdown?.cancel();

    // Keep status pending but record this provider declined — prevents re-showing to same provider
    final uid = widget.bookingData['assignedProviderId'] as String?;
    await FirebaseFirestore.instance
        .collection('bookings')
        .doc(widget.bookingId)
        .update({
          'status':     'pending',
          if (uid != null) 'declinedBy': FieldValue.arrayUnion([uid]),
        });

    if (!mounted) return;
    Navigator.of(context).pop();
  }

  Color get _timerColorValue {
    if (_remaining > 60) return AppColors.success;
    if (_remaining > 30) return const Color(0xFFFF9800);
    return AppColors.error;
  }

  @override
  Widget build(BuildContext context) {
    final pricing   = widget.bookingData['pricing'] as Map<String, dynamic>?;
    final earn      = (pricing?['providerEarns'] as num?)?.toDouble() ?? 0.0;
    final service   = widget.bookingData['service'] as String? ?? 'laundry';
    final bagSize   = widget.bookingData['bagSize']  as String? ?? '';
    final cutType   = widget.bookingData['cutType']  as String? ?? '';
    final specials  = (widget.bookingData['specials'] as List?)?.cast<String>() ?? [];
    final ironing   = widget.bookingData['ironing']  as bool? ?? false;
    final schedule  = widget.bookingData['schedule'] as String? ?? 'today';

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: const SystemUiOverlayStyle(
        statusBarColor:          Colors.transparent,
        statusBarIconBrightness: Brightness.dark,
      ),
      child: Scaffold(
        backgroundColor: AppColors.surfaceBase,
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [

                // ── Header ──────────────────────────────────────
                Row(
                  children: [
                    // Pulsing icon
                    ScaleTransition(
                      scale: _pulseScale,
                      child: Container(
                        width: 52, height: 52,
                        decoration: BoxDecoration(
                          gradient: AppColors.brandGradient,
                          borderRadius: BorderRadius.circular(16),
                          boxShadow: [
                            BoxShadow(
                              color:      AppColors.orange.withValues(alpha: 0.35),
                              blurRadius: 14, offset: const Offset(0, 5),
                            ),
                          ],
                        ),
                        child: Center(
                          child: PhosphorIcon(PhosphorIconsBold.tShirt,
                            color: Colors.white, size: 24),
                        ),
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('New job nearby!',
                            style: AppText.title.copyWith(fontSize: 20)),
                          Text('${service[0].toUpperCase()}${service.substring(1)} request · ${_distanceStr()}',
                            style: AppText.bodySm),
                        ],
                      ),
                    ),
                    // Countdown timer circle
                    _TimerCircle(remaining: _remaining, total: _timerSeconds, color: _timerColorValue),
                  ],
                ),

                const SizedBox(height: 24),

                // ── Earnings card ────────────────────────────────
                Container(
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    gradient: AppColors.brandGradient,
                    borderRadius: BorderRadius.circular(20),
                    boxShadow: [
                      BoxShadow(
                        color:      AppColors.orange.withValues(alpha: 0.3),
                        blurRadius: 20, offset: const Offset(0, 6),
                      ),
                    ],
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('You\'ll earn',
                              style: TextStyle(
                                fontFamily: AppText.body,
                                color: Colors.white.withValues(alpha: 0.8),
                                fontSize: 12,
                              ),
                            ),
                            Text('R${earn.toStringAsFixed(0)}',
                              style: TextStyle(
                                fontFamily: AppText.display,
                                fontWeight: FontWeight.w800,
                                fontSize:   36,
                                color:      Colors.white,
                              ),
                            ),
                            Text('incl. R30 call-out',
                              style: TextStyle(
                                fontFamily: AppText.body,
                                color: Colors.white.withValues(alpha: 0.7),
                                fontSize: 11,
                              ),
                            ),
                          ],
                        ),
                      ),
                      PhosphorIcon(PhosphorIconsBold.currencyDollar,
                        color: Colors.white.withValues(alpha: 0.5), size: 48),
                    ],
                  ),
                ),

                const SizedBox(height: 20),

                // ── Job details ──────────────────────────────────
                if (service == 'barber' && cutType.isNotEmpty) ...[
                  _JobDetailCard(
                    icon:  PhosphorIconsBold.scissors,
                    label: 'Cut type',
                    value: cutType.replaceAll('_', ' ').split(' ')
                        .map((w) => w.isEmpty ? w : w[0].toUpperCase() + w.substring(1))
                        .join(' '),
                  ),
                ] else if (bagSize.isNotEmpty) ...[
                  _JobDetailCard(
                    icon:  PhosphorIconsBold.shoppingBag,
                    label: 'Bag size',
                    value: '${bagSize[0].toUpperCase()}${bagSize.substring(1)} bag',
                  ),
                ],
                const SizedBox(height: 10),
                _JobDetailCard(
                  icon:     PhosphorIconsBold.calendar,
                  label:    schedule == 'today' || service == 'barber' ? 'When' : 'Pickup',
                  value:    schedule == 'today' ? 'Today' : schedule == 'tomorrow' ? 'Tomorrow' : 'Scheduled',
                ),
                if (specials.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  _JobDetailCard(
                    icon:  PhosphorIconsBold.sparkle,
                    label: 'Specials',
                    value: specials.map((s) => s.isEmpty ? s : s[0].toUpperCase() + s.substring(1)).join(', '),
                  ),
                ],
                if (ironing) ...[
                  const SizedBox(height: 10),
                  _JobDetailCard(
                    icon:  PhosphorIconsBold.thermometerSimple,
                    label: 'Add-on',
                    value: 'Ironing included',
                  ),
                ],

                const Spacer(),

                // ── Action buttons ───────────────────────────────
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: _responding ? null : _decline,
                        style: OutlinedButton.styleFrom(
                          foregroundColor: AppColors.error,
                          side: const BorderSide(color: AppColors.error, width: 1.5),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                          padding: const EdgeInsets.symmetric(vertical: 16),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            PhosphorIcon(PhosphorIconsBold.xCircle,
                              color: AppColors.error, size: 18),
                            const SizedBox(width: 8),
                            Text('Decline',
                              style: AppText.chip.copyWith(color: AppColors.error)),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      flex: 2,
                      child: ElevatedButton(
                        onPressed: _responding ? null : _accept,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppColors.orange,
                          foregroundColor: Colors.white,
                          elevation:       0,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                          padding: const EdgeInsets.symmetric(vertical: 16),
                        ),
                        child: _responding
                            ? const SizedBox(
                                width: 20, height: 20,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2.5,
                                  color: Colors.white,
                                ),
                              )
                            : Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  PhosphorIcon(PhosphorIconsBold.checkCircle,
                                    color: Colors.white, size: 18),
                                  const SizedBox(width: 8),
                                  Text('Accept job',
                                    style: TextStyle(
                                      fontFamily: AppText.display,
                                      fontWeight: FontWeight.w800,
                                      fontSize:   15,
                                      color:      Colors.white,
                                    ),
                                  ),
                                ],
                              ),
                      ),
                    ),
                  ],
                ),

                SizedBox(height: MediaQuery.of(context).padding.bottom + 16),
              ],
            ),
          ),
        ),
      ),
    );
  }

  String _distanceStr() => '${(1.2 + (_remaining % 5) * 0.3).toStringAsFixed(1)} km away';
}

// ──────────────────────────────────────────────────────────
// Countdown circle
// ──────────────────────────────────────────────────────────
class _TimerCircle extends StatelessWidget {
  final int   remaining;
  final int   total;
  final Color color;
  const _TimerCircle({required this.remaining, required this.total, required this.color});

  @override
  Widget build(BuildContext context) {
    final progress = remaining / total;
    return SizedBox(
      width: 56, height: 56,
      child: Stack(
        alignment: Alignment.center,
        children: [
          CircularProgressIndicator(
            value:           progress,
            strokeWidth:     4,
            color:           color,
            backgroundColor: AppColors.surfaceMid,
          ),
          Text('$remaining',
            style: TextStyle(
              fontFamily:  AppText.display,
              fontWeight:  FontWeight.w800,
              fontSize:    16,
              color:       color,
            ),
          ),
        ],
      ),
    );
  }
}

// ──────────────────────────────────────────────────────────
// Single detail row card
// ──────────────────────────────────────────────────────────
class _JobDetailCard extends StatelessWidget {
  final PhosphorIconData icon;
  final String           label;
  final String           value;
  const _JobDetailCard({required this.icon, required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.surfaceMid),
      ),
      child: Row(
        children: [
          PhosphorIcon(icon, color: AppColors.orange, size: 20),
          const SizedBox(width: 14),
          Text(label, style: AppText.bodySm),
          const Spacer(),
          Text(value,
            style: AppText.chip.copyWith(fontSize: 13, color: AppColors.dark)),
        ],
      ),
    );
  }
}

// ──────────────────────────────────────────────────────────
// Active job screen (provider taps status stages)
// ──────────────────────────────────────────────────────────
class ActiveJobScreen extends StatefulWidget {
  final String             bookingId;
  final Map<String, dynamic> bookingData;
  const ActiveJobScreen({super.key, required this.bookingId, required this.bookingData});

  @override
  State<ActiveJobScreen> createState() => _ActiveJobScreenState();
}

class _ActiveJobScreenState extends State<ActiveJobScreen> {

  final _locationSvc = LocationService();
  StreamSubscription<DocumentSnapshot>? _bookingSub;

  @override
  void initState() {
    super.initState();
    // Start sharing GPS as soon as provider accepts
    _locationSvc.startSharing(widget.bookingId);
    // Listen for customer cancellation
    _bookingSub = FirebaseFirestore.instance
        .collection('bookings')
        .doc(widget.bookingId)
        .snapshots()
        .listen(_onBookingUpdate);
  }

  void _onBookingUpdate(DocumentSnapshot snap) {
    if (!snap.exists || !mounted) return;
    final status = (snap.data() as Map<String, dynamic>)['status'] as String?;
    if (status == 'cancelled') {
      _locationSvc.stopSharing();
      _bookingSub?.cancel();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Customer cancelled the request'),
          backgroundColor: Colors.redAccent,
        ),
      );
      Navigator.of(context).popUntil((r) => r.isFirst);
    }
  }

  Future<void> _cancelJob() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text('Cancel job?'),
        content: const Text('Are you sure you want to cancel this job? The customer will be notified.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Keep it'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(context, true),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.error,
              foregroundColor: Colors.white,
              elevation: 0,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
            child: const Text('Yes, cancel'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    await _locationSvc.stopSharing();
    await FirebaseFirestore.instance
        .collection('bookings')
        .doc(widget.bookingId)
        .update({'status': 'cancelled'});

    if (!mounted) return;
    Navigator.of(context).popUntil((r) => r.isFirst);
  }

  @override
  void dispose() {
    _bookingSub?.cancel();
    _locationSvc.stopSharing();
    super.dispose();
  }

  // Matches the status strings used in TrackingScreen._stageMap
  static const _stages = [
    _ProviderStage('accepted',   PhosphorIconsBold.clock,       'Accepted',    'Head to the customer now'),
    _ProviderStage('on_the_way', PhosphorIconsBold.motorcycle,  'On the way',  'Let them know you\'re coming'),
    _ProviderStage('picked_up',  PhosphorIconsBold.mapPin,      'Arrived',     'You\'re at the customer'),
    _ProviderStage('washing',    PhosphorIconsBold.sparkle,     'In service',  'Mark when service starts'),
    _ProviderStage('delivered',  PhosphorIconsBold.checkCircle, 'Complete',    'Job complete!'),
  ];

  int  _current     = 0;
  bool _updating    = false;

  Future<void> _advanceStage() async {
    if (_updating || _current >= _stages.length - 1) return;
    setState(() => _updating = true);

    final next = _stages[_current + 1];
    try {
      await FirebaseFirestore.instance
          .collection('bookings')
          .doc(widget.bookingId)
          .update({
            'status':    next.status,
            'updatedAt': FieldValue.serverTimestamp(),
          });
      setState(() {
        _current++;
        _updating = false;
      });
    } catch (e) {
      if (mounted) setState(() => _updating = false);
      return;
    }

    if (_current == _stages.length - 1) {
      // Job complete — stop location sharing, pop home after brief delay
      await _locationSvc.stopSharing();
      await Future.delayed(const Duration(seconds: 2));
      if (!mounted) return;
      Navigator.of(context).popUntil((r) => r.isFirst);
    }
  }

  @override
  Widget build(BuildContext context) {
    final stage    = _stages[_current];
    final pricing  = widget.bookingData['pricing'] as Map<String, dynamic>?;
    final earn     = (pricing?['providerEarns'] as num?)?.toDouble() ?? 0.0;
    final isDone   = _current == _stages.length - 1;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: const SystemUiOverlayStyle(
        statusBarColor:          Colors.transparent,
        statusBarIconBrightness: Brightness.dark,
      ),
      child: Scaffold(
        backgroundColor: AppColors.surfaceBase,
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [

                // Header
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                      decoration: BoxDecoration(
                        color:        AppColors.success.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(99),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 8, height: 8,
                            decoration: const BoxDecoration(
                              shape: BoxShape.circle, color: AppColors.success,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Text('Job active',
                            style: AppText.chip.copyWith(
                              fontSize: 12, color: AppColors.success)),
                        ],
                      ),
                    ),
                    const Spacer(),
                    Text('R${earn.toStringAsFixed(0)}',
                      style: AppText.price.copyWith(fontSize: 24)),
                  ],
                ),

                const SizedBox(height: 24),

                // Current stage
                Container(
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    color:        Colors.white,
                    borderRadius: BorderRadius.circular(20),
                    border:       Border.all(color: AppColors.surfaceMid),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            width: 44, height: 44,
                            decoration: BoxDecoration(
                              gradient:     AppColors.brandGradient,
                              borderRadius: BorderRadius.circular(13),
                            ),
                            child: Center(
                              child: PhosphorIcon(stage.icon, color: Colors.white, size: 22),
                            ),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(stage.label,
                                  style: AppText.title.copyWith(fontSize: 18)),
                                Text(stage.hint, style: AppText.bodySm),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 20),
                      // Stage dots
                      Row(
                        children: List.generate(_stages.length, (i) {
                          final done   = i < _current;
                          final active = i == _current;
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
                                if (i < _stages.length - 1)
                                  const SizedBox(width: 4),
                              ],
                            ),
                          );
                        }),
                      ),
                    ],
                  ),
                ),

                const Spacer(),

                // Advance button
                ElevatedButton(
                  onPressed: (_updating || isDone) ? null : _advanceStage,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: isDone ? AppColors.success : AppColors.orange,
                    foregroundColor: Colors.white,
                    elevation:       0,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                    padding: const EdgeInsets.symmetric(vertical: 18),
                  ),
                  child: _updating
                      ? const SizedBox(
                          width: 22, height: 22,
                          child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white),
                        )
                      : Text(
                          isDone ? 'Job complete!' : _nextLabel(),
                          style: TextStyle(
                            fontFamily: AppText.display,
                            fontWeight: FontWeight.w800,
                            fontSize:   16,
                            color:      Colors.white,
                          ),
                        ),
                ),

                if (!isDone && _current < 2) ...[
                  const SizedBox(height: 8),
                  TextButton(
                    onPressed: _cancelJob,
                    child: Text('Cancel job',
                      style: AppText.bodySm.copyWith(
                        color: AppColors.error, fontWeight: FontWeight.w600)),
                  ),
                ],

                SizedBox(height: MediaQuery.of(context).padding.bottom + 16),
              ],
            ),
          ),
        ),
      ),
    );
  }

  String _nextLabel() {
    if (_current + 1 >= _stages.length) return 'Done';
    switch (_stages[_current + 1].status) {
      case 'on_the_way': return 'I\'m on my way';
      case 'picked_up':  return 'I\'ve arrived';
      case 'washing':    return 'Service started';
      case 'delivered':  return 'Mark as complete';
      default:           return 'Next';
    }
  }
}

class _ProviderStage {
  final String           status;
  final PhosphorIconData icon;
  final String           label;
  final String           hint;
  const _ProviderStage(this.status, this.icon, this.label, this.hint);
}
