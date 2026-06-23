import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_text.dart';
import 'provider_found_screen.dart';

class SearchingScreen extends StatefulWidget {
  final Map<String, dynamic> bookingData;
  final String               bookingId;
  const SearchingScreen({
    super.key,
    required this.bookingData,
    required this.bookingId,
  });

  @override
  State<SearchingScreen> createState() => _SearchingScreenState();
}

class _SearchingScreenState extends State<SearchingScreen>
    with TickerProviderStateMixin {

  late final AnimationController _ringCtrl;
  late final AnimationController _dotCtrl;
  late final Animation<double>   _ringScale;
  late final Animation<double>   _ringOpacity;

  StreamSubscription<DocumentSnapshot>? _bookingSub;
  Timer?  _timeout;
  bool _navigated = false;

  // Broadcast status shown to customer
  String _broadcastStatus = '';  // '', 'notified', 'no_providers_online', 'no_providers_nearby'
  int    _notifiedCount   = 0;

  @override
  void initState() {
    super.initState();

    _ringCtrl = AnimationController(vsync: this, duration: const Duration(seconds: 2))..repeat();
    _dotCtrl  = AnimationController(vsync: this, duration: const Duration(milliseconds: 1200))..repeat(reverse: true);

    _ringScale   = Tween(begin: 1.0, end: 2.8).animate(CurvedAnimation(parent: _ringCtrl, curve: Curves.easeOut));
    _ringOpacity = Tween(begin: 0.6, end: 0.0).animate(CurvedAnimation(parent: _ringCtrl, curve: Curves.easeOut));

    // Listen for a provider accepting this booking
    _bookingSub = FirebaseFirestore.instance
        .collection('bookings')
        .doc(widget.bookingId)
        .snapshots()
        .listen(_onBookingUpdate);

    // Auto-cancel after 3 minutes if no provider accepts
    _timeout = Timer(const Duration(minutes: 3), () {
      if (!_navigated && mounted) _cancelSearch(timedOut: true);
    });
  }

  void _onBookingUpdate(DocumentSnapshot snap) {
    if (!snap.exists || _navigated) return;
    final data   = snap.data() as Map<String, dynamic>;
    final status = data['status'] as String?;

    // Update broadcast status pill
    final broadcastStatus = data['broadcastStatus'] as String? ?? '';
    final notifiedCount   = (data['notifiedCount'] as num?)?.toInt() ?? 0;
    if (broadcastStatus != _broadcastStatus || notifiedCount != _notifiedCount) {
      if (mounted) {
        setState(() {
          _broadcastStatus = broadcastStatus;
          _notifiedCount   = notifiedCount;
        });
      }
    }

    // Auto-dismiss when Cloud Function signals no providers are available.
    // Show a friendly message then pop after 2 seconds (no full 3-minute wait).
    const failureStatuses = {
      'no_providers_online',
      'no_providers_nearby',
      'no_providers_for_service',
    };
    if (failureStatuses.contains(broadcastStatus) && !_navigated) {
      _navigated = true;
      _bookingSub?.cancel();
      _timeout?.cancel();

      final msg = switch (broadcastStatus) {
        'no_providers_online'      => 'No providers are online right now. Try again shortly.',
        'no_providers_nearby'      => 'No providers within 7 km. Try again in a few minutes.',
        'no_providers_for_service' => 'No providers available for this service right now.',
        _                          => 'No providers available. Try again shortly.',
      };

      // Cancel the booking silently then dismiss with a SnackBar
      FirebaseFirestore.instance
          .collection('bookings')
          .doc(widget.bookingId)
          .update({'status': 'cancelled'});

      Future.delayed(const Duration(seconds: 2), () {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(msg)),
        );
        Navigator.of(context).popUntil((r) => r.isFirst);
      });
      return;
    }

    if (status == 'accepted') {
      _navigated = true;
      _bookingSub?.cancel();
      _timeout?.cancel();
      if (!mounted) return;

      final merged = Map<String, dynamic>.from(widget.bookingData)
        ..addAll({
          'bookingId':  widget.bookingId,
          'providerId': data['providerId'],
          'provider':   data['provider'],
        });

      Navigator.of(context).pushReplacement(
        MaterialPageRoute(
          builder: (_) => ProviderFoundScreen(bookingData: merged),
        ),
      );
    }
  }

  Future<void> _cancelSearch({bool timedOut = false}) async {
    _navigated = true;
    _bookingSub?.cancel();
    _timeout?.cancel();
    await FirebaseFirestore.instance
        .collection('bookings')
        .doc(widget.bookingId)
        .update({'status': 'cancelled'});
    if (!mounted) return;
    if (timedOut) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No providers available right now. Try again shortly.')),
      );
    }
    Navigator.of(context).popUntil((r) => r.isFirst);
  }

  @override
  void dispose() {
    _bookingSub?.cancel();
    _timeout?.cancel();
    _ringCtrl.dispose();
    _dotCtrl.dispose();
    super.dispose();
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
        body: Stack(
          children: [
            // Back / close button
            Positioned(
              top: 0, left: 0, right: 0,
              child: SafeArea(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                  child: GestureDetector(
                    onTap: _cancelSearch,
                    child: Container(
                      width: 44, height: 44,
                      decoration: BoxDecoration(
                        color: AppColors.surfaceLow, shape: BoxShape.circle,
                      ),
                      child: Center(
                        child: PhosphorIcon(PhosphorIconsBold.arrowLeft,
                          color: AppColors.dark, size: 20),
                      ),
                    ),
                  ),
                ),
              ),
            ),

            // Centre pulse + text
            Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // Pulse rings around icon
                  SizedBox(
                    width: 120, height: 120,
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        AnimatedBuilder(
                          animation: _ringCtrl,
                          builder: (_, child) => Transform.scale(
                            scale: _ringScale.value,
                            child: Container(
                              width: 64, height: 64,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: AppColors.orange.withValues(alpha: _ringOpacity.value * 0.4),
                              ),
                            ),
                          ),
                        ),
                        Container(
                          width: 72, height: 72,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            gradient: AppColors.brandGradient,
                            boxShadow: [
                              BoxShadow(
                                color:      AppColors.orange.withValues(alpha: 0.35),
                                blurRadius: 24,
                                offset:     const Offset(0, 8),
                              ),
                            ],
                          ),
                          child: Center(
                            child: PhosphorIcon(PhosphorIconsBold.tShirt,
                              color: Colors.white, size: 32),
                          ),
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: 28),

                  Text('Finding your provider',
                    style: AppText.title.copyWith(fontSize: 24)),
                  const SizedBox(height: 8),
                  Text('Matching you with nearby laundry pros',
                    style: AppText.bodyMd, textAlign: TextAlign.center),

                  const SizedBox(height: 24),

                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: List.generate(3, (i) => _BounceDot(delay: i * 200)),
                  ),

                  const SizedBox(height: 24),

                  // Broadcast status pill
                  _BroadcastStatusPill(
                    status: _broadcastStatus,
                    count:  _notifiedCount,
                  ),

                  const SizedBox(height: 24),

                  _SummaryPill(bookingData: widget.bookingData),
                ],
              ),
            ),

            // Cancel button at bottom
            Positioned(
              bottom: 0, left: 0, right: 0,
              child: SafeArea(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
                  child: TextButton(
                    onPressed: _cancelSearch,
                    child: Text('Cancel search',
                      style: AppText.bodyMd.copyWith(
                        color: AppColors.muted, fontWeight: FontWeight.w600)),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ── Bounce dot ────────────────────────────────────────────
class _BounceDot extends StatefulWidget {
  final int delay;
  const _BounceDot({required this.delay});
  @override
  State<_BounceDot> createState() => _BounceDotState();
}

class _BounceDotState extends State<_BounceDot> with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  late final Animation<double>   _anim;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(vsync: this, duration: const Duration(milliseconds: 600));
    _anim = Tween(begin: 0.0, end: -6.0)
        .animate(CurvedAnimation(parent: _ctrl, curve: Curves.easeInOut));
    Future.delayed(Duration(milliseconds: widget.delay), () {
      if (mounted) _ctrl.repeat(reverse: true);
    });
  }

  @override
  void dispose() { _ctrl.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _ctrl,
    builder: (_, child) => Transform.translate(
      offset: Offset(0, _anim.value),
      child: Container(
        width: 8, height: 8,
        margin: const EdgeInsets.symmetric(horizontal: 4),
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: AppColors.orange.withValues(alpha: 0.7),
        ),
      ),
    ),
  );
}

