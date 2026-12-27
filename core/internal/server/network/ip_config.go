package network

import (
	"fmt"
	"net"
	"strconv"
	"strings"

	"github.com/Wifx/gonetworkmanager/v2"
)

func emptyIPConfigs() (WiredIPConfig, WiredIPConfig) {
	return WiredIPConfig{IPs: []string{}}, WiredIPConfig{IPs: []string{}}
}

// networkManagerIPConfigs returns the active IPv4 and IPv6 configuration of a
// NetworkManager device. The active connection is the source used by NM for
// addresses, gateway and DNS.
func networkManagerIPConfigs(dev gonetworkmanager.Device) (WiredIPConfig, WiredIPConfig) {
	ipv4Config, ipv6Config := emptyIPConfigs()

	activeConn, err := dev.GetPropertyActiveConnection()
	if err != nil || activeConn == nil {
		return ipv4Config, ipv6Config
	}

	ip4Config, err := activeConn.GetPropertyIP4Config()
	if err == nil && ip4Config != nil {
		ips := make([]string, 0)
		addresses, err := ip4Config.GetPropertyAddressData()
		if err == nil && len(addresses) > 0 {
			for _, addr := range addresses {
				ips = append(ips, fmt.Sprintf("%s/%s", addr.Address, strconv.Itoa(int(addr.Prefix))))
			}
		}

		gateway, _ := ip4Config.GetPropertyGateway()
		dnsAddrs := ""
		dns, err := ip4Config.GetPropertyNameserverData()
		if err == nil && len(dns) > 0 {
			for _, d := range dns {
				if len(dnsAddrs) > 0 {
					dnsAddrs = strings.Join([]string{dnsAddrs, d.Address}, "; ")
				} else {
					dnsAddrs = d.Address
				}
			}
		}

		ipv4Config = WiredIPConfig{
			IPs:     ips,
			Gateway: gateway,
			DNS:     dnsAddrs,
		}
	}

	ip6Config, err := activeConn.GetPropertyIP6Config()
	if err == nil && ip6Config != nil {
		ips := make([]string, 0)
		addresses, err := ip6Config.GetPropertyAddressData()
		if err == nil && len(addresses) > 0 {
			for _, addr := range addresses {
				ips = append(ips, fmt.Sprintf("%s/%s", addr.Address, strconv.Itoa(int(addr.Prefix))))
			}
		}

		gateway, _ := ip6Config.GetPropertyGateway()
		dnsAddrs := ""
		dns, err := ip6Config.GetPropertyNameservers()
		if err == nil && len(dns) > 0 {
			for _, d := range dns {
				if len(d) == 16 {
					ip := net.IP(d)
					if len(dnsAddrs) > 0 {
						dnsAddrs = strings.Join([]string{dnsAddrs, ip.String()}, "; ")
					} else {
						dnsAddrs = ip.String()
					}
				}
			}
		}

		ipv6Config = WiredIPConfig{
			IPs:     ips,
			Gateway: gateway,
			DNS:     dnsAddrs,
		}
	}

	return ipv4Config, ipv6Config
}

// interfaceIPConfigs reads assigned addresses for backends that do not expose
// NetworkManager's IP config objects (iwd, wpa_supplicant).
func interfaceIPConfigs(iface string) (WiredIPConfig, WiredIPConfig) {
	ipv4Config, ipv6Config := emptyIPConfigs()
	if iface == "" {
		return ipv4Config, ipv6Config
	}

	netIface, err := net.InterfaceByName(iface)
	if err != nil {
		return ipv4Config, ipv6Config
	}
	addrs, err := netIface.Addrs()
	if err != nil {
		return ipv4Config, ipv6Config
	}

	for _, addr := range addrs {
		ipNet, ok := addr.(*net.IPNet)
		if !ok {
			continue
		}
		if ipNet.IP.To4() != nil {
			ipv4Config.IPs = append(ipv4Config.IPs, ipNet.String())
		} else {
			ipv6Config.IPs = append(ipv6Config.IPs, ipNet.String())
		}
	}
	return ipv4Config, ipv6Config
}
