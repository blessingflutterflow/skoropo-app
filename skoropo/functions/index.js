const { onDocumentCreated, onDocumentUpdated } = require('firebase-functions/v2/firestore');
const { onCall, onRequest, HttpsError }        = require('firebase-functions/v2/https');
const { onSchedule }        = require('firebase-functions/v2/scheduler');
const { initializeApp }     = require('firebase-admin/app');
const { getFirestore, FieldValue } = require('firebase-admin/firestore');
const { getMessaging }      = require('firebase-admin/messaging');
const { StreamChat }        = require('stream-chat');
const crypto                = require('crypto');
const https                 = require('https');

// ── Stream Chat credentials ───────────────────────────────
const STREAM_API_KEY    = process.env.STREAM_API_KEY    || 'fxxzgsks9hww';
const STREAM_API_SECRET = process.env.STREAM_API_SECRET || '3t5ncqzqsukjw7f4tt28ptaxnyk5ypde69utx6bczwtsukq43pzqhve7fd8qqgc2';

// ── Paystack credentials (replace with live keys when ready) ─
const PAYSTACK_SECRET   = process.env.PAYSTACK_SECRET   || 'sk_test_ac57667d585cbbb86538159d369c442f1250614e';
const PAYSTACK_BASE     = 'api.paystack.co';

initializeApp();

const db  = getFirestore();
const fcm = getMessaging();

// ── Paystack API helper ───────────────────────────────────
// Wraps Node https into a simple promise-based JSON caller.
function paystackRequest(method, path, body = null) {
  return new Promise((resolve, reject) => {
    const data    = body ? JSON.stringify(body) : null;
    const options = {
      hostname: PAYSTACK_BASE,
      port:     443,
      path,
      method,
      headers: {
        'Authorization': `Bearer ${PAYSTACK_SECRET}`,
        'Content-Type':  'application/json',
        ...(data ? { 'Content-Length': Buffer.byteLength(data) } : {}),
      },
    };
    const req = https.request(options, (res) => {
      let raw = '';
      res.on('data', chunk => raw += chunk);
      res.on('end', () => {
        try {
          const parsed = JSON.parse(raw);
          if (!parsed.status) {
            reject(new Error(parsed.message || 'Paystack error'));
          } else {
            resolve(parsed.data);
          }
        } catch (e) {
          reject(new Error('Invalid Paystack response'));
        }
      });
    });
    req.on('error', reject);
    if (data) req.write(data);
    req.end();
  });
}

// ── Haversine distance in km ──────────────────────────────
function distanceKm(lat1, lng1, lat2, lng2) {
  const R    = 6371;
  const dLat = (lat2 - lat1) * Math.PI / 180;
  const dLng = (lng2 - lng1) * Math.PI / 180;
  const a    = Math.sin(dLat / 2) ** 2
             + Math.cos(lat1 * Math.PI / 180)
             * Math.cos(lat2 * Math.PI / 180)
             * Math.sin(dLng / 2) ** 2;
  return R * 2 * Math.atan2(Math.sqrt(a), Math.sqrt(1 - a));
}

// ── Build a readable detail line from booking.selections ─
// DynamicOrderScreen saves: { bag_size: 'small', cut_type: 'full_cut', ... }
function buildDetail(service, selections = {}) {
  const raw =
    selections['bag_size']    ||
    selections['cut_type']    ||
    selections['service_type']||
    null;
  if (!raw) return service.replace(/_/g, ' ').replace(/\b\w/g, c => c.toUpperCase());
  return raw.replace(/_/g, ' ').replace(/\b\w/g, c => c.toUpperCase());
}

// ── Send FCM to a single token, returns true on success ──
async function sendFcm(token, title, body, data = {}) {
  try {
    await fcm.send({
      token,
      notification: { title, body },
      data: Object.fromEntries(
        Object.entries(data).map(([k, v]) => [k, String(v)])
      ),
      android: {
        priority: 'high',
        notification: {
          channelId:              'skoropo_jobs',
          defaultSound:           true,
          defaultVibrateTimings:  true,
          notificationPriority:   'PRIORITY_MAX',
        },
      },
      apns: {
        payload: { aps: { sound: 'default', badge: 1 } },
      },
    });
    return true;
  } catch (err) {
    console.warn('FCM send failed:', err.message);
    return false;
  }
}

