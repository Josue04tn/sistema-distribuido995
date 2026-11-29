import { createServer } from "node:http";
import { MongoClient } from "mongodb";
import mysql from "mysql2/promise";
import { createSentinel } from "redis";

const required = (name) => {
  const value = process.env[name];
  if (!value) {
    throw new Error(`Missing required environment variable: ${name}`);
  }
  return value;
};

// ==========================================
// CONEXIÓN A MARIADB
// ==========================================

const pool = mysql.createPool({
  host: required("DB_HOST"),
  port: Number(process.env.DB_PORT || 3306),
  database: required("DB_NAME"),
  user: required("DB_USER"),
  password: required("DB_PASSWORD"),

  waitForConnections: true,
  connectionLimit: 10,
  queueLimit: 50,
});

// ==========================================
// CONEXIÓN A MONGODB
// ==========================================

const mongoHosts = required("MONGO_HOSTS");

const mongo = new MongoClient(
  `mongodb://${mongoHosts}/${encodeURIComponent(required("MONGO_DB"))}`,
  {
    auth: {
      username: required("MONGO_USER"),
      password: required("MONGO_PASSWORD"),
    },
    authSource: required("MONGO_AUTH_SOURCE"),
    replicaSet: required("MONGO_REPLICA_SET"),
  }
);

// ==========================================
// CONEXIÓN A REDIS SENTINEL
// ==========================================

const redis = createSentinel({
  name: required("REDIS_MASTER_NAME"),
  nodeClientOptions: { password: process.env.REDIS_PASSWORD },
  sentinelClientOptions: { password: process.env.REDIS_SENTINEL_PASSWORD },
  sentinelRootNodes: required("REDIS_SENTINELS")
    .split(",")
    .map((endpoint) => {
      const [host, port] = endpoint.trim().split(":");
      return {
        host,
        port: Number(port || 26379)
      };
    }),
});

redis.on("error", (error) => {
  console.error("Redis Sentinel error:", error);
});

// ==========================================
// MANEJO DE ERRORES HTTP
// ==========================================

class HttpError extends Error {
  constructor(statusCode, message, trace) {
    super(message);
    this.statusCode = statusCode;
    this.trace = trace;
  }
}

// ==========================================
// LECTURA DE SOLICITUDES JSON
// ==========================================

const readJsonBody = async (request) => {
  const chunks = [];
  let size = 0;

  for await (const chunk of request) {
    size += chunk.length;

    if (size > 16_384) {
      throw new HttpError(413, "Request body is too large");
    }

    chunks.push(chunk);
  }

  try {
    return JSON.parse(Buffer.concat(chunks).toString("utf8"));
  } catch {
    throw new HttpError(400, "Request body must be valid JSON");
  }
};

// ==========================================
// RESPUESTAS JSON
// ==========================================

const sendJson = (response, statusCode, payload, trace = []) => {
  response.writeHead(statusCode, {
    "content-type": "application/json; charset=utf-8",
    "x-request-trace": trace.join(" -> "),
  });

  response.end(JSON.stringify(payload));
};

// ==========================================
// INICIO DE LA APLICACIÓN
// ==========================================

