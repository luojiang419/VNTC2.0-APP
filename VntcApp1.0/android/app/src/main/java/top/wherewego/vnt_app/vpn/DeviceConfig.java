package top.wherewego.vnt_app.vpn;

import java.util.ArrayList;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Set;

public final class DeviceConfig {
    final String name;
    final int virtualIp;
    final Route virtualNetwork;
    final int mtu;
    final List<Route> routes;

    public DeviceConfig(String name, int virtualIp, int virtualNetmask, int mtu,
                        List<Route> externalRoutes) {
        this.name = name;
        this.virtualIp = virtualIp;
        this.virtualNetwork = new Route(virtualIp, virtualNetmask);
        this.mtu = mtu;
        Set<Route> uniqueRoutes = new LinkedHashSet<>();
        uniqueRoutes.add(virtualNetwork);
        uniqueRoutes.addAll(externalRoutes);
        this.routes = new ArrayList<>(uniqueRoutes);
    }

    public record Route(int destination, int netmask) {
        public Route {
            destination &= netmask;
        }

        int prefixLength() {
            return IpUtils.subnetMaskToPrefixLength(netmask);
        }

        boolean contains(int ip) {
            return (ip & netmask) == destination;
        }

        boolean isWithin(Route other) {
            return prefixLength() >= other.prefixLength() && other.contains(destination);
        }

        @Override
        public String toString() {
            return IpUtils.intToIpAddress(destination) + "/" + prefixLength();
        }
    }
}
