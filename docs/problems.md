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

---

## P12 — Wazuh agent 4.14.11 is rejected by a 4.13.0 manager

**Symptom** — `apt-get install wazuh-agent` from `packages.wazuh.com/4.x/apt`
installs **4.14.11**, but the manager is **4.13.0**. Enrolment fails; the
manager logs a version mismatch (an agent may not be newer than its manager).

**Cause** — the 4.x apt repository only carries the newest 4.14.x packages;
`apt` has no reason to pick an older release.

**Fix** — pin the agent to the manager's version and hold it:

```bash
sudo apt-get install -y --allow-downgrades wazuh-agent=4.13.0-1
sudo apt-mark hold wazuh-agent
```

`4.13.0-1` is still present in the pool
(`https://packages.wazuh.com/4.x/apt/pool/main/w/wazuh-agent/`). The Windows MSI
is pinned the same way in `scripts/windows/install-wazuh-agent.ps1`.

**Rule** — when the manager image is upgraded, unhold and reinstall the agent at
the same version.

---

## P13 — Manager crash-loops: "There was an error configuring the API user"

**Symptom** — `wazuh.manager` restarts every few seconds; `docker compose logs`
shows `There was an error configuring the API user`, then s6 exits.

**Cause** — `API_PASSWORD` came from `openssl rand -hex 16`, i.e. lowercase hex
only. Wazuh's API enforces a complexity policy (upper + lower + digit + symbol,
length ≥ 8). The manager refuses the password and aborts its init.

**Fix** — generate passwords that satisfy the policy, e.g.:

```bash
gen() { printf 'Aa1!%s' "$(openssl rand -hex 10)"; }
```

`scripts/wazuh-init.sh` then re-renders `internal_users.yml` / `wazuh.yml`.
Existing volumes must be removed once (`docker compose down -v`) because the
indexer's security config was initialised with the old hashes.

---

## P14 — `Unable to open file: 'etc/shared/windows/merged.mg' (Permission denied)`

**Symptom** — `wazuh-remoted` logs the error above every time it tries to push
the Windows group; agents in the `windows` group would never receive their
configuration.

**Cause** — `docker compose` bind-mounts
`wazuh/config/wazuh_cluster/agent-windows.conf` into
`/var/ossec/etc/shared/windows/`, a directory that does not exist in the image.
Docker creates the parent directory as `root`, but `wazuh-remoted` runs as
`wazuh` and cannot write `merged.mg` into it. The `default` group works because
the image already ships it with the right owner.

**Fix** — after every container recreation:

```bash
./scripts/wazuh-post-up.sh
```

which runs `chown wazuh:wazuh /var/ossec/etc/shared/{default,windows}` inside the
manager. Idempotent; safe to run any time.

The same group directory also lacked the rootcheck databases that ship only in
`default/`, producing `rootcheck: ERROR: No winmalware file` / `No winapps file`
on the Windows agent. `wazuh-post-up.sh` now copies `win_*_rcl.txt` into
`shared/windows/` as well; the errors stopped after the agent reconnected.

---

## P15 — Indexer/dashboard unreachable from `127.0.0.1`

**Symptom** — `curl https://127.0.0.1:9200` returns `000` while
`https://192.168.29.129:9200` works.

**Cause** — the ports were deliberately published on the VMnet8 address only
(`192.168.29.129:9200:9200`), to keep the stack off the physical LAN. Docker
then does not listen on loopback.

**Fix** — publish each port twice, lab address and loopback:

```yaml
- "192.168.29.129:9200:9200"
- "127.0.0.1:9200:9200"
```

Still no `0.0.0.0` binding. `check-lab.sh` queries the loopback address.

---

## P16 — Realtime FIM silently produced no alerts

**Symptom** — `/home/lali/labtest` was listed as
`Directory set for real time monitoring`, the initial scan ran, but creating and
modifying files produced no `550`/`554`/`100101` alert, even after 20 s.

**Diagnosis** — the directory's inode was **not** among the agent's inotify
watches (`/proc/<syscheckd>/fdinfo/*`); the watches belonged to other inodes. A
manual scan still would have caught the files at the next 300 s cycle, so the
miss was realtime-specific.

**Fix** — `sudo systemctl restart wazuh-agent`. On restart the watch for the
`labtest` inode was registered (verified in `fdinfo`), and a subsequent
append/create produced rule `100101` within seconds.

