"""Daily IAM credential-age reports delivered to a Microsoft Teams channel.

Deployed independently in each AWS account. Posts two separate cards:
  1. Console passwords not rotated within PASSWORD_MAX_AGE_DAYS
  2. Access keys not rotated within ACCESS_KEY_MAX_AGE_DAYS

Both are derived from a single IAM credential report call.
"""

from __future__ import annotations

import csv
import io
import json
import logging
import os
import time
import urllib.error
import urllib.request
from datetime import datetime, timezone

import boto3
from botocore.exceptions import ClientError

LOG = logging.getLogger()
LOG.setLevel(os.environ.get("LOG_LEVEL", "INFO"))


def _flag(name: str, default: str = "true") -> bool:
    return os.environ.get(name, default).lower() == "true"


WEBHOOK_PARAM_NAME = os.environ["WEBHOOK_PARAM_NAME"]
ENVIRONMENT = os.environ.get("ENVIRONMENT", "").strip()
ENVIRONMENT_COLOR = os.environ.get("ENVIRONMENT_COLOR", "").strip()
PASSWORD_MAX_AGE_DAYS = int(os.environ.get("PASSWORD_MAX_AGE_DAYS", "90"))
ACCESS_KEY_MAX_AGE_DAYS = int(os.environ.get("ACCESS_KEY_MAX_AGE_DAYS", "90"))
REPORT_PASSWORDS = _flag("REPORT_PASSWORDS")
REPORT_ACCESS_KEYS = _flag("REPORT_ACCESS_KEYS")
RESOLVE_ACCESS_KEY_IDS = _flag("RESOLVE_ACCESS_KEY_IDS")
NOTIFY_WHEN_EMPTY = _flag("NOTIFY_WHEN_EMPTY")
MAX_ROWS_IN_CARD = int(os.environ.get("MAX_ROWS_IN_CARD", "25"))

NOT_APPLICABLE = {"N/A", "not_supported", "no_information", ""}
ROOT_USER = "<root_account>"

# Adaptive Card text colours by environment, used when ENVIRONMENT_COLOR is unset.
# Anything unrecognised falls back to Accent, so custom names still render.
ENVIRONMENT_COLORS = {
    "prod": "Attention",
    "prd": "Attention",
    "production": "Attention",
    "preprod": "Warning",
    "stage": "Warning",
    "staging": "Warning",
    "uat": "Warning",
    "qa": "Warning",
    "test": "Accent",
    "dev": "Accent",
    "development": "Accent",
    "sandbox": "Good",
    "sbx": "Good",
}


def environment_color() -> str:
    return ENVIRONMENT_COLOR or ENVIRONMENT_COLORS.get(ENVIRONMENT.lower(), "Accent")

_iam = boto3.client("iam")
_ssm = boto3.client("ssm")
_sts = boto3.client("sts")
_webhook_url: str | None = None


# --------------------------------------------------------------------------
# Account context
# --------------------------------------------------------------------------
def get_webhook_url() -> str:
    global _webhook_url
    if _webhook_url is None:
        _webhook_url = _ssm.get_parameter(Name=WEBHOOK_PARAM_NAME, WithDecryption=True)["Parameter"]["Value"].strip()
    return _webhook_url


def account_context() -> dict:
    account_id = _sts.get_caller_identity()["Account"]
    try:
        aliases = _iam.list_account_aliases().get("AccountAliases", [])
        alias = aliases[0] if aliases else ""
    except ClientError:
        alias = ""
    return {"account_id": account_id, "alias": alias}


def credential_report_rows() -> list[dict]:
    """Trigger, download and parse the credential report.

    AWS regenerates it at most every 4 hours; a cached copy returns instantly.
    """
    deadline = time.time() + 120
    while time.time() < deadline:
        if _iam.generate_credential_report()["State"] == "COMPLETE":
            content = _iam.get_credential_report()["Content"].decode("utf-8")
            return list(csv.DictReader(io.StringIO(content)))
        time.sleep(3)
    raise TimeoutError("Credential report did not reach COMPLETE within 120s")


