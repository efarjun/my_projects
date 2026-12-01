import boto3
import logging
import os
from pgpy import PGPKey, PGPMessage
from botocore.exceptions import NoCredentialsError, ClientError

# Set up logging
logger = logging.getLogger()
logger.setLevel(logging.INFO)

# Initialize S3 client
s3_client = boto3.client('s3')

# Load PGP public key for encryption
PUBLIC_KEY_PATH = 'example_public_key.asc'  # Replace with your public key file path
with open(PUBLIC_KEY_PATH, 'r') as key_file:
    PUBLIC_KEY = PGPKey()
    PUBLIC_KEY.parse(key_file.read())

def encrypt_file(file_content):
    """
    Encrypts the file content using PGP.
    """
    try:
        message = PGPMessage.new(file_content)
        encrypted_message = PUBLIC_KEY.encrypt(message)
        return str(encrypted_message).encode()  # Convert string back to bytes for S3 upload
    except Exception as e:
        logger.error(f"Encryption failed: {e}")
        raise

def move_file(source_bucket, source_key, destination_key):
    """
    Moves a file from one location to another in the same S3 bucket.
    """
    try:
        s3_client.copy_object(CopySource={'Bucket': source_bucket, 'Key': source_key}, 
                              Bucket=source_bucket, Key=destination_key)
        s3_client.delete_object(Bucket=source_bucket, Key=source_key)
        logger.info(f"File moved from {source_key} to {destination_key}")
    except Exception as e:
        logger.error(f"Failed to move file: {e}")
        raise

def lambda_handler(event, context):
    try:
        source_bucket = event['Records'][0]['s3']['bucket']['name']
        source_key = event['Records'][0]['s3']['object']['key']

        if source_key.endswith(".gpg") or source_key.endswith(".pgp"):
            logger.info(f"File {source_key} is already encrypted. Skipping.")
            return

        if not source_key.startswith('To_example/') or 'Archive/' in source_key:
            logger.info(f"File {source_key} is not a new file in 'To_example/'. Skipping.")
            return

        if not (source_key.lower().endswith('.csv') or source_key.lower().endswith('.dat')):
            logger.error(f"File {source_key} does not have a .csv or .dat extension and cannot be encrypted.")
            failed_key = source_key.replace('To_example/', 'failed_encryption/')
            move_file(source_bucket, source_key, failed_key)
            logger.info(f"File {source_key} moved to {failed_key} due to incorrect file type.")
            return

        file_obj = s3_client.get_object(Bucket=source_bucket, Key=source_key)
        file_content = file_obj['Body'].read()

        encrypted_content = encrypt_file(file_content)

        # Use .gpg instead of .pgp
        destination_key = source_key.replace('To_example/', 'To_example/') + ".gpg"

        s3_client.put_object(Bucket=source_bucket, Key=destination_key, Body=encrypted_content)

        archive_key = source_key.replace('To_example/', 'To_example/Archive/')
        move_file(source_bucket, source_key, archive_key)

        logger.info(f"File {source_key} encrypted to {destination_key} and archived to {archive_key}")

    except Exception as e:
        logger.error(f"Error processing file: {e}")
        failed_key = source_key.replace('To_example/', 'failed_encryption/')
        move_file(source_bucket, source_key, failed_key)
        logger.info(f"File {source_key} moved to {failed_key} due to encryption failure")
