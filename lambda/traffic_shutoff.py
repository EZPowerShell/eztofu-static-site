"""Disable a CloudFront distribution when a CloudWatch traffic alarm fires."""

import logging
import os

import boto3
from botocore.exceptions import ClientError

MAX_ATTEMPTS = 3

logger = logging.getLogger()
logger.setLevel(logging.INFO)

cloudfront = boto3.client("cloudfront")
sns = boto3.client("sns")


def disable(distribution_id):
    """Return True if this call disabled the distribution, False if it was already off."""
    for attempt in range(1, MAX_ATTEMPTS + 1):
        current = cloudfront.get_distribution_config(Id=distribution_id)
        config = current["DistributionConfig"]
        if not config["Enabled"]:
            return False

        config["Enabled"] = False
        try:
            cloudfront.update_distribution(
                Id=distribution_id,
                IfMatch=current["ETag"],
                DistributionConfig=config,
            )
            return True
        except ClientError as error:
            # Both alarms can fire at once. If something else updated the distribution first, try again
            stale = error.response["Error"]["Code"] in ("InvalidIfMatchVersion", "PreconditionFailed")
            if not stale or attempt == MAX_ATTEMPTS:
                raise


def notify(subject, message):
    # A failed email must not make Lambda retry a shutoff that already worked
    try:
        sns.publish(TopicArn=os.environ["TOPIC_ARN"], Subject=subject[:100], Message=message)
    except ClientError:
        logger.exception("Could not send notification: %s", subject)


def handler(event, _context):
    distribution_id = os.environ["DISTRIBUTION_ID"]
    site = os.environ["SITE"]
    alarm = event.get("alarmData", {})
    if alarm.get("state", {}).get("value") != "ALARM":
        logger.info("Ignoring event that is not an alarm: %s", event)
        return

    reason = f"Alarm: {alarm.get('alarmName')}\nReason: {alarm['state'].get('reason')}"
    try:
        disabled = disable(distribution_id)
    except Exception as error:
        logger.exception("Could not disable %s", distribution_id)
        notify(
            f"ACTION NEEDED: could not shut off {site}",
            f"Distribution {distribution_id} is STILL SERVING TRAFFIC. "
            f"Disable it in the CloudFront console now.\n\nError: {error}\n{reason}",
        )
        raise

    if not disabled:
        logger.info("%s is already disabled", distribution_id)
        return

    logger.info("Disabled %s", distribution_id)
    notify(
        f"Shut off {site}",
        f"Distribution {distribution_id} was disabled because of unusual traffic. "
        "CloudFront takes a few minutes to stop serving everywhere.\n\n"
        f"{reason}\n\n"
        "To bring the site back, enable the distribution in the CloudFront console "
        "or run a new tofu/terraform apply.",
    )
