/* eslint-disable */
// Lists, backs up and (only with explicit plan ids) deletes Safety Plans,
// through the Firestore and Cloud Storage REST APIs.
//
//   node scripts/plan_cleanup.js list
//   node scripts/plan_cleanup.js backup <dir> <planId>...
//   node scripts/plan_cleanup.js delete <backupDir> <planId>...
//
// Uses the signed-in gcloud user's token (never printed). Deletion refuses
// a plan that has no backup in <backupDir> or whose baseline a site uses.
"use strict";
const {execSync} = require("child_process");
const fs = require("fs");
const path = require("path");
const crypto = require("crypto");
const {isDeepStrictEqual} = require("util");

const PROJECT = "jva-safety";
const ORG = "WuRNtRXLWKSFrYVwLt4l";
const BUCKET = "jva-safety.firebasestorage.app";
const DOCS = `https://firestore.googleapis.com/v1/projects/${PROJECT}` +
  "/databases/(default)/documents";
const RESOURCE_PREFIX =
  `projects/${PROJECT}/databases/(default)/documents/`;
const PLANS = `organizations/${ORG}/safety_plans`;

const TOKEN = execSync("gcloud auth print-access-token", {
  encoding: "utf8", stdio: ["ignore", "pipe", "ignore"], shell: true,
}).trim();

async function api(url, opts = {}) {
  const r = await fetch(url, {...opts, headers: {
    Authorization: `Bearer ${TOKEN}`, "Content-Type": "application/json",
    ...(opts.headers ?? {})}});
  if (!r.ok) throw new Error(`${opts.method ?? "GET"} ${r.status}: ` +
    (await r.text()).slice(0, 300));
  return r;
}
const json = async (url, opts) => (await api(url, opts)).json();

// Firestore value -> plain JS.
function plain(v) {
  if (v == null) return null;
  if ("nullValue" in v) return null;
  if ("stringValue" in v) return v.stringValue;
  if ("booleanValue" in v) return v.booleanValue;
  if ("integerValue" in v) return Number(v.integerValue);
  if ("doubleValue" in v) return v.doubleValue;
  if ("timestampValue" in v) return v.timestampValue;
  if ("referenceValue" in v) return v.referenceValue;
  if ("arrayValue" in v) return (v.arrayValue.values ?? []).map(plain);
  if ("mapValue" in v) return fields(v.mapValue.fields);
  return v;
}
function fields(f) {
  const o = {};
  for (const [k, v] of Object.entries(f ?? {})) o[k] = plain(v);
  return o;
}

async function listDocs(collPath) {
  const out = [];
  let page = "";
  do {
    const r = await json(`${DOCS}/${collPath}?pageSize=300` +
      (page ? `&pageToken=${encodeURIComponent(page)}` : "") +
      "&showMissing=true");
    for (const d of r.documents ?? []) out.push(d);
    page = r.nextPageToken;
  } while (page);
  return out;
}
const rel = (name) => {
  if (!name.startsWith(RESOURCE_PREFIX)) {
    throw new Error(`Unexpected Firestore document name: ${name}`);
  }
  return name.slice(RESOURCE_PREFIX.length);
};
const sha256 = (data) =>
  crypto.createHash("sha256").update(data).digest("hex");
const sameStrings = (a, b) => {
  const left = [...a].sort();
  const right = [...b].sort();
  return left.length === right.length &&
    left.every((value, i) => value === right[i]);
};

async function subcollections(docPath) {
  const r = await json(`${DOCS}/${docPath}:listCollectionIds`,
    {method: "POST", body: JSON.stringify({pageSize: 300})});
  return r.collectionIds ?? [];
}

async function getDoc(docPath) {
  const r = await fetch(`${DOCS}/${docPath}`,
    {headers: {Authorization: `Bearer ${TOKEN}`}});
  if (r.status === 404) return null;
  if (!r.ok) throw new Error(`GET ${r.status}`);
  return r.json();
}

