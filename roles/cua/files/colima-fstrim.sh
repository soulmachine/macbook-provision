# Runs as root inside cua's colima VM (tasks/colima-fstrim.yml). Prints CHANGED when it writes.
set -eu
changed=""

put() { # $1 = path; the content comes on stdin
  new=$(cat)
  if [ -f "$1" ] && [ "$(cat "$1")" = "$new" ]; then return 0; fi
  mkdir -p "$(dirname "$1")"
  printf '%s\n' "$new" >"$1"
  changed=1
  echo "CHANGED $1"
}

put /etc/systemd/system/fstrim.timer.d/every-10min.conf <<'EOF'
# macbook-provision roles/cua (Q353). The data disk is mounted without discard, so the blocks the
# warm pool frees return to the host only after a trim. Weekly let the host disk fill up.
[Timer]
OnCalendar=
OnCalendar=*:0/10
RandomizedDelaySec=0
EOF

put /etc/systemd/system/fstrim.service.d/all-mounts.conf <<'EOF'
# macbook-provision roles/cua (Q353). --listed-in stops at /etc/fstab, which lacks the data disk
# (/mnt/lima-colima-cua). --all trims every mounted file system.
[Service]
ExecStart=
ExecStart=/sbin/fstrim --all --verbose --quiet-unsupported
EOF

if [ -n "$changed" ]; then
  systemctl daemon-reload
  systemctl restart fstrim.timer
fi