// ── Core dispatch logic ───────────────────────────────────
// Finds the nearest available provider within 7 km who offers the
// requested service and has NOT declined this booking.
// Sets assignedProviderId on the booking and sends FCM to that one provider.
// Returns the assigned uid, or null if nobody is available.
async function dispatchToNextProvider(bookingId, booking, excludeUids = []) {
  const { customerLat, customerLng, service, pricing, selections, customerId } = booking;

  const tag = `[dispatch][${bookingId}]`;
  console.log(`${tag} ── starting dispatch ──`);
  console.log(`${tag} service=${service}  customer=(${customerLat}, ${customerLng})`);
  console.log(`${tag} excludedUids=${JSON.stringify(excludeUids)}`);

  // 1. Read all online provider locations
  const locSnap = await db.collection('provider_locations').get();
  console.log(`${tag} ${locSnap.size} provider_locations docs found`);

  if (locSnap.empty) {
    console.log(`${tag} RESULT: no_providers_online`);
    await db.collection('bookings').doc(bookingId).update({
      broadcastStatus: 'no_providers_online',
      dispatchedAt:    FieldValue.serverTimestamp(),
    });
    await notifyCustomer(customerId, 'No providers online',
      'There are no providers online right now. Try again shortly.');
    return null;
  }

  // 2. Filter candidates: within 7 km, not on an active job, not excluded
  const candidates = [];
  for (const doc of locSnap.docs) {
    const uid = doc.id;
    const loc = doc.data();

    // Previously excluded (declined)
    if (excludeUids.includes(uid)) {
      console.log(`${tag}   ${uid.slice(0, 8)}…  SKIP  (previously declined)`);
      continue;
    }

    // Provider is currently on a job
    if (loc.bookingId) {
      console.log(`${tag}   ${uid.slice(0, 8)}…  SKIP  (on active job: ${loc.bookingId})`);
      continue;
    }

    // Distance check
    if (customerLat != null && customerLng != null && loc.lat != null && loc.lng != null) {
      const dist = distanceKm(customerLat, customerLng, loc.lat, loc.lng);
      const distRounded = Math.round(dist * 100) / 100;
      if (dist > 7) {
        console.log(`${tag}   ${uid.slice(0, 8)}…  SKIP  (${distRounded} km — outside 7 km radius)`);
        continue;
      }
      console.log(`${tag}   ${uid.slice(0, 8)}…  OK    (${distRounded} km — within radius)`);
      candidates.push({ uid, dist });
    } else {
      // Missing coordinates — include but deprioritise
      console.log(`${tag}   ${uid.slice(0, 8)}…  OK    (no coords — deprioritised)`);
      candidates.push({ uid, dist: 999 });
    }
  }

  console.log(`${tag} ${candidates.length} candidate(s) within 7 km`);

  if (candidates.length === 0) {
    console.log(`${tag} RESULT: no_providers_nearby`);
    await db.collection('bookings').doc(bookingId).update({
      broadcastStatus: 'no_providers_nearby',
      dispatchedAt:    FieldValue.serverTimestamp(),
    });
    await notifyCustomer(customerId, 'No providers nearby',
      'No providers are available within 7 km right now. Try again shortly.');
    return null;
  }

  // Sort nearest first
  candidates.sort((a, b) => a.dist - b.dist);
  console.log(`${tag} sorted nearest-first: ${candidates.map(c => `${c.uid.slice(0,8)}…(${c.dist.toFixed(2)}km)`).join(', ')}`);

  // 3. Fetch user docs in parallel for all candidates
  const userDocs = await Promise.all(
    candidates.map(c => db.collection('users').doc(c.uid).get())
  );

  // 4. Walk candidates in distance order — find first who offers the service
  const serviceLabel  = service.replace(/_/g, ' ').replace(/\b\w/g, c => c.toUpperCase());
  const providerEarns = pricing?.providerEarns ?? 0;
  const detail        = buildDetail(service, selections);

  for (let i = 0; i < candidates.length; i++) {
    const { uid, dist } = candidates[i];
    const userData      = userDocs[i].data() ?? {};
    const token         = userData.fcmToken;
    const services      = userData.services ?? [];
    const providerName  = userData.name      ?? 'Provider';
    const providerRating = userData.rating   ?? 4.8;

    if (!services.includes(service)) {
      console.log(`${tag}   ${uid.slice(0, 8)}…  SKIP  (does not offer '${service}', has: [${services.join(', ')}])`);
      continue;
    }

    console.log(`${tag}   ${uid.slice(0, 8)}…  ASSIGNING  (${dist.toFixed(2)} km, offers ${service})`);

    // 5. Assign this provider
    await db.collection('bookings').doc(bookingId).update({
      assignedProviderId:   uid,
      assignedProviderDist: Math.round(dist * 10) / 10,
      broadcastStatus:      'notified',
      notifiedCount:        FieldValue.increment(1),
      dispatchedAt:         FieldValue.serverTimestamp(),
    });

    // 6. Send FCM (if no token, assignment still holds — in-app listener will catch it)
    if (token) {
      console.log(`${tag}   sending FCM to ${uid.slice(0, 8)}…`);
      const sent = await sendFcm(
        token,
        `New ${serviceLabel} job nearby!`,
        `${detail} — earn R${Math.round(providerEarns)}`,
        {
          type:           'new_job',
          bookingId,
          service,
          providerEarns:  String(providerEarns),
          providerName,
          providerRating: String(providerRating),
        },
      );
      if (!sent) {
        console.warn(`${tag}   FCM failed for ${uid.slice(0, 8)}… — stale token cleared, trying next`);
        await db.collection('users').doc(uid).update({ fcmToken: null });
        await db.collection('bookings').doc(bookingId).update({ assignedProviderId: null });
        continue;
      }
      console.log(`${tag}   FCM delivered to ${uid.slice(0, 8)}…`);
    } else {
      console.log(`${tag}   no FCM token for ${uid.slice(0, 8)}… — relying on in-app listener`);
    }

    console.log(`${tag} ── ASSIGNED ${uid} at ${dist.toFixed(2)} km ──`);
    return uid;
  }

  // Nobody left who offers this service
  console.log(`${tag} RESULT: no_providers_for_service`);
  await db.collection('bookings').doc(bookingId).update({
    broadcastStatus: 'no_providers_for_service',
    dispatchedAt:    FieldValue.serverTimestamp(),
  });
  await notifyCustomer(customerId, 'No providers available',
    `No ${serviceLabel} providers are online near you right now.`);
  return null;
}

