#!/usr/bin/env bash
# Local development backend: Supabase (Docker), the edge functions, and the
# Firebase Auth + Storage emulators, with a dummy database. Production is
# never read or written.
#
#   scripts/local_dev.sh up       Start everything (a fresh database gets supabase/migrations + dummy seed)
#   scripts/local_dev.sh run      flutter run against the local backend (extra args pass through)
#   scripts/local_dev.sh otp      Show the latest sign-in codes (no SMS is sent locally)
#   scripts/local_dev.sh reset    Rebuild the local database: all migrations, then the dummy seed
#   scripts/local_dev.sh status   Show what is running and the local URLs
#   scripts/local_dev.sh down     Stop everything
#
# Test logins: patient 9000000001, doctor 9000000011, admin 9999000001 (more in
# supabase/local/seed_dummy.sql).
#
# Ports differ from GIFTCityCarpool's local setup, so both can run together.
#
# The app uses 127.0.0.1 everywhere. On Android, `run` forwards the device's
# own 127.0.0.1 ports to this machine with `adb reverse` (works for emulators
# and USB phones).

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

APP_HOST="${APP_HOST:-127.0.0.1}"
API_PORT=55321                             # supabase/config.toml [api]
STUDIO_PORT=55323                          # supabase/config.toml [studio]
AUTH_EMULATOR_PORT=9199                    # supabase/local/firebase.emulators.json
STORAGE_EMULATOR_PORT=9198
EMULATOR_UI_PORT=4100
EMULATOR_CONFIG="supabase/local/firebase.emulators.json"
# Same id as the real project (the app's Firebase options name it); the
# emulators keep everything on this machine.
FIREBASE_PROJECT="physio-connect-app"
ENV_LOCAL="supabase/.env.local"            # gitignored
SECRETS_LOCAL="secrets.local.json"         # gitignored
RUN_DIR="supabase/.temp/local-dev"         # gitignored

log() { printf '\033[1;32m==>\033[0m %s\n' "$*"; }
die() { printf '\033[1;31mError:\033[0m %s\n' "$*" >&2; exit 1; }

require_docker() {
  command -v docker >/dev/null || die "Docker is required (Docker Desktop or Colima)."
  docker info >/dev/null 2>&1 || die "Docker is not running. Open Docker Desktop, wait until it is ready and retry."
  command -v supabase >/dev/null || die "Supabase CLI is required: brew install supabase/tap/supabase"
}

java_major() { "$1" -version 2>&1 | sed -nE '1s/.*version "([0-9]+).*/\1/p'; }

# The Firebase emulators need Java 21+. Gradle may need an older default JDK,
# so look for a new enough one without changing the system setting.
find_java_home() {
  local candidate major
  for candidate in "${JAVA_HOME:-}" "$(/usr/libexec/java_home -v 21+ 2>/dev/null || true)" \
    /opt/homebrew/opt/openjdk@* /opt/homebrew/opt/openjdk /usr/local/opt/openjdk; do
    [[ -n "$candidate" && -x "$candidate/bin/java" ]] || continue
    major="$(java_major "$candidate/bin/java")"
    if [[ -n "$major" ]] && (( major >= 21 )); then
      echo "$candidate"
      return
    fi
  done
  return 1
}

# Secrets for the local edge functions. The Razorpay values are dummies, so
# checkout can't open; put your Razorpay TEST keys in the file to pay locally.
ensure_env_local() {
  touch "$ENV_LOCAL"
  # doctor-application checks sign-in tokens against the Auth emulator.
  grep -q '^FIREBASE_AUTH_EMULATOR_HOST=' "$ENV_LOCAL" ||
    echo "FIREBASE_AUTH_EMULATOR_HOST=host.docker.internal:$AUTH_EMULATOR_PORT" >> "$ENV_LOCAL"
  grep -q '^RAZORPAY_KEY_ID=' "$ENV_LOCAL" || echo "RAZORPAY_KEY_ID=rzp_test_localdev" >> "$ENV_LOCAL"
  grep -q '^RAZORPAY_KEY_SECRET=' "$ENV_LOCAL" || echo "RAZORPAY_KEY_SECRET=local-dev-key-secret" >> "$ENV_LOCAL"
  grep -q '^RAZORPAY_WEBHOOK_SECRET=' "$ENV_LOCAL" || echo "RAZORPAY_WEBHOOK_SECRET=local-dev-webhook-secret" >> "$ENV_LOCAL"
  if grep -q '^RAZORPAY_KEY_ID=.*rzp_live_' "$ENV_LOCAL"; then
    die "$ENV_LOCAL holds a LIVE Razorpay key. Use a test key (rzp_test_…) locally."
  fi
}

