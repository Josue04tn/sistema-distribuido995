const amqp = require("amqplib");
(async () => {
  const connection = await amqp.connect({
    hostname: process.env.RABBITMQ_HOST,
    port: Number(process.env.RABBITMQ_PORT || 5672),
    username: process.env.RABBITMQ_USERNAME,
    password: process.env.RABBITMQ_PASSWORD,
  });
  const channel = await connection.createConfirmChannel();
  const message = await channel.get("reviews.dlq", { noAck: false });
  if (!message) {
    console.log("NO_MESSAGE_IN_DLQ");
    await connection.close();
    return;
  }
  console.log("DLQ_MESSAGE recibido: " + message.content.toString());
  const corrected = Buffer.from(JSON.stringify({
    version: 1,
    id: "64b995aa11cc22dd33ee4455",
    review: {
      sku: "ST-001",
      reviewer: "QA-995-DLQ-REPLAY",
      rating: 4,
      comment: "Replay corregido de mensaje dead-lettered - Tarea 995",
      createdAt: new Date().toISOString()
    }
  }));
  await channel.publish("catalog.events", "reviews.created", corrected, {
    persistent: true,
    contentType: "application/json",
    headers: { "x-qa-tag": "qa-995-dlq-replay" }
  });
  await channel.waitForConfirms();
  channel.ack(message);
  console.log("REPLAY publicado a catalog.events/reviews.created y DLQ acknowledge");
  await connection.close();
})().catch((error) => { console.error(error); process.exit(1); });
