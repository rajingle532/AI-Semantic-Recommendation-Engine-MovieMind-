#!/bin/bash
# Lightweight NRPE memory check plugin for Ubuntu Linux
# Exit codes: 0=OK, 1=WARNING, 2=CRITICAL, 3=UNKNOWN

WARN_PCT=${1:-80}
CRIT_PCT=${2:-90}

MEM_INFO=$(free -m | awk 'NR==2{printf "%s %s", $2, $3}')
TOTAL_MB=$(echo "$MEM_INFO" | awk '{print $1}')
USED_MB=$(echo "$MEM_INFO" | awk '{print $2}')

if [ -z "$TOTAL_MB" ] || [ "$TOTAL_MB" -eq 0 ]; then
  echo "MEMORY UNKNOWN - Could not read memory stats"
  exit 3
fi

USED_PCT=$(( USED_MB * 100 / TOTAL_MB ))
FREE_PCT=$(( 100 - USED_PCT ))

if [ "$USED_PCT" -ge "$CRIT_PCT" ]; then
  echo "MEMORY CRITICAL - Used: ${USED_MB}MB/${TOTAL_MB}MB (${USED_PCT}% used, ${FREE_PCT}% free)|mem_used_pct=${USED_PCT}%;${WARN_PCT};${CRIT_PCT};0;100"
  exit 2
elif [ "$USED_PCT" -ge "$WARN_PCT" ]; then
  echo "MEMORY WARNING - Used: ${USED_MB}MB/${TOTAL_MB}MB (${USED_PCT}% used, ${FREE_PCT}% free)|mem_used_pct=${USED_PCT}%;${WARN_PCT};${CRIT_PCT};0;100"
  exit 1
else
  echo "MEMORY OK - Used: ${USED_MB}MB/${TOTAL_MB}MB (${USED_PCT}% used, ${FREE_PCT}% free)|mem_used_pct=${USED_PCT}%;${WARN_PCT};${CRIT_PCT};0;100"
  exit 0
fi
