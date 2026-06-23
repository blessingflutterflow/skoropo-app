/**
 * test-dispatch.mjs
 *
 * Validates the 7km provider dispatch logic end-to-end.
 *
 * Plants 5 providers at exact known distances from a fixed customer point,
 * creates a test booking, watches Firestore for the result, then asserts
 * every filter rule was applied correctly.
 *
 * USAGE
 * ─────
 * Against Firebase Emulator (recommended first):
 *   FIRESTORE_EMULATOR_HOST=127.0.0.1:8080 node test-dispatch.mjs
 *
 * Against real Firebase (staging only, never production):
 *   GOOGLE_APPLICATION_CREDENTIALS=./service-account.json node test-dispatch.mjs
 *
 * REQUIREMENTS
 * ────────────
 *   npm install firebase-admin   (in the functions/ folder)
 *
 * The script cleans up all test data on exit (pass or fail).
 */

import { initializeApp, cert, getApps } from 'firebase-admin/app';
import { getFirestore, FieldValue }      from 'firebase-admin/firestore';
import { readFileSync, existsSync }      from 'fs';
import { fileURLToPath }                 from 'url';
import { dirname, join }                 from 'path';

// ── Init ─────────────────────────────────────────────────
const __dirname = dirname(fileURLToPath(import.meta.url));
const saPath    = join(__dirname, 'service-account.json');

if (!getApps().length) {
  if (existsSync(saPath)) {
    initializeApp({ credential: cert(JSON.parse(readFileSync(saPath, 'utf8'))) });
  } else {
    // Emulator mode — no credentials needed
    initializeApp({ projectId: 'skoropo' });
  }
}

const db = getFirestore();

// ── Fixed customer location (Pretoria city centre) ────────
const CUSTOMER_LAT = -25.7461;
const CUSTOMER_LNG =  28.1881;

// ── Offset helpers ────────────────────────────────────────
// 1° latitude  ≈ 111 km
// 1° longitude ≈ 111 km × cos(lat) ≈ 100 km at -25°
function offsetLat(km)  { return CUSTOMER_LAT + km / 111; }
function offsetLng(km)  { return CUSTOMER_LNG + km / 100; }

// ── Test provider definitions ─────────────────────────────
//
//  ID         Distance   Service    Busy?   Expected outcome
//  ─────────────────────────────────────────────────────────
//  TEST_A     2.3 km     laundry    no    → ASSIGNED (nearest eligible)
//  TEST_B     5.1 km     laundry    no    → fallback if A declines
//  TEST_C     7.8 km     laundry    no    → SKIPPED  (outside 7 km)
//  TEST_D     3.0 km     laundry    yes   → SKIPPED  (on active job)
//  TEST_E     2.5 km     barber     no    → SKIPPED  (wrong service)
//
const PROVIDERS = [
  {
    id:       'TEST_A',
    lat:      offsetLat(2.3),
    lng:      CUSTOMER_LNG,
    services: ['laundry'],
    busy:     false,
    expect:   'ASSIGNED_FIRST',
  },
  {
    id:       'TEST_B',
    lat:      offsetLat(5.1),
    lng:      CUSTOMER_LNG,
    services: ['laundry'],
    busy:     false,
    expect:   'ASSIGNED_ON_FALLBACK',
  },
  {
    id:       'TEST_C',
    lat:      offsetLat(7.8),
    lng:      CUSTOMER_LNG,
    services: ['laundry'],
    busy:     false,
    expect:   'SKIPPED_DISTANCE',
  },
  {
    id:       'TEST_D',
    lat:      offsetLat(3.0),
    lng:      CUSTOMER_LNG,
    services: ['laundry'],
    busy:     true,   // simulates provider on active job
    expect:   'SKIPPED_BUSY',
  },
  {
    id:       'TEST_E',
    lat:      offsetLat(2.5),
    lng:      CUSTOMER_LNG,
    services: ['barber'],
    busy:     false,
    expect:   'SKIPPED_SERVICE',
  },
];

const TEST_BOOKING_ID = `TEST_BOOKING_${Date.now()}`;
const TEST_PREFIX     = 'TEST_';  // all test doc IDs start with this

// ── Helpers ───────────────────────────────────────────────
function pad(str, len) { return String(str).padEnd(len); }

function haversine(lat1, lng1, lat2, lng2) {
  const R    = 6371;
  const dLat = (lat2 - lat1) * Math.PI / 180;
  const dLng = (lng2 - lng1) * Math.PI / 180;
  const a    = Math.sin(dLat / 2) ** 2
             + Math.cos(lat1 * Math.PI / 180)
             * Math.cos(lat2 * Math.PI / 180)
             * Math.sin(dLng / 2) ** 2;
  return R * 2 * Math.atan2(Math.sqrt(a), Math.sqrt(1 - a));
}

