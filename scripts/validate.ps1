$ErrorActionPreference = 'Stop'
$Region = 'us-east-1'
$Template = Join-Path $PSScriptRoot '../cloudformation/template.yaml'
Write-Host '[1/3] Validating CloudFormation template...'
& aws --no-cli-pager cloudformation validate-template --template-body "file://$Template" --region $Region
if ($LASTEXITCODE -ne 0) { throw 'CloudFormation validation failed.' }
Write-Host '[2/3] Checking required project files...'
$required = @(
  (Join-Path $PSScriptRoot '../cloudformation/template.yaml'),
  (Join-Path $PSScriptRoot '../glue/hospital-data-etl-job.py'),
  (Join-Path $PSScriptRoot '../glue/reportingjob.py'),
  (Join-Path $PSScriptRoot '../lambda/lambda_function.py'),
  (Join-Path $PSScriptRoot '../lambda/reporting_job_starter.py')
)
foreach ($f in $required) { if (-not (Test-Path $f)) { throw "Missing required file: $f" } }
Write-Host '[3/3] Checking that legacy scheduled rules are absent from template...'
$raw = Get-Content $Template -Raw
foreach ($bad in @('ETLJobDailyTrigger','HospitalReportDailyTrigger','ETLTrigger_8AM')) { if ($raw -match [regex]::Escape($bad)) { throw "Legacy scheduled resource found in template: $bad" } }
Write-Host 'Validation checks passed.'
