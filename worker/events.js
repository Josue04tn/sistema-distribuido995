import { ObjectId } from "mongodb";

export const CATALOG_CACHE_KEY_PREFIX = "store:";
export const EVENT_VERSION = 1;

const skuPattern = /^[A-Za-z0-9-]+$/;
const objectIdPattern = /^[0-9a-f]{24}$/i;

/** Validate and normalize a `reviews.created` envelope. */
export function parseReviewEvent(message) {
  const event = JSON.parse(message.toString("utf8"));
  if (!event || event.version !== EVENT_VERSION || !objectIdPattern.test(event.id ?? "")) {
    throw new Error("Invalid review event envelope");
  }

  const review = event.review;
  if (!review || typeof review !== "object" || Array.isArray(review)) {
    throw new Error("Invalid review event payload");
  }

  const { sku, reviewer, rating, comment, createdAt } = review;
  if (
    typeof sku !== "string" ||
    !skuPattern.test(sku) ||
    typeof reviewer !== "string" ||
    reviewer.length < 1 ||
    reviewer.length > 80 ||
    !Number.isInteger(rating) ||
    rating < 1 ||
    rating > 5 ||
    typeof comment !== "string" ||
    comment.length < 1 ||
    comment.length > 1000 ||
    typeof createdAt !== "string"
  ) {
    throw new Error("Invalid review fields");
  }

  const timestamp = new Date(createdAt);
  if (Number.isNaN(timestamp.getTime())) {
    throw new Error("Invalid review creation timestamp");
  }

  return {
    id: new ObjectId(event.id),
    document: { sku, reviewer, rating, comment, createdAt: timestamp },
  };
}

/** Validate a `catalog.changed` envelope and return only scoped cache keys. */
export function parseCacheInvalidationEvent(message) {
  const event = JSON.parse(message.toString("utf8"));
  if (!event || event.version !== EVENT_VERSION || !Array.isArray(event.keys)) {
    throw new Error("Invalid catalog.changed event");
  }

  for (const key of event.keys) {
    if (typeof key !== "string" || !key.startsWith(CATALOG_CACHE_KEY_PREFIX)) {
      throw new Error("Cache key outside the application namespace");
    }
  }

  return event.keys;
}
