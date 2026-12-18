'use strict';
const http = require('node:http');
const { performance } = require('node:perf_hooks');
const version = process.env.APP_VERSION || '1.0.0';
const environment = process.env.APP_ENV || 'development';
const level = process.env.LOG_LEVEL || 'info';
const severity = { debug: 10, info: 20, warn: 30, error: 40, silent: 100 };
if (!Object.hasOwn(severity, level)) throw new Error('LOG_LEVEL must be debug, info, warn, error or silent');
const bounds = [0.005, 0.01, 0.025, 0.05, 0.1, 0.25, 0.5, 1, 2.5, 5, 10];
const counts = new Map();
const histogram = { buckets: bounds.map(() => 0), count: 0, sum: 0 };
let ready = true;
function log(event, fields = {}, eventLevel = 'info') {
  if (severity[eventLevel] >= severity[level]) console.log(JSON.stringify({ timestamp: new Date().toISOString(), level: eventLevel, environment, event, ...fields }));
}
function metrics() {
  const lines = ['# HELP http_requests_total Completed HTTP requests', '# TYPE http_requests_total counter'];
  for (const [key, count] of counts) {
    const [path, status] = key.split('|');
    lines.push(`http_requests_total{path="${path}",status="${status}"} ${count}`);
  }
  lines.push('# HELP http_errors_total Completed HTTP 5xx requests', '# TYPE http_errors_total counter');
  let errors = 0;
  for (const [key, count] of counts) if (Number(key.split('|')[1]) >= 500) errors += count;
  lines.push(`http_errors_total ${errors}`, '# HELP http_request_duration_seconds HTTP request duration in seconds', '# TYPE http_request_duration_seconds histogram');
  bounds.forEach((bound, i) => lines.push(`http_request_duration_seconds_bucket{le="${bound}"} ${histogram.buckets[i]}`));
  lines.push(`http_request_duration_seconds_bucket{le="+Inf"} ${histogram.count}`, `http_request_duration_seconds_sum ${histogram.sum}`, `http_request_duration_seconds_count ${histogram.count}`);
  return lines.join('\n') + '\n';
}
function createServer() {
  return http.createServer((req, res) => {
    const start = performance.now();
    let url;
    try { url = new URL(req.url, 'http://localhost'); }
    catch { res.writeHead(400, { 'content-type': 'application/json' }); res.end('{"error":"invalid request target"}'); return; }
    const path = ['/', '/health', '/metrics'].includes(url.pathname) ? url.pathname : 'other';
    res.on('finish', () => {
      const duration = (performance.now() - start) / 1000;
      const key = `${path}|${res.statusCode}`;
      counts.set(key, (counts.get(key) || 0) + 1);
      histogram.count++; histogram.sum += duration;
      bounds.forEach((bound, i) => { if (duration <= bound) histogram.buckets[i]++; });
      log('request', { method: req.method, path, status: res.statusCode, duration_seconds: duration }, res.statusCode >= 500 ? 'error' : res.statusCode >= 400 ? 'warn' : 'info');
    });
    if (req.method !== 'GET') { res.writeHead(405, { 'content-type': 'application/json', allow: 'GET' }); res.end('{"error":"method not allowed"}'); return; }
    if (path === '/metrics') { res.writeHead(200, { 'content-type': 'text/plain; version=0.0.4; charset=utf-8' }); res.end(metrics()); return; }
    res.setHeader('content-type', 'application/json');
    if (path === '/') res.end(JSON.stringify({ message: 'Hello from DevOps Task!', status: 'running', version }));
    else if (path === '/health') { res.statusCode = ready ? 200 : 503; res.end(JSON.stringify({ status: ready ? 'ok' : 'shutting down' })); }
    else { res.statusCode = 404; res.end('{"error":"not found"}'); }
  });
}
if (require.main === module) {
  const port = Number(process.env.PORT || 8080);
  if (!Number.isInteger(port) || port < 1 || port > 65535) throw new Error('PORT must be between 1 and 65535');
  const server = createServer();
  server.listen(port, '0.0.0.0', () => log('listening', { port, version }));
  const shutdown = () => { ready = false; log('shutdown'); server.close(() => process.exit(0)); setTimeout(() => process.exit(1), 10000).unref(); };
  process.once('SIGTERM', shutdown); process.once('SIGINT', shutdown);
}
module.exports = { createServer };
