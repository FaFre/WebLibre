/* This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at http://mozilla.org/MPL/2.0/. */

/*
 * WebLibre's copy of Android Components' browser-icons content script
 * (#739). AC's script only reports the icon links of a page, and AC then
 * downloads one natively, without a tab: on the general route and with the
 * normal tabs' cookies, whatever tab the page is in.
 *
 * This script fetches the icon itself. A content script's request carries the
 * page's origin attributes, so it takes the page's route and cookie jar. The
 * bytes go to the app as a data: URL, in AC's message format, and the app
 * decodes them without any network access or cache.
 *
 * One request per page: the best link icon, or /favicon.ico when the page
 * names none. An inline (data:image/) icon is read from its URL, with no
 * request. A failed or blocked request (an ad blocker, a blocked route) means
 * no icon: there is no second try, and no other request path.
 *
 * Raise the manifest version with every change: Gecko keeps an installed
 * built-in extension whose version matches.
 */

"use strict";

const MAX_BYTES = 1024 * 1024;
const TIMEOUT_MS = 10000;

/**
 * The link relations used, best first; social preview images are not. Touch
 * icons lead, as in AC: they are larger than favicons.
 */
const RELS = [
  "apple-touch-icon",
  "apple-touch-icon-precomposed",
  "apple-touch-icon image_src",
  "icon",
  "shortcut icon",
  "fluid-icon",
];

/** The largest square size a link declares, 0 for "any" or none. */
function declaredSize(link) {
  let best = 0;
  for (const token of Array.from(link.sizes || [])) {
    const match = /^(\d+)x(\d+)$/i.exec(token);
    if (match) {
      best = Math.max(best, Math.min(Number(match[1]), Number(match[2])));
    }
  }
  return best;
}

/**
 * The icon to fetch: within the best relation present, a scalable icon,
 * then the largest declared size up to 256 px, then the first.
 */
function chooseIcon() {
  for (const rel of RELS) {
    // An inline image counts, as it did for AC's loader: fetching a data: URL
    // reads the URL itself and sends no request.
    const links = Array.from(
      document.querySelectorAll('link[rel="' + rel + '"]')
    ).filter(link => /^(https?:|data:image\/)/i.test(link.href));
    if (links.length === 0) {
      continue;
    }

    const scalable = links.find(
      link => (link.type || "").toLowerCase() === "image/svg+xml"
    );
    if (scalable) {
      return { type: rel, link: scalable };
    }

    let chosen = links[0];
    let chosenSize = declaredSize(chosen);
    for (const link of links) {
      const size = declaredSize(link);
      if (size <= 256 && size > chosenSize) {
        chosen = link;
        chosenSize = size;
      }
    }
    return { type: rel, link: chosen };
  }
  return null;
}

/** The body of [response], or null when it is over MAX_BYTES. */
async function readCapped(response) {
  const declared = Number(response.headers.get("content-length"));
  if (declared > MAX_BYTES) {
    return null;
  }

  const reader = response.body.getReader();
  const chunks = [];
  let length = 0;
  for (;;) {
    const { done, value } = await reader.read();
    if (done) {
      break;
    }
    length += value.byteLength;
    if (length > MAX_BYTES) {
      await reader.cancel();
      return null;
    }
    chunks.push(value);
  }
  return chunks;
}

function toDataUrl(blob) {
  return new Promise((resolve, reject) => {
    const reader = new FileReader();
    reader.onload = () => resolve(reader.result);
    reader.onerror = () => reject(reader.error);
    reader.readAsDataURL(blob);
  });
}

async function loadIcon() {
  const chosen = chooseIcon();
  const icon = chosen
    ? {
        type: chosen.type,
        href: chosen.link.href,
        sizes: Array.from(chosen.link.sizes || []),
        mimeType: chosen.link.type || "",
      }
    : {
        type: "icon",
        href: new URL("/favicon.ico", document.location.href).href,
        sizes: [],
        mimeType: "",
      };

  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), TIMEOUT_MS);
  try {
    const response = await fetch(icon.href, { signal: controller.signal });
    if (!response.ok) {
      return;
    }

    const chunks = await readCapped(response);
    if (!chunks || chunks.length === 0) {
      return;
    }

    // The app's loader takes only data:image/ URLs; the decoders read the
    // bytes, whatever type is named.
    const served = (response.headers.get("content-type") || "")
      .split(";")[0]
      .trim()
      .toLowerCase();
    const type = /^image\/[\w.+-]+$/.test(served) ? served : "image/x-icon";
    const dataUrl = await toDataUrl(new Blob(chunks, { type }));

    browser.runtime.sendNativeMessage("MozacBrowserIcons", {
      url: document.location.href,
      icons: [
        {
          type: icon.type,
          href: dataUrl,
          sizes: icon.sizes,
          mimeType: type,
        },
      ],
    });
  } catch (e) {
    // Failed, blocked or timed out: no icon.
  } finally {
    clearTimeout(timer);
  }
}

loadIcon();
