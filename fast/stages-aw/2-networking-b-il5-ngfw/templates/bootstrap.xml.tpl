<?xml version="1.0"?>
<config detail-version="11.2.0" urldb="paloaltonetworks" version="11.2.0">
  <mgt-config>
    <users>
      <entry name="admin">
        <phash>${ password_hash }</phash>
        <permissions>
          <role-based>
            <superuser>yes</superuser>
          </role-based>
        </permissions>
        <public-key>${ ssh_pubkey }</public-key>
      </entry>
      <entry name="__openconfig">
        <phash>*</phash>
        <permissions>
          <role-based>
            <deviceadmin>
              <member>localhost.localdomain</member>
            </deviceadmin>
          </role-based>
        </permissions>
      </entry>
    </users>
    <password-complexity>
      <enabled>yes</enabled>
      <minimum-length>${ min_password_length }</minimum-length>
    </password-complexity>
  </mgt-config>
  <shared>
    <application/>
    <application-group/>
    <service/>
    <service-group/>
    <botnet>
      <configuration>
        <http>
          <dynamic-dns>
            <enabled>yes</enabled>
            <threshold>5</threshold>
          </dynamic-dns>
          <malware-sites>
            <enabled>yes</enabled>
            <threshold>5</threshold>
          </malware-sites>
          <recent-domains>
            <enabled>yes</enabled>
            <threshold>5</threshold>
          </recent-domains>
          <ip-domains>
            <enabled>yes</enabled>
            <threshold>10</threshold>
          </ip-domains>
          <executables-from-unknown-sites>
            <enabled>yes</enabled>
            <threshold>5</threshold>
          </executables-from-unknown-sites>
        </http>
        <other-applications>
          <irc>yes</irc>
        </other-applications>
        <unknown-applications>
          <unknown-tcp>
            <destinations-per-hour>10</destinations-per-hour>
            <sessions-per-hour>10</sessions-per-hour>
            <session-length>
              <maximum-bytes>100</maximum-bytes>
              <minimum-bytes>50</minimum-bytes>
            </session-length>
          </unknown-tcp>
          <unknown-udp>
            <destinations-per-hour>10</destinations-per-hour>
            <sessions-per-hour>10</sessions-per-hour>
            <session-length>
              <maximum-bytes>100</maximum-bytes>
              <minimum-bytes>50</minimum-bytes>
            </session-length>
          </unknown-udp>
        </unknown-applications>
      </configuration>
      <report>
        <topn>100</topn>
        <scheduled>yes</scheduled>
      </report>
    </botnet>%{ if syslog_ca_cert != "" }
    <certificate>
      <entry name="syslog-collector-ca">
        <ca>yes</ca>
        <public-key>${ syslog_ca_cert }
