#!/usr/bin/env bash
# Run full pre-flight checks, Flutter setup, Supabase deploy, Web deploy, and Android App Bundle build in one go.
#
# Usage:
#   ./scripts/deploy_all.sh              # run checks, builds, and deploys
#   ./scripts/deploy_all.sh --check-only # run only Firebase/Supabase account checks
#
set -euo pipefail

EXPECTED_FIREBASE_ACCOUNT="physioconnect.app@gmail.com"
EXPECTED_SUPABASE_PROJECT_REF="cjnxrkzrmeetzragwrlm"
CHECK_ONLY=false

if [[ "${1:-}" == "--check-only" ]]; then
  CHECK_ONLY=true
elif [[ -n "${1:-}" ]]; then
  echo "Unknown option: $1" >&2
  echo "Usage: $0 [--check-only]" >&2
  exit 1
fi

# Always run from the repository root
cd "$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

step() {
  echo ""
  echo "============================================================"
  echo "==> $1"
  echo "============================================================"
}

fail() {
  echo "ERROR: $1" >&2
  exit 1
}

# Pre-flight: ensure required CLIs are available
for cmd in firebase supabase flutter python3; do
  command -v "$cmd" >/dev/null 2>&1 || fail "'$cmd' CLI is not installed or not in PATH."
done

# 1. Check Firebase account
step "1. Checking Firebase login account (expected: $EXPECTED_FIREBASE_ACCOUNT)"
firebase_output="$(firebase login:list 2>&1 | tr -d '\r')" || fail "Failed to run 'firebase login:list'."
echo "$firebase_output"

active_firebase_account="$(printf '%s\n' "$firebase_output" | sed -n 's/^Logged in as //p' | head -n 1)"
if [[ -z "$active_firebase_account" ]]; then
  fail "No active Firebase account found. Please run: firebase login"
fi
if [[ "$active_firebase_account" != "$EXPECTED_FIREBASE_ACCOUNT" ]]; then
  fail "Logged into Firebase as '$active_firebase_account', expected '$EXPECTED_FIREBASE_ACCOUNT'. Please switch accounts (firebase login:use $EXPECTED_FIREBASE_ACCOUNT or firebase logout && firebase login)."
fi
echo "OK: Active Firebase account is $active_firebase_account"

# 2. Check Supabase login & project availability
step "2. Checking Supabase login & project (expected: $EXPECTED_SUPABASE_PROJECT_REF)"
supabase_projects_json="$(supabase projects list --output json)" || fail "Failed to query Supabase projects. Please run: supabase login"

python3 - "$EXPECTED_SUPABASE_PROJECT_REF" "$supabase_projects_json" <<'PY'
import json
import sys

expected_ref = sys.argv[1]
raw_json = sys.argv[2].strip()

try:
    projects = json.loads(raw_json)
except json.JSONDecodeError:
    start = raw_json.find("[")
    if start == -1:
        print("ERROR: Unexpected output from 'supabase projects list --output json':", file=sys.stderr)
        print(raw_json, file=sys.stderr)
        sys.exit(1)
    try:
        projects, _ = json.JSONDecoder().raw_decode(raw_json[start:])
    except json.JSONDecodeError as exc:
        print(f"ERROR: Unexpected output from 'supabase projects list --output json': {exc}", file=sys.stderr)
        print(raw_json, file=sys.stderr)
        sys.exit(1)

if not isinstance(projects, list):
    print("ERROR: Expected a JSON list from 'supabase projects list --output json'.", file=sys.stderr)
    sys.exit(1)

match = next((p for p in projects if p.get("ref") == expected_ref or p.get("id") == expected_ref), None)
if match is None:
    found = ", ".join(f"{p.get('ref') or p.get('id')} ({p.get('name')})" for p in projects) or "none"
    print(
        f"ERROR: Supabase project '{expected_ref}' is not accessible from the currently logged-in Supabase account. Found: {found}",
        file=sys.stderr,
    )
    sys.exit(1)

linked_projects = [p.get("ref") or p.get("id") for p in projects if p.get("linked")]
print(f"OK: Found Supabase project '{match.get('name')}' ({expected_ref}) [status={match.get('status')}]")
print(f"Currently linked project(s): {', '.join(linked_projects) if linked_projects else 'none'}")
PY

# 3. Check Android release signing config (android/key.properties + .jks)
step "3. Checking Android release signing config (android/key.properties)"
python3 - <<'PY'
from pathlib import Path
import sys

key_props_path = Path("android/key.properties")
if not key_props_path.is_file():
    print("ERROR: Missing android/key.properties. Cannot build a release-signed App Bundle.", file=sys.stderr)
    sys.exit(1)

props = {}
for raw_line in key_props_path.read_text(encoding="utf-8").splitlines():
    line = raw_line.strip()
    if not line or line.startswith("#") or "=" not in line:
        continue
    k, v = line.split("=", 1)
    props[k.strip()] = v.strip()

required = ("storePassword", "keyPassword", "keyAlias", "storeFile")
for key in required:
    val = props.get(key, "")
    if not val or val.startswith("REPLACE_WITH_"):
        print(
            f"ERROR: '{key}' in android/key.properties is not configured yet. "
            "Please fill in your keystore credentials in android/key.properties.",
            file=sys.stderr,
        )
        sys.exit(1)

store_path = Path(props["storeFile"])
if not store_path.is_absolute():
    store_path = (Path("android/app") / store_path).resolve()

if not store_path.is_file():
    print(f"ERROR: Keystore file not found at: {store_path}", file=sys.stderr)
    sys.exit(1)

print(f"OK: Signing config ready (alias={props['keyAlias']}, keystore={store_path})")
PY

if [[ "$CHECK_ONLY" == true ]]; then
  step "Pre-flight checks passed (--check-only mode, skipping builds and deploys)."
  exit 0
fi

# 4. Flutter clean & pub get
step "4a. Running flutter clean"
flutter clean

step "4b. Running flutter pub get"
flutter pub get

# 5. Deploy Supabase first
step "5a. Linking Supabase project ($EXPECTED_SUPABASE_PROJECT_REF)"
supabase link --project-ref "$EXPECTED_SUPABASE_PROJECT_REF"

step "5b. Deploying Supabase Edge Functions"
supabase functions deploy

# 6. Deploy Web
step "6a. Building Flutter Web (release)"
flutter build web --release

step "6b. Deploying to Firebase"
firebase deploy

# 7. Mobile build
step "7. Building signed Android App Bundle (release)"
flutter build appbundle --release

step "ALL DONE! Supabase, Web (Firebase), and signed Android App Bundle (build/app/outputs/bundle/release/app-release.aab) completed successfully."
