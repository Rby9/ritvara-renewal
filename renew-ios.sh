#!/bin/bash

set -euo pipefail
shopt -s nullglob

export PATH="/usr/bin:/bin:/usr/sbin:/sbin"
export DEVELOPER_DIR="/Applications/Xcode.app/Contents/Developer"

# CONFIGURATION
DEVICE_ID="${1:?Introdu identificatorul iPhone-ului}"
MODE="${2:-auto}"

STATE="$HOME/Library/Application Support/RitvaraRenewal"
PROJECT="$STATE/source/DisciplineTracker.xcodeproj"

INITIAL_APP="$HOME/RitvaraRenewalTest/Build/Products/Debug-iphoneos/Ritvara.app"

EXT="PlugIns/RitvaraLiveActivityExtension.appex/embedded.mobileprovision"

THRESHOLD=$((3 * 24 * 60 * 60))

DIR1="$HOME/Library/Developer/Xcode/UserData/Provisioning Profiles"
DIR2="$HOME/Library/MobileDevice/Provisioning Profiles"

mkdir -p "$STATE"

# Consume a one-time request for a test via launchd.
if [[ -f "$STATE/force-next-run" ]]; then
    mv "$STATE/force-next-run" "$STATE/last-forced-run"
    MODE="--force"
fi

echo ""
echo "=== RITVARA | $(date) ==="

if ! /bin/bash "$STATE/sync-sources.sh"; then
    echo "WARNING: Sync failed. Using the last verified project copy."
fi

if [ ! -r "$PROJECT/project.pbxproj" ]; then
    echo "ERROR: Proiectul nu poate fi accesat."
    exit 1
fi

# LAST SUCCESSFULLY INSTALLED BUILD
OLD_APP="$INITIAL_APP"

if [ -f "$STATE/last-app" ]; then
    OLD_APP=$(cat "$STATE/last-app")
fi

# PROFILE FUNCTIONS
profile_expiry() {
    security cms -D -i "$1" |
        plutil -extract ExpirationDate raw -
}

profile_id() {
    security cms -D -i "$1" |
        plutil -extract Entitlements.application-identifier raw -
}

expiry_seconds() {
    local EXPIRY
    EXPIRY=$(profile_expiry "$1") || return 1
    date -j -u -f "%Y-%m-%dT%H:%M:%SZ" "$EXPIRY" "+%s"
}

APP_PROFILE="$OLD_APP/embedded.mobileprovision"
EXT_PROFILE="$OLD_APP/$EXT"

APP_EXP=$(expiry_seconds "$APP_PROFILE")
EXT_EXP=$(expiry_seconds "$EXT_PROFILE")

NOW=$(date +%s)

EARLIEST=$APP_EXP

if (( EXT_EXP < EARLIEST )); then
    EARLIEST=$EXT_EXP
fi

REMAINING=$((EARLIEST - NOW))

echo "App expires: $(profile_expiry "$APP_PROFILE")"
echo "Extension expires: $(profile_expiry "$EXT_PROFILE")"
echo "Remaining hours: $((REMAINING / 3600))"

# SKIP UNNECESSARY RENEWALS
if [[ "$MODE" != "--force" ]] && (( REMAINING > THRESHOLD )); then
    echo "OK: Renewal not required."
    exit 0
fi

# CHECK DEVICE CONNECTION
DEVICES=$(xcrun devicectl list devices)

if ! printf '%s\n' "$DEVICES" |
    grep -F "$DEVICE_ID" |
    grep -Eq '[[:space:]](connected|available \(paired\))([[:space:]]|$)'; then

    echo "iPhone unavailable. Will retry later."
    exit 1
fi

# IDENTIFY MATCHING PROFILES
APP_ID=$(profile_id "$APP_PROFILE")
EXT_ID=$(profile_id "$EXT_PROFILE")

BACKUP=$(mktemp -d "$STATE/backup.XXXXXX")
mkdir -p "$BACKUP/xcode" "$BACKUP/mobiledevice"

