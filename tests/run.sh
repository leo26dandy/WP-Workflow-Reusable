#!/usr/bin/env bash
# Tests for .github/workflows/wp-deploy.yml. Needs bash, yq (v4) and rsync.
# It takes the real "Validate inputs" and "Deploy" scripts out of the workflow
# and runs them locally. A fake "ssh" runs the remote commands on this machine.
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
wf="$root/.github/workflows/wp-deploy.yml"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
failures=0

bad() { echo "FAIL: $*"; failures=$((failures + 1)); }
ok() { echo "ok: $*"; }

step() {
  yq ".jobs.deploy.steps[] | select(.name == \"$1\") | .run" "$wf" > "$2"
  grep -q 'set -euo pipefail' "$2" || { echo "Could not read step '$1' from $wf"; exit 1; }
}
step "Validate inputs" "$work/validate.sh"
step "Deploy" "$work/deploy.sh"

# ---------- Validate inputs ----------

site="$work/repo/site"
mkdir -p "$work/repo/x" "$site"
for d in wp-includes wp-admin wp-content/uploads/2026 a \
  wp-content/themes/my-theme wp-content/themes/my.theme_v2-1 \
  wp-content/plugins/my-plugin wp-content/mu-plugins/my-mu; do
  mkdir -p "$site/$d"
done

# validate <pass|fail> <theme_path> <plugin_path> [<expected message part>] [<environment>]
validate() {
  local expect="$1" theme="$2" plugin="$3" want="${4:-}" environment="${5-production}"
  local out rc=0
  out="$(cd "$site" && env ENVIRONMENT="$environment" HAS_KEY=true HAS_KNOWN_HOSTS=true \
    SSH_HOST=example.com SSH_USER=deploy SSH_PORT=22 BACKUP_KEEP=5 REMOTE_PATH=/var/www/html \
    FILE_OWNER="" BACKUP_DIR="" COMPOSER_DIR="" NPM_DIR="" \
    THEME_PATH="$theme" PLUGIN_PATH="$plugin" bash "$work/validate.sh" 2>&1)" || rc=$?
  local name="theme='$theme' plugin='$plugin' environment='$environment'"
  # Do not print "::error::" lines as they are: they would show as annotations.
  out="${out//::error::/error: }"
  if [[ "$expect" == pass ]]; then
    if [[ "$rc" -eq 0 ]]; then ok "accepted $name"; else bad "should pass: $name: $out"; fi
  elif [[ "$rc" -eq 0 ]]; then
    bad "should fail: $name"
  elif [[ "$out" != *"$want"* ]]; then
    bad "failed for another reason: $name: $out"
  else
    ok "refused $name"
  fi
}

# Good cases first: they prove the fixture and the extracted script work.
validate pass wp-content/themes/my-theme ""
validate pass wp-content/themes/my.theme_v2-1 ""
validate pass "" wp-content/plugins/my-plugin
validate pass "" wp-content/mu-plugins/my-mu
validate pass wp-content/themes/my-theme wp-content/plugins/my-plugin
validate pass wp-content/themes/my-theme wp-content/mu-plugins/my-mu

theme_msg="theme_path must be one folder"
for p in wp-includes wp-admin wp-content/uploads/2026 a wp-content wp-content/themes \
  wp-content/themes/.. wp-content/themes/. wp-content/themes/my-theme/ ../x \
  ./wp-content/themes/my-theme wp-content/themes/my-theme/sub wp-content/plugins/my-plugin; do
  validate fail "$p" "" "$theme_msg"
done

plugin_msg="plugin_path must be one folder"
for p in wp-includes wp-admin wp-content/uploads/2026 a wp-content/plugins wp-content/plugins/.. wp-content/mu-plugins \
  wp-content/mu-plugins/.. wp-content/mu-plugins/. wp-content/themes/my-theme ../x; do
  validate fail "" "$p" "$plugin_msg"
done

validate fail wp-content/themes/my-theme wp-content/themes/my-theme "must be different"
validate fail wp-content/themes/missing "" "not found in the repository"
validate fail "" "" "Set theme_path, plugin_path, or both"
validate fail wp-content/themes/my-theme "" "environment is empty" ""
validate fail wp-content/themes/my-theme "" "environment is empty" " "
validate fail wp-content/themes/my-theme "" "environment is empty" $' \t '

# ---------- Deploy (fake ssh, real rsync) ----------

server="$work/server"
src="$work/src"
mkdir -p "$work/bin" \
  "$server/wp-content/mu-plugins/my-mu" "$server/wp-content/mu-plugins/other-mu" \
  "$server/wp-content/themes/my-theme" "$server/wp-content/themes/other-theme" \
  "$src/wp-content/mu-plugins/my-mu" "$src/wp-content/themes/my-theme/vendor/bin"
