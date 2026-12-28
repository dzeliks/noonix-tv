// the speed check's cpu work (bench.rs). std only: ci runs its tests on each architecture with rustc alone
//   rustc --edition 2021 -C opt-level=3 --test core/src/bench/decoder.rs
use std::time::Duration;

pub const CPU_FOR: Duration = Duration::from_millis(2000);

/// blocks of the decode-shaped work below per 4k frame. calibrated on a 16 thread zen 3 that
/// software-decodes a 4k hevc main10 40 mbit/s clip at 62 fps with mpv
const BLOCKS_PER_FRAME: f64 = 80_000.0;

/// software 4k hevc 10-bit frames per second this device would decode
pub fn device_fps(blocks_per_s: f64) -> u32 {
    (blocks_per_s / BLOCKS_PER_FRAME).round().max(0.0) as u32
}

const PLANE: usize = 256;

/// one 16x16 block at a time: bins out of a cabac-style arithmetic decoder pick the residual,
/// an hevc 8-point inverse transform turns it into samples, an 8-tap filter predicts from the
/// reference plane, the sum is clipped to 10 bits
pub struct Decoder {
    bits: Vec<u8>,
    pos: usize,
    range: u32,
    value: u32,
    ctx: [u8; 64],
    reference: Vec<u16>,
    pub out: Vec<u16>,
    x: usize,
    y: usize,
}

impl Decoder {
    pub fn new(seed: u64) -> Self {
        let mut s = seed.wrapping_mul(0x9e37_79b9_7f4a_7c15) | 1;
        let mut next = move || {
            s ^= s << 13;
            s ^= s >> 7;
            s ^= s << 17;
            s
        };
        let bits = (0..1 << 16).map(|_| next() as u8).collect();
        let reference = (0..PLANE * PLANE).map(|_| (next() & 0x3ff) as u16).collect();
        Self { bits, pos: 0, range: 510, value: 0, ctx: [0; 64], reference, out: vec![0; PLANE * PLANE], x: 0, y: 0 }
    }

    fn byte(&mut self) -> u32 {
        self.pos = (self.pos + 1) & (self.bits.len() - 1);
        self.bits[self.pos] as u32
    }

    fn bin(&mut self, c: usize) -> u32 {
        let state = self.ctx[c];
        let lps = 2 + ((self.range >> 6) & 3) * 4 + (63 - state as u32) * 2;
        self.range -= lps;
        let bit = if self.value >= self.range << 7 {
            self.value -= self.range << 7;
            self.range = lps;
            self.ctx[c] = state.saturating_sub(1);
            1
        } else {
            self.ctx[c] = (state + 1).min(62);
            0
        };
        while self.range < 256 {
            self.range <<= 1;
            self.value = ((self.value << 1) | (self.byte() & 1)) & 0xffff;
        }
        bit
    }

    pub fn block(&mut self) {
        let mut coeff = [[0i32; 8]; 8];
        for (i, row) in coeff.iter_mut().enumerate() {
            for (j, c) in row.iter_mut().enumerate() {
                let ctx = (i * 8 + j) & 63;
                if self.bin(ctx) == 1 {
                    let mut level = 1;
                    while level < 16 && self.bin((ctx + level) & 63) == 1 {
                        level += 1;
                    }
                    *c = if self.bin(63) == 1 { -(level as i32) } else { level as i32 } * 16;
                }
            }
        }
        let rows = coeff.map(idct8);
        let mut res = [[0i32; 8]; 8];
        for j in 0..8 {
            let col = idct8(std::array::from_fn(|i| rows[i][j] >> 7));
            for i in 0..8 {
                res[i][j] = col[i] >> 12;
            }
        }
        const TAPS: [i32; 8] = [-1, 4, -11, 40, 40, -11, 4, -1];
        let (bx, by) = (self.x, self.y);
        for yy in 0..16 {
            for xx in 0..16 {
                let row = ((by + yy) % (PLANE - 8)) * PLANE + (bx + xx) % (PLANE - 8);
                let mut p = 0i32;
                for (k, t) in TAPS.iter().enumerate() {
                    p += t * self.reference[row + k] as i32;
                }
                let v = (p + 32) / 64 + res[yy & 7][xx & 7];
                self.out[row] = v.clamp(0, 1023) as u16;
            }
        }
        self.x = (self.x + 16) % PLANE;
        if self.x == 0 {
            self.y = (self.y + 16) % PLANE;
        }
        // the next block predicts from this one's output now and then, like a p frame
        if self.x == 0 && self.y == 0 {
            std::mem::swap(&mut self.reference, &mut self.out);
        }
    }
}

/// hevc's 8-point inverse transform (partial butterfly)
fn idct8(s: [i32; 8]) -> [i32; 8] {
    let o = [
        89 * s[1] + 75 * s[3] + 50 * s[5] + 18 * s[7],
        75 * s[1] - 18 * s[3] - 89 * s[5] - 50 * s[7],
        50 * s[1] - 89 * s[3] + 18 * s[5] + 75 * s[7],
        18 * s[1] - 50 * s[3] + 75 * s[5] - 89 * s[7],
    ];
    let eo = [83 * s[2] + 36 * s[6], 36 * s[2] - 83 * s[6]];
    let ee = [64 * s[0] + 64 * s[4], 64 * s[0] - 64 * s[4]];
    let e = [ee[0] + eo[0], ee[1] + eo[1], ee[1] - eo[1], ee[0] - eo[0]];
    [e[0] + o[0], e[1] + o[1], e[2] + o[2], e[3] + o[3], e[3] - o[3], e[2] - o[2], e[1] - o[1], e[0] - o[0]]
}

#[cfg(test)]
mod tests {
    #[test]
    fn idct_dc() {
        assert_eq!(super::idct8([64, 0, 0, 0, 0, 0, 0, 0]), [4096; 8]);
    }

    // the work is plain integer math: every architecture must land on the same pixels
    #[test]
    fn same_everywhere() {
        let mut d = super::Decoder::new(1);
        for _ in 0..3000 {
            d.block();
        }
        let sum = d.out.iter().chain(&d.reference).fold(0u64, |h, &v| h.wrapping_mul(31).wrapping_add(v as u64));
        assert_eq!(sum, 7355553605840988953);
    }

    // prints the raw rate for calibrating BLOCKS_PER_FRAME: cargo test -- --ignored --nocapture calibrate
    #[test]
    #[ignore]
    fn calibrate() {
        let threads = std::thread::available_parallelism().map(|n| n.get()).unwrap_or(1);
        let start = std::time::Instant::now();
        let n: u64 = std::thread::scope(|sc| {
            let hs: Vec<_> = (0..threads)
                .map(|t| {
                    sc.spawn(move || {
                        let mut d = super::Decoder::new(t as u64 + 1);
                        let mut n = 0u64;
                        while start.elapsed() < super::CPU_FOR {
                            d.block();
                            n += 1;
                        }
                        n
                    })
                })
                .collect();
            hs.into_iter().map(|h| h.join().unwrap()).sum()
        });
        let rate = n as f64 / start.elapsed().as_secs_f64();
        println!("blocks/s {rate:.0} on {threads} threads = {} fps", super::device_fps(rate));
    }
}
