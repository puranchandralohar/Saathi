import { test } from 'node:test';
import assert from 'node:assert/strict';
import { runScamRules, rulesToResult } from '../src/scamRules.js';

const scam = (t) => assert.equal(runScamRules(t).verdict, 'scam', t);
const notScam = (t) => assert.notEqual(runScamRules(t).verdict, 'scam', t);

test('fake KYC with link is a scam', () => {
  scam('Dear customer your SBI KYC will expire today. Update now: http://sbi-kyc-update.xyz/login');
});

test('digital arrest is a scam', () => {
  scam('This is CBI officer. A parcel in your name has drugs. You are under digital arrest, stay on video call.');
});

test('OTP request is flagged', () => {
  const r = runScamRules('Please share the OTP you received to complete your refund');
  assert.ok(r.signals.includes('otp_request'));
});

test('APK link is a scam', () => {
  scam('Download PM Kisan app: https://bit.ly/abc123/pmkisan.apk');
});

test('lookalike bank domain', () => {
  const r = runScamRules('Your account is blocked. Visit hdfcbank-secure-login.com to unblock');
  assert.ok(r.signals.includes('lookalike_domain'));
  assert.equal(r.verdict, 'scam');
});

test('real bank domain is not a lookalike', () => {
  const r = runScamRules('Statement is ready on https://www.hdfcbank.com');
  assert.ok(!r.signals.includes('lookalike_domain'));
});

test('ordinary family message is not a scam', () => {
  notScam('Papa, I will reach home by 7. Please eat dinner on time.');
  assert.equal(rulesToResult(runScamRules('Good morning! Have a nice day')).verdict, 'not_sure');
});

test('Hindi KYC scam', () => {
  const r = runScamRules('आपका केवाईसी अपडेट नहीं हुआ, खाता बंद हो जाएगा। तुरंत लिंक पर क्लिक करें bit.ly/x1');
  assert.notEqual(r.verdict, 'none');
});
