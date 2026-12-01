#!/usr/bin/env bash
set -euo pipefail

BENCH_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO="$(cd "$BENCH_DIR/.." && pwd)"
export BENCH_WORK="${BENCH_WORK:-${TMPDIR:-/tmp}/bookify-bench-work}"
RESULTS="$BENCH_DIR/results"
COMPOSE=(docker compose -p bookify-bench -f "$BENCH_DIR/docker-compose.bench.yml")
NET=bookify-bench_default
K6_IMAGE=grafana/k6:0.54.0
CURL_IMAGE=curlimages/curl:8.10.1
RUNS="${RUNS:-3}"

mkdir -p "$RESULTS"

step() { printf '\n\033[1;36m==> %s\033[0m\n' "$*"; }

ref_of() {
  case "$1" in
    main) echo origin/main ;;
    c1) echo origin/fix/cai-tien-1-read-model ;;
    c2) echo origin/fix/cai-tien-2-booking-queue ;;
    gop) echo origin/feature/gop-cai-tien ;;
    *) echo "Phiên bản không hợp lệ: $1" >&2; exit 1 ;;
  esac
}

has_read_model() { [ "$1" = c1 ] || [ "$1" = gop ]; }

has_queue() { [ "$1" = c2 ] || [ "$1" = gop ]; }

day() { python3 -c "import datetime,sys;print(datetime.date(2000,1,1)+datetime.timedelta(days=int(sys.argv[1])))" "$1"; }

psql_db() { "${COMPOSE[@]}" exec -T bookify-db psql -U postgres -d bookify -v ON_ERROR_STOP=1 -q "$@"; }

curl_net() { docker run --rm --network "$NET" "$CURL_IMAGE" "$@"; }

k6_run() {
  docker run --rm --network "$NET" \
    -v "$BENCH_DIR/k6:/scripts:ro" -v "$RESULTS:/results" \
    -e BASE_URL=http://api:8080 "$@"
}

