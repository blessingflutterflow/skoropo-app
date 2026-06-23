import 'dart:async';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:stream_chat_flutter/stream_chat_flutter.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_text.dart';
import '../../../core/widgets/app_map.dart';
import '../../../core/services/stream_service.dart';
import '../../../core/services/video_service.dart';
import '../../chat/screens/chat_channel_screen.dart';
import '../../call/screens/call_screen.dart';

class TrackingScreen extends StatefulWidget {
  final String bookingId;
  final String providerName;
  final double providerRating;
  final int etaMinutes;
  final double userLat;
  final double userLng;
  final double providerLat;
  final double providerLng;
  final String providerId;

  const TrackingScreen({
    super.key,
    required this.bookingId,
    required this.providerName,
    required this.providerRating,
    required this.etaMinutes,
    required this.userLat,
    required this.userLng,
    required this.providerLat,
    required this.providerLng,
    required this.providerId,
  });

  @override
  State<TrackingScreen> createState() => _TrackingScreenState();
}

class _TrackingScreenState extends State<TrackingScreen>
    with SingleTickerProviderStateMixin {
  late double _userLat;
  late double _userLng;
  late double _providerLat;
  late double _providerLng;

  AppMapController? _mapCtrl;

  static const _stages = [
    _Stage(
      PhosphorIconsBold.clock,
      'Accepted',
      'Provider accepted your request',
    ),
    _Stage(
      PhosphorIconsBold.motorcycle,
      'On the way',
      'Provider is heading to you',
    ),
    _Stage(PhosphorIconsBold.mapPin, 'Arrived', 'Provider is at your location'),
    _Stage(PhosphorIconsBold.sparkle, 'In service', 'Service is underway'),
    _Stage(PhosphorIconsBold.checkCircle, 'Complete', 'All done!'),
  ];

  // Stage map: Firestore status string → index
  static const _stageMap = {
    'accepted': 0,
    'on_the_way': 1,
    'picked_up': 2,
    'washing': 3,
    'delivered': 4,
  };

  int _stageIndex = 0;
  int _etaMinutes = 8;
  bool _showCancel = false;

  StreamSubscription<DocumentSnapshot>? _bookingSub;
  StreamSubscription<DocumentSnapshot>? _locationSub;
  String? _providerId;

  late final AnimationController _sheetCtrl;
  late final Animation<Offset> _sheetSlide;
  Timer? _etaTimer;

  @override
  void initState() {
    super.initState();

    _etaMinutes = widget.etaMinutes;
    _userLat = widget.userLat;
    _userLng = widget.userLng;
    _providerLat = widget.providerLat;
    _providerLng = widget.providerLng;
    _providerId = widget.providerId.isNotEmpty ? widget.providerId : null;

    _sheetCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 500),
    );
    _sheetSlide = Tween(
      begin: const Offset(0, 0.15),
      end: Offset.zero,
    ).animate(CurvedAnimation(parent: _sheetCtrl, curve: Curves.easeOutCubic));
    _sheetCtrl.forward();

    // Listen to booking status in Firestore → update stepper
    _bookingSub = FirebaseFirestore.instance
        .collection('bookings')
        .doc(widget.bookingId)
        .snapshots()
        .listen(_onBookingUpdate);

    // Start real location listener immediately if providerId is known
    if (_providerId != null) {
      _locationSub = FirebaseFirestore.instance
          .collection('provider_locations')
          .doc(_providerId)
          .snapshots()
          .listen(_onLocationUpdate);
    }

    _etaTimer = Timer.periodic(const Duration(seconds: 8), (_) {
      if (!mounted) return;
      setState(() {
        if (_etaMinutes > 1) _etaMinutes--;
      });
    });
  }

  void _cleanup() {
    _bookingSub?.cancel();
    _locationSub?.cancel();
    _etaTimer?.cancel();
  }

  void _onBookingUpdate(DocumentSnapshot snap) {
    if (!snap.exists || !mounted) return;
    final data = snap.data() as Map<String, dynamic>;
    final status = data['status'] as String?;
    final providerId = data['providerId'] as String?;

    // Job complete — auto-dismiss to home with success message
    if (status == 'delivered') {
      setState(() => _stageIndex = 4);
      _cleanup();
      Future.delayed(const Duration(seconds: 2), () {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('All done! Your service is complete.'),
            backgroundColor: Color(0xFF22C55E),
          ),
        );
        Navigator.of(context).popUntil((r) => r.isFirst);
      });
      return;
    }

    // Provider cancelled — notify customer and go home
    if (status == 'cancelled') {
      _cleanup();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Provider cancelled the request'),
          backgroundColor: Colors.redAccent,
        ),
      );
      Navigator.of(context).popUntil((r) => r.isFirst);
      return;
    }

    // Start live location stream if we now have a provider uid we haven't tracked yet
    if (providerId != null && providerId != _providerId) {
      _providerId = providerId;
      _locationSub?.cancel();
      _locationSub = FirebaseFirestore.instance
          .collection('provider_locations')
          .doc(providerId)
          .snapshots()
          .listen(_onLocationUpdate);
    }

    if (status == null) return;
    final idx = _stageMap[status];
    if (idx != null && idx != _stageIndex) {
      setState(() => _stageIndex = idx);
    }
  }

  void _onLocationUpdate(DocumentSnapshot snap) {
    if (!snap.exists || !mounted) return;
    final data = snap.data() as Map<String, dynamic>;
    final lat = (data['lat'] as num?)?.toDouble();
    final lng = (data['lng'] as num?)?.toDouble();
    if (lat == null || lng == null) return;

    setState(() {
      _providerLat = lat;
      _providerLng = lng;
    });
    _mapCtrl?.animateTo(lat, lng);
  }

  Future<void> _openCall() async {
    if (_providerId == null) return;
    final call = await VideoService.startCall(widget.bookingId, _providerId!);
    if (!mounted || call == null) return;
    Navigator.of(
      context,
    ).push(MaterialPageRoute(builder: (_) => CallScreen(call: call)));
  }

  Future<void> _openChat() async {
    try {
      final channel = StreamService.client.channel(
        'messaging',
        id: 'booking_${widget.bookingId}',
      );
      await channel.watch();
      if (!mounted) return;
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) =>
              StreamChannel(channel: channel, child: const ChatChannelScreen()),
        ),
      );
    } catch (_) {}
  }

  @override
  void dispose() {
    _bookingSub?.cancel();
    _locationSub?.cancel();
    _etaTimer?.cancel();
    _sheetCtrl.dispose();
    _mapCtrl?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final stage = _stages[_stageIndex];

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.dark,
      ),
      child: Scaffold(
        body: Stack(
          children: [
            // Map centered between user and provider
            AppMap(
              lat: (_userLat + _providerLat) / 2,
              lng: (_userLng + _providerLng) / 2,
              zoom: 13.5,
              onMapCreated: (c) => _mapCtrl = c,
              markers: [
                AppMapMarker(
                  id: 'user',
                  lat: _userLat,
                  lng: _userLng,
                  type: AppMapMarkerType.customer,
                ),
                AppMapMarker(
                  id: 'provider',
                  lat: _providerLat,
                  lng: _providerLng,
                  type: AppMapMarkerType.provider,
                ),
              ],
              polylines: [
                AppMapPolyline(
                  id: 'route',
                  points: [
                    [_providerLat, _providerLng],
                    [_userLat, _userLng],
                  ],
                ),
              ],
            ),

            // Top bar
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: SafeArea(
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 10,
                  ),
                  child: Row(
                    children: [
                      _glassCircle(
                        child: PhosphorIcon(
                          PhosphorIconsBold.arrowLeft,
                          color: AppColors.dark,
                          size: 20,
                        ),
                        onTap: () {
                          if (_stageIndex >= _stages.length - 1) {
                            Navigator.of(context).popUntil((r) => r.isFirst);
                          } else {
                            setState(() => _showCancel = true);
                          }
                        },
                      ),
                      const Spacer(),
                      _glassPill(
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            PhosphorIcon(
                              PhosphorIconsBold.clock,
                              color: AppColors.orange,
                              size: 14,
                            ),
                            const SizedBox(width: 6),
                            Text(
                              '$_etaMinutes min away',
                              style: AppText.chip.copyWith(
                                fontSize: 12,
                                color: AppColors.dark,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),

            // Bottom tracking sheet
            Align(
              alignment: Alignment.bottomCenter,
              child: SlideTransition(
                position: _sheetSlide,
                child: _TrackingSheet(
                  stage: stage,
                  stageIndex: _stageIndex,
                  stages: _stages,
                  etaMinutes: _etaMinutes,
                  providerName: widget.providerName,
                  providerRating: widget.providerRating,
                  onCancel: () => setState(() => _showCancel = true),
                  onChat: _openChat,
                  onCall: _openCall,
                ),
              ),
            ),

            // Cancel confirm modal
            if (_showCancel)
              _CancelModal(
                onConfirm: () async {
                  final nav = Navigator.of(context);
                  await FirebaseFirestore.instance
                      .collection('bookings')
                      .doc(widget.bookingId)
                      .update({'status': 'cancelled'});
                  if (!mounted) return;
                  nav.popUntil((r) => r.isFirst);
                },
                onDismiss: () => setState(() => _showCancel = false),
              ),
          ],
        ),
      ),
    );
  }

  Widget _glassCircle({required Widget child, required VoidCallback onTap}) {
    return GestureDetector(
      onTap: onTap,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(99),
        child: BackdropFilter(
          filter: ui.ImageFilter.blur(sigmaX: 20, sigmaY: 20),
          child: Container(
            width: 44,
            height: 44,
            color: Colors.white.withValues(alpha: 0.78),
            child: Center(child: child),
          ),
        ),
      ),
    );
  }

  Widget _glassPill({required Widget child}) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(99),
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(sigmaX: 20, sigmaY: 20),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
          color: Colors.white.withValues(alpha: 0.78),
          child: child,
        ),
      ),
    );
  }
}

