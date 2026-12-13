// Generación y firma de archivos .pkpass (Apple Wallet) sin dependencias nativas.
const crypto = require("crypto");
const fs = require("fs");
const forge = require("node-forge");
const JSZip = require("jszip");

const STYLES = ["generic", "storeCard", "eventTicket", "boardingPass", "coupon"];
const SECTIONS = ["headerFields", "primaryFields", "secondaryFields", "auxiliaryFields", "backFields"];
const BARCODE_FORMATS = {
  qr: "PKBarcodeFormatQR",
  pdf417: "PKBarcodeFormatPDF417",
  aztec: "PKBarcodeFormatAztec",
  code128: "PKBarcodeFormatCode128",
};
const TRANSIT = ["PKTransitTypeAir", "PKTransitTypeBoat", "PKTransitTypeBus", "PKTransitTypeGeneric", "PKTransitTypeTrain"];
const IMAGE_NAMES = ["icon", "logo", "strip", "thumbnail", "background", "footer"];
const IMAGE_FILE_RE = new RegExp(`^(${IMAGE_NAMES.join("|")})(@[23]x)?\\.png$`);
const MAX_IMAGE_BYTES = 2 * 1024 * 1024;

function loadCertificates(cfg) {
  let signerCert, signerKey;
  if (cfg.p12Path) {
    const p12Der = fs.readFileSync(cfg.p12Path).toString("binary");
    const p12 = forge.pkcs12.pkcs12FromAsn1(forge.asn1.fromDer(p12Der), cfg.p12Password || "");
    const certBag = p12.getBags({ bagType: forge.pki.oids.certBag })[forge.pki.oids.certBag];
    const keyBag =
      p12.getBags({ bagType: forge.pki.oids.pkcs8ShroudedKeyBag })[forge.pki.oids.pkcs8ShroudedKeyBag] ||
      p12.getBags({ bagType: forge.pki.oids.keyBag })[forge.pki.oids.keyBag];
    if (!certBag?.length || !keyBag?.length) throw new Error("El .p12 no contiene certificado y clave privada");
    signerCert = certBag[0].cert;
    signerKey = keyBag[0].key;
  } else {
    signerCert = forge.pki.certificateFromPem(fs.readFileSync(cfg.certPath, "utf8"));
    const keyPem = fs.readFileSync(cfg.keyPath, "utf8");
    signerKey = cfg.keyPassword
      ? forge.pki.decryptRsaPrivateKey(keyPem, cfg.keyPassword)
      : forge.pki.privateKeyFromPem(keyPem);
  }
  const wwdr = forge.pki.certificateFromPem(fs.readFileSync(cfg.wwdrPath, "utf8"));
  return { signerCert, signerKey, wwdr };
}

function str(v, max = 500) {
  if (v === undefined || v === null) return undefined;
  return String(v).slice(0, max);
}

function hexToRgb(hex) {
  const m = /^#?([0-9a-f]{6})$/i.exec(hex || "");
  if (!m) return undefined;
  const n = parseInt(m[1], 16);
  return `rgb(${(n >> 16) & 255}, ${(n >> 8) & 255}, ${n & 255})`;
}

/** Convierte la petición de la app en un pass.json válido. */
function buildPassJson(req, cfg) {
  const style = STYLES.includes(req.style) ? req.style : "generic";
  const body = {};
  let keyCounter = 0;
  for (const section of SECTIONS) {
    const list = Array.isArray(req.fields?.[section]) ? req.fields[section] : [];
    body[section] = list.slice(0, 20).map((f) => {
      const field = {
        key: `${section}_${keyCounter++}`,
        label: str(f.label, 100) || "",
        value: str(f.value, section === "backFields" ? 4000 : 300) || "",
      };
      if (["left", "center", "right", "natural"].includes(f.alignment)) {
        field.textAlignment = `PKTextAlignment${f.alignment[0].toUpperCase()}${f.alignment.slice(1)}`;
      }
      if (section === "backFields") field.dataDetectorTypes = [
        "PKDataDetectorTypePhoneNumber", "PKDataDetectorTypeLink", "PKDataDetectorTypeAddress", "PKDataDetectorTypeCalendarEvent",
      ];
      return field;
    });
  }
  if (style === "boardingPass") {
    body.transitType = TRANSIT.includes(req.transitType) ? req.transitType : "PKTransitTypeGeneric";
  }

  const pass = {
    formatVersion: 1,
    passTypeIdentifier: cfg.passTypeIdentifier,
    teamIdentifier: cfg.teamIdentifier,
    serialNumber: str(req.serialNumber, 100) || crypto.randomUUID(),
    organizationName: str(req.organizationName, 100) || "PassForge",
    description: str(req.description, 200) || "Pase",
    [style]: body,
  };
  if (req.logoText) pass.logoText = str(req.logoText, 60);
  const bg = hexToRgb(req.backgroundColor), fg = hexToRgb(req.foregroundColor), lb = hexToRgb(req.labelColor);
  if (bg) pass.backgroundColor = bg;
  if (fg) pass.foregroundColor = fg;
  if (lb) pass.labelColor = lb;

  if (req.barcode?.message && BARCODE_FORMATS[req.barcode.format]) {
    const bc = {
      format: BARCODE_FORMATS[req.barcode.format],
      message: str(req.barcode.message, 2000),
      messageEncoding: "iso-8859-1",
    };
    if (req.barcode.altText) bc.altText = str(req.barcode.altText, 100);
    pass.barcodes = [bc];
    // Compatibilidad con iOS antiguos (no admiten Code128 en "barcode")
    if (bc.format !== BARCODE_FORMATS.code128) pass.barcode = bc;
  }
  if (req.relevantDate && !isNaN(Date.parse(req.relevantDate))) pass.relevantDate = new Date(req.relevantDate).toISOString();
  if (req.expirationDate && !isNaN(Date.parse(req.expirationDate))) pass.expirationDate = new Date(req.expirationDate).toISOString();
  if (Array.isArray(req.locations)) {
    const locs = req.locations
      .filter((l) => Number.isFinite(l.latitude) && Number.isFinite(l.longitude))
      .slice(0, 10)
      .map((l) => ({ latitude: l.latitude, longitude: l.longitude, ...(l.relevantText ? { relevantText: str(l.relevantText, 100) } : {}) }));
    if (locs.length) pass.locations = locs;
  }
  if (req.sharingProhibited) pass.sharingProhibited = true;
  if (req.suppressStripShine) pass.suppressStripShine = true;
  return pass;
}

