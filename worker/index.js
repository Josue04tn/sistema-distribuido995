import { setTimeout as delay } from "node:timers/promises";
import amqp from "amqplib";
import { MongoClient } from "mongodb";
import { createSentinel } from "redis";
import mysql from "mysql2/promise";
import { context, propagation, trace } from "@opentelemetry/api";

import { parseCacheInvalidationEvent, parseReviewEvent } from "./events.js";

function required(name) {
  const value = process.env[name];
  if (!value) throw new Error(`Missing environment variable: ${name}`);
  return value;
}

const tracer = trace.getTracer("catalog-worker");
const maxRetries = 5;
const dbName = required("MONGO_DB");
const cacheKey = process.env.CATALOG_CACHE_KEY || "store:products:cheapest";

const mongo = new MongoClient(
  `mongodb://${required("MONGO_HOSTS")}/${encodeURIComponent(dbName)}`,
  {
    auth: {
      username: required("MONGO_USER"),
      password: required("MONGO_PASSWORD"),
    },
    authSource: required("MONGO_AUTH_SOURCE"),
    replicaSet: required("MONGO_REPLICA_SET"),
  },
);
await mongo.connect();
const reviews = mongo.db(dbName).collection("product_reviews");

const redis = createSentinel({
  name: required("REDIS_MASTER_NAME"),
  nodeClientOptions: { password: process.env.REDIS_PASSWORD },
  sentinelClientOptions: { password: process.env.REDIS_SENTINEL_PASSWORD },
  sentinelRootNodes: required("REDIS_SENTINELS")
    .split(",")
    .map((endpoint) => {
      const [host, port] = endpoint.trim().split(":");
      return { host, port: Number(port || 26379) };
    }),
});
await redis.connect();

// Used only by catalog.refresh. In the 6 GB profile this is one small pool.
const pool = mysql.createPool({
  host: required("DB_HOST"),
  port: Number(process.env.DB_PORT || 3306),
  database: required("DB_NAME"),
  user: required("DB_USER"),
  password: required("DB_PASSWORD"),
  connectionLimit: 2,
  waitForConnections: true,
});

const connection = await amqp.connect({
  hostname: required("RABBITMQ_HOST"),
  port: Number(process.env.RABBITMQ_PORT || 5672),
  username: required("RABBITMQ_USERNAME"),
  password: required("RABBITMQ_PASSWORD"),
});
const channel = await connection.createChannel();
let stopping = false;
for (const transport of [connection, channel]) {
  transport.on("error", (error) => console.error(error.message));
  transport.on("close", () => {
    if (!stopping) process.exit(1);
  });
}

await channel.assertExchange("catalog.events", "topic", { durable: true });

async function assertWorkQueue(name, dlq) {
  await channel.assertQueue(dlq, {
    durable: true,
    arguments: { "x-queue-type": "quorum" },
  });
  await channel.assertQueue(name, {
    durable: true,
    arguments: {
      "x-queue-type": "quorum",
      "x-delivery-limit": maxRetries,
      "x-dead-letter-exchange": "",
      "x-dead-letter-routing-key": dlq,
    },
  });
}

await assertWorkQueue("reviews.created", "reviews.dlq");
await assertWorkQueue("catalog.changed", "catalog.dlq");
await assertWorkQueue("catalog.refresh", "catalog.dlq");

await channel.bindQueue("reviews.created", "catalog.events", "reviews.created");
await channel.bindQueue("catalog.changed", "catalog.events", "catalog.changed");
await channel.bindQueue("catalog.refresh", "catalog.events", "catalog.refresh");
await channel.prefetch(1);

async function handleReview(message) {
  const review = parseReviewEvent(message.content);
  // Upsert on the event id makes redelivery idempotent (Phase 3).
  await reviews.updateOne(
    { _id: review.id },
    { $setOnInsert: review.document },
    { upsert: true },
  );
}

async function handleCacheInvalidation(message) {
  // Never delete arbitrary keys coming from a message.
  for (const key of parseCacheInvalidationEvent(message.content)) {
    await redis.del(key);
  }
}

async function handleCacheRefresh() {
  // A single worker repopulates the cache so concurrent misses never
  // stampede MariaDB (Phase 3, use case 3).
  const [products] = await pool.execute(
    "SELECT id, sku, name, description, price FROM products ORDER BY price ASC, id ASC LIMIT 10",
  );
  await redis.set(cacheKey, JSON.stringify(products), { EX: 60 });
}

const handlers = {
  "reviews.created": handleReview,
  "catalog.changed": handleCacheInvalidation,
  "catalog.refresh": handleCacheRefresh,
};

async function processMessage(message, queue) {
  if (!message) {
    if (!stopping) process.exit(1);
    return;
  }

  let ack = true;
  try {
    // Continue the trace started by the API through RabbitMQ headers.
    const parent = propagation.extract(
      context.active(),
      message.properties.headers || {},
    );
    await tracer.startActiveSpan(
      `worker.${queue}`,
      { context: parent },
      async (span) => {
        span.setAttribute("messaging.system", "rabbitmq");
        span.setAttribute("messaging.destination.name", queue);
        try {
          await handlers[queue](message);
        } finally {
          span.end();
        }
      },
    );
  } catch (error) {
    console.error(`${queue} failed:`, error.name, error.message);
    const attempts = Number(message.properties.headers?.["x-delivery-count"] ?? 0);
    const retry = attempts < maxRetries;
    if (retry) await delay(Math.min(1000 * 2 ** attempts, 16000));
    ack = retry;
  }

  if (!stopping) {
    if (ack) channel.ack(message);
    else channel.nack(message, false, false);
  }
}

const consumerTags = [];
for (const queue of Object.keys(handlers)) {
  const { consumerTag } = await channel.consume(queue, (message) => {
    void processMessage(message, queue);
  });
  consumerTags.push(consumerTag);
}
console.log(`catalog-worker consuming: ${Object.keys(handlers).join(", ")}`);

async function shutdown() {
  if (stopping) return;
  stopping = true;
  try {
    for (const tag of consumerTags) await channel.cancel(tag);
    await channel.close();
    await connection.close();
  } finally {
    await Promise.all([mongo.close(), redis.quit(), pool.end()]);
    await globalThis.__otelSdk?.shutdown();
  }
}

process.once("SIGTERM", () => void shutdown().catch(() => process.exit(1)));
process.once("SIGINT", () => void shutdown().catch(() => process.exit(1)));