// ── Notify customer via FCM ───────────────────────────────
async function notifyCustomer(customerId, title, body) {
  if (!customerId) return;
  try {
    const userDoc  = await db.collection('users').doc(customerId).get();
    const token    = userDoc.data()?.fcmToken;
    if (!token) return;
    await sendFcm(token, title, body, { type: 'no_providers' });
  } catch (err) {
    console.warn('Customer notify failed:', err.message);
  }
}

// ── Trigger 1: New booking created ───────────────────────
exports.onNewBooking = onDocumentCreated('bookings/{bookingId}', async (event) => {
  const bookingId = event.params.bookingId;
  const booking   = event.data.data();

  if (booking.status !== 'pending') return;

  await dispatchToNextProvider(bookingId, booking, []);
});

// ── Trigger 2: Provider declined or timed out ─────────────
// Fires when assignedProviderId transitions from a uid to null
// while the booking is still pending — meaning the assigned provider
// declined or let the 90-second countdown expire.
exports.onBookingDeclined = onDocumentUpdated('bookings/{bookingId}', async (event) => {
  const before     = event.data.before.data();
  const after      = event.data.after.data();
  const bookingId  = event.params.bookingId;

  const wasAssigned   = !!before.assignedProviderId;
  const nowUnassigned = !after.assignedProviderId;
  const stillPending  = after.status === 'pending';

  if (!wasAssigned || !nowUnassigned || !stillPending) return;

  console.log(`[redispatch] Booking ${bookingId} — provider declined, finding next`);

  const declinedBy = after.declinedBy ?? [];
  await dispatchToNextProvider(bookingId, after, declinedBy);
});

// ── Stream Chat token generator ───────────────────────────
// Called from Flutter via FirebaseFunctions.instance.httpsCallable('generateStreamToken')
// Returns a signed JWT the Flutter client passes to StreamChatClient.connectUser().
exports.generateStreamToken = onCall(async (request) => {
  if (!request.auth) {
    throw new HttpsError('unauthenticated', 'Must be signed in.');
  }

  const uid  = request.auth.uid;
  const name = request.auth.token?.name ?? request.auth.token?.email ?? 'User';

  const serverClient = StreamChat.getInstance(STREAM_API_KEY, STREAM_API_SECRET);

  // Upsert user in Stream so they have a profile
  await serverClient.upsertUser({ id: uid, name });

  // Token valid for 24 hours
  const token = serverClient.createToken(uid, Math.floor(Date.now() / 1000) + 86400);

  console.log(`[stream] token issued for uid=${uid.slice(0, 8)}…`);
  return { token };
});

