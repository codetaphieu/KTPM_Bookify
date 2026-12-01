import http from 'k6/http';
import { Counter, Trend } from 'k6/metrics';
import { BASE, apartmentIds, day, login, reserve } from './common.js';

const searchMs = new Trend('search_ms', true);
const bookingMs = new Trend('booking_ms', true);
const searchOk = new Counter('search_ok');
const searchFail = new Counter('search_fail');
const bookingOk = new Counter('booking_ok');
const bookingFail = new Counter('booking_fail');

const MAXDAYS = Number(__ENV.MAXDAYS || 700);
const DURATION = __ENV.DURATION || '45s';

export const options = {
  summaryTrendStats: ['avg', 'med', 'p(90)', 'p(95)', 'p(99)', 'max'],
  scenarios: {
    search: { executor: 'constant-vus', vus: Number(__ENV.VUS || 50), duration: DURATION, exec: 'search' },
    booking: {
      executor: 'constant-arrival-rate', rate: Number(__ENV.BOOK_RATE || 2), timeUnit: '1s',
      duration: DURATION, preAllocatedVUs: 10, maxVUs: 40, exec: 'book',
    },
  },
};

export function setup() {
  return Object.assign(login(), { apartments: apartmentIds() });
}

export function search() {
  const start = Math.floor(Math.random() * MAXDAYS);
  const len = 3 + Math.floor(Math.random() * 8);
  const res = http.get(`${BASE}/api/v1/apartments?startDate=${day(start)}&endDate=${day(start + len)}`);
  searchMs.add(res.timings.duration);
  if (res.status === 200) searchOk.add(1); else searchFail.add(1);
}

export function book(data) {
  const apartment = data.apartments[Math.floor(Math.random() * data.apartments.length)];
  const start = 109600 + Math.floor(Math.random() * 30000);
  const res = reserve(data, apartment, day(start), day(start + 2));
  bookingMs.add(res.timings.duration);
  if (res.status === 201 || res.status === 202) bookingOk.add(1); else bookingFail.add(1);
}
