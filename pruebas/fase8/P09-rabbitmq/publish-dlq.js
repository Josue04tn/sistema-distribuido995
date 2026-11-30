const amqp = require("amqplib");
(async () => {
  const connection = await amqp.connect({
    hostname: process.env.RABBITMQ_HOST,
    port: Number(process.env.RABBITMQ_PORT || 5672),
    username: process.env.RABBITMQ_USERNAME,
    password: process.env.RABBITMQ_PASSWORD,
  });
  const channel = await connection.createConfirmChannel();
  const body = Buffer.from(JSON.stringify({
    version: 1,
    id: "64b995aa11cc22dd33ee4455",
    review: {
      sku: "ST-001",
      reviewer: "QA-995-DLQ-SEED",
      rating: 3,
      comment: "Semilla identificable para probar replay desde DLQ",
      createdAt: new Date().toISOString()
    }
  }));
  await channel.sendToQueue("reviews.dlq", body, {
    persistent: true,
    contentType: "application/json",
    headers: { "x-qa-tag": "qa-995-dlq-seed" }
  });
  await channel.waitForConfirms();
  console.log("SEEDED reviews.dlq con x-qa-tag=qa-995-dlq-seed");
  await connection.close();
})().catch((error) => { console.error(error); process.exit(1); });
