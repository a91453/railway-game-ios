#!/usr/bin/env bash
# Runs a signed Google Play bundle (AAB) on an emulator of this computer before
# it is uploaded: bundletool installs it as Google Play would, and the game is
# cold started three times, on the 3D map, the 2D map and the settings page.
# Each time it must stay alive and in front, and log no crash (decision 2563).
#
#   tools/release/verify-android-aab-emulator.sh --aab FILE
#       [--package-id ID] [--avd NAME] [--bundletool JAR] [--out-dir DIR]
#
#   --aab FILE        the bundle, for example what android-aab-local.sh made
#   --package-id ID   the application ID the bundle must have (default: the one
#                     its manifest gives)
#   --avd NAME        default: the first arm64-v8a one of `emulator -list-avds`
#   --bundletool JAR  default: $BUNDLETOOL_JAR, else `bundletool` on the PATH
#   --out-dir DIR     where the screenshots and logs go (default: a new
#                     temporary folder); never inside this public repository
#
# Needs: JDK 17 or later, the Android SDK with its emulator and platform-tools,
# an arm64-v8a AVD of API 33 or later (release AABs ship arm64-v8a only,
# decision 2605), and bundletool (brew install bundletool).
#
# The emulator has no window and is started read-only: the AVD's own data is
# left as it was. It is shut down on exit, also after a failure or Ctrl-C; no
# other emulator or device is touched. Exits 0 on PASS, 1 on FAIL. Takes about
# a minute, most of it the emulator's start and the install.
set -euo pipefail

boot_limit=180
# What a crash writes. Read from the game's own user only: Google's services on
# the emulator image log an UnsatisfiedLinkError of their own at every start.
crash_lines='FATAL EXCEPTION|Fatal signal|UnsatisfiedLinkError|ClassNotFoundException|NoClassDefFoundError|NoSuchMethodError'