**Note** — the exact trigger is not proven; the most likely cause is that the
watched directory was created or replaced while the first scan was still
running, leaving the watch on a stale inode. If realtime FIM looks dead after a
fresh enrolment, restart the agent and re-check the watch before debugging
rules.

---

## P17 — Wazuh's published UDP/514 silently stole the routers' syslog

**Symptom** — after the first `docker compose up`, `ss -ulnp | grep :514` showed
two listeners: `docker-proxy` on `192.168.29.129:514` and `rsyslogd` on
`0.0.0.0:514`. Linux prefers the most specific address, so every router syslog
packet (R1/R2/R3 send to `192.168.29.129`) went to the Wazuh container instead
of `/var/log/lab/routers.log`.

**Why it was doubly wrong** — the manager's `<remote>` block only defines the
secure agent connection on 1514; nothing inside the container listens on
syslog/514. The published port forwarded packets into a closed socket and
starved the Phase 2 pipeline.

**Fix** — remove the `514:514/udp` publish from `docker-compose.yml`. rsyslog
keeps 514 exclusively. Router logs reach ELK through Filebeat in Phase 5, not
through Wazuh.

**Check** — `sudo ss -ulnp | grep :514` must show **only** `rsyslogd`.

---

## P18 — Windows agent kept an old manager address and a stale key

**Symptom** — after the MSI installed 4.13.0 on the FLARE-VM, the agent logged

```
ERROR: (1216): Unable to connect to '[192.168.0.166]:1514/tcp'
```

and never appeared in `agent_control -l`, even though the manager was reachable
on `192.168.29.129:1514`.

**Cause** — the VM already had a Wazuh agent installed from an earlier lab
network. `msiexec /i` upgrades in place and **preserves `ossec.conf`**, so both
the `<client><server><address>` and the
`<client><enrollment><manager_address>` still pointed at `192.168.0.166`.
`client.keys` also still held the old enrolment (`002 PFA <key>`), so the agent
presented an ID the manager did not know (`remoted: Invalid ID 002`).

**Fix** — on the victim, as Administrator:

```powershell
$f = "C:\Program Files (x86)\ossec-agent\ossec.conf"
(Get-Content $f -Raw) -replace '192\.168\.0\.166','192.168.29.129' | Set-Content $f -Encoding UTF8
Remove-Item "C:\Program Files (x86)\ossec-agent\client.keys" -Force
Restart-Service WazuhSvc
```

The agent re-enrolled automatically through `authd` (1515) and received a new
ID. A stale duplicate (`002 PFA`) was left behind and removed with
`manage_agents -r 002`.

**Lesson** — on a reused VM, check `ossec.conf` and `client.keys` before
blaming the network. A clean install (no previous agent) does not hit this.

---

## P19 — `<groups>` inside `<client>` is rejected (error 1230)

**Symptom** — after adding `<groups>windows</groups>` under `<client>`, the agent
refused to start:

```
ERROR: (1230): Invalid element in the configuration: 'groups'.
ERROR: (1202): Configuration error at 'ossec.conf'.
ERROR: (1215): No client configured. Exiting.
```

**Cause** — in Wazuh 4.x the agent's group list is an **`<enrollment>`** option,
not a `<client>` option.

**Fix** — either put it in the right block:

```xml
<client>
  <enrollment>
    <groups>windows</groups>
  </enrollment>
</client>
```

or leave `ossec.conf` alone and assign the group on the manager:

```bash
docker exec -it hids-nids-lab-wazuh.manager-1 \
  /var/ossec/bin/agent_groups -a -i 003 -g windows
```

The MSI property `WAZUH_AGENT_GROUP=windows` writes the correct block on a clean
install; it does nothing when an old `ossec.conf` is preserved (see P18).

---

## P20 — Suricata 8 rejects `itype:echo-request` (and `ps -C suricata` is empty)

**Symptom** — the first `suricata -T` failed while loading the lab rules:

```
E: detect: error parsing signature "alert icmp any any -> $HOME_NET any
   (msg:\"LAB NIDS ICMP echo sweep (10/10s)\"; itype:echo-request; ...)"
   from file /etc/suricata/rules/local.rules at line 20
E: suricata: Loading signatures failed.
... 1 rules failed
```

**Cause** — Suricata 8 requires a numeric ICMP type, not the Snort-style
`echo-request` keyword.

**Fix** — use `itype:8`. The next validation and all later startups show
`53607 rules successfully loaded, 0 rules failed, 0 rules skipped`.