prepare() {
  step "Lấy code mới nhất của các nhánh"
  git -C "$REPO" fetch origin
  git -C "$REPO" worktree prune
  mkdir -p "$BENCH_WORK"

  for v in main c1 c2 gop; do
    local wt="$BENCH_WORK/wt-$v" ref
    ref="$(ref_of "$v")"
    step "Chuẩn bị worktree $v từ $ref"
    if [ -d "$wt" ]; then
      git -C "$wt" checkout -q -f --detach "$ref"
    else
      git -C "$REPO" worktree add --detach "$wt" "$ref"
    fi
    grep -qx '.containers' "$wt/.dockerignore" || printf '\n.containers\n' >> "$wt/.dockerignore"

    step "Build image bookify-bench:$v"
    docker build -q -t "bookify-bench:$v" -f "$wt/src/Bookify.Api/Dockerfile" "$wt"
  done

  step "Dùng chung client secret Keycloak của main cho mọi phiên bản"
  local settings="$BENCH_WORK/wt-main/src/Bookify.Api/appsettings.Development.json"
  {
    printf 'Keycloak__AdminClientSecret=%s\n' "$(sed -nE 's/.*"AdminClientSecret": *"([^"]+)".*/\1/p' "$settings")"
    printf 'Keycloak__AuthClientSecret=%s\n' "$(sed -nE 's/.*"AuthClientSecret": *"([^"]+)".*/\1/p' "$settings")"
  } > "$BENCH_WORK/secrets.env"
  chmod 600 "$BENCH_WORK/secrets.env"

  if [ ! -d "$BENCH_WORK/keycloak-data" ]; then
    step "Sao chép dữ liệu Keycloak hiện có sang môi trường đo"
    cp -R "$REPO/.containers/identity" "$BENCH_WORK/keycloak-data"
  fi

  step "Tải image k6 và curl"
  docker pull -q "$K6_IMAGE"
  docker pull -q "$CURL_IMAGE"
}

infra_up() {
  step "Khởi động Keycloak và Redis cho môi trường đo"
  "${COMPOSE[@]}" up -d bookify-idp bookify-redis
  for _ in $(seq 1 90); do
    if curl_net -sf -o /dev/null http://bookify-idp:8080/realms/bookify; then echo "Keycloak sẵn sàng"; return; fi
    sleep 2
  done
  echo "Keycloak không lên được" >&2; exit 1
}

reset_db() {
  step "Tạo lại PostgreSQL trống"
  "${COMPOSE[@]}" rm -sfv bookify-db >/dev/null 2>&1 || true
  "${COMPOSE[@]}" up -d bookify-db
  for _ in $(seq 1 60); do
    if psql_db -c 'select 1' >/dev/null 2>&1; then echo "PostgreSQL sẵn sàng"; return; fi
    sleep 1
  done
  echo "PostgreSQL không lên được" >&2; exit 1
}

start_api() {
  step "Chạy API phiên bản $1"
  "${COMPOSE[@]}" exec -T bookify-redis redis-cli FLUSHALL >/dev/null
  API_IMAGE="bookify-bench:$1" "${COMPOSE[@]}" up -d --force-recreate --no-deps api
  for _ in $(seq 1 90); do
    if curl_net -sf -o /dev/null http://api:8080/health; then echo "API sẵn sàng"; return; fi
    sleep 2
  done
  "${COMPOSE[@]}" logs --tail 40 api
  echo "API không lên được" >&2; exit 1
}

bench_c1() {
  local v="$1" n="$2"
  local tag="c1-$v-$n" maxdays=$(( n / 100 * 7 ))
  reset_db
  start_api "$v"

  step "Sinh $n booking lịch sử"
  psql_db -v n="$n" < "$BENCH_DIR/sql/gen_bookings.sql"
  if has_read_model "$v"; then
    step "Điền bảng đọc từ các booking vừa sinh"
    psql_db < "$BENCH_DIR/sql/read_model.sql"
  fi
  psql_db -c 'ANALYZE'

  local s e
  s="$(day $(( maxdays / 2 )))"; e="$(day $(( maxdays / 2 + 7 )))"
  step "EXPLAIN ANALYZE truy vấn tìm kiếm, khoảng $s đến $e"
  for q in old new; do
    if [ "$q" = new ] && ! has_read_model "$v"; then continue; fi
    for _ in 1 2 3; do psql_db -v s="$s" -v e="$e" < "$BENCH_DIR/sql/explain_$q.sql" > "$RESULTS/$tag-explain-$q.txt"; done
    printf '%s: ' "$q"; grep -E 'Execution Time' "$RESULTS/$tag-explain-$q.txt"
  done

  if has_read_model "$v"; then
    step "So kết quả truy vấn cũ và mới trên 300 khoảng ngày"
    psql_db -v maxdays="$maxdays" < "$BENCH_DIR/sql/equivalence.sql" | tee "$RESULTS/$tag-equivalence.txt"
  fi

  step "Làm nóng 15 giây"
  k6_run -e MAXDAYS="$maxdays" -e DURATION=15s "$K6_IMAGE" run --quiet /scripts/search.js >/dev/null

  for r in $(seq 1 "$RUNS"); do
    step "Đo $tag lần $r"
    k6_run -e MAXDAYS="$maxdays" "$K6_IMAGE" run --summary-export "/results/$tag-run$r.json" /scripts/search.js
  done

  step "Độ trễ xử lý Outbox"
  psql_db < "$BENCH_DIR/sql/outbox_lag.sql" | tee "$RESULTS/$tag-outbox.txt"
}

bench_c2() {
  local v="$1" apts="${2:-5}" slots="${3:-20}"
  local prefix="c2-$v"
  [ "$apts" = 5 ] || prefix="c2-$v-a$apts"
  reset_db
  start_api "$v"

  for r in $(seq 1 "$RUNS"); do
    local tag="$prefix-run$r" base=$(( 146100 + r * 1000 ))
    local lo hi
    lo="$(day "$base")"; hi="$(day $(( base + 999 )))"
    step "Đặt phòng đồng thời $tag"
    k6_run -e RUN="$r" -e APTS="$apts" -e SLOTS="$slots" "$K6_IMAGE" run --summary-export "/results/$tag.json" /scripts/contention.js

    if has_queue "$v"; then
      step "Chờ hàng đợi xử lý hết"
      for _ in $(seq 1 120); do
        [ "$(psql_db -Atc 'select count(*) from bookings where status = 0')" = 0 ] && break
        sleep 1
      done
    fi

    step "Kiểm tra kết quả trong CSDL"
    {
      psql_db -v lo="$lo" -v hi="$hi" -v slots=$(( apts * slots )) < "$BENCH_DIR/sql/c2_check.sql"
      if has_queue "$v"; then psql_db -v lo="$lo" -v hi="$hi" < "$BENCH_DIR/sql/c2_queue_time.sql"; fi
    } | tee "$RESULTS/$tag-check.txt"
  done

  [ "$apts" = 5 ] || return 0
  step "Gửi trùng một yêu cầu với cùng Idempotency-Key"
  k6_run "$K6_IMAGE" run --quiet /scripts/idempotency.js 2>&1 | grep -E 'Lần|Kết luận' | tee "$RESULTS/c2-$v-idempotency.txt"
}

down() {
  step "Dừng môi trường đo"
  "${COMPOSE[@]}" down -v
}

cmd="${1:-}"; shift || true
case "$cmd" in
  prepare) prepare ;;
  infra) infra_up ;;
  c1) bench_c1 "$@" ;;
  c2) bench_c2 "$@" ;;
  down) down ;;
  *) echo "Dùng: bench.sh prepare | infra | c1 <main|c1|gop> <số booking> | c2 <main|c2|gop> [số căn hộ] [số khoảng mỗi căn] | down" ;;
esac