// ── createProviderSubaccount ──────────────────────────────
// Creates a Paystack subaccount + transfer recipient for a provider.
// Called once when provider submits their bank details.
exports.createProviderSubaccount = onCall(async (request) => {
  if (!request.auth) throw new HttpsError('unauthenticated', 'Must be signed in.');

  const uid = request.auth.uid;
  const { businessName, bankCode, accountNumber, description } = request.data;

  if (!businessName || !bankCode || !accountNumber) {
    throw new HttpsError('invalid-argument', 'businessName, bankCode and accountNumber are required.');
  }

  const tag = `[subaccount][${uid.slice(0, 8)}]`;

  // Guard: don't create duplicate subaccounts
  const userDoc = await db.collection('users').doc(uid).get();
  if (userDoc.data()?.subaccountCode) {
    console.log(`${tag} already has subaccount — skipping`);
    return {
      subaccountCode:        userDoc.data().subaccountCode,
      transferRecipientCode: userDoc.data().transferRecipientCode,
    };
  }

  // 1. Create Paystack subaccount (receives split payments)
  console.log(`${tag} creating subaccount for account ${accountNumber}`);
  let subaccount;
  try {
    subaccount = await paystackRequest('POST', '/subaccount', {
      business_name:     businessName,
      settlement_bank:   bankCode,
      account_number:    accountNumber,
      percentage_charge: 0,    // platform sets split per-transaction via transaction_charge
      description:       description || `Skoropo provider: ${businessName}`,
    });
  } catch (err) {
    console.error(`${tag} subaccount creation failed:`, err.message);
    throw new HttpsError('internal', `Bank account could not be verified: ${err.message}`);
  }

  // 2. Create transfer recipient (used for withdrawals)
  console.log(`${tag} creating transfer recipient`);
  let recipient;
  try {
    recipient = await paystackRequest('POST', '/transferrecipient', {
      type:           'nuban',
      name:           businessName,
      account_number: accountNumber,
      bank_code:      bankCode,
      currency:       'ZAR',
    });
  } catch (err) {
    console.error(`${tag} transfer recipient creation failed:`, err.message);
    throw new HttpsError('internal', `Could not set up payouts: ${err.message}`);
  }

  // 3. Save to Firestore
  await db.collection('users').doc(uid).update({
    subaccountCode:        subaccount.subaccount_code,
    transferRecipientCode: recipient.recipient_code,
    bankName:              subaccount.settlement_bank,
    accountNumber:         subaccount.account_number,
    accountName:           businessName,
    bankCode,
    bankSetupAt:           FieldValue.serverTimestamp(),
  });

  console.log(`${tag} done — subaccount=${subaccount.subaccount_code}`);
  return {
    subaccountCode:        subaccount.subaccount_code,
    transferRecipientCode: recipient.recipient_code,
  };
});

// ── initializePaystackTransaction ─────────────────────────
// Called by the customer's Flutter app right before payment.
// Creates a Paystack transaction with split payment:
//   - providerSubaccount receives (amount - platformFee - Paystack fee)
//   - platform keeps platformFee (transaction_charge)
// Returns { authorizationUrl, reference } so Flutter can open the WebView.
exports.initializePaystackTransaction = onCall(async (request) => {
  if (!request.auth) throw new HttpsError('unauthenticated', 'Must be signed in.');

  const uid = request.auth.uid;
  const { bookingId, customerId, customerEmail, amountKobo, platformFeeKobo } = request.data;

  if (!bookingId || !customerEmail || !amountKobo) {
    throw new HttpsError('invalid-argument', 'bookingId, customerEmail and amountKobo are required.');
  }

  const tag = `[initTx][${bookingId}]`;

  // Guard: don't create duplicate transactions for the same booking
  const bookingRef = db.collection('bookings').doc(bookingId);
  const bookingDoc = await bookingRef.get();
  if (!bookingDoc.exists) throw new HttpsError('not-found', 'Booking not found.');

  // Look up provider subaccount server-side (client cannot read provider's user doc)
  const providerId = bookingDoc.data().assignedProviderId || bookingDoc.data().providerId;
  if (!providerId) throw new HttpsError('failed-precondition', 'No provider assigned to this booking.');

  const providerUserDoc = await db.collection('users').doc(providerId).get();
  const providerSubaccountCode = providerUserDoc.data()?.subaccountCode;
  if (!providerSubaccountCode) {
    throw new HttpsError('failed-precondition', 'Provider has not set up their bank account yet. Please try again shortly.');
  }

  const existingRef = bookingDoc.data()?.paystackReference;
  if (existingRef) {
    console.log(`${tag} duplicate — returning existing reference`);
    return { reference: existingRef, authorizationUrl: null };
  }

  const reference = `sko_${bookingId}_${Date.now()}`;

  console.log(`${tag} initializing transaction — amount=${amountKobo} kobo, platformFee=${platformFeeKobo} kobo`);

  let txData;
  try {
    txData = await paystackRequest('POST', '/transaction/initialize', {
      email:              customerEmail,
      amount:             amountKobo,
      reference,
      subaccount:         providerSubaccountCode,
      transaction_charge: platformFeeKobo ?? 0, // platform keeps this
      bearer:             'subaccount',          // Paystack fees borne by subaccount
      currency:           'ZAR',
      callback_url:       'https://pay.skoropo.app/done', // intercepted by WebView
      metadata: {
        bookingId,
        customerId: customerId ?? uid,
        cancel_action: 'https://pay.skoropo.app/cancelled',
      },
    });
  } catch (err) {
    console.error(`${tag} Paystack init failed:`, err.message);
    throw new HttpsError('internal', `Payment could not be initialised: ${err.message}`);
  }

  // Persist reference so we can match webhook events back to this booking
  await bookingRef.update({
    paystackReference: reference,
    paymentStatus:     'pending',
    paymentInitiatedAt: FieldValue.serverTimestamp(),
  });

  console.log(`${tag} ready — ref=${reference}`);
  return {
    reference,
    authorizationUrl: txData.authorization_url,
  };
});

