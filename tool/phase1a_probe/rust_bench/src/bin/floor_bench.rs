// Lower bound for any pre-resolved tokenizer format: read the vocab strings and
// the pre-resolved (a, b) id pairs, then build the exact runtime structures
// `tokenizers::models::bpe::BPE` needs. No JSON, no string->id lookups.
//
// Input: the binary written by `gen_floor_bin.py`.
use std::collections::HashMap;
use std::time::Instant;

fn u32at(b: &[u8], p: &mut usize) -> u32 {
    let v = u32::from_le_bytes(b[*p..*p + 4].try_into().unwrap());
    *p += 4;
    v
}

fn main() {
    let path = std::env::args().nth(1).expect("floor.bin path");
    let b = std::fs::read(&path).unwrap();
    let mut p = 0usize;
    let n = u32at(&b, &mut p) as usize;
    let m = u32at(&b, &mut p) as usize;

    let t = Instant::now();
    let mut vocab: Vec<String> = Vec::with_capacity(n);
    let mut vocab_map: HashMap<String, u32> = HashMap::with_capacity(n);
    for i in 0..n {
        let len = u32at(&b, &mut p) as usize;
        let s = String::from_utf8(b[p..p + len].to_vec()).unwrap();
        p += len;
        vocab_map.insert(s.clone(), i as u32);
        vocab.push(s);
    }
    let vocab_ms = t.elapsed().as_secs_f64() * 1e3;

    let t = Instant::now();
    let mut merges: HashMap<(u32, u32), (u32, u32)> = HashMap::with_capacity(m);
    for rank in 0..m {
        let a = u32at(&b, &mut p);
        let b2 = u32at(&b, &mut p);
        merges.insert((a, b2), (rank as u32, (rank + 1) as u32));
    }
    let merges_ms = t.elapsed().as_secs_f64() * 1e3;

    println!(
        "floor:   vocab={:6.1} ms merges={:6.1} ms total={:6.1} ms (vocab={}, merges={})",
        vocab_ms,
        merges_ms,
        vocab_ms + merges_ms,
        vocab.len(),
        merges.len()
    );
}