async function listFiles(prefix) {
  const out = [];
  let page = "";
  do {
    const r = await json(`https://storage.googleapis.com/storage/v1/b/` +
      `${BUCKET}/o?prefix=${encodeURIComponent(prefix)}` +
      (page ? `&pageToken=${encodeURIComponent(page)}` : ""));
    for (const o of r.items ?? []) out.push(o.name);
    page = r.nextPageToken;
  } while (page);
  return out;
}
const objUrl = (name) => `https://storage.googleapis.com/storage/v1/b/` +
  `${BUCKET}/o/${encodeURIComponent(name)}`;

async function sitesUsing(planId) {
  const sites = await listDocs(`organizations/${ORG}/sites`);
  return sites.map((s) => ({id: rel(s.name).split("/").pop(),
    d: fields(s.fields)}))
    .filter((s) => s.d.activeBaseline && s.d.activeBaseline.planId === planId)
    .map((s) => `${s.id} (${s.d.name ?? ""})`);
}

async function list() {
  const plans = await listDocs(PLANS);
  const rows = [];
  for (const p of plans) {
    const id = rel(p.name).split("/").pop();
    const d = fields(p.fields);
    const vs = [];
    for (const v of await listDocs(`${PLANS}/${id}/versions`)) {
      const vp = rel(v.name);
      const vd = fields(v.fields);
      const items = (await listDocs(`${vp}/items`)).length;
      const runs = (await listDocs(`${vp}/ai_extraction_runs`))
        .map((r) => fields(r.fields));
      vs.push({versionId: vp.split("/").pop(), status: vd.status,
        documents: (vd.documentRevisionIds ?? []).length, items,
        aiRuns: runs.length,
        aiRunsCompleted: runs.filter((r) => r.status === "completed").length});
    }
    const docs = (await listDocs(`${PLANS}/${id}/documents`))
      .map((x) => fields(x.fields));
    rows.push({planId: id, title: d.title ?? d.name ?? null,
      projectId: d.projectId ?? null, createdAt: d.createdAt ?? null,
      synthetic: /synthetic/i.test(JSON.stringify([d, docs])),
      documentTitles: docs.map((x) => x.title ?? x.fileName ?? null),
      versions: vs, storageFiles: (await listFiles(`${PLANS}/${id}/`)).length,
      sitesUsingBaseline: await sitesUsing(id)});
  }
  console.log(JSON.stringify(rows, null, 2));
}

async function dump(docPath, out) {
  out[docPath] = await getDoc(docPath);
  if (out[docPath] == null) throw new Error(`Missing Firestore document: ${docPath}`);
  for (const c of await subcollections(docPath)) {
    for (const d of await listDocs(`${docPath}/${c}`)) {
      await dump(rel(d.name), out);
    }
  }
}

async function backup(dir, ids) {
  for (const id of ids) {
    const out = {};
    await dump(`${PLANS}/${id}`, out);
    const pdir = path.join(dir, id);
    fs.mkdirSync(path.join(pdir, "files"), {recursive: true});
    const manifestPath = path.join(pdir, "manifest.json");
    if (fs.existsSync(manifestPath)) fs.unlinkSync(manifestPath);
    const firestore = Buffer.from(JSON.stringify(out, null, 2));
    fs.writeFileSync(path.join(pdir, "firestore.json"), firestore);
    const files = await listFiles(`${PLANS}/${id}/`);
    const storageFiles = [];
    for (const f of files) {
      const metadata = await json(objUrl(f));
      if (!metadata.generation) {
        throw new Error(`Missing generation for Storage object ${f}`);
      }
      const r = await api(objUrl(f) + `?alt=media&generation=${metadata.generation}`);
      const data = Buffer.from(await r.arrayBuffer());
      const localName = `${sha256(f)}.bin`;
      fs.writeFileSync(path.join(pdir, "files", localName), data);
      storageFiles.push({name: f, generation: metadata.generation,
        metadata, localName, size: data.length, sha256: sha256(data)});
    }
    const manifest = {formatVersion: 1, planId: id,
      documentCount: Object.keys(out).length,
      firestoreSha256: sha256(firestore), storageFiles};
    fs.writeFileSync(manifestPath, JSON.stringify(manifest, null, 2));
    console.log(`backed up ${id}: ${Object.keys(out).length} docs, ` +
      `${files.length} files`);
  }
}

