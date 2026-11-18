use crate::protocol::client_message::{PunchInfo, valid_punch_ip};
use crate::tunnel_core::p2p::route_table::RouteTable;
use parking_lot::Mutex;
use rust_p2p_core::route::{Index, RouteKey};
use rust_p2p_core::stun::send_stun_request;
use rust_p2p_core::tunnel::udp::{UDPIndex, UdpSocketManager};
use std::net::{Ipv4Addr, SocketAddr, SocketAddrV4};
use std::sync::Arc;
use std::time::{Duration, Instant};
use tokio::net::lookup_host;
use tokio::sync::oneshot;
use tokio::time::{sleep, timeout};

// Use a real tunnel socket so a successful probe can become a normal VNT route.
pub(super) const PROBE_SOCKET: usize = 1;
const PROBE_BUDGET: Duration = Duration::from_millis(400);
const STUN_DEADLINE: Duration = Duration::from_millis(80);
const OFFER_LIFETIME: Duration = Duration::from_secs(2);
const SAMPLE_COOLDOWN: Duration = Duration::from_secs(5);
const PUNCH_ATTEMPTS: usize = 8;
const PUNCH_INTERVAL: Duration = Duration::from_millis(35);

struct BindingRequest {
    destination: SocketAddr,
    transaction: [u8; 12],
    response: oneshot::Sender<SocketAddrV4>,
}

#[derive(Default)]
struct ProbeState {
    last_sample: Option<Instant>,
    offer: Option<PunchOffer>,
}

struct PunchOffer {
    peer: Ipv4Addr,
    endpoint: SocketAddrV4,
    created_at: Instant,
    started: bool,
}

impl PunchOffer {
    fn matches(&self, peer: Ipv4Addr) -> bool {
        self.peer == peer && self.created_at.elapsed() < OFFER_LIFETIME
    }

    fn attach(&self, info: &mut PunchInfo) {
        if !info.nat_info.public_ips.contains(self.endpoint.ip()) {
            info.nat_info.public_ips.push(*self.endpoint.ip());
        }
        info.predicted_udp_endpoint = Some(self.endpoint);
    }
}

pub(crate) struct AdaptivePunch {
    udp: Arc<UdpSocketManager>,
    routes: RouteTable,
    stun: Vec<String>,
    probe: tokio::sync::Mutex<ProbeState>,
    binding: Mutex<Option<BindingRequest>>,
}

impl AdaptivePunch {
    pub(crate) fn new(udp: Arc<UdpSocketManager>, routes: RouteTable, stun: Vec<String>) -> Self {
        Self {
            udp,
            routes,
            stun,
            probe: Default::default(),
            binding: Default::default(),
        }
    }

    pub(crate) async fn prepare(&self, peer: Ipv4Addr, info: &mut PunchInfo) {
        let mut state = self.probe.lock().await;
        if let Some(offer) = state.offer.as_ref().filter(|offer| offer.matches(peer)) {
            offer.attach(info);
            return;
        }
        if state
            .last_sample
            .is_some_and(|last| last.elapsed() < SAMPLE_COOLDOWN)
        {
            return;
        }
        state.last_sample = Some(Instant::now());
        state.offer = None;
        let endpoint = timeout(PROBE_BUDGET, self.sample()).await.ok().flatten();
        self.binding.lock().take();
        if let Some(endpoint) = endpoint {
            let offer = PunchOffer {
                peer,
                endpoint,
                created_at: Instant::now(),
                started: false,
            };
            offer.attach(info);
            state.offer = Some(offer);
            log::debug!("adaptive UDP punch offered to {peer}: {endpoint}");
        }
    }

