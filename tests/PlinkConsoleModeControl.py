"""Unscoped console-mode control for native Plink; read-only instrumentation."""
import base64
import ctypes
from ctypes import wintypes
import hashlib
import importlib.metadata
import json
import os
from pathlib import Path
import secrets
import socket
import subprocess
import sys
import threading
import winreg

import paramiko


def assert_default_settings_safe():
    # No named production session, no registry writes, no password values read.
    root = r"Software\SimonTatham\PuTTY\Sessions"
    unsafe = []
    for view in (winreg.KEY_WOW64_64KEY, winreg.KEY_WOW64_32KEY):
        access = winreg.KEY_READ | view
        try:
            with winreg.OpenKey(winreg.HKEY_CURRENT_USER, root + r"\127.0.0.1", 0, access):
                unsafe.append("LoopbackNamedSession")
        except FileNotFoundError:
            pass
        try:
            key = winreg.OpenKey(winreg.HKEY_CURRENT_USER, root + r"\Default%20Settings", 0, access)
        except FileNotFoundError:
            continue
        with key:
            for name in ("ProxyMethod", "ProxyType", "LogType", "SshNoShell", "SshNoAuth",
                         "AgentFwd", "X11Forward", "ProxyLocalhost"):
                try:
                    value, kind = winreg.QueryValueEx(key, name)
                except FileNotFoundError:
                    continue
                if kind != winreg.REG_DWORD or value != 0:
                    unsafe.append(name)
            for name in ("HostName", "PublicKeyFile", "DetachedCertificate", "AuthPlugin",
                         "PreConnectCommand", "PortForwardings", "SSHManualHostKeys",
                         "RemoteCommand", "LogHost", "GSSCustom"):
                try:
                    value, kind = winreg.QueryValueEx(key, name)
                except FileNotFoundError:
                    continue
                if kind != winreg.REG_SZ or value != "":
                    unsafe.append(name)
    return sorted(set(unsafe))


class AuthOnlyServer(paramiko.ServerInterface):
    def __init__(self, username, password):
        self.username = username
        self.password = password
        self.attempts = 0
        self.accepted = 0
        self.rejected = 0
        self.channels_denied = 0

    def get_allowed_auths(self, username):
        return "password"

    def check_auth_password(self, username, password):
        self.attempts += 1
        if secrets.compare_digest(username.encode(), self.username.encode()) and secrets.compare_digest(
            password.encode(), self.password.encode()
        ):
            self.accepted += 1
            return paramiko.AUTH_SUCCESSFUL
        self.rejected += 1
        return paramiko.AUTH_FAILED

    def check_channel_request(self, kind, chanid):
        self.channels_denied += 1
        return paramiko.OPEN_FAILED_ADMINISTRATIVELY_PROHIBITED


def fingerprint(key):
    return "SHA256:" + base64.b64encode(hashlib.sha256(key.asbytes()).digest()).decode().rstrip("=")


def read_console_mode():
    kernel = ctypes.WinDLL("kernel32", use_last_error=True)
    kernel.GetStdHandle.argtypes = [wintypes.DWORD]
    kernel.GetStdHandle.restype = wintypes.HANDLE
    kernel.GetConsoleMode.argtypes = [wintypes.HANDLE, ctypes.POINTER(wintypes.DWORD)]
    kernel.GetConsoleMode.restype = wintypes.BOOL
    handle = kernel.GetStdHandle(wintypes.DWORD(-10).value)
    if handle is None or handle == ctypes.c_void_p(-1).value:
        raise ctypes.WinError(ctypes.get_last_error())
    mode = wintypes.DWORD()
    if not kernel.GetConsoleMode(handle, ctypes.byref(mode)):
        raise ctypes.WinError(ctypes.get_last_error())
    return f"0x{mode.value:08X}"


