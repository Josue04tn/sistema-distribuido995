import assert from "node:assert/strict";
import { readFile } from "node:fs/promises";
import test from "node:test";

const root = new URL("../", import.meta.url);

test("API exposes liveness and readiness endpoints", async () => {
  const source = await readFile(new URL("index.js", root), "utf8");
  assert.match(source, /\/healthz/);
  assert.match(source, /\/readyz/);
});

test("API publishes reviews and invalidation events with confirms", async () => {
  const source = await readFile(new URL("index.js", root), "utf8");
  assert.match(source, /catalog\.events/);
  assert.match(source, /reviews\.created/);
  assert.match(source, /catalog\.changed/);
  assert.match(source, /waitForConfirms/);
});

test("container image runs as non-root with OTel bootstrap", async () => {
  const dockerfile = await readFile(new URL("Dockerfile", root), "utf8");
  assert.match(dockerfile, /USER node/);
  assert.match(dockerfile, /instrumentation\.cjs/);
  assert.match(dockerfile, /COPY --chown=node:node database/);
});
