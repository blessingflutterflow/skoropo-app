import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_text.dart';
import '../../tracking/screens/tracking_screen.dart';
import '../../provider/screens/incoming_job_screen.dart';

class OrdersScreen extends StatelessWidget {
  final String role;
  const OrdersScreen({super.key, required this.role});

  @override
  Widget build(BuildContext context) {
    return Container(
      color: AppColors.surfaceBase,
      child: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 10),
              child: Text(
                role == 'customer' ? 'My Requests' : 'My Jobs',
                style: AppText.title.copyWith(fontSize: 28),
              ),
            ),
            Expanded(child: _OrdersList(role: role)),
          ],
        ),
      ),
    );
  }
}

class _OrdersList extends StatelessWidget {
  final String role;
  const _OrdersList({required this.role});

  @override
  Widget build(BuildContext context) {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return const SizedBox.shrink();

    final query = FirebaseFirestore.instance
        .collection('bookings')
        .where(role == 'customer' ? 'customerId' : 'providerId', isEqualTo: uid)
        .orderBy('createdAt', descending: true);

    return StreamBuilder<QuerySnapshot>(
      stream: query.snapshots(),
      builder: (context, snap) {
        if (snap.connectionState == ConnectionState.waiting) {
          return const Center(
            child: CircularProgressIndicator(color: AppColors.orange),
          );
        }

        if (snap.hasError) {
          return Center(
            child: Text('Error loading orders', style: AppText.bodySm),
          );
        }

        final docs = snap.data?.docs ?? [];
        if (docs.isEmpty) {
          return Center(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                PhosphorIcon(
                  PhosphorIconsBold.archive,
                  color: AppColors.muted,
                  size: 48,
                ),
                const SizedBox(height: 16),
                Text(
                  'No history yet.',
                  style: AppText.bodyMd.copyWith(color: AppColors.muted),
                ),
              ],
            ),
          );
        }

        return ListView.separated(
          padding: const EdgeInsets.all(20),
          itemCount: docs.length,
          separatorBuilder: (_, _) => const SizedBox(height: 16),
          itemBuilder: (context, i) {
            final data = docs[i].data() as Map<String, dynamic>;
            final status = data['status'] as String? ?? 'pending';
            final service = data['service'] as String? ?? 'Service';
            final pricing = data['pricing'] as Map<String, dynamic>? ?? {};

            final total = (pricing['total'] as num?)?.toDouble() ?? 0.0;
            final earn = (pricing['providerEarns'] as num?)?.toDouble() ?? 0.0;
            final val = role == 'customer' ? total : earn;

            // Simple status color block
            Color statCol;
            if (status == 'pending') {
              statCol = AppColors.orange;
            } else if (status == 'accepted' ||
                status == 'on_the_way' ||
                status == 'washing' ||
                status == 'picked_up') {
              statCol = AppColors.success;
            } else if (status == 'delivered') {
              statCol = AppColors.dark;
            } else {
              statCol = AppColors.error;
            }

            final loc = data['location'] as Map<String, dynamic>?;
            final lat = (loc?['lat'] as num?)?.toDouble() ?? -25.746;
            final lng = (loc?['lng'] as num?)?.toDouble() ?? 28.188;

            return GestureDetector(
              onTap: () {
                if (status == 'delivered' || status == 'cancelled') return;

                if (role == 'customer') {
                  Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => TrackingScreen(
                        bookingId: docs[i].id,
                        providerName: 'Finding provider...',
                        providerRating: 5.0,
                        etaMinutes: 12,
                        userLat: lat,
                        userLng: lng,
                        providerLat: lat + 0.005,
                        providerLng: lng + 0.005,
                        providerId: data['providerId'] as String? ?? '',
                      ),
                    ),
                  );
                } else {
                  Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => IncomingJobScreen(
                        bookingId: docs[i].id,
                        bookingData: data,
                      ),
                    ),
                  );
                }
              },
              child: Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(16),
                  boxShadow: const [
                    BoxShadow(
                      color: Color(0x0A000000),
                      blurRadius: 10,
                      offset: Offset(0, 4),
                    ),
                  ],
                ),
                child: Row(
                  children: [
                    Container(
                      width: 48,
                      height: 48,
                      decoration: BoxDecoration(
                        color: AppColors.surfaceLow,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Center(
                        child: PhosphorIcon(
                          PhosphorIconsBold.receipt,
                          color: statCol,
                        ),
                      ),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            service.toUpperCase(),
                            style: AppText.chip.copyWith(
                              fontSize: 12,
                              color: AppColors.muted,
                            ),
                          ),
                          Text(
                            status.replaceAll('_', ' ').toUpperCase(),
                            style: AppText.title.copyWith(
                              fontSize: 16,
                              color: statCol,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Text(
                      'R${val.toStringAsFixed(0)}',
                      style: AppText.price.copyWith(fontSize: 18),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }
}
