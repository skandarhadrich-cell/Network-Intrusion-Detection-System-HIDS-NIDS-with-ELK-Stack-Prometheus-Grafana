# Problems and fixes

Append-only. One entry per issue: symptom → cause → fix → where it is documented.

---

## P1 — `tshark -w` fails with "Permission denied" when run under `sudo`

**Symptom**

```
$ sudo tshark -i eth0 -a duration:45 -q -w /tmp/opencode/phase1/nat-baseline.pcapng
Capturing on 'eth0'
tshark: The file to which the capture would be saved ("...") could not be opened: Permission denied
0 packets captured
```

**Cause** — `tshark` started as root opens the output file, then drops
privileges to the invoking user before writing; the created handle/directory
combination ends up not writable in this configuration. (AppArmor is loaded but
has no tshark/dumpcap profile.)

**Fix** — do not use `sudo` for tshark. `lali` is already in the `wireshark`
group and `dumpcap` carries the required file capabilities:

```bash
tshark -i eth0 -a duration:45 -q -w /tmp/base.pcapng     # works
```

If root is unavoidable, pre-create the file world-writable:

```bash
touch out.pcapng && chmod 666 out.pcapng && sudo tshark -i eth0 -w out.pcapng
```

---

## P2 — `PROJECT_BRIEF.md` not present on the VM

**Symptom** — `find / -iname "*brief*"` returns only gedit help pages.

**Cause** — the brief lives on the Windows host / conversation, not on Kali.

**Fix** — the agreed, corrected brief is now versioned at `docs/brief.md`.
Keep that copy authoritative; update it when the owner sends a revision.

---

## P3 — Brief §4 said "isolated host-only network" while §2 mandates VMnet8 NAT

**Symptom** — mutually exclusive claims in the same document.

**Cause** — brief updated from a host-only design to a NAT-based design; one
sentence was not updated.

**Fix** — owner chose policy-based containment wording; §4 now reads
"policy-contained lab segment on VMnet8". Full wording in `docs/brief.md`
(header) and `docs/ip-plan.md`.

---

## P4 — Only 23 GB free on `/` (88 % used) before Phase 3

**Symptom** — `df -h /` → 23 G available; Wazuh + ELK images and indices need
more than that.

**Cause** — `/opt/malware_pipeline_env` (36 G) and stale home data.

**Fix** — owner reclaimed space: now **72 G free (61 %)**. Additionally:
Docker log rotation (10 MB × 3) and `default-address-pools` pinned to
`10.201.0.0/16`; index growth to be capped with ILM in Phase 5.

---

## P5 — `docker` command not usable right after `usermod -aG docker`

**Symptom** — `permission denied while trying to connect to the Docker daemon
socket` in the same shell.

**Cause** — group membership only applies to new login sessions.

**Fix** — `sudo docker …` for the current session, or `newgrp docker` / re-login.

---

## P6 — `crypto key generate rsa` looks unsupported ("Unrecognized command")

**Symptom** — at the privileged prompt, `crypto key ?` lists only `lock` and
`unlock`; `crypto key generate rsa modulus 2048` returns
`% Invalid input detected at '^' marker`.

**Cause** — the command is a **global-configuration** command, not an exec
command. At `R1#` IOS only offers the exec-side `crypto key lock/unlock`
subcommands. It also needs a domain name, otherwise it answers
`% Please define a domain-name first.`

**Fix**

```
conf t
ip domain name lab.local
crypto key generate rsa modulus 2048
end
```

Verified on all three routers: 2048-bit key generated, `show ip ssh` reports
`SSH Enabled - version 2.0`.

---

## P7 — Telnet automation fails with EOF / "no password prompt (state 3)"

**Symptom** — pexpect connects, but the session closes before the banner; the
same host answers fine when tested manually a minute later. Seen when several
aborted sessions ran in a loop.

**Cause** — IOS has a fixed number of vty lines (`line vty 0 4` = 5). Aborted
pexpect runs leave TCP sessions in the router's vty table until they time out,
so new connections are accepted then immediately closed.

**Fix** — run sessions sequentially with a short pause, always send `exit`
before `close()`, and re-run the failed host alone. Long-term fix is
`exec-timeout 10 0` (applied) plus `transport input ssh` (applied).

---

## P8 — R2/R3 stuck at `stratum 16` while R1 syncs

**Symptom** — `show ntp status` on R1: synchronized to `192.168.29.129`.
R2/R3: `Clock is unsynchronized, stratum 16, no reference clock`.

