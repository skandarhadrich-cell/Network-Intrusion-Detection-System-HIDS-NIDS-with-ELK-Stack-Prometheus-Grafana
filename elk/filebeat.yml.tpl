# Filebeat template — rendered by scripts/elk-init.sh into elk/config/filebeat.yml.
# Two JSON inputs; NO Logstash. Suricata EVE and Wazuh alerts go to separate
# daily indices, selected by event.dataset.
filebeat.inputs:
  - type: filestream
    id: suricata-eve
    enabled: true
    paths:
      - /var/log/suricata/eve.json
    parsers:
      - ndjson:
          target: ""
          add_error_key: true
    fields:
      event.dataset: suricata.eve
      observer.type: nids
    fields_under_root: true

  - type: filestream
    id: wazuh-alerts
    enabled: true
    paths:
      - /var/ossec/logs/alerts/alerts.json
    parsers:
      - ndjson:
          target: ""
          add_error_key: true
    fields:
      event.dataset: wazuh.alert
      observer.type: hids
    fields_under_root: true

# Dynamic mappings are adequate for a lab; avoid template/ILM setup calls.
setup.ilm.enabled: false
setup.template.enabled: false

output.elasticsearch:
  hosts: ["http://elasticsearch:9200"]
  username: "elastic"
  password: "__ELASTIC_PASSWORD__"
  indices:
    - index: "suricata-%{+yyyy.MM.dd}"
      when.equals:
        event.dataset: "suricata.eve"
    - index: "wazuh-elk-%{+yyyy.MM.dd}"
      when.equals:
        event.dataset: "wazuh.alert"
  default_index: "lab-%{+yyyy.MM.dd}"

logging.level: info
logging.to_files: false
logging.to_stderr: true
