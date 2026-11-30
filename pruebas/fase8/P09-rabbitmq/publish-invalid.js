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
    id: "invalid-qa995-event",
    review: {}
  }));
  await channel.publish("catalog.events", "reviews.created", body, {
    persistent: true,
    contentType: "application/json",
    headers: { "x-qa-tag": "qa-995-dlq-invalid" }
  });
  await channel.waitForConfirms();
  console.log("PUBLISHED invalid event con x-qa-tag=qa-995-dlq-invalid");
  await connection.close();
})().catch((error) => { console.error(error); process.exit(1); });
