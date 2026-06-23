import 'dart:async';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:geolocator/geolocator.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:flutter_ringtone_player/flutter_ringtone_player.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_text.dart';
import '../../../core/services/location_service.dart';
import 'package:stream_chat_flutter/stream_chat_flutter.dart';
import '../../../core/services/stream_service.dart';
import '../../../core/services/video_service.dart';
import '../../../core/widgets/app_map.dart';
import '../../chat/screens/chat_channel_screen.dart';
import '../../call/screens/call_screen.dart';

// ──────────────────────────────────────────────────────────
// Incoming job screen (provider accepts / declines)
// ──────────────────────────────────────────────────────────
class IncomingJobScreen extends StatefulWidget {
  final String bookingId;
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
  int _remaining = _timerSeconds;
  bool _responding = false;
  Timer? _countdown;
  final _ringtone = FlutterRingtonePlayer();

  late final AnimationController _pulseCtrl;
  late final Animation<double> _pulseScale;

  @override
  void initState() {
    super.initState();

    _pulseCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    )..repeat(reverse: true);
    _pulseScale = Tween(
      begin: 1.0,
      end: 1.08,
    ).animate(CurvedAnimation(parent: _pulseCtrl, curve: Curves.easeInOut));

    // Play attention sound while screen is visible
    _ringtone.play(
      android: AndroidSounds.notification,
      ios: IosSounds.triTone,
      looping: true,
      volume: 0.9,
      asAlarm: false,
    );

