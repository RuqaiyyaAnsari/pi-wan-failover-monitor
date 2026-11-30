# Dual-WAN Router with Automatic Failover on Raspberry Pi 5

A Linux-based multi-network setup on a Raspberry Pi 5 that keeps internet access alive when one connection fails. Ethernet is the primary uplink and Wi-Fi (phone hotspot) is the backup. A health-check daemon detects loss of internet, switches the default route, logs every event, and switches back when the primary recovers. The switchover is verified with tcpdump and Wireshark.

## Features

- Two simultaneous uplinks: Ethernet (`eth0`) and Wi-Fi (`wlan0`)
- Route priority using metrics (lower metric wins)
- Real internet health check: pings through each interface separately, not just link status
- Hysteresis (3 failures to fail over, 3 successes to recover) to avoid flapping
- Timestamped logging of failures and recovery
- Runs as a `systemd` service, starts at boot and restarts on crash
- Packet-level proof with tcpdump and Wireshark

## Architecture

```
ISP router  --Ethernet-->  eth0   (metric 100, primary)  --+
                                                           +--> Raspberry Pi 5 --> Internet
Phone hotspot --Wi-Fi--->  wlan0  (metric 200, backup)   --+
                                  failover monitor (bash + systemd)
```

## Hardware and software

- Raspberry Pi 5, Raspberry Pi OS (NetworkManager)
- Ethernet cable to a router, Wi-Fi to a phone hotspot
- Tools: `nmcli`, `iproute2`, `ping`, `tcpdump`, `Wireshark`, `systemd`

## How it works

1. Both interfaces get a default route with a different metric:
   ```
   default via 192.168.1.1     dev eth0   metric 100
   default via 10.135.173.146  dev wlan0  metric 200
   ```
   Linux uses the lowest-metric route, so traffic goes through Ethernet.
2. Every 5 seconds the script runs `ping -I eth0` against `1.1.1.1` and `8.8.8.8`. The `-I` option forces the probe out of that specific interface.
3. After **3 consecutive failed checks**, the script confirms Wi-Fi works, then gives `wlan0` the lowest metric. It logs `FAILOVER eth0 -> wlan0`.
4. While on Wi-Fi it keeps testing `eth0`. After **3 consecutive good checks** it restores Ethernet as primary and logs `RECOVERY wlan0 -> eth0`.

## Setup

**1. Install tools**
```bash
sudo apt update
sudo apt install -y tcpdump wireshark nftables iputils-ping
```

**2. Connect both uplinks with fixed metrics**
```bash
nmcli con show                                   # find your connection names
nmcli con mod "Wired connection 1" ipv4.route-metric 100
nmcli dev wifi connect "HOTSPOT_SSID" password "PASS" ifname wlan0
nmcli con mod "HOTSPOT_SSID" ipv4.route-metric 200
ip route show                                    # expect two default routes
```

**3. Install the failover script**
```bash
sudo cp config/wan-failover.sh /usr/local/bin/wan-failover.sh
sudo chmod +x /usr/local/bin/wan-failover.sh
```

**4. Install and start the service**
```bash
sudo cp config/wan-failover.service /etc/systemd/system/
sudo systemctl daemon-reload
sudo systemctl enable --now wan-failover
systemctl status wan-failover
```

**5. Watch the log**
```bash
tail -f /var/log/wan-failover.log
```

## Test procedure

1. Run `tail -f /var/log/wan-failover.log` and `ip route get 8.8.8.8`.
2. Start a continuous `ping 8.8.8.8` and capture with:
   ```bash
   sudo tcpdump -i any -n icmp and host 8.8.8.8 -w failover_full.pcap
   ```
3. Unplug the Ethernet cable and wait until `FAILOVER` appears in the log.
4. Plug the cable back in and wait for `RECOVERY`.
5. Stop the capture and open the file in Wireshark.

## Results

### Log

| Time | Event |
|---|---|
| 07:25:35 | `WARN eth0 probe failed (1/3)` |
| 07:25:44 | `WARN eth0 probe failed (2/3)` |
| 07:25:53 | `WARN eth0 probe failed (3/3)`, then `FAILOVER eth0 -> wlan0` |
| 07:26:17 | `RECOVERY wlan0 -> eth0` |

A short unplug (replugged before the 3rd failed check) did not trigger failover, which confirms the hysteresis works.

### Packet capture

One continuous ping stream (ICMP id `0x019b`) captured with `tcpdump -i any`:

| Phase | Source IP | Interface | Reply time |
|---|---|---|---|
| Before failure | 192.168.1.13 | eth0 | about 7 ms |
| After failover | 10.135.173.111 | wlan0 | about 50 to 90 ms |
| After recovery | 192.168.1.13 | eth0 | about 7 ms |

The ICMP sequence continued across the switch (seq 89 on Wi-Fi, then seq 90 on Ethernet), so the same stream moved from one interface to the other. The higher latency on Wi-Fi is expected because it goes through a phone hotspot.

Useful Wireshark filters:

| Filter | Use |
|---|---|
| `icmp` | only ping traffic |
| `icmp.type == 8` | only requests |
| `icmp.type == 8 && !icmp.resp_in` | requests with no reply (lost pings) |
| `ip.src == 10.135.173.111` | traffic from the Wi-Fi interface |

Reading the same capture with tcpdump only:
```bash
tcpdump -nn -tttt -r failover_full.pcap 'src host 10.135.173.111'
tcpdump -nn -tttt -r failover_full.pcap 'src host 192.168.1.13'
```

## Requirements covered

| Requirement | Evidence |
|---|---|
| Ethernet connectivity | `eth0` has 192.168.1.13 |
| Wi-Fi connectivity | `wlan0` has 10.135.173.111 |
| Routing table configuration | `ip route` with metrics 100 and 200 |
| Internet connectivity monitoring | `ping -I <iface>` health checks |
| Automatic failover | `FAILOVER` log line and pcap |
| Packet capture | tcpdump and Wireshark |
| Logging failures and recovery | `/var/log/wan-failover.log` |

## Repository layout

```
config/        wan-failover.sh, wan-failover.service
logs/          wan-failover.log, system_state.txt
pcap/          failover_full.pcap
screenshots/   terminal and Wireshark screenshots
```

## Limitations and future work

- Tested a physical cable unplug. A case where the link is up but the internet is down (for example a firewall rule dropping ICMP on `eth0`) is still to be tested.
- Only the Pi's own traffic fails over. Acting as a full router for other devices (USB-Ethernet LAN port, dnsmasq DHCP, nftables NAT) is a planned extension.
- Add an HTTP check to detect captive portals.
- Add an MQTT or web status endpoint.
- Try dynamic routing (OSPF/BGP with FRRouting) in a multi-router lab.

## Skills demonstrated

Linux networking, routing metrics, NetworkManager, bash scripting, systemd services, logging, tcpdump, Wireshark, network fault testing.