**Cause** — R2/R3 reach Kali through the transit subnet, so their NTP packets
arrive with source `10.0.0.x`. Chrony had only `allow 192.168.29.0/24` and
silently dropped them.

**Fix** — add `allow 10.0.0.0/24` to `/etc/chrony/chrony.conf`, restart chrony.
`chronyc clients` then shows `10.0.0.2` and `10.0.0.9`; all three routers report
`synchronized, stratum 4`.

---

## P9 — `ssh admin@router < commands` closes before executing

**Symptom** — piping a command file into `ssh -tt` runs the first line only;
the session ends with `Connection closed by remote host`.

**Cause** — IOS closes the vty when stdin hits EOF, before the buffered input
is processed. There is no non-interactive "exec channel" like a Linux shell.

**Fix** — use the pexpect driver (`scripts/ios_cli.py --ssh`), which keeps the
pty open and waits for each prompt. `ssh … "single command"` is fine for
read-only checks.

---

## P10 — Cloud2 link shows up/up but no frame ever crosses it

**Symptom**

```
R1#show interfaces FastEthernet2/0 | include packets
     0 packets input, 0 bytes
    90 packets output, 9900 bytes, 0 underruns
R1#ping 192.168.56.1 repeat 5
Success rate is 0 percent (0/5)
```

On the Windows host, `arp -a` shows `192.168.56.2  Unreachable`. A `tshark`
capture on the correct adapter (`Ethernet 2`, the VirtualBox Host-Only NIC)
shows host↔FLARE-VM ICMP and ARP, but never a frame from R1's MAC
(`ca:01:2a:94:00:1c`).

**Cause** — GNS3 cloud port order. `Cloud2` had two ports:

| port | interface |
|---|---|
| 0 | `Ethernet` — the **disconnected** Realtek PCIe NIC |
| 1 | `Ethernet 2` — VirtualBox Host-Only (`192.168.56.1`) |

The `Fa2/0` link was attached to **port 0**, so uBridge/Npcap injected every
frame into an adapter with no cable. Dynamips still reports the NIO as up, which
is why the interface reads `up/up` with output climbing and zero input.

Cloud1 only worked by luck: its link uses port 2 = `VMware Network Adapter
VMnet8`.

**Diagnosis** — read the project file instead of guessing:

```powershell
$p = "$env:USERPROFILE\GNS3\projects\<project>\<project>.gns3"
$j = Get-Content $p -Raw | ConvertFrom-Json
$j.topology.nodes | Where-Object { $_.node_type -eq 'cloud' } |
  ForEach-Object { $_.name; $_.properties.ports_mapping | Format-Table }
$j.topology.links | ForEach-Object {
  $_.link_id + " => " + (($_.nodes | ForEach-Object { "$($_.node_id) port=$($_.port_number)" }) -join " <-> ")
}
```

Cross-check with the per-cloud logs, which name the adapter uBridge actually
opened:

```
...\project-files\builtin\<cloud-node-id>\ubridge.log
```

**Fix** — make the link land on the Host-Only adapter: either remove `Ethernet`
from Cloud2's interface list so `Ethernet 2` becomes port 0, or move the link to
port 1. Restart the cloud node so uBridge reopens the device.

**Verified after fix** — R1 → `.21` 4/5, Kali → `.21` 4/4, `Fa2/0` input
7 → 13 packets.

---

## P11 — Kali's lab routes disappear after reboot or NetworkManager reload

**Symptom** — `ping 10.0.0.2` / `2.2.2.2` / `3.3.3.3` / `192.168.56.21` fail
with "no route to host"; R2 and R3 look dead even though OSPF is `FULL`. The
`10.0.0.0/24` route vanished once mid-session and caused a false "routers down"
conclusion.

**Cause** — the routes were added by hand with `sudo ip route add …`. They live
only in the kernel table; any `nmcli` reactivation or reboot clears them.

**Fix** — NetworkManager dispatcher, versioned at
`scripts/networkmanager/90-lab-routes`:

```bash
sudo install -o root -g root -m 0755 \
  scripts/networkmanager/90-lab-routes /etc/NetworkManager/dispatcher.d/90-lab-routes
```

It runs on `eth0` `up` / `dhcp4-change`, checks that a `192.168.29.x` address is
present, then `ip route replace`s all four lab prefixes. The default route is
never touched. Verify with:

```bash
ip route show | grep -E '10\.0\.0\.0/24|192\.168\.56\.0/24|2\.2\.2\.2|3\.3\.3\.3'
journalctl -t lab-routes --no-pager | tail -3
```

`scripts/check-lab.sh` now warns if any route or the dispatcher itself is
missing.
