import assert from "node:assert/strict";
import fs from "node:fs";
import { syncBuiltinESMExports } from "node:module";
import { test } from "node:test";
import { fileURLToPath } from "node:url";

const file = fileURLToPath(new URL("./counter.json", import.meta.url));
const contents = fs.readFileSync(file);

function upload(t, size) {
  const argv = process.argv;
  t.after(() => {
    process.argv = argv;
    t.mock.restoreAll();
    syncBuiltinESMExports();
  });
  process.argv = [process.execPath, "r2_put.mjs", file, "https://example.invalid/upload"];
  const { statSync, readSync } = fs;
  t.mock.method(fs, "statSync", (path, ...args) =>
    path === file ? { size } : statSync(path, ...args));
  t.mock.method(fs, "readSync", (fd, buf, pos, len, offset) =>
    readSync(fd, buf, pos, Math.min(17, len), offset));
  syncBuiltinESMExports();

  const requests = [];
  t.mock.method(globalThis, "fetch", async (url, options) => {
    requests.push({ url, ...options });
    return Response.json({ uploadId: "fixture", partNumber: 1 });
  });
  const log = t.mock.method(console, "log", () => {});
  const result = import(`../scripts/r2_put.mjs?size=${size}`);
  return { result, requests, log };
}

test("early EOF prevents a single PUT and success message", async (t) => {
  const { result, requests, log } = upload(t, contents.length + 1);
  await assert.rejects(result, /unexpected EOF/i);
  assert.equal(requests.length, 0);
  assert.equal(log.mock.callCount(), 0);
});

test("early EOF prevents multipart completion", async (t) => {
  const { result, requests, log } = upload(t, 32 * 1024 * 1024 + 1);
  await assert.rejects(result, /unexpected EOF/i);
  assert.deepEqual(requests.map((r) => r.method), ["POST"]);
  assert.match(requests[0].url, /mpu=create$/);
  assert.equal(log.mock.callCount(), 0);
});

test("short reads combine into one complete PUT", async (t) => {
  const { result, requests, log } = upload(t, contents.length);
  await result;
  assert.equal(requests.length, 1);
  assert.equal(requests[0].method, "PUT");
  assert.deepEqual(requests[0].body, contents);
  assert.match(log.mock.calls[0].arguments[0], /^Uploaded /);
});
