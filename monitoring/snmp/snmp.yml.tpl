# Rendered by scripts/monitoring-init.sh into monitoring/config/snmp.yml.
# Minimal IF-MIB module: enough for interface status/counters on IOS 15.x.
# snmp_exporter >= 0.23 splits authentication from modules (auth-split migration).
auths:
  lab_v2:
    community: __SNMP_COMMUNITY__
    version: 2
modules:
  if_mib:
    walk:
      - 1.3.6.1.2.1.1.1      # sysDescr
      - 1.3.6.1.2.1.1.3      # sysUpTime
      - 1.3.6.1.2.1.2.2.1.2  # ifDescr
      - 1.3.6.1.2.1.2.2.1.8  # ifOperStatus
      - 1.3.6.1.2.1.2.2.1.10 # ifInOctets
      - 1.3.6.1.2.1.2.2.1.16 # ifOutOctets
      - 1.3.6.1.2.1.2.2.1.18 # ifInErrors
      - 1.3.6.1.2.1.2.2.1.20 # ifOutErrors
    metrics:
      - name: sysDescr
        oid: 1.3.6.1.2.1.1.1
        type: DisplayString
        help: System description.
      - name: sysUpTime
        oid: 1.3.6.1.2.1.1.3
        type: gauge
        help: Time since the network management portion of the system was re-initialized (hundredths of a second).
      - name: ifDescr
        oid: 1.3.6.1.2.1.2.2.1.2
        type: DisplayString
        help: Interface description.
        indexes:
          - labelname: ifIndex
            type: gauge
      - name: ifOperStatus
        oid: 1.3.6.1.2.1.2.2.1.8
        type: gauge
        help: Current operational state of the interface (1=up, 2=down).
        indexes:
          - labelname: ifIndex
            type: gauge
      - name: ifInOctets
        oid: 1.3.6.1.2.1.2.2.1.10
        type: counter
        help: Total octets received on the interface.
        indexes:
          - labelname: ifIndex
            type: gauge
      - name: ifOutOctets
        oid: 1.3.6.1.2.1.2.2.1.16
        type: counter
        help: Total octets transmitted on the interface.
        indexes:
          - labelname: ifIndex
            type: gauge
      - name: ifInErrors
        oid: 1.3.6.1.2.1.2.2.1.18
        type: counter
        help: Inbound packets discarded due to errors.
        indexes:
          - labelname: ifIndex
            type: gauge
      - name: ifOutErrors
        oid: 1.3.6.1.2.1.2.2.1.20
        type: counter
        help: Outbound packets discarded due to errors.
        indexes:
          - labelname: ifIndex
            type: gauge
