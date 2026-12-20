# rattle-android-arm64

**Formally verified AArch64 (`arm64-v8a`) machine-code backend for [Anthropic's Rattle / AnTT](https://github.com/anthropics/rattle), linked directly into an Android JNI shared library with zero C glue.**

Upstream Rattle targets `x86-64 Linux` exclusively and marks foreign `extern "C"` boundaries as `--unproved`. This proof-of-concept demonstrates a clean-room **ARMv8-A (`arm64-v8a`) ISA model, 32-bit instruction encoder, AAPCS64 JNI code generator, and structural compiler refinement + functional contract proofs** inside Anthropic's `AnTT` dependent-type proof assistant—extracting raw verified AArch64 bytes straight from `antt nf` into a 16 KB page-aligned `librattle_arm64.so` running on Android 16 (`arm64-v8a`).

<p align="center">
  <img src="docs/pixel9-arm64-verified.png" alt="Pixel 9 arm64-v8a live JNI verification" width="380" />
</p>

---

## Key Results (`v0.1.0-poc`)

| Metric | Verified Result |
| :--- | :--- |
| **AnTT Proof Kernel Verdict** | `verdict: "accepted"` across **7 modules · 82 declarations** (`--no-cache`, `0.59s`) |
| **Trusted Axioms / Proof Holes** | **`0` axioms · `0` holes** |
| **C / C++ Glue Code** | **`0` lines** — raw little-endian bytes evaluated by `antt nf --whole` link directly via `-nostdlib` |
| **Linked ELF Shared Library** | `librattle_arm64.so` (**`3,360` bytes**, 16 KB page-aligned `-Wl,-z,max-page-size=16384`) |
| **Android `arm64-v8a` Execution** | **60,000 / 60,000** randomized oracle & contract vectors passed on `Pixel_9` (Android 16 / API 36), **`0` failures** |
| **Warm JNI Call Latency** | **`59 – 75 ns/call`** across 4-argument 64-bit native kernels |

---

## Architecture

```mermaid
flowchart LR
  RT["rattle-src/android_core.rt<br/>(Rattle surface functions + contracts)"] --> DRIVER["tools/rattlec_arm64.py<br/>(Parser + Proof Gate)"]
  DRIVER --> IR["GeneratedPrograms.antt<br/>(64-bit Word IR)"]
  ISA["Arm64Isa.antt + Arm64Codegen.antt<br/>(ARMv8-A operational model, encoder, AAPCS64 JNI)"] --> PROOF["RefinementProof.antt<br/>(Compiler correctness + machine contracts)"]
  IR --> PROOF
  PROOF -->|"antt check --no-cache<br/>accepted (0 axioms, 0 holes)"| NF["antt nf --whole<br/>(Normalized AArch64 byte lists)"]
  NF --> SO["librattle_arm64.so<br/>(3,360 B · -nostdlib · 16 KB aligned)"]
  SO --> APK["rattle-android-poc.apk<br/>(Android ART JNI execution)"]
```

Why zero C wrappers work cleanly on Android `arm64-v8a`:
Under **AAPCS64 JNI**, a Java/Kotlin `static native long fn(long a0, long a1, long a2, long a3)` call passes `JNIEnv*` in `X0`, `jclass` in `X1`, and the four 64-bit arguments `a0..a3` in `X2..X5`, expecting the 64-bit return value in `X0`. `Arm64Codegen.antt` models this exact calling convention, proves callee-saved register (`X19`, `X20`, `X29`, `X30`) and `SP` preservation, and emits the raw machine bytes exported directly as `Java_com_rattle_androidpoc_RattleBridge_<fn>`.

---

## Repository Layout

```text
.
├── rattle-src/
│   └── android_core.rt              # Surface Rattle kernels with #[total], requires, ensures
├── arm64-backend/
│   ├── antt-project.json            # AnTT package manifest (native-extensions: ["nat"], 0 axioms)
│   └── src/
│       ├── Lib.antt                 # Root module exports
│       ├── Words.antt               # 64-bit modular Word IR & branchless Select semantics
│       ├── Arm64Isa.antt            # ARMv8-A Core state, operational semantics & 32-bit encoder
│       ├── Arm64Codegen.antt        # AAPCS64 JNI prologue/epilogue & stack-spill expression compiler
│       ├── GeneratedPrograms.antt   # Lowered Word IR trees for android_core.rt
│       ├── RefinementProof.antt     # Structural compiler proof + 3 machine-level contract theorems
│       └── Emit.antt                # Concrete List ℕ byte targets normalized by `antt nf`
├── android-app/
│   ├── AndroidManifest.xml          # 16 KB page-compatible arm64-v8a verification app
│   └── src/com/rattle/androidpoc/
│       ├── RattleBridge.java        # Direct JNI declarations (`System.loadLibrary("rattle_arm64")`)
│       └── MainActivity.java        # 30,000-vector randomized contract & reference-oracle runner
├── tools/
│   ├── bootstrap_antt.sh            # Sparse-clones pinned upstream AnTT & builds native binary
│   ├── rattlec_arm64.py             # Proof-gated compiler driver -> raw `.inst` -> librattle_arm64.so
│   └── build_android_apk.sh         # Standalone SDK build-tools APK packager (aapt2 + d8 + zipalign -P 16)
└── docs/
    └── pixel9-arm64-verified.png    # Live Android 16 (API 36) arm64-v8a verification capture
```

---

## Verified Kernels & Machine-Level Theorems

Input source (`rattle-src/android_core.rt`):

```rust
#[total]
#[never_panics]
pub fn ring_slot_offset(head: u64, step: u64, capacity: u64, elem_size: u64) -> u64
    requires { (0 < capacity) * (capacity < 18446744073709551616) * (0 < elem_size) * (capacity * elem_size <= 1048576) }
    ensures { result + elem_size <= capacity * elem_size }
{
    let slot = (head + step) % capacity;
    slot * elem_size
}
```

End-to-end machine-level theorems proved in `arm64-backend/src/RefinementProof.antt`:

1. **`compile_word_correct` & `compile_jni_entry_correct`**: Structural induction over arbitrary 64-bit `Word` ASTs (`Const64`, `Arg`, 13 binary arithmetic/bitwise/comparison operators, and branchless `Select`), proving that executing the emitted ARMv8-A instruction stream on `Core` leaves `eval_word` in `X0`, preserves `X19`/`X20`/`X29`/`X30` and caller stack slots below the current spill depth, restores `SP`, and halts cleanly on `RET`.
2. **`clamp_fee_machine_verified`**: Proves absence of intermediate 64-bit multiplication wrap-around (`(X2 * X3) % 2^64 ≡ X2 * X3`) and guarantees `min_fee ≤ X0 ≤ max_fee` on the final machine state.
3. **`ring_slot_offset_machine_verified`**: Proves `X0 + elem_size ≤ capacity * elem_size` directly on the post-`RET` ARM64 register state, enabling zero-bounds-check ring-buffer indexing.
4. **`splitmix64_tag_machine_verified`**: Proves bit-exact equivalence to the 64-bit SplitMix64 mixing specification (`0x9e3779b97f4a7c15`, `0xbf58476d1ce4e5b9`) and `X0 ≤ mask`.

### Disassembly of AnTT-Emitted `librattle_arm64.so` (`llvm-objdump -d`)

Every 32-bit word below was computed inside AnTT's dependent-type normalizer (`antt nf --whole --no-cache src/Emit.antt ring_slot_offset_arm64_bytes`):

```asm
0000000000004510 <rattle_ring_slot_offset>:
    4510: d10403ff      sub     sp, sp, #0x100
    4514: aa0203ec      mov     x12, x2
    4518: aa0303ed      mov     x13, x3
    451c: aa0403ee      mov     x14, x4
    4520: aa0503ef      mov     x15, x5
    4524: aa0c03e9      mov     x9, x12
    4528: f90003e9      str     x9, [sp]
    452c: aa0d03e9      mov     x9, x13
    4530: f94003ea      ldr     x10, [sp]
    4534: 8b090149      add     x9, x10, x9
    4538: f90003e9      str     x9, [sp]
    453c: aa0e03e9      mov     x9, x14
    4540: f94003ea      ldr     x10, [sp]
    4544: 9ac9094b      udiv    x11, x10, x9
    4548: 9b09a969      msub    x9, x11, x9, x10
    454c: f90003e9      str     x9, [sp]
    4550: aa0f03e9      mov     x9, x15
    4554: f94003ea      ldr     x10, [sp]
    4558: 9b097d49      mul     x9, x10, x9
    455c: aa0903e0      mov     x0, x9
    4560: 910403ff      add     sp, sp, #0x100
    4564: d65f03c0      ret
```

---

## Real Bugs Caught During Verification

1. **Modular Multiplication Precedence Bug Caught by `antt check` (`Words.antt`)**:
   An initial specification wrote `(a % W64 * b % W64) % W64`. Because `*` and `%` share equal left-associative precedence in AnTT, this parsed as `((a % W64) * b) % W64`, which failed type-checking while proving `ring_slot_offset_machine_verified` and was corrected to `((a % W64) * (b % W64)) % W64`.
2. **`MUL` / `MSUB` Opcode Base Constant Caught by NDK `llvm-objdump -d` Cross-Validation (`Arm64Isa.antt`)**:
   Proving compiler semantics against an ISA simulator alone does not catch binary encoder typos if the encoder sits outside the execution step. Cross-checking ELF `$x.<fn>` code mapping symbols via `llvm-objdump -d` exposed a decimal base constant (`2600499200` = `0x9B007800`, encoding `madd x9, x10, x9, x30` with `Ra = X30` instead of `XZR = 31` at `0x9B007C00`), leading to full hex-literal opcode verification across all 21 instructions.

---

## Quick Start & Reproducibility

### Prerequisites
- **Rust (`rustup`)** — `tools/bootstrap_antt.sh` automatically installs `nightly-2026-08-15` (minimal profile) required by upstream `AnTT`.
- **Python 3.10+**
- **Android SDK & NDK** (`ANDROID_HOME` / `ANDROID_NDK_HOME`, with `build-tools`, `platforms/android-36` or newer, and NDK `aarch64-linux-android28-clang`) + JDK 11+.

### 1. Bootstrap AnTT (Sparse Checkout, < 50 MB download)

```bash
./tools/bootstrap_antt.sh
```

### 2. Run Formal Proof Gate & Link `librattle_arm64.so`

```bash
python3 ./tools/rattlec_arm64.py
```

If any theorem in `arm64-backend/src/` fails or introduces an axiom/hole, `rattlec_arm64.py` aborts before emitting assembly or linking `build/arm64-v8a/librattle_arm64.so`.

### 3. Build 16 KB-Aligned Signed APK & Verify on `arm64-v8a` Device / Emulator

```bash
./tools/build_android_apk.sh
adb install -r build/rattle-android-poc.apk
adb logcat -d -s RATTLE_ARM64_VERIFY:I
```

Expected logcat output:

```text
I RATTLE_ARM64_VERIFY: SUITE_RESULT status=PASS run=1 abi=arm64-v8a vectors=30000 failures=0 fee=(1000,29400,50000) ring=448 tag=0x77b58dcce899 latency_ns=(196,93,64)
I RATTLE_ARM64_VERIFY: SUITE_RESULT status=PASS run=2 abi=arm64-v8a vectors=30000 failures=0 fee=(1000,29400,50000) ring=448 tag=0x77b58dcce899 latency_ns=(75,59,73)
```

---

## Roadmap

- [x] **`v0.1.0-poc`**: Clean-room ARMv8-A 64-bit ISA model, 21-instruction binary encoder, AAPCS64 JNI codegen, axiom-free structural refinement & contract proofs in AnTT, Zero-C `librattle_arm64.so`, and Android 16 (`arm64-v8a`) 60,000-vector verification.
- [ ] **`v0.2`**: Direct `ByteBuffer` pointer memory model (`LDR`/`STR` base-offset addressing) with machine-checked zero-bounds-check memory safety & constant-time stream-cipher / binary-wire kernels.
- [ ] **`v0.3`**: Gradle plugin + Kotlin Multiplatform (KMP) & Jetpack Compose benchmark suite sharing identical verified ARM64 machine code across Android (`arm64-v8a`) and Apple Silicon (`arm64`).

---

## License

Licensed under the [Apache License, Version 2.0](LICENSE). See [NOTICE](NOTICE) for upstream [Anthropic Rattle / AnTT](https://github.com/anthropics/rattle) attribution.