const start = async () => {
  await Promise.all([
    mongo.connect(),
    redis.connect()
  ]);

  const reviews = mongo
    .db(required("MONGO_DB"))
    .collection("product_reviews");

  const productsCacheKey = "store:products:cheapest";

  const server = createServer((request, response) => {

    const trace = [
      request.headers["x-presentation-lb"] || "presentation-lb-unknown",
      request.headers["x-web-node"] || "web-node-unknown",
      request.headers["x-application-lb"] || "application-lb-unknown",
      process.env.APPLICATION_NODE || "app-node-unknown",
    ];

    void (async () => {

      const pathname = new URL(
        request.url,
        "http://localhost"
      ).pathname;

      // ==========================================
      // FASE 0 - LIVENESS PROBE
      // ==========================================

      if (request.method === "GET" && pathname === "/healthz") {

        sendJson(response, 200, {
          status: "ok",
          service: "store-catalog-api"
        }, trace);

        return;
      }

      // ==========================================
      // FASE 0 - READINESS PROBE
      // ==========================================

      if (request.method === "GET" && pathname === "/readyz") {

        let timeout;

        try {

          await Promise.race([
            Promise.all([
              pool.query("SELECT 1"),
              mongo.db().command({ ping: 1 }),
              redis.ping()
            ]),

            new Promise((_, reject) => {
              timeout = setTimeout(
                () => reject(new Error("Readiness timeout")),
                3000
              );
            })
          ]);

          sendJson(response, 200, {
            status: "ready",
            dependencies: {
              mariadb: "ok",
              mongodb: "ok",
              redis: "ok"
            }
          }, trace);

        } catch (error) {

          sendJson(response, 503, {
            status: "not ready"
          }, trace);

        } finally {

          clearTimeout(timeout);

        }

        return;
      }

      // ==========================================
      // ENDPOINT ORIGINAL DE SALUD
      // Compatibilidad con el parcial anterior
      // ==========================================

      if (request.method === "GET" && pathname === "/health") {

        await Promise.all([
          pool.query("SELECT 1"),
          mongo.db().command({ ping: 1 }),
          redis.ping()
        ]);

        sendJson(response, 200, {
          status: "ok"
        }, [...trace, "galera1", "mongodb", "redis"]);

        return;
      }

      // ==========================================
      // ENDPOINT PRINCIPAL
      // ==========================================

      if (request.method === "GET" && pathname === "/") {

        sendJson(response, 200, {
          service: "store-catalog-api",
          products: "/products/cheapest",
          reviews: "/products/{sku}/reviews",
        }, trace);

        return;
      }

      // ==========================================
      // CONSULTA DE PRODUCTOS
      // ==========================================

      if (
        request.method === "GET" &&
        pathname === "/products/cheapest"
      ) {

        trace.push("redis");

        const cached = await redis.get(productsCacheKey);

        if (cached) {

          trace.push("cache hit");

          sendJson(
            response,
            200,
            JSON.parse(cached),
            trace
          );

          return;
        }

        trace[trace.length - 1] = "redis (cache miss)";
        trace.push("galera1");

        const [products] = await pool.execute(
          "SELECT id, sku, name, description, price FROM products ORDER BY price ASC, id ASC LIMIT 10"
        );

        trace.push("redis (cache write)");

        await redis.set(
          productsCacheKey,
          JSON.stringify(products),
          { EX: 60 }
        );

        sendJson(response, 200, products, trace);

        return;
      }

      // ==========================================
      // LIMPIEZA DE CACHÉ
      // ==========================================

      if (
        request.method === "POST" &&
        pathname === "/cache/clear"
      ) {

        const removed = await redis.del(productsCacheKey);

        sendJson(
          response,
          200,
          {
            cacheKey: productsCacheKey,
            cacheEntryRemoved: removed === 1
          },
          [...trace, "redis (delete catalog cache)"]
        );

        return;
      }

      // ==========================================
      // CONSULTA DE RESEÑAS
      // ==========================================

      const reviewMatch = pathname.match(
        /^\/products\/([A-Za-z0-9-]+)\/reviews$/
      );

      if (reviewMatch && request.method === "GET") {

        const productSku = reviewMatch[1];

        const productReviews = await reviews
          .find({ sku: productSku })
          .sort({ createdAt: -1 })
          .limit(50)
          .project({
            _id: 0,
            reviewer: 1,
            rating: 1,
            comment: 1,
            createdAt: 1
          })
          .toArray();

        sendJson(
          response,
          200,
          {
            sku: productSku,
            reviews: productReviews
          },
          [...trace, "mongodb"]
        );

        return;
      }

      // ==========================================
      // REGISTRO DE RESEÑAS
      // ==========================================

      if (reviewMatch && request.method === "POST") {

        if (
          !request.headers["content-type"]?.includes("application/json")
        ) {
          throw new HttpError(
            415,
            "Content-Type must be application/json"
          );
        }

        const body = await readJsonBody(request);

        if (
          body === null ||
          typeof body !== "object" ||
          Array.isArray(body)
        ) {
          throw new HttpError(
            400,
            "Request body must be a JSON object"
          );
        }

        const reviewer =
          typeof body.reviewer === "string"
            ? body.reviewer.trim()
            : "";

        const comment =
          typeof body.comment === "string"
            ? body.comment.trim()
            : "";

        if (
          reviewer.length < 1 ||
          reviewer.length > 80 ||
          !Number.isInteger(body.rating) ||
          body.rating < 1 ||
          body.rating > 5 ||
          comment.length < 1 ||
          comment.length > 1000
        ) {

          throw new HttpError(
            400,
            "Provide reviewer, rating (1-5), and comment within the allowed lengths"
          );
        }

        trace.push("galera1 (product lookup)");

        const [matches] = await pool.execute(
          "SELECT 1 FROM products WHERE sku = ? LIMIT 1",
          [reviewMatch[1]]
        );

        if (matches.length === 0) {
          throw new HttpError(
            404,
            "Product not found",
            trace
          );
        }

        const review = {
          sku: reviewMatch[1],
          reviewer,
          rating: body.rating,
          comment,
          createdAt: new Date(),
        };

        const result = await reviews.insertOne(review);

        sendJson(
          response,
          201,
          {
            id: result.insertedId.toString(),
            ...review
          },
          [...trace, "mongodb (insert review)"]
        );

        return;
      }

      // ==========================================
      // RUTA NO ENCONTRADA
      // ==========================================

      sendJson(
        response,
        404,
        { error: "Not found" },
        trace
      );

    })().catch((error) => {

      if (!(error instanceof HttpError)) {
        console.error("Request failed:", error);
      }

      if (response.headersSent) {
        response.destroy();
        return;
      }

      sendJson(
        response,
        error instanceof HttpError
          ? error.statusCode
          : 503,

        {
          error: error instanceof HttpError
            ? error.message
            : "Service temporarily unavailable"
        },

        error instanceof HttpError && error.trace
          ? error.trace
          : trace
      );

    });

  });

  // ==========================================
  // SERVIDOR HTTP
  // ==========================================

  server.listen(Number(process.env.PORT || 8080), "0.0.0.0", () => {
    console.log(`Store catalog API listening on port ${process.env.PORT || 8080}`);
  });

  // ==========================================
  // APAGADO CONTROLADO
  // ==========================================

  const shutdown = () => {

    server.close(() => {

      void Promise.all([
        pool.end(),
        mongo.close(),
        redis.quit()
      ]).then(() => process.exit(0));

    });

  };

  process.on("SIGINT", shutdown);
  process.on("SIGTERM", shutdown);

};

// ==========================================
// EJECUCIÓN DE LA APLICACIÓN
// ==========================================

start().catch((error) => {

  console.error("Application startup failed:", error);

  process.exitCode = 1;

});