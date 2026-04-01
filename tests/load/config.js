/**
 * Shared configuration for k6 load tests.
 *
 * Usage in test scripts:
 *   import { BASE_URL, AUTH_HEADERS, testPatientId } from './config.js';
 */

export const BASE_URL = __ENV.BASE_URL || 'http://localhost:4000';
export const API_BASE = `${BASE_URL}/api/v1`;

/**
 * Obtain a test JWT by calling the login endpoint.
 * In CI, use a dedicated load-test account with a known password.
 * The account should have the 'doctor' role and visibility into test patients.
 *
 * Environment variables:
 *   LOAD_TEST_EMAIL     — load test account email
 *   LOAD_TEST_PASSWORD  — load test account password
 */
export function getAuthToken() {
  const res = http.post(`${API_BASE}/auth/login`, JSON.stringify({
    username: __ENV.LOAD_TEST_EMAIL || 'loadtest@healthtrack.example.com',
    password: __ENV.LOAD_TEST_PASSWORD || 'LoadTest!2026',
  }), {
    headers: { 'Content-Type': 'application/json' },
  });

  if (res.status !== 200) {
    throw new Error(`Login failed: ${res.status} ${res.body}`);
  }

  const body = JSON.parse(res.body);
  return body.data.access_token;
}

/** Patient IDs that exist in the load-test environment. */
export const TEST_PATIENT_IDS = (__ENV.TEST_PATIENT_IDS || '').split(',').filter(Boolean);

export const DEFAULT_THRESHOLDS = {
  // 95th percentile response time < 500 ms
  http_req_duration: ['p(95)<500', 'p(99)<2000'],
  // Error rate < 1%
  http_req_failed: ['rate<0.01'],
  // Throughput: at least 50 req/s at steady state
  http_reqs: ['rate>50'],
};

export const RAMP_UP_SCENARIO = {
  executor: 'ramping-vus',
  startVUs: 0,
  stages: [
    { duration: '2m', target: 20 },   // Ramp up to 20 VUs
    { duration: '5m', target: 20 },   // Steady state
    { duration: '1m', target: 0 },    // Ramp down
  ],
};

export const SPIKE_SCENARIO = {
  executor: 'ramping-vus',
  startVUs: 5,
  stages: [
    { duration: '1m', target: 5 },    // Baseline
    { duration: '30s', target: 100 }, // Spike
    { duration: '2m', target: 100 },  // Hold spike
    { duration: '1m', target: 5 },    // Recover
    { duration: '2m', target: 5 },    // Post-spike stability
  ],
};

export const SOAK_SCENARIO = {
  executor: 'constant-vus',
  vus: 30,
  duration: '30m',
};
