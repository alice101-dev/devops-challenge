'use strict';

const { test, mock, afterEach } = require('node:test');
const assert = require('node:assert');
const https = require('node:https');
const { EventEmitter } = require('node:events');

const lambda = require('../lambda/index');
const { buildMessage, severityLabel } = lambda;

const ec2Finding = require('../events/ec2-ssh-bruteforce.json');
const iamFinding = require('../events/iam-anomalous-behavior.json');
const s3Finding = require('../events/s3-anomalous-exfiltration.json');

afterEach(() => mock.restoreAll());

// Fake https.request that answers with the given status code.
function fakeSlack(statusCode) {
  const sent = [];
  mock.method(https, 'request', (_url, _options, callback) => {
    const req = new EventEmitter();
    req.write = (body) => sent.push(JSON.parse(body));
    req.setTimeout = () => req;
    req.destroy = () => {};
    req.end = () => {
      const res = new EventEmitter();
      res.statusCode = statusCode;
      res.resume = () => {};
      callback(res);
    };
    return req;
  });
  return sent;
}

test('severityLabel maps GuardDuty severities', () => {
  assert.strictEqual(severityLabel(8), 'HIGH');
  assert.strictEqual(severityLabel(5), 'MEDIUM');
  assert.strictEqual(severityLabel(2), 'LOW');
});

test('buildMessage includes the finding title and instance', () => {
  const message = buildMessage(ec2Finding.detail);

  assert.match(message.text, /SSH brute force/);
  assert.match(message.blocks[1].elements[0].text, /i-0a1b2c3d4e5f60789/);
});

for (const [name, event] of Object.entries({ ec2: ec2Finding, iam: iamFinding, s3: s3Finding })) {
  test(`buildMessage handles the ${name} finding`, () => {
    const message = buildMessage(event.detail);
    assert.ok(message.text.includes(event.detail.title));
    assert.ok(message.blocks[1].elements[0].text.includes(`Type: ${event.detail.type}`));
  });
}

test('buildMessage names the IAM user and the bucket for S3 findings', () => {
  const context = buildMessage(s3Finding.detail).blocks[1].elements[0].text;

  assert.match(context, /IAM user: claims-reports-uploader/);
  assert.match(context, /Bucket: acme-claims-reports-prod/);
  assert.doesNotMatch(context, /undefined/);
});

test('handler posts findings at or above MIN_SEVERITY', async () => {
  process.env.SLACK_WEBHOOK_URL = 'https://hooks.slack.example.invalid/test';
  const sent = fakeSlack(200);

  await lambda.handler(s3Finding);

  assert.strictEqual(sent.length, 1);
  assert.match(sent[0].text, /HIGH/);
});

test('handler skips findings below MIN_SEVERITY', async () => {
  process.env.SLACK_WEBHOOK_URL = 'https://hooks.slack.example.invalid/test';
  const sent = fakeSlack(200);

  await lambda.handler({ detail: { ...ec2Finding.detail, severity: 2 } });

  assert.strictEqual(sent.length, 0);
});

test('handler fails when Slack rejects the message', async () => {
  process.env.SLACK_WEBHOOK_URL = 'https://hooks.slack.example.invalid/test';
  fakeSlack(404);

  await assert.rejects(lambda.handler(iamFinding), /Slack returned HTTP 404/);
});
