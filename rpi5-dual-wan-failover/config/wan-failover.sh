#!/usr/bin/env bash
PRIMARY=eth0; BACKUP=wlan0
TARGETS=(1.1.1.1 8.8.8.8)
INTERVAL=5; FAIL_N=3; RECOVER_N=3
LOG=/var/log/wan-failover.log

log(){ echo "$(date '+%F %T') $*" | tee -a "$LOG"; logger -t wan-failover "$*"; }
gw(){ nmcli -g IP4.GATEWAY device show "$1"; }
up(){ for t in "${TARGETS[@]}"; do ping -I "$1" -c1 -W2 "$t" >/dev/null 2>&1 && return 0; done; return 1; }

set_active(){   # $1 = interface to prefer
  local a=$1 b=$BACKUP; [ "$a" = "$BACKUP" ] && b=$PRIMARY
  ip route replace default via "$(gw $a)" dev "$a" metric 50
  ip route replace default via "$(gw $b)" dev "$b" metric 200
}

active=$PRIMARY; fails=0; oks=0
log "started, active=$active"
while sleep "$INTERVAL"; do
  if [ "$active" = "$PRIMARY" ]; then
    if up $PRIMARY; then fails=0
    else
      fails=$((fails+1)); log "WARN $PRIMARY probe failed ($fails/$FAIL_N)"
      if [ $fails -ge $FAIL_N ]; then
        if up $BACKUP; then set_active $BACKUP; active=$BACKUP; oks=0
          log "FAILOVER $PRIMARY -> $BACKUP"
        else log "ERROR both uplinks down"; fi
      fi
    fi
  else
    if up $PRIMARY; then
      oks=$((oks+1))
      if [ $oks -ge $RECOVER_N ]; then set_active $PRIMARY; active=$PRIMARY; fails=0
        log "RECOVERY $BACKUP -> $PRIMARY"
      fi
    else oks=0; fi
  fi
done
