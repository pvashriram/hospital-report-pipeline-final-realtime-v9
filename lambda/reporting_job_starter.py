import os
import boto3


glue = boto3.client("glue", region_name=os.environ.get("AWS_REGION"))
JOB_NAME = os.environ["REPORTING_JOB_NAME"]


def lambda_handler(event, context):
    response = glue.start_job_run(JobName=JOB_NAME)
    return {
        "statusCode": 200,
        "jobName": JOB_NAME,
        "jobRunId": response["JobRunId"],
    }