// ── paystackWebhook ───────────────────────────────────────
// Receives Paystack event notifications (charge.success, transfer.success, etc.)
// Verifies HMAC-SHA512 signature, then updates Firestore accordingly.
// Endpoint must be registered in your Paystack dashboard → Settings → Webhooks.
exports.paystackWebhook = onRequest(async (req, res) => {
  // Only accept POST
  if (req.method !== 'POST') { res.status(405).send('Method Not Allowed'); return; }

  // Verify signature — prevents spoofed webhook calls
  const signature = req.headers['x-paystack-signature'];
  const body      = JSON.stringify(req.body);
  const expected  = crypto
    .createHmac('sha512', PAYSTACK_SECRET)
    .update(body)
    .digest('hex');

  if (signature !== expected) {
    console.warn('[webhook] Invalid signature — rejecting');
    res.status(400).send('Invalid signature');
    return;
  }

  const event = req.body;
  console.log(`[webhook] event=${event.event}`);

  try {
    if (event.event === 'charge.success') {
      await _handleChargeSuccess(event.data);
    } else if (event.event === 'charge.failed') {
      await _handleChargeFailed(event.data);
    } else if (event.event === 'transfer.success') {
      await _handleTransferSuccess(event.data);
    } else if (event.event === 'transfer.failed' || event.event === 'transfer.reversed') {
      await _handleTransferFailed(event.data, event.event);
    }
  } catch (err) {
    console.error('[webhook] Handler error:', err.message);
    // Still return 200 so Paystack doesn't keep retrying for our own errors
  }

  res.status(200).send('OK');
});

async function _handleChargeSuccess(data) {
  const reference = data.reference;
  const tag = `[charge.success][${reference}]`;

  // Find booking by paystackReference
  const snap = await db.collection('bookings')
    .where('paystackReference', '==', reference)
    .limit(1)
    .get();

  if (snap.empty) {
    console.warn(`${tag} No booking found for reference`);
    return;
  }

  const bookingRef  = snap.docs[0].ref;
  const bookingData = snap.docs[0].data();
  const bookingId   = snap.docs[0].id;

  if (bookingData.paymentStatus === 'paid') {
    console.log(`${tag} already marked paid — skipping`);
    return;
  }

  await bookingRef.update({
    paymentStatus:  'paid',
    paidAt:         FieldValue.serverTimestamp(),
    paystackChannel: data.channel,
    paystackFee:    data.fees,
  });

  console.log(`${tag} booking ${bookingId} marked as paid`);

  // Notify customer + provider via FCM
  const customerId = bookingData.customerId;
  const providerId = bookingData.assignedProviderId;

  await Promise.all([
    customerId ? notifyCustomer(customerId,
      'Payment received!',
      'Your payment was successful. Your provider is on the way.') : Promise.resolve(),
    providerId ? _notifyProvider(providerId,
      'Payment confirmed!',
      'The customer\'s payment was received. Proceed to the job.') : Promise.resolve(),
  ]);
}

async function _handleChargeFailed(data) {
  const reference = data.reference;
  const tag = `[charge.failed][${reference}]`;

  const snap = await db.collection('bookings')
    .where('paystackReference', '==', reference)
    .limit(1)
    .get();
  if (snap.empty) { console.warn(`${tag} no booking found`); return; }

  const bookingRef  = snap.docs[0].ref;
  const bookingData = snap.docs[0].data();

  await bookingRef.update({ paymentStatus: 'failed', paymentFailedAt: FieldValue.serverTimestamp() });
  console.log(`${tag} booking ${snap.docs[0].id} marked payment_failed`);

  if (bookingData.customerId) {
    await notifyCustomer(bookingData.customerId,
      'Payment failed',
      'Your payment could not be processed. Please try again.');
  }
}

async function _handleTransferSuccess(data) {
  const recipientCode = data.recipient?.recipient_code;
  const tag = `[transfer.success][${data.reference}]`;

  if (!recipientCode) return;

  // Mark payout as completed in user wallet
  const snap = await db.collection('users')
    .where('transferRecipientCode', '==', recipientCode)
    .limit(1)
    .get();
  if (snap.empty) { console.warn(`${tag} no user found`); return; }

  const userRef = snap.docs[0].ref;
  const amount  = (data.amount ?? 0) / 100; // kobo → rands

  await userRef.update({
    lastPayoutAt:     FieldValue.serverTimestamp(),
    lastPayoutAmount: amount,
  });

  // Log in withdrawals sub-collection
  await userRef.collection('withdrawals').add({
    status:    'success',
    amount,
    reference: data.reference,
    createdAt: FieldValue.serverTimestamp(),
  });

  console.log(`${tag} payout R${amount} confirmed for ${snap.docs[0].id.slice(0, 8)}…`);

  await _notifyProvider(snap.docs[0].id,
    'Payout sent!',
    `R${amount.toFixed(2)} has been transferred to your bank account.`);
}

