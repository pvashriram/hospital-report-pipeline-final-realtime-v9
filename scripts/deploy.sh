#!/usr/bin/env bash
set -euo pipefail
REGION="us-east-1"
ACCOUNT_ID="329153220823"
RAW_BUCKET="hospital-data-aws"
GLUE_ASSETS_BUCKET="aws-glue-assets-329153220823-us-east-1"
REPORTS_BUCKET="hospital-reports-bucket-329153220823-us-east-1-an"
STACK_NAME="hospital-report-pipeline-realtime"
ALERT_EMAIL="${1:-}"
[[ -n "$ALERT_EMAIL" ]] || { echo "Usage: ./scripts/deploy.sh YOUR_EMAIL@example.com"; exit 1; }
cd "$(dirname "$0")/.."
aws --no-cli-pager sts get-caller-identity --region "$REGION"
aws --no-cli-pager glue get-job --job-name hospital-data-etl-job --region "$REGION" >/dev/null
aws --no-cli-pager glue get-job --job-name reportingjob --region "$REGION" >/dev/null
aws --no-cli-pager lambda get-function --function-name hospital-report-generator --region "$REGION" >/dev/null
for rule in hospital-etl-job-daily-trigger hospital-report-daily-trigger daily-hospital-report; do aws --no-cli-pager events disable-rule --name "$rule" --region "$REGION" 2>/dev/null || true; done
CONFIG="$(aws --no-cli-pager s3api get-bucket-notification-configuration --bucket "$RAW_BUCKET" --region "$REGION")"
printf '%s' "$CONFIG" | jq '.EventBridgeConfiguration = {}' > /tmp/hospital-s3-notification.json
aws --no-cli-pager s3api put-bucket-notification-configuration --bucket "$RAW_BUCKET" --notification-configuration file:///tmp/hospital-s3-notification.json --region "$REGION"
rm -f hospital-report-generator.zip
(cd lambda && zip -q ../hospital-report-generator.zip lambda_function.py)
aws --no-cli-pager s3 cp hospital-report-generator.zip "s3://${GLUE_ASSETS_BUCKET}/lambda/hospital-report-generator.zip" --region "$REGION"
aws --no-cli-pager s3 cp glue/hospital-data-etl-job.py "s3://${GLUE_ASSETS_BUCKET}/scripts/hospital-data-etl-job.py" --region "$REGION"
aws --no-cli-pager s3 cp glue/reportingjob.py "s3://${GLUE_ASSETS_BUCKET}/scripts/reportingjob.py" --region "$REGION"
aws --no-cli-pager lambda update-function-code --function-name hospital-report-generator --s3-bucket "$GLUE_ASSETS_BUCKET" --s3-key lambda/hospital-report-generator.zip --region "$REGION" >/dev/null
aws --no-cli-pager cloudformation deploy --template-file cloudformation/template.yaml --stack-name "$STACK_NAME" --capabilities CAPABILITY_NAMED_IAM --region "$REGION" --parameter-overrides RawDataBucket="$RAW_BUCKET" ReportsBucket="$REPORTS_BUCKET" ETLJobName=hospital-data-etl-job ReportingJobName=reportingjob LambdaFunctionName=hospital-report-generator AlertEmail="$ALERT_EMAIL"
aws --no-cli-pager cloudformation describe-stacks --stack-name "$STACK_NAME" --region "$REGION" --query 'Stacks[0].Outputs' --output table
