#!/usr/bin/env python3
"""ios_cli.py — telnet driver for Cisco IOS in the lab.

Usage:
  ios_cli.py <host> <cmd-file> --name R1 [--log FILE] [--timeout SEC] [--ssh]

Reads one command per line ('#' and blank lines ignored), answers the usual
interactive prompts (Destination filename, [confirm], [yes/no]), and logs the
whole transcript. Telnet uses $VTY_PASS; --ssh uses $SSH_USER / $SSH_PASS and
requires sshpass. Both must be exported (see .env.example); no defaults.
"""
import os
import sys
import time
import pexpect

HOST = sys.argv[1]
CMDFILE = sys.argv[2]
NAME = "R1"
LOG = None
TIMEOUT = 25
SSH = "--ssh" in sys.argv
for flag in ("--name", "--log", "--timeout"):
    if flag in sys.argv:
        val = sys.argv[sys.argv.index(flag) + 1]
        if flag == "--name":
            NAME = val
        elif flag == "--log":
            LOG = val
        else:
            TIMEOUT = int(val)

PASS = os.environ.get("VTY_PASS", "")
SSH_USER = os.environ.get("SSH_USER", "admin")
SSH_PASS = os.environ.get("SSH_PASS", "")
if SSH and not SSH_PASS:
    print("!! SSH_PASS is not set", file=sys.stderr)
    sys.exit(1)
if not SSH and not PASS:
    print("!! VTY_PASS is not set", file=sys.stderr)
    sys.exit(1)
PROMPT = rf"{NAME}(\([^)]*\))?[#>]\s*$"

cmds = [ln.rstrip("\r\n") for ln in open(CMDFILE)
        if ln.strip() and not ln.lstrip().startswith("#")]

logf = open(LOG, "w") if LOG else sys.stdout
if SSH:
    child = pexpect.spawn(
        f"sshpass -p {SSH_PASS} ssh -tt "
        "-o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null "
        "-o ConnectTimeout=10 -o KexAlgorithms=+diffie-hellman-group14-sha1 "
        "-o HostKeyAlgorithms=+ssh-rsa -c aes128-cbc "
        f"{SSH_USER}@{HOST}",
        timeout=TIMEOUT, encoding="utf-8", codec_errors="replace")
    child.logfile_read = logf
    i = child.expect([PROMPT, r"[Pp]assword:", pexpect.TIMEOUT, pexpect.EOF],
                     timeout=25)
    if i != 0:
        print(f"!! {HOST}: SSH login failed (state {i})", file=sys.stderr)
        sys.exit(2)
else:
    child = pexpect.spawn(f"telnet {HOST}", timeout=TIMEOUT, encoding="utf-8",
                          codec_errors="replace")
    child.logfile_read = logf

    i = child.expect([r"[Pp]assword:", r"[Uu]sername:", pexpect.TIMEOUT, pexpect.EOF])
    if i != 0:
        print(f"!! {HOST}: no password prompt (state {i})", file=sys.stderr)
        sys.exit(2)
    child.sendline(PASS)

    i = child.expect([PROMPT, r"[Pp]assword:", pexpect.TIMEOUT], timeout=15)
    if i != 0:
        print(f"!! {HOST}: login failed (state {i})", file=sys.stderr)
        sys.exit(3)
    if ">" in child.after:
        print(f"!! {HOST}: still user exec — privilege level 15 not applied", file=sys.stderr)
        sys.exit(4)

child.sendline("terminal length 0")
child.expect(PROMPT, timeout=10)

for c in cmds:
    child.sendline(c)
    while True:
        i = child.expect([PROMPT, r"Destination filename",
                          r"Address or name of remote host", r"Source filename",
                          r"\[confirm\]", r"\[yes/no\]", r"\(y/n\)",
                          pexpect.TIMEOUT],
                         timeout=TIMEOUT)
        if i == 0:
            break
        if i in (1, 2, 3):
            child.sendline("")
            continue
        if i in (4, 5, 6):
            child.sendline("y")
            continue
        logf.write(f"\n!! timeout after: {c}\n")
        print(f"!! {HOST}: timeout after '{c}'", file=sys.stderr)
        child.close()
        sys.exit(5)
    time.sleep(0.2)

child.sendline("exit")
child.close()
print(f"-- {HOST} ({NAME}): {len(cmds)} commands OK -> {LOG or 'stdout'}")
