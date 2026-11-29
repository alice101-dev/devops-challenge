'use strict';

const https = require('node:https');

const MIN_SEVERITY = Number(process.env.MIN_SEVERITY || 4);
const SLACK_TIMEOUT_MS = 5000;

function severityLabel(severity) {
  if (severity >= 7) return 'HIGH';
  if (severity >= 4) return 'MEDIUM';
  return 'LOW';
}

// GuardDuty findings describe different resources (EC2, IAM, S3, EKS, ...).
// Show whatever is present; never assume one shape.
function resourceSummary(resource = {}) {
  const parts = [];

  if (resource.instanceDetails?.instanceId) {
    parts.push(`Instance: ${resource.instanceDetails.instanceId}`);
  }
  if (resource.accessKeyDetails?.userName) {
    parts.push(`IAM user: ${resource.accessKeyDetails.userName}`);
  }
  if (resource.s3BucketDetails?.length) {
    parts.push(`Bucket: ${resource.s3BucketDetails.map((b) => b.name).join(', ')}`);
  }
  if (resource.eksClusterDetails?.name) {
    parts.push(`EKS cluster: ${resource.eksClusterDetails.name}`);
  }
  if (parts.length === 0) {
    parts.push(`Resource: ${resource.resourceType || 'unknown'}`);
  }

  return parts.join(' | ');
}

function buildMessage(finding) {
  return {
    text: `:rotating_light: GuardDuty ${severityLabel(finding.severity)}: ${finding.title}`,
    blocks: [
      {
        type: 'section',
        text: { type: 'mrkdwn', text: `*${finding.title}*\n${finding.description}` },
      },
      {
        type: 'context',
        elements: [
          {
            type: 'mrkdwn',
            text: `Type: ${finding.type} | Severity: ${finding.severity} | Account: ${finding.accountId} | Region: ${finding.region} | ${resourceSummary(finding.resource)}`,
          },
        ],
      },
    ],
  };
}

// Rejects on anything but a 2xx, so a failed post shows up as a Lambda error
// (retried by EventBridge's async invoke, and alarmed on) instead of disappearing.
function postToSlack(webhookUrl, payload) {
  return new Promise((resolve, reject) => {
    const req = https.request(
      webhookUrl,
      { method: 'POST', headers: { 'Content-Type': 'application/json' } },
      (res) => {
        res.resume();
        if (res.statusCode >= 200 && res.statusCode < 300) {
          resolve();
        } else {
          reject(new Error(`Slack returned HTTP ${res.statusCode}`));
        }
      },
    );
    req.setTimeout(SLACK_TIMEOUT_MS, () => req.destroy(new Error('Slack request timed out')));
    req.on('error', reject);
    req.write(JSON.stringify(payload));
    req.end();
  });
}

exports.handler = async (event) => {
  const finding = event.detail;

  if (finding.severity < MIN_SEVERITY) {
    return;
  }

  if (!process.env.SLACK_WEBHOOK_URL) {
    throw new Error('SLACK_WEBHOOK_URL is not set');
  }

  await postToSlack(process.env.SLACK_WEBHOOK_URL, buildMessage(finding));
};

exports.buildMessage = buildMessage;
exports.severityLabel = severityLabel;
exports.resourceSummary = resourceSummary;
