type=dhcp-client
op-command-modes=${op-command-modes}
dhcp-send-hostname=yes
dhcp-send-client-id=yes
dhcp-accept-server-hostname=yes
dhcp-accept-server-domain=yes%{ if auth_code != "" }
auth-code=${auth_code}%{ endif }