</public-key>
        <algorithm>${ syslog_ca_cert_algorithm }</algorithm>
      </entry>
    </certificate>
    <ssl-decrypt>
      <trusted-root-CA>
        <member>syslog-collector-ca</member>
      </trusted-root-CA>
    </ssl-decrypt>
    <certificate-profile>
      <entry name="syslog-collector-ca-profile">
        <CA>
          <entry name="syslog-collector-ca"/>
        </CA>
      </entry>
    </certificate-profile>%{ endif }%{ if syslog_enabled }
    <log-settings>
      <syslog>
        <entry name="${ syslog_profile_name }">
          <server>
            <entry name="${ syslog_profile_name }">
              <transport>${ syslog_transport }</transport>
              <port>${ syslog_port }</port>
              <format>${ syslog_format }</format>
              <server>${ syslog_server }</server>
              <facility>${ syslog_facility }</facility>
            </entry>
          </server>
        </entry>
      </syslog>
      <system>
        <match-list>
          <entry name="Forward-System-To-Syslog">
            <send-syslog>
              <member>${ syslog_profile_name }</member>
            </send-syslog>
            <filter>All Logs</filter>
          </entry>
        </match-list>
      </system>
      <config>
        <match-list>
          <entry name="Forward-Config-To-Syslog">
            <send-syslog>
              <member>${ syslog_profile_name }</member>
            </send-syslog>
            <filter>All Logs</filter>
          </entry>
        </match-list>
      </config>
    </log-settings>%{ endif }
  </shared>
  <devices>
    <entry name="localhost.localdomain">
      <network>
        <interface>
          <ethernet>
            <entry name="ethernet1/1">
              <layer3>
                <ndp-proxy>
                  <enabled>no</enabled>
                </ndp-proxy>
                <sdwan-link-settings>
                  <upstream-nat>
                    <enable>no</enable>
                    <static-ip/>
                  </upstream-nat>
                  <enable>no</enable>
                  <ipv6-enable>no</ipv6-enable>
                </sdwan-link-settings>
                <lldp>
                  <enable>no</enable>
                </lldp>
                <dhcp-client/>
                <interface-management-profile>ssh-healthcheck</interface-management-profile>
              </layer3>
            </entry>
            <entry name="ethernet1/2">
              <layer3>
                <ndp-proxy>
                  <enabled>no</enabled>
                </ndp-proxy>
                <sdwan-link-settings>
                  <upstream-nat>
                    <enable>no</enable>
                    <static-ip/>
                  </upstream-nat>
                  <enable>no</enable>
                  <ipv6-enable>no</ipv6-enable>
                </sdwan-link-settings>
                <lldp>
                  <enable>no</enable>
                </lldp>
                <dhcp-client>
                  <create-default-route>no</create-default-route>
                </dhcp-client>
                <interface-management-profile>ssh-https-ping</interface-management-profile>
              </layer3>
            </entry>
          </ethernet>%{ if ilb_health_check != null }
          <loopback>
            <units>
              <entry name="loopback.1">
                <adjust-tcp-mss>
                  <enable>no</enable>
                </adjust-tcp-mss>
                <ip>
                  <entry name="${ ilb_health_check.trusted_vip }/32"/>
                </ip>%{ if length(healthcheck_cidrs) > 0 }
                <interface-management-profile>lb-health-check</interface-management-profile>%{ endif }
              </entry>
              <entry name="loopback.2">
                <adjust-tcp-mss>
                  <enable>no</enable>
                </adjust-tcp-mss>
                <ip>
                  <entry name="${ ilb_health_check.untrusted_vip }/32"/>
                </ip>%{ if length(healthcheck_cidrs) > 0 }
                <interface-management-profile>lb-health-check</interface-management-profile>%{ endif }
              </entry>
            </units>
          </loopback>%{ endif }
        </interface>
        <profiles>
          <monitor-profile>
            <entry name="default">
              <interval>3</interval>
              <threshold>5</threshold>
              <action>wait-recover</action>
            </entry>
          </monitor-profile>
          <interface-management-profile>
            <entry name="ssh-https-ping">
              <http>no</http>
              <https>yes</https>
              <ssh>yes</ssh>
              <ping>yes</ping>
            </entry>
            <entry name="ssh-healthcheck">
              <permitted-ip>
                %{ for cidr in healthcheck_cidrs ~}
                <entry name="${cidr}"/>
                %{ endfor ~}
                %{ for cidr in iap_cidrs ~}
                <entry name="${cidr}"/>
                %{ endfor ~}
              </permitted-ip>
              <ssh>yes</ssh>%{ if enable_https_healthcheck }
              <https>yes</https>%{ endif }
            </entry>%{ if ilb_health_check != null && length(healthcheck_cidrs) > 0 }
            <entry name="lb-health-check">
              <permitted-ip>
                %{ for cidr in healthcheck_cidrs ~}
                <entry name="${cidr}"/>
                %{ endfor ~}
              </permitted-ip>%{ if ilb_health_check.ssh }
              <ssh>yes</ssh>%{ endif }%{ if ilb_health_check.https }
              <https>yes</https>%{ endif }
            </entry>%{ endif }
          </interface-management-profile>
        </profiles>
        <ike>
          <crypto-profiles>
            <ike-crypto-profiles>
              <entry name="default">
                <encryption>
                  <member>aes-256-cbc</member>
                </encryption>
                <hash>
                  <member>sha384</member>
                </hash>
                <dh-group>
                  <member>group20</member>
                </dh-group>
                <lifetime>
                  <hours>8</hours>
                </lifetime>
              </entry>
              <entry name="Suite-B-GCM-128">
                <encryption>
                  <member>aes-128-cbc</member>
                </encryption>
                <hash>
                  <member>sha256</member>
                </hash>
                <dh-group>
                  <member>group19</member>
                </dh-group>
                <lifetime>
                  <hours>8</hours>
                </lifetime>
              </entry>
              <entry name="Suite-B-GCM-256">
                <encryption>
                  <member>aes-256-cbc</member>
                </encryption>
                <hash>
                  <member>sha384</member>
                </hash>
                <dh-group>
                  <member>group20</member>
                </dh-group>
                <lifetime>
                  <hours>8</hours>
                </lifetime>
              </entry>
            </ike-crypto-profiles>
            <ipsec-crypto-profiles>
              <entry name="default">
                <esp>
                  <encryption>
                    <member>aes-256-gcm</member>
                  </encryption>
                  <authentication>
                    <member>none</member>
                  </authentication>
                </esp>
                <dh-group>group20</dh-group>
                <lifetime>
                  <hours>1</hours>
                </lifetime>
              </entry>
              <entry name="Suite-B-GCM-128">
                <esp>
                  <encryption>
                    <member>aes-128-gcm</member>
                  </encryption>
                  <authentication>
                    <member>none</member>
                  </authentication>
                </esp>
                <dh-group>group19</dh-group>
                <lifetime>
                  <hours>1</hours>
                </lifetime>
              </entry>
              <entry name="Suite-B-GCM-256">
                <esp>
                  <encryption>
                    <member>aes-256-gcm</member>
                  </encryption>
                  <authentication>
                    <member>none</member>
                  </authentication>
                </esp>
                <dh-group>group20</dh-group>
                <lifetime>
                  <hours>1</hours>
                </lifetime>
              </entry>
            </ipsec-crypto-profiles>
            <global-protect-app-crypto-profiles/>
          </crypto-profiles>
        </ike>
        <qos>
          <profile>
            <entry name="default">
              <class-bandwidth-type>
                <mbps>
                  <class>
                    <entry name="class1">
                      <priority>real-time</priority>
                    </entry>
                    <entry name="class2">
                      <priority>high</priority>
                    </entry>
                    <entry name="class3">
                      <priority>high</priority>
                    </entry>
                    <entry name="class4">
                      <priority>medium</priority>
                    </entry>
                    <entry name="class5">
                      <priority>medium</priority>
                    </entry>
                    <entry name="class6">
                      <priority>low</priority>
                    </entry>
                    <entry name="class7">
                      <priority>low</priority>
                    </entry>
                    <entry name="class8">
                      <priority>low</priority>
                    </entry>
                  </class>
                </mbps>
              </class-bandwidth-type>
            </entry>
          </profile>
        </qos>
        <virtual-router>
          <entry name="default">
            <protocol>
              <bgp>
                <enable>no</enable>
                <dampening-profile>
                  <entry name="default">
                    <cutoff>1.25</cutoff>
                    <reuse>0.5</reuse>
                    <max-hold-time>900</max-hold-time>
                    <decay-half-life-reachable>300</decay-half-life-reachable>
                    <decay-half-life-unreachable>900</decay-half-life-unreachable>
                    <enable>yes</enable>
                  </entry>
                </dampening-profile>
                <routing-options>
                  <graceful-restart>
                    <enable>yes</enable>
                  </graceful-restart>
                </routing-options>
              </bgp>
              <rip>
                <enable>no</enable>
              </rip>
              <ospf>
                <enable>no</enable>
              </ospf>
              <ospfv3>
                <enable>no</enable>
              </ospfv3>
            </protocol>
            <ecmp>
              <algorithm>
                <ip-modulo/>
              </algorithm>%{ if ilb_health_check != null }
              <enable>yes</enable>
              <symmetric-return>yes</symmetric-return>
              <max-path>4</max-path>%{ endif }
            </ecmp>
            <interface>
              <member>ethernet1/1</member>
              <member>ethernet1/2</member>%{ if ilb_health_check != null }
              <member>loopback.1</member>
              <member>loopback.2</member>%{ endif }
            </interface>
            <routing-table>
              <ip>
                <static-route>%{ if ilb_health_check != null && length(healthcheck_cidrs) > 0 }
                  %{ for idx, cidr in healthcheck_cidrs ~}
                  <entry name="lb-hc-dmz-${idx}">
                    <nexthop>
                      <ip-address>${ ilb_health_check.dmz_gateway_ip }</ip-address>
                    </nexthop>
                    <bfd>
                      <profile>None</profile>
                    </bfd>
                    <interface>ethernet1/1</interface>
                    <metric>10</metric>
                    <destination>${cidr}</destination>
                    <route-table>
                      <unicast/>
                    </route-table>
                  </entry>
                  <entry name="lb-hc-vdss-${idx}">
                    <nexthop>
                      <ip-address>${ lz_gateway_ip }</ip-address>
                    </nexthop>
                    <bfd>
                      <profile>None</profile>
                    </bfd>
                    <interface>ethernet1/2</interface>
                    <metric>10</metric>
                    <destination>${cidr}</destination>
                    <route-table>
                      <unicast/>
                    </route-table>
                  </entry>
                  %{ endfor ~}%{ endif }
                  %{ for name, cidr in return_routes ~}
                  <entry name="${name}">
                    <nexthop>
                      <ip-address>${lz_gateway_ip}</ip-address>
                    </nexthop>
                    <bfd>
                      <profile>None</profile>
                    </bfd>
                    <interface>ethernet1/2</interface>
                    <metric>10</metric>
                    <destination>${cidr}</destination>
                    <route-table>
                      <unicast/>
                    </route-table>
                  </entry>
                  %{ endfor }
                </static-route>
              </ip>
            </routing-table>
          </entry>
        </virtual-router>
      </network>
      <deviceconfig>
        <system>
          <type>
            <dhcp-client>
              <send-hostname>yes</send-hostname>
              <send-client-id>yes</send-client-id>
              <accept-dhcp-hostname>yes</accept-dhcp-hostname>
              <accept-dhcp-domain>yes</accept-dhcp-domain>
            </dhcp-client>
          </type>
          <update-server>updates.paloaltonetworks.com</update-server>
          <update-schedule>
            <threats>
              <recurring>
                <weekly>
                  <day-of-week>wednesday</day-of-week>
                  <at>01:02</at>
                  <action>download-only</action>
                </weekly>
              </recurring>
            </threats>
          </update-schedule>
          <timezone>${ timezone }</timezone>
          <service>
            <disable-telnet>yes</disable-telnet>
            <disable-http>yes</disable-http>
          </service>
          <hostname>PA-VM</hostname>
          <device-telemetry>
            <device-health-performance>no</device-health-performance>
            <product-usage>no</product-usage>
            <threat-prevention>no</threat-prevention>
            <region>Americas</region>
          </device-telemetry>%{ if login_banner != "" }
          <login-banner>${ login_banner }</login-banner>
          <ack-login-banner>yes</ack-login-banner>%{ endif }
        </system>
        <setting>
          <config>
            <rematch>yes</rematch>
          </config>
          <management>
            <hostname-type-in-syslog>FQDN</hostname-type-in-syslog>
            <initcfg>
              <op-command-modes>mgmt-interface-swap</op-command-modes>
              <type>
                <dhcp-client>
                  <send-hostname>yes</send-hostname>
                  <send-client-id>yes</send-client-id>
                  <accept-dhcp-hostname>yes</accept-dhcp-hostname>
                  <accept-dhcp-domain>yes</accept-dhcp-domain>
                </dhcp-client>
              </type>
              <public-key>${ ssh_pubkey }</public-key>
           </initcfg>%{ if admin_lockout_enabled }
            <admin-lockout>
              <failed-attempts>${ admin_lockout_failed_attempts }</failed-attempts>
              <lockout-time>${ admin_lockout_time_minutes }</lockout-time>
            </admin-lockout>%{ endif }
          </management>
        </setting>
        <plugins>
          <vm_series version="5.1.0">
            <gcp-cloudwatch>
              <enabled>yes</enabled>
            </gcp-cloudwatch>
          </vm_series>
        </plugins>
      </deviceconfig>
      <vsys>
        <entry name="vsys1">
          <application/>
          <application-group/>
          <zone>
            <entry name="Trust">
              <network>
                <layer3>
                  <member>ethernet1/2</member>
                </layer3>
              </network>
            </entry>
            <entry name="Untrust">
              <network>
                <layer3>
                  <member>ethernet1/1</member>
                </layer3>
              </network>
            </entry>%{ if ilb_health_check != null }
            <entry name="lb-checks">
              <network>
                <layer3>
                  <member>loopback.1</member>
                  <member>loopback.2</member>
                </layer3>
              </network>
            </entry>%{ endif }
          </zone>%{ if ilb_health_check != null }
          <service>
            <entry name="svc-ilb-health-check">
              <protocol>
                <tcp>
                  <port>${ ilb_health_check.port }</port>
                </tcp>
              </protocol>
            </entry>
          </service>%{ else }
          <service/>%{ endif }
          <service-group/>
          <schedule/>
          <rulebase>
            <security>
              <rules>%{ if ilb_health_check != null && length(healthcheck_cidrs) > 0 }
                <entry name="Allow ILB HC Untrust" uuid="6d3c7b4a-5e2b-4d4a-9b88-5d1a9c4b0e12">
                  <to>
                    <member>lb-checks</member>
                  </to>
                  <from>
                    <member>Untrust</member>
                  </from>
                  <source>
                    %{ for cidr in healthcheck_cidrs ~}
                    <member>${cidr}</member>
                    %{ endfor ~}
                  </source>
                  <destination>
                    <member>${ ilb_health_check.untrusted_vip }</member>
                  </destination>
                  <source-user>
                    <member>any</member>
                  </source-user>
                  <category>
                    <member>any</member>
                  </category>
                  <application>
                    <member>any</member>
                  </application>
                  <service>
                    <member>svc-ilb-health-check</member>
                  </service>
                  <source-hip>
                    <member>any</member>
                  </source-hip>
                  <destination-hip>
                    <member>any</member>
                  </destination-hip>
                  <action>allow</action>
                  <log-end>yes</log-end>%{ if syslog_enabled }
                  <log-setting>Forward-To-Syslog</log-setting>%{ endif }
                </entry>
                <entry name="Allow ILB HC Trust" uuid="9c4e8f21-3a7b-4c6d-8e15-2b7a1f4d9c03">
                  <to>
                    <member>lb-checks</member>
                  </to>
                  <from>
                    <member>Trust</member>
                  </from>
                  <source>
                    %{ for cidr in healthcheck_cidrs ~}
                    <member>${cidr}</member>
                    %{ endfor ~}
                  </source>
                  <destination>
                    <member>${ ilb_health_check.trusted_vip }</member>
                  </destination>
                  <source-user>
                    <member>any</member>
                  </source-user>
                  <category>
                    <member>any</member>
                  </category>
                  <application>
                    <member>any</member>
                  </application>
                  <service>
                    <member>svc-ilb-health-check</member>
                  </service>
                  <source-hip>
                    <member>any</member>
                  </source-hip>
                  <destination-hip>
                    <member>any</member>
                  </destination-hip>
                  <action>allow</action>
                  <log-end>yes</log-end>%{ if syslog_enabled }
                  <log-setting>Forward-To-Syslog</log-setting>%{ endif }
                </entry>%{ endif }
                <entry name="Allow Trust to Untrust" uuid="a4559602-dce8-41f9-8628-b4b7ab534074">
                  <to>
                    <member>Untrust</member>
                  </to>
                  <from>
                    <member>Trust</member>
                  </from>
                  <source>
                    <member>any</member>
                  </source>
                  <destination>
                    <member>any</member>
                  </destination>
                  <source-user>
                    <member>any</member>
                  </source-user>
                  <category>
                    <member>any</member>
                  </category>
                  <application>
                    <member>any</member>
                  </application>
                  <service>
                    <member>application-default</member>
                  </service>
                  <source-hip>
                    <member>any</member>
                  </source-hip>
                  <destination-hip>
                    <member>any</member>
                  </destination-hip>
                  <action>allow</action>
                  <log-end>yes</log-end>%{ if syslog_enabled }
                  <log-setting>Forward-To-Syslog</log-setting>%{ endif }
                </entry>
              </rules>
            </security>
            <nat>
              <rules>
                <entry name="trust-untrust" uuid="ed8a6633-0706-4058-a7a2-58bd5ee71c2b">
                  <source-translation>
                    <dynamic-ip-and-port>
                      <interface-address>
                        <interface>ethernet1/1</interface>
                      </interface-address>
                    </dynamic-ip-and-port>
                  </source-translation>
                  <to>
                    <member>Untrust</member>
                  </to>
                  <from>
                    <member>Trust</member>
                  </from>
                  <source>
                    <member>any</member>
                  </source>
                  <destination>
                    <member>any</member>
                  </destination>
                  <service>any</service>
                </entry>
              </rules>
            </nat>%{ if log_default_security_rules }
            <default-security-rules>
              <rules>
                <entry name="intrazone-default">
                  <action>allow</action>
                  <log-start>no</log-start>
                  <log-end>yes</log-end>%{ if syslog_forward_default_rules }
                  <log-setting>Forward-To-Syslog</log-setting>%{ endif }
                </entry>
                <entry name="interzone-default">
                  <action>deny</action>
                  <log-start>no</log-start>
                  <log-end>yes</log-end>%{ if syslog_forward_default_rules }
                  <log-setting>Forward-To-Syslog</log-setting>%{ endif }
                </entry>
              </rules>
            </default-security-rules>%{ endif }
          </rulebase>
          <import>
            <network>
              <interface>
                <member>ethernet1/1</member>
                <member>ethernet1/2</member>%{ if ilb_health_check != null }
                <member>loopback.1</member>
                <member>loopback.2</member>%{ endif }
              </interface>
            </network>
          </import>
          <address/>
          <address-group/>%{ if syslog_enabled }
          <log-settings>
            <profiles>
              <entry name="Forward-To-Syslog">
                <match-list>
                  <entry name="Forward-Traffic-To-Syslog">
                    <send-syslog>
                      <member>${ syslog_profile_name }</member>
                    </send-syslog>
                    <log-type>traffic</log-type>
                    <filter>All Logs</filter>
                    <send-to-panorama>no</send-to-panorama>
                    <quarantine>no</quarantine>
                  </entry>
                  <entry name="Forward-Threat-To-Syslog">
                    <send-syslog>
                      <member>${ syslog_profile_name }</member>
                    </send-syslog>
                    <log-type>threat</log-type>
                    <filter>All Logs</filter>
                    <send-to-panorama>no</send-to-panorama>
                    <quarantine>no</quarantine>
                  </entry>
                </match-list>
              </entry>
            </profiles>
          </log-settings>%{ endif }
        </entry>
      </vsys>
    </entry>
  </devices>
</config>
