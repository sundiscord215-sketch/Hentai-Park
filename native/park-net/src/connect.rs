use crate::{policy::public_address, Error};
use rustls::{pki_types::ServerName, ClientConfig};
use std::net::{IpAddr, SocketAddr};
use std::sync::Arc;
use std::time::Duration;
use tokio::io::{AsyncRead, AsyncReadExt, AsyncWrite, AsyncWriteExt};
use tokio::net::{lookup_host, TcpStream};
use tokio_rustls::TlsConnector;
use url::Url;

pub(crate) trait Stream: AsyncRead + AsyncWrite + Unpin + Send {}
impl<T: AsyncRead + AsyncWrite + Unpin + Send> Stream for T {}
pub(crate) type Socket = Box<dyn Stream>;


/// 首个 TLS 报文拆成两段发送，绕过按 SNI 单包匹配的干扰；其余数据原样透传。
struct Split {
    inner: Socket,
    first: bool,
}
impl AsyncRead for Split {
    fn poll_read(mut self: std::pin::Pin<&mut Self>, cx: &mut std::task::Context<'_>, buf: &mut tokio::io::ReadBuf<'_>) -> std::task::Poll<std::io::Result<()>> {
        std::pin::Pin::new(&mut self.inner).poll_read(cx, buf)
    }
}
impl AsyncWrite for Split {
    fn poll_write(mut self: std::pin::Pin<&mut Self>, cx: &mut std::task::Context<'_>, buf: &[u8]) -> std::task::Poll<std::io::Result<usize>> {
        let limit = if self.first && buf.len() > 8 { 5 } else { buf.len() };
        let result = std::pin::Pin::new(&mut self.inner).poll_write(cx, &buf[..limit]);
        if matches!(result, std::task::Poll::Ready(Ok(_))) {
            self.first = false;
        }
        result
    }
    fn poll_flush(mut self: std::pin::Pin<&mut Self>, cx: &mut std::task::Context<'_>) -> std::task::Poll<std::io::Result<()>> {
        std::pin::Pin::new(&mut self.inner).poll_flush(cx)
    }
    fn poll_shutdown(mut self: std::pin::Pin<&mut Self>, cx: &mut std::task::Context<'_>) -> std::task::Poll<std::io::Result<()>> {
        std::pin::Pin::new(&mut self.inner).poll_shutdown(cx)
    }
}

async fn tls(io: Socket, host: &str, config: Arc<ClientConfig>) -> Result<Socket, Error> {
    let io: Socket = Box::new(Split { inner: io, first: true });
    let name = ServerName::try_from(host.to_owned()).map_err(|_| Error::Blocked)?;
    Ok(Box::new(
        TlsConnector::from(config)
            .connect(name, io)
            .await
            .map_err(|_| Error::Tls)?,
    ))
}

async fn tunnel(
    proxy: &Url,
    target: SocketAddr,
    config: Arc<ClientConfig>,
) -> Result<Socket, Error> {
    let host = proxy
        .host_str()
        .ok_or(Error::Blocked)?
        .trim_matches(['[', ']']);
    let port = proxy.port_or_known_default().ok_or(Error::Blocked)?;
    let mut io: Socket = Box::new(
        TcpStream::connect((host, port))
            .await
            .map_err(|_| Error::Network)?,
    );
    if proxy.scheme() == "https" {
        io = tls(io, host, config).await?;
    }
    // 代理只接收已核准的目标 IP，不能通过二次解析改变目的地址。
    io.write_all(format!("CONNECT {target} HTTP/1.1\r\nHost: {target}\r\n\r\n").as_bytes())
        .await
        .map_err(|_| Error::Network)?;
    let mut reply = Vec::new();
    while !reply.ends_with(b"\r\n\r\n") {
        if reply.len() >= 8192 {
            return Err(Error::Limit);
        }
        reply.push(io.read_u8().await.map_err(|_| Error::Network)?);
    }
    let line = reply.split(|&b| b == b'\r').next().ok_or(Error::Network)?;
    let mut columns = line.split(|&b| b == b' ');
    if !matches!(columns.next(), Some(b"HTTP/1.1" | b"HTTP/1.0")) || columns.next() != Some(b"200")
    {
        return Err(Error::Network);
    }
    Ok(io)
}


