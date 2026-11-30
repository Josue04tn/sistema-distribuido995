import assert from "node:assert/strict";
import test from "node:test";

import {
  CATALOG_CACHE_KEY_PREFIX,
  parseCacheInvalidationEvent,
  parseReviewEvent,
} from "../events.js";

const envelope = (review) =>
  Buffer.from(
    JSON.stringify({
      version: 1,
      id: "65b000000000000000000001",
      occurredAt: "2026-01-01T00:00:00.000Z",
      review,
    }),
  );

const validReview = {
  sku: "ST-001",
  reviewer: "Taylor",
  rating: 5,
  comment: "Great bag.",
  createdAt: "2026-01-01T00:00:00.000Z",
};

test("accepts a valid review event", () => {
  const parsed = parseReviewEvent(envelope(validReview));
  assert.equal(parsed.id.toHexString(), "65b000000000000000000001");
  assert.equal(parsed.document.sku, "ST-001");
  assert.equal(parsed.document.createdAt.toISOString(), validReview.createdAt);
});

test("rejects invalid review fields and versions", () => {
  assert.throws(() => parseReviewEvent(envelope({ ...validReview, rating: 6 })), /Invalid review fields/);
  assert.throws(() => parseReviewEvent(envelope({ ...validReview, sku: "../etc/passwd" })), /Invalid review fields/);
  assert.throws(
    () => parseReviewEvent(Buffer.from(JSON.stringify({ version: 99, id: "x", review: validReview }))),
    /Invalid review event envelope/,
  );
});

test("accepts only scoped cache keys", () => {
  assert.deepEqual(
    parseCacheInvalidationEvent(Buffer.from(JSON.stringify({ version: 1, keys: ["store:products:cheapest"] }))),
    ["store:products:cheapest"],
  );
  assert.throws(
    () => parseCacheInvalidationEvent(Buffer.from(JSON.stringify({ version: 1, keys: ["other:*"] }))),
    /outside the application namespace/,
  );
  assert.equal(CATALOG_CACHE_KEY_PREFIX, "store:");
});
