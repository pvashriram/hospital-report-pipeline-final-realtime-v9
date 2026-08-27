import json
import os
import boto3

REGION = os.environ.get('AWS_REGION', 'us-east-1')
glue = boto3.client('glue', region_name=REGION)

ETL_JOB = os.environ.get('ETL_JOB', 'hospital-data-etl-job')
REPORT_JOB = os.environ.get('REPORT_JOB', 'reportingjob')


def lambda_handler(event, context):
    """Manual/on-demand starter only. Normal pipeline is EventBridge-driven.

    If invoked by an S3 EventBridge event, starts the ETL job. The successful
    ETL completion event starts reportingjob directly through EventBridge.
    """
    print(json.dumps(event))
    source = event.get('source')
    detail_type = event.get('detail-type')

    if source == 'aws.s3' or detail_type == 'Object Created':
        response = glue.start_job_run(JobName=ETL_JOB)
        return {
            'statusCode': 202,
            'body': json.dumps({
                'message': 'ETL job started from S3 event',
                'jobName': ETL_JOB,
                'jobRunId': response['JobRunId'],
            }),
        }

    # Manual invocation can start either job using a simple action value.
    action = event.get('action', 'etl') if isinstance(event, dict) else 'etl'
    job_name = REPORT_JOB if action == 'report' else ETL_JOB
    response = glue.start_job_run(JobName=job_name)
    return {
        'statusCode': 202,
        'body': json.dumps({
            'message': f'{job_name} started',
            'jobName': job_name,
            'jobRunId': response['JobRunId'],
        }),
    }