// ──────────────────────────────────────────────────────────
class _TrackingSheet extends StatelessWidget {
  final _Stage stage;
  final int stageIndex;
  final List<_Stage> stages;
  final int etaMinutes;
  final String providerName;
  final double providerRating;
  final VoidCallback onCancel;
  final VoidCallback onChat;
  final VoidCallback onCall;

  const _TrackingSheet({
    required this.stage,
    required this.stageIndex,
    required this.stages,
    required this.etaMinutes,
    required this.providerName,
    required this.providerRating,
    required this.onCancel,
    required this.onChat,
    required this.onCall,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(36)),
        boxShadow: [
          BoxShadow(
            color: Color(0x18000000),
            blurRadius: 40,
            offset: Offset(0, -8),
          ),
        ],
      ),
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 40,
            height: 4,
            decoration: BoxDecoration(
              color: AppColors.surfaceHigh,
              borderRadius: BorderRadius.circular(99),
            ),
          ),
          const SizedBox(height: 20),

          Row(
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  gradient: AppColors.brandGradient,
                  borderRadius: BorderRadius.circular(14),
                  boxShadow: [
                    BoxShadow(
                      color: AppColors.orange.withValues(alpha: 0.3),
                      blurRadius: 12,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                child: Center(
                  child: PhosphorIcon(
                    stage.icon,
                    color: Colors.white,
                    size: 22,
                  ),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      stage.label,
                      style: AppText.title.copyWith(fontSize: 20),
                    ),
                    Text(stage.description, style: AppText.bodySm),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    '$etaMinutes min',
                    style: AppText.price.copyWith(fontSize: 22),
                  ),
                  Text('ETA', style: AppText.bodySm.copyWith(fontSize: 10)),
                ],
              ),
            ],
          ),

          const SizedBox(height: 20),

          _Stepper(stages: stages, current: stageIndex),

          const SizedBox(height: 20),

          // Provider info row
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: AppColors.surfaceLow,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    gradient: AppColors.brandGradient,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Center(
                    child: PhosphorIcon(
                      PhosphorIconsBold.user,
                      color: Colors.white,
                      size: 18,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        providerName,
                        style: AppText.chip.copyWith(
                          fontSize: 13,
                          color: AppColors.dark,
                        ),
                      ),
                      Text(
                        '★ ${providerRating.toStringAsFixed(1)}',
                        style: AppText.bodySm.copyWith(fontSize: 11),
                      ),
                    ],
                  ),
                ),
                GestureDetector(
                  onTap: onCall,
                  child: Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(
                      color: AppColors.success.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Center(
                      child: PhosphorIcon(
                        PhosphorIconsBold.phone,
                        color: AppColors.success,
                        size: 18,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                GestureDetector(
                  onTap: onChat,
                  child: Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(
                      color: AppColors.orange.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Center(
                      child: PhosphorIcon(
                        PhosphorIconsBold.chatCircle,
                        color: AppColors.orange,
                        size: 18,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 14),

          if (stageIndex < 2)
            TextButton(
              onPressed: onCancel,
              child: Text(
                'Cancel request',
                style: AppText.bodySm.copyWith(
                  color: AppColors.error,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),

          SizedBox(height: MediaQuery.of(context).padding.bottom + 8),
        ],
      ),
    );
  }
}

// ──────────────────────────────────────────────────────────
class _Stepper extends StatelessWidget {
  final List<_Stage> stages;
  final int current;
  const _Stepper({required this.stages, required this.current});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: List.generate(stages.length * 2 - 1, (i) {
        if (i.isOdd) {
          final filled = (i ~/ 2) < current;
          return Expanded(
            child: Container(
              height: 2,
              color: filled ? AppColors.orange : AppColors.surfaceMid,
            ),
          );
        }
        final idx = i ~/ 2;
        final done = idx < current;
        final active = idx == current;
        return AnimatedContainer(
          duration: const Duration(milliseconds: 300),
          width: active ? 32 : 26,
          height: active ? 32 : 26,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: (done || active) ? AppColors.brandGradient : null,
            color: (done || active) ? null : AppColors.surfaceMid,
            boxShadow: active
                ? [
                    BoxShadow(
                      color: AppColors.orange.withValues(alpha: 0.4),
                      blurRadius: 10,
                      offset: const Offset(0, 3),
                    ),
                  ]
                : [],
          ),
          child: Center(
            child: done
                ? const Icon(Icons.check, color: Colors.white, size: 12)
                : PhosphorIcon(
                    stages[idx].icon,
                    color: (done || active) ? Colors.white : AppColors.muted,
                    size: active ? 14 : 12,
                  ),
          ),
        );
      }),
    );
  }
}

// ──────────────────────────────────────────────────────────
class _CancelModal extends StatelessWidget {
  final VoidCallback onConfirm;
  final VoidCallback onDismiss;
  const _CancelModal({required this.onConfirm, required this.onDismiss});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onDismiss,
      child: Container(
        color: Colors.black.withValues(alpha: 0.4),
        child: Center(
          child: GestureDetector(
            onTap: () {},
            child: Container(
              margin: const EdgeInsets.symmetric(horizontal: 28),
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(28),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 56,
                    height: 56,
                    decoration: BoxDecoration(
                      color: AppColors.error.withValues(alpha: 0.1),
                      shape: BoxShape.circle,
                    ),
                    child: Center(
                      child: PhosphorIcon(
                        PhosphorIconsBold.xCircle,
                        color: AppColors.error,
                        size: 28,
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Cancel request?',
                    style: AppText.title.copyWith(fontSize: 20),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'The provider is on their way. Are you sure you want to cancel?',
                    textAlign: TextAlign.center,
                    style: AppText.bodyMd,
                  ),
                  const SizedBox(height: 24),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          onPressed: onDismiss,
                          style: OutlinedButton.styleFrom(
                            foregroundColor: AppColors.muted,
                            side: const BorderSide(
                              color: AppColors.surfaceMid,
                              width: 1.5,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                            padding: const EdgeInsets.symmetric(vertical: 13),
                          ),
                          child: Text(
                            'Keep it',
                            style: AppText.chip.copyWith(
                              color: AppColors.muted,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: ElevatedButton(
                          onPressed: onConfirm,
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppColors.error,
                            foregroundColor: Colors.white,
                            elevation: 0,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                            padding: const EdgeInsets.symmetric(vertical: 13),
                          ),
                          child: Text(
                            'Yes, cancel',
                            style: TextStyle(
                              fontFamily: AppText.display,
                              fontWeight: FontWeight.w700,
                              fontSize: 14,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Stage {
  final PhosphorIconData icon;
  final String label;
  final String description;
  const _Stage(this.icon, this.label, this.description);
}
