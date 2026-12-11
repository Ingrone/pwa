const assert = require('node:assert/strict');
const { once } = require('node:events');
const { test } = require('node:test');
const { createTravailRelay } = require('../scripts/travail-uat-relay.cjs');

const webOrigin = 'http://localhost:8000';
const deviceId = '1e6cbebc-a0fb-4d10-b0bf-707b78904d5b';
const sessionId = 'a3f1c2d4-58e6-4b7a-9c0d-1e2f3a4b5c6d';

test('UAT relay verifies the profile and creates a fresh staging session', async (t) => {
  let sessionRequests = 0;
  const relay = createTravailRelay({
    credential: 'test-partner-credential',
    webOrigin,
    upstream: async (url, options) => {
      if (url === 'https://ppctoda.com/api/auth/user') {
        assert.equal(options.headers.Authorization, 'Bearer test-ppc-session');
        return Response.json({
          auth: true,
          user: { name: 'Juan Dela Cruz & Co.', phone: '0912 345 6789' },
        });
      }
      assert.equal(url, 'https://api-dev.travails.online/api/partner/session');
      assert.equal(options.headers.Authorization, 'Bearer test-partner-credential');
      assert.equal(options.redirect, 'error');
      sessionRequests++;
      return Response.json({ success: true, sessionId });
    },
  });
  relay.listen(0, '127.0.0.1');
  await once(relay, 'listening');
  t.after(() => new Promise((resolve) => relay.close(resolve)));
  const endpoint = `http://127.0.0.1:${relay.address().port}/explore/travail/launch`;
  const headers = {
    Origin: webOrigin,
    Authorization: 'Bearer test-ppc-session',
    'Content-Type': 'application/json',
  };
  const post = (requestHeaders) => fetch(endpoint, {
    method: 'POST',
    headers: requestHeaders,
    body: JSON.stringify({ deviceId, name: 'Ignored', mobileNumber: 'Ignored' }),
  });

  assert.equal((await post({ ...headers, Origin: 'https://other.example' })).status, 403);
  assert.equal((await post({ Origin: webOrigin })).status, 401);
  assert.equal(sessionRequests, 0);

  const preflight = await fetch(endpoint, {
    method: 'OPTIONS',
    headers: { Origin: webOrigin },
  });
  assert.equal(preflight.status, 204);
  assert.equal(preflight.headers.get('access-control-allow-origin'), webOrigin);

  const response = await post(headers);
  assert.equal(response.status, 200);
  assert.equal(response.headers.get('cache-control'), 'no-store');
  const launch = new URL((await response.json()).launchUrl);
  assert.equal(launch.origin, 'https://travail-uat.web.app');
  assert.deepEqual(Object.fromEntries(launch.searchParams), {
    source: 'PPC-TODA',
    sessionId,
    mobileNumber: '639123456789',
    name: 'Juan Dela Cruz & Co.',
    deviceId,
  });
  assert.equal((await post(headers)).status, 200);
  assert.equal(sessionRequests, 2);
});
