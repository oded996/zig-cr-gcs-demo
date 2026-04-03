# Zig Cloud Run GCS Demo

This is a small demo showing how to run a [Zig](https://ziglang.org/) service on [Google Cloud Run](https://cloud.google.com/run) that authenticates to [Google Cloud Storage (GCS)](https://cloud.google.com/storage) using only basic Zig libraries.

It uses the [Cloud Run Metadata Server](https://cloud.google.com/run/docs/configuring/service-accounts#access-token) to retrieve an access token for the default service account and then uses that token to fetch a file from a GCS bucket.

## Prerequisites

- [Google Cloud SDK (gcloud)](https://cloud.google.com/sdk)
- A Google Cloud Project

## Setup

### 1. Create a GCS Bucket

```bash
# Set your project ID
export PROJECT_ID="YOUR_PROJECT_ID"
gcloud config set project $PROJECT_ID

# Create a unique bucket name
export BUCKET_NAME="zig-gcs-demo-$(date +%s)"
gcloud storage buckets create gs://$BUCKET_NAME --location=us-central1

# Upload a test file
echo "Hello from Zig on GCS!" > hello.txt
gcloud storage cp hello.txt gs://$BUCKET_NAME/hello.txt
```

### 2. Grant Permissions

Ensure the default Compute Engine service account has permission to read from the bucket:

```bash
PROJECT_NUMBER=$(gcloud projects describe $PROJECT_ID --format="value(projectNumber)")
SERVICE_ACCOUNT="${PROJECT_NUMBER}-compute@developer.gserviceaccount.com"

gcloud storage buckets add-iam-policy-binding gs://$BUCKET_NAME 
    --member="serviceAccount:${SERVICE_ACCOUNT}" 
    --role="roles/storage.objectViewer"
```

## Deployment

Deploy the service to Cloud Run using the source-to-container build:

```bash
gcloud run deploy zig-cr-gcs 
    --source . 
    --platform managed 
    --region us-central1 
    --set-env-vars GCS_BUCKET=$BUCKET_NAME 
    --allow-unauthenticated
```

## Testing

Once deployed, you can test the service by making a request to its URL:

```bash
SERVICE_URL=$(gcloud run services describe zig-cr-gcs --format='value(status.url)' --region us-central1)
curl $SERVICE_URL
```

## Project Structure

- `main.zig`: The core logic for the HTTP server, metadata server interaction, and GCS file fetching.
- `build.zig`: Zig build system configuration.
- `Dockerfile`: A multi-stage build that compiles the Zig source to a statically-linked binary.

## Why this is useful

This project serves as a reference for Zig applications that need to interact with Google Cloud services without using large, complex client libraries. It demonstrates the fundamental steps of:
1. Token retrieval from the local metadata server.
2. Standard HTTP/HTTPS requests with Authorization headers.
3. Statically linking for minimal deployment footprints.
