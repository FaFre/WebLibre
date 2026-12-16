// Tests for the page icons content script (#739):
//   node --test packages/flutter_mozilla_components/javascript/page_icons/icons.test.mjs
// The script is loaded from the extension's assets and run with stubs for the
// few page and extension APIs it uses.

import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { fileURLToPath } from "node:url";
import vm from "node:vm";

const SCRIPT = readFileSync(
  fileURLToPath(
    new URL(
      "../../android/src/main/assets/extensions/page_icons/icons.js",
      import.meta.url
    )
  ),
  "utf8"
);

const PAGE = "https://site.example/article";

function link(rel, href, { sizes = [], type = "" } = {}) {
  return { rel, href, sizes, type };
}

/** Runs the script on a page with [links]; [respond] answers its fetches. */
async function run(links, respond) {
  const fetched = [];
  const messages = [];
  const sandbox = {
    document: {
      location: { href: PAGE },
      querySelectorAll(selector) {
        const rel = /^link\[rel="(.*)"\]$/.exec(selector)[1];
        return links.filter(l => l.rel === rel);
      },
    },
    fetch: async (url, init) => {
      fetched.push(url);
      return respond(url, init);
    },
    browser: {
      runtime: {
        sendNativeMessage: (app, message) => messages.push({ app, message }),
      },
    },
    FileReader: class {
      readAsDataURL(blob) {
        blob.arrayBuffer().then(buffer => {
          this.result = `data:${blob.type};base64,${Buffer.from(buffer).toString("base64")}`;
          this.onload();
        });
      }
    },
    Blob,
    URL,
    AbortController,
    setTimeout,
    clearTimeout,
    console,
  };
  vm.runInNewContext(SCRIPT, sandbox);
  await new Promise(resolve => setTimeout(resolve, 50));
  return { fetched, messages };
}

const png = () =>
  new Response(new Uint8Array([0x89, 0x50, 0x4e, 0x47]), {
    headers: { "content-type": "image/png" },
  });

test("fetches the page's link icon and sends it as a data: URL", async () => {
  const { fetched, messages } = await run(
    [link("icon", "https://site.example/i.png", { sizes: ["32x32"] })],
    png
  );

  assert.deepEqual(fetched, ["https://site.example/i.png"]);
  assert.equal(messages.length, 1);
  assert.equal(messages[0].app, "MozacBrowserIcons");
  const { url, icons } = messages[0].message;
  assert.equal(url, PAGE);
  assert.equal(icons.length, 1);
  assert.equal(icons[0].type, "icon");
  assert.equal(icons[0].href, "data:image/png;base64,iVBORw==");
  assert.deepEqual(Array.from(icons[0].sizes), ["32x32"]);
});

// Touch icons are larger than favicons, and this icon also makes home screen
// shortcuts: AC ranked them first too.
test("prefers apple-touch-icon over icon", async () => {
  const { fetched } = await run(
    [
      link("icon", "https://site.example/32.png", { sizes: ["32x32"] }),
      link("icon", "https://site.example/i.svg", { type: "image/svg+xml" }),
      link("apple-touch-icon", "https://site.example/touch.png"),
    ],
    png
  );
  assert.deepEqual(fetched, ["https://site.example/touch.png"]);
});

test("within a relation: SVG, then the largest size up to 256", async () => {
  let { fetched } = await run(
    [
      link("icon", "https://site.example/16.png", { sizes: ["16x16"] }),
      link("icon", "https://site.example/192.png", { sizes: ["192x192"] }),
      link("icon", "https://site.example/512.png", { sizes: ["512x512"] }),
    ],
    png
  );
  assert.deepEqual(fetched, ["https://site.example/192.png"]);

  ({ fetched } = await run(
    [
      link("icon", "https://site.example/192.png", { sizes: ["192x192"] }),
      link("icon", "https://site.example/i.svg", { type: "image/svg+xml" }),
    ],
    png
  ));
  assert.deepEqual(fetched, ["https://site.example/i.svg"]);
});

test("falls back to /favicon.ico when the page names no icon", async () => {
  const { fetched } = await run(
    [link("og:image", "https://site.example/preview.jpg")],
    png
  );
  assert.deepEqual(fetched, ["https://site.example/favicon.ico"]);
});

test("an inline icon is sent without asking for /favicon.ico", async () => {
  // The stub answers a data: URL as Gecko does, from the URL itself.
  const inline = url => fetch(url);
  const base64 = "data:image/png;base64,iVBORw0KGgo=";
  let { fetched, messages } = await run([link("icon", base64)], inline);

  assert.deepEqual(fetched, [base64]);
  assert.equal(messages[0].message.icons[0].href, base64);

  // URL-encoded, as inline SVG icons usually are, it comes out as base64:
  // the only form the app's data: loader reads.
  const svg = "data:image/svg+xml,%3Csvg%20xmlns%3D%22http%3A%2F%2Fwww.w3.org%2F2000%2Fsvg%22%2F%3E";
  ({ fetched, messages } = await run([link("icon", svg)], inline));

  assert.deepEqual(fetched, [svg]);
  const href = messages[0].message.icons[0].href;
  assert.match(href, /^data:image\/svg\+xml;base64,/);
  assert.equal(
    Buffer.from(href.split(",")[1], "base64").toString(),
    '<svg xmlns="http://www.w3.org/2000/svg"/>'
  );
});

test("a blocked or failed request sends nothing and is not retried", async () => {
  let result = await run(
    [link("icon", "https://site.example/i.png")],
    () => Promise.reject(new TypeError("NetworkError"))
  );
  assert.deepEqual(result.fetched, ["https://site.example/i.png"]);
  assert.equal(result.messages.length, 0);

  result = await run(
    [link("icon", "https://site.example/i.png")],
    () => new Response("nope", { status: 404 })
  );
  assert.equal(result.fetched.length, 1);
  assert.equal(result.messages.length, 0);
});

test("an icon over 1 MB is dropped", async () => {
  const { fetched, messages } = await run(
    [link("icon", "https://site.example/huge.png")],
    () => new Response(new Uint8Array(1024 * 1024 + 1))
  );
  assert.equal(fetched.length, 1);
  assert.equal(messages.length, 0);
});

test("a type that is no image is named as one for the app's loader", async () => {
  const { messages } = await run(
    [],
    () =>
      new Response(new Uint8Array([0, 0, 1, 0]), {
        headers: { "content-type": "text/plain" },
      })
  );
  assert.match(messages[0].message.icons[0].href, /^data:image\/x-icon;base64,/);
});
