#!/usr/bin/env bash
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
SQL="$HERE/../sql"
OUT="${OUT:-/kaggle/working/ket-qua}"
SIZES="${SIZES:-10000 100000 1000000}"
REPEAT="${REPEAT:-5}"
mkdir -p "$OUT"
chmod 777 "$OUT"

step() { printf '\n==> %s\n' "$*"; }

if ! command -v pg_ctlcluster >/dev/null || [ ! -d /usr/lib/postgresql/16 ]; then
  step "Cài PostgreSQL 16, bước này mất khoảng 3 đến 8 phút"
  export DEBIAN_FRONTEND=noninteractive
  echo "Cập nhật danh sách gói"
  apt-get update -qq
  echo "Cài postgresql-common"
  apt-get install -y -qq postgresql-common >/dev/null
  echo "Thêm kho PostgreSQL chính thức"
  /usr/share/postgresql-common/pgdg/apt.postgresql.org.sh -y >/dev/null
  echo "Tải và cài postgresql-16"
  apt-get install -y -q -o Dpkg::Progress-Fancy=0 postgresql-16 | grep -E --line-buffered '^(Get|Setting up)' || true
  [ -d /usr/lib/postgresql/16 ] || { echo "Cài PostgreSQL 16 thất bại" >&2; exit 1; }
  echo "Đã cài xong PostgreSQL 16"
fi
pg_ctlcluster 16 main start 2>/dev/null || true

psql_pg() { su postgres -c "psql -X -q -v ON_ERROR_STOP=1 $*"; }

step "Cấu hình máy"
{
  echo "CPU: $(grep -m1 'model name' /proc/cpuinfo | cut -d: -f2 | xargs)"
  echo "Số nhân: $(nproc)"
  echo "RAM: $(free -g | awk '/Mem:/{print $2}') GB"
  echo "PostgreSQL: $(su postgres -c "psql -XAtc 'show server_version'")"
} | tee "$OUT/cau-hinh.txt"

day() { python3 -c "import datetime,sys;print(datetime.date(2000,1,1)+datetime.timedelta(days=int(sys.argv[1])))" "$1"; }

: > "$OUT/thoi-gian.csv"
for n in $SIZES; do
  maxdays=$(( n / 100 * 7 ))
  s="$(day $(( maxdays / 2 )))"; e="$(day $(( maxdays / 2 + 7 )))"

  step "Tạo CSDL với $n booking"
  su postgres -c "dropdb --if-exists bookify && createdb bookify"
  psql_pg "-d bookify -f '$HERE/schema.sql'" >/dev/null
  psql_pg "-d bookify -v n=$n -f '$SQL/gen_bookings.sql'"
  psql_pg "-d bookify -c ANALYZE"

  step "Truy vấn cũ, khoảng $s đến $e"
  for i in $(seq 1 "$REPEAT"); do
    psql_pg "-d bookify -v s=$s -v e=$e -f '$SQL/explain_old.sql'" > "$OUT/$n-explain-old.txt"
    ms=$(sed -nE 's/.*Execution Time: ([0-9.]+) ms.*/\1/p' "$OUT/$n-explain-old.txt")
    echo "$n,truoc,$ms" >> "$OUT/thoi-gian.csv"; echo "lần $i: $ms ms"
  done

  step "Tạo bảng đọc"
  psql_pg "-d bookify -f '$SQL/read_model.sql'"
  psql_pg "-d bookify -c ANALYZE"

  step "Truy vấn mới, khoảng $s đến $e"
  for i in $(seq 1 "$REPEAT"); do
    psql_pg "-d bookify -v s=$s -v e=$e -f '$SQL/explain_new.sql'" > "$OUT/$n-explain-new.txt"
    ms=$(sed -nE 's/.*Execution Time: ([0-9.]+) ms.*/\1/p' "$OUT/$n-explain-new.txt")
    echo "$n,sau,$ms" >> "$OUT/thoi-gian.csv"; echo "lần $i: $ms ms"
  done

  step "So kết quả cũ và mới trên 300 khoảng ngày"
  psql_pg "-d bookify -v maxdays=$maxdays -f '$SQL/equivalence.sql'" | tee "$OUT/$n-equivalence.txt"
done

step "Tổng hợp"
python3 - "$OUT" <<'PY'
import csv, os, re, statistics, sys
out = sys.argv[1]
rows = list(csv.reader(open(os.path.join(out, "thoi-gian.csv"))))
lines = [open(os.path.join(out, "cau-hinh.txt")).read().strip().replace("\n", "  \n"), "",
         "| Số booking | Trước ms | Sau ms | Nhanh hơn | Khoảng ngày cho kết quả khác |", "|---|---|---|---|---|"]
for n in dict.fromkeys(r[0] for r in rows):
    old = statistics.median(float(r[2]) for r in rows if r[0] == n and r[1] == "truoc")
    new = statistics.median(float(r[2]) for r in rows if r[0] == n and r[1] == "sau")
    m = re.search(r"(\d+)\s*\|\s*(\d+)", open(os.path.join(out, f"{n}-equivalence.txt")).read())
    diff = m.group(2) if m else "?"
    lines.append(f"| {int(n):,} | {old:.2f} | {new:.2f} | {old / new:.0f} lần | {diff} trên 300 |".replace(",", " "))
text = "\n".join(lines) + "\n"
open(os.path.join(out, "KET_QUA_KAGGLE.md"), "w").write(text)
print(text)
PY
