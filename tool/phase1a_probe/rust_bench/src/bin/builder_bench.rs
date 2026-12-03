// Realistic prototype of a pre-resolved tokenizer format using only the public
// `BpeBuilder` API: build a real BPE model from binary vocab + id pairs, with no
// JSON deserialization. This still pays for creating the `(String, String)`
// merge pairs and the string->id lookups that a fork with an id-based
// constructor could skip, so it sits between `floor_bench` and real JSON parse.
use std::collections::HashMap;
use std::time::Instant;
use tokenizers::models::bpe::BpeBuilder;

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
    let mut tokens: Vec<String> = Vec::with_capacity(n);
    for _ in 0..n {
        let len = u32at(&b, &mut p) as usize;
        tokens.push(String::from_utf8(b[p..p + len].to_vec()).unwrap());
        p += len;
    }
    let mut vocab: HashMap<String, u32> = HashMap::with_capacity(n);
    for (i, s) in tokens.iter().enumerate() {
        vocab.insert(s.clone(), i as u32);
    }
    let mut merges: Vec<(String, String)> = Vec::with_capacity(m);
    let mut idx = Vec::with_capacity(m * 2);
    for _ in 0..m {
        idx.push(u32at(&b, &mut p) as usize);
        idx.push(u32at(&b, &mut p) as usize);
    }
    for pair in idx.chunks_exact(2) {
        merges.push((tokens[pair[0]].clone(), tokens[pair[1]].clone()));
    }
    let prep_ms = t.elapsed().as_secs_f64() * 1e3;

    let t = Instant::now();
    let bpe = BpeBuilder::new()
        .vocab_and_merges(vocab, merges)
        .byte_fallback(true)
        .ignore_merges(false)
        .build()
        .expect("build bpe");
    let build_ms = t.elapsed().as_secs_f64() * 1e3;

    println!(
        "builder: prep={:6.1} ms build={:6.1} ms total={:6.1} ms (vocab={}, merges={}, ids_ok={})",
        prep_ms,
        build_ms,
        prep_ms + build_ms,
        n,
        m,
        bpe.get_vocab().len() == n
    );
}
