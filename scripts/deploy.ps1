param(
  [Parameter(Mandatory=$true)]
  [string]$AlertEmail
)

$ErrorActionPreference = 'Stop'
$Region = 'us-east-1'
$AccountId = '329153220823'
$RawBucket = 'hospital-data-aws'
$GlueAssetsBucket = 'aws-glue-assets-329153220823-us-east-1'
$ReportsBucket = 'hospital-reports-bucket-329153220823-us-east-1-an'
$StackName = 'hospital-report-pipeline-realtime'

function Invoke-Aws {
  param([string[]]$AwsArgs)
  & aws --no-cli-pager @AwsArgs
  if ($LASTEXITCODE -ne 0) {
    throw "AWS CLI command failed with exit code $LASTEXITCODE"
  }
}

Write-Host '[1/9] Checking AWS identity...'
Invoke-Aws @('sts','get-caller-identity','--region',$Region)

Write-Host '[2/9] Checking required existing resources...'
Invoke-Aws @('glue','get-job','--job-name','hospital-data-etl-job','--region',$Region)
Invoke-Aws @('glue','get-job','--job-name','reportingjob','--region',$Region)
Invoke-Aws @('lambda','get-function','--function-name','hospital-report-generator','--region',$Region)
Invoke-Aws @('glue','get-connection','--name','redshift-connection','--region',$Region)

Write-Host '[3/9] Disabling old scheduled triggers to prevent duplicate runs...'
foreach ($rule in @('hospital-etl-job-daily-trigger','hospital-report-daily-trigger','daily-hospital-report')) {
  & aws --no-cli-pager events disable-rule --name $rule --region $Region 2>$null
}

Write-Host '[4/9] Enabling EventBridge delivery for S3 while preserving existing notifications...'
$cfgText = & aws --no-cli-pager s3api get-bucket-notification-configuration --bucket $RawBucket --region $Region
if ($LASTEXITCODE -ne 0) { throw 'Unable to read the existing S3 notification configuration.' }

$cfg = $cfgText | ConvertFrom-Json
if ($null -eq $cfg) {
  $cfg = [pscustomobject]@{}
}
if ($null -eq $cfg.PSObject.Properties['EventBridgeConfiguration']) {
  $cfg | Add-Member -MemberType NoteProperty -Name EventBridgeConfiguration -Value ([pscustomobject]@{})
}

$tmp = Join-Path ([System.IO.Path]::GetTempPath()) ("hospital-s3-notification-" + [guid]::NewGuid().ToString() + ".json")
# Use .NET UTF-8 without BOM so AWS CLI can read it reliably.
$json = $cfg | ConvertTo-Json -Depth 50 -Compress
[System.IO.File]::WriteAllText($tmp, $json, [System.Text.UTF8Encoding]::new($false))

try {
  Invoke-Aws @('s3api','put-bucket-notification-configuration','--bucket',$RawBucket,'--notification-configuration',"file://$tmp",'--region',$Region)
}
finally {
  Remove-Item $tmp -Force -ErrorAction SilentlyContinue
}

Write-Host '[5/9] Packaging and uploading current Lambda/Glue scripts...'
$zip = Join-Path $PWD 'hospital-report-generator.zip'
if (Test-Path $zip) { Remove-Item $zip -Force }
Compress-Archive -Path '.\lambda\lambda_function.py' -DestinationPath $zip -Force
Invoke-Aws @('s3','cp',$zip,"s3://$GlueAssetsBucket/lambda/hospital-report-generator.zip",'--region',$Region)
$starterZip = Join-Path $PWD 'reporting-job-starter.zip'
if (Test-Path $starterZip) { Remove-Item $starterZip -Force }
Compress-Archive -Path '.\lambda\reporting_job_starter.py' -DestinationPath $starterZip -Force
Invoke-Aws @('s3','cp',$starterZip,"s3://$GlueAssetsBucket/lambda/reporting-job-starter.zip",'--region',$Region)
Invoke-Aws @('s3','cp','./glue/hospital-data-etl-job.py',"s3://$GlueAssetsBucket/scripts/hospital-data-etl-job.py",'--region',$Region)
Invoke-Aws @('s3','cp','./glue/reportingjob.py',"s3://$GlueAssetsBucket/scripts/reportingjob.py",'--region',$Region)