def _age_days(raw: str, now: datetime) -> tuple[int, str] | None:
    """Return (age_in_days, YYYY-MM-DD) or None when the field is not a date."""
    if raw in NOT_APPLICABLE:
        return None
    parsed = datetime.fromisoformat(raw)
    return (now - parsed).days, parsed.strftime("%Y-%m-%d")


# --------------------------------------------------------------------------
# Finding 1: console passwords
# --------------------------------------------------------------------------
def find_stale_passwords(rows: list[dict]) -> list[dict]:
    now = datetime.now(timezone.utc)
    findings = []

    for row in rows:
        # Only users with console access have a password to age out. The root
        # row reports "not_supported" here and drops out.
        if row.get("password_enabled") != "true":
            continue

        aged = _age_days(row.get("password_last_changed", ""), now)
        if aged is None:
            continue
        age_days, last_changed = aged
        if age_days <= PASSWORD_MAX_AGE_DAYS:
            continue

        findings.append(
            {
                "user": row["user"],
                "age_days": age_days,
                "days_over": age_days - PASSWORD_MAX_AGE_DAYS,
                "last_changed": last_changed,
                "mfa": row.get("mfa_active") == "true",
            }
        )

    findings.sort(key=lambda f: f["age_days"], reverse=True)
    return findings


# --------------------------------------------------------------------------
# Finding 2: access keys
# --------------------------------------------------------------------------
def find_stale_access_keys(rows: list[dict]) -> list[dict]:
    """Both key slots for every user, including the account root user.

    An access key cannot be rotated in place, so last_rotated is the key's
    creation date.
    """
    now = datetime.now(timezone.utc)
    findings = []

    for row in rows:
        user = row["user"]
        for slot in ("1", "2"):
            if row.get(f"access_key_{slot}_active") != "true":
                continue

            aged = _age_days(row.get(f"access_key_{slot}_last_rotated", ""), now)
            if aged is None:
                continue
            age_days, last_rotated = aged
            if age_days <= ACCESS_KEY_MAX_AGE_DAYS:
                continue

            last_used_raw = row.get(f"access_key_{slot}_last_used_date", "")
            used = _age_days(last_used_raw, now)
            service = row.get(f"access_key_{slot}_last_used_service", "")

            findings.append(
                {
                    "user": user,
                    "is_root": user == ROOT_USER,
                    "slot": slot,
                    "key_id": "",  # filled in by resolve_key_ids
                    "age_days": age_days,
                    "days_over": age_days - ACCESS_KEY_MAX_AGE_DAYS,
                    "last_rotated": last_rotated,
                    "last_used": used[1] if used else "never",
                    "last_used_days": used[0] if used else None,
                    "last_used_service": service if service not in NOT_APPLICABLE else "",
                }
            )

    # Unused-and-ancient keys first: those are the cheapest to remove and the
    # most dangerous to leave.
    findings.sort(key=lambda f: (f["last_used_days"] is not None, -f["age_days"]))
    return findings


def resolve_key_ids(findings: list[dict]) -> None:
    """Attach real AccessKeyIds so the card is actionable.

    The credential report omits key IDs, so this calls ListAccessKeys once per
    affected user and matches on creation date. Root keys cannot be listed via
    the IAM API and keep their slot label.
    """
    for user in {f["user"] for f in findings if not f["is_root"]}:
        try:
            metadata = _iam.list_access_keys(UserName=user)["AccessKeyMetadata"]
        except ClientError as exc:
            LOG.warning("ListAccessKeys failed for %s: %s", user, exc)
            continue

        by_created = {md["CreateDate"].strftime("%Y-%m-%d"): md["AccessKeyId"] for md in metadata}
        for finding in findings:
            if finding["user"] == user:
                finding["key_id"] = by_created.get(finding["last_rotated"], "")


# --------------------------------------------------------------------------
# Adaptive Card construction
# --------------------------------------------------------------------------
def _text(text: str, **kwargs) -> dict:
    block = {"type": "TextBlock", "text": text, "wrap": True}
    block.update(kwargs)
    return block


def _row(cells: list[tuple[str, str]], header: bool = False, highlight: dict[int, str] | None = None) -> dict:
    """cells is a list of (text, width). highlight maps column index -> colour."""
    columns = []
    for i, (cell, width) in enumerate(cells):
        block = _text(cell, size="Small", weight="Bolder" if header else "Default", isSubtle=header)
        if not header and highlight and i in highlight:
            block["color"] = highlight[i]
            block["weight"] = "Bolder"
        columns.append({"type": "Column", "width": width, "items": [block]})
    return {"type": "ColumnSet", "columns": columns, "separator": not header}


