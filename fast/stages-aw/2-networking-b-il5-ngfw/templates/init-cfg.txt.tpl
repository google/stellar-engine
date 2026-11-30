type=dhcp-client
op-command-modes=${op-command-modes}
dhcp-send-hostname=yes
dhcp-send-client-id=yes
dhcp-accept-server-hostname=yes
dhcp-accept-server-domain=yes%{ if panorama_server != "" }
panorama-server=${panorama_server}%{ if panorama_server_2 != "" }
panorama-server-2=${panorama_server_2}%{ endif }%{ if tplname != "" }
tplname=${tplname}%{ endif }%{ if dgname != "" }
dgname=${dgname}%{ endif }
vm-auth-key=${vm_auth_key}%{ endif }