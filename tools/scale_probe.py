"""
Talk to a Vitafit scale from a PC, to check what it really says before trusting the phone app.

    py -m pip install bleak
    py tools/scale_probe.py            # then step on the scale (bare feet) and stay on it
    py tools/scale_probe.py --scan     # only list what Bluetooth LE devices are in range
    py tools/scale_probe.py --selftest # check the frame code against known frames, no Bluetooth

It waits for a device whose name starts with "Vitafit" (if yours is called something else, run --scan while standing
on the scale, spot the new device, then pass --address), connects, runs the same weigh-in
conversation as the app (see VitafitProtocol.kt), prints every frame and writes the whole log to
tools/probe-logs/. If the scale offers other services than expected, the full list is printed and every
notifying characteristic is recorded for 20 seconds, so a different model can still be worked out from the log.

Close the Vitafit phone app (or turn the phone's Bluetooth off) first: a scale talks to one device at a time.
"""
import argparse
import asyncio
import datetime
import pathlib
import sys

SERVICE = "0000fff0-0000-1000-8000-00805f9b34fb"
NOTIFY = "0000fff1-0000-1000-8000-00805f9b34fb"
WRITE = "0000fff2-0000-1000-8000-00805f9b34fb"

HDR_SCALE, HDR_PHONE, PRODUCT, TRAILER = 0x5A, 0xA5, 0x26, 0xAA
TYPE_WEIGHT, TYPE_IMPEDANCE = 0x10, 0x11


def checksum(frame, start, end):
    acc = 0
    for b in frame[start:end]:
        acc ^= b
    return acc


def command(kind, data=b""):
    f = bytearray([HDR_PHONE, len(data) + 4, PRODUCT, kind]) + bytearray(data)
    f.append(checksum(f, 1, len(f)))
    f.append(TRAILER)
    return bytes(f)


def parse(frame):
    """('weight', kg, stable) / ('impedance', ohm) / ('other', type) / None when not one valid scale frame."""
    f = bytes(frame)
    if len(f) < 6 or f[0] != HDR_SCALE or f[2] != PRODUCT or f[-1] != TRAILER:
        return None
    if f[1] != len(f) - 2 or checksum(f, 1, len(f) - 2) != f[-2]:
        return None
    kind = f[3]
    if kind == TYPE_WEIGHT and len(f) >= 12:
        return ("weight", ((f[8] << 8) | f[9]) / 100.0, f[4] == 2)
    if kind == TYPE_IMPEDANCE and len(f) >= 13:
        return ("impedance", (f[9] << 8) | f[10])
    return ("other", kind)


def selftest():
    assert parse(bytes.fromhex("5a0a26100200002121340aaa")) == ("weight", 85.0, True)
    assert parse(bytes.fromhex("5a0a26100100002121437eaa")) == ("weight", 85.15, False)
    assert parse(bytes.fromhex("5a0b261100000000000189b4aa")) == ("impedance", 393)
    assert parse(bytes.fromhex("5a0a26100200002121340faa")) is None  # bad checksum
    assert command(0x33, b"\x00") == bytes.fromhex("a50526330010aa")
    assert command(0x44) == bytes.fromhex("a504264466aa")
    assert command(0x17, b"\x01") == bytes.fromhex("a50526170135aa")
    assert command(0x17, b"\x02") == bytes.fromhex("a50526170236aa")
    print("frame code OK")


class Log:
    def __init__(self):
        folder = pathlib.Path(__file__).parent / "probe-logs"
        folder.mkdir(exist_ok=True)
        self.path = folder / f"probe-{datetime.datetime.now():%Y%m%d-%H%M%S}.log"
        self.file = open(self.path, "w", encoding="utf-8")

    def __call__(self, text):
        line = f"{datetime.datetime.now():%H:%M:%S.%f}"[:-3] + "  " + text
        print(line)
        self.file.write(line + "\n")
        self.file.flush()


async def scan_only(seconds):
    from bleak import BleakScanner
    print(f"Scanning {seconds} s ...")
    found = await BleakScanner.discover(timeout=seconds, return_adv=True)
    for address, (device, adv) in sorted(found.items(), key=lambda kv: -kv[1][1].rssi):
        print(f"{adv.rssi:4d} dBm  {address}  {device.name or adv.local_name or '(no name)'}  {adv.service_uuids}")
    print(f"{len(found)} devices")


