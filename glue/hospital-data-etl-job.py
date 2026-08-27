import sys
import re
from awsglue.transforms import ResolveChoice, DropNullFields
from awsglue.utils import getResolvedOptions
from pyspark.context import SparkContext
from awsglue.context import GlueContext
from awsglue.job import Job
from awsglue.dynamicframe import DynamicFrame

args = getResolvedOptions(sys.argv, ['JOB_NAME'])
sc = SparkContext()
glueContext = GlueContext(sc)
spark = glueContext.spark_session
job = Job(glueContext)
job.init(args['JOB_NAME'], args)

S3_BUCKET = "s3://hospital-data-aws"
REDSHIFT_CONN = "redshift-connection"
REDSHIFT_DB = "dev"
REDSHIFT_SCHEMA = "public"
TEMP_DIR = f"{S3_BUCKET}/temp"

tables = {
    "appointments": f"{S3_BUCKET}/raw-data/appointments/appointments.csv",
    "billing": f"{S3_BUCKET}/raw-data/billing/billing.csv",
    "branches": f"{S3_BUCKET}/raw-data/branches/branches.csv",
    "doctors": f"{S3_BUCKET}/raw-data/doctors/doctors.csv",
    "lab_reports": f"{S3_BUCKET}/raw-data/lab_reports/lab_reports.csv",
    "patients": f"{S3_BUCKET}/raw-data/patients/patients.csv",
    "prescriptions": f"{S3_BUCKET}/raw-data/prescriptions/prescriptions.csv",
    "surgeries": f"{S3_BUCKET}/raw-data/surgeries/surgeries.csv",
}


def clean_column_names(dynamic_frame):
    df = dynamic_frame.toDF()
    seen = {}
    renamed = []
    for col in df.columns:
        new = re.sub(r'[^a-zA-Z0-9_]', '_', col.strip().lower().replace(' ', '_'))
        new = re.sub(r'_+', '_', new).strip('_') or 'column'
        count = seen.get(new, 0)
        seen[new] = count + 1
        if count:
            new = f"{new}_{count}"
        renamed.append(new)
    for old, new in zip(df.columns, renamed):
        if old != new:
            df = df.withColumnRenamed(old, new)
    return DynamicFrame.fromDF(df, glueContext, "cleaned")


for table_name, s3_path in tables.items():
    print(f"[INFO] Processing {table_name} from {s3_path}")
    datasource = glueContext.create_dynamic_frame.from_options(
        connection_type="s3",
        connection_options={"paths": [s3_path], "recurse": True},
        format="csv",
        format_options={"withHeader": True, "separator": ",", "optimizePerformance": True},
        transformation_ctx=f"source_{table_name}",
    )
    count = datasource.count()
    print(f"[INFO] {table_name}: {count} rows")
    if count == 0:
        continue

    cleaned = clean_column_names(datasource)
    resolved = ResolveChoice.apply(cleaned, choice="make_cols", transformation_ctx=f"resolve_{table_name}")
    output = DropNullFields.apply(resolved, transformation_ctx=f"drop_nulls_{table_name}")

    # Glue creates the Redshift table automatically when it does not exist.
    # No self-referencing CREATE TABLE is used.
    glueContext.write_dynamic_frame.from_jdbc_conf(
        frame=output,
        catalog_connection=REDSHIFT_CONN,
        connection_options={
            "database": REDSHIFT_DB,
            "dbtable": f"{REDSHIFT_SCHEMA}.{table_name}",
        },
        redshift_tmp_dir=f"{TEMP_DIR}/{table_name}/",
        transformation_ctx=f"redshift_{table_name}",
    )
    print(f"[SUCCESS] {table_name} -> Redshift {REDSHIFT_DB}.{REDSHIFT_SCHEMA}.{table_name}")

job.commit()
print("[SUCCESS] hospital-data-etl-job completed")