**Unrelated quirk noticed while capturing memory evidence** — `ps -C suricata`
prints only the header because Suricata renames its main thread to
`Suricata-Main`. Query the pidfile instead:

```bash
ps -o pid,rss,etime,args -p "$(cat /run/suricata/suricata.pid)"
```

---

## P21 — Kibana encryption key: placeholder value and wrong env-var name

**Symptom** — Kibana logs:

```
[WARN][plugins.encryptedSavedObjects] Saved objects encryption key is not set.
[WARN][plugins.actions] APIs are disabled because the Encrypted Saved Objects
      plugin is missing encryption key.
[WARN][plugins.alerting] APIs are disabled because ... missing encryption key.
```

Two separate causes:

1. `.env` still held the literal `CHANGE_ME_32_chars_min` (22 characters).
2. Passing `KIBANA_ENCRYPTION_KEY=` as a container environment variable does
   nothing: Kibana maps environment variables to dotted config keys by upper
   casing them and replacing dots with underscores.

**Fix** — generate a real key (git-ignored) and map it to the correct names:

```bash
openssl rand -hex 16        # 32 chars → KIBANA_ENCRYPTION_KEY in .env
```

```yaml
environment:
  - XPACK_ENCRYPTEDSAVEDOBJECTS_ENCRYPTIONKEY=${KIBANA_ENCRYPTION_KEY}
  - XPACK_REPORTING_ENCRYPTIONKEY=${KIBANA_ENCRYPTION_KEY}
```

After recreating Kibana the warnings disappear. This matters for Phase 9:
without the encrypted-saved-objects key, alerting connectors cannot be created.

---

## P22 — Kibana will not authenticate with the `elastic` superuser

**Symptom** — setting `ELASTICSEARCH_USERNAME=elastic` for Kibana leads to a
refusal to start; Kibana requires the built-in `kibana_system` user.

**Fix** — `scripts/elk-init.sh` calls Elasticsearch's security API after the
cluster is healthy:

```bash
curl -u "elastic:$ELASTIC_PASSWORD" -X POST \
  http://127.0.0.1:9201/_security/user/kibana_system/_password \
  -H 'Content-Type: application/json' \
  -d "{\"password\":\"$ELASTIC_PASSWORD\"}"
```

The same git-ignored lab password is used for both accounts; no second secret
is created. Kibana then starts with `ELASTICSEARCH_USERNAME=kibana_system`.

---

## P23 — Kibana 8.19 data-view API requires a nested body and `timeFieldName`

**Symptom** — `POST /api/data_views/data_view` returned:

```
400 [request body.data_view.title]: expected value of type [string] but got [undefined]
400 [request body.data_view.timeField]: definition for this key is missing
```

**Cause** — the 8.19 API expects the object nested under `data_view`, and the
time-field key is `timeFieldName` (not `timeField`).

**Fix** — `scripts/elk-init.sh` now posts:

```json
{"data_view":{"title":"suricata-*","name":"suricata-logs","timeFieldName":"@timestamp"}}
```

It also skips views that already exist, so it is idempotent. Note that
`GET /api/data_views` (the list) omits `timeFieldName`; query
`GET /api/data_views/data_view/{id}` to confirm it (`@timestamp`).

---

## P24 — `.env` still contained the example passwords

**Symptom** — a secret scan of tracked files reported that the live values of
`ELASTIC_PASSWORD` and `GRAFANA_ADMIN_PASSWORD` were also present in
`.env.example`: both were still the literal `CHANGE_ME_...` placeholders from
the template.

**Risk** — the Elasticsearch/Kibana/Filebeat stack was using a publicly known
password. `.env` is git-ignored, but that alone does not help if the value is a
template default.

**Fix** — generated fresh 32-character values with `openssl rand -hex 16` into
the git-ignored `.env` (mode 600), then rotated the ES `elastic` user through
`_security/user/elastic/_password`, re-rendered `filebeat.yml`, re-created the
three ELK containers and re-synced `kibana_system` with `scripts/elk-init.sh`.
Verification: new password → HTTP 200, old password → HTTP 401.
`scripts/elk-init.sh` now refuses to run if either value still matches
`.env.example`, so this cannot recur silently. Grafana's rotated password is
ready for Phase 6.

---

## P25 — Prometheus 3 rejects `--retention.time`

