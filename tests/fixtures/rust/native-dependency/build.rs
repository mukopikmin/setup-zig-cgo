fn main() {
    assert_eq!(std::env::var("HOST").unwrap(), "x86_64-unknown-linux-gnu");
    println!("cargo:rerun-if-changed=answer.c");
    cc::Build::new().file("answer.c").compile("answer");
}
