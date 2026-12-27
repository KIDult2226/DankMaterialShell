package network

import (
	"net"
	"testing"

	"github.com/Wifx/gonetworkmanager/v2"
	mock_gonetworkmanager "github.com/duxlabs-dev/dux-shell/core/internal/mocks/github.com/Wifx/gonetworkmanager/v2"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

type stubIP6Config struct {
	gonetworkmanager.IP6Config
	addresses   []gonetworkmanager.IP6AddressData
	gateway     string
	nameservers [][]byte
}

func (s stubIP6Config) GetPropertyAddressData() ([]gonetworkmanager.IP6AddressData, error) {
	return s.addresses, nil
}

func (s stubIP6Config) GetPropertyGateway() (string, error) {
	return s.gateway, nil
}

func (s stubIP6Config) GetPropertyNameservers() ([][]byte, error) {
	return s.nameservers, nil
}

func TestNetworkManagerIPConfigs(t *testing.T) {
	dev := mock_gonetworkmanager.NewMockDevice(t)
	active := mock_gonetworkmanager.NewMockActiveConnection(t)
	ip4 := mock_gonetworkmanager.NewMockIP4Config(t)
	ip6 := stubIP6Config{
		addresses: []gonetworkmanager.IP6AddressData{
			{Address: "2409:8a56:4e20:a624::1", Prefix: 64},
		},
		gateway:     "2409:8a56:4e20:a624::ffff",
		nameservers: [][]byte{net.ParseIP("2409:8a56:4e20:a624::1").To16()},
	}

	dev.EXPECT().GetPropertyActiveConnection().Return(active, nil)
	active.EXPECT().GetPropertyIP4Config().Return(ip4, nil)
	ip4.EXPECT().GetPropertyAddressData().Return([]gonetworkmanager.IP4AddressData{
		{Address: "192.168.1.210", Prefix: 24},
	}, nil)
	ip4.EXPECT().GetPropertyGateway().Return("192.168.1.1", nil)
	ip4.EXPECT().GetPropertyNameserverData().Return([]gonetworkmanager.IP4NameserverData{
		{Address: "192.168.1.1"},
		{Address: "1.1.1.1"},
	}, nil)
	active.EXPECT().GetPropertyIP6Config().Return(ip6, nil)

	ipv4, ipv6 := networkManagerIPConfigs(dev)
	assert.Equal(t, WiredIPConfig{
		IPs:     []string{"192.168.1.210/24"},
		Gateway: "192.168.1.1",
		DNS:     "192.168.1.1; 1.1.1.1",
	}, ipv4)
	assert.Equal(t, WiredIPConfig{
		IPs:     []string{"2409:8a56:4e20:a624::1/64"},
		Gateway: "2409:8a56:4e20:a624::ffff",
		DNS:     "2409:8a56:4e20:a624::1",
	}, ipv6)
}

func TestInterfaceIPConfigsEmptyInterface(t *testing.T) {
	ipv4, ipv6 := interfaceIPConfigs("")
	assert.Empty(t, ipv4.IPs)
	assert.Empty(t, ipv6.IPs)
}

func TestNetworkManagerBackend_GetWiFiNetworkDetailsIncludesIPConfigsForConnectedNetwork(t *testing.T) {
	for _, tc := range []struct {
		name       string
		connected  bool
		wantHasIPs bool
	}{
		{name: "connected", connected: true, wantHasIPs: true},
		{name: "other network", connected: false},
	} {
		t.Run(tc.name, func(t *testing.T) {
			mockNM := mock_gonetworkmanager.NewMockNetworkManager(t)
			mockWiFi := mock_gonetworkmanager.NewMockDeviceWireless(t)
			mockAP := mock_gonetworkmanager.NewMockAccessPoint(t)

			backend, err := NewNetworkManagerBackend(mockNM)
			require.NoError(t, err)
			backend.wifiDev = mockWiFi
			backend.settings = emptySettingsMock(t)
			backend.state.WiFiSSID = "Home"
			backend.state.WiFiBSSID = "aa:bb:cc:dd:ee:ff"

			ssid := "Guest"
			if tc.connected {
				ssid = "Home"
			}
			mockWiFi.EXPECT().GetAccessPoints().Return([]gonetworkmanager.AccessPoint{mockAP}, nil)
			mockAP.EXPECT().GetPropertySSID().Return(ssid, nil)
			mockAP.EXPECT().GetPropertyMode().Return(gonetworkmanager.Nm80211ModeInfra, nil)
			mockAP.EXPECT().GetPropertyStrength().Return(uint8(80), nil)
			mockAP.EXPECT().GetPropertyFlags().Return(uint32(0), nil)
			mockAP.EXPECT().GetPropertyWPAFlags().Return(uint32(0), nil)
			mockAP.EXPECT().GetPropertyRSNFlags().Return(uint32(0), nil)
			mockAP.EXPECT().GetPropertyFrequency().Return(uint32(5180), nil)
			mockAP.EXPECT().GetPropertyMaxBitrate().Return(uint32(866000), nil)
			mockAP.EXPECT().GetPropertyHWAddress().Return("aa:bb:cc:dd:ee:ff", nil)

			if tc.connected {
				mockWiFi.EXPECT().GetPropertyBitrate().Return(uint32(866000), nil)
				active := mock_gonetworkmanager.NewMockActiveConnection(t)
				ip4 := mock_gonetworkmanager.NewMockIP4Config(t)
				mockWiFi.EXPECT().GetPropertyActiveConnection().Return(active, nil)
				active.EXPECT().GetPropertyIP4Config().Return(ip4, nil)
				ip4.EXPECT().GetPropertyAddressData().Return([]gonetworkmanager.IP4AddressData{
					{Address: "192.168.1.210", Prefix: 24},
				}, nil)
				ip4.EXPECT().GetPropertyGateway().Return("192.168.1.1", nil)
				ip4.EXPECT().GetPropertyNameserverData().Return(nil, nil)
				active.EXPECT().GetPropertyIP6Config().Return(nil, nil)
			}

			info, err := backend.GetWiFiNetworkDetails(ssid)
			require.NoError(t, err)
			require.Len(t, info.Bands, 1)
			assert.Equal(t, tc.connected, info.Bands[0].Connected)
			if tc.wantHasIPs {
				assert.Equal(t, []string{"192.168.1.210/24"}, info.IPv4.IPs)
				assert.Equal(t, "192.168.1.1", info.IPv4.Gateway)
			} else {
				assert.Empty(t, info.IPv4.IPs)
				assert.Empty(t, info.IPv6.IPs)
			}
		})
	}
}
