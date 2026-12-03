// Times `Tokenizer::from_bytes` on a real `tokenizer.json`, the exact call
// `hf_tokenizers` makes through FFI, and verifies the loaded tokenizer still
// encodes. Run once per file variant, several rounds, to separate the JSON
// parse from disk/page-cache effects.
use std::time::Instant;
use tokenizers::Tokenizer;

fn main() {
    let path = std::env::args().nth(1).expect("tokenizer.json path");
    let bytes = std::fs::read(&path).unwrap();
    let t = Instant::now();
    let tk = Tokenizer::from_bytes(&bytes).expect("parse json");
    let parse_ms = t.elapsed().as_secs_f64() * 1e3;
    let t = Instant::now();
    let enc = tk
        .encode(
            "Hello, my name is Maryam and my phone is 0661 23 45 67.",
            false,
        )
        .unwrap();
    println!(
        "{:28} bytes={:9} parse={:8.1} ms encode={:6.2} ms tokens={:3}",
        path.rsplit('/').next().unwrap(),
        bytes.len(),
        parse_ms,
        t.elapsed().as_secs_f64() * 1e3,
        enc.get_ids().len()
    );
}
