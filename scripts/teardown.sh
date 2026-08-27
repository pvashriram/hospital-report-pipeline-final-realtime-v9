#!/usr/bin/env bash
set -euo pipefail
REGION="us-east-1"
STACK_NAME="hospital-report-pipeline"

aws cloudformation delete-stack --stack-name "$STACK_NAME" --region "$REGION"
aws cloudformation wait stack-delete-complete --stack-name "$STACK_NAME" --region "$REGION"
echo "Stack deleted: $STACK_NAME"
