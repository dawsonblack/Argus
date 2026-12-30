import argparse
import asyncio
import logging
from pathlib import Path

import zhaquirks
from zha.application.gateway import Gateway
from zha.application.helpers import (
    CoordinatorConfiguration,
    QuirksConfiguration,
    ZHAConfiguration,
    ZHAData,
)


def printDevice(device, label):
    print(
        f"{label}: {str(device.ieee).upper()} | "
        f"{device.manufacturer} | {device.model}",
        flush=True
    )

    for eid, endpoint in device.endpoints.items():
        if eid != 0:
            print(f"  Endpoint {eid}: {list(endpoint.in_clusters)}")


async def pairDevices(seconds, port):
    database_path = Path(__file__).resolve().parents[2] / "zigbee.db"

    if not database_path.is_file():
        raise FileNotFoundError(database_path)

    config = ZHAData(
        config=ZHAConfiguration(
            coordinator_configuration=CoordinatorConfiguration(
                path=port,
                baudrate=115200,
                radio_type="ezsp",
                flow_control=None,
            ),
            quirks_configuration=QuirksConfiguration(
                enabled=True,
                setup_function=zhaquirks.setup,
            ),
        ),
        zigpy_config={
            "database_path": str(database_path),
        },
    )

    gateway = await Gateway.async_from_config(config)

    try:
        await gateway.async_initialize()
        await gateway.async_initialize_devices_and_entities()

        app = gateway.application_controller

        known_devices = {
            device.ieee
            for device in app.devices.values()
            if device.is_initialized
        }

        try:
            await app.permit(time_s=seconds)

            print(
                f"PAIRING OPEN FOR {seconds} SECONDS",
                flush=True
            )

            await asyncio.sleep(seconds)

        finally:
            try:
                await app.permit(time_s=0)
            finally:
                print("\n--- DEVICE SUMMARY ---")

                for device in app.devices.values():
                    if device.nwk == 0:
                        continue

                    if not device.is_initialized:
                        printDevice(device, "NOT INITIALIZED")
                    elif device.ieee not in known_devices:
                        printDevice(device, "NEW DEVICE")
                    else:
                        printDevice(device, "KNOWN DEVICE")

    finally:
        await gateway.shutdown()


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--seconds", type=int, default=120)
    parser.add_argument("--port", default="COM3")
    args = parser.parse_args()

    if not 1 <= args.seconds <= 254:
        parser.error("--seconds must be between 1 and 254")

    logging.basicConfig(
        level=logging.INFO,
        format="[%(levelname)s] %(name)s: %(message)s",
    )

    try:
        asyncio.run(pairDevices(args.seconds, args.port))
    except KeyboardInterrupt:
        print("Pairing stopped.")
