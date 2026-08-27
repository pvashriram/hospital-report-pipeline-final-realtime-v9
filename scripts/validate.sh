#!/usr/bin/env bash
set -euo pipefail
REGION="us-east-1"
aws --no-cli-pager cloudformation validate-template --template-body file://cloudformation/template.yaml --region "$REGION" >/dev/null
aws --no-cli-pager glue get-job --job-name hospital-data-etl-job --region "$REGION" >/dev/null
aws --no-cli-pager glue get-job --job-name reportingjob --region "$REGION" >/dev/null
aws --no-cli-pager lambda get-function --function-name hospital-report-generator --region "$REGION" >/dev/null
echo "Validation checks passed."
