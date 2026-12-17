#!/usr/bin/env bash
# gql-dump.sh — dump & triage a GraphQL schema (python3, no jq)
set -euo pipefail

URL="${1:?usage: $0 <graphql-url> [extra curl headers...]}"
shift || true
HDRS=(); for h in "$@"; do HDRS+=(-H "$h"); done

OUT="gql-$(date +%Y%m%d-%H%M%S)"; mkdir -p "$OUT"

read -r -d '' Q <<'GRAPHQL' || true
query IntrospectionQuery {
  __schema {
    queryType { name }
    mutationType { name }
    types {
      kind name
      fields(includeDeprecated: true) { name args { name } type { ...TR } }
      inputFields { name type { ...TR } }
      enumValues(includeDeprecated: true) { name }
    }
  }
}
fragment TR on __Type { kind name ofType { kind name ofType { kind name } } }
GRAPHQL

BODY=$(Q="$Q" python3 -c 'import json,os;print(json.dumps({"query":os.environ["Q"]}))')

curl -sS "${HDRS[@]}" -H 'Content-Type: application/json' -X POST "$URL" \
  --data-binary "$BODY" > "$OUT/raw.json"

python3 - "$OUT" <<'PY'
import json, re, sys
out = sys.argv[1]
d = json.load(open(f"{out}/raw.json"))
sch = d.get("data", {}).get("__schema")
if not sch:
    print("No __schema in response:")
    print(json.dumps(d.get("errors", d), indent=2)[:2000]); sys.exit(1)

types = sch.get("types", [])
mut = (sch.get("mutationType") or {}).get("name")

print("=== MUTATIONS ===")
muts = []
if mut:
    for t in types:
        if t["name"] == mut:
            muts = [f["name"] for f in (t.get("fields") or [])]
print("\n".join(muts) or "(none)")
open(f"{out}/mutations.txt", "w").write("\n".join(muts))

print("\n=== JUICY FIELDS ===")
pat = re.compile(r'auth|admin|user|token|secret|key|passw|email|role|intern|debug|impersonat|delete|grant', re.I)
names = sorted({f["name"] for t in types for f in (t.get("fields") or [])})
juicy = [n for n in names if pat.search(n)]
print("\n".join(juicy) or "(none matched)")
open(f"{out}/juicy.txt", "w").write("\n".join(juicy))

print(f"\n[*] raw: {out}/raw.json  types: {len(types)}")
PY