echo old > "$server/wp-content/mu-plugins/my-mu/stale.php"
echo loader > "$server/wp-content/mu-plugins/loader.php"
echo single > "$server/wp-content/mu-plugins/single-file.php"
echo keep > "$server/wp-content/mu-plugins/other-mu/keep.php"
echo old > "$server/wp-content/themes/my-theme/old.php"
echo keep > "$server/wp-content/themes/other-theme/style.css"
echo new > "$src/wp-content/mu-plugins/my-mu/new.php"
echo css > "$src/wp-content/themes/my-theme/style.css"
printf '#!/bin/sh\necho tool\n' > "$src/wp-content/themes/my-theme/vendor/bin/tool"
chmod 600 "$src/wp-content/themes/my-theme/style.css"
chmod 700 "$src/wp-content/themes/my-theme/vendor/bin/tool"

# Fake ssh: drop the host name and run the command here.
cat > "$work/bin/ssh" <<'EOF'
#!/usr/bin/env bash
shift
exec bash -c "$*"
EOF
chmod +x "$work/bin/ssh"

# Backup folder with old workflow backups and the user's own folders.
# With BACKUP_KEEP=2 the prune keeps the new backup and wpd-2-1 only.
b="$work/backups"
mkdir -p "$b/wpd-1-1" "$b/wpd-2-1" "$b/2024-01" "$b/my-notes" "$b/wpd-old"
touch -d '5 days ago' "$b/2024-01" "$b/my-notes" "$b/wpd-old"
touch -d '3 days ago' "$b/wpd-1-1"
touch -d '2 days ago' "$b/wpd-2-1"

rc=0
(cd "$src" && env PATH="$work/bin:$PATH" GITHUB_RUN_ID=100 GITHUB_RUN_ATTEMPT=1 \
  GITHUB_OUTPUT="$work/output" REMOTE_PATH="$server" \
  THEME_PATH=wp-content/themes/my-theme PLUGIN_PATH=wp-content/mu-plugins/my-mu \
  BACKUP=true BACKUP_DIR="$b" BACKUP_KEEP=2 FIX_PERMISSIONS=true \
  FILE_OWNER="" WP_CACHE_FLUSH=false bash -e "$work/deploy.sh") > "$work/deploy.log" 2>&1 || rc=$?
if [[ "$rc" -ne 0 ]]; then
  sed 's/::error::/error: /' "$work/deploy.log"
  bad "deploy exited with $rc"
fi

# check <name> <command...>: the test passes when the command succeeds.
check() { local name="$1"; shift; if "$@"; then ok "$name"; else bad "$name"; fi; }
mode() { stat -c %a "$1"; }
mu="$server/wp-content/mu-plugins"
th="$server/wp-content/themes"
check "deploy status is success" grep -qx status=success "$work/output"
check "mu-plugins/loader.php survives" test -f "$mu/loader.php"
check "mu-plugins/single-file.php survives" test -f "$mu/single-file.php"
check "mu-plugins/other-mu survives" test -f "$mu/other-mu/keep.php"
check "other theme survives" test -f "$th/other-theme/style.css"
check "new mu-plugin file is deployed" test -f "$mu/my-mu/new.php"
check "stale mu-plugin file is deleted" test ! -e "$mu/my-mu/stale.php"
check "stale theme file is deleted" test ! -e "$th/my-theme/old.php"
check "no nested my-mu/my-mu folder" test ! -e "$mu/my-mu/my-mu"
check "plain file becomes 644" test "$(mode "$th/my-theme/style.css")" = 644
check "executable file keeps x (755)" test "$(mode "$th/my-theme/vendor/bin/tool")" = 755
check "folder becomes 755" test "$(mode "$th/my-theme/vendor/bin")" = 755
check "backup holds the old mu-plugin" test -f "$b/wpd-100-1/plugin/stale.php"
check "prune keeps the newest older backup" test -d "$b/wpd-2-1"
check "prune removes the oldest wpd- backup" test ! -e "$b/wpd-1-1"
check "prune keeps a user folder that looks like a date" test -d "$b/2024-01"
check "prune keeps a user folder" test -d "$b/my-notes"
check "prune keeps a wpd- folder that is not <id>-<attempt>" test -d "$b/wpd-old"

# ---------- Concurrency ----------

group="$(yq '.jobs.deploy.concurrency.group' "$wf")"
cancel="$(yq '.jobs.deploy.concurrency.cancel-in-progress' "$wf")"
has() { [[ "$1" == *"$2"* ]]; }
check "concurrency group has the host" has "$group" inputs.ssh_host
check "concurrency group has the port" has "$group" inputs.ssh_port
check "concurrency group has the WordPress root" has "$group" inputs.remote_path
check "concurrency group has no secrets" test "${group/secrets./}" = "$group"
check "cancel-in-progress is false" test "$cancel" = false

echo
if [[ "$failures" -gt 0 ]]; then
  echo "$failures test(s) failed."
  exit 1
fi
echo "All tests passed."