/// 优先用 DNS-over-TLS 向公共解析器查询（运营商常对 DNS 投毒，返回伪造地址），失败再用系统 DNS。
/// 结果缓存 10 分钟；DoT 整体不可用时 5 分钟内不再尝试。
async fn resolve(host: &str, port: u16, config: Arc<ClientConfig>) -> Result<Vec<SocketAddr>, Error> {
    use std::collections::HashMap;
    use std::sync::{Mutex, OnceLock};
    use std::time::Instant;
    static CACHE: OnceLock<Mutex<HashMap<String, (Instant, Vec<IpAddr>)>>> = OnceLock::new();
    static DOT_DOWN: Mutex<Option<Instant>> = Mutex::new(None);
    if let Ok(ip) = host.parse::<IpAddr>() {
        return Ok(vec![SocketAddr::new(ip, port)]);
    }
    let cache = CACHE.get_or_init(|| Mutex::new(HashMap::new()));
    if let Some((at, ips)) = cache.lock().unwrap().get(host) {
        if at.elapsed() < Duration::from_secs(600) && !ips.is_empty() {
            return Ok(ips.iter().map(|ip| SocketAddr::new(*ip, port)).collect());
        }
    }
    let dot_skipped = DOT_DOWN.lock().unwrap().map_or(false, |t| t.elapsed() < Duration::from_secs(300));
    if !dot_skipped {
        for server in ["1.1.1.1", "8.8.8.8"] {
            if let Ok(Ok(ips)) = tokio::time::timeout(Duration::from_secs(3), dot_query(host, server, config.clone())).await {
                let ips: Vec<IpAddr> = ips.into_iter().filter(|ip| public_address(*ip)).collect();
                if !ips.is_empty() {
                    cache.lock().unwrap().insert(host.to_owned(), (Instant::now(), ips.clone()));
                    return Ok(ips.into_iter().map(|ip| SocketAddr::new(ip, port)).collect());
                }
            }
        }
        *DOT_DOWN.lock().unwrap() = Some(Instant::now());
    }
    match tokio::time::timeout(Duration::from_secs(4), lookup_host((host, port))).await {
        Ok(Ok(found)) => {
            let found: Vec<SocketAddr> = found.collect();
            if found.is_empty() { Err(Error::Network) } else { Ok(found) }
        }
        _ => Err(Error::Network),
    }
}

async fn dot_query(host: &str, server: &str, config: Arc<ClientConfig>) -> Result<Vec<IpAddr>, Error> {
    let mut query = vec![0x12, 0x34, 0x01, 0x00, 0, 1, 0, 0, 0, 0, 0, 0];
    for label in host.trim_end_matches('.').split('.') {
        if label.is_empty() || label.len() > 63 {
            return Err(Error::Blocked);
        }
        query.push(label.len() as u8);
        query.extend_from_slice(label.as_bytes());
    }
    query.extend_from_slice(&[0, 0, 1, 0, 1]);
    let socket: Socket = Box::new(
        TcpStream::connect((server, 853)).await.map_err(|_| Error::Network)?,
    );
    let mut io = tls(socket, server, config).await?;
    let mut framed = (query.len() as u16).to_be_bytes().to_vec();
    framed.extend_from_slice(&query);
    io.write_all(&framed).await.map_err(|_| Error::Network)?;
    let mut len = [0u8; 2];
    io.read_exact(&mut len).await.map_err(|_| Error::Network)?;
    let mut reply = vec![0u8; u16::from_be_bytes(len) as usize];
    io.read_exact(&mut reply).await.map_err(|_| Error::Network)?;
    parse_a_records(&reply).ok_or(Error::Network)
}

fn skip_name(buf: &[u8], mut at: usize) -> Option<usize> {
    loop {
        let len = *buf.get(at)? as usize;
        if len == 0 {
            return Some(at + 1);
        }
        if len & 0xC0 == 0xC0 {
            return Some(at + 2);
        }
        at += 1 + len;
    }
}

