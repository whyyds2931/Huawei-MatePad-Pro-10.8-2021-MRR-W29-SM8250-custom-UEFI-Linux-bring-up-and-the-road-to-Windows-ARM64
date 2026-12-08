# Gravity v11 vibrator module fix

## Device evidence

After v10 boot, `/lib/modules/v90/leds-qpnp-vibrator-gpio.ko` was present but
`/sys/class/leds/vibrator` was absent. Direct `insmod` returned `invalid module
format`; dmesg reported:

```text
version magic '7.2.0-v9 SMP preempt mod_unload aarch64'
should be '7.2.0-g9814fb2a88ea-dirty SMP preempt mod_unload aarch64'
```

The v10 audio loader also stopped at `soundcore.ko` for the same class of
vermagic mismatch before reaching the vibrator load line. Audio remained
registered and `mrr-ssc-gravity` continued to probe; neither regressed.

## v11 change

Only `leds-qpnp-vibrator-gpio.ko` was rebuilt against the running kernel
release and the initramfs loader was reordered to load the vibrator first.
Image, DTB, audio, microphone, SmartPA, q6routing, TDM and gravity payloads
are byte-for-byte inherited from v10. v9 remains the rollback baseline.

The v11 artifacts are in `out/gravity-v11-vibrator-modfix`. They have not
been flashed yet.

## v12 final loader fix

v11 was flashed and direct `insmod` proved the rebuilt module works, but its
loader insertion was before the `load()` function definition. v12 moves the
line after that definition. After v12 boot, `/bin/load-v90-audio` printed
`insmod leds-qpnp-vibrator-gpio.ko`, `/sys/class/leds/vibrator` appeared, and
the 300 ms activation sequence completed. The loader later returned 1 at the
pre-existing `soundcore.ko` vermagic mismatch; this does not undo the already
loaded vibrator. Audio card, WCD938x capture route, and `mrr-ssc-gravity`
input/process remained present.

Final v12 logs:

- `logs/gravity-v12-vibrator-loaderfix-20261119-040047.txt`
- `logs/gravity-v12-postboot-check-20261119-040103.txt`
