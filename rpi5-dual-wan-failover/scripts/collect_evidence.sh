#!/usr/bin/env bash
# Run on the Raspberry Pi from the repo folder: bash scripts/collect_evidence.sh
# Saves system state to logs/system_state.txt (no public IP, no Wi-Fi password).
OUT="$(dirname "$0")/../logs/system_state.txt"
{
  echo "== nmcli dev status =="; nmcli dev status
  echo; echo "== ip addr =="; ip -br addr
  echo; echo "== ip route =="; ip route
  echo; echo "== service status =="; systemctl status wan-failover --no-pager
  echo; echo "== failover log (last 30 lines) =="; tail -n 30 /var/log/wan-failover.log
} > "$OUT" 2>&1
echo "Saved $OUT"