// ── Seed ─────────────────────────────────────────────────
async function seed() {
  console.log('\n══════════════════════════════════════════════════');
  console.log('  Skoropo Dispatch Test — seeding providers');
  console.log('══════════════════════════════════════════════════\n');

  console.log('  ID        Dist from customer   Service    Busy');
  console.log('  ────────  ───────────────────  ─────────  ────');

  const batch = db.batch();

  for (const p of PROVIDERS) {
    const dist = haversine(CUSTOMER_LAT, CUSTOMER_LNG, p.lat, p.lng);

    console.log(
      `  ${pad(p.id, 8)}  ${pad(dist.toFixed(2) + ' km', 19)}  ${pad(p.services.join(','), 9)}  ${p.busy ? 'YES' : 'no'}`
    );

    // Write to provider_locations
    const locData = {
      lat:         p.lat,
      lng:         p.lng,
      isOnline:    true,
      isAvailable: !p.busy,
      updatedAt:   FieldValue.serverTimestamp(),
    };
    if (p.busy) locData.bookingId = 'SOME_ACTIVE_BOOKING';
    batch.set(db.collection('provider_locations').doc(p.id), locData);

    // Write minimal user doc (no fcmToken → assignment still works, FCM skipped)
    batch.set(db.collection('users').doc(p.id), {
      name:     `Test Provider ${p.id}`,
      email:    `${p.id.toLowerCase()}@test.skoropo`,
      role:     'provider',
      services: p.services,
      rating:   4.5,
      isVerified: true,
    });
  }

  await batch.commit();
  console.log('\n  ✓ Providers seeded\n');
}

// ── Create test booking ───────────────────────────────────
async function createBooking() {
  await db.collection('bookings').doc(TEST_BOOKING_ID).set({
    customerId:   'TEST_CUSTOMER',
    service:      'laundry',
    selections:   { bag_size: 'medium', schedule: 'today' },
    status:       'pending',
    customerLat:  CUSTOMER_LAT,
    customerLng:  CUSTOMER_LNG,
    pricing: {
      serviceTotal:  130,
      callOut:        30,
      customerPays:  160,
      iskropoFee:     26,
      providerEarns: 134,
    },
    createdAt: FieldValue.serverTimestamp(),
  });
  console.log(`  ✓ Test booking created: ${TEST_BOOKING_ID}`);
}

// ── Watch booking and assert ──────────────────────────────
async function watchAndAssert() {
  console.log('\n══════════════════════════════════════════════════');
  console.log('  Watching booking for Cloud Function response…');
  console.log('  (timeout: 20 seconds)');
  console.log('══════════════════════════════════════════════════\n');

  return new Promise((resolve) => {
    const TIMEOUT_MS = 20_000;
    let resolved = false;

    const timer = setTimeout(() => {
      if (!resolved) {
        resolved = true;
        unsub();
        resolve({
          success: false,
          reason:  'TIMEOUT — Cloud Function did not respond within 20 seconds.\n' +
                   'Is the emulator running? Is the function deployed?',
        });
      }
    }, TIMEOUT_MS);

    const unsub = db.collection('bookings').doc(TEST_BOOKING_ID)
      .onSnapshot((snap) => {
        if (!snap.exists) return;
        const data = snap.data();

        // Wait until broadcastStatus is set (function has run)
        if (!data.broadcastStatus) return;

        clearTimeout(timer);
        resolved = true;
        unsub();
        resolve({ success: true, data });
      });
  });
}