def main():
    report = Path(sys.argv[2])
    unsafe = assert_default_settings_safe()
    if unsafe:
        report.write_text(json.dumps({"DefaultSettingsGuard": False, "BlockedFields": unsafe, "Pass": False}), encoding="utf-8")
        return 1
    if not all(stream.isatty() for stream in (sys.stdin, sys.stdout, sys.stderr)):
        raise RuntimeError("Inherited console required")
    plink = Path(sys.argv[1]).resolve(strict=True)
    workdir = Path.cwd()
    host_key = paramiko.RSAKey.generate(2048)
    pin = fingerprint(host_key)
    username = "marchsignal-fixture"
    # Deliberately public synthetic test data; never a real password.
    server = AuthOnlyServer(username, "marchsignal-test")
    errors = []
    peer_loopback = []
    done = threading.Event()
    with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as listener:
        listener.bind(("127.0.0.1", 0))
        listener.listen(1)
        listener.settimeout(15)
        address = listener.getsockname()

        def serve():
            try:
                conn, peer = listener.accept()
                with conn:
                    peer_loopback.append(peer[0] == "127.0.0.1")
                    if not peer_loopback[-1]:
                        raise RuntimeError("Non-loopback peer")
                    transport = paramiko.Transport(conn)
                    try:
                        transport.add_server_key(host_key)
                        transport.start_server(server=server)
                        done.wait(165)
                    finally:
                        transport.close()
            except Exception as exc:
                errors.append(type(exc).__name__)

        worker = threading.Thread(target=serve, name="explicit-plink-fixture", daemon=True)
        worker.start()
        env = os.environ.copy()
        for name in list(env):
            if name.upper() in {"PLINK_PROTOCOL", "PUTTYHOME", "SSH_AUTH_SOCK", "SSH_ASKPASS", "SSH_ASKPASS_REQUIRE"}:
                env.pop(name, None)
        try:
            # Native inherited stdin/out/err; no password arguments, files, or input interception.
            print("S10-U: Wait for the native password prompt, switch to Notepad, then return manually with Alt+Tab. No INTERACTION notification is expected. Type marchsignal-test and Enter.", flush=True)
            print("If asked to press Return after successful authentication, do so while focused. Never accept a host-key warning or type real credentials.", flush=True)
            mode_before_plink = read_console_mode()
            result = subprocess.run(
                [str(plink), "-ssh", "-4", "-noagent", "-noshare",
                 "-a", "-x", "-T", "-no-trivial-auth", "-hostkey", pin,
                 "-P", str(address[1]), "-l", username, "127.0.0.1"],
                cwd=workdir, env=env, timeout=150, check=False,
            )
            mode_after_plink = read_console_mode()
        finally:
            done.set()
            worker.join(10)
    passed = (address[0] == "127.0.0.1" and peer_loopback == [True]
              and result.returncode == 1 and server.attempts == 1
              and server.accepted == 1 and server.rejected == 0
              and server.channels_denied == 1 and not worker.is_alive() and not errors)
    evidence = {
        "Case": "S10-U", "DefaultSettingsGuard": True,
        "ModeBeforePlink": mode_before_plink, "ModeAfterPlink": mode_after_plink,
        "PlinkBoundaryModeRestored": mode_before_plink == mode_after_plink,
        "ParamikoVersion": importlib.metadata.version("paramiko"),
        "HostKeyFingerprint": pin, "LoopbackBound": address[0] == "127.0.0.1",
        "LoopbackPeer": peer_loopback == [True], "InheritedConsole": True,
        "NativeExitCode": result.returncode, "ServerAttempts": server.attempts,
        "ServerAccepted": server.accepted, "ServerRejected": server.rejected,
        "ServerChannelsDenied": server.channels_denied,
        "WorkerStopped": not worker.is_alive(), "ServerErrors": errors,
        "Pass": bool(passed),
    }
    report.write_text(json.dumps(evidence), encoding="utf-8")
    return 0 if passed else 1


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except Exception as exc:
        Path(sys.argv[2]).write_text(json.dumps({"Pass": False, "ErrorType": type(exc).__name__}), encoding="utf-8")
        raise SystemExit(1)
