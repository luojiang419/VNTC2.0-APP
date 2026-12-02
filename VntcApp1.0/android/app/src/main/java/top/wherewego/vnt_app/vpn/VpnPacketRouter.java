package top.wherewego.vnt_app.vpn;

import android.os.MessageQueue;
import android.os.ParcelFileDescriptor;
import android.system.ErrnoException;
import android.system.Os;
import android.util.Log;

import java.io.FileDescriptor;
import java.io.IOException;
import java.io.InterruptedIOException;
import java.util.ArrayList;
import java.util.Collection;
import java.util.Comparator;
import java.util.HashSet;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Set;

import static android.os.MessageQueue.OnFileDescriptorEventListener.EVENT_ERROR;
import static android.os.MessageQueue.OnFileDescriptorEventListener.EVENT_INPUT;
import static android.system.OsConstants.AF_UNIX;
import static android.system.OsConstants.EAGAIN;
import static android.system.OsConstants.EINTR;
import static android.system.OsConstants.SOCK_CLOEXEC;
import static android.system.OsConstants.SOCK_DGRAM;
import static android.system.OsConstants.SOCK_NONBLOCK;

/** 一个 Android TUN 和各 VNT 实例的独立数据报端点。仅在 VPN 工作线程访问。 */
final class VpnPacketRouter {
    private static final String TAG = "VpnPacketRouter";

    private final MessageQueue queue;
    private final TunnelFactory tunnelFactory;
    private final Runnable onTunnelLost;
    private final byte[] packet = new byte[65535];
    private final Map<Integer, Network> networks = new LinkedHashMap<>();
    private List<ForwardRoute> routes = List.of();
    private final Set<Integer> localIps = new HashSet<>();
    private ParcelFileDescriptor tunnel;

    VpnPacketRouter(MessageQueue queue, TunnelFactory tunnelFactory, Runnable onTunnelLost) {
        this.queue = queue;
        this.tunnelFactory = tunnelFactory;
        this.onTunnelLost = onTunnelLost;
    }

    int addNetwork(int id, DeviceConfig config) throws IOException, ErrnoException {
        for (Network network : networks.values()) {
            checkRoutes(config, network.config);
        }

        FileDescriptor endpoint = new FileDescriptor();
        FileDescriptor coreEndpoint = new FileDescriptor();
        Os.socketpair(AF_UNIX, SOCK_DGRAM | SOCK_NONBLOCK | SOCK_CLOEXEC, 0,
                endpoint, coreEndpoint);
        try (ParcelFileDescriptor core = ParcelFileDescriptor.dup(coreEndpoint)) {
            Map<Integer, Network> next = new LinkedHashMap<>(networks);
            Network network = new Network(config, endpoint, new VpnSourceTranslation(config.virtualIp));
            next.put(id, network);
            setTunnel(establish(next.values()));
            networks.put(id, network);
            rebuildRoutes();
            queue.addOnFileDescriptorEventListener(endpoint, EVENT_INPUT,
                    (fd, events) -> forwardToTunnel(network, events));
            return core.detachFd();
        } catch (IOException | RuntimeException e) {
            close(endpoint);
            throw e;
        } finally {
            close(coreEndpoint);
        }
    }

    void removeNetwork(int id) throws IOException {
        Network removed = networks.get(id);
        if (removed == null) {
            return;
        }
        Map<Integer, Network> next = new LinkedHashMap<>(networks);
        next.remove(id);
        setTunnel(next.isEmpty() ? null : establish(next.values()));
        networks.remove(id);
        rebuildRoutes();
        queue.removeOnFileDescriptorEventListener(removed.endpoint);
        close(removed.endpoint);
    }

    boolean isEmpty() {
        return networks.isEmpty();
    }

    void close() {
        setTunnel(null);
        for (Network network : networks.values()) {
            queue.removeOnFileDescriptorEventListener(network.endpoint);
            close(network.endpoint);
        }
        networks.clear();
        routes = List.of();
        localIps.clear();
    }

    private static void checkRoutes(DeviceConfig incoming, DeviceConfig active) {
        DeviceConfig.Route incomingSubnet = incoming.virtualNetwork;
        DeviceConfig.Route activeSubnet = active.virtualNetwork;
        if (incoming.virtualIp == active.virtualIp) {
            throw new IllegalArgumentException("虚拟 IP " + IpUtils.intToIpAddress(incoming.virtualIp)
                    + " 已被「" + active.name + "」使用");
        }
        if (incomingSubnet.contains(activeSubnet.destination())
                || activeSubnet.contains(incomingSubnet.destination())) {
            throw new IllegalArgumentException("虚拟网段 " + incomingSubnet + " 与「"
                    + active.name + "」的 " + activeSubnet + " 重叠");
        }
        for (DeviceConfig.Route route : incoming.routes) {
            if (active.routes.contains(route) || route.isWithin(activeSubnet)) {
                throw routeConflict(route, active);
            }
        }
        for (DeviceConfig.Route route : active.routes) {
            if (route.isWithin(incomingSubnet)) {
                throw routeConflict(route, active);
            }
        }
    }

