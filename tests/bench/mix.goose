// Benchmark: integer mixing functions of hash tables and random number
// generators, called from a C loop 20 million times each: murmur3's
// finalizers (fmix32, fmix64) and SplitMix64's output function. They are
// leaves that C would inline into the loop, and the backend takes them.
// asm: fmix32 fmix64 splitmix main

fn fmix32(h: u32) -> u32 { let a = h ^ (h >> 16); let b = a * 0x85ebca6b; let c = b ^ (b >> 13); let d = c * 0xc2b2ae35; return d ^ (d >> 16); }
fn fmix64(k: u64) -> u64 { let a = k ^ (k >> 33); let b = a * 0xff51afd7ed558ccd; let c = b ^ (b >> 33); let d = c * 0xc4ceb9fe1a85ec53; return d ^ (d >> 33); }
fn splitmix(z: u64) -> u64 { let a = (z ^ (z >> 30)) * 0xbf58476d1ce4e5b9; let b = (a ^ (a >> 27)) * 0x94d049bb133111eb; return b ^ (b >> 31); }

fn main() {
    print("fmix32(1) ", fmix32(1), " fmix64(1) ", fmix64(1), " splitmix(0) ", splitmix(0));
    var h: u64 = 0;
    var x: u32 = 0;
    var s: u64 = 0;
    for i in 0..20000000 {
        let k = i as! u64;
        h = h + fmix64(k);
        x = x ^ fmix32(i as! u32);
        s = splitmix(s + 0x9e3779b97f4a7c15);
    }
    print("checksum ", h, " ", x, " ", s);
}
