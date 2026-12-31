import sys
import json
import asyncio
from enum import Enum

import zhaquirks

from zigpy.zcl import AttributeReportedEvent, foundation

from zha.application.gateway import Gateway
from zha.application.helpers import (
    CoordinatorConfiguration,
    QuirksConfiguration,
    ZHAConfiguration,
    ZHAData,
)

# CHANGEME: Serial port assigned to your Zigbee coordinator.
# Windows: Check Device Manager under "Ports (COM & LPT)".
# Linux: Run `ls /dev/serial/by-id/`.
# macOS: Run `ls /dev/cu.*`.
SERIAL_PORT = "COM3"

# CHANGEME: Serial communication speed required by your coordinator firmware.
# Common values are 115200 and 57600. Consult the manufacturer's documentation.
BAUDRATE = 115200

# CHANGEME: Communication protocol used by your Zigbee coordinator.
# "ezsp"   - Silicon Labs EmberZNet
# "znp"    - Texas Instruments Z-Stack
# "deconz" - Dresden Elektronik (ConBee/RaspBee)
# "zigate" - ZiGate
# "xbee"   - Digi XBee
RADIO_TYPE = "ezsp"

last_states = {}


def jsonValue(value):
    if value is None:
        return None

    if isinstance(value, (str, int, float, bool)):
        return value

    if isinstance(value, Enum):
        return jsonValue(value.value)

    if isinstance(value, bytes):
        return value.hex()

    if isinstance(value, (list, tuple)):
        return [jsonValue(item) for item in value]

    if isinstance(value, dict):
        return {
            str(key): jsonValue(item)
            for key, item in value.items()
        }

    return str(value)


def send(payload):
    print(
        json.dumps(payload),
        flush=True
    )


def sendAttributeState(mac_address, endpoint, cluster, attribute, value, synchronous=False, request_id=None):
    event_type = "synchronous_state_update" if synchronous else "state_update"

    send({
        event_type: {
            "mac_address": mac_address,
            "endpoint": endpoint,
            "cluster": cluster,
            "request_id": request_id,
            "data": {
                "attribute": attribute,
                "value": value
            }
        }
    })


def attributeReported(event):
    value = jsonValue(event.value)

    key = (
        str(event.device_ieee),
        event.endpoint_id,
        event.cluster_id,
        event.attribute_id
    )

    if last_states.get(key) == value:
        return

    last_states[key] = value

    sendAttributeState(
        str(event.device_ieee),
        event.endpoint_id,
        event.cluster_id,
        event.attribute_id,
        value
    )


def listenToCluster(cluster):
    cluster.on_event(
        AttributeReportedEvent.event_type,
        attributeReported
    )


def listenToDevice(device):
    for endpoint_id, endpoint in device.endpoints.items():
        if endpoint_id == 0:
            continue

        for cluster in endpoint.in_clusters.values():
            listenToCluster(cluster)

        for cluster in endpoint.out_clusters.values():
            listenToCluster(cluster)


def listenToDevices(app):
    for device in app.devices.values():
        listenToDevice(device)


def findDevice(app, mac_address):
    return next(
        device
        for device in app.devices.values()
        if str(device.ieee).lower() == mac_address.lower()
    )


def findCluster(device, endpoint_id, cluster_id):
    endpoint = device.endpoints[endpoint_id]

    if cluster_id in endpoint.in_clusters:
        return endpoint.in_clusters[cluster_id]

    if cluster_id in endpoint.out_clusters:
        return endpoint.out_clusters[cluster_id]

    raise ValueError(
        f"Cluster {cluster_id} not found on endpoint {endpoint_id}"
    )


async def sendCommand(app, data):
    device = findDevice(
        app,
        data["mac_address"]
    )

    cluster = findCluster(
        device,
        data["endpoint"],
        data["cluster"]
    )

    command_type = data.get("command_type", "write")

    if command_type == "read":
        attributes = data["command"]

        if not isinstance(attributes, list):
            attributes = [attributes]

        successful, failed = await cluster.read_attributes(attributes)
        synchronous = data.get("synchronous", False)
        mac_address = str(device.ieee)
        endpoint = data["endpoint"]
        cluster_id = data["cluster"]

        for attribute, raw_value in successful.items():
            value = jsonValue(raw_value)

            if not synchronous:
                # Keep report deduplication consistent with the last published value.
                last_states[(mac_address, endpoint, cluster_id, attribute)] = value

            sendAttributeState(
                mac_address, endpoint, cluster_id, attribute, value, synchronous, data.get("request_id")
            )

        if failed or any(attribute not in successful for attribute in attributes):
            raise ValueError(f"Attribute read failed: {failed}")

        return

    command = data["command"]

    if isinstance(command, list):
        command_id, args = command
        response = await cluster.command(command_id, *args)
    else:
        response = await cluster.command(command)

    # Zigbee Default Response carries a ZCL status. A returned error status
    # must not be treated as a successful command just because no exception
    # was raised. Commands without an explicit status remain unconfirmed.
    status = response if isinstance(response, foundation.Status) else getattr(response, "status", None)
    if status is None and isinstance(response, (list, tuple)):
        # Some zigpy response representations are sequences of command ID/status.
        if len(response) in (1, 2) and isinstance(response[-1], foundation.Status):
            status = response[-1]

    if status is not None and status != foundation.Status.SUCCESS:
        raise ValueError(f"Zigbee command rejected: {status}")

    if data.get("synchronous", False):
        send({
            "command_result": {
                "mac_address": str(device.ieee),
                "request_id": data.get("request_id"),
                "status": "acknowledged" if status is not None else "dispatched"
            }
        })


async def stdinLoop(app):
    while True:
        line = await asyncio.get_running_loop().run_in_executor(
            None,
            sys.stdin.readline
        )

        if not line:
            return

        data = None

        try:
            data = json.loads(line)

            await sendCommand(
                app,
                data
            )

        except Exception as e:
            error = {
                "error": str(e)
            }

            if data and data.get("mac_address"):
                error["mac_address"] = data["mac_address"]

            if data and data.get("synchronous"):
                send({"command_result": {
                    **error,
                    "request_id": data.get("request_id"),
                    "status": "timed_out" if isinstance(e, TimeoutError) else "failed"
                }})
            else:
                send(error)


async def connectAndListen():
    gateway = None

    try:
        config = ZHAData(
            config=ZHAConfiguration(
                coordinator_configuration=CoordinatorConfiguration(
                    path=SERIAL_PORT,
                    baudrate=BAUDRATE,
                    radio_type=RADIO_TYPE,
                    flow_control=None,
                ),
                quirks_configuration=QuirksConfiguration(
                    enabled=True,
                    setup_function=zhaquirks.setup,
                ),
            ),
            zigpy_config={
                "database_path": "zigbee.db",
            },
        )

        gateway = await Gateway.async_from_config(
            config
        )

        await gateway.async_initialize()
        await gateway.async_initialize_devices_and_entities()

        app = gateway.application_controller

        listenToDevices(app)

        send({
            "connection": "connected"
        })

        await stdinLoop(app)

    except Exception as e:
        send({
            "error": str(e)
        })

    finally:
        if gateway:
            await gateway.shutdown()


if __name__ == "__main__":
    asyncio.run(connectAndListen())