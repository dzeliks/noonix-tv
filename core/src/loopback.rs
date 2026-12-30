// the small http servers the player reads through (torrents, network shares, usenet), each on a loopback
// port of its own. ios takes a suspended app's sockets away without a word to the listener, so it's asked
// before each use and when the app comes back, and opens again on the same port: an address the player
// holds goes on working
use anyhow::Result;
use std::future::Future;
use std::time::Duration;
use tokio::io::{AsyncReadExt, AsyncWriteExt};
use tokio::net::{TcpListener, TcpStream};
use tokio::sync::Mutex;
use tokio::task::JoinHandle;

pub struct Loopback(Mutex<Option<(u16, JoinHandle<()>)>>);

impl Loopback {
    pub const fn closed() -> Self {
        Loopback(Mutex::const_new(None))
    }

    /// the port it answers on, opened (again) when it has to be
    pub async fn port<F>(&self, serve: fn(TcpStream) -> F) -> Result<u16>
    where
        F: Future<Output = Result<()>> + Send + 'static,
    {
        let mut at = self.0.lock().await;
        let mut old = 0;
        if let Some((port, task)) = at.take() {
            if answers(port).await {
                *at = Some((port, task));
                return Ok(port);
            }
            task.abort();
            let _ = task.await;
            old = port;
        }
        let listener = match TcpListener::bind(("127.0.0.1", old)).await {
            Err(_) if old != 0 => TcpListener::bind(("127.0.0.1", 0)).await?,
            l => l?,
        };
        let port = listener.local_addr()?.port();
        // on the app's runtime whoever asks first: it lives as long as the app does
        let task = crate::app::RUNTIME.spawn(async move {
            while let Ok((sock, _)) = listener.accept().await {
                tokio::spawn(async move {
                    if let Err(e) = serve(sock).await {
                        tracing::debug!("loopback http: {e:#}");
                    }
                });
            }
        });
        *at = Some((port, task));
        Ok(port)
    }

    /// opened once and gone since
    pub async fn lost(&self) -> bool {
        let port = self.0.lock().await.as_ref().map(|(p, _)| *p);
        match port {
            Some(p) => !answers(p).await,
            None => false,
        }
    }

    /// what ios does to it, for the tests
    #[cfg(test)]
    pub async fn cut(&self) {
        if let Some((_, task)) = self.0.lock().await.as_ref() {
            task.abort();
        }
        tokio::time::sleep(Duration::from_millis(50)).await;
    }
}

/// something is there: any answer will do
pub async fn answers(port: u16) -> bool {
    let ask = async {
        let mut sock = TcpStream::connect(("127.0.0.1", port)).await?;
        sock.write_all(b"HEAD / HTTP/1.1\r\n\r\n").await?;
        sock.read(&mut [0u8; 16]).await
    };
    matches!(tokio::time::timeout(Duration::from_secs(3), ask).await, Ok(Ok(n)) if n > 0)
}

/// the app is back in front: what was lost meanwhile opens again before anybody asks for it
pub async fn awake() {
    tokio::join!(crate::torrent::awake(), crate::shares::awake(), crate::usenet::awake(), crate::tvserver::awake());
}

#[cfg(test)]
mod tests {
    use super::*;

    async fn hello(mut s: TcpStream) -> Result<()> {
        let _ = s.read(&mut [0u8; 256]).await?;
        s.write_all(b"HTTP/1.1 200 OK\r\nContent-Length: 0\r\nConnection: close\r\n\r\n").await?;
        Ok(())
    }

    #[tokio::test(flavor = "multi_thread")]
    async fn opens_again_on_the_same_port() {
        static L: Loopback = Loopback::closed();
        assert!(!L.lost().await);
        let port = L.port(hello).await.unwrap();
        assert_eq!(L.port(hello).await.unwrap(), port);
        L.cut().await;
        assert!(L.lost().await);
        assert_eq!(L.port(hello).await.unwrap(), port);
        assert!(!L.lost().await);
    }
}