fn parse_a_records(buf: &[u8]) -> Option<Vec<IpAddr>> {
    if buf.len() < 12 || buf[3] & 0x0F != 0 {
        return None;
    }
    let questions = u16::from_be_bytes([buf[4], buf[5]]) as usize;
    let answers = u16::from_be_bytes([buf[6], buf[7]]) as usize;
    let mut at = 12;
    for _ in 0..questions {
        at = skip_name(buf, at)? + 4;
    }
    let mut out = Vec::new();
    for _ in 0..answers {
        at = skip_name(buf, at)?;
        let kind = u16::from_be_bytes([*buf.get(at)?, *buf.get(at + 1)?]);
        let size = u16::from_be_bytes([*buf.get(at + 8)?, *buf.get(at + 9)?]) as usize;
        let data = buf.get(at + 10..at + 10 + size)?;
        if kind == 1 && size == 4 {
            out.push(IpAddr::from([data[0], data[1], data[2], data[3]]));
        }
        at += 10 + size;
    }
    Some(out)
}

pub(crate) enum AddressPolicy {
    AllPublic,
    PublicMedia,
    Model,
}

/// 仅原生用户配置的 AI 服务可使用本机地址，插件始终走公共地址检查。
pub(crate) async fn connect_model(
    url: &Url,
    proxy: Option<&Url>,
    config: Arc<ClientConfig>,
) -> Result<Socket, Error> {
    let local = matches!(url.host_str(), Some("127.0.0.1" | "localhost" | "[::1]"));
    if !local && url.scheme() != "https" {
        return Err(Error::Blocked);
    }
    let pinned = match url.host_str() {
        Some("localhost" | "127.0.0.1") => Some(std::net::Ipv4Addr::LOCALHOST.into()),
        Some("[::1]") => Some(std::net::Ipv6Addr::LOCALHOST.into()),
        _ => None,
    };
    connect(url, pinned, if local { None } else { proxy }, config, AddressPolicy::Model).await
}
pub(crate) async fn connect(
    url: &Url,
    pinned: Option<IpAddr>,
    proxy: Option<&Url>,
    config: Arc<ClientConfig>,
    policy: AddressPolicy,
) -> Result<Socket, Error> {
    let host = url
        .host_str()
        .ok_or(Error::Blocked)?
        .trim_matches(['[', ']']);
    let port = url.port_or_known_default().ok_or(Error::Blocked)?;
    let mut addresses = if let Some(ip) = pinned {
        vec![SocketAddr::new(ip, port)]
    } else {
        resolve(host, port, config.clone()).await?
    };
    match policy {
        AddressPolicy::PublicMedia => addresses.retain(|address| public_address(address.ip())),
        AddressPolicy::AllPublic if addresses.iter().any(|address| !public_address(address.ip())) => {
            return Err(Error::Blocked);
        }
        _ => {}
    }
    if addresses.is_empty() {
        return Err(Error::Blocked);
    }
    let mut last = Error::Network;
    for address in addresses {
        let attempt = async {
            let socket = if let Some(proxy) = proxy {
                tunnel(proxy, address, config.clone()).await?
            } else {
                let stream = TcpStream::connect(address)
                    .await
                    .map_err(|_| Error::Network)?;
                let _ = stream.set_nodelay(true);
                if stream.peer_addr().map_err(|_| Error::Network)? != address {
                    return Err(Error::Blocked);
                }
                Box::new(stream) as Socket
            };
            if url.scheme() == "https" {
                tls(socket, host, config.clone()).await
            } else {
                Ok(socket)
            }
        };
        match tokio::time::timeout(Duration::from_secs(5), attempt).await {
            Ok(Ok(io)) => return Ok(io),
            Ok(Err(error)) => last = error,
            Err(_) => last = Error::Timeout,
        }
    }
    Err(last)
}

#[cfg(test)]
mod dns_tests {
    use super::*;
    #[test]
    fn parses_a_record() {
        let mut p = vec![0x12, 0x34, 0x81, 0x80, 0, 1, 0, 1, 0, 0, 0, 0];
        p.extend_from_slice(&[7, b'e', b'x', b'a', b'm', b'p', b'l', b'e', 3, b'c', b'o', b'm', 0, 0, 1, 0, 1]);
        p.extend_from_slice(&[0xC0, 12, 0, 1, 0, 1, 0, 0, 0, 60, 0, 4, 93, 184, 216, 34]);
        assert_eq!(parse_a_records(&p).unwrap(), vec![IpAddr::from([93, 184, 216, 34])]);
    }
}
