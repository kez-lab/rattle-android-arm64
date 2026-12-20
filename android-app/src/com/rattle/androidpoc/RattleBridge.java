package com.rattle.androidpoc;

/**
 * Direct JNI bridge into `librattle_arm64.so`.
 *
 * Every native method below jumps straight into raw AArch64 machine code bytes
 * proved and normalized by Anthropic's AnTT proof assistant — zero C/C++ glue.
 */
public final class RattleBridge {
    private static Throwable loadError = null;

    static {
        try {
            System.loadLibrary("rattle_arm64");
        } catch (Throwable t) {
            loadError = t;
        }
    }

    private RattleBridge() {}

    public static Throwable getLoadError() {
        return loadError;
    }

    // Proved theorem: `clamp_fee_machine_verified`
    // Ensures: minFee <= result <= maxFee && no u64 intermediate overflow.
    public static native long clampFee(long amount, long rateBps, long minFee, long maxFee);

    // Proved theorem: `ring_slot_offset_machine_verified`
    // Ensures: result + elemSize <= capacity * elemSize (zero-bounds-check memory safety).
    public static native long ringSlotOffset(long head, long step, long capacity, long elemSize);

    // Proved theorem: `splitmix64_tag_machine_verified`
    // Ensures: bit-exact 64-bit SplitMix64 round && unsigned result <= mask.
    public static native long splitmix64Tag(long payload, long nonce, long domainSep, long mask);
}