async def run(wait_seconds, address, unit="kg"):
    from bleak import BleakClient, BleakScanner

    unit_byte = { "kg": b"\x01", "lb": b"\x02", "st": b"\x03" }.get(unit.lower(), b"\x01")
    log = Log()
    log(f"log file: {log.path}")
    log(f"scale display unit requested: {unit}")
    hit = asyncio.get_event_loop().create_future()

    def on_seen(device, adv):
        name = device.name or adv.local_name or ""
        # 0xFFF0 is a generic service that plenty of unrelated gadgets use, so only the name counts
        likely = name.lower().startswith("vitafit")
        if (address and device.address.lower() == address.lower()) or (not address and likely):
            if not hit.done():
                log(f"found {name!r} {device.address} rssi {adv.rssi} services {adv.service_uuids}")
                hit.set_result(device)

    log(f"waiting up to {wait_seconds} s: step on the scale now and stay on it ...")
    async with BleakScanner(on_seen):
        try:
            device = await asyncio.wait_for(hit, wait_seconds)
        except asyncio.TimeoutError:
            log("no device named Vitafit... seen. Run with --scan while standing on the scale and look for a new name.")
            return 1

    done = asyncio.Event()
    state = {"weight": None, "impedance": None, "buffer": b"", "writer": None}

    async def send(client, data):
        log("tx  " + data.hex(" "))
        try:
            await client.write_gatt_char(WRITE, data, response=True)
        except Exception:
            await client.write_gatt_char(WRITE, data, response=False)

    def on_notify(client, _char, data):
        log("rx  " + bytes(data).hex(" "))
        state["buffer"] += bytes(data)
        buf = state["buffer"]
        while True:
            i = buf.find(bytes([HDR_SCALE]))
            if i < 0 or len(buf) - i < 2:
                state["buffer"] = b"" if i < 0 else buf[i:]
                break
            total = buf[i + 1] + 2
            if len(buf) - i < total:
                state["buffer"] = buf[i:]
                break
            frame, buf = buf[i:i + total], buf[i + total:]
            state["buffer"] = buf
            parsed = parse(frame)
            if parsed is None:
                log("    (frame failed length/checksum)")
                continue
            log(f"    {parsed}")
            if parsed[0] == "weight" and parsed[2] and state["weight"] is None:
                state["weight"] = parsed[1]
                asyncio.ensure_future(send(client, command(TYPE_WEIGHT, b"\x02")))
            elif parsed[0] == "impedance" and state["weight"] is not None and state["impedance"] is None:
                state["impedance"] = parsed[1]
                asyncio.ensure_future(send(client, command(TYPE_IMPEDANCE, b"\x00")))
                done.set()

    log(f"connecting to {device.address} ...")
    async with BleakClient(device) as client:
        log("connected; services:")
        for service in client.services:
            for char in service.characteristics:
                log(f"    {service.uuid}  {char.uuid}  {','.join(char.properties)}")
        service = client.services.get_service(SERVICE)
        if service is None or service.get_characteristic(NOTIFY) is None:
            log("this scale does not offer service 0xFFF0 / 0xFFF1: it is a different protocol.")
            log("recording every notifying characteristic for 20 s; step off and on again to see traffic.")
            for service in client.services:
                for char in service.characteristics:
                    if "notify" in char.properties or "indicate" in char.properties:
                        await client.start_notify(char, lambda c, d, u=char.uuid: log(f"rx[{u[4:8]}] {bytes(d).hex(' ')}"))
            await asyncio.sleep(20)
            return 2
        await client.start_notify(NOTIFY, lambda c, d: on_notify(client, c, d))
        for frame in (command(0x33, b"\x00"), command(0x44), command(0x17, unit_byte)):
            await send(client, frame)
        try:
            await asyncio.wait_for(done.wait(), 40)
        except asyncio.TimeoutError:
            log("no impedance frame within 40 s (weight alone: %s)" % state["weight"])
        log(f"RESULT weight={state['weight']} kg  impedance={state['impedance']} ohm")
    return 0


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--scan", action="store_true", help="list nearby BLE devices and exit")
    ap.add_argument("--selftest", action="store_true", help="check the frame code and exit")
    ap.add_argument("--address", help="connect to this device address instead of looking for a Vitafit name")
    ap.add_argument("--unit", choices=["kg", "lb", "st"], default="kg", help="scale display unit (default: kg)")
    ap.add_argument("--wait", type=int, default=90, help="seconds to wait for the scale to wake up (default 90)")
    args = ap.parse_args()
    if args.selftest:
        selftest()
        return 0
    if args.scan:
        asyncio.run(scan_only(15))
        return 0
    return asyncio.run(run(args.wait, args.address, args.unit)) or 0


if __name__ == "__main__":
    sys.exit(main())
