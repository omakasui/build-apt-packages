// Serves a checkout of the archive branch as packages.omakasui.org does: the real
// Worker in front of static files. The release downloads it redirects to come
// from a local folder that mirrors github.com. Prints every requested path.
//
//   node scripts/test/archive-server.mjs <site dir> <github dir> <port file>
import { readFile, writeFile } from "node:fs/promises";
import { createServer } from "node:http";
import { join } from "node:path";

import worker from "../../worker/worker.js";

const [siteDir, githubDir, portFile] = process.argv.slice(2);

async function fileResponse(root, pathname) {
  try {
    return new Response(await readFile(join(root, decodeURIComponent(pathname))));
  } catch {
    return new Response("Not found\n", { status: 404 });
  }
}

// The Worker fetches from GitHub Pages, which here is the checkout.
globalThis.fetch = async (input) => {
  return fileResponse(siteDir, new URL(input.url ?? input).pathname);
};

const server = createServer(async (request, reply) => {
  console.log(request.url);

  const origin = `http://${request.headers.host}`;
  let response;
  if (request.url.startsWith("/github/")) {
    response = await fileResponse(githubDir, request.url.replace("/github/", "/"));
  } else {
    response = await worker.fetch(new Request(origin + request.url, { method: request.method }));
  }

  const headers = Object.fromEntries(response.headers);
  if (headers.location) {
    headers.location = headers.location.replace("https://github.com/", `${origin}/github/`);
  }

  const body = Buffer.from(await response.arrayBuffer());
  headers["content-length"] = body.length;
  reply.writeHead(response.status, headers);
  reply.end(body);
});

server.listen(0, "127.0.0.1", () => {
  return writeFile(portFile, String(server.address().port));
});
