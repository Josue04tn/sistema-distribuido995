# Remote state bootstrap

Creates the S3 bucket (versioning + encryption + public access block) and the
DynamoDB table used for state locking by `envs/dev` and `envs/prod`.

## Usage

```sh
cd infra/terraform/bootstrap
terraform init
terraform apply -var='bucket_name=sistemas-tfstate-CHANGE-ME'
```

This configuration intentionally uses a local backend: it creates the backend
it depends on. Keep this state somewhere safe and backed up, or import these
resources into a separately managed state later.

Copy the `backend_hcl_example` output into `envs/<env>/backend.hcl` and adjust
the `key` per environment. Workspaces suffix the key automatically.

## Local backend already configured

For this workspace the files are prepared: `terraform.tfvars` points to MinIO +
DynamoDB Local, `../local-backend.env` has dummy AWS credentials, and both
`envs/dev/backend.hcl` and `envs/prod/backend.hcl` are filled in. From the
repository root:

```sh
bash infra/terraform/start-local-backend.sh
source infra/terraform/use-local-backend.sh
make bootstrap
```

That still creates real resources in your local S3-compatible containers
(`pgsty/silo`, a MinIO-compatible fork, plus DynamoDB Local); it does not
require an AWS account. The local `terraform.tfvars` disables bucket SSE,
public-access-block, DynamoDB SSE and DynamoDB tagging because those APIs are
not implemented by the local services. The `envs/*/backend.hcl` files use
`encrypt = false` for the same reason.

## MinIO-compatible endpoints

Set the endpoints and use path-style addressing:

```sh
terraform apply \
  -var='bucket_name=terraform-state' \
  -var='is_minio=true' \
  -var='s3_use_path_style=true' \
  -var='endpoints={"s3"="http://minio.example:9000","dynamodb"="http://dynamodb-local.example:8000"}'
```

The Terraform S3 backend supports equivalent settings in `backend.hcl`:
`endpoints = { s3 = "...", dynamodb = "..." }`, `use_path_style = true`,
`skip_credentials_validation = true` and `skip_metadata_api_check = true` where
required. DynamoDB-compatible locking needs a service that implements the
Terraform lock table semantics (for example DynamoDB Local); plain MinIO alone
does not provide locking.

Supply AWS/MinIO credentials through the standard environment variables or an
instance profile. Do not put credentials in tfvars or in this repository. If
`kms_key_id` is null, SSE-S3 (AES256) is used; MinIO deployments typically do
not have AWS KMS.
