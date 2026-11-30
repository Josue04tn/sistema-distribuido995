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
    keys: ["store:products:cheapest"]
  }));
  await channel.publish("catalog.events", "catalog.refresh", body, {
    persistent: true,
    contentType: "application/json",
    headers: { "x-qa-tag": "qa-995-refresh" }
  });
  await channel.waitForConfirms();
  console.log("PUBLISHED catalog.refresh para store:products:cheapest");
  await connection.close();
})().catch((error) => { console.error(error); process.exit(1); });
