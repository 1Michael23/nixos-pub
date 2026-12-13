#!/usr/bin/env bash
# Generates Grafana's secret_key and initial admin password on first boot.
# Placeholders @dataDir@, @db@ and @secretsDir@ are substituted by the
# grafana.nix module (builtins.replaceStrings); do not run this file
# directly with real paths substituted by hand.
#
# The guard refuses when grafana.db exists but the key is gone: a fresh key
# would silently corrupt the stored secrets. Recovery is restore from backup
# or delete grafana.db and restart this unit (see observability.md, Grafana);
# RemainAfterExit means restarting grafana alone never re-runs this.
set -euo pipefail
dataDir=@dataDir@
db=@db@
dir=@secretsDir@
# grafana's home (dataDir) exists, but enforce the perms anyway.
install -d -m 0700 -o grafana -g grafana "$dataDir" "$dir"
if [ -s "$db" ] && [ ! -s "$dir/secret-key" ]; then
  echo "grafana-init-secrets: $db exists but $dir/secret-key is missing." >&2
  echo "Refusing to generate a new key for an existing database." >&2
  echo "Restore the key from backup, or delete $db and restart this unit." >&2
  exit 1
fi
if [ ! -s "$dir/secret-key" ]; then
  openssl rand -hex 32 > "$dir/secret-key.tmp"
  chmod 0400 "$dir/secret-key.tmp"
  mv "$dir/secret-key.tmp" "$dir/secret-key"
fi
if [ ! -s "$db" ]; then
  # First boot: mint the bootstrap password (only matters until the
  # human changes it in the UI).
  if [ ! -s "$dir/initial-admin-password" ]; then
    openssl rand -base64 18 > "$dir/initial-admin-password.tmp"
    chmod 0400 "$dir/initial-admin-password.tmp"
    mv "$dir/initial-admin-password.tmp" "$dir/initial-admin-password"
  fi
elif [ ! -s "$dir/initial-admin-password" ]; then
  # DB exists, so Grafana ignores admin_password, but its $__file{} still
  # has to resolve or Grafana refuses to start: write an unusable filler.
  echo "grafana-init-secrets: $db exists; writing a placeholder initial-admin-password." >&2
  echo "Reset the admin password with 'grafana cli admin reset-admin-password'" >&2
  echo "if you are locked out (see observability.md, Grafana)." >&2
  openssl rand -base64 18 > "$dir/initial-admin-password.tmp"
  chmod 0400 "$dir/initial-admin-password.tmp"
  mv "$dir/initial-admin-password.tmp" "$dir/initial-admin-password"
fi
