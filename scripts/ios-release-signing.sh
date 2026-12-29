#!/usr/bin/env bash
set -euo pipefail

: "${IOS_CERTIFICATE_BASE64:?Falta IOS_CERTIFICATE_BASE64}"
: "${IOS_CERTIFICATE_PASSWORD:?Falta IOS_CERTIFICATE_PASSWORD}"
: "${IOS_PROFILE_BASE64:?Falta IOS_PROFILE_BASE64}"

umask 077
certificate="$RUNNER_TEMP/distribution.p12"
profile="$RUNNER_TEMP/distribution.mobileprovision"
profile_plist="$RUNNER_TEMP/profile.plist"
keychain="$RUNNER_TEMP/release.keychain-db"
keychain_password="$(openssl rand -hex 24)"

printf '%s' "$IOS_CERTIFICATE_BASE64" | base64 -D > "$certificate"
printf '%s' "$IOS_PROFILE_BASE64" | base64 -D > "$profile"
security create-keychain -p "$keychain_password" "$keychain"
security set-keychain-settings -lut 21600 "$keychain"
security unlock-keychain -p "$keychain_password" "$keychain"
security import "$certificate" -P "$IOS_CERTIFICATE_PASSWORD" -t cert -f pkcs12 -k "$keychain" -T /usr/bin/codesign
security set-key-partition-list -S apple-tool:,apple: -s -k "$keychain_password" "$keychain"
security list-keychains -d user -s "$keychain"

security cms -D -i "$profile" > "$profile_plist"
python3 - "$profile_plist" <<'PY'
import plistlib
import sys

with open(sys.argv[1], "rb") as file:
    profile = plistlib.load(file)
if profile.get("IsXcodeManaged") or profile.get("IsXCodeManaged"):
    sys.exit("::error::IOS_PROFILE_BASE64 debe contener un perfil App Store creado manualmente en Apple Developer.")
if profile.get("ProvisionedDevices") or profile.get("ProvisionsAllDevices") or profile.get("Entitlements", {}).get("get-task-allow"):
    sys.exit("::error::IOS_PROFILE_BASE64 debe ser un perfil de distribución App Store.")
PY
profile_id=$(/usr/libexec/PlistBuddy -c 'Print :UUID' "$profile_plist")
team_id=$(/usr/libexec/PlistBuddy -c 'Print :TeamIdentifier:0' "$profile_plist")
app_identifier=$(/usr/libexec/PlistBuddy -c 'Print :Entitlements:application-identifier' "$profile_plist")
if [[ "$app_identifier" != "$team_id.$APP_ID" ]]; then
  echo "::error::El perfil de iOS debe corresponder a $APP_ID."
  exit 1
fi

profiles_dir="$HOME/Library/Developer/Xcode/UserData/Provisioning Profiles"
mkdir -p "$profiles_dir"
cp "$profile" "$profiles_dir/$profile_id.mobileprovision"

ruby -rxcodeproj -e '' 2>/dev/null || gem install xcodeproj --user-install --no-document
ruby -rxcodeproj - "$team_id" "$profile_id" <<'RUBY'
team_id, profile_id = ARGV
project = Xcodeproj::Project.open('ios/Runner.xcodeproj')
runner = project.targets.find { |target| target.name == 'Runner' }
settings = runner.build_configurations.find { |config| config.name == 'Release' }.build_settings
settings.merge!(
  'CODE_SIGN_STYLE' => 'Manual',
  'CODE_SIGN_IDENTITY[sdk=iphoneos*]' => 'Apple Distribution',
  'DEVELOPMENT_TEAM' => team_id,
  'PROVISIONING_PROFILE_SPECIFIER' => profile_id,
)
project.save
RUBY

export_options="$RUNNER_TEMP/ExportOptions.plist"
/usr/libexec/PlistBuddy -c 'Add :method string app-store-connect' \
  -c 'Add :signingStyle string manual' \
  -c 'Add :signingCertificate string Apple Distribution' \
  -c "Add :teamID string $team_id" \
  -c 'Add :manageAppVersionAndBuildNumber bool false' \
  -c 'Add :provisioningProfiles dict' \
  -c "Add :provisioningProfiles:$APP_ID string $profile_id" "$export_options"
