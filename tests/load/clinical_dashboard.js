/**
 * k6 Load Test: Clinical Dashboard — Realistic Clinician Workflow
 *
 * Simulates the read-heavy workflow of doctors and nurses using the web dashboard:
 * 1. Login
 * 2. Load patient list (paginated)
 * 3. Open patient detail (vitals timeline + latest readings)
 * 4. Check alerts
 * 5. View AI triage summary (10% of sessions)
 * 6. Logout
 *
 * This test validates performance of the cached query paths added in March 2026.
 *
 * Run:
 *   k6 run --env BASE_URL=https://api.staging.healthtrack.ai \
 *           --env LOAD_TEST_EMAIL=loadtest@healthtrack.example.com \
 *           --env LOAD_TEST_PASSWORD=LoadTest!2026 \
 *           --env TEST_PATIENT_IDS=uuid1,uuid2,...
 *           tests/load/clinical_dashboard.js
 */

import http from 'k6/http';
import { check, group, sleep } from 'k6';
import { Rate, Trend } from 'k6/metrics';
import { API_BASE, DEFAULT_THRESHOLDS, TEST_PATIENT_IDS, RAMP_UP_SCENARIO, SPIKE_SCENARIO } from './config.js';

const loginSuccessRate = new Rate('login_success');
const patientListDuration = new Trend('patient_list_duration_ms', true);
const vitalsDuration = new Trend('vitals_duration_ms', true);
const aiTriageDuration = new Trend('ai_triage_duration_ms', true);

export const options = {
  scenarios: {
    ramp_up: { ...RAMP_UP_SCENARIO, tags: { scenario: 'ramp_up' } },
    spike: { ...SPIKE_SCENARIO, startTime: '9m', tags: { scenario: 'spike' } },
  },
  thresholds: {
    ...DEFAULT_THRESHOLDS,
    login_success: ['rate>0.99'],
    // Patient list (cached after first req): tight latency target
    'http_req_duration{name:patient_list}': ['p(95)<100', 'p(99)<300'],
    // Vitals latest (Redis cache, 30 s TTL): very fast
    'http_req_duration{name:vitals_latest}': ['p(95)<50', 'p(99)<150'],
    // AI triage (external call): relaxed
    'http_req_duration{name:ai_triage}': ['p(95)<1000', 'p(99)<3000'],
  },
};

export function setup() {
  // Log in once to get a token for VU initialisation
  // (VUs will each log in independently in the default function)
  return { testPatientIds: TEST_PATIENT_IDS };
}

export default function ({ testPatientIds }) {
  let accessToken = null;

  // ── 1. Login ────────────────────────────────────────────────────────────────
  group('login', () => {
    const res = http.post(
      `${API_BASE}/auth/login`,
      JSON.stringify({
        username: __ENV.LOAD_TEST_EMAIL || 'loadtest@healthtrack.example.com',
        password: __ENV.LOAD_TEST_PASSWORD || 'LoadTest!2026',
      }),
      { headers: { 'Content-Type': 'application/json' }, tags: { name: 'login' } }
    );

    const ok = check(res, {
      'login 200': (r) => r.status === 200,
      'access_token present': (r) => JSON.parse(r.body)?.data?.access_token,
    });

    loginSuccessRate.add(ok);

    if (ok) {
      accessToken = JSON.parse(res.body).data.access_token;
    }
  });

  if (!accessToken) return;

  const headers = {
    'Content-Type': 'application/json',
    'Authorization': `Bearer ${accessToken}`,
  };

  // ── 2. Patient list ──────────────────────────────────────────────────────────
  let patientIds = [];
  group('patient_list', () => {
    const start = Date.now();
    const res = http.get(
      `${API_BASE}/patients?page=1&per_page=25`,
      { headers, tags: { name: 'patient_list' } }
    );
    patientListDuration.add(Date.now() - start);

    check(res, {
      'patient list 200': (r) => r.status === 200,
      'has entries': (r) => JSON.parse(r.body)?.data?.entries?.length > 0,
    });

    const body = JSON.parse(res.body);
    patientIds = (body?.data?.entries || []).map((p) => p.id).slice(0, 5);

    // Fall back to pre-configured test patient IDs
    if (patientIds.length === 0) {
      patientIds = testPatientIds.slice(0, 5);
    }
  });

  sleep(0.5);

  // ── 3. Patient detail: vitals ────────────────────────────────────────────────
  if (patientIds.length > 0) {
    const patientId = patientIds[Math.floor(Math.random() * patientIds.length)];

    group('vitals', () => {
      // Latest readings (Redis cache hit after first request)
      const start = Date.now();
      const res = http.get(
        `${API_BASE}/patients/${patientId}/vitals/latest`,
        { headers, tags: { name: 'vitals_latest' } }
      );
      vitalsDuration.add(Date.now() - start);

      check(res, { 'vitals latest 200': (r) => r.status === 200 });

      // Timeline (cursor-paginated)
      const from = new Date(Date.now() - 24 * 3600 * 1000).toISOString();
      const to = new Date().toISOString();
      http.get(
        `${API_BASE}/patients/${patientId}/vitals?from=${from}&to=${to}&limit=50`,
        { headers, tags: { name: 'vitals_timeline' } }
      );
    });

    sleep(1);

    // ── 4. Alerts ──────────────────────────────────────────────────────────────
    group('alerts', () => {
      http.get(
        `${API_BASE}/patients/${patientId}/alerts`,
        { headers, tags: { name: 'patient_alerts' } }
      );
    });

    sleep(0.5);

    // ── 5. AI triage (10% of sessions) ────────────────────────────────────────
    if (Math.random() < 0.10) {
      group('ai_triage', () => {
        const start = Date.now();
        const res = http.get(
          `${API_BASE}/ai/triage/${patientId}`,
          { headers, tags: { name: 'ai_triage' }, timeout: '15s' }
        );
        aiTriageDuration.add(Date.now() - start);

        check(res, { 'triage 200': (r) => r.status === 200 });
      });

      sleep(2);
    }
  }

  // ── 6. Logout ────────────────────────────────────────────────────────────────
  group('logout', () => {
    http.del(`${API_BASE}/auth/session`, null, { headers, tags: { name: 'logout' } });
  });

  // Simulate clinician reading the dashboard before next interaction
  sleep(2 + Math.random() * 5);
}
