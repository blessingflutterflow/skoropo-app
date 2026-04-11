import 'dart:async';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:geolocator/geolocator.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/app_map.dart';
import '../../tracking/screens/tracking_screen.dart';
import '../../../core/theme/app_text.dart';


class ProviderFoundScreen extends StatefulWidget {
  final Map<String, dynamic> bookingData;
  const ProviderFoundScreen({super.key, required this.bookingData});

  @override
  State<ProviderFoundScreen> createState() => _ProviderFoundScreenState();
}

class _ProviderFoundScreenState extends State<ProviderFoundScreen>
    with SingleTickerProviderStateMixin {

  late final AnimationController _cardCtrl;
  late final Animation<Offset>   _cardSlide;
  late final Animation<double>   _cardOpacity;

  // Real positions — loaded on init
  double _userLat     = -25.7461;
  double _userLng     =  28.1881;
  double _providerLat = -25.7510;
  double _providerLng =  28.1920;

  StreamSubscription<DocumentSnapshot>? _bookingSub;

  @override
  void initState() {
    super.initState();
    _cardCtrl = AnimationController(vsync: this, duration: const Duration(milliseconds: 400));
    _cardSlide = Tween(begin: const Offset(0, 0.3), end: Offset.zero)
        .animate(CurvedAnimation(parent: _cardCtrl, curve: Curves.easeOutCubic));
    _cardOpacity = Tween(begin: 0.0, end: 1.0)
        .animate(CurvedAnimation(parent: _cardCtrl, curve: Curves.easeOut));
    _cardCtrl.forward();
    _loadPositions();
    _startBookingListener();
  }

  void _startBookingListener() {
    final bookingId = widget.bookingData['bookingId'] as String?;
    if (bookingId == null) return;
    _bookingSub = FirebaseFirestore.instance
        .collection('bookings')
        .doc(bookingId)
        .snapshots()
        .listen((snap) {
      if (!snap.exists || !mounted) return;
      final status = (snap.data() as Map<String, dynamic>)['status'] as String?;
      if (status == 'cancelled') {
        _bookingSub?.cancel();
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('This request was cancelled')),
        );
        Navigator.of(context).popUntil((r) => r.isFirst);
      }
    });
  }

  Future<void> _cancelRequest() async {
    final bookingId = widget.bookingData['bookingId'] as String?;
    if (bookingId == null) return;
    _bookingSub?.cancel();
    await FirebaseFirestore.instance
        .collection('bookings')
        .doc(bookingId)
        .update({'status': 'cancelled'});
    if (!mounted) return;
    Navigator.of(context).popUntil((r) => r.isFirst);
  }

  Future<void> _loadPositions() async {
    // 1. Customer's current GPS
    try {
      final pos = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(accuracy: LocationAccuracy.high),
      );
      if (mounted) {
        setState(() {
        _userLat = pos.latitude;
        _userLng = pos.longitude;
      });
      }
    } catch (_) {}

    // 2. Provider's location from provider_locations/{providerId}
    final providerId = widget.bookingData['providerId'] as String?;
    if (providerId != null) {
      try {
        final doc = await FirebaseFirestore.instance
            .collection('provider_locations')
            .doc(providerId)
            .get();
        if (doc.exists && mounted) {
          final data = doc.data()!;
          setState(() {
            _providerLat = (data['lat'] as num).toDouble();
            _providerLng = (data['lng'] as num).toDouble();
          });
        }
      } catch (_) {}
    }
    if (mounted) setState(() {});
  }

  void _confirm() {
    final bookingId     = widget.bookingData['bookingId'] as String?
        ?? widget.bookingData['bookingId'] as String?
        ?? 'demo_${DateTime.now().millisecondsSinceEpoch}';
    final providerMap   = widget.bookingData['provider'] as Map<String, dynamic>?;
    final providerName  = providerMap?['name']   as String? ?? 'Provider';
    final providerRating = (providerMap?['rating'] as num?)?.toDouble() ?? 4.8;

    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => TrackingScreen(
          bookingId:      bookingId,
          providerName:   providerName,
          providerRating: providerRating,
          etaMinutes:     8,
          userLat:        _userLat,
          userLng:        _userLng,
          providerLat:    _providerLat,
          providerLng:    _providerLng,
          providerId:     widget.bookingData['providerId'] as String? ?? '',
        ),
      ),
    );
  }

  @override
  void dispose() {
    _bookingSub?.cancel();
    _cardCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final providerMap    = widget.bookingData['provider'] as Map<String, dynamic>?;
    final providerName   = providerMap?['name']   as String? ?? 'Provider';
    final providerRating = (providerMap?['rating'] as num?)?.toDouble() ?? 4.8;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: const SystemUiOverlayStyle(
        statusBarColor:          Colors.transparent,
        statusBarIconBrightness: Brightness.dark,
      ),
      child: Scaffold(
        body: Stack(
          children: [
            // Map centered between user and provider
            AppMap(
              lat:  (_userLat + _providerLat) / 2,
              lng:  (_userLng + _providerLng) / 2,
              zoom: 13.5,
              markers: [
                AppMapMarker(id: 'user',     lat: _userLat,     lng: _userLng,     isOrange: true),
                AppMapMarker(id: 'provider', lat: _providerLat, lng: _providerLng, isOrange: false),
              ],
              polylines: [
                AppMapPolyline(id: 'route', points: [[_userLat, _userLng], [_providerLat, _providerLng]]),
              ],
            ),

            // Top bar
            Positioned(
              top: 0, left: 0, right: 0,
              child: SafeArea(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                  child: Row(
                    children: [
                      _circleBtn(PhosphorIconsBold.arrowLeft, () => Navigator.of(context).pop()),
                      const Spacer(),
                      // Status pill
                      ClipRRect(
                        borderRadius: BorderRadius.circular(99),
                        child: BackdropFilter(
                          filter: ui.ImageFilter.blur(sigmaX: 16, sigmaY: 16),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                            color: Colors.white.withValues(alpha: 0.82),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Container(
                                  width: 8, height: 8,
                                  decoration: const BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: AppColors.success,
                                  ),
                                ),
                                const SizedBox(width: 7),
                                Text('Provider found',
                                  style: AppText.chip.copyWith(fontSize: 12, color: AppColors.dark)),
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

            // Provider card (bottom sheet)
            Align(
              alignment: Alignment.bottomCenter,
              child: SlideTransition(
                position: _cardSlide,
                child: FadeTransition(
                  opacity: _cardOpacity,
                  child: _ProviderCard(
                    providerName:   providerName,
                    providerRating: providerRating,
                    bookingData:    widget.bookingData,
                    onConfirm:      _confirm,
                    onCancel:       _cancelRequest,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _circleBtn(PhosphorIconData icon, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(99),
        child: BackdropFilter(
          filter: ui.ImageFilter.blur(sigmaX: 16, sigmaY: 16),
          child: Container(
            width: 44, height: 44,
            color: Colors.white.withValues(alpha: 0.82),
            child: Center(
              child: PhosphorIcon(icon, color: AppColors.dark, size: 20),
            ),
          ),
        ),
      ),
    );
  }
}

// ──────────────────────────────────────────────────────────
class _ProviderCard extends StatelessWidget {
  final String               providerName;
  final double               providerRating;
  final Map<String, dynamic> bookingData;
  final VoidCallback         onConfirm;
  final VoidCallback         onCancel;

  const _ProviderCard({
    required this.providerName,
    required this.providerRating,
    required this.bookingData,
    required this.onConfirm,
    required this.onCancel,
  });

  @override
  Widget build(BuildContext context) {
    final pricing      = bookingData['pricing'] as Map<String, dynamic>?;
    final total        = (pricing?['customerPays'] as num?)?.toDouble() ?? 0.0;
    final service      = (bookingData['service'] as String?)?.isNotEmpty == true
        ? bookingData['service'] as String
        : 'laundry';
    final serviceLabel = service[0].toUpperCase() + service.substring(1);

    return Container(
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(36)),
        boxShadow: [BoxShadow(color: Color(0x18000000), blurRadius: 40, offset: Offset(0, -8))],
      ),
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 40, height: 4,
            decoration: BoxDecoration(
              color: AppColors.surfaceHigh,
              borderRadius: BorderRadius.circular(99),
            ),
          ),
          const SizedBox(height: 20),

          // Provider row
          Row(
            children: [
              Container(
                width: 60, height: 60,
                decoration: BoxDecoration(
                  gradient: AppColors.brandGradient,
                  borderRadius: BorderRadius.circular(18),
                  boxShadow: [
                    BoxShadow(color: AppColors.orange.withValues(alpha: 0.3),
                      blurRadius: 12, offset: const Offset(0, 4)),
                  ],
                ),
                child: Center(
                  child: PhosphorIcon(PhosphorIconsBold.user, color: Colors.white, size: 28),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(providerName, style: AppText.title.copyWith(fontSize: 18)),
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            gradient: AppColors.brandGradient,
                            borderRadius: BorderRadius.circular(99),
                          ),
                          child: Text('★ ${providerRating.toStringAsFixed(1)}',
                            style: TextStyle(
                              fontFamily: AppText.body,
                              fontWeight: FontWeight.w700,
                              fontSize: 11, color: Colors.white,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text('$serviceLabel provider · nearby', style: AppText.bodySm),
                  ],
                ),
              ),
            ],
          ),

          const SizedBox(height: 20),

          // Confirm button
          ElevatedButton(
            onPressed: onConfirm,
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.orange,
              foregroundColor: Colors.white,
              elevation: 0,
              minimumSize: const Size(double.infinity, 52),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            ),
            child: Text('Confirm — R${total.toStringAsFixed(0)}',
              style: TextStyle(
                fontFamily: AppText.display,
                fontWeight: FontWeight.w800,
                fontSize:   15,
              ),
            ),
          ),

          TextButton(
            onPressed: onCancel,
            child: Text('Cancel request',
              style: AppText.bodySm.copyWith(
                color: AppColors.error, fontWeight: FontWeight.w600)),
          ),

          SizedBox(height: MediaQuery.of(context).padding.bottom + 4),
        ],
      ),
    );
  }
}