    async fn sample(&self) -> Option<SocketAddrV4> {
        let mut destinations = Vec::with_capacity(3);
        let mut samples = Vec::with_capacity(3);
        for server in self.stun.iter().take(6) {
            let Ok(Ok(addresses)) = timeout(STUN_DEADLINE, lookup_host(server)).await else {
                continue;
            };
            let mut addresses = addresses.filter(SocketAddr::is_ipv4);
            let Some(destination) = addresses.find(|addr| !destinations.contains(addr)) else {
                continue;
            };
            destinations.push(destination);
            let request = send_stun_request();
            let (response, receiver) = oneshot::channel();
            *self.binding.lock() = Some(BindingRequest {
                destination,
                transaction: request[8..20].try_into().ok()?,
                response,
            });
            if self
                .udp
                .send_to(&request, (PROBE_SOCKET, destination))
                .await
                .is_err()
            {
                continue;
            }
            if let Ok(Ok(mapped)) = timeout(STUN_DEADLINE, receiver).await {
                samples.push(mapped);
                if samples.len() == 3 {
                    log::debug!("adaptive UDP punch samples: {samples:?}");
                    return predict_endpoint(samples.try_into().ok()?);
                }
            }
        }
        None
    }

    pub(crate) fn handle_stun(&self, route: RouteKey, packet: &[u8], mapped: SocketAddr) {
        let SocketAddr::V4(mapped) = mapped else {
            return;
        };
        if route.index() != Index::Udp(UDPIndex::MainV4(PROBE_SOCKET))
            || packet.get(..2) != Some(&[1, 1])
        {
            return;
        }
        let mut pending = self.binding.lock();
        let matches = pending.as_ref().is_some_and(|binding| {
            route.addr() == binding.destination && packet.get(8..20) == Some(&binding.transaction)
        });
        if matches && let Some(binding) = pending.take() {
            let _ = binding.response.send(mapped);
        }
    }

    pub(crate) async fn try_punch(
        &self,
        peer: Ipv4Addr,
        endpoint: SocketAddrV4,
        packet: &[u8],
    ) -> bool {
        {
            let mut state = self.probe.lock().await;
            let Some(offer) = state.offer.as_mut().filter(|offer| offer.matches(peer)) else {
                return false;
            };
            if offer.started {
                // The first task owns both this attempt and its fallback.
                return true;
            }
            offer.started = true;
        }
        let endpoint = SocketAddr::V4(endpoint);
        log::debug!("trying adaptive UDP punch to {peer} via {endpoint}");
        for _ in 0..PUNCH_ATTEMPTS {
            if self.has_direct_route(peer) {
                log::debug!("adaptive UDP punch reached {peer}");
                return true;
            }
            // Keep using the same remote tuple. A new destination port can consume
            // a new mapping on an endpoint-dependent NAT.
            if self
                .udp
                .try_send_to(packet, (PROBE_SOCKET, endpoint))
                .is_err()
            {
                break;
            }
            sleep(PUNCH_INTERVAL).await;
        }
        self.has_direct_route(peer)
    }

    fn has_direct_route(&self, peer: Ipv4Addr) -> bool {
        self.routes
            .get_route_by_id(&peer)
            .is_ok_and(|route| route.is_direct())
    }
}

fn predict_endpoint(samples: [SocketAddrV4; 3]) -> Option<SocketAddrV4> {
    let [first, middle, last] = samples;
    let ip = last.ip();
    if first.ip() != ip || middle.ip() != ip || !valid_punch_ip(ip) {
        return None;
    }
    let step = i32::from(middle.port()) - i32::from(first.port());
    // Reject large and inconsistent jumps. A zero step is an unchanged mapping.
    if step.abs() > 64 || i32::from(last.port()) - i32::from(middle.port()) != step {
        return None;
    }
    let port = u16::try_from(i32::from(last.port()) + step).ok()?;
    (port >= 1024).then(|| SocketAddrV4::new(*ip, port))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn predicts_only_consistent_mappings() {
        let ip = Ipv4Addr::new(192, 0, 0, 9);
        let predict = |ports: [u16; 3]| {
            predict_endpoint(ports.map(|port| SocketAddrV4::new(ip, port)))
                .map(|endpoint| endpoint.port())
        };
        assert_eq!(predict([25000, 25000, 25000]), Some(25000));
        assert_eq!(predict([25000, 25003, 25006]), Some(25009));
        assert_eq!(predict([25006, 25003, 25000]), Some(24997));
        assert_eq!(predict([25000, 25003, 25007]), None);
        assert_eq!(predict([65525, 65530, 65535]), None);
    }
}