async function collectPaths(docPath, acc, seen = new Set()) {
  if (seen.has(docPath)) throw new Error(`Repeated Firestore path: ${docPath}`);
  seen.add(docPath);
  for (const c of await subcollections(docPath)) {
    for (const d of await listDocs(`${docPath}/${c}`)) {
      await collectPaths(rel(d.name), acc, seen);
    }
  }
  acc.push(docPath); // children first
}

async function del(dir, ids) {
  const operations = [];
  for (const id of ids) {
    const pdir = path.join(dir, id);
    const firestorePath = path.join(pdir, "firestore.json");
    const manifestPath = path.join(pdir, "manifest.json");
    if (!fs.existsSync(firestorePath) || !fs.existsSync(manifestPath)) {
      throw new Error(`No complete backup for ${id} in ${dir}; refusing.`);
    }
    const firestore = fs.readFileSync(firestorePath);
    const snapshot = JSON.parse(firestore.toString("utf8"));
    const manifest = JSON.parse(fs.readFileSync(manifestPath, "utf8"));
    if (manifest.formatVersion !== 1 || manifest.planId !== id ||
        manifest.documentCount !== Object.keys(snapshot).length ||
        manifest.firestoreSha256 !== sha256(firestore) ||
        !Array.isArray(manifest.storageFiles)) {
      throw new Error(`Invalid or incomplete backup for ${id}; refusing.`);
    }
    for (const file of manifest.storageFiles) {
      const backupFile = path.join(pdir, "files", file.localName);
      if (!fs.existsSync(backupFile)) {
        throw new Error(`Missing backed-up Storage object ${file.name}; refusing.`);
      }
      const data = fs.readFileSync(backupFile);
      if (data.length !== file.size || sha256(data) !== file.sha256) {
        throw new Error(`Corrupt backed-up Storage object ${file.name}; refusing.`);
      }
    }
    const using = await sitesUsing(id);
    if (using.length) {
      throw new Error(`${id} is the baseline of ${using.join(", ")}; ` +
        "refusing.");
    }
    const paths = [];
    await collectPaths(`${PLANS}/${id}`, paths);
    if (!sameStrings(paths, Object.keys(snapshot))) {
      throw new Error(`Backup document list does not match ${id}; refusing.`);
    }
    for (const p of paths) {
      const current = await getDoc(p);
      if (!isDeepStrictEqual(current, snapshot[p])) {
        throw new Error(`Firestore document changed since backup: ${p}; refusing.`);
      }
      if (!snapshot[p].updateTime) {
        throw new Error(`Missing Firestore updateTime for ${p}; refusing.`);
      }
    }
    const files = await listFiles(`${PLANS}/${id}/`);
    if (!sameStrings(files, manifest.storageFiles.map((file) => file.name))) {
      throw new Error(`Backup Storage list does not match ${id}; refusing.`);
    }
    for (const file of manifest.storageFiles) {
      const metadata = await json(objUrl(file.name));
      if (metadata.generation !== file.generation) {
        throw new Error(`Storage object changed since backup: ${file.name}; refusing.`);
      }
    }
    operations.push({id, pdir, paths, files: manifest.storageFiles, snapshot});
  }
  for (const operation of operations) {
    for (const file of operation.files) {
      await api(objUrl(file.name) +
        `?ifGenerationMatch=${encodeURIComponent(file.generation)}`,
      {method: "DELETE"});
    }
    for (const p of operation.paths) {
      await api(`${DOCS}/${p}?currentDocument.updateTime=` +
        encodeURIComponent(operation.snapshot[p].updateTime),
      {method: "DELETE"});
    }
    console.log(`deleted ${operation.id}: ${operation.paths.length} docs, ` +
      `${operation.files.length} files`);
  }
}

(async () => {
  const [mode, dir, ...ids] = process.argv.slice(2);
  if (mode === "list") return list();
  if (!dir || ids.length === 0) throw new Error("Give a dir and plan ids.");
  if (mode === "backup") return backup(dir, ids);
  if (mode === "delete") return del(dir, ids);
  throw new Error("mode: list | backup | delete");
})().catch((e) => {
  console.error(e.message);
  process.exit(1);
});
