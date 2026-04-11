const { onDocumentCreated } = require('firebase-functions/v2/firestore');
const { initializeApp }     = require('firebase-admin/app');
const { getFirestore, FieldValue } = require('firebase-admin/firestore');
const { getMessaging }      = require('firebase-admin/messaging');

initializeApp();

const db  = getFirestore();
const fcm = getMessaging();

// ── Haversine distance in km ──────────────────────────────
function distanceKm(lat1, lng1, lat2, lng2) {
  const R   = 6371;
  const dLat = (lat2 - lat1) * Math.PI / 180;
  const dLng = (lng2 - lng1) * Math.PI / 180;
  const a   = Math.sin(dLat / 2) ** 2
            + Math.cos(lat1 * Math.PI / 180)
            * Math.cos(lat2 * Math.PI / 180)
            * Math.sin(dLng / 2) ** 2;
  return R * 2 * Math.atan2(Math.sqrt(a), Math.sqrt(1 - a));
}

// ── Main trigger ──────────────────────────────────────────
exports.onNewBooking = onDocumentCreated('bookings/{bookingId}', async (event) => {
  const bookingId = event.params.bookingId;
  const booking   = event.data.data();

  // Only process pending bookings
  if (booking.status !== 'pending') return;

  const customerLat = booking.customerLat;
  const customerLng = booking.customerLng;

  // 1. Get all online providers from provider_locations
  const locSnap = await db.collection('provider_locations').get();
  if (locSnap.empty) {
    // No providers online — update booking so customer knows
    await db.collection('bookings').doc(bookingId).update({
      'broadcastStatus': 'no_providers_online',
    });
    return;
  }

  // 2. Filter to providers within 7km (skip if customer location unknown)
  const nearbyProviderIds = [];
  for (const doc of locSnap.docs) {
    const loc = doc.data();
    if (customerLat && customerLng && loc.lat && loc.lng) {
      const dist = distanceKm(customerLat, customerLng, loc.lat, loc.lng);
      if (dist <= 7) nearbyProviderIds.push(doc.id);
    } else {
      // No coords — include all online providers
      nearbyProviderIds.push(doc.id);
    }
  }

  if (nearbyProviderIds.length === 0) {
    await db.collection('bookings').doc(bookingId).update({
      'broadcastStatus': 'no_providers_nearby',
    });
    return;
  }

  // 3. Get FCM tokens — only providers who offer this service
  const service = booking.service ?? 'laundry'; // 'laundry' | 'barber' | 'cleaning'
  const tokens  = [];
  for (const uid of nearbyProviderIds) {
    const userDoc      = await db.collection('users').doc(uid).get();
    const userData     = userDoc.data() ?? {};
    const token        = userData.fcmToken;
    const services     = userData.services ?? [];
    if (token && services.includes(service)) {
      tokens.push({ uid, token });
    }
  }

  if (tokens.length === 0) {
    await db.collection('bookings').doc(bookingId).update({
      'broadcastStatus':   'no_providers_for_service',
      'notifiedProviders': [],
    });
    return;
  }

  // 4. Build notification content based on service type
  const pricing       = booking.pricing ?? {};
  const providerEarns = pricing.providerEarns ?? 0;

  const serviceLabels = { laundry: 'Laundry', barber: 'Barber', cleaning: 'Cleaning' };
  const serviceLabel  = serviceLabels[service] ?? service;

  // Service-specific detail line
  let detail = '';
  if (service === 'laundry') {
    const bagSize = booking.bagSize ?? 'medium';
    detail = `${bagSize[0].toUpperCase()}${bagSize.slice(1)} bag`;
  } else if (service === 'barber') {
    const cut = booking.cutType ?? 'haircut';
    detail = cut.replace('_', ' ').replace(/\b\w/g, c => c.toUpperCase());
  } else if (service === 'cleaning') {
    detail = 'Home cleaning';
  }

  const bagSize = booking.bagSize ?? 'medium'; // kept for data payload compatibility
  const title = `New ${serviceLabel} job nearby!`;
  const body  = `${detail} — earn R${Math.round(providerEarns)}`;

  const sendResults = await Promise.allSettled(
    tokens.map(({ token }) =>
      fcm.send({
        token,
        // notification block — system shows this when app is background/killed
        notification: {
          title,
          body,
        },
        // data block — always delivered, used by tap handler to open IncomingJobScreen
        data: {
          type:          'new_job',
          bookingId,
          bagSize,
          providerEarns: String(providerEarns),
          schedule:      booking.schedule ?? 'today',
        },
        android: {
          priority: 'high',
          notification: {
            channelId:    'skoropo_jobs',
            title,
            body,
            defaultSound: true,
            defaultVibrateTimings: true,
            notificationPriority: 'PRIORITY_MAX',
          },
        },
      })
    )
  );

  // 5. Count successful sends
  const notifiedUids = tokens
    .filter((_, i) => sendResults[i].status === 'fulfilled')
    .map(({ uid }) => uid);

  // 6. Update booking — customer sees broadcast status
  await db.collection('bookings').doc(bookingId).update({
    'broadcastStatus':   notifiedUids.length > 0 ? 'notified' : 'failed',
    'notifiedProviders': notifiedUids,
    'notifiedCount':     notifiedUids.length,
    'broadcastAt':       FieldValue.serverTimestamp(),
  });
});
