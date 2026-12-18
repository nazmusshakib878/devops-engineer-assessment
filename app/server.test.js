'use strict';
const { test, before, after } = require('node:test');
const assert = require('node:assert/strict');
const http = require('node:http');
process.env.LOG_LEVEL = 'silent';
const { createServer } = require('./server');
const server = createServer();
let base;
before(async () => { await new Promise(resolve => server.listen(0, '127.0.0.1', resolve)); base = `http://127.0.0.1:${server.address().port}`; });
after(async () => { await new Promise(resolve => server.close(resolve)); });
test('root responds with required fields', async () => { const r = await fetch(base + '/'); assert.equal(r.status, 200); assert.deepEqual(await r.json(), { message: 'Hello from DevOps Task!', status: 'running', version: '1.0.0' }); });
test('health and errors', async () => { assert.equal((await fetch(base + '/health')).status, 200); assert.equal((await fetch(base + '/unknown')).status, 404); assert.equal((await fetch(base + '/', { method: 'POST' })).status, 405); });
test('metrics expose counters and histogram', async () => { const r = await fetch(base + '/metrics'); const body = await r.text(); assert.match(r.headers.get('content-type'), /text\/plain/); assert.match(body, /http_requests_total\{path="\/",status="200"\} 1/); assert.match(body, /http_errors_total 0/); assert.match(body, /http_request_duration_seconds_bucket\{le="\+Inf"\} [1-9]/); });
test('malformed request target returns 400 and leaves the service available', async () => {
  const status = await new Promise((resolve, reject) => {
    const req = http.get({ hostname: '127.0.0.1', port: server.address().port, path: 'http://[' }, res => {
      res.resume(); res.on('end', () => resolve(res.statusCode));
    });
    req.on('error', reject);
  });
  assert.equal(status, 400);
  assert.equal((await fetch(base + '/health')).status, 200);
});
