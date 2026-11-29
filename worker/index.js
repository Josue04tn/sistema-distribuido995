import { setTimeout as delay } from "node:timers/promises";
import amqp from "amqplib";
import { MongoClient, ObjectId } from "mongodb";

function required(name) {
  const value = process.env[name];
  if (!value) throw new Error(`Missing environment variable: ${name}`);
  return value;
}

const maxRetries = 5;
const dbName = required("MONGO_DB");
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
const connection = await amqp.connect({
  hostname: required("RABBITMQ_HOST"),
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
await channel.assertQueue("reviews.dlq", {
  durable: true,
  arguments: { "x-queue-type": "quorum" },
});
await channel.assertQueue("reviews.created", {
  durable: true,
  arguments: {
    "x-queue-type": "quorum",
    "x-delivery-limit": maxRetries,
    "x-dead-letter-exchange": "",
    "x-dead-letter-routing-key": "reviews.dlq",
  },
});
await channel.bindQueue("reviews.created", "catalog.events", "reviews.created");
await channel.prefetch(1);

function parseReview(message) {
  const event = JSON.parse(message.content.toString("utf8"));
  if (!event || event.version !== 1 || !/^[0-9a-f]{24}$/i.test(event.id ?? "")) {
    throw new Error("Invalid review event envelope");
  }
  const review = event.review;
  if (!review || typeof review !== "object" || Array.isArray(review)) {
    throw new Error("Invalid review event payload");
  }
  const { sku, reviewer, rating, comment, createdAt } = review;
  if (
    typeof sku !== "string" || !/^[A-Za-z0-9-]+$/.test(sku) ||
    typeof reviewer !== "string" || reviewer.length < 1 || reviewer.length > 80 ||
    !Number.isInteger(rating) || rating < 1 || rating > 5 ||
    typeof comment !== "string" || comment.length < 1 || comment.length > 1000 ||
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

const { consumerTag } = await channel.consume("reviews.created", async (message) => {
  if (!message) {
    if (!stopping) process.exit(1);
    return;
  }

  let review;
  try {
    review = parseReview(message);
  } catch {
    channel.nack(message, false, false);
    return;
  }

  try {
    await reviews.updateOne({ _id: review.id }, { $setOnInsert: review.document }, { upsert: true });
  } catch (error) {
    console.error("Could not persist review:", error.name);
    const attempts = Number(message.properties.headers?.["x-delivery-count"] ?? 0);
    const retry = attempts < maxRetries;
    if (retry) await delay(Math.min(1000 * 2 ** attempts, 16000));
    if (!stopping) channel.nack(message, false, retry);
    return;
  }
  if (!stopping) channel.ack(message);
});

async function shutdown() {
  if (stopping) return;
  stopping = true;
  try {
    await channel.cancel(consumerTag);
    await connection.close();
  } finally {
    await mongo.close();
  }
}

process.once("SIGTERM", () => void shutdown().catch(() => process.exit(1)));
process.once("SIGINT", () => void shutdown().catch(() => process.exit(1)));
