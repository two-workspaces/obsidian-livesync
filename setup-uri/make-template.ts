// Maintainer tool, not used at runtime. Regenerates settings.template.json, the plain
// settings the plugin's own Setup URI generator encrypts, with placeholders where the
// deploy's values go. railway-setup-uri.script fills them in and encrypts at boot with
// CouchDB's bundled Erlang, so the image needs no JavaScript runtime.
//   deno run --allow-env --allow-write=. --minimum-dependency-age=0 make-template.ts
// generate_setup_uri.ts and livesync-commonlib.ts are copied unchanged from
// vrtmrz/obsidian-livesync utils/setup (MIT); bump them together from upstream.
import { generateSetupURI } from "./generate_setup_uri.ts";
import { decodeSettingsFromSetupURI } from "./livesync-commonlib.ts";

const KEY = "0123456789abcdef".repeat(4);
const marks: Record<string, string> = {
  LIVESYNC_HOST: "https://railway-host.invalid",
  LIVESYNC_USER: "railwayuserxx",
  LIVESYNC_PASS: "railwaypassxx",
  LIVESYNC_DB: "railwaydbxx",
  LIVESYNC_PASSPHRASE: "railwaye2exx",
};
const names: Record<string, string> = {
  LIVESYNC_HOST: "@@HOST@@", LIVESYNC_USER: "@@USER@@", LIVESYNC_PASS: "@@PASS@@",
  LIVESYNC_DB: "@@DB@@", LIVESYNC_PASSPHRASE: "@@E2E@@",
};
const g = await generateSetupURI({
  remote_type: "couchdb", ...marks, uri_passphrase: "railway-template-maker",
  uri_mode: "persistent", id_recovery_code: `sls-id-v1:${KEY}`,
});
const decoded = await decodeSettingsFromSetupURI(g.setupURI, "railway-template-maker");
const settings = JSON.parse(typeof decoded === "string" ? decoded : JSON.stringify(decoded.value ?? decoded));
// The remote profile: its id and name, and the connection string with the encoded values.
const [rid] = Object.keys(settings.remoteConfigurations);
const remote = settings.remoteConfigurations[rid];
if (remote.uri !== `sls+https://${marks.LIVESYNC_USER}:${marks.LIVESYNC_PASS}@railway-host.invalid/?db=${marks.LIVESYNC_DB}`) {
  throw new Error(`unexpected connection string: ${remote.uri}`);
}
settings.remoteConfigurations = {
  "@@REMOTEID@@": { ...remote, id: "@@REMOTEID@@", name: "CouchDB @@DOMAIN@@",
    uri: "sls+https://@@USERENC@@:@@PASSENC@@@@@DOMAIN@@/?db=@@DBENC@@" },
};
if (settings.activeConfigurationId !== rid) throw new Error("active remote is not the generated one");
settings.activeConfigurationId = "@@REMOTEID@@";
let json = JSON.stringify(settings);
for (const [k, v] of Object.entries(marks)) {
  if (!json.includes(v)) throw new Error(`${k} not found in the settings`);
  json = json.replaceAll(v, names[k]);
}
if (json.includes("railway")) throw new Error(`a marker is left: ${json}`);
if (!json.includes(KEY)) throw new Error("id key not found in the settings");
json = json.replaceAll(KEY, "@@IDKEY@@");
await Deno.writeTextFile("settings.template.json", json + "\n");
console.log(json);