function signManifest(manifestBuffer, certs) {
  const p7 = forge.pkcs7.createSignedData();
  p7.content = forge.util.createBuffer(manifestBuffer.toString("binary"));
  p7.addCertificate(certs.signerCert);
  p7.addCertificate(certs.wwdr);
  p7.addSigner({
    key: certs.signerKey,
    certificate: certs.signerCert,
    digestAlgorithm: forge.pki.oids.sha256,
    authenticatedAttributes: [
      { type: forge.pki.oids.contentType, value: forge.pki.oids.data },
      { type: forge.pki.oids.messageDigest },
      { type: forge.pki.oids.signingTime, value: new Date() },
    ],
  });
  p7.sign({ detached: true });
  return Buffer.from(forge.asn1.toDer(p7.toAsn1()).getBytes(), "binary");
}

/** Crea el .pkpass (Buffer) a partir de la petición de la app. */
async function createPkpass(req, cfg, certs) {
  const files = {};
  files["pass.json"] = Buffer.from(JSON.stringify(buildPassJson(req, cfg)), "utf8");

  for (const [name, b64] of Object.entries(req.images || {})) {
    if (!IMAGE_FILE_RE.test(name) || typeof b64 !== "string") continue;
    const buf = Buffer.from(b64, "base64");
    if (buf.length > MAX_IMAGE_BYTES) throw new Error(`Imagen demasiado grande: ${name}`);
    if (buf.subarray(0, 8).toString("hex") !== "89504e470d0a1a0a") throw new Error(`${name} no es un PNG`);
    files[name] = buf;
  }
  if (!files["icon.png"]) throw new Error("Falta icon.png (obligatorio)");

  const manifest = {};
  for (const [name, buf] of Object.entries(files)) {
    manifest[name] = crypto.createHash("sha1").update(buf).digest("hex");
  }
  const manifestBuf = Buffer.from(JSON.stringify(manifest), "utf8");
  files["manifest.json"] = manifestBuf;
  files["signature"] = signManifest(manifestBuf, certs);

  const zip = new JSZip();
  for (const [name, buf] of Object.entries(files)) zip.file(name, buf);
  return zip.generateAsync({ type: "nodebuffer", compression: "DEFLATE" });
}

const MANIFEST_FILE_RE = /^(pass\.json|(icon|logo|strip|thumbnail|background|footer|artwork|primaryLogo)(@[23]x)?\.png)$/;

/** Valida que el manifest sólo contenga huellas SHA-1 de archivos de un pase (nunca contenido). */
function parseManifest(buf) {
  let m;
  try { m = JSON.parse(buf.toString("utf8")); } catch { throw new Error("manifest.json no es JSON válido"); }
  if (!m || typeof m !== "object" || Array.isArray(m)) throw new Error("manifest.json debe ser un objeto");
  const entries = Object.entries(m);
  if (entries.length === 0 || entries.length > 40) throw new Error("manifest.json con número de archivos inválido");
  for (const [name, hash] of entries) {
    if (!MANIFEST_FILE_RE.test(name)) throw new Error(`Archivo no permitido en el manifest: ${name}`);
    if (typeof hash !== "string" || !/^[0-9a-f]{40}$/.test(hash)) throw new Error(`Huella inválida para ${name}`);
  }
  if (!m["pass.json"] || !m["icon.png"]) throw new Error("El manifest debe incluir pass.json e icon.png");
  return m;
}

module.exports = { createPkpass, buildPassJson, loadCertificates, signManifest, parseManifest };