**Symptom** — `prometheus` restart loop:
`Error parsing command line arguments: unknown long flag '--retention.time'`.

**Cause** — Prometheus 3.16.0 uses the older namespaced flag again.

**Fix** — use `--storage.tsdb.retention.time=7d` in
`docker-compose.monitoring.yml` (confirmed with `prometheus --help`).

---

## P26 — snmp_exporter 0.31 requires an `auths:` block

**Symptom** — restart loop:
`field auth not found in type config.plain`, with a link to the
"auth-split migration" doc.

**Cause** — since 0.23 the authentication settings are a top-level `auths:`
mapping, not a per-module `auth:` key.

**Fix** — `monitoring/snmp/snmp.yml.tpl` now has:

```yaml
auths:
  lab_v2:
    community: <rendered from .env>
    version: 2
modules:
  if_mib:
    walk: [...]
    metrics: [...]
```

and the Prometheus scrape job passes both `module: [if_mib]` and
`auth: [lab_v2]`.

---

## P27 — blackbox_exporter 0.29 rejects `tcp.connect_timeout`

**Symptom** — restart loop:
`field connect_timeout not found in type config.plain`.

**Cause** — the nested `tcp:` options were removed; the prober-level `timeout`
is sufficient.

**Fix** — `monitoring/blackbox/blackbox.yml` now contains only
`prober: tcp` and `timeout: 5s`.

---

## P28 — R1 loopback answers ICMP but not SSH/SNMP

**Observation** — from Kali, `ping -c2 1.1.1.1` succeeds, but
`snmpget -v2c -c $SNMP_COMMUNITY 1.1.1.1 1.3.6.1.2.1.1.1.0` times out and
`ios_cli.py --ssh` to `1.1.1.1` also times out. The same queries to R1's
`192.168.29.20`, and to R2/R3 loopbacks (`2.2.2.2`, `3.3.3.3`), work.

**Cause** — not confirmed. It may be an ACL/source-interface detail on R1;
no router configuration was changed to investigate.

**Mitigation** — Prometheus scrapes R1 at `192.168.29.20`, and all IOS CLI work
(including Phase 8 QoS) targets `192.168.29.20`. R2/R3 are managed via their
loopbacks. Do not claim the loopback is unusable in general — only that SSH
and SNMP to it did not answer in this lab.

---

## P29 — Phase 7 pcap contained the SNMP community

**Symptom** — the final secret scan of tracked files matched the live
`SNMP_COMMUNITY` value inside `docs/evidence/phase7-lab-scan.pcapng`. The
capture filter included R1 `192.168.29.20`, so periodic SNMPv2c polling was
recorded; SNMPv2c communities travel in cleartext.

**Fix** — removed the original pcap from all commits with
`git filter-branch --index-filter 'git rm --cached --ignore-unmatch …'`,
expired reflogs and pruned objects. Rebuilt the evidence file from the local
copy with `tshark -Y 'not snmp'` and committed that sanitised version. All
other tracked pcaps were checked and are clean. The raw text evidence notes
that its conversation counts predate sanitisation.

**Prevention** — the secret scan now includes `COMMUNITY` in the key names it
checks, and future captures must use a filter that excludes SNMP or be
sanitised before being added to the repository.

---

## P30 — No external SMTP/webhook destination in this lab

**Observation** — `SMTP_HOST`, `SMTP_USER`, `SMTP_PASSWORD`, `ALERT_TO` and
`WEBHOOK_URL` are empty in `.env`, so an email or webhook connector cannot be
configured without inventing a destination.

**Resolution** — Kibana alerting uses a `.server-log` connector instead. Rules
still produce real alert documents in `.internal.alerts-stack-*` and log lines
in the Kibana container. The report must say that notification is local, not
email/webhook delivery. If a real SMTP host is supplied later, add an `.email`
connector to `scripts/alerting-init.sh`.

---

## P31 — Stale `WIN_VICTIM_IP` in the local `.env`

**Symptom** — the first demo run aborted immediately: `refusal: victim
192.168.29.21 is not a lab IP`.

**Cause** — the git-ignored `.env` still held the old `192.168.29.21` value,
while `.env.example` and the runbook use `192.168.56.21`.

**Fix** — corrected `.env` to `WIN_VICTIM_IP=192.168.56.21` and re-ran the
demo successfully. The hard safety gate in `scripts/demo.sh` prevented any
traffic to the wrong address, which is why this is recorded as a caught error
rather than a silent mis-target.