    _countdown = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) {
        t.cancel();
        return;
      }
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
    _ringtone.stop();
    super.dispose();
  }

  Future<void> _accept() async {
    if (_responding) return;
    setState(() => _responding = true);
    _countdown?.cancel();
    _ringtone.stop();

    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) {
      setState(() => _responding = false);
      return;
    }

    final bookingRef = FirebaseFirestore.instance
        .collection('bookings')
        .doc(widget.bookingId);

    try {
      await FirebaseFirestore.instance.runTransaction((tx) async {
        final snap = await tx.get(bookingRef);
        if (!snap.exists) throw Exception('booking_not_found');
        if (snap.data()!['assignedProviderId'] != uid) {
          throw Exception('already_taken');
        }
        tx.update(bookingRef, {
          'status': 'accepted',
          'providerId': uid,
          'acceptedAt': FieldValue.serverTimestamp(),
        });
      });

      final customerId = widget.bookingData['customerId'] as String?;
      if (customerId != null) {
        await StreamService.watchBookingChannel(
          widget.bookingId,
          customerId: customerId,
          providerId: uid,
        );
      }
    } catch (e) {
      if (!mounted) return;
      final msg = e.toString().contains('already_taken')
          ? 'Job already taken by another provider.'
          : 'Could not accept job. Try again.';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(msg), backgroundColor: AppColors.error),
      );
      Navigator.of(context).pop();
      return;
    }

    if (!mounted) return;
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(
        builder: (_) => ActiveJobScreen(
          bookingId: widget.bookingId,
          bookingData: widget.bookingData,
        ),
      ),
    );
  }

  Future<void> _decline({bool expired = false}) async {
    if (_responding) return;
    setState(() => _responding = true);
    _countdown?.cancel();
    _ringtone.stop();

    final uid = FirebaseAuth.instance.currentUser?.uid;
    await FirebaseFirestore.instance
        .collection('bookings')
        .doc(widget.bookingId)
        .update({
          'assignedProviderId': null,
          if (uid != null) 'declinedBy': FieldValue.arrayUnion([uid]),
        });

    if (!mounted) return;
    Navigator.of(context).pop();
  }

  Color get _timerColor {
    if (_remaining > 60) return AppColors.success;
    if (_remaining > 30) return const Color(0xFFFF9800);
    return AppColors.error;
  }

  @override
  Widget build(BuildContext context) {
    final pricing = widget.bookingData['pricing'] as Map<String, dynamic>?;
    final earn = (pricing?['providerEarns'] as num?)?.toDouble() ?? 0.0;
    final callOut = (pricing?['callOut'] as num?)?.toDouble() ?? 0.0;
    final service = widget.bookingData['service'] as String? ?? 'laundry';
    final selections =
        widget.bookingData['selections'] as Map<String, dynamic>? ?? {};

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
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
                // ── Header ─────────────────────────────────
                Row(
                  children: [
                    ScaleTransition(
                      scale: _pulseScale,
                      child: Container(
                        width: 52,
                        height: 52,
                        decoration: BoxDecoration(
                          gradient: AppColors.brandGradient,
                          borderRadius: BorderRadius.circular(16),
                          boxShadow: [
                            BoxShadow(
                              color: AppColors.orange.withValues(alpha: 0.35),
                              blurRadius: 14,
                              offset: const Offset(0, 5),
                            ),
                          ],
                        ),
                        child: Center(
                          child: PhosphorIcon(
                            _serviceIcon(service),
                            color: Colors.white,
                            size: 24,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'New job nearby!',
                            style: AppText.title.copyWith(fontSize: 20),
                          ),
                          Text(
                            '${service[0].toUpperCase()}${service.substring(1)} · ${_distanceStr()}',
                            style: AppText.bodySm,
                          ),
                        ],
                      ),
                    ),
                    _TimerCircle(
                      remaining: _remaining,
                      total: _timerSeconds,
                      color: _timerColor,
                    ),
                  ],
                ),

                const SizedBox(height: 24),

                // ── Earnings card ───────────────────────────
                Container(
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    gradient: AppColors.brandGradient,
                    borderRadius: BorderRadius.circular(20),
                    boxShadow: [
                      BoxShadow(
                        color: AppColors.orange.withValues(alpha: 0.3),
                        blurRadius: 20,
                        offset: const Offset(0, 6),
                      ),
                    ],
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              "You'll earn",
                              style: TextStyle(
                                fontFamily: AppText.body,
                                color: Colors.white.withValues(alpha: 0.8),
                                fontSize: 12,
                              ),
                            ),
                            Text(
                              'R${earn.toStringAsFixed(0)}',
                              style: TextStyle(
                                fontFamily: AppText.display,
                                fontWeight: FontWeight.w800,
                                fontSize: 36,
                                color: Colors.white,
                              ),
                            ),
                            Text(
                              'incl. R${callOut.toStringAsFixed(0)} call-out',
                              style: TextStyle(
                                fontFamily: AppText.body,
                                color: Colors.white.withValues(alpha: 0.7),
                                fontSize: 11,
                              ),
                            ),
                          ],
                        ),
                      ),
                      PhosphorIcon(
                        PhosphorIconsBold.currencyDollar,
                        color: Colors.white.withValues(alpha: 0.5),
                        size: 48,
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 20),

                // ── Job details ─────────────────────────────
                Expanded(
                  child: ListView(
                    children: selections.entries
                        .where((e) {
                          final v = e.value;
                          if (v is bool) return v;
                          if (v is List) return v.isNotEmpty;
                          if (v is String) return v.isNotEmpty;
                          return false;
                        })
                        .map((e) {
                          final v = e.value;
                          String display = v is bool
                              ? 'Included'
                              : v is List
                              ? (v).join(', ')
                              : v.toString();
                          display = display.replaceAll('_', ' ');
                          final label = e.key.replaceAll('_', ' ');
                          return Padding(
                            padding: const EdgeInsets.only(bottom: 10),
                            child: _JobDetailCard(
                              icon: PhosphorIconsBold.checkCircle,
                              label:
                                  '${label[0].toUpperCase()}${label.substring(1)}',
                              value: display.isNotEmpty
                                  ? '${display[0].toUpperCase()}${display.substring(1)}'
                                  : display,
                            ),
                          );
                        })
                        .toList(),
                  ),
                ),

                const Spacer(),

                // ── Action buttons ──────────────────────────
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: _responding ? null : _decline,
                        style: OutlinedButton.styleFrom(
                          foregroundColor: AppColors.error,
                          side: const BorderSide(
                            color: AppColors.error,
                            width: 1.5,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16),
                          ),
                          padding: const EdgeInsets.symmetric(vertical: 16),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            PhosphorIcon(
                              PhosphorIconsBold.xCircle,
                              color: AppColors.error,
                              size: 18,
                            ),
                            const SizedBox(width: 8),
                            Text(
                              'Decline',
                              style: AppText.chip.copyWith(
                                color: AppColors.error,
                              ),
                            ),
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
                          elevation: 0,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16),
                          ),
                          padding: const EdgeInsets.symmetric(vertical: 16),
                        ),
                        child: _responding
                            ? const SizedBox(
                                width: 20,
                                height: 20,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2.5,
                                  color: Colors.white,
                                ),
                              )
                            : Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  PhosphorIcon(
                                    PhosphorIconsBold.checkCircle,
                                    color: Colors.white,
                                    size: 18,
                                  ),
                                  const SizedBox(width: 8),
                                  Text(
                                    'Accept job',
                                    style: TextStyle(
                                      fontFamily: AppText.display,
                                      fontWeight: FontWeight.w800,
                                      fontSize: 15,
                                      color: Colors.white,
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

  String _distanceStr() {
    final dist = widget.bookingData['assignedProviderDist'];
    if (dist == null) return '';
    final km = dist is num ? dist.toDouble() : double.tryParse(dist.toString());
    return km != null ? '${km.toStringAsFixed(1)} km away' : '';
  }

  PhosphorIconData _serviceIcon(String service) {
    switch (service) {
      case 'laundry':
        return PhosphorIconsBold.tShirt;
      case 'barber':
        return PhosphorIconsBold.scissors;
      case 'car_wash':
        return PhosphorIconsBold.car;
      case 'cleaning':
        return PhosphorIconsBold.broom;
      case 'plumbing':
        return PhosphorIconsBold.wrench;
      case 'electrical':
        return PhosphorIconsBold.lightning;
      default:
        return PhosphorIconsBold.briefcase;
    }
  }
}

// ──────────────────────────────────────────────────────────
// Active job screen — map + stage controls
// ──────────────────────────────────────────────────────────
class ActiveJobScreen extends StatefulWidget {
  final String bookingId;
  final Map<String, dynamic> bookingData;

  const ActiveJobScreen({
    super.key,
    required this.bookingId,
    required this.bookingData,
  });

  @override
  State<ActiveJobScreen> createState() => _ActiveJobScreenState();
}

class _ActiveJobScreenState extends State<ActiveJobScreen> {
  final _locationSvc = LocationService();
  StreamSubscription<DocumentSnapshot>? _bookingSub;
  StreamSubscription<Position>? _gpsSub;
  bool _sharingStopped = false;

  // Map state
  double _providerLat = -25.7461;
  double _providerLng = 28.1881;
  double _customerLat = 0;
  double _customerLng = 0;
  AppMapController? _mapCtrl;
  bool _boundsSet = false;

  // Stage state
  static const _stages = [
    _ProviderStage(
      'accepted',
      PhosphorIconsBold.clock,
      'Accepted',
      'Head to the customer now',
    ),
    _ProviderStage(
      'on_the_way',
      PhosphorIconsBold.motorcycle,
      'On the way',
      "Let them know you're coming",
    ),
    _ProviderStage(
      'picked_up',
      PhosphorIconsBold.mapPin,
      'Arrived',
      "You're at the customer",
    ),
    _ProviderStage(
      'washing',
      PhosphorIconsBold.sparkle,
      'In service',
      'Mark when service starts',
    ),
    _ProviderStage(
      'delivered',
      PhosphorIconsBold.checkCircle,
      'Complete',
      'Job complete!',
    ),
  ];
  int _current = 0;
  bool _updating = false;

  @override
  void initState() {
    super.initState();

    // Customer location from booking
    _customerLat = (widget.bookingData['customerLat'] as num?)?.toDouble() ?? 0;
    _customerLng = (widget.bookingData['customerLng'] as num?)?.toDouble() ?? 0;

    // Start GPS sharing (background service + immediate fix)
    _locationSvc.startSharing(context, widget.bookingId);

    // Local GPS stream for map UI
    _startGpsStream();

    // Listen for customer cancellation
    _bookingSub = FirebaseFirestore.instance
        .collection('bookings')
        .doc(widget.bookingId)
        .snapshots()
        .listen(_onBookingUpdate);
  }

  void _startGpsStream() {
    _gpsSub =
        Geolocator.getPositionStream(
          locationSettings: const LocationSettings(
            accuracy: LocationAccuracy.high,
            distanceFilter: 10,
          ),
        ).listen((pos) {
          if (!mounted) return;
          setState(() {
            _providerLat = pos.latitude;
            _providerLng = pos.longitude;
          });
        });

    // Seed with current position immediately
    Geolocator.getCurrentPosition(
          locationSettings: const LocationSettings(
            accuracy: LocationAccuracy.high,
          ),
        )
        .then((pos) {
          if (!mounted) return;
          setState(() {
            _providerLat = pos.latitude;
            _providerLng = pos.longitude;
          });
        })
        .catchError((_) {});
  }

  void _fitBounds() {
    if (_boundsSet || _mapCtrl == null) return;
    if (_customerLat == 0 && _customerLng == 0) return;
    _boundsSet = true;
    final swLat = min(_providerLat, _customerLat);
    final swLng = min(_providerLng, _customerLng);
    final neLat = max(_providerLat, _customerLat);
    final neLng = max(_providerLng, _customerLng);
    _mapCtrl!.animateToBounds(swLat, swLng, neLat, neLng);
  }

  Future<void> _openGoogleMaps() async {
    if (_customerLat == 0 && _customerLng == 0) return;
    // Try deep link first (opens turn-by-turn navigation)
    final navUri = Uri.parse(
      'google.navigation:q=$_customerLat,$_customerLng&mode=d',
    );
    if (await canLaunchUrl(navUri)) {
      await launchUrl(navUri, mode: LaunchMode.externalApplication);
    } else {
      await launchUrl(
        Uri.parse(
          'https://www.google.com/maps/dir/?api=1&destination=$_customerLat,$_customerLng&travelmode=driving',
        ),
        mode: LaunchMode.externalApplication,
      );
    }
  }

  void _onBookingUpdate(DocumentSnapshot snap) {
    if (!snap.exists || !mounted) return;
    final status = (snap.data() as Map<String, dynamic>)['status'] as String?;
    if (status == 'cancelled') {
      _stopSharingOnce();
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

  Future<void> _stopSharingOnce() async {
    if (_sharingStopped) return;
    _sharingStopped = true;
    await _locationSvc.stopSharing();
  }

  Future<void> _openCall() async {
    final customerId = widget.bookingData['customerId'] as String?;
    if (customerId == null) return;
    final call = await VideoService.startCall(widget.bookingId, customerId);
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

  Future<void> _cancelJob() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text('Cancel job?'),
        content: const Text(
          'Are you sure you want to cancel? The customer will be notified.',
        ),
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
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            child: const Text('Yes, cancel'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await _stopSharingOnce();
    await FirebaseFirestore.instance
        .collection('bookings')
        .doc(widget.bookingId)
        .update({'status': 'cancelled'});
    if (!mounted) return;
    Navigator.of(context).popUntil((r) => r.isFirst);
  }

  Future<void> _advanceStage() async {
    if (_updating || _current >= _stages.length - 1) return;
    setState(() => _updating = true);
    final next = _stages[_current + 1];
    try {
      await FirebaseFirestore.instance
          .collection('bookings')
          .doc(widget.bookingId)
          .update({
            'status': next.status,
            'updatedAt': FieldValue.serverTimestamp(),
          });
      setState(() {
        _current++;
        _updating = false;
      });
    } catch (_) {
      if (mounted) setState(() => _updating = false);
      return;
    }

    if (_current == _stages.length - 1) {
      await _stopSharingOnce();
      await Future.delayed(const Duration(seconds: 1));
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text("Job complete! You're online and available."),
          backgroundColor: Color(0xFF22C55E),
          duration: Duration(seconds: 3),
        ),
      );
      Navigator.of(context).popUntil((r) => r.isFirst);
    }
  }

  @override
  void dispose() {
    _gpsSub?.cancel();
    _bookingSub?.cancel();
    _stopSharingOnce();
    _mapCtrl?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final stage = _stages[_current];
    final pricing = widget.bookingData['pricing'] as Map<String, dynamic>?;
    final earn = (pricing?['providerEarns'] as num?)?.toDouble() ?? 0.0;
    final isDone = _current == _stages.length - 1;
    final mapH = MediaQuery.of(context).size.height * 0.40;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.dark,
      ),
      child: Scaffold(
        backgroundColor: AppColors.surfaceBase,
        body: Column(
          children: [
            // ── MAP ──────────────────────────────────────
            SizedBox(
              height: mapH,
              child: Stack(
                children: [
                  AppMap(
                    lat: _providerLat,
                    lng: _providerLng,
                    zoom: 14,
                    markers: [
                      AppMapMarker(
                        id: 'provider',
                        lat: _providerLat,
                        lng: _providerLng,
                        type: AppMapMarkerType.provider,
                      ),
                      if (_customerLat != 0)
                        AppMapMarker(
                          id: 'customer',
                          lat: _customerLat,
                          lng: _customerLng,
                          type: AppMapMarkerType.customer,
                        ),
                    ],
                    polylines: _customerLat != 0
                        ? [
                            AppMapPolyline(
                              id: 'line',
                              points: [
                                [_providerLat, _providerLng],
                                [_customerLat, _customerLng],
                              ],
                            ),
                          ]
                        : [],
                    onMapCreated: (ctrl) {
                      _mapCtrl = ctrl;
                      Future.delayed(
                        const Duration(milliseconds: 400),
                        _fitBounds,
                      );
                    },
                  ),

                  // Navigate button
                  Positioned(
                    bottom: 12,
                    right: 12,
                    child: Material(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(24),
                      elevation: 4,
                      child: InkWell(
                        onTap: _openGoogleMaps,
                        borderRadius: BorderRadius.circular(24),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 10,
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(
                                Icons.navigation_rounded,
                                color: AppColors.orange,
                                size: 18,
                              ),
                              const SizedBox(width: 6),
                              Text(
                                'Navigate',
                                style: AppText.chip.copyWith(
                                  color: AppColors.dark,
                                  fontSize: 13,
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

            // ── CONTROLS ─────────────────────────────────
            Expanded(
              child: SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // Header row
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 6,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.success.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(99),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Container(
                                  width: 8,
                                  height: 8,
                                  decoration: const BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: AppColors.success,
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  'Job active',
                                  style: AppText.chip.copyWith(
                                    fontSize: 12,
                                    color: AppColors.success,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const Spacer(),
                          GestureDetector(
                            onTap: _openCall,
                            child: Container(
                              width: 38,
                              height: 38,
                              margin: const EdgeInsets.only(right: 8),
                              decoration: BoxDecoration(
                                color: AppColors.success.withValues(
                                  alpha: 0.12,
                                ),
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
                          GestureDetector(
                            onTap: _openChat,
                            child: Container(
                              width: 38,
                              height: 38,
                              margin: const EdgeInsets.only(right: 10),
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
                          Text(
                            'R${earn.toStringAsFixed(0)}',
                            style: AppText.price.copyWith(fontSize: 24),
                          ),
                        ],
                      ),

                      const SizedBox(height: 14),

                      // Stage card
                      Container(
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(color: AppColors.surfaceMid),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Container(
                                  width: 44,
                                  height: 44,
                                  decoration: BoxDecoration(
                                    gradient: AppColors.brandGradient,
                                    borderRadius: BorderRadius.circular(13),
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
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        stage.label,
                                        style: AppText.title.copyWith(
                                          fontSize: 16,
                                        ),
                                      ),
                                      Text(stage.hint, style: AppText.bodySm),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 14),
                            // Progress dots
                            Row(
                              children: List.generate(_stages.length, (i) {
                                final done = i < _current;
                                final active = i == _current;
                                return Expanded(
                                  child: Row(
                                    children: [
                                      Expanded(
                                        child: AnimatedContainer(
                                          duration: const Duration(
                                            milliseconds: 300,
                                          ),
                                          height: 4,
                                          decoration: BoxDecoration(
                                            color: (done || active)
                                                ? AppColors.orange
                                                : AppColors.surfaceMid,
                                            borderRadius: BorderRadius.circular(
                                              99,
                                            ),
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
                          backgroundColor: isDone
                              ? AppColors.success
                              : AppColors.orange,
                          foregroundColor: Colors.white,
                          elevation: 0,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16),
                          ),
                          padding: const EdgeInsets.symmetric(vertical: 16),
                        ),
                        child: _updating
                            ? const SizedBox(
                                width: 22,
                                height: 22,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2.5,
                                  color: Colors.white,
                                ),
                              )
                            : Text(
                                isDone ? 'Job complete!' : _nextLabel(),
                                style: TextStyle(
                                  fontFamily: AppText.display,
                                  fontWeight: FontWeight.w800,
                                  fontSize: 16,
                                  color: Colors.white,
                                ),
                              ),
                      ),

                      if (!isDone && _current < 2) ...[
                        const SizedBox(height: 8),
                        TextButton(
                          onPressed: _cancelJob,
                          child: Text(
                            'Cancel job',
                            style: AppText.bodySm.copyWith(
                              color: AppColors.error,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],

                      SizedBox(
                        height: MediaQuery.of(context).padding.bottom + 12,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _nextLabel() {
    if (_current + 1 >= _stages.length) return 'Done';
    switch (_stages[_current + 1].status) {
      case 'on_the_way':
        return "I'm on my way";
      case 'picked_up':
        return "I've arrived";
      case 'washing':
        return 'Service started';
      case 'delivered':
        return 'Mark as complete';
      default:
        return 'Next';
    }
  }
}

// ──────────────────────────────────────────────────────────
// Shared sub-widgets
// ──────────────────────────────────────────────────────────

class _TimerCircle extends StatelessWidget {
  final int remaining, total;
  final Color color;
  const _TimerCircle({
    required this.remaining,
    required this.total,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 56,
      height: 56,
      child: Stack(
        alignment: Alignment.center,
        children: [
          CircularProgressIndicator(
            value: remaining / total,
            strokeWidth: 4,
            color: color,
            backgroundColor: AppColors.surfaceMid,
          ),
          Text(
            '$remaining',
            style: TextStyle(
              fontFamily: AppText.display,
              fontWeight: FontWeight.w800,
              fontSize: 16,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}

class _JobDetailCard extends StatelessWidget {
  final PhosphorIconData icon;
  final String label, value;
  const _JobDetailCard({
    required this.icon,
    required this.label,
    required this.value,
  });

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
          Text(
            value,
            style: AppText.chip.copyWith(fontSize: 13, color: AppColors.dark),
          ),
        ],
      ),
    );
  }
}

class _ProviderStage {
  final String status, label, hint;
  final PhosphorIconData icon;
  const _ProviderStage(this.status, this.icon, this.label, this.hint);
}
