import glob
import json
import os
import re
import statistics

HERE = os.path.dirname(os.path.abspath(__file__))
RES = os.path.join(HERE, "results")


C1_VERSIONS = [("main", "Trước"), ("c1", "Cải tiến 1"), ("gop", "Gộp hai cải tiến")]
C2_VERSIONS = [("main", "Trước"), ("c2", "Cải tiến 2"), ("gop", "Gộp hai cải tiến")]


def metrics(path):
    return json.load(open(path))["metrics"]


def med(values):
    values = [v for v in values if v is not None]
    return statistics.median(values) if values else None


def fmt(v, digits=1):
    if v is None:
        return "không có"
    return f"{v:,.{digits}f}".replace(",", " ")


def psql_tables(path):
    rows = []
    lines = open(path).read().splitlines()
    for i, line in enumerate(lines):
        if re.match(r"^-+(\+-+)*$", line.strip()) and i > 0:
            head = [h.strip() for h in lines[i - 1].split("|")]
            vals = [v.strip() for v in lines[i + 1].split("|")]
            rows.append(dict(zip(head, vals)))
    merged = {}
    for r in rows:
        merged.update(r)
    return merged


def exec_ms(path):
    if not os.path.exists(path):
        return None
    m = re.search(r"Execution Time: ([\d.]+) ms", open(path).read())
    return float(m.group(1)) if m else None


def c1_section():
    out = ["## Cải tiến 1: Bảng đọc cho tìm kiếm", ""]
    out.append("| Số booking | Phiên bản | SQL tìm kiếm ms | Tìm kiếm p50 ms | p95 ms | p99 ms | Lượt tìm mỗi giây | Đặt phòng p95 ms | Lỗi |")
    out.append("|---|---|---|---|---|---|---|---|---|")
    extra = []
    for n in ["10000", "100000", "1000000"]:
        for v, name in C1_VERSIONS:
            runs = sorted(glob.glob(os.path.join(RES, f"c1-{v}-{n}-run*.json")))
            if not runs:
                continue
            ms = [metrics(p) for p in runs]
            s = lambda k, stat: med([m.get(k, {}).get(stat) for m in ms])
            sql = exec_ms(os.path.join(RES, f"c1-{v}-{n}-explain-{'old' if v == 'main' else 'new'}.txt"))
            errors = sum(m.get("search_fail", {}).get("count", 0) + m.get("booking_fail", {}).get("count", 0) for m in ms)
            out.append(f"| {int(n):,} | {name} | {fmt(sql, 2)} | {fmt(s('search_ms', 'med'))} | {fmt(s('search_ms', 'p(95)'))} | "
                       f"{fmt(s('search_ms', 'p(99)'))} | {fmt(s('search_ok', 'rate'), 0)} | {fmt(s('booking_ms', 'p(95)'))} | {errors} |".replace(",", " "))
            if v != "main":
                eq = os.path.join(RES, f"c1-{v}-{n}-equivalence.txt")
                ob = os.path.join(RES, f"c1-{v}-{n}-outbox.txt")
                e = psql_tables(eq) if os.path.exists(eq) else {}
                o = psql_tables(ob) if os.path.exists(ob) else {}
                extra.append(f"| {int(n):,} | {name} | {e.get('so_khoang_ket_qua_khac', '?')} trên {e.get('so_khoang_ngay', '?')} | "
                             f"{o.get('so_su_kien_dat_phong', '?')} | {o.get('chua_xu_ly', '?')} | {o.get('p50_ms', '?')} | {o.get('p95_ms', '?')} |".replace(",", " "))
    out += ["", "| Số booking | Phiên bản | Khoảng ngày cho kết quả khác bản cũ | Sự kiện đặt phòng | Chưa xử lý khi kết thúc | Độ trễ Outbox p50 ms | p95 ms |",
            "|---|---|---|---|---|---|---|"] + extra
    return out


def c2_table(prefix_of, title):
    out = ["", title, "",
           "| Phiên bản | Đơn được nhận | Khoảng ngày không ai đặt được | Cặp đơn đặt trùng | Bị từ chối | Lỗi khác | API p50 ms | API p95 ms | Đến kết quả p95 ms |",
           "|---|---|---|---|---|---|---|---|---|"]
    found = False
    for v, name in C2_VERSIONS:
        runs = sorted(glob.glob(os.path.join(RES, f"{prefix_of(v)}-run*.json")))
        if not runs:
            continue
        found = True
        ms = [metrics(p) for p in runs]
        checks = [psql_tables(p.replace(".json", "-check.txt")) for p in runs]
        num = lambda rows, k: med([float(r[k]) for r in rows if r.get(k) not in (None, "")])
        cnt = lambda k: med([m.get(k, {}).get("count", 0) for m in ms])
        total = checks[0].get("don_trong_csdl")
        slots = med([float(r["don_duoc_nhan"]) + float(r["khoang_ngay_khong_ai_dat_duoc"]) for r in checks])
        queued = v != "main"
        out.append(f"| {name} | {fmt(num(checks, 'don_duoc_nhan'), 0)} trên {fmt(slots, 0)} | {fmt(num(checks, 'khoang_ngay_khong_ai_dat_duoc'), 0)} | "
                   f"{fmt(num(checks, 'cap_don_dat_trung'), 0)} | {fmt(num(checks, 'don_bi_tu_choi') if queued else cnt('rejected_overlap'), 0)} | {fmt(cnt('other_errors'), 0)} | "
                   f"{fmt(med([m['reserve_ms']['med'] for m in ms]))} | {fmt(med([m['reserve_ms']['p(95)'] for m in ms]))} | "
                   f"{fmt(num(checks, 'p95_den_ket_qua_ms'), 0) if queued else 'bằng API'} |")
    return out if found else []


def c2_section():
    out = c2_table(lambda v: f"c2-{v}", "## Cải tiến 2: Hàng đợi theo căn hộ, 5 căn hộ")
    out[3:3] = ["Mỗi lần đo gửi đồng thời 200 yêu cầu vào 5 căn hộ, mỗi căn hộ có 20 khoảng ngày không giao nhau và mỗi khoảng có 2 yêu cầu trùng nhau.", ""]
    wide = c2_table(lambda v: f"c2-{v}-a50", "## Cải tiến 2: Hàng đợi theo căn hộ, 50 căn hộ")
    if wide:
        wide[3:3] = ["Mỗi lần đo gửi đồng thời 400 yêu cầu vào 50 căn hộ, mỗi căn hộ có 4 khoảng ngày và mỗi khoảng có 2 yêu cầu trùng nhau.", ""]
    out += wide
    for v, name in C2_VERSIONS:
        p = os.path.join(RES, f"c2-{v}-idempotency.txt")
        if os.path.exists(p):
            out.append(f"\nGửi trùng với cùng Idempotency-Key, {name.lower()}: " + " ".join(re.findall(r'msg="([^"]*)"', open(p).read())))
    return out


lines = ["# Kết quả đo trước và sau cải tiến", "",
         "Các số là trung vị của 3 lần đo. Mỗi lần đo tìm kiếm chạy 45 giây với 50 người dùng ảo, kèm 2 lượt đặt phòng mỗi giây.", ""]
lines += c1_section() + c2_section()
open(os.path.join(RES, "KET_QUA.md"), "w").write("\n".join(lines) + "\n")
print("\n".join(lines))
