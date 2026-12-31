#!/usr/bin/env node
import fs from "node:fs";
import path from "node:path";
import crypto from "node:crypto";

const PERMISSIONS = new Set([
  "voice.registerCommand", "home.registerWidget", "settings.registerField", "models.registerProvider",
  "camera.frames.read", "microphone.audio.capture", "speaker.audio.play",
  "sensors.motion.read", "location.read", "bluetooth.scan", "bluetooth.connect",
  "device.vibration", "device.flashlight", "robot.intent.request", "robot.motion.request",
  "storage.localKnowledge"
]);
const HARDWARE = new Set([
  "camera.capture", "microphone.capture", "speaker.playback",
  "sensors.accelerometer", "sensors.gyroscope", "sensors.magnetometer",
  "location.approximate", "location.precise", "bluetooth.scan", "bluetooth.connect",
  "device.flashlight", "device.vibration", "device.battery.read",
  "security.biometric.prompt", "robot.motion.request", "ui.aura.overlay", "voice.output.control"
]);

function fail(message) { throw new Error(message); }
function readJson(file) {
  try { return JSON.parse(fs.readFileSync(file, "utf8")); }
  catch (error) { fail(`Cannot parse ${file}: ${error.message}`); }
}
function validateManifest(m, root) {
  if (!m || m.schemaVersion !== 1) fail("schemaVersion must equal 1");
  if (typeof m.id !== "string" || !/^[a-z0-9]+(\.[a-z0-9_-]+){2,}$/.test(m.id)) fail("invalid reverse-domain id");
  if (typeof m.name !== "string" || !m.name.trim() || m.name.length > 100) fail("invalid name");
  if (typeof m.version !== "string" || !/^\d+\.\d+\.\d+(?:-[0-9A-Za-z.-]+)?(?:\+[0-9A-Za-z.-]+)?$/.test(m.version)) fail("invalid SemVer");
  if (!m.publisher || typeof m.publisher.id !== "string" || !m.publisher.id.trim() ||
      typeof m.publisher.keyId !== "string" || !/^[A-Za-z0-9._-]{1,64}$/.test(m.publisher.keyId)) fail("invalid publisher identity");
  if (!m.host || typeof m.host.minVersion !== "string" || !/^\d+\.\d+\.\d+$/.test(m.host.minVersion)) fail("host.minVersion is required");
  if (!m.api || typeof m.api.min !== "string" || !/^\d+\.\d+\.\d+$/.test(m.api.min)) fail("api.min is required");
  if (typeof m.entrypoint !== "string" || m.entrypoint.startsWith("/") ||
      m.entrypoint.split("/").some(part => !part || part === "." || part === "..") || m.entrypoint.includes("\\")) fail("unsafe entrypoint");
  if (!fs.existsSync(path.join(root, m.entrypoint))) fail("entrypoint file is missing");
  if (!Array.isArray(m.permissions) || m.permissions.some(p => !PERMISSIONS.has(p))) fail("unknown or missing permissions array");
  if (!m.platforms || !["android", "web", "ios"].every(p => m.platforms[p] && ["full", "partial", "unsupported"].includes(m.platforms[p].support))) fail("platform support must be declared");
  const hw = m.hardware || { required: [], optional: [], useCases: {} };
  if (!Array.isArray(hw.required) || !Array.isArray(hw.optional) || !hw.useCases || typeof hw.useCases !== "object") fail("invalid hardware declaration");
  const declared = [...hw.required, ...hw.optional];
  if (new Set(declared).size !== declared.length || declared.some(cap => !HARDWARE.has(cap))) fail("unknown or duplicate hardware capability");
  for (const cap of declared) if (typeof hw.useCases[cap] !== "string" || !hw.useCases[cap].trim()) fail(`missing hardware use case: ${cap}`);
  if (!m.contributions || typeof m.contributions !== "object") fail("contributions are required");
  if ((m.contributions.models || []).length && !m.permissions.includes("models.registerProvider")) fail("model providers require models.registerProvider permission");
  if ((m.contributions.commands || []).length && !m.permissions.includes("voice.registerCommand")) fail("commands require voice.registerCommand permission");
  if ((m.contributions.settings || []).length && !m.permissions.includes("settings.registerField")) fail("settings require settings.registerField permission");
  if ((m.contributions.home || []).length && !m.permissions.includes("home.registerWidget")) fail("home contributions require home.registerWidget permission");
  const ids = new Set();
  for (const [kind, items] of Object.entries(m.contributions)) {
    if (!["commands", "home", "settings", "context", "models"].includes(kind) || !Array.isArray(items)) fail(`unsupported contribution: ${kind}`);
    for (const item of items) {
      if (!item || typeof item.id !== "string" || !item.id.trim() || ids.has(item.id)) fail("invalid or duplicate contribution id");
      ids.add(item.id);
      const required = kind === "commands" ? ["skill", "phrases"] : kind === "home" ? ["kind", "title", "source"] : kind === "settings" ? ["kind", "label"] : kind === "models" ? ["displayName", "role", "adapter", "runtime", "capabilities", "modelIds"] : ["topics", "description"];
      for (const key of required) if (item[key] == null || (typeof item[key] === "string" && !item[key].trim())) fail(`missing ${key} in ${item.id}`);
      if (kind === "commands" && (!Array.isArray(item.phrases) || !item.phrases.length || item.phrases.some(x => typeof x !== "string" || !x.trim()))) fail("invalid command phrases");
      if (kind === "context" && (!Array.isArray(item.topics) || !item.topics.length || item.topics.some(x => typeof x !== "string" || !x.trim()) || typeof item.description !== "string" || !item.description.trim())) fail("invalid context contribution");
      if (kind === "models") {
        if (!/^[a-z0-9]+(\.[a-z0-9_-]+){2,}$/.test(item.id)) fail("invalid model provider reverse-domain id");
        if (!["general", "knowledge", "training"].includes(item.role)) fail(`invalid model provider role: ${item.id}`);
        if (typeof item.displayName !== "string" || !item.displayName.trim() || item.displayName.length > 100) fail("invalid model provider displayName");
        const adapter = item.adapter, runtime = item.runtime;
        if (!adapter || adapter.kind !== "michael.model-provider" ||
            typeof adapter.protocolVersion !== "string" || !/^1\.\d+\.\d+$/.test(adapter.protocolVersion) ||
            typeof adapter.entrypoint !== "string" || adapter.entrypoint.startsWith("/") ||
            adapter.entrypoint.split("/").some(part => !part || part === "." || part === "..") ||
            adapter.entrypoint.includes("\\") || adapter.entrypoint === m.entrypoint ||
            !fs.existsSync(path.join(root, adapter.entrypoint))) fail(`invalid or missing model adapter entrypoint: ${item.id}`);
        if (!runtime || typeof runtime.engine !== "string" || !/^[a-z0-9][a-z0-9._-]{0,63}$/.test(runtime.engine) ||
            !Array.isArray(runtime.format) || !runtime.format.length ||
            runtime.format.some(x => typeof x !== "string" || !/^[a-z0-9][a-z0-9._-]{0,31}$/.test(x)) ||
            !["on-device", "host-service"].includes(runtime.execution)) fail(`invalid model runtime declaration: ${item.id}`);
        const allowedCapabilities = new Set(["chat.completions", "streaming", "embeddings", "reranking"]);
        if (!Array.isArray(item.capabilities) || !item.capabilities.length ||
            item.capabilities.some(x => !allowedCapabilities.has(x))) fail(`invalid model capabilities: ${item.id}`);
        if (!Array.isArray(item.modelIds) || !item.modelIds.length || item.modelIds.length > 32 ||
            item.modelIds.some(x => typeof x !== "string" || !/^[A-Za-z0-9][A-Za-z0-9._:-]*$/.test(x))) fail(`invalid model IDs: ${item.id}`);
      }
    }
  }
  return m;
}
function walk(root, dir = root, out = []) {
  for (const entry of fs.readdirSync(dir, { withFileTypes: true }).sort((a,b) => a.name.localeCompare(b.name))) {
    if (entry.isSymbolicLink()) fail("symbolic links are not allowed");
    const full = path.join(dir, entry.name);
    if (entry.isDirectory()) walk(root, full, out);
    else if (entry.isFile()) {
      const rel = path.relative(root, full).split(path.sep).join("/");
      if (rel === "checksums.json" || rel === "signature.ed25519") fail("reserved package filename");
      if (/\.(?:dex|jar|so|apk)$/i.test(rel)) fail("native executable payloads are forbidden in mplugin v1");
      out.push({ name: rel, data: fs.readFileSync(full) });
    } else fail("unsupported filesystem entry");
  }
  return out;
}
function crc32(buffer) {
  let crc = 0xffffffff;
  for (const byte of buffer) {
    crc ^= byte;
    for (let i = 0; i < 8; i++) crc = (crc >>> 1) ^ ((crc & 1) ? 0xedb88320 : 0);
  }
  return (crc ^ 0xffffffff) >>> 0;
}
function zipStore(entries) {
  const locals = [], centrals = [];
  let offset = 0;
  for (const entry of entries) {
    const name = Buffer.from(entry.name, "utf8"), data = Buffer.from(entry.data);
    const crc = crc32(data);
    const local = Buffer.alloc(30);
    local.writeUInt32LE(0x04034b50, 0); local.writeUInt16LE(20, 4);
    local.writeUInt16LE(0x0800, 6); local.writeUInt16LE(0, 8);
    local.writeUInt32LE(crc, 14); local.writeUInt32LE(data.length, 18);
    local.writeUInt32LE(data.length, 22); local.writeUInt16LE(name.length, 26);
    locals.push(local, name, data);
    const central = Buffer.alloc(46);
    central.writeUInt32LE(0x02014b50, 0); central.writeUInt16LE(0x0314, 4);
    central.writeUInt16LE(20, 6); central.writeUInt16LE(0x0800, 8);
    central.writeUInt16LE(0, 10); central.writeUInt32LE(crc, 16);
    central.writeUInt32LE(data.length, 20); central.writeUInt32LE(data.length, 24);
    central.writeUInt16LE(name.length, 28); central.writeUInt32LE(0x81a40000, 38);
    central.writeUInt32LE(offset, 42);
    centrals.push(central, name);
    offset += local.length + name.length + data.length;
  }
  const centralSize = centrals.reduce((sum, part) => sum + part.length, 0);
  const end = Buffer.alloc(22);
  end.writeUInt32LE(0x06054b50, 0);
  end.writeUInt16LE(entries.length, 8); end.writeUInt16LE(entries.length, 10);
  end.writeUInt32LE(centralSize, 12); end.writeUInt32LE(offset, 16);
  return Buffer.concat([...locals, ...centrals, end]);
}
function generateKey(privatePath) {
  const passphrase = process.env.MICHAEL_PLUGIN_KEY_PASSPHRASE;
  if (!passphrase || passphrase.length < 16) fail("set MICHAEL_PLUGIN_KEY_PASSPHRASE to a passphrase of at least 16 characters");
  const pair = crypto.generateKeyPairSync("ed25519");
  fs.writeFileSync(privatePath, pair.privateKey.export({
    type: "pkcs8", format: "pem", cipher: "aes-256-cbc", passphrase
  }), { mode: 0o600, flag: "wx" });
  const der = pair.publicKey.export({ type: "spki", format: "der" });
  console.log("Private key saved locally. Do not commit or share it:");
  console.log(path.resolve(privatePath));
  console.log("Public key hex (32 bytes):");
  console.log(der.subarray(-32).toString("hex"));
}
function main() {
  const args = process.argv.slice(2);
  if (args[0] === "--generate-key") {
    if (!args[1]) fail("usage: --generate-key <private-key.pem>");
    generateKey(args[1]); return;
  }
  if (args[0] === "--check") {
    const root = path.resolve(args[1] || "");
    const manifest = validateManifest(readJson(path.join(root, "manifest.json")), root);
    const files = walk(root);
    if (!files.some(file => file.name === manifest.entrypoint)) fail("entrypoint missing from package file set");
    console.log(`Manifest valid: ${manifest.id}@${manifest.version}; ${files.length} source files.`);
    return;
  }
  const [sourceDir, outputFile, privateKeyFile] = args;
  if (!sourceDir || !outputFile || !privateKeyFile) fail("usage: <source-dir> <output.mplugin> <private-key.pem>");
  const root = path.resolve(sourceDir);
  const manifestBytes = fs.readFileSync(path.join(root, "manifest.json"));
  const manifest = validateManifest(JSON.parse(manifestBytes.toString("utf8")), root);
  const files = walk(root);
  if (!files.some(file => file.name === manifest.entrypoint)) fail("entrypoint missing from package file set");
  const checksums = Object.fromEntries(files.sort((a,b) => a.name.localeCompare(b.name)).map(file =>
    [file.name, crypto.createHash("sha256").update(file.data).digest("hex")]
  ));
  const checksumsBytes = Buffer.from(JSON.stringify(checksums, null, 2) + "\n", "utf8");
  const passphrase = process.env.MICHAEL_PLUGIN_KEY_PASSPHRASE;
  if (!passphrase || passphrase.length < 16) fail("set MICHAEL_PLUGIN_KEY_PASSPHRASE to unlock the encrypted publisher key");
  const privateKey = crypto.createPrivateKey({
    key: fs.readFileSync(privateKeyFile),
    passphrase
  });
  if (privateKey.asymmetricKeyType !== "ed25519") fail("publisher private key must be Ed25519");
  const payload = Buffer.concat([manifestBytes, Buffer.from("\n"), checksumsBytes]);
  const signature = crypto.sign(null, payload, privateKey);
  if (signature.length !== 64) fail("unexpected Ed25519 signature length");
  const archive = zipStore([
    ...files,
    { name: "checksums.json", data: checksumsBytes },
    { name: "signature.ed25519", data: signature }
  ]);
  fs.mkdirSync(path.dirname(path.resolve(outputFile)), { recursive: true });
  fs.writeFileSync(outputFile, archive, { flag: "wx" });
  console.log(`Created ${path.resolve(outputFile)}`);
  console.log(`Plugin: ${manifest.id}@${manifest.version}; entries: ${files.length + 2}; bytes: ${archive.length}`);
  console.log("Register the matching publisher public key in Web Lab before installing.");
}
try { main(); }
catch (error) { console.error("mplugin:", error.message); process.exitCode = 1; }
