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
