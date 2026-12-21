import { test } from "node:test";
import assert from "node:assert/strict";
import { createServer } from "node:http";
import { mkdtemp, mkdir, readFile, rm, writeFile } from "node:fs/promises";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { fileURLToPath } from "node:url";
import { execFile } from "node:child_process";
import { promisify } from "node:util";

const exec = promisify(execFile);
const script = fileURLToPath(new URL("gallery.js", import.meta.url));

test("gallery follows listing pages, filters objects and escapes HTML attributes", async (t) => {
  const dir = await mkdtemp(join(tmpdir(), "floci-gallery-"));
  t.after(() => rm(dir, { recursive: true, force: true }));
  await mkdir(join(dir, "photos"));
  await writeFile(join(dir, "photos", "sample.PNG"), "image data");
  await writeFile(join(dir, "photos", "notes.txt"), "not an image");
  const requests = [];
  const server = createServer((req, res) => {
    const url = new URL(req.url, "http://localhost");
    requests.push([req.method, url.pathname, url.searchParams.get("continuation-token")]);
    req.resume();
    if (req.method === "PUT") {
      res.writeHead(200, { ETag: '"test"' }).end();
      return;
    }
    res.setHeader("Content-Type", "application/xml");
    const second = url.searchParams.has("continuation-token");
    res.end(`<ListBucketResult xmlns="http://s3.amazonaws.com/doc/2006-03-01/">
      <IsTruncated>${!second}</IsTruncated>
      ${second ? "" : "<NextContinuationToken>page2</NextContinuationToken>"}
      <Contents><Key>${second ? "last.webp" : "a&amp;&quot;&lt;b&gt;.png"}</Key></Contents>
      <Contents><Key>notes.txt</Key></Contents>
    </ListBucketResult>`);
  });
  await new Promise((resolve) => server.listen(0, "127.0.0.1", resolve));
  t.after(() => new Promise((resolve) => server.close(resolve)));
  await exec(process.execPath, [script, "photos"], {
    cwd: dir,
    env: { ...process.env, AWS_ENDPOINT_URL: `http://127.0.0.1:${server.address().port}` },
  });
  const html = await readFile(join(dir, "gallery.html"), "utf8");
  assert.match(html, /2 image\(s\)/);
  assert.match(html, /alt="a&amp;&quot;&lt;b&gt;\.png"/);
  assert.match(html, /alt="last.webp"/);
  assert.doesNotMatch(html, /notes\.txt/);
  assert.deepEqual(requests.filter(([method]) => method === "PUT").map(([, path]) => path),
    ["/photo-gallery/", "/photo-gallery/sample.PNG"]);
  assert.deepEqual(requests.filter(([method]) => method === "GET").map(([, , token]) => token),
    [null, "page2"]);
});