write_app_secrets() {
  local key
  # The app is built with the anon key in production too.
  key="$(supabase status -o env 2>/dev/null | sed -nE 's/^ANON_KEY="?([^"]*)"?$/\1/p')"
  [[ -n "$key" ]] || die "Could not read the local anon key from 'supabase status'."
  cat > "$SECRETS_LOCAL" <<JSON
{
  "ENVIRONMENT": "local",
  "SUPABASE_URL": "http://$APP_HOST:$API_PORT",
  "SUPABASE_ANON_KEY": "$key",
  "FIREBASE_EMULATOR_HOST": "$APP_HOST",
  "FIREBASE_AUTH_EMULATOR_PORT": "$AUTH_EMULATOR_PORT",
  "FIREBASE_STORAGE_EMULATOR_PORT": "$STORAGE_EMULATOR_PORT"
}
JSON
  log "Wrote $SECRETS_LOCAL."
}

is_running() { [[ -f "$1" ]] && kill -0 "$(cat "$1")" 2>/dev/null; }

start_bg() { # name, pidfile, logfile, command...
  local name="$1" pidfile="$2" logfile="$3"; shift 3
  if is_running "$pidfile"; then
    log "$name already running (pid $(cat "$pidfile"))."
    return
  fi
  log "Starting $name (log: $logfile)…"
  nohup "$@" > "$logfile" 2>&1 &
  echo $! > "$pidfile"
}

stop_bg() { # name, pidfile
  if is_running "$2"; then
    log "Stopping $1…"
    local pid
    pid="$(cat "$2")"
    kill "$pid" 2>/dev/null || true
    for _ in $(seq 1 20); do
      kill -0 "$pid" 2>/dev/null || break
      sleep 0.5
    done
  fi
  rm -f "$2"
}

wait_for() { # name, url, logfile
  for _ in $(seq 1 90); do
    curl -s -o /dev/null --max-time 2 "$2" && return
    sleep 1
  done
  die "$1 did not start. See $3."
}

cmd_up() {
  require_docker
  command -v firebase >/dev/null || die "Firebase CLI is required: npm install -g firebase-tools"
  local java_home
  java_home="$(find_java_home)" || die "The Firebase emulators need Java 21 or newer: brew install openjdk@21"
  mkdir -p "$RUN_DIR"
  # Never start from a production link (deploy_all.sh links the project): it
  # pins local service versions to the remote ones. Deploying links again.
  rm -f supabase/.temp/project-ref supabase/.temp/linked-project.json \
    supabase/.temp/storage-migration supabase/.temp/pooler-url \
    supabase/.temp/*-version
  log "Starting local Supabase (the first time downloads Docker images)…"
  supabase start >/dev/null
  ensure_env_local
  start_bg "edge functions" "$RUN_DIR/functions.pid" "$RUN_DIR/functions.log" \
    supabase functions serve --env-file "$ENV_LOCAL" --no-verify-jwt
  start_bg "Firebase emulators" "$RUN_DIR/firebase.pid" "$RUN_DIR/firebase.log" \
    env JAVA_HOME="$java_home" PATH="$java_home/bin:$PATH" \
    firebase emulators:start --only auth,storage --project "$FIREBASE_PROJECT" \
      --config "$EMULATOR_CONFIG"
  wait_for "The Auth emulator" "http://127.0.0.1:$AUTH_EMULATOR_PORT/" "$RUN_DIR/firebase.log"
  wait_for "The Storage emulator" "http://127.0.0.1:$STORAGE_EMULATOR_PORT/" "$RUN_DIR/firebase.log"
  write_app_secrets
  cmd_status
}

cmd_reset() {
  require_docker
  log "Rebuilding the local database: migrations + dummy seed (local only)…"
  supabase db reset --local
  log "Done. Sign in again in the app if a screen looks stale."
}

# Let every connected Android device/emulator reach the local backend at its
# own 127.0.0.1.
forward_android_ports() {
  command -v adb >/dev/null || return 0
  local serial port
  for serial in $(adb devices | awk 'NR>1 && $2=="device" {print $1}'); do
    for port in "$API_PORT" "$AUTH_EMULATOR_PORT" "$STORAGE_EMULATOR_PORT"; do
      adb -s "$serial" reverse "tcp:$port" "tcp:$port" >/dev/null
    done
  done
}

cmd_run() {
  [[ -f "$SECRETS_LOCAL" ]] || die "Run '$0 up' first."
  curl -s -o /dev/null --max-time 3 "http://127.0.0.1:$API_PORT/" || die "The local backend is not running. Run '$0 up' first."
  forward_android_ports
  flutter run --dart-define-from-file="$SECRETS_LOCAL" "$@"
}

cmd_otp() {
  curl -sf "http://127.0.0.1:$AUTH_EMULATOR_PORT/emulator/v1/projects/$FIREBASE_PROJECT/verificationCodes" |
    python3 -c '
import json, sys
codes = {c["phoneNumber"]: c["code"] for c in json.load(sys.stdin).get("verificationCodes", [])}
print("\n".join(f"  {p}  {c}" for p, c in codes.items()) or "  No codes yet. Tap Send OTP in the app first.")
' || die "The Auth emulator is not running. Run '$0 up' first."
}

cmd_status() {
  local api
  api="$(curl -s -o /dev/null --max-time 3 "http://127.0.0.1:$API_PORT/" && echo running || echo stopped)"
  echo
  echo "  Supabase API     http://127.0.0.1:$API_PORT ($api)"
  echo "  Supabase Studio  http://127.0.0.1:$STUDIO_PORT"
  echo "  Edge functions   $(is_running "$RUN_DIR/functions.pid" && echo running || echo stopped)"
  echo "  Firebase Auth + Storage emulators   $(is_running "$RUN_DIR/firebase.pid" && echo "running (http://127.0.0.1:$EMULATOR_UI_PORT)" || echo stopped)"
  echo "  Test logins      patient 9000000001 · doctor 9000000011 · admin 9999000001"
  echo "  Sign-in codes    $0 otp"
  echo
}

cmd_down() {
  stop_bg "Firebase emulators" "$RUN_DIR/firebase.pid"
  stop_bg "edge functions" "$RUN_DIR/functions.pid"
  log "Stopping local Supabase (the database is kept)…"
  supabase stop >/dev/null || true
}

case "${1:-}" in
  up) cmd_up ;;
  run) shift; cmd_run "$@" ;;
  otp) cmd_otp ;;
  reset) cmd_reset ;;
  status) cmd_status ;;
  down) cmd_down ;;
  *) sed -n '2,21p' "$0"; exit 1 ;;
esac
