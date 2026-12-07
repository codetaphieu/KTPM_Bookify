import { apartmentIds, day, login, reserve } from './common.js';

export const options = { iterations: 1, vus: 1 };

export function setup() {
  return Object.assign(login(), { apartments: apartmentIds() });
}

function bookingId(res) {
  try {
    const body = res.json();
    return typeof body === 'string' ? body : body.bookingId;
  } catch (e) {
    return null;
  }
}

export default function (data) {
  const key = `bench-${Date.now()}`;
  const start = 150000;
  const first = reserve(data, data.apartments[0], day(start), day(start + 2), { 'Idempotency-Key': key });
  const second = reserve(data, data.apartments[0], day(start), day(start + 2), { 'Idempotency-Key': key });

  console.log(`Lần 1: HTTP ${first.status}, mã đơn ${bookingId(first)}`);
  console.log(`Lần 2: HTTP ${second.status}, mã đơn ${bookingId(second)}`);
  const same = bookingId(first) !== null && bookingId(first) === bookingId(second);
  console.log(`Kết luận: ${same ? 'cùng một đơn' : 'không trả về cùng một đơn'}`);
}
