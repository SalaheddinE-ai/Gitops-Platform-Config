#!/usr/bin/env bash
# Fetch the k3s kubeconfig from the server through SSM Run Command.
# Inputs (environment): AWS_REGION INSTANCE_ID PUBLIC_IP CONTEXT KUBECONFIG_OUT
set -euo pipefail

echo "Waiting for the instance to register with SSM..."
for _ in $(seq 1 60); do
  status=$(aws ssm describe-instance-information \
    --filters "Key=InstanceIds,Values=${INSTANCE_ID}" \
    --query 'InstanceInformationList[0].PingStatus' --output text 2>/dev/null || true)
  [ "$status" = "Online" ] && break
  sleep 10
done
[ "$status" = "Online" ] || { echo "SSM agent never came online" >&2; exit 1; }

echo "Waiting for k3s and reading the kubeconfig..."
for _ in $(seq 1 40); do
  cmd_id=$(aws ssm send-command --instance-ids "$INSTANCE_ID" \
    --document-name AWS-RunShellScript \
    --parameters 'commands=["test -s /etc/rancher/k3s/k3s.yaml && cat /etc/rancher/k3s/k3s.yaml"]' \
    --query 'Command.CommandId' --output text)
  sleep 5
  aws ssm wait command-executed --command-id "$cmd_id" --instance-id "$INSTANCE_ID" 2>/dev/null || true
  out=$(aws ssm get-command-invocation --command-id "$cmd_id" --instance-id "$INSTANCE_ID" \
    --query 'StandardOutputContent' --output text)
  if grep -q "certificate-authority-data" <<<"$out"; then
    mkdir -p "$(dirname "$KUBECONFIG_OUT")"
    umask 077
    sed -e "s#https://127.0.0.1:6443#https://${PUBLIC_IP}:6443#" \
        -e "s#: default\$#: ${CONTEXT}#" <<<"$out" > "$KUBECONFIG_OUT"
    echo "kubeconfig written to $KUBECONFIG_OUT (context ${CONTEXT})"
    exit 0
  fi
  sleep 15
done
echo "k3s did not write its kubeconfig in time" >&2
exit 1
