# Hospital Report Pipeline - Final Realtime v9

Event-driven orchestration around the existing AWS resources.

## Existing resources reused
- Glue job: `hospital-data-etl-job`
- Glue job: `reportingjob`
- Lambda: `hospital-report-generator`
- Glue connection: `redshift-connection`
- Glue connection: `Jdbc connection`

## New orchestration
S3 Object Created -> EventBridge -> existing report Lambda -> existing ETL Glue job -> Glue SUCCEEDED -> EventBridge -> new lightweight Lambda -> existing `reportingjob` Glue job -> RDS MySQL/S3 report.

EventBridge does not target the Glue job directly; the starter Lambda calls `glue:StartJobRun`. This avoids the invalid Glue-job target ARN error.

## PowerShell deployment
```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File ".\scripts\validate.ps1"
powershell.exe -NoProfile -ExecutionPolicy Bypass -File ".\scripts\deploy.ps1" -AlertEmail "YOUR_EMAIL@example.com"
```

The deployment script fails fast if any AWS CLI step fails and only reports success for `CREATE_COMPLETE`/`UPDATE_COMPLETE`.
