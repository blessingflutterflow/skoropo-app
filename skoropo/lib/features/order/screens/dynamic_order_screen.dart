import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'dart:async';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:geolocator/geolocator.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_text.dart';
import '../../../core/models/service_model.dart';
import '../../../core/repositories/service_repository.dart';
import '../../../core/utils/geohash.dart';
import '../../laundry/screens/searching_screen.dart'; // Reusing this for now

class DynamicOrderScreen extends StatefulWidget {
  final String serviceId;
  const DynamicOrderScreen({super.key, required this.serviceId});

  @override
  State<DynamicOrderScreen> createState() => _DynamicOrderScreenState();
}

class _DynamicOrderScreenState extends State<DynamicOrderScreen> {
  ServiceModel? _service;
  bool _loading = true;

  final Map<String, dynamic> _selections = {};
  final _pageCtrl = PageController();
  int _stepIndex = 0;
  
  StreamSubscription<ServiceModel?>? _serviceSub;

  @override
  void initState() {
    super.initState();
    _listenToService();
  }

  void _listenToService() {
    _serviceSub = ServiceRepository.getServiceStream(widget.serviceId).listen((svc) {
      if (!mounted) return;
      setState(() {
        final wasNull = _service == null;
        _service = svc;
        _loading = false;
        
        // Initialize structures only the first time
        if (wasNull && svc != null) {
          for (final step in svc.steps) {
            if (step.type == 'multi_select') {
              _selections[step.id] = <String>[];
            } else if (step.type == 'toggle') {
              _selections[step.id] = false;
            } else if (step.type == 'schedule') {
               _selections[step.id] = 'today';
            }
          }
        }
      });
    });
  }

  @override
  void dispose() {
    _serviceSub?.cancel();
    _pageCtrl.dispose();
    super.dispose();
  }

  // ── Pricing ───────────────────────────────────────────────
  double get _serviceTotal {
    if (_service == null) return 0;
    double t = 0;
    for (final step in _service!.steps) {
      if (step.type == 'single_select') {
        final val = _selections[step.id] as String?;
        if (val != null) {
          final opt = step.options.cast<ServiceOption?>().firstWhere((o) => o?.id == val, orElse: () => null);
          if (opt != null) t += opt.price;
        }
      } else if (step.type == 'multi_select') {
        final vals = (_selections[step.id] as List?)?.cast<String>() ?? [];
        for (final val in vals) {
          final opt = step.options.cast<ServiceOption?>().firstWhere((o) => o?.id == val, orElse: () => null);
          if (opt != null) t += opt.price;
        }
      } else if (step.type == 'toggle') {
        final isOn = _selections[step.id] as bool? ?? false;
        if (isOn && step.price != null) {
          t += step.price!;
        }
      }
    }
    return t;
  }

  double get _iskropoFee => _serviceTotal * (_service?.commissionRate ?? 0.20);
  double get _callOut => _service?.callOutFee ?? 0.0;
  double get _providerEarns => _serviceTotal - _iskropoFee + _callOut;
  double get _customerPays  => _serviceTotal + _callOut;

  // ── Navigation ────────────────────────────────────────────
  List<ServiceStep> get _visibleSteps {
    if (_service == null) return [];
    return _service!.steps.where((step) {
      if (step.appliesTo == null || step.appliesTo!.isEmpty) return true;
      // Check if appliesTo condition is met by checking single_select dependencies
      // Realistically we'd need a more robust dependency system, but for now check if any selection matches appliesTo
      bool match = false;
      for (final val in _selections.values) {
        if (val is String && step.appliesTo!.contains(val)) match = true;
      }
      return match;
    }).toList();
  }

  bool get _canNext {
    final steps = _visibleSteps;
    if (_stepIndex >= steps.length) return false;
    final step = steps[_stepIndex];
    if (!step.required) return true;

    if (step.type == 'single_select') {
      return _selections[step.id] != null;
    }
    if (step.type == 'schedule') {
        return _selections[step.id] != null;
    }
    return true; // multi_select and toggle are generally valid
  }

  void _nextStep() {
    final totalSteps = _visibleSteps.length;
    if (_stepIndex < totalSteps - 1) {
      setState(() => _stepIndex++);
      _pageCtrl.animateToPage(_stepIndex,
          duration: const Duration(milliseconds: 350),
          curve: Curves.easeOutCubic);
    }
  }

