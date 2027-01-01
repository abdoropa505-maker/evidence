#!/usr/bin/env bash
# Backup, loss, restore - end to end, on a real brain, with the hashes printed.
#
# The situation this replays is the one that actually loses the brain: the
# directory is gone. The script builds a brain, backs it up, deletes the whole
# directory, restores into a fresh one, and prints the comparison a person can
# check: the archive's sha256, the digest of every row of every table before and
# after, the audit head, and the result of `verify`.
#
# It writes nothing outside its own temporary directory and it never touches a
# real brain. Run from the repository root:
#
#   scripts/backup-restore-scenario.sh [output-file]
set -euo pipefail

ROOT=$(cd "$(dirname "$0")/.." && pwd)
OUT=${1:-"$ROOT/test-runs/backup-restore-$(date -u +%Y%m%dT%H%M%SZ).txt"}
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

BIN="$WORK/brainctl"
(cd "$ROOT" && go build -o "$BIN" ./cmd/brainctl)

BRAIN="$WORK/brain"
DB="$BRAIN/brain.db"
ARCHIVE="$WORK/brain.brainbak"
RESTORED="$WORK/restored"
mkdir -p "$BRAIN"

field() { python3 -c 'import json,sys; print(json.load(sys.stdin)[sys.argv[1]])' "$1"; }

exec > >(tee "$OUT") 2>&1

echo "# backup -> loss -> restore, run $(date -u +%Y-%m-%dT%H:%M:%SZ)"
echo "# host: $(uname -srm), go: $(go version | awk '{print $3}')"
echo

echo "## 1. a brain with real content"
"$BIN" init --db "$DB" --project central-agent-brain > "$WORK/init.json"
PROJECT=$(python3 -c "import json,sys; print(json.load(open(sys.argv[1]))['project']['id'])" "$WORK/init.json")
echo "project: $PROJECT"

"$BIN" memory add --db "$DB" --project "$PROJECT" --kind fact \
  --value "الذاكرة والقواعد والأدلة وسجل التدقيق كلهم في ملف واحد" --key scope > /dev/null
"$BIN" memory add --db "$DB" --project "$PROJECT" --kind decision \
  --value "النسخة الاحتياطية تتحقق بالـhash مش بالثقة" --key backup-rule > /dev/null

"$BIN" token --db "$DB" --name worker --role writer --scope "$PROJECT" --out "$WORK/token" > /dev/null

mkdir -p "$WORK/repo/test-runs"
printf 'go test ./...\nok  internal/store\nok  internal/api\n' > "$WORK/repo/test-runs/run.txt"
# The evidence reference is a repository-relative path, so the report runs from
# a directory that has it - the same shape as a real report from a working copy.
(cd "$WORK/repo" && "$BIN" report --db "$DB" --project "$PROJECT" \
  --claim "كل التستات خضرا على الجهاز ده" --class "استنتاج" \
  --evidence-file "$WORK/repo/test-runs/run.txt" --evidence-ref "test-runs/run.txt" \
  --token-file "$WORK/token" > /dev/null)

"$BIN" anchor --db "$DB" --anchors "$BRAIN/anchors" > "$WORK/anchor.json"
echo "anchor: $(field audit_head_hash < "$WORK/anchor.json") seq $(field audit_seq < "$WORK/anchor.json")"

echo
echo "## 2. verify before the backup"
"$BIN" verify --db "$DB" --anchors "$BRAIN/anchors" > "$WORK/verify-before.json"
python3 - "$WORK/verify-before.json" <<'PY'
import json,sys
r=json.load(open(sys.argv[1]))
print(f"ok={r['ok']} chain={r['chain']['ok']} entries={r['chain']['entries']} head={r['chain']['head']}")
print(f"rows_ok={r['rows']['ok']} rows_checked={r['rows']['checked']} schema_changed={r['schema_changed']}")
PY

echo
echo "## 3. backup"
"$BIN" backup --db "$DB" --out "$ARCHIVE" --anchors "$BRAIN/anchors" > "$WORK/backup.json"
python3 - "$WORK/backup.json" <<'PY'
import json,sys
r=json.load(open(sys.argv[1]))
f=r["manifest"]["facts"]
print(f"archive        {r['archive']}")
print(f"archive_sha256 {r['archive_sha256']}")
print(f"size_bytes     {r['size_bytes']}")
print(f"state_digest   {f['state_digest']}")
print(f"audit_head     {f['audit_head_hash']}  seq {f['audit_seq']}")
print(f"schema_fp      {f['schema_fingerprint']}")
print(f"seclog         head {f['seclog_head']} seq {f['seclog_seq']} records {f['seclog_records']}")
print(f"anchors        {f['anchor_count']} last {f['last_anchor_hash']}")
print(f"files          {', '.join(x['name']+' '+x['sha256'][:16] for x in r['manifest']['files'])}")
print(f"checks_ok      {all(c['ok'] for c in r['checks'])} ({len(r['checks'])} checks)")
PY

