// Loaded with `node --import` into every Node process of a test, the OpenSpec
// backend included (NODE_OPTIONS is inherited): an attempt to reach the
// network is appended to the file named by FIREFLY_NETWORK_LOG and refused.
// The refusal raises instead of failing quietly, so a telemetry path can
// never pass unnoticed. Connections to loopback and to Unix sockets are left
// alone: a local server is not the network. Without FIREFLY_NETWORK_LOG
// nothing is intercepted.
import fs from 'node:fs';
import http from 'node:http';
import https from 'node:https';
import net from 'node:net';
import dns from 'node:dns';

const log = process.env.FIREFLY_NETWORK_LOG;
if (log) {
  const loopback = host => /^(?:localhost|127\.\d+\.\d+\.\d+|::1|\[::1\])$/.test(String(host));
  const target = (how, host, port) => `${how} ${host ?? ''}${port ? `:${port}` : ''}`;
  const refuse = what => {
    try {
      fs.appendFileSync(log, `${process.argv.slice(1).join(' ')}\t${what}\n`);
    } catch {
      // The log itself is best effort.
    }
    const error = new Error(`network refused by the test: ${what}`);
    error.code = 'ENETUNREACH';
    throw error;
  };

  const originalFetch = globalThis.fetch;
  globalThis.fetch = function (input, options) {
    const url = input instanceof Request ? input.url : String(input);
    if (/^https?:/i.test(url) && !loopback(new URL(url).hostname)) refuse(target('fetch', url));
    return Reflect.apply(originalFetch, this, [input, options]);
  };

  // http.request and https.request take a URL, or options that name a host.
  for (const [name, module] of [['http', http], ['https', https]]) {
    for (const method of ['request', 'get']) {
      const original = module[method];
      module[method] = function (options, ...rest) {
        const named = typeof options === 'string' || options instanceof URL ? new URL(options) : options ?? {};
        const host = named.hostname ?? named.host;
        if (!loopback(host)) refuse(target(`${name}.${method}`, host ?? named.path, named.port));
        return Reflect.apply(original, this, [options, ...rest]);
      };
    }
  }

  // Every TCP connection ends here, whatever asked for it.
  const connect = net.Socket.prototype.connect;
  net.Socket.prototype.connect = function (...args) {
    const first = Array.isArray(args[0]) ? args[0][0] : args[0];
    if (first && typeof first === 'object' && !first.path) {
      if (!loopback(first.host)) refuse(target('net.connect', first.host, first.port));
    } else if (typeof first === 'number' && !loopback(args[1])) {
      refuse(target('net.connect', args[1], first));
    }
    return Reflect.apply(connect, this, args);
  };

  const lookup = dns.lookup;
  dns.lookup = function (hostname, ...rest) {
    if (!loopback(hostname)) refuse(target('dns.lookup', hostname));
    return Reflect.apply(lookup, this, [hostname, ...rest]);
  };
}
