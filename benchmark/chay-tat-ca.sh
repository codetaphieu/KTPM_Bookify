#!/usr/bin/env bash
set -euo pipefail

B="$(cd "$(dirname "$0")" && pwd)/bench.sh"
START=$(date +%s)

"$B" prepare
"$B" infra

for n in 10000 100000 1000000; do
  for v in main c1 gop; do
    "$B" c1 "$v" "$n"
  done
done

for v in main c2 gop; do
  "$B" c2 "$v"
  "$B" c2 "$v" 50 4
done

python3 "$(dirname "$B")/summarize.py"
"$B" down

printf '\nHoàn tất sau %d phút\n' $(( ($(date +%s) - START) / 60 ))
