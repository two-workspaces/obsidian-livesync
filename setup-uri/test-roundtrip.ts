// Maintainer check: decodes a Setup URI printed by setup-uri.script with the plugin's
// own decoder and compares it with what upstream's generator makes from the same values.
//   deno run --allow-env --minimum-dependency-age=0 test-roundtrip.ts URI
// (with the same environment variables the script read)
import { generateSetupURI } from "./generate_setup_uri.ts";
import { decodeSettingsFromSetupURI } from "./livesync-commonlib.ts";

const env = Deno.env.toObject();
const ours = await decodeSettingsFromSetupURI(Deno.args[0], env.SETUP_URI_PASSPHRASE);
const theirsURI = await generateSetupURI({
  remote_type: "couchdb", LIVESYNC_HOST: env.LIVESYNC_HOST, LIVESYNC_USER: env.COUCHDB_USER,
  LIVESYNC_PASS: env.COUCHDB_PASSWORD, LIVESYNC_DB: env.COUCHDB_DATABASE,
  LIVESYNC_PASSPHRASE: env.LIVESYNC_PASSPHRASE, uri_passphrase: "x".repeat(20),
  uri_mode: "persistent", id_recovery_code: `sls-id-v1:${env.LIVESYNC_ID_KEY}`,
});
const theirs = await decodeSettingsFromSetupURI(theirsURI.setupURI, "x".repeat(20));
const canon = (v: unknown): string => Array.isArray(v) ? `[${v.map(canon).join(",")}]`
  : v && typeof v === "object" ? `{${Object.keys(v).sort().map((k) => `${JSON.stringify(k)}:${canon((v as any)[k])}`).join(",")}}`
  : JSON.stringify(v);
const norm = (d: unknown) => {
  const s = JSON.parse(typeof d === "string" ? d : JSON.stringify((d as any).value ?? d));
  const [rid] = Object.keys(s.remoteConfigurations);
  if (!/^remote-[0-9a-z]+-[0-9a-z]{6}$/.test(rid)) throw new Error(`odd remote id ${rid}`);
  s.remoteConfigurations = { RID: { ...s.remoteConfigurations[rid], id: "RID" } };
  s.activeConfigurationId = s.activeConfigurationId === rid ? "RID" : s.activeConfigurationId;
  return canon(s);
};
const a = norm(ours), b = norm(theirs);
console.log(a === b ? "ROUNDTRIP OK" : `MISMATCH\nours:   ${a}\ntheirs: ${b}`);
console.log((ours as any).mode ?? "", JSON.parse(a).remoteConfigurations.RID.uri, JSON.parse(a).couchDB_PASSWORD);
if (a !== b) Deno.exit(1);