def _subtitle(context: dict, threshold_days: int) -> dict:
    """Account · environment · threshold · timestamp.

    A RichTextBlock rather than a TextBlock so the environment run can carry its
    own colour; Adaptive Card markdown has no inline colour syntax.
    """
    account = f"Account {context['account_id']}"
    if context["alias"]:
        account += f" ({context['alias']})"

    stamp = datetime.now(timezone.utc).strftime("%Y-%m-%d %H:%M UTC")
    inlines: list[dict] = [{"type": "TextRun", "text": f"{account} · ", "size": "Small", "isSubtle": True}]

    if ENVIRONMENT:
        inlines.append(
            {
                "type": "TextRun",
                "text": ENVIRONMENT,
                "size": "Small",
                "weight": "Bolder",
                "color": environment_color(),
            }
        )
        inlines.append({"type": "TextRun", "text": " · ", "size": "Small", "isSubtle": True})

    inlines.append(
        {
            "type": "TextRun",
            "text": f"threshold {threshold_days} days · {stamp}",
            "size": "Small",
            "isSubtle": True,
        }
    )
    return {"type": "RichTextBlock", "spacing": "None", "inlines": inlines}


def _shell(title: str, subtitle: dict, body: list[dict], deep_link: str) -> dict:
    return {
        "type": "message",
        "attachments": [
            {
                "contentType": "application/vnd.microsoft.card.adaptive",
                "contentUrl": None,
                "content": {
                    "type": "AdaptiveCard",
                    "$schema": "http://adaptivecards.io/schemas/adaptive-card.json",
                    "version": "1.4",
                    "msteams": {"width": "Full"},
                    "body": [
                        _text(title, size="Large", weight="Bolder"),
                        subtitle,
                        *body,
                    ],
                    "actions": [{"type": "Action.OpenUrl", "title": "Open IAM console", "url": deep_link}],
                },
            }
        ],
    }


def build_password_card(findings: list[dict], context: dict) -> dict:
    subtitle = _subtitle(context, PASSWORD_MAX_AGE_DAYS)

    if not findings:
        body = [_text("✅ No console passwords are past the threshold.", color="Good", weight="Bolder")]
        return _shell("IAM Console Password Age", subtitle, body, "https://console.aws.amazon.com/iam/home#/users")

    body: list[dict] = [
        _text(f"⚠️ **{len(findings)}** console password(s) past the threshold.", color="Attention", weight="Bolder"),
        _row(
            [("IAM User", "stretch"), ("Last changed", "auto"), ("Age", "auto"), ("Over by", "auto"), ("MFA", "auto")],
            header=True,
        ),
    ]

    for finding in findings[:MAX_ROWS_IN_CARD]:
        body.append(
            _row(
                [
                    (finding["user"], "stretch"),
                    (finding["last_changed"], "auto"),
                    (f"{finding['age_days']}d", "auto"),
                    (f"+{finding['days_over']}d", "auto"),
                    ("yes" if finding["mfa"] else "NO", "auto"),
                ],
                highlight={3: "Attention"} | ({} if finding["mfa"] else {4: "Attention"}),
            )
        )

    if len(findings) > MAX_ROWS_IN_CARD:
        body.append(
            _text(
                f"…and {len(findings) - MAX_ROWS_IN_CARD} more — full list in CloudWatch Logs.",
                isSubtle=True,
                size="Small",
            )
        )

    return _shell("IAM Console Password Age", subtitle, body, "https://console.aws.amazon.com/iam/home#/users")


