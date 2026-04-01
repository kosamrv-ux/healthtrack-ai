/**
 * k6 Load Test: Wearable Vitals Ingest
 *
 * Simulates a fleet of wearable devices sending vitals readings at 1 Hz.
 * Tests the hot ingest path: POST /api/v1/wearables/:device_id/readings
 *
 * This is the highest-volume endpoint — in production, a ward with 100
 * active wearable patients generates ~100 req/s continuously.
 *
 * Run:
 *   k6 run --env BASE_URL=https://api.staging.healthtrack.ai \
 *           --env WEARABLE_SECRET=<hmac_secret> \
 *           tests/load/vitals_ingest.js
 */

import http from 'k6/http';
import { check, sleep } from 'k6';
import { Counter, Rate, Trend } from 'k6/metrics';
import { crypto } from 'k6/experimental/webcrypto';
import { BASE_URL, DEFAULT_THRESHOLDS } from './config.js';

// Custom metrics
const ingestSuccessRate = new Rate('vitals_ingest_success');
const ingestDuration = new Trend('vitals_ingest_duration_ms', true);
const alertsTriggered = new Counter('alerts_triggered');

export const options = {
  scenarios: {
    // Ramp-up: simulate ward coming online at shift change
    ramp_up: {
      executor: 'ramping-vus',
      startVUs: 0,
      stages: [
        { duration: '2m', target: 30 },  // 30 devices ramping up
        { duration: '5m', target: 50 },  // 50 devices steady state
        { duration: '1m', target: 0 },
      ],
      tags: { scenario: 'ramp_up' },
    },

    // Spike: all wearables reconnect simultaneously after a network blip
    spike: {
      executor: 'ramping-vus',
      startVUs: 0,
      startTime: '9m',
      stages: [
        { duration: '10s', target: 150 },  // 150 devices reconnecting
        { duration: '2m', target: 150 },
        { duration: '30s', target: 0 },
      ],
      tags: { scenario: 'spike' },
    },
  },

  thresholds: {
    ...DEFAULT_THRESHOLDS,
    // Ingest path should be fast — we don't want reading buffering at device
    'http_req_duration{name:vitals_ingest}': ['p(95)<200', 'p(99)<500'],
    vitals_ingest_success: ['rate>0.99'],
  },
};

// Pre-compute a realistic set of device IDs
// In a real test, these would come from the test environment setup
const deviceIds = Array.from({ length: 200 }, (_, i) =>
  `00000000-0000-0000-0000-${String(i).padStart(12, '0')}`
);

const wearableSecret = __ENV.WEARABLE_SECRET || 'dev_secret';

export default function () {
  const deviceId = deviceIds[Math.floor(Math.random() * deviceIds.length)];

  const reading = {
    recorded_at: new Date().toISOString(),
    heart_rate_bpm: Math.floor(60 + Math.random() * 40),
    spo2_pct: (97 + Math.random() * 2).toFixed(1),
    systolic_bp_mmhg: Math.floor(110 + Math.random() * 30),
    diastolic_bp_mmhg: Math.floor(70 + Math.random() * 20),
    respiratory_rate_rpm: Math.floor(14 + Math.random() * 6),
    temperature_celsius: (36.5 + Math.random() * 1.0).toFixed(1),
  };

  const body = JSON.stringify(reading);
  const signature = computeSignature(body, wearableSecret);

  const start = Date.now();

  const res = http.post(
    `${BASE_URL}/api/v1/wearables/${deviceId}/readings`,
    body,
    {
      headers: {
        'Content-Type': 'application/json',
        'X-Healthtrack-Signature': `sha256=${signature}`,
      },
      tags: { name: 'vitals_ingest' },
    }
  );

  const duration = Date.now() - start;
  ingestDuration.add(duration);

  const success = check(res, {
    'status is 201': (r) => r.status === 201,
    'response has reading id': (r) => {
      const body = JSON.parse(r.body);
      return body.data && body.data.id;
    },
  });

  ingestSuccessRate.add(success);

  // Occasionally inject an abnormal reading to test alert triggering
  if (Math.random() < 0.02) {  // 2% abnormal
    const abnormalBody = JSON.stringify({
      ...reading,
      spo2_pct: 85,  // Should trigger a critical alert
      heart_rate_bpm: 145,
    });
    const abnormalSig = computeSignature(abnormalBody, wearableSecret);

    const abnormalRes = http.post(
      `${BASE_URL}/api/v1/wearables/${deviceId}/readings`,
      abnormalBody,
      {
        headers: {
          'Content-Type': 'application/json',
          'X-Healthtrack-Signature': `sha256=${abnormalSig}`,
        },
        tags: { name: 'vitals_ingest_abnormal' },
      }
    );

    if (abnormalRes.status === 201) {
      alertsTriggered.add(1);
    }
  }

  // Wearables send 1 reading per second — simulate realistic inter-reading gap
  sleep(0.9 + Math.random() * 0.2);
}

/**
 * Compute HMAC-SHA256 signature over body using the wearable secret.
 * Note: k6's webcrypto API is async in newer versions — this uses the
 * synchronous approach for compatibility.
 */
function computeSignature(body, secret) {
  // In k6 >= 0.45, use the webcrypto API. For older versions, use
  // the built-in hmac module.
  // This is a placeholder — replace with actual k6 HMAC implementation.
  return 'placeholder_hmac_see_k6_docs';
}
