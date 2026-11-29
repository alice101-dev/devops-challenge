#!/usr/bin/env python3
"""Check that every workload using IRSA runs as the service account its IAM role trusts.

For each release in apps/*/helmfile.yaml that uses a local chart, this renders the chart
with `helm template` and finds the pod's service account and its
eks.amazonaws.com/role-arn annotation. It then looks up the irsa-role stack in live/
that creates that role and compares namespace and service account.

A mismatch means pods get AccessDenied on sts:AssumeRoleWithWebIdentity at runtime.

Releases using remote charts (keda, ingress-nginx, ...) are skipped and listed.
Requires: helm, PyYAML.
"""

import pathlib
import re
import subprocess
import sys

import yaml

ROOT = pathlib.Path(__file__).resolve().parent.parent
WORKLOAD_KINDS = {"Deployment", "StatefulSet", "DaemonSet", "Job", "CronJob"}
ROLE_ANNOTATION = "eks.amazonaws.com/role-arn"


def hcl_string(text, key):
    match = re.search(rf'^\s*{key}\s*=\s*"([^"]+)"\s*$', text, re.MULTILINE)
    return match.group(1) if match else None


def irsa_stacks():
    """Map IAM role name -> (namespace, service_account, stack path) from live/."""
    stacks = {}
    for path in sorted(ROOT.glob("live/**/terragrunt.hcl")):
        text = path.read_text()
        if "modules//irsa-role" not in text:
            continue
        rel = path.relative_to(ROOT)
        name = hcl_string(text, "name")
        namespace = hcl_string(text, "namespace")
        service_account = hcl_string(text, "service_account")
        if not (name and namespace and service_account):
            sys.exit(f"{rel}: could not read name/namespace/service_account as plain strings")
        stacks[name] = (namespace, service_account, rel)
    return stacks


def pod_spec(doc):
    spec = doc.get("spec") or {}
    if doc["kind"] == "CronJob":
        spec = spec.get("jobTemplate", {}).get("spec", {})
    return spec.get("template", {}).get("spec", {})


def render(release, chart, namespace, values_files):
    cmd = ["helm", "template", release, str(chart), "--namespace", namespace]
    for values in values_files:
        cmd += ["-f", str(values)]
    out = subprocess.run(cmd, check=True, capture_output=True, text=True).stdout
    return [d for d in yaml.safe_load_all(out) if d]


def main():
    stacks = irsa_stacks()
    errors, checked, skipped = [], [], []

    for helmfile in sorted(ROOT.glob("apps/*/helmfile.yaml")):
        base = helmfile.parent
        for rel in yaml.safe_load(helmfile.read_text()).get("releases", []):
            where = f"{base.name}/{rel['name']}"
            chart = (base / rel["chart"]).resolve()
            if not chart.is_dir():
                skipped.append(where)
                continue

            namespace = rel.get("namespace", "default")
            docs = render(rel["name"], chart, namespace, [base / v for v in rel.get("values", [])])

            role_by_sa = {
                d["metadata"]["name"]: (d["metadata"].get("annotations") or {}).get(ROLE_ANNOTATION)
                for d in docs
                if d.get("kind") == "ServiceAccount"
            }

            for doc in docs:
                if doc.get("kind") not in WORKLOAD_KINDS:
                    continue
                sa = pod_spec(doc).get("serviceAccountName", "default")
                role_arn = role_by_sa.get(sa)
                if not role_arn:
                    continue  # no IRSA for this workload

                role = role_arn.rsplit("/", 1)[-1]
                if role not in stacks:
                    errors.append(f"{where}: role {role} is not created by any irsa-role stack in live/")
                    continue

                want_ns, want_sa, stack = stacks[role]
                if (namespace, sa) != (want_ns, want_sa):
                    errors.append(
                        f"{where}: pods run as {namespace}/{sa}, but role {role} only trusts "
                        f"{want_ns}/{want_sa} ({stack}). Pods will get AccessDenied on "
                        "sts:AssumeRoleWithWebIdentity. Change the values file or the IAM stack, not just one."
                    )
                else:
                    checked.append(f"{where}: {namespace}/{sa} -> {role}")

    for line in checked:
        print(f"ok       {line}")
    for line in skipped:
        print(f"skipped  {line} (remote chart)")
    for line in errors:
        print(f"ERROR    {line}")
    if errors:
        sys.exit(1)


if __name__ == "__main__":
    main()
