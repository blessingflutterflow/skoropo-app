import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:geolocator/geolocator.dart';
import 'package:geocoding/geocoding.dart';
import 'dart:async';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../../../core/utils/geohash.dart';
import '../../auth/screens/auth_screen.dart';
import '../../provider/screens/incoming_job_screen.dart';
import '../../../core/services/notification_service.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/app_map.dart';
import '../../laundry/screens/laundry_order_screen.dart';
import '../../laundry/screens/searching_screen.dart';
import '../../laundry/screens/barber_order_screen.dart';
import '../../tracking/screens/tracking_screen.dart';
import '../../../core/theme/app_text.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  AppMapController? _mapCtrl;
  int _navIndex = 0;

  final _inputCtrl  = TextEditingController();
  bool   _showSubmit = false;
  String _cityLabel      = 'Locating…';
  // 'locating' | 'ready' | 'no_service' | 'denied' | 'error'
  String _locationStatus = 'locating';

  // Role
  String _role      = 'customer'; // loaded from Firestore
  bool   _roleLoaded = false;

  // Provider state
  bool         _isOnline        = false;
  bool         _togglingOnline  = false;
  final double _todayEarnings   = 0.0;
  List<String> _providerServices = [];

  // Provider job listener
  StreamSubscription<QuerySnapshot>? _jobSub;
  bool _handlingJob = false;

  // Nearby providers (customer home screen)
  StreamSubscription<QuerySnapshot>? _providersSub;
  List<AppMapMarker> _providerMarkers = [];
  int  _nearbyCount  = 0;
  double? _userLat;
  double? _userLng;

  @override
  void initState() {
    super.initState();
    _loadRole();
  }

  Future<void> _loadRole() async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return;

    // Ensure FCM token is saved now that user is confirmed logged in
    NotificationService.saveTokenForCurrentUser();

    final doc = await FirebaseFirestore.instance.collection('users').doc(uid).get();
    if (!mounted) return;
    final isOnline = (doc.data()?['isOnline'] as bool?) ?? false;
    final services = (doc.data()?['services'] as List?)?.cast<String>() ?? [];
    setState(() {
      _role             = (doc.data()?['role'] as String?) ?? 'customer';
      _isOnline         = isOnline;
      _providerServices = services;
      _roleLoaded       = true;
    });

    // Resume job listener if provider was already online
    if (_role == 'provider' && isOnline) {
      _startJobListener();
    }

    // Restore any active session
    _restoreActiveSession();
  }

  Future<void> _restoreActiveSession() async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null || !mounted) return;

    try {
      if (_role == 'customer') {
        final snap = await FirebaseFirestore.instance
            .collection('bookings')
            .where('customerId', isEqualTo: uid)
            .where('status', whereIn: ['pending', 'accepted', 'on_the_way', 'picked_up', 'washing'])
            .orderBy('createdAt', descending: true)
            .limit(1)
            .get();
        if (snap.docs.isEmpty || !mounted) return;

        final doc    = snap.docs.first;
        final data   = doc.data();
        final status = data['status'] as String;

        if (status == 'pending') {
          Navigator.of(context).push(MaterialPageRoute(
            builder: (_) => SearchingScreen(bookingData: data, bookingId: doc.id),
          ));
        } else {
          final providerName   = (data['provider']?['name']   as String?)?.toString() ?? 'Provider';
          final providerRating = ((data['provider']?['rating'] as num?)?.toDouble()) ?? 4.5;
          final providerId     = data['providerId'] as String? ?? '';
          Navigator.of(context).push(MaterialPageRoute(
            builder: (_) => TrackingScreen(
              bookingId:      doc.id,
              providerName:   providerName,
              providerRating: providerRating,
              etaMinutes:     8,
              userLat:        (data['customerLat'] as num?)?.toDouble() ?? 0,
              userLng:        (data['customerLng'] as num?)?.toDouble() ?? 0,
              providerLat:    0,
              providerLng:    0,
              providerId:     providerId,
            ),
          ));
        }
      } else if (_role == 'provider') {
        final snap = await FirebaseFirestore.instance
            .collection('bookings')
            .where('providerId', isEqualTo: uid)
            .where('status', whereIn: ['accepted', 'on_the_way', 'picked_up', 'washing'])
            .limit(1)
            .get();
        if (snap.docs.isEmpty || !mounted) return;

        final doc  = snap.docs.first;
        Navigator.of(context).push(MaterialPageRoute(
          builder: (_) => ActiveJobScreen(
            bookingId:   doc.id,
            bookingData: doc.data(),
          ),
        ));
      }
    } catch (_) {}
  }

  void _onNav(int i) {
    if (i == 3) {
      // Profile tab — show logout dialog
      showDialog(
        context: context,
        builder: (_) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          title: Text('Account', style: AppText.title.copyWith(fontSize: 18)),
          content: Text('What would you like to do?', style: AppText.bodyMd),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text('Cancel', style: AppText.bodySm),
            ),
            ElevatedButton(
              onPressed: () async {
                Navigator.pop(context);
                await FirebaseAuth.instance.signOut();
                if (!mounted) return;
                Navigator.of(context).pushAndRemoveUntil(
                  MaterialPageRoute(builder: (_) => const AuthScreen()),
                  (_) => false,
                );
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.error,
                foregroundColor: Colors.white,
                elevation: 0,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              child: const Text('Log out'),
            ),
          ],
        ),
      );
    } else {
      setState(() => _navIndex = i);
    }
  }

  Future<void> _toggleOnline() async {
    if (_togglingOnline) return;
    setState(() => _togglingOnline = true);

    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) { setState(() => _togglingOnline = false); return; }

    final goingOnline = !_isOnline;

    if (goingOnline) {
      // Get current position before going online
      try {
        final pos = await Geolocator.getCurrentPosition(
          locationSettings: const LocationSettings(accuracy: LocationAccuracy.high),
        );
        await FirebaseFirestore.instance
            .collection('provider_locations')
            .doc(uid)
            .set({
              'lat':      pos.latitude,
              'lng':      pos.longitude,
              'geohash':  Geohash.encode(pos.latitude, pos.longitude, precision: 6),
              'isOnline': true,
              'updatedAt': FieldValue.serverTimestamp(),
            });
      } catch (_) {}
    } else {
      // Going offline — remove location doc
      await FirebaseFirestore.instance
          .collection('provider_locations')
          .doc(uid)
          .delete();
    }

    await FirebaseFirestore.instance
        .collection('users')
        .doc(uid)
        .update({'isOnline': goingOnline});

    if (!mounted) return;
    setState(() {
      _isOnline       = goingOnline;
      _togglingOnline = false;
    });

    if (goingOnline) {
      _startJobListener();
    } else {
      _stopJobListener();
    }
  }

  Future<void> _requestLocationAndCenter() async {
    if (mounted) setState(() { _cityLabel = 'Locating…'; _locationStatus = 'locating'; });

    bool svcOn = await Geolocator.isLocationServiceEnabled();
    if (!svcOn) {
      if (mounted) setState(() { _cityLabel = 'GPS is off'; _locationStatus = 'no_service'; });
      return;
    }

    LocationPermission perm = await Geolocator.checkPermission();
    if (perm == LocationPermission.denied) {
      perm = await Geolocator.requestPermission();
    }
    if (perm == LocationPermission.deniedForever) {
      if (mounted) setState(() { _cityLabel = 'Location blocked'; _locationStatus = 'denied'; });
      return;
    }
    if (perm == LocationPermission.denied) {
      if (mounted) setState(() { _cityLabel = 'Location denied'; _locationStatus = 'denied'; });
      return;
    }

    try {
      final pos = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(accuracy: LocationAccuracy.high),
      ).timeout(const Duration(seconds: 15));

      if (!mounted) return;
      _userLat = pos.latitude;
      _userLng = pos.longitude;
      setState(() => _locationStatus = 'ready');

      if (_role == 'customer') _startProviderStream(pos.latitude, pos.longitude);
      _mapCtrl?.animateTo(pos.latitude, pos.longitude, zoom: 15.0);

      // Reverse geocode → suburb, city
      for (int attempt = 0; attempt < 2; attempt++) {
        try {
          if (attempt > 0) await Future.delayed(const Duration(seconds: 2));
          final placemarks = await placemarkFromCoordinates(pos.latitude, pos.longitude);
          if (placemarks.isNotEmpty && mounted) {
            final p      = placemarks.first;
            final suburb = p.subLocality ?? '';
            final city   = p.locality ?? p.administrativeArea ?? '';
            final label  = suburb.isNotEmpty && suburb != city ? '$suburb, $city' : city;
            if (label.isNotEmpty) { setState(() => _cityLabel = label); return; }
          }
        } catch (_) {}
      }
      if (mounted) setState(() => _cityLabel = 'Your location');
    } catch (_) {
      if (mounted) setState(() { _cityLabel = 'Location failed'; _locationStatus = 'error'; });
    }
  }

  static const _chips = [
    _Chip('Laundry',  PhosphorIconsBold.tShirt,       'Laundry near me now'),
    _Chip('Haircut',  PhosphorIconsBold.scissors,      'Haircut at home today'),
    _Chip('Cleaning', PhosphorIconsBold.broom,         'Home cleaning today'),
    _Chip('Help now', PhosphorIconsBold.warningCircle, 'I need help urgently right now'),
    _Chip('Under R100', PhosphorIconsBold.currencyDollar, 'Something under R100 nearby'),
    _Chip('Handyman', PhosphorIconsBold.wrench,        'Fix something broken at home'),
  ];

  int? _activeChip;

  void _selectChip(int i) {
    setState(() {
      _activeChip = (_activeChip == i) ? null : i;
      if (_activeChip != null) {
        _inputCtrl.text = _chips[i].intent;
        _showSubmit = true;
      } else {
        _inputCtrl.clear();
        _showSubmit = false;
      }
    });
  }

  void _onInputChanged(String v) {
    setState(() => _showSubmit = v.trim().isNotEmpty);
  }

  void _submit() {
    final text = _inputCtrl.text.trim().toLowerCase();
    if (text.isEmpty) return;

    if (_locationStatus != 'ready') {
      final msg = switch (_locationStatus) {
        'no_service' => 'Please turn on GPS to request a service.',
        'denied'     => 'Location permission is required to book.',
        'error'      => 'Could not get your location. Tap the pin to retry.',
        _            => 'Getting your location — please wait.',
      };
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(msg), duration: const Duration(seconds: 3)),
      );
      return;
    }

    final isBarber = text.contains('haircut') || text.contains('barber') || text.contains('hair');

    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => isBarber
            ? const BarberOrderScreen()
            : const LaundryOrderScreen(),
      ),
    );
  }

  void _startJobListener() {
    _jobSub?.cancel();
    _jobSub = FirebaseFirestore.instance
        .collection('bookings')
        .where('status', isEqualTo: 'pending')
        .snapshots()
        .listen((snap) async {
      if (!mounted || _handlingJob) return;
      if (snap.docs.isEmpty) return;

      final uid      = FirebaseAuth.instance.currentUser?.uid;
      final services = _providerServices;
      final cutoff   = DateTime.now().subtract(const Duration(minutes: 10));

      // Find first job this provider: hasn't declined, didn't create,
      // matches their services, and was created within the last 10 minutes
      QueryDocumentSnapshot<Map<String, dynamic>>? eligible;
      for (final doc in snap.docs) {
        final d = doc.data();
        if (d['customerId'] == uid) continue;
        final declined = (d['declinedBy'] as List?)?.cast<String>() ?? [];
        if (uid != null && declined.contains(uid)) continue;
        // Service type filter — skip if service doesn't match
        // Empty services list means not yet loaded; skip all jobs to be safe
        final jobService = d['service'] as String? ?? 'laundry';
        if (!services.contains(jobService)) continue;
        // Age filter — skip stale jobs
        final createdAt = (d['createdAt'] as Timestamp?)?.toDate();
        if (createdAt != null && createdAt.isBefore(cutoff)) continue;
        eligible = doc;
        break;
      }
      if (eligible == null) return;

      final doc  = eligible;
      final data = doc.data();

      // Fetch provider's real display name from Firestore
      String providerName = 'Provider';
      if (uid != null) {
        try {
          final userDoc = await FirebaseFirestore.instance.collection('users').doc(uid).get();
          providerName = (userDoc.data()?['name'] as String?)
              ?? (userDoc.data()?['displayName'] as String?)
              ?? 'Provider';
        } catch (_) {}
      }

      if (!mounted || _handlingJob) return;
      _handlingJob = true;
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => IncomingJobScreen(
            bookingId:   doc.id,
            bookingData: {
              ...data,
              'assignedProviderId': uid,
              'providerName':   providerName,
              'providerRating': 4.8,
            },
          ),
        ),
      ).then((_) => _handlingJob = false);
    });
  }

  void _stopJobListener() {
    _jobSub?.cancel();
    _jobSub = null;
  }

  @override
  void dispose() {
    _jobSub?.cancel();
    _providersSub?.cancel();
    _inputCtrl.dispose();
    _mapCtrl?.dispose();
    super.dispose();
  }

  // ── Nearby provider stream (customer only) ────────────────
  void _startProviderStream(double userLat, double userLng) {
    _providersSub?.cancel();
    _providersSub = FirebaseFirestore.instance
        .collection('provider_locations')
        .snapshots()
        .listen((snap) {
      if (!mounted) return;
      final markers = <AppMapMarker>[];
      var count = 0;
      for (final doc in snap.docs) {
        final d   = doc.data();
        final lat = (d['lat'] as num?)?.toDouble();
        final lng = (d['lng'] as num?)?.toDouble();
        if (lat == null || lng == null) continue;
        final distM = Geolocator.distanceBetween(userLat, userLng, lat, lng);
        if (distM <= 10000) {
          count++;
          markers.add(AppMapMarker(
            id:    'online_${doc.id}',
            lat:   lat,
            lng:   lng,
            isDot: true,
          ));
        }
      }
      setState(() {
        _providerMarkers = markers;
        _nearbyCount     = count;
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: const SystemUiOverlayStyle(
        statusBarColor:          Colors.transparent,
        statusBarIconBrightness: Brightness.dark,
      ),
      child: Scaffold(
        resizeToAvoidBottomInset: false,
        body: Stack(
          children: [
            // ── Map ──────────────────────────────────
            AppMap(
              lat: _userLat ?? -25.7461,
              lng: _userLng ??  28.1881,
              zoom: 14.5,
              markers:  _role == 'customer' ? _providerMarkers : const [],
              onMapCreated: (ctrl) {
                _mapCtrl = ctrl;
                _requestLocationAndCenter();
              },
            ),

            // ── Top bar ───────────────────────────────
            _TopBar(
              cityLabel:       _cityLabel,
              nearbyCount:     _nearbyCount,
              locationStatus:  _locationStatus,
              onRetryLocation: _requestLocationAndCenter,
            ),

            // ── FABs (right side) ─────────────────────
            _MapFabs(mapCtrl: _mapCtrl, onCenter: _requestLocationAndCenter),

            // ── Bottom sheet (role-aware) ─────────────
            Align(
              alignment: Alignment.bottomCenter,
              child: !_roleLoaded
                  ? const SizedBox.shrink()
                  : _role == 'provider'
                      ? _ProviderSheet(
                          isOnline:      _isOnline,
                          toggling:      _togglingOnline,
                          todayEarnings: _todayEarnings,
                          navIndex:      _navIndex,
                          onToggle:      _toggleOnline,
                          onNav:         _onNav,
                        )
                      : _BottomSheet(
                          inputCtrl:      _inputCtrl,
                          showSubmit:     _showSubmit,
                          chips:          _chips,
                          activeChip:     _activeChip,
                          navIndex:       _navIndex,
                          locationStatus: _locationStatus,
                          onInput:        _onInputChanged,
                          onSubmit:       _submit,
                          onChip:         _selectChip,
                          onNav:          _onNav,
                          onRetryLocation: _requestLocationAndCenter,
                        ),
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
  final String   cityLabel;
  final int      nearbyCount;
  final String   locationStatus;
  final VoidCallback onRetryLocation;
  const _TopBar({
    required this.cityLabel,
    required this.nearbyCount,
    required this.locationStatus,
    required this.onRetryLocation,
  });

  @override
  Widget build(BuildContext context) {
    return Positioned(
      top: 0, left: 0, right: 0,
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: Row(
            children: [
              // Location pill — Flexible so it shrinks on small screens
              Flexible(
                fit: FlexFit.loose,
                child: _GlassButton(
                  onTap: () {
                    if (locationStatus == 'denied') {
                      Geolocator.openAppSettings();
                    } else if (locationStatus == 'no_service') {
                      Geolocator.openLocationSettings();
                    } else {
                      onRetryLocation();
                    }
                  },
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      locationStatus == 'locating'
                          ? const SizedBox(
                              width: 14, height: 14,
                              child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.orange),
                            )
                          : PhosphorIcon(
                              locationStatus == 'ready'
                                  ? PhosphorIconsFill.mapPin
                                  : PhosphorIconsBold.warningCircle,
                              color: locationStatus == 'ready' ? AppColors.orange : AppColors.error,
                              size: 16,
                            ),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          cityLabel,
                          style: AppText.chip.copyWith(
                            fontSize: 12,
                            color: locationStatus == 'ready' ? AppColors.dark : AppColors.error,
                          ),
                          overflow: TextOverflow.ellipsis,
                          maxLines: 1,
                        ),
                      ),
                      const SizedBox(width: 4),
                      PhosphorIcon(
                        locationStatus == 'ready'
                            ? PhosphorIconsRegular.caretDown
                            : PhosphorIconsBold.arrowCounterClockwise,
                        color: AppColors.muted,
                        size: 12,
                      ),
                    ],
                  ),
                ),
              ),

              const Spacer(),

              // Online badge
              _GlassButton(
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const _PulseDot(),
                    const SizedBox(width: 6),
                    Text('$nearbyCount online',
                      style: AppText.chip.copyWith(fontSize: 12, color: AppColors.dark),
                    ),
                  ],
                ),
              ),

              const SizedBox(width: 8),

              // Profile avatar
              GestureDetector(
                onTap: () {},
                child: Container(
                  width: 40, height: 40,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: AppColors.brandGradient,
                    border: Border.all(color: Colors.white, width: 2),
                    boxShadow: const [
                      BoxShadow(color: Color(0x26000000), blurRadius: 8, offset: Offset(0, 2)),
                    ],
                  ),
                  child: Center(
                    child: PhosphorIcon(PhosphorIconsBold.user, color: Colors.white, size: 18),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

}

// ──────────────────────────────────────────────────────────
// MAP FABs
// ──────────────────────────────────────────────────────────
class _MapFabs extends StatelessWidget {
  final AppMapController? mapCtrl;
  final VoidCallback      onCenter;
  const _MapFabs({this.mapCtrl, required this.onCenter});

  @override
  Widget build(BuildContext context) {
    return Positioned(
      right: 16,
      top:   0, bottom: 340,
      child: Align(
        alignment: Alignment.center,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _fab(PhosphorIconsBold.plus,  () => mapCtrl?.zoomIn()),
            const SizedBox(height: 10),
            _fab(PhosphorIconsBold.minus, () => mapCtrl?.zoomOut()),
            const SizedBox(height: 10),
            _fab(PhosphorIconsBold.crosshairSimple,  onCenter, orange: true),
          ],
        ),
      ),
    );
  }

  Widget _fab(PhosphorIconData icon, VoidCallback onTap, {bool orange = false}) {
    return GestureDetector(
      onTap: onTap,
      child: _GlassButton(
        padding: const EdgeInsets.all(10),
        child: PhosphorIcon(icon,
          color: orange ? AppColors.orange : AppColors.dark,
          size:  20,
        ),
      ),
    );
  }
}

// ──────────────────────────────────────────────────────────
// BOTTOM SHEET
// ──────────────────────────────────────────────────────────
class _BottomSheet extends StatelessWidget {
  final TextEditingController inputCtrl;
  final bool                  showSubmit;
  final List<_Chip>           chips;
  final int?                  activeChip;
  final int                   navIndex;
  final String                locationStatus;
  final ValueChanged<String>  onInput;
  final VoidCallback          onSubmit;
  final ValueChanged<int>     onChip;
  final ValueChanged<int>     onNav;
  final VoidCallback          onRetryLocation;

  const _BottomSheet({
    required this.inputCtrl,
    required this.showSubmit,
    required this.chips,
    required this.activeChip,
    required this.navIndex,
    required this.locationStatus,
    required this.onInput,
    required this.onSubmit,
    required this.onChip,
    required this.onNav,
    required this.onRetryLocation,
  });

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: const BorderRadius.vertical(top: Radius.circular(40)),
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(sigmaX: 24, sigmaY: 24),
        child: Container(
          color: Colors.white.withValues(alpha: 0.88),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Drag handle
              Container(
                width: 40, height: 4,
                margin: const EdgeInsets.only(top: 12, bottom: 20),
                decoration: BoxDecoration(
                  color: AppColors.surfaceHigh,
                  borderRadius: BorderRadius.circular(99),
                ),
              ),

              // Location banner — shown when location is not ready
              if (locationStatus != 'ready' && locationStatus != 'locating')
                GestureDetector(
                  onTap: () {
                    if (locationStatus == 'denied') {
                      Geolocator.openAppSettings();
                    } else if (locationStatus == 'no_service') {
                      Geolocator.openLocationSettings();
                    } else {
                      onRetryLocation();
                    }
                  },
                  child: Container(
                    width: double.infinity,
                    margin: const EdgeInsets.fromLTRB(20, 0, 20, 12),
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    decoration: BoxDecoration(
                      color:        AppColors.error.withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(14),
                      border:       Border.all(color: AppColors.error.withValues(alpha: 0.25)),
                    ),
                    child: Row(
                      children: [
                        PhosphorIcon(PhosphorIconsBold.warningCircle, color: AppColors.error, size: 16),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            locationStatus == 'no_service'
                                ? 'GPS is off — tap to open Location Settings'
                                : locationStatus == 'denied'
                                    ? 'Location blocked — tap to open App Settings'
                                    : 'Location unavailable — tap to retry',
                            style: AppText.bodySm.copyWith(color: AppColors.error, fontSize: 12),
                          ),
                        ),
                        PhosphorIcon(PhosphorIconsBold.arrowRight, color: AppColors.error, size: 14),
                      ],
                    ),
                  ),
                ),

              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Headline
                    Text(
                      'Just ask.',
                      style: AppText.headline,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      "Describe what you need — I'll handle the rest.",
                      style: AppText.bodyMd,
                    ),
                    const SizedBox(height: 16),

                    // Input row
                    GestureDetector(
                      onTap: () => FocusScope.of(context).requestFocus(FocusNode()),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                        decoration: BoxDecoration(
                          color:        AppColors.surfaceLow,
                          borderRadius: BorderRadius.circular(18),
                        ),
                        child: Row(
                          children: [
                            Container(
                              width: 36, height: 36,
                              decoration: BoxDecoration(
                                gradient: AppColors.brandGradient,
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Center(
                                child: PhosphorIcon(PhosphorIconsBold.sparkle, color: Colors.white, size: 16),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: TextField(
                                controller:   inputCtrl,
                                onChanged:    onInput,
                                onSubmitted:  (_) => onSubmit(),
                                style:        AppText.input.copyWith(fontSize: 15),
                                textInputAction: TextInputAction.go,
                                decoration: InputDecoration(
                                  hintText:      'Laundry tomorrow under R100…',
                                  hintStyle:     AppText.input.copyWith(
                                    color: const Color(0xFFB8A99A), fontWeight: FontWeight.w500, fontSize: 15,
                                  ),
                                  border:        InputBorder.none,
                                  isDense:       true,
                                  contentPadding: EdgeInsets.zero,
                                ),
                              ),
                            ),
                            AnimatedOpacity(
                              opacity:  showSubmit ? 1.0 : 0.0,
                              duration: const Duration(milliseconds: 200),
                              child: GestureDetector(
                                onTap: onSubmit,
                                child: Container(
                                  width: 36, height: 36,
                                  decoration: BoxDecoration(
                                    gradient: AppColors.brandGradient,
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  child: Center(
                                    child: PhosphorIcon(PhosphorIconsBold.arrowUp, color: Colors.white, size: 16),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),

                    const SizedBox(height: 14),

                    // Intent chips
                    SizedBox(
                      height: 38,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        itemCount:       chips.length,
                        separatorBuilder: (_, i) => const SizedBox(width: 8),
                        itemBuilder: (_, i) {
                          final active = activeChip == i;
                          return GestureDetector(
                            onTap: () => onChip(i),
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 180),
                              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                              decoration: BoxDecoration(
                                gradient: active ? AppColors.brandGradient : null,
                                color:    active ? null : AppColors.surfaceLow,
                                borderRadius: BorderRadius.circular(99),
                                boxShadow: active
                                    ? [BoxShadow(
                                        color:      AppColors.orange.withValues(alpha: 0.35),
                                        blurRadius: 12,
                                        offset:     const Offset(0, 4),
                                      )]
                                    : [],
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  PhosphorIcon(chips[i].icon,
                                    color: active ? Colors.white : AppColors.dark,
                                    size:  14,
                                  ),
                                  const SizedBox(width: 6),
                                  Text(chips[i].label,
                                    style: AppText.chip.copyWith(
                                      color: active ? Colors.white : const Color(0xFF584237),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
                    ),

                    const SizedBox(height: 6),
                  ],
                ),
              ),

              // Nav bar
              _NavBar(activeIndex: navIndex, onTap: onNav),
            ],
          ),
        ),
      ),
    );
  }
}

// ──────────────────────────────────────────────────────────
// NAV BAR
// ──────────────────────────────────────────────────────────
class _NavBar extends StatelessWidget {
  final int           activeIndex;
  final ValueChanged<int> onTap;

  const _NavBar({required this.activeIndex, required this.onTap});

  static const _items = [
    _NavItem(PhosphorIconsFill.mapTrifold,   PhosphorIconsRegular.mapTrifold,   'Explore'),
    _NavItem(PhosphorIconsFill.receipt,     PhosphorIconsRegular.receipt,      'Requests'),
    _NavItem(PhosphorIconsFill.chatCircle,  PhosphorIconsRegular.chatCircle,   'Inbox'),
    _NavItem(PhosphorIconsFill.user,        PhosphorIconsRegular.user,         'Profile'),
  ];

  @override
  Widget build(BuildContext context) {
    final safePad = MediaQuery.of(context).padding.bottom;
    return Container(
      padding: EdgeInsets.fromLTRB(16, 12, 16, 12 + safePad),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: Colors.black.withValues(alpha: 0.05))),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceAround,
        children: List.generate(_items.length, (i) {
          final active = activeIndex == i;
          return GestureDetector(
            onTap: () => onTap(i),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
              decoration: BoxDecoration(
                color:        active ? AppColors.orange.withValues(alpha: 0.1) : Colors.transparent,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  PhosphorIcon(
                    active ? _items[i].filled : _items[i].outline,
                    color: active ? AppColors.orange : AppColors.muted,
                    size:  22,
                  ),
                  const SizedBox(height: 3),
                  Text(
                    _items[i].label,
                    style: AppText.nav.copyWith(
                      color: active ? AppColors.orange : AppColors.muted,
                    ),
                  ),
                ],
              ),
            ),
          );
        }),
      ),
    );
  }
}

// ──────────────────────────────────────────────────────────
// SHARED WIDGETS
// ──────────────────────────────────────────────────────────
class _GlassButton extends StatelessWidget {
  final Widget child;
  final VoidCallback? onTap;
  final EdgeInsets padding;

  const _GlassButton({
    required this.child,
    this.onTap,
    this.padding = const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(99),
        child: BackdropFilter(
          filter: ui.ImageFilter.blur(sigmaX: 20, sigmaY: 20),
          child: Container(
            padding: padding,
            decoration: BoxDecoration(
              color:        Colors.white.withValues(alpha: 0.78),
              borderRadius: BorderRadius.circular(99),
              boxShadow:    const [
                BoxShadow(color: Color(0x14000000), blurRadius: 8, offset: Offset(0, 2)),
              ],
            ),
            child: child,
          ),
        ),
      ),
    );
  }
}

class _PulseDot extends StatefulWidget {
  const _PulseDot();
  @override
  State<_PulseDot> createState() => _PulseDotState();
}

class _PulseDotState extends State<_PulseDot> with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  late final Animation<double>   _scale;
  late final Animation<double>   _opacity;

  @override
  void initState() {
    super.initState();
    _ctrl    = AnimationController(vsync: this, duration: const Duration(seconds: 2))..repeat();
    _scale   = Tween(begin: 1.0, end: 2.8).animate(CurvedAnimation(parent: _ctrl, curve: Curves.easeOut));
    _opacity = Tween(begin: 0.6, end: 0.0).animate(CurvedAnimation(parent: _ctrl, curve: Curves.easeOut));
  }

  @override
  void dispose() { _ctrl.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 14, height: 14,
      child: Stack(
        alignment: Alignment.center,
        children: [
          AnimatedBuilder(
            animation: _ctrl,
            builder: (_, child) => Transform.scale(
              scale: _scale.value,
              child: Container(
                width: 8, height: 8,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: AppColors.success.withValues(alpha: _opacity.value),
                ),
              ),
            ),
          ),
          Container(
            width: 8, height: 8,
            decoration: const BoxDecoration(shape: BoxShape.circle, color: AppColors.success),
          ),
        ],
      ),
    );
  }
}

