"""
Document Processor
Triggered when a document is uploaded to S3
Uses AWS Textract for OCR and data extraction
"""
import json
import os
import boto3
from datetime import datetime
from botocore.exceptions import ClientError

# Initialize AWS clients
s3 = boto3.client('s3')
dynamodb = boto3.resource('dynamodb')
textract = boto3.client('textract')
eventbridge = boto3.client('events')

DOCUMENTS_TABLE = os.environ['DOCUMENTS_TABLE']
EVENT_BUS_NAME = os.environ.get('EVENT_BUS_NAME', 'default')


def lambda_handler(event, context):
    """
    Process document uploaded to S3

    Triggered by S3 event notification
    """
    for record in event.get('Records', []):
        bucket = record['s3']['bucket']['name']
        key = record['s3']['object']['key']

        # Parse tenant_id and document_id from key
        # Expected format: {tenant_id}/{document_id}/original
        parts = key.split('/')
        if len(parts) < 3:
            print(f"Invalid key format: {key}")
            continue

        tenant_id = parts[0]
        document_id = parts[1]

        try:
            process_document(bucket, key, tenant_id, document_id)
        except Exception as e:
            print(f"Error processing {document_id}: {e}")
            update_document_status(tenant_id, document_id, 'failed', error=str(e))
            send_webhook_event(tenant_id, document_id, 'failed', error=str(e))


def process_document(bucket: str, key: str, tenant_id: str, document_id: str):
    """Process a single document"""

    # Update status to processing
    update_document_status(tenant_id, document_id, 'processing')

    # Start Textract analysis
    response = textract.analyze_document(
        Document={
            'S3Object': {
                'Bucket': bucket,
                'Name': key
            }
        },
        FeatureTypes=['TABLES', 'FORMS']
    )

    # Extract structured data
    extracted_data = extract_structured_data(response)

    # Save results
    save_extraction_results(tenant_id, document_id, extracted_data)

    # Update status
    update_document_status(tenant_id, document_id, 'completed')

    # Send webhook notification
    send_webhook_event(tenant_id, document_id, 'completed', data=extracted_data)

    print(f"Successfully processed document {document_id}")


def extract_structured_data(textract_response: dict) -> dict:
    """
    Extract structured data from Textract response
    Returns normalized JSON with confidence scores
    """
    extracted = {
        'raw_text': [],
        'key_value_pairs': [],
        'tables': []
    }

    blocks = textract_response.get('Blocks', [])
    block_map = {block['Id']: block for block in blocks}

    for block in blocks:
        block_type = block.get('BlockType')

        if block_type == 'LINE':
            extracted['raw_text'].append({
                'text': block.get('Text', ''),
                'confidence': block.get('Confidence', 0) / 100
            })

        elif block_type == 'KEY_VALUE_SET':
            if 'KEY' in block.get('EntityTypes', []):
                key_text = get_text_from_block(block, block_map)
                value_block = find_value_block(block, block_map)
                if value_block:
                    value_text = get_text_from_block(value_block, block_map)
                    extracted['key_value_pairs'].append({
                        'key': key_text,
                        'value': value_text,
                        'confidence': min(
                            block.get('Confidence', 0),
                            value_block.get('Confidence', 0)
                        ) / 100
                    })

        elif block_type == 'TABLE':
            table = extract_table(block, block_map)
            if table:
                extracted['tables'].append(table)

    return extracted


def get_text_from_block(block: dict, block_map: dict) -> str:
    """Get text content from a block and its children"""
    text = ''
    if 'Relationships' in block:
        for relationship in block['Relationships']:
            if relationship['Type'] == 'CHILD':
                for child_id in relationship['Ids']:
                    child = block_map.get(child_id, {})
                    if child.get('BlockType') == 'WORD':
                        text += child.get('Text', '') + ' '
    return text.strip()


def find_value_block(key_block: dict, block_map: dict) -> dict:
    """Find the VALUE block associated with a KEY block"""
    if 'Relationships' in key_block:
        for relationship in key_block['Relationships']:
            if relationship['Type'] == 'VALUE':
                for value_id in relationship['Ids']:
                    return block_map.get(value_id)
    return None


def extract_table(table_block: dict, block_map: dict) -> dict:
    """Extract table data from a TABLE block"""
    rows = {}

    if 'Relationships' in table_block:
        for relationship in table_block['Relationships']:
            if relationship['Type'] == 'CHILD':
                for cell_id in relationship['Ids']:
                    cell = block_map.get(cell_id, {})
                    if cell.get('BlockType') == 'CELL':
                        row_idx = cell.get('RowIndex', 0)
                        col_idx = cell.get('ColumnIndex', 0)
                        text = get_text_from_block(cell, block_map)

                        if row_idx not in rows:
                            rows[row_idx] = {}
                        rows[row_idx][col_idx] = text

    # Convert to list of lists
    if not rows:
        return None

    max_row = max(rows.keys())
    max_col = max(max(cols.keys()) for cols in rows.values())

    table_data = []
    for r in range(1, max_row + 1):
        row_data = []
        for c in range(1, max_col + 1):
            row_data.append(rows.get(r, {}).get(c, ''))
        table_data.append(row_data)

    return {
        'rows': table_data,
        'confidence': table_block.get('Confidence', 0) / 100
    }


def update_document_status(tenant_id: str, document_id: str, status: str, error: str = None):
    """Update document status in DynamoDB"""
    table = dynamodb.Table(DOCUMENTS_TABLE)

    update_expr = 'SET #status = :status, updated_at = :updated_at'
    expr_values = {
        ':status': status,
        ':updated_at': datetime.utcnow().isoformat()
    }

    if error:
        update_expr += ', error_message = :error'
        expr_values[':error'] = error

    table.update_item(
        Key={'tenant_id': tenant_id, 'document_id': document_id},
        UpdateExpression=update_expr,
        ExpressionAttributeNames={'#status': 'status'},
        ExpressionAttributeValues=expr_values
    )


def save_extraction_results(tenant_id: str, document_id: str, extracted_data: dict):
    """Save extraction results to DynamoDB"""
    table = dynamodb.Table(DOCUMENTS_TABLE)

    table.update_item(
        Key={'tenant_id': tenant_id, 'document_id': document_id},
        UpdateExpression='SET extracted_data = :data, updated_at = :updated_at',
        ExpressionAttributeValues={
            ':data': extracted_data,
            ':updated_at': datetime.utcnow().isoformat()
        }
    )


def send_webhook_event(tenant_id: str, document_id: str, status: str,
                       data: dict = None, error: str = None):
    """Send event to EventBridge for webhook delivery"""
    event_detail = {
        'tenant_id': tenant_id,
        'document_id': document_id,
        'status': status,
        'timestamp': datetime.utcnow().isoformat()
    }

    if data:
        event_detail['extracted_data'] = data
    if error:
        event_detail['error'] = error

    try:
        eventbridge.put_events(
            Entries=[{
                'Source': 'docai.processor',
                'DetailType': 'DocumentProcessed',
                'Detail': json.dumps(event_detail),
                'EventBusName': EVENT_BUS_NAME
            }]
        )
    except ClientError as e:
        print(f"Failed to send event: {e}")
