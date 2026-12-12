import http from 'k6/http';
import { check, sleep } from 'k6';

export const options = {
  stages: [
    { duration: '30s', target: 50 },
    { duration: '45s', target: 250 },
    { duration: '60s', target: 1000 },
    { duration: '60s', target: 1000 },
    { duration: '30s', target: 0 },
  ],
  thresholds: {
    http_req_duration: ['p(95)<1500'],
    http_req_failed: ['rate<0.01'],
  },
};

const BASE_URL = (__ENV.BASE_URL || 'https://api.hiqeo.app').replace(/\/+$/, '');
const TEST_JWT = (__ENV.TEST_JWT || '').trim();

export default function () {
  const headers = { Accept: 'application/json' };

  const healthRes = http.get(`${BASE_URL}/health`, { headers });
  check(healthRes, {
    'health 200': (r) => r.status === 200,
    'health ok': (r) => r.json('ok') === true,
  });

  const mountainsRes = http.get(`${BASE_URL}/v1/catalog/mountains`, { headers });
  check(mountainsRes, {
    'mountains 200': (r) => r.status === 200,
  });

  const tourismRes = http.get(`${BASE_URL}/v1/catalog/tourism`, { headers });
  check(tourismRes, {
    'tourism 200': (r) => r.status === 200,
  });

  const jejakRes = http.get(`${BASE_URL}/v1/jejak/feed?limit=15`, {
    headers: TEST_JWT
      ? { ...headers, Authorization: `Bearer ${TEST_JWT}` }
      : headers,
  });
  check(jejakRes, {
    'jejak feed 200': (r) => r.status === 200,
  });

  if (TEST_JWT) {
    const meRes = http.get(`${BASE_URL}/v1/profiles/me`, {
      headers: { ...headers, Authorization: `Bearer ${TEST_JWT}` },
    });
    check(meRes, {
      'profile me 200': (r) => r.status === 200,
    });
  }

  sleep(1 + Math.random() * 2);
}