async function _handleTransferFailed(data, eventType) {
  const recipientCode = data.recipient?.recipient_code;
  const tag = `[${eventType}][${data.reference}]`;
  if (!recipientCode) return;

  const snap = await db.collection('users')
    .where('transferRecipientCode', '==', recipientCode)
    .limit(1)
    .get();
  if (snap.empty) return;

  const userRef = snap.docs[0].ref;

  // Refund the withdrawn amount back to pending balance
  const amount = (data.amount ?? 0) / 100;
  await userRef.update({
    pendingPayoutKobo: FieldValue.increment(data.amount ?? 0),
  });

  await userRef.collection('withdrawals').add({
    status:    eventType === 'transfer.reversed' ? 'reversed' : 'failed',
    amount,
    reference: data.reference,
    createdAt: FieldValue.serverTimestamp(),
  });

  console.log(`${tag} payout failed — R${amount} returned to pending balance`);

  await _notifyProvider(snap.docs[0].id,
    'Payout failed',
    `Your payout of R${amount.toFixed(2)} could not be processed. Please check your bank details.`);
}

async function _notifyProvider(providerId, title, body) {
  if (!providerId) return;
  try {
    const userDoc = await db.collection('users').doc(providerId).get();
    const token   = userDoc.data()?.fcmToken;
    if (!token) return;
    await sendFcm(token, title, body, { type: 'payout' });
  } catch (err) {
    console.warn('Provider notify failed:', err.message);
  }
}

// ── streamWebhook ─────────────────────────────────────────
// Receives GetStream webhook events and fires FCM to the other party.
// Register this URL in: getstream.io dashboard → Settings → Webhooks.
// GetStream signs every POST with HMAC-SHA256(body, API_SECRET) in x-signature.
exports.streamWebhook = onRequest(async (req, res) => {
  if (req.method !== 'POST') { res.status(405).send('Method Not Allowed'); return; }

  // 1. Verify signature
  const signature = req.headers['x-signature'];
  const rawBody   = req.rawBody; // Buffer provided by Firebase Functions runtime
  const expected  = crypto
    .createHmac('sha256', STREAM_API_SECRET)
    .update(rawBody)
    .digest('hex');

  if (signature !== expected) {
    console.warn('[stream-webhook] Invalid signature — rejecting');
    res.status(400).send('Invalid signature');
    return;
  }

  const event = req.body;
  console.log(`[stream-webhook] event=${event.type} channel=${event.channel_id}`);

  // 2. Only handle new messages in booking channels
  if (event.type !== 'message.new') { res.status(200).send('OK'); return; }

  const channelId = event.channel_id ?? '';
  if (!channelId.startsWith('booking_')) { res.status(200).send('OK'); return; }

  const bookingId = channelId.replace('booking_', '');
  const senderUid  = event.user?.id;
  const senderName = event.user?.name ?? 'Someone';
  const msgText    = event.message?.text ?? '📷 Attachment';
  const preview    = msgText.length > 80 ? msgText.slice(0, 77) + '…' : msgText;

  if (!senderUid || !bookingId) { res.status(200).send('OK'); return; }

  try {
    // 3. Find the other party from the booking
    const bookingDoc = await db.collection('bookings').doc(bookingId).get();
    if (!bookingDoc.exists) { res.status(200).send('OK'); return; }

    const booking      = bookingDoc.data();
    const customerId   = booking.customerId;
    const providerId   = booking.providerId || booking.assignedProviderId;

    // Don't notify the sender — notify the other party
    const recipientUid = senderUid === customerId ? providerId : customerId;
    if (!recipientUid) { res.status(200).send('OK'); return; }

    // 4. Look up recipient FCM token
    const recipientDoc = await db.collection('users').doc(recipientUid).get();
    const fcmToken     = recipientDoc.data()?.fcmToken;
    if (!fcmToken) { res.status(200).send('OK'); return; }

    // 5. Send FCM push
    await sendFcm(
      fcmToken,
      senderName,
      preview,
      {
        type:      'new_message',
        bookingId,
        channelId: `booking_${bookingId}`,
        senderUid,
        senderName,
      },
    );

    console.log(`[stream-webhook] notified ${recipientUid.slice(0, 8)}… for booking ${bookingId}`);
  } catch (err) {
    console.error('[stream-webhook] error:', err.message);
  }

  res.status(200).send('OK');
});

