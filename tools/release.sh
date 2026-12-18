#!/usr/bin/env bash
#
# Source to TestFlight in one command. Ported from Daily Duo / İkimiz tools/release.sh.
#
#   tools/release.sh                 bump the build number, archive, upload, attach
#   tools/release.sh --build 4       act on a specific build number
#   tools/release.sh --attach-only   skip the build; just attach what is already uploaded
#   tools/release.sh --no-bump       archive and upload at the current number
#
# Exit codes are the point of this script:
#   0  done: uploaded and attached, or already was
#   2  uploaded, but not attached — rerun with --attach-only, do NOT re-upload
#   1  actually failed
#
# Deliberately not `set -e`: every step reports its own outcome, and the summary
# at the end is the truth.
set -uo pipefail

BUNDLE_ID=com.demireli.cue
SCHEME=CueMobile
TEAM_ID=3AM5DQCAAY
GROUP_NAME=Internal

# Private settings live outside the repo: ~/.appstoreconnect/cue.env exports ASC_KEY_ID and ASC_ISSUER_ID.
[ -f "$HOME/.appstoreconnect/cue.env" ] && . "$HOME/.appstoreconnect/cue.env"
KEY_ID=${ASC_KEY_ID:?set ASC_KEY_ID (see ~/.appstoreconnect/cue.env)}
ISSUER_ID=${ASC_ISSUER_ID:?set ASC_ISSUER_ID}
export ASC_KEY_ID ASC_ISSUER_ID
KEY_PATH="$HOME/.appstoreconnect/private_keys/AuthKey_$KEY_ID.p8"

cd "$(dirname "$0")/.." || exit 1
ROOT=$(pwd)
WORK=${TMPDIR:-/tmp}/cue-release
ARCHIVE="$WORK/Cue.xcarchive"
SPM="$WORK/SPM"
mkdir -p "$WORK"

BUILD=""
DO_BUILD=1
DO_BUMP=1
SKIP_ARCHIVE=0

while [ $# -gt 0 ]; do
  case "$1" in
    --build)       BUILD="$2"; shift 2 ;;
    --attach-only) DO_BUILD=0; DO_BUMP=0; shift ;;
    --upload-only) SKIP_ARCHIVE=1; DO_BUMP=0; shift ;;
    --no-bump)     DO_BUMP=0; shift ;;
    -h|--help)     sed -n '2,17p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *)             echo "unknown option: $1" >&2; exit 1 ;;
  esac
done

step()  { printf '\n▸ %s\n' "$1"; }
ok()    { printf '  ✔ %s\n' "$1"; }
warn()  { printf '  ! %s\n' "$1"; }
fail()  { printf '  ✘ %s\n' "$1"; }

current_build() { grep -E 'CURRENT_PROJECT_VERSION' project.yml | head -1 | sed 's/[^0-9]//g'; }

# Every API call goes through this so a transport hiccup can never be mistaken
# for a bad build: a failed query returns empty and the caller decides.
api() { python3 tools/asc.py "$@" 2>/dev/null; }

# ------------------------------------------------------- resolve the app

# The app record is looked up by bundle id rather than hardcoded, so this
# script works unchanged from the day the record is created in the console.
APP_ID=$(api GET "/v1/apps?filter%5BbundleId%5D=$BUNDLE_ID" | python3 -c "
import sys, json
try:
    rows = json.load(sys.stdin).get('data', [])
except Exception:
    sys.exit(0)
if rows: print(rows[0]['id'])
")
if [ -z "$APP_ID" ]; then
  fail "no App Store Connect app record for $BUNDLE_ID"
  warn "create it once at https://appstoreconnect.apple.com/apps (+ → New App),"
  warn "platform iOS, bundle id $BUNDLE_ID — then rerun. Nothing was built."
  exit 1
fi

# ---------------------------------------------------------------- bump

if [ "$DO_BUMP" = 1 ]; then
  step "Bumping build number"
  from=$(current_build)
  to=$((from + 1))
  sed -i '' "s/CURRENT_PROJECT_VERSION: \"$from\"/CURRENT_PROJECT_VERSION: \"$to\"/" project.yml
  BUILD=$to
  ok "$from → $to"
fi
[ -n "$BUILD" ] || BUILD=$(current_build)

# ---------------------------------------------------------------- build

if [ "$DO_BUILD" = 1 ]; then
  step "Generating project"
  if xcodegen generate >/dev/null 2>&1; then ok "xcodegen"; else fail "xcodegen"; exit 1; fi

  if [ "$SKIP_ARCHIVE" = 1 ] && [ -d "$ARCHIVE" ]; then
    step "Reusing the existing archive for build $BUILD"
    ok "archive on disk"
  else
  step "Archiving build $BUILD"
  rm -rf "$ARCHIVE"
  # The API key belongs on *this* step, unlike on exportArchive below: it lets
  # -allowProvisioningUpdates regenerate the provisioning profile without an
  # Xcode session (see İkimiz release.sh for the failure this prevents).
  archive_once() {
    xcodebuild archive -project Cue.xcodeproj -scheme "$SCHEME" \
      -destination 'generic/platform=iOS' -archivePath "$ARCHIVE" \
      -clonedSourcePackagesDirPath "$SPM" -allowProvisioningUpdates \
      -authenticationKeyPath "$KEY_PATH" \
      -authenticationKeyID "$KEY_ID" \
      -authenticationKeyIssuerID "$ISSUER_ID" 2>&1
  }
  out=$(archive_once)
  if ! grep -q "ARCHIVE SUCCEEDED" <<<"$out"; then
    if grep -q "Could not resolve package dependencies" <<<"$out"; then
      warn "package resolution flaked, retrying once"
      out=$(archive_once)
    fi
  fi
  if grep -q "ARCHIVE SUCCEEDED" <<<"$out"; then
    ok "archived"
  else
    fail "archive failed"
    grep -E "error:" <<<"$out" | head -10
    exit 1
  fi
  fi

  # Signing is cloud-managed via the API key, as in İkimiz.
  step "Signing and uploading build $BUILD"
  cat > "$WORK/UploadOptions.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>method</key><string>app-store-connect</string>
	<key>teamID</key><string>$TEAM_ID</string>
	<key>destination</key><string>upload</string>
	<key>uploadSymbols</key><true/>
	<key>signingStyle</key><string>automatic</string>
</dict>
</plist>
PLIST
  if [ ! -f "$KEY_PATH" ]; then
    fail "missing API key AuthKey_$KEY_ID.p8"
    exit 1
  fi
  out=$(xcodebuild -exportArchive -archivePath "$ARCHIVE" \
        -exportOptionsPlist "$WORK/UploadOptions.plist" \
        -authenticationKeyPath "$KEY_PATH" \
        -authenticationKeyID "$KEY_ID" \
        -authenticationKeyIssuerID "$ISSUER_ID" \
        -allowProvisioningUpdates 2>&1)
  if grep -q "EXPORT SUCCEEDED" <<<"$out"; then
    ok "signed and uploaded"
  elif grep -qiE "already been used|redundant" <<<"$out"; then
    warn "this build number is already on App Store Connect — continuing to attach"
  else
    fail "upload failed"
    grep -iE "error" <<<"$out" | sort -u | head -6
    exit 1
  fi
fi

# ---------------------------------------------------------------- processing

build_field() {
  api GET "/v1/builds?filter%5Bapp%5D=$APP_ID&filter%5Bversion%5D=$BUILD&fields%5Bbuilds%5D=version,processingState" \
    | python3 -c "
import sys, json
try:
    rows = json.load(sys.stdin).get('data', [])
except Exception:
    sys.exit(0)
if rows:
    print(rows[0]['$1'] if '$1' == 'id' else rows[0]['attributes']['$1'])
" 2>/dev/null
}

step "Waiting for build $BUILD to process"
STATE=""
for _ in $(seq 1 60); do
  STATE=$(build_field processingState)
  case "$STATE" in
    VALID)            ok "processed"; break ;;
    INVALID|FAILED)   fail "App Store Connect rejected the build ($STATE)"; exit 1 ;;
    "")               printf '  · waiting (not visible yet)\n' ;;
    *)                printf '  · %s\n' "$STATE" ;;
  esac
  sleep 20