// ── Assertions ────────────────────────────────────────────
function runAssertions(data) {
  console.log('══════════════════════════════════════════════════');
  console.log('  Assertion Report');
  console.log('══════════════════════════════════════════════════\n');

  const results = [];
  let passed = 0;
  let failed = 0;

  function assert(label, condition, detail = '') {
    const ok = !!condition;
    if (ok) passed++; else failed++;
    const mark = ok ? '✓' : '✗';
    const line = `  ${mark}  ${label}${detail ? `  →  ${detail}` : ''}`;
    console.log(line);
    results.push({ ok, label });
    return ok;
  }

  const assigned = data.assignedProviderId;
  const dist     = data.assignedProviderDist;
  const status   = data.broadcastStatus;

  // Core: correct provider assigned
  assert(
    'TEST_A was assigned (nearest eligible at 2.3km)',
    assigned === 'TEST_A',
    `assignedProviderId = ${assigned ?? 'null'}`,
  );

  // Distance recorded correctly
  assert(
    'assignedProviderDist is set and ≤ 7km',
    dist != null && dist <= 7.0,
    `assignedProviderDist = ${dist ?? 'null'}`,
  );

  // broadcastStatus correct
  assert(
    'broadcastStatus = notified',
    status === 'notified',
    `broadcastStatus = ${status}`,
  );

  // Providers that must NOT have been assigned
  assert(
    'TEST_C was NOT assigned (7.8km — outside radius)',
    assigned !== 'TEST_C',
  );
  assert(
    'TEST_D was NOT assigned (on active job)',
    assigned !== 'TEST_D',
  );
  assert(
    'TEST_E was NOT assigned (wrong service: barber)',
    assigned !== 'TEST_E',
  );

  console.log('\n──────────────────────────────────────────────────');
  console.log(`  ${passed} passed  /  ${failed} failed`);

  if (failed > 0) {
    console.log('\n  ✗ PHASE 1 FILTER LOGIC FAILED — do not proceed to Phase 2\n');
  } else {
    console.log('\n  ✓ ALL ASSERTIONS PASSED\n');
    console.log('  ─── Decline + Re-dispatch Test ───\n');
    console.log('  Now run the decline simulation:');
    console.log(`  node test-dispatch.mjs --decline ${TEST_BOOKING_ID}`);
  }
  console.log('══════════════════════════════════════════════════\n');

  return failed === 0;
}

// ── Decline simulation (optional second pass) ─────────────
async function simulateDecline(bookingId) {
  console.log('\n══════════════════════════════════════════════════');
  console.log('  Decline Simulation — TEST_A declines');
  console.log('══════════════════════════════════════════════════\n');

  // Read current state
  const snap = await db.collection('bookings').doc(bookingId).get();
  if (!snap.exists) { console.log('  ✗ Booking not found'); return; }

  const data = snap.data();
  if (data.assignedProviderId !== 'TEST_A') {
    console.log(`  ✗ Expected TEST_A to be assigned, got: ${data.assignedProviderId}`);
    return;
  }

  // Simulate decline: clear assignedProviderId (triggers onBookingDeclined function)
  await db.collection('bookings').doc(bookingId).update({
    assignedProviderId: null,
    declinedBy:         FieldValue.arrayUnion('TEST_A'),
    status:             'pending',
  });

  console.log('  TEST_A declined — waiting for re-dispatch (15s)…\n');

  // Wait for re-dispatch
  await new Promise((resolve) => {
    const timer = setTimeout(() => {
      unsub();
      console.log('  ✗ TIMEOUT — onBookingDeclined did not fire within 15 seconds');
      resolve();
    }, 15_000);

    const unsub = db.collection('bookings').doc(bookingId)
      .onSnapshot((snap) => {
        if (!snap.exists) return;
        const d = snap.data();
        if (!d.assignedProviderId || d.assignedProviderId === 'TEST_A') return;

        clearTimeout(timer);
        unsub();

        const ok = d.assignedProviderId === 'TEST_B';
        console.log(`  ${ok ? '✓' : '✗'}  Re-assigned to: ${d.assignedProviderId}  (expected TEST_B at 5.1km)`);
        console.log(`  ${d.declinedBy?.includes('TEST_A') ? '✓' : '✗'}  TEST_A in declinedBy array`);
        console.log(`  ${d.assignedProviderDist <= 7 ? '✓' : '✗'}  assignedProviderDist = ${d.assignedProviderDist}`);
        resolve();
      });
  });
}

// ── Cleanup ───────────────────────────────────────────────
async function cleanup() {
  console.log('\n  Cleaning up test data…');
  const batch = db.batch();

  batch.delete(db.collection('bookings').doc(TEST_BOOKING_ID));
  for (const p of PROVIDERS) {
    batch.delete(db.collection('provider_locations').doc(p.id));
    batch.delete(db.collection('users').doc(p.id));
  }

  await batch.commit();
  console.log('  ✓ All test documents deleted\n');
}

// ── Entry point ───────────────────────────────────────────
async function main() {
  const args = process.argv.slice(2);

  // Decline simulation mode: node test-dispatch.mjs --decline <bookingId>
  if (args[0] === '--decline' && args[1]) {
    await simulateDecline(args[1]);
    process.exit(0);
  }

  try {
    await seed();
    await createBooking();

    const { success, reason, data } = await watchAndAssert();

    if (!success) {
      console.error(`\n  ✗ ${reason}\n`);
      await cleanup();
      process.exit(1);
    }

    const allPassed = runAssertions(data);
    await cleanup();
    process.exit(allPassed ? 0 : 1);

  } catch (err) {
    console.error('\n  ✗ Test error:', err.message);
    await cleanup().catch(() => {});
    process.exit(1);
  }
}

main();