def build_access_key_card(findings: list[dict], context: dict) -> dict:
    subtitle = _subtitle(context, ACCESS_KEY_MAX_AGE_DAYS)
    link = "https://console.aws.amazon.com/iam/home#/users"

    if not findings:
        body = [_text("✅ No active access keys are past the threshold.", color="Good", weight="Bolder")]
        return _shell("IAM Access Key Age", subtitle, body, link)

    never_used = sum(1 for f in findings if f["last_used_days"] is None)
    root_keys = sum(1 for f in findings if f["is_root"])

    headline = f"⚠️ **{len(findings)}** active access key(s) past the threshold."
    if never_used:
        headline += f" **{never_used}** never used — safe to delete."

    body: list[dict] = [
        _text(headline, color="Attention", weight="Bolder"),
        _row(
            [("IAM User", "stretch"), ("Key", "auto"), ("Age", "auto"), ("Over by", "auto"), ("Last used", "auto")],
            header=True,
        ),
    ]

    for finding in findings[:MAX_ROWS_IN_CARD]:
        user = "root user" if finding["is_root"] else finding["user"]
        key_label = finding["key_id"] or f"slot {finding['slot']}"
        last_used = finding["last_used"]
        if finding["last_used_service"]:
            last_used += f" ({finding['last_used_service']})"

        highlight = {3: "Attention"}
        if finding["last_used_days"] is None:
            highlight[4] = "Warning"
        if finding["is_root"]:
            highlight[0] = "Attention"

        body.append(
            _row(
                [
                    (user, "stretch"),
                    (key_label, "auto"),
                    (f"{finding['age_days']}d", "auto"),
                    (f"+{finding['days_over']}d", "auto"),
                    (last_used, "auto"),
                ],
                highlight=highlight,
            )
        )

    if len(findings) > MAX_ROWS_IN_CARD:
        body.append(
            _text(
                f"…and {len(findings) - MAX_ROWS_IN_CARD} more — full list in CloudWatch Logs.",
                isSubtle=True,
                size="Small",
            )
        )

    # A long-lived root access key is a different severity of problem from a
    # stale user key, so it gets its own line rather than blending into the table.
    if root_keys:
        body.append(
            _text(
                "🚨 An account **root user** access key is active. AWS advises deleting root "
                "keys outright rather than rotating them.",
                color="Attention",
                weight="Bolder",
                separator=True,
            )
        )

    return _shell("IAM Access Key Age", subtitle, body, link)


# --------------------------------------------------------------------------
# Delivery
# --------------------------------------------------------------------------
def post_to_teams(payload: dict) -> int:
    request = urllib.request.Request(
        get_webhook_url(),
        data=json.dumps(payload).encode("utf-8"),
        headers={"Content-Type": "application/json"},
        method="POST",
    )
    try:
        with urllib.request.urlopen(request, timeout=30) as response:
            LOG.info("Teams responded %s", response.status)
            return response.status
    except urllib.error.HTTPError as exc:
        LOG.error("Teams rejected the card: %s %s", exc.code, exc.read().decode("utf-8", "replace"))
        raise


# --------------------------------------------------------------------------
# Entry point
# --------------------------------------------------------------------------
def handler(event, context):  # noqa: ARG001
    ctx = account_context()
    rows = credential_report_rows()

    passwords = find_stale_passwords(rows) if REPORT_PASSWORDS else []
    keys = find_stale_access_keys(rows) if REPORT_ACCESS_KEYS else []

    if keys and RESOLVE_ACCESS_KEY_IDS:
        resolve_key_ids(keys)

    for finding in passwords:
        LOG.info("STALE_PASSWORD %s %s %s", ENVIRONMENT or "-", ctx["account_id"], json.dumps(finding))
    for finding in keys:
        LOG.info("STALE_ACCESS_KEY %s %s %s", ENVIRONMENT or "-", ctx["account_id"], json.dumps(finding))

    posted = 0

    # Two separate POSTs, not two attachments in one message: the Teams Workflows
    # trigger renders only the first attachment of a message.
    if REPORT_PASSWORDS and (passwords or NOTIFY_WHEN_EMPTY):
        post_to_teams(build_password_card(passwords, ctx))
        posted += 1

    if REPORT_ACCESS_KEYS and (keys or NOTIFY_WHEN_EMPTY):
        if posted:
            time.sleep(1)  # keeps the two cards in a predictable order
        post_to_teams(build_access_key_card(keys, ctx))
        posted += 1

    return {
        "environment": ENVIRONMENT,
        "account_id": ctx["account_id"],
        "stale_passwords": len(passwords),
        "stale_access_keys": len(keys),
        "cards_posted": posted,
    }