// ── cancelStalePayments ───────────────────────────────────
// Runs every 30 minutes. Cancels bookings whose payment was
// initiated more than 30 minutes ago but never completed.
exports.cancelStalePayments = onSchedule('every 30 minutes', async () => {
  const cutoff = new Date(Date.now() - 30 * 60 * 1000);

  const snap = await db.collection('bookings')
    .where('paymentStatus', '==', 'pending')
    .where('paymentInitiatedAt', '<', cutoff)
    .get();

  console.log(`[stale] ${snap.size} stale payment(s) found`);

  const ops = snap.docs.map(doc =>
    doc.ref.update({
      status:        'cancelled',
      paymentStatus: 'expired',
      cancelledAt:   FieldValue.serverTimestamp(),
      cancelReason:  'payment_timeout',
    }).then(() => {
      const customerId = doc.data().customerId;
      if (customerId) {
        return notifyCustomer(customerId,
          'Booking cancelled',
          'Your booking was cancelled because payment was not completed in time.');
      }
    })
  );

  await Promise.all(ops);
  console.log(`[stale] cancelled ${snap.size} booking(s)`);
});

// ── deleteUser ───────────────────────────────────────────
// Admin-only callable. Deletes a user from Firebase Auth + Firestore.
exports.deleteUser = onCall(async (request) => {
  if (!request.auth) throw new HttpsError('unauthenticated', 'Must be signed in.');

  const callerDoc = await db.collection('users').doc(request.auth.uid).get();
  if (callerDoc.data()?.role !== 'admin') {
    throw new HttpsError('permission-denied', 'Only admins can delete users.');
  }

  const { userId } = request.data;
  if (!userId) throw new HttpsError('invalid-argument', 'userId is required.');
  if (userId === request.auth.uid) {
    throw new HttpsError('invalid-argument', 'You cannot delete your own account.');
  }

  const { getAuth } = require('firebase-admin/auth');
  const adminAuth   = getAuth();

  // Delete from Firebase Auth (may not exist if created via RTDB only)
  try {
    await adminAuth.deleteUser(userId);
  } catch (err) {
    if (err.code !== 'auth/user-not-found') {
      throw new HttpsError('internal', `Auth delete failed: ${err.message}`);
    }
  }

  // Delete Firestore user doc
  await db.collection('users').doc(userId).delete();

  console.log(`[deleteUser] ${userId} deleted by admin ${request.auth.uid.slice(0, 8)}`);
  return { success: true };
});

// ── submitProviderKyc ─────────────────────────────────────
// Called by the provider after uploading ID + selfie to Storage and filling in
// their personal details. Sets verificationStatus = 'pending' and notifies admins.
exports.submitProviderKyc = onCall(async (request) => {
  if (!request.auth) throw new HttpsError('unauthenticated', 'Must be signed in.');

  const uid = request.auth.uid;
  const {
    fullName, phone, idType, idNumber,
    idFrontUrl, selfieUrl, address, services,
  } = request.data;

  if (!fullName || !idType || !idNumber || !idFrontUrl || !selfieUrl || !address || !services?.length) {
    throw new HttpsError('invalid-argument', 'All KYC fields are required.');
  }

  const tag = `[kyc][${uid.slice(0, 8)}]`;

  // Guard: don't re-submit if already pending or approved
  const userDoc = await db.collection('users').doc(uid).get();
  const status  = userDoc.data()?.verificationStatus;
  if (status === 'pending' || status === 'approved' || status === 'active') {
    console.log(`${tag} already in status=${status} — ignoring re-submit`);
    return { status };
  }

  const kycData = {
    fullName, phone: phone || null, idType, idNumber,
    idFrontUrl, selfieUrl, address,
    services: services ?? [],
    submittedAt: FieldValue.serverTimestamp(),
  };

  // Save KYC details on user doc + sub-collection
  await Promise.all([
    db.collection('users').doc(uid).update({
      name:               fullName,
      phone:              phone || null,
      services:           services ?? [],
      verificationStatus: 'pending',
      kycSubmittedAt:     FieldValue.serverTimestamp(),
      kycData,
    }),
    db.collection('users').doc(uid).collection('kyc').doc('submission').set(kycData),
  ]);

  console.log(`${tag} KYC submitted — status=pending`);

  // Notify all admins via FCM
  const adminSnap = await db.collection('users').where('role', '==', 'admin').get();
  await Promise.all(adminSnap.docs.map(async (admin) => {
    const token = admin.data()?.fcmToken;
    if (token) {
      await sendFcm(token, 'New KYC submission', `${fullName} is waiting for verification.`, {
        type: 'kyc_pending', providerId: uid,
      });
    }
  }));

  return { status: 'pending' };
});

