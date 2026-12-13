// Servidor de firma de PassForge: recibe el diseño desde la app y devuelve un .pkpass firmado.
const express = require("express");
const crypto = require("crypto");
const path = require("path");
const { createPkpass, loadCertificates } = require("./pkpass");

const env = process.env;
const cfg = {
  passTypeIdentifier: env.PASS_TYPE_ID,      // ej. pass.com.tunombre.passforge
  teamIdentifier: env.TEAM_ID,               // ej. ABCDE12345
  p12Path: env.P12_PATH,                     // certificado exportado desde Llavero
  p12Password: env.P12_PASSWORD,
  certPath: env.CERT_PEM_PATH,               // alternativa a .p12
  keyPath: env.KEY_PEM_PATH,
  keyPassword: env.KEY_PASSWORD,
  wwdrPath: env.WWDR_PATH || path.join(__dirname, "certs", "AppleWWDRCAG4.pem"),
};
const API_KEY = env.API_KEY;
const PORT = Number(env.PORT || 8080);

for (const k of ["passTypeIdentifier", "teamIdentifier"]) {
  if (!cfg[k]) { console.error(`Falta la variable de entorno para ${k}. Revisa .env.example`); process.exit(1); }
}
if (!API_KEY || API_KEY.length < 16) {
  console.error("Define API_KEY (mínimo 16 caracteres) para proteger el servidor."); process.exit(1);
}
const certs = loadCertificates(cfg);

const app = express();
app.disable("x-powered-by");
app.use(express.json({ limit: "15mb" }));

app.get("/health", (_req, res) => res.json({ ok: true, passTypeIdentifier: cfg.passTypeIdentifier }));

function auth(req, res, next) {
  const given = Buffer.from(req.get("x-api-key") || "");
  const expected = Buffer.from(API_KEY);
  if (given.length !== expected.length || !crypto.timingSafeEqual(given, expected)) {
    return res.status(401).json({ error: "API key inválida" });
  }
  next();
}

app.post("/v1/passes", auth, async (req, res) => {
  try {
    const buf = await createPkpass(req.body || {}, cfg, certs);
    res.set({
      "Content-Type": "application/vnd.apple.pkpass",
      "Content-Disposition": `attachment; filename="pass.pkpass"`,
      "Cache-Control": "no-store",
    });
    res.send(buf);
  } catch (e) {
    res.status(400).json({ error: e.message });
  }
});

app.listen(PORT, () => console.log(`PassForge signer escuchando en :${PORT}`));
