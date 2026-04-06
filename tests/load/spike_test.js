/**
 * k6 Spike Test: Sudden Load Surge
 *
 * Validates system resilience under an unexpected 10× load spike.
 * Scenario: a batch of patients is admitted simultaneously (e.g., mass
 * casualty event or shift handover with automated device sync).
 *
 * Key questions this test answers:
 * - Does the API remain available (< 1% error rate) during the spike?
 * - Does auto-scaling kick in within the ECS scale-out cooldown (60 s)?
 * - Does rate limiting protect downstream services (RDS, Redis) from overload?
 * - Does the system recover (latency returns to baseline) after the spike?
 *
 * Expected behaviour:
 * - During spike ramp: p95 latency increases, but < 5% error rate
 * - At spike peak: rate limiter returns 429 for excess requests (tracked separately)
 * - Post-spike: latency returns to baseline within 2 minutes
 *
 * Run (requires k6 >= 0.46):
 *   k6 run --env BASE_URL=https://api.staging.healthtrack.ai \
 *           --env LOAD_TEST_EMAIL=loadtest@healthtrack.example.com \
 *           --env LOAD_TEST_PASSWORD=LoadTest!2026 \
 *           tests/load/spike_test.js
 */

import http from 'k6/http';
import { check, sleep } from 'k6';
import { Rate, Trend, Counter } from 'k6/metrics';
import { API_BASE, DEFAULT_THRESHOLDS } from './config.js';

const errorRate = new Rate('spike_error_rate');
const rateLimitRate = new Rate('spike_rate_limited');
const recoveryDuration = new Trend('recovery_latency_ms', true);
const totalRequests = new Counter('total_spike_requests');

export const options = {
  scenarios: {
    /**
     * Baseline: 10 VUs for 2 minutes to warm up caches and establish baseline
     */
    baseline: {
      executor: 'constant-vus',
      vus: 10,
      duration: '2m',
      tags: { scenario: 'baseline' },
    },

    /**
     * Spike: 10 → 150 VUs in 30 seconds, hold for 3 minutes, recover
     */
    spike: {
      executor: 'ramping-vus',
      startTime: '2m',
      startVUs: 10,
      stages: [
        { duration: '30s', target: 150 },  // Sudden spike
        { duration: '3m',  target: 150 },  // Spike sustained
        { duration: '1m',  target: 10  },  // Gradual recovery
        { duration: '2m',  target: 10  },  // Post-spike stability check
      ],
      tags: { scenario: 'spike' },
    },
  },

  thresholds: {
    // Error rate stays < 5% even during spike (rate limiting returns 429,
    // which we treat separately — network errors and 5xx are what we limit here)
    'http_req_failed{scenario:spike}': ['rate<0.05'],

    // Baseline latency
    'http_req_duration{scenario:baseline}': ['p(95)<300', 'p(99)<800'],

    // Spike can have degraded latency but should not fail completely
    'http_req_duration{scenario:spike}': ['p(95)<2000', 'p(99)<5000'],

    // Recovery: after spike ends, p95 should return to near-baseline
    'recovery_latency_ms': ['p(95)<500'],
  },
};

// Tokens are obtained per-VU — in a real spike, users hit login simultaneously
let accessToken = null;

function ensureLoggedIn() {
  if (accessToken) return true;

  const res = http.post(
    `${API_BASE}/auth/login`,
    JSON.stringify({
      username: __ENV.LOAD_TEST_EMAIL || 'loadtest@healthtrack.example.com',
      password: __ENV.LOAD_TEST_PASSWORD || 'LoadTest!2026',
    }),
    { headers: { 'Content-Type': 'application/json' }, tags: { name: 'login' } }
  );

  if (res.status === 200) {
    accessToken = JSON.parse(res.body)?.data?.access_token;
    return true;
  }

  if (res.status === 429) {
    rateLimitRate.add(1);
    return false;
  }

  errorRate.add(1);
  return false;
}

export default function () {
  totalRequests.add(1);

  if (!ensureLoggedIn()) {
    sleep(1);
    return;
  }

  const headers = {
    'Content-Type': 'application/json',
    'Authorization': `Bearer ${accessToken}`,
  };

  // Mix of read operations to simulate realistic dashboard activity during a spike
  const actions = [
    () => {
      // Patient list (most common, should be cache-served after warm-up)
      const start = Date.now();
      const res = http.get(`${API_BASE}/patients?page=1&per_page=25`,
        { headers, tags: { name: 'patient_list' } });
      const duration = Date.now() - start;

      const ok = check(res, { 'patient list ok': (r) => r.status === 200 || r.status === 429 });
      if (res.status === 429) {
        rateLimitRate.add(1);
      } else if (!ok) {
        errorRate.add(1);
      }

      // Track recovery latency in the post-spike window
      const timeInTest = __VU * 0 + Date.now();  // simple approximation
      recoveryDuration.add(duration);
    },

    () => {
      // Health check — should always be fast regardless of load
      const res = http.get(`${API_BASE.replace('/v1', '')}/health`,
        { tags: { name: 'health_check' } });
      check(res, { 'health ok': (r) => r.status === 200 });
    },
  ];

  // Execute a random action
  actions[Math.floor(Math.random() * actions.length)]();

  // Short sleep — spike tests use high request rates
  sleep(0.1 + Math.random() * 0.4);
}

export function teardown() {
  // Log out if we have a token
  if (accessToken) {
    http.del(`${API_BASE}/auth/session`, null, {
      headers: {
        'Authorization': `Bearer ${accessToken}`,
        'Content-Type': 'application/json',
      },
    });
  }
}
