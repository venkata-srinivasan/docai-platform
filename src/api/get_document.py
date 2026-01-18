"""
Get Document Handler
Retrieves document status and extraction results
"""
import json
import os
import boto3
from botocore.exceptions import ClientError

dynamodb = boto3.resource('dynamodb')
DOCUMENTS_TABLE = os.environ['DOCUMENTS_TABLE']


def lambda_handler(event, context):
    """
    Handle GET /v1/documents/{document_id}

    Returns document status and extraction results
    """
    try:
        # Extract tenant from JWT claims
        tenant_id = event['requestContext']['authorizer']['claims']['custom:tenant_id']

        # Get document ID from path
        document_id = event['pathParameters']['document_id']

        # Fetch from DynamoDB
        table = dynamodb.Table(DOCUMENTS_TABLE)
        result = table.get_item(
            Key={'tenant_id': tenant_id, 'document_id': document_id}
        )

        item = result.get('Item')
        if not item:
            return response(404, {
                'error': 'Not found',
                'message': f'Document {document_id} not found'
            })

        # Build response based on status
        doc_response = {
            'document_id': item['document_id'],
            'status': item['status'],
            'document_type': item.get('document_type', 'general'),
            'created_at': item['created_at'],
            'updated_at': item['updated_at']
        }

        if item['status'] == 'completed':
            doc_response['extracted_data'] = item.get('extracted_data', {})

        elif item['status'] == 'failed':
            doc_response['error'] = item.get('error_message', 'Unknown error')

        return response(200, doc_response)

    except KeyError as e:
        return response(401, {'error': 'Unauthorized', 'message': str(e)})
    except ClientError as e:
        print(f"AWS Error: {e}")
        return response(500, {'error': 'Internal server error'})
    except Exception as e:
        print(f"Error: {e}")
        return response(500, {'error': 'Internal server error'})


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
