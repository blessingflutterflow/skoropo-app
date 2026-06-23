import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:geolocator/geolocator.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/app_map.dart';
import '../../../core/services/paystack_service.dart';
import '../../tracking/screens/tracking_screen.dart';
import '../../../core/theme/app_text.dart';
import 'payment_screen.dart';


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

  // Positions
  double _userLat     = -25.7461;
  double _userLng     =  28.1881;
  double _providerLat = -25.7510;
  double _providerLng =  28.1920;

  // Route — filled by OSRM
  List<List<double>> _routePoints  = [];
  int    _etaMinutes               = 0;
  double _distanceKm               = 0.0;
  bool   _routeLoaded              = false;

  StreamSubscription<DocumentSnapshot>? _bookingSub;

  @override
  void initState() {
    super.initState();
    _cardCtrl = AnimationController(
        vsync: this, duration: const Duration(milliseconds: 400));
    _cardSlide = Tween(begin: const Offset(0, 0.3), end: Offset.zero)
        .animate(CurvedAnimation(parent: _cardCtrl, curve: Curves.easeOutCubic));
    _cardOpacity = Tween(begin: 0.0, end: 1.0)
        .animate(CurvedAnimation(parent: _cardCtrl, curve: Curves.easeOut));
    _cardCtrl.forward();
    _loadPositionsAndRoute();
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
      final status =
          (snap.data() as Map<String, dynamic>)['status'] as String?;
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

  Future<void> _loadPositionsAndRoute() async {
    // 1. Customer GPS
    try {
      final pos = await Geolocator.getCurrentPosition(
        locationSettings:
            const LocationSettings(accuracy: LocationAccuracy.high),
      );
      if (mounted) setState(() { _userLat = pos.latitude; _userLng = pos.longitude; });
    } catch (_) {}

    // 2. Provider location from Firestore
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

    // 3. Fetch real road route from OSRM
    await _fetchOsrmRoute();
  }

  /// Calls OSRM to get a road-following polyline, real distance, and real ETA.
  /// Route: provider → customer (provider is driving to the customer).
  Future<void> _fetchOsrmRoute() async {
    try {
      // OSRM coordinates are lng,lat (GeoJSON order)
      final url =
          'https://router.project-osrm.org/route/v1/driving'
          '/$_providerLng,$_providerLat;$_userLng,$_userLat'
          '?overview=full&geometries=geojson';

      final client  = HttpClient();
      final request = await client.getUrl(Uri.parse(url));
      final response = await request.close();
      final body    = await response.transform(utf8.decoder).join();
      client.close();

      final json = jsonDecode(body) as Map<String, dynamic>;
      final routes = json['routes'] as List?;
      if (routes == null || routes.isEmpty) return;

      final route    = routes.first as Map<String, dynamic>;
      final duration = (route['duration'] as num).toDouble(); // seconds
      final distance = (route['distance'] as num).toDouble(); // metres
      final geometry = route['geometry'] as Map<String, dynamic>;
      final coords   = geometry['coordinates'] as List;

      // GeoJSON is [lng, lat] — flip to [lat, lng] for AppMap
      final points = coords.map<List<double>>((c) {
        final pt = c as List;
        return [(pt[1] as num).toDouble(), (pt[0] as num).toDouble()];
      }).toList();

      if (mounted) {
        setState(() {
          _routePoints = points;
          _etaMinutes  = (duration / 60).ceil();
          _distanceKm  = distance / 1000;
          _routeLoaded = true;
        });
        // Fit camera to show the full route
        _fitRouteBounds();
      }
    } catch (_) {
      // OSRM failed — fall back to straight line so the screen still works
      if (mounted) {
        setState(() {
          _routePoints = [[_providerLat, _providerLng], [_userLat, _userLng]];
          _etaMinutes  = 10;
          _distanceKm  = _haversineKm(_providerLat, _providerLng, _userLat, _userLng);
          _routeLoaded = true;
        });
      }
    }
  }

  double _haversineKm(double lat1, double lng1, double lat2, double lng2) {
    const r = 6371.0;
    final dLat = (lat2 - lat1) * 3.14159265 / 180;
    final dLng = (lng2 - lng1) * 3.14159265 / 180;
    final a = (dLat / 2) * (dLat / 2) +
        (lat1 * 3.14159265 / 180) * (lat2 * 3.14159265 / 180) *
        (dLng / 2) * (dLng / 2);
    return r * 2 * (a < 1 ? a : 1);
  }

  AppMapController? _mapCtrl;

  void _fitRouteBounds() {
    if (_mapCtrl == null || _routePoints.isEmpty) return;
    final lats = _routePoints.map((p) => p[0]);
    final lngs = _routePoints.map((p) => p[1]);
    _mapCtrl!.animateToBounds(
      lats.reduce((a, b) => a < b ? a : b),
      lngs.reduce((a, b) => a < b ? a : b),
      lats.reduce((a, b) => a > b ? a : b),
      lngs.reduce((a, b) => a > b ? a : b),
    );
  }

  void _goToTracking() {
    final bookingId      = widget.bookingData['bookingId'] as String?
        ?? 'demo_${DateTime.now().millisecondsSinceEpoch}';
    final providerMap    = widget.bookingData['provider'] as Map<String, dynamic>?;
    final providerName   = providerMap?['name']   as String? ?? 'Provider';
    final providerRating = (providerMap?['rating'] as num?)?.toDouble() ?? 4.8;

    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => TrackingScreen(
          bookingId:      bookingId,
          providerName:   providerName,
          providerRating: providerRating,
          etaMinutes:     _etaMinutes > 0 ? _etaMinutes : 8,
          userLat:        _userLat,
          userLng:        _userLng,
          providerLat:    _providerLat,
          providerLng:    _providerLng,
          providerId:     widget.bookingData['providerId'] as String? ?? '',
        ),
      ),
    );
  }

  Future<void> _confirm() async {
    final bookingId  = widget.bookingData['bookingId'] as String?;
    final providerId = widget.bookingData['providerId'] as String?;

    // No real booking — skip payment (demo/test mode)
    if (bookingId == null || providerId == null) {
      _goToTracking();
      return;
    }

    if (!mounted) return;
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => const Center(child: CircularProgressIndicator()),
    );

    try {
      // Read pricing from the booking doc (customer owns this — permitted)
      final bookingDoc = await FirebaseFirestore.instance
          .collection('bookings').doc(bookingId).get();

      if (!mounted) return;

      if (!bookingDoc.exists) {
        Navigator.of(context).pop();
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Booking not found. Please try again.')),
        );
        return;
      }

      final pricing = (bookingDoc.data()!['pricing'] as Map?)?.cast<String, dynamic>();

      if (pricing == null) {
        Navigator.of(context).pop();
        _goToTracking();
        return;
      }

      final customerPays     = (pricing['customerPays']  as num?)?.toDouble() ?? 0.0;
      final providerEarns    = (pricing['providerEarns'] as num?)?.toDouble() ?? 0.0;
      final platformFeeRands = (customerPays - providerEarns).clamp(0.0, double.infinity);

      // subaccountCode is fetched server-side by the Cloud Function —
      // no need to read the provider's user doc from the client

      final user  = FirebaseAuth.instance.currentUser;
      final email = (user?.email?.isNotEmpty == true)
          ? user!.email!
          : '${user?.uid ?? 'customer'}@skoropo.app';

      final result = await PaystackService.initializeTransaction(
        bookingId:       bookingId,
        customerId:      user?.uid ?? '',
        customerEmail:   email,
        amountKobo:      PaystackService.rToKobo(customerPays),
        platformFeeKobo: PaystackService.rToKobo(platformFeeRands),
      );

      if (!mounted) return;
      Navigator.of(context).pop(); // dismiss loader

      final authUrl = result['authorizationUrl'] as String?;

      if (authUrl == null || authUrl.isEmpty) {
        _goToTracking();
        return;
      }

      final paid = await Navigator.of(context).push<bool>(
        MaterialPageRoute(
          builder: (_) => PaymentScreen(
            authorizationUrl: authUrl,
            reference:        result['reference'] as String,
            bookingId:        bookingId,
            amountRands:      customerPays,
          ),
        ),
      );

      if (paid == true && mounted) _goToTracking();

    } catch (e) {
      if (!mounted) return;
      Navigator.of(context).pop();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Payment failed: ${e.toString().replaceAll('Exception: ', '')}'),
          backgroundColor: Colors.red,
        ),
      );
    }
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

    // Camera centre: midpoint of route or midpoint of the two pins
    final midLat = (_userLat + _providerLat) / 2;
    final midLng = (_userLng + _providerLng) / 2;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: const SystemUiOverlayStyle(
        statusBarColor:          Colors.transparent,
        statusBarIconBrightness: Brightness.dark,
      ),
      child: Scaffold(
        body: Stack(
          children: [
            // ── Map ────────────────────────────────────────────
            AppMap(
              lat:  midLat,
              lng:  midLng,
              zoom: 13.0,
              markers: [
                AppMapMarker(
                  id:         'customer',
                  lat:        _userLat,
                  lng:        _userLng,
                  type:       AppMapMarkerType.customer,
                ),
                AppMapMarker(
                  id:         'provider',
                  lat:        _providerLat,
                  lng:        _providerLng,
                  type:       AppMapMarkerType.provider,
                ),
              ],
              polylines: _routePoints.isNotEmpty
                  ? [AppMapPolyline(id: 'route', points: _routePoints)]
                  : [],
              onMapCreated: (ctrl) {
                _mapCtrl = ctrl;
                if (_routeLoaded) _fitRouteBounds();
              },
            ),

            // ── Top bar ─────────────────────────────────────────
            Positioned(
              top: 0, left: 0, right: 0,
              child: SafeArea(
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                      horizontal: 16, vertical: 10),
                  child: Row(
                    children: [
                      _circleBtn(PhosphorIconsBold.arrowLeft,
                          () => Navigator.of(context).pop()),
                      const Spacer(),
                      // Status pill
                      ClipRRect(
                        borderRadius: BorderRadius.circular(99),
                        child: BackdropFilter(
                          filter:
                              ui.ImageFilter.blur(sigmaX: 16, sigmaY: 16),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 16, vertical: 8),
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
                                    style: AppText.chip.copyWith(
                                        fontSize: 12,
                                        color: AppColors.dark)),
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

            // ── Bottom card ─────────────────────────────────────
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
                    etaMinutes:     _etaMinutes,
                    distanceKm:     _distanceKm,
                    routeLoaded:    _routeLoaded,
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

// ── Provider card ─────────────────────────────────────────

class _ProviderCard extends StatelessWidget {
  final String               providerName;
  final double               providerRating;
  final Map<String, dynamic> bookingData;
  final int                  etaMinutes;
  final double               distanceKm;
  final bool                 routeLoaded;
  final Future<void> Function() onConfirm;
  final VoidCallback             onCancel;

  const _ProviderCard({
    required this.providerName,
    required this.providerRating,
    required this.bookingData,
    required this.etaMinutes,
    required this.distanceKm,
    required this.routeLoaded,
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
    final serviceLabel =
        service[0].toUpperCase() + service.substring(1).replaceAll('_', ' ');

    return Container(
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(36)),
        boxShadow: [
          BoxShadow(
              color: Color(0x18000000),
              blurRadius: 40,
              offset: Offset(0, -8))
        ],
      ),
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Handle bar
          Container(
            width: 40, height: 4,
            decoration: BoxDecoration(
              color: AppColors.surfaceHigh,
              borderRadius: BorderRadius.circular(99),
            ),
          ),
          const SizedBox(height: 20),

          // Provider info
          Row(
            children: [
              Container(
                width: 60, height: 60,
                decoration: BoxDecoration(
                  gradient: AppColors.brandGradient,
                  borderRadius: BorderRadius.circular(18),
                  boxShadow: [
                    BoxShadow(
                        color: AppColors.orange.withValues(alpha: 0.3),
                        blurRadius: 12,
                        offset: const Offset(0, 4)),
                  ],
                ),
                child: Center(
                  child: PhosphorIcon(PhosphorIconsBold.user,
                      color: Colors.white, size: 28),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(providerName,
                            style: AppText.title.copyWith(fontSize: 18)),
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            gradient: AppColors.brandGradient,
                            borderRadius: BorderRadius.circular(99),
                          ),
                          child: Text(
                            '★ ${providerRating.toStringAsFixed(1)}',
                            style: TextStyle(
                              fontFamily: AppText.body,
                              fontWeight: FontWeight.w700,
                              fontSize: 11,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text('$serviceLabel provider',
                        style: AppText.bodySm),
                  ],
                ),
              ),
            ],
          ),

          const SizedBox(height: 16),

          // ETA + distance row
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(
              color: AppColors.surfaceBase,
              borderRadius: BorderRadius.circular(14),
            ),
            child: routeLoaded
                ? Row(
                    mainAxisAlignment: MainAxisAlignment.spaceAround,
                    children: [
                      _RouteChip(
                        icon:  PhosphorIconsBold.clock,
                        label: '$etaMinutes min',
                        sub:   'ETA',
                      ),
                      Container(
                          width: 1, height: 32,
                          color: AppColors.surfaceMid),
                      _RouteChip(
                        icon:  PhosphorIconsBold.mapPin,
                        label: '${distanceKm.toStringAsFixed(1)} km',
                        sub:   'distance',
                      ),
                      Container(
                          width: 1, height: 32,
                          color: AppColors.surfaceMid),
                      _RouteChip(
                        icon:  PhosphorIconsBold.path,
                        label: 'Via roads',
                        sub:   'route',
                      ),
                    ],
                  )
                : Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const SizedBox(
                        width: 14, height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                      const SizedBox(width: 10),
                      Text('Calculating route…',
                          style: AppText.bodySm),
                    ],
                  ),
          ),

          const SizedBox(height: 16),

          // Confirm button
          ElevatedButton(
            onPressed: onConfirm,
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.orange,
              foregroundColor: Colors.white,
              elevation: 0,
              minimumSize: const Size(double.infinity, 52),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16)),
            ),
            child: Text(
              'Confirm — R${total.toStringAsFixed(0)}',
              style: TextStyle(
                fontFamily: AppText.display,
                fontWeight: FontWeight.w800,
                fontSize: 15,
              ),
            ),
          ),

          TextButton(
            onPressed: onCancel,
            child: Text(
              'Cancel request',
              style: AppText.bodySm
                  .copyWith(color: AppColors.error, fontWeight: FontWeight.w600),
            ),
          ),

          SizedBox(height: MediaQuery.of(context).padding.bottom + 4),
        ],
      ),
    );
  }
}

class _RouteChip extends StatelessWidget {
  final PhosphorIconData icon;
  final String label;
  final String sub;
  const _RouteChip({required this.icon, required this.label, required this.sub});

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        PhosphorIcon(icon, color: AppColors.orange, size: 18),
        const SizedBox(height: 4),
        Text(label,
            style: AppText.chip.copyWith(fontSize: 13, color: AppColors.dark)),
        Text(sub,
            style: AppText.bodySm.copyWith(fontSize: 10, color: AppColors.muted)),
      ],
    );
  }
}