echo
echo "## 4. the loss: the whole directory goes"
du -sh "$BRAIN" | awk '{print "size before loss: "$1}'
rm -rf "$BRAIN"
if [ -e "$DB" ]; then echo "the brain is still there - the scenario is wrong"; exit 1; fi
echo "brain.db exists after rm -rf: no"

echo
echo "## 5. restore into a clean directory"
"$BIN" restore --from "$ARCHIVE" --to "$RESTORED" > "$WORK/restore.json"
python3 - "$WORK/restore.json" <<'PY'
import json,sys
r=json.load(open(sys.argv[1]))
print(f"ok                  {r['ok']}")
print(f"archive_sha256      {r['archive_sha256']}")
print(f"digest_in_manifest  {r['state_digest_before']}")
print(f"digest_restored     {r['state_digest_after']}")
print(f"digest_equal        {r['state_digest_before'] == r['state_digest_after']}")
bad=[c for c in r['checks'] if not c['ok']]
print(f"checks              {len(r['checks'])} run, {len(bad)} failed")
for c in r['checks']:
    if c['name'].startswith(('facts.state_digest','facts.audit_head_hash','facts.audit_seq','facts.count.memories','facts.count.claims','facts.count.audit','seclog.head','anchors.last_hash','verify.chain','verify.rows','verify.schema')):
        print(f"  {c['name']:24} ok={c['ok']}  {c.get('expected','')} == {c.get('actual','')}")
PY

echo
echo "## 6. the restored brain verifies and reads back"
"$BIN" verify --db "$RESTORED/brain.db" --anchors "$RESTORED/anchors" > "$WORK/verify-after.json"
python3 - "$WORK/verify-after.json" <<'PY'
import json,sys
r=json.load(open(sys.argv[1]))
print(f"ok={r['ok']} chain={r['chain']['ok']} entries={r['chain']['entries']} head={r['chain']['head']}")
print(f"rows_ok={r['rows']['ok']} rows_checked={r['rows']['checked']} schema_changed={r['schema_changed']}")
PY

"$BIN" context --db "$RESTORED/brain.db" --project "$PROJECT" > "$WORK/context-after.json"
python3 - "$WORK/context-after.json" <<'PY'
import json,sys
c=json.load(open(sys.argv[1]))
print("memories after restore:", len(c.get("memories", [])))
for m in c.get("memories", []):
    print("  -", {k: m.get(k) for k in ("kind", "key", "value") if k in m})
PY

echo
echo "## 7. a damaged archive is refused, and nothing is written"
python3 - "$ARCHIVE" "$WORK/damaged.brainbak" <<'PY'
import shutil,sys,zipfile,os
src,dst=sys.argv[1],sys.argv[2]
zin=zipfile.ZipFile(src); zout=zipfile.ZipFile(dst,"w",zipfile.ZIP_DEFLATED)
for item in zin.infolist():
    data=zin.read(item.filename)
    if item.filename=="brain.db":
        b=bytearray(data); b[len(b)//2]^=0xff; data=bytes(b)
    zout.writestr(item,data)
zout.close(); print("damaged copy written:", dst)
PY
set +e
"$BIN" restore --from "$WORK/damaged.brainbak" --to "$WORK/should-not-exist" > "$WORK/damaged.json" 2> "$WORK/damaged.err"
RC=$?
set -e
echo "restore exit code: $RC"
echo "message: $(cat "$WORK/damaged.err")"
if [ -e "$WORK/should-not-exist/brain.db" ]; then
  echo "FAIL: the damaged archive wrote a database"
  exit 1
fi
echo "target created: no"

echo
echo "## summary"
python3 - "$WORK" <<'PY'
import json,sys
w=sys.argv[1]
b=json.load(open(w+"/backup.json")); r=json.load(open(w+"/restore.json"))
same = b["manifest"]["facts"]["state_digest"] == r["state_digest_after"]
print(f"state digest before loss : {b['manifest']['facts']['state_digest']}")
print(f"state digest after restore: {r['state_digest_after']}")
print(f"identical: {'yes' if same else 'no'}")
print(f"archive sha256: {b['archive_sha256']}")
print(f"restore ok: {r['ok']}")
PY
