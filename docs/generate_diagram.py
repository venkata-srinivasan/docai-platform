"""
DocAI Platform Architecture Diagram
Generates a professional AWS architecture diagram using the diagrams library
"""
from diagrams import Diagram, Cluster, Edge
from diagrams.aws.compute import Lambda
from diagrams.aws.database import Dynamodb
from diagrams.aws.storage import S3
from diagrams.aws.network import APIGateway, CloudFront
from diagrams.aws.security import Cognito
from diagrams.aws.ml import Textract
from diagrams.aws.integration import Eventbridge
from diagrams.aws.management import Cloudwatch
from diagrams.aws.general import Users

# Graph attributes for professional look
graph_attr = {
    "fontsize": "20",
    "bgcolor": "white",
    "pad": "0.5",
    "splines": "spline",
}

node_attr = {
    "fontsize": "12",
}

edge_attr = {
    "fontsize": "10",
}

with Diagram(
    "DocAI Platform - Document Intelligence SaaS",
    filename="/tmp/docai-platform/docs/architecture",
    show=False,
    direction="LR",
    graph_attr=graph_attr,
    node_attr=node_attr,
    edge_attr=edge_attr,
):
    # External users
    users = Users("Customers")

    with Cluster("AWS Cloud"):
        # Edge / Entry
        with Cluster("Edge Layer"):
            cdn = CloudFront("CloudFront\nCDN")
            api = APIGateway("API Gateway\nREST API")

        # Auth
        with Cluster("Security"):
            auth = Cognito("Cognito\nAuth & JWT")

        # Compute
        with Cluster("Compute Layer"):
            upload_fn = Lambda("Upload\nHandler")
            process_fn = Lambda("Document\nProcessor")
            get_fn = Lambda("Get Document\nHandler")
            webhook_fn = Lambda("Webhook\nDelivery")

        # AI/ML
        with Cluster("AI/ML"):
            textract = Textract("Textract\nOCR & Extraction")

        # Data
        with Cluster("Data Layer"):
            docs_bucket = S3("Documents\nBucket")
            docs_table = Dynamodb("Documents\nTable")
            users_table = Dynamodb("Users &\nUsage")

        # Integration
        with Cluster("Integration"):
            events = Eventbridge("EventBridge\nEvents")

        # Monitoring
        with Cluster("Observability"):
            monitoring = Cloudwatch("CloudWatch\nMetrics & Logs")

    # Flow connections
    users >> Edge(label="HTTPS") >> cdn >> api
    api >> Edge(label="Authorize") >> auth

    api >> upload_fn
    api >> get_fn

    upload_fn >> Edge(label="Generate\nPresigned URL") >> docs_bucket
    upload_fn >> docs_table
    upload_fn >> users_table

    docs_bucket >> Edge(label="S3 Event") >> process_fn
    process_fn >> textract
    textract >> process_fn
    process_fn >> docs_table
    process_fn >> events

    events >> webhook_fn

    get_fn >> docs_table

    # Monitoring connections (dashed)
    upload_fn >> Edge(style="dashed", color="gray") >> monitoring
    process_fn >> Edge(style="dashed", color="gray") >> monitoring
    get_fn >> Edge(style="dashed", color="gray") >> monitoring

print("Diagram generated: /tmp/docai-platform/docs/architecture.png")