step() { printf '\n== %s (%ss)\n' "$1" "$SECONDS"; }
die() { echo "error: $1" >&2; exit 1; }
usage() {
  echo "usage: $0 --aab FILE [--package-id ID] [--avd NAME] [--bundletool JAR] [--out-dir DIR]" >&2
  exit 64
}
absolute() { case "$1" in /*) printf '%s' "$1" ;; *) printf '%s/%s' "$PWD" "$1" ;; esac; }

aab=""
package_id=""
avd=""
bundletool_jar="${BUNDLETOOL_JAR:-}"
out_dir=""
while (($#)); do
  (($# >= 2)) && [[ -n "$2" ]] || usage
  case "$1" in
    --aab) aab="$(absolute "$2")" ;;
    --package-id) package_id="$2" ;;
    --avd) avd="$2" ;;
    --bundletool) bundletool_jar="$(absolute "$2")" ;;
    --out-dir) out_dir="$(absolute "$2")" ;;
    *) usage ;;
  esac
  shift 2
done
[[ -n "$aab" ]] || usage

step "Checks"
[[ -f "$aab" && -r "$aab" ]] || die "--aab names no readable file."
if [[ ! -x "${JAVA_HOME:-}/bin/keytool" ]]; then
  JAVA_HOME=/opt/homebrew/opt/openjdk@21/libexec/openjdk.jdk/Contents/Home
fi
[[ -x "$JAVA_HOME/bin/keytool" ]] || die "no JDK: set JAVA_HOME, or brew install openjdk@21."
ANDROID_HOME="${ANDROID_HOME:-$HOME/Library/Android/sdk}"
export JAVA_HOME ANDROID_HOME
emulator="$ANDROID_HOME/emulator/emulator"
adb="$ANDROID_HOME/platform-tools/adb"
[[ -x "$emulator" && -x "$adb" ]] || die "no emulator or platform-tools in the Android SDK: set ANDROID_HOME."
if [[ -n "$bundletool_jar" ]]; then
  [[ -f "$bundletool_jar" ]] || die "--bundletool (or BUNDLETOOL_JAR) names no file."
  bundletool() { "$JAVA_HOME/bin/java" -jar "$bundletool_jar" "$@"; }
else
  type -P bundletool >/dev/null || die "no bundletool: brew install bundletool, or give --bundletool."
fi

if [[ -z "$avd" ]]; then
  while IFS= read -r name; do
    ini="${ANDROID_AVD_HOME:-$HOME/.android/avd}/$name.ini"
    [[ -f "$ini" ]] || continue
    config="$(sed -n 's/^path *= *//p' "$ini")/config.ini"
    if grep -Eqs '^abi\.type *= *arm64-v8a' "$config"; then
      avd="$name"
      break
    fi
  done < <("$emulator" -list-avds 2>/dev/null)
  [[ -n "$avd" ]] || die "no arm64-v8a AVD: make one in Android Studio, or give --avd."
fi

repo="$(cd "$(dirname "$0")/../.." && pwd -P)"
if [[ -n "$out_dir" ]]; then
  mkdir -p "$out_dir"
else
  out_dir="$(mktemp -d "${TMPDIR:-/tmp}/android-aab-check.XXXXXX")"
fi
out_dir="$(cd "$out_dir" && pwd -P)"
case "$out_dir/" in
  "$repo"/*) die "--out-dir is inside this public repository's checkout; choose a folder outside it." ;;
esac

# A port pair nobody listens on, so that this emulator has a serial of its own.
port=""
for candidate in 5584 5582 5580 5578 5576 5574 5572 5570; do
  if ! (exec 3<>"/dev/tcp/127.0.0.1/$candidate") 2>/dev/null \
    && ! (exec 3<>"/dev/tcp/127.0.0.1/$((candidate + 1))") 2>/dev/null; then
    port="$candidate"
    break
  fi
done
[[ -n "$port" ]] || die "ports 5570 to 5585 are all in use: stop an emulator first."
serial="emulator-$port"
device() { "$adb" -s "$serial" "$@"; }

scratch=""
emulator_pid=""
shut_down() {
  local status=$?
  trap '' INT TERM HUP
  set +e
  if [[ -n "$emulator_pid" ]]; then
    device emu kill >/dev/null 2>&1
    for _ in {1..20}; do
      kill -0 "$emulator_pid" 2>/dev/null || break
      sleep 0.5
    done
    if kill -0 "$emulator_pid" 2>/dev/null; then
      kill -9 "$emulator_pid" 2>/dev/null
    fi
    wait "$emulator_pid" 2>/dev/null
    echo "Emulator shut down (${SECONDS}s in all)."
  fi
  [[ -z "$scratch" ]] || rm -rf "$scratch"
  exit "$status"
}
trap shut_down EXIT
trap 'exit 129' HUP
trap 'exit 130' INT
trap 'exit 143' TERM
scratch="$(mktemp -d)"

step "Start the emulator ($avd, $serial)"
"$emulator" -avd "$avd" -port "$port" -read-only -no-window -no-audio -no-boot-anim \
  -no-snapshot-save -gpu swiftshader_indirect >"$out_dir/emulator.log" 2>&1 &
emulator_pid=$!

# Read while the emulator starts.
bundle_id="$(bundletool dump manifest --bundle "$aab" --xpath /manifest/@package)" \
  || die "bundletool cannot read the bundle."
[[ -n "$bundle_id" ]] || die "the bundle's manifest names no package."
if [[ -n "$package_id" && "$package_id" != "$bundle_id" ]]; then
  die "the bundle's application ID is not the one --package-id gives."
fi
package_id="$bundle_id"
# A key of this run alone: Google Play signs again with its own, and the upload
# key is not needed here.
"$JAVA_HOME/bin/keytool" -genkeypair -keystore "$scratch/key.p12" -storetype PKCS12 \
  -storepass emulator -alias key -keyalg RSA -keysize 2048 -validity 2 \
  -dname CN=emulator >/dev/null 2>&1 || die "keytool made no key."

until [[ "$(device shell getprop sys.boot_completed 2>/dev/null | tr -d '\r')" == 1 ]]; do
  kill -0 "$emulator_pid" 2>/dev/null || { tail -n 5 "$out_dir/emulator.log" >&2; die "the emulator stopped."; }
  ((SECONDS < boot_limit)) || die "the emulator did not start in ${boot_limit}s; see $out_dir/emulator.log."
  sleep 1
done

step "Install the bundle"
bundletool build-apks --bundle "$aab" --output "$scratch/game.apks" --connected-device \
  --device-id "$serial" --adb "$adb" --ks "$scratch/key.p12" --ks-pass pass:emulator \
  --ks-key-alias key --key-pass pass:emulator
# The AVD may hold a build signed with another key; gone for this run only.
device uninstall "$package_id" >/dev/null 2>&1 || true
bundletool install-apks --apks "$scratch/game.apks" --device-id "$serial" --adb "$adb"
activity="$(device shell cmd package resolve-activity --brief -a android.intent.action.MAIN \
  -c android.intent.category.LAUNCHER "$package_id" | tr -d '\r' | tail -n 1)"
[[ "$activity" == "$package_id"/* ]] || die "the installed game has no screen to open."
uid="$(device shell pm list packages -U "$package_id" | tr -d '\r' \
  | awk -v want="package:$package_id" '$1 == want { sub("uid:", "", $2); print $2 }')"
[[ "$uid" =~ ^[0-9]+$ ]] || die "the installed game has no user ID."
device logcat -G 16M

failed=0
# cold_start NAME SECONDS [am start's extras...]
cold_start() {
  local name="$1" seconds="$2" pid="" now="" front="" problem="" log="$out_dir/$1.log"
  shift 2
  device shell am force-stop "$package_id"
  device logcat -b all -c
  device shell am start -n "$activity" "$@" >/dev/null
  for ((i = 0; i < seconds; i++)); do
    sleep 1
    now="$(device shell pidof "$package_id" | tr -d '\r')" || now=""
    if [[ -z "$pid" ]]; then
      pid="$now"
    elif [[ "$now" != "$pid" ]]; then
      break
    fi
  done
  device exec-out screencap -p >"$out_dir/$name.png" || problem="no screenshot"
  device logcat -b main,system,crash -d -v time --uid="$uid" >"$log" || problem="its log cannot be read"
  front="$(device shell dumpsys activity activities | grep topResumedActivity)" || front=""
  if [[ -z "$pid" || "$now" != "$pid" ]]; then
    problem="it did not stay alive"
  elif [[ "$front" != *" $package_id/"* ]]; then
    problem="it is not in front"
  fi
  if grep -Eq "$crash_lines" "$log"; then
    problem="${problem:+$problem; }it logged a crash"
  fi
  if [[ -z "$problem" ]]; then
    echo "PASS  $name"
  else
    echo "FAIL  $name: $problem ($log)"
    grep -Em 5 -A 2 "$crash_lines" "$log" || true
    failed=1
  fi
}

step "Cold starts"
cold_start 3d 10 --es view 3d
cold_start 2d 6 --es view 2d
cold_start settings 6 --es view 2d --es panel settings

step "Result"
echo "Screenshots and logs: $out_dir (3d.png, 2d.png, settings.png)"
if ((failed)); then
  echo "FAIL: do not upload this bundle."
  exit 1
fi
echo "PASS: look at the three screenshots, then upload."
