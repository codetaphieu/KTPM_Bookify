import { Counter, Trend } from 'k6/metrics';
import { apartmentIds, day, login, reserve } from './common.js';

const APTS = Number(__ENV.APTS || 5);
const SLOTS = Number(__ENV.SLOTS || 20);
const DUP = 2;
const RUN = Number(__ENV.RUN || 1);

const reserveMs = new Trend('reserve_ms', true);
const accepted = new Counter('accepted');
const rejectedOverlap = new Counter('rejected_overlap');
const otherErrors = new Counter('other_errors');

export const options = {
  summaryTrendStats: ['avg', 'med', 'p(90)', 'p(95)', 'p(99)', 'max'],
  scenarios: {
    burst: { executor: 'per-vu-iterations', vus: APTS * SLOTS * DUP, iterations: 1, maxDuration: '2m' },
  },
};

export function setup() {
  return Object.assign(login(), { apartments: apartmentIds().slice(0, APTS) });
}

export default function (data) {
  const i = __VU - 1;
  const apartment = data.apartments[Math.floor(i / (SLOTS * DUP))];
  const slot = (i % (SLOTS * DUP)) % SLOTS;
  const start = 146100 + RUN * 1000 + slot * 10;

  const res = reserve(data, apartment, day(start), day(start + 3));
  reserveMs.add(res.timings.duration);

  if (res.status === 201 || res.status === 202) accepted.add(1);
  else if (res.status === 400 && String(res.body).includes('Booking.Overlap')) rejectedOverlap.add(1);
  else otherErrors.add(1);
}
