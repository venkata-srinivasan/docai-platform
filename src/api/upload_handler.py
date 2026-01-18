"""
Document Upload Handler
Handles document upload requests and initiates async processing
"""
import json
import os
import uuid
from datetime import datetime, timedelta
import boto3
from botocore.exceptions import ClientError

# Initialize AWS clients
s3 = boto3.client('s3')
dynamodb = boto3.resource('dynamodb')
textract = boto3.client('textract')
eventbridge = boto3.client('events')

# Environment variables
DOCUMENTS_BUCKET = os.environ['DOCUMENTS_BUCKET']
DOCUMENTS_TABLE = os.environ['DOCUMENTS_TABLE']
USAGE_TABLE = os.environ['USAGE_TABLE']


def lambda_handler(event, context):
    """
    Handle document upload request

    Expected input:
    - POST /v1/documents
    - Headers: Authorization (JWT token)
    - Body: multipart/form-data with file and document_type
    """
    try:
        # Extract tenant from JWT claims
        tenant_id = event['requestContext']['authorizer']['claims']['custom:tenant_id']

        # Parse request
        body = json.loads(event.get('body', '{}'))
        document_type = body.get('document_type', 'general')
        webhook_url = body.get('webhook_url')

        # Check usage limits
        if not check_usage_limit(tenant_id):
            return response(429, {
                'error': 'Usage limit exceeded',
                'message': 'Please upgrade your plan or wait for the next billing period'
            })

        # Generate document ID and presigned URL for upload
        document_id = f"doc_{uuid.uuid4().hex[:12]}"
        s3_key = f"{tenant_id}/{document_id}/original"

        # Generate presigned URL for direct upload
        presigned_url = s3.generate_presigned_url(
            'put_object',
            Params={
                'Bucket': DOCUMENTS_BUCKET,
                'Key': s3_key,
                'ContentType': 'application/pdf'
            },
            ExpiresIn=3600
        )

        # Create document record
        now = datetime.utcnow()
        document_record = {
            'tenant_id': tenant_id,
            'document_id': document_id,
            'status': 'pending_upload',
            'document_type': document_type,
            's3_key': s3_key,
            'webhook_url': webhook_url,
            'created_at': now.isoformat(),
            'updated_at': now.isoformat(),
            'expires_at': int((now + timedelta(days=30)).timestamp())
        }

        # Save to DynamoDB
        table = dynamodb.Table(DOCUMENTS_TABLE)
        table.put_item(Item=document_record)

        # Increment usage counter
        increment_usage(tenant_id)

        return response(201, {
            'document_id': document_id,
            'status': 'pending_upload',
            'upload_url': presigned_url,
            'upload_expires_in': 3600,
            'instructions': 'PUT your document to upload_url, then POST to /v1/documents/{document_id}/process'
        })

    except KeyError as e:
        return response(401, {'error': 'Unauthorized', 'message': str(e)})
    except ClientError as e:
        print(f"AWS Error: {e}")
        return response(500, {'error': 'Internal server error'})
    except Exception as e:
        print(f"Error: {e}")
        return response(500, {'error': 'Internal server error'})


def check_usage_limit(tenant_id: str) -> bool:
    """Check if tenant is within their usage limits"""
    table = dynamodb.Table(USAGE_TABLE)
    period = datetime.utcnow().strftime('%Y-%m')

    try:
        result = table.get_item(
            Key={'tenant_id': tenant_id, 'period': period}
        )
        usage = result.get('Item', {})
        current_count = usage.get('document_count', 0)
        limit = usage.get('limit', 100)  # Default free tier

        return current_count < limit
    except ClientError:
        return True  # Allow on error, log for investigation


def increment_usage(tenant_id: str):
    """Increment usage counter for billing"""
    table = dynamodb.Table(USAGE_TABLE)
    period = datetime.utcnow().strftime('%Y-%m')

    try:
        table.update_item(
            Key={'tenant_id': tenant_id, 'period': period},
            UpdateExpression='SET document_count = if_not_exists(document_count, :zero) + :inc',
            ExpressionAttributeValues={':zero': 0, ':inc': 1}
        )
    except ClientError as e:
        print(f"Failed to increment usage: {e}")


def response(status_code: int, body: dict) -> dict:
    """Generate API Gateway response"""
    return {
        'statusCode': status_code,
        'headers': {
            'Content-Type': 'application/json',
            'Access-Control-Allow-Origin': '*'
        },
        'body': json.dumps(body)
    }
