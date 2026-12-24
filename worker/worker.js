/**
 * packages.omakasui.org: GitHub Pages serves the archive's metadata, the releases
 * its .deb files. This redirects the pool paths of Packages to the assets.
 */

const REPO = "omakasui/omakasui-packages";
const KEYRING = "omakasui-archive-keyring";

// Release asset URL of a request path, or null: /pool/<tag>/<file>.
function releaseAsset(pathname) {
  const match = pathname.match(/^\/pool\/([^/]+)\/([^/]+)$/);
  if (!match) {
    return null;
  }

  const [, tag, file] = match;
  return `https://github.com/${REPO}/releases/download/${tag}/${file}`;
}

// Path of the stable keyring of a suite.
async function keyringPath(origin, suite) {
  const index = `${origin}/dists/${suite}/main/binary-amd64/Packages`;
  const response = await fetch(index, { cf: { cacheTtl: 300 } });
  if (!response.ok) {
    return null;
  }

  const stanzas = (await response.text()).split("\n\n");
  const keyring = stanzas.find((stanza) => {
    return stanza.startsWith(`Package: ${KEYRING}\n`);
  });
  const filename = keyring?.match(/^Filename: (.+)$/m)?.[1];

  return filename ? `/${filename}` : null;
}

export default {
  async fetch(request) {
    if (request.method !== "GET" && request.method !== "HEAD") {
      return fetch(request);
    }

    const url = new URL(request.url);
    let pathname = url.pathname;

    // The address the installers download first: /<keyring>/<suite>.deb.
    const bootstrap = pathname.match(new RegExp(`^/${KEYRING}/([a-z]+)\\.deb$`));
    if (bootstrap) {
      pathname = await keyringPath(url.origin, bootstrap[1]);
      if (!pathname) {
        return new Response("Not found\n", { status: 404 });
      }
    }

    const asset = releaseAsset(pathname);
    if (asset) {
      return Response.redirect(asset, 302);
    }

    return fetch(request);
  },
};
