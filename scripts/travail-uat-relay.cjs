const { createServer } = require('node:http');

const profileUrl = 'https://ppctoda.com/api/auth/user';
const sessionUrl = 'https://api-dev.travails.online/api/partner/session';
const launchPath = '/explore/travail/launch';
const uuid = /^[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}$/i;

function createTravailRelay({ credential, webOrigin, upstream = fetch }) {
  return createServer(async (request, response) => {
    const send = (status, body) => {
      response.writeHead(status, {
        'Cache-Control': 'no-store',
        'Content-Type': 'application/json',
      });
      response.end(JSON.stringify(body));
    };

    if (request.url !== launchPath) {
      return send(404, { code: 'not_found' });
    }

    const origin = request.headers.origin;
    if (origin && origin !== webOrigin) {
      return send(403, { code: 'origin_not_allowed' });
    }
    if (origin) {
      response.setHeader('Access-Control-Allow-Origin', webOrigin);
      response.setHeader('Vary', 'Origin');
      response.setHeader('Access-Control-Allow-Methods', 'POST, OPTIONS');
      response.setHeader(
        'Access-Control-Allow-Headers',
        'authorization, content-type, platform, build_number, code, role, lang',
      );
    }
    if (request.method === 'OPTIONS') {
      response.writeHead(204).end();
      return;
    }
    if (request.method !== 'POST') {
      return send(405, { code: 'method_not_allowed' });
    }

    const authorization = request.headers.authorization;
    if (!/^Bearer \S+$/i.test(authorization ?? '') ||
        /^Bearer (?:null|undefined)$/i.test(authorization)) {
      return send(401, { code: 'sign_in_required' });
    }

    let deviceId;
    try {
      const chunks = [];
      let size = 0;
      for await (const chunk of request.iterator({ destroyOnReturn: false })) {
        size += chunk.length;
        if (size > 1024) {
          request.resume();
          return send(413, { code: 'request_too_large' });
        }
        chunks.push(chunk);
      }
      ({ deviceId } = JSON.parse(Buffer.concat(chunks).toString('utf8')));
    } catch {
      return send(400, { code: 'invalid_request' });
    }
    if (typeof deviceId !== 'string' || !uuid.test(deviceId)) {
      return send(422, { code: 'invalid_device_id' });
    }

    try {
      const profileResponse = await upstream(profileUrl, {
        headers: { Accept: 'application/json', Authorization: authorization },
        redirect: 'error',
        signal: AbortSignal.timeout(5000),
      });
      if (profileResponse.status === 401 || profileResponse.status === 403) {
        return send(401, { code: 'sign_in_required' });
      }
      if (!profileResponse.ok) {
        return send(502, { code: 'travail_unavailable' });
      }
      const profile = await profileResponse.json();
      if (profile.auth !== true || !profile.user) {
        return send(401, { code: 'sign_in_required' });
      }

      const name = String(profile.user.name ?? '').trim();
      const mobileNumber = String(profile.user.phone ?? '')
        .replace(/[\s()+-]/g, '')
        .replace(/^0?(9[0-9]{9})$/, '63$1');
      if (!name || name === 'null' || !/^639[0-9]{9}$/.test(mobileNumber)) {
        return send(422, { code: 'travail_profile_required' });
      }

      const sessionResponse = await upstream(sessionUrl, {
        headers: { Accept: 'application/json', Authorization: `Bearer ${credential}` },
        redirect: 'error',
        signal: AbortSignal.timeout(8000),
      });
      if (!sessionResponse.ok) {
        return send(502, { code: 'travail_unavailable' });
      }
      const session = await sessionResponse.json();
      if (session.success !== true ||
          typeof session.sessionId !== 'string' || !uuid.test(session.sessionId)) {
        return send(502, { code: 'travail_unavailable' });
      }

      const launchUrl = new URL('https://travail-uat.web.app/');
      launchUrl.search = new URLSearchParams({
        source: 'PPC-TODA',
        sessionId: session.sessionId,
        mobileNumber,
        name,
        deviceId,
      }).toString();
      return send(200, { launchUrl: launchUrl.href });
    } catch {
      return send(502, { code: 'travail_unavailable' });
    }
  });
}

if (require.main === module) {
  const credential = process.env.TRAVAIL_UAT_CREDENTIAL?.trim();
  if (!credential) {
    console.error('Set the server-side TRAVAIL_UAT_CREDENTIAL before starting the relay.');
    process.exitCode = 1;
  } else {
    const port = 8001;
    const webOrigin = process.env.TRAVAIL_UAT_WEB_ORIGIN ?? 'http://localhost:8000';
    createTravailRelay({ credential, webOrigin }).listen(port, '127.0.0.1', () => {
      console.log(`Travail UAT relay listening on http://127.0.0.1:${port}`);
    });
  }
}

module.exports = { createTravailRelay };
