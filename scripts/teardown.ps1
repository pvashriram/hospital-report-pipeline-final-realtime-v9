param([switch]$DisableTriggersOnly)
$ErrorActionPreference = 'Stop'
$Region='us-east-1'
foreach ($rule in @('hospital-realtime-s3-object-created','hospital-realtime-etl-succeeded-start-report','hospital-realtime-etl-failed-alert','hospital-realtime-report-failed-alert')) { aws --no-cli-pager events disable-rule --name $rule --region $Region 2>$null }
if (-not $DisableTriggersOnly) { aws --no-cli-pager cloudformation delete-stack --stack-name hospital-report-pipeline-realtime --region $Region }