    private static IllegalArgumentException routeConflict(DeviceConfig.Route route,
                                                          DeviceConfig active) {
        return new IllegalArgumentException("路由 " + route + " 与「" + active.name + "」冲突");
    }

    private ParcelFileDescriptor establish(Collection<Network> next) throws IOException {
        List<DeviceConfig> configs = new ArrayList<>();
        for (Network network : next) {
            configs.add(network.config);
        }
        return tunnelFactory.establish(configs);
    }

    private void setTunnel(ParcelFileDescriptor next) {
        if (tunnel != null) {
            queue.removeOnFileDescriptorEventListener(tunnel.getFileDescriptor());
            try {
                tunnel.close();
            } catch (IOException e) {
                Log.w(TAG, "关闭 VPN 接口失败", e);
            }
        }
        tunnel = next;
        if (next != null) {
            queue.addOnFileDescriptorEventListener(
                    next.getFileDescriptor(), EVENT_INPUT, this::forwardToNetwork);
        }
    }

    private void rebuildRoutes() {
        List<ForwardRoute> next = new ArrayList<>();
        localIps.clear();
        for (Network network : networks.values()) {
            localIps.add(network.config.virtualIp);
            for (DeviceConfig.Route route : network.config.routes) {
                next.add(new ForwardRoute(route, network));
            }
        }
        next.sort(Comparator.comparingInt((ForwardRoute entry) -> entry.route.prefixLength())
                .reversed());
        routes = next;
    }

    private int forwardToNetwork(FileDescriptor fd, int events) {
        if ((events & EVENT_ERROR) != 0) {
            onTunnelLost.run();
            return 0;
        }
        try {
            int size = Os.read(fd, packet, 0, packet.length);
            if (size >= 20 && (packet[0] & 0xf0) == 0x40) {
                int destination = VpnSourceTranslation.address(packet, 16);
                for (ForwardRoute entry : routes) {
                    if (entry.route.contains(destination)) {
                        int source = VpnSourceTranslation.address(packet, 12);
                        Network network = entry.network;
                        if (source != network.config.virtualIp && localIps.contains(source)) {
                            network.translation.outbound(packet, size, source);
                        }
                        writePacket(network.endpoint, size);
                        break;
                    }
                }
            }
        } catch (ErrnoException e) {
            if (e.errno != EAGAIN && e.errno != EINTR) {
                Log.w(TAG, "读取 VPN 接口失败", e);
                onTunnelLost.run();
                return 0;
            }
        } catch (InterruptedIOException e) {
            Log.w(TAG, "读取 VPN 数据包被中断", e);
        }
        return EVENT_INPUT;
    }

    private int forwardToTunnel(Network network, int events) {
        if ((events & EVENT_ERROR) != 0) {
            return 0;
        }
        try {
            int size = Os.read(network.endpoint, packet, 0, packet.length);
            if (size > 0 && tunnel != null) {
                network.translation.inbound(packet, size);
                writePacket(tunnel.getFileDescriptor(), size);
            }
        } catch (ErrnoException | InterruptedIOException e) {
            if (!(e instanceof ErrnoException errno && (errno.errno == EAGAIN || errno.errno == EINTR))) {
                Log.w(TAG, "读取组网数据包失败", e);
            }
        }
        return EVENT_INPUT;
    }

    private void writePacket(FileDescriptor fd, int size) {
        try {
            Os.write(fd, packet, 0, size);
        } catch (ErrnoException | InterruptedIOException e) {
            if (!(e instanceof ErrnoException errno && (errno.errno == EAGAIN || errno.errno == EINTR))) {
                Log.d(TAG, "转发数据包失败", e);
            }
        }
    }

    private static void close(FileDescriptor fd) {
        try {
            Os.close(fd);
        } catch (ErrnoException e) {
            Log.w(TAG, "关闭组网端点失败", e);
        }
    }

    interface TunnelFactory {
        ParcelFileDescriptor establish(List<DeviceConfig> configs) throws IOException;
    }

    private record Network(DeviceConfig config, FileDescriptor endpoint,
                           VpnSourceTranslation translation) {}

    private record ForwardRoute(DeviceConfig.Route route, Network network) {}
}