done
if [ "$STATE" != "VALID" ]; then
  warn "still not processed after 20 minutes — it is uploaded, just slow"
  warn "rerun: tools/release.sh --attach-only --build $BUILD"
  exit 2
fi

# ---------------------------------------------------------------- attach

step "Attaching to the internal group"

# The group is found by name, and created if missing, so the first release
# after the app record exists needs no console visit.
GROUP_ID=$(api GET "/v1/apps/$APP_ID/betaGroups?fields%5BbetaGroups%5D=name,isInternalGroup" | python3 -c "
import sys, json
try:
    rows = json.load(sys.stdin).get('data', [])
except Exception:
    sys.exit(0)
for g in rows:
    if g['attributes']['name'] == '$GROUP_NAME':
        print(g['id']); break
")
if [ -z "$GROUP_ID" ]; then
  # isInternalGroup must be set at creation or the group comes out external,
  # which drags every build through Beta App Review.
  GROUP_ID=$(api POST "/v1/betaGroups" "{\"data\":{\"type\":\"betaGroups\",\"attributes\":{\"name\":\"$GROUP_NAME\",\"isInternalGroup\":true,\"hasAccessToAllBuilds\":false},\"relationships\":{\"app\":{\"data\":{\"type\":\"apps\",\"id\":\"$APP_ID\"}}}}}" | python3 -c "
import sys, json
try:
    print(json.load(sys.stdin)['data']['id'])
except Exception:
    pass
")
  if [ -n "$GROUP_ID" ]; then ok "created beta group '$GROUP_NAME'"; fi
fi
if [ -z "$GROUP_ID" ]; then
  fail "could not find or create beta group '$GROUP_NAME'"
  warn "the build IS uploaded — rerun: tools/release.sh --attach-only --build $BUILD"
  exit 2
fi

BUILD_UUID=$(build_field id)
if [ -z "$BUILD_UUID" ]; then
  fail "could not read the build id"
  warn "rerun: tools/release.sh --attach-only --build $BUILD"
  exit 2
fi

attached() {
  api GET "/v1/betaGroups/$GROUP_ID/builds?fields%5Bbuilds%5D=version" \
    | python3 -c "
import sys, json
try:
    rows = json.load(sys.stdin).get('data', [])
except Exception:
    sys.exit(1)
print('yes' if any(b['attributes']['version'] == '$BUILD' for b in rows) else 'no')
" 2>/dev/null
}

if [ "$(attached)" = "yes" ]; then
  ok "already attached"
else
  api POST "/v1/betaGroups/$GROUP_ID/relationships/builds" \
      "{\"data\":[{\"type\":\"builds\",\"id\":\"$BUILD_UUID\"}]}" >/dev/null
  # The POST returns 204 with an empty body; only a re-read is evidence.
  if [ "$(attached)" = "yes" ]; then
    ok "attached"
  else
    fail "attach did not take"
    warn "the build IS uploaded — rerun: tools/release.sh --attach-only --build $BUILD"
    exit 2
  fi
fi

printf '\n✔ build %s is on TestFlight\n' "$BUILD"
