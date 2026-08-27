import sys
import json
import boto3
from awsglue.utils import getResolvedOptions
from pyspark.context import SparkContext
from awsglue.context import GlueContext
from awsglue.job import Job

args = getResolvedOptions(sys.argv, ['JOB_NAME'])
sc = SparkContext()
glueContext = GlueContext(sc)
spark = glueContext.spark_session
job = Job(glueContext)
job.init(args['JOB_NAME'], args)

REGION = 'us-east-1'
REPORT_BUCKET = 'hospital-reports-bucket-329153220823-us-east-1-an'
REPORT_PREFIX = 'reports/hospital_report'
MYSQL_DB = 'hospital_db'


def get_secret(name):
    client = boto3.client('secretsmanager', region_name=REGION)
    return json.loads(client.get_secret_value(SecretId=name)['SecretString'])


rs = get_secret('hospital-redshift-credentials')
my = get_secret('sqlworkbench!49e4dd6a-acf4-4b2b-b8bb-d7e412653213')

redshift_url = f"jdbc:redshift://{rs['host']}:{rs.get('port', 5439)}/{rs['dbname']}"
mysql_url = f"jdbc:mysql://{my['host']}:{my.get('port', 3306)}/{MYSQL_DB}?useSSL=false&serverTimezone=UTC"
mysql_user = my['username']
mysql_password = my['password']

redshift_tmp = f"s3://{REPORT_BUCKET}/temp/redshift/"

TABLES = ['patients', 'doctors', 'appointments', 'billing', 'branches', 'lab_reports', 'prescriptions', 'surgeries']

for table in TABLES:
    print(f'[INFO] Redshift -> MySQL: {table}')
    df = glueContext.create_dynamic_frame.from_options(
        connection_type='redshift',
        connection_options={
            'url': redshift_url,
            'user': rs['username'],
            'password': rs['password'],
            'dbtable': f'public.{table}',
            'redshiftTmpDir': redshift_tmp,
        },
        transformation_ctx=f'read_{table}',
    )
    rows = df.count()
    print(f'[INFO] {table}: {rows} rows')
    if rows == 0:
        continue
    glueContext.write_dynamic_frame.from_options(
        frame=df,
        connection_type='mysql',
        connection_options={
            'url': mysql_url,
            'user': mysql_user,
            'password': mysql_password,
            'dbtable': table,
        },
        transformation_ctx=f'write_{table}',
    )

query = '''
SELECT
    p.patient_id,
    p.date_of_registration,
    p.date_of_first_consultation,
    p.date_of_latest_consultation,
    p.overall_satisfaction_rating,
    p.admission,
    p.total_number_of_visits,
    p.surgery_underwent,
    a.date_of_consultation,
    a.reason_for_visit,
    a.diagnosis,
    a.followup_required AS appointment_status,
    d.doctor_name,
    d.specialization AS doctor_specialty,
    b.total_bill AS billing_amount,
    b.claim_status AS payment_status,
    b.insurance_provider,
    b.amount_covered,
    b.out_of_pocket_expenses
FROM patients p
LEFT JOIN appointments a ON p.patient_id = a.patient_id
LEFT JOIN doctors d ON a.consulted_doctor_id = d.doctor_id
LEFT JOIN billing b ON p.patient_id = b.patient_id
'''

report_df = spark.read.format('jdbc') \
    .option('url', mysql_url) \
    .option('user', mysql_user) \
    .option('password', mysql_password) \
    .option('query', query) \
    .load()

from datetime import datetime, timezone
run_date = datetime.now(timezone.utc).strftime('%Y-%m-%d')
output = f's3://{REPORT_BUCKET}/{REPORT_PREFIX}/run_date={run_date}/'
report_df.coalesce(1).write.mode('overwrite').option('header', 'true').csv(output)
print(f'[SUCCESS] Report written to {output}')

job.commit()
print('[SUCCESS] reportingjob completed')