# RESTORE LOCAL PROFILES AFTER BUILD
restore_profiles() {
    for FILE in "$BACKUP"/xcode/*.mobileprovision; do
        if [ ! -e "$DIR1/$(basename "$FILE")" ]; then
            cp -p "$FILE" "$DIR1/"
        fi
    done

    for FILE in "$BACKUP"/mobiledevice/*.mobileprovision; do
        if [ ! -e "$DIR2/$(basename "$FILE")" ]; then
            cp -p "$FILE" "$DIR2/"
        fi
    done
}

trap restore_profiles EXIT

# BACK UP ONLY RITVARA PROFILES
backup_profiles() {
    local DIR="$1"
    local DEST="$2"
    local PROFILE ID OLD_EXP CACHED_EXP

    for PROFILE in "$DIR"/*.mobileprovision; do
        ID=$(profile_id "$PROFILE" 2>/dev/null) || continue
        case "$ID" in
            "$APP_ID") OLD_EXP=$APP_EXP ;;
            "$EXT_ID") OLD_EXP=$EXT_EXP ;;
            *) continue ;;
        esac

        if CACHED_EXP=$(expiry_seconds "$PROFILE" 2>/dev/null) &&
            (( CACHED_EXP > OLD_EXP && CACHED_EXP - NOW > THRESHOLD )); then
            continue
        fi

        mv "$PROFILE" "$DEST/"
    done
}

backup_profiles "$DIR1" "$BACKUP/xcode"
backup_profiles "$DIR2" "$BACKUP/mobiledevice"

# ALTERNATE BUILD DIRECTORIES
BUILD_DIR="$STATE/build-A"

if [[ "$OLD_APP" == "$STATE/build-A/"* ]]; then
    BUILD_DIR="$STATE/build-B"
fi

NEW_APP="$BUILD_DIR/Build/Products/Debug-iphoneos/Ritvara.app"

# BUILD
echo "Building Ritvara..."

build() {
    xcodebuild \
        -project "$PROJECT" \
        -scheme DisciplineTracker \
        -configuration Debug \
        -destination "platform=iOS,id=$DEVICE_ID" \
        -derivedDataPath "$BUILD_DIR" \
        -allowProvisioningUpdates \
        clean build
}

if ! build > "$BACKUP/build.log" 2>&1; then
    if ! grep -Eq 'Build input file cannot be found: .*mobileprovision' "$BACKUP/build.log"; then
        tail -n 40 "$BACKUP/build.log"
        exit 1
    fi

    # Xcode can issue new profiles while packaging still references an old path.
    echo "Retrying the build with the profiles Xcode just fetched..."
    build > "$BACKUP/build-retry.log" 2>&1 || {
        tail -n 40 "$BACKUP/build-retry.log"
        exit 1
    }
fi

# VERIFY NEW PROFILES
NEW_APP_EXP=$(expiry_seconds "$NEW_APP/embedded.mobileprovision")
NEW_EXT_EXP=$(expiry_seconds "$NEW_APP/$EXT")

echo "New app expiry: $(profile_expiry "$NEW_APP/embedded.mobileprovision")"
echo "New extension expiry: $(profile_expiry "$NEW_APP/$EXT")"

if (( NEW_APP_EXP <= APP_EXP || NEW_EXT_EXP <= EXT_EXP )); then
    echo "ERROR: Profiles were not extended."
    exit 1
fi

if (( NEW_APP_EXP - NOW <= THRESHOLD || NEW_EXT_EXP - NOW <= THRESHOLD )); then
    echo "ERROR: New profiles expire too soon."
    exit 1
fi

# INSTALL
echo "Installing Ritvara..."

xcrun devicectl device install app \
    --device "$DEVICE_ID" \
    "$NEW_APP"

# SAVE STATE ONLY AFTER SUCCESSFUL INSTALLATION
printf '%s\n' "$NEW_APP" > "$STATE/last-app.tmp"
mv "$STATE/last-app.tmp" "$STATE/last-app"

echo "SUCCESS: Ritvara renewed."
echo "Completed: $(date)"
