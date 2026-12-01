import json
import traceback
from datetime import datetime

from openai_consts import (
    CANVAS_CONTENT,
    DEFAULT_PAGE_LIMIT,
    ENDPOINT_REGISTRY,
    USER_CANVASES,
    USERS,
)
from openai_helper import OpenAIHelper
from splunklib import modularinput as smi
from utils import get_float_value


def validate_input(definition: smi.ValidationDefinition):
    return


def to_epoch(value):
    """Normalize a created_at/updated_at value to a float epoch.

    Skills/Agent Skills return epoch numbers; Workspace Plugins return an
    ISO-8601 string (e.g. "2025-09-23T00:58:39+00:00"). Returns None when the
    value is missing or cannot be parsed.
    """
    if value is None:
        return None
    if isinstance(value, (int, float)):
        return float(value)
    try:
        return datetime.fromisoformat(str(value)).timestamp()
    except (ValueError, TypeError):
        return None


def get_canvases(helper, base_url, api_key, workspace_id, params):
    users, last_id = helper.make_request(base_url, api_key, workspace_id, USERS, params)

    canvases = []

    if users:
        for user in users:
            user_id = user["id"]
            user_canvases_endpoint = USER_CANVASES.format(user_id=user_id)

            # Get each canvas from each user
            user_canvases, _ = helper.make_request(
                base_url, api_key, workspace_id, user_canvases_endpoint, {}
            )

            if user_canvases:
                for canvas in user_canvases:
                    canvas_id = canvas["id"]
                    canvas_content_endpoint = CANVAS_CONTENT.format(
                        user_id=user_id, textdoc_id=canvas_id
                    )

                    # Get the canvas content
                    canvas_content, _ = helper.make_request(
                        api_key, workspace_id, canvas_content_endpoint, {}
                    )

                    if canvas_content:
                        canvases.append(canvas_content)

    return canvases, last_id


def stream_events(inputs: smi.InputDefinition, event_writer: smi.EventWriter):
    for input_name, input_item in inputs.inputs.items():
        normalized_input_name = input_name.split("/")[-1]
        session_key = inputs.metadata["session_key"]
        account_name = input_item.get("account")

        try:
            # Initialize Helper
            helper = OpenAIHelper(
                normalized_input_name, session_key, input_item, account_name
            )
            checkpoint = helper.checkpointer
            logger = helper.logger

            # arguments provided by the user
            endpoint_arg = input_item.get("endpoint")

            checkpoint_name = f"{normalized_input_name}_checkpoint"

            base_url, api_key, workspace_id = helper.get_account_data(
                "openai_compliance_addon_for_splunk_account"
            )

            checkpoint_value = helper.get_checkpoint_for_request(
                checkpoint_name, endpoint_arg, start_time_arg=None
            )

            logger.debug(
                f"Ingesting data from {endpoint_arg} endpoint - Workspace: {workspace_id}."
            )

            logger.debug(f"Using {checkpoint_value} as checkpoint for {endpoint_arg}")

            # Allow-list guard: reject endpoints we don't know how to handle
            # before making any HTTP request (also protects against manual
            # edits to inputs.conf).
            endpoint_spec = ENDPOINT_REGISTRY.get(endpoint_arg)
            if endpoint_spec is None:
                logger.error(
                    f"Unsupported endpoint '{endpoint_arg}'. "
                    f"Allowed: {sorted(ENDPOINT_REGISTRY)}."
                )
                return

            params = {"limit": DEFAULT_PAGE_LIMIT}

            event_count = 0
            sourcetype = f"openai:compliance:{endpoint_arg}"

            if endpoint_spec["mode"] == "nested":
                canvases, last_id = get_canvases(
                    helper, base_url, api_key, workspace_id, {}
                )

                if not canvases:
                    logger.info(f"No canvases found for workspace {workspace_id}")
                    return

                for canvas in canvases:
                    event_writer.write_event(
                        smi.Event(
                            data=json.dumps(canvas),
                            index=input_item.get("index"),
                            sourcetype=sourcetype,
                        )
                    )

                    event_count += 1

                checkpoint.update(checkpoint_name, last_id)
                logger.debug(f"New checkpoint saved for canvases: {last_id}")
            else:
                # get the data: GET (users/gpts/projects/plugins) or
                # POST (skills/agent-skills)
                if endpoint_spec["method"] == "POST":
                    data, last_id = helper.make_request_post(
                        base_url,
                        api_key,
                        workspace_id,
                        endpoint_arg,
                        {"limit": DEFAULT_PAGE_LIMIT},
                    )
                else:
                    data, last_id = helper.make_request(
                        base_url, api_key, workspace_id, endpoint_arg, params
                    )

                if not data:
                    logger.info(f"No data found for {endpoint_arg} at this time.")
                    return

                checkpoint_value_ts = get_float_value(checkpoint_value)

                latest_created_at = checkpoint_value_ts

                for event in data:
                    # created_at may be epoch (skills) or ISO-8601 (plugins)
                    created_at = to_epoch(event.get("created_at"))

                    if created_at is None:
                        # Keep events that have no usable timestamp (e.g. some
                        # plugins) rather than dropping them; index with no
                        # explicit time so Splunk falls back to ingest time.
                        logger.warning(
                            f"Event without a parseable created_at for "
                            f"{endpoint_arg}; indexing without explicit time."
                        )
                        event_writer.write_event(
                            smi.Event(
                                data=json.dumps(event),
                                index=input_item.get("index"),
                                sourcetype=sourcetype,
                            )
                        )
                        event_count += 1
                        continue

                    # event already ingested
                    if created_at <= checkpoint_value_ts:
                        continue

                    # track latest created_at timestamp
                    latest_created_at = max(created_at, latest_created_at)

                    event_writer.write_event(
                        smi.Event(
                            data=json.dumps(event),
                            index=input_item.get("index"),
                            sourcetype=sourcetype,
                            time=created_at,
                        )
                    )

                    event_count += 1

                if latest_created_at > checkpoint_value_ts:
                    checkpoint.update(checkpoint_name, latest_created_at)
                    logger.debug(
                        f"New checkpoint saved for {endpoint_arg}: {latest_created_at}"
                    )

            logger.info(
                f"Execution completed. A total of {event_count} new events were ingested for {sourcetype}."
            )
        except Exception as e:  # noqa: BLE001
            logger.error(
                f"An error has ocurred in stream_events: {e}.  Traceback: {traceback.format_exc()}"
            )
