// Checks where worker.js redirects, without deploying it: node worker/test.js
import assert from "node:assert/strict";

import worker from "./worker.js";

const ARCHIVE = "https://packages.omakasui.org";
const RELEASES = "https://github.com/omakasui/omakasui-packages/releases/download";

const redirects = [
  [
    "/pool/fzf-0.76.0/fzf_0.76.0-1+trixie_amd64.deb",
    `${RELEASES}/fzf-0.76.0/fzf_0.76.0-1+trixie_amd64.deb`,
  ],
  [
    "/pool/yaru-theme-25.04.1-0ubuntu1/yaru-theme-gtk_25.04.1-0ubuntu1-1%2btrixie_all.deb",
    `${RELEASES}/yaru-theme-25.04.1-0ubuntu1/yaru-theme-gtk_25.04.1-0ubuntu1-1%2btrixie_all.deb`,
  ],
  [
    "/omakasui-archive-keyring/trixie.deb",
    `${RELEASES}/omakasui-archive-keyring-1.2.1/keyring_1.2.1_all.deb`,
  ],
];

const passed = [
  "/",
  "/dists/noble/InRelease",
  "/index/packages.tsv",
];

// GitHub Pages: only trixie has an index, and it lists the keyring.
globalThis.fetch = async (input) => {
  const { pathname } = new URL(input.url ?? input);

  if (pathname === "/dists/trixie/main/binary-amd64/Packages") {
    return new Response(
      "Package: fzf\nFilename: pool/x-1/y.deb\n\n" +
        "Package: omakasui-archive-keyring\n" +
        "Filename: pool/omakasui-archive-keyring-1.2.1/keyring_1.2.1_all.deb\n\n",
    );
  }

  const found = passed.includes(pathname);
  return new Response(found ? "page" : "missing", { status: found ? 200 : 404 });
};

for (const [path, expected] of redirects) {
  const response = await worker.fetch(new Request(ARCHIVE + path));
  assert.equal(response.status, 302, path);
  assert.equal(response.headers.get("location"), expected, path);
}

for (const path of passed) {
  const response = await worker.fetch(new Request(ARCHIVE + path));
  assert.equal(await response.text(), "page", path);
}

const unknownSuite = await worker.fetch(new Request(`${ARCHIVE}/omakasui-archive-keyring/sid.deb`));
assert.equal(unknownSuite.status, 404);

console.log("worker: ok");