Write-Host '[6/9] Ensuring existing Lambda can start the ETL job...'
$policyFile = Join-Path ([System.IO.Path]::GetTempPath()) ("hospital-lambda-etl-policy-" + [guid]::NewGuid().ToString() + ".json")
$policy = @{
  Version = '2012-10-17'
  Statement = @(
    @{
      Effect = 'Allow'
      Action = @('glue:StartJobRun')
      Resource = "arn:aws:glue:${Region}:${AccountId}:job/hospital-data-etl-job"
    }
  )
} | ConvertTo-Json -Depth 10 -Compress
[System.IO.File]::WriteAllText($policyFile, $policy, [System.Text.UTF8Encoding]::new($false))
try {
  Invoke-Aws @('iam','put-role-policy','--role-name','hospital-report-generator-role-mnylncl1','--policy-name','HospitalRealtimeStartETL','--policy-document',"file://$policyFile",'--region',$Region)
}
finally {
  Remove-Item $policyFile -Force -ErrorAction SilentlyContinue
}

Write-Host '[7/9] Updating existing Lambda code...'
Invoke-Aws @('lambda','update-function-code','--function-name','hospital-report-generator','--s3-bucket',$GlueAssetsBucket,'--s3-key','lambda/hospital-report-generator.zip','--region',$Region)

Write-Host '[8/9] Preparing orchestration stack...'
$prevEAP = $ErrorActionPreference
$ErrorActionPreference = 'Continue'
$stackStatus = & aws --no-cli-pager cloudformation describe-stacks --stack-name $StackName --region $Region --query 'Stacks[0].StackStatus' --output text 2>$null
$ErrorActionPreference = $prevEAP
if ($LASTEXITCODE -eq 0 -and $stackStatus -eq 'ROLLBACK_COMPLETE') {
  Write-Host "Existing stack is ROLLBACK_COMPLETE. Deleting it before redeploy..."
  Invoke-Aws @('cloudformation','delete-stack','--stack-name',$StackName,'--region',$Region)
  Invoke-Aws @('cloudformation','wait','stack-delete-complete','--stack-name',$StackName,'--region',$Region)
}

Invoke-Aws @(
  'cloudformation','deploy',
  '--template-file','./cloudformation/template.yaml',
  '--stack-name',$StackName,
  '--capabilities','CAPABILITY_NAMED_IAM',
  '--region',$Region,
  '--parameter-overrides',
  "RawDataBucket=$RawBucket",
  "ReportsBucket=$ReportsBucket",
  "ETLJobName=hospital-data-etl-job",
  "ReportingJobName=reportingjob",
  "LambdaFunctionName=hospital-report-generator",
  "AlertEmail=$AlertEmail"
)

Write-Host '[9/9] Verifying stack...'
$prevEAP = $ErrorActionPreference
$ErrorActionPreference = 'Continue'
$stackStatusFinal = & aws --no-cli-pager cloudformation describe-stacks --stack-name $StackName --region $Region --query 'Stacks[0].StackStatus' --output text 2>$null
$ErrorActionPreference = $prevEAP
if ($LASTEXITCODE -ne 0 -or $stackStatusFinal -notin @('CREATE_COMPLETE','UPDATE_COMPLETE')) {
  throw "Deployment failed. CloudFormation stack status: $stackStatusFinal"
}
Invoke-Aws @('cloudformation','describe-stacks','--stack-name',$StackName,'--region',$Region,'--query','Stacks[0].{Status:StackStatus,Outputs:Outputs}','--output','json')
Write-Host ''
Write-Host 'Deployment completed successfully. Confirm the SNS email subscription before relying on alerts.'
