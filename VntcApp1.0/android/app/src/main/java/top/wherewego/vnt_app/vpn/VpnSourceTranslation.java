package top.wherewego.vnt_app.vpn;

import android.os.SystemClock;
import android.util.LruCache;

/** 处理 Android 给多个 VPN 路由选用同一个源地址的情况。 */
final class VpnSourceTranslation {
    private static final int ICMP = 1;
    private static final int TCP = 6;
    private static final int UDP = 17;
    private static final long TCP_IDLE_MS = 3_600_000;
    private static final long DATAGRAM_IDLE_MS = 120_000;

    private final int virtualIp;
    private final LruCache<Flow, AddressMapping> flows = new LruCache<>(4096);
    private final LruCache<Fragment, AddressMapping> fragments = new LruCache<>(256);

    VpnSourceTranslation(int virtualIp) {
        this.virtualIp = virtualIp;
    }

    void outbound(byte[] packet, int size, int source) {
        int offset = read16(packet, 6) & 0x1fff;
        if (source == virtualIp) {
            // 同一端口恢复用本网地址发送后，回包也应交给本网地址。
            if (offset == 0 && flows.size() > 0) {
                Flow flow = flow(packet, size, false);
                if (flow != null) {
                    flows.remove(flow);
                }
            }
            return;
        }
        if (offset == 0) {
            Flow flow = flow(packet, size, false);
            if (flow == null) {
                return;
            }
            flows.put(flow, new AddressMapping(source, SystemClock.elapsedRealtime()));
        }
        replaceAddress(packet, size, 12, virtualIp);
    }

    void inbound(byte[] packet, int size) {
        if (size < 20 || (packet[0] & 0xf0) != 0x40 || address(packet, 16) != virtualIp) {
            return;
        }
        int fragmentInfo = read16(packet, 6);
        long now = SystemClock.elapsedRealtime();
        if ((fragmentInfo & 0x1fff) != 0) {
            AddressMapping mapping = fragments.get(fragment(packet));
            if (mapping != null && now - mapping.usedAt < DATAGRAM_IDLE_MS) {
                replaceAddress(packet, size, 16, mapping.ip);
            }
            return;
        }
        Flow flow = flow(packet, size, true);
        if (flow == null) {
            return;
        }
        AddressMapping mapping = flows.get(flow);
        if (mapping == null) {
            return;
        }
        long limit = flow.protocol == TCP ? TCP_IDLE_MS : DATAGRAM_IDLE_MS;
        if (now - mapping.usedAt >= limit) {
            flows.remove(flow);
            return;
        }
        if ((fragmentInfo & 0x2000) != 0) {
            fragments.put(fragment(packet), new AddressMapping(mapping.ip, now));
        }
        flows.put(flow, new AddressMapping(mapping.ip, now));
        replaceAddress(packet, size, 16, mapping.ip);
    }

    private static Flow flow(byte[] packet, int size, boolean inbound) {
        int headerSize = (packet[0] & 0x0f) * 4;
        int protocol = packet[9] & 0xff;
        int remoteIp = address(packet, inbound ? 12 : 16);
        if ((protocol == TCP || protocol == UDP) && size >= headerSize + 4) {
            int source = read16(packet, headerSize);
            int destination = read16(packet, headerSize + 2);
            return inbound
                    ? new Flow(protocol, remoteIp, destination, source)
                    : new Flow(protocol, remoteIp, source, destination);
        }
        if (protocol == ICMP && size >= headerSize + 8
                && (packet[headerSize] & 0xff) == (inbound ? 0 : 8)) {
            return new Flow(protocol, remoteIp, read16(packet, headerSize + 4), 0);
        }
        return null;
    }

    private static Fragment fragment(byte[] packet) {
        return new Fragment(address(packet, 12), packet[9] & 0xff, read16(packet, 4));
    }

    static int address(byte[] packet, int offset) {
        return read16(packet, offset) << 16 | read16(packet, offset + 2);
    }

    private static void replaceAddress(byte[] packet, int size, int offset, int updated) {
        int original = address(packet, offset);
        write16(packet, offset, updated >>> 16);
        write16(packet, offset + 2, updated);
        updateChecksum(packet, 10, original, updated);
        if ((read16(packet, 6) & 0x1fff) == 0) {
            int headerSize = (packet[0] & 0x0f) * 4;
            int protocol = packet[9] & 0xff;
            if (protocol == TCP && size >= headerSize + 18) {
                updateChecksum(packet, headerSize + 16, original, updated);
            } else if (protocol == UDP && size >= headerSize + 8
                    && read16(packet, headerSize + 6) != 0) {
                updateChecksum(packet, headerSize + 6, original, updated);
                if (read16(packet, headerSize + 6) == 0) {
                    write16(packet, headerSize + 6, 0xffff);
                }
            }
        }
    }

    private static void updateChecksum(byte[] packet, int offset, int original, int updated) {
        // RFC 1624 增量更新 IPv4 头和 TCP/UDP 伪首部校验和。
        int sum = (read16(packet, offset) ^ 0xffff)
                + ((original >>> 16) ^ 0xffff) + ((original & 0xffff) ^ 0xffff)
                + (updated >>> 16) + (updated & 0xffff);
        sum = (sum & 0xffff) + (sum >>> 16);
        sum = (sum & 0xffff) + (sum >>> 16);
        write16(packet, offset, ~sum);
    }

    private static int read16(byte[] packet, int offset) {
        return (packet[offset] & 0xff) << 8 | packet[offset + 1] & 0xff;
    }

    private static void write16(byte[] packet, int offset, int value) {
        packet[offset] = (byte) (value >>> 8);
        packet[offset + 1] = (byte) value;
    }

    private record Flow(int protocol, int remoteIp, int localPort, int remotePort) {}

    private record Fragment(int source, int protocol, int id) {}

    private record AddressMapping(int ip, long usedAt) {}
}
