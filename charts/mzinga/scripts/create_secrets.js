// Creates the Secrets of the bundled MongoDB, RabbitMQ and Kestra, only when they are missing.
// SECRETS: JSON list of { name, kind, ... }. Values are never logged.
const crypto = require("crypto");
const fs = require("fs");
const https = require("https");

const dir = "/var/run/secrets/kubernetes.io/serviceaccount/";
const namespace = fs.readFileSync(dir + "namespace", "utf8").trim();
const password = () => crypto.randomBytes(24).toString("hex");

const contents = {
  "mongodb-root": () => ({ username: "root", password: password(), keyfile: crypto.randomBytes(564).toString("base64") }),
  "mongodb-app": ({ database }) => ({ username: "mzinga", password: password(), database }),
  rabbitmq: ({ host }) => {
    const secret = password();
    return { username: "mzinga", password: secret, url: `amqp://mzinga:${secret}@${host}:5672` };
  },
  // Kestra asks for at least one capital letter and one digit.
  kestra: ({ username }) => ({
    username,
    password: `K1${password()}`,
    "postgres-password": password(),
    "mzinga-api-key": `mzk_${crypto.randomBytes(32).toString("base64url")}`,
    // Tokens that a run receives are stored encrypted with it.
    "encryption-key": crypto.randomBytes(32).toString("base64"),
  }),
  // Filled later by Mzinga.
  empty: () => ({}),
};

const create = (secret) =>
  new Promise((resolve, reject) => {
    const body = JSON.stringify({
      apiVersion: "v1",
      kind: "Secret",
      metadata: { name: secret.name },
      type: "Opaque",
      stringData: contents[secret.kind](secret),
    });
    const request = https.request(
      {
        host: process.env.KUBERNETES_SERVICE_HOST,
        port: process.env.KUBERNETES_SERVICE_PORT,
        method: "POST",
        path: `/api/v1/namespaces/${namespace}/secrets`,
        ca: fs.readFileSync(dir + "ca.crt"),
        timeout: 10000,
        headers: {
          Authorization: `Bearer ${fs.readFileSync(dir + "token", "utf8").trim()}`,
          "Content-Type": "application/json",
          "Content-Length": Buffer.byteLength(body),
        },
      },
      (response) => {
        response.resume();
        response.on("end", () => {
          const { statusCode } = response;
          if (statusCode !== 201 && statusCode !== 409) {
            return reject(new Error(`${secret.name}: HTTP ${statusCode}`));
          }
          console.log(`${secret.name}: ${statusCode === 201 ? "created" : "already there, unchanged"}`);
          resolve();
        });
      },
    );
    request.on("timeout", () => request.destroy(new Error("Kubernetes API timeout")));
    request.on("error", reject);
    request.end(body);
  });

(async () => {
  for (const secret of JSON.parse(process.env.SECRETS)) await create(secret);
})().catch((error) => {
  console.error(error.message);
  process.exit(1);
});