  void _prevStep() {
    if (_stepIndex > 0) {
      setState(() => _stepIndex--);
      _pageCtrl.animateToPage(_stepIndex,
          duration: const Duration(milliseconds: 350),
          curve: Curves.easeOutCubic);
    }
  }

  Future<void> _confirm() async {
    if (_service == null) return;
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;

    double? customerLat;
    double? customerLng;
    String? customerGeohash;
    try {
      final pos = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(accuracy: LocationAccuracy.high),
      );
      customerLat = pos.latitude;
      customerLng = pos.longitude;
      customerGeohash = Geohash.encode(customerLat, customerLng, precision: 6);
    } catch (_) {}

    final data = {
      'customerId':    user.uid,
      'service':       _service!.slug,
      'selections':    _selections,
      'status':        'pending',
      'providerId':    null,
      'customerLat':   customerLat,
      'customerLng':   customerLng,
      'customerGeohash': customerGeohash,
      'createdAt':     FieldValue.serverTimestamp(),
      'pricing': {
        'serviceTotal':  _serviceTotal,
        'callOut':       _callOut,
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
        builder: (_) => SearchingScreen(
          bookingData: data,
          bookingId:   docRef.id,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Scaffold(
        backgroundColor: AppColors.surfaceBase,
        body: Center(child: CircularProgressIndicator()),
      );
    }

    if (_service == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Error')),
        body: const Center(child: Text('Service not found.')),
      );
    }

    final steps = _visibleSteps;
    final isLastStep = _stepIndex == steps.length - 1;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: const SystemUiOverlayStyle(
        statusBarColor:          Colors.transparent,
        statusBarIconBrightness: Brightness.dark,
      ),
      child: Scaffold(
        backgroundColor: AppColors.surfaceBase,
        body: Column(
          children: [
            SafeArea(
              bottom: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 20, 0),
                child: Row(
                  children: [
                     GestureDetector(
                      onTap: _stepIndex > 0 ? _prevStep : () => Navigator.of(context).pop(),
                      child: Container(
                        width: 44, height: 44,
                        decoration: const BoxDecoration(
                          color: AppColors.surfaceLow, shape: BoxShape.circle),
                        child: const Center(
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
                          Text(_service!.name, style: AppText.bodySm),
                          if (steps.isNotEmpty)
                            Text(steps[_stepIndex].title, style: AppText.title.copyWith(fontSize: 18)),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),

             // Indicators
             if (steps.isNotEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
                child: Row(
                  children: List.generate(steps.length, (i) {
                    final done   = i < _stepIndex;
                    final active = i == _stepIndex;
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
                          if (i < steps.length - 1) const SizedBox(width: 6),
                        ],
                      ),
                    );
                  }),
                ),
              ),

             if (steps.isNotEmpty)
              Expanded(
                child: PageView.builder(
                  controller: _pageCtrl,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: steps.length,
                  itemBuilder: (context, i) {
                    return _buildStep(steps[i]);
                  },
                ),
              ),

             // Bottom CTA
             Container(
              padding: EdgeInsets.fromLTRB(20, 14, 20,
                  MediaQuery.of(context).padding.bottom + 14),
              decoration: const BoxDecoration(
                color: Colors.white,
                border: Border(top: BorderSide(color: Color(0xFFEDE8E3))),
              ),
              child: Row(
                children: [
                  if (isLastStep) ...[
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text('Total', style: AppText.bodySm),
                        Text('R${_customerPays.toStringAsFixed(0)}',
                          style: AppText.price.copyWith(fontSize: 22)),
                      ],
                    ),
                    const SizedBox(width: 16),
                  ],
                  Expanded(
                    child: ElevatedButton(
                      onPressed: _canNext ? (isLastStep ? _confirm : _nextStep) : null,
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
                        isLastStep ? 'Find a provider' : 'Next',
                        style: TextStyle(
                          fontFamily:  AppText.display,
                          fontWeight:  FontWeight.w800,
                          fontSize:    16,
                          color:       _canNext ? Colors.white : AppColors.muted,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStep(ServiceStep step) {
     if (step.type == 'single_select') {
        return ListView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
          children: step.options.map((opt) {
            final active = _selections[step.id] == opt.id;
            return GestureDetector(
              onTap: () {
                setState(() => _selections[step.id] = opt.id);
              },
              child: _OptionCard(opt: opt, active: active),
            );
          }).toList(),
        );
     } else if (step.type == 'multi_select') {
        final selectedList = (_selections[step.id] as List?)?.cast<String>() ?? [];
        return ListView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
          children: step.options.map((opt) {
            final active = selectedList.contains(opt.id);
            return GestureDetector(
              onTap: () {
                setState(() {
                  if (active) {
                    selectedList.remove(opt.id);
                  } else {
                    selectedList.add(opt.id);
                  }
                  _selections[step.id] = selectedList;
                });
              },
              child: _OptionCard(opt: opt, active: active, isMulti: true),
            );
          }).toList(),
        );
     } else if (step.type == 'schedule') {
         final s = _selections[step.id] as String? ?? 'today';
         return ListView(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
            children: [
               ...step.options.map((opt) {
                 final active = s == opt.id;
                  return GestureDetector(
                    onTap: () => setState(() => _selections[step.id] = opt.id),
                    child: _OptionCard(opt: opt, active: active),
                  );
               }),
               if (_stepIndex == _visibleSteps.length - 1) ...[
                 const SizedBox(height: 20),
                 Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: AppColors.surfaceLow,
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Column(
                      children: [
                        _SummaryRow('Service', 'R${_serviceTotal.toStringAsFixed(0)}'),
                        _SummaryRow('Call-out fee', 'R${_callOut.toStringAsFixed(0)}'),
                         const Divider(height: 16),
                        _SummaryRow('Total', 'R${_customerPays.toStringAsFixed(0)}', bold: true),
                      ],
                    ),
                  ),
               ]
            ],
         );
     } else if (step.type == 'toggle') {
          final isOn = _selections[step.id] as bool? ?? false;
          return ListView(
             padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
             children: [
                GestureDetector(
                  onTap: () => setState(() => _selections[step.id] = !isOn),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    margin: const EdgeInsets.only(bottom: 12),
                    padding: const EdgeInsets.all(18),
                    decoration: BoxDecoration(
                      gradient: isOn ? AppColors.brandGradient : null,
                      color:    isOn ? null : Colors.white,
                      borderRadius: BorderRadius.circular(20),
                      border: isOn ? null : Border.all(color: AppColors.surfaceMid),
                    ),
                    child: Row(
                      children: [
                        PhosphorIcon(isOn ? PhosphorIconsBold.checkCircle : PhosphorIconsBold.circle,
                          color: isOn ? Colors.white : AppColors.muted, size: 24),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Text('Yes, add this',
                            style: AppText.chip.copyWith(
                              fontSize: 15,
                              color: isOn ? Colors.white : AppColors.dark,
                            )),
                        ),
                        if (step.price != null && step.price! > 0)
                          Text('+R${step.price!.toStringAsFixed(0)}',
                            style: AppText.price.copyWith(
                              fontSize: 18,
                              color: isOn ? Colors.white : AppColors.orange,
                            )),
                      ],
                    ),
                  ),
                ),
             ],
          );
     }

     return const SizedBox.shrink();
  }
}

class _OptionCard extends StatelessWidget {
  final ServiceOption opt;
  final bool active;
  final bool isMulti;

  const _OptionCard({required this.opt, required this.active, this.isMulti = false});

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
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
          if (isMulti)
             Container(
                margin: const EdgeInsets.only(right: 14),
                child: PhosphorIcon(active ? PhosphorIconsBold.checkSquare : PhosphorIconsBold.square,
                  color: active ? Colors.white : AppColors.muted, size: 24),
             ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(opt.label,
                  style: AppText.chip.copyWith(
                    fontSize: 15,
                    color: active ? Colors.white : AppColors.dark,
                  )),
                if (opt.description != null && opt.description!.isNotEmpty)
                  Text(opt.description!,
                    style: AppText.bodySm.copyWith(
                      color: active
                          ? Colors.white.withValues(alpha: 0.8)
                          : AppColors.muted,
                    )),
              ],
            ),
          ),
          if (opt.price > 0)
            Text(isMulti ? '+R${opt.price.toStringAsFixed(0)}' : 'R${opt.price.toStringAsFixed(0)}',
              style: AppText.price.copyWith(
                fontSize: 18,
                color: active ? Colors.white : AppColors.orange,
              )),
        ],
      ),
    );
  }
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
