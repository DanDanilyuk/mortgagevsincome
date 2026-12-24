// Guards the service worker's precache lists against drift: a module app.js imports but the
// SW doesn't precache (or a CDN <script> it doesn't know about) silently breaks offline boot.
// Also runs the worker itself through an update, to check what is left for an offline visit.
import { describe, it } from 'node:test';
import assert from 'node:assert/strict';
import { existsSync, readFileSync, readdirSync } from 'node:fs';
import vm from 'node:vm';

const root = new URL('../../', import.meta.url);
const read = path => readFileSync(new URL(path, root), 'utf8');

const sw = read('sw.js');
const html = read('index.html');

const arrayLiteral = name => {
  const match = sw.match(new RegExp(`const ${name} = \\[([\\s\\S]*?)\\];`));
  assert.ok(match, `${name} not found in sw.js`);
  return [...match[1].matchAll(/'([^']+)'/g)].map(m => m[1]);
};

const shellAssets = arrayLiteral('SHELL_ASSETS');
const cdnAssets = arrayLiteral('CDN_ASSETS');
const scriptSrcs = [...html.matchAll(/<script[^>]*\ssrc="([^"]+)"/g)].map(m => m[1]);

describe('service worker precache', () => {
  it('includes every module under modules/', () => {
    readdirSync(new URL('modules/', root))
      .filter(f => f.endsWith('.js'))
      .forEach(f => assert.ok(shellAssets.includes(`/modules/${f}`), `sw.js SHELL_ASSETS is missing /modules/${f}`));
  });

  it('only lists modules that exist', () => {
    const modules = readdirSync(new URL('modules/', root));
    shellAssets
      .filter(a => a.startsWith('/modules/'))
      .forEach(a => assert.ok(modules.includes(a.slice('/modules/'.length)), `${a} does not exist`));
  });

  it('includes the page shell and every local script', () => {
    ['/', '/styles.css'].forEach(a => assert.ok(shellAssets.includes(a), `missing ${a}`));
    scriptSrcs
      .filter(src => !/^https?:/.test(src))
      .forEach(src => assert.ok(shellAssets.includes(`/${src.replace(/^\//, '')}`), `missing /${src}`));
  });

  it('matches the CDN scripts in index.html exactly', () => {
    const cdnScripts = scriptSrcs.filter(src => /^https?:/.test(src));
    assert.deepEqual([...cdnAssets].sort(), [...cdnScripts].sort());
  });
});

const ORIGIN = 'https://site.test';
const hrefOf = request => new URL(request.url ?? request, ORIGIN).href;

// Node's Request has no page to resolve '/styles.css' against.
class SiteRequest extends Request {
  constructor(url, init) { super(new URL(url, ORIGIN), init); }
}

// Runs sw.js the way a browser does, with Cache Storage and the network in memory. The network
// serves the files in this repo, so a listed file that doesn't exist is a 404 here too.
const openBrowser = () => {
  const stores = new Map();
  const broken = new Set();
  let offline = false;
  let active = null;

  const fetchFile = async request => {
    if (offline) throw new TypeError('Failed to fetch');
    const { origin, pathname, href } = new URL(hrefOf(request));
    const file = pathname === '/' ? 'index.html' : pathname.slice(1);
    const found = origin !== ORIGIN || existsSync(new URL(file, root));
    return new Response(href, { status: broken.has(href) ? 503 : found ? 200 : 404 });
  };

  const caches = {
    open: async name => {
      if (!stores.has(name)) stores.set(name, new Map());
      const store = stores.get(name);
      return {
        put: async (request, response) => { store.set(hrefOf(request), response); },
        // Like the real one: keeps every response, or none of them if one failed.
        addAll: async requests => {
          const responses = await Promise.all(requests.map(fetchFile));
          if (responses.some(r => !r.ok)) throw new TypeError('Request failed');
          requests.forEach((request, i) => store.set(hrefOf(request), responses[i]));
        },
      };
    },
    keys: async () => [...stores.keys()],
    delete: async name => stores.delete(name),
    match: async request => [...stores.values()].map(s => s.get(hrefOf(request))).find(Boolean),
  };

  const dispatch = async (worker, type, request) => {
    const work = [];
    let response;
    worker[type]({ request, waitUntil: p => work.push(p), respondWith: p => { response = p; } });
    const result = await response;
    await Promise.all(work);
    return result;
  };

  return {
    breakFile: url => broken.add(hrefOf(url)),
    // A worker whose install fails is thrown away, and the one already running stays in charge.
    update: async version => {
      const worker = {};
      vm.runInNewContext(sw.replace(/CACHE_VERSION = '[^']+'/, `CACHE_VERSION = '${version}'`), {
        self: {
          addEventListener: (type, handler) => { worker[type] = handler; },
          skipWaiting: () => {},
          clients: { claim: () => {} },
          location: new URL(ORIGIN),
        },
        caches, fetch: fetchFile, Request: SiteRequest, Response, URL,
      });
      try {
        await dispatch(worker, 'install');
      } catch {
        return;
      }
      await dispatch(worker, 'activate');
      active = worker;
    },
    cacheNames: () => [...stores.keys()],
    filesMissingOffline: async () => {
      offline = true;
      const missing = [];
      for (const url of [...shellAssets, ...cdnAssets]) {
        const response = await dispatch(active, 'fetch', new SiteRequest(url)).catch(() => null);
        if (!response?.ok) missing.push(url);
      }
      return missing;
    },
  };
};

describe('service worker update', () => {
  it('replaces the old cache and serves every file offline', async () => {
    const browser = openBrowser();
    await browser.update('old');
    await browser.update('new');
    assert.deepEqual(browser.cacheNames(), ['shell-new']);
    assert.deepEqual(await browser.filesMissingOffline(), []);
  });

  ['/modules/view.js', cdnAssets[0]].forEach(file => {
    it(`still serves every file offline when ${file} failed to download`, async () => {
      const browser = openBrowser();
      await browser.update('old');
      browser.breakFile(file);
      await browser.update('new');
      assert.deepEqual(await browser.filesMissingOffline(), []);
    });
  });
});