// ── approveProvider ───────────────────────────────────────
// Admin-only callable. Sets verificationStatus = 'approved' and notifies provider.
exports.approveProvider = onCall(async (request) => {
  if (!request.auth) throw new HttpsError('unauthenticated', 'Must be signed in.');

  const callerDoc = await db.collection('users').doc(request.auth.uid).get();
  if (callerDoc.data()?.role !== 'admin') {
    throw new HttpsError('permission-denied', 'Only admins can approve providers.');
  }

  const { providerId } = request.data;
  if (!providerId) throw new HttpsError('invalid-argument', 'providerId is required.');

  const tag = `[approve][${providerId.slice(0, 8)}]`;

  const providerDoc = await db.collection('users').doc(providerId).get();
  if (!providerDoc.exists) throw new HttpsError('not-found', 'Provider not found.');

  await db.collection('users').doc(providerId).update({
    verificationStatus: 'approved',
    approvedAt:         FieldValue.serverTimestamp(),
    approvedBy:         request.auth.uid,
    rejectionReason:    null,
  });

  console.log(`${tag} approved by ${request.auth.uid.slice(0, 8)}`);

  await _notifyProvider(providerId,
    'Application approved!',
    'Your identity has been verified. Complete your bank setup to start accepting jobs.');

  return { success: true };
});

// ── rejectProvider ────────────────────────────────────────
// Admin-only callable. Sets verificationStatus = 'rejected' + reason, notifies provider.
exports.rejectProvider = onCall(async (request) => {
  if (!request.auth) throw new HttpsError('unauthenticated', 'Must be signed in.');

  const callerDoc = await db.collection('users').doc(request.auth.uid).get();
  if (callerDoc.data()?.role !== 'admin') {
    throw new HttpsError('permission-denied', 'Only admins can reject providers.');
  }

  const { providerId, reason } = request.data;
  if (!providerId || !reason) throw new HttpsError('invalid-argument', 'providerId and reason are required.');

  const tag = `[reject][${providerId.slice(0, 8)}]`;

  await db.collection('users').doc(providerId).update({
    verificationStatus: 'rejected',
    rejectedAt:         FieldValue.serverTimestamp(),
    rejectedBy:         request.auth.uid,
    rejectionReason:    reason,
  });

  console.log(`${tag} rejected — reason: ${reason}`);

  await _notifyProvider(providerId,
    'Application not approved',
    `Your application was not approved: ${reason}. Please update your details and resubmit.`);

  return { success: true };
});

// ── withdrawProviderFunds ─────────────────────────────────
// Initiates a Paystack Transfer to the provider's bank account.
// The provider calls this from the wallet screen.
// Paystack's transfer.success/failed webhook handles the result.
exports.withdrawProviderFunds = onCall(async (request) => {
  if (!request.auth) throw new HttpsError('unauthenticated', 'Must be signed in.');

  const uid                 = request.auth.uid;
  const { amountKobo, reason } = request.data;

  if (!amountKobo || amountKobo <= 0) {
    throw new HttpsError('invalid-argument', 'amountKobo must be greater than 0.');
  }

  const tag = `[withdraw][${uid.slice(0, 8)}]`;

  const userDoc = await db.collection('users').doc(uid).get();
  const userData = userDoc.data() ?? {};

  const recipientCode   = userData.transferRecipientCode;
  const pendingKobo     = userData.pendingPayoutKobo ?? 0;

  if (!recipientCode) {
    throw new HttpsError('failed-precondition', 'Bank account not set up. Please add your bank details first.');
  }

  if (pendingKobo < amountKobo) {
    throw new HttpsError('failed-precondition', `Insufficient balance. Available: R${(pendingKobo / 100).toFixed(2)}`);
  }

  const reference = `sko_w_${uid.slice(0, 8)}_${Date.now()}`;

  console.log(`${tag} initiating transfer of ${amountKobo} kobo, ref=${reference}`);

  // Deduct from pending balance immediately (refunded by webhook if transfer fails)
  await db.collection('users').doc(uid).update({
    pendingPayoutKobo: FieldValue.increment(-amountKobo),
  });

  let transfer;
  try {
    transfer = await paystackRequest('POST', '/transfer', {
      source:    'balance',
      amount:    amountKobo,
      recipient: recipientCode,
      reason:    reason || 'Skoropo earnings withdrawal',
      reference,
      currency:  'ZAR',
    });
  } catch (err) {
    // Refund the deduction if the API call itself failed
    await db.collection('users').doc(uid).update({
      pendingPayoutKobo: FieldValue.increment(amountKobo),
    });
    console.error(`${tag} transfer failed:`, err.message);
    throw new HttpsError('internal', `Withdrawal could not be processed: ${err.message}`);
  }

  console.log(`${tag} transfer initiated — status=${transfer.status}`);
  return { reference, status: transfer.status };
});
