#!/usr/bin/env python3
"""End-to-end integration test for the R36S pad agent without physical input.

Creates a virtual evdev gamepad via /dev/uinput (named r36s_Gamepad_sim),
runs r36s-pad-recv (print mode) and r36s-pad-agent against it on loopback,
emits a scripted sequence of key/axis events (A, L2, R2, sticks, release,
Start+Fn exit combo) and prints both logs.

Linux only, root (needs /dev/uinput). Standard library only.
"""
import fcntl
import os
import shutil
import struct
import subprocess
import sys
import tempfile
import time

UI_DEV_CREATE = 0x5501
UI_DEV_DESTROY = 0x5502
UI_DEV_SETUP = 0x405C5503
UI_ABS_SETUP = 0x401C5504
UI_SET_EVBIT = 0x40045564
UI_SET_KEYBIT = 0x40045565
UI_SET_ABSBIT = 0x40045567

EV_SYN, EV_KEY, EV_ABS = 0, 1, 3
# Linux input-event-codes.h: ABS_RX=3 and ABS_RY=4 (ABS_Z=2 is unused here).
ABS_X, ABS_Y, ABS_RX, ABS_RY = 0, 1, 3, 4
# R36S evdev codes (verified on hardware)
KEYS = [304, 305, 307, 308, 310, 311, 312, 313, 314, 315, 316, 317, 318,
        544, 545, 546, 547]
KEY_A, KEY_START, KEY_FN = 305, 315, 316
KEY_L2, KEY_R2 = 312, 313
DEVNAME = b"r36s_Gamepad_sim"


def emit(fd, ev_type, code, value):
    os.write(fd, struct.pack("<qqHHi", 0, 0, ev_type, code, value))


def syn(fd):
    emit(fd, EV_SYN, 0, 0)


def find_event(name: bytes):
    for entry in sorted(os.listdir("/sys/class/input")):
        if not entry.startswith("event"):
            continue
        p = f"/sys/class/input/{entry}/device/name"
        try:
            with open(p, "rb") as fh:
                if fh.read().strip() == name:
                    return "/dev/input/" + entry
        except OSError:
            pass
    return None


def main():
    agent = os.environ.get("R36S_AGENT", "/storage/.local/bin/r36s-pad-agent")
    recv = os.environ.get("R36S_RECV", "/storage/.local/bin/r36s-pad-recv")
    port = os.environ.get("R36S_TEST_PORT", "47998")

    fd = os.open("/dev/uinput", os.O_WRONLY | os.O_NONBLOCK)
    fcntl.ioctl(fd, UI_SET_EVBIT, EV_KEY)
    for k in KEYS:
        fcntl.ioctl(fd, UI_SET_KEYBIT, k)
    fcntl.ioctl(fd, UI_SET_EVBIT, EV_ABS)
    for axis in (ABS_X, ABS_Y, ABS_RX, ABS_RY):
        fcntl.ioctl(fd, UI_SET_ABSBIT, axis)
        # uinput_abs_setup { u16 code; pad; input_absinfo { value,min,max,fuzz,flat,res } }
        absinfo = struct.pack("<HHiiiiii", axis, 0, 0, -1800, 1800, 32, 32, 0)
        fcntl.ioctl(fd, UI_ABS_SETUP, absinfo)
    # uinput_setup { input_id {bustype,vendor,product,version}; name[80]; ff_effects_max }
    setup = struct.pack("<HHHH80sI", 0x0003, 0x0001, 0x1188, 0x0188, DEVNAME, 0)
    fcntl.ioctl(fd, UI_DEV_SETUP, setup)
    fcntl.ioctl(fd, UI_DEV_CREATE)
    try:
        path = None
        for _ in range(30):
            time.sleep(0.1)
            path = find_event(DEVNAME)
            if path:
                break
        if not path:
            print("FAIL: uinput device did not appear in /sys/class/input", file=sys.stderr)
            return 2
        print(f"sim device: {path}")

        tmp = tempfile.mkdtemp(prefix="r36s-sim-")
        recv_log = os.path.join(tmp, "recv.log")
        agent_log = os.path.join(tmp, "agent.log")
        rfh = open(recv_log, "wb")
        afh = open(agent_log, "wb")
        rp = subprocess.Popen([recv, "--print", "--bind", "127.0.0.1", "--port", port, "--duration", "11"],
                              stdout=rfh, stderr=subprocess.STDOUT)
        time.sleep(0.4)
        ap = subprocess.Popen([agent, "--host", "127.0.0.1", "--port", port, "--rate", "125", "--device", path],
                              stdout=afh, stderr=subprocess.STDOUT)
        time.sleep(0.5)

        def step(label, fn):
            print(f"-- {label}")
            fn()
            time.sleep(0.35)

        step("press A", lambda: (emit(fd, EV_KEY, KEY_A, 1), syn(fd)))
        step("press L2+R2, move sticks", lambda: (
            emit(fd, EV_KEY, KEY_L2, 1), emit(fd, EV_KEY, KEY_R2, 1),
            emit(fd, EV_ABS, ABS_X, 1800), emit(fd, EV_ABS, ABS_Y, 1800),
            emit(fd, EV_ABS, ABS_RX, -1800), emit(fd, EV_ABS, ABS_RY, -900),
            syn(fd)))
        step("release all", lambda: (
            emit(fd, EV_KEY, KEY_A, 0), emit(fd, EV_KEY, KEY_L2, 0), emit(fd, EV_KEY, KEY_R2, 0),
            emit(fd, EV_ABS, ABS_X, 0), emit(fd, EV_ABS, ABS_Y, 0),
            emit(fd, EV_ABS, ABS_RX, 0), emit(fd, EV_ABS, ABS_RY, 0),
            syn(fd)))
        step("press Fn alone (Guide)", lambda: (emit(fd, EV_KEY, KEY_FN, 1), syn(fd)))
        step("release Fn", lambda: (emit(fd, EV_KEY, KEY_FN, 0), syn(fd)))
        step("press Start", lambda: (emit(fd, EV_KEY, KEY_START, 1), syn(fd)))
        step("press Fn (exit combo)", lambda: (emit(fd, EV_KEY, KEY_FN, 1), syn(fd)))

        try:
            ap.wait(timeout=4)
            print(f"agent exited rc={ap.returncode} (expected 0 from Fn+Start combo)")
        except subprocess.TimeoutExpired:
            print("FAIL: agent did not exit on Fn+Start")
            ap.kill()
        try:
            rp.wait(timeout=13)
        except subprocess.TimeoutExpired:
            rp.kill()
        rfh.close()
        afh.close()
        print("=== receiver log ===")
        print(open(recv_log).read())
        print("=== agent log ===")
        print(open(agent_log).read())
        shutil.rmtree(tmp, ignore_errors=True)
        return 0 if ap.returncode == 0 else 1
    finally:
        try:
            fcntl.ioctl(fd, UI_DEV_DESTROY)
        except OSError:
            pass
        os.close(fd)


if __name__ == "__main__":
    sys.exit(main())
