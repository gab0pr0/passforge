// Servidor de firma OPCIONAL de PassForge.
// Privacidad: NO recibe fotos, imágenes ni datos del pase. La app arma el pase en el iPhone
// y sólo envía manifest.json (huellas SHA-1 de los archivos); el servidor devuelve la firma.
const express = require("express");
const crypto = require("crypto");
const path = require("path");
const { loadCertificates, signManifest, parseManifest } = require("./pkpass");

const env = process.env;
const cfg = {
  passTypeIdentifier: env.PASS_TYPE_ID,      // ej. pass.com.tunombre.passforge
  teamIdentifier: env.TEAM_ID,               // ej. ABCDE12345
  p12Path: env.P12_PATH,
  p12Password: env.P12_PASSWORD,
  certPath: env.CERT_PEM_PATH,
  keyPath: env.KEY_PEM_PATH,
  keyPassword: env.KEY_PASSWORD,
  wwdrPath: env.WWDR_PATH || path.join(__dirname, "certs", "AppleWWDRCAG4.pem"),
};
const API_KEY = env.API_KEY;
const PORT = Number(env.PORT || 8080);

for (const k of ["passTypeIdentifier", "teamIdentifier"]) {
  if (!cfg[k]) { console.error(`Falta la variable de entorno para ${k}. Revisa .env.example`); process.exit(1); }
}
if (!API_KEY || API_KEY.length < 32) {
  console.error("Define API_KEY con al menos 32 caracteres aleatorios (ej. `openssl rand -hex 32`)."); process.exit(1);
}
const certs = loadCertificates(cfg);

const app = express();
app.disable("x-powered-by");
app.set("trust proxy", env.TRUST_PROXY === "1");
// Un manifest ocupa ~1 KB: cualquier cuerpo mayor se rechaza (imposible subir imágenes).
app.use(express.json({ limit: "16kb" }));

// Límite de peticiones por IP (protección ante abusos y fuerza bruta de la API key).
const hits = new Map();
function rateLimit(req, res, next) {
  const now = Date.now(), win = 60_000, max = Number(env.RATE_LIMIT_PER_MIN || 30);
  const list = (hits.get(req.ip) || []).filter((t) => now - t < win);
  list.push(now); hits.set(req.ip, list);
  if (list.length > max) return res.status(429).json({ error: "Demasiadas peticiones" });
  next();
}

function auth(req, res, next) {
  const given = crypto.createHash("sha256").update(req.get("x-api-key") || "").digest();
  const expected = crypto.createHash("sha256").update(API_KEY).digest();
  if (!crypto.timingSafeEqual(given, expected)) return res.status(401).json({ error: "API key inválida" });
  next();
}

app.get("/health", (_req, res) => res.json({ ok: true }));

app.get("/v1/identity", rateLimit, auth, (_req, res) => {
  res.json({ passTypeIdentifier: cfg.passTypeIdentifier, teamIdentifier: cfg.teamIdentifier });
});

app.post("/v1/sign", rateLimit, auth, (req, res) => {
  try {
    const manifest = Buffer.from(String(req.body?.manifest || ""), "base64");
    parseManifest(manifest);
    const signature = signManifest(manifest, certs);
    res.set({ "Content-Type": "application/pkcs7-signature", "Cache-Control": "no-store" });
    res.send(signature);
  } catch (e) {
    res.status(400).json({ error: e.message });
  }
});

app.use((_req, res) => res.status(404).json({ error: "No encontrado" }));
// Errores sin detalles internos (p. ej. cuerpo demasiado grande → 413).
app.use((err, _req, res, _next) => {
  const status = err.status || err.statusCode || 400;
  res.status(status).json({ error: status === 413 ? "Petición demasiado grande: este servidor sólo acepta manifest.json" : "Petición inválida" });
});
app.listen(PORT, () => console.log(`PassForge signer (sólo manifest) escuchando en :${PORT}`));