// ──────────────────────────────────────────────────────────
// PROVIDER BOTTOM SHEET
// ──────────────────────────────────────────────────────────
class _ProviderSheet extends StatelessWidget {
  final bool              isOnline;
  final bool              toggling;
  final double            todayEarnings;
  final int               navIndex;
  final VoidCallback      onToggle;
  final ValueChanged<int> onNav;

  const _ProviderSheet({
    required this.isOnline,
    required this.toggling,
    required this.todayEarnings,
    required this.navIndex,
    required this.onToggle,
    required this.onNav,
  });

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: const BorderRadius.vertical(top: Radius.circular(40)),
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(sigmaX: 24, sigmaY: 24),
        child: Container(
          color: Colors.white.withValues(alpha: 0.88),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 40, height: 4,
                margin: const EdgeInsets.only(top: 12, bottom: 20),
                decoration: BoxDecoration(
                  color: AppColors.surfaceHigh,
                  borderRadius: BorderRadius.circular(99),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(isOnline ? "You're online" : "You're offline",
                                style: AppText.title.copyWith(fontSize: 20)),
                              Text(isOnline ? 'Ready to receive jobs' : 'Go online to start earning',
                                style: AppText.bodySm),
                            ],
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                          decoration: BoxDecoration(
                            color: AppColors.surfaceLow,
                            borderRadius: BorderRadius.circular(99),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              PhosphorIcon(PhosphorIconsBold.currencyDollar,
                                color: AppColors.orange, size: 14),
                              const SizedBox(width: 6),
                              Text('R${todayEarnings.toStringAsFixed(0)} today',
                                style: AppText.chip.copyWith(fontSize: 12, color: AppColors.dark)),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 20),
                    GestureDetector(
                      onTap: toggling ? null : onToggle,
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 300),
                        padding: const EdgeInsets.symmetric(vertical: 18),
                        decoration: BoxDecoration(
                          gradient: isOnline ? null : AppColors.brandGradient,
                          color:    isOnline ? AppColors.surfaceLow : null,
                          borderRadius: BorderRadius.circular(20),
                          boxShadow: isOnline ? [] : [
                            BoxShadow(
                              color:      AppColors.orange.withValues(alpha: 0.35),
                              blurRadius: 16, offset: const Offset(0, 6),
                            ),
                          ],
                        ),
                        child: Center(
                          child: toggling
                            ? SizedBox(
                                width: 22, height: 22,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2.5,
                                  color: isOnline ? AppColors.orange : Colors.white,
                                ),
                              )
                            : Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  PhosphorIcon(
                                    isOnline ? PhosphorIconsBold.pause : PhosphorIconsBold.lightning,
                                    color: isOnline ? AppColors.muted : Colors.white,
                                    size: 18,
                                  ),
                                  const SizedBox(width: 10),
                                  Text(
                                    isOnline ? 'Go offline' : 'Go online',
                                    style: TextStyle(
                                      fontFamily: AppText.display,
                                      fontWeight: FontWeight.w800,
                                      fontSize:   16,
                                      color: isOnline ? AppColors.muted : Colors.white,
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
              _NavBar(activeIndex: navIndex, onTap: onNav),
            ],
          ),
        ),
      ),
    );
  }
}

// ──────────────────────────────────────────────────────────
// DATA CLASSES
// ──────────────────────────────────────────────────────────
class _Chip {
  final String          label;
  final PhosphorIconData icon;
  final String          intent;
  const _Chip(this.label, this.icon, this.intent);
}

class _NavItem {
  final PhosphorIconData filled;
  final PhosphorIconData outline;
  final String           label;
  const _NavItem(this.filled, this.outline, this.label);
}
