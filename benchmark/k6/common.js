import http from 'k6/http';

export const BASE = __ENV.BASE_URL || 'http://api:8080';

const JSON_HEADERS = { 'Content-Type': 'application/json' };

export function day(offset) {
  return new Date(Date.UTC(2000, 0, 1) + offset * 86400000).toISOString().slice(0, 10);
}

export function login() {
  const email = `bench-${Date.now()}-${Math.floor(Math.random() * 1e9)}@bench.local`;
  const password = 'Bench@12345';

  let res = http.post(`${BASE}/api/v1/users/register`,
    JSON.stringify({ email, firstName: 'Bench', lastName: 'User', password }), { headers: JSON_HEADERS });
  if (res.status !== 200) throw new Error(`Đăng ký thất bại: ${res.status} ${res.body}`);

  res = http.post(`${BASE}/api/v1/users/login`, JSON.stringify({ email, password }), { headers: JSON_HEADERS });
  if (res.status !== 200) throw new Error(`Đăng nhập thất bại: ${res.status} ${res.body}`);
  const token = res.json('accessToken');

  res = http.get(`${BASE}/api/v1/users/me`, { headers: { Authorization: `Bearer ${token}` } });
  if (res.status !== 200) throw new Error(`Không lấy được người dùng: ${res.status} ${res.body}`);

  return { token, userId: res.json('id') };
}

export function apartmentIds() {
  const res = http.get(`${BASE}/api/v1/apartments?startDate=2999-01-01&endDate=2999-01-02`);
  if (res.status !== 200) throw new Error(`Không lấy được danh sách căn hộ: ${res.status}`);
  return res.json().map((a) => a.id).sort();
}

export function reserve(data, apartmentId, start, end, extraHeaders) {
  return http.post(`${BASE}/api/v1/bookings`,
    JSON.stringify({ apartmentId, userId: data.userId, startDate: start, endDate: end }),
    { headers: Object.assign({ Authorization: `Bearer ${data.token}` }, JSON_HEADERS, extraHeaders || {}) });
}