// ── Broadcast status pill ─────────────────────────────────
class _BroadcastStatusPill extends StatelessWidget {
  final String status;
  final int    count;
  const _BroadcastStatusPill({required this.status, required this.count});

  @override
  Widget build(BuildContext context) {
    if (status.isEmpty) {
      // Still waiting for Cloud Function to run
      return const SizedBox.shrink();
    }

    final (icon, text, color) = switch (status) {
      'notified'            => (PhosphorIconsBold.bellRinging, '$count provider${count == 1 ? '' : 's'} notified nearby', AppColors.success),
      'no_providers_online' => (PhosphorIconsBold.wifiSlash,  'No providers online right now', AppColors.error),
      'no_providers_nearby' => (PhosphorIconsBold.mapPin,     'No providers within 7km', AppColors.error),
      _                     => (PhosphorIconsBold.clock,      'Reaching providers…', AppColors.muted),
    };

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      decoration: BoxDecoration(
        color:        color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(99),
        border:       Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          PhosphorIcon(icon, color: color, size: 15),
          const SizedBox(width: 8),
          Text(text, style: AppText.chip.copyWith(fontSize: 12, color: color)),
        ],
      ),
    );
  }
}

// ── Summary pill ──────────────────────────────────────────
class _SummaryPill extends StatelessWidget {
  final Map<String, dynamic> bookingData;
  const _SummaryPill({required this.bookingData});

  @override
  Widget build(BuildContext context) {
    final pricing   = bookingData['pricing'] as Map<String, dynamic>?;
    final total     = (pricing?['customerPays'] as num?)?.toDouble() ?? 0.0;
    final service   = bookingData['service'] as String? ?? 'laundry';
    final bag       = bookingData['bagSize'] as String? ?? '';
    final cutType   = bookingData['cutType']  as String? ?? '';

    // Build a human-readable summary line for any service type
    String detail;
    if (service == 'barber' && cutType.isNotEmpty) {
      detail = cutType.replaceAll('_', ' ');
      detail = detail[0].toUpperCase() + detail.substring(1);
    } else if (bag.isNotEmpty) {
      detail = '${bag[0].toUpperCase()}${bag.substring(1)} bag';
    } else {
      detail = service[0].toUpperCase() + service.substring(1);
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
      decoration: BoxDecoration(
        color:        AppColors.surfaceLow,
        borderRadius: BorderRadius.circular(99),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          PhosphorIcon(PhosphorIconsBold.tShirt, color: AppColors.orange, size: 18),
          const SizedBox(width: 8),
          Text('$detail · R${total.toStringAsFixed(0)}',
            style: AppText.chip.copyWith(fontSize: 13, color: AppColors.dark)),
        ],
      ),
    );
  }
}